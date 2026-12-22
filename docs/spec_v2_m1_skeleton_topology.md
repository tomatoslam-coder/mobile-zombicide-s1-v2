# `spec_v2_m1_skeleton_topology` — Milestone 1 規格書（骨架、數據載入與地圖拓撲）

| 屬性 | 內容 |
| :--- | :--- |
| **所屬專案** | `mobile-zombicide-s1-v2`（全新獨立 Godot 4.4.x 專案） |
| **必讀基準** | `docs/SPEC_LOCK.md`（v1.0 FINAL）、`docs/rules_v2_clean_rebuild.md` |
| **本輪範圍** | 專案初始化 + `data/` 匯入 + `state.gd` + `data_loader.gd` + `topology.gd`（`HOOK-04`）+ `test_m1_topology.gd` |
| **明確排除（本輪禁做）** | 任何戰鬥、喪屍 AI、牌庫抽牌、玩家行動結算、**任何 UI / 場景檔** |

---

## 1. 本輪交付檔案（嚴格限以下範圍）

1. `project.godot`：基本 Godot 4.4 專案檔（Headless 可直接跑 `--script` 測試；字型與畫面設定留待 M4 依白盒規格配置）。
2. `data/`：匯入 6 份已核准 S1 JSON（其中裝備檔必須採用已修正版 `equipment_s1_v2.json`）。
3. `scripts/core/state.gd`（≤ 350 行）：
   - 依 `SPEC_LOCK.md` 第 3 節（SSOT）建立強型別資料類別：`GameState`、`SurvivorState`、`ZombieState`、`EquipmentInstance`、`ZoneState`、`BuildingCompartment`、`DoorState`、`CarState`、`InterruptEvent`、`PendingPrompt`。
   - `ZoneState` 必須使用 `manhole_count: int`（支援同區雙下水道，`ADJ-34`）。
   - `GameState` 包含嚴格 LIFO 的 `interrupt_stack: Array[InterruptEvent]` 與 `pending_prompt: PendingPrompt`。
   - `state.gd` 僅包含資料結構與純初始化建構子，**零業務規則邏輯**。
4. `scripts/core/data_loader.gd`（≤ 350 行）：
   - 動態解析 `ruleset_s1.json`、`equipment_s1_v2.json`、`spawn_s1.json`、`survivors_s1.json`、`tiles_s1.json`、`mission_s1_m00.json`。
   - 啟動校驗（Validation）：驗證裝備實體卡總數 = 62、喪屍卡總數 = 42（ID 1..42 連續）、`fire_axe.open_door_noisy == true`（`ADJ-27`）、`sniper_rifle` 虛擬定義存在（`ADJ-31`）。
