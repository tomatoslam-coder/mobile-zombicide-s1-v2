# Mobile Zombicide (Season 1) v2 — Clean-Rebuild 開工憲法（`rules_v2`）

| 屬性 | 內容 |
| :--- | :--- |
| **版本** | `v2.0`（Clean-Room Rebuild，2026-12-23） |
| **新專案路徑** | `/home/antigravity/mobile-zombicide-s1-v2`（全新獨立專案，嚴禁複製舊倉 `scripts/` 或 `scenes/`） |
| **引擎版本** | Godot 4.4.x + 強型別 GDScript（`.gd`） |
| **唯一規則權威（SSOT）** | `SPEC_LOCK.md`（v1.0 FINAL：`CORE + HOOK-01..08 + ADJ-01..34`） |
| **開發模式** | **Headless 純邏輯先行（M1–M3） → 強制停工審核 → 白盒 UI 規格另行開立（M4）** |

---

## 1. 最高紅線（違反即退貨）

1. **單一真實來源（SSOT）**：
   - 所有規則邏輯、狀態轉換、優先權與邊界裁決，**唯一**以 `SPEC_LOCK.md`（v1.0 FINAL）為準。
   - 嚴禁引用舊倉程式碼、舊測試假設（例如舊版 Abomination 溢出改生 Fatty 已被 `ADJ-33` 廢除），或任何非 Season 1 基本版擴充內容。
2. **禁止單檔泥球（450 行硬上限）**：
   - 任何單一 `.gd` 檔案嚴禁超過 **450 行**（不含註解與空行）。超過即屬違規，必須先拆分子模組再提交。
   - 嚴禁建立萬能 God Class（如舊版 2,200 行 `game_state.gd`）。
3. **Headless 與 UI 100% 脫鉤**：
   - `scripts/core/` 內所有檔案嚴禁繼承或引用 `Node2D`、`Control`、`CanvasItem`、`SceneTree` 渲染節點。
   - 引擎對外僅暴露 **Command 輸入**（如 `dispatch(cmd)`）與 **純資料回傳**；凡遇玩家決策點（喪屍分傷、遠程同層分配、升級揀技、`Destiny` 重抽等），一律暫停於等待態並回傳純資料結構 `PendingPrompt`，由呼叫端（測試或未來 UI）送回回應指令續跑。
4. **M3 後強制停工關卡（HARD STOP BEFORE WHITEBOX UI）**：
   - **M1、M2、M3 階段嚴禁建立任何畫面 UI、HUD、彈窗或 `scenes/*.tscn` 遊戲畫面**。
   - 完成 M3 並跑通全部黑盒自動化測試後，**必須強制停工**並提交 `STATUS_REPORT.md`，等待專案負責人（Frankie）與 Gemini 專門設計並簽發 `spec_v2_m4_whitebox` 後，方可進入 M4 白盒 UI 階段。
5. **嚴禁 `/swarm`、每次只做 1 個 Milestone**：
   - 嚴禁開啟多代理並行模式，防止跨檔衝突與浪費配額。
   - 每次修改程式碼前，必須先執行一次 `git commit` 作為安全檢查點。
6. **零硬編碼**：
   - `scripts/core/` 嚴禁寫死武器／技能／任務數值或特殊 ID（例如禁止 `if card.id == "fire_axe"`）；所有卡牌、角色、板塊與任務數據必須動態讀取 `data/*.json`。

---

## 2. 鎖定模組架構（9 隻核心 `.gd`，一對一映射 `SPEC_LOCK.md`）

