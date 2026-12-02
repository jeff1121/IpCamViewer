# 操作與驗證

## 開始

從 `worktree/src` 執行：

```sh
flutter pub get
flutter run -d macos --release     # 或 -d windows、-d linux
```

Windows 與 Linux 需要的系統套件見 [README](../README.md)。

按 **新增攝影機**，在 **IP 或網段** 輸入單一 IP（如 `192.168.1.101`，可加連接埠 `192.168.1.101:8899`）或私有網段（如 `192.168.1.0/24`，最大 /22），按 **掃描**；過程中可按 **停止**。App 只對輸入的位址送出未驗證的 ONVIF `GetSystemDateAndTime`，未指定連接埠時依序嘗試 80、8080、8000、2020、8899。也可按 **自動探索同網段設備（WS-Discovery）**。在 macOS 詢問時允許區域網路存取。選相機後，輸入設備的 ONVIF 帳密（有些設備要另外建立 ONVIF 使用者），按 **預覽**，看到影像後按 **加入觀看清單**。也可以選 **手動 RTSP**，填相機文件所列的主串流、可選的子串流，以及獨立的帳密欄位。觀看清單存放在目前使用者自己的 App 資料夾中、以 SQLCipher 加密的 `cameras.db`（見下方「帳密儲存」）。請在受信任的區網使用，不要把相機連接埠開放到網際網路。

點監看牆的格數選單切換版面，點畫面可放大，從放大模式可返回原頁。全螢幕使用作業系統的視窗功能（macOS 綠色按鈕、Windows／Linux 最大化）。右上角的移除選單可刪除本機清單項目。

監看牆（含預設一格）和新增攝影機預覽保持靜音。點選監看牆畫面進入「放大檢視」，才會播放該路串流的聲音；右下角的喇叭可靜音／開聲，返回監看牆即靜音。若顯示「此串流無音訊」，可切換主／副串流比較，影像仍可觀看。電腦沒有可用的音訊輸出裝置時，影像照常播放、不出聲，不會被當成串流失敗。

### 帳密儲存

- **位置（每位使用者一份）**：macOS 為沙盒容器 `~/Library/Containers/org.localviewer.ipCamViewer/Data/Library/Application Support/org.localviewer.ipCamViewer/cameras.db`；Windows 為 `%LOCALAPPDATA%\IPCamViewer\cameras.db`；Linux 為 `$XDG_DATA_HOME/ipcamviewer/cameras.db`（未設定時用 `~/.local/share`）。不放在安裝目錄或共用資料夾。
- **加密**：首次使用時產生 256 位元隨機金鑰，只存於目前使用者的系統憑證庫：macOS 為登入鑰匙圈；Windows 為 `%APPDATA%\org.localviewer\IPCam Viewer\flutter_secure_storage.dat`，以該使用者的 DPAPI 加密；Linux 為 Secret Service（如 gnome-keyring）中屬性 `account=org.localviewer.ipCamViewer.secureStorage` 的項目，需登入並解鎖金鑰圈，以原始金鑰 `PRAGMA key` 開啟 SQLCipher。App 啟動資料庫前會確認 `PRAGMA cipher_version`；若程式庫不是 SQLCipher 就拒絕執行，不會退回未加密。只複製 `cameras.db` 而沒有該使用者的金鑰無法開啟；金鑰遺失或不符時 App 顯示錯誤，不覆寫原檔、不重建金鑰。
- **欄位**：每台攝影機一列，含 ID、名稱、主／副串流網址（不含帳密）、帳號、密碼。帳密只在連線時於記憶體中組進播放網址。密碼需原文送給攝影機，所以加密而非雜湊。
- **從舊版搬移**：舊版把整份清單（帳密在網址中）存在鑰匙圈項目 `org.localviewer.watchlist.v1`。新版首次啟動時，在單一交易中寫入暫存資料庫，關閉、重新開啟並逐筆比對；一致才換成 `cameras.db`，並再比對一次後才刪除舊項目。任何一步失敗都保留舊項目、不留下資料庫，下次啟動再試。