5. `scripts/core/topology.gd`（≤ 450 行，完整實作 `HOOK-04`）：
   - **`build_board(mission_cfg, tiles_db)`**：
     - 支援板塊 `0° / 90° / 180° / 270°` 旋轉與網格拼接。
     - **Union-Find 跨版塊街道合併**：僅限 `zone_type == "street"` 且共享無斑馬線邊界者合併為同一邏輯 Zone，並維護 `zone_aliases`（`resolve_zone_id()`）與合併後的 `tile_ids: Array[String]`（長度可為 1 / 2 / 4，供 `Manhole` 判斷板塊歸屬）及累計 `manhole_count: int`（`ADJ-34`）。
     - **建築防呆**：`zone_type == "building"` 嚴格禁止合併為同一 Zone；跨版塊對齊之開口僅建立 `INTERIOR_OPENING` 連通邊；未對接之 `half_doorway` 自動封閉為實心牆。
     - **`Building Compartment` 分區（`ADJ-07`, `ADJ-17`）**：僅透過 `INTERIOR_OPENING` 做 Flood-Fill 計算 `buildings[building_id].zone_ids`，**絕不穿透 `DOOR`**（室內門後方視為獨立分區）。凡包含 `Player starting area` 之分區，初始化設 `has_been_opened = true`（`ADJ-17`），其餘預設 `false`（含 M06 Smashed door，`ADJ-05`）。
   - **`can_walk(state, from_zone, to_zone) -> bool`**（`H4-01`）：正交相鄰、禁斜角、邊界為 `STREET_CROSSING` / `INTERIOR_OPENING` / `OPEN` 門。
   - **`can_drive(state, from_zone, to_zone) -> bool`**（`H4-02`）：兩端皆為 `STREET` 且由 `STREET_CROSSING` 正交相鄰。
   - **`check_los(state, from_zone, to_zone) -> Dictionary`**（`H4-03`, `ADJ-06`）：
     - 回傳 `{visible: bool, distance: int}`。
     - 嚴禁斜角；同格 `distance = 0`；街道直線貫穿任意街格並可正交入開門後 1 格室內即止；室內可見共享開口／開門之相鄰 1 格室內，且若有多扇 `OPEN` 門通向不同街道，**同時沿各開門正交直線貫穿對應街道**（`ADJ-06`）。
   - **`get_zombie_next_steps(state, from_zone, target_zones) -> Array[String]`**（`H4-06`, `ADJ-15`）：
     - 雙層圖 BFS 最短路徑：先走主圖（僅開放邊）；若無開放路徑，回退走「假設全門開啟」圖求最短方向，但若該方向邊界為 `LOCKED` 門則回傳空陣列（停於門前）。
     - 回傳候選下一步陣列固定按 `SYSTEM_TIE_BREAKER` 排序（順時針 `N → E → S → W`，同向按 `target_zone_id` 升冪，`ADJ-15`）。

---

## 2. 強制自動化黑盒測試（`tests/test_m1_topology.gd`）

執行指令：`godot --headless --path . --script res://tests/test_m1_topology.gd`（必須全 PASS、Exit Code `0`）：

| 編號 | 驗證項目 | 對應規格 |
| :--- | :--- | :--- |
| `M1-T01` | JSON 載入與校驗：62 張裝備卡、`fire_axe.open_door_noisy == true`、`starting_pool_count`、42 張喪屍卡 | `H6-01`, `ADJ-27`, `ADJ-31` |
| `M1-T02` | M00（`2B` ROT 180 + `1B` ROT 0）接縫 3 組街道自動合併、合併後 `tile_ids` 同時含 `2B` 與 `1B`、建築房間絕不合併 | `H4-01`, `SPEC_LOCK §3E` |
| `M1-T03` | `Building Compartment` Flood-Fill 僅穿透 `INTERIOR_OPENING`、絕不穿透室內 `DOOR`；含開局起始區分區預設 `has_been_opened = true` | `ADJ-07`, `ADJ-17` |
| `M1-T04` | `H4-03` LOS 測試：禁斜角、街道直線穿透、街道入室內止於 1 格、**多開門房間同時沿多條正交街道延伸視野** | `H4-03`, `ADJ-06` |
| `M1-T05` | `H4-01` & `H4-02` 移動拓撲：步行不可穿鎖門／實牆；車輛僅限相鄰街道不可進建築 | `H4-01`, `H4-02` |
| `M1-T06` | `H4-06` 雙層尋路與 `SYSTEM_TIE_BREAKER`：有開門路徑走最短路；全鎖門時回退假設全開求向並停於門前；多等距分支按 `N → E → S → W` 排序 | `H4-06`, `ADJ-15` |
| `M1-T07` | `manhole_count` 計數驗證：單下水道 = 1、同區雙下水道（合成案例）= 2 | `ADJ-34` |

---

## 3. 收工條件

完成上述檔案與 `M1-T01`–`M1-T07` 全數 PASS 後，輸出精簡 `STATUS_REPORT.md`（附每隻 `.gd` 實際行數與測試日誌），**立即停止等待核准 M2**。
