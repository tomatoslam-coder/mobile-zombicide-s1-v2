# Zombicide Season 1 — Core Engine `SPEC_LOCK.md`

| 屬性 | 內容 |
| :--- | :--- |
| **參考原典** | `rulebook-zombicide-season-1.pdf`（Fifth Reprint, Jan 2014，P.1–P.32） |
| **鎖定範圍** | 主循環狀態機（State Loop）、核心狀態變數（Single Source of Truth）及全部子系統（`HOOK-01`–`HOOK-08`，34 項裁決 `ADJ-01`–`ADJ-34`） |
| **狀態** | `ALL LOCKED — v1.0 FINAL (CORE + HOOK-01..08)` |
| **規則優先權階層** | `Mission Special Rules [P.20]` > `Skill Rules [P.18]` > `Core Rules [P.4–P.17]` > `Turn Summary [P.32]` |

### 標準術語詞彙表（Canonical Glossary）

| 標準術語 | 對應變數／定義 |
| :--- | :--- |
| **`AP`** | 玩家倖存者行動點（`1 AP = 規則書 1 Action`，對應 `ap_remaining`），與喪屍行動區分。 |
| **`Zombie Action`** | 喪屍於 Activation Step 消耗之行動（Walker / Fatty / Abomination = 1；Runner = 2）。 |
| **`Noise Token` / `Permanent Noise` / `Effective Noise`** | 分別對應 `zone_noise_tokens`（End Phase 清零）、`zone_permanent_noise`（End Phase 保留）、及 `effective_noise(Z)`（AI 索敵比較值）。 |
| **`Building Compartment`** | 建築分區（`BuildingID`）：僅透過 `INTERIOR_OPENING` 連通、且以 `DOOR` 邊界切割之室內 Zone 集合。 |
| **`Reload`** | 需裝彈武器之裝彈狀態與操作（`is_loaded`）。 |
| **`Wound`** | 倖存者傷害單位；每 1 未抵銷 `Wound` 對應 1 張佔用裝備格且不可棄置／交易之 `Wounded Card`。 |
| **`SYSTEM_TIE_BREAKER`** | 全系統確定性排序規則：區域序按 `zone_id` 升冪；方向序按順時針 `N → E → S → W`，同向再按 `target_zone_id` 升冪。 |

---

## 1. 已鎖定缺口裁決（Locked Adjudications）

| 裁決編號 | 議題 | 鎖定規格 | 影響範圍 |
| :--- | :--- | :--- | :--- |
| **ADJ-01** | 已撤離版圖倖存者（`EXITED_BOARD`）與全局危險等級 | 離開版圖置旁仍屬 `still in the game`，**`global_danger_level` 計算集合為 `status ∈ {ALIVE, EXITED_BOARD}`**；僅 `ELIMINATED` 會令危險等級下降。 | `global_danger_level`、Node 2C `[P.13-14, P.21, P.26, P.29]` |
| **ADJ-02** | `Tough` 技能於非 Zombies' Phase 觸發的 `Extra Activation` | `Tough` **僅適用於正式 Zombies' Phase**（`ZOMBIES_ACTIVATION_STEP1` / `ZOMBIES_ACTIVATION_RUNNERS_STEP2`）；Players' Phase 內因開門、`Aaahh!` 或模型耗盡觸發之 `Extra Activation` 攻擊**不觸發 `Tough`**。 | `tough_used_this_zombies_phase`、Node 1、2A/2B `[P.10, P.13-14, P.19]` |
| **ADJ-03** | 無存活倖存者玩家的 `First Player Token` 傳遞 | End Phase 順時針移交 First Player Token 時，**僅傳給下一位持有至少 1 名 `status == ALIVE` 倖存者的玩家**，直接略過名下已全滅的玩家（但該玩家身分仍存在於 `player_order` 中，可供 M09 接收新倖存者）。 | `first_player_index`、Node 3、M09 `[P.4, P.29, P.32]` |
| **ADJ-04** | 開門首次刷怪中途觸發 `Extra Activation` 致死 | `Extra Activation` 與死亡均即時結算，之後該 `Building Compartment` 剩餘房間**即時採用更新後的 `global_danger_level`** 並**繼續完成所有剩餘房間抽卡**（即使開門者本人陣亡）。 | `H4-05`、`global_danger_level` `[P.10, P.13-14]` |
| **ADJ-05** | Mission 06「Smashed door」開局建築分區狀態 | 開局已破開的門不計為已揭示，該 `Building Compartment` 開局 **`has_been_opened = false`**（除非同時含開局玩家區，見 **ADJ-17**）；待**玩家首次打開該分區的門**時觸發刷怪。 | `H4-05`、`buildings.has_been_opened` `[P.10, P.26]` |
| **ADJ-06** | 室內多門連通不同街道之 LOS 延伸 | 同一房間若有多扇 `OPEN` 門通向不同正交方向街道（如東門與北門同開），室內 Actor 視野**同時沿各開門的正交直線貫穿對應街道**；由街道望入室內則正交穿過開門進入門後 1 格即止。 | `H4-03` `[P.5]` |
| **ADJ-07** | 室內門（Interior Door）對建築空間的切割 | 室內門（`link_type == DOOR`，如 Mission 08 藍／綠 Bunker 門）後方視為**獨立 `Building Compartment`**；計算 `building.zone_ids` 首次揭示範圍時**僅穿透 `INTERIOR_OPENING`，絕不穿透 `DOOR`**。 | `buildings.zone_ids`、`H4-05` `[P.10, P.28]` |
| **ADJ-08** | `Slippery` 與多格移動技能並存 | `Slippery` 僅免除離開有喪屍區域之額外 `AP`；與多格移動技能並存時，**進入有喪屍區域依然立即終止該次 Move**。 | `H1-01` `[P.10, P.19]` |
| **ADJ-09** | 遠程／車輛攻擊同優先層目標分配 | 命中逐發結算；Tier 1 多名友軍與 Tier 3 Fatty / Abomination（可同區存在，`[P.9]` 僅限制 Abomination 生成時單獨出現）均由**玩家自由分配**，必須清零該層先會溢出至下一層。 | `H2-03`、`H2-05` `[P.9, P.12, P.17-18]` |
| **ADJ-10** | 車內（`car_seat != NONE`）可執行與禁用行動 | 車內**允許**：Search、Reorganize / Trade、Take Objective、Melee / Ranged Combat、Reload、Make Noise、Change Seats、Get Out、Drive（限 `DRIVER`）。車內**禁止**：`Move`（`H1-01`）及 `Open a Door / Lock it down`（`H1-03` / `H4-05`，須先落車）。 | `H1-01`–`H1-12`、`H4-05` `[P.11, P.18]` |
| **ADJ-11** | 友軍誤傷防傷機制與 Molotov 即死 | **(a)** 依 `[P.17 NOTE]`，2 Damage 武器誤傷友軍造成 **2 `Wound`**；Goalie Mask 與 `Is that all you've got?` 可抵銷友軍誤傷，但每次僅擋 1 `Wound`（面對 2 Damage 武器須擋 2 次先完全免疫）。**(b)** Molotov 屬**無條件即死**，不可用任何防傷裝備或技能抵銷。 | `H2-01`, `H2-03`, `H2-04`, `H2-05` `[P.16-17, P.19]` |
| **ADJ-12** | `Loud` 技能與視野優先序 | 喪屍索敵永遠**視野優先於噪音**；`Loud` 僅覆寫噪音最大值比較，不覆寫「追視野內倖存者」。 | `H3-02` `[P.12, P.19]` |
| **ADJ-13** | 視野內多區倖存者噪音比較基準 | 比較多個可見倖存者區域時，統一採用完整 **`Effective Noise`**（`zone_noise_tokens + zone_permanent_noise + 非靜音倖存者人數`，並計入 `Loud`），而非僅數人數。 | `H3-02` `[P.6, P.12, P.19, P.27]` |
| **ADJ-14** | 模型耗盡連鎖 Extra Activation | **允許連鎖觸發 Extra Activation，不人為截斷**（自然終止於無存活倖存者判敗或喪屍卡門停止分裂）。 | `H3-03`, `H3-05` `[P.12, P.14]` |
| **ADJ-15** | 手遊確定性系統排序（`SYSTEM_TIE_BREAKER`） | 統一由系統自動處理零彈窗：(1) 多區喪屍移動按 `zone_id` 升冪結算；(2) **Abomination 遇分叉路**按 `N → E → S → W`（同向 `target_zone_id` 升冪）選首個合法方向；(3) 分裂缺模型時放完剩餘模型後，按同方向序輪詢分配現有喪屍，再壓入 Extra Activation。 | `H3-03`, `H3-05` `[P.12, P.14]` |
| **ADJ-16** | 喪屍攻擊 vs 友軍誤傷之裝備棄置分離 | **喪屍攻擊 `Wound`（`H3-01`）**：強制棄置 1 張自選裝備（如有）換入 1 張 `Wounded Card` `[P.12]`。**友軍誤傷 `Wound`（`H2-03` / `H2-05`）**：直接加入 `Wounded Card` 不強制棄裝備，僅在超上限時須棄牌騰位 `[P.9, P.17]`。 | `H2-03`, `H2-05`, `H3-01` `[P.9, P.12, P.17]` |
| **ADJ-17** | 開局所在建築分區預設已揭示 | 凡開局時已包含 `Player starting area`（已有倖存者身處室內）之 `Building Compartment`（如 M00 Tile 1B），開局自動設 **`has_been_opened = true`**；由該分區內部開門行出街**不會**在屋內刷怪。 | `buildings.has_been_opened`、`H4-05`、`H8-01` `[P.10, P.20]` |
| **ADJ-18** | Mission 02「Y-Zone」勝利條件容許陣亡 | M02「all Survivors」解讀為**所有剩餘存活（`ALIVE`）倖存者**到達 Exit Zone 即勝（與 M04 / M06 一致，容許中途陣亡）。 | `H8-06` `[P.4, P.22]` |
| **ADJ-19** | Mission 01 / 09 接觸撤離區即 `0 AP` 自動撤離 | 只要滿足任務前置條件並接觸／到達撤離區（M01 Exit Zone / M09 Starting Zone），即 **`0 AP` 自動撤離置旁**（`EXITED_BOARD`），無須額外消耗 `AP` 或清怪。 | `H8-05` `[P.21, P.29]` |
| **ADJ-20** | Mission 07 逃逸喪屍置旁不歸還模型池 | 經 M07 Zombie Exit 離場之喪屍「place it aside」，**不歸還 `miniature_pool`**，直至累計 4 隻即判敗。 | `H8-04`、`miniature_pool` `[P.27]` |
| **ADJ-21** | Mission 09 新招募倖存者空手與順時針啟動 | **(a)** 新加入倖存者**完全空手**，不觸發 `Starts with a [Equipment]`（開局前時機已過 `[P.19, P.29]`）。**(b)** 玩家全滅後玩家身分仍存在（0 名倖存者），優先獲派新角色；依標準順時針 `Player Loop`（本回合尚未輪到或正值該玩家則當回合可啟動，已過其回合則下回合啟動）。 | `H8-02`、Node 1 `[P.4, P.19, P.29]` |
| **ADJ-22** | `Born leader` 費用、距離與多人疊加 | `0 AP` 免費發動且**無距離／視野限制**；多名持有 `Born leader` 之倖存者可於同一回合**疊加**給予同一名隊友多個額外免費行動（每次 `born_leader_pending_action += 1`），未於受贈者下個自身回合用完即歸零。 | `S08`、`born_leader_pending_action` `[P.19]` |
| **ADJ-23** | `Destiny` 取消 `Aaahh!` | 因 `Aaahh!` 歸類於裝備牌庫，翻開 `Aaahh!` 時**允許發動 `Destiny`** 棄掉該卡並重抽 1 張裝備卡，從而**取消**該次 Walker 生成。 | `S26`、`H1-02` `[P.10, P.19]` |
| **ADJ-24** | `Loud` 費用與發動者陣亡清除 | `0 AP` 免費發動；若發動者於其下一個自身回合開始前陣亡（`ELIMINATED`），`loud_override` **即時清除**（不再視為全圖最高噪音）。 | `S33`、`loud_override`、`H3-02` `[P.19]` |
| **ADJ-25** | `Matching Set!` 與雙持技能聯動 | `Ambidextrous` / `Gunslinger` / `Swordmaster` 條文為「treats ... as if they had the Dual symbol」，故**可與 `Matching Set!` 聯動**；抽中受上述技能視為 Dual 之對應類型武器時，同樣可檢索第 2 張同名卡並重洗牌庫。 | `S19`–`S21`、`S27` `[P.19]` |
| **ADJ-26** | `2 cocktails are better than 1` 供應上限 | 實體供應堆僅 2 張 Molotov，不無限複製；合成時取得 `min(2, molotov_supply 餘量)` 張。 | `S28`、`H2-04`、`molotov_supply` `[P.4, P.17, P.19]` |
| **ADJ-27** | `Fire Axe` 開門噪音與 `Molotov` 投擲噪音 | 經規則書 `[P.7]` 與實體卡圖核實：`fire_axe.open_door_noisy = true`（開門產 1 `Noise Token`，近戰攻擊靜音）；`molotov.noisy = true`（投擲時於投擲者所在區產 1 `Noise Token`，受 `Ninja` 靜音覆寫）。 | `H6-02`、`H4-05`、`H2-04` `[P.7, P.17]` |
| **ADJ-28** | `Plenty of Ammo` 適用範圍與重複持有疊加 | 經實體卡圖核實：`Plenty of Ammo` 僅適用 `pistol`、`evil_twins`、`rifle`、`sniper_rifle`（**不包括 `submachine_gun`**）；同時持有 `N` 張 `Plenty of Ammo` 或 `Plenty of Shells` 可於同一次遠程攻擊提供最多 `N` 次全骰重擲。 | `H6-03`、`H2-01` |
| **ADJ-29** | `Ma's Shotgun` 雙模式與 `Reload` 綁定 | `Ma's Shotgun` 之 `reload: true` **僅綁定 `ranged` profile**；開槍後未裝彈（`is_loaded == false`）仍可直接執行 `melee` 近戰攻擊。 | `H6-02`、`H1-12` `[P.17]` |
| **ADJ-30** | `Flashlight` 疊加抽卡與 `Aaahh!!` 中斷範圍 | 多支 `Flashlight` 疊加生效（每次一般建築 `Search` 抽 `1 + flashlight_count` 張，2 支即抽 3 張）；抽中 `Aaahh!!` 照常生成 Walker（除非 `Destiny` 取消，**ADJ-23**），但**不中斷一般建築搜索剩餘抽卡**（僅 Police Car 搜索遇 `Aaahh!!` 強制中斷 `[P.10]`）；非事件卡皆可保留至背包上限。 | `H6-03`、`H1-02` `[P.10]` |
| **ADJ-31** | 開局裝備分池數量與 `Sniper Rifle` 虛擬定義 | `crowbar`、`fire_axe`、`pistol` 開局各抽 `starting_pool_count = 1`（餘下 1 Crowbar、1 Fire Axe、2 Pistol 洗入 `equipment_deck`），`pan` 則為 `3`（全數置旁）；`sniper_rifle` 定義為合成虛擬裝備（`range 1-3, dice 1, accuracy 3, damage 1, noisy: true, free_target_selection: true`），拆解還原 `rifle + scope`。 | `H6-01`、`H6-04` `[P.4, P.17]` |
| **ADJ-32** | `Fatty` 護衛與雙重模型耗盡執行順序 | **(a)** 經 `Manhole` 卡（`#41` Orange / `#42` Red）生成之 Fatty 屬 Spawn（非 Split），每隻同樣附帶 **2 隻 `Walker` 護衛**。**(b)** 若同時觸發 Fatty 與 Walker 模型耗盡，放完兩者剩餘模型後，執行順序固定為 **先 Walker Extra Activation，再 Fatty Extra Activation**（LIFO `interrupt_stack` 先壓 Fatty、後壓 Walker）。 | `H7-02`、`H7-05`、`H3-05` `[P.13-14]` |
| **ADJ-33** | 場上已有 `Abomination` 時重複抽中 | 因 `miniature_pool[ABOMINATION]` 上限為 1、餘量為 0，再次抽中 `Abomination`（`#28 / #30 / #36`）時依 `[P.14]` 觸發 **`ABOMINATION` 全場即時 `Extra Activation`**（場上該隻 Abomination 立即額外執行 1 `Zombie Action`）。 | `H7-03`、`H3-05` `[P.9, P.14]` |
| **ADJ-34** | `Manhole` 雙下水道計數與缺模型排序 | 地圖 Zone 採 `manhole_count: int`（同區雙下水道觸發雙倍生成 `[P.14]`）；多下水道生成遇模型不足時，按 `SYSTEM_TIE_BREAKER`（`zone_id` 升冪逐個下水道放滿至耗盡）擺放剩餘模型，隨後觸發 `H3-05` `Extra Activation`。 | `H7-05`、`zones.manhole_count` `[P.14]` |

