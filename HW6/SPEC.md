# HW6 雙板對打乒乓球規格

## 1. 目標

把 HW5 的 HDMI 乒乓球拆到**兩塊 EGO-XZ7** 上，兩個人各用一塊板子、各看自己的螢幕、各接自己的 USB 鍵盤對打。
兩塊板子之間只接**一條訊號線加一條地線**（JA2 第 18 腳互接、第 20 腳 GND 互接，§13.1）。

- **兩塊地位相同，不分主從**：燒同一份 bitstream，**兩塊都跑完整的遊戲**。SW1 只決定自己是哪一方的玩家：
  撥上是左方（橘色球拍）、撥下是右方（青色球拍）。
- 兩塊板子的 SW0 都撥上才會建立連線。撥下會停用本板收發並回到單機預覽；撥回後重新開局（§13.6）。
- 線上只傳**自己這一方的輸入**（上、下、發球、SW2、SW3），不傳球的位置或比分。兩塊板子每一幀都用完全相同的
  左右方輸入、從同一個起點推進同一份遊戲邏輯（lockstep，§13.5），所以兩邊算出來的球、球拍、比分永遠一樣。
- 每塊板子只有一個玩家：鍵盤 **W / S 或 ↑ / ↓** 上下、**D 或 ←** 發球；沒接鍵盤時 **BTNU / BTND** 上下、
  **BTNL / BTNR** 發球。按鍵延遲 2 幀（約 34 ms）生效，兩塊板子同時看到。
- **確認之前不拉線**（§13.3）：
  - 腳位是開汲極，只會拉低或放開，從不輸出高電位，高電位靠兩邊的內部上拉，兩塊板子同時送也不會短路；
  - 還沒聽到對方時，約 134 ms 才探測一次；聽到對方之後才每幀送；
  - 拉線前線要先閒置；拉低後線還是高電位（對面有東西在推高電位）就立刻放開並鎖住。
- **多球模式**：左方板子的 SW2 撥上時，第一顆球過了中線才發第二顆（半場發球）；每顆出界都得分，全部出界才結束這一球（§5.7）。
- 開局同步：兩塊都聽到對方之後才一起從第 0 幀開始；任何一塊按 BTNC，兩塊一起重新開局（§13.6）。
- 斷線時兩邊的遊戲停在原地等對方、中線變紅；接回來接著玩。連線時中線是灰色，LD4 亮。
- 遊戲規則、畫面、HDMI、USB 鍵盤都和 HW5 相同（§4 ~ §9、§12）。

畫面不使用 framebuffer：和 HW3 的基本模式一樣，每個像素直接拿座標比對球、球拍、牆、中線與數字這些矩形。
遊戲狀態只在每幀的垂直遮沒期間更新一次，整幀畫面看到的位置都相同，不會撕裂。兩塊板子的時脈各自獨立，
所以兩個螢幕的掃描不同步，但同一幀號的畫面完全相同。

- 目標板：e-elements EGO-XZ7 × 2（`xc7z020clg484-1`，100 MHz），腳位見 `constraints/HW_6.xdc`
- 語言：VHDL（`ieee.numeric_std`）；設計為 VHDL-93，測試檔需以 VHDL 2008 編譯
- Top 模組：`HW_6`（PS block design + PL 部分 `HW_6_pong`），測試檔：`HW_6_tb`（兩塊板子對打）、
  `HW_6_link_tb`（連線協定）、`HW_6_game_tb`（遊戲邏輯，同 HW5）
- PL 單一時脈域（100 MHz），像素以時脈致能 `pix_ce` 推進，遊戲以 `game_tick` 推進，不產生衍生時脈；
  連線的輸入先過兩級同步
- PS 程式：C，SDK 2018.3 裸機（standalone），和 HW5 相同
- 沿用：HW5 的遊戲邏輯、畫面合成、HDMI 輸出級、USB 鍵盤（PS 與 block design）

## 2. 架構

![HW6 架構圖](docs/architecture.svg)

兩塊板子的 PL 完全一樣：上排是視訊路徑，時序產生器掃出座標，畫面合成逐像素判斷要畫什麼顏色，再經 HDMI 輸出級送給
ADV7511。下排是本板玩家的輸入、連線與遊戲邏輯：本板玩家的輸入交給 `HW_6_link`，它把輸入記下、和另一塊板子交換，
等這一幀左右方的輸入都到了，才在 `frame_tick` 發出 `game_tick` 並把兩方的輸入送進 `HW_6_game`。遊戲的輸出直接給畫面合成。

| 編號 | 功能 | 檔案 | 主要訊號 | 章節 |
|---|---|---|---|---|
| ① 像素致能 | 每 `PIX_DIV` 個 clk 一拍 | `HW_6_pong.vhd` | `div_cnt`、`pix_ce` | §9 |
| ② 視訊時序 | 640×480@60 計數器，輸出對齊的座標與同步；`frame_start` 與 `pix_ce` 取 AND 成 `frame_tick`，標出每幀的遮沒開始 | `HW_6_timing.vhd`、`HW_6_pong.vhd` | `x`、`y`、`de`、`hs`、`vs`、`frame_tick` | §7.1、§9 |
| ③ 鍵盤、按鈕 ×4、SW0 ~ SW3、SW7 | `kbd` 兩級同步、發球鍵取上升緣；按鈕去彈跳；開關兩級同步 | `HW_6_pong.vhd`、`HW_6_btn.vhd` | `kbd_s`、`press_l/r`、`held_u/d`、`sw_link_s`、`sw_speed_s`、`sw_multi_s`、`side` | §11 |
| ⑪ 本板玩家 | 兩組鍵與四顆按鈕 OR 成本板玩家的上、下、發球 | `HW_6_pong.vhd` | `loc_up`、`loc_dn`、`loc_press` | §11 |
| ⑫ 板對板連線 | lockstep：記下本板輸入、交換、湊齊兩方輸入才執行一幀；開局同步；單線收發（開汲極、CRC、碰撞與推高偵測） | `HW_6_link.vhd`、`HW_6_serial.vhd` | `game_tick`、`game_rst`、`in_l`、`in_r`、`link_up`、`link` | §13 |
| ④ 遊戲 FSM | SERVE / PLAY / POINT / OVER（同 HW5）；兩塊都跑 | `HW_6_game.vhd` | `state`、`server` | §6、§7 |
| ⑤ 球與球拍 | 每幀移動球拍與球，判斷撞牆、擊球、失分；兩顆球各一個 `HW_6_ball` | `HW_6_game.vhd`、`HW_6_ball.vhd` | `pad_l_y`、`pad_r_y`、`ball_x`、`ball2_x`、`ball_on` | §5、§7 |
| ⑥ 計分與閃爍 | 失分方的對手加 1 分；POINT / OVER 時 1 Hz 閃爍 | `HW_6_game.vhd` | `score_l`、`score_r`、`blink_on` | §5.6、§10 |
| ⑦ 畫面合成 | 兩級管線：先算每個物件是否蓋到這個像素，再依優先順序選顏色 | `HW_6_pong.vhd` | `hit_*`、`stream_rgb` | §4、§8 |
| ⑧ HDMI 輸出級 | RGB → YCbCr 4:2:2、IOB 暫存器、像素時脈；I2C 設定 ADV7511 | `HW_6_pong.vhd`、`HW_6_hdmi_cfg.vhd` | `hd_reg`、`hclk_reg`、`hdmi_ok` | §9 |
| ⑨ LED | 左右方、連線、錯誤、鍵盤、HDMI 與心跳；POINT / OVER 閃得分方長條 | `HW_6_pong.vhd` | `led_reg` | §10 |
| ⑩ PS：USB 鍵盤 | PS 當 USB host 讀鍵盤，寫進 AXI GPIO（同 HW5） | `HW_6.vhd`、`bd/HW_6_ps.tcl`、`sw/usb_kbd/` | `kbd[7:0]` | §12 |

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

