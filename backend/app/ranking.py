from __future__ import annotations

import math
from datetime import datetime
from typing import Sequence

from .models import PoiCandidate, RankedPoiResponse, ScoreBreakdown

EARTH_RADIUS_METERS = 6_371_000.0


def haversine_distance_meters(lat1: float, lng1: float, lat2: float, lng2: float) -> float:
    """Great-circle distance between two WGS84 coordinates in meters."""
    phi1 = math.radians(lat1)
    phi2 = math.radians(lat2)
    d_phi = math.radians(lat2 - lat1)
    d_lambda = math.radians(lng2 - lng1)

    a = (
        math.sin(d_phi / 2.0) ** 2
        + math.cos(phi1) * math.cos(phi2) * (math.sin(d_lambda / 2.0) ** 2)
    )
    c = 2.0 * math.atan2(math.sqrt(a), math.sqrt(max(0.0, 1.0 - a)))
    return EARTH_RADIUS_METERS * c


def point_to_polyline_detour_meters(
    lat: float,
    lng: float,
    polyline: Sequence[tuple[float, float]],
) -> float:
    """
    Approximate round-trip route detour distance in meters (2x orthogonal projection
    distance onto the closest segment of an active route polyline).
    """
    if not polyline:
        return 0.0
    if len(polyline) == 1:
        return haversine_distance_meters(lat, lng, polyline[0][0], polyline[0][1]) * 2.0

    cos_lat = max(0.1, math.cos(math.radians(lat)))
    m_per_deg_lat = 111_320.0
    m_per_deg_lng = 111_320.0 * cos_lat

    px = (lng - polyline[0][1]) * m_per_deg_lng
    py = (lat - polyline[0][0]) * m_per_deg_lat

    best_dist_sq = float("inf")
    for idx in range(len(polyline) - 1):
        ax = (polyline[idx][1] - polyline[0][1]) * m_per_deg_lng
        ay = (polyline[idx][0] - polyline[0][0]) * m_per_deg_lat
        bx = (polyline[idx + 1][1] - polyline[0][1]) * m_per_deg_lng
        by = (polyline[idx + 1][0] - polyline[0][0]) * m_per_deg_lat

        abx = bx - ax
        aby = by - ay
        ab_len_sq = abx * abx + aby * aby
        if ab_len_sq < 1e-6:
            dx = px - ax
            dy = py - ay
        else:
            t = max(0.0, min(1.0, ((px - ax) * abx + (py - ay) * aby) / ab_len_sq))
            proj_x = ax + t * abx
            proj_y = ay + t * aby
            dx = px - proj_x
            dy = py - proj_y
        dist_sq = dx * dx + dy * dy
        if dist_sq < best_dist_sq:
            best_dist_sq = dist_sq

    return math.sqrt(best_dist_sq) * 2.0


def time_of_day_category_boost(category_id: str, hour: int, is_24_7: bool = False) -> float:
    """
    Returns a contextual relevance boost in [0.0, 0.16] based on local hour of day
    and POI category.
    """
    cat = category_id.lower()
    if cat in ("restaurant", "rest_area"):
        if 7 <= hour <= 10 or 12 <= hour <= 15 or 19 <= hour <= 22:
            return 0.15
        return 0.04
    if cat in ("transit_hub", "parking"):
        if 7 <= hour <= 10 or 17 <= hour <= 21:
            return 0.15
        if 6 <= hour <= 22:
            return 0.08
        return 0.02
    if cat == "hospital":
        if hour >= 21 or hour <= 6:
            return 0.16  # Elevated urgency for late-night care
        return 0.09
    if cat in ("gas_station", "charging_station"):
        if is_24_7 and (hour >= 22 or hour <= 5):
            return 0.15
        if 6 <= hour <= 22:
            return 0.12
        return 0.05
    if cat == "attraction":
        if 9 <= hour <= 19:
            return 0.15
        if 20 <= hour <= 21:
            return 0.08
        return 0.0
    return 0.06


