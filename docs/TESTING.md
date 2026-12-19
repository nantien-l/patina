# 自動檢查

| 指令 | 做什麼 |
| --- | --- |
| `./scripts/check.sh` | 揮拍重播、邏輯測試、編譯 App（約 20 秒） |
| `./scripts/screenshot.sh` | 用專屬模擬器「Patina House Party」拍下各畫面，放到 `screenshots/` |

- **新的邏輯測試**放在 `Tests/Logic/Tests/PatinaTests/`，用 Swift Testing（`@Test`、`#expect`）。它們在 Mac 上直接跑，不需要模擬器；`Tests/Logic/Sources/patina` 是指向 App 程式碼的連結，不要改成複本。
- **新的畫面**要被拍到：在 `patina/Program/DebugScreen.swift` 加一個名稱，再寫進 `scripts/screens.txt`（只拍前 4 個）。`DebugScreen` 只存在於 Debug 版。
- 感測器（CoreMotion）、震動和實際聽到的聲音只能用實機確認。