## 4. 畫面配置

![HW6 畫面配置](docs/screen.svg)

### 4.1 座標與物件

座標原點在左上角，x 往右、y 往下，範圍 x 0 ~ 639、y 0 ~ 479。每個物件都是矩形，`x0 ≤ x < x1 且
y0 ≤ y < y1` 時蓋到這個像素。

| 物件 | x 範圍 | y 範圍 | 顏色 | 說明 |
|---|---|---|---|---|
| 上牆 | 0 ~ 640 | 0 ~ 8 | 白 `FFFFFF` | |
| 下牆 | 0 ~ 640 | 472 ~ 480 | 白 `FFFFFF` | |
| 中線 | 318 ~ 322 | 8 ~ 472，且 `y mod 16 < 8` | 灰 `808080`；沒連線時紅 `FF0000` | 虛線，每段 8 像素；顏色在 `frame_tick` 取 `link_up` |
| 左球拍 | 32 ~ 44 | `pad_l_y` ~ `pad_l_y + 96` | 橘 `FF8000` | |
| 右球拍 | 596 ~ 608 | `pad_r_y` ~ `pad_r_y + 96` | 青 `00C0FF` | |
| 球 | `ball_x` ~ `ball_x + 12` | `ball_y` ~ `ball_y + 12` | 白 `FFFFFF` | `ball_on(0)`：SERVE，或 PLAY 中還在場上 |
| 第二顆球 | `ball2_x` ~ `ball2_x + 12` | `ball2_y` ~ `ball2_y + 12` | 白 `FFFFFF` | `ball_on(1)`：多球模式、PLAY 中還在場上或等著發出 |
| 左分數 | 256 ~ 288 | 24 ~ 80 | 橘 `FF8000` | 七段數字 `score_l`（§4.3） |
| 右分數 | 352 ~ 384 | 24 ~ 80 | 青 `00C0FF` | 七段數字 `score_r` |

其餘為黑色 `000000`。表中範圍都是「含起點、不含終點」。

內部常數（不開放成 generic，畫面配置與擊球判定都依賴它們）：

| 常數 | 值 | 說明 |
|---|---|---|
| `WALL_T` | 8 | 上下牆厚度；球場範圍 y 8 ~ 472 |
| `PAD_W`、`PAD_H` | 12、96 | 球拍寬、高 |
| `PAD_L_X`、`PAD_R_X` | 32、596 | 左、右球拍的左緣 x（右球拍的右緣仍在 608） |
| `PAD_Y_MIN`、`PAD_Y_MAX` | 8、376 | 球拍上緣的範圍（貼齊上牆 ~ 貼齊下牆，472 − 96） |
| `PAD_Y_INIT` | 192 | reset 後球拍上緣，球拍置中 |
| `BALL` | 12 | 球的邊長 |
| `BALL_Y_MIN`、`BALL_Y_MAX` | 8、460 | 球上緣的範圍（472 − 12） |
| `HIT_L_X` | 44 | 左球拍右緣（擊球面）；左方發球時球的 x |
| `HIT_R_X` | 584 | 右球拍左緣減球寬（596 − 12）；右方發球時球的 x |
| `OUT_R_X` | 628 | 球的 x 到這裡，右緣碰到畫面邊（640 − 12） |
| `SERVE_DY` | 42 | 發球時球對齊球拍中央：(96 − 12) / 2 |
| `ZONE_H` | 12 | 反彈角度每段的高度：96 / 8 |

### 4.2 疊放順序

同一個像素蓋到多個物件時，依下列順序取第一個：

```text
球 > 左球拍 > 右球拍 > 分數 > 中線 > 上下牆 > 背景（黑）
```

球會飛過分數與中線，畫在最上層。球拍與牆不會重疊（球拍限制在 `PAD_Y_MIN` ~ `PAD_Y_MAX`），分數與中線
也不重疊，所以實際上只有「球蓋過別的東西」這一種情況。

### 4.3 七段數字

每個數字是 32 × 56 像素的格子，筆畫粗 8 像素，用 7 個矩形組成，不需要字型 ROM。以格子左上角
(X, Y) 為原點：

```text
          X   X+8      X+24  X+32
      Y   ┌───────a────────┐
          │                │
          f                b
    Y+24  ├───────g────────┤
          │                │
          e                c
    Y+48  ├───────d────────┤
    Y+56  └────────────────┘
```

| 段 | x 範圍 | y 範圍 |
|---|---|---|
| a | X ~ X+32 | Y ~ Y+8 |
| b | X+24 ~ X+32 | Y ~ Y+32 |
| c | X+24 ~ X+32 | Y+24 ~ Y+56 |
| d | X ~ X+32 | Y+48 ~ Y+56 |
| e | X ~ X+8 | Y+24 ~ Y+56 |
| f | X ~ X+8 | Y ~ Y+32 |
| g | X ~ X+32 | Y+24 ~ Y+32 |

數字到段的對應以查表 `SEG(0 .. 9)` 列出（7 bit，`gfedcba`）：

| 數字 | 0 | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | 9 |
|---|---|---|---|---|---|---|---|---|---|---|
| `gfedcba` | `0111111` | `0000110` | `1011011` | `1001111` | `1100110` | `1101101` | `1111101` | `0000111` | `1111111` | `1101111` |

POINT 時得分方的數字、OVER 時勝方的數字跟著 `blink_on` 閃爍（`blink_on = '0'` 時不畫），另一方的數字
照常顯示。

### 4.4 HDMI 4:2:2 與偶數座標

HDMI 送的是 YCbCr 4:2:2，每對像素（偶、奇）共用一組色度（HW3 SPEC §6.1、§6.5）。物件的左右邊界若
落在一對中間，邊緣那個像素會帶到隔壁的顏色。所以**所有物件的 x 邊界都是偶數**：

- 表 §4.1 的 x 邊界（0、32、44、256、264、280、288、318、322、352、…、596、608、640）都是偶數。
- 球寬 12 是偶數，球的 x 從偶數（`HIT_L_X = 44`、`HIT_R_X = 584`）出發，每幀加減偶數的 `spd`，撞到球拍時也拉回偶數，
  所以 `ball_x` 永遠是偶數（§3.1 的 assert 保證 `VX_*` 是偶數）。
- y 方向沒有這個限制，`vy`、`PADDLE_SPEED` 可以是奇數。

## 5. 遊戲規則

### 5.1 球拍

每個 `game_tick`，兩支球拍各自依這一幀的上下鍵移動：左球拍是左方板子的玩家，右球拍是右方板子的玩家，
兩塊板子都用 `HW_6_link` 湊齊的同一組輸入（§13.5）。每塊板子的「上」= W 或 ↑ 或 BTNU，「下」= S 或 ↓ 或 BTND（§11）：

```text
只按上鍵：pad_y ← max(pad_y − PADDLE_SPEED, PAD_Y_MIN)     往上
只按下鍵：pad_y ← min(pad_y + PADDLE_SPEED, PAD_Y_MAX)     往下
都沒按，或上下同時按：不動
```

