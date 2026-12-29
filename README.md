# Stride — iPhone step and route tracker

Stride 2.1 is a native iPhone app written with SwiftUI, with an offline-first design and optional paid Stride Plus cloud synchronization. Minimum deployment target: iOS 17.0. The free mode needs no account, app-owned server, API key, or HealthKit entitlement.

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
| Widgets, Live Activities and paired Watch controller | Yes | Yes |
| Repeat-visit heatmaps, 30-day reports, supported on-device AI | No | Yes |
| Invite-only group challenges and opt-in weekly totals | No | Yes |

GPS can record without network access, but Apple Maps imagery is not guaranteed to be available offline. Both modes write the same on-device archive first; sync is optional and never blocks a recording. The approved design uses forest green, lime, adaptive cards, a large step progress ring, route previews, and a plan screen. Prices from the concept are illustrative; actual subscription prices must be set in App Store Connect.

The supplied project contains the cloud client and an optional Node.js/MySQL service in `CloudServer/`. It is **not deployed or connected to a real Apple merchant account**. The Buy Premium button stays disabled until the service address, product IDs, privacy and terms links and App Store products are configured. Offline functionality does not depend on that configuration.

Personal fitness data is not placed in CloudKit/iCloud. The local activity directory is marked excluded from device backup. In Plus, fitness and GPS data are uploaded only after the user explicitly enables cloud backup, over HTTPS to the private Stride API. Apple Maps and the operating system may still use their own network services. Apple App Review guideline 5.1.3(ii): https://developer.apple.com/app-store/review/guidelines/

See [CloudServer/README.md](CloudServer/README.md) for deployment, App Store configuration, privacy obligations and verification steps.

## What's included

- **Today:** all-day iPhone pedometer steps, estimated motion-sensor distance, floors ascended (where available), editable daily goal, seven-day graph, and recorded-walk totals.
- **Track:** walking and running modes with Apple Maps with a live location marker and GPS route; active duration; GPS distance; walk-only steps; average pace and speed; estimated elevation gain; normal/satellite map styles; route fitting; start, pause, resume, finish, discard, and recenter. Optional GPS-based automatic pause/resume.
- **History:** completed walks stored locally, 7-day/30-day/all-time filters, activity-type filter, distance-by-day chart, personal bests in the selected range, distance splits, route details, GPX export, and individual deletion.
- **Settings:** daily step goal, kilometers/miles, optional daily local reminder at a chosen time, automatic pause preference, permission state, and privacy information.
- **Recovery:** automatic local checkpoints let an interrupted walk reopen paused, without inventing movement after the last saved checkpoint.
- Light/dark system appearance, accessibility labels, a native app icon, and a choice of free local storage or opt-in Plus cloud backup.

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