---

## 2. 主循環狀態機（Master State Loop）

```mermaid
flowchart TD
    S0["0. SETUP 開局設置 (P.4, P.20-30)"] -->|"Step 1-10 完成並指定 First Player"| P1["1. PLAYERS' PHASE 玩家階段 (P.4, P.10-11)"]

    P1 -->|"所有玩家完成全部 ALIVE 倖存者啟動"| Z1["2A. ZOMBIES' PHASE: Step 1 全員第1 Zombie Action (P.4, P.12-13)"]
    P1 -.->|"開門首次刷怪 / Aaahh! / 模型耗盡 (P.10, P.14)"| INT1["LIFO 中斷: 刷怪或 Extra Activation (不觸發 Tough)"]
    INT1 -.->|"彈出 interrupt_stack 返回原行動"| P1

    Z1 -->|"全員完成 Attack 或 Move (先全 Attack 後全 Move)"| Z2["2B. ZOMBIES' PHASE: Step 1 Runners 第2 Zombie Action (P.13, P.32)"]
    Z2 -->|"全部 Runners 完成第2行動 (含分裂/模型耗盡)"| Z3["2C. ZOMBIES' PHASE: Step 2 喪屍生成 Spawn (P.4, P.13-14)"]
    Z3 -.->|"抽中 Extra Activation / 模型耗盡"| INT2["LIFO 中斷: 指定類型喪屍額外啟動 (P.13-14)"]
    INT2 -.->|"彈出 interrupt_stack 繼續下一個 Spawn Zone"| Z3

    Z3 -->|"全部啟用中 Spawn Zones 順時針結算完畢"| E1["3. END PHASE 結束階段 (P.4, P.6, P.17, P.32)"]
    E1 -->|"清 Noise Token + 免費 Reload + 移交 First Player Token 予下位存活玩家"| P1

    P1 & Z1 & Z2 & Z3 & INT1 & INT2 -.->|"任一刻達成任務目標 或 全場0名ALIVE倖存者/任務敗北 (P.4, P.21-30)"| END["GAME OVER 即時勝利 / 失敗 (P.4)"]
```

### 全局即時中斷節點：勝負判定（Global Win / Loss Interrupt）
- **進入條件**：貫穿所有非 Setup 節點，任何狀態變更後即時評估（調用 `H8-06`）`[P.4 #4]`。
- **即時勝利（`VICTORY`）**：達成任務全部 Objectives 之一刻立即結束並全員獲勝，即使部分玩家名下倖存者已全滅 `[P.4 #4]`。
- **即時失敗（`DEFEAT`）**：全場已**無任何 `status == ALIVE` 倖存者**（且未達成 `VICTORY`）`[P.4 #4, P.12, P.17]`；或觸發任務專屬敗北（M07 累計 4 隻喪屍離場 `[P.27]`）。

### 節點 0：開局設置（`SETUP`）
- **進入條件**：開新局開始，尚未進入第 1 回合 `[P.4 #3]`。
- **執行節點與跨頁邏輯**：
  1. 選擇任務並載入任務特殊規則覆寫（`H8-01`）`[P.4 #3.1, P.20 #10]` → **`HOOK-08`**。
  2. 建立地圖板塊拓撲、擺放門、車輛、目標標記、Spawn Zones；凡包含 `Player starting area` 之 `Building Compartment` 設 `has_been_opened = true`（**ADJ-17**）`[P.4 #3.2-3, P.20]` → **`HOOK-04`**、**`HOOK-08`**。
  3. 分出置旁池（Pimpmobile 專屬卡、Molotov、Pan、`Wounded Card`；另留 Fire Axe、Crowbar、Pistol 各 1 張）`[P.4 #3.4]` → `[HOOK-06]`。
  4. 洗勻 `zombie_deck` 與 `equipment_deck` `[P.4 #3.5]` → `[HOOK-06]`、`[HOOK-07]`。
  5. 依人數分配倖存者（1人:4；2人:每人3；3人:每人2；4–6人:每人1；M09 覆寫為每人 1 名）並放置於起始區 `[P.4 #3.6-7, P.29]`。
  6. 初始化每位倖存者：`xp = 0`（Blue 第 1 格）、解鎖首個起始技能 `[P.4 #3.8, P.8]` → `[HOOK-05]`。
  7. 隨機派發起始裝備（M00 覆寫僅派 Pan）；若起始技能為 `Starts with a [Equipment]`，額外從裝備牌庫領取該武器 `[P.4 #3.9, P.19-20]` → `[HOOK-05]`、`[HOOK-06]`。
  8. 協商決定起始玩家並指定 `first_player_index` `[P.4 #3.10, P.32]`。
- **跳去下一階段觸發條件**：Step 1–8 全部初始化完成且 `first_player_index` 已設定 → **`PLAYERS_PHASE`** `[P.4 #3-4]`。