- 碰到牆就停在牆邊。
- 球拍在任何狀態都會動；發球鍵和上下鍵分開，發球前可以先把球拍移到想發球的位置。
- 鍵盤要經過 USB 列舉才有作用（LD1 亮）；PS 沒在跑時用 BTNU / BTND / BTNL / BTNR 玩。
- 沒連線時湊不齊輸入，兩邊的遊戲都停住，球拍也不動（§13.5）。

### 5.2 發球

- `server`：`'1'` = 左玩家發球，`'0'` = 右玩家發球。Reset 後左玩家先發。
- SERVE 狀態下球黏在發球方球拍的擊球面上，跟著球拍上下移動：
  - 左發：`ball_x = HIT_L_X`（44）、`ball_y = pad_l_y + 42`
  - 右發：`ball_x = HIT_R_X`（584）、`ball_y = pad_r_y + 42`
  - `+ 42`（`SERVE_DY`）讓 12 像素的球對齊 96 像素球拍的正中央。
- 只有發球方的按下脈衝有效。發球方按下時（在下一個 `frame_tick` 處理）：
  - `to_left ← not server`（往對方）
  - `spd ← VX_SLOW`（左方的 SW3 撥下）或 `VX_FAST`（撥上）；兩塊板子用同一個值，所以取左方板子送來的 SW3
  - `vy ← SERVE_VY(frame_cnt mod 4)`，`SERVE_VY = (−2, −1, +1, +2)`
  - `hits ← 0`，進入 PLAY
- 發球的垂直速度取自自由計數的 `frame_cnt` 低 2 位：玩家按下的時間每幀都不同，等於隨機挑一個方向。
- 發球鍵：每塊板子的 D、←、BTNL、BTNR 都是本板玩家的發球鍵（鍵盤取按下的上升緣，按住不會連發）。
  發球和上下鍵一樣延遲 `LINK_INPUT_DELAY`（2）幀生效，兩塊板子在同一幀看到。

### 5.3 移動與撞牆

PLAY 中每個 `frame_tick`，先算出下一個位置：

```text
nx = ball_x − spd   （to_left = '1'）    或   ball_x + spd   （to_left = '0'）
ny = ball_y + vy
```

`ny` 超出球場時貼回牆邊，垂直方向反向：

```text
if    ny < BALL_Y_MIN then ny ← BALL_Y_MIN;  vy ← −vy
elsif ny > BALL_Y_MAX then ny ← BALL_Y_MAX;  vy ← −vy
```

貼回牆邊而不是鏡射，球在牆邊會少走幾個像素，看不出差別，電路比較簡單。

### 5.4 擊球判定

![擊球判定](docs/hit_zone.svg)

擊球看的是**這一幀球有沒有穿過球拍的擊球面**，而不是球和球拍是否重疊。球一幀最多走 `VX_MAX`（12）
像素，和球拍一樣寬：只看重疊的話，球可能已經陷進球拍一大半才判到；`VX_MAX` 再調大就可能整個穿過去。
以左球拍為例（球往左）：

```text
穿過擊球面： ball_x ≥ HIT_L_X  且  nx < HIT_L_X
垂直有重疊： ny + 12 > pad_l_y  且  ny < pad_l_y + 96
```

兩個條件都成立就是**擊球**：

- `ball_x ← HIT_L_X`（拉回擊球面，球不會陷進球拍）、`ball_y ← ny`
- `to_left ← '0'`（反向）
- `vy ← BOUNCE_VY(zone)`（§5.5）
- 加速（§5.6）

右球拍同理（球往右）：擊球面是 `HIT_R_X`（584），條件為 `ball_x ≤ HIT_R_X 且 nx > HIT_R_X`，擊球後
`ball_x ← HIT_R_X`、`to_left ← '1'`。

沒有擊球時：

| 條件 | 結果 |
|---|---|
| 往左且 `nx ≤ 0` | **左方失分**：右方得 1 分，`server ← 右`，進入 POINT |
| 往右且 `nx ≥ OUT_R_X` | **右方失分**：左方得 1 分，`server ← 左`，進入 POINT |
| 其他 | `ball_x ← nx`、`ball_y ← ny` |

- 擊球判定在失分判定之前：就算 `nx` 已經越過畫面邊，只要這一幀穿過擊球面且垂直重疊就算擊到。
- 球已經過了擊球面（在球拍後面），就不會再判擊球，即使之後碰到球拍的上下緣也一樣，一定失分。
- `nx` 可能是負數，`ball_x` 的下一值以有號數計算（11 bit），寫回暫存器前一定落在 0 ~ 628。

### 5.5 反彈角度

擊球時依「球的中心落在球拍的哪一段」決定 `vy`。球拍 96 像素分成 8 段，每段 12 像素（`ZONE_H`）：

```text
zone = (ny + 6 − pad_y) / 12     取整數部分，再限制在 0 ~ 7
```

電路不做除法，而是和 12、24、…、84 這 7 個門檻比較（`zone_raw < 12` 為 0、`< 24` 為 1……其餘為 7）。

| `zone` | 0 | 1 | 2 | 3 | 4 | 5 | 6 | 7 |
|---|---|---|---|---|---|---|---|---|
| `BOUNCE_VY` | −4 | −3 | −2 | −1 | +1 | +2 | +3 | +4 |

- 球的中心是 `ny + 6`。垂直重疊時 `ny + 6 − pad_y` 介於 −5 ~ 101，除以 12 後是 −1 ~ 8，所以要限制在 0 ~ 7。
- 打在上半段往上彈、下半段往下彈，越靠邊角度越大；沒有 0，球不會水平來回、永遠打不完。
- 擊球前的 `vy` 不影響反彈角度：只看擊球位置，玩家才有辦法控制回球方向。
- 同一幀若也撞到牆，`vy` 以擊球的結果為準。

### 5.6 球速與計分

- **起始速度**：只在發球時取樣左方的 SW3；對打中撥動 SW3，從下一次發球才生效。
- **加速**：`hits` 記錄這一球的回擊次數。每次擊球：

  ```text
  if hits = SPEEDUP_HITS − 1 then hits ← 0;  spd ← min(spd + VX_STEP, VX_MAX)
  else                           hits ← hits + 1
  ```

  預設每回擊 2 次加速 2 像素／幀：慢速發球 4 → 6 → 8 → 10 → 12，第 8 次回擊後到上限。
- **計分**：失分方的對手加 1 分，`score_l`、`score_r` 範圍 0 ~ `WIN_SCORE`（4 bit），並設
  `server ← 得分方`。
- 進入 POINT 後顯示 `SCORE_SHOW_FRAMES` 幀；結束時：
  - 得分方分數 = `WIN_SCORE` → OVER；
  - 否則 → SERVE，由得分方發球。
- OVER 狀態按任一顆按鈕：兩邊分數歸零，進入 SERVE，`server` 不變（上一局勝方先發）。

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

![HW6 狀態機](docs/fsm.svg)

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

## 7. 每幀更新（`HW_6_game`）

### 7.1 按鍵事件鎖存

按下脈衝 `press_l`、`press_r` 可能出現在任何一個 clk，但遊戲只在 `frame_tick` 更新。所以先鎖存：

```text
press_l = '1' → req_l ← '1'          （press_r、req_r 同理）
frame_tick 處理完 → req_l ← '0'
```

`req_*` 只用在發球（SERVE）與重新開局（OVER）；其他狀態的按下事件在下一個 `frame_tick` 被清掉、
不影響任何東西。球拍看的是鍵盤上下鍵的電位（`up_*`、`dn_*`），不需要鎖存。

