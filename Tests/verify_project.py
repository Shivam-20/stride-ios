"""Portable static validation. Does not replace an Xcode build."""
from pathlib import Path
import json
import plistlib
import re
import struct
import xml.etree.ElementTree as ET

root = Path(__file__).resolve().parents[1]
app = root / "Stride"
project = root / "Stride.xcodeproj" / "project.pbxproj"
text = project.read_text()
# IDs in the source must resolve to exactly one declared object.
ids = re.findall(r"\b[A-F][A-F0-9]{23}\b", text)
defs = re.findall(r"(?m)^\s*([A-F][A-F0-9]{23})\s*=\s*\{", text)
assert len(defs) == len(set(defs)), "Duplicate project object IDs"
assert set(ids) <= set(defs), "Dangling PBX references"
source_files = sorted(p.name for p in app.rglob("*.swift"))
assert len(source_files) == len(set(source_files))
for name in source_files:
    assert re.search(r"\bpath\s*=\s*" + re.escape(name) + r";", text), f"Missing source: {name}"
refs = re.findall(r"isa\s*=\s*PBXFileReference;\s*lastKnownFileType\s*=\s*sourcecode.swift;\s*path\s*=\s*(\S+);", text)
assert sorted(refs) == source_files
assert "IPHONEOS_DEPLOYMENT_TARGET = 17.0" in text
assert "INFOPLIST_FILE = Stride/Info.plist" in text
assert "ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon" in text
assert "MARKETING_VERSION = 2.0" in text

with (app / "Info.plist").open("rb") as f:
    info = plistlib.load(f)
assert info["NSMotionUsageDescription"]
assert info["NSLocationWhenInUseUsageDescription"]
assert "location" in info["UIBackgroundModes"]
assert info["CFBundleIdentifier"] == "$(PRODUCT_BUNDLE_IDENTIFIER)"
with (app / "PrivacyInfo.xcprivacy").open("rb") as f:
    privacy = plistlib.load(f)
assert privacy["NSPrivacyTracking"] is False
assert any(x["NSPrivacyAccessedAPIType"] == "NSPrivacyAccessedAPICategoryUserDefaults"
           for x in privacy["NSPrivacyAccessedAPITypes"])
for asset in (app / "Assets.xcassets").rglob("Contents.json"):
    json.loads(asset.read_text())
icon_path = app / "Assets.xcassets" / "AppIcon.appiconset" / "AppIcon.png"
with icon_path.open("rb") as f:
    assert f.read(8) == b"\x89PNG\r\n\x1a\n"
    f.read(4)
    assert f.read(4) == b"IHDR"
    assert struct.unpack(">II", f.read(8)) == (1024, 1024)
    depth, color = struct.unpack("BB", f.read(2))
    assert depth == 8 and color == 2, "App icon should be opaque RGB"

scheme = ET.parse(root / "Stride.xcodeproj/xcshareddata/xcschemes/Stride.xcscheme")
for reference in scheme.findall(".//BuildableReference"):
    assert reference.get("BlueprintIdentifier") in defs
    assert reference.get("BuildableName") == "Stride.app"

# Ensure new entry points are routed through the shipped files. These verify structure, not Swift behavior.
tracker=(app / "Services/WalkTracker.swift").read_text()
history=(app / "Views/HistoryView.swift").read_text()
models=(app / "Models/ActivityModels.swift").read_text()
assert "unfinished-v1.json" in tracker and "func recoverDraft()" in tracker and "func reconcile(with store:" in tracker
assert "case week, month, all" in models and "enum GPXExport" in models and "altitudeMeters: Double?" in models
assert "RouteShareSheet" in history and "Chart(dayTotals)" in history and "GPXExport.write(workout)" in history
assert "saveCheckpoint(force: true)" in (app / "StrideApp.swift").read_text()
assert "average speed" in history.lower() and "elevation gain" in history.lower()
assert "enum ActivityKind" in models and "static func splits(" in models
assert "case .autoPaused:" in tracker and "func evaluateMotion(" in tracker and "keepGPS: true" in tracker
settings=(app / "Views/SettingsView.swift").read_text()
assert "UNCalendarNotificationTrigger" in settings and "removePendingNotificationRequests" in settings
assert "Best efforts in this selection" in history and "Distance splits" in history
membership=(app / "Services/MembershipStore.swift").read_text()
archive=(app / "Services/WorkoutStore.swift").read_text()
plans=(app / "Views/PlansView.swift").read_text()
backend=(root / "CloudServer/src/server.mjs").read_text()
assert "Transaction.currentEntitlements" in membership and "appAccountToken(account)" in membership
assert "guard cloudActive" in membership and "func enableCloud()" in membership
assert "isExcludedFromBackup = true" in archive and "deletedWorkoutIDs" in archive
assert "Buy Premium" in plans and "Continue offline" in plans and "Restore purchases" in plans
assert "verifyAndDecodeTransaction" in backend and "getAllSubscriptionStatuses" in backend
for key in ("StrideCloudAPIURL", "StrideMonthlyProductID", "StrideAnnualProductID", "StridePrivacyPolicyURL", "StrideTermsURL"):
    assert key in info and info[key] == "", f"Unexpected deployment setting: {key}"
assert not any("import CloudKit" in p.read_text() for p in app.rglob("*.swift"))
print(f"PASS: {len(source_files)} Swift files, {len(defs)} project objects, plist, privacy manifest, scheme, and icon.")
print("NOTE: This is static validation, not compilation or an iPhone test.")
