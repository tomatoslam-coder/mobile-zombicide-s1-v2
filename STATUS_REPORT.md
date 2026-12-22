# STATUS_REPORT — Milestone 2 (`M2`: 主循環、玩家行動、戰鬥結算與雙牌庫系統)

- **專案路徑**：`/home/antigravity/mobile-zombicide-s1-v2`
- **引擎版本**：Godot `4.4.1.stable.official.49a5bc7b6`（Headless）
- **狀態**：**M2 完成（M1 + M2 全數 PASS，停止於 M2 邊界等待驗收）**

---

## 1. 全專案 `.gd` 檔案清單與實際行數

全部 `.gd` 檔案有效程式碼行數（不含空行與註解）均嚴格 **≤ 450 行**（`topology.gd` 零增行）：

| 檔案路徑 | Milestone | 有效行數（不含空行與註解） | 總行數 | 規格上限 | 狀態 |
| :--- | :---: | :---: | :---: | :---: | :---: |
| `scripts/core/state.gd` | M1 | 233 | 294 | ≤ 450 | PASS |
| `scripts/core/data_loader.gd` | M1 | 186 | 242 | ≤ 450 | PASS |
| `scripts/core/topology.gd` | M1（未增行） | 388 | 447 | ≤ 450 | PASS |
| `scripts/core/deck_manager.gd` | **M2 新增** | 234 | 280 | ≤ 450 | PASS |
| `scripts/core/combat.gd` | **M2 新增** | 357 | 432 | ≤ 450 | PASS |
| `scripts/core/actions.gd` | **M2 新增** | 417 | 485 | ≤ 450 | PASS |
| `scripts/core/engine_loop.gd` | **M2 新增** | 301 | 375 | ≤ 450 | PASS |
| `tests/test_m1_topology.gd` | M1 | 214 | 281 | ≤ 450 | PASS |
| `tests/test_m2_loop_combat_decks.gd` | **M2 新增** | 308 | 388 | ≤ 450 | PASS |

---

## 2. Headless 測試執行指令與摘要

```bash
godot --headless --path /home/antigravity/mobile-zombicide-s1-v2 --script res://tests/test_m1_topology.gd
godot --headless --path /home/antigravity/mobile-zombicide-s1-v2 --script res://tests/test_m2_loop_combat_decks.gd
```

- **`test_m1_topology.gd`**：Exit Code `0` — `70 assertions passed, 0 failed`（`M1-T01`–`M1-T07` 全 PASS）
- **`test_m2_loop_combat_decks.gd`**：Exit Code `0` — `80 assertions passed, 0 failed`（`M2-T00`–`M2-T08` 全 PASS）

| 測試編號 | 測試函式 | 結果 | 對應規格 |
| :--- | :--- | :---: | :--- |
| `M2-T00` | `test_m2_t00_data_v2_integrity_lock` | PASS | Data v2 Audit |
| `M2-T01` | `test_m2_t01_master_loop_ap_and_danger_level` | PASS | `CORE`, `ADJ-01` |
| `M2-T02` | `test_m2_t02_door_noise_smashed_and_linked_doors` | PASS | `ADJ-05`, `ADJ-17`, `ADJ-27` |
| `M2-T03` | `test_m2_t03_search_flashlight_aaahh_and_cars` | PASS | `ADJ-30`, `H1-02` |
| `M2-T04` | `test_m2_t04_car_restrictions_drive_and_ram` | PASS | `ADJ-10`, `H1-07..09`, `H2-05` |
| `M2-T05` | `test_m2_t05_ranged_priority_friendly_fire_and_ma_shotgun` | PASS | `ADJ-11`, `ADJ-16`, `ADJ-29` |
| `M2-T06` | `test_m2_t06_plenty_of_ammo_and_molotov` | PASS | `ADJ-26`, `ADJ-27`, `ADJ-28`, `H2-04` |
| `M2-T07` | `test_m2_t07_reshuffle_abomination_and_manhole_dual_exhaustion` | PASS | `ADJ-32`, `ADJ-33`, `ADJ-34`, `H7-01..05` |
| `M2-T08` | `test_m2_t08_pending_prompt_block_and_resume` | PASS | `rules_v2 §1.3` |

---

## 3. 零硬編碼／零 UI 耦合自檢

- **零 UI 耦合**：掃描全部 `scripts/core/*.gd`，對 `Node2D`、`Control`、`CanvasItem`、`SceneTree`、`Sprite2D`、`Label`、`Button`、`TextureRect`、`Panel`、`ColorRect` 引用數為 **0**；專案內無 `scenes/` 目錄或任何 `.tscn` 檔。
- **零業務邏輯硬編碼**：所有武器屬性、`reload_profiles`、`applies_to`（`Plenty of Ammo` / `Plenty of Shells`）、合成配方、重洗排除清單、喪屍護衛／血量門檻／XP、危險等級門檻均動態讀取 `res://data/*.json`。

---

## 4. 下一階段準備狀態

- `engine_loop.gd` 已預留 `zombie_ai_runner`、`skills_hook`、`mission_rules_hook` 三組可注入接縫，待 Milestone 2 驗收通過後即可直接接入 Milestone 3（`zombie_ai.gd`、`skills.gd`、`mission_rules.gd`）。
- 已嚴格停止於 Milestone 2 邊界，等待驗收核准。