若搜尋不到，確認相機的 ONVIF 探索已開啟、Mac 及相機不是在隔離的 Wi-Fi/VLAN，並到「系統設定 → 隱私權與安全性 → 區域網路」檢查權限。可以手動輸入 ONVIF 服務位址或改用 RTSP。搜尋失敗不等於播放失敗。若有相機但沒有畫面，先確認 RTSP 網址能在同台 Mac 的播放器開啟，再排查帳密與編碼。

## 此次驗證結果

- Apple Silicon（arm64）上以 Flutter 3.47.0 完成 Release 建置；產物為包含 arm64 的 Universal macOS App。播放器外掛目前透過 CocoaPods 整合，建置有外掛警告但成功產出。
- `flutter analyze` 無問題，40 個單元／介面測試通過（含 12 個加密儲存測試，使用暫存資料夾與記憶體假金鑰庫，不碰真鑰匙圈）。回歸測試涵蓋不接受分塊傳輸的攝影機（含非 ASCII 帳號的預覽請求），以及第一個埠逾時、後面的埠才提供 ONVIF 的情境。
- Tapo C250 真機：macOS 新增攝影機介面只輸入 IP 即能找到並填入 `:2020/onvif/device_service`；指定埠、多主機掃描流程（只含該相機和本機回環）也通過。無帳密時，`GetCapabilities` 成功，`GetProfiles` 回 `ter:NotAuthorized`，兩條 RTSP 串流回 `401`。這確認服務可達，未驗證該真機登入或實際影格。
- macOS 原生整合測試通過：一路 H.264 RTSP（320×240、10 fps）從預覽加入清單，預覽與監看牆均收到影格，並切換 9／16 格。未驗證 9／16 路同時解碼或長時間穩定度。
- 加密儲存：Release App 內含 `sqlcipher.framework`。沙盒內整合測試確認 SQLCipher 可用、資料夾位於 App 容器；聲音整合測試確認播放器拿到的是記憶體中組好帳密的網址，而清單中的網址不含帳密。真機 App 首次啟動時，舊鑰匙圈清單搬移到加密 `cameras.db`：檔頭不是 `SQLite format 3`，系統 `sqlite3` 回報 `file is not a database`，舊項目已刪除、新金鑰項目存在（只查屬性，未讀取密碼）。重新啟動後，App 從加密資料庫載入清單，以組好的帳密對 C250 建立 RTSP 連線並持續收到影像資料；重新開啟不會改動資料庫檔。使用者目視確認搬移後畫面正常、清單完整。
- `playback_test.dart` 已在本機（下載 mediamtx v1.21.4 並核對 sha256）與 CI 上通過。
- Windows（x64）與 Linux（x64）：只在 GitHub Actions 的虛擬機上驗證（見下節），未在實體電腦或真機攝影機上測試。三個平台的單元測試、加密儲存、真實金鑰庫（Windows DPAPI、Linux Secret Service）、放大聲音與 RTSP 播放整合測試全部通過；Release 版能啟動並顯示主畫面（CI 截圖已人工檢視，中文正常顯示）。Windows 與 Linux 的整合測試走與 Release 相同的硬體貼圖路徑（Windows 為 ANGLE，Linux 為 Mesa OpenGL 軟體實作）。
- 跨平台時修正的問題：mpv 在沒有可用硬體解碼器的 Windows 電腦上，嘗試硬體解碼失敗後會記錄 `vd: Failed to allocate AVHWDeviceContext` 並改用軟體解碼；media_kit 會把它當成播放錯誤回報，舊版因此把仍可播放的串流標成「無法播放串流」。現在只有開啟／讀取串流失敗（`file`、`stream`、`cplayer`、`ffmpeg tcp:`）才結束播放，解碼器訊息不算；真正無法解碼時由 15 秒無影格逾時處理。找不到 HTTP 檔、RTSP 路徑不存在、連線被拒仍在 0.1 秒內判定失敗（macOS 本機實測）。電腦沒有音訊輸出裝置時也照常播放影像。
- Linux 沒有 PipeWire 服務時偶發凍結（已修正）：GitHub 的 Linux 虛擬機沒有任何音訊服務。media_kit 建立每個播放器時都會訂閱 mpv 的 `audio-device-list`，mpv 為此會逐一試過所有音訊輸出（PipeWire 優先），不受 `ao` 設定影響。連不上 PipeWire 時，libpipewire 1.6.2 的 `pw_thread_loop_stop` 偶爾永遠等待（PipeWire 執行緒停在 `epoll_wait`，收不到停止訊號）；App 主執行緒接著對同一個播放器呼叫 `mpv_hook_add` 而卡住，整個 App 凍結（CI 看門狗的 gdb 堆疊）。第一版修正只在開串流時把 `ao` 設成 `pulse,alsa`，擋不到建立播放器時的這次嘗試，CI 重跑 6 次仍有 3 次卡住。現在改在 Linux 啟動程式（`linux/runner/main.cc`）最前面處理：若 libpipewire 找不到 PipeWire socket（`$PIPEWIRE_RUNTIME_DIR`、`$XDG_RUNTIME_DIR` 或 `$USERPROFILE` 下的 `pipewire-0`，或 `/run/pipewire/pipewire-0`；設定了 `PIPEWIRE_REMOTE` 則不處理），就把 `SPA_PLUGIN_DIR` 設為 `/dev/null`，讓 libpipewire 在啟動執行緒之前就失敗，mpv 改用 PulseAudio 或 ALSA。有 PipeWire 的一般桌面不受影響。在 Ubuntu 26.04 容器（libpipewire 1.6.2、libmpv 0.41.0，無音訊服務，每個行程 16 個播放器、共 36 個行程）以 libmpv 小程式重現：只訂閱 `audio-device-list`（`ao=pulse,alsa`）時 31／36 卡住；以實際的 `main.cc` 編譯（App 本體換成同一迴圈）時，無 socket 兩輪皆 0／36，放一個假 socket 讓修正不生效時 34／36；播放時 PipeWire 優先的情境，未修正 14／36、修正後 4 輪皆 0／36。未修正時以 gdb 抓到的卡住行程都停在 `pw_thread_loop_stop`。修正後以 60 秒逾時再跑 8 輪，有 5／288 個行程停住；保留完整堆疊的 3 個，與完全不碰 PipeWire 的對照組（`ao=pulse,alsa`、未修正，4 輪 3／144）的 3 個情形相同：沒有任何 PipeWire 堆疊，mpv 執行緒都閒置，主執行緒在測試程式自己等待播放結束事件的迴圈裡。這是測試程式本身的問題，不是 App 的凍結（App 凍結時主執行緒卡在 mpv 呼叫中）。另有一輪早期的 7／36（20 秒逾時）未保留堆疊，推測同屬此類，未證實。GitHub CI：第一版修正的 Linux 重跑 6 次有 3 次凍結；新修正（399c214）的 CI 與發佈預演各跑一次，再各重跑 Linux 3 次，共 8 次全部通過。重現程式未收進專案。
- Linux 的中文介面需要系統安裝 CJK 字型，否則顯示成方塊（CI 第一次截圖即如此；已列入 README 的執行需求）。Linux App 圖示尚未設定。

