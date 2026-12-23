# Milestone 3 規格書 — 喪屍 AI、全技能系統與 M00–M10 任務特規（`spec_v2_m3`）

| 屬性 | 內容 |
| :--- | :--- |
| **所屬專案** | `/home/antigravity/mobile-zombicide-s1-v2` |
| **前置條件** | Milestone 1（70 assertions）+ Milestone 2（80 assertions）全數 PASS |
| **本輪範圍** | `zombie_ai.gd`、`skills.gd`、`mission_rules.gd` + `test_m3_ai_skills_missions.gd` |
| **對應規則權威** | `docs/SPEC_LOCK.md`（v1.0 FINAL：`HOOK-03` + `HOOK-05` + `HOOK-08` + 全部 `ADJ-01..34`） |
| **硬性紅線** | 每隻 `.gd` 有效行數 **≤ 450 行**；**零 UI / 場景檔**；**完成 M3 後強制停工（HARD STOP GATE）**，等待 Frankie 與 Gemini 簽發 `spec_v2_m4_whitebox` 前嚴禁建立任何 UI／`.tscn` |

---

## 1. 模組邊界與職責分工（嚴格 3 隻新核心檔，每檔 ≤ 450 有效行）

> 註：若 `actions.gd`（417 行）或 `topology.gd`（388 行）接入 M3 hook 時有超行風險，請透過 `engine_loop.gd` 統一調用 `skills.gd` / `mission_rules.gd` 鉤子，嚴禁讓任何檔案超過 **450 有效行**。

### 1.1 `scripts/core/zombie_ai.gd`（`HOOK-03`: `H3-01`–`H3-05`）
- **核心職責**：
  1. **雙步啟動流程（`H3-04`）**：
     - `ZOMBIES_ACTIVATION_STEP1`：全場存活喪屍各執行 1 次 `Zombie Action`（同區有 `ALIVE` 倖存者則攻擊，否則移動 1 格）。
     - `ZOMBIES_ACTIVATION_RUNNERS_STEP2`：僅存活 `RUNNER` 重置 `has_attacked_this_step = false`，再執行第 2 次 `Zombie Action`。
     - `Extra Activation`（`H3-05`）：由 `interrupt_stack` 觸發時，對指定類型全場喪屍執行完整啟動（`RUNNER` 具備 2 `Zombie Action`；連鎖模型耗盡不人為截斷，`ADJ-14`）。
  2. **喪屍攻擊與分傷（`H3-01`）**：
     - 同區每隻攻擊喪屍造成 1 Wound（無需擲骰）；若同區有多名倖存者，透過 `PendingPrompt`（`ZOMBIE_DAMAGE_TARGET`）由玩家自由分配傷害。
     - **喪屍攻擊棄裝備分離（`ADJ-16`）**：每次喪屍攻擊造成 Wound 時，強制棄置 1 張自選裝備（如有）換入 `Wounded Card`；達 `max_wounds`（一般 2）即標記 `ELIMINATED`（並立即清除其 `loud_override`，`ADJ-24`）。
     - **`Tough`（`ADJ-02`）**：僅於正式 `ZOMBIES_ACTIVATION_STEP1` / `STEP2` 生效（每 Zombies' Phase 抵銷首次喪屍攻擊 Wound）；Players' Phase 開門／`Aaahh!!`／耗盡觸發之 `Extra Activation` **不可觸發 `Tough`**。
  3. **索敵、視野優先與 `Effective Noise`（`H3-02`）**：
     - **視野永遠優先於噪音（`ADJ-12`）**：先檢查所有具 LOS 且含 `ALIVE` 倖存者之區域；若有多個可見區域，比較完整 **`Effective Noise`**（`zone_noise_tokens + zone_permanent_noise + 非靜音倖存者人數`，計入 `Loud` 覆寫，`ADJ-13`）。
     - 無可見倖存者時，追全圖最高 `Effective Noise` 區域（含 M07 7 點永久噪音出口）。
  4. **尋路、分裂與平手裁決（`H3-03`）**：
     - 委派 `topology.gd` 雙層 BFS（無門最短路優先，次選開門路徑）。
     - **多條等長最短路徑（Split）**：該格該類型喪屍平分走各最短路；奇數餘數若需補齊，從 `miniature_pool` 生成新模型（Split 產生之 `Fatty` **不附帶 Walker 護衛**；若模型耗盡，按規則觸發 `H3-05` `Extra Activation`）。
     - 無法分裂之單體／非分裂平手：採 `SYSTEM_TIE_BREAKER`（`zone_id` 字典序升冪，`ADJ-15`），不彈出不必要 UI prompt。

