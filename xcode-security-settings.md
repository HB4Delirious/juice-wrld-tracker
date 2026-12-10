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

## Disabled settings

None.

## Deferred

- Hardened-process entitlements on JuiceTrackeriOS **device** builds:
  Personal (free) development teams can't provision the Enhanced Security capability, and Xcode refuses to create the profile.
  The keys, including `checked-allocations`, `soft-mode` and `enforce-checked-pointer-arithmetic-overflow`, are in `iOS/CarPlay.entitlements`, which only simulator builds use.
  Revisit after joining the paid Apple Developer Program: point `CODE_SIGN_ENTITLEMENTS[sdk=iphoneos*]` in `project.yml` at a device entitlements file with these keys.
- `checked-allocations.soft-mode` (Mac and iPhone simulator):
  Memory tagging stays in soft mode, which logs simulated crash reports instead of terminating.
  Turn it off for enforcement once real hardware (an M5 Mac or A19 iPhone) has produced no reports.
- JuiceTrackerTV, JuiceTrackerTopShelf and JuiceTrackerWidget entitlements: tvOS and widget extensions aren't supported product types.
- Additional diagnostic settings, and the C/C++ compiler, analyzer and clang-tidy warnings: the project is all Swift, so they would do nothing.
