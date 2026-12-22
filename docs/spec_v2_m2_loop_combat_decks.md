# Milestone 2 規格書 — 主循環、玩家行動、戰鬥結算與雙牌庫系統（`spec_v2_m2`）

| 屬性 | 內容 |
| :--- | :--- |
| **所屬專案** | `/home/antigravity/mobile-zombicide-s1-v2` |
| **前置條件** | Milestone 1（`state.gd`、`data_loader.gd`、`topology.gd`、`test_m1_topology.gd`）全數 PASS |
| **本輪範圍** | `engine_loop.gd`、`actions.gd`、`combat.gd`、`deck_manager.gd` + `test_m2_loop_combat_decks.gd` |
| **對應規則權威** | `docs/SPEC_LOCK.md`（v1.0 FINAL：`CORE` + `HOOK-01` + `HOOK-02` + `HOOK-06` + `HOOK-07`） |
| **硬性紅線** | 每隻 `.gd` 有效行數 **≤ 450 行**；**零 UI / 場景檔**；`topology.gd` 非必要勿增行（目前已 447 總行） |

---

## 0. 開工前必檢：資料檔 v2 一致性確認（`M2-T00`）

本輪開始前，請確認 `res://data/` 內為最新稽核版（非舊版 Google Drive 殘留）：
- `ruleset_s1.json`：`abomination` 溢出規則為 `extra_activation_same_type`（`ADJ-33`）、武器 ID 為 `ma_shotgun`（非 `mas_shotgun`）、`glass_bottle`（非 `glass_bottles`）。
- `equipment_s1.json`：`fire_axe.open_door_noisy == true`（`ADJ-27`）、`ma_shotgun.reload_profiles == ["ranged"]`（`ADJ-29`）、含 `starting_pool_count` 與 `derived_items.sniper_rifle`（`ADJ-31`）。
- `missions/mission_s1_m04.json` 含 **10 扇門**（含 `door_04_10`）；`m06` 含 **4 個重生點** + 2 扇 `smashed_door: true`；`m07` 含 `linked_door_id` 雙向配對；`m09` 含 `dead_player_still_eligible_for_recruit: true`。

---

## 1. 模組邊界與職責分工（嚴格 4 檔，每檔 ≤ 450 有效行）

### 1.1 `scripts/core/engine_loop.gd`（`CORE` — 主循環、LIFO 中斷棧與 `PendingPrompt`）
- **核心職責**：
  1. **開局初始化 `setup_mission(mission_id, survivor_ids, rng_seed)`**：
     - 建置 `State`、呼叫 `Topology.build_board()`、呼叫 `DeckManager.init_decks()` 分發開局裝備池（`crowbar:1, fire_axe:1, pistol:1, pan:3`，`ADJ-31`）並標記開局所在 `Building Compartment` 與 `pre_opened_buildings` 為 `has_been_opened = true`（`ADJ-17`）。
     - 支援注入確定性骰子佇列（`injected_rolls: Array[int]`）供 Headless 黑盒測試 100% 重現骰果與抽牌順序。
  2. **Master State Loop 狀態轉換**：
     - `SETUP` → `PLAYERS_PHASE` → `ZOMBIES_PHASE` → `END_PHASE`（清除非永久噪音、順時針輪替 `first_player_index`、重置 `has_searched_this_turn` / `killed_zombie_this_turn` / `ap_remaining`）→ 下一回合或 `GAME_OVER`。
     - **M3 預留接縫（Hooks）**：提供可注入之 `zombie_ai_runner`（M2 預設 stub：處理 `Extra Activation` 事件記錄與基本位移佔位，M3 接入完整 `zombie_ai.gd`）、`skills_hook`、`mission_rules_hook`。
  3. **LIFO `interrupt_stack`**：
     - 支援 `push_interrupt(event)` / `process_interrupts()`，依後進先出執行：建築揭示刷怪、`Aaahh!!` 生成、`Extra Activation`（含 `ADJ-32` Fatty+Walker 雙重耗盡時先壓 Fatty 後壓 Walker，確保先跑 Walker 再跑 Fatty；含 `ADJ-33` 場上已有 Abomination 重複抽中觸發 `ABOMINATION` Extra Activation）。
  4. **純資料 `PendingPrompt` 暫停／恢復**：
     - 公開入口：`dispatch(cmd: Dictionary) -> Dictionary` 與 `respond_prompt(prompt_id: String, choice: Dictionary) -> Dictionary`。
     - 當 `state.pending_prompt != null` 時，`dispatch()` 必須拒絕一般行動並回傳 `{ok: false, error: "PENDING_PROMPT_ACTIVE"}`。
     - 至少支援 4 類 M2 決策點：`DAMAGE_ALLOCATION`（遠程同層目標／友軍誤傷分配）、`WOUND_DISCARD`（受傷棄裝備或背包超上限棄牌）、`LEVEL_UP_SKILL`（Orange/Red 升級揀技）、`REROLL_OFFER`（`Plenty of Ammo` / `Plenty of Shells` 重擲選擇）。
  5. **全局危險等級與勝負判定**：
     - `global_danger_level` 永遠取場上存活倖存者（`highest_in_game_survivor`，`ADJ-01`）最高 XP（`0–6 BLUE`、`7–18 YELLOW`、`19–42 ORANGE`、`43+ RED`）。
     - 全體倖存者 `ELIMINATED` 即判 `DEFEAT`。