## GitHub Actions CI

`.github/workflows/ci.yml` 在推送到 `main`、PR 及手動觸發時執行，全部使用 GitHub 提供的虛擬機，不連區網、不接真機：

| Job | 內容 |
|---|---|
| Linux unit, integration and release build（ubuntu-latest） | `flutter analyze`、40 個單元測試；Xvfb 虛擬螢幕與私有 D-Bus、已解鎖的 gnome-keyring 中跑四個整合測試（含真實 Secret Service 金鑰測試）；建置 Release、啟動截圖並上傳 `IPCamViewer-linux-x64.tar.gz` |
| Windows unit, integration and release build（windows-latest） | 40 個單元測試、四個整合測試（含真實 DPAPI 金鑰測試）；建置 Release、啟動截圖並上傳 `IPCamViewer-windows-x64.zip`。Windows 會把測試符號連結取出成純文字檔，先複製成實際資料夾 |
| macOS unit, integration and release build（macos-latest） | 40 個單元測試、三個整合測試；建置 Release、確認含 `sqlcipher.framework`，上傳 `IPCamViewer-macos.zip`（未公證，下載後 Gatekeeper 會阻擋） |

- 測試素材由 `.github/scripts/fixtures.py` 在 127.0.0.1 上提供（HTTP 測試影片、mediamtx RTSP 測試畫面），不連區網、不接真機。安裝檔保存 14 天，未簽章。
- 真實金鑰庫測試：Windows 用系統 DPAPI（PowerShell `ProtectedData.Unprotect`，不經外掛）確認金鑰檔不含明文金鑰、以目前使用者的 DPAPI 解密後含金鑰，刪除後不再含金鑰；兩個平台都確認資料庫檔與暫存檔中沒有金鑰或攝影機密碼，沒有金鑰時無法開啟資料庫；Linux 用 `secret-tool` 直接查 Secret Service 確認項目存在、刪除後消失。Linux 的金鑰圈用固定的拋棄式密碼解鎖，只用於 CI 虛擬機。
- 每個整合測試步驟限時 15 分鐘；Linux 播放測試另有 300 秒看門狗，逾時會用 gdb 印出 App 所有原生執行緒堆疊再結束。這個看門狗抓到過 Linux 偶發卡住，原因與修正見上節「Linux 沒有 PipeWire 服務時偶發凍結」。
- macOS 的工作合併成一個 job：GitHub 的 Apple Silicon 虛擬機數量有限，分開排隊時曾等候 15 分鐘仍未取得虛擬機而被取消。
- macOS 虛擬機沒有硬體加速的 OpenGL，media_kit 的硬體貼圖路徑會讓 App 當掉（`OpenGLHelpers.createPixelFormat` 強制解包 nil）。CI 以 `--dart-define=SOFTWARE_VIDEO=true` 建置 macOS 整合測試，改用軟體貼圖；一般建置不受影響，macOS 硬體路徑以本機測試為準。Windows 與 Linux 的整合測試不使用此設定。
- 測試失敗時，CI 會在記錄中印出 mpv 的錯誤訊息與播放器狀態；macOS 另印出當機報告摘要，測試素材的記錄上傳成 `fixture-logs-<os>`。
- 三個平台每次都會從 GitHub 下載對應的預編 SQLCipher；偶爾會遇到 GitHub 端的暫時錯誤（曾見 `618 jwt:expired`），重跑失敗的 job 即可。
- ONVIF 探索使用預設 IPv4 多播介面；串流查詢支援 Media1、匿名與 WS-Security UsernameToken Digest。僅有 Media2、要求 HTTP Digest、使用不同服務主機或時鐘偏差過大的相機，請先改用手動 RTSP。

