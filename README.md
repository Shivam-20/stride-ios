# Stride — iPhone step and route tracker

Stride 2.4 is a native iPhone app written with SwiftUI, with an offline-first design and optional paid Stride Plus cloud synchronization. Minimum deployment target: iOS 17.0. The free mode needs no account, app-owned server, API key, or HealthKit entitlement.

## Membership modes

| Capability | Offline (free) | Plus (subscription) |
| --- | --- | --- |
| Daily steps, goals, GPS sessions, maps, history, export | Yes | Yes |
| Persistent activity and daily-step summaries on iPhone | Yes | Yes |
| Apple sign-in | Not required | Required for cloud |
| Cloud sync and restore on a new iPhone | No | With active subscription and explicit consent |
| Monthly / annual billing | Free | StoreKit localized prices |
| Tracking without internet | Yes | Yes |
| Explore Map, achievements, streaks and weekly missions | Yes | Yes |
| Route replay and basic insights | Yes | Yes |
| Widgets (Home and Lock Screen), Live Activities and paired Watch controller | Yes | Yes |
| Personalization, foreground walk suggestions, Siri shortcuts | Yes | Yes |
| Download/import licensed offline vector map packages | Yes | Yes |
| Virtual territory, journeys, walking world, personal records | Yes | Yes |
| Repeat-visit heatmaps, 30-day reports, supported on-device AI | No | Yes |
| Invite-only group challenges and opt-in weekly totals | No | Yes |

GPS can record without network access, but Apple Maps imagery is not guaranteed to be available offline. Stride 2.2 can instead draw a saved, attributed vector map package entirely on the phone; map packages must be supplied by a licensed provider or imported from Files. Both modes write the same on-device archive first; sync is optional and never blocks a recording. The approved design uses forest green, lime, adaptive cards, a large step progress ring, route previews, and a plan screen. Prices from the concept are illustrative; actual subscription prices must be set in App Store Connect.

The supplied project contains the cloud client and an optional Node.js/MySQL service in `CloudServer/`. It is **not deployed or connected to a real Apple merchant account**. The Buy Premium button stays disabled until the service address, product IDs, privacy and terms links and App Store products are configured. Offline functionality does not depend on that configuration.

Personal fitness data is not placed in CloudKit/iCloud. The local activity directory is marked excluded from device backup. In Plus, fitness and GPS data are uploaded only after the user explicitly enables cloud backup, over HTTPS to the private Stride API. Apple Maps and the operating system may still use their own network services. Apple App Review guideline 5.1.3(ii): https://developer.apple.com/app-store/review/guidelines/

See [CloudServer/README.md](CloudServer/README.md) for deployment, App Store configuration, privacy obligations and verification steps.

## What's included

- **Today:** all-day iPhone pedometer steps, estimated motion-sensor distance, floors ascended (where available), editable daily goal, seven-day graph, and recorded-walk totals.
- **Track:** walking and running modes with Apple Maps with a live location marker and GPS route; active duration; GPS distance; walk-only steps; average pace and speed; estimated elevation gain; normal/satellite map styles; route fitting; start, pause, resume, finish, discard, and recenter. Optional GPS-based automatic pause/resume.
- **History:** completed walks stored locally, 7-day/30-day/all-time filters, activity-type filter, distance-by-day chart, personal bests in the selected range, distance splits, route details, GPX export, and individual deletion.
- **Settings:** daily step goal, kilometers/miles, optional daily local reminder at a chosen time, automatic pause preference, permission state, and privacy information.
- **Recovery:** automatic local checkpoints let an interrupted walk reopen paused, without inventing movement after the last saved checkpoint.
- System/light/dark/AMOLED appearance, configurable dashboard, replayable onboarding, animated achievement cards, personalized goal controls, optional foreground walk suggestions, Siri/App Shortcuts, Lock Screen widgets, and native app icon.
- **Adventures:** claim virtual GPS cells, choose distance-based virtual journeys, earn fictional leaves to grow a personal garden, and review personal records. The feature is free and local-first.

## Install on your iPhone

