import json
import sys
import unittest
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Tools"))
from build_offline_map import translate

def feature(kind, coords, props):
    return {"type":"Feature", "geometry":{"type":kind,"coordinates":coords}, "properties":props}

class OfflinePackageTests(unittest.TestCase):
    def convert(self, features, license_url="https://example.org/license"):
        return json.loads(translate({"type":"FeatureCollection","features":features}, "Synthetic test area", "Test geometry only", license_url))
    def test_road_and_park(self):
        data = self.convert([
            feature("LineString", [[12,34],[12.01,34.02]], {"highway":"residential"}),
            feature("Polygon", [[[12,34],[12.01,34],[12.01,34.02],[12,34]]], {"leisure":"park"})
        ])
        self.assertEqual(data["schemaVersion"],1)
        self.assertEqual([p["kind"] for p in data["paths"]], ["road","park"])
        self.assertEqual(data["attribution"],"Test geometry only")
    def test_multi(self):
        data = self.convert([feature("MultiLineString", [[[12,34],[12.01,34]],[[12,34],[12,34.01]]], {"highway":"footway"})])
        self.assertEqual([p["kind"] for p in data["paths"]], ["trail","trail"])
    def test_bounds(self):
        with self.assertRaises(ValueError):
            self.convert([feature("LineString", [[-179,34],[179,34]], {"highway":"residential"})])
    def test_reject_insecure_license(self):
        with self.assertRaises(ValueError):
            self.convert([feature("LineString", [[12,34],[12.01,34]], {"highway":"residential"})], "http://example.org/license")
    def test_reject_nonfinite(self):
        with self.assertRaises(ValueError):
            self.convert([feature("LineString", [[12,34],[float("nan"),34]], {"highway":"residential"})])
    def test_skip_unsupported_and_polygon_holes(self):
        with self.assertRaises(ValueError):
            self.convert([feature("Point",[12,34],{}),feature("Polygon",[[[12,34],[12.01,34],[12,34.01],[12,34]],[[12,34],[12.001,34],[12.002,34],[12,34]]],{"building":"yes"})])

if __name__ == "__main__":
    unittest.main()
