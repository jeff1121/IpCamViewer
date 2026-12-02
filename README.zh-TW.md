[English](README.md) | **繁體中文**

# IPCam Viewer

[![CI](https://github.com/jeff1121/IpCamViewer/actions/workflows/ci.yml/badge.svg)](https://github.com/jeff1121/IpCamViewer/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

IPCam Viewer 是免費、開源的桌面程式，用來觀看區域網路中的 IP 攝影機，原生支援 macOS、Windows 與 Linux。透過 ONVIF 尋找攝影機，或直接輸入 RTSP 位址，再於多畫面監看牆上同時觀看。

不需要雲端服務、帳號，也沒有使用統計。App 只連線到你加入的攝影機，攝影機清單加密存放在你自己的電腦上。

> **目前狀態：v0.1.0 早期版本。** 主要功能可用，三個平台都有自動化測試。真機測試目前只有 macOS 搭配一款攝影機（見[平台狀態](#平台狀態)）。歡迎回報問題與攝影機相容性。

## 目錄

- [功能](#功能)
- [平台狀態](#平台狀態)
- [安裝](#安裝)
- [使用方式](#使用方式)
- [隱私與安全](#隱私與安全)
- [已知限制](#已知限制)
- [從原始碼建置](#從原始碼建置)
- [測試與 CI](#測試與-ci)
- [專案結構](#專案結構)
- [版本紀錄](#版本紀錄)
- [參與貢獻](#參與貢獻)
- [授權](#授權)

## 功能

- **尋找區網中的攝影機**
  - 輸入單一 IP，可加連接埠（`192.168.1.101` 或 `192.168.1.101:8899`）。
  - 或輸入私有網段掃描，最大 /22（`192.168.1.0/24`）。
  - 未指定連接埠時，依序嘗試常見的 ONVIF 連接埠 80、8080、8000、2020、8899。
  - 也可用 WS-Discovery 自動探索同網段設備。
  - App 不會主動掃描，只探測你輸入的位址。
- **多種新增方式：** 選擇找到的 ONVIF 攝影機、輸入 ONVIF 裝置服務網址，或直接填 RTSP 位址（主串流，可再加子串流）。
- **先預覽再加入：** 確認看得到畫面，才加入觀看清單。
- **監看牆**
  - 版面：單畫面、3×3、4×4，攝影機較多時可分頁。
  - 多格時，有子串流的攝影機使用子串流；點選放大後改用主串流。
- **只有放大的畫面出聲：** 監看牆與預覽保持靜音。放大的攝影機播放其麥克風聲音，可用喇叭按鈕靜音／開聲。串流沒有音軌時會顯示提示，影像照常播放。電腦沒有音訊輸出裝置時也能播放影像。
- **加密的攝影機清單：** 名稱、串流網址、帳號與密碼存在 SQLCipher 加密資料庫，金鑰放在作業系統的憑證庫。
- **原生桌面程式：** 同一套 Flutter 程式碼，以 [media_kit](https://github.com/media-kit/media-kit)（libmpv）播放影像。

## 平台狀態

| 平台 | 安裝檔 | 已驗證的範圍 |
|---|---|---|
| macOS 12 以上（測試機為 Apple Silicon） | `IPCamViewer-macos.zip` | CI 自動化測試。日常使用真機攝影機（TP-Link Tapo C250）：探索、即時影像與加密儲存 |
| Windows 10／11 x64 | `IPCamViewer-windows-x64.zip` | 在 GitHub 提供的 Windows 虛擬機上跑自動化測試並啟動 Release 版，含真實 DPAPI 金鑰庫 |
| Linux x64（測試環境為 Ubuntu） | `IPCamViewer-linux-x64.tar.gz` | 在 GitHub 提供的 Ubuntu 虛擬機上跑自動化測試並啟動 Release 版，含真實 Secret Service 金鑰庫 |

Windows 與 Linux **尚未在實體電腦或真機攝影機上測試**，特別歡迎這兩個平台的使用回報。

## 安裝

到 [Releases](https://github.com/jeff1121/IpCamViewer/releases) 頁面下載對應平台的安裝檔。目前安裝檔尚未簽章。

- **macOS：** 解壓縮後把 `IPCam Viewer.app` 移到「應用程式」。App 尚未經 Apple 公證，第一次開啟會被擋下，請到 **系統設定 → 隱私權與安全性 → 強制打開**。系統詢問時請允許**區域網路**存取，ONVIF 探索需要這個權限。
- **Windows：** 解壓縮到任意資料夾，執行 `ip_cam_viewer.exe`。若 SmartScreen 警告發行者不明，選 **其他資訊 → 仍要執行**。
- **Linux：** 解開壓縮檔，執行 `IPCamViewer/ip_cam_viewer`。請先安裝執行所需套件（Ubuntu／Debian 套件名稱）：

  ```sh
  sudo apt install libmpv2 libsecret-1-0 gnome-keyring fonts-noto-cjk
  ```

  - App 把加密金鑰存在 Secret Service，所以登入的工作階段中必須有已解鎖的金鑰圈。GNOME Keyring 與 KDE Wallet 都是這樣運作。
  - 介面的中文需要 CJK 字型，例如 `fonts-noto-cjk`；沒有時中文會顯示成方塊。

## 使用方式

1. 按 **新增攝影機**。
2. 找到攝影機：
   - 在「IP 或網段」輸入位址後按 **掃描**，或按 **自動探索同網段設備（WS-Discovery）**。
   - 找不到時，可輸入 ONVIF 服務網址，或選 **手動 RTSP**。
3. 輸入攝影機的 ONVIF／RTSP 帳號密碼。有些設備要先在原廠 App 另外建立 ONVIF 使用者。
4. 按 **預覽**，看到畫面後按 **加入觀看清單**。
5. 在監看牆上：
   - 用格數選單切換版面。
   - 點畫面可放大並播放聲音，再按返回回到監看牆。
   - 右上角選單可移除攝影機。移除只刪除這台電腦上的紀錄，不會更動攝影機。

全螢幕請使用作業系統的視窗功能。介面目前為繁體中文，英文介面已列入規劃。

詳細操作步驟、儲存細節與疑難排解，請見 [docs/verification.md](docs/verification.md)。

## 隱私與安全

- **只在本機運作：** 沒有雲端轉送、帳號或使用統計。App 只連線到你掃描或加入的位址。
- **清單存放位置：** 存在目前使用者 App 資料夾中的 `cameras.db`：
  - macOS：App 沙盒容器。
  - Windows：`%LOCALAPPDATA%\IPCamViewer`。
  - Linux：`$XDG_DATA_HOME/ipcamviewer`（預設 `~/.local/share/ipcamviewer`）。
- **加密方式：** 使用 SQLCipher。256 位元金鑰在首次使用時產生，只存在作業系統的憑證庫：
  - macOS：登入鑰匙圈。
  - Windows：DPAPI。
  - Linux：Secret Service。
- **加密保護了什麼：** 只複製 `cameras.db` 而沒有該使用者的金鑰，無法開啟。缺少 SQLCipher 時 App 會拒絕執行，不會退回未加密的檔案。
- **密碼：** 密碼必須原文送給攝影機，所以採加密而非雜湊。帳密只在連線當下於記憶體中組進串流網址。
- **請在受信任的區網使用**，不要把攝影機連接埠開放到網際網路。

發現安全性問題？請透過 GitHub 的[私密漏洞回報](https://github.com/jeff1121/IpCamViewer/security)告知，不要開公開的 issue。

## 已知限制

- 支援的 ONVIF：Media1 設定檔，匿名或 WS-Security UsernameToken Digest。
- 只提供 Media2、要求 HTTP Digest、使用不同服務主機或時鐘偏差過大的攝影機，可能找不到或無法登入，請改用 **手動 RTSP**。
- 探索使用預設的 IPv4 多播介面。
- 聲音為單向（攝影機 → 電腦），沒有雙向對講。
- 沒有錄影、錄影回放、PTZ 控制，也不能從區網外遠端觀看。
- 沒有手機版或網頁版。
- 9 路或 16 路同時解碼的流暢度、長時間穩定度尚未測量。

## 從原始碼建置

需求：
- [Flutter](https://docs.flutter.dev/get-started/install) 3.47（stable）。
- macOS：Xcode 與 CocoaPods。
- Windows：Visual Studio 的「使用 C++ 的桌面開發」。
- Linux（Ubuntu／Debian）：

  ```sh
  sudo apt install clang cmake ninja-build pkg-config libgtk-3-dev libmpv-dev libsecret-1-dev
  ```

接著：

```sh
cd src
flutter pub get
flutter run -d macos --release      # 或 -d windows、-d linux
flutter build macos --release       # 或 windows、linux
```

建置時會自動下載預編的 SQLCipher 程式庫。

## 測試與 CI

```sh
cd src
flutter analyze
flutter test                                          # 單元與介面測試
flutter test -d macos integration_test/playback_test.dart
```

- **整合測試需要本機測試素材：** 一段以 HTTP 提供的測試影片，以及 [mediamtx](https://github.com/bluenviron/mediamtx) 產生的 RTSP 測試畫面，都在 127.0.0.1 上。`.github/scripts/fixtures.py` 會啟動它們，用法見 [docs/verification.md](docs/verification.md)。
- **每個 PR 與推送到 `main` 都會跑 CI：** [GitHub Actions](.github/workflows/ci.yml) 在 Linux、Windows、macOS 各有一個 job。每個 job 會：
  - 跑單元測試與整合測試；
  - 檢查真實的作業系統金鑰庫（Windows 與 Linux）；
  - 建置 Release；
  - 上傳安裝檔。

  CI 只使用 GitHub 提供的虛擬機，不連接真機攝影機。
- **測試原始碼只有一份：** `src/test` 與 `src/integration_test` 是指向 `tests/` 的符號連結。在 Windows 上需開啟 `core.symlinks`（及開發人員模式），或像 CI 一樣把 `tests/unit`、`tests/integration_test` 複製過去。

## 專案結構

| 目錄 | 內容 |
|---|---|
| `src` | Flutter App：`lib/` 程式碼、macOS／Windows／Linux runner、資源與依賴鎖定檔 |
| `tests` | 單元、介面及原生播放整合測試 |
| `docs` | [操作與驗證說明](docs/verification.md)、[放大畫面收音的設計筆記](docs/focused-audio.md) |
| `specs` | [第一版試行的範圍與驗收條件](specs/macos-pilot.md) |
| `.github` | [CI 流程](.github/workflows/ci.yml)與輔助腳本 |

## 版本紀錄

版本號採用[語意化版本](https://semver.org/lang/zh-TW/)。在 0.x 階段，次版本可能改變行為或儲存格式。每個版本列出與前一版的差異，新版放在最上面。英文版內容見 [README.md](README.md#release-notes)。

發布新版的步驟：
1. 在這裡和 `README.md` 加上該版的版本紀錄，修改 `src/pubspec.yaml` 的 `version:`，合併到 `main`。
2. 在該 commit 推送標籤 `vX.Y.Z`。

接著[發布流程](.github/workflows/release.yml)會：
- 確認標籤與 App 版本一致，且兩份 README 都有該版紀錄；
- 在三個平台建置並測試；
- 建立 GitHub Release，附上安裝檔、`SHA256SUMS.txt` 與版本紀錄。

標籤帶後綴（如 `v0.2.0-beta.1`）時會標為預先發行版。想先演練而不發布，可手動執行（Actions → Release → Run workflow），會跑完發布以外的所有步驟。

### v0.1.0 — 第一個公開版本

**與先前未公開的 macOS 試行版相比：**

- **新平台：** 除 macOS 外，新增 Windows（x64）與 Linux（x64）桌面版。
- **加密儲存**
  - 攝影機清單從單一鑰匙圈項目（帳密放在網址中），改存為 SQLCipher 加密的 `cameras.db`。金鑰放在作業系統憑證庫：鑰匙圈、DPAPI 或 Secret Service。
  - 帳號、密碼改為獨立欄位，不再存在串流網址中。
  - 首次啟動會自動搬移舊鑰匙圈清單，比對無誤後才刪除舊項目。
- **放大畫面出聲：** 只有放大的攝影機播放聲音，可切換靜音；串流無音訊時會提示。
- **探索修正**
  - 支援不接受分塊傳輸（chunked）HTTP 請求的攝影機，例如 Tapo C250，含非 ASCII 帳號。
  - 第一個連接埠逾時不再中斷掃描，因此能找到在後面連接埠（如 :2020）提供 ONVIF 的攝影機。
- **播放修正**
  - 硬體解碼器不可用、mpv 改用軟體解碼時，不再把串流誤判為「無法播放」。這個問題在 Windows 上發現。
  - 電腦沒有音訊輸出裝置時，照常播放影像。
  - Linux：沒有執行 PipeWire 服務時（只用 PulseAudio 的桌面，或完全沒有音訊服務），同時啟動多路攝影機不再凍結。mpv 嘗試 PipeWire 時 libpipewire 可能卡住；現在這種情況會跳過 PipeWire，改用 PulseAudio 或 ALSA 輸出聲音。
- **CI：** 每個 PR 都由 GitHub Actions 在三個平台上建置並測試，並上傳未簽章的安裝檔。

**已知問題：**
- 安裝檔未簽章，macOS 版未公證。
- Linux App 圖示尚未設定。
- Windows、Linux 尚未搭配真機攝影機測試。

<!--
下一版的範本（加在 v0.1.0 上方，README.md 也要同步）：

### vX.Y.Z — YYYY-MM-DD

**與 vA.B.C 相比：**
- 新增：...
- 變更：...
- 修正：...

**升級注意：** 使用者需要做的事（儲存格式變更、新的系統需求）。

**已知問題：** ...
-->

## 參與貢獻

本專案現在是、將來也會維持開源開放。Issue、PR 與討論都歡迎使用**英文或繁體中文**。

- **最有幫助的是攝影機相容性回報：** 請附上型號、韌體版本、作業系統，以及探索、登入、影像、聲音是否正常。**請勿貼出攝影機密碼、對外 IP，或含帳密的串流網址。**
- **送出 PR 前：** 請在 `src` 執行 `flutter analyze` 與 `flutter test`，CI 會在三個平台跑完整測試。
- **兩份 README 要同步：** 修改到使用者看得到的行為時，請同時更新 `README.md` 與 `README.zh-TW.md`，並在下一版的版本紀錄加上一行。只會寫其中一種語言也沒關係，請在 PR 中註明，其他人可以協助翻譯。
- **歡迎翻譯：** 文件或 App 介面的翻譯都歡迎。

## 授權

[MIT](LICENSE) © 2026 jeff1121。

內附的 Open Sans 1.10 字型採 [Apache License 2.0](https://www.apache.org/licenses/LICENSE-2.0) 授權，配色沿用 Argon Design System。

Release 安裝檔也包含各自授權的第三方程式庫，包括 Flutter、media_kit、libmpv、FFmpeg 與 SQLCipher。
