# HW6 實作與驗證細節

和 HW5 不同的地方：多球模式、單機預覽、輸入處理、測試項目與實作結果。需求與驗收見 [SPEC](../SPEC.md)，章節編號和它一致。

## 1. 目標

把 HW5 的 [HDMI](https://zh.wikipedia.org/zh-tw/HDMI) 乒乓球拆到**兩塊 EGO-XZ7** 上，兩個人各用一塊板子、各看自己的螢幕、各接自己的 USB 鍵盤對打。
兩塊板子之間只接**一條訊號線加一條地線**（JA2 第 18 腳互接、第 20 腳 GND 互接，§13.1）。

- **兩塊地位相同，不分主從**：燒同一份 bitstream，**兩塊都跑完整的遊戲**。SW1 只決定自己是哪一方的玩家：
  撥上是左方（橘色球拍）、撥下是右方（青色球拍）。
- 兩塊板子的 SW0 都撥上才會建立連線。撥下會停用本板收發並回到單機預覽；撥回後重新開局（§13.6）。
- 線上只傳**自己這一方的輸入**（上、下、發球、SW2、SW3），不傳球的位置或比分。兩塊板子每一幀都用完全相同的
  左右方輸入、從同一個起點推進同一份遊戲邏輯（[lockstep](https://en.wikipedia.org/wiki/Netcode#Delay-based)，§13.5），所以兩邊算出來的球、球拍、比分永遠一樣。
- 每塊板子只有一個玩家：鍵盤 **W / S 或 ↑ / ↓** 上下、**D 或 ←** 發球；沒接鍵盤時 **BTNU / BTND** 上下、
  **BTNL / BTNR** 發球。按鍵延遲 2 幀（約 34 ms）生效，兩塊板子同時看到。
- **確認之前不拉線**（§13.3）：
  - 腳位是[開汲極](https://zh.wikipedia.org/zh-tw/集電極開路)，只會拉低或放開，從不輸出高電位，高電位靠兩邊的內部[上拉](https://zh.wikipedia.org/zh-tw/上拉電阻)，兩塊板子同時送也不會短路；
  - 還沒聽到對方時，約 134 ms 才探測一次；聽到對方之後才每幀送；
  - 拉線前線要先閒置；拉低後線還是高電位（對面有東西在推高電位）就立刻放開並鎖住。
- **多球模式**：左方板子的 SW2 撥上時，第一顆球過了中線才發第二顆（半場發球）；每顆出界都得分，全部出界才結束這一球（§5.7）。
- 開局同步：兩塊都聽到對方之後才一起從第 0 幀開始；任何一塊按 BTNC，兩塊一起重新開局（§13.6）。
- 斷線時兩邊的遊戲停在原地等對方、中線變紅；接回來接著玩。連線時中線是灰色，LD4 亮。
- 遊戲規則、畫面、HDMI、USB 鍵盤都和 HW5 相同（§4 ~ §9、§12）。

畫面不使用 [framebuffer](https://zh.wikipedia.org/zh-tw/幀緩衝器)：和 HW3 的基本模式一樣，每個像素直接拿座標比對球、球拍、牆、中線與數字這些矩形。
遊戲狀態只在每幀的[垂直遮沒](https://zh.wikipedia.org/zh-tw/垂直空白間隙)期間更新一次，整幀畫面看到的位置都相同，不會撕裂。兩塊板子的時脈各自獨立，
所以兩個螢幕的掃描不同步，但同一幀號的畫面完全相同。

- 目標板：e-elements EGO-XZ7 × 2（`xc7z020clg484-1`，100 MHz），腳位見 `constraints/HW_6.xdc`
- 語言：[VHDL](https://zh.wikipedia.org/zh-tw/VHDL)（`ieee.numeric_std`）；設計為 VHDL-93，測試檔需以 VHDL 2008 編譯
- Top 模組：`HW_6`（PS block design + PL 部分 `HW_6_pong`），測試檔：`HW_6_tb`（兩塊板子對打）、
  `HW_6_link_tb`（連線協定）、`HW_6_game_tb`（遊戲邏輯，同 HW5）
- PL 單一時脈域（100 MHz），像素以時脈致能 `pix_ce` 推進，遊戲以 `game_tick` 推進，不產生衍生時脈；
  連線的輸入先過兩級同步
- PS 程式：C，SDK 2018.3 裸機（standalone），和 HW5 相同
- 沿用：HW5 的遊戲邏輯、畫面合成、HDMI 輸出級、USB 鍵盤（PS 與 block design）

## 2. 架構

![HW6 架構圖](architecture.png)

兩塊板子的 PL 完全一樣：上排是視訊路徑，時序產生器掃出座標，畫面合成逐像素判斷要畫什麼顏色，再經 HDMI 輸出級送給
ADV7511。下排是本板玩家的輸入、連線與遊戲邏輯：本板玩家的輸入交給 `HW_6_link`，它把輸入記下、和另一塊板子交換，
等這一幀左右方的輸入都到了，才在 `frame_tick` 發出 `game_tick` 並把兩方的輸入送進 `HW_6_game`。遊戲的輸出直接給畫面合成。

| 編號 | 功能 | 檔案 | 主要訊號 | 章節 |
|---|---|---|---|---|
| ① 像素致能 | 每 `PIX_DIV` 個 clk 一拍 | `HW_6_pong.vhd` | `div_cnt`、`pix_ce` | §9 |
| ② 視訊時序 | 640×480@60 計數器，輸出對齊的座標與同步；`frame_start` 與 `pix_ce` 取 AND 成 `frame_tick`，標出每幀的遮沒開始 | `HW_6_timing.vhd`、`HW_6_pong.vhd` | `x`、`y`、`de`、`hs`、`vs`、`frame_tick` | §7.1、§9 |
| ③ 鍵盤、按鈕 ×4、SW0 ~ SW3、SW7 | `kbd` 兩級同步、發球鍵取上升緣；按鈕[去彈跳](https://en.wikipedia.org/wiki/Switch#Contact_bounce)；開關兩級同步 | `HW_6_pong.vhd`、`HW_6_btn.vhd` | `kbd_s`、`press_l/r`、`held_u/d`、`sw_link_s`、`sw_speed_s`、`sw_multi_s`、`side` | §11 |
| ⑪ 本板玩家 | 兩組鍵與四顆按鈕 OR 成本板玩家的上、下、發球 | `HW_6_pong.vhd` | `loc_up`、`loc_dn`、`loc_press` | §11 |
| ⑫ 板對板連線 | lockstep：記下本板輸入、交換、湊齊兩方輸入才執行一幀；開局同步；單線收發（開汲極、[CRC](https://zh.wikipedia.org/zh-tw/循環冗餘校驗)、碰撞與推高偵測） | `HW_6_link.vhd`、`HW_6_serial.vhd` | `game_tick`、`game_rst`、`in_l`、`in_r`、`link_up`、`link` | §13 |
| ④ 遊戲 [FSM](https://zh.wikipedia.org/zh-tw/有限狀態機) | SERVE / PLAY / POINT / OVER（同 HW5）；兩塊都跑 | `HW_6_game.vhd` | `state`、`server` | §6、§7 |
| ⑤ 球與球拍 | 每幀移動球拍與球，判斷撞牆、擊球、失分；兩顆球各一個 `HW_6_ball` | `HW_6_game.vhd`、`HW_6_ball.vhd` | `pad_l_y`、`pad_r_y`、`ball_x`、`ball2_x`、`ball_on` | §5、§7 |
| ⑥ 計分與閃爍 | 失分方的對手加 1 分；POINT / OVER 時 1 Hz 閃爍 | `HW_6_game.vhd` | `score_l`、`score_r`、`blink_on` | §5.6、§10 |
| ⑦ 畫面合成 | 兩級管線：先算每個物件是否蓋到這個像素，再依優先順序選顏色 | `HW_6_pong.vhd` | `hit_*`、`stream_rgb` | §4、§8 |
| ⑧ HDMI 輸出級 | RGB → [YCbCr](https://zh.wikipedia.org/zh-tw/YCbCr) [4:2:2](https://zh.wikipedia.org/zh-tw/色度抽樣)、IOB 暫存器、像素時脈；[I2C](https://zh.wikipedia.org/zh-tw/I²C) 設定 ADV7511 | `HW_6_pong.vhd`、`HW_6_hdmi_cfg.vhd` | `hd_reg`、`hclk_reg`、`hdmi_ok` | §9 |
| ⑨ LED | 左右方、連線、錯誤、鍵盤、HDMI 與心跳；POINT / OVER 閃得分方長條 | `HW_6_pong.vhd` | `led_reg` | §10 |
| ⑩ PS：USB 鍵盤 | PS 當 USB host 讀鍵盤，寫進 [AXI](https://en.wikipedia.org/wiki/Advanced_eXtensible_Interface) GPIO（同 HW5） | `HW_6.vhd`、`bd/HW_6_ps.tcl`、`sw/usb_kbd/` | `kbd[7:0]` | §12 |

遊戲邏輯 ④⑤⑥ 和 HW5 一樣獨立成 `HW_6_game`。HW5 的遊戲只在 `frame_tick` 吃輸入，而且結果只由輸入決定
（發球的隨機方向取自它自己的幀計數），本來就適合 lockstep。HW6 把它的 `frame_tick` 換成 `game_tick`、`reset` 換成
開局同步的 `game_rst`、輸入換成連線湊齊的 `in_l`、`in_r`；為了多球模式，HW5 裡和球有關的電路搬到 `HW_6_ball`、
例化兩次（§5.7），單球模式的行為和 HW5 完全相同。連線 ⑫ 也獨立成兩個 entity：`HW_6_serial` 只管線上的位元與
封包，`HW_6_link` 管協定。這樣 `HW_6_link_tb` 可以直接拿兩個 `HW_6_link` 接在一條模擬線上測（§15.2）。

沿用的檔案只改實體名稱，電路不變：

| 新檔案 | 來源 | 改動 |
|---|---|---|
| `HW_6_timing.vhd`、`HW_6_hdmi_cfg.vhd`、`HW_6_btn.vhd` | `HW5/src/` 同名檔 | 只改名稱 |
| `HW_6_game.vhd`、`HW_6_ball.vhd` | `HW5/src/HW_5_game.vhd` | 球的電路搬到 `HW_6_ball`（不變），遊戲加多球模式的發球、計分與結束條件 |
| `HW_6_pong.vhd` | `HW5/src/HW_5_pong.vhd` | 加 ⑪⑫、中線顏色、LED；`BTNU` / `BTND`、SW2 接上；第二顆球；遊戲改吃 `game_tick` 與連線湊齊的輸入；給測試檔的 `dbg_*` port |
| `bd/HW_6_ps.tcl`、`sw/` | `HW5/` 同名檔 | 只改名稱與訊息 |

程式風格照 HW4、HW5：沒有 function，process 內沒有 variable，每個 process 只管一組暫存器；組合邏輯的判斷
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
| `VX_SLOW` | positive | 4 | SW3 撥下：發球時的水平速度（像素／幀） |
| `VX_FAST` | positive | 6 | SW3 撥上：發球時的水平速度 |
| `VX_STEP` | positive | 2 | 每次加速增加的水平速度 |
| `VX_MAX` | positive | 12 | 水平速度上限 |
| `SPEEDUP_HITS` | positive | 2 | 每回擊幾次加速一階 |
| `WIN_SCORE` | positive | 5 | 勝分，範圍 1 ~ 8（LED 長條最多 8 顆） |
| `BLINK_HALF_FRAMES` | positive | 30 | 閃爍半週期（幀）；30 幀 ≈ 0.5 s，即約 1 Hz |
| `SCORE_SHOW_FRAMES` | positive | 120 | POINT 狀態的長度（幀）；120 幀 ≈ 2 s，閃 2 次 |
| `BTN_ACTIVE_LOW`、`LED_ACTIVE_LOW` | boolean | false | 按鈕／LED 極性 |
| `LINK_BIT_CYCLES` | positive | 2000 | 連線一個位元的 clk 數：50 kbps（§13.2） |
| `LINK_SETTLE` | positive | 200 | 拉低後 2 µs 內線一定要讀到 0，否則當成對面推高電位（§13.3） |
| `LINK_PROBE_FRAMES` | positive | 8 | 沒聽到對方時，每 8 幀（約 134 ms）探測一次 |
| `LINK_LOST_FRAMES` | positive | 30 | 30 幀（約 0.5 s）沒收到對方的封包就算斷線（回到探測） |
| `LINK_INPUT_DELAY` | positive | 2 | 本板輸入延遲幾幀才生效，讓對方來得及收到（1 ~ 3，§13.5） |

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

Generic 都在 `HW_6_pong`；top `HW_6` 用預設值，兩塊板子相同。`HW_6` 的 port 是下表加上 PS 的 DDR、MIO（`DDR_*`、
`FIXED_IO_*`，由 PS7 IP 決定）；`HW_6_pong` 的 port 是下表加上 `kbd`。

| 名稱 | 方向 | 寬度 | 說明 |
|---|---|---|---|
| `clk` | in | 1 | 100 MHz 系統時脈 |
| `reset` | in | 1 | 同步 reset，高電位有效（BTNC） |
| `btn_l`、`btn_r` | in | 1 | 本板玩家發球（BTNL、BTNR，和鍵盤 D、← 相同） |
| `btn_u`、`btn_d` | in | 1 | 本板玩家的球拍往上、往下（BTNU、BTND，按住，和 W / ↑、S / ↓ 相同） |
| `sw_link` | in | 1 | 撥上啟用本板通訊、撥下停止收發（SW0） |
| `sw_speed` | in | 1 | 起始球速：撥下慢速、撥上快速，發球時取樣（SW3，用左方的） |
| `sw_side` | in | 1 | 撥上左方玩家、撥下右方玩家（SW1） |
| `sw_multi` | in | 1 | 多球模式：撥上兩顆球，發球時取樣（SW2，用左方的） |
| `sw_diag` | in | 1 | 撥上時 LED 顯示連線診斷（SW7，§10.4）；預設 `'0'` |
| `link` | inout | 1 | 板對板連線，開汲極：只輸出 0 或高阻抗（§13） |
| `hdmi_clk` | out | 1 | ADV7511 像素時脈（25 MHz，上升緣取樣） |
| `hdmi_d` | out | 24 | ADV7511 D23..D0：D23..16 = Cb / Cr、D15..8 = Y、D7..0 = 0 |
| `hdmi_hs`、`hdmi_vs` | out | 1 | 同步，極性依 `SYNC_ACTIVE_LOW` |
| `hdmi_scl` | out | 1 | ADV7511 設定用 I2C 時脈，開汲極 |
| `hdmi_sda` | inout | 1 | ADV7511 設定用 I2C 資料，開汲極 |
| `led` | out | 8 | 狀態與分數長條，見 §10 |
| `kbd`（只在 `HW_6_pong`） | in | 8 | PS 寫的按鍵狀態，見 §12.3 |
| `dbg_tick`、`dbg_frame`、`dbg_gs`（只在 `HW_6_pong`） | out | 1、8、70 | 給測試檔比對兩塊板子：`game_tick`、這一拍執行的幀號、遊戲狀態（排法見 §15.3）；top 不接 |

四顆方向按鈕都控制本板玩家（§11）。

### 4 ~ 7 和 HW5 不同的地方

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

### 5.7 多球模式

左方板子的 SW2 撥上時是多球模式。和 SW3 一樣只在發球的那一幀取樣（經連線送到兩塊板子，§13.5），對打中撥動從下一次發球才生效。

- **半場發球**：發球方按下時球 0 照常發出；球 1 留在發球方的擊球面上、跟著他的球拍移動（畫面上看得到），
  等球 0 的中心越過中線（左方發球時 `ball_x ≥ 314`、右方發球時 `ball_x ≤ 314`，314 = 320 − 6）的下一個 `frame_tick`
  才發出。所以兩顆球之間固定差半個球場（約 270 像素）：第一顆到接球方球拍時，第二顆剛好在中線附近，接球方一顆
  一顆接，反應時間不受球速影響（慢速約 1.1 s、快速約 0.75 s）。球 1 也往對方飛，水平速度和球 0 相同（發球時 SW3 選的），
  垂直速度取它發出那一幀的 `SERVE_VY(frame_cnt mod 4)` 的相反號。等待時就算發球方得分（`server` 換人），球 1 仍然從
  原本發球方的球拍發出。球 0 一定先過中線才可能出界，保險起見球 0 不在場上時球 1 也立刻發出。SERVE 中兩顆疊在一起，只畫球 0。
- **移動**：兩顆球各自移動、撞牆、擊球、加速（各有自己的 `spd`、`hits`、`vy`、方向），規則和 §5.3 ~ §5.6 相同。
  兩顆球之間不碰撞，重疊時就畫在一起。
- **計分**：每顆球出界，對方就得 1 分（分數不超過 `WIN_SCORE`），**那顆球消失，其他球繼續打**，不進入 POINT。
- **這一球結束**（進入 POINT）：場上沒有球了（還沒發出的球 1 也算在場上），或有人到了勝分（剩下的球、
  還沒發出的球 1 一起收掉）。
- **下一球的發球方**：到勝分的一方；否則是最後得分的一方（兩顆在同一幀出界、得分方不同時，以球 1 為準）。
- 單球模式（SW2 撥下）只有球 0 出發，行為和 HW5 完全相同。

| | 單球（SW2 撥下） | 多球（SW2 撥上） |
|---|---|---|
| 發球 | 1 顆 | 2 顆，第一顆過中線才發第二顆、垂直方向相反 |
| 出界 | 對方得 1 分，進入 POINT | 對方得 1 分；還有球就繼續打 |
| 進入 POINT | 出界時 | 全部出界，或有人到勝分 |

## 6. 狀態機

狀態機和 HW5 完全相同，兩塊板子都跑。HW5 的 `frame_tick` 換成 `game_tick`（`frame_tick` 且這一幀兩方的輸入都到了），
`reset` 換成 `game_rst`（開局同步中）：沒連線時整局停在原地，連線恢復後接著玩。

![HW6 狀態機](fsm.png)

| 狀態 | 畫面 | LED | 有效輸入 | 離開條件 |
|---|---|---|---|---|
| `SERVE` | 球黏在發球方球拍上 | HDMI 狀態、心跳 | 發球方按下 | 發球方按下 → `PLAY` |
| `PLAY` | 球移動、撞牆、擊球 | HDMI 狀態、心跳 | 兩支球拍 | 失分 → `POINT` |
| `POINT` | 不畫球；得分方數字 1 Hz 閃 | 得分方長條 1 Hz 閃 | 無（球拍照常移動） | `wait_cnt` 滿 `SCORE_SHOW_FRAMES` → `OVER` 或 `SERVE` |
| `OVER` | 不畫球；勝方數字 1 Hz 閃 | 勝方長條 1 Hz 閃 | 任一按下 | 按下 → `SERVE`，比分歸零 |

和 HW4 的差別：

| | HW4 | HW5、HW6 |
|---|---|---|
| 時間單位 | 1 ms 節拍 `tick_1ms` | 幀節拍 `frame_tick`（約 16.8 ms） |
| PLAY 的按鍵 | 判定窗內按下才回擊，早按判輸 | 鍵盤上下鍵只控制球拍，擊球由位置判定，沒有早按 |
| 失分 | 早按或出界 | 球越過畫面左右邊 |
| 球速 | 一球之內固定 | 每回擊 `SPEEDUP_HITS` 次加速 |

## 10. LED（⑨）


### 10.1 SERVE、PLAY

| LED | 意義 |
|---|---|
| LD0 | 本板 SW0（亮 = 啟用通訊） |
| LD1 | USB 鍵盤已列舉完成（`kbd(6)`） |
| LD2 | PS 程式心跳，每 250 ms 翻轉（`kbd(7)`）；不閃表示 PS 沒在跑 |
| LD3 | 這塊是左方（SW1 撥上） |
| LD4 | 板對板已連線（`link_up`） |
| LD5 | 連線錯誤：兩塊撥成同一方（`conflict`，撥回來就清掉），或線被其他裝置推高（`fault`，按 BTNC 或重開 SW0 清除） |
| LD6 | ADV7511 設定成功（`hdmi_ok`，最近一輪 I2C 全部收到 [ACK](https://zh.wikipedia.org/zh-tw/確認訊息)） |
| LD7 | 心跳，本板的幀計數第 5 位，每 32 幀切換（約 0.93 Hz），沒接螢幕也能確認時序在跑 |

### 10.2 POINT、OVER

照 HW4 §6：得分方（OVER 為勝方）的長條，與 `blink_on` 取 AND。左方從 LD7 往右亮、右方從 LD0 往左亮，
亮幾顆就是幾分，查表 `BAR_L(0 .. 8)`、`BAR_R(0 .. 8)`。兩塊板子看的是同一個狀態，所以兩邊的長條同步閃。

### 10.3 閃爍

照 HW4 §6.2，單位改成幀：`blink_cnt` 每個 `frame_tick` 加 1，到 `BLINK_HALF_FRAMES − 1` 歸零並翻轉
`blink_on`；SERVE、PLAY 中 `blink_cnt = 0`、`blink_on = '1'`，進入 POINT 一定從「亮」開始。
`blink_on` 同時控制 LED 長條與螢幕上的數字（§4.3），兩者同步閃爍；兩塊板子的遊戲相同，所以兩邊也同步閃。

`led_reg` 經暫存器輸出；`LED_ACTIVE_LOW = true` 時整個反相。

## 11. 按鍵、按鈕與開關（③⑪）


### 11.1 操作對照

每塊板子都只有一個玩家（本板玩家），下表兩塊板子相同；SW1 撥上的板子控制左球拍，撥下的控制右球拍。

| 輸入 | SERVE | PLAY | POINT | OVER |
|---|---|---|---|---|
| W / S、↑ / ↓、BTNU / BTND（按住） | 球拍上 / 下 | 同左 | 同左 | 同左 |
| D、←、BTNL、BTNR（按下） | 輪到自己發球時發球 | — | — | 重新開局 |
| SW0 | 各板撥上啟用通訊、撥下立即停止收發 | 同左 | 同左 | 同左 |
| SW3（左方） | 發球瞬間取樣：撥下慢速、撥上快速 | — | — | — |
| SW2（左方） | 發球瞬間取樣：撥上多球（兩顆）、撥下單球 | — | — | — |
| SW1 | 撥上左方、撥下右方；換了就重新連線、重新開局 | | | |
| BTNC | 任何一塊按下：兩塊一起重新開局（§13.6） | | | |

### 11.2 PL 端的輸入處理

- **鍵盤**：`kbd[7:0]` 經兩級同步成 `kbd_s`；D（bit 2）、←（bit 5）再存一拍取上升緣當發球脈衝。上下鍵
  （bit 0、1、3、4）直接用電位。USB 報告已經是乾淨的按下 / 放開，不需要去彈跳。
- **按鈕**：BTNL、BTNR、BTNU、BTND 都經 `HW_6_btn`（沿用 `HW_4_btn`：極性、兩級同步、`DEBOUNCE_CYCLES` 去彈跳）；
  BTNL、BTNR 用按下脈衝 `press`，BTNU、BTND 用按住電位 `held`。
- **本板玩家**（⑪）：

  ```text
  loc_up    = W 或 ↑ 或 BTNU                  （kbd_s(0) or kbd_s(3) or held_u）
  loc_dn    = S 或 ↓ 或 BTND                  （kbd_s(1) or kbd_s(4) or held_d）
  loc_press = BTNL、BTNR 的按下脈衝，或 D、← 的上升緣
  ```

  `loc_*` 和 SW2、SW3 交給 `HW_6_link`：它記下來、送給對方，湊齊後在 `game_tick` 那一拍從 `in_l`、`in_r` 送進
  `HW_6_game`（自己是左方就放在 `in_l`，右方就放在 `in_r`）。
- **SW0、SW1、SW2、SW3、SW7**：兩級同步後分別成為 `sw_link_s`、`side`、`sw_multi_s`、`sw_speed_s`、`sw_diag_s`。

### 11.3 單機預覽

還沒連上對方時（`game_rst = 1`，§13.6）兩塊的遊戲都停在 reset，畫面上什麼都不會動，看起來像鍵盤壞了（上板時真的被這樣
誤會過）。所以這段時間本板的球拍照樣跟著本板的上／下鍵動，只改**畫面**：

```text
solo_y：game_rst = 0 或 BTNC 時回到 192；否則每個 frame_tick 依 loc_up / loc_dn 移動 PADDLE_SPEED，夾在 8 ~ 376（同 §5.1）
畫面的左球拍 = solo_y        當 game_rst = 1 且本板是左方，否則 = 遊戲的 pad_l_y
畫面的右球拍 = solo_y        當 game_rst = 1 且本板是右方，否則 = 遊戲的 pad_r_y
畫面的球 0 y = solo_y + 42   當 game_rst = 1 且本板是左方（開局由左方發球，球黏在左球拍上），否則 = 遊戲的 ball_y
```

- 遊戲狀態（`HW_6_game`）、`dbg_gs`、線上傳的輸入都不受影響，所以 lockstep 不會因此不同步。
- 連上之後 `game_rst = 0`，畫面換回遊戲的座標，兩塊從開局（球拍 192）開始；預覽時的位置不帶進遊戲。
- 中線仍是紅的，表示還沒連線；發球鍵沒作用。
- `game_rst` 只在 `frame_tick` 改變（§13.6），`solo_y` 也只在 `frame_tick` 改變，畫面不會撕裂。

## 14. Reset 行為

`reset = '1'` 時：

- 遊戲：`state = SERVE`、`server = '1'`（左發）、`score_l = score_r = 0`、
  `pad_l_y = pad_r_y = PAD_Y_INIT`（192）、
  `ball_x = HIT_L_X`（44）、`ball_y = PAD_Y_INIT + 42`（234）、
  `to_left = '0'`、`spd = VX_SLOW`、`vy = 0`、`hits = 0`、`req_l = req_r = '0'`，所有計數器歸零，
  `blink_on = '1'`。
- 視訊與 HDMI：同 HW3（計數器歸零，ADV7511 設定從頭開始）。
- 按鈕介面的 `stable`、`kbd` 的同步暫存器清為 0。BTNC 只重設 PL，PS 程式與 USB 鍵盤不受影響。
- 連線：放開線、`link_up = 0`，`fault`、`conflict` 清除，回到開局同步（SYNC、heard = 0），從探測重新開始。
  BTNC 只 reset 自己這一塊，但另一塊會收到 heard = 0 的同步封包，兩塊一起重新開局（§13.6）。

## 15. 驗證計畫

只用 Vivado xsim 2018.3 模擬（`.\Manage-FPGA.ps1 create HW6` 後在 Vivado 按 Run Simulation），不另外
支援 GHDL。三個測試檔都以 VHDL 2008 編譯，結束時印出 PASS / FAIL。

**xsim 2018.3 的限制**：external name 遇到同一個 entity 例化兩次時，一律指到**第一個** instance（用一個小測試確認過：
兩個計數器只有第一個在數，三個 alias 讀到的都是第一個的值）。所以兩個 instance 的測試檔不用 external name 讀第二個
instance，改看 port（`HW_6_pong` 為此多了 `dbg_*` port）與線上的波形。

### 15.1 `HW_6_game_tb`（遊戲邏輯）

從 HW5 的 `HW_5_game_tb` 擴充：每 4 個 clk 送一個 `frame_tick`，參考模型逐幀比對，定向測試加上 30000 幀的自動對打。
參考模型改成兩顆球（§5.7），比對兩顆球的位置與 `ball_on`；球 0 的 `spd`、`vy`、方向用 external name 讀（`u_b0` 是第一個
`HW_6_ball`）。自動對打中 SW2 隨機切換，兩支球拍各自追「往自己這邊飛、最近的那顆球」。除了 HW5 的統計，還要求這些情況都發生過：

| 統計 | 要求 |
|---|---|
| 多球發球、第二顆在半場發出、兩顆都在場上時擊球 | 至少一次 |
| 一顆出界、這一球繼續打 | 至少一次 |
| 到勝分時場上還有球（被收掉） | 至少一次 |

### 15.2 `HW_6_link_tb`（連線協定）

兩個 `HW_6_link`（a = 左方、b = 右方）接在同一條模擬線上（有人拉低就是 0，否則 1），`BIT_CYCLES = 40`、
幀週期 8000 / 8111 clk（差 1.4 %，比實際的振盪器誤差大很多，讓 lockstep 常常要停下來等）。測試檔可以剪斷線、
注入 3 個 clk 的低電位雜訊、把線一直拉低、或用「推挽高電位」頂住整條線。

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

例化兩個 `HW_6_pong`：`ab`（左方，排在第一個，external name 讀它）與 `bb`（右方），`link` 接在同一條線上
（`'H'` 上拉），`PIX_DIV = 2`，連線用預設的 50 kbps（只把 `LINK_PROBE_FRAMES` 縮成 2），右方板晚約 60 ms 開機（先測單機預覽）。
`dbg_gs` 的排法：`ball_x`（9 .. 0）、`ball_y`（18 .. 10）、`pad_l_y`（27 .. 19）、`pad_r_y`（36 .. 28）、
`score_l`（40 .. 37）、`score_r`（44 .. 41）、`phase`（46 .. 45）、`server`（47）、`blink_on`（48）、`ball2_x`（58 .. 49）、
`ball2_y`（67 .. 59）、`ball_on`（69 .. 68）。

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

## 16. 腳位（EGO-XZ7）

`constraints/HW_6.xdc`。按鈕、開關、LED 取自 Vivado board file（`EGO-XZ7/1.1/part0_pins.xml`），HDMI
取自 `HW3/constraints/HW_3.xdc`（《EGO-XZ7 硬體手冊》V1.2 表 14）。

| Port | 板上元件 | 腳位 | IOSTANDARD |
|---|---|---|---|
| `clk` | System clock 100 MHz | Y9 | LVCMOS33 |
| `reset` | BTNC | P16 | LVCMOS25 |
| `btn_l`、`btn_r` | BTNL、BTNR | N15、R18 | LVCMOS25 |
| `btn_u`、`btn_d` | BTNU、BTND | T18、R16 | LVCMOS25 |
| `sw_link`、`sw_side`、`sw_multi`、`sw_speed`、`sw_diag` | SW0、SW1、SW2、SW3、SW7 | F22、G22、H22、F21、M15 | LVCMOS25 |
| `link` | JA2 第 18 腳（`GPIO_24`） | AB1 | LVCMOS33，`PULLUP true` |
| `led(0)` ~ `led(7)` | LD0 ~ LD7 | T22 / T21 / U22 / U21 / V22 / W22 / U19 / U14 | LVCMOS33 |
| `hdmi_clk`、`hdmi_hs`、`hdmi_vs` | ADV7511 | W18、V17、W17 | LVCMOS33 |
| `hdmi_d(23 .. 0)` | ADV7511 D23..D0 | 同 `HW_3.xdc` | LVCMOS33 |
| `hdmi_scl`、`hdmi_sda` | ADV7511 I2C | AA18、Y16（`PULLUP true`） | LVCMOS33 |

HDMI 的資料、同步與像素時脈暫存器放進 IOB（`IOB TRUE`）；按鈕、開關、LED、HDMI 都設 `set_false_path`，
理由同 HW3；`link` 也設 `set_false_path`（對方的時脈，輸入先過兩級同步，一個位元 20 µs）。PS 的 DDR 與 MIO（USB0、UART1、SD0、MIO 46 …）由 PS7 IP 決定，不在 xdc 指定。

實作結果（Vivado 2018.3，place & route 後，含 PS 的 AXI GPIO 與 interconnect）：1981 LUT、1462 FF（HW5 是 1193、862，
多出來的是 ⑫ 連線、第二顆球、單機預覽與連線診斷），沒有用 DSP、BRAM；100 MHz 下 WNS +0.67 ns、WHS +0.08 ns（2026-12-09 的報告），沒有 latch，沒有 critical
warning。`link` 實作成 AB1 的雙向 IO（LVCMOS33、PULLUP）。

加上第二顆球之後，HW5 就最緊的擊球判定（`ball_y` → 撞牆後的 `ny` → 與球拍比較 → `hit` → 球的暫存器致能）變成
15 級邏輯、WNS −0.34 ns。這段組合邏輯的輸入（球與球拍的暫存器）只在 `frame_tick` 改變，所以 `HW_6_ball` 把判定結果
（`nx`、`ny`、撞牆後的 `vy`、是否穿過擊球面、是否重疊、是否出界、`zone`、加速後的 `spd`）每拍存進 `r_*` 暫存器，
下一個 `frame_tick` 才用：一幀有上百萬拍，結果早就穩定，行為完全不變（`HW_6_game_tb` 的比對與統計數字和改之前完全相同）。
現在最差的路徑是 `ball_y` → `r_zone`，13 級邏輯。

## 17. 待確認

| 項目 | 目前規格 | 說明 |
|---|---|---|
| 上板：連線 | JA2-18 互接、JA2-20 GND 互接，50 kbps | 上板確認兩邊 LD4 亮、中線變灰、兩個螢幕同一局；[杜邦線](https://en.wikipedia.org/wiki/Jump_wire)很長（> 1 m）或環境雜訊大時，可以把 `LINK_BIT_CYCLES` 調大 |
| 外接上拉 | 只用 [FPGA](https://zh.wikipedia.org/zh-tw/現場可程式化邏輯閘陣列) 內部上拉 | 上升時間不夠時，在線上加一顆 4.7 kΩ 到其中一塊的 JA2 第 1 腳（+3.3V）；不能接 +5V |
| 保護電阻 | 沒有 | 擔心對面燒錯設計時，線上串一顆 330 Ω ~ 1 kΩ：推挽對拉的電流限在 10 mA 以下，對 50 kbps 沒影響 |
| 輸入延遲 | 2 幀（約 34 ms） | 線很乾淨時可以試 1 幀；掉包多時調 3 |
| 斷線中 | 兩邊遊戲停住等對方 | 也可以改成斷太久就重新開局 |
| USB 鍵盤 | 同 HW5 | 已上板確認：鍵盤（`0461:0010`，low speed）接在 GL850A 的 port 3，列舉成功、↑ ↓ ← → 都讀得到 |
| 球拍手感、加速、勝分、顏色 | 同 HW5 | 上板後調 `PADDLE_SPEED`、`SPEEDUP_HITS`、`VX_MAX`、`WIN_SCORE` |

## 18. 進度

- [x] 規格（`SPEC.md`）
- [x] GHDL 模擬通過 `HW_6_link_tb` 和 `HW_6_game_tb`，涵蓋 SW0 關閉收發、重新連線以及多球模式。
- [x] Vivado 2018.3 在 100 MHz 完成新版 bitstream，WNS +0.479 ns、WHS +0.037 ns，無繞線錯誤。
- [x] SDK 2018.3 建置 USB 鍵盤程式。`Run-JTAG.tcl` 可用既有 PS 產物載入新版 `.bit`，並在偵測到 Zynq 後啟動鍵盤程式。
- [ ] 完整 HDMI 畫面模擬 `HW_6_tb`。
- [ ] 上板：確認兩板 SW0 都撥下時線路閒置，撥上後連線，任一板撥下再撥上會重新開局。
- [ ] 上板：測試新版 bitstream 搭配 USB 鍵盤發球和移動。
- [ ] 上板：兩塊接 JA2-18、JA2-20，確認 LD4 亮、中線變灰、兩邊畫面同步
- [ ] 上板：故意把兩塊撥成同一方，確認 LD5 亮、不會開局；撥回來後自動連上
- [ ] 上板：一塊按 BTNC，確認兩塊一起重新開局
- [ ] 上板：左方板 SW2 撥上，確認第一顆過中線才發第二顆、每顆出界都得分
- [ ] 上板試玩
