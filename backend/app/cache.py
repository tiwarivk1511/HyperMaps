from __future__ import annotations

import time
from collections import OrderedDict
from threading import RLock
from typing import Generic, TypeVar

T = TypeVar("T")

_BASE32 = "0123456789bcdefghjkmnpqrstuvwxyz"


def encode_geohash(lat: float, lng: float, precision: int = 6) -> str:
    """Encodes lat/lng into a Base32 geohash grid cell (precision 6 ≈ 1.2km x 0.6km)."""
    min_lat, max_lat = -90.0, 90.0
    min_lng, max_lng = -180.0, 180.0
    is_even = True
    bit = 0
    ch = 0
    out: list[str] = []

    while len(out) < precision:
        if is_even:
            mid = (min_lng + max_lng) / 2.0
            if lng >= mid:
                ch |= 1 << (4 - bit)
                min_lng = mid
            else:
                max_lng = mid
        else:
            mid = (min_lat + max_lat) / 2.0
            if lat >= mid:
                ch |= 1 << (4 - bit)
                min_lat = mid
            else:
                max_lat = mid

        is_even = not is_even
        if bit < 4:
            bit += 1
        else:
            out.append(_BASE32[ch])
            bit = 0
            ch = 0

    return "".join(out)


class GeohashTTLCache(Generic[T]):
    """
    Thread-safe geohash grid-cell LRU cache with 5-minute default TTL.
    Prevents redundant PostGIS queries when users pan slightly within the same cell.
    """

    def __init__(self, ttl_seconds: float = 300.0, max_entries: int = 2048) -> None:
        self.ttl_seconds = ttl_seconds
        self.max_entries = max_entries
        self._store: OrderedDict[str, tuple[float, T]] = OrderedDict()
        self._lock = RLock()

    def make_key(
        self,
        *,
        geohash_cell: str,
        category_id: str,
        radius_meters: int,
        bounds_key: str = "",
        route_key: str = "",
        hour_bucket: int = 0,
    ) -> str:
        radius_bucket = max(500, ((radius_meters + 250) // 500) * 500)
        return (
            f"{geohash_cell}|{category_id}|{radius_bucket}|"
            f"{bounds_key}|{route_key}|{hour_bucket}"
        )

    def get(self, key: str) -> T | None:
        now = time.monotonic()
        with self._lock:
            entry = self._store.get(key)
            if entry is None:
                return None
            expires_at, value = entry
            if now >= expires_at:
                del self._store[key]
                return None
            self._store.move_to_end(key)
            return value

    def set(self, key: str, value: T) -> None:
        expires_at = time.monotonic() + self.ttl_seconds
        with self._lock:
            self._store[key] = (expires_at, value)
            self._store.move_to_end(key)
            while len(self._store) > self.max_entries:
                self._store.popitem(last=False)

    def clear(self) -> None:
        with self._lock:
            self._store.clear()
