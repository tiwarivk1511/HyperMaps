from __future__ import annotations

import json
import os
from typing import Any

from .models import BoundingBox, PoiCandidate

try:
    import asyncpg  # type: ignore
except ImportError:  # pragma: no cover - optional when running tests without PG
    asyncpg = None


STAGE1_RADIUS_SQL = """
SELECT
    id,
    name,
    category_id,
    ST_Y(coordinates::geometry) AS lat,
    ST_X(coordinates::geometry) AS lng,
    rating::float8 AS rating,
    review_count,
    is_open,
    metadata
FROM pois
WHERE category_id = $1
  AND ST_DWithin(
        coordinates,
        ST_SetSRID(ST_MakePoint($2, $3), 4326)::geography,
        $4
      )
LIMIT $5;
"""

STAGE1_BOUNDS_AND_RADIUS_SQL = """
SELECT
    id,
    name,
    category_id,
    ST_Y(coordinates::geometry) AS lat,
    ST_X(coordinates::geometry) AS lng,
    rating::float8 AS rating,
    review_count,
    is_open,
    metadata
FROM pois
WHERE category_id = $1
  AND (
        coordinates::geometry && ST_MakeEnvelope($2, $3, $4, $5, 4326)
        OR ST_DWithin(
            coordinates,
            ST_SetSRID(ST_MakePoint($6, $7), 4326)::geography,
            $8
        )
      )
LIMIT $9;
"""


class SpatialPoiRepository:
    """Async PostGIS repository executing Stage 1 spatial index candidate retrieval."""

    def __init__(self, dsn: str | None = None) -> None:
        self._dsn = dsn or os.getenv("DATABASE_URL")
        self._pool: Any = None

    async def connect(self) -> None:
        if self._dsn and asyncpg is not None and self._pool is None:
            self._pool = await asyncpg.create_pool(
                dsn=self._dsn,
                min_size=2,
                max_size=10,
                command_timeout=2.0,
            )

    async def close(self) -> None:
        if self._pool is not None:
            await self._pool.close()
            self._pool = None

    @property
    def is_connected(self) -> bool:
        return self._pool is not None

    async def fetch_candidates(
        self,
        *,
        category_id: str,
        lat: float,
        lng: float,
        radius_meters: int,
        bounds: BoundingBox | None = None,
        limit: int = 80,
    ) -> list[PoiCandidate]:
        if self._pool is None:
            return []

        async with self._pool.acquire() as conn:
            if bounds is not None:
                rows = await conn.fetch(
                    STAGE1_BOUNDS_AND_RADIUS_SQL,
                    category_id,
                    bounds.sw_lng,
                    bounds.sw_lat,
                    bounds.ne_lng,
                    bounds.ne_lat,
                    lng,
                    lat,
                    float(radius_meters),
                    limit,
                )
            else:
                rows = await conn.fetch(
                    STAGE1_RADIUS_SQL,
                    category_id,
                    lng,
                    lat,
                    float(radius_meters),
                    limit,
                )

        results: list[PoiCandidate] = []
        for row in rows:
            raw_meta = row["metadata"]
            if isinstance(raw_meta, str):
                metadata = json.loads(raw_meta)
            elif isinstance(raw_meta, dict):
                metadata = dict(raw_meta)
            else:
                metadata = {}

            results.append(
                PoiCandidate(
                    id=str(row["id"]),
                    name=str(row["name"]),
                    category_id=str(row["category_id"]),
                    lat=float(row["lat"]),
                    lng=float(row["lng"]),
                    rating=float(row["rating"]),
                    review_count=int(row["review_count"]),
                    is_open=bool(row["is_open"]),
                    metadata=metadata,
                )
            )
        return results
