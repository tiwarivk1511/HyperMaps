from __future__ import annotations

import asyncio
import math
import time
from dataclasses import dataclass, field
from typing import Any

from fastapi import WebSocket


@dataclass
class ViewportSubscription:
    lat: float = 28.6129
    lng: float = 77.2295
    zoom: float = 15.2
    bounds: dict[str, float] | None = None
    signal_ids: list[str] = field(default_factory=list)


class LiveNavigationHub:
    """Manages bidirectional FastAPI WebSocket connections for real-time navigation."""

    def __init__(self) -> None:
        self._connections: dict[str, WebSocket] = {}
        self._viewports: dict[str, ViewportSubscription] = {}
        self._hazards: list[dict[str, Any]] = []
        self._lock = asyncio.Lock()

    @property
    def client_count(self) -> int:
        return len(self._connections)

    @property
    def active_hazards_count(self) -> int:
        return len(self._hazards)

    async def connect(self, client_id: str, websocket: WebSocket) -> None:
        await websocket.accept()
        async with self._lock:
            self._connections[client_id] = websocket
            self._viewports[client_id] = ViewportSubscription()
        await self.send_to(
            client_id,
            {
                "type": "connected",
                "client_id": client_id,
                "server_epoch": int(time.time()),
                "active_clients": self.client_count,
            },
        )

    async def disconnect(self, client_id: str) -> None:
        async with self._lock:
            self._connections.pop(client_id, None)
            self._viewports.pop(client_id, None)

    async def send_to(self, client_id: str, payload: dict[str, Any]) -> bool:
        ws = self._connections.get(client_id)
        if ws is None:
            return False
        try:
            await ws.send_json(payload)
            return True
        except Exception:
            await self.disconnect(client_id)
            return False

    async def broadcast(
        self,
        payload: dict[str, Any],
        *,
        exclude_client_id: str | None = None,
    ) -> int:
        sent = 0
        for cid in list(self._connections.keys()):
            if exclude_client_id is not None and cid == exclude_client_id:
                continue
            if await self.send_to(cid, payload):
                sent += 1
        return sent

    async def handle_message(self, client_id: str, raw: dict[str, Any]) -> None:
        msg_type = str(raw.get("type") or "").strip().lower()
        now_sec = int(time.time())

        if msg_type == "ping":
            await self.send_to(
                client_id,
                {
                    "type": "pong",
                    "ts": raw.get("ts"),
                    "server_epoch": now_sec,
                    "active_clients": self.client_count,
                },
            )
            return

        if msg_type == "subscribe_viewport":
            sub = ViewportSubscription(
                lat=float(raw.get("lat", 28.6129)),
                lng=float(raw.get("lng", 77.2295)),
                zoom=float(raw.get("zoom", 15.2)),
                bounds=raw.get("bounds") if isinstance(raw.get("bounds"), dict) else None,
                signal_ids=[str(s) for s in (raw.get("signal_ids") or [])][:60],
            )
            async with self._lock:
                self._viewports[client_id] = sub
                matching_hazards = [
                    h
                    for h in self._hazards
                    if _within_radius_or_bounds(
                        float(h["lat"]),
                        float(h["lng"]),
                        sub,
                    )
                ]
            await self.send_to(
                client_id,
                {
                    "type": "viewport_subscribed",
                    "server_epoch": now_sec,
                    "lat": sub.lat,
                    "lng": sub.lng,
                    "zoom": sub.zoom,
                    "hazards": matching_hazards,
                    "signals": _build_signal_sync_frames(sub.signal_ids, now_sec),
                },
            )
            return

        if msg_type == "signal_sync":
            signal_ids = [str(s) for s in (raw.get("signal_ids") or [])][:80]
            await self.send_to(
                client_id,
                {
                    "type": "signal_sync",
                    "server_epoch": now_sec,
                    "signals": _build_signal_sync_frames(signal_ids, now_sec),
                },
            )
            return

        if msg_type == "telemetry":
            lat = float(raw.get("lat", 0.0))
            lng = float(raw.get("lng", 0.0))
            speed_kmh = float(raw.get("speed_kmh", 0.0))
            await self.send_to(
                client_id,
                {
                    "type": "telemetry_ack",
                    "server_epoch": now_sec,
                    "speed_kmh": speed_kmh,
                },
            )
            if 0.0 < speed_kmh < 10.0:
                await self.broadcast(
                    {
                        "type": "traffic_delta",
                        "lat": lat,
                        "lng": lng,
                        "speed_kmh": speed_kmh,
                        "congestion": "heavy",
                        "server_epoch": now_sec,
                    },
                    exclude_client_id=client_id,
                )
            return

        if msg_type == "hazard_report":
            hazard = {
                "id": str(raw.get("id") or f"WS_HAZ_{now_sec}_{len(self._hazards)}"),
                "kind": str(raw.get("kind") or "closure"),
                "lat": float(raw.get("lat", 0.0)),
                "lng": float(raw.get("lng", 0.0)),
                "title": str(raw.get("title") or "Live Road Hazard"),
                "description": str(raw.get("description") or "Reported via live WebSocket."),
                "reported_epoch": now_sec,
            }
            async with self._lock:
                if not any(h["id"] == hazard["id"] for h in self._hazards):
                    self._hazards.append(hazard)
                    if len(self._hazards) > 100:
                        self._hazards.pop(0)
            await self.broadcast(
                {
                    "type": "hazard_broadcast",
                    "hazard": hazard,
                    "server_epoch": now_sec,
                }
            )


def _within_radius_or_bounds(lat: float, lng: float, sub: ViewportSubscription) -> bool:
    if sub.bounds:
        sw_lat = float(sub.bounds.get("sw_lat", -90.0))
        sw_lng = float(sub.bounds.get("sw_lng", -180.0))
        ne_lat = float(sub.bounds.get("ne_lat", 90.0))
        ne_lng = float(sub.bounds.get("ne_lng", 180.0))
        return sw_lat <= lat <= ne_lat and sw_lng <= lng <= ne_lng
    dlat = lat - sub.lat
    dlng = lng - sub.lng
    return math.hypot(dlat, dlng) <= 0.25


def _build_signal_sync_frames(signal_ids: list[str], now_sec: int) -> list[dict[str, Any]]:
    frames: list[dict[str, Any]] = []
    for sid in signal_ids:
        h = abs(hash(sid))
        cycle = 72
        offset = (now_sec + (h % cycle)) % cycle
        if offset < 28:
            state = "green"
            rem = 28 - offset
        elif offset < 32:
            state = "yellow"
            rem = 32 - offset
        else:
            state = "red"
            rem = cycle - offset
        frames.append(
            {
                "id": sid,
                "state": state,
                "remaining_seconds": max(1, rem),
                "server_epoch": now_sec,
            }
        )
    return frames