### 節點 1：玩家階段（`PLAYERS_PHASE`）
- **進入條件**：完成 `SETUP`（第 1 回合），或完成上一回合 `END_PHASE` `[P.4 #4, P.32]`。
- **節點內嵌套循環與跨頁邏輯**：
  - **外層（Player Loop）**：由 `first_player_index` 開始，順時針輪流至所有持有至少 1 名 `ALIVE` 倖存者的玩家 `[P.4 #4, P.10 #6, P.32]`。
  - **中層（Survivor Loop）**：自選順序逐一啟動名下 `status == ALIVE` 且 `activated_this_turn == false` 的倖存者；初始化 `ap_remaining`、免費行動、`born_leader_pending_action`、單回合旗標，並清除該倖存者上回合發動的 `loud_override` `[P.4, P.9-10, P.18-19]`。
  - **內層（Action Loop）**：執行行動與零行動操作 → **`HOOK-01`**、**`HOOK-02`**、**`HOOK-04`**、**`HOOK-08`**、`[HOOK-05]`、`[HOOK-06]`。
  - **跨頁即時升級**：`xp` 跨過 7 / 19 / 43 門檻時即時解鎖第 4 `AP` 或所選技能並可於當回合立即使用 `[P.8-9, P.18 #9]`。
  - **跨頁即時中斷（LIFO `interrupt_stack`）**：首次開門刷怪（`H4-05`）、警車 `Aaahh!` 中斷、模型耗盡額外啟動（**ADJ-02** 不觸發 `Tough`、**ADJ-04** 死亡即時重算危險等級並續抽該 `Building Compartment` 其餘房間）`[P.10, P.13-14, P.19]`。
- **跳去下一階段觸發條件**：全場 `ALIVE` 倖存者之 `activated_this_turn == true`（且未觸發 `GAME_OVER`）→ 重置所有倖存者 `tough_used_this_zombies_phase = false` → **`ZOMBIES_ACTIVATION_STEP1`** `[P.4, P.12, P.19, P.32]`。

### 節點 2A：喪屍階段 — Step 1 全員第 1 `Zombie Action`（`ZOMBIES_ACTIVATION_STEP1`）
- **進入條件**：`PLAYERS_PHASE` 結束（或由 `interrupt_stack` 調用單一喪屍類型啟動）`[P.4, P.12-14]`。
- **執行節點**：先結算全場 Attack（`H3-01`），再按 `SYSTEM_TIE_BREAKER`（**ADJ-15**）結算未攻擊喪屍之 Move 與分裂（`H3-02`, `H3-03`, `H3-05`）`[P.12, P.14]` → **`HOOK-03`**、**`HOOK-04`**。
- **跳去下一階段觸發條件**：全員第 1 `Zombie Action` 及衍生中斷結算完畢 → **`ZOMBIES_ACTIVATION_RUNNERS_STEP2`** `[P.13, P.32]`。

### 節點 2B：喪屍階段 — Step 1 Runners 第 2 `Zombie Action`（`ZOMBIES_ACTIVATION_RUNNERS_STEP2`）
- **進入條件**：`ZOMBIES_ACTIVATION_STEP1` 完成 `[P.13, P.32]`。
- **執行節點**：調用 `H3-04`，僅針對存活 `RUNNER` 重置 `has_attacked_this_step = false`，再走一次 Attack → Move（無 Runner 則跳過）`[P.13, P.32]`。
- **跳去下一階段觸發條件**：所有 `RUNNER` 完成第 2 `Zombie Action` → **`ZOMBIES_SPAWN`** `[P.4, P.13, P.32]`（中斷調用則彈出 `interrupt_stack` 返回原節點）。

### 節點 2C：喪屍階段 — Step 2 喪屍生成（`ZOMBIES_SPAWN`）
- **進入條件**：`ZOMBIES_ACTIVATION_RUNNERS_STEP2` 完成 `[P.4, P.13]`。
- **執行節點**：固定起點順時針遍歷所有 `is_active == true` 的 Spawn Zones，抽 `zombie_deck`（抽空重洗），依 `global_danger_level`（**ADJ-01**）結算刷怪、Fatty+2 Walkers、Abomination 唯一性、`Extra Activation`、`Manhole`（依 `zones.tile_ids`）、模型耗盡中斷（`H3-05`）`[P.9, P.13-14, P.32]` → **`HOOK-03`**、**`HOOK-08`**、`[HOOK-07]`。
- **跳去下一階段觸發條件**：所有啟用 Spawn Zones 及衍生中斷結算完畢 → **`END_PHASE`** `[P.4, P.13-14, P.32]`。

### 節點 3：結束階段（`END_PHASE`）
- **進入條件**：`ZOMBIES_SPAWN` 全部完成 `[P.4 #4, P.32]`。
- **執行節點**：
  1. 清空所有 `Noise Token`（`zone_noise_tokens` 歸 `0`；保留 `Permanent Noise`、`loud_override` 與模型噪音）`[P.4, P.6, P.19, P.27, P.32]`。
  2. 所有需 `Reload` 武器 `is_loaded` 免費重置為 `true` `[P.17 Reload!]`。
  3. 所有 `ALIVE` 倖存者 `activated_this_turn` 重置為 `false` `[P.4, P.10]`。
  4. `first_player_index` 順時針移交給下一位持有至少 1 名 `ALIVE` 倖存者的玩家（**ADJ-03**）`[P.4, P.32]`。
- **跳去下一階段觸發條件**：上述 4 項完成 → 跳回 **`PLAYERS_PHASE`**（`turn_number += 1`）`[P.4, P.32]`。

---

## 3. 核心狀態變數（Single Source of Truth）

### A. 回合與流程控制

| 變數名稱 | 型別／值域 | 初值／重置時機 | 出處 | 掛鉤 |
| :--- | :--- | :--- | :--- | :--- |
| `current_phase` | `Enum {SETUP, PLAYERS_PHASE, ZOMBIES_ACTIVATION_STEP1, ZOMBIES_ACTIVATION_RUNNERS_STEP2, ZOMBIES_SPAWN, END_PHASE, GAME_OVER}` | `SETUP`；依狀態機推進 | `[P.4, P.12-13, P.32]` | — |
| `turn_number` | `int (>= 1)` | 第 1 次 `PLAYERS_PHASE` 為 `1`，`END_PHASE` 完 +1 | `[P.4]` | — |
| `player_order` | `List<PlayerID>` | Setup 固定（順時針環狀；全滅玩家仍保留身分供 M09 派人） | `[P.4, P.29, P.32]` | — |
| `first_player_index` | `int` | Setup 協商決定；End Phase 順時針移交下位有 `ALIVE` 倖存者之玩家（**ADJ-03**） | `[P.4, P.32]` | — |
| `active_player_index` | `int` | `PLAYERS_PHASE` 開始時等於 `first_player_index` | `[P.4, P.10]` | — |
| `active_survivor_id` | `SurvivorID \| null` | 選擇啟動對象時寫入；結束後清空 | `[P.4, P.10]` | — |
| `interrupt_stack` | `Stack<InterruptEvent>`（嚴格 LIFO） | 空；由開門、`Extra Activation`、`Manhole`、模型耗盡壓入頂端即時結算（**ADJ-14** 允許連鎖） | `[P.10, P.12-14]` | `HOOK-03`, `HOOK-07` |
| `global_danger_level` | `Derived Enum {BLUE, YELLOW, ORANGE, RED}` | 即時取 `max(xp)`（對象：`status ∈ {ALIVE, EXITED_BOARD}`，**ADJ-01**, **ADJ-04**）：`0–6 / 7–18 / 19–42 / 43+` | `[P.8-9, P.13-14]` | `HOOK-07` |

### B. 倖存者狀態（Per-Survivor State，1–6 名）

| 變數名稱 | 型別／值域 | 初值／重置時機 | 出處 | 掛鉤 |
| :--- | :--- | :--- | :--- | :--- |
| `owner_player_id` | `PlayerID` | Setup 分配（或 Mission 09 動態加入，**ADJ-21**） | `[P.4, P.29]` | `HOOK-08` |
| `status` | `Enum {ALIVE, ELIMINATED, EXITED_BOARD}` | `ALIVE`；2 `Wound` 變 `ELIMINATED`；任務撤離變 `EXITED_BOARD` | `[P.4, P.12, P.21, P.26, P.29]` | `HOOK-08` |
| `zone_id` | `ZoneID \| null` | Setup 起始區；`ELIMINATED` / `EXITED_BOARD` 時為 `null` | `[P.4-5]` | `HOOK-04` |
| `car_seat` | `{car_id, seat: NONE \| DRIVER \| PASSENGER_1..3}` | `NONE`（車內僅禁 `Move` 與 `Open Door / Lock it down`，**ADJ-10**） | `[P.11, P.18]` | `HOOK-01` |
| `xp` | `int (>= 0)` | `0`；擊殺喪屍（1 / Abomination 5）或拾取目標增加 | `[P.4, P.8-9, P.21-30]` | `HOOK-02`, `HOOK-08` |
| `unlocked_skills` | `List<SkillID>` | Setup 載入 Blue 技能；達 7/19/43 XP 即時新增 | `[P.4, P.8-9, P.18-19]` | `HOOK-05` |
| `wounds` | `int (0..2)` | `0`；每 1 `Wound` 佔 1 裝備格；達 `2` 即淘汰並棄全裝備 | `[P.12, P.16]` | `HOOK-02`, `HOOK-05` |
| `hand_slots` | `Array[2]<CardInstance \| null>` | Setup 派發起始裝備（武器須在手槽方可使用） | `[P.4, P.8-9]` | `HOOK-01`, `HOOK-06` |
| `reserve_slots` | `Array[3 + hoard_bonus]<CardInstance \| null>` | 預設 3 格（`Hoard` +1）；被動裝備在後備槽仍生效 | `[P.8-9, P.19]` | `HOOK-05`, `HOOK-06` |
| `activated_this_turn` | `bool` | `false`；單人啟動結束設 `true`；End Phase 重置 `false` | `[P.4, P.10]` | — |
| `ap_remaining` | `int` | 啟動時重置為 `3`（Blue）或 `4`（Yellow+）+ `+1 Action` 技能 | `[P.4, P.9-10, P.18]` | `HOOK-01`, `HOOK-05` |
| `free_actions_remaining` | `Map<ActionType, int>` | 啟動時依技能重置（free Move / Combat / Search） | `[P.10, P.18-19]` | `HOOK-01`, `HOOK-05` |
| `born_leader_pending_action` | `int (>= 0)` | 受贈時增加；於受贈者下一次啟動結束未用即歸 `0` | `[P.19]` | `HOOK-05` |
| `has_searched_this_turn` | `bool` | 啟動時重置 `false`；任何 Search 後設 `true`（每回合硬上限 1） | `[P.10, P.19]` | `HOOK-01`, `HOOK-05` |
| `killed_zombie_this_turn` | `bool` | 啟動時重置 `false`；由任何途徑擊殺喪屍設 `true`（`on_zombie_killed`） | `[P.19]` | `HOOK-02`, `HOOK-05` |
| `once_per_turn_skills_used` | `Set<SkillID>` | 啟動時清空 | `[P.19]` | `HOOK-05` |
| `tough_used_this_zombies_phase` | `bool` | 進正式 `ZOMBIES_ACTIVATION_STEP1` 前重置 `false`（**ADJ-02**） | `[P.19]` | `HOOK-05` |
| `ninja_silent_active` | `bool` | 持有 `Ninja` 時預設 `true`，可隨時切換 | `[P.19]` | `HOOK-03`, `HOOK-05` |

### C. 裝備實例狀態

