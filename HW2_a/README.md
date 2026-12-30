# HW2_a 呼吸燈（白板架構版）

照課堂白板的架構做單色呼吸燈：FSM1 決定要變亮還是變暗，HW1 的雙計數器負責產生 [PWM](https://zh.wikipedia.org/zh-tw/脈衝寬度調變)。LED 1 秒漸亮、1 秒漸暗，亮度共 31 階。

需求與設計見 [SPEC.md](SPEC.md)。8 顆 LED、可用按鈕切換模式的版本在 [HW2](../HW2/README.md)。

## 架構

![HW2_a 架構圖](docs/architecture.png)

| 區塊 | 功能 |
|---|---|
| FSM1 | 變亮時 `upbnd1` 加 1、`upbnd2` 減 1，變暗時相反；到底就換方向 |
| `upbnd1` / `upbnd2` | 一個 PWM 週期裡亮、暗各佔幾個 clk，兩者的和固定 |
| HW1 雙計數器 | 先數 `upbnd1`（亮）再數 `upbnd2`（暗），不斷重複就是 PWM |
| PWM counter | 每 1/30 秒讓亮度走一階 |

輸入只有 `clk` 和 `reset`（BTNC），輸出接 LD0。PWM 週期 30 clk（約 3.33 MHz），只在週期交界更新亮度。

## 使用

```powershell
.\Manage-FPGA.ps1 create HW2_a
```

```powershell
.\Manage-FPGA.ps1 open HW2_a
```

上板：在 Vivado 按 Generate Bitstream，完成後用 Hardware Manager 燒錄。

模擬有兩個測試檔：

- `HW_2_a_tb`：看波形用，Run Behavioral Simulation 預設跑這個（11700 ns）。要看哪些訊號見 SPEC §8，可從 Scope 拖進波形。
- `HW_2_a_check_tb`：自動檢查。把它設成 sim_1 的 top 後執行 `run all`，會印出 PASS / FAIL。

專案建在 `vivado/HW2_a/HW2_a.xpr`，已存在時不要重複執行 `create`。這一版只存在於 Git，不需要 `import`。

## 檔案

| 路徑 | 內容 |
|---|---|
| `src/HW_2_a.vhd` | Top：FSM1、`upbnd1` / `upbnd2`、PWM counter，實例化 HW1 |
| `src/HW_1_pwm.vhd` | HW1 雙計數器改為 PWM（上限由 port 輸入） |
| `sim/HW_2_a_tb.vhd`、`sim/HW_2_a_check_tb.vhd` | 看波形、自動檢查 |
| `constraints/HW_2_a.xdc` | EGO-XZ7 腳位檔 |
| `Create-Project.tcl` | 建立 Vivado 專案 |
