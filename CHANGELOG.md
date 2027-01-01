# Changelog

All notable changes to Volume Split are documented here. Versions follow the `x.y` scheme described in the [README](README.md#versioning).

## [Unreleased]

## [1.1] - 2027-01-01

### Changed

- README: screenshots of the menu, of the Gatekeeper steps (Open Anyway) and of the audio permission prompt.

## [1.0] - 2027-01-01

### Changed

- Install instructions: recent Homebrew versions refuse casks from an untrusted third-party tap, so the README and the tap now include the one-time `brew trust elkwaet/volume-split` step.

## [0.9] - 2027-01-01

### Added

- Volume Split now has a logo: an application icon (Launchpad, Spotlight, Finder, the disk image) and a monochrome menu bar icon that follows the light or dark menu bar.
- The logo artwork is kept in `Resources/Logo`, and `scripts/make-icons.swift` rebuilds the icon files from it.

## [0.8] - 2027-01-01

### Changed

- The application file is now named `VolumeSplit.app` (no space). It is still shown as "Volume Split" in Launchpad, Spotlight and the menu bar. If you installed an earlier version by hand, delete the old `Volume Split.app` from Applications; "Launch at login" must be turned off and on again from the new copy.

### Added

- Each release now includes a disk image, `VolumeSplit-<version>.dmg`: open it and drag Volume Split onto the Applications shortcut.
- `scripts/bundle.sh --dmg` builds that disk image, and `DIST_DIR` lets it build somewhere else than `dist`.

## [0.7] - 2027-01-01

### Fixed

- When an application stopped playing and started again (a new `say`, a browser that restarts its audio), its volume came back to 100 % instead of the value you had chosen. The chosen volume is now shown in the menu even while the application is silent, and applied again as soon as it plays, within about a second.
- A volume could be lost when the audio permission was read as "undecided" by a running copy right after you allowed it: an undecided state no longer stops a volume from being applied or removes a running capture.
- Two copies of Volume Split running at once captured each other's sound and made applications cut out and crackle. A second copy now exits at once, and the app never lists or captures itself.
- Crackles when the Mac was busy: the audio callback now runs on the system's real-time audio thread.
- An unknown command line option no longer starts the app; it prints the list of options.

### Changed

- The self-tests start their test processes outside the app, so they can never touch a running copy.

## [0.6] - 2027-01-01

### Fixed

- Lowering an application's volume without the macOS audio permission silenced it completely and made it crackle: the capture was empty, yet the application was muted. The app now checks the permission first. If it is denied, nothing is captured, the sliders go back to where the volume really is, and the menu says "Audio permission missing" with an "Open System Settings…" entry.
- Taps are dropped, and the sound comes back, if the permission is withdrawn while they run, or if a capture stays silent while the permission is still not granted.
- Saved volumes are no longer applied at launch unless the permission is known to be granted, so macOS does not ask for it unexpectedly when the app starts.

### Added

- `Audio permission` line in the diagnostics report, and `VolumeSplit --permission` to print it.

### Notes

- The app is not signed with a developer certificate, so macOS treats every new build as a new application: after an update it may ask for the audio permission again.

## [0.5] - 2027-01-01

### Added

- Volumes are remembered: an application you lowered comes back at the same volume the next time it plays, even after restarting Volume Split.
- Click an application's icon to mute it; click again to restore its previous volume. A muted application shows "Muted".
- "Launch at login" entry in the menu.
- "Copy diagnostics" entry in the menu: copies a plain text report (versions, output device, playing and adjusted applications, end of the log) that can be pasted into a bug report.
- `VolumeSplit --selftest-restore`: headless check that a saved volume is applied again.

- `VolumeSplit --diagnostics`: prints the same report as "Copy diagnostics", without opening the menu.
- `VolumeSplit --selftest-watchdog <silent audio file>`: headless check of the silent-capture cap.

### Fixed

- A capture that stayed silent while its application was playing (for example a paused browser tab that still holds the audio output) was rebuilt every three seconds without end, instead of stopping after three attempts. Introduced in 0.4.

### Changed

- While a saved volume is waiting for its application to start, the app only listens for new audio processes; nothing else runs.

## [0.4] - 2027-01-01

### Added

- The volume follows you when the output device changes (headphones, Bluetooth, HDMI): every adjusted application is captured again on the new device.
- An application that starts a new audio process while it is adjusted (a new browser tab, for example) is covered automatically, so its sound never escapes at full volume.
- A capture that goes silent while its application is playing is rebuilt automatically, up to three times in a row.
- Adjusted applications are captured again after the Mac wakes from sleep.
- Quitting with `kill` or Ctrl-C now gives every application its normal sound back, like the Quit menu entry.
- `VolumeSplit --selftest-late`: headless check that the capture widens when a second process starts.

### Changed

- All of this only runs while at least one application is adjusted. With every slider at 100 % the app does nothing in the background.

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
