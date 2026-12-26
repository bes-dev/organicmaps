# Organic Maps for Garmin

This Connect IQ watch app pairs with the iPhone or Android companion in this checkout. The App Store version of
Organic Maps does not contain this bridge. The watch and companion controls use English.
Map labels and street names come from the selected maps. Development builds target the following products.

| Watch | Connect IQ device ID |
| --- | --- |
| epix Pro (Gen 2) 42 mm | epix2pro42mm |
| Venu 4 41 mm | venu441mm |
| Venu 4 45 mm | venu445mm |
| vívoactive 5 42 mm | vivoactive5 |

[Research, tradeoffs and device test plan in Russian](RESEARCH.ru.md)

Install matching phone and watch builds. The first release uses one wire format.
After replacing development builds, send the route again before relying on offline guidance.

## Android release

Use the Android SDK and NDK specified in android/gradle.properties. The optional
Garmin variant uses the [Garmin Android companion SDK](https://developer.garmin.com/connect-iq/core-topics/mobile-sdk-for-android/)
and has its own application ID, `app.organicmaps.garmin`. Standard builds omit the Garmin SDK.
The opt-in build disables the F-Droid variant. Omit `-Pgarmin` when building F-Droid.
From the Android directory run the following commands.

```sh
./gradlew :app:assembleGoogleRelease -Parm64 -Pgarmin
./gradlew :app:testGoogleDebugUnitTest -Parm64 -Pgarmin --tests 'app.organicmaps.garmin.*'
./gradlew :sdk:testDebugUnitTest --tests 'app.organicmaps.sdk.routing.RoutingController*'
```

Sign the unsigned APK from `app/build/outputs/apk/google/release` with the local release key
using Android build-tools apksigner. Keep the keystore outside the checkout and use the same
one for upgrades. Install the signed APK with `adb install --no-incremental -r`.

Pair the watch in Garmin Connect on the Android phone first. Complete initial setup of OM
Garmin, open **Settings → Navigation → Garmin → Choose watch** and confirm the device.
Open Organic Maps on the watch, then tap **Check connection** on the phone.
Only one selected device receives guidance. The standard Organic Maps app has separate maps,
bookmarks and preferences.

## Install and pair on iOS

The ordinary OMaps target does not resolve or link Garmin's binary SDK. Its Release
configuration excludes the Swift settings screens and preferences. Debug includes these
types for the UI tests. Garmin is opt-in.
Get the [Connect IQ companion SDK](https://github.com/garmin/connectiq-companion-app-sdk-ios)
after reviewing its terms. The tested revision is `f0d29ff691d700a132d86205ed9bb091e336c2f7`.
The SDK must supply its device and simulator slices in `ConnectIQ.xcframework`.

From the repository root, regenerate the variant plist after changes to OMaps.plist
or the Bluetooth description. Keep the framework and build products outside Git.

```sh
python3 garmin/ios/prepare.py
xcodebuild -workspace xcode/omim.xcworkspace -scheme OMaps -configuration Debug \
  -destination 'generic/platform=iOS Simulator' OM_GARMIN=YES \
  OM_GARMIN_SDK=/absolute/path/to/ConnectIQ.xcframework CODE_SIGNING_ALLOWED=NO build
```

1. For a device, use your own signing configuration and the same two build settings.
   Install Garmin Connect and pair the watch there.
2. Copy the matching release `.prg` file to `GARMIN/APPS` over USB, disconnect and launch Organic Maps
   on the watch. Install only one binary on each watch.
3. On the iPhone, open **Settings → Navigation → Garmin → Choose watch**. Allow Bluetooth, choose
   one device in Garmin Connect and confirm the watch in Organic Maps.
4. Build a route. Keep the watch app open during transmission. By default the phone sends
   the line and available elevation totals. Epix overlays the route on installed Garmin maps.
   Venu 4 and vívoactive 5 display a zoomable route line. Enable **Detailed Organic Maps** in Garmin settings
   only if you want to send the full multiscale map corridor. Changing the switch resends
   an active route and replaces its previous map. Check the distance before leaving.
   Use **Send current route** to retry. **Route sent** indicates SDK delivery.
   **Saved on watch** requires the receiver to confirm that all requested pages were committed.
5. Start navigation on the iPhone. Open **Settings → Watch GPS** on the watch for independent guidance.
   Turn it off to resume phone updates. Disconnecting in phone settings stops sharing. The watch
   keeps the last route until it is replaced or the app is uninstalled.

## Companion settings

Start with Hybrid and Walking. Check connection verifies a round trip with the watch app.
Select Companion for a route line, Hybrid for the device map, Standalone for watch GPS,
or Expedition for GPS plus an offline MWM corridor. These are presets. Individual map and
update settings remain adjustable. Selecting a different activity resets both distance
thresholds. Speed adjustment triggers the first of a distance and time threshold. The
time thresholds default to 18 and 5 seconds and can be edited. The device may quantize
vibration intensity. A test pattern ignores the navigation mute switch.

When automatic GPS fallback is enabled and phone guidance stops for 30 seconds, the watch
switches to local positioning and switches back on fresh guidance. A manual GPS choice
takes precedence. An explicit navigation stop cancels the timeout. The optional app launch
request is subject to Garmin confirmation. Smart mode draws a direction-relative turn
sketch for sharp turns and roundabouts before enlarging the final cue. Heading up applies
to the simple line. The device map and MWM tiles remain north up.

## Controls

- Swipe up or left for the next screen and down or right for the previous one.
  UP/DOWN also cycle between guidance, map, route overview and trip statistics.
  From guidance, swipe right or press UP to go straight to the trip.
- Tap the arrow to open the map. On the route sketch and detailed Organic Maps view,
  tap the map or the plus/minus buttons to start exploring. Drag with one finger
  or tap a point to center it. While exploring, swipes move the map.
- Tap the mint target or hold the map to resume following and restore page swipes.
  The left chevron goes straight back to guidance. START still cycles through zoom,
  horizontal and vertical pan for hardware controls. Use UP/DOWN to adjust and BACK to exit.
- On Epix with the native Garmin map, tap the preview or press START for Garmin's
  built-in pan and zoom. BACK returns to the preview and then to guidance.
- On the route overview, tap **GPS** for watch positioning and **Vibe** for vibrations.
  A green button is on. Tap above the buttons to return to the arrow.
- Hold UP/MENU on epix or hold the guidance, overview or trip screen to open **Settings**.
  START on the route overview or trip screen opens the same menu. Use UP/DOWN to move,
  START to select and BACK to return. You can also scroll and tap. Holding the map
  still recenters it. START on guidance still opens the map when it is available.
- **Watch GPS** switches position sources for this run when a route is loaded.
  **Vibration** and the alert switches, guidance style, street names and auto zoom
  can be set locally. Select **Guidance** repeatedly to cycle through styles.
  Settings that differ from the phone are saved on the watch. **Use phone settings**
  removes the overrides and restores the phone's configured GPS mode.
- The fourth screen shows distance, elapsed time with valid fixes, altitude, speed,
  accumulated ascent and descent. Tap **Speed** or select **Average speed** in Settings.
  The third screen shows planned elevation totals separately.
- On the fourth screen, tap **Clear route** or choose it in Settings, then confirm. This removes
  the saved route, map, maneuvers and trip counters from the watch and stops watch GPS.
  The watch keeps its settings. Phone navigation continues. Send the route again
  to use it on the watch. A confirmation for a previous session is ignored.
- Use **Settings → Watch GPS** to switch between phone and watch GPS.
  The watch needs a fix for independent progress. It follows saved turns where
  available and uses a course-relative bearing otherwise. Without a course the
  bearing is north-relative. No route planning or rerouting runs on the watch.

## Trip measurements

Trip counters start with the first fix in each route session. The watch samples
its own GPS in independent mode or the phone's route positions in companion mode.
This estimates distance from successive positions, so corners between updates may
be shortened. The watch filters small movements below 4 m and elevation changes
below 5 m. Gaps over 30 seconds start a new measurement interval. Altitude has
its own timeout. The first valid height after a gap establishes a new baseline,
so missing measurements cannot add a fictitious climb. Missing altitude or speed
is shown as a dash. Vertical reference and precision depend on the source.

Statistics use the existing location subscription. Only cumulative values are
checkpointed, at most once per minute during continuous guidance and on pause or
exit. Switching GPS source keeps the totals and resets the position and altitude
baselines. A replacement route with a new session starts fresh counters.

## Energy and coverage

Phone mode does not request watch positioning. During navigation the phone normally updates at
8 s (14 s in saver mode, 3 s in frequent mode), 3 s and 1 s intervals depending on the maneuver stage. Stage changes can trigger an earlier
update. A short pulse warns of a turn, one long pulse signals left, two short pulses signal
right, three short pulses signal loss of route guidance and a short plus a long pulse signals
arrival. Standalone turn cues use the saved maneuver table and watch GPS. There is no on-watch rerouting.
A one-shot 30-second timeout clears stale guidance. If only a preview arrived,
the previous saved route becomes available for inspection. Starting its GPS
guidance requires an explicit choice. Live counters survive an offline rollback.
In independent mode, arrival requires two consecutive fixes within 10 m of the
endpoint and within the last 10 m of the route. Phone guidance uses the remaining
distance supplied by Organic Maps.

The map uses a temporary timer to paint batches into a cached bitmap. A spatial
index for groups of 16 route segments is built only when displaying the line.
The watch avoids projecting distant segments and caches the end of the last turn page.
The timer stops when drawing finishes. Guidance does not force the backlight on. Display sleep and always-on behavior follow Garmin's settings and firmware.

In optional detailed mode the phone clips original MWM geometry to a north-up corridor around the route.
It uses Organic Maps drawing rules for the current style, including fill colors, road
strokes and localized names. The three independent levels use the following tile sizes.

| MWM zoom | Tile width | Watch pixels per metre |
| --- | --- | --- |
| 12 | 4096 m | below 0.25 |
| 14 | 1024 m | 0.25 to below 1 |
| 17 | 384 m | 1 and above |

The phone samples the original path at most 64 m apart, adding tiles covering 192 m
on either side at each sample. It sends a simplified route (up to 640 vertices) first,
then maneuver pages with street names and optionally the map one tile at a time. The three tiles at the route start are sent first,
beginning with the detailed view. Dense starting tiles get a single-message preview
at the same storage key before the detailed pages arrive. The phone status shows
tile number / total tiles and packets sent / packets in this tile. Live guidance
alternates with map packets when both are pending.
The watch loads only visible tile pages. It writes each new transfer to a staging
slot and promotes the slot after all geometry, turn pages and requested map tiles arrive.
The old slot remains available on restart after an incomplete transfer. This temporarily
requires space for both datasets.
Keep both apps open until the map finishes.
If storage fills up, the watch rolls back to the last complete route. Phone guidance
can continue in Companion or Hybrid mode. Standalone and Expedition require a successful
transfer. Check the saved status before leaving the phone behind. A restart does not
resume a partial map. Resend the route to start a new transfer.

The route encoder tries simplification tolerances of 2, 4 and 8 projected metres. If
640 vertices still cannot represent the route it declines the offline transfer. Shorten
the route or use phone guidance. This limit concerns projected geometry, not GPS accuracy.

The watch renderer uses solid strokes and fills with up to 32 short names per tile.
It omits POI artwork, stippling, 3D terrain and lane guidance. GPS mode uses the saved
line with a 20 m look-ahead. Phone mode shows basic turns and distance to the maneuver.
The watch can display a supplied roundabout exit number. Statistics use metres and kilometres,
total ascent and descent when available, and remaining time during phone guidance.

## Build and test

Install the target device profiles in Garmin SDK Manager. Put the SDK bin directory on PATH
and set CIQ_KEY to your local 4096-bit Connect IQ developer key in PKCS#8 DER format.
Keep the key outside the repository. Run these commands from this directory.

```sh
device=epix2pro42mm
mkdir -p ../build-codex/garmin
out=../build-codex/garmin
monkeyc -f monkey.jungle -d "$device" -y "$CIQ_KEY" -o "$out/$device.prg" -r -w
if [ "$(uname)" = Darwin ]; then
  open -gj "$(dirname "$(command -v connectiq)")/ConnectIQ.app"
else
  connectiq
fi
python3 check.py --simulator --device "$device"
```

On macOS this launches the simulator hidden and without activation. It still
uses a graphical session. For compilation only, use `python3 check.py --compile`
without launching the simulator.

The simulator overlay disables outgoing phone messages to avoid requesting an Android
ADB bridge during local tests. Never use that overlay for a device release.

Run `python3 garmin/check.py` from the repository root to verify references. With the simulator
open and CIQ_KEY set, add `--simulator` to compile and run the test suites for all products.
The runner creates a temporary app ID because the tests erase simulator storage. Use
`--compile` to check optimized device builds. If the simulator hangs on a model change,
restart it and repeat with `--device` and that model's ID. The manual GitHub workflow can
run both checks on a configured runner named by `GARMIN_SIMULATOR_RUNNER`.
The arrows reference the 2x and 3x NavigationDashboard resources in the same checkout.

Run `OMapsTests/GarminRouteTests` and `OMapsTests/GarminSettingsTests` in Xcode. For hardware testing, exercise route replacement,
partial transfers, changing devices, disconnection, screen sleep, GPS loss, and crossing
routes. Compare battery usage over identical routes in phone and independent modes.

## Wire format

The phone sends one flat array per message, one in flight at a time.
Session IDs separate route replacements. Coordinates are local east/north metres relative
to the origin stored in degrees times 100000.

- Route chunks begin with `[1, session, index, chunks, latE5, lonE5, eastScale, up, down, vertices]`.
  The index starts at zero. East scale is millimetres per longitude unit. Unknown climbs use
  -1. Concatenate up to 144 integers per chunk, as route triples (x, y, cumulative metres). Only a complete ordered transfer replaces the saved route.
- The shared C++ encoder sends 16 fields for each guidance or preview packet.
  `[type, session, x, y, clockwiseDegrees, metresToTurn, metresLeft, secondsLeft, turnIndex, stage, unixSeconds, exitNumber, street, altitude, speed, sequence]`.
  Type 2 follows received geometry. Type 7 can arrive before geometry. Empty street names
  use an empty string. Altitude is in metres and speed in centimetres per second.
  Missing readings use -10000 and -1 respectively. The positive sequence increases
  within each session and can have gaps. The receiver rejects late and duplicate cues.
- Stop uses `[3, session]` and preserves the offline route. The watch remembers the
  last 16 superseded or stopped session IDs across restarts. A new navigation run uses a new ID.
- Tile pages use `[4, session, chunk, chunks, span, column, row, page, pages, backgroundRGB, dark, tileIndex, tileCount]`.
  Zero-based chunks carry up to 20 four-word geometry records or six labels. Each packed point contains two signed 16-bit
  offsets in metres from the tile center. An RGB value followed by three points fills a
  triangle. A width in the top byte of the RGB value selects a stroke between the first
  two points. A -1 marker precedes a point, a UTF-8 name and a zero.

- Type 6 carries a timestamp, mode, warning and turn distances, flags, display, map,
  zoom, off-route radius, power, intensity and warning/turn times.
- Type 7 carries a complete live instruction before the geometry arrives or after an
  offline failure. All four screens remain accessible. The overview shows live
  distance and time immediately. The map shows transfer status until the matching
  line arrives. If only the offline copy fails, the current line stays available
  in memory while live guidance continues. The previous saved map is never overlaid
  with positions from a different session.
- Type 8 carries session, page, total pages and up to five records of cumulative distance,
  angle, exit, turn index and name. The watch looks up the next maneuver in local storage.
- Type 9 is a timestamped connection or vibration test with a reply.
- When the watch opens, it sends `[10, savedSession, interruptedSession, clearedSession]`.
  Zero means no session. The phone uses these IDs to avoid restoring an explicitly
  cleared route and to restart interrupted transfers.

## Watch diagnostics

For a sideload named `OMGARMIN.PRG`, create `GARMIN/APPS/LOGS/OMGARMIN.TXT` before
launch to collect local diagnostics. The app logs startup, preview transitions,
page changes during preview, geometry completion and cancellation of the offline
copy. It does not write coordinates, street names or the route to this log.
Remove the text file to stop collecting these messages.

## Module boundaries

- `bridge/route.hpp` snapshots an existing Organic Maps route, simplifies the line and
  encodes the offline maneuvers and live cues. Only the snapshot may cross to a worker.
- `bridge/map.hpp` isolates the optional styled corridor and its rendering dependencies.
- Android registers a process-level routing listener. The SDK owns JNI, the app owns
  transport and settings. The Android transfer queue drops stale worker completions.
- iOS uses the shared settings controller with a Garmin presenter and interactor.
  The Objective-C++ service owns the vendor connection and routing callbacks.
- The watch separates message handling, storage, GPS guidance, alerts, map rendering,
  controls and views. The resource overlay for simulator tests does not send phone replies.

## Offline transfer

Each transfer requires a header `[11, session, 1, maneuverPageCount, tileCount]`.
The receiver ignores geometry, turn pages and tiles without a matching header.
A preview uses tile ordinal -1 and does not advance the completed tile count.
The watch confirms a completed transfer with `[5, session, 1]` and reports failure
with `[5, session, 0]`. Live guidance does not wait for acknowledgement.
A confirmed reset sends `[13, session]` to discard pending work for that session.

After a permanent transport failure the sender discards offline work and sends
`[12, session]` to abandon the partial copy. A storage failure already rolls back
locally. Neither event stops phone guidance. Retry delays apply only to bulk data.
The watch saves the header before processing route chunks. It verifies that
all pages of a tile refer to the same scale, coordinates, ordinal and page count. Each journal entry lists
up to eight page keys for incremental cleanup. A delayed preview cannot replace a completed map page.
