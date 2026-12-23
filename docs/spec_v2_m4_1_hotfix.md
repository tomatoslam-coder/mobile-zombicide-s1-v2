# Milestone 4.1 全面修復與全互動接駁掃描規格書（`spec_v2_m4_1_hotfix`）

| 屬性 | 內容 |
| :--- | :--- |
| **所屬專案** | `/home/antigravity/mobile-zombicide-s1-v2` |
| **前置安全點** | 開始前必須先執行 `git commit` 保存 M4 基線 |
| **本輪目標** | 一次性根治 M4 手機實機發現之 6 項 Bug、全面掃描並修通其餘 7 條未實測之 UI→Engine 互動接駁路徑、補齊字型 0 缺字檢查與真實 `state` 回歸斷言，並重新匯出至 GitHub Pages |
| **硬性紅線** | 全專案每隻 `.gd` 有效行數嚴格 **≤ 450 行**（若 `hud_controller.gd` 接近上限，請將彈窗路由或測試輔助抽離至對應 `modal_*.gd`）；M1–M3 全部 206 項核心斷言零回歸 |

---

## 1. 六項已發現問題（逐項根治）

### 修復 1：字體放大一倍＋根治繁中缺字（`□`）＋2.5D 直立企立牌辨識度升級
- **字型**：將 `assets/fonts/` 換成完整繁體中文／CJK 字型（`.otf` / `.ttf`），確保 `scripts/ui/` 與 `data/` 全部繁中字符 **0 缺字**（杜絕 `無法□行`、`傷□`、`[□進]`、`[□□]`、`[□移]`）。
- **字體放大一倍（手機橫屏基準）**：
  - 頂部狀態條與角色切換按鈕：**`22–24px`**
  - 右側角色欄裝備／AP／XP／技能按鈕與內文：**`24–28px`**（右側面板寬度調至 `28–30%` 防截字）
  - 右側角色標題與彈窗標題：**`32–36px`**；彈窗選項與骰子數字：**`28–36px`**
- **2.5D 立牌視覺**：
  - `piece_renderer_3d.gd` 所有角色與喪屍 `Sprite3D` 改為直立 **`BILLBOARD_FIXED_Y`**（垂直站立面向鏡頭，嚴禁扁平斜躺）。
  - 以不同高度／色碼清楚區分單位：倖存者（亮藍直立牌＋角色名）、行屍 Walker（綠）、奔跑者 Runner（黃）、胖子 Fatty（橙、較寬）、憎惡 Abomination（深紅、最高最寬）。

### 修復 2：修正攻擊範圍紅格計算（杜絕亂亮 `射距 2`）
- `hud_controller.gd` / `board_view_3d.gd` 嚴格依據手槽所有可用武器之實際 `range_min`–`range_max` 與 `topology.has_los()` 計算可攻擊區。
- 僅持近戰（`Pan` / `Crowbar`，`range_max == 0`）時，**只亮自身所在格（射距 0）**；持 `Pistol`（`range_max == 1`）時，**絕不可亮距離 ≥ 2 之格**。

### 修復 3：禁止彈窗點擊穿透誤觸移動＋同射程雙武器必彈 2 選 1
- 任何彈窗或浮動選單開啟期間、以及剛關閉的當幀，必須完整吞掉輸入事件（`set_input_as_handled()` + 1 幀防穿透鎖），嚴禁將點擊傳遞給 `board_view_3d.gd` 導致角色無故移動；點擊空白處關閉浮動選單時亦不可觸發移動。
- 攻擊點選目標格時，若當前角色雙手有 **≥ 2 把武器（或 `Ma's Shotgun` 近／遠雙模式）**皆可打該格，**必須先彈出「2 選 1 武器條」**（標示武器名、骰數、命中值、傷害），由玩家點選後才擲骰。

### 修復 4：修正近戰顯示命中（如 `4 命中 1 傷`）卻未擊殺行屍
- 檢查 `combat.gd`、`hud_controller.gd` 與 `modal_combat_cards.gd`：
  - 近戰命中若觸發 `DAMAGE_ALLOCATION` `PendingPrompt`，彈層必須顯示該格可擊殺敵人按鈕，點選後呼叫 `engine.respond_prompt()` 真正執行 `on_zombie_killed()` 移除喪屍並加 XP（若同格僅單一喪屍類型，按 `[確認]` 時自動送出對應 `respond_prompt()` 完成擊殺，絕不可只關窗不結算）。
  - 骰子彈層清楚標示每粒命中骰擊殺／打中的單位名稱（如 `擊殺 行屍`、`MISS`）。