| 變數名稱 | 型別／值域 | 初值／重置時機 | 出處 | 掛鉤 |
| :--- | :--- | :--- | :--- | :--- |
| `is_loaded` | `bool` | `true`；需 `Reload` 武器開火變 `false`（交易保留）；花 `1 AP` 或於 **End Phase** 重置為 `true` | `[P.17 Reload!]` | `HOOK-02`, `HOOK-06` |
| `is_combined_sniper` | `bool` | `Rifle + Scope` 合成時為 `true`，合佔單格 | `[P.17]` | `HOOK-02`, `HOOK-06` |

### D. 喪屍實例與模型池

| 變數名稱 | 型別／值域 | 初值／重置時機 | 出處 | 掛鉤 |
| :--- | :--- | :--- | :--- | :--- |
| `active_zombies` | `List<{id, type, zone_id, has_attacked_this_step}>` | 依任務開局；每次 Activation Step 重置 `has_attacked_this_step = false` | `[P.9, P.12-13, P.27]` | `HOOK-03` |
| `miniature_pool` | `{WALKER: 40, RUNNER: 16, FATTY: 8, ABOMINATION: 1}` | 放置扣減、被殺歸還（M07 逃逸置旁不歸還，**ADJ-20**）；不足觸發該類全員 Extra Activation；場上同時限 1 隻 Abomination | `[P.2, P.9, P.14, P.27]` | `HOOK-03`, `HOOK-07`, `HOOK-08` |

### E. 地圖、門、噪音、生成點與車輛

| 變數名稱 | 型別／值域 | 初值／重置時機 | 出處 | 掛鉤 |
| :--- | :--- | :--- | :--- | :--- |
| `zones` | `Map<ZoneID, {tile_ids: List<TileID>, zone_type, building_id, edges[], manhole_count: int, is_searchable, tags[]}>` | Setup 依任務地圖載入；`tile_ids` 長度 1/2/4；`edges` 含 `N/S/E/W` 及 `link_type`（禁斜角） | `[P.5-6, P.10, P.14, P.20-30]` | `HOOK-04`, `HOOK-08` |
| `buildings` | `Map<BuildingID, {zone_ids: List<ZoneID>, has_been_opened: bool}>` | 對應 `Building Compartment`；含 `Player starting area` 者開局設 `true`（**ADJ-17**），其餘開局 `false`（含 M06 Smashed door，**ADJ-05**）；`zone_ids` 僅連通 `INTERIOR_OPENING` 不穿透 `DOOR`（**ADJ-07**） | `[P.10-11, P.19-20, P.26, P.28]` | `HOOK-04`, `HOOK-08` |
| `doors` | `Map<DoorID, {state: LOCKED \| OPEN, unlock_condition, linked_door_id}>` | 依任務配置（Mission 07 雙門聯動、Mission 08 藍／綠鎖門） | `[P.10-11, P.19, P.27-28]` | `HOOK-04`, `HOOK-08` |
| `zone_noise_tokens` | `Map<ZoneID, int>` | `Noise Token` 數（配件池 18 個）；**End Phase 歸 `0`** | `[P.3-4, P.6-7, P.32]` | `HOOK-03` |
| `zone_permanent_noise` | `Map<ZoneID, int>` | `Permanent Noise` 數（Mission 07 各 7）；**End Phase 不清** | `[P.27]` | `HOOK-03`, `HOOK-08` |
| `loud_override` | `{zone_id, caster_survivor_id} \| null` | 發動 `Loud` 寫入（後發動者覆寫）；於發動者下一回合開始清除 | `[P.19]` | `HOOK-03`, `HOOK-05` |
| `spawn_zones` | `OrderedList<{zone_id, is_active: bool}>` | Setup 依順時針固定順序；任務可動態開閉 | `[P.13, P.27-28, P.32]` | `HOOK-07`, `HOOK-08` |
| `cars` | `List<{id, type, zone_id, is_drivable, seats[4], pimpmobile_searched, stored_supplies[], exited_board}>` | 依任務配置；Pimpmobile 每局限搜 1 次 | `[P.10-11, P.17-18, P.23-29]` | `HOOK-01`, `HOOK-02`, `HOOK-08` |

### F. 牌庫與置旁池

| 變數名稱 | 型別／值域 | 初值／重置時機 | 出處 | 掛鉤 |
| :--- | :--- | :--- | :--- | :--- |
| `zombie_deck` / `zombie_discard` | `Stack<ZombieCard>` | 初始 42 張（Mission 00 為 5 張）；抽空全數重洗 | `[P.3-4, P.13, P.20]` | `HOOK-07` |
| `equipment_deck` / `equipment_discard` | `Stack<EquipmentCard>` | 初始 62 張扣置旁與起始裝備；抽空重洗**排除** `Wounded Card`、Pan、Molotov、Pimpmobile 專屬卡 | `[P.3-4, P.10]` | `HOOK-06` |
| `pimpmobile_pool` | `List<Card>` | `{Ma's Shotgun, Evil Twins}`；抽完即止 | `[P.4, P.10]` | `HOOK-06` |
| `molotov_supply` / `wounded_supply` | `Pool<Card>` | Setup 置旁（`Wounded Card` 6 張）；Molotov 用後棄置不洗回 | `[P.3-4, P.10, P.17]` | `HOOK-06` |

### G. 任務與勝負狀態

| 變數名稱 | 型別／值域 | 初值／重置時機 | 出處 | 掛鉤 |
| :--- | :--- | :--- | :--- | :--- |
| `mission_id` / `mission_special_rules` | `MissionConfig` | Setup 載入，最高優先權 | `[P.4, P.20-30]` | `HOOK-08` |
| `objective_tokens` | `List<{id, zone_id, taken, color_or_role, xp_reward}>` | Setup 依任務配置 | `[P.4, P.20-30]` | `HOOK-01`, `HOOK-08` |
| `mission_counters` | `Map<String, int \| List>` | 依任務追蹤撤離數、物資、逃逸喪屍等 | `[P.21, P.26-29]` | `HOOK-08` |
| `game_result` | `Enum {IN_PROGRESS, VICTORY, DEFEAT}` | `IN_PROGRESS`；由全局勝負監聽寫入 | `[P.4]` | `HOOK-08` |

---

## 4. 細項子系統掛鉤索引（Subsystem Hook Registry）

| Hook ID | 子系統模組名稱 | 涵蓋規則與出處 | 狀態機掛接點 | 狀態 |
| :--- | :--- | :--- | :--- | :--- |
| **`HOOK-01`** | **玩家行動合約（Players' Actions）** | Move、Search、Open Door、Reorganize/Trade、Combat、Car Actions、Objective、Make Noise、Reload、Do Nothing、Free Ops `[P.10-11, P.17, P.32]` | Node 1 | **`LOCKED`** |
| **`HOOK-02`** | **戰鬥、目標優先序、車輛輾壓與武器合成** | 擲骰與傷害門檻、共用擊殺副程式、Dual、Melee vs Ranged 優先序、Car Attack、Sniper/Molotov、Reload `[P.15-18, P.32]` | Node 1、Node 3 | **`LOCKED`** |
| **`HOOK-03`** | **喪屍 AI 尋路、噪音吸引、分裂與模型耗盡** | 攻擊與過量攻擊、視野/噪音優先序、最短路、分裂補怪、模型耗盡連鎖額外啟動 `[P.6-7, P.12-14, P.27]` | Node 2A、2B、中斷 | **`LOCKED`** |
| **`HOOK-04`** | **地圖拓撲、視野（LOS）、移動邊界與開門判定** | 街道/室內/跨界 LOS、非斜角移動、車輛道路拓撲、開門首次揭示、喪屍尋路雙層圖 `[P.5-6, P.10-14, P.26-28]` | Node 0、1、2A/2B | **`LOCKED`** |
| **`HOOK-05`** | **角色技能表與覆寫優先權（Skills Registry）** | 全部 **35 項技能**之觸發時機、修正與覆寫 `[P.8-9, P.18-19]` | Node 0、1、2A/2B | **`LOCKED`** |
| **`HOOK-06`** | **裝備牌庫、武器屬性、被動效果與重洗排除** | 武器面板、被動裝備、`Aaahh!`、重洗排除清單 `[P.4, P.7, P.9-10, P.15-17]` | Node 0、1、2A、3 | **`LOCKED`** |
| **`HOOK-07`** | **喪屍牌庫與特殊事件卡（Zombie Deck）** | 四色刷怪表、Fatty 護衛、Abomination 唯一性、`Extra Activation`、`Manhole` `[P.9, P.13-14]` | Node 0、1、2C | **`LOCKED`** |
| **`HOOK-08`** | **任務定義與特規覆寫表（Missions 00–10）** | Tutorial 與 Mission 01–10 配置、目標、特殊規則與專屬勝負 `[P.20-30]` | Node 0、全局勝負、Node 1–3 | **`LOCKED`** |

---

## 5. 已鎖定子系統：`HOOK-04`（地圖拓撲、視野 LOS、移動邊界與開門揭示）

### `H4-01`：步行移動拓撲合法性 `[P.5-6, P.10]`
- **Pre-condition**：目標 `B` 與起點 `A` 共享正交邊（`N/S/E/W`，禁斜角）；邊界為 `STREET_CROSSING`、`INTERIOR_OPENING` 或 `door.state == OPEN` 之 `DOOR`。
- **Cost**：`0 AP`（空間查詢）。
- **Effect**：回傳 `can_move: bool`。
- **Mandatory Exit**：交返 `HOOK-01`（Move）或 `HOOK-03`（喪屍尋路）。

### `H4-02`：車輛行駛拓撲合法性 `[P.11]`
- **Pre-condition**：`car.is_drivable == true`；`A`、`B` 均為 `STREET` 且由 `STREET_CROSSING` 正交相鄰（不可入建築）。
- **Cost**：`0 AP`（空間查詢）。
- **Effect**：回傳該段街道通行合法性 `bool`。
- **Mandatory Exit**：交返 `HOOK-01`（Drive a Car）。

### `H4-03`：視野判定（LOS）`[P.5, P.17, ADJ-06]`
- **Pre-condition**：查詢起點 `A` 至目標 `B` 之視野（嚴禁斜角）。
- **Cost**：`0 AP`（空間查詢）。
- **Effect**：
  1. `A == B`：`visible = true, distance = 0`。
  2. `A == STREET`：沿 `N/S/E/W` 直線貫穿任意 `STREET` Zone，遇外牆、`LOCKED` 門或版圖邊緣終止；正交穿過 `OPEN` 門可入 1 格 `BUILDING` Zone 即止。
  3. `A == BUILDING`：室內可見所有共享 `INTERIOR_OPENING`（或已開啟之門）之相鄰室內 Zone（硬上限距離 1）；若有多扇 `OPEN` 門連通街道，視野**同時沿各開門的正交直線貫穿對應街道**（**ADJ-06**）。
- **Mandatory Exit**：回傳 `{visible: bool, zone_distance: int}` 予 `HOOK-02` 或 `HOOK-03`。

### `H4-04`：遠程射擊中間區域穿透 `[P.17]`
- **Pre-condition**：`H4-03` 回傳 `visible == true` 且符合武器射程。
- **Cost**：`0 AP`。
- **Effect**：完全忽略起點與目標之間所有中間區域內的 Actor（不阻擋 LOS、不受誤傷）。
- **Mandatory Exit**：僅將目標區域 `B` 內 Actor 集合送入 `HOOK-02`。

