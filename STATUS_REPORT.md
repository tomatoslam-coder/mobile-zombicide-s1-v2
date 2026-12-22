# STATUS_REPORT — Milestone 1 (`M1`: 骨架、數據載入與地圖拓撲)

- **專案路徑**：`/home/antigravity/mobile-zombicide-s1-v2`
- **引擎版本**：Godot `4.4.1.stable.official.49a5bc7b6`（Headless）
- **狀態**：**M1 完成（全數 PASS，等待驗收與核准進入 M2）**

---

## 1. 本輪新增／修改檔案清單與 `.gd` 實際行數

所有 `.gd` 檔案無論以**有效程式碼行數（不含空行與註解）**或**總行數**計算，均嚴格符合單檔上限（`state.gd` / `data_loader.gd` ≤ 350 行；`topology.gd` ≤ 450 行）：

| 檔案路徑 | 有效行數（不含空行與註解） | 總行數 | 規格上限 | 狀態 |
| :--- | :---: | :---: | :---: | :---: |
| `scripts/core/state.gd` | 233 | 294 | ≤ 350 | PASS |
| `scripts/core/data_loader.gd` | 186 | 242 | ≤ 350 | PASS |
| `scripts/core/topology.gd` | 388 | 447 | ≤ 450 | PASS |
| `tests/test_m1_topology.gd` | 214 | 281 | ≤ 450 | PASS |

其他本輪交付檔案：
- `project.godot`、`.gitignore`
- `docs/rules_v2_clean_rebuild.md`、`docs/SPEC_LOCK.md`、`docs/spec_v2_m1_skeleton_topology.md`
- `data/`：自 Google Drive 同步之最新 Season 1 JSON（`ruleset_s1.json`、`equipment_s1.json` [schema 1.1 / ADJ-27..31]、`spawn_s1.json`、`survivors_s1.json`、`zombicide_s1_tiles.json`、`mission_s1_m00.json`–`mission_s1_m10.json`）

---

## 2. Headless 測試執行指令與摘要

```bash
godot --headless --path /home/antigravity/mobile-zombicide-s1-v2 --script res://tests/test_m1_topology.gd
```

- **Exit Code**：`0`
- **總計**：`70 assertions passed, 0 failed`

| 測試編號 | 測試函式 | 結果 | 對應規格 |
| :--- | :--- | :---: | :--- |
| `M1-T01` | `test_m1_t01_json_load_and_validation` | PASS | `H6-01`, `ADJ-27`, `ADJ-31` |
| `M1-T02` | `test_m1_t02_m00_seam_merge_and_building_isolation` | PASS | `H4-01`, `SPEC_LOCK §3E` |
| `M1-T03` | `test_m1_t03_building_compartments_and_interior_doors` | PASS | `ADJ-05`, `ADJ-07`, `ADJ-17` |
| `M1-T04` | `test_m1_t04_los_and_multi_door_streets` | PASS | `H4-03`, `ADJ-06` |
| `M1-T05` | `test_m1_t05_walk_and_drive_topology` | PASS | `H4-01`, `H4-02` |
| `M1-T06` | `test_m1_t06_zombie_two_layer_bfs_and_tie_breaker` | PASS | `H4-06`, `ADJ-15` |
| `M1-T07` | `test_m1_t07_manhole_count_single_and_double` | PASS | `ADJ-34` |

---

## 3. 零硬編碼／零 UI 耦合自檢

- **零 UI 耦合**：已掃描 `scripts/core/*.gd`，對 `Node2D`、`Control`、`CanvasItem`、`SceneTree`、`Sprite2D`、`Label`、`Button`、`Panel`、`ColorRect` 引用數為 **0**；專案內未建立 `scenes/` 目錄或任何 `.tscn` 檔。
- **零業務邏輯硬編碼**：`state.gd` 僅含純資料結構與 `resolve_zone_id()` 別名查找；`topology.gd` 全數依 `mission_cfg` 與 `tiles_db` 動態建圖，未寫死任何板塊／任務／武器 ID；`data_loader.gd` 動態索引 `res://data/*.json`，僅於 `validate()` 依 M1 規格核對 `ADJ-27`（`fire_axe.open_door_noisy`）與 `ADJ-31`（`sniper_rifle` 虛擬定義）之資料完整性。

---

## 4. 規格備註與下一 Milestone 準備狀態

- **資料檔名備註**：Google Drive 最新資料夾中，已含 `ADJ-27..31` 修正之裝備檔檔名為 `equipment_s1.json`（`schema_version: 1.1`），板塊檔為 `zombicide_s1_tiles.json`（與各 `mission_s1_m*.json` 內 `depends_on` 完全一致）。`data_loader.gd` 優先讀取此最新檔名並支援舊名後備（`equipment_s1_v2.json` / `tiles_s1.json`）。
- **下一階段狀態**：已停止於 Milestone 1 邊界，未提前撰寫任何戰鬥、AI、牌庫或 UI 程式碼，等待驗收與核准推進 **Milestone 2**（`engine_loop.gd`、`actions.gd`、`combat.gd`、`deck_manager.gd`）。
