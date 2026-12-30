# HW5 實作與驗證細節

架構、介面、LED、輸入處理、測試項目與實作結果。需求與驗收見 [SPEC](../SPEC.md)，章節編號和它一致。

## 1. 目標

把 HW4 的雙人乒乓球搬到螢幕上，畫面從板上的 [HDMI](https://zh.wikipedia.org/zh-tw/HDMI) 輸出（640×480@60）：

- 經典 [Pong](https://zh.wikipedia.org/zh-tw/乓)：球在 2D 球場裡移動，碰到上下牆反彈，左右兩端各有一支球拍。
- **USB 鍵盤控制**：鍵盤插在板子的 USB 接頭 J2。左玩家 **W / S** 上下、**D** 發球；右玩家 **↑ / ↓** 上下、
  **←** 發球。按住上下鍵球拍才移動，放開就停在原地。BTNL / BTNR 也能發球。
- 鍵盤由 Zynq 的 PS 讀取（裸機 USB host 程式），按鍵狀態經 [AXI](https://en.wikipedia.org/wiki/Advanced_eXtensible_Interface) GPIO 交給 PL 的遊戲（§12）。
- 球 12 × 12 像素、球拍 12 × 96 像素。
- 球碰到球拍就反彈，反彈角度由打在球拍的哪一段決定：打在邊緣角度大，打在中間角度小。
- 球越過自己這一端的邊界就失分，對方得 1 分，由**得分方**發下一球。
- 球速：發球時以 SW0 選起始速度（撥下慢、撥上快），對打中每回擊 `SPEEDUP_HITS` 次加速一階，有上限。
- 分數以七段數字畫在螢幕上方；得分時得分方的數字以 1 Hz 閃爍，LED 也照 HW4 閃長條。
- 先達 `WIN_SCORE` 分者獲勝，任一鍵重新開局。

畫面不使用 [framebuffer](https://zh.wikipedia.org/zh-tw/幀緩衝器)：和 HW3 的基本模式一樣，每個像素直接拿座標比對球、球拍、牆、中線與數字這些矩形。
遊戲狀態只在每幀的[垂直遮沒](https://zh.wikipedia.org/zh-tw/垂直空白間隙)期間更新一次，整幀畫面看到的位置都相同，不會撕裂。

- 目標板：e-elements EGO-XZ7（`xc7z020clg484-1`，100 MHz），腳位見 `constraints/HW_5.xdc`
- 語言：[VHDL](https://zh.wikipedia.org/zh-tw/VHDL)（`ieee.numeric_std`）；設計為 VHDL-93，測試檔需以 VHDL 2008 編譯
- Top 模組：`HW_5`（PS block design + PL 部分 `HW_5_pong`），測試檔：`HW_5_tb`（PL 整體）、`HW_5_game_tb`（遊戲邏輯）
- PL 單一時脈域（100 MHz），像素以時脈致能 `pix_ce` 推進，遊戲以幀節拍 `frame_tick` 推進，不產生衍生時脈；
  連接 PS 的 AXI 匯流排也跑在這個時脈
- PS 程式：C，SDK 2018.3 裸機（standalone）
- 沿用：HW3 的視訊時序、HDMI 輸出級與 ADV7511 設定（已上板確認顏色正確）；HW4 的按鈕介面、[狀態機](https://zh.wikipedia.org/zh-tw/有限狀態機)骨架、
  計分與 LED 長條

## 2. 架構

![HW5 架構圖](architecture.png)

上排是視訊路徑：時序產生器掃出座標，畫面合成逐像素判斷要畫什麼顏色，再經 HDMI 輸出級送給 ADV7511。
下排是遊戲路徑：PS 讀 USB 鍵盤寫進 AXI GPIO（⑩），和按鈕一起送進遊戲邏輯，遊戲邏輯在每幀的 `frame_tick`
更新一次球、球拍與分數，
把物件座標交給畫面合成。兩條路徑只在「物件座標」交會，而座標只在遮沒期間改變。

| 編號 | 功能 | 檔案 | 主要訊號 | 章節 |
|---|---|---|---|---|
| ① 像素致能 | 每 `PIX_DIV` 個 clk 一拍 | `HW_5_pong.vhd` | `div_cnt`、`pix_ce` | §9 |
| ② 視訊時序 | 640×480@60 計數器，輸出對齊的座標與同步；`frame_start` 與 `pix_ce` 取 AND 成 `frame_tick`，標出每幀的遮沒開始 | `HW_5_timing.vhd`、`HW_5_pong.vhd` | `x`、`y`、`de`、`hs`、`vs`、`frame_tick` | §7.1、§9 |
| ③ 鍵盤、按鈕 ×2、SW0 | `kbd` 兩級同步、發球鍵取上升緣；按鈕[去彈跳](https://en.wikipedia.org/wiki/Switch#Contact_bounce)；SW0 兩級同步 | `HW_5_pong.vhd`、`HW_5_btn.vhd` | `kbd_s`、`serve_l/r`、`press_l/r`、`sw_speed_s` | §11、§12.3 |
| ④ 遊戲 FSM | SERVE / PLAY / POINT / OVER；按鍵事件鎖存到下一個 `frame_tick` 才處理 | `HW_5_game.vhd` | `state`、`server`、`req_l/r`、`wait_cnt` | §6、§7 |
| ⑤ 球與球拍 | 每幀移動球拍與球，判斷撞牆、擊球、失分 | `HW_5_game.vhd` | `pad_l_y`、`pad_r_y`、`ball_x`、`ball_y`、`to_left`、`spd`、`vy` | §5、§7 |
| ⑥ 計分與閃爍 | 失分方的對手加 1 分；POINT / OVER 時 1 Hz 閃爍 | `HW_5_game.vhd` | `score_l`、`score_r`、`blink_on` | §5.6、§10 |
| ⑦ 畫面合成 | 兩級管線：先算每個物件是否蓋到這個像素，再依優先順序選顏色 | `HW_5_pong.vhd` | `hit_*`、`stream_rgb`、`stream_de/hs/vs` | §4、§8 |
| ⑧ HDMI 輸出級 | RGB → [YCbCr](https://zh.wikipedia.org/zh-tw/YCbCr) [4:2:2](https://zh.wikipedia.org/zh-tw/色度抽樣)、IOB 暫存器、像素時脈；[I2C](https://zh.wikipedia.org/zh-tw/I²C) 設定 ADV7511 | `HW_5_pong.vhd`、`HW_5_hdmi_cfg.vhd` | `hd_reg`、`hclk_reg`、`hdmi_ok` | §9 |
| ⑨ LED | SERVE / PLAY 顯示鍵盤、PS、HDMI 狀態與心跳；POINT / OVER 閃得分方長條 | `HW_5_pong.vhd` | `led_reg` | §10 |
| ⑩ PS：USB 鍵盤 | PS 當 USB host 讀鍵盤，寫進 AXI GPIO | `HW_5.vhd`、`bd/HW_5_ps.tcl`、`sw/usb_kbd/` | `kbd[7:0]` | §12 |

遊戲邏輯 ④⑤⑥ 獨立成 `HW_5_game` 一個 entity，輸入只有 `frame_tick`、按鍵與 SW0，輸出是物件座標與
分數。這樣 `HW_5_game_tb` 可以每幾個 clk 就送一個 `frame_tick`，不必真的掃完一幀（一幀要 168 萬個 clk，
見 §14）。

沿用的檔案只改實體名稱，電路不變：

| 新檔案 | 來源 | 改動 |
|---|---|---|
| `HW_5_timing.vhd` | `HW3/src/HW_3_timing.vhd` | 只改名稱 |
| `HW_5_hdmi_cfg.vhd` | `HW3/src/HW_3_hdmi_cfg.vhd` | 只改名稱 |
| `HW_5_btn.vhd` | `HW4/src/HW_4_btn.vhd` | 多一個輸出 `held`（= 去彈跳後的 `stable`）；目前 BTNL / BTNR 只發球，沒有用到 |
| `HW_5_pong.vhd` 的 ①、⑧ | `HW3/src/HW_3.vhd` 的 ①、⑨ | 電路相同，改成不用 function 與 variable 的寫法；輸入改接 ⑦ 的 `stream_*` |

程式風格照 HW4：沒有 function，process 內沒有 variable，每個 process 只管一組暫存器；組合邏輯的判斷
集中在少數幾個 process，暫存器的 process 只寫「遇到哪個判斷結果就怎麼改」。

## 3. 介面


### 3.1 Generic

| 名稱 | 型別 | 預設值 | 說明 |
|---|---|---|---|
| `PIX_DIV` | positive | 4 | 像素率 = 100 MHz / `PIX_DIV`；HDMI 像素時脈由 clk 分頻，至少 2 |
| `H_ACTIVE`、`H_FP`、`H_SYNC`、`H_BP` | positive | 640、16、96、48 | 水平時序（像素）；畫面配置固定為 640 寬 |
| `V_ACTIVE`、`V_FP`、`V_SYNC`、`V_BP` | positive | 480、10、2、33 | 垂直時序（行）；畫面配置固定為 480 高 |
| `SYNC_ACTIVE_LOW` | boolean | true | 640×480@60 的 hs／vs 為負極性 |
| `HDMI_CFG_DELAY` | positive | 2^24 | ADV7511 每輪 I2C 設定之前等待的 clk 數（約 168 ms） |
| `I2C_DIV` | positive | 250 | 四分之一個 SCL 週期的 clk 數（SCL 100 kHz） |
| `DEBOUNCE_CYCLES` | positive | 2_000_000 | 去彈跳：按鈕需連續穩定的 clk 數（20 ms） |
| `PADDLE_SPEED` | positive | 6 | 球拍按住時每幀移動的像素數（全程 368 像素約 1.0 s） |
| `VX_SLOW` | positive | 4 | SW0 撥下：發球時的水平速度（像素／幀） |
| `VX_FAST` | positive | 6 | SW0 撥上：發球時的水平速度 |
| `VX_STEP` | positive | 2 | 每次加速增加的水平速度 |
| `VX_MAX` | positive | 12 | 水平速度上限 |
| `SPEEDUP_HITS` | positive | 2 | 每回擊幾次加速一階 |
| `WIN_SCORE` | positive | 5 | 勝分，範圍 1 ~ 8（LED 長條最多 8 顆） |
| `BLINK_HALF_FRAMES` | positive | 30 | 閃爍半週期（幀）；30 幀 ≈ 0.5 s，即約 1 Hz |
| `SCORE_SHOW_FRAMES` | positive | 120 | POINT 狀態的長度（幀）；120 幀 ≈ 2 s，閃 2 次 |
| `BTN_ACTIVE_LOW`、`LED_ACTIVE_LOW` | boolean | false | 按鈕／LED 極性 |

時間單位是「幀」：像素率 25 MHz、每幀 800 × 525 個像素，幀率 25 MHz / 420 000 ≈ 59.52 Hz，一幀約 16.8 ms。

| 水平速度（像素／幀） | 從一支球拍到另一支（540 像素） |
|---|---|
| 4（慢速發球） | 135 幀 ≈ 2.3 s |
| 6（快速發球） | 90 幀 ≈ 1.5 s |
| 8 | 68 幀 ≈ 1.1 s |
| 12（上限） | 45 幀 ≈ 0.76 s |

Elaboration 時以 `assert` 檢查：

| 條件 | 理由 |
|---|---|
| `PIX_DIV ≥ 2` | HDMI 像素時脈由 clk 分頻（同 HW3） |
| `H_ACTIVE = 640`、`V_ACTIVE = 480` | 畫面配置（§4）以 640×480 固定座標寫成 |
| `VX_SLOW`、`VX_FAST`、`VX_STEP`、`VX_MAX` 都是偶數 | 球的 x 座標要一直是偶數（§4.4）；加速取 `min(spd + VX_STEP, VX_MAX)`，`VX_MAX` 是奇數時最後一階會變奇數 |
| `VX_SLOW ≤ VX_FAST ≤ VX_MAX ≤ 32` | 快速不能比慢速慢；上限避免一幀跳太遠，看起來像瞬移 |
| `PADDLE_SPEED ≤ 96` | 一幀不超過一支球拍的高度 |
| `1 ≤ WIN_SCORE ≤ 8` | 長條只有 8 顆，數字也只畫 0 ~ 9 |
| `SCORE_SHOW_FRAMES mod (2 × BLINK_HALF_FRAMES) = 0` | POINT 結束時剛好閃完整數次（同 HW4） |

### 3.2 Port

Generic 都在 `HW_5_pong`；top `HW_5` 用預設值。`HW_5` 的 port 是下表加上 PS 的 DDR、MIO（`DDR_*`、
`FIXED_IO_*`，由 PS7 IP 決定）；`HW_5_pong` 的 port 是下表加上 `kbd`。

| 名稱 | 方向 | 寬度 | 說明 |
|---|---|---|---|
| `clk` | in | 1 | 100 MHz 系統時脈 |
| `reset` | in | 1 | 同步 reset，高電位有效（BTNC） |
| `btn_l` | in | 1 | 左方發球（BTNL，和鍵盤 D 相同） |
| `btn_r` | in | 1 | 右方發球（BTNR，和鍵盤 ← 相同） |
| `sw_speed` | in | 1 | 起始球速：撥下慢速、撥上快速，發球時取樣（SW0） |
| `hdmi_clk` | out | 1 | ADV7511 像素時脈（25 MHz，上升緣取樣） |
| `hdmi_d` | out | 24 | ADV7511 D23..D0：D23..16 = Cb / Cr、D15..8 = Y、D7..0 = 0 |
| `hdmi_hs`、`hdmi_vs` | out | 1 | 同步，極性依 `SYNC_ACTIVE_LOW` |
| `hdmi_scl` | out | 1 | ADV7511 設定用 I2C 時脈，[開汲極](https://zh.wikipedia.org/zh-tw/集電極開路) |
| `hdmi_sda` | inout | 1 | ADV7511 設定用 I2C 資料，開汲極 |
| `led` | out | 8 | 狀態與分數長條，見 §10 |
| `kbd`（只在 `HW_5_pong`） | in | 8 | PS 寫的按鍵狀態，見 §12.3 |

BTNU、BTND 不使用（§16）。

## 9. 時序與 HDMI 輸出（①②⑧）

全部沿用 HW3，規格見 HW3 SPEC §4、§6.5，這裡只列重點：

- **像素率**：100 MHz / `PIX_DIV`（4）= 25 MHz，行頻 31.25 kHz、幀率 59.52 Hz。
- **時序**：640×480@60，水平 640 / 16 / 96 / 48、垂直 480 / 10 / 2 / 33；`hs`、`vs` 內部高電位有效。
- **HDMI**：RGB888 → YCbCr 4:2:2（[BT.709](https://zh.wikipedia.org/zh-tw/Rec._709) 有限範圍）→ `hd_reg`（IOB），D23..16 = Cb / Cr、D15..8 = Y；
  像素時脈 `hclk_reg` 在資料換值後半個像素上升。ADV7511 以 I2C（位址 0x72）設定成 4:2:2 輸入、CSC 轉回
  RGB、[DVI](https://zh.wikipedia.org/zh-tw/DVI) 模式、DE 產生器，每輪等 `HDMI_CFG_DELAY` 後重寫一次。
- 串流到腳位共 2 個像素延遲，加上 ⑦ 的 2 個，時序產生器到腳位共 4 個像素；hs、vs 同樣延遲，ADV7511 的
  DE 產生器以 hs、vs 為準，所以不用調 `H_DE_DELAY`。

## 10. LED（⑨）


### 10.1 SERVE、PLAY

| LED | 意義 |
|---|---|
| LD0 | SW0 目前的設定（亮 = 快速發球） |
| LD1 | USB 鍵盤已列舉完成（`kbd(6)`） |
| LD2 | PS 程式心跳，每 250 ms 翻轉（`kbd(7)`）；不閃表示 PS 沒在跑 |
| LD6 | ADV7511 設定成功（`hdmi_ok`，最近一輪 I2C 全部收到 [ACK](https://zh.wikipedia.org/zh-tw/確認訊息)） |
| LD7 | 心跳，`frame_cnt(5)`，每 32 幀切換（約 0.93 Hz），沒接螢幕也能確認時序在跑 |
| 其他 | 熄滅 |

### 10.2 POINT、OVER

照 HW4 §6：得分方（OVER 為勝方）的長條，與 `blink_on` 取 AND。左方從 LD7 往右亮、右方從 LD0 往左亮，
亮幾顆就是幾分，查表 `BAR_L(0 .. 8)`、`BAR_R(0 .. 8)`。

### 10.3 閃爍

照 HW4 §6.2，單位改成幀：`blink_cnt` 每個 `frame_tick` 加 1，到 `BLINK_HALF_FRAMES − 1` 歸零並翻轉
`blink_on`；SERVE、PLAY 中 `blink_cnt = 0`、`blink_on = '1'`，進入 POINT 一定從「亮」開始。
`blink_on` 同時控制 LED 長條與螢幕上的數字（§4.3），兩者同步閃爍。

`led_reg` 經暫存器輸出；`LED_ACTIVE_LOW = true` 時整個反相。

## 11. 按鍵、按鈕與開關（③）


### 11.1 操作對照

| 輸入 | SERVE | PLAY | POINT | OVER |
|---|---|---|---|---|
| W / S（按住） | 左球拍上 / 下 | 同左 | 同左 | 同左 |
| ↑ / ↓（按住） | 右球拍上 / 下 | 同左 | 同左 | 同左 |
| D 或 BTNL（按下） | 左發球時發球 | — | — | 重新開局 |
| ← 或 BTNR（按下） | 右發球時發球 | — | — | 重新開局 |
| SW0 | 發球瞬間取樣：撥下慢速、撥上快速 | — | — | — |
| BTNC | reset PL（任何狀態） | | | |

### 11.2 PL 端的輸入處理

- **鍵盤**：`kbd[7:0]` 經兩級同步成 `kbd_s`；D（bit 2）、←（bit 5）再存一拍取上升緣，當發球脈衝。上下鍵
  （bit 0、1、3、4）直接用電位。USB 報告已經是乾淨的按下 / 放開，不需要去彈跳。
- **按鈕**：BTNL、BTNR 經 `HW_5_btn`（沿用 `HW_4_btn`：極性、兩級同步、`DEBOUNCE_CYCLES` 去彈跳、按下脈衝），
  和鍵盤的發球脈衝 OR 起來送進 `HW_5_game` 的 `press_l`、`press_r`。`HW_5_btn` 的 `held` 輸出沒有用到。
- **SW0**：只經兩級同步成 `sw_speed_s`（同 HW4）。

## 13. Reset 行為

`reset = '1'` 時：

- 遊戲：`state = SERVE`、`server = '1'`（左發）、`score_l = score_r = 0`、
  `pad_l_y = pad_r_y = PAD_Y_INIT`（192）、
  `ball_x = HIT_L_X`（44）、`ball_y = PAD_Y_INIT + 42`（234）、
  `to_left = '0'`、`spd = VX_SLOW`、`vy = 0`、`hits = 0`、`req_l = req_r = '0'`，所有計數器歸零，
  `blink_on = '1'`。
- 視訊與 HDMI：同 HW3（計數器歸零，ADV7511 設定從頭開始）。
- 按鈕介面的 `stable`、`kbd` 的同步暫存器清為 0。BTNC 只重設 PL，PS 程式與 USB 鍵盤不受影響。

## 14. 驗證計畫

只用 Vivado xsim 2018.3 模擬（`.\Manage-FPGA.ps1 create HW5` 後在 Vivado 按 Run Simulation），不另外
支援 GHDL。完整掃一幀要 800 × 525 × 4 ≈ 168 萬個 clk，逐幀測遊戲太慢，所以分兩個測試檔：遊戲邏輯用
假的快速 `frame_tick` 測，整體只跑少數幾幀確認畫面與輸出。兩個測試檔都以 VHDL 2008 編譯，只用 xsim
2018.3 支援的功能（external name 只指向 top 層的訊號、不用 `to_string`，同 HW3），結束時印出 PASS / FAIL。

### 14.1 `HW_5_game_tb`（遊戲邏輯）

直接例化 `HW_5_game`，每 4 個 clk 送一個 `frame_tick`，直接驅動發球鍵的按下脈衝 `press_*` 與鍵盤上下鍵的電位
`up_*`、`dn_*`。
generic 縮短 POINT 與閃爍（`SCORE_SHOW_FRAMES = 8`、`BLINK_HALF_FRAMES = 2`）、`WIN_SCORE = 3`，讓對打中常出現
OVER。測試檔內有一份參考模型，照 §5、§7 自己算一份遊戲狀態，每個 `frame_tick` 比對 DUT 的全部輸出與
`spd`、`vy`、`to_left`（external name）。

先跑定向測試：

| 項目 | 檢查方式 |
|---|---|
| Reset | 比分 0:0、左發、球拍置中（192）、球在 (44, 234) |
| 球拍（用右球拍） | 按住上鍵一幀上移 6、一直按住停在 8；放開停在原地；按下鍵下移 6；上下同時按不動；一直按下鍵停在 376 |
| 沒按的球拍 | 左球拍全程沒按，停在 192，球在它中央（192 + 42） |
| 只有發球方能發球 | 右方按發球鍵，仍是 SERVE |
| 起始速度 | SW0 撥上、左方按下（和 `frame_tick` 同一拍）：進入 PLAY，`spd = VX_FAST`、球往右，下一幀 `ball_x` 加 `VX_FAST` |

接著自動對打 30000 幀：接球方的球拍追著球、每趟隨機挑對準球拍的哪個位置，每 6 趟有一趟不追（製造失分）；
另一方的球拍、SW0、SERVE 與 OVER 中的按鍵時機都隨機，偶爾讓非發球方亂按、讓按鍵落在 `frame_tick` 同一拍。
整段逐幀比對參考模型，因此撞牆、擊球、拉回擊球面、反彈角度、加速與上限、失分、POINT 長度與閃爍、
得分方發球、勝負與重新開局、`ball_x` 為偶數都一起驗證。最後檢查這些情況都真的發生過：

| 統計 | 要求 |
|---|---|
| 擊球的 `zone` | 0 ~ 7 每段都至少一次 |
| 撞牆 | 至少一次 |
| 加速 | 至少一次，且 `spd = VX_MAX` 時擊到球（不會穿透）至少一次 |
| 失分 | 左右兩方都至少一次 |
| OVER、重新開局 | 都至少一次 |
| 按鍵與 `frame_tick` 同一拍 | 至少一次被處理 |

### 14.2 `HW_5_tb`（整體）

例化 PL 部分 `HW_5_pong`（PS 不模擬，`kbd` 由測試檔直接給），`PIX_DIV = 2`（像素輸出與 4 相同，模擬快一倍）、`DEBOUNCE_CYCLES` 與 `HDMI_CFG_DELAY`
縮小，擷取 3 幀（SERVE、按住 BTNL 發球、PLAY），約 30 ms 模擬時間：

| 項目 | 檢查方式 |
|---|---|
| 同步時序 | hs 寬 96 像素、週期 800 像素；vs 寬 2 行、週期 525 行（全程） |
| 畫面 | 從 `stream_rgb` 擷取每一幀，依 §4 由測試檔畫參考畫面（用 top 層的物件座標與分數），逐像素完全相同 |
| 4:2:2 | 每對像素（偶、奇）顏色相同，也就是物件的左右邊界都落在偶數 x |
| 不撕裂 | 遊戲輸出只在 `y ≥ 480` 時改變（全程） |
| 鍵盤與按鈕 | 沒按鍵時球拍不動；按住 W（`kbd(0)`）下一幀左球拍上移；按 BTNL 經去彈跳後左方發球進入 PLAY；放開 W 後球拍停住，球離開球拍 |
| HDMI 輸出級 | 腳位上的 YCbCr 4:2:2 等於參考模型把串流轉換的結果；像素時脈週期為一個像素，上升緣前後資料不變 |
| ADV7511 設定 | I2C 從端模型收下至少一輪設定，檢查電源、輸入格式、DE 產生器、DVI 等暫存器；`hdmi_ok`、LD6 亮 |
| LED | PLAY 中 LD7 = 心跳、LD0 = SW0、LD1 / LD2 跟著 `kbd(6)` / `kbd(7)` |

畫面另存成 [PPM](https://en.wikipedia.org/wiki/Netpbm)（`frame_serve.ppm`、`frame_play.ppm`），可用影像軟體直接打開檢查。

## 15. 腳位（EGO-XZ7）

`constraints/HW_5.xdc`。按鈕、開關、LED 取自 Vivado board file（`EGO-XZ7/1.1/part0_pins.xml`），HDMI
取自 `HW3/constraints/HW_3.xdc`（《EGO-XZ7 硬體手冊》V1.2 表 14）。

| Port | 板上元件 | 腳位 | IOSTANDARD |
|---|---|---|---|
| `clk` | System clock 100 MHz | Y9 | LVCMOS33 |
| `reset` | BTNC | P16 | LVCMOS25 |
| `btn_l` | BTNL | N15 | LVCMOS25 |
| `btn_r` | BTNR | R18 | LVCMOS25 |
| `sw_speed` | SW0 | F22 | LVCMOS25 |
| `led(0)` ~ `led(7)` | LD0 ~ LD7 | T22 / T21 / U22 / U21 / V22 / W22 / U19 / U14 | LVCMOS33 |
| `hdmi_clk`、`hdmi_hs`、`hdmi_vs` | ADV7511 | W18、V17、W17 | LVCMOS33 |
| `hdmi_d(23 .. 0)` | ADV7511 D23..D0 | 同 `HW_3.xdc` | LVCMOS33 |
| `hdmi_scl`、`hdmi_sda` | ADV7511 I2C | AA18、Y16（`PULLUP true`） | LVCMOS33 |

HDMI 的資料、同步與像素時脈暫存器放進 IOB（`IOB TRUE`）；按鈕、開關、LED、HDMI 都設 `set_false_path`，
理由同 HW3。PS 的 DDR 與 MIO（USB0、UART1、SD0、MIO 46 …）由 PS7 IP 決定，不在 xdc 指定。

實作結果（Vivado 2018.3，place & route 後，含 PS 的 AXI GPIO 與 interconnect）：1193 LUT、862 FF，沒有用 DSP、
BRAM；100 MHz 下 WNS +0.30 ns、WHS +0.03 ns，沒有 latch，沒有 critical warning。最差的路徑是 ⑤ 的擊球判定：`ball_y` →
撞牆後的 `ny` → 與球拍比較 → `hit` → 球的暫存器致能，13 級邏輯。這段組合邏輯的輸入只在 `frame_tick` 改變，
之後有整整一幀才會再用到；餘裕不夠時可以把判定結果多存一拍、在 `frame_tick` 的下一拍才更新暫存器。

## 16. 待確認

| 項目 | 目前規格 | 說明 |
|---|---|---|
| BTNU、BTND | 不使用 | 可以加暫停（BTNU 切換，暫停時 `frame_tick` 不更新遊戲） |
| USB host 程式 | 裸機精簡 [EHCI](https://en.wikipedia.org/wiki/Host_controller_interface_%28USB,_Firewire%29) host，支援 J2 後面的 GL850A [hub](https://zh.wikipedia.org/zh-tw/USB集線器) | 上板確認：PHY ID、hub 列舉正確；經 hub 的 split transaction 與按鍵報告待確認 |
| 鍵盤相容性 | boot protocol、一層 hub | 有內建 hub 的鍵盤（例如帶 USB 孔的）不支援，換一把普通鍵盤 |
| 按鍵配置 | 左 W / S / D，右 ↑ / ↓ / ← | 在 `sw/usb_kbd/src/main.c` 的 `KEY_*` 改，PL 不用動 |
| 球拍手感 | 按住移動，每幀 6 像素 | 上板後依手感調 `PADDLE_SPEED` |
| 加速 | 每 2 次回擊加 2 像素／幀，上限 12 | 太快或太慢就調 `SPEEDUP_HITS`、`VX_MAX` |
| 勝分 | `WIN_SCORE = 5` | 範圍 1 ~ 8 |
| 顏色 | 左橘 `FF8000`、右青 `00C0FF` | 經 4:2:2 與 ADV7511 CSC 後的實際顏色上板確認 |
| 板上七段顯示器 | 不使用 | board file 沒有腳位；拿到電路圖後可以另外同步顯示分數 |

## 17. 進度

- [x] 規格（`SPEC.md`）
- [x] 設計原始碼、測試檔（xsim 2018.3：`HW_5_game_tb PASS`、`HW_5_tb PASS`）
- [x] Vivado 2018.3 實作（含 PS）：1193 LUT、862 FF，沒有 DSP、BRAM；WNS +0.30 ns、WHS +0.03 ns，bitstream 產生成功
- [x] PS 程式與 `BOOT.bin` 用 SDK 2018.3 編譯成功
- [x] 上板（[JTAG](https://zh.wikipedia.org/zh-tw/JTAG)）：bitstream、PS 程式執行，UART1 看到 USB3320 PHY ID、J2 後面的 GL850A hub（`05E3:0608`）列舉成功
- [x] 加上 hub 支援（hub 設定、埠電源與 reset、split transaction、periodic schedule），已編譯並載入板子
- [ ] 上板：確認經 hub 的鍵盤列舉（看 UART1 的 `keyboard ready on hub port N`）、按鍵反應
- [ ] 上板試玩：調整 `PADDLE_SPEED`、加速幅度、確認顏色