### `H4-05`：開門與 `Building Compartment` 首次揭示刷怪 `[P.7, P.10-11, P.13-14, P.19-20, P.26-28, ADJ-04, ADJ-05, ADJ-07, ADJ-10, ADJ-17]`
- **Pre-condition**：倖存者 `car_seat == NONE`（**ADJ-10**）、相鄰於 `LOCKED` 門、滿足任務解鎖條件（如 Mission 08 藍／綠目標）、手槽裝備帶「Open a door」圖示近戰武器（或對應技能）。
- **Cost**：`1 AP`；若武器為 Noisy Open Door（且非 `Ninja` 靜音），`zone_noise_tokens += 1`。
- **Effect**：
  1. `door.state = OPEN`（若存在 `linked_door_id` 如 Mission 07 同步開啟）。
  2. 檢查目標 `Building Compartment`（**ADJ-07** 不穿透室內門；**ADJ-17** 含開局玩家區者已為 `true`；**ADJ-05** Mission 06 Smashed door 開局仍為 `false`）：若 `has_been_opened == true` 不刷怪；若 `false` 則設為 `true`，玩家自選順序逐區抽 `zombie_deck`（抽空重洗）並依即時 `global_danger_level` 放怪。
  3. 抽中 `Extra Activation` / `Manhole` 或模型耗盡時即時壓入 `interrupt_stack`（LIFO）結算（**ADJ-02** 不觸發 `Tough`；**ADJ-04** 中途死亡即時重算 `global_danger_level` 並續抽該分區其餘房間）。
- **Mandatory Exit**：所有房間與中斷結算完畢且未觸發 `GAME_OVER` → 返回 Node 1 Action Loop。

### `H4-06`：喪屍尋路雙層圖拓撲 `[P.12]`
- **Pre-condition**：喪屍執行 Move 計算最短路徑。
- **Cost**：`0 AP`。
- **Effect**：主圖僅含開放邊；若喪屍見不到倖存者且主圖無開放路徑，回退為「假設全門開啟」計算前往最高 `Effective Noise` 區之最短路徑，但實際移動仍受 `LOCKED` 門阻擋而停於門前。
- **Mandatory Exit**：回傳合法下一步區域集合予 `HOOK-03`。

---

## 6. 已鎖定子系統：`HOOK-01`（玩家行動合約）

### `H1-01`：移動（Move）`[P.6, P.10, P.19, ADJ-08, ADJ-10]`
- **Pre-condition**：`status == ALIVE`、`car_seat == NONE`（**ADJ-10**）、目標區通過 `H4-01`，且有足夠 `AP` 支付基礎與額外拖延費用。
- **Cost**：`1 AP`（或 `1 free Move Action`）+ 起點區域每隻喪屍額外 `+1 AP`（`Slippery` 免除此額外費用）。
- **Effect**：更新 `survivor.zone_id`；持有多格移動技能時可連行多格，但**進入任何含喪屍區域立即強制終止該次 Move**（即使持有 `Slippery` 亦同，**ADJ-08**）。
- **Mandatory Exit**：觸發全局勝負檢查（含 `H8-05` `0 AP` 自動撤離）→ 返回 Action Loop。

### `H1-02`：搜索（Search）`[P.9-10, P.19, P.26, ADJ-10]`
- **Pre-condition**：`has_searched_this_turn == false`（每回合硬上限 1 次，含免費 Search）；所在區 `zombies_in_zone == 0` 且 `zone.is_searchable == true`；目標為室內建築區（或 `Hold your nose` 擊殺後任何區）、未搜過之 Pimpmobile、或 Police Car（車內允許，**ADJ-10**）。
- **Cost**：`1 AP`（或免費 Search 行動）；設 `has_searched_this_turn = true`。
- **Effect**：
  - 一般區域：抽 1 張 `equipment_deck`（抽空重洗棄牌並**排除** `Wounded Card`、Pan、Molotov、Pimpmobile 專屬卡）；抽中 `Aaahh!` 立即放 1 隻 Walker。
  - Pimpmobile：設 `pimpmobile_searched = true`，從 `pimpmobile_pool` 隨機抽 1 張（池空則無）。
  - Police Car：連抽至武器卡為止（棄非武器）；中途抽中 `Aaahh!` 立即放 1 隻 Walker 並**中斷搜索**。
  - 完結後免費重整自己背包（不交易），超上限（5 / `Hoard` 6）須免費棄至上限。
- **Mandatory Exit**：若 `Aaahh!` 觸發模型耗盡先結算 `interrupt_stack` → 返回 Action Loop。

### `H1-03`：開門／關門（Open a Door / Lock it down）`[P.7, P.10-11, P.19, P.27-28, ADJ-10]`
- **Pre-condition / Cost / Effect / Mandatory Exit**：兩者均須 `car_seat == NONE`（**ADJ-10**）；開門調用 **`H4-05`**；`Lock it down` 花 `1 AP` 關閉相鄰 `OPEN` 門，日後再開不重刷 → 返回 Action Loop。

### `H1-04`：重整裝備與交易（Reorganize Inventory & Trade）`[P.9, P.11-12, P.17, P.19, ADJ-10]`
- **Pre-condition**：`status == ALIVE`（車內允許，**ADJ-10**）；交易對象限同區最多 1 名其他 `ALIVE` 倖存者。
- **Cost**：`1 AP`。
- **Effect**：主動方自由重整（含 `Wounded Card`），可與該隊友交換任意數量非 `Wounded Card` 裝備（`is_loaded = false` 狀態跟隨武器保留）；對方獲得免費重整；雙方超上限均須棄至上限。
- **Mandatory Exit**：返回 Action Loop。

### `H1-05` & `H1-06`：近戰與遠程戰鬥（Melee / Ranged Combat）`[P.11, P.15-17]`
- **Pre-condition / Cost / Effect / Mandatory Exit**：委派予 **`HOOK-02`**（`H2-01` 至 `H2-04`）。

### `H1-07`：上車／落車（Get In or Out of a Car）`[P.11, P.18]`
- **Pre-condition**：上車須同區有車、`zombies_in_zone == 0` 且有空位；落車無限制（同區有怪亦可）。
- **Cost**：`1 AP`。
- **Effect**：更新 `survivor.car_seat` 與 `car.seats[]`（車內不提供任何防護）。
- **Mandatory Exit**：返回 Action Loop。

### `H1-08`：車內換位（Change Seats in a Car）`[P.11]`
- **Pre-condition**：身處車內且同車有至少 1 空位。
- **Cost**：`1 AP`。
- **Effect**：移動至選定空位。
- **Mandatory Exit**：返回 Action Loop。

### `H1-09`：駕駛車輛（Drive a Car）`[P.11, P.17-18, P.26]`
- **Pre-condition**：`car.is_drivable == true`、坐於 `DRIVER` 座、1–2 格街道路徑通過 `H4-02`。
- **Cost**：`1 AP`（非 Move Action，不受 Move 修正且離開怪區無額外 `AP`）。
- **Effect**：車輛連乘客移動 1–2 格街道，並對起點、途經、終點逐區觸發 **`H2-05`（Car Attack）**。
- **Mandatory Exit**：結算所有 Car Attack、XP 升級與全局勝負檢查（含 `H8-03` M06 離場）→ 返回 Action Loop。

### `H1-10`：拾取或啟動目標（Take or Activate an Objective）`[P.11, P.20-30, ADJ-10]`
- **Pre-condition**：同區有目標標記或任務物件並符合任務條件（車內允許，**ADJ-10**）。
- **Cost**：`1 AP`。
- **Effect**：調用 `H8-02` / `H8-03` / `H8-04` 執行任務對應效果。
- **Mandatory Exit**：檢查即時升級與全局勝負 → 返回 Action Loop。

### `H1-11`：製造噪音（Make Some Noise!）`[P.6, P.11, ADJ-10]`
- **Pre-condition**：`status == ALIVE`（車內允許，**ADJ-10**）。
- **Cost**：`1 AP`。
- **Effect**：所在區 `zone_noise_tokens += 1`。
- **Mandatory Exit**：返回 Action Loop。

### `H1-12`：裝彈（Reload）`[P.17, ADJ-10]`
- **Pre-condition**：手槽持有 1 把（或 2 把相同 Dual）需 `Reload` 武器且 `is_loaded == false`（車內允許，**ADJ-10**）。
- **Cost**：`1 AP`（雙持相同款 `1 AP` 同時 `Reload` 兩把）。
- **Effect**：設對應武器 `is_loaded = true`。
- **Mandatory Exit**：返回 Action Loop。

### `H1-13`：什麼也不做（Do Nothing）`[P.11]`
- **Pre-condition**：`status == ALIVE`。
- **Cost**：放棄全部剩餘 `ap_remaining` 與未用免費行動。
- **Effect**：設 `activated_this_turn = true`。
- **Mandatory Exit**：退出 Action Loop → 下一倖存者／下一玩家。

### `H1-14`：零行動免費操作（Zero-AP Free Operations）`[P.9-10, P.12, P.17, P.19]`
- **Pre-condition**：隨時可棄非 `Wounded Card` 裝備；合成時兩張材料卡須已在背包內；免費技能限自己回合。
- **Cost**：`0 AP`。
- **Effect**：棄牌、合成並免費即時裝備 Sniper Rifle 或 Molotov、發動免費每回合一次技能。
- **Mandatory Exit**：維持於 Action Loop。

---

## 7. 已鎖定子系統：`HOOK-02`（戰鬥、目標優先序、車輛輾壓與武器合成）

### 共用副程式：`on_zombie_killed(killer, zombie)` `[P.9, P.18-19]`
所有擊殺途徑（`H2-02`、`H2-03`、`H2-04`、`H2-05`）於每隻喪屍被消滅時統一調用：
1. 從 `active_zombies` 移除該喪屍並歸還 `miniature_pool[zombie.type] += 1`。
2. `killer.xp += (5 if ABOMINATION else 1)`；設 `killer.killed_zombie_this_turn = true`。
3. 檢查 `killer` 即時升級（7 / 19 / 43 XP）與 `global_danger_level` 更新。

### `H2-01`：戰鬥擲骰、雙持與傷害門檻 `[P.6-7, P.9, P.15, P.17-19, P.32, ADJ-11]`
- **Pre-condition**：武器位於 `hand_slots`；需 `Reload` 武器須 `is_loaded == true`。
- **Cost**：`1 AP`（或 `1 free Combat Action`）；雙持 2 把相同 Dual 武器合併 `1 AP`（同目標區，除非有 `Trick shot`）；Noisy 武器且非 `Ninja` 靜音則 `zone_noise_tokens += 1`（雙持僅產 1 `Noise Token`）；需 `Reload` 武器開火後設 `is_loaded = false`。
- **Effect**：
  - 擲骰數 = `weapon.dice + die_skill_bonus`（雙持每把各計）；骰面加值上限 `6`；可套用可疊加重擲效果；`>= weapon.accuracy` 計 1 Hit。
  - 單發命中傷害 = `weapon.damage + damage_skill_bonus`（對單一目標，溢出作廢）：Walker/Runner 需 `>= 1`、Fatty 需 `>= 2`（1 傷無效）、Abomination 需 `>= 3`（<3 傷無效）；友軍倖存者受 **1 傷／2 傷對應等量 `Wound`**（2 Damage 武器造成 **2 `Wound`**，防傷每次僅擋 1 `Wound`，須擋 2 次先完全免疫，**ADJ-11**）。