## 可重跑的檢查

從 `worktree/src`：

```sh
flutter analyze
flutter test
flutter build macos --release
```

### 加密儲存

`flutter test test/camera_store_test.dart` 用真的 SQLCipher 資料庫驗證：往返讀寫、檔案不含密碼／帳號／主機明文、網址不含帳密、金鑰遺失或錯誤時不覆寫、搬移成功才刪舊資料、失敗則保留。`flutter test -d macos integration_test/encrypted_store_test.dart` 在沙盒 App 內確認 SQLCipher 已打包、資料夾位於容器中。

檢查實機資料（不讀取任何密碼）：

```sh
db=~/Library/Containers/org.localviewer.ipCamViewer/Data/Library/Application\ Support/org.localviewer.ipCamViewer/cameras.db
head -c 15 "$db" | xxd          # 不應是 "SQLite format 3"
/usr/bin/sqlite3 "$db" 'select count(*) from cameras'   # 應回 file is not a database
security find-generic-password -s flutter_secure_storage_service -a org.localviewer.watchlist.v1      # 搬移後應找不到
security find-generic-password -s flutter_secure_storage_service -a org.localviewer.cameras-db-key.v1 # 只顯示屬性
```

### 指定一台真機驗證 IP 掃描

將下列範例 IP 換成自己的相機。測試從 macOS 新增攝影機介面輸入單一 IP，確認回填的 ONVIF 網址埠號；不填入帳密、不寫入觀看清單。未傳 `ONVIF_TEST_IP` 時會跳過。