`frame_tick` 是 `HW_6_timing` 的 `frame_start` 與 `pix_ce` 的交集（同 HW3），落在 `y = 480`、
`x = 0`，也就是最後一條可視行畫完之後。此時畫面合成不再讀物件座標，直到 45 行之後的下一幀第一行，
所以座標在整幀可視期間都不變。

### 7.2 組合邏輯判斷

和 HW4 一樣，判斷集中在一個組合邏輯 process，依目前的暫存器算出這一幀的事件：

```text
nx、ny、vy_wall              §5.3：下一位置與撞牆後的 vy
hit_l = to_left 且 穿過左擊球面 且 與左球拍垂直重疊
hit_r = not to_left 且 穿過右擊球面 且 與右球拍垂直重疊
miss_l = to_left 且 not hit_l 且 nx ≤ 0
miss_r = not to_left 且 not hit_r 且 nx ≥ OUT_R_X
zone                         §5.5

serve = SERVE 且 ((server = 左 且 req_l) 或 (server = 右 且 req_r))
hit   = PLAY 且 (hit_l 或 hit_r)
lose  = PLAY 且 (miss_l 或 miss_r)
move  = PLAY 且 not hit 且 not lose
again = OVER 且 (req_l 或 req_r)
```

以上全部再和 `frame_tick` 取 AND 才生效。

### 7.3 暫存器更新

每個暫存器一個 process，只在 `frame_tick = '1'` 時更新（`req_*` 例外，見 §7.1）：

| 暫存器 | `serve` | `hit` | `move` | `lose` | 其他 |
|---|---|---|---|---|---|
| `state` | → PLAY | — | — | → POINT | POINT 計滿 → OVER / SERVE；`again` → SERVE |
| `server` | — | — | — | 得分方 | — |
| `to_left` | 往對方 | 反向 | — | — | — |
| `spd` | SW3 選的速度 | 加速（§5.6） | — | — | — |
| `hits` | 清除 | 加 1 或歸零 | — | — | — |
| `vy` | `SERVE_VY` | `BOUNCE_VY(zone)` | `vy_wall` | — | — |
| `ball_x` | — | 擊球面 | `nx` | — | SERVE 時黏在發球方擊球面 |
| `ball_y` | — | `ny` | `ny` | — | SERVE 時 = 發球方 `pad_y + 42` |
| `score_l/r` | — | — | — | 得分方加 1 | `again` 時歸零 |
| `wait_cnt` | — | — | — | — | POINT 中加 1，其他狀態為 0 |
| `pad_l_y`、`pad_r_y` | 每個 `frame_tick` 依 `up_*`、`dn_*` 移動（§5.1），與狀態無關 | | | | |
| `frame_cnt` | 每個 `frame_tick` 加 1（8 bit，自由計數） | | | | |

- SERVE 中 `ball_y` 取的是**這一幀移動前**的 `pad_y`，比球拍晚一幀，看不出來。
- POINT、OVER 中不畫球，`ball_x`、`ball_y` 不更新；回到 SERVE 的第一個 `frame_tick` 就會黏回發球方球拍。

位寬：`ball_x` 0 ~ 628（10 bit，計算 `nx` 時用 11 bit 有號）、`ball_y` 8 ~ 460（9 bit）、
`pad_*_y` 8 ~ 376（9 bit）、`vy` −4 ~ +4（4 bit 有號）、`spd` 0 ~ 32（6 bit）、
`wait_cnt` 0 ~ `SCORE_SHOW_FRAMES − 1`（7 bit）。

## 8. 畫面合成（⑦）

和 HW3 的基本模式相同，每個像素只做比較，不存畫面。分兩級管線，都在 `pix_ce` 前進：

```text
           ② 時序                  R1（第一拍）                R2（第二拍）
 x, y ───────────────►  每個物件各一個比較：      ──►  依 §4.2 的順序選顏色；     ──► stream_rgb
                        hit_ball、hit_pad_l、           de = 0 時輸出黑色
                        hit_pad_r、hit_digit_l、
                        hit_digit_r、hit_net、hit_wall
 de, hs, vs ──────────► 延遲一拍 ─────────────────►  延遲一拍 ───────────────────► stream_de / hs / vs
```

- R1：每個物件的判斷都是 `x0 ≤ x < x1 且 y0 ≤ y < y1`。七段數字先判斷像素落在哪幾段，再和
  `SEG(score)` 的對應位元 AND，最後 OR 起來；`blink_on`、`state` 也在這一級決定要不要畫。
- R2：一個優先順序多工器，把 R1 的旗標轉成 RGB888。
- 拆成兩級讓每一級只有一層比較或一層多工器，100 MHz 下不需要 multicycle 約束（HW3 §8 同樣做法）。
- `stream_rgb`、`stream_de`、`stream_hs`、`stream_vs` 比時序產生器晚 2 個像素，彼此對齊；這組視訊串流
  和 HW3 的 `stream_*` 介面相同，直接接到 ⑧。

## 9. 時序與 HDMI 輸出（①②⑧）

全部沿用 HW3，規格見 HW3 SPEC §4、§6.5，這裡只列重點：

- **像素率**：100 MHz / `PIX_DIV`（4）= 25 MHz，行頻 31.25 kHz、幀率 59.52 Hz。
- **時序**：640×480@60，水平 640 / 16 / 96 / 48、垂直 480 / 10 / 2 / 33；`hs`、`vs` 內部高電位有效。
- **HDMI**：RGB888 → YCbCr 4:2:2（BT.709 有限範圍）→ `hd_reg`（IOB），D23..16 = Cb / Cr、D15..8 = Y；
  像素時脈 `hclk_reg` 在資料換值後半個像素上升。ADV7511 以 I2C（位址 0x72）設定成 4:2:2 輸入、CSC 轉回
  RGB、DVI 模式、DE 產生器，每輪等 `HDMI_CFG_DELAY` 後重寫一次。
- 串流到腳位共 2 個像素延遲，加上 ⑦ 的 2 個，時序產生器到腳位共 4 個像素；hs、vs 同樣延遲，ADV7511 的
  DE 產生器以 hs、vs 為準，所以不用調 `H_DE_DELAY`。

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
| LD6 | ADV7511 設定成功（`hdmi_ok`，最近一輪 I2C 全部收到 ACK） |
| LD7 | 心跳，本板的幀計數第 5 位，每 32 幀切換（約 0.93 Hz），沒接螢幕也能確認時序在跑 |

### 10.2 POINT、OVER

照 HW4 §6：得分方（OVER 為勝方）的長條，與 `blink_on` 取 AND。左方從 LD7 往右亮、右方從 LD0 往左亮，
亮幾顆就是幾分，查表 `BAR_L(0 .. 8)`、`BAR_R(0 .. 8)`。兩塊板子看的是同一個狀態，所以兩邊的長條同步閃。

### 10.3 閃爍

照 HW4 §6.2，單位改成幀：`blink_cnt` 每個 `frame_tick` 加 1，到 `BLINK_HALF_FRAMES − 1` 歸零並翻轉
`blink_on`；SERVE、PLAY 中 `blink_cnt = 0`、`blink_on = '1'`，進入 POINT 一定從「亮」開始。
`blink_on` 同時控制 LED 長條與螢幕上的數字（§4.3），兩者同步閃爍；兩塊板子的遊戲相同，所以兩邊也同步閃。

