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
source_files = sorted(p.name for folder in (app, root / "StrideWidgets", root / "StrideWatch") for p in folder.rglob("*.swift"))
assert len(source_files) == len(set(source_files))
for name in source_files:
    assert re.search(r"\bpath\s*=\s*" + re.escape(name) + r";", text), f"Missing source: {name}"
refs = re.findall(r"isa\s*=\s*PBXFileReference;\s*lastKnownFileType\s*=\s*sourcecode.swift;\s*path\s*=\s*(\S+);", text)
assert sorted(refs) == source_files
# A file reference alone is insufficient: every app Swift source must be in
# the iOS compile phase, and every companion source must be in its own phase.
swift_ref_by_id = dict(re.findall(r"(?m)^\s*([A-F][A-F0-9]{23}) = \{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = (\S+);", text))
build_to_ref = dict(re.findall(r"(?m)^\s*([A-F][A-F0-9]{23}) = \{isa = PBXBuildFile; fileRef = ([A-F][A-F0-9]{23});", text))
for phase_id, folder in (("C10000000000000000000002", app), ("C10000000000000000000004", root / "StrideWidgets"), ("C10000000000000000000007", root / "StrideWatch")):
    phase = re.search(rf"{phase_id} = \{{isa = PBXSourcesBuildPhase;[^\n]*files = \((.*?)\);", text, re.S)
    assert phase, f"Missing compile phase: {folder}"
    built = {swift_ref_by_id[build_to_ref[entry]] for entry in re.findall(r"[A-F][A-F0-9]{23}", phase.group(1)) if build_to_ref.get(entry) in swift_ref_by_id}
    expected = {p.name for p in folder.rglob("*.swift")}
    assert expected <= built, f"Missing compiled sources for {folder}: {expected-built}"
assert "IPHONEOS_DEPLOYMENT_TARGET = 17.0" in text
assert "INFOPLIST_FILE = Stride/Info.plist" in text
assert "ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon" in text
assert text.count("MARKETING_VERSION = 2.4") == 6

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
# New engagement and companion targets are embedded and share the same group ID.
assert info["NSSupportsLiveActivities"] is True
assert info["StrideAppGroupIdentifier"] == "$(STRIDE_APP_GROUP_ID)"
widget_info = plistlib.loads((root / "StrideWidgets/Info.plist").read_bytes())
watch_info = plistlib.loads((root / "StrideWatch/Info.plist").read_bytes())
assert widget_info["NSExtension"]["NSExtensionPointIdentifier"] == "com.apple.widgetkit-extension"
assert widget_info["StrideAppGroupIdentifier"] == info["StrideAppGroupIdentifier"]
assert watch_info["WKCompanionAppBundleIdentifier"] == "$(STRIDE_BASE_BUNDLE_ID)"
assert watch_info["WKApplication"] is True
for name in ("Stride/Stride.entitlements", "StrideWidgets/StrideWidgets.entitlements"):
    entitlements=plistlib.loads((root / name).read_bytes())
    assert entitlements["com.apple.security.application-groups"] == ["$(STRIDE_APP_GROUP_ID)"]
assert "Embed App Extensions" in text and "Embed Watch Content" in text
assert "WATCHOS_DEPLOYMENT_TARGET = 10.0" in text
assert "StrideWidgets/Info.plist" in text and "StrideWatch/Info.plist" in text
assert "A10000000000000000000013," in text and "A10000000000000000000019," in text
for folder in ("StrideWatch", "StrideWidgets"):
    assert plistlib.loads((root / folder / "PrivacyInfo.xcprivacy").read_bytes())["NSPrivacyTracking"] is False
assert (root / "StrideWatch/Assets.xcassets/AppIcon.appiconset/AppIcon.png").read_bytes() == icon_path.read_bytes()
for asset in (root / "StrideWatch/Assets.xcassets").rglob("Contents.json"):
    json.loads(asset.read_text())