```sh
flutter test -d macos --dart-define=ONVIF_TEST_IP=192.168.1.101 --dart-define=ONVIF_TEST_PORT=2020 integration_test/known_camera_test.dart
```

### 放大播放聲音（不接真機）

在一個終端產生含靜音 AAC 音軌及無音軌的兩份測試影像，只在本機提供檔案：

```sh
d=$(mktemp -d)
ffmpeg -f lavfi -i 'color=c=blue:s=160x120:r=8' -f lavfi -i 'anullsrc=r=48000:cl=mono' -t 90 -c:v libx264 -pix_fmt yuv420p -c:a aac -movflags +faststart "$d/audio.mp4"
ffmpeg -i "$d/audio.mp4" -map 0:v:0 -c copy -movflags +faststart "$d/video.mp4"
python3 -I -m http.server 18555 --bind 127.0.0.1 --directory "$d"
```

從 `src` 執行 `flutter test -d macos integration_test/focused_audio_test.dart`，完成後用 Ctrl-C 關閉本機伺服器。測試點選放大、喇叭、主副串流、返回和預覽視窗，核對原生播放器音量與無音軌提示；不使用相機帳密或驗證實體喇叭。

### 不接真機的 RTSP 整合測試

需要 `mediamtx` 與 `ffmpeg`。在測試用的空目錄建立 `loopback.yml`：

```yaml
logLevel: warn
rtspAddress: 127.0.0.1:18554
rtspTransports: [tcp]
rtmp: no
hls: no
webrtc: no
srt: no
moq: no
paths:
  test:
    source: publisher
```

在不同終端分別執行（完成後用 Ctrl-C 關閉）：

```sh
mediamtx loopback.yml
```
```sh
ffmpeg -re -f lavfi -i testsrc2=size=320x240:rate=10 -an -c:v libx264 -preset ultrafast -tune zerolatency -g 10 -rtsp_transport tcp -f rtsp rtsp://127.0.0.1:18554/test
```

回到 `worktree/src` 執行 `flutter test -d macos integration_test/playback_test.dart`。此測試在真正的 macOS Runner 操作新增視窗，要求預覽與監看牆都收到第一張影格；用暫存清單，不碰個人觀看清單。

### 一次啟動所有測試素材（三個平台）

CI 用 `python3 -I .github/scripts/fixtures.py <空的工作目錄>`（Windows 用 `python -I`）一次產生上面兩份測試影片、下載並核對 mediamtx 的 sha256，啟動 HTTP 與 RTSP 測試來源，只監聽 127.0.0.1。需要 PATH 上有 `ffmpeg` 與 `ffprobe`；伺服器在腳本結束後繼續執行，記錄寫在工作目錄的 `*.log`，測完請自行結束這些程序。之後在 `src` 以 `-d macos`、`-d windows` 或 `-d linux` 執行上面的整合測試；Linux 需在有桌面或 Xvfb 的工作階段，且 Secret Service 已解鎖（CI 用 `.github/scripts/with-keyring.sh`）。

### 真實金鑰庫測試（只在用完即丟的環境）

`integration_test/secret_store_test.dart` 只在加上 `--dart-define=REAL_SECRET_STORE=true` 時執行，會對目前使用者的真實憑證庫寫入、讀回再刪除一把測試金鑰，並在 Windows 用系統自己的 DPAPI 解密檔案、在 Linux 用 `secret-tool` 直接查詢 Secret Service，以確認金鑰真的在系統憑證庫中且已加密。測試發現已有 App 金鑰時會拒絕執行，但仍請只在 CI 虛擬機或測試帳號上執行，不要在存有真實觀看清單的電腦上執行。
