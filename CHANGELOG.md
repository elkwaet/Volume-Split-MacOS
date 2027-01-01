# Changelog

All notable changes to Volume Split are documented here. Versions follow the `x.y` scheme described in the [README](README.md#versioning).

## [Unreleased]

## [0.3] - 2027-01-01

### Added

- Each application in the menu now has a volume slider from 0 to 100 %, with the percentage next to it. Moving the slider changes the volume live.
- Volume changes glide over about 15 ms, so moving the slider makes no click.
- An application is only captured while its slider is below 100 %: putting it back to 100 % removes the capture and gives the original sound back untouched.
- `--selftest` now also checks a live volume change halfway through the test.

### Changed

- The click-to-halve behaviour of 0.2 is replaced by the sliders.

## [0.2] - 2027-01-01

### Added

- First real volume change: clicking an application in the menu halves its volume, clicking it again restores it. A check mark shows which applications are adjusted.
- The sound of an adjusted application is captured, muted at its source and played back through the current output device at the chosen level. The original sound only stays muted while Volume Split is running, so it comes back by itself if the app quits or crashes.
- An application that is adjusted stays in the menu even when it goes silent, so it can always be restored. Quitting an application removes its adjustment.
- Log file in `~/Library/Logs/VolumeSplit/volume-split.log`.
- `VolumeSplit --selftest <name> [gain] [seconds]`: headless check that taps a playing application and reports the measured levels, for troubleshooting.

### Notes

- The first time an application is adjusted, macOS asks for permission to record system audio. Until it is granted, the captured sound is silent.

## [0.1] - 2027-01-01

### Added

- The menu lists the applications that are playing sound, with their icons, sorted by name. The list is read when the menu opens and refreshed every second while it stays open; nothing runs in the background.
- Helper processes are grouped under their application: all the helpers of a browser appear as one line.
- Command line tools that play sound, such as `say`, are listed under their own name when no application owns them. Operating system daemons are left out.
- Menu bar application skeleton: status item with the app version and a Quit entry, no Dock icon.
- Universal build (Intel and Apple Silicon) through `scripts/bundle.sh`, with an ad hoc signature.
- Unit tests.
