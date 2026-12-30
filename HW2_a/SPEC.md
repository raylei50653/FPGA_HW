# HW2_a 呼吸燈規格（白板架構版）

8 顆 LED、按鈕切換模式、有 [Gamma 校正](https://zh.wikipedia.org/zh-tw/伽瑪校正)的版本見 [HW2](../HW2/SPEC.md)。

## 1. 需求

| 編號 | 需求 |
|---|---|
| R1 | 照課堂白板的架構：FSM1 控制亮暗方向，HW1 的雙計數器產生 [PWM](https://zh.wikipedia.org/zh-tw/脈衝寬度調變) |
| R2 | LED 平滑地漸亮、漸暗，每 1/30 s 走一階，一次呼吸 2 s |
| R3 | PWM 週期固定，可以全亮與全暗，沒有殘缺的脈波 |

條件：

- 目標板 e-elements EGO-XZ7（`xc7z020clg484-1`，100 MHz），腳位見 `constraints/HW_2_a.xdc`
- Top 模組 `HW_2_a`，語言 [VHDL](https://zh.wikipedia.org/zh-tw/VHDL)（`ieee.numeric_std`）
- 全同步設計、單一時脈域。時序控制用單拍致能脈衝（`pwm_end`、`step`），不產生衍生時脈

## 2. 架構

![HW2_a 架構圖](docs/architecture.png)

| 區塊 | 功能 | 檔案 |
|---|---|---|
| FSM1 | 兩狀態 Moore [FSM](https://zh.wikipedia.org/zh-tw/有限狀態機)，決定要變亮還是變暗 | `HW_2_a.vhd` 區段 1、2 |
| `upbnd1` / `upbnd2` | 亮、暗兩段的長度，和固定為 `MAX`；每一階依 FSM1 `++` / `--` | `HW_2_a.vhd` 區段 3 |
| HW1 雙計數器 | 輪流數亮、暗兩段，形成 PWM；獨立 entity，實例化為 `hw1 : HW_1_pwm` | `HW_1_pwm.vhd` |
| PWM counter | 數 PWM 週期，每 1/`STEP_HZ` 秒送出 `step`，讓亮度走一階 | `HW_2_a.vhd` 區段 5 |

## 3. 介面

### 3.1 Generic

| 名稱 | 型別 | 預設值 | 說明 |
|---|---|---|---|
| `CLK_FREQ_HZ` | positive | 100_000_000 | 系統時脈 |
| `MAX` | positive | 30 | 亮度階數，也是 PWM 週期的 clk 數（`upbnd1 + upbnd2`） |
| `STEP_HZ` | positive | 30 | 每秒走幾階 |
| `LED_ACTIVE_LOW` | boolean | false | LED 低電位點亮時設為 true |

內部常數 `STEP_PERIODS = CLK_FREQ_HZ / (STEP_HZ × MAX)` 是每一階撐的 PWM 週期數，elaboration 時以 `assert` 檢查至少為 1。

### 3.2 Port

| 名稱 | 方向 | 寬度 | 說明 |
|---|---|---|---|
| `clk` | in | 1 | 系統時脈 |
| `reset` | in | 1 | 同步 reset，高電位有效（與 HW1 相同） |
| `led` | out | 1 | PWM 輸出 |

## 4. FSM1（亮暗方向）

![FSM1 狀態機](docs/fsm.png)

- reset 後是全暗並進入 `DIMMING`，下一拍就因「已最暗」轉到 `BRIGHTENING`，從暗開始漸亮。
- `upbnd` 另有邊界保護：`upbnd1` 不超過 `MAX`、不低於 0，兩者和恆為 `MAX`。

亮度依序走過 $`0, 1, \dots, \mathrm{MAX}, \mathrm{MAX}-1, \dots, 1, 0, 1, \dots`$ ，每階撐 1/`STEP_HZ` 秒，最亮與最暗各停一階。單程 1 s，一次呼吸：

```math
T = \frac{2 \times \mathrm{MAX}}{\mathrm{STEP\_HZ}} = \frac{2 \times 30}{30} = 2\,\text{s}
```

## 5. HW1 雙計數器 PWM（`HW_1_pwm`）

沿用 HW1 的寫法（狀態暫存器、下一狀態邏輯、count1、count2 分開），把固定的上限換成輸入。Generic 只有 `MAX`。

| Port | 方向 | 說明 |
|---|---|---|
| `clk` / `reset` | in | 與 top 共用 |
| `upbnd1`、`upbnd2` | in | 亮、暗的 clk 數（0 ~ `MAX`，和須為 `MAX`） |
| `led_on` | out | 目前在 `COUNT1_STATE`（亮） |
| `pwm_end` | out | PWM 週期最後一拍 |

| 狀態 | 動作 | LED |
|---|---|---|
| `COUNT1_STATE` | count1 由 0 數滿 `upbnd1` 個 clk | 亮 |
| `COUNT2_STATE` | count2 由 0 數滿 `upbnd2` 個 clk | 暗 |

```math
\begin{aligned}
\text{PWM 週期} &= \mathrm{upbnd1} + \mathrm{upbnd2} = \text{MAX 個 clk} \\
\mathrm{duty} &= \mathrm{upbnd1} / \mathrm{MAX}
\end{aligned}
```

預設 PWM 週期 30 clk = 300 ns，約 3.33 MHz。duty 是 0 ~ 100%，共 `MAX` + 1 階。

- **上限為 0 的那一段直接跳過**：`upbnd1 = 0` 時整個週期全暗，`upbnd2 = 0` 時全亮，週期仍是 `MAX`。`upbnd2 = 0` 時由 count1 數滿產生 `pwm_end`。
- **影子暫存器**：`pwm_end` 時把 `upbnd1` / `upbnd2` 鎖進內部的 `b1` / `b2`，整個週期只用這組值，不會產生殘缺脈波。同一拍決定下一週期從亮或暗開始。
- **延遲一個 PWM 週期**：`step` 與 `pwm_end` 同拍，影子暫存器鎖到的是更新前的值，新亮度下一個 `pwm_end` 才生效（300 ns，看不出來）。這樣 `HW_1_pwm` 不必知道 FSM1 的內部訊號。
- LED 直接由狀態暫存器產生，不經組合邏輯，沒有毛刺。
- PWM 頻率是 `CLK_FREQ_HZ / MAX`。

## 6. PWM counter（1/STEP_HZ 秒節拍）

`pwm_cnt` 每個 `pwm_end` 加 1，數到 `STEP_PERIODS − 1` 時送出 `step` 並歸零。

預設 `STEP_PERIODS = 100_000_000 / (30 × 30) = 111_111`，每階 111_111 × 30 clk ≈ 33.3 ms。整數除法捨去餘數，誤差 < 0.001%。

## 7. Reset

`reset = '1'` 時 FSM1 回到 `DIMMING`、`upbnd1 = 0`、`upbnd2 = MAX`；HW1 回到 `COUNT2_STATE`、`b1 = 0`、`b2 = MAX`，計數器歸零，LED 熄滅。放開 reset 的下一拍就是第一個 PWM 週期的開始。

## 8. 驗收

兩個測試檔都用縮小的參數：`MAX = 8`、`STEP_HZ = 30`、`CLK_FREQ_HZ = 720`（`STEP_PERIODS = 3`）。每個亮度連續 3 個 PWM 週期，一個週期 80 ns，一次呼吸 16 × 3 × 80 ns = 3.84 µs。

- `HW_2_a_tb`：看波形用（Vivado 專案的模擬 top），跑約 3 次呼吸，11700 ns。可以加入 `uut` 的 `fsm1_state`、`upbnd1`、`upbnd2`，與 `uut/hw1` 的 `state`、`b1`、`b2`。
- `HW_2_a_check_tb`：執行 `run all`，全部符合才印出 PASS（xsim 2018.3 已通過）。同時測一般版與 `LED_ACTIVE_LOW = true` 版。

| 需求 | 項目 | 怎麼確認 |
|---|---|---|
| R2 | [三角波](https://zh.wikipedia.org/zh-tw/三角波) | 第 p 個週期（p ≥ 1）亮的 clk 數 = `level((p − 1) / STEP_PERIODS)`，p = 0 為 0；`level` 為 0 → `MAX` → 0，檢查兩次完整呼吸 |
| R3 | 單一脈波 | 每個週期只在開頭連續亮，其餘暗 |
| R3 | PWM 週期 | 以 `MAX` 個 clk 切窗，每窗的亮暗排列都正確 |
| R3 | 最亮／最暗 | 包含全亮（`MAX`）與全暗（0）的週期 |
| — | reset、極性 | reset 期間熄滅；漸亮途中 reset 後從最暗重新開始；低電位有效版恰為反相 |

R1 由架構確認。

## 9. 腳位（EGO-XZ7）

取自 Vivado 內建 board file（`EGO-XZ7/1.1/part0_pins.xml`）：

| Port | 板上元件 | 腳位 | IOSTANDARD | 備註 |
|---|---|---|---|---|
| `clk` | System clock 100 MHz | Y9 | LVCMOS33 | `create_clock -period 10` |
| `reset` | BTNC（中間按鈕） | P16 | LVCMOS25 | 按下為高電位 |
| `led` | LD0 | T22 | LVCMOS33 | 高電位點亮，`LED_ACTIVE_LOW = false` |

## 10. 可以調整的地方

- PWM 約 3.33 MHz。若 LED 跟不上，加大 `MAX`（階數變多、單程變長），或加 clk 致能前除頻。
- `MAX`、`STEP_HZ` 照白板設定（每階撐 1/30 s），要改呼吸快慢就調這兩個。