- **Mandatory Exit**：將逐發命中序列傳入 `H2-02` 或 `H2-03`。

### `H2-02`：近戰分傷（Melee Combat）`[P.15-16]`
- **Pre-condition**：Melee 武器（`max_range == 0`），目標為同區喪屍。
- **Cost**：由 `H2-01` 結算。
- **Effect**：玩家自由分配 Hits 予同區喪屍（絕不誤傷友軍）；每隻擊殺調用 `on_zombie_killed`。
- **Mandatory Exit**：全局勝負檢查 → 返回 Action Loop。

### `H2-03`：遠程目標優先序與擋槍規則（Ranged Combat）`[P.16-17, P.19, P.32, ADJ-09, ADJ-11, ADJ-16]`
- **Pre-condition**：Ranged 武器（`max_range >= 1`），目標區通過 `H4-03` 與 `H4-04`，且在射程內。
- **Cost**：由 `H2-01` 結算。
- **Effect**：
  - Sniper Rifle 或 `Sniper` 技能可自由選擇目標；否則逐發命中強制按 **Tier 1 其他倖存者 → Tier 2 Walkers → Tier 3 Fatties / Abomination → Tier 4 Runners** 順序分配（同層多目標由玩家自由選擇，**ADJ-09**）。
  - 必須清零當前層先會溢出下一層；若傷害不足以擊殺 Tier 3 之 Fatty / Abomination，該目標吸收所有剩餘 Hits 並保護 Tier 4 Runners。
  - 友軍誤傷依 **ADJ-11** 與 **ADJ-16** 結算（直接加入 `Wounded Card`，不強制棄裝備；超上限才棄牌；達 2 `Wound` 淘汰）；每隻喪屍擊殺調用 `on_zombie_killed`。
- **Mandatory Exit**：全局勝負檢查 → 返回 Action Loop。

### `H2-04`：進階武器合成與燃燒彈（Sniper Rifle & Molotov）`[P.10, P.17, P.19, ADJ-11]`
- **Pre-condition**：合成須兩張材料已在背包；投擲 Molotov 須在手槽並符合射程與 `H4-03` 視野。
- **Cost**：合成 `0 AP`（`Glass Bottle + Gasoline` 換取 1 張 Molotov，`2 cocktails are better than 1` 取 2 張）；投擲消耗 `1 AP` 並棄置 Molotov（永不重洗回 `equipment_deck`）。
- **Effect**：投擲 Molotov 免擲骰，**無條件即死殲滅目標區全部喪屍（含 Abomination）及全部倖存者（不可用 Goalie Mask / `Is that all you've got?` 抵銷，ADJ-11）**；全部喪屍擊殺調用 `on_zombie_killed`。
- **Mandatory Exit**：全局勝負檢查 → 返回 Action Loop。

### `H2-05`：車輛輾壓攻擊（Car Attack）`[P.11, P.17-18, ADJ-09, ADJ-11, ADJ-16]`
- **Pre-condition**：由 `H1-09` 觸發，對離開、途經、到達之每區依序結算。
- **Cost**：包含於 Drive Action（`0` 額外 `AP`）。
- **Effect**：該區每隻模型（排除車內乘客）擲 1 骰，**`4+` 為 1 Hit（固定 1 Damage，殺不到 Fatty / Abomination）**；按 Ranged 優先序逐發分配（同層自由分配，**ADJ-09**；友軍誤傷依 **ADJ-11**、**ADJ-16** 結算不強制棄裝備）；每隻喪屍擊殺調用 `on_zombie_killed(driver, zombie)`。
- **Mandatory Exit**：全局勝負檢查 → 繼續行駛下一區或返回 `H1-09`。

---

## 8. 已鎖定子系統：`HOOK-03`（喪屍 AI 尋路、噪音吸引、分裂與模型耗盡）

### `H3-01`：喪屍攻擊結算與過量攻擊（Zombie Attack & Feeding Frenzy）`[P.12, P.16, P.19, ADJ-02, ADJ-16]`
- **Pre-condition**：於 `ZOMBIES_ACTIVATION_STEP1`、`ZOMBIES_ACTIVATION_RUNNERS_STEP2` 或中斷觸發之 `Extra Activation`；喪屍所在區存在至少 1 名 `ALIVE` 倖存者（不論車內外）。
- **Cost**：消耗該喪屍本輪 `1 Zombie Action`（設 `has_attacked_this_step = true`）。
- **Effect**：
  1. 嚴格先於全場 Move 結算；同區所有啟動喪屍全數參與攻擊（Feeding Frenzy 過量攻擊亦消耗 `Zombie Action` 不移動）。
  2. 必中免擲骰，每隻造成 `1 Wound`，由玩家自由分配予同區倖存者。
  3. 防傷檢查：`Tough`（僅限正式 Zombies' Phase 首下單隻喪屍攻擊，**ADJ-02**）、`Goalie Mask`、`Is that all you've got?`。
  4. **喪屍攻擊未抵銷 `Wound` 結算（ADJ-16）**：令倖存者強制棄置 1 張自選裝備（如有）並獲得 1 張 `Wounded Card`；`wounds >= 2` 立即變為 `ELIMINATED` 並棄全部裝備（即時重算 `global_danger_level`）。
- **Mandatory Exit**：全場 Attack 結算並檢查全局勝負 → 進入子步 2（Move）。

### `H3-02`：有效噪音計算與索敵優先序 `[P.6-7, P.12, P.19, P.27, ADJ-12, ADJ-13]`
- **Pre-condition**：喪屍本輪 `has_attacked_this_step == false`。
- **Cost**：`0` 額外 `Zombie Action`（AI 評估）。
- **Effect**：
  1. `effective_noise(Z) = zone_noise_tokens[Z] + zone_permanent_noise[Z] + count(Z 內 ALIVE 且非 ninja_silent_active 之倖存者)`；若 `loud_override != null`，`loud_override.zone_id` 視為全圖最高 `Effective Noise`。
  2. **第一優先（視野，永優先於 `Loud`，ADJ-12）**：依 `H4-03` 找出所有可見之含 `ALIVE` 倖存者區域，取 `Effective Noise` 最高者（無視距離；多區同分保留為多目標，**ADJ-13**）。
  3. **第二優先（噪音）**：無可見倖存者時，取全圖 `Effective Noise` 最高區域（多區同分保留為多目標）。
  4. 將目標集合交予 `H4-06` 計算最短路徑下一步方向集合（共 `k` 條分支）。
- **Mandatory Exit**：回傳合法分支集合予 `H3-03`。

### `H3-03`：喪屍移動與平分分裂 `[P.9, P.12-14, P.27, ADJ-14, ADJ-15]`
- **Pre-condition**：由系統按 `SYSTEM_TIE_BREAKER`（`zone_id` 升冪，**ADJ-15**）逐區結算未攻擊喪屍群組之移動。
- **Cost**：消耗該組喪屍本輪 `1 Zombie Action`。
- **Effect**：
  - `k == 0`（遇鎖門或無路徑）：停於原地。
  - `k == 1`：整組移入該相鄰區。
  - `k >= 2`（分裂）：
    - `ABOMINATION` 永不分裂：**完全由系統按 `SYSTEM_TIE_BREAKER`（`N → E → S → W`，同向 `target_zone_id` 升冪）自動選取首個合法分支移動**（**ADJ-15**）。
    - 其他類型：`per_branch = ceil(N / k)`，需補放 `added = k * per_branch - N`（Fatty 分裂**不帶 2 Walkers 護衛**）。
    - 若 `miniature_pool[type] < added`：放完剩餘模型後，將現有喪屍按 `SYSTEM_TIE_BREAKER` 方向序輪詢分配至各分支（**ADJ-15**），並觸發 **`H3-05`**。
  - 若進入 Mission 07「Zombie Exit」，調用 `H8-04` 移出置旁不歸還模型池（**ADJ-20**）。
- **Mandatory Exit**：更新所有 `zone_id` 並檢查全局勝負 → 完成本輪 Move。

### `H3-04`：Runners 第二次行動循環 `[P.13, P.32]`
- **Pre-condition**：全場喪屍完成第 1 `Zombie Action`（`H3-01` → `H3-02/03`）且未觸發 `GAME_OVER`。
- **Cost**：原生第 2 `Zombie Action`。
- **Effect**：僅針對存活 `RUNNER` 重置 `has_attacked_this_step = false`，再次執行 `H3-01` → `H3-02/03`。
- **Mandatory Exit**：轉移至 Node 2C（`ZOMBIES_SPAWN`）或彈出 `interrupt_stack` 返回原中斷點。

### `H3-05`：模型耗盡即時額外啟動 `[P.12, P.14, P.32, ADJ-02, ADJ-14]`
- **Pre-condition**：於 Spawn、開門揭示、分裂補怪或 `Aaahh!` 放置 `X` 隻類型 `T` 喪屍時，`miniature_pool[T] < X`。
- **Cost**：耗盡 `miniature_pool[T]` 全部剩餘模型。
- **Effect**：放完剩餘模型後，壓入 `{type: T, source: MINIATURE_EXHAUSTION}` 至 `interrupt_stack`（LIFO），令全場類型 `T` 喪屍立即執行完整額外啟動（Runner 具 2 `Zombie Action`；Players' Phase 內不觸發 `Tough`，**ADJ-02**；**允許連鎖觸發不人為截斷，ADJ-14**）。多類型同時生成時各自獨立檢查。
- **Mandatory Exit**：額外啟動結算完畢且未觸發 `GAME_OVER` → 彈出 `interrupt_stack` 返回原中斷點。

---

## 9. 已鎖定子系統：`HOOK-08`（任務定義與特規覆寫表 — Missions 00–10）

### Missions 00–10 配置與勝負總覽 `[P.20-30]`

| 任務 | 名稱 / 難度 / 人數 | 板塊 | 勝利條件（`VICTORY`） | 特殊敗北 | 可駕車 | 專屬特規 |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **00** `[P.20]` | Tutorial (4+) | `2B, 1B` | 拾取目標標記 | 通用 | 否 | 喪屍牌庫僅 `#1,2,3,4,41`；Pistol/Fire Axe/Crowbar 置裝備牌庫頂（僅派 Pan）；預放 1 Walker；開局屋 `has_been_opened = true`（**ADJ-17**） |
| **01** `[P.21]` | City Blocks (Hard / 4+) | `2C, 1C, 4B, 5C, 7B, 5D, 6B, 5E, 1B` | (1) 拾取全部目標；(2) ≥1 倖存者帶 ≥1 Food、≥1 Rice、≥1 Water 到 Exit Zone 撤離 | 通用 | 否 | 目標 `+5 XP`；接觸 Exit Zone `0 AP` 自動撤離（**ADJ-19**） |
| **02** `[P.22]` | Y-Zone (Medium / 4+) | `4B, 4E, 1B, 7B, 5D, 6B, 3C, 4C, 2C` | 所有剩餘 `ALIVE` 倖存者到達 Exit Zone（**ADJ-18**） | 通用 | 否 | 目標為醫療箱：拾取即移 1 `Wounded Card`（無 XP） |
| **03** `[P.23]` | 24hrs Race (Medium / 4+) | `2C, 4D, 4B, 5C, 6B, 5F, 1B, 3C, 4E` | ≥1 倖存者達 Red（43 XP） | 通用 | **是** | 目標 `+5 XP`；支援 Pimpmobile / Police Car 搜索 |
| **04** `[P.24]` | Drive-By Shooting (Medium / 4+) | `3C, 4D, 2C, 5F, 4E, 4B, 2B, 5C` | (1) 拾取全部目標；(2) 全體剩餘 `ALIVE` 倖存者同處 1 個無怪 Spawn Zone | 通用 | **是** | 目標 `+5 XP`；支援 Pimpmobile / Police Car 搜索 |
| **05** `[P.25]` | Big W (Hard / 6+) | `5D, 2C, 1C, 7B, 5C, 6B, 5E, 1B, 4B` | 拾取全部目標 | 通用 | 否 | 目標 `+5 XP` |
| **06** `[P.26]` | The Escape (Hard / 6+) | `4C, 2C, 7B, 3C, 1B, 5D` | **依序**：(1) 車底放物資 → (2) 剩餘倖存者上車 → (3) 開車進 Exit Zone 離場，累計帶走 ≥6 張物資 | 通用 | **是** | 起始區禁搜；`1 AP` 放/取車底物資；含 `Smashed door`（**ADJ-05**）；Pimpmobile / Police Car 搜索 |
| **07** `[P.27]` | Grindhouse (Easy / 6+) | `3C, 2C, 2B, 4C` | 消除全部 Spawn Zones | **4 隻喪屍**經 Zombie Exit 離場即敗 | 否 | 目標 `+5 XP`；雙門聯動；建築各區開局 1 Walker（開門照刷）；2 Exit 各 7 `Permanent Noise`；`1 AP` 消無怪 Spawn；逃逸喪屍置旁不歸池（**ADJ-20**） |
| **08** `[P.28]` | Zombie Police (Hard / 6+) | `2C, 7B, 4B, 1B, 5C, 3C` | ≥1 倖存者身處無怪之 Bunker 區 | 通用 | **是** | 藍目標解鎖藍門並啟動藍 Spawn；綠目標解鎖綠門；全部目標 `+5 XP`；Pimpmobile / Police Car 搜索 |
| **09** `[P.29]` | Might Makes Right (Medium / 1–3人) | `1B, 2B, 2C, 7B` | (1) 拾取全部 4 目標；(2) 於起始區撤離置旁 ≥4(1P)/5(2P)/6(3P) 名倖存者 | 通用 | **否** | 每人 1 倖存者開局；3 中立 + 1 藍標記暗置；各 `+5 XP`；中立招 1 空手新角色（**ADJ-21**）；接觸起始區 `0 AP` 自動撤離（**ADJ-19**）；Police Car 可搜不可駕 |
| **10** `[P.30]` | Small Town (Hard / 4+) | `7B, 2B, 5B, 5C` | 拾取全部目標 | 通用 | 否 | 目標 `+5 XP` |

