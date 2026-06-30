"""
CTA Bus Tracker API v2 client.
Docs: https://www.transitchicago.com/assets/1/6/cta_Bus_Tracker_API_Developer_Guide_and_Documentation.pdf
Base: https://www.ctabustracker.com/bustime/api/v2/
All responses requested as JSON; CTA wraps payloads in {"bustime-response": {...}}.
Timestamps are America/Chicago local with no tz suffix; we localize on parse.
"""
from __future__ import annotations
import os
from datetime import datetime
from zoneinfo import ZoneInfo
import requests

CHI = ZoneInfo("America/Chicago")
BASE = "https://www.ctabustracker.com/bustime/api/v2"


def _parse_ts(s: str) -> datetime | None:
    """CTA formats: 'YYYYMMDD HH:MM' (vehicles/predictions) -> tz-aware UTC-able."""
    if not s:
        return None
    for fmt in ("%Y%m%d %H:%M:%S", "%Y%m%d %H:%M"):
        try:
            return datetime.strptime(s, fmt).replace(tzinfo=CHI)
        except ValueError:
            continue
    return None


class CTAClient:
    def __init__(self, api_key: str | None = None, timeout: int = 20):
        self.key = api_key or os.environ["CTA_API_KEY"]
        self.timeout = timeout
        self.session = requests.Session()

    def _get(self, method: str, **params) -> tuple[int, dict]:
        params.update({"key": self.key, "format": "json"})
        resp = self.session.get(f"{BASE}/{method}", params=params, timeout=self.timeout)
        try:
            body = resp.json().get("bustime-response", {})
        except ValueError:
            body = {"error": [{"msg": "non-json response"}]}
        return resp.status_code, body

    def get_routes(self) -> list[str]:
        _, body = self._get("getroutes")
        return [r["rt"] for r in body.get("routes", [])]

    def get_vehicles(self, routes: list[str]) -> tuple[int, list[dict]]:
        """getvehicles accepts up to 10 routes per call; caller should chunk."""
        status, body = self._get("getvehicles", rt=",".join(routes))
        out = []
        for v in body.get("vehicle", []):
            out.append({
                "vid": v.get("vid"),
                "tmstmp": _parse_ts(v.get("tmstmp")),
                "lat": float(v["lat"]) if v.get("lat") else None,
                "lon": float(v["lon"]) if v.get("lon") else None,
                "heading": int(v["hdg"]) if v.get("hdg") else None,
                "route_id": v.get("rt"),
                "pattern_id": int(v["pid"]) if v.get("pid") else None,
                "pattern_dist": float(v["pdist"]) if v.get("pdist") else None,
                "destination": v.get("des"),
                "delayed": bool(v.get("dly")),
                "trip_id": v.get("tatripid"),
                "block_id": v.get("tablockid"),
                "zone": v.get("zone") or None,
            })
        return status, out

    def get_predictions(self, routes: list[str]) -> tuple[int, list[dict]]:
        status, body = self._get("getpredictions", rt=",".join(routes), top=200)
        out = []
        for p in body.get("prd", []):
            out.append({
                "stop_id": p.get("stpid"),
                "stop_name": p.get("stpnm"),
                "vid": p.get("vid"),
                "route_id": p.get("rt"),
                "destination": p.get("des"),
                "prediction_type": p.get("typ"),
                "predicted_time": _parse_ts(p.get("prdtm")),
                "generated_at": _parse_ts(p.get("tmstmp")),
                "countdown": p.get("prdctdn"),
                "trip_id": p.get("tatripid"),
                "delayed": bool(p.get("dly")),
            })
        return status, out
