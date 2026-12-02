# IPCam Viewer · 桌面驗證版

[![CI](https://github.com/jeff1121/IpCamViewer/actions/workflows/ci.yml/badge.svg)](https://github.com/jeff1121/IpCamViewer/actions/workflows/ci.yml)

macOS（Apple Silicon）、Windows（x64）及 Linux（x64）原生桌面程式。Flutter 共用層提供觀看清單與監看牆；無需雲端服務，不提供 Web 或手機安裝檔。

| 目錄 | 用途 |
|---|---|
| `src` | Flutter 專案、macOS／Windows／Linux runner、依賴鎖定檔、Argon 主題（`lib/theme.dart`）與 Open Sans 字型 |
| `docs` | [試用與測試步驟](docs/verification.md) |
| `tests` | 單元、介面及原生 RTSP 播放整合測試 |
| `specs` | [第一版範圍與真機驗收條件](specs/macos-pilot.md) |
| `.github` | [CI](.github/workflows/ci.yml) 與其測試環境腳本 |

```sh
cd src
flutter pub get
flutter run -d macos --release     # 或 -d windows、-d linux
```

Linux 需要系統套件（Ubuntu／Debian）：建置用 `clang cmake ninja-build pkg-config libgtk-3-dev libmpv-dev libsecret-1-dev`；執行時需要 `libmpv2`、`libsecret-1-0`、中文字型（如 `fonts-noto-cjk`，沒有時中文會顯示成方塊），以及已登入解鎖的金鑰圈服務（GNOME 的 gnome-keyring、KDE Wallet 等）。Windows 需要 Visual Studio 的「使用 C++ 的桌面開發」。

Flutter 慣用的 `src/test` 與 `src/integration_test` 是指向 `tests/` 中實際測試的相對符號連結，只有一份測試原始碼。Windows 上 Git 預設把符號連結取出成純文字檔，需開啟 `core.symlinks`（及開發人員模式），或像 CI 一樣複製 `tests/unit`、`tests/integration_test`。