1. On a Mac, install Xcode 15 or later. Use a recent Xcode version compatible with your iPhone's iOS version.
2. Unzip this project and open `Stride.xcodeproj` in Xcode.
3. Select the project and configure the **Stride**, **StrideWidgets**, and **StrideWatch** targets under **Signing & Capabilities**.
4. Select your Apple Developer team for all targets. Automatic signing is enabled, but no personal signing identity is included. Install the iOS and watchOS SDKs in Xcode.
5. In project Build Settings replace `STRIDE_BASE_BUNDLE_ID` and `STRIDE_APP_GROUP_ID` with your unique app bundle ID and registered App Group, e.g. `com.yourname.stride` and `group.com.yourname.stride`. The widget/watch identifiers derive from this base. Enable the same App Group in the app and widget provisioning profiles. These capabilities require suitable developer signing. App Groups are for local sharing, not iCloud.
6. Connect your iPhone or use Xcode's wireless device connection. Trust the Mac and enable Developer Mode if iOS requests it.
7. Select your iPhone as the run destination and press **Run** (⌘R).
8. Open Today and tap **Enable step counting**, then grant Motion & Fitness access. Go to Track, tap **Start walk**, and allow location access. Accurate route recording works best with Precise Location enabled.
9. Walk outdoors, then tap **Finish**. Your route should be saved in History.

No HealthKit integration is included. The Apple Watch app is a paired remote control for iPhone recording; it does not independently collect Watch HealthKit or GPS workouts.

For a simulator-only build check:

```bash
cd Stride
xcodebuild -project Stride.xcodeproj -scheme Stride \
  -configuration Debug -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath ./DerivedData CODE_SIGNING_ALLOWED=NO build
```

The simulator is useful for reviewing screens and map interactions, but not for verifying real iPhone pedometer data. Xcode location simulation can be used for GPS tests. Use an actual iPhone for sensor, permission and lock-screen verification.

## Architecture

```
Stride/
├── Stride.xcodeproj/          Xcode project and shared scheme
├── Stride/
│   ├── StrideApp.swift        application and observable stores
│   ├── Models/
│   │   └── ActivityModels.swift
│   ├── Services/
│   │   ├── DailyMotionStore.swift  daily & weekly Core Motion data
│   │   ├── WalkTracker.swift       session state, GPS, pedometer, timer
│   │   ├── WorkoutStore.swift      atomic local JSON archive
│   │   └── MembershipStore.swift   StoreKit, Apple sign-in, HTTPS sync
│   ├── Views/                 Today, Track, History, Profile, Plans, theme
│   ├── Assets.xcassets/        icon and accent color
│   ├── Info.plist             permission messages and background location
│   └── PrivacyInfo.xcprivacy  required-reason API manifest
├── CloudServer/              Optional Node.js + MySQL cloud API
├── Tests/
│   └── verify_project.py      static structure/configuration checks
└── README.md
```

### Data and recording behavior

