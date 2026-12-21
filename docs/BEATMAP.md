# 拍點地圖（Beat Map）格式

每段曲目在 App 裡是兩個檔案，放在 `patina/` 資料夾（任何子資料夾都可以，例如 `patina/Pieces/`）：

| 檔案 | 內容 |
| --- | --- |
| `eroica.m4a` | 錄音（AAC，已剪好頭尾） |
| `eroica.beats.json` | 演出資訊＋每一拍的時間 |

檔名一定要以 `.beats.json` 結尾，App 啟動時會自動找出所有這種檔案。範例見 `example.beats.json`。

## 欄位

| 欄位 | 必填 | 說明 |
| --- | --- | --- |
| `id` | ✓ | 曲目代號，英文小寫，例如 `eroica`、`pathetique`、`newworld` |
| `title`、`composer` | ✓ | 顯示用 |
| `performer`、`performanceDate` | | 演出單位與日期（App 內需註明） |
| `audioFile` | ✓ | 音檔檔名，含副檔名 |
| `beatMap.beats` | ✓ | 每一拍在錄音中的秒數，從小到大，至少 2 個 |
| `beatMap.beatsPerBar` | | 一小節「揮」幾拍，預設 4 |
| `beatMap.firstDownbeat` | | 第一個小節第 1 拍是 `beats` 裡第幾個（從 0 算）；錄音若從弱起拍開始才需要填 |
| `beatMap.pickupStart` | | 第一拍之前若有先出來的弱起音，填它從第幾秒開始；從第一拍起奏時會先播這段 |
| `beatMap.swingsPerBeat` | | 指揮時地圖上的一拍要揮幾下（例如一小節只記一個拍點、想一小節揮兩下就填 2）；省略則起奏時自動判斷 |

## 「拍」= 你實際要揮的拍

拍點地圖記的是指揮動作，不是樂譜上的每個音符單位：

- 〈英雄〉開頭（3/4，Allegro con brio）：通常一小節打一下 → `beatsPerBar: 1`
- 〈悲愴〉第三樂章進行曲（12/8）：打四拍（每拍是附點四分音符）→ `beatsPerBar: 4`
- 〈新世界〉第四樂章（4/4）：打四拍或打二拍都可以，選你實際想讓使用者揮的

第一拍（`beats[0]`，或 `firstDownbeat` 那一拍）就是「起奏」時音樂進來的那一刻，要標在樂團第一個音真正響起的位置。

## 怎麼標

1. 把音檔放進 `patina/` 資料夾，執行 App。還沒有 json 的音檔會以「尚未標拍點」出現在曲目清單裡（暫用 120 BPM 假拍點）。
2. 首頁設定 → Developer →「Beat Tapper」→ 選片段 → 選 0.75x →「開始標記」，跟著音樂在每小節第一拍按下螢幕（Mac / 模擬器可按空白鍵）。標完自動存在手機裡，可以接著標下一段。
3. 「試聽」：開提示音聽，嗶聲偏早或偏晚就用「整體平移」修正；有標錯的拍會列在「檢查」裡，必要時重標。
4. 「匯出全部」把標好的片段一次存成 `patina-taps.json`（曲目陣列，拆開後每一個就是一份 `xxx.beats.json`），或在「試聽」裡單獨分享 `xxx.beats.json`，傳到 Mac，放在音檔旁邊。曲目代號預設是音檔檔名，可以直接在 json 裡改 `title` 等欄位。
5. 想更精準時，可以直接改 json 裡個別的秒數（例如在 Audacity 裡對著波形看起音位置）。

## 音檔準備

- 給原檔：48 kHz / 24-bit 立體聲 WAV，每段 20–30 秒，頭尾各留約 0.5 秒。
- 放進 App 前轉成 AAC（Mac 內建指令，不需要裝任何東西）：
  `afconvert -f m4af -d aac -b 256000 eroica.wav eroica.m4a`
- **先剪好、轉好，再標拍點。** 拍點時間是對最終那個音檔算的，之後若重剪，拍點要全部重標或整體平移。

## 片段命名

App 裡的片段代號和檔名都用同一個格式（2026-12-21 起）：

- 交響曲、協奏曲：`作品-樂章-名稱`，例如 `T6-4-despair`、`R2-1-theme`。
- 序曲：`作品-名稱`，例如 `W-crazy`、`TRJ-epic`、`1812-ending`。
- 作品代號：D9 新世界、B3 英雄、T6 悲愴、W 唐懷瑟、R2 拉二、B4 布四、MD 仲夏夜之夢、TRJ 羅密歐與茱麗葉、1812。
- 名稱用小寫英文，App 上顯示成首字大寫（`ultra-hard` → Ultra Hard）。

改名前的舊代號記在 `Repertoire.renamedIDs`：舊的演出紀錄、手機裡已標的拍點，打開 App 時會自動換成新代號。`recordings/clips/` 裡的原檔保持你剪的檔名。

## 協奏曲：獨奏和樂團兩軌（`concerto`，可省略）

```json
"concerto": {
  "soloist": "Piano",
  "soloFile": "R2-1-opening-solo.m4a",
  "orchestraFile": "R2-1-opening-orch.m4a",
  "orchestraEntry": 38
}
```

- 兩軌用 `recordings/separation-tool/separate.py` 從同一個音檔分出來，長度和原檔一樣，拍點地圖共用。
- 指揮台的協奏曲模式（設定裡可關）：獨奏照錄音原速，只有樂團跟著你變速，畫面顯示樂團比獨奏快或慢多少。
- `orchestraEntry`：樂團從地圖的第幾拍開始需要指揮。之前是獨奏的前奏，揮一下就照原速播，樂團進來前 6 秒倒數；前奏最後揮的兩下當作預備拍。0 或省略 = 一開始就指揮。
