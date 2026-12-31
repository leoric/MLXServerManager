# Distribution

## Release Assets

`scripts/release.sh` attaches two files to each GitHub Release:

- `MLXServerManager-<version>-AppleSilicon.dmg`
- `MLXServerManager-<version>-AppleSilicon.dmg.sha256`

The DMG contains `MLXServerManager.app` and a link to Applications. It must not contain runtime settings, model profiles, model files, Hugging Face cache, `.env`, `HF_TOKEN`, logs, or source files. Do not commit DMGs or other build output to Git.

See [BUILD.md](../BUILD.md#publish-a-release) for how to build and publish a release.

## Signing

By default the app is ad-hoc signed and not notarized, and the DMG is unsigned. Do not describe such a release as notarized. `scripts/build-installer.sh` signs and notarizes when a Developer ID is configured.

## Gatekeeper Quarantine Warning

macOS marks downloaded files as quarantined and blocks the first launch of an app that is not notarized. Open the app once, then go to **System Settings → Privacy & Security** and click **Open Anyway**.

macOS may instead report that `MLXServerManager` is damaged and can't be opened. This can be Gatekeeper rather than a corrupt file. Before removing the quarantine attribute, check that the DMG came from this project's GitHub Release and that its checksum matches:

```sh
shasum -a 256 -c MLXServerManager-<version>-AppleSilicon.dmg.sha256
```

Then copy the app to Applications and run:

```sh
xattr -dr com.apple.quarantine /Applications/MLXServerManager.app
```

## Zip Packaging

To package a zip by hand instead, see [BUILD.md](../BUILD.md#packaging-a-zip). `scripts/verify_release_asset.sh` checks zips only, not DMGs.