engagement=(app / "Views/EngagementViews.swift").read_text()
companion=(app / "Services/DeviceCompanionStore.swift").read_text()
groups=(root / "CloudServer/src/groups.mjs").read_text()
assert all(f"struct {name}" in engagement for name in ("ExploreView", "ChallengesView", "InsightsView", "RouteReplayView"))
assert "SystemLanguageModel.default.availability" in engagement
assert "func groupCommand" in membership and "requiresPremium(command.action)" in backend
assert "confirmShare!==true" in groups and "invite_hash" in groups
assert "Activity<StrideLiveAttributes>.request" in companion and "WidgetSnapshotFile.save" in companion
assert "WCSessionDelegate" in companion and "WCSessionDelegate" in (root / "StrideWatch/StrideWatchApp.swift").read_text()
assert "isExcludedFromBackup = true" in (app / "Models/CompanionModels.swift").read_text()
# Phase 1 feature entry points and target wiring (not native compilation).
prefs=(app / "Models/ExperiencePreferences.swift").read_text()
experience=(app / "Views/ExperienceViews.swift").read_text()
smart=(app / "Services/SmartActions.swift").read_text()
offline=(app / "Views/OfflineMapsView.swift").read_text()
offline_model=(app / "Models/OfflineMapModels.swift").read_text()
today=(app / "Views/TodayView.swift").read_text()
widgets=(root / "StrideWidgets/StrideWidgets.swift").read_text()
root_view=(app / "Views/RootView.swift").read_text()
assert all(n in experience for n in ("AppearanceSettingsView", "DashboardSettingsView", "GoalSettingsView", "WelcomeExperience", "AchievementCelebration"))
assert "DashboardLayout(dashboard).visible" in today and "stepGoal" in experience
assert ".preferredColorScheme(appearance.scheme)" in (app / "StrideApp.swift").read_text()
assert "CMMotionActivityManager" in smart and "WalkSuggestionRule.shouldSuggest" in smart
assert "startActivityUpdates" in smart and "stopActivityUpdates" in smart
assert "AppShortcutsProvider" in smart and "ShortcutRouter.shared" in root_view
assert "session.bytes(from: url)" in offline and "package.paths" in offline and "isExcludedFromBackup = true" in offline
assert "byteLimit" in offline_model and "secureURL" in offline_model and "StrideOfflineMapURL" in info
assert all(x in widgets for x in (".accessoryCircular", ".accessoryRectangular", ".accessoryInline", ".privacySensitive()"))
assert all(f"struct {name}: Widget" in widgets for name in ("StepsWidget", "StreakWidget", "ExploreWidget"))
assert "OfflineAreaCanvas(package: selected.package, routes: tracker.segments)" in (app / "Views/TrackView.swift").read_text()
assert "WelcomeExperience" in root_view and "selectedBadge" in engagement
# Phase 2: local data entry points and persistence isolation.
adventure_model=(app / "Models/AdventureModels.swift").read_text()
adventure_store=(app / "Services/AdventureStore.swift").read_text()
adventure_adapter=(app / "Models/AdventureArchiveData.swift").read_text()
adventure_view=(app / "Views/AdventuresView.swift").read_text()
app_source=(app / "StrideApp.swift").read_text()
assert "AdventureStore()" in app_source and ".environmentObject(adventures)" in app_source
assert "adventureData" in archive and "adventureCache = nil" in archive and "workoutsChanged: true" in archive
assert "AdventureArchiveData.build" in archive and "Engagement.coverage(records)" in adventure_adapter
assert "adventures-v1.json" in adventure_store and "isExcludedFromBackup = true" in adventure_store and ".atomic" in adventure_store
assert "adventures-v1.json" not in membership and "AdventureState" not in models
assert "eligibleActivities" in adventure_model and "JourneyWindow" in adventure_model and "availableLeaves" in adventure_model
assert "MapPolygon(coordinates: visit.cell.corners)" in adventure_view and "summary.distinctCells" in adventure_view
assert "Engagement.dailySteps(history.archive, todaySteps: motion.steps" in adventure_view
assert "AdventuresView()" in today and "AdventuresView(initialSection:" in engagement and "AdventuresView(initialSection:" in settings
assert all(f"case {x}" in adventure_view or f"case .{x}" in adventure_view for x in ("territory", "journeys", "world", "records"))
# Phase 3: native Life screens, archive-derived state and protected photos.
life_model=(app / "Models/LifeModels.swift").read_text()
life_adapter=(app / "Models/LifeArchiveData.swift").read_text()
life_store=(app / "Services/LifeStore.swift").read_text()
life_view=(app / "Views/LifeView.swift").read_text()
assert "LifeStore()" in app_source and ".environmentObject(life)" in app_source
assert "LifeView()" in today and "LifeView()" in settings
assert all(f"struct Life{name}View" in life_view for name in ("World", "Memories", "Coach", "Explore", "Passport"))
assert "history.adventureData" in life_view and "LifeArchiveData.retained" in life_view
assert "PhotosPicker" in life_view and "ImageRenderer" in life_view
assert "life-v1.json" in life_store and "isExcludedFromBackup = true" in life_store
assert "CGImageSourceCreateThumbnailAtIndex" in life_store and ".completeFileProtectionUntilFirstUserAuthentication" in life_store
assert "LifeState" not in models and "life-v1.json" not in membership
assert "distanceFromLastFix" in life_adapter and "suggestedRoutes" in life_adapter
assert "recoveryDays" in life_model and "plusPlotCount" in adventure_model
print(f"PASS: {len(source_files)} Swift files, {len(defs)} project objects, plist, privacy manifest, scheme, and icon.")
print("NOTE: This is static validation, not compilation or an iPhone test.")
