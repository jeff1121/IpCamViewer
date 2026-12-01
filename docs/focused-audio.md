# 放大攝影機時的單向收音

**有條件可行。** 若目前的 RTSP 串流含有播放器可解碼的麥克風音軌，就能只讓使用者點選放大的攝影機出聲，返回監看牆時恢復靜音。方向是「攝影機麥克風 → 本機喇叭」，不需啟用本機麥克風，也不是對講。**Tapo C250 支援 RTSP，但未確認實機的哪一路串流帶有音軌。**

### 播放器：沿用原本的 Player，不必重開串流

- [`src/pubspec.lock`](../src/pubspec.lock) 鎖定 `media_kit 1.2.6`。[該版 `Player.setVolume(double)`](https://pub.dev/documentation/media_kit/1.2.6/media_kit/Player/setVolume.html) 控制單一播放器的輸出音量，預設為 `100.0`。[`PlayerConfiguration.muted`](https://pub.dev/documentation/media_kit/1.2.6/media_kit/PlayerConfiguration/muted.html) 是**啟動時**靜音；在[該版官方套件原始碼](https://pub.dev/api/archives/media_kit-1.2.6.tar.gz) 的 `lib/src/player/native/player/real.dart`，`muted: true` 將原生 `volume` 設為 `0`，而 `setVolume` 寫入同一屬性。因此可保留靜音啟動，在放大後 `await player.setVolume(100.0)`（或使用者偏好的音量），取消放大時設回 `0.0`。
- 無聲時先區分「音量為零」和「來源沒有音軌」：用 `player.stream.tracks` 接收更新，再看 `tracks.audio`；[`Tracks` 的預設清單](https://pub.dev/documentation/media_kit/1.2.6/media_kit/Tracks/Tracks.html) 含 `auto`、`no`，不能只用 `isNotEmpty` 判定。若只有這兩個選項，播放器尚未列出實際音軌；若先前明確選了 `AudioTrack.no()`，應用 `setAudioTrack(AudioTrack.auto())` 恢復自動選軌，而非只提高音量。[1.2.6 音軌選擇說明](https://pub.dev/packages/media_kit/versions/1.2.6#select-video-audio-or-subtitle-track)

### 攝影機：C250 已知與未知

[TP-Link 台灣 C250 規格](https://www.tp-link.com/tw/home-networking/cloud-camera/tapo-c250/)列有內建麥克風與揚聲器、雙向語音及 RTSP 支援。[Tapo RTSP FAQ](https://www.tapo.com/us/faq/724/) 的 Q7 將 `/stream1`、`/stream2` 分別列為較高、較低畫質；[台灣 FAQ](https://www.tp-link.com/tw/support/faq/4465/) 的 Q16 建議 RTSP／ONVIF 無聲或太小聲時，在 Tapo App 調整攝影機麥克風。這是通用指引，並非 C250 的逐路音軌規格。上述文件未指明 C250 的 RTSP 音訊編碼，也未保證兩路皆有聲。Q8 所述 ONVIF Profile S 不支援第三方雙向對講，是回傳語音的限制，不代表不能單向收音。

### 專案套用與證據邊界

以下為本次檢查的程式位置與本機離線實驗。沒有讀取相機帳密、連線相機或修改產品行為。

- [監看牆](../src/lib/monitor_wall.dart#L179-L224) 已區分 `focused`（使用者明確點選）與 `single`（也含預設一格），並把 `focused` 傳給 Feed。應以 `focused` 而非 `single` 決定誰出聲；切換時先將舊焦點靜音，再開啟新焦點的音量。[Feed 更新與建立](../src/lib/monitor_wall.dart#L275-L292) 現僅監聽 URI 改變，播放器以 `muted: true` 建立；建議保留此預設，並在建立後與焦點改變時同步音量，即使 URI 未變也要處理。[新增攝影機預覽](../src/lib/add_camera.dart#L270) 也使用監看牆，預覽應一律靜音。
- **測項一：原生解碼後的訊號。** Release 內建的 `Mpv.framework` 以三個獨立播放器讀取同一段 4 秒 H.264／AAC 合成音檔（48 kHz、單聲道、440 Hz），輸出 16-bit PCM。音量 `0 / 100 / 0` 對應的取樣峰值為 `0 / 5144 / 0`，每份均為 192,512 個取樣。這證明該引擎能解碼此 AAC，音量為零時輸出確為數位靜音；這個測項不是在同一播放器切換音量。
- **測項二：同一 Player 不重開即可切換音量。** 以鎖定版本的 Flutter `media_kit` 播放器只 `open` 一次同一音檔，辨識到實際音軌。依序呼叫 `setVolume(0)`、`setVolume(65)`、`setVolume(0)`，同一播放器讀回的原生 `volume` 依序為 `0 / 65 / 0`，`mute` 為 `no`。此測項使用 `ao=null`（無聲輸出），驗證的是屬性切換，不是喇叭音量。

兩項測試均未使用實體喇叭、麥克風、攝影機或網路；尚未驗證 UI 焦點切換，亦未驗證 C250 的 RTSP 端到端收音。單純切換音量不必重開播放器；但從多格的副串流放大到主串流時，既有程式本來就會換來源，新播放器也要套用正確音量。

**建議的真機驗收：** 用本機已有的相機帳號開啟 C250，分別檢查主、副串流是否有實際音軌。放大後在相機旁輕拍一下，確認 Mac 只播這一路；返回牆面後再拍一次，應無聲。若特定串流沒有音軌，提示「此串流無音訊」，但保持影像播放。
