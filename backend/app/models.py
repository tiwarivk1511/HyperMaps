from __future__ import annotations

from typing import Any, Literal
from pydantic import BaseModel, Field

CategoryId = Literal[
    "gas_station",
    "charging_station",
    "restaurant",
    "hospital",
    "transit_hub",
    "parking",
    "attraction",
    "rest_area",
]


class BoundingBox(BaseModel):
    sw_lat: float = Field(..., ge=-90.0, le=90.0)
    sw_lng: float = Field(..., ge=-180.0, le=180.0)
    ne_lat: float = Field(..., ge=-90.0, le=90.0)
    ne_lng: float = Field(..., ge=-180.0, le=180.0)


class ScoreBreakdown(BaseModel):
    total_score: float
    distance_score: float
    prominence_score: float
    availability_score: float
    distance_meters: float
    detour_meters: float | None = None


class PoiCandidate(BaseModel):
    id: str
    name: str
    category_id: str
    lat: float
    lng: float
    rating: float = 4.0
    review_count: int = 0
    is_open: bool = True
    metadata: dict[str, Any] = Field(default_factory=dict)


class RankedPoiResponse(PoiCandidate):
    rank_score: float
    score_breakdown: ScoreBreakdown


class NearbyPlacesResponse(BaseModel):
    lat: float
    lng: float
    category: str
    radius_meters: int
    geohash_cell: str
    cache_hit: bool
    source: str
    query_time_ms: float
    count: int
    places: list[RankedPoiResponse]
