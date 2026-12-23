# STATUS_REPORT — Milestone 4.1 (`M4.1`: 全面修復與全互動接駁掃描)

- **專案路徑**：`/home/antigravity/mobile-zombicide-s1-v2`
- **引擎版本**：Godot `4.4.1.stable.official.49a5bc7b6`（`1280×720` `canvas_items` / `expand` + `NotoSansTC-Full.ttf`）
- **手機試玩連結**：https://tomatoslam-coder.github.io/mobile-zombicide-s1-v2/play/
- **狀態**：**M4.1 全面修復完成（269/269 assertions 全 PASS，繁中 0 缺字，已重新匯出推上 GitHub Pages 等待手機複測）**

---

## 1. 六項 §1 修復與七條 §2 互動路徑驗收摘要

- **修復 1（完整繁中字型＋字體放大一倍＋2.5D 直立立牌）**：改用完整 `NotoSansTC-Full.ttf`（Python `fontTools` 檢查 `scripts/ui/*.gd` + `data/*.json` 全 274 個非 ASCII 字符 **0 缺字**）；頂條 `22px`、右側欄寬度 `29%` 內文 `24–26px`、角色標題與彈窗標題 `32–34px`、骰子 `36px`；`piece_renderer_3d.gd` 全直立 `BILLBOARD_FIXED_Y` 並依單位類型（倖存者藍／行屍綠／奔跑者黃／胖子橙寬／憎惡深紅最高最寬）區分尺寸與色碼。
- **修復 2（精確武器射程紅格）**：改以 `AssetResolver.weapon_attack_options()` 動態依手槽可用武器實際 `range_min..range_max` 與 LOS 計算紅格（`Pan+Crowbar` 僅亮 `dist 0`、`Pistol` 絕不亮 `dist >= 2`）。
- **修復 3（防彈窗點擊穿透＋雙武器 2 選 1）**：所有彈窗與浮動選單具全畫面 `MOUSE_FILTER_STOP` 遮罩與關閉後 2 幀 `BoardView3D.block_input_for_frames(2)` 防穿透鎖；雙手 ≥ 2 把武器／模式可打目標格時強制先彈「選擇攻擊武器」條。
- **修復 4（近戰真實擊殺與準確命中門檻）**：`Combat.resolve_attack()` 回傳武器實際 `accuracy` 與 `damage`（杜絕 `Pan 6+` 擲 4 誤顯示綠字命中）；命中結算真實移除喪屍並加 XP，骰子彈層顯示對應 `擊殺 <單位>` / `MISS`。
- **修復 5（單次咬傷不雙重扣血）**：根治 `EngineLoop._post_step_finalize()` 在喪屍階段回應 `WOUND_DISCARD` 後重跑 `run_zombies_phase()` 導致二次咬傷即死之 Bug，改為 `_resume_zombies_phase_after_prompt()` 僅續跑剩餘子階段。
- **修復 6（手機 100% 必中觸控）**：物件點擊半徑擴大 ≥ 1.5 倍、當前角色加入螢幕距離 `≤ 48px` 吸附，並提供「點擊當前角色所在格」與「點擊右側欄頂部角色名按鈕」雙重必中備援入口。
- **§2 七條 UI→Engine 接駁路徑**：開門與 M07 雙門聯動、搜索手電筒與超上限棄牌、重整／同區交換／`Sniper Rifle` 與 `Molotov` 合成、車輛上車／駕駛車撞／換位／落車、遠程 `Plenty of Ammo` 重擲與 `Sniper Rifle` 狙擊指定、LV UP 技能解鎖、M06 車底物資／M07 破壞重生點／M08 藍門鎖與解鎖 — 全數於 `test_m4_ui_smoke.gd` 驗證真實 `engine.state` 變更。

---

## 2. 全專案 `.gd` 實際行數（全數 ≤ 450 有效行）

| 檔案路徑 | 有效行數（不含空行與註解） | 總行數 | 上限 | 狀態 |
| :--- | :---: | :---: | :---: | :---: |
| `scripts/core/state.gd` | 233 | 294 | ≤ 450 | PASS |
| `scripts/core/data_loader.gd` | 186 | 242 | ≤ 450 | PASS |
| `scripts/core/topology.gd` | 388 | 447 | ≤ 450 | PASS |
| `scripts/core/deck_manager.gd` | 234 | 280 | ≤ 450 | PASS |
| `scripts/core/combat.gd` | 363 | 438 | ≤ 450 | PASS |
| `scripts/core/actions.gd` | 417 | 485 | ≤ 450 | PASS |
| `scripts/core/engine_loop.gd` | 346 | 423 | ≤ 450 | PASS |
| `scripts/core/zombie_ai.gd` | 217 | 267 | ≤ 450 | PASS |
| `scripts/core/skills.gd` | 268 | 327 | ≤ 450 | PASS |
| `scripts/core/mission_rules.gd` | 304 | 364 | ≤ 450 | PASS |
| `scripts/ui/asset_resolver.gd` | 195 | 235 | ≤ 450 | PASS |
| `scripts/ui/board_view_3d.gd` | 379 | 465 | ≤ 450 | PASS |
| `scripts/ui/piece_renderer_3d.gd` | 178 | 223 | ≤ 450 | PASS |
| `scripts/ui/modal_combat_cards.gd` | 207 | 254 | ≤ 450 | PASS |
| `scripts/ui/modal_inventory_damage.gd` | 198 | 242 | ≤ 450 | PASS |
| `scripts/ui/hud_controller.gd` | 438 | 525 | ≤ 450 | PASS |
| `tests/test_m1_topology.gd` | 214 | 281 | ≤ 450 | PASS |
| `tests/test_m2_loop_combat_decks.gd` | 308 | 388 | ≤ 450 | PASS |
| `tests/test_m3_ai_skills_missions.gd` | 354 | 440 | ≤ 450 | PASS |
| `tests/test_m4_ui_smoke.gd` | 285 | 348 | ≤ 450 | PASS |

---

## 3. 自動化驗證結果（全部 Exit Code 0）

- **Python 字型缺字檢查**：`NotoSansTC-Full.ttf` 對照 `scripts/ui/*.gd` + `data/*.json` 共 **274 個非 ASCII 字符，缺字數 = 0**。
- **`test_m1_topology.gd`**：Exit Code `0` — `70 assertions passed, 0 failed`
- **`test_m2_loop_combat_decks.gd`**：Exit Code `0` — `80 assertions passed, 0 failed`
- **`test_m3_ai_skills_missions.gd`**：Exit Code `0` — `56 assertions passed, 0 failed`
- **`test_m4_ui_smoke.gd`**：Exit Code `0` — `63 assertions passed, 0 failed`
- **總計**：**269 assertions passed, 0 failed**（零 `SCRIPT ERROR`）
