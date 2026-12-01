# IPCam Viewer · macOS 驗證版

[![CI](https://github.com/jeff1121/IpCamViewer/actions/workflows/ci.yml/badge.svg)](https://github.com/jeff1121/IpCamViewer/actions/workflows/ci.yml)

此階段只建置 macOS Apple Silicon 原生桌面程式。Flutter 共用層提供觀看清單與監看牆；無需雲端服務，不提供 Web 或手機安裝檔。

| 目錄 | 用途 |
|---|---|
| `src` | Flutter 專案、macOS runner、依賴鎖定檔、Argon 主題（`lib/theme.dart`）與 Open Sans 字型 |
| `docs` | [試用與測試步驟](docs/verification.md) |
| `tests` | 單元、介面及原生 RTSP 播放整合測試 |
| `specs` | [第一版範圍與真機驗收條件](specs/macos-pilot.md) |

```sh
cd src
flutter pub get
flutter run -d macos --release
```

Flutter 慣用的 `src/test` 與 `src/integration_test` 是指向 `tests/` 中實際測試的相對符號連結，只有一份測試原始碼。
