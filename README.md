# Afterglow Dispatch

Run a parcel through twelve rooms across three districts. A replay of your last route can hold a relay while you take another path to the postbox. Each room also has an optional stamp.

<p align="center">
  <a href="docs/play.jpg"><img src="docs/play.jpg" width="280" alt="A mint echo trails the orange courier below three platforms leading to the postbox."></a><br>
  <em>First light on the iPhone simulator. Your echo replays the last route while you take a new one.</em>
</p>

## Try a delivery

Open [EchoCourier.xcodeproj](EchoCourier.xcodeproj) in Xcode. Run **EchoCourier** on an iPhone simulator with iOS 18 or later.

Tap **Begin the night shift** and finish the introduction. Hold the right arrow and swipe up to hop. Tap **Send echo** after landing. You return to the start while your echo repeats the route once and holds its last pose.

In [room 3](Sources/EchoCore/LevelCatalog.swift), stop on the diamond relay before sending the echo. Wait for the echo to reach the diamond, then run to the postbox.

## If the gate closes on retry

**Retry room** restarts both couriers and keeps the recording and any stamp you picked up. The gate can close while the echo walks back to the relay. **Clear echo** removes the recording.

If the gate stays shut, pause at the end of `updatePlates()` in [GameEngine.swift](Sources/EchoCore/GameEngine.swift). In room 3, `activePlateIDs` should contain `0` when `echoProgress` reaches 1. If the set is empty, record a new route ending on the diamond.

## Test the game

Run `swift test --jobs 2` from the repository root with Swift 6 on macOS. The [relay test](Tests/EchoCoreTests/EchoCoreTests.swift) covers replay, retry and clearing the echo.

To check the [Android game](Android) against the comparison fixtures, put Python 3 and JDK 17 on your `PATH` and run this from the same directory.

```sh
out=$(mktemp -d "${TMPDIR:-/tmp}/afterglow.XXXXXXXX") &&
  python3 Android/tools/host_checks.py --release-11 --output "$out/checks"
```

The script compiles against Java 11 APIs and writes core and session results to `$out/checks/report.json`. It runs offline without an Android SDK or emulator.

These development builds need no service keys. Touch controls and performance still need device testing.