### 1.2 `scripts/core/actions.gd`（`HOOK-01`: `H1-01`–`H1-14`）
- **實作全部核心玩家行動與車內限制（`ADJ-10`）**：
  - **`MOVE`（`H1-01`）**：成本 `1 + zombies_in_departure_zone` AP；車內禁止（須先 `CAR_EXIT`）。
  - **`SEARCH`（`H1-02`）**：每名倖存者每回合限 1 次（除 Police Car / 技能覆寫外）；須室內（或 Police Car / Pimpmobile 所在區）、同區無喪屍、非 `no_search_zones`。支援 **`Flashlight` 疊加**（抽 `1 + flashlight_count` 張，`ADJ-30`）；一般建築抽中 `Aaahh!!` 壓入生成 Walker 且**不中斷剩餘抽卡**（`ADJ-30`）；Police Car 抽至武器為止並棄非武器，遇 `Aaahh!!` **強制中斷**；Pimpmobile 全場限搜 1 次，從 `unique_pool` 隨機抽 `ma_shotgun` 或 `evil_twins`。
  - **`OPEN_DOOR`（`H1-03`）**：車內禁止（`ADJ-10`）；檢查手槽武器 `can_open_door`（`fire_axe` 依 `open_door_noisy == true` 產生 1 噪音，`ADJ-27`）；檢查顏色鎖（M08 藍／綠門）；若具 `linked_door_id`（M07）同步開啟配對門；若目標 `Building Compartment` 尚未 `has_been_opened`，標記已開並將各房間揭示刷怪壓入 `interrupt_stack`（破門 `smashed_door` 或開局已揭示建築不重複觸發，`ADJ-05`/`ADJ-17`）。
  - **`REORGANIZE_TRADE`（`H1-04`）**：`1 AP`；同區可與另一倖存者免費交換裝備並各自重排手槽／背包；可在重整內執行免費物品合成（`scope + rifle -> sniper_rifle`；`gasoline + glass_bottle -> molotov`，受 `molotov_supply` 實體上限約束，`ADJ-26`）。
  - **`MELEE_ATTACK` / `RANGED_ATTACK`（`H1-05` / `H1-06`）**：委派至 `combat.gd`。
  - **`CAR_ENTER` / `CAR_EXIT`（`H1-07`）**：`1 AP`；上車須同區無喪屍且有空位；落車不限。
  - **`CAR_CHANGE_SEAT`（`H1-08`）**：`1 AP`；車內切換 `DRIVER` / `PASSENGER`。
  - **`CAR_DRIVE`（`H1-09`）**：限 `DRIVER`，`1 AP`，移動 1–2 條相鄰街道（僅限 `allow_driving == true` 任務），每進入 1 區即委派 `combat.gd` 結算車撞攻擊（`H2-05`）。
  - **`TAKE_OBJECTIVE`（`H1-10`）**：`1 AP`，同區有目標物，獲 `xp_reward`（一般 5 XP）並檢查升級／解鎖門或重生點。
  - **`MAKE_NOISE`（`H1-11`）**：`1 AP`，所在區 `noise_tokens += 1`。
  - **`RELOAD`（`H1-12`）**：`1 AP`，重置手槽需裝彈武器之 `ranged` 裝彈狀態（雙持相同款 `1 AP` 同時裝滿兩把）。
  - **`PASS` / `END_SURVIVOR_TURN`**：結束當前倖存者行動（耗盡剩餘 AP）。

