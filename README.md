# Volume Split

A tiny macOS menu bar app that lets you set the output volume of each application separately: lower Chrome without touching the voice of `say` in your terminal, or keep VLC loud while Spotify stays quiet.

It is built to stay light on resources and relies only on what macOS already provides (Core Audio process taps). No audio driver and no kernel extension to install.

> **Status: early development (v0.6).** The menu lists the applications that are playing sound, each with a volume slider from 0 to 100 %. See [CHANGELOG.md](CHANGELOG.md) for progress.

## Requirements

- macOS 14.2 or later
- Intel and Apple Silicon Macs (universal binary)

## Install

Volume Split is **not notarized by Apple**. macOS Gatekeeper will therefore warn you the first time you open it. This is expected for a free, open source app distributed without a paid developer account.

1. Download the latest `.zip` from the Releases page and unzip it.
2. Move `Volume Split.app` to `/Applications`.
3. Try to open it once. macOS blocks it.
4. Open **System Settings → Privacy & Security**, scroll down and click **Open Anyway** next to Volume Split.

If you prefer the command line, remove the quarantine flag instead:

```sh
xattr -dr com.apple.quarantine "/Applications/Volume Split.app"
```

### Audio permission

The first time Volume Split adjusts an application, macOS asks for permission to record system audio (listed under **Screen & System Audio Recording**). The app needs it to capture an application's sound and play it back at the volume you chose. Nothing is recorded to disk or sent anywhere.

If you answer "Don't Allow", Volume Split cannot change any volume and the menu says so; enable it in **System Settings → Privacy & Security → Screen & System Audio Recording** (*System Audio Recording Only*). Because the app is not signed with a developer certificate, macOS may ask again after an update.

## Troubleshooting

- The log is in `~/Library/Logs/VolumeSplit/volume-split.log`.
- If the menu says the audio permission is missing, or an application goes silent instead of quieter, check **System Settings → Privacy & Security → Screen & System Audio Recording** and make sure Volume Split is allowed under *System Audio Recording Only*.
- **Copy diagnostics** in the menu copies a report you can paste into a bug report. Without the menu: `"/Applications/Volume Split.app/Contents/MacOS/VolumeSplit" --diagnostics`.
- A headless check is available: while an application plays sound, run `"/Applications/Volume Split.app/Contents/MacOS/VolumeSplit" --selftest <application name>`. It prints the measured levels and a PASS or FAIL verdict.

## Build from source

You only need the Xcode Command Line Tools (no full Xcode).

```sh
cd app
swift build -c release        # debug-friendly build
swift test                    # unit tests
scripts/bundle.sh             # universal "Volume Split.app" in dist/, signed ad hoc
scripts/bundle.sh --zip       # same, plus a zip and its SHA-256
```

During development you can set `SIGN_IDENTITY` to a local self-signed certificate so macOS keeps the audio permission across rebuilds.

## Versioning

Versions look like `x.y` where `y` goes from 0 to 9: `0.1`, `0.2`, … `0.9`, `1.0`, `1.1`, … The single source of truth is the [VERSION](VERSION) file.

## License

[MIT](LICENSE)