- All-day steps and sensor distance come directly from `CMPedometer`, not from the GPS route. Apple makes up to seven days of cached pedometer history available.
- A walk uses `CLLocationManager` and MapKit. Walking distance is summed only between accepted GPS fixes in a continuous recording segment. Poor accuracy, stale fixes and implausible jumps are filtered.
- Each manual or automatic pause ends a segment; resume starts a new segment. The route never draws a line across pause gaps, and the activity timer excludes paused periods.
- On finish, the app queries Motion for the active intervals and uses the last available live step count as fallback. Missing motion data is shown as unavailable, not as zero.
- Average pace is time divided by GPS distance, including only active recording time. For very short distances it is hidden.
- Background location updates are enabled while recording, and during optional auto-pause to detect renewed movement. Manual pause, finish, and discard stop active GPS. The app requests **When In Use** authorization, not **Always**.
- Auto-pause is off by default. With accurate, recent GPS speed samples (horizontal accuracy ≤20 m, speed accuracy ≤1.5 m/s), after 25 seconds of reported speed ≤0.45 m/s it pauses. After 4 seconds of speed ≥0.85 m/s it resumes. Missing, stale or unreliable fixes do not trigger auto-pause; gaps over 8 seconds reset the detection window. The initial detection delay is counted. Manual pause never auto-resumes, and a recovered session always starts manually paused. GPS behavior depends on the iPhone, coverage, and system scheduling.
- Each saved activity has a Walk or Run label. Old versions without the label are treated as walks. Distance splits interpolate GPS time at each 1 km/mi boundary across recorded route segments, with a partial final split. Split times are GPS-based and may differ from the workout timer when GPS fixes are missing.
- Goal reminders use a repeating local calendar notification, scheduled only after the user explicitly enables it and grants permission. It is a daily prompt, not a check of whether a step goal was met. No remote push server is needed.
- Finished routes, statistics, daily-step snapshots, and workout deletion markers are written to an atomic, structured JSON archive in Application Support. Existing v1.x JSON history migrates on the next successful save. Daily snapshots persist by installation and date, at most once a minute for the current day during live updates. An unfinished walk is checkpointed about every 10 seconds while recording and on pause/background transitions. A recovered walk is paused; resume begins a fresh route segment. A stable workout ID prevents duplicate save after an interrupted cleanup. When an existing file cannot be decoded it is not overwritten. Delete a record from History to remove it from app history.
- GPX export creates a temporary GPX 1.1 track containing actual GPS locations, timestamps and available elevation; pauses remain separate track segments. The native share sheet opens only after the user chooses Share GPX route. The temporary export is removed on dismissal when possible.
- Elevation gain is estimated from sufficiently accurate altitude samples and ignores changes under 6 m. Average speed is GPS distance / active time. Older version 1.0 route points have no altitude readings and therefore display unavailable elevation.
- Goal and distance-unit preferences use UserDefaults through AppStorage. Map tiles and location services are provided by Apple. Offline mode makes no app-owned cloud upload. Plus mode uses the optional Stride API only after sign-in, an active subscription, and consent. No advertising or analytics SDK is included.

## Device verification checklist

| Test | Expected result |
| --- | --- |
| Fresh install without Motion permission | Dashboard shows unavailable steps and an enable-access button |
| Allow Motion and walk with the iPhone | Steps and supported daily metrics appear and update |
| Deny Motion | Route tracking remains usable; steps show unavailable |
| Deny Location | App explains that permission is needed; no route recording begins |
| Start a walk outdoors | GPS status changes to connected and the map draws a route |
| Pause, move, resume | Time stops during pause; no route line or GPS distance across the pause gap |
| Lock screen while recording, then walk | App continues receiving location updates where iOS allows; verify route afterward |
| Finish and relaunch | Completed walk is visible in History with detail map |
| Change km to miles | Displayed distances, pace, speed, elevation, and split units update |
| Record a Run | History labels the session Run; filters distinguish activities |
| With auto-pause on, stand still outdoors with good GPS | After approximately 25 seconds of reliable stationary speed samples, active timer pauses; sustained movement resumes in a new segment |
| While auto-paused, choose Keep paused manually | GPS stops; must tap Resume before recording again |
| Enable a reminder for a near-future time | Notification permission is requested; a local daily schedule is added |
| Disable reminder | The schedule is removed |
| Review an activity longer than 1 km or 1 mi | Full splits and partial final split are shown; pause gaps excluded |
| Switch Map/Satellite | Apple Maps changes the imagery on Track and saved-route detail |
| Force quit after at least 15 seconds, then relaunch | The last successful checkpoint restores a paused walk; resume starts a new segment |
| Finish a recovered walk and relaunch again | One saved walk, no duplicate or stale active session |
| Filter history | 7 day, 30 day, all-time totals and chart match their saved walks |
| Share GPX | Native share sheet exports valid GPX XML with separate route segments |
| Check old v1.0 history | Existing route history loads; elevation is unavailable when not recorded |
| Change daily target | Dashboard ring and progress change |
| Delete a walk | It disappears from history after successful local save |
| Disable precise location | App waits for sufficiently accurate GPS; advise enabling precise location |
| Dark mode / larger text | Verify legibility and layout on target phone |

The supplied verification script checks file references, application metadata, privacy configuration, scheme and asset integrity:

```bash
python3 Tests/verify_project.py
```

## Build status and limitations