### 1.3 `scripts/core/combat.gd`（`HOOK-02`: `H2-01`–`H2-05`）
- **核心戰鬥與擊殺結算**：
  1. **擲骰、雙持與重擲（`H2-01`）**：
     - 雙持 2 把相同且 `dual: true` 武器時，擲骰數加倍（`dice * 2`）。
     - **`Plenty of Ammo` / `Plenty of Shells`（`ADJ-28`）**：`Plenty of Ammo` 僅適用 `pistol`、`evil_twins`、`rifle`、`sniper_rifle`（**不含 `submachine_gun`**）；持有 `N` 張同類彈藥卡於同一次遠程攻擊提供最多 `N` 次全骰重擲（透過 `REROLL_OFFER` prompt 或測試預設旗標決定是否重擲）。
     - **`Ma's Shotgun` 雙模式（`ADJ-29`）**：`ranged` 攻擊後設 `is_loaded = false`；`melee` 攻擊無視 `is_loaded` 且不消耗裝彈狀態。
     - 武器具 `noisy: true` 時於攻擊者所在區 `+1` 噪音（`molotov.noisy == true`，`ADJ-27`）。
  2. **近戰結算（`H2-02`）**：玩家自由分配命中至目標區內任意喪屍（受 `damage >= zombie.min_damage_to_kill` 門檻約束：Walker/Runner=1、Fatty=2、Abomination=3）。
  3. **遠程目標優先序與友軍誤傷（`H2-03`）**：
     - 嚴格依 `SURVIVOR` → `WALKER` → `FATTY / ABOMINATION` → `RUNNER` 順序分配命中（同層多目標或 `FATTY / ABOMINATION` 混合時由玩家選擇，清零該層才溢出至下一層）。
     - 友軍誤傷（`ADJ-11`、`ADJ-16`）：`2 Damage` 武器對友軍造成 `2 Wounds`；友軍誤傷**不強制棄置裝備**（僅直接塞入 `Wounded Card`，超背包上限才觸發棄牌，與喪屍攻擊分離）。
  4. **Molotov（`H2-04`）**：射程 `0–1`、拋擲後棄置並歸還 `molotov_supply`、產生 1 噪音，**消滅目標區所有喪屍（含 Abomination）及所有倖存者（不可防傷，`ADJ-11`）**。
  5. **車撞攻擊（`H2-05`）**：依目標區內實體總數（喪屍＋非車內倖存者）擲骰（`4+` 命中、`Damage 1`），依遠程優先序結算，友軍誤傷套用 `ADJ-16`。
  6. **統一擊殺管線 `on_zombie_killed(state, killer, zombie)`**：移除喪屍 → 歸還 `miniature_pool` → `killer.xp += (5 if ABOMINATION else 1)` → `killed_zombie_this_turn = true` → 即時檢查升級（7/19/43 XP）與 `global_danger_level`。

### 1.4 `scripts/core/deck_manager.gd`（`HOOK-06` & `HOOK-07`）
- **裝備牌庫（`HOOK-06`）**：
  - 依 `equipment_s1.json` 精確建構 62 張實體牌：抽離 `starting_pool_count` 張開局裝備、`ma_shotgun` / `evil_twins`（Pimpmobile 專用）、`molotov`（放 `molotov_supply` 供應堆，上限 2，`ADJ-26`），其餘洗入 `equipment_draw_pile`。
  - 抽空時將 `equipment_discard_pile` 洗回抽牌堆（**不回收**倖存者身上、`molotov_supply` 或 Pimpmobile 尚未搜出之唯一卡）。
- **喪屍生成牌庫與模型耗盡（`HOOK-07`）**：
  - 建構 42 張 `#1`–`#42`（M00 依任務配置使用指定子集）；抽空即重洗 `spawn_discard_pile`。
  - 標準生成（`H7-01`）、`Fatty` 附帶 2 隻 `Walker` 護衛（`H7-02`，僅 Spawn 觸發、非 Split）、`Abomination` 唯一上限 1（場上已有時重複抽中觸發 `ABOMINATION` Extra Activation，`ADJ-33`）。
  - `Extra Activation` 卡（`#37`–`#40`，`H7-04`）：Blue 等級無效；Yellow/Orange/Red 不生怪，壓入該類型 `Extra Activation` 至 `interrupt_stack`。
  - `Manhole` 卡（`#41`–`#42`，`H7-05`）：於所有 `manhole_count > 0` 的 Zone 依 `manhole_count` 倍率生成（`ADJ-34`）；Fatty 同樣附帶 +2 Walker 護衛（`ADJ-32`）；多下水道遇模型不足時，按 `zone_id` 升冪擺滿剩餘模型後觸發 `Extra Activation`；若同時觸發 Fatty 與 Walker 模型耗盡，LIFO 先壓 Fatty、後壓 Walker，確保**先執行 Walker Extra Activation，再執行 Fatty**（`ADJ-32`）。

