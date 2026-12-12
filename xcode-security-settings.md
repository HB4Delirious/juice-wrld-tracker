# Xcode Security Settings

Security build settings decisions for Juice Tracker (JuiceTracker.xcodeproj, and JuiceTrackerTV.xcodeproj, generated from `JuiceTrackerTV/project.yml`).

## Enabled settings

- `ENABLE_ENHANCED_SECURITY`:
  - **Mac project:** set at the project level, so JuiceTracker and JuiceTrackerWidget both build `x86_64 arm64 arm64e`.
  - **TV/iPhone project:** set on JuiceTrackeriOS only, in `project.yml`, because the other targets are tvOS, which Enhanced Security doesn't support.
- `ENABLE_HARDWARE_CHECKED_POINTER_ARITHMETIC_SLICE` on JuiceTrackeriOS: device builds are `arm64 arm64e arm64e.x1`.
- Hardened-process entitlements on JuiceTracker (Mac), in `JuiceTracker/JuiceTracker.entitlements`:
  - `com.apple.security.hardened-process`, with version string `2`
  - `hardened-heap`
  - `dyld-ro`
  - `platform-restrictions-string` `2`
  - `checked-allocations` with `soft-mode`

## Device builds

Since the paid team (CLFMJM5GY3), iPhone device builds carry the hardened-process entitlements from `iOS/JuiceTracker.entitlements`.
That file is `iOS/CarPlay.entitlements` without `carplay-audio`, which waits for Apple's approval; simulator builds keep using `CarPlay.entitlements`.

## Disabled settings

None.

## Deferred

- `checked-allocations.soft-mode` (Mac and iPhone):
  Memory tagging stays in soft mode, which logs simulated crash reports instead of terminating.
  Turn it off for enforcement once real hardware (an M5 Mac or A19 iPhone) has produced no reports.
- JuiceTrackerTV, JuiceTrackerTopShelf and JuiceTrackerWidget entitlements: tvOS and widget extensions aren't supported product types.
- Additional diagnostic settings, and the C/C++ compiler, analyzer and clang-tidy warnings: the project is all Swift, so they would do nothing.