`led_reg` 經暫存器輸出；`LED_ACTIVE_LOW = true` 時整個反相。

### 10.4 連線診斷（SW7）

LD4 不亮、LD5 也不亮時，光看平常的 LED 分不出是「對方根本沒在送」、「送了但這邊讀不到」還是「讀到了但都是錯的」
（上板時遇到過）。SW7 撥上時（不論狀態）LED 改成顯示線上的狀況，不影響遊戲與連線：

| LED | 意思 |
|---|---|
| LD0 | 線是 0、而且不是自己在送：**別人在拉線**（對方在送） |
| LD1 | **自己在送**（`HW_6_serial` 的 `tx_busy`） |
| LD2 | 收到**對方正確的封包**（標頭、停止位元、CRC 都對） |
| LD3 | 本板是左方（同平常） |
| LD4 | 收到**壞的封包**（停止位元錯、標頭不認得、CRC 錯、byte 之間斷掉） |
| LD5 | 連線錯誤：`conflict` 或 `fault`（同平常） |
| LD6 | 送的時候**碰撞**（兩塊同時開始送，正常的仲裁也會偶爾亮） |
| LD7 | 線現在的電位（亮 = 高電位 = 閒置），不拉長 |

LD0、LD1、LD2、LD4、LD6 是事件：發生時把計數設成 6，每個 `frame_tick` 減 1，不是 0 就亮，所以一包（1.8 ms）或一拍的
事件都會亮約 0.1 s。沒聽到對方時每 8 幀才探測一次，LD1 約每 0.13 s 閃一下。判讀：

| 兩塊的樣子 | 問題在哪 |
|---|---|
| 兩塊 LD1 都閃，兩塊 LD0 都不亮 | 線上的訊號沒過去：杜邦線沒接通、插錯腳，或 GND 沒接 |
| LD0 會亮，但 LD2 不亮、LD4 亮 | 讀得到但都是錯的：雜訊、線太長、上拉不夠（§17 外接上拉） |
| LD7 一直不亮 | 線被拉在 0：插到 GND，或對方腳位在拉低 |
| 兩塊 LD2 都亮，但 SW7 撥回去 LD4 還是不亮 | 收得到對方，問題在開局同步（§13.6）；模擬沒出現過，請回報 |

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

## 12. USB 鍵盤（PS）

### 12.1 為什麼要用 PS

EGO-XZ7 的 USB 接頭 J2 是 USB 2.0 Type-A（《EGO-XZ7 硬體手冊》V1.2 §4.10），後面是 USB3320 PHY，以 ULPI 接到
Zynq **PS 端**的 USB0 控制器（MIO 28 ~ 39），PL 拿不到這些腳。實際的板子上 J2 是上下疊的 4 個孔，中間隔著一顆
GL850A USB 2.0 hub（`05E3:0608`，手冊沒寫，上板時從 UART 訊息看到）。所以鍵盤一定要由 PS 讀：PS 跑一個裸機程式
當 USB host，把按鍵狀態寫進 PL 的 AXI GPIO，PL 的遊戲從 `kbd[7:0]` 讀。

```text
 USB 鍵盤 ─► J2（4 孔）─► GL850A hub ─► USB3320 ─ULPI─► PS USB0 ◄── usb_kbd（裸機程式，Cortex-A9 #0）
                                                 │ AXI GP0
                                                 ▼
                               PL：kbd_gpio（AXI GPIO，8 bit 輸出）─ kbd[7:0] ─► HW_6_pong
```

| 檔案 | 內容 |
|---|---|
| `src/HW_6.vhd` | Top：例化 block design 的 wrapper（`HW_6_ps_wrapper`）與 PL 部分 `HW_6_pong`；DDR、MIO 直接拉到 top |
| `src/HW_6_pong.vhd` | PL 部分（原本的 top）：多一個輸入 `kbd[7:0]` |
| `bd/HW_6_ps.tcl` | 產生 block design `HW_6_ps`（由 `Create-Project.tcl` 呼叫） |
| `sw/usb_kbd/src/` | PS 裸機程式：`usbh.c`（精簡 USB host）、`main.c`（解讀按鍵、寫 GPIO） |
| `Build-Hardware.tcl` | 合成、實作、bitstream，匯出 `vivado/HW6/HW_6.hdf` |
| `sw/Build-Software.tcl` | xsct：建 BSP、`usb_kbd`、FSBL，包出 `BOOT.bin` |
| `sw/Run-JTAG.tcl` | xsct：不用 SD 卡，經 JTAG 燒 bitstream、載入並執行 `usb_kbd` |

PS 沒開機（只用 Vivado 燒 bitstream）時 `kbd` 一直是 0：畫面與連線照常，鍵盤沒作用，用 BTNU / BTND / BTNL / BTNR 玩。

### 12.2 Block design `HW_6_ps`

| 元件 | 設定 |
|---|---|
| `ps7`（processing_system7） | 套用 EGO-XZ7 board preset（DDR3、UART1、USB0、SD0…）；開 M_AXI_GP0；開 MIO GPIO（MIO 46 是 USB3320 的 RESET#，preset 沒有分配，當 GPIO 用）；關掉 FCLK_CLK0 |
| `kbd_gpio`（axi_gpio） | 8 bit、全部輸出、預設 0；位址 `0x4120_0000` |
| `axi_ic`、`rst_pl` | AXI interconnect（1 對 1）、proc_sys_reset（`FCLK_RESET0_N` 同步到 `pl_clk`） |
| `pl_clk` | 外部輸入，接 top 的 `clk`（Y9，100 MHz）：AXI 與 GPIO 都跑在 PL 的系統時脈 |

GPIO 和遊戲同一個時脈域，`kbd` 不必跨時脈域；`HW_6_pong` 仍先過兩級同步，PS 沒開機時不受控的值也不會
造成亞穩態。

### 12.3 `kbd[7:0]`

| bit | 按鍵（HID usage） | 用途 |
|---|---|---|
| 0 | W（`0x1A`） | 本板球拍往上 |
| 1 | S（`0x16`） | 本板球拍往下 |
| 2 | D（`0x07`） | 本板玩家發球、重新開局 |
| 3 | ↑（`0x52`） | 本板球拍往上（和 W 相同） |
| 4 | ↓（`0x51`） | 本板球拍往下（和 S 相同） |
| 5 | ←（`0x50`） | 本板玩家發球（和 D 相同） |
| 6 | — | 鍵盤已列舉完成（LD1） |
| 7 | — | PS 心跳，每 250 ms 翻轉（LD2） |

bit 0 ~ 5 是「目前按著」的電位。PS 程式和 HW5 完全相同（bit 的定義沒變），HW6 只是在 PL 把兩組鍵 OR 成
本板玩家（§11.2）。

### 12.4 USB host 程式（`usbh.c`）

Zynq 的 USB 控制器在 host 模式是 EHCI 相容的。Xilinx 的裸機驅動（XUsbPs）只做 device 模式，所以程式直接
操作暫存器（位址見 SDK 的 `xusbps_hw.h`），只做「讀一把鍵盤」需要的最少功能。鍵盤可以接在 J2 後面的 hub 上
（板子本來就是這樣），也可以直接接在 root port 上：

1. **PHY 重設**：MIO 46（USB_RESET#）拉低 2 ms 再放開。
2. **控制器**：`USBCMD.RST` 重設、`USBMODE = host`；經 ULPI viewport 讀 PHY 的 ID（USB3320 是 0424 / 0007，
   印出來確認 ULPI 通了），再寫 OTG Control：D+ / D− 下拉、`DrvVbus`、`DrvVbusExternal`（USB3320 的 CPEN
   打開 5V 開關 MIC2025，J2 才有電）；`PORTSC.PP = 1`。