### `H8-01`–`H8-06`：任務專屬機制合約 `[P.20-30, ADJ-17..21]`
- **`H8-01`（開局覆寫）**：Node 0 依任務覆寫牌庫（M00）、`is_searchable`（M06）、預放怪與永久噪音與雙門聯動（M07）、鎖門與未啟用藍 Spawn（M08）、1 角色開局與暗置目標（M09），以及含起始區之 `Building Compartment` 預設 `has_been_opened = true`（**ADJ-17**）。
- **`H8-02`（目標拾取效果）**：`1 AP`（由 `H1-10` 觸發）標記 `taken = true`，執行 `+5 XP` / M02 醫療移除 `1 Wounded Card` / M08 解鎖藍綠門與藍 Spawn / M09 中立目標由最少倖存者玩家（含 0 人玩家）隨機獲 1 名空手新倖存者並按順時針啟動（**ADJ-21**）。
- **`H8-03`（M06 車輛物資與離場）**：`1 AP` 裝卸 1 張物資卡於車底；駛入 Exit Zone 時 `0` 額外 `AP` 令車、乘客（`EXITED_BOARD`）及車底物資全數離場計數。
- **`H8-04`（M07 消除生成點與喪屍逃逸）**：`1 AP` 消除同區無怪 Spawn Zone；喪屍進入 Zombie Exit 自動移出置旁**不歸還 `miniature_pool`**（**ADJ-20**），`zombies_escaped_count >= 4` 立即判 `DEFEAT`。
- **`H8-05`（M01 / M09 步行自動撤離）**：滿足前置條件並接觸撤離區時 **`0 AP` 自動撤離置旁**（`EXITED_BOARD`，**ADJ-19**），連同裝備卡計入 `mission_counters`。
- **`H8-06`（全局即時勝負評估）**：任何狀態變更後優先檢查當前任務 `VICTORY`（M02 容許陣亡，**ADJ-18**）；未勝則檢查 `DEFEAT`（全場 `0` 名 `ALIVE` 倖存者或 M07 逃逸達 4 隻）。

---

## 10. 已鎖定子系統：`HOOK-05`（35 項角色技能表與覆寫優先權）

### `H5-00`：全域技能優先權與即時生效 `[P.18]`
- **優先權**：技能與核心規則衝突時，技能優先（總優先權：`Mission > Skill > Core > Turn Summary`）。
- **即時生效**：回合內 `xp` 跨過 `7 / 19 / 43` 解鎖新技能時，效果與額外行動即時生效並可於當回合立即使用。

### A. 行動點與移動類（`S01`–`S08`）`[P.18-19, ADJ-08, ADJ-22]`
- **`S01` `+1 Action`**：Passive；每回合 `ap_remaining` 上限 `+1`（升等當回合即時 `+1`）。
- **`S02` `+1 free Combat Action`**：`0 AP`（消耗 `free_actions_remaining[COMBAT]`）；執行 1 次免費 `Melee` 或 `Ranged` 戰鬥。
- **`S03` `+1 free Move Action`**：`0 AP`（消耗 `free_actions_remaining[MOVE]`）；須 `car_seat == NONE`，執行 1 次免費 `Move`。
- **`S04` `+1 free Search Action`**：`0 AP`（消耗 `free_actions_remaining[SEARCH]`）；須 `has_searched_this_turn == false`，執行 1 次免費 `Search`（每回合總搜索仍限 1 次）。
- **`S05` `+1 Zone per Move`**：Passive；每次 `Move` 最大格數 `+1`（可與 `S06` 疊加）；入喪屍區仍強制終止（**ADJ-08**）。
- **`S06` `2 Zones per Move Action`**：Passive；每次 `Move` 基礎可移 `1–2` 格；入喪屍區仍強制終止（**ADJ-08**）。
- **`S07` `Slippery`**：Passive；離開喪屍區免除額外 `AP`；入喪屍區仍強制終止（**ADJ-08**）。
- **`S08` `Born leader`**：`0 AP`（每回合 1 次）、無距離／視野限制；予另 1 名 `ALIVE` 隊友 `born_leader_pending_action += 1`（多人可疊加，**ADJ-22**）；須於對方下一個自身回合用畢否則歸零。

### B. 戰鬥數值與射擊類（`S09`–`S18`）`[P.18-19]`
- **`S09` `+1 Damage: [Type]`**：Passive；指定類型（`Melee` 或 `Ranged`）攻擊 `damage_value + 1`。
- **`S10` `+1 to dice roll: Combat`**：Passive；`Melee` / `Ranged` 每骰 `min(6, roll + 1)`。
- **`S11` `+1 to dice roll: Melee`**：Passive；`Melee` 每骰 `min(6, roll + 1)`。
- **`S12` `+1 to dice roll: Ranged`**：Passive；`Ranged` 每骰 `min(6, roll + 1)`。
- **`S13` `+1 die: Combat`**：Passive；`Melee` / `Ranged` 骰池 `+1`（雙持兩把各 `+1`，合共 `+2`）。
- **`S14` `+1 die: Melee`**：Passive；`Melee` 骰池 `+1`（雙持合共 `+2`）。
- **`S15` `+1 die: Ranged`**：Passive；`Ranged` 骰池 `+1`（雙持合共 `+2`）。
- **`S16` `+1 max Range`**：Passive；遠程武器 `max_range + 1`（不影響 `min_range`）。
- **`S17` `Sniper`**：Passive；覆寫 `H2-03` 射擊優先序，可自由指定目標區內所有命中目標。
- **`S18` `Trick shot`**：雙持 `Dual` 遠程武器（含 `S19`/`S20` 賦予）於同一次 `Ranged` 行動時，兩把武器可各自瞄準不同合法區域。

### C. 雙持與重擲類（`S19`–`S23`）`[P.19]`
- **`S19` `Ambidextrous`**：Passive；視所有 `Melee` 與 `Ranged` 武器具有 `Dual` 標籤。
- **`S20` `Gunslinger`**：Passive；視所有 `Ranged` 武器具有 `Dual` 標籤。
- **`S21` `Swordmaster`**：Passive；視所有 `Melee` 武器具有 `Dual` 標籤。
- **`S22` `1 re-roll per turn`**：`0 AP`（每回合 1 次）；重擲該行動全部骰子並強制取代舊結果，可與裝備重擲及 `S23` 疊加。
- **`S23` `Lucky`**：`0 AP`（每次行動 1 次）；重擲該行動全部骰子 1 次並強制取代舊結果，可與 `S22` 及裝備重擲疊加。

### D. 搜索、背包與合成類（`S24`–`S28`）`[P.19, ADJ-23, ADJ-25, ADJ-26]`
- **`S24` `Hoard`**：Passive；`reserve_slots` 增至 4 格（總上限 6 格）。
- **`S25` `Hold your nose`**：`0 AP`（每回合 1 次）；須 `killed_zombie_this_turn == true`、`has_searched_this_turn == false` 且同區無喪屍；獲 1 次免費 `Search` 且無視室內限制（每回合總搜索仍限 1 次）。
- **`S26` `Destiny`**：`0 AP`（每回合 1 次）；翻開自抽裝備卡時可棄掉並重抽 1 張，**可用於取消 `Aaahh!` 刷怪**（**ADJ-23**）。
- **`S27` `Matching Set!`**：`0 AP`（觸發可選）；`Search` 抽中 `Dual` 武器（含 `S19`–`S21` 視為 Dual 者，**ADJ-25**）時，立即從 `equipment_deck` 檢索第 2 張同名卡並重洗牌庫。
- **`S28` `2 cocktails are better than 1`**：Passive；合成 Molotov 時取得 `min(2, molotov_supply 餘量)` 張（**ADJ-26**）。