---

## 2. 強制 Headless 黑盒測試清單（`tests/test_m2_loop_combat_decks.gd`）

執行指令必須 Exit Code `0`，且 `test_m1_topology.gd` 與 `test_m2_loop_combat_decks.gd` 兩支均 100% PASS：

| 測試編號 | 驗證項目（必測斷言） | 對應條文 |
| :--- | :--- | :--- |
| `M2-T00` | **資料 v2 完整性鎖**：驗證 `ruleset_s1.json`、`equipment_s1.json`、`m04`（10門）、`m06`（4重生+2破門）、`m07`（配對門）、`m09`（復活招募）全為 v2 版 | Data Audit |
| `M2-T01` | **Master Loop 與 AP／危險等級**：回合輪替、First Player 順移、噪音清除、Yellow +1 AP、`highest_in_game_survivor` 危險等級計算 | `CORE`, `ADJ-01` |
| `M2-T02` | **開門噪音、破門與配對門**：`Fire Axe` 開門 +1 噪音（`Crowbar` 靜音）；開局所在建築與 M06 破門不觸發刷怪；M07 開一門雙門同步開啟 | `ADJ-05`, `ADJ-17`, `ADJ-27` |
| `M2-T03` | **搜索、`Flashlight` 疊加與 `Aaahh!!`**：2 支手電筒抽 3 張、建築內抽中 `Aaahh!!` 生 1 Walker 且不中斷剩餘抽卡；Police Car 遇 `Aaahh!!` 強制中斷；Pimpmobile 限搜 1 次 | `ADJ-30`, `H1-02` |
| `M2-T04` | **車內限制、駕駛與車撞**：車內禁止 `MOVE`／`OPEN_DOOR` 但允許 `SEARCH`/`RELOAD`/`COMBAT`；駕駛 1–2 格觸發車撞攻擊 | `ADJ-10`, `H1-07..09`, `H2-05` |
| `M2-T05` | **遠程優先序、友軍誤傷與 `Ma's Shotgun`**：遠程先打友軍且 2 Damage 造 2 Wounds、友軍誤傷不強棄裝備；`Ma's Shotgun` 開槍後未裝彈仍可近戰 | `ADJ-11`, `ADJ-16`, `ADJ-29` |
| `M2-T06` | **`Plenty of Ammo` 與 `Molotov`**：2 張 `Plenty of Ammo` 可重擲 2 次且不適用 `submachine_gun`；`Molotov` 限 2 支供應、產生 1 噪音並無差別清光 Abomination 與同區倖存者 | `ADJ-26`, `ADJ-27`, `ADJ-28`, `H2-04` |
| `M2-T07` | **牌庫重洗、`Abomination` 重複與 `Manhole` 雙耗盡**：裝備重洗不回收身上／供應堆；場上已有 Abomination 再抽中觸發 `ABOMINATION` Extra Activation；`Manhole` 雙下水道倍率 + `zone_id` 升冪補滿 + Fatty/Walker 雙耗盡時 LIFO 先 Walker 後 Fatty | `ADJ-32`, `ADJ-33`, `ADJ-34`, `H7-01..05` |
| `M2-T08` | **`PendingPrompt` 阻斷與恢復**：觸發 `PendingPrompt` 時一般 `dispatch` 被拒，送入正確 `respond_prompt` 後無縫續跑至狀態乾淨 | `rules_v2 §1.3` |

---

## 3. 完成標準與停工交付

1. `godot --headless --path /home/antigravity/mobile-zombicide-s1-v2 --script res://tests/test_m1_topology.gd` → Exit Code `0`。
2. `godot --headless --path /home/antigravity/mobile-zombicide-s1-v2 --script res://tests/test_m2_loop_combat_decks.gd` → Exit Code `0`。
3. 所有 `.gd` 檔案有效行數均 **≤ 450 行**，零 UI 引用、零 `.tscn`。
4. 更新 `STATUS_REPORT.md` 並**立即停止於 M2 邊界**，等待驗收後再核准 M3。
