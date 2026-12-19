<p align="center"><img src="docs/icon.png" width="88" alt=""></p>
<h1 align="center">Pulso</h1>
<p align="center">Switch external display modes and track GPU use and thermal pressure from the Mac menu bar.</p>
<p align="center">
  <strong><a href="https://github.com/facundoPri/pulso/releases/download/v0.3.0/Pulso-0.3.0-macOS.zip">Download Pulso 0.3.0 for Mac</a></strong>
  · <a href="https://github.com/facundoPri/pulso/releases/latest">Latest release and checksum</a>
</p>
<p align="center">macOS 13 or later · Apple silicon and Intel · English</p>

Choose a sharper desktop for work, a higher refresh rate for a game, or your own combination of resolution and refresh rate. Pulso reads the modes macOS offers over the video connection. **No USB data cable, monitor utility or vendor driver is required.**

<p align="center">
  <img src="docs/profiles.png" width="330" alt="Display profiles for a connected monitor with GPU utilization and thermal state">
  <img src="docs/editor.png" width="330" alt="Profile editor showing the highest desktop resolution available at 120 Hz">
</p>

## Get started

1. Download the ZIP above, unzip it and drag **Pulso.app** to **Applications**.
2. Open Pulso. Click the display icon in the menu bar. The app runs without a Dock icon.
3. Connect a monitor in extended desktop mode. If several are connected, choose one from the display menu. If control is paused, select a profile or click **Enable** to use automatic rules.

Pulso is signed locally (ad hoc) and has not been notarized by Apple. If macOS blocks the first launch, verify the source before proceeding. [Apple’s guide to opening an app from an unidentified developer](https://support.apple.com/guide/mac-help/mh40616/mac) explains the per-app option. You can also build Pulso from source.

To check the downloaded archive, put the release’s ZIP and checksum file in the same folder and run `shasum -a 256 -c Pulso-0.3.0-macOS.zip.sha256` there.

## Create your own profile

1. Click **New Profile** and give it a unique name.
2. Set **Refresh rate** first. **Desktop resolution** then lists only the sizes and scales available at that rate.
3. Choose a size, or click **Highest at … Hz** to pick the largest available desktop at that refresh rate. If the display offers 3840 × 2160 at 120 Hz, you can select that combination.
4. Click **Save** to add the profile, or **Save & Apply** to use it immediately in manual mode. Editing a profile already in use updates the active mode.
5. Use the pencil next to a saved profile to rename, adjust or delete it. Deletion removes associated app rules.

Profiles are saved for the display that offered the mode. If you switch cables and a saved mode disappears, the profile stays available to edit. Automatic rules fall back to Daily when their requested mode is unavailable. The size in the editor is the logical desktop size. HiDPI may render at a higher resolution than the signal sent over the cable.

## Built-in profiles

| Profile | How Pulso picks a mode |
| --- | --- |
| Daily | Keeps the reference desktop size and scale at up to 60 Hz. |
| Work | Keeps size and scale, preferring 100 Hz and then 120 Hz. Falls back to another compatible rate or Daily. |
| Eco | Uses a smaller desktop with the same aspect ratio and pixel density. Interface elements appear larger. |
| Smooth | Looks for a rate near 75 Hz at the same logical size. Pixel density may change. |
| Gaming | Prefers 120 Hz among compatible modes from 100 to 240 Hz. May reduce resolution or sharpness. |

Each row shows the actual combination available on the selected connection. Switching modes can briefly blank the screen. A higher refresh rate does not guarantee a matching frame rate in a game.

## Rules and battery protection

<img src="docs/settings.png" width="320" alt="Automatic profile selection, app rules and power protection">

- Open **Rules & Settings** and select a default profile. Click **Add** to assign a profile to a running app. Your saved profiles appear alongside the built-in options.
- Most rules follow the frontmost app. Gaming and detected Wine executables keep their rules active until the app exits, so switching windows does not repeatedly change the display. Some Wine process names may be truncated.
- Choosing a profile manually pauses automatic rules. Turn **Automatic** back on to resume them.
- On battery, on an unknown power source, in Low Power Mode or under serious or critical thermal pressure, Pulso limits managed modes to 60 Hz. Higher rates become eligible again after 30 stable seconds.
- Pulso manages one external display at a time. If another app changes the mode, Pulso pauses. When switching displays or quitting, it attempts to restore the original mode if it still controls the display. macOS may then restore its session settings. The built-in display is read-only.

## Compatibility and privacy

Pulso requires a safe fallback of 60 Hz or less at the reference desktop size and scale. The Mac, monitor, adapter, cable and scaling determine which modes macOS advertises. Mirrored displays, some virtual displays, unusual scales and modes with an unknown refresh rate may be unavailable. Pulso does not create custom timings or adjust panel settings such as overdrive.

GPU samples come from IOKit every five seconds with the panel closed and every 1.5 seconds while open. A one-minute history stays in memory. The percentage measures GPU activity, not wattage. A dash indicates a missing reading. Thermal state reflects macOS thermal pressure, not the temperature of the monitor or adapter.

Settings, app rules and display identifiers for saved profiles stay on your Mac. To apply rules, Pulso checks running applications and the relevant Wine process names for your account. The app works offline and does not send telemetry.

### Tested hardware

Pulso 0.3.0 was tested on a MacBook Air M5 with an **LG UltraGear 27GP950-B** over HDMI. A custom profile was created, reloaded, applied at 120 Hz, edited to 75 Hz and deleted. The following physical signals were confirmed in macOS without sending monitor control commands over USB.

| Desktop | Signal reported by macOS |
| --- | --- |
| 2560 × 1440 HiDPI | 3840 × 2160 at 60 Hz |
| 2560 × 1440 Standard | 2560 × 1440 at 74.97 Hz |
| 1920 × 1080 Standard | 1920 × 1080 at 120 Hz |

The tested adapter did not offer 4K at 120 Hz. Automated tests cover a simulated 4K 120 Hz display, portrait and ultrawide modes, power limits, saved profiles and migration of earlier rules. The Intel binary is included but has not been tested on Intel hardware.

## Development

Build with Xcode’s macOS tools and Swift Package Manager from the repository root.

| Command | Result |
| --- | --- |
| `swift test` | Run the test suite without changing display settings. |
| `./script/build_and_run.sh` | Build and open the menu bar app. |
| `./script/build_and_run.sh --build-only` | Build `dist/Pulso.app` for the local architecture. |
| `./script/build_and_run.sh --release` | Build an ad hoc signed universal app, ZIP and SHA-256 checksum in `dist/`. |
| `swift run pulso-cli status` | Inspect one active external display from the terminal. |

For command-line control, quit the menu bar app before running `swift run pulso-cli follow work`. Replace `work` with `daily`, `eco`, `smooth` or `gaming` as needed. Press Control-C to stop. The UI lives in `Sources/Bar`, profile logic in `Sources/Profiles` and power source detection in `Sources/Panel`.