def compute_poi_score(
    poi: PoiCandidate,
    anchor_lat: float,
    anchor_lng: float,
    effective_radius_meters: float,
    *,
    route_polyline: Sequence[tuple[float, float]] | None = None,
    hour: int | None = None,
) -> ScoreBreakdown:
    """
    Stage 2 Multi-Factor Ranking Algorithm:
      - 50% Distance Score: Inverse normalized Haversine (or route-detour blend if polyline given)
      - 30% Prominence Score: Bayesian average rating + log10(review_count)
      - 20% Availability/Context Boost: Open/closed penalty + time-of-day category relevance
    """
    local_hour = datetime.now().hour if hour is None else (hour % 24)
    anchor_dist = haversine_distance_meters(anchor_lat, anchor_lng, poi.lat, poi.lng)

    detour_meters: float | None = None
    effective_dist = anchor_dist
    if route_polyline and len(route_polyline) >= 2:
        detour_meters = point_to_polyline_detour_meters(poi.lat, poi.lng, route_polyline)
        # Active navigation prioritizes low detour off the route corridor
        effective_dist = 0.70 * detour_meters + 0.30 * anchor_dist

    # 1. Distance Score (50% weight)
    d0 = max(800.0, effective_radius_meters * 0.35)
    distance_score = max(0.0, min(1.0, 1.0 / (1.0 + (effective_dist / d0) ** 2)))

    # 2. Prominence Score (30% weight)
    c_confidence = 10.0
    m_prior_mean = 4.0
    v_reviews = float(max(0, poi.review_count))
    r_rating = max(1.0, min(5.0, float(poi.rating)))

    bayesian_rating = (r_rating * v_reviews + m_prior_mean * c_confidence) / (
        v_reviews + c_confidence
    )
    bayesian_norm = max(0.0, min(1.0, bayesian_rating / 5.0))
    review_vol_log10 = max(0.0, min(1.0, math.log10(1.0 + v_reviews) / 3.0))
    prominence_score = max(0.0, min(1.0, 0.60 * bayesian_norm + 0.40 * review_vol_log10))

    # 3. Availability & Time-of-Day Context Score (20% weight)
    open_hours_str = str(poi.metadata.get("opening_hours", "")).lower()
    is_24_7 = "24/7" in open_hours_str or "24 hours" in open_hours_str
    avail_base = 0.76 if poi.is_open else 0.15
    if poi.is_open and is_24_7:
        avail_base += 0.08

    tod_boost = time_of_day_category_boost(poi.category_id, local_hour, is_24_7=is_24_7)
    if not poi.is_open:
        tod_boost *= 0.25

    tags_text = (
        f"{poi.name} {poi.metadata.get('specialty', '')} "
        f"{' '.join(map(str, poi.metadata.get('amenities', [])))}"
    ).lower()
    infra_boost = 0.0
    if poi.category_id == "charging_station" and any(
        k in tags_text for k in ("fast", "ccs", "dc", "supercharger")
    ):
        infra_boost = 0.08
    elif poi.category_id == "hospital" and any(
        k in tags_text for k in ("emergency", "trauma", "24/7")
    ):
        infra_boost = 0.08

    availability_score = max(0.0, min(1.0, avail_base + tod_boost + infra_boost))

    total = 0.50 * distance_score + 0.30 * prominence_score + 0.20 * availability_score
    return ScoreBreakdown(
        total_score=round(total, 5),
        distance_score=round(distance_score, 5),
        prominence_score=round(prominence_score, 5),
        availability_score=round(availability_score, 5),
        distance_meters=round(anchor_dist, 1),
        detour_meters=round(detour_meters, 1) if detour_meters is not None else None,
    )


def rank_candidates(
    candidates: Sequence[PoiCandidate],
    anchor_lat: float,
    anchor_lng: float,
    effective_radius_meters: float,
    *,
    route_polyline: Sequence[tuple[float, float]] | None = None,
    hour: int | None = None,
) -> list[RankedPoiResponse]:
    scored: list[RankedPoiResponse] = []
    for poi in candidates:
        breakdown = compute_poi_score(
            poi,
            anchor_lat,
            anchor_lng,
            effective_radius_meters,
            route_polyline=route_polyline,
            hour=hour,
        )
        scored.append(
            RankedPoiResponse(
                **poi.model_dump(),
                rank_score=breakdown.total_score,
                score_breakdown=breakdown,
            )
        )
    scored.sort(key=lambda item: item.rank_score, reverse=True)
    return scored
