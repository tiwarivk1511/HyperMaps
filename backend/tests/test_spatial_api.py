import sys
import unittest
from pathlib import Path
from unittest.mock import AsyncMock, patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from fastapi.testclient import TestClient

from app.cache import GeohashTTLCache, encode_geohash
from app.main import app, cache, repository
from app.models import PoiCandidate
from app.ranking import compute_poi_score, rank_candidates


class SpatialApiTests(unittest.TestCase):
    def setUp(self) -> None:
        cache.clear()

    def test_bayesian_prominence_beats_single_five_star(self) -> None:
        one_review_five_star = PoiCandidate(
            id="p1",
            name="New Cafe",
            category_id="restaurant",
            lat=28.6135,
            lng=77.2300,
            rating=5.0,
            review_count=1,
            is_open=True,
        )
        established_spot = PoiCandidate(
            id="p2",
            name="Established Bistro",
            category_id="restaurant",
            lat=28.6135,
            lng=77.2300,
            rating=4.6,
            review_count=500,
            is_open=True,
        )
        ranked = rank_candidates(
            [one_review_five_star, established_spot],
            anchor_lat=28.6129,
            anchor_lng=77.2295,
            effective_radius_meters=5000.0,
            hour=13,
        )
        self.assertEqual(ranked[0].id, "p2")
        self.assertGreater(
            ranked[0].score_breakdown.prominence_score,
            ranked[1].score_breakdown.prominence_score,
        )

    def test_closed_penalty_and_route_detour_ranking(self) -> None:
        closed_near = PoiCandidate(
            id="c1",
            name="Closed Fuel",
            category_id="gas_station",
            lat=28.6132,
            lng=77.2298,
            rating=4.6,
            review_count=200,
            is_open=False,
        )
        open_near = PoiCandidate(
            id="c2",
            name="Open Fuel",
            category_id="gas_station",
            lat=28.6134,
            lng=77.2299,
            rating=4.6,
            review_count=200,
            is_open=True,
        )
        ranked = rank_candidates(
            [closed_near, open_near],
            anchor_lat=28.6129,
            anchor_lng=77.2295,
            effective_radius_meters=5000.0,
            hour=10,
        )
        self.assertEqual(ranked[0].id, "c2")
        self.assertGreater(
            ranked[0].score_breakdown.availability_score,
            ranked[1].score_breakdown.availability_score,
        )

        route = [(28.6100, 77.2200), (28.6100, 77.2500)]
        on_route = PoiCandidate(
            id="r1",
            name="On Route Charger",
            category_id="charging_station",
            lat=28.6102,
            lng=77.2400,
            rating=4.5,
            review_count=120,
            is_open=True,
        )
        off_route = PoiCandidate(
            id="r2",
            name="Off Route Charger",
            category_id="charging_station",
            lat=28.6280,
            lng=77.2250,
            rating=4.5,
            review_count=120,
            is_open=True,
        )
        s_on = compute_poi_score(
            on_route, 28.6100, 77.2250, 5000.0, route_polyline=route, hour=10
        )
        s_off = compute_poi_score(
            off_route, 28.6100, 77.2250, 5000.0, route_polyline=route, hour=10
        )
        self.assertIsNotNone(s_on.detour_meters)
        self.assertLess(s_on.detour_meters, s_off.detour_meters)
        self.assertGreater(s_on.distance_score, s_off.distance_score)

    def test_geohash_cache_hit_within_cell(self) -> None:
        gh1 = encode_geohash(28.6129, 77.2295, precision=6)
        gh2 = encode_geohash(28.6130, 77.2296, precision=6)
        self.assertEqual(gh1, gh2)

        ttl_cache = GeohashTTLCache[str](ttl_seconds=300.0)
        k = ttl_cache.make_key(
            geohash_cell=gh1,
            category_id="restaurant",
            radius_meters=5000,
            hour_bucket=13,
        )
        ttl_cache.set(k, "cached_payload")
        self.assertEqual(ttl_cache.get(k), "cached_payload")

    def test_nearby_endpoint_with_bounds_and_cache_hit(self) -> None:
        fake_candidates = [
            PoiCandidate(
                id="london_fuel_1",
                name="Shell Central London",
                category_id="gas_station",
                lat=51.5076,
                lng=-0.1279,
                rating=4.7,
                review_count=410,
                is_open=True,
                metadata={"opening_hours": "24/7"},
            ),
            PoiCandidate(
                id="london_fuel_2",
                name="BP Closed Station",
                category_id="gas_station",
                lat=51.5075,
                lng=-0.1278,
                rating=4.9,
                review_count=5,
                is_open=False,
            ),
        ]
        with patch.object(
            repository,
            "fetch_candidates",
            new=AsyncMock(return_value=fake_candidates),
        ) as mock_fetch:
            with TestClient(app) as client:
                r1 = client.get(
                    "/api/v1/places/nearby",
                    params={
                        "lat": 51.5074,
                        "lng": -0.1278,
                        "category": "fuel",
                        "radius": 5000,
                        "bounds": "51.49,-0.15,51.53,-0.10",
                        "hour": 14,
                    },
                )
                self.assertEqual(r1.status_code, 200)
                body1 = r1.json()
                self.assertFalse(body1["cache_hit"])
                self.assertEqual(body1["source"], "postgis")
                self.assertEqual(body1["places"][0]["id"], "london_fuel_1")

                # Second call inside same geohash cell hits 5-minute TTL cache
                r2 = client.get(
                    "/api/v1/places/nearby",
                    params={
                        "lat": 51.5075,
                        "lng": -0.1277,
                        "category": "fuel",
                        "radius": 5000,
                        "bounds": "51.49,-0.15,51.53,-0.10",
                        "hour": 14,
                    },
                )
                self.assertEqual(r2.status_code, 200)
                body2 = r2.json()
                self.assertTrue(body2["cache_hit"])
                self.assertEqual(mock_fetch.await_count, 1)

    def test_live_websocket_handshake_sync_and_hazard_broadcast(self) -> None:
        with TestClient(app) as client:
            with client.websocket_connect("/ws/live?client_id=test_driver_1") as ws1:
                hello = ws1.receive_json()
                self.assertEqual(hello["type"], "connected")
                self.assertEqual(hello["client_id"], "test_driver_1")

                ws1.send_json({"type": "ping", "ts": 12345})
                pong = ws1.receive_json()
                self.assertEqual(pong["type"], "pong")
                self.assertEqual(pong["ts"], 12345)

                ws1.send_json(
                    {
                        "type": "subscribe_viewport",
                        "lat": 28.6130,
                        "lng": 77.2295,
                        "zoom": 15.5,
                        "signal_ids": ["SIG_101", "SIG_102"],
                    }
                )
                sub = ws1.receive_json()
                self.assertEqual(sub["type"], "viewport_subscribed")
                self.assertEqual(len(sub["signals"]), 2)
                self.assertIn(sub["signals"][0]["state"], {"green", "yellow", "red"})

                ws1.send_json(
                    {
                        "type": "hazard_report",
                        "id": "HAZ_WS_1",
                        "kind": "roadwork",
                        "lat": 28.6135,
                        "lng": 77.2301,
                        "title": "Metro Pillar Work",
                        "description": "Left lane barricaded",
                    }
                )
                haz = ws1.receive_json()
                self.assertEqual(haz["type"], "hazard_broadcast")
                self.assertEqual(haz["hazard"]["id"], "HAZ_WS_1")

            status = client.get("/api/v1/live/status")
            self.assertEqual(status.status_code, 200)
            self.assertGreaterEqual(status.json()["active_hazards"], 1)


if __name__ == "__main__":
    unittest.main()