```text
mobile-zombicide-s1-v2/
├── project.godot
├── docs/
│   ├── SPEC_LOCK.md              # 唯一規則權威（只讀）
│   └── rules_v2_clean_rebuild.md # 本憲法（只讀）
├── data/                         # 核准 JSON 數據（由舊倉 04_Data_Schemas 帶入並採修正版）
│   ├── ruleset_s1.json
│   ├── equipment_s1_v2.json      # 已修正 fire_axe / starting_pool_count / sniper_rifle
│   ├── spawn_s1.json
│   ├── survivors_s1.json
│   ├── tiles_s1.json
│   └── mission_s1_m00.json
├── scripts/
│   └── core/                     # 純邏輯層（每檔 <= 450 行，零 UI 依賴）
│       ├── state.gd              # SSOT 純資料結構與 PendingPrompt 定義
│       ├── data_loader.gd        # JSON 載入、索引與 Schema 校驗
│       ├── topology.gd           # HOOK-04: 旋轉、街道合併、Building Compartment、LOS、雙層尋路
│       ├── engine_loop.gd        # CORE: Master State Loop、LIFO interrupt_stack、全局勝負
│       ├── actions.gd            # HOOK-01: H1-01..H1-14 玩家行動與車內限制
│       ├── combat.gd             # HOOK-02: H2-01..H2-05、on_zombie_killed、誤傷與 Molotov
│       ├── zombie_ai.gd          # HOOK-03: H3-01..H3-05、Effective Noise、分裂、SYSTEM_TIE_BREAKER
│       ├── skills.gd             # HOOK-05: S01..S35 技能註冊表與覆寫鉤子
│       ├── deck_manager.gd       # HOOK-06 & HOOK-07: 裝備/喪屍兩副牌庫、重洗排除、Fatty護衛、下水道
│       └── mission_rules.gd      # HOOK-08: H8-01..H8-06 任務特規覆寫
└── tests/                        # 獨立 Headless 黑盒測試（分模組）
    ├── test_m1_topology.gd
    ├── test_m2_loop_combat_decks.gd
    └── test_m3_ai_skills_missions.gd
```

---

## 3. 路線圖與驗收閘門（Milestones）

| Milestone | 範圍 | 驗收門檻（缺一退貨） | 狀態 |
| :--- | :--- | :--- | :--- |
| **M1** | 新倉骨架、`data/`、`state.gd`、`data_loader.gd`、`topology.gd`（`HOOK-04`） | `test_m1_topology.gd` 全 PASS（Exit Code 0）+ 每檔 ≤ 450 行 + `STATUS_REPORT.md` | **本輪開工** |
| **M2** | `engine_loop.gd`、`actions.gd`、`combat.gd`、`deck_manager.gd`（`CORE + HOOK-01, 02, 06, 07`） | `test_m1` + `test_m2` 全 PASS + 每檔 ≤ 450 行 + `STATUS_REPORT.md` | 待核准 |
| **M3** | `zombie_ai.gd`、`skills.gd`、`mission_rules.gd`（`HOOK-03, 05, 08`）+ 覆蓋全部 `ADJ-01`–`ADJ-34` | `test_m1` + `test_m2` + `test_m3` 全 PASS + 每檔 ≤ 450 行 + `STATUS_REPORT.md` | 待核准 |
| **GATE** | **強制停工**：由 Frankie 與 Gemini 討論並鎖定白盒 UI 體驗規格（`spec_v2_m4_whitebox`） | 收到正式 `spec_v2_m4_whitebox` 前嚴禁建立任何 UI/場景檔 | **硬停點** |
| **M4** | 薄層 2D 俯視白盒 UI（只讀 `state` 渲染、點擊只發 Command；零 Emoji、Noto Sans TC） | 依 `spec_v2_m4_whitebox` 驗收清單 + 實機截圖 | 待規格 |

---

## 4. 強制收工交接單（`STATUS_REPORT.md`）

每次完成 1 個 Milestone 後，**立即停止**，只輸出精簡 `STATUS_REPORT.md`，包含以下 4 項：
1. 本輪新增／修改檔案清單及**每隻 `.gd` 實際行數**（證明全部 ≤ 450 行）。
2. Headless 測試執行指令與全部 `PASS / FAIL` 摘要（Exit Code 必須為 `0`）。
3. 零硬編碼／零 UI 耦合自檢結果。
4. 發現的任何規格疑問或下一 Milestone 準備狀態。