The project was created and structurally checked in a Linux environment. The iOS SDK and Xcode were not available, so Swift compilation, simulator launch, device testing, and code signing have not been performed. Xcode may expose issues requiring changes. This archive contains source code, not a signed IPA.

GPS results are approximate and depend on the device, permissions, and reception. Background tracking is subject to iOS lifecycle and authorization rules. An unfinished walk can recover through its last successful checkpoint, but the most recent unsaved interval can be lost on abrupt termination, and recovery cannot track movement while the process was stopped. No HealthKit integration, standalone Apple Watch fitness recording, calorie estimates, guaranteed offline map-tile downloads, turn-by-turn navigation, or App Store submission is included. Cloud sync client/server code is included, but deployment, subscription purchase, real account sign-in and multi-device cloud tests have not been performed. Server archive tests and syntax checks passed; no dependency installation or real DB/Apple API integration test has been performed.

## Stride 2.4 — Life

Open **Stride Life** from Today or Profile (Explore also links directly to nearby exploration). Its five-screen bottom navigation preserves the original Today, Track, Explore, Challenges and Profile tabs. Life reads the retained activity archive, current sensor readings, and the existing Adventures progress; empty histories have empty states, not synthetic activity data.

- **Walking world:** the existing garden expands into Greenhaven with an original isometric tile illustration, four seasonal themes, buildings and companions, and one shared leaf balance. Every 20 km of retained distance advances a level. Six free slots; verified Plus grants twelve slots and fox/windmill decorations. All leaves are earned by walking/running, never purchased. Existing placement data and prices are preserved; revoked entitlements prevent new premium placements but never confiscate existing decorations. Removal returns the original cost subject to retained earnings.
- **Memories:** month-by-month actual activity timeline, monthly recap (activities beginning in the selected local month), route thumbnails, optional one-photo attachment per activity via Apple's photo picker, and shareable summary images using the system share sheet. Attachments are downsampled to 1024px, re-encoded without original metadata, written to a protected backup-excluded folder, and removed when the corresponding retained activity is deleted. Summary shares omit photos and GPS coordinates. Photo attachments and Life preferences are local only; existing optional Plus archive sync can restore activity-derived memories but **not** attachments or preferences.
- **Coach:** current daily steps, shared goal settings, seven-day measured-step trend, current streak, one optional recovery day per rolling seven days (preserves streak but adds no goal day), and a challenge after explicit join. Free counts three saved walks; Plus adapts a suggested comfortable duration from the median of recorded walks over 28 days, capped at 30 minutes, and counts three days meeting it. Missing sensor data stays missing. No medical advice or automatic goal changes. Challenge progress resets with the local calendar week; recovery decisions are local.
- **Explore:** visit frequency heatmap and local 9×9 grid centered on the latest saved cell; optional Apple Maps overlay. Adjacent unvisited cells are not directions or guaranteed accessible. Suggested repeat walks are real saved walk routes with valid GPS fixes, ranked by start distance within 5 km of last recorded fix, not the current physical location. Save a route by existing workout ID, and see the five-new-cell rolling seven-day challenge. No online routing API, synthetic route, or automatic GPS permission request.
- **Passport:** six milestones, journey stamps from actual completed journey distance, quarterly 25 km trophy (calendar quarter), shareable achievement card and link to personal records. Deletion recomputes earned statistics. Journey stamps are virtual.

### Life verification

Portable checks and existing suites remain in GitHub Actions. The new native model suite covers retained archive data, month boundaries, recovery streaks, challenge windows, adaptive goals, Plus expansion and expiry, route sorting and preference persistence. Physical-device acceptance is still required: photo selection/deletion, native share sheet, iPhone accessibility, MapKit and airplane mode, and real step/GPS acquisition. Production StoreKit/cloud configuration remains required for actual purchases and backup.

## Stride 2.3 — Adventures

Open **Stride Adventures** from Today, Explore, Challenges or Profile. The four approved adventure screens use real completed, retained activities and available daily step readings; no generated or demo activity appears in the native app.