### 1.2 `scripts/core/skills.gd`（`HOOK-05`: Season 1 全技能註冊表）
- **資料驅動設計**：
  - 依 `survivors_s1.json` 動態讀取每位倖存者（Wanda, Doug, Amy, Ned, Phil, Josh）之 Blue / Yellow / Orange / Red 技能樹，絕不硬編碼角色名。
  - 以乾淨的 Hook Registry 模式覆寫 `engine_loop` / `actions` / `combat` / `zombie_ai` / `deck_manager` 行為（保持 ≤ 450 有效行）：
    - **行動／移動類**：`+1 Action`、`+1 Free Move`、`+1 Free Combat`、`+1 Free Melee`、`+1 Free Ranged`、`+1 Free Search`、`2 Zones per Move Action`、`Slippery`（免除離區額外 AP，但進有怪區仍立即停步，`ADJ-08`）、`Medic`、`Born leader`（`0 AP`、無距離/LOS 限制、多人可疊加 `born_leader_pending_action += 1`，`ADJ-22`）。
    - **戰鬥／防傷類**：`+1 Die: Combat/Melee/Ranged`、`+1 to Dice Roll: Combat/Melee/Ranged`、`+1 Damage: Melee/Ranged`、`Sniper`（遠程自由指定目標不誤傷友軍）、`Ambidextrous` / `Gunslinger` / `Swordmaster`（視為具 Dual 屬性，並與 `Matching Set!` 聯動，`ADJ-25`）、`Tough`（`ADJ-02`）、`Hoard`（額外裝備格）。
    - **搜索／裝備／噪音類**：`Starts with a [Equipment]`（開局領取指定武器）、`Destiny`（`0 AP` 重抽裝備卡，**可取消 `Aaahh!!`**，`ADJ-23`）、`Matching Set!`（抽中 Dual 或受雙持技視為 Dual 之武器時檢索第 2 張同名卡並重洗，`ADJ-25`）、`2 cocktails are better than 1`（上限 `min(2, molotov_supply)`，`ADJ-26`）、`Loud`（`0 AP` 標記自身為全圖最高噪音，陣亡即時清除，`ADJ-24`）、`Lock it down`（關門，`ADJ-10` 車內禁用）、`Rotten`（條件式無視）。

### 1.3 `scripts/core/mission_rules.gd`（`HOOK-08`: M00–M10 全任務特規）
- **資料驅動讀取 `mission_s1_m00.json`–`m10.json`**，統一處理 `win_conditions`、`lose_conditions`、`special_rules`：
  - **M00 Tutorial**：開局僅發 `pan`、指定 spawn 子集、全取目標即勝；開局所在建築預開（`ADJ-17`）。
  - **M01 City Blocks**：全取目標 + 攜帶 `canned_food`、`rice`、`water` 至少各 1 張，接觸 Exit Zone 即 `0 AP` 自動撤離（`ADJ-19`）。
  - **M02 Y-Zone**：所有**剩餘存活**倖存者（容許中途陣亡，`ADJ-18`）到達 Exit Zone 即勝；`obj_med_cabinet` 立即移除 1 張 `Wounded Card`。
  - **M03 The 24hrs Race**：任一倖存者達 Red（43+ XP）即勝；支援車輛駕駛／搜索。
  - **M04 Drive-By Shooting**：全取 7 目標後，所有剩餘存活倖存者齊聚同一 Spawn Zone 且清光該區喪屍即勝。
  - **M05 Big W / M10 Small Town**：全取目標即勝。
  - **M06 The Escape**：`no_search_zones`（起點禁搜）；`1 AP` 將食物／水卡裝卸至同區車底；載有倖存者之車輛駛抵 Exit Zone 離場並累積車上物資 ≥ 6 張即勝；2 扇破門預開不刷怪。
  - **M07 Grindhouse**：開局 15 房各放 1 Walker（開門照常揭示刷怪）；`linked_door_id` 雙門同開；2 個永久 7 噪音喪屍出口，喪屍到達即**置旁不歸還 `miniature_pool`**（`ADJ-20`），逃逸達 4 隻即敗；`1 AP` 於無怪重生點執行 `NEUTRALIZE_SPAWN`（全部失效即勝，門鎖著時重生點仍照常刷怪）。
  - **M08 Zombie Police**：藍／綠目標解鎖對應色門，藍目標同步啟動藍重生點；至少 1 名倖存者佔領且清光 `7B:room_1`（Bunker）即勝。
  - **M09 Might Makes Right**：1–3 人局、每人 1 隻起手、車輛不可駕駛但警車可搜；4 隱藏目標（3 中性招募無裝備新倖存者 + 1 藍標無招募）；**名下全滅玩家仍具招募資格**（`ADJ-03`、`ADJ-06`），最少倖存者玩家獲新角（平手由拾取者指定）；全取目標後，在起點區 `0 AP` 自動撤離（`ADJ-19`）達人數門檻（1P:4 / 2P:5 / 3P:6）即勝。

