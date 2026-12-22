---
sidebar_position: 12
title: Capturing Screenshots
---

# Capturing Screenshots

Capture App Store screenshots directly from iOS/iPadOS simulators using UI tests. Replaces [fastlane snapshot](https://docs.fastlane.tools/actions/snapshot/).

## Quick start

```bash
ascelerate screenshot init                  # Create config and helper in ascelerate/
ascelerate screenshot                       # Capture screenshots
```

## Set up with an AI coding agent

Capturing takes a UI test target, the screenshot helper, a screenshot mode with demo content in the app, the tests themselves and the configuration. A coding agent can set all of it up:

```bash
ascelerate screenshot setup-prompt          # Print the setup instructions
ascelerate screenshot setup-prompt --copy   # Copy them to the clipboard
```

Paste the instructions into a coding agent working in the project (Claude Code, Codex, Cursor, Xcode's coding assistant…). They start from what the project already has (projects, schemes, UI test targets, localizations, configuration, helper version, installed simulators), so running the command again shows what's left. They also cover device frames, which you download from Apple's [design resources](https://developer.apple.com/design/resources/) (Product Bezels).

`--design` prints the instructions for a design generator instead: a small web app in `app-store-screenshots/` that turns the framed screenshots into App Store images with headlines in every language, exported for `ascelerate apps media upload` (see [Media](media.md#designing-app-store-images)).

## Commands

### Run

```bash
ascelerate screenshot                       # Capture screenshots
ascelerate screenshot run                   # Same as above
ascelerate screenshot --json-events         # Progress as JSON Lines events on stdout
```

Always uses `ascelerate/screenshot.yml` in the current directory.

`--json-events` is for other tools following a run: stdout carries one JSON object per line (`start`, `build`, `language`, `device` with steps such as `testing`, `passed`, `failed` and `collected`, and `finished` with every result), and the readable progress moves to stderr.

### Init

```bash
ascelerate screenshot init
```

Creates both `ascelerate/screenshot.yml` and `ascelerate/ScreenshotHelper.swift` in the `ascelerate/` directory. Prompts for confirmation before writing (`-y` skips it). Won't overwrite existing files.

### Create helper

```bash
ascelerate screenshot create-helper         # Generates ScreenshotHelper.swift
ascelerate screenshot create-helper -o CustomHelper.swift
ascelerate screenshot create-helper -o UITests/ScreenshotHelper.swift -y   # Overwrite without asking
```

### Frame

```bash
ascelerate screenshot frame                    # Frame screenshots with device bezels
```

Frames captured screenshots using device bezel images. Uses the `frameDevice` and `deviceBezel` settings from the config. Can be run independently after capturing screenshots.

### Doctor

```bash
ascelerate screenshot doctor                   # Check config and environment
ascelerate screenshot doctor --json            # The same as JSON
```

Validates the screenshot configuration and environment: checks config file, project/workspace existence, xcodebuild and simctl availability, simulator devices, helper file version, device bezel files, and output directories. Shows a checklist with pass/fail/warning indicators. With `--json` it prints the configuration (scheme, devices, languages, output directory) and each check with its status (`pass`, `warn` or `fail`).

## Config (`ascelerate/screenshot.yml`)

```yaml
workspace: MyApp.xcworkspace
# project: MyApp.xcodeproj               # Use project instead of workspace
scheme: AppUITests
devices:
  - simulator: iPhone 17 Pro Max
    # frameDevice: true
    # deviceBezel: ./bezels/iPhone 17 Pro Max.png
  - simulator: iPad Pro 13-inch (M5)
    # frameDevice: true
    # deviceBezel: ./bezels/iPad Pro 13-inch (M5).png
languages:
  - en-US
  - de-DE
outputDirectory: ./screenshots
# framedOutputDirectory: ./screenshots/framed
clearPreviousScreenshots: true
eraseSimulator: false
localizeSimulator: true
overrideStatusBar: true
darkMode: false
disableAnimations: true
waitAfterBoot: 0
# waitAfterEraseAndReboot: 30           # Extra wait for first-run system alerts
# statusBarArguments: "--time '9:41' --dataNetwork wifi"
# testWithoutBuilding: true               # Skip build, use existing xctestrun
# cleanBuild: false
# headless: false                         # Don't open simulator windows (DeviceHub / Simulator.app)
# helperPath: AppUITests/ScreenshotHelper.swift
# launchArguments:
#   - -ui_testing
# configuration: Debug                    # Build configuration
# testplan: MyTestPlan                    # Xcode test plan name
# numberOfRetries: 0                     # Retry failed languages (erase + reboot simulator)
# stopAfterFirstError: false             # Stop after the first failure (the language in progress finishes first)
# reinstallApp: com.example.MyApp       # Uninstall this app (bundle ID) before tests
# disableAssetDownloads: false           # Disable mobileassetd (no Siri/keyboard/ML asset downloads; also blocks on-device ML assets)
# xcargs: SWIFT_ACTIVE_COMPILATION_CONDITIONS=SCREENSHOTS
```

## UITest usage

Add `ScreenshotHelper.swift` to your UITest target:

```swift
override func setUp() {
    setupScreenshots(app)
    app.launch()
}

func testScreenshots() {
    screenshot("01-home")
    app.buttons["Settings"].tap()
    screenshot("02-settings")
}
```

Your app can detect screenshot mode via:

```swift
if ProcessInfo.processInfo.arguments.contains("-ASC_SCREENSHOT") {
    // Show demo data, hide debug UI, etc.
}
```

`disableAnimationsIfNeeded()` turns off animations when `disableAnimations` is enabled in the config. It runs in the app, not the UI test: the helper file carries it for copying into the app's code, and the tests launch the app with `-ASC_DISABLE_ANIMATIONS` when the option is on. Call it once at launch:

```swift
// In the app (for example in the App's init or the app delegate's launch):
func disableAnimationsIfNeeded() {
    if ProcessInfo.processInfo.arguments.contains("-ASC_DISABLE_ANIMATIONS") {
        UIView.setAnimationsEnabled(false)
    }
}
```

### iPhone Duo

On the iPhone Duo simulator (Xcode 27.1+), `setHinge(.open)` unfolds the device and `setHinge(.closed)` folds it, then waits for the system to move the app to the matching display, so the next `screenshot()` captures that display. The simulator always boots folded.

```swift
func testScreenshots() {
    screenshot("01-folded")
    setHinge(.open)
    screenshot("02-unfolded")
}
```

Unfolded, many apps lay out as they do on iPad, but `UIDevice.current.userInterfaceIdiom` in the test runner still reports `.phone`. To pick the right path in your tests, check `ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] == "iPhone19,4"`.

:::caution
There is no official API for the hinge. The helper sends the same input event as Device Hub's hinge slider, so a future Xcode release may break it.
:::

## How it works

1. Builds once with `build-for-testing` (or skips if `testWithoutBuilding: true`)
2. For each language: boots all simulators, silences the iOS 26 "Ready for Apple Intelligence" banner (and `mobileassetd` if `disableAssetDownloads` is set), localizes, overrides status bar
3. Runs tests concurrently across devices
4. If `numberOfRetries` is set and any device fails: erases failed simulators, re-localizes, reboots, and retries
5. Collects screenshots from per-device cache to output directory
6. Frames screenshots with device bezels (if `frameDevice` is enabled)
7. Errors skip and continue — error logs saved to output

## Output

```
screenshots/
├── en-US/
│   ├── iPhone 17 Pro Max-01-home.png
│   ├── iPhone 17 Pro Max-02-settings.png
│   └── iPad Pro 13-inch (M5)-01-home.png
└── de-DE/
    └── ...
```

## Device framing

Frame captured screenshots with Apple device bezels.

:::info
Device bezels are not included with ascelerate — download them from [Apple Product Bezels](https://developer.apple.com/design/resources/#product-bezels) (requires an Apple Developer account). The download is a DMG file containing PNG bezels for all current devices.
:::

### Setup

1. Download the Product Bezels DMG from [Apple Design Resources](https://developer.apple.com/design/resources/#product-bezels)
2. Extract the bezel PNG files to a folder in your project (e.g. `./bezels/`)
3. Enable framing per device in the config:

```yaml
devices:
  - simulator: iPhone 17 Pro Max
    frameDevice: true
    deviceBezel: ./bezels/iPhone 17 Pro Max.png
  - simulator: iPad Pro 13-inch (M5)
    frameDevice: false
```

A device can list several bezels. Each screenshot is framed with the bezel whose screen area matches its size, so an iPhone Duo's folded screenshots get the closed frame and its unfolded ones get the open frame:

```yaml
devices:
  - simulator: iPhone Duo
    frameDevice: true
    deviceBezel:
      - ./bezels/iPhone Duo - Outer Closed Portrait.png
      - ./bezels/iPhone Duo - Inner Open Landscape.png
```

Landscape screenshots use a landscape bezel if one is listed, otherwise the portrait bezel rotated.

### Output

Framed screenshots are saved to `framedOutputDirectory` (defaults to `{outputDirectory}/framed`):

```
screenshots/framed/
├── en-US/
│   └── iPhone 17 Pro Max-01-home.png
└── de-DE/
    └── ...
```

A screenshot that can't be framed, or a device without a usable bezel, makes the command exit with 1 after the rest is done. Framed screenshots of devices no longer in the configuration are kept and named.

Only devices with `frameDevice: true` are framed. Framing runs automatically after each language during `screenshot run`, or standalone via `screenshot frame`.

## Options

| Option | Description |
|---|---|
| `clearPreviousScreenshots` | Remove the language folder's previous screenshots (`*.png`) and error logs before collecting, only if every device produced screenshots; the folder goes too when nothing else is in it |
| `eraseSimulator` | Erase simulator before each language |
| `localizeSimulator` | Set simulator language/locale per language |
| `overrideStatusBar` | Override status bar (9:41, full bars, Wi-Fi) |
| `statusBarArguments` | Custom `xcrun simctl status_bar` arguments |
| `darkMode` | Enable dark mode on simulators (`true`); `false` or left out sets light mode, so every run captures a known appearance |
| `disableAnimations` | Disable animations during tests |
| `waitAfterBoot` | Seconds to wait after simulator boot (default: 0) |
| `waitAfterEraseAndReboot` | Extra seconds to wait when the simulator is in a fresh state — first language of the run, or any time the simulator was erased (via `eraseSimulator: true` or a retry). Gives first-run system alerts time to appear before screenshots. (The iOS 26 "Ready for Apple Intelligence" banner is suppressed automatically and needs no wait.) |
| `testWithoutBuilding` | Skip build, use existing xctestrun file |
| `cleanBuild` | Run `clean` before building |
| `headless` | Don't open the simulator windows (DeviceHub in Xcode 27, Simulator.app before) |
| `helperPath` | Path to ScreenshotHelper.swift for version checking |
| `launchArguments` | Extra launch arguments passed to the app (an entry with spaces is split into several; there's no quoting) |
| `configuration` | Build configuration (default: Release) |
| `derivedDataPath` | Where Xcode's build products are, when they aren't in the project's folder in `~/Library/Developer/Xcode/DerivedData` |
| `testplan` | Xcode test plan name |
| `numberOfRetries` | Number of times to retry failed languages — erases the simulator, re-localizes, reboots, and reruns tests. Only retries failed devices. Retried results are marked in the summary table. |
| `stopAfterFirstError` | Stop after the first failure: the language in progress finishes on every device, the later languages aren't tried (a failed simulator preparation counts too); languages never tried show as not run |
| `reinstallApp` | The bundle ID of the app to uninstall before running the tests (a fresh install) |
| `disableAssetDownloads` | Disable the simulator's `mobileassetd` so it stops downloading gigabytes of Siri, keyboard, and ML assets into freshly erased simulators. Also blocks on-device ML assets some apps need (e.g. text recognition), so leave it off if your screenshots depend on those. Applied on every prep, since an erase resets it. |
| `xcargs` | Extra arguments passed to `xcodebuild` (quoted arguments are kept together) |
| `frameDevice` | Enable device bezel framing for this device (per-device) |
| `deviceBezel` | Path to the device bezel PNG file, or a list of paths; each screenshot uses the bezel that fits its size (per-device) |
| `runtime` | Pins the simulator when a device of that name is on several runtimes: a version such as `26.5` (per-device). Without it, the newest runtime's device is used, and `doctor` warns |
| `udid` | Pins one simulator by its UDID (per-device) |
| `framedOutputDirectory` | Output directory for framed screenshots (default: `{outputDirectory}/framed`) |

Unknown keys are refused, by the run and by `doctor`, with the nearest known key suggested (`numberOfRetrys`: did you mean `numberOfRetries`?). A device listed twice, or `framedOutputDirectory` equal to `outputDirectory`, is refused too. Paths may start with `~`.

## More options

Options the examples above don't show:

- `screenshot run` `--languages`: only these of the configured languages (comma-separated, or the option repeated)
- `screenshot create-helper` `--output`: where to write the helper file (default: the configuration's `helperPath`, else `ascelerate/ScreenshotHelper.swift`)