- **Territory:** virtual claims use the existing 0.002-degree GPS grid. Each eligible saved workout contributes distinct visited cells, not inferred lines between GPS fixes. Every 10 distinct cells unlocks the next level; the map shows up to 400 recent cells. Select a recent cell to see first visit and number of recorded activities. Toggle Apple Maps off to use the offline recent-unlock grid. Claims do not represent real ownership, walkable boundaries, or verified access, and no location is shared.
- **Virtual journeys:** Delhi to Agra (200 km virtual target), Forest trail (30 km), and Coastal loop (80 km). These are challenge targets, not actual mapped distances or travel directions. Starting or switching opens a local journey window and pauses the previous one. Only unique completed workouts that start and finish within an active window contribute recorded GPS distance, including runs. A workout spanning a switch or pause earns no journey credit; journeys do not backfill pre-join workouts or carry excess distance into another journey. Four quarter milestones plus the start are shown.
- **Meadow home:** earn 10 fictional leaves per cumulative kilometre of retained completed walking/running distance. Spend them on oak trees (20), flower patches (15), ponds (40) and benches (25) in six local garden spaces. Removing a decoration releases its cost; unspent balance never goes negative. Leaves have no purchase option, cash value or transfer mechanism. If a workout is deleted, earnings recalculate. Existing decorations remain, but any shortfall must be covered before additional purchases.
- **Records:** lifetime retained recorded distance, activity count, longest walk/run, longest active time, highest known daily steps, best streak for your current goal, and most distinct cells in one activity. Missing readings stay missing. Daily totals continue to use the highest device-specific reading per civil day instead of summing overlaps. Goal changes and deleted history can change records.

The activity adapter deduplicates workout IDs, respects tombstones and excludes invalid or future activity records. Adventure views cache the derived GPS summary until workouts change. Activities with different IDs are still distinct records; Stride does not infer that two overlapping workouts recorded on separate devices are the same workout. Journey windows and garden choices are saved atomically in protected, backup-excluded `adventures-v1.json`. Corrupt preference files are retained and changes disabled. These game preferences are never part of a cloud archive, including Plus; existing workout/step sync still follows the user's entitlement and separate consent. Restoring an activity with the same ID cannot inflate credit, but reinstalling without the local game preferences starts a new journey/world.

### Phase 2 verification

```bash
python3 Tests/verify_project.py
python3 -m unittest discover -s Tests -p 'test_*.py'
(cd CloudServer && npm run check && npm test)
# Swift compiler: Foundation-only progression rules
swiftc Stride/Models/AdventureModels.swift Tests/AdventureChecks.swift -o /tmp/stride-adventure
/tmp/stride-adventure
# macOS with Core Location: real archive adapter
swiftc Stride/Models/ActivityModels.swift Stride/Models/EngagementModels.swift Stride/Models/AdventureModels.swift Stride/Models/AdventureArchiveData.swift Tests/AdventureArchiveChecks.swift -o /tmp/stride-adventure-archive
/tmp/stride-adventure-archive
# macOS with Xcode and iOS/watchOS SDKs:
xcodebuild -project Stride.xcodeproj -scheme Stride -configuration Debug -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build
```

Native acceptance: first launch shows zero unlocked areas/leaves and no fictitious records; save a real walk after starting a journey; pause/switch during a recording and verify no ambiguous credit; reopen the app; remove a garden decoration; delete a workout and verify records, claims and reward balance recalculate; restore an existing workout ID and verify no duplicate progression; confirm the recent-unlock grid works in airplane mode; test map selection, large text, Reduce Motion and VoiceOver. The new model checks are provided for Swift/macOS CI; a structural check or cloud/mapper unit test does not replace a native build or physical device test.

## Stride 2.2 experience release

The approved UI is implemented in the native SwiftUI screens. All preferences remain on-device in UserDefaults.

