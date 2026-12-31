# Building MLX Server Manager

MLX Server Manager is a native macOS SwiftUI app. It has no third-party package dependencies, no CocoaPods/Carthage setup, and no code generation step. Everything needed to build it is in `MLXServerManager.xcodeproj`.

## Requirements

| Requirement | Details |
| --- | --- |
| Mac | Apple Silicon (`arm64`) is the supported development target. |
| macOS | The deployment target is **macOS 15.0**. Build on macOS 15 or later. |
| Xcode | **Xcode 26 or later.** The project was last upgraded with Xcode 26.x and the app target uses `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`, which needs the Swift 6.2 toolchain that ships with Xcode 26. Older Xcode versions will fail to compile or to open the project. |
| Command line tools | `xcode-select --install`, or select Xcode with `sudo xcode-select -s /Applications/Xcode.app`. |
| Apple Developer account | Not required. See [Code signing](#code-signing). |

Check your toolchain:

```sh
xcodebuild -version
swift --version
sw_vers -productVersion
```

You do **not** need `mlx-lm` or Rapid-MLX installed to build the app. They are only needed to run a model server from the app. The app does not bundle them or any model files.

## Get the source

```sh
git clone https://github.com/leoric/MLXServerManager.git
cd MLXServerManager
```

Or download and unzip `https://github.com/leoric/MLXServerManager/archive/refs/heads/main.zip`.

Use the repository's source, not the GitHub Release asset. The Release asset (`MLXServerManager-vXX.X.X-unsigned.zip`) is a prebuilt app, not source.

## Project layout

```text
MLXServerManager.xcodeproj    Xcode project (one app target, one unit test target)
MLXServerManager/             App source (Models, Services, ViewModels, Views, Assets)
MLXServerManagerTests/        XCTest unit tests and fixtures
scripts/                      Build, test, release, icon and verification scripts
docs/                         Design and distribution documentation
```

The project has two targets:

- `MLXServerManager`: the app (`com.yoinkun.MLXServerManager`).
- `MLXServerManagerTests`: unit tests, hosted by the app.

There are no checked-in shared schemes. Xcode and `xcodebuild` create the `MLXServerManager` scheme automatically. To confirm:

```sh
xcodebuild -project MLXServerManager.xcodeproj -list
```

## Build in Xcode

1. Open `MLXServerManager.xcodeproj`.
2. Select the `MLXServerManager` scheme and the **My Mac** destination.
3. Choose **Product → Build** (⌘B), or **Product → Run** (⌘R) to build and launch.
4. To use a Release build, choose **Product → Scheme → Edit Scheme… → Run → Build Configuration → Release**.

If Xcode reports a signing error, see [Code signing](#code-signing).

## Build from the command line

The scripts below wrap the common tasks and can be run from any directory. The raw `xcodebuild` commands follow.

| Script | What it does |
| --- | --- |
| `scripts/build-local.sh` | Release build, ad-hoc signed, at `build/local/MLXServerManager.app` |
| `scripts/run-tests.sh` | Unit tests, showing only problems and a result line |
| `scripts/build-installer.sh` | DMG installer and SHA-256 file in `build/` |
| `scripts/release.sh` | Version bump, tag, DMG and GitHub release |

### Local build and install

```sh
scripts/build-local.sh             # build only
scripts/build-local.sh --install   # build and move to /Applications
scripts/build-local.sh --verbose   # show xcodebuild's output
```

`--install` keeps the app already in `/Applications` as a copy named after its version and build, such as `MLXServerManager 60.0.0 (1).app`. Quit the running app first. Delete old copies when you no longer need them, so that macOS does not open one of them by mistake.

### Debug

```sh
xcodebuild \
  -project MLXServerManager.xcodeproj \
  -scheme MLXServerManager \
  -configuration Debug \
  -destination 'platform=macOS' \
  -derivedDataPath build/DerivedData \
  CODE_SIGNING_ALLOWED=NO \
  build
```

### Release

```sh
xcodebuild \
  -project MLXServerManager.xcodeproj \
  -scheme MLXServerManager \
  -configuration Release \
  -destination 'platform=macOS' \
  -derivedDataPath build/DerivedData \
  CODE_SIGNING_ALLOWED=NO \
  build
```

A successful build ends with `** BUILD SUCCEEDED **`. Notes about multiple destinations, skipped bitcode stripping, or skipped App Intents metadata extraction are expected and harmless.

### Where the app ends up

```text
build/DerivedData/Build/Products/Debug/MLXServerManager.app
build/DerivedData/Build/Products/Release/MLXServerManager.app
```

Launch it with:

```sh
open -n build/DerivedData/Build/Products/Release/MLXServerManager.app
```

`build/` and `DerivedData` are build artifacts and must stay out of Git. If you prefer, point `-derivedDataPath` at a directory outside the repository, such as `/tmp/MLXServerManagerDerivedData`.

## Run the tests

```sh
xcodebuild test \
  -project MLXServerManager.xcodeproj \
  -scheme MLXServerManager \
  -destination 'platform=macOS' \
  -derivedDataPath build/DerivedData \
  CODE_SIGNING_ALLOWED=NO
```

In Xcode, press ⌘U.

To run a single test class while iterating, add `-only-testing`:

```sh
xcodebuild test \
  -project MLXServerManager.xcodeproj \
  -scheme MLXServerManager \
  -destination 'platform=macOS' \
  -derivedDataPath build/DerivedData \
  -only-testing:MLXServerManagerTests/ServerLifecycleCoordinatorTests \
  CODE_SIGNING_ALLOWED=NO
```

The tests use fakes for process management and network checks. They do not start `mlx_lm.server` or Rapid-MLX, and they do not run model inference. See [docs/testing.md](docs/testing.md) for the manual test checklists.

### Test script

```sh
scripts/run-tests.sh
scripts/run-tests.sh -only-testing:MLXServerManagerTests/ServerLifecycleCoordinatorTests
```

| Option | Effect |
| --- | --- |
| `-v`, `--verbose` | Show all `xcodebuild` output (through `xcpretty` if installed) |
| `-s`, `--summary` | Print the result bundle's test summary after the run |
| `-o`, `--summary-only` | Print the summary of the previous run without testing |
| `-w`, `--write-coverage` | Collect code coverage and write `coverage.log` |

The full log is in `build/test.log` and the result bundle in `build/TestResults.xcresult`. Other arguments are passed to `xcodebuild`.

## Code signing

The project is set to automatic signing and contains a hard-coded `DEVELOPMENT_TEAM` belonging to the original author. You cannot use that team. Pick one of these:

**Unsigned build (simplest, recommended for local use and CI).** Pass `CODE_SIGNING_ALLOWED=NO`, as in the commands above. The app runs normally on the Mac that built it.

**Sign with your own team.** In Xcode, open the `MLXServerManager` target, then **Signing & Capabilities**, and choose your team. Or from the command line:

```sh
xcodebuild \
  -project MLXServerManager.xcodeproj \
  -scheme MLXServerManager \
  -configuration Release \
  -derivedDataPath build/DerivedData \
  DEVELOPMENT_TEAM=<YOUR_TEAM_ID> \
  build
```

Do not commit changes to the team ID if you are preparing a contribution; keep those edits local.

The app target has **App Sandbox disabled** and **Hardened Runtime enabled**. The sandbox must stay off because the app launches a user-configured local server executable and stops only the process it started. Do not re-enable it to fix a signing problem.

### Gatekeeper

An unsigned app built on your own Mac opens without trouble. If you copy it to another Mac or download it in a browser, macOS may quarantine it. After verifying where it came from, you can clear the flag:

```sh
xattr -dr com.apple.quarantine /path/to/MLXServerManager.app
```

Published builds are not notarized. `scripts/build-installer.sh` can sign and notarize if you have a Developer ID (see [Build a DMG](#build-a-dmg)). See [docs/distribution.md](docs/distribution.md) and [docs/distribution_build.md](docs/distribution_build.md) for the unsigned distribution policy.

## Build a DMG

```sh
brew install create-dmg            # optional: without it the DMG window is plain
scripts/build-installer.sh
```

The result is `build/MLXServerManager-<version>-AppleSilicon.dmg` and a `.sha256` file next to it. The version is the tag on `HEAD`; on any other commit the file is named `dev-<commit>` and the app keeps the project's version. The script empties `build/` first, apart from `DerivedData`.

| Option | Effect |
| --- | --- |
| `--version <x.y.z>` | Set the version |
| `--build <n>` | Set the build number (default: the project's) |
| `--adhoc` | Ad-hoc sign even if a Developer ID is configured |
| `--bypass-notary` | Sign with the Developer ID without notarizing |
| `--verbose` | Show full build output |

By default the app is ad-hoc signed, without Hardened Runtime, and not notarized. macOS blocks the first launch of a downloaded copy: allow it under **System Settings → Privacy & Security → Open Anyway**.

To sign and notarize, store the notary credentials once and set both variables:

```sh
xcrun notarytool store-credentials MLXServerManager \
  --apple-id <email> --team-id <TEAM_ID> --password <app-specific-password>
export MLXSM_TEAM_ID=<TEAM_ID>
export MLXSM_DEVELOPER_ID="Developer ID Application: <name> (<TEAM_ID>)"
scripts/build-installer.sh
```

The window background is drawn by `scripts/dmg-background.swift` from `screenshots/main-dashboard-v2.2.png`.

## Publish a release

```sh
brew install gh create-dmg
gh auth login
scripts/release.sh 61.0.0          # add --yes to skip the confirmation
```

Run it on an up-to-date `main` with no uncommitted changes. It:

1. Sets the app's version and build number in the Xcode project and commits them as `chore(release): v61.0.0`. The build number goes up by the number of commits since the last tag, not counting `build:` and `chore:` commits (at least 1).
2. Tags the commit and builds the DMG.
3. Asks before publishing, then pushes `main` and the tag and creates the GitHub release with the DMG and its checksum.

If you decline or the build fails, the tag and version commit are removed. There is no automatic update feed; users download new versions from GitHub.

## Packaging a zip

`scripts/release.sh` publishes a DMG. To package a plain zip of the `.app` by hand instead, use `ditto`, which preserves macOS metadata better than `zip`:

```sh
cd build/DerivedData/Build/Products/Release
ditto -c -k --sequesterRsrc --keepParent MLXServerManager.app MLXServerManager-unsigned.zip
shasum -a 256 MLXServerManager-unsigned.zip
```

To check an asset against the project's expectations, use:

```sh
bash scripts/verify_release_asset.sh <zip-path> <expected-version> [expected-sha256]
```

Never commit `.app` bundles, zip archives, `.dSYM` files, or `DerivedData`.

## Regenerating the app icon (optional)

Only needed if you change the icon source image. Requires macOS (it uses `sips`):

```sh
bash scripts/generate_app_icon.sh
```

By default it reads `scripts/icon/MLX-source.png` and rewrites `MLXServerManager/Assets.xcassets/AppIcon.appiconset`.

Then redraw the small sizes, which otherwise turn muddy: this drops the circuit traces below 256 px and enlarges the letters.

```sh
python3 -m venv .venv
.venv/bin/pip install numpy opencv-python-headless pillow
.venv/bin/python scripts/generate-small-icons.py
```

The positions in the script match the current artwork; adjust them if you replace the source image.

## Troubleshooting

**"Signing for 'MLXServerManager' requires a development team."** Use `CODE_SIGNING_ALLOWED=NO`, or set your own team as described in [Code signing](#code-signing).

**Compile errors about actor isolation or unknown build settings.** Your Xcode is too old. Install Xcode 26 or later and run `xcode-select -s` to point at it.

**"Unable to find a destination matching the provided destination specifier."** Use `-destination 'platform=macOS'`. If `xcodebuild` still complains, run `xcodebuild -showdestinations -project MLXServerManager.xcodeproj -scheme MLXServerManager`.

**The scheme is not found.** Run `xcodebuild -project MLXServerManager.xcodeproj -list`. The scheme is generated automatically; make sure you are passing the `.xcodeproj` and not the parent folder.

**Stale results after switching Xcode versions or branches.** Delete your derived data directory (`rm -rf build/DerivedData`) and rebuild.

**The app launches but cannot start a model.** That is a runtime setup issue, not a build problem. Set the executable path to your `mlx_lm.server` or `rapid-mlx` in the app's settings, and use the app's diagnostics to check it.

## Before you open a pull request

- Build with no new warnings and run the full test suite.
- Keep user-specific absolute paths, secrets, settings files, model files, logs, and build output out of the commit. See [AGENTS.md](AGENTS.md) and [CONTRIBUTING.md](CONTRIBUTING.md).
- Keep English and Japanese user-facing text paired.
