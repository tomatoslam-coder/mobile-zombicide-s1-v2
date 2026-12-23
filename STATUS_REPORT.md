# STATUS_REPORT — Milestone 4 (`M4`: 手機橫向 2.5D 可玩白盒 UI)

- **專案路徑**：`/home/antigravity/mobile-zombicide-s1-v2`
- **引擎版本**：Godot `4.4.1.stable.official.49a5bc7b6`（`1280x720` `canvas_items` / `expand` + `NotoSansTC-Regular.otf`）
- **狀態**：**M4 白盒 UI 完成（M1–M4 共 252/252 assertions 全 PASS，停止等待實機試玩驗收）**

---

## 1. 本輪交付檔案與全專案 `.gd` 實際行數

全專案共 10 隻核心模組（M4 **零修改**）+ 6 隻薄層 UI 模組 + 4 隻測試檔，**每隻 `.gd` 有效行數（不含空行與註解）均嚴格 ≤ 450 行**：

| 檔案路徑 | Milestone | 有效行數（不含空行與註解） | 總行數 | 上限 | 狀態 |
| :--- | :---: | :---: | :---: | :---: | :---: |
| `scripts/core/state.gd` | M1（未改） | 233 | 294 | ≤ 450 | PASS |
| `scripts/core/data_loader.gd` | M1（未改） | 186 | 242 | ≤ 450 | PASS |
| `scripts/core/topology.gd` | M1（未改） | 388 | 447 | ≤ 450 | PASS |
| `scripts/core/deck_manager.gd` | M2（未改） | 234 | 280 | ≤ 450 | PASS |
| `scripts/core/combat.gd` | M2（未改） | 357 | 432 | ≤ 450 | PASS |
| `scripts/core/actions.gd` | M2（未改） | 417 | 485 | ≤ 450 | PASS |
| `scripts/core/engine_loop.gd` | M2/M3（未改） | 321 | 396 | ≤ 450 | PASS |
| `scripts/core/zombie_ai.gd` | M3（未改） | 217 | 267 | ≤ 450 | PASS |
| `scripts/core/skills.gd` | M3（未改） | 268 | 327 | ≤ 450 | PASS |
| `scripts/core/mission_rules.gd` | M3（未改） | 304 | 364 | ≤ 450 | PASS |
| `scripts/ui/asset_resolver.gd` | **M4 新增** | 128 | 158 | ≤ 450 | PASS |
| `scripts/ui/board_view_3d.gd` | **M4 新增** | 366 | 448 | ≤ 450 | PASS |
| `scripts/ui/piece_renderer_3d.gd` | **M4 新增** | 167 | 210 | ≤ 450 | PASS |
| `scripts/ui/modal_combat_cards.gd` | **M4 新增** | 188 | 233 | ≤ 450 | PASS |
| `scripts/ui/modal_inventory_damage.gd` | **M4 新增** | 193 | 241 | ≤ 450 | PASS |
| `scripts/ui/hud_controller.gd` | **M4 新增** | 439 | 538 | ≤ 450 | PASS |
| `tests/test_m1_topology.gd` | M1 | 214 | 281 | ≤ 450 | PASS |
| `tests/test_m2_loop_combat_decks.gd` | M2 | 308 | 388 | ≤ 450 | PASS |
| `tests/test_m3_ai_skills_missions.gd` | M3 | 354 | 440 | ≤ 450 | PASS |
| `tests/test_m4_ui_smoke.gd` | **M4 新增** | 180 | 212 | ≤ 450 | PASS |

其他本輪交付檔案：`scenes/main_whitebox.tscn`、`assets/fonts/NotoSansTC-Regular.otf`、`project.godot`、`docs/spec_v2_m4_whitebox.md`。

---

## 2. Headless 測試執行指令與摘要（4 支全 PASS）

```bash
godot --headless --path /home/antigravity/mobile-zombicide-s1-v2 --script res://tests/test_m1_topology.gd
godot --headless --path /home/antigravity/mobile-zombicide-s1-v2 --script res://tests/test_m2_loop_combat_decks.gd
godot --headless --path /home/antigravity/mobile-zombicide-s1-v2 --script res://tests/test_m3_ai_skills_missions.gd
godot --headless --path /home/antigravity/mobile-zombicide-s1-v2 --script res://tests/test_m4_ui_smoke.gd
```

- **`test_m1_topology.gd`**：Exit Code `0` — `70 assertions passed, 0 failed`
- **`test_m2_loop_combat_decks.gd`**：Exit Code `0` — `80 assertions passed, 0 failed`
- **`test_m3_ai_skills_missions.gd`**：Exit Code `0` — `56 assertions passed, 0 failed`
- **`test_m4_ui_smoke.gd`**：Exit Code `0` — `46 assertions passed, 0 failed`（涵蓋 `M00`/`M06`/`M07`/`M08` 2.5D 棋盤與立牌載入、字體 ≥ 16px 與零 Emoji、8px 拖曳死區與縮放 Clamp、骰子重擲彈層、抽卡與超上限棄牌彈層、重整與 `Sniper Rifle`/`Molotov` 合成視窗、戰棋分傷與掉裝視窗、LV UP 技能選擇窗）
- **總計**：**252 assertions passed, 0 failed**（零 `SCRIPT ERROR`）

---

## 3. 薄層 UI／字體／零 Emoji 自檢

- **嚴格薄層 UI**：`scripts/core/` 在 M4 階段 **零修改**；`scripts/ui/` 僅讀取 `engine.state` 渲染，所有玩家操作一律透過 `engine.dispatch()` 與 `engine.respond_prompt()` 閉環。
- **字體與零 Emoji**：`test_m4_ui_smoke.gd` 自動遍歷全部 `Label` / `Button` 驗證最小字體 **≥ 16px**、**零 Emoji**，且專案已配置 `NotoSansTC-Regular.otf`。
- **可擴充換皮**：`asset_resolver.gd` 優先讀 `res://assets/{category}/{id}.{png,jpg,webp}`，缺圖自動回退高對比程序化白盒紋理，M5 換皮零重構。

---

## 4. 下一步狀態

- 已停止於 Milestone 4 邊界，等待實機試玩驗收與回饋。