- **Personalize:** Profile → Appearance (System, Light, Dark or AMOLED); changing the theme refreshes navigation without resetting the app-owned tracker. Today → sliders icon lets you show, hide and reorder all six statistic cards. The step ring, history and insights remain available.
- **Goal:** edit with quick presets and an adjustable 500–40,000 slider, retaining existing goals and the original local archive. Goals are user preferences, not health recommendations.
- **Onboarding:** first-run introduction with Skip and goal customization; replay from Profile. Animations and achievement cards respect Reduce Motion. No sign-in or permission prompt is required to dismiss onboarding.
- **Walk suggestions:** optional Core Motion activity classification while Stride is foregrounded, idle and Motion permission is granted. After one minute of sustained reliable walking, a prompt offers to start GPS recording. It never silently starts a route, never records in the background on your behalf, stops when the app is inactive, and has a ten-minute repeat cooldown. Actual timing and permissions need an iPhone test.
- **Siri & Shortcuts:** native App Intents for Start walk, Pause walk, Finish walk, open Today and open Explore. They open the app; the normal tracker permissions and foreground checks still apply. Today opens the activity screen rather than speaking a potentially private step total. Test cold starts, first-run onboarding and denied permissions.
- **Lock Screen widgets:** Steps, Streak and Explore have circular, rectangular and inline widget families, backed by the existing opt-in local snapshot and marked privacy-sensitive. Enable widget sharing in Profile → Devices & widgets, then add from the iOS Lock Screen editor. iOS controls visibility and refresh frequency.
- **Offline maps:** Explore → Offline map areas downloads a user-confirmed HTTPS map package or imports one from Files. Select a downloaded area in Track's Map source picker to draw it with the recorded GPS route. Saved vectors pan and zoom without network requests. Deleting a map does not delete workouts.

### Offline map package configuration

There is deliberately **no default map-provider endpoint** and no scraping/prefetching of Apple Maps or any public tile server. Online maps still use Apple MapKit. To make a real region downloadable, obtain GeoJSON from a provider that specifically licenses offline redistribution; comply with its attribution and license obligations. Convert supported line and simple exterior-polygon geometry with the included tool, then host the resulting JSON on your own authorized HTTPS static server or import it directly from Files.

```bash
python3 Tools/build_offline_map.py licensed-region.geojson walking-area.json \
  --name "Walking area" --attribution "Required provider attribution" \
  --license-url "https://your-provider.example/license"
```

Set `StrideOfflineMapURL` in the app Info.plist to an actual authorized package URL (optional; users can enter a URL). Package schema 1 has `name`, `attribution`, `licenseURL`, and `paths` with kinds road, trail, water, waterArea, park or building and longitude/latitude coordinates. Source GeoJSON may use standard OSM-like highway/waterway/leisure/building tags or an explicit `stride_kind`. Unrecognized geometry and polygons with holes are skipped; crop large data into modest areas. Maximum three packages, 8 MiB, 5,000 paths and 100,000 points per package. This is a local vector overview with attribution, **not** satellite imagery, geocoding, road labels, downloadable Apple maps, or a routing engine. User confirmation names the download host. Packages are protected on device, excluded from backup and never included in activity sync.

### Phase 1 verification

Run the existing structural and cloud checks, plus the mapper unit tests:

```bash
python3 Tests/verify_project.py
python3 -m unittest discover -s Tests -p 'test_*.py'
(cd CloudServer && npm run check && npm test)
# macOS, pure model checks:
swiftc Stride/Models/ExperiencePreferences.swift Stride/Models/OfflineMapModels.swift Tests/ExperienceChecks.swift -o /tmp/stride-experience-checks
/tmp/stride-experience-checks
# macOS with Xcode and iOS/watchOS SDKs:
xcodebuild -project Stride.xcodeproj -scheme Stride -configuration Debug -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build
```

Before merging: test appearance with recording active, VoiceOver and Dynamic Type, first launch and onboarding replay, card ordering after relaunch, real motion suggestions, Siri cold launch, Lock Screen widgets with sharing on/off, download/import/delete from a licensed HTTPS server, offline viewing and recorded route overlay in airplane mode, and the existing Watch/Plus flows. No production map endpoint, Apple team or App Store purchases are configured in this repository.

## Stride 2.1 engagement release

