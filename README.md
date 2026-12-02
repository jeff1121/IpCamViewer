**English** | [繁體中文](README.zh-TW.md)

# IPCam Viewer

[![CI](https://github.com/jeff1121/IpCamViewer/actions/workflows/ci.yml/badge.svg)](https://github.com/jeff1121/IpCamViewer/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

IPCam Viewer is a free, open-source desktop app for watching IP cameras on your local network. It runs natively on macOS, Windows and Linux. It finds cameras with ONVIF or takes an RTSP address you enter, then shows them on a multi-camera monitor wall.

There is no cloud service, account or telemetry. The app only talks to the cameras you add, and it stores your camera list encrypted on your own computer.

> **Status: v0.1.0, an early release.** The main features work and are covered by automated tests on all three platforms. Real-camera testing so far covers one camera model on macOS (see [Platform status](#platform-status)). Bug reports and camera compatibility reports are very welcome.

## Contents

- [Features](#features)
- [Platform status](#platform-status)
- [Install](#install)
- [Using the app](#using-the-app)
- [Privacy and security](#privacy-and-security)
- [Known limitations](#known-limitations)
- [Build from source](#build-from-source)
- [Tests and CI](#tests-and-ci)
- [Project layout](#project-layout)
- [Release notes](#release-notes)
- [Contributing](#contributing)
- [License](#license)

## Features

- **Find cameras on your network**
  - Scan a single IP, optionally with a port (`192.168.1.101` or `192.168.1.101:8899`).
  - Or scan a private subnet up to /22 (`192.168.1.0/24`).
  - Without a port, the scan tries the common ONVIF ports 80, 8080, 8000, 2020 and 8899.
  - Or use automatic WS-Discovery on the same network segment.
  - Nothing is scanned until you ask, and only the addresses you enter are probed.
- **Add a camera your way:** pick a discovered ONVIF camera, enter the ONVIF device service URL, or type the RTSP addresses (main stream plus an optional sub-stream).
- **Preview before adding.** Check the picture first, then add the camera to your watch list.
- **Monitor wall**
  - Layouts: single view, 3×3 and 4×4, with paging when there are more cameras.
  - The grid uses each camera's sub-stream when there is one. Clicking a camera enlarges it and switches to the main stream.
- **Sound in the enlarged view only.** The wall and previews stay muted. The enlarged camera plays its microphone audio, and a speaker button mutes or unmutes it. Streams without audio say so and keep playing video. Computers without a sound device still play video.
- **Encrypted camera list.** Camera names, stream addresses, usernames and passwords are stored in a SQLCipher-encrypted database. The key is kept in the operating system's credential store.
- **Native desktop apps.** One Flutter code base, with video playback by [media_kit](https://github.com/media-kit/media-kit) (libmpv).

## Platform status

| Platform | Package | What has been verified |
|---|---|---|
| macOS 12 or later (Apple Silicon tested) | `IPCamViewer-macos.zip` | Automated tests on CI. Daily use with a real camera (TP-Link Tapo C250): discovery, live video and encrypted storage |
| Windows 10/11 x64 | `IPCamViewer-windows-x64.zip` | Automated tests and release-build launch on GitHub-hosted Windows VMs, including the real DPAPI key store |
| Linux x64 (Ubuntu/Debian tested) | `IPCamViewer-linux-x64.tar.gz` | Automated tests and release-build launch on GitHub-hosted Ubuntu VMs, including the real Secret Service key store |

Windows and Linux have **not yet been tested on physical machines or with real cameras**. Reports from those platforms are especially useful.

## Install

Download the package for your platform from the [Releases](https://github.com/jeff1121/IpCamViewer/releases) page. The packages are not code-signed yet.

- **macOS:** unzip and move `IPCam Viewer.app` to Applications. The app is not notarized, so macOS blocks the first launch. Open it once from **System Settings → Privacy & Security → Open Anyway**. Allow **Local Network** access when asked; ONVIF discovery needs it.
- **Windows:** unzip anywhere and run `ip_cam_viewer.exe`. SmartScreen may warn about an unknown publisher: choose **More info → Run anyway**.
- **Linux:** extract the archive and run `IPCamViewer/ip_cam_viewer`. Install the runtime packages first (Ubuntu/Debian names):

  ```sh
  sudo apt install libmpv2 libsecret-1-0 gnome-keyring fonts-noto-cjk
  ```

  - The app keeps its encryption key in the Secret Service, so a keyring must be running and unlocked in your session. GNOME Keyring and KDE Wallet both work this way.
  - A CJK font such as `fonts-noto-cjk` is needed for the Chinese text in the interface; without one it shows as boxes.

## Using the app

1. Click **新增攝影機** (Add camera).
2. Find the camera:
   - Enter an IP or subnet and press **掃描** (Scan), or use **自動探索同網段設備（WS-Discovery）**.
   - If the camera is not found, enter its ONVIF service address or choose **手動 RTSP** (Manual RTSP).
3. Enter the camera's ONVIF or RTSP username and password. Some cameras need a separate ONVIF user created in the vendor's app.
4. Press **預覽** (Preview). When you see the picture, press **加入觀看清單** (Add to watch list).
5. On the monitor wall:
   - Change the layout from the grid menu.
   - Click a camera to enlarge it with sound, and click back to return to the wall.
   - Remove cameras from the menu at the top right. Removing a camera only deletes it from this computer, not from the camera.

Full screen uses the operating system's window controls. The interface is currently in Traditional Chinese; an English UI is planned.

For the step-by-step guide, storage details and troubleshooting, see [docs/verification.md](docs/verification.md) (Traditional Chinese).

## Privacy and security

- **Local only:** no cloud relay, no account, no analytics. The app connects only to the addresses you scan or add.
- **Where the camera list lives:** in `cameras.db` in your user's app data folder:
  - macOS: the app sandbox container.
  - Windows: `%LOCALAPPDATA%\IPCamViewer`.
  - Linux: `$XDG_DATA_HOME/ipcamviewer` (default `~/.local/share/ipcamviewer`).
- **How it is encrypted:** with SQLCipher. The 256-bit key is created on first use and kept only in your OS credential store:
  - macOS: the login Keychain.
  - Windows: DPAPI.
  - Linux: Secret Service.
- **What the encryption protects:** a copy of `cameras.db` without your user's key cannot be opened. The app refuses to run without SQLCipher rather than fall back to an unencrypted file.
- **Passwords:** they are encrypted rather than hashed, because they must be sent to the camera as typed. They are added to the stream URL only in memory, at connect time.
- **Use on a trusted network.** Do not expose camera ports to the internet.

Found a security problem? Please report it privately through GitHub's [private vulnerability reporting](https://github.com/jeff1121/IpCamViewer/security) instead of a public issue.

## Known limitations

- Supported ONVIF: Media1 profiles, anonymous or WS-Security UsernameToken Digest.
- Cameras that only offer Media2, require HTTP Digest, use a different service host or have a large clock skew may not be found or logged into. Use **Manual RTSP** for those.
- Discovery uses the default IPv4 multicast interface.
- Audio is one-way: camera to computer. There is no two-way talk.
- There is no recording, playback of stored footage, PTZ control, or remote access from outside the local network.
- No mobile or web version.
- Smoothness with 9 or 16 streams decoding at once, and long-running stability, have not been measured yet.

## Build from source

Requirements:
- [Flutter](https://docs.flutter.dev/get-started/install) 3.47 (stable).
- On macOS: Xcode and CocoaPods.
- On Windows: Visual Studio with **Desktop development with C++**.
- On Linux (Ubuntu/Debian):

  ```sh
  sudo apt install clang cmake ninja-build pkg-config libgtk-3-dev libmpv-dev libsecret-1-dev
  ```

Then:

```sh
cd src
flutter pub get
flutter run -d macos --release      # or -d windows, -d linux
flutter build macos --release       # or windows, linux
```

The prebuilt SQLCipher library is downloaded during the build.

## Tests and CI

```sh
cd src
flutter analyze
flutter test                                          # unit and widget tests
flutter test -d macos integration_test/playback_test.dart
```

- **Integration tests need local fixtures.** These are a test video served over HTTP and an RTSP test pattern from [mediamtx](https://github.com/bluenviron/mediamtx), both on 127.0.0.1. `.github/scripts/fixtures.py` starts them; see [docs/verification.md](docs/verification.md).
- **CI runs on every pull request and push to `main`.** [GitHub Actions](.github/workflows/ci.yml) runs a job on each of Linux, Windows and macOS. Each job:
  - runs the unit tests and the integration tests;
  - checks the real OS key store (Windows and Linux);
  - makes a release build;
  - uploads the packages.

  CI uses only GitHub-hosted VMs and never touches a real camera.
- **Tests live in one place.** `src/test` and `src/integration_test` are symlinks to `tests/`. On Windows, enable `core.symlinks` (and Developer Mode), or copy `tests/unit` and `tests/integration_test` into place as CI does.

## Project layout

| Folder | Contents |
|---|---|
| `src` | The Flutter app: `lib/` code, macOS/Windows/Linux runners, assets and dependency lock file |
| `tests` | Unit, widget and native playback integration tests |
| `docs` | [User and verification guide](docs/verification.md), [focused-view audio design notes](docs/focused-audio.md) |
| `specs` | [Scope and acceptance criteria of the first pilot](specs/macos-pilot.md) |
| `.github` | [CI workflow](.github/workflows/ci.yml) and its helper scripts |

Most design and verification documents are currently in Traditional Chinese. Translations are welcome.

## Release notes

Versions follow [Semantic Versioning](https://semver.org/). While the version is 0.x, minor versions may change behavior or storage. Each release lists its changes against the previous release, newest first. The same notes appear in [README.zh-TW.md](README.zh-TW.md#版本紀錄).

To publish a release:
1. Add its notes here and in `README.zh-TW.md`, set `version:` in `src/pubspec.yaml`, and merge to `main`.
2. Push a tag `vX.Y.Z` on that commit.

The [release workflow](.github/workflows/release.yml) then:
- checks that the tag matches the app version and that both READMEs have notes for it;
- builds and tests all three platforms;
- publishes the GitHub release with the packages, `SHA256SUMS.txt` and these notes.

A tag with a suffix, such as `v0.2.0-beta.1`, becomes a pre-release. To rehearse a release without publishing, run the workflow by hand (Actions → Release → Run workflow); it runs every step except the publish.

### v0.1.0 — first public release

**Changes from the earlier, unreleased macOS pilot:**

- **New platforms:** Windows (x64) and Linux (x64) desktop apps, alongside macOS.
- **Encrypted storage**
  - The camera list moved from a single Keychain item, which kept credentials inside the URLs, to a SQLCipher-encrypted `cameras.db`. The key is kept in the OS credential store: Keychain, DPAPI or Secret Service.
  - Usernames and passwords are now separate fields and are never saved inside stream URLs.
  - The first launch migrates the old Keychain list automatically and verifies it before deleting the old item.
- **Sound for the enlarged camera:** only the enlarged camera plays audio, with a mute toggle. Streams without audio show a notice.
- **Discovery fixes**
  - Cameras that reject chunked HTTP requests, such as the Tapo C250, now work, including with non-ASCII usernames.
  - Scanning no longer stops when the first port times out, so cameras that offer ONVIF on a later port (such as :2020) are found.
- **Playback fixes**
  - Streams are no longer marked "cannot play" when the hardware video decoder is unavailable and mpv falls back to software decoding. This was seen on Windows.
  - Computers without a sound output device still play video.
  - Linux: when no PipeWire server is running (a PulseAudio-only desktop, or no sound server at all), the app no longer freezes while starting several cameras at once. libpipewire could hang when mpv tried PipeWire; the app now skips PipeWire in that case and plays sound through PulseAudio or ALSA.
- **CI:** GitHub Actions builds and tests all three platforms on every pull request and uploads unsigned packages.

**Known issues:**
- Packages are unsigned, and the macOS app is not notarized.
- The Linux app icon is not set yet.
- Windows and Linux are untested with real cameras.

<!--
Template for the next release (add it above v0.1.0, and the same in README.zh-TW.md):

### vX.Y.Z — YYYY-MM-DD

**Changes from vA.B.C:**
- Added: ...
- Changed: ...
- Fixed: ...

**Upgrade notes:** anything users must do (storage changes, new requirements).

**Known issues:** ...
-->

## Contributing

This project is and will stay open source. Contributions in **English or Traditional Chinese** are both welcome, in issues, pull requests and discussions.

- **Camera compatibility reports** help most. Include the model, firmware, OS and whether discovery, login, video and audio worked. **Never post camera passwords, public IP addresses or stream URLs that contain credentials.**
- **Before opening a pull request**, run `flutter analyze` and `flutter test` in `src`. CI will run the full suite on all three platforms.
- **Keep both READMEs in step.** If you change user-facing behavior, update both `README.md` and `README.zh-TW.md`, and add a line to the next release's notes. If you can only write one language, say so in the pull request and someone can help translate.
- **Translations** of the docs or the app interface are welcome.

## License

[MIT](LICENSE) © 2026 jeff1121.

The bundled fonts are Open Sans 1.10 under the [Apache License 2.0](https://www.apache.org/licenses/LICENSE-2.0), and the color palette follows the Argon Design System.

The release packages also include third-party libraries under their own licenses. These include Flutter, media_kit, libmpv, FFmpeg and SQLCipher.
