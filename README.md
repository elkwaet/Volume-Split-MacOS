<p align="center">
  <img src="Resources/Logo/volumesplit-logo.png" width="128" alt="Volume Split logo">
</p>

# Volume Split

A tiny macOS menu bar app that lets you set the output volume of each application separately: lower Chrome without touching the voice of `say` in your terminal, or keep VLC loud while Spotify stays quiet.

It is built to stay light on resources and relies only on what macOS already provides (Core Audio process taps). No audio driver and no kernel extension to install.

> **Status: v1.0.** The menu lists the applications that are playing sound, each with a volume slider from 0 to 100 %. See [CHANGELOG.md](CHANGELOG.md) for progress.

<p align="center">
  <img src="docs/images/menu.png" width="315" alt="The Volume Split menu: one slider per application that is playing sound">
</p>

## Requirements

- macOS 14.2 or later
- Intel and Apple Silicon Macs (universal binary)

## Install

### With Homebrew

```sh
brew tap elkwaet/volume-split
brew trust elkwaet/volume-split
brew install --cask volume-split
```

Recent Homebrew versions refuse to load casks from third-party taps until you trust them (`Refusing to load cask … from untrusted tap`). `brew trust` is that one-time confirmation, and it only applies to this tap. Older Homebrew versions do not have the command: skip that line.

### With the disk image

1. Download `VolumeSplit-<version>.dmg` from the Releases page and open it.
2. Drag **VolumeSplit** onto the **Applications** shortcut. The app is named *Volume Split* in Launchpad and Spotlight.
3. Eject the disk image, then open Volume Split from Launchpad or Spotlight.

A `.zip` is also attached to each release: unzip it and move `VolumeSplit.app` to `/Applications`.

### First launch and Gatekeeper

Volume Split is **not notarized by Apple**. macOS Gatekeeper will therefore warn you the first time you open it when it comes from the disk image or the zip (the Homebrew cask removes that warning for you). This is expected for a free, open source app distributed without a paid developer account.

1. Try to open the app once. macOS blocks it.
2. Open **System Settings → Privacy & Security**, scroll down and click **Open Anyway** next to Volume Split.

<p align="center">
  <img src="docs/images/gatekeeper-open-anyway.png" width="462" alt="System Settings, Privacy and Security: the Open Anyway button next to the blocked VolumeSplit app">
</p>

3. Confirm with **Open Anyway** in the dialog that follows.

<p align="center">
  <img src="docs/images/gatekeeper-dialog.png" width="245" alt="macOS dialog asking to open VolumeSplit, with the Open Anyway button">
</p>

If you prefer the command line, remove the quarantine flag instead:

```sh
xattr -dr com.apple.quarantine "/Applications/VolumeSplit.app"
```

### Audio permission

The first time Volume Split adjusts an application, macOS asks for permission to record system audio (listed under **Screen & System Audio Recording**). The app needs it to capture an application's sound and play it back at the volume you chose. Nothing is recorded to disk or sent anywhere. Click **Allow**.

<p align="center">
  <img src="docs/images/audio-permission.png" width="350" alt="macOS asking to allow VolumeSplit to record system audio">
</p>

If you answer "Don't Allow", Volume Split cannot change any volume and the menu says so; enable it in **System Settings → Privacy & Security → Screen & System Audio Recording** (*System Audio Recording Only*). Because the app is not signed with a developer certificate, macOS may ask again after an update.

## Troubleshooting

- The log is in `~/Library/Logs/VolumeSplit/volume-split.log`.
- If the menu says the audio permission is missing, or an application goes silent instead of quieter, check **System Settings → Privacy & Security → Screen & System Audio Recording** and make sure Volume Split is allowed under *System Audio Recording Only*.
- **Copy diagnostics** in the menu copies a report you can paste into a bug report. Without the menu: `"/Applications/VolumeSplit.app/Contents/MacOS/VolumeSplit" --diagnostics`.
- A headless check is available: while an application plays sound, run `"/Applications/VolumeSplit.app/Contents/MacOS/VolumeSplit" --selftest <application name>`. It prints the measured levels and a PASS or FAIL verdict.

## Build from source

You only need the Xcode Command Line Tools (no full Xcode).

```sh
cd app
swift build -c release        # debug-friendly build
swift test                    # unit tests
scripts/bundle.sh             # universal VolumeSplit.app in dist/, signed ad hoc
scripts/bundle.sh --zip       # same, plus a zip and its SHA-256
scripts/bundle.sh --dmg       # same, plus a disk image (drag to Applications)
```

The icons are generated from `Resources/Logo/volumesplit-logo.png` with `swift scripts/make-icons.swift Resources/Logo/volumesplit-logo.png Resources`.

During development you can set `SIGN_IDENTITY` to a local self-signed certificate so macOS keeps the audio permission across rebuilds.

## Versioning

Versions look like `x.y` where `y` goes from 0 to 9: `0.1`, `0.2`, … `0.9`, `1.0`, `1.1`, … The single source of truth is the [VERSION](VERSION) file.

## License

[MIT](LICENSE)
