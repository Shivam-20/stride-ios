#!/usr/bin/env python3
"""Convert a *licensed*, user-provided GeoJSON FeatureCollection to Stride v1.

No network requests. Caller is responsible for the right to redistribute the
source, its attribution and any upstream license obligations.
"""
import argparse
import json
import math
from pathlib import Path
from urllib.parse import urlsplit

BYTE_LIMIT = 8 * 1024 * 1024
PATH_LIMIT = 5000
POINT_LIMIT = 100_000

def valid_https(url):
    try:
        u = urlsplit(url)
        return len(url) <= 2048 and u.scheme.lower() == "https" and bool(u.hostname) and u.username is None and u.password is None
    except ValueError:
        return False

def translate(collection, name, attribution, license_url):
    if not isinstance(collection, dict) or collection.get("type") != "FeatureCollection" or not isinstance(collection.get("features"), list):
        raise ValueError("Expected a GeoJSON FeatureCollection")
    if not name.strip() or len(name) > 100 or not attribution.strip() or len(attribution) > 300 or not valid_https(license_url):
        raise ValueError("Name, attribution and HTTPS license URL are required")
    paths = []
    points = 0
    bounds = [math.inf, math.inf, -math.inf, -math.inf]
    def add(kind, line):
        nonlocal points
        area = kind in {"park", "building", "waterArea"}
        if not isinstance(line, list) or len(line) < (4 if area else 2):
            raise ValueError("Invalid geometry")
        result = []
        for p in line:
            if not isinstance(p, list) or len(p) < 2 or any(isinstance(v, bool) or not isinstance(v, (int, float)) or not math.isfinite(v) for v in p[:2]):
                raise ValueError("Invalid position")
            x,y = p[:2]
            if not -180 <= x <= 180 or not -85 <= y <= 85:
                raise ValueError("Position out of range")
            bounds[0] = min(bounds[0], x)
            bounds[1] = min(bounds[1], y)
            bounds[2] = max(bounds[2], x)
            bounds[3] = max(bounds[3], y)
            result.append([x, y])
        if area and result[0] != result[-1]:
            raise ValueError("Polygon is not closed")
        points += len(result)
        paths.append({"kind":kind, "coordinates":result})
        if points > POINT_LIMIT or len(paths) > PATH_LIMIT:
            raise ValueError("Area exceeds geometry limit; split into smaller regions")
    for feature in collection["features"]:
        if not isinstance(feature, dict):
            raise ValueError("Invalid feature")
        g = feature.get("geometry") or {}
        props = feature.get("properties") or {}
        if not isinstance(g, dict) or not isinstance(props, dict):
            raise ValueError("Invalid geometry or properties")
        t, c = g.get("type"), g.get("coordinates")
        tag = props.get("stride_kind")
        if t in ("LineString", "MultiLineString"):
            kind = tag if tag in ("road", "trail", "water") else "water" if props.get("waterway") else "trail" if props.get("highway") in ("path", "footway", "track", "steps", "pedestrian") else "road" if props.get("highway") else None
            if kind:
                for line in ([c] if t == "LineString" else c):
                    add(kind, line)
        elif t in ("Polygon","MultiPolygon"):
            kind = tag if tag in ("park","building","waterArea") else "building" if props.get("building") not in (None, "", "no", False) else "waterArea" if props.get("natural") == "water" else "park" if props.get("leisure") == "park" or props.get("landuse") in ("grass","forest","recreation_ground") else None
            if kind:
                # Version 1 draws exterior rings. Skip polygons with inner rings
                # rather than draw holes inaccurately.
                for polygon in ([c] if t == "Polygon" else c):
                    if len(polygon) == 1:
                        add(kind, polygon[0])
    if not paths or bounds[2] - bounds[0] > 10 or bounds[3] - bounds[1] > 10 or bounds[:2] == bounds[2:]:
        raise ValueError("Empty, degenerate or too-wide area")
    package = {"schemaVersion":1, "name":name, "attribution":attribution, "licenseURL":license_url, "paths":paths}
    data = json.dumps(package, ensure_ascii=False, allow_nan=False, separators=(",", ":")).encode()
    if len(data) > BYTE_LIMIT:
        raise ValueError("Package exceeds 8 MB")
    return data

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("input", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--name", required=True)
    parser.add_argument("--attribution", required=True)
    parser.add_argument("--license-url", required=True)
    args = parser.parse_args()
    # Source file needn't be a compact vector package, but avoid unbounded input.
    if args.input.stat().st_size > 64 * 1024 * 1024:
        parser.error("Input too large; crop the source first")
    try:
        result = translate(json.loads(args.input.read_text()), args.name, args.attribution, args.license_url)
    except (ValueError, TypeError, KeyError, IndexError) as e:
        parser.error(str(e))
    args.output.write_bytes(result)
    print(f"Saved {len(result):,} bytes to {args.output}")

if __name__ == "__main__":
    main()
