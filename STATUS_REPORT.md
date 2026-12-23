# STATUS_REPORT — Milestone 3 (`M3`: 喪屍 AI、全技能系統與 M00–M10 任務特規)

- **專案路徑**：`/home/antigravity/mobile-zombicide-s1-v2`
- **引擎版本**：Godot `4.4.1.stable.official.49a5bc7b6`（Headless）
- **狀態**：**M1–M3 Headless 核心引擎 100% 完成（206/206 assertions PASS）—【強制停工關卡 HARD STOP BEFORE WHITEBOX UI】**

---

## 1. 全專案 `.gd` 檔案清單與實際行數

全專案共 10 隻核心模組 + 3 隻無頭黑盒測試檔，**每隻 `.gd` 有效程式碼行數（不含空行與註解）均嚴格 ≤ 450 行**（`actions.gd`、`topology.gd`、`combat.gd`、`deck_manager.gd` 零增行）：

| 檔案路徑 | Milestone | 有效行數（不含空行與註解） | 總行數 | 規格上限 | 狀態 |
| :--- | :---: | :---: | :---: | :---: | :---: |
| `scripts/core/state.gd` | M1 | 233 | 294 | ≤ 450 | PASS |
| `scripts/core/data_loader.gd` | M1 | 186 | 242 | ≤ 450 | PASS |
| `scripts/core/topology.gd` | M1（未改） | 388 | 447 | ≤ 450 | PASS |
| `scripts/core/deck_manager.gd` | M2（未改） | 234 | 280 | ≤ 450 | PASS |
| `scripts/core/combat.gd` | M2（未改） | 357 | 432 | ≤ 450 | PASS |
| `scripts/core/actions.gd` | M2（未改） | 417 | 485 | ≤ 450 | PASS |
| `scripts/core/engine_loop.gd` | M2 + **M3 Hook 接入** | 321 | 396 | ≤ 450 | PASS |
| `scripts/core/zombie_ai.gd` | **M3 新增** | 217 | 267 | ≤ 450 | PASS |
| `scripts/core/skills.gd` | **M3 新增** | 268 | 327 | ≤ 450 | PASS |
| `scripts/core/mission_rules.gd` | **M3 新增** | 304 | 364 | ≤ 450 | PASS |
| `tests/test_m1_topology.gd` | M1 | 214 | 281 | ≤ 450 | PASS |
| `tests/test_m2_loop_combat_decks.gd` | M2 | 308 | 388 | ≤ 450 | PASS |
| `tests/test_m3_ai_skills_missions.gd` | **M3 新增** | 354 | 440 | ≤ 450 | PASS |

---

## 2. Headless 測試執行指令與摘要（3 支全 PASS）

```bash
godot --headless --path /home/antigravity/mobile-zombicide-s1-v2 --script res://tests/test_m1_topology.gd
godot --headless --path /home/antigravity/mobile-zombicide-s1-v2 --script res://tests/test_m2_loop_combat_decks.gd
godot --headless --path /home/antigravity/mobile-zombicide-s1-v2 --script res://tests/test_m3_ai_skills_missions.gd
```

- **`test_m1_topology.gd`**：Exit Code `0` — `70 assertions passed, 0 failed`（`M1-T01`–`M1-T07`）
- **`test_m2_loop_combat_decks.gd`**：Exit Code `0` — `80 assertions passed, 0 failed`（`M2-T00`–`M2-T08`）
- **`test_m3_ai_skills_missions.gd`**：Exit Code `0` — `56 assertions passed, 0 failed`（`M3-T01`–`M3-T08`）
- **總計**：**206 assertions passed, 0 failed**（零 `SCRIPT ERROR`）

| 測試編號 | 測試函式 | 結果 | 對應規格 |
| :--- | :--- | :---: | :--- |
| `M3-T01` | `test_m3_t01_zombie_two_step_los_noise_loud_and_attack` | PASS | `H3-01..04`, `ADJ-12/13/16/24` |
| `M3-T02` | `test_m3_t02_split_no_escort_tie_breaker_and_tough` | PASS | `H3-03`, `ADJ-02/14/15` |
| `M3-T03` | `test_m3_t03_core_skill_synergies` | PASS | `ADJ-08/22/23/25/26` |
| `M3-T04` | `test_m3_t04_m01_m02_m04_m06_mission_rules` | PASS | `ADJ-18/19`, `H8-05..06` |
| `M3-T05` | `test_m3_t05_m07_grindhouse_full_loop` | PASS | `ADJ-20`, `H8-04` |
| `M3-T06` | `test_m3_t06_m08_zombie_police_doors_and_bunker` | PASS | `H8-03`, `ADJ-07` |
| `M3-T07` | `test_m3_t07_m09_recruit_dead_player_and_evacuate` | PASS | `ADJ-03/19/21`, `H8-05` |
| `M3-T08` | `test_m3_t08_m00_end_to_end_dispatch_victory` | PASS | `CORE` (Pure `dispatch()` E2E) |

---

## 3. 零硬編碼／零 UI 耦合自檢

- **零 UI 耦合**：掃描全部 `scripts/core/*.gd`，對 `Node2D`、`Control`、`CanvasItem`、`SceneTree`、`Sprite2D`、`Label`、`Button`、`TextureRect`、`Panel`、`ColorRect` 引用數為 **0**；專案內無 `scenes/` 目錄或任何 `.tscn` 場景檔。
- **零業務邏輯硬編碼**：所有角色技能樹動態讀取 `survivors_s1.json`，所有任務勝利／失敗／特規動態讀取 `mission_s1_m00.json`–`m10.json`，無寫死角色名或任務數值。

---

## 4. 【強制停工關卡 HARD STOP GATE】

- M1–M3 純邏輯核心已全部封板並通過全部無頭黑盒測試。
- 依 `rules_v2_clean_rebuild.md §1.4` 與 `spec_v2_m3_ai_skills_missions.md §3`，**立即強制停工**。未收到 Frankie 與 Gemini 正式簽發之 `spec_v2_m4_whitebox.md` 前，絕不建立任何 UI、HUD 或 `.tscn` 場景檔。