3. **schedule**：
   - async：兩個 QH 串成環——`qh_ctrl`（端點 0，head of reclamation，每次控制傳輸前改成這次的裝置）、
     `qh_int`（直接插在 root port 的鍵盤的中斷 IN 端點）
   - periodic：1024 項的 frame list，每 8 項指向 `qh_per`（hub 後面的鍵盤的中斷 IN 端點，每 8 ms 輪詢一次）

   每次改 QH 前先關對應的 schedule、改完再開。
4. **root port**：等 `PORTSC.CCS`，等 200 ms 讓電源穩定，port reset 50 ms，從 `PORTSC.PSPD` 讀速度。
5. **列舉**（root port 的裝置位址 1）：GET_DESCRIPTOR(device, 8) 取得端點 0 的封包大小 → SET_ADDRESS →
   GET_DESCRIPTOR(device, 18) → GET_DESCRIPTOR(configuration)。device class 是 9 就是 hub，走第 6 步；
   否則當鍵盤，走第 7 步。
6. **hub**（USB 2.0 §11.24）：SET_CONFIGURATION → GET_DESCRIPTOR(hub) 讀埠數與上電時間 → 每個埠
   SET_FEATURE(PORT_POWER)。之後每次 `usbh_kbd_open` 掃一遍埠：GET_STATUS 看有沒有插東西；有的話等 100 ms
   去彈跳 → SET_FEATURE(PORT_RESET) → 等 C_PORT_RESET → 從狀態讀速度（低速 / 全速 / 高速）→ 列舉
   （位址 = 1 + 埠號）→ 第 7 步。不是鍵盤或失敗的埠先跳過，拔掉再插才重試。
7. **鍵盤**：在組態裡找 HID 介面（優先 boot keyboard：class 3 / subclass 1 / protocol 1）與它的中斷 IN 端點
   → SET_CONFIGURATION → SET_PROTOCOL(boot) → SET_IDLE(0)（只在按鍵變化時回報）。
8. **讀按鍵**：在中斷 QH 掛一個 IN qTD；鍵盤沒變化時回 NAK，有變化才回 8 byte 的 boot report（byte 0
   修飾鍵、byte 2 ~ 7 按著的鍵）。拿到就重新掛下一個。鍵盤接在 hub 上時，每 0.5 s 再問一次 hub 那個埠還插著沒。
9. **錯誤或拔掉**：`kbd` 的按鍵與 bit 6 清 0。鍵盤接在 hub 上就保留 hub、重新掃埠；直接插在 root port 或 hub
   本身拔掉就從第 1 步重來。

**split transaction**：hub 是高速的，後面的低速 / 全速鍵盤要經 hub 的 transaction translator（TT）。QH 的
endpoint capabilities 填 hub 位址與埠號，控制器自己送 start-split / complete-split：

| QH | 放在 | EPS | 控制端點旗標 C | S-mask / C-mask |
|---|---|---|---|---|
| `qh_ctrl`（hub 後面的低速 / 全速裝置） | async | 01 / 00 | 1 | 0 / 0 |
| `qh_per`（hub 後面的低速 / 全速鍵盤） | periodic | 01 / 00 | 0 | `0x01` / `0x1C`：microframe 0 送 start-split，2 ~ 4 收 complete-split |
| `qh_per`（hub 後面的高速鍵盤） | periodic | 10 | 0 | `0x01` / 0（不用 split） |
| `qh_int`（直接插 root port） | async | 01 / 00 | 0 | 0 / 0（走控制器內建的 TT，`TTCTRL` 的 hub 位址 0） |

中斷端點經 TT 時一定要放在 periodic schedule：放在 async schedule 的 split 會被當成 bulk，而低速裝置不能做
bulk。

刻意的簡化與限制：

- 直接插在 root port 時中斷端點放在 async schedule（線上看到的 IN token 和 periodic 一樣，只是輪詢得比較勤）。
  EGO-XZ7 的 J2 後面固定有 hub，這條路徑上板用不到。
- 只支援一層 hub：hub 後面再接 hub（例如帶 USB 孔、有內建 hub 的鍵盤）不會被當成鍵盤。
- 鍵盤接在 hub 上時插拔靠每 0.5 s 問一次埠狀態偵測，沒用 hub 的狀態變化中斷端點。
- 用 boot protocol，所以同時最多 6 個鍵（boot report 的上限），兩個人一起按 W、↑ 等完全沒問題。
- QH 的 overlay 保留 DT（DATA0 / DATA1 交替）位元，清掉的話每隔一個報告會被當成重送丟掉。
- `main()` 一開始就把 D-cache 關掉，QH、qTD、資料緩衝都不必手動清 cache。

除錯訊息從 UART1（板上的 USB-UART，115200 8N1）印出：PHY ID、port reset 後的 `PORTSC` 與速度、裝置
VID / PID、HID 介面與端點，以及每次按鍵變化。

### 12.5 建置與開機

板子設定（《EGO-XZ7 硬體手冊》V1.2 圖 17）：USB 旁的指撥開關 **S11** 與跳線 **JP11** 都要在
**HOST / OTG** 那一邊，J2 才會供 5V 給鍵盤。

```text
.\Manage-FPGA.ps1 create HW6                                    # 建 Vivado 專案（含 block design）
vivado -mode batch -source HW6/Build-Hardware.tcl                # bitstream + vivado/HW6/HW_6.hdf
C:\Xilinx\SDK\2018.3\bin\xsct.bat HW6/sw/Build-Software.tcl      # usb_kbd.elf、fsbl.elf、BOOT.bin
```

兩種開機方式：

| 方式 | 做法 |
|---|---|
| SD 卡 | 把 `vivado/HW6/sdk/BOOT.bin` 複製到 FAT32 SD 卡根目錄，開機模式跳線設成 SD |
| JTAG | 開機模式設成 JTAG，執行 `xsct.bat HW6/sw/Run-JTAG.tcl`：燒 bitstream、`ps7_init`、載入並執行 `usb_kbd.elf` |

開機後 LD2 每 250 ms 閃一次表示 PS 程式在跑；插上鍵盤、列舉完成後 LD1 亮。

## 13. 板對板連線（⑫）

### 13.1 接線

![接線與封包時序](docs/link.svg)

用 **JA2（Pi-CON）**：板子左邊 2×20 的樹莓派相容排針（《EGO-XZ7 硬體手冊》V1.2 §4.16、圖 25、表 17），
腳位排法和樹莓派相同，28 根 IO 都接 PL（3.3V）。第 1、17 腳 +3.3V，第 2、4 腳 +5V，
第 6、9、14、20、25、30、34、39 腳 GND。

[JA2 完整腳位圖（40 腳）](docs/ja2-pinout.svg)

| JA2 | FPGA | 用途 |
|---|---|---|
| 18 | AB1（`GPIO_24`） | `link`：兩塊板子的第 18 腳互接 |
| 20 | GND | 兩塊板子的第 20 腳互接（**一定要接**，否則沒有共同的參考電位） |
| 1、17、2、4 | +3.3V、+3.3V、+5V、+5V | **不要接**：兩塊板子的電源接在一起會互相灌電 |