---

## 2. 強制 Headless 黑盒測試清單（`tests/test_m3_ai_skills_missions.gd`）

執行全部 3 支測試檔均須 Exit Code `0`：

| 測試編號 | 驗證項目（必測斷言） | 對應條文 |
| :--- | :--- | :--- |
| `M3-T01` | **喪屍雙步啟動、視野優先、`Effective Noise` 與 `Loud`**：Runner 兩步行動；視野壓過 `Loud` 噪音；發動者陣亡即時清 `Loud`；喪屍攻擊強制棄裝備換傷卡 | `H3-01..04`, `ADJ-12`, `ADJ-13`, `ADJ-16`, `ADJ-24` |
| `M3-T02` | **分裂（Split）、無護衛與 `Tough` 邊界**：等長路徑分裂（Fatty Split 不帶 Walker）；`SYSTEM_TIE_BREAKER`；`Tough` 擋 Zombies' Phase 首傷但不擋 Players' Phase Extra Activation | `H3-03`, `ADJ-02`, `ADJ-14`, `ADJ-15` |
| `M3-T03` | **核心技能聯動**：`Born leader`（0 AP 無距離限制、多人疊加）；`Destiny` 取消 `Aaahh!!`；`Matching Set!` + `Gunslinger`/`Swordmaster` 聯動；`2 cocktails` 受 2 張供應上限約束；`Slippery` 進怪區停步 | `ADJ-08`, `ADJ-22`, `ADJ-23`, `ADJ-25`, `ADJ-26` |
| `M3-T04` | **M01 / M02 / M04 / M06 任務特規**：M01 攜物資接觸 Exit `0 AP` 撤離；M02 醫藥箱去傷 + 陣亡容許勝利；M06 車底裝卸 6 物資駛離勝 | `ADJ-18`, `ADJ-19`, `H8-05..06` |
| `M3-T05` | **M07 Grindhouse 完整閉環**：雙門同開 + 15 初始 Walker + 永久 7 噪音引怪 + 逃逸置旁不歸還模型池 + 逃逸 4 隻判敗 + 清怪失效重生點判勝 | `ADJ-20`, `H8-04` |
| `M3-T06` | **M08 Zombie Police 鎖門與 Bunker 勝**：未拿藍／綠目標禁開對應門；拿藍目標解藍門並啟動藍重生點；佔領並清光 `7B:room_1` 判勝 | `H8-03`, `ADJ-07` |
| `M3-T07` | **M09 Might Makes Right 招募與死人玩家**：全滅玩家被跳過 First Player 但仍優先招募新倖存者（無裝備）；全取目標後於起點 `0 AP` 撤離達標判勝 | `ADJ-03`, `ADJ-19`, `H8-05` |
| `M3-T08` | **端到端完整對局冒煙測試（M00）**：不直接改寫內部欄位，純透過 `dispatch()` 與 `respond_prompt()` 跑完整場 M00 直至 `VICTORY` | `CORE` |

---

## 3. 完成標準與【強制停工關卡 HARD STOP GATE】

1. 以下 3 支 Headless 測試全數 Exit Code `0` PASS：
   - `godot --headless --path /home/antigravity/mobile-zombicide-s1-v2 --script res://tests/test_m1_topology.gd`
   - `godot --headless --path /home/antigravity/mobile-zombicide-s1-v2 --script res://tests/test_m2_loop_combat_decks.gd`
   - `godot --headless --path /home/antigravity/mobile-zombicide-s1-v2 --script res://tests/test_m3_ai_skills_missions.gd`
2. 全專案所有 `.gd` 檔案有效行數 **≤ 450 行**，零 UI 引用、零 `.tscn`。
3. **【HARD STOP BEFORE M4 WHITEBOX UI】**：更新 `STATUS_REPORT.md` 並**立即強制停工**。在收到 Frankie 與 Gemini 專門討論並簽發的 `spec_v2_m4_whitebox.md` 之前，**絕對不可建立任何 UI、HUD、按鈕、地圖渲染或 `.tscn` 場景**。