### 修復 5：修正單次咬傷掉裝後即死（防雙重扣血）
- 檢查 `zombie_ai.gd`、`engine_loop.gd` 與 `modal_inventory_damage.gd`：
  1. 確保 **1 隻喪屍攻擊只增加 1 點 `wounds`**，絕不可在建立 `WOUND_DISCARD` prompt 前後重複加傷。
  2. 若同一次喪屍結算對單一角色累計傷害 **≥ 2（且無 `Tough` 抵銷）**，視窗必須明確顯示來源與總傷（如 `受到 2 隻行屍攻擊（共 2 傷）— 致命陣亡`），直接判死並跳過無意義掉裝。

### 修復 6：修正手機點擊角色唔易撳中（100% 必中觸控）
- `board_view_3d.gd` / `piece_renderer_3d.gd` 將角色、門、X 目標、車輛的 `CollisionShape3D` **加大至少 1.5 倍並加厚成直立柱體**；Raycast 嚴格優先命中實體物件，其次才判地面格（並對當前角色加入螢幕距離 `≤ 48px` 吸附）。
- **必中備援入口**：點擊**當前選中角色所在的整個 Zone 格**（非移動目標格），或點擊**右側角色面板頂部的角色名稱**，皆直接彈出該角色的 4 格行動選單。

---

## 2. 全互動路徑 UI→Engine 接駁掃描（主動排查 7 條未實測主線）

請主動檢查並修復以下 7 條流程的 UI 回呼與 `engine.dispatch()` / `respond_prompt()` 接駁，確保每條均能真正改寫 `engine.state` 且不會卡死或漏結算：

1. **開門與建築揭示**：點門 Token 開門 → 門變 `open`、首次開未開建築真有刷怪並觸發 Spawn 導覽；M06 破門不刷怪；M07 雙門同步開啟。
2. **搜索、收卡、滿 5 格棄牌與搜索技能**：抽卡彈層按「收下」→ 裝備真入袋；手電筒疊加抽多張；滿 5 格自動展開棄牌欄並維持上限 5；`Matching Set!` / `Destiny` 按鈕真觸發對應效果。
3. **重整、同區交換與兩種合成**：單人重整互換手槽／背包；同區雙欄交換真把裝備移交隊友；合成 `Sniper Rifle`（`Rifle+Scope`）與 `Molotov`（`Gasoline+Glass Bottle`）真消材料產出成品並扣 `molotov_supply`。
4. **車輛全流程（M03 / M06）**：點車上車（`car_seat != NONE`）、車內點車駕駛 1–2 格＋結算車撞傷害、換位、落車（`car_seat == NONE`）。
5. **遠程重擲與狙擊指定**：`Plenty of Ammo` / `Lucky` 重擲按鈕真重新擲骰並扣次數；`Sniper` / `Sniper Rifle` 彈出該格敵人清單並精準擊殺指定類型。
6. **升級（LV UP）**：跨 7 / 19 / 43 XP 彈出 LV UP 視窗，Yellow 即加 `+1 AP`，Orange / Red 點選技能後真寫入 `unlocked_skills` 並於右側欄顯示。
7. **關卡專屬物件（M06 / M07 / M08）**：M06 點車裝卸食物/水更新車底計數；M07 無怪點 Spawn 破壞重生點；M08 未拿藍／綠 X 點色門顯示原因提示、拿取後成功開門。

---

## 3. 強制自動化防呆驗證與交付

1. **Python 字型缺字檢查**：掃描 `scripts/ui/*.gd` 全部繁中字符對照專案字型 cmap，**缺失字數必須 == 0**。
2. **`tests/test_m4_ui_smoke.gd` 擴充真實 `state` 回歸斷言**（不可只驗證「視窗開關沒報錯」，必須驗證操作後真實狀態）：
   - 射程鎖（`Pan+Crowbar` 僅亮 0 格；`Pistol` 不亮 ≥2 格）
   - 防穿透鎖（點擊彈窗確認後全場角色位置不變）＋ 雙武器 2 選 1 觸發鎖
   - 近戰真擊殺鎖（命中按確認後 `active_zombies.size()` 實質 -1、`xp` 實質 +1）
   - 單傷不即死鎖（0 傷受 1 隻行屍咬＋棄裝後 `wounds == 1` 且 `status == ALIVE`）
   - 備援入口鎖（點當前格／點右側角色名均彈出行動選單）
   - 上述 §2 之 7 條未測主線全數加入「走完 UI 回呼 → 驗證 `engine.state` 真實變化」斷言
3. **全套通過與匯出**：
   - `test_m1_topology.gd`、`test_m2_loop_combat_decks.gd`、`test_m3_ai_skills_missions.gd`、`test_m4_ui_smoke.gd` 全數 **Exit Code 0 PASS**。
   - 全部 `.gd` 有效行數 **≤ 450 行**。
   - 直接重新匯出 HTML5 Web 版推上 GitHub Pages，更新 `STATUS_REPORT.md` 後停止等待手機複測。