選第 18 腳的理由：第 18、20 腳在同一排（偶數排）相鄰，第 20 腳就是 GND，兩條杜邦線可以用一個 2 pin 的杜邦頭
並排插；第 18 腳的 `GPIO_24` 是一般 IO，沒有板上的上拉電阻或其他功能。

原本用的是 **J11 通用擴展 IO**（2×10，有外框，手冊圖 20、表 13）的第 18 腳（AB22）。上板時線插在 JA2，
所以改用 JA2，腳號一樣是 18、20。

### 13.2 線路層（`HW_6_serial`）

- **開汲極**：`link <= '0' when drive_low = '1' else 'Z'`，xdc 設 `PULLUP true`。設計**從不輸出 '1'**，
  高電位只靠兩邊 FPGA 的內部上拉（兩個並聯，約 5 ~ 20 kΩ）。兩塊板子同時送，最壞也只是一起拉低。
- **位元格式**：和 UART 相同，閒置 1、起始位元 0、8 個資料位元（LSB 先）、停止位元 1，byte 之間不留空。
  `LINK_BIT_CYCLES = 2000`：50 kbps，一個位元 20 µs。上拉加上杜邦線的電容，上升時間約 1 ~ 3 µs，
  在位元中間（10 µs）取樣很寬裕。
- **接收**：線先過兩級同步（另一塊板子的時脈和本板無關）；看到下降緣後半個位元再確認一次是 0（濾掉雜訊），
  之後每個位元的中間取樣；停止位元一定要是 1。每個 byte 都從起始位元重新對齊，所以兩塊板子各自 ±50 ppm 的
  振盪器差異沒有影響。byte 之間超過 2 個位元沒有下一個起始位元就丟掉整包。自己在送的時候不收。
- **閒置要多長**：封包裡最長會有 **9 個位元**連續是 1（資料 `0xFF` 的 8 個位元加停止位元），所以「線閒置」一定要
  比 9 個位元長，否則會把封包中間的一段 1 當成兩包之間的空檔。接收端在 reset、送完、收到壞封包之後，要等線連續閒置
  **10 個位元**（`ARM_BITS`）才開始等起始位元；送之前要連續閒置 **12 個位元**（`IDLE_BITS`，一定比 `ARM_BITS` 長，
  接收端先準備好）。兩者都保證只在兩包之間開始收或送。

  原本是「接收端閒置 1 個位元、送之前閒置 3 個位元」：模擬時一塊板子在遊戲中按 BTNC，它的接收端在對方封包的中間
  開始等，又在一段連續的 1 裡判斷線閒置、插進去送；對方送 1 卻讀到 0，判定碰撞放棄，之後換它插進這一塊的封包中間……
  兩邊每一幀都互相打斷，永遠送不完一包、連不回來。改成 10 / 12 個位元後不會再發生（§15.3 的「一邊 BTNC」）。
- **封包**：標頭 byte + 7 byte + CRC-8，共 9 byte（90 位元，1.8 ms）。左方的標頭 `0xA6`、右方 `0x59`，
  不認得的標頭整包丟掉。CRC-8 多項式 0x07、初值 0xFF，依線上送出的順序逐位元計算，涵蓋標頭與資料。
- **兩塊同時開始送（碰撞）**：兩塊都等線閒置才送，只有在同一個 clk 附近（同步器的幾十 ns 內）一起開始才會撞。
  線是 wired-AND，送 1（放開）卻在位元中間讀到 0 的一方放棄、等線再閒置後重送；送 0 的一方完全沒被干擾，封包照樣
  完整送到。兩個標頭的第一個位元就不同（`0xA6` LSB 先送是 0、`0x59` 是 1），所以一定在第一個位元分出勝負。

### 13.3 確認之前不拉線

這是需求的重點：線上可能接著還沒開機、正在設定、SW1 撥錯，甚至燒了別的設計的板子。設計分幾層保護：

| 層 | 做法 | 防的是 |
|---|---|---|
| 電氣 | 開汲極，只拉低、不推高 | 兩塊 HW6 同時送時短路（推挽對推挽） |
| 線路層 | 線要連續閒置 `IDLE_BITS`（12）個位元才准送；接收端要閒置 10 個位元才開始收；正在收封包時不准送（§13.2） | 打斷對方正在送的封包 |
| 線路層 | 拉低後 `LINK_SETTLE`（2 µs）線還是 1 → 放開、`fault` 鎖住、LD5 亮，到 BTNC 之前不再拉 | 對面腳位是推挽輸出、正在推高電位（燒了別的設計、接錯腳） |
| 協定 | `LINK_LOST_FRAMES`（30）幀內沒收到對方的封包（剛開機、線沒接、對方沒開機或斷線），每 `LINK_PROBE_FRAMES`（8）幀才探測一次（一包 1.8 ms，佔空比約 1.3 %）；收到對方的封包之後才每幀送 | 對面沒接、沒開機時一直拉線 |
| 協定 | 收到和自己同一方的標頭 → `conflict`、LD5 亮、不再送，直到收到另一方的封包（SW1 撥回來）或 BTNC | 兩塊撥成同一方 |
| 協定 | 開局同步（§13.6）：兩塊都確認聽到對方之後，遊戲才開始 | 只有一塊在跑 |

推高偵測最壞的情況：對面推挽輸出 1、我方拉低 2 µs（加同步的 3 個 clk），兩邊的輸出級對拉，LVCMOS33 12 mA 的
輸出級短時間撐得住；之後再也不拉。

### 13.4 時序

兩塊板子各自在自己的 `frame_tick` 之後送一包（一幀 16.8 ms）：

| 時間（相對本板 `frame_tick`） | 內容 |
|---|---|
| 0 | 執行這一幀（輸入都到了的話）、記下本板的輸入，`tx_pend` 設起來 |
| 線閒置 12 個位元（240 µs）之後 | 送封包：9 byte × 10 位元 × 20 µs = 1.8 ms |
| 其他時間 | 收對方的封包（對方的 `frame_tick` 和本板無關，任何時候都可能來） |

一幀之內線上最多兩包加上兩段閒置（約 4.1 ms），其餘時間閒置。兩塊板子的 `frame_tick` 相位任意，對方的封包剛好在送的時候，
本板就等它送完再送。

### 13.5 lockstep（`HW_6_link`）

兩塊板子跑同一份遊戲邏輯，只要**每一幀送進遊戲的左右方輸入完全相同、起點相同**，算出來的結果就完全相同
（HW5 的遊戲沒有任何從外面來的隨機性：發球方向取自它自己的幀計數，起始球速由輸入決定）。

每一幀的輸入 5 bit：bit 0 上、bit 1 下、bit 2 發球（上一次記錄之後按過）、bit 3 SW3、bit 4 SW2。遊戲的起始球速與多球模式
都用左方的 SW3、SW2，兩塊板子才會一致。

| 暫存器 | 意思 | 開局時 |
|---|---|---|
| `G` | 下一個要執行的遊戲幀 | 0 |
| `NL` | 本板已經記下的最新一幀 | `INPUT_DELAY − 1` |
| `RK` | 對方的輸入已經連續收到哪一幀 | `INPUT_DELAY − 1` |
| `lbuf`、`rbuf` | 本板、對方每一幀的輸入，以幀號的低 4 bit 為索引（16 格） | 全 0 |

開局時兩塊板子都把第 0 ~ `INPUT_DELAY − 1` 幀的兩方輸入當成「沒按」，所以不用等對方就能先跑這幾幀，兩邊仍然一致。
每個 `frame_tick`：