- **Explore:** 0.002-degree GPS coverage cells from accepted recorded fixes. Repeated fixes in one activity count as one cell visit. New areas are derived from saved activity, so removing an activity may reduce coverage. Map shows the 400 most recent cells; overall counts include all. No real-world ownership, hidden navigation, or street-level claim. Plus heatmaps visualize visit counts.
- **Challenges:** Local goal streaks, badges, and a weekly mission based on your selected goal. Goal changes recalculate existing streaks. Missing completed days break streaks; an incomplete current day does not. Multiple device readings are not added together. Weekly missions/group scores use Monday UTC and local civil date labels.
- **Route replay:** Play/pause or scrub the recorded GPS fixes; preserve pause gaps. Replay progresses by point count, not the original video/clock timing.
- **Insights:** Free weekly statistics, Plus monthly statistics, explicit shareable aggregate text report and optional on-device AI summaries using Apple's Foundation Models framework when compiled with a compatible SDK on iOS 26+ with Apple Intelligence available. No external AI data transfer. If the model is unavailable there is no simulated AI result; measured report remains available.
- **Widgets:** Steps, streak and exploration widgets, opt-in from Profile → Devices & widgets. App and widget share only a small local aggregate file in the provisioned App Group, excluded from backup. No GPS, account token or purchase receipt in that file. WidgetKit refresh scheduling is controlled by iOS, and cached presentations may remain briefly after opt-out. If the last snapshot is from a previous day, the widget asks to refresh.
- **Live Activities:** Opt-in display of elapsed time, distance, available steps and recording state in the Lock Screen and Dynamic Island on supported devices. Starts while the app is foregrounded, refreshes while iOS allows, and ends on finish/discard or disabling the setting. System restrictions apply; stale content is marked, and the app does not use push updates.
- **Apple Watch (watchOS 10+):** Optional paired-device controller through WatchConnectivity. Displays iPhone workout state and supports start/pause/resume/finish. Starting or resuming requires the iPhone app open with Location already granted. No queued recording commands, no standalone Watch sensor recording or HealthKit. Grant signing and install the Watch app on a paired device.
- **Private groups (Plus):** Named invite-only groups with chosen nicknames, current-week step totals explicitly published by the user, and a private leaderboard. No automatic score sharing, raw routes or live location. The owner can rotate an invitation or delete the group; members can withdraw totals and leave even after expiration, provided they can sign in. Totals are self-reported, not contest-grade. The separate cloud service and real subscription configuration are prerequisites.

### Before production use

The new branch includes native widget and Watch targets and their configuration templates. No Xcode or watchOS/iOS SDK is available in the authoring environment; native compilation, simulator appearance/screen sizes, signing, physical device pairing, Live Activity behavior and real StoreKit/AI availability remain untested. The group server also requires a deployed HTTPS service and a schema migration (re-run `CloudServer/schema.sql` on the intended database), then actual MySQL/Apple integration tests. Do not enable paid sales before verifying these.

To run the engagement model tests on a Mac with command line tools:

```sh
swiftc Stride/Models/ActivityModels.swift Stride/Models/EngagementModels.swift Tests/EngagementChecks.swift -o /tmp/stride-engagement
/tmp/stride-engagement
```

Run `python3 Tests/verify_project.py` for portable source/project checks and `cd CloudServer && npm run check && npm test` for server syntax and unit tests. The model test source is included, but was not executed in the Linux environment.

## Plus verification checklist (after configuring staging)

- Verify free recording and history with airplane mode; leave the cloud API unconfigured on a test build.
- Use test App Store products and a sandbox Apple account; check sign-in, displayed price/period, purchase, cancellation, pending and restore.
- Verify no archive transfer before opt-in. Enable backup; inspect the first successful synced timestamp.
- Sync a second device under the same account and verify restored workout and daily summary history. Check offline recording and subsequent merge, no duplicate activity, and deletion propagation.
- Cancel/expire a sandbox subscription; cloud must be paused and local activity must remain available.
- Sign out, switch accounts, and verify an archive owned by another account cannot be uploaded.
- Delete cloud account and verify the server archive, account and sessions are deleted and Apple sign-in is revoked. Local data remains; manage subscription separately in Apple account settings.
- Review accessibility, privacy disclosures, the app's data retention and production security before accepting payments.

## Framework documentation

- Core Motion: https://developer.apple.com/documentation/coremotion/cmpedometer
- Core Location background updates: https://developer.apple.com/documentation/corelocation/cllocationmanager/allowsbackgroundlocationupdates
- MapKit: https://developer.apple.com/documentation/mapkit/map
