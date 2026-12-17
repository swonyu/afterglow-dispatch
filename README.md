# Afterglow Dispatch

Run a parcel through twelve rooms across three districts. A replay of your last route can hold a relay while you take another path to the postbox. Each room also has an optional stamp.

## Try a delivery

Open [EchoCourier.xcodeproj](EchoCourier.xcodeproj) in Xcode. Pick the **EchoCourier** scheme and an iPhone simulator running iOS 18 or later. Hold an arrow to run and swipe up to jump. In the third room, stop on the diamond relay before sending your echo.

## Test the game

- Run `swift test` from the repository root on a Mac. [EchoCore](Sources/EchoCore) contains movement, replays, rooms and save recovery.
- For the Android logic, install a JDK and follow the argument list from `python3 Android/tools/host_checks.py -h`. Choose a new directory for its output. The [Android project](Android) includes the Java implementation, Android UI and comparison fixtures.

The core game runs locally without service keys. These are development builds. Host checks cover the game logic. Touch controls and performance still need device testing.