```text
exec    = G <= RK                                   第 G 幀兩方的輸入都到了
exec    → game_tick；左方輸入 = 左方板子的 lbuf[G] / 右方板子的 rbuf[G]（右方相反）；G ← G + 1
否則    → 這一幀停住（畫面停一幀），等對方
NL + 1 <= G' + INPUT_DELAY → 記下本板目前的輸入：lbuf[NL + 1] ← 輸入，NL ← NL + 1（G' 是執行後的 G）
然後送封包：最新的 8 幀本板輸入（NL − 7 ~ NL）
```

- 本板的輸入延遲 `INPUT_DELAY`（2）幀才執行：在第 G 幀記下的輸入用在第 G + 2 幀。對方的封包 1.8 ms 就到，
  通常不必等，兩塊板子同時執行同一幀。
- 收到對方的封包（最新幀 n）：`n − RK` 在 1 ~ 8 之間就把那 8 幀寫進 `rbuf`、`RK ← n`；是舊的就丟掉。
  因為兩邊互相等，落後永遠不超過 `2 × INPUT_DELAY + 1`（5）幀，所以封包帶 8 幀就夠：中間掉了幾包，下一包會補上。
  真的接不上（超過 8 幀）不該發生，發生了就重新開局（§13.6）。
- 兩塊板子的振盪器有誤差（±50 ppm），快的那塊大約每幾分鐘會多停一幀等對方，看不出來。
- 斷線：湊不齊輸入，兩邊都停在原地（最多比對方多跑 5 幀）；接回來後封包補上缺的幀，接著玩。

封包（標頭之後的 7 byte，bit 從標頭後的第一個 bit 算起）：

| bit | 內容 |
|---|---|
| 0 | `run`：已經開局 |
| 1 | `heard`：這次開局同步之後聽過對方的同步封包 |
| 7 .. 2 | 0 |
| 15 .. 8 | `n` = `NL`：這一包最新的幀號（8 bit，會繞回） |
| 5i + 20 .. 5i + 16 | 第 `n − i` 幀的本板輸入（i = 0 ~ 7） |

### 13.6 開局同步

兩塊板子必須從同一個起點（遊戲 reset、`G = 0`）開始。開局同步時（SYNC）遊戲停在 reset（`game_rst`），封包帶
`run = 0`；開局之後（RUN）帶 `run = 1`。

```text
SYNC 收到對方 run = 0：heard ← 1；對方 heard = 1 → RUN
SYNC 收到對方 run = 1：自己 heard = 1 才 → RUN
RUN  收到對方 run = 0、heard = 0 → 對方剛開機或按了 BTNC：回到 SYNC（heard ← 1）
RUN  收到對方 run = 0、heard = 1 → 對方在等我的 RUN 封包，不用理
RUN  幀號接不上 → 回到 SYNC（heard ← 0）
```

- 「對方 heard = 1」表示對方是在**我這次 SYNC 之後**才聽到我的，所以兩邊都是剛開始的新一局；用舊的 RUN 封包不會
  讓剛開機的板子接到一局舊的遊戲（它的 heard 還是 0）。
- 一般開機：A 送 `run = 0、heard = 0` → B 聽到，heard = 1，送 `run = 0、heard = 1` → A 進入 RUN，送 `run = 1` →
  B（heard = 1）進入 RUN。兩邊都從第 0 幀開始。
- 一塊按 BTNC：它回到 SYNC、heard = 0 → 另一塊收到後也回到 SYNC（heard = 1）→ 照上面的流程一起重新開局。
- SW1 改變等同 BTNC。
- SW0 撥下經兩級同步後，本板立即放開連線腳並停止收發。在下一個 `frame_tick` 回到單機預覽。對方若仍啟用，
  會在 `LOST_FRAMES` 後顯示斷線並繼續定期探測；SW0 撥回後，由開局同步讓兩板從第 0 幀開始新的一局。
- **只在 `frame_tick` 生效**：協定的 RUN / SYNC 隨時會變（封包任何時候都可能到），但遊戲看的是 `act`，它只在本板的
  `frame_tick` 取 RUN：開局後第一個 `frame_tick` 把 `act` 設起來、下一個才執行第 0 幀；回到 SYNC 時遊戲也等到
  `frame_tick` 才 reset，畫面不會在中間被改掉。同一幀裡回到 SYNC 又馬上開局時，`restart` 讓 `act` 一定先掉一次，
  遊戲一定從 reset 開始。只有本板的 BTNC 會立刻 reset。
- `link_up = act 且 LINK_LOST_FRAMES 幀內收過對方的封包 且 沒有 fault`。沒連線時兩邊的中線變紅、LD4 熄。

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

畫面另存成 PPM（`frame_wait.ppm`、`frame_solo.ppm`、`frame_link.ppm`、`frame_play.ppm`）。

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

實作結果（Vivado 2018.3，place & route 後，含 PS 的 AXI GPIO 與 interconnect）：1986 LUT、1460 FF（HW5 是 1193、862，
多出來的是 ⑫ 連線、第二顆球、單機預覽與連線診斷），沒有用 DSP、BRAM；100 MHz 下 WNS +0.39 ns、WHS +0.02 ns，沒有 latch，沒有 critical
warning。`link` 實作成 AB1 的雙向 IO（LVCMOS33、PULLUP）。

加上第二顆球之後，HW5 就最緊的擊球判定（`ball_y` → 撞牆後的 `ny` → 與球拍比較 → `hit` → 球的暫存器致能）變成
15 級邏輯、WNS −0.34 ns。這段組合邏輯的輸入（球與球拍的暫存器）只在 `frame_tick` 改變，所以 `HW_6_ball` 把判定結果
（`nx`、`ny`、撞牆後的 `vy`、是否穿過擊球面、是否重疊、是否出界、`zone`、加速後的 `spd`）每拍存進 `r_*` 暫存器，
下一個 `frame_tick` 才用：一幀有上百萬拍，結果早就穩定，行為完全不變（`HW_6_game_tb` 的比對與統計數字和改之前完全相同）。
現在最差的路徑是 `ball_y` → `r_zone`，13 級邏輯。

## 17. 待確認

| 項目 | 目前規格 | 說明 |
|---|---|---|
| 上板：連線 | JA2-18 互接、JA2-20 GND 互接，50 kbps | 上板確認兩邊 LD4 亮、中線變灰、兩個螢幕同一局；杜邦線很長（> 1 m）或環境雜訊大時，可以把 `LINK_BIT_CYCLES` 調大 |
| 外接上拉 | 只用 FPGA 內部上拉 | 上升時間不夠時，在線上加一顆 4.7 kΩ 到其中一塊的 JA2 第 1 腳（+3.3V）；不能接 +5V |
| 保護電阻 | 沒有 | 擔心對面燒錯設計時，線上串一顆 330 Ω ~ 1 kΩ：推挽對拉的電流限在 10 mA 以下，對 50 kbps 沒影響 |
| 輸入延遲 | 2 幀（約 34 ms） | 線很乾淨時可以試 1 幀；掉包多時調 3 |
| 斷線中 | 兩邊遊戲停住等對方 | 也可以改成斷太久就重新開局 |
| USB 鍵盤 | 同 HW5 | 已上板確認：鍵盤（`0461:0010`，low speed）接在 GL850A 的 port 3，列舉成功、↑ ↓ ← → 都讀得到 |
| 球拍手感、加速、勝分、顏色 | 同 HW5 | 上板後調 `PADDLE_SPEED`、`SPEEDUP_HITS`、`VX_MAX`、`WIN_SCORE` |
