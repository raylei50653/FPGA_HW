# HW6 實作與驗證細節

和 HW5 不同的地方：多球模式、單機預覽、輸入處理、測試項目與實作結果。需求、generic 與 port 見 [SPEC](../SPEC.md)，章節編號和它一致。

## 2. 架構

![HW6 架構圖](architecture.png)

兩塊板子的 PL 完全一樣：上排是視訊路徑，時序產生器掃出座標，畫面合成逐像素判斷要畫什麼顏色，再經 [HDMI](https://zh.wikipedia.org/zh-tw/HDMI) 輸出級送給 ADV7511。下排是本板玩家的輸入、連線與遊戲邏輯：本板玩家的輸入交給 `HW_6_link`，它把輸入記下、和另一塊板子交換，等這一幀左右方的輸入都到了，才在 `frame_tick` 發出 `game_tick` 並把兩方的輸入送進 `HW_6_game`。遊戲的輸出直接給畫面合成。

| 編號 | 功能 | 檔案 | 主要訊號 | 章節 |
|---|---|---|---|---|
| ① 像素致能 | 每 `PIX_DIV` 個 clk 一拍 | `HW_6_pong.vhd` | `div_cnt`、`pix_ce` | §9 |
| ② 視訊時序 | 640×480@60 計數器，輸出對齊的座標與同步；`frame_start` 與 `pix_ce` 取 AND 成 `frame_tick`，標出每幀的遮沒開始 | `HW_6_timing.vhd`、`HW_6_pong.vhd` | `x`、`y`、`de`、`hs`、`vs`、`frame_tick` | §7.1、§9 |
| ③ 鍵盤、按鈕 ×4、SW0 ~ SW3、SW7 | `kbd` 兩級同步、發球鍵取上升緣；按鈕[去彈跳](https://en.wikipedia.org/wiki/Switch#Contact_bounce)；開關兩級同步 | `HW_6_pong.vhd`、`HW_6_btn.vhd` | `kbd_s`、`press_l/r`、`held_u/d`、`sw_link_s`、`sw_speed_s`、`sw_multi_s`、`side` | §11 |
| ⑪ 本板玩家 | 兩組鍵與四顆按鈕 OR 成本板玩家的上、下、發球 | `HW_6_pong.vhd` | `loc_up`、`loc_dn`、`loc_press` | §11 |
| ⑫ 板對板連線 | [lockstep](https://en.wikipedia.org/wiki/Netcode#Delay-based)：記下本板輸入、交換、湊齊兩方輸入才執行一幀；開局同步；單線收發（[開汲極](https://zh.wikipedia.org/zh-tw/集電極開路)、[CRC](https://zh.wikipedia.org/zh-tw/循環冗餘校驗)、碰撞與推高偵測） | `HW_6_link.vhd`、`HW_6_serial.vhd` | `game_tick`、`game_rst`、`in_l`、`in_r`、`link_up`、`link` | §13 |
| ④ 遊戲 [FSM](https://zh.wikipedia.org/zh-tw/有限狀態機) | SERVE / PLAY / POINT / OVER（同 HW5）；兩塊都跑 | `HW_6_game.vhd` | `state`、`server` | §6、§7 |
| ⑤ 球與球拍 | 每幀移動球拍與球，判斷撞牆、擊球、失分；兩顆球各一個 `HW_6_ball` | `HW_6_game.vhd`、`HW_6_ball.vhd` | `pad_l_y`、`pad_r_y`、`ball_x`、`ball2_x`、`ball_on` | §5、§7 |
| ⑥ 計分與閃爍 | 失分方的對手加 1 分；POINT / OVER 時 1 Hz 閃爍 | `HW_6_game.vhd` | `score_l`、`score_r`、`blink_on` | §5.6、§10 |
| ⑦ 畫面合成 | 兩級管線：先算每個物件是否蓋到這個像素，再依優先順序選顏色 | `HW_6_pong.vhd` | `hit_*`、`stream_rgb` | §4、§8 |
| ⑧ HDMI 輸出級 | RGB → [YCbCr](https://zh.wikipedia.org/zh-tw/YCbCr) [4:2:2](https://zh.wikipedia.org/zh-tw/色度抽樣)、IOB 暫存器、像素時脈；[I2C](https://zh.wikipedia.org/zh-tw/I²C) 設定 ADV7511 | `HW_6_pong.vhd`、`HW_6_hdmi_cfg.vhd` | `hd_reg`、`hclk_reg`、`hdmi_ok` | §9 |
| ⑨ LED | 左右方、連線、錯誤、鍵盤、HDMI 與心跳；POINT / OVER 閃得分方長條 | `HW_6_pong.vhd` | `led_reg` | §10 |
| ⑩ PS：USB 鍵盤 | PS 當 USB host 讀鍵盤，寫進 [AXI](https://en.wikipedia.org/wiki/Advanced_eXtensible_Interface) GPIO（同 HW5） | `HW_6.vhd`、`bd/HW_6_ps.tcl`、`sw/usb_kbd/` | `kbd[7:0]` | §12 |

遊戲邏輯 ④⑤⑥ 和 HW5 一樣獨立成 `HW_6_game`。HW5 的遊戲只在 `frame_tick` 吃輸入，而且結果只由輸入決定（發球的隨機方向取自它自己的幀計數），本來就適合 lockstep。HW6 把它的 `frame_tick` 換成 `game_tick`、`reset` 換成開局同步的 `game_rst`、輸入換成連線湊齊的 `in_l`、`in_r`；為了多球模式，HW5 裡和球有關的電路搬到 `HW_6_ball`、例化兩次（§5.7），單球模式的行為和 HW5 完全相同。連線 ⑫ 也獨立成兩個 entity：`HW_6_serial` 只管線上的位元與封包，`HW_6_link` 管協定。這樣 `HW_6_link_tb` 可以直接拿兩個 `HW_6_link` 接在一條模擬線上測（§15.2）。

沿用的檔案只改實體名稱，電路不變：

| 新檔案 | 來源 | 改動 |
|---|---|---|
| `HW_6_timing.vhd`、`HW_6_hdmi_cfg.vhd`、`HW_6_btn.vhd` | `HW5/src/` 同名檔 | 只改名稱 |
| `HW_6_game.vhd`、`HW_6_ball.vhd` | `HW5/src/HW_5_game.vhd` | 球的電路搬到 `HW_6_ball`（不變），遊戲加多球模式的發球、計分與結束條件 |
| `HW_6_pong.vhd` | `HW5/src/HW_5_pong.vhd` | 加 ⑪⑫、中線顏色、LED；`BTNU` / `BTND`、SW2 接上；第二顆球；遊戲改吃 `game_tick` 與連線湊齊的輸入；給測試檔的 `dbg_*` port |
| `bd/HW_6_ps.tcl`、`sw/` | `HW5/` 同名檔 | 只改名稱與訊息 |

程式風格照 HW4、HW5：沒有 function，process 內沒有 variable，每個 process 只管一組暫存器；組合邏輯的判斷集中在少數幾個 process，暫存器的 process 只寫「遇到哪個判斷結果就怎麼改」。

## 3. 介面補充

Generic 與 port 見 [SPEC](../SPEC.md#3-介面)，各參數的限制同 [HW5](../../HW5/docs/implementation.md#31-球速與-generic-的限制)。Generic 都在 `HW_6_pong`，top `HW_6` 用預設值，兩塊板子相同。

- `link` 只輸出 0 或高阻抗。
- `dbg_tick`（1 bit）、`dbg_frame`（8 bit）、`dbg_gs`（70 bit）給測試檔比對兩塊板子：`game_tick`、這一拍執行的幀號、遊戲狀態（排法見 §15.3）。

## 4 ~ 7. 和 HW5 不同的地方

規則與作法見 [HW5 遊戲與畫面](../../HW5/docs/game.md)，其中 `HW_5`、`frame_tick` 在這裡是 `HW_6`、`game_tick`。不同的是：

| 物件（§4.1） | x 範圍 | y 範圍 | 顏色 | 說明 |
|---|---|---|---|---|
| 中線 | 318 ~ 322 | 8 ~ 472 | 灰 `808080`；沒連線時紅 `FF0000` | 顏色在 `frame_tick` 取 `link_up` |
| 球 | `ball_x` ~ `ball_x + 12` | `ball_y` ~ `ball_y + 12` | 白 | `ball_on(0)`：SERVE，或 PLAY 中還在場上 |
| 第二顆球 | `ball2_x` ~ `ball2_x + 12` | `ball2_y` ~ `ball2_y + 12` | 白 | `ball_on(1)`：多球模式，PLAY 中還在場上或等著發出 |

![擊球判定](hit_zone.png)

- **球拍**（§5.1）：左球拍是左方板的玩家，右球拍是右方板的玩家，兩塊都用 `HW_6_link` 湊齊的同一組輸入。沒連線時湊不齊，遊戲與球拍都停住。
- **發球**（§5.2）：發球鍵和上下鍵一樣延遲 `LINK_INPUT_DELAY`（2）幀生效，兩塊在同一幀看到。
- **球速**（§5.2、§5.6）：`spd` 取左方板送來的 SW3，只在發球時取樣，對打中撥動從下一次發球才生效。

遊戲的 `reset` 換成 `game_rst`（開局同步中）。沒連線時整局停在原地，連線恢復後接著玩。

### 5.7 多球模式

左方板子的 SW2 撥上時是多球模式。和 SW3 一樣只在發球的那一幀取樣（經連線送到兩塊板子，§13.5），對打中撥動從下一次發球才生效。

- **半場發球**：發球方按下時球 0 照常發出；球 1 留在發球方的擊球面上、跟著他的球拍移動（畫面上看得到），等球 0 的中心越過中線（左方發球時 `ball_x ≥ 314`、右方發球時 `ball_x ≤ 314`，314 = 320 − 6）的下一個 `frame_tick` 才發出。所以兩顆球之間固定差半個球場（約 270 像素）：第一顆到接球方球拍時，第二顆剛好在中線附近，接球方一顆一顆接，反應時間不受球速影響（慢速約 1.1 s、快速約 0.75 s）。球 1 也往對方飛，水平速度和球 0 相同（發球時 SW3 選的），垂直速度取它發出那一幀的 `SERVE_VY(frame_cnt mod 4)` 的相反號。等待時就算發球方得分（`server` 換人），球 1 仍然從原本發球方的球拍發出。球 0 一定先過中線才可能出界，保險起見球 0 不在場上時球 1 也立刻發出。SERVE 中兩顆疊在一起，只畫球 0。
- **移動**：兩顆球各自移動、撞牆、擊球、加速（各有自己的 `spd`、`hits`、`vy`、方向），規則和 §5.3 ~ §5.6 相同。兩顆球之間不碰撞，重疊時就畫在一起。
- **計分**：每顆球出界，對方就得 1 分（分數不超過 `WIN_SCORE`），**那顆球消失，其他球繼續打**，不進入 POINT。
- **這一球結束**（進入 POINT）：場上沒有球了（還沒發出的球 1 也算在場上），或有人到了勝分（剩下的球、還沒發出的球 1 一起收掉）。
- **下一球的發球方**：到勝分的一方；否則是最後得分的一方（兩顆在同一幀出界、得分方不同時，以球 1 為準）。
- 單球模式（SW2 撥下）只有球 0 出發，行為和 HW5 完全相同。

| | 單球（SW2 撥下） | 多球（SW2 撥上） |
|---|---|---|
| 發球 | 1 顆 | 2 顆，第一顆過中線才發第二顆、垂直方向相反 |
| 出界 | 對方得 1 分，進入 POINT | 對方得 1 分；還有球就繼續打 |
| 進入 POINT | 出界時 | 全部出界，或有人到勝分 |

## 11. 按鍵、按鈕與開關（③⑪）

### 11.2 PL 端的輸入處理

- **鍵盤**：`kbd[7:0]` 經兩級同步成 `kbd_s`；D（bit 2）、←（bit 5）再存一拍取上升緣當發球脈衝。上下鍵（bit 0、1、3、4）直接用電位。USB 報告已經是乾淨的按下 / 放開，不需要去彈跳。
- **按鈕**：BTNL、BTNR、BTNU、BTND 都經 `HW_6_btn`（沿用 `HW_4_btn`：極性、兩級同步、`DEBOUNCE_CYCLES` 去彈跳）；BTNL、BTNR 用按下脈衝 `press`，BTNU、BTND 用按住電位 `held`。
- **本板玩家**（⑪）：

  | 訊號 | 來源 | 電路 |
  |---|---|---|
  | `loc_up` | W 或 ↑ 或 BTNU | `kbd_s(0) or kbd_s(3) or held_u` |
  | `loc_dn` | S 或 ↓ 或 BTND | `kbd_s(1) or kbd_s(4) or held_d` |
  | `loc_press` | BTNL、BTNR 的按下脈衝，或 D、← 的上升緣 | |

  `loc_*` 和 SW2、SW3 交給 `HW_6_link`：它記下來、送給對方，湊齊後在 `game_tick` 那一拍從 `in_l`、`in_r` 送進 `HW_6_game`（自己是左方就放在 `in_l`，右方就放在 `in_r`）。
- **SW0、SW1、SW2、SW3、SW7**：兩級同步後分別成為 `sw_link_s`、`side`、`sw_multi_s`、`sw_speed_s`、`sw_diag_s`。

### 11.3 單機預覽

還沒連上對方時（`game_rst = 1`，§13.6）兩塊的遊戲都停在 reset，畫面上什麼都不會動，看起來像鍵盤壞了（上板時真的被這樣誤會過）。所以這段時間本板的球拍照樣跟著本板的上／下鍵動，只改**畫面**：

`solo_y` 在 `game_rst` = 0 或按 BTNC 時回到 192；否則每個 `frame_tick` 依 `loc_up` / `loc_dn` 移動 `PADDLE_SPEED`，夾在 8 ~ 376（同 §5.1）。

| 畫面上的 | `game_rst` = 1 且條件成立 | 否則 |
|---|---|---|
| 左球拍 | 本板是左方：`solo_y` | 遊戲的 `pad_l_y` |
| 右球拍 | 本板是右方：`solo_y` | 遊戲的 `pad_r_y` |
| 球 0 的 y | 本板是左方：`solo_y` + 42（開局由左方發球，球黏在左球拍上） | 遊戲的 `ball_y` |

- 遊戲狀態（`HW_6_game`）、`dbg_gs`、線上傳的輸入都不受影響，所以 lockstep 不會因此不同步。
- 連上之後 `game_rst = 0`，畫面換回遊戲的座標，兩塊從開局（球拍 192）開始；預覽時的位置不帶進遊戲。
- 中線仍是紅的，表示還沒連線；發球鍵沒作用。
- `game_rst` 只在 `frame_tick` 改變（§13.6），`solo_y` 也只在 `frame_tick` 改變，畫面不會撕裂。

## 14. Reset 行為

`reset = '1'` 時：

- 遊戲：`state = SERVE`、`server = '1'`（左發）、`score_l = score_r = 0`、`pad_l_y = pad_r_y = PAD_Y_INIT`（192）、`ball_x = HIT_L_X`（44）、`ball_y = PAD_Y_INIT + 42`（234）、`to_left = '0'`、`spd = VX_SLOW`、`vy = 0`、`hits = 0`、`req_l = req_r = '0'`，所有計數器歸零，`blink_on = '1'`。
- 視訊與 HDMI：同 HW3（計數器歸零，ADV7511 設定從頭開始）。
- 按鈕介面的 `stable`、`kbd` 的同步暫存器清為 0。BTNC 只重設 PL，PS 程式與 USB 鍵盤不受影響。
- 連線：放開線、`link_up = 0`，`fault`、`conflict` 清除，回到開局同步（SYNC、heard = 0），從探測重新開始。BTNC 只 reset 自己這一塊，但另一塊會收到 heard = 0 的同步封包，兩塊一起重新開局（§13.6）。

## 15. 驗證計畫

只用 Vivado xsim 2018.3 模擬（`.\Manage-FPGA.ps1 create HW6` 後在 Vivado 按 Run Simulation），不另外支援 GHDL。三個測試檔都以 VHDL 2008 編譯，結束時印出 PASS / FAIL。

**xsim 2018.3 的限制**：external name 遇到同一個 entity 例化兩次時，一律指到**第一個** instance（用一個小測試確認過：兩個計數器只有第一個在數，三個 alias 讀到的都是第一個的值）。所以兩個 instance 的測試檔不用 external name 讀第二個 instance，改看 port（`HW_6_pong` 為此多了 `dbg_*` port）與線上的波形。

### 15.1 `HW_6_game_tb`（遊戲邏輯）

從 HW5 的 `HW_5_game_tb` 擴充：每 4 個 clk 送一個 `frame_tick`，參考模型逐幀比對，定向測試加上 30000 幀的自動對打。參考模型改成兩顆球（§5.7），比對兩顆球的位置與 `ball_on`；球 0 的 `spd`、`vy`、方向用 external name 讀（`u_b0` 是第一個 `HW_6_ball`）。自動對打中 SW2 隨機切換，兩支球拍各自追「往自己這邊飛、最近的那顆球」。除了 HW5 的統計，還要求這些情況都發生過：

| 統計 | 要求 |
|---|---|
| 多球發球、第二顆在半場發出、兩顆都在場上時擊球 | 至少一次 |
| 一顆出界、這一球繼續打 | 至少一次 |
| 到勝分時場上還有球（被收掉） | 至少一次 |

### 15.2 `HW_6_link_tb`（連線協定）

兩個 `HW_6_link`（a = 左方、b = 右方）接在同一條模擬線上（有人拉低就是 0，否則 1），`BIT_CYCLES = 40`、幀週期 8000 / 8111 clk（差 1.4 %，比實際的振盪器誤差大很多，讓 lockstep 常常要停下來等）。測試檔可以剪斷線、注入 3 個 clk 的低電位雜訊、把線一直拉低、或用「推挽高電位」頂住整條線。

lockstep 的核心檢查：兩塊每執行一幀，測試檔記下那一幀送進遊戲的左右方輸入；同一局裡兩邊的紀錄必須**逐幀完全相同**。

| 項目 | 檢查方式 |
|---|---|
| 0. 兩塊 SW0 撥下 | 兩板已開機且接線，兩邊都沒有探測封包 |
| 1. 對方不在 | 剪斷：每塊 32 幀只探測 8 次；遊戲不跑；都沒連線 |
| 2. 接上 | 開局同步，兩塊各開始一局、都在跑；紀錄相同 |
| 3. 輸入 | b 按住上、a 按住下、a 的 SW3 與 SW2、兩邊各按 5 次發球：兩邊的紀錄都看得到（發球剛好各 5 次）而且相同 |
| 4. 雜訊 | 12 次 3 clk 的雜訊：連線不斷、不重新開局、紀錄相同 |
| 5. 斷線 | 剪斷後兩邊都停住（最多多跑 5 幀）、回到探測；接回來接著跑同一局，紀錄相同 |
| 6. 一邊 BTNC | 只 reset b：兩塊都重新開局一次；新的一局紀錄相同 |
| 7. 線被拉低 | 誰都不送、不連線；放開後恢復 |
| 8. 對面推高電位 | 兩塊都 `fault`，拉低不超過 `SETTLE + 4` 拍，之後再也不拉；BTNC 之前保持；reset 後恢復 |
| 9. 撥成同一方 | 至少一塊 `conflict`，遊戲不跑；撥回來後重新連上，紀錄相同 |
| 10. 傳送時關閉 SW0 | 傳送中的板立即放開線，忽略對方探測；重新啟用後兩板都開新局，紀錄相同 |
| 全程 | `frame_no` 等於這一局執行過的幀數 |

### 15.3 `HW_6_tb`（兩塊板子對打）

例化兩個 `HW_6_pong`：`ab`（左方，排在第一個，external name 讀它）與 `bb`（右方），`link` 接在同一條線上（`'H'` 上拉），`PIX_DIV = 2`，連線用預設的 50 kbps（只把 `LINK_PROBE_FRAMES` 縮成 2），右方板晚約 60 ms 開機（先測單機預覽）。`dbg_gs` 的排法：`ball_x`（9 .. 0）、`ball_y`（18 .. 10）、`pad_l_y`（27 .. 19）、`pad_r_y`（36 .. 28）、`score_l`（40 .. 37）、`score_r`（44 .. 41）、`phase`（46 .. 45）、`server`（47）、`blink_on`（48）、`ball2_x`（58 .. 49）、`ball2_y`（67 .. 59）、`ball_on`（69 .. 68）。

| 項目 | 檢查方式 |
|---|---|
| 連線前 | 左方板畫 reset 後的畫面，中線紅色 |
| 單機預覽 | 右方板還沒開機時，左方板按住 S 4 幀：畫面上的左球拍往下 18 ~ 30、球跟著（`ball_y = pad_l_y + 42`），整個畫面仍等於參考畫面；遊戲的 `pad_l_y`、`ball_y` 不變、沒有執行任何一幀；連上之後畫面回到 192 |
| 連線 | 兩塊 LD4 亮、只有左方板 LD3 亮、LD5 不亮；各開始一局 |
| 同一局 | 從 `dbg_*` 記下兩塊每執行一幀後的遊戲狀態，同一局同一幀必須完全相同（全程） |
| 按鍵 | 右方板按住 W → 右球拍往上、放開就停；左方板按住 S → 左球拍往下。按下、放開後都等 12 幀才檢查：兩塊的執行幀最多差 2 × `INPUT_DELAY` + 1 = 5 幀，再加輸入延遲 2 幀 |
| 多球發球 | 左方板 SW2 撥上、按 BTNL → 兩塊都進入 PLAY；球 0 先出去、球 1 還在左球拍上；從逐幀紀錄確認球 1 正好在球 0 過中線（x ≥ 314）的下一幀發出，跟在球 0 後面。測試檔把 `VX_FAST`、`VX_MAX` 設成 32，球幾幀就過中線 |
| 一邊 BTNC | 右方板按 BTNC → 兩塊一起開第二局，回到 SERVE、0 : 0 |
| 畫面 | 左方板每一幀的每個像素 = 依 §4 畫的參考畫面；4:2:2；HDMI 輸出級；遊戲狀態只在 `y ≥ 480` 時改變（同 HW5） |
| 線上的封包 | 標頭、停止位元、CRC 全部正確（解碼也是閒置 10 個位元才開始等起始位元；送的一方正好被 reset、送到一半的那一包不算） |
| ADV7511、同步時序、LED | 同 HW5（在左方板上檢查） |
| 連線診斷 | 左方板 SW7 撥上 3 幀：LD1（自己在送）、LD2（收到正確封包）、LD3 亮，LD4（壞封包）、LD5 不亮；碰撞（LD6）是正常的仲裁，不檢查 |

畫面另存成 [PPM](https://en.wikipedia.org/wiki/Netpbm)（`frame_wait.ppm`、`frame_solo.ppm`、`frame_link.ppm`、`frame_play.ppm`）。

## 16. 腳位約束與實作結果

腳位見 [SPEC §16](../SPEC.md#16-腳位ego-xz7)。按鈕、開關、LED 取自 Vivado board file（`EGO-XZ7/1.1/part0_pins.xml`），HDMI 取自 `HW3/constraints/HW_3.xdc`（《EGO-XZ7 硬體手冊》V1.2 表 14）。

HDMI 的資料、同步與像素時脈暫存器放進 IOB（`IOB TRUE`）；按鈕、開關、LED、HDMI 都設 `set_false_path`，理由同 HW3；`link` 也設 `set_false_path`（對方的時脈，輸入先過兩級同步，一個位元 20 µs）。PS 的 DDR 與 MIO（USB0、UART1、SD0、MIO 46 …）由 PS7 IP 決定，不在 xdc 指定。

實作結果（Vivado 2018.3，place & route 後，含 PS 的 AXI GPIO 與 interconnect）：1981 LUT、1462 FF（HW5 是 1193、862，多出來的是 ⑫ 連線、第二顆球、單機預覽與連線診斷），沒有用 DSP、BRAM；100 MHz 下 WNS +0.67 ns、WHS +0.08 ns（2026-12-09 的報告），沒有 latch，沒有 critical warning。`link` 實作成 AB1 的雙向 IO（LVCMOS33、PULLUP）。

加上第二顆球之後，HW5 就最緊的擊球判定（`ball_y` → 撞牆後的 `ny` → 與球拍比較 → `hit` → 球的暫存器致能）變成 15 級邏輯、WNS −0.34 ns。這段組合邏輯的輸入（球與球拍的暫存器）只在 `frame_tick` 改變，所以 `HW_6_ball` 把判定結果（`nx`、`ny`、撞牆後的 `vy`、是否穿過擊球面、是否重疊、是否出界、`zone`、加速後的 `spd`）每拍存進 `r_*` 暫存器，下一個 `frame_tick` 才用：一幀有上百萬拍，結果早就穩定，行為完全不變（`HW_6_game_tb` 的比對與統計數字和改之前完全相同）。現在最差的路徑是 `ball_y` → `r_zone`，13 級邏輯。

## 17. 可以調整的地方

| 項目 | 目前規格 | 說明 |
|---|---|---|
| 連線速度 | JA2-18 互接、JA2-20 GND 互接，50 kbps | [杜邦線](https://en.wikipedia.org/wiki/Jump_wire)很長（> 1 m）或環境雜訊大時，可以把 `LINK_BIT_CYCLES` 調大 |
| 外接上拉 | 只用 [FPGA](https://zh.wikipedia.org/zh-tw/現場可程式化邏輯閘陣列) 內部[上拉](https://zh.wikipedia.org/zh-tw/上拉電阻) | 上升時間不夠時，在線上加一顆 4.7 kΩ 到其中一塊的 JA2 第 1 腳（+3.3V）；不能接 +5V |
| 保護電阻 | 沒有 | 擔心對面燒錯設計時，線上串一顆 330 Ω ~ 1 kΩ：推挽對拉的電流限在 10 mA 以下，對 50 kbps 沒影響 |
| 輸入延遲 | 2 幀（約 34 ms） | 線很乾淨時可以試 1 幀；掉包多時調 3 |
| 斷線中 | 兩邊遊戲停住等對方 | 也可以改成斷太久就重新開局 |
| USB 鍵盤 | 同 HW5 | 已上板確認：鍵盤（`0461:0010`，low speed）接在 GL850A 的 port 3，列舉成功、↑ ↓ ← → 都讀得到 |
| 球拍手感、加速、勝分、顏色 | 同 HW5 | 依手感調 `PADDLE_SPEED`、`SPEEDUP_HITS`、`VX_MAX`、`WIN_SCORE` |