### E. 防傷、治療、門禁、噪音與開局類（`S29`–`S35`）`[P.19, ADJ-02, ADJ-10, ADJ-11, ADJ-21, ADJ-24]`
- **`S29` `Is that all you've got?`**：即將受 `Wound` 時（不含 Molotov 即死，**ADJ-11**），每棄 1 張裝備卡抵銷 1 張 `Wounded Card`。
- **`S30` `Tough`**：Passive（每正式 Zombies' Phase 1 次，不適用於 Players' Phase `Extra Activation`，**ADJ-02**）；忽略首次單一喪屍攻擊。
- **`S31` `Medic`**：`0 AP`（每回合 1 次）；移除同區 1 名 `ALIVE` 倖存者（可選自己）身上 1 張 `Wounded Card`。
- **`S32` `Lock it down`**：`1 AP`（須 `car_seat == NONE`，**ADJ-10**）；關閉相鄰 `OPEN` 門改為 `LOCKED`，日後再開不重刷。
- **`S33` `Loud`**：`0 AP`（每回合 1 次）；設 `loud_override = {zone_id, caster_survivor_id}`（後發動者覆寫），直至發動者下回合開始或**陣亡時即時清除**（**ADJ-24**）；僅覆寫噪音最大值，不覆寫直接視野（**ADJ-12**）。
- **`S34` `Ninja`**：`0 AP` 隨時開關；開啟時模型不計入 `Effective Noise` 且所有裝備／開門／攻擊不產生 `Noise Token`。
- **`S35` `Starts with a [Equipment]`**：Passive；僅於 `GAME_SETUP` 開局前領取指定裝備（M09 途中招募不觸發，**ADJ-21**）。

---

## 11. 已鎖定子系統：`HOOK-06`（裝備牌庫、武器屬性、被動效果與重洗排除）

### 數據源與牌庫總數 `[P.3-4, P.10, equipment_s1.json]`
- **資料基準**：`equipment_s1.json`（26 類、共 **62 張**裝備卡；另加獨立供應池 **6 張 `Wounded Card`**）。
- **已修正欄位**：`fire_axe.open_door_noisy = true`（**ADJ-27**）、`starting_pool_count` 區分（**ADJ-31**）、補入虛擬合成物件 `sniper_rifle`（**ADJ-31**）。

### `H6-01`：牌庫初始化與重洗排除 `[P.4, P.10, ADJ-31]`
- **開局置旁（`set_aside` / `starting_pool`）**：
  - 永久置旁（`in_search_deck = false`）：`Evil Twins ×1`、`Ma's Shotgun ×1`（入 `pimpmobile_pool`）、`Molotov ×2`（入 `molotov_supply`）、`Pan ×3`（入開局裝備池）、`Wounded Card ×6`（入 `wounded_supply`）。
  - 抽 1 留餘入牌庫：`Crowbar`、`Fire Axe`、`Pistol` 各抽 **1 張**入開局裝備池，其餘（1 Crowbar、1 Fire Axe、2 Pistol）連同其餘 48 張（共 **52 張**）洗入 `equipment_deck`（M00 特規按 `H8-01` 覆寫）。
- **重洗排除**：`equipment_deck` 抽空重洗棄牌堆時，**永久排除** `Wounded Card`、`Pan`、`Molotov`、`Evil Twins`、`Ma's Shotgun`。

### `H6-02`：武器面板與 `Reload` 綁定 `[P.7, P.15-17, ADJ-27, ADJ-29]`
- 全部武器須位於 `hand_slots` 方可使用，數值採 `equipment_s1.json` 並套用修正：`fire_axe.open_door_noisy = true`、`molotov.noisy = true`（**ADJ-27**）。
- 需 `Reload` 武器僅 `Sawed-off Shotgun`（`ranged`）與 `Ma's Shotgun`（**僅綁定 `ranged` profile**，`is_loaded == false` 時仍可直接執行 `melee` 攻擊，**ADJ-29**）。

### `H6-03`：被動裝備（`active_in_bag: true`）`[P.9-10, P.16, ADJ-11, ADJ-28, ADJ-30]`
- **`Flashlight`（×2）**：於手槽或後備槽皆生效；一般建築 `Search` 抽 `1 + flashlight_count` 張（可疊加，2 支抽 3 張），遇 `Aaahh!!` 不中斷一般搜索剩餘抽卡（**ADJ-30**）。
- **`Goalie Mask`（×1）**：即將受 `Wound`（含喪屍攻擊及誤傷；不含 Molotov 即死，**ADJ-11**）時可棄置抵銷 `1 Wound`。
- **`Plenty of Ammo`（×3）**：適用 `pistol`、`evil_twins`、`rifle`、`sniper_rifle`（**不含 `submachine_gun`**）；每張提供每次遠程攻擊 1 次全骰重擲，多張可疊加（**ADJ-28**）。
- **`Plenty of Shells`（×3）**：適用 `sawed_off_shotgun`、`shotgun`、`ma_shotgun`（`ranged`）；每張提供每次遠程攻擊 1 次全骰重擲，多張可疊加（**ADJ-28**）。
- **`Canned Food`（×3）/ `Rice`（×3）/ `Water`（×3）**：任務物資（M01 / M06 計數用）。

### `H6-04`：合成與拆解 `[P.17, ADJ-26, ADJ-31]`
- **`craft_molotov`（`0 AP`）**：消耗同人背包內 `glass_bottle + gasoline` → 從 `molotov_supply` 取得 `min(1 或 2, supply 餘量)` 張 `molotov`（**ADJ-26**），不可逆。
- **`craft_sniper_rifle`（`0 AP`）**：組合同人背包內 `rifle + scope` → 生成單格虛擬裝備 `sniper_rifle`（`range 1-3, dice 1, accuracy 3, damage 1, noisy: true, free_target_selection: true`，**ADJ-31**），可免費即時裝備；隨時可 `0 AP` 拆解還原 `rifle + scope`（須有足夠背包空位或棄牌）。

### `H6-05`：事件卡 `Aaahh!!`（×4）`[P.10, ADJ-23, ADJ-30]`
- 翻開時若未發動 `Destiny` 取消（**ADJ-23**），即時於搜索所在區生成 1 隻 Walker（不足觸發 `H3-05`）並棄置；若為 Police Car 搜索則立即中斷搜索，一般建築搜索搭配 `Flashlight` 則續抽餘卡（**ADJ-30**）。

---

## 12. 已鎖定子系統：`HOOK-07`（喪屍牌庫與特殊事件卡 — Zombie Deck）

### 數據源與牌庫總數 `[P.3, P.13-14, P.20, spawn_s1.json]`
- **資料基準**：`spawn_s1.json`（共 **42 張**，ID `#1`–`#42` 連續完整）。
  - `standard`：36 張（`#1`–`#36`，含 3 個 Abomination 等級欄：`#28 Yellow`、`#30 Red`、`#36 Blue`；共 20 個 Fatty 等級欄）。
  - `extra_activation`：4 張（`#37–38` Walkers、`#39` Fatties、`#40` Runners；全部 Blue 等級皆為 `none`）。
  - `manhole`：2 張（`#41`、`#42`；`spawn_condition == "manhole"`）。
  - Mission 00 專用子集：`#1, #2, #3, #4, #41`（5 張）。

### `H7-01`：抽牌、重洗與即時危險等級讀取 `[P.13-14, ADJ-01, ADJ-04]`
- **Pre-condition**：由 Node 2C 固定起點順時針遍歷各啟用中 Spawn Zone，或由 `H4-05` 開門首次揭示逐房調用。
- **Cost**：`0 AP`。
- **Effect**：從 `zombie_deck` 頂抽 1 張（若空立即將 `zombie_discard` 全部重洗成新牌庫）；依當下即時 `global_danger_level`（計算集合 `status ∈ {ALIVE, EXITED_BOARD}`，**ADJ-01**, **ADJ-04**）讀取對應等級欄並將該卡置入 `zombie_discard`。
- **Mandatory Exit**：依 `level.type`（`none` / `spawn` / `extra_activation`）與 `spawn_condition` 路由至 `H7-02`–`H7-05`。

### `H7-02`：標準刷怪與 Fatty 護衛 `[P.9, P.13-14, ADJ-32]`
- **Pre-condition**：`level.type == "spawn"` 且 `spawn_condition == null`。
- **Cost**：扣減 `miniature_pool`。
- **Effect**：
  1. 於指定 Zone 放置 `count` 隻 `zombie_type`。
  2. 若 `zombie_type == "fatty"`，每隻 Fatty 額外於同區放置 **2 隻 `walker` 護衛**（僅限 Spawn，分裂補怪無護衛）。
  3. 模型不足時放完剩餘模型並觸發 `H3-05`；若 Fatty 與 Walker **同時耗盡**，按 **先 Walker 後 Fatty** 順序執行 Extra Activation（LIFO `interrupt_stack` 先壓 Fatty、後壓 Walker，**ADJ-32**）。
- **Mandatory Exit**：結算所有 `interrupt_stack` 與全局勝負 → 返回調用點繼續下一區。

### `H7-03`：`Abomination` 唯一性與重複抽中 `[P.9, P.14, ADJ-33]`
- **Pre-condition**：抽中 `zombie_type == "abomination"`。
- **Cost**：扣減 `miniature_pool[ABOMINATION]`（池上限 `1`）。
- **Effect**：若 `miniature_pool[ABOMINATION] == 1`，於指定 Zone 放置 1 隻 Abomination（無護衛）；若場上已有 1 隻（`miniature_pool[ABOMINATION] == 0`），依 **ADJ-33** 立即觸發 `H3-05` 令場上該隻 Abomination 獲得 1 次即時 `Extra Activation`。
- **Mandatory Exit**：結算完畢並檢查全局勝負 → 返回調用點繼續下一區。

### `H7-04`：`Extra Activation` 事件卡（`#37`–`#40`）`[P.13, ADJ-02]`
- **Pre-condition**：`level.type == "extra_activation"`（僅於 Yellow / Orange / Red 生效；Blue 為 `none`）。
- **Cost**：指定 Zone **不生成任何模型**。
- **Effect**：壓入 `{type: zombie_type, source: CARD_EXTRA_ACTIVATION}` 至 `interrupt_stack`（LIFO），全場該類型喪屍立即執行完整啟動（Runner 具 2 `Zombie Action`；若於 Players' Phase 開門抽中則不觸發 `Tough`，**ADJ-02**）。
- **Mandatory Exit**：彈出 `interrupt_stack` 並檢查全局勝負 → 返回調用點繼續下一區。

### `H7-05`：`Manhole` 下水道事件卡（`#41`–`#42`）`[P.14, ADJ-32, ADJ-34]`
- **Pre-condition**：`spawn_condition == "manhole"`。
- **Cost**：指定 Zone **不生成任何模型**；扣減 `miniature_pool`。
- **Effect**：
  1. 計算有效板塊集合 `active_tiles = ⋃ { zone.tile_ids | zone 內至少有 1 名 ALIVE 倖存者 }`（涵蓋跨 2 或 4 板塊之街道交界）。
  2. 找出位於 `active_tiles` 上所有 `manhole_count > 0` 的 Zone，按 `SYSTEM_TIE_BREAKER`（`zone_id` 升冪）逐個下水道各自生成 `count` 隻 `zombie_type`（同區雙下水道計兩次，**ADJ-34**）；若為 Fatty（`#41 Orange` / `#42 Red`），每隻同樣附帶 **2 隻 `walker` 護衛**（**ADJ-32**）。
  3. 遇任何模型不足時，按上述排序放完剩餘模型後觸發 `H3-05`（若 Fatty 與 Walker 同耗盡，先 Walker 後 Fatty，**ADJ-32**, **ADJ-34**）。
- **Mandatory Exit**：結算所有 `interrupt_stack` 與全局勝負 → 返回調用點繼續下一區。
