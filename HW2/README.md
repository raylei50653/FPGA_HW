# HW2 8 顆 LED 呼吸燈

成果影片：[在 YouTube 觀看](https://youtu.be/cXtD-yu5VEk)

用 [PWM](https://zh.wikipedia.org/zh-tw/脈衝寬度調變) 讓 8 顆 LED 平滑地漸亮、漸暗，約 2 秒一個循環。按鈕可以切換同步呼吸或流水、最亮時停多久，以及呼吸或恆亮。

需求與規則見 [SPEC.md](SPEC.md)，電路作法見[設計細節](docs/design.md)。照課堂白板架構做的單色版本在 [HW2_a](../HW2_a/README.md)。

## 操作

| 按鈕 | 短按 | 長按 1 秒 |
|---|---|---|
| BTNU（上） | 模式：同步呼吸 → 流水（LD0 往 LD7）→ 流水（LD7 往 LD0） | 回到同步呼吸 |
| BTNL（左） | 最亮停留佔比：0% → 25% → 50% → 75% | 回到 0% |
| BTNR（右） | 呼吸 ↔ 恆亮 | 回到呼吸 |
| BTNC（中） | reset | |

## 架構

![HW2 架構圖](docs/architecture.png)

亮度 [FSM](https://zh.wikipedia.org/zh-tw/有限狀態機) 產生一條呼吸波形，存進歷史 RAM。8 顆 LED 各自讀出不同時間點的值，經 [Gamma 校正](https://zh.wikipedia.org/zh-tw/伽瑪校正)後變成 PWM。Gamma 校正是因為人眼對亮度的感受不是線性的，不校正會覺得燈很快就變亮。同步模式時 8 顆讀同一筆；流水模式時相鄰兩顆差 1/8 個週期，亮光就會流動。

## 使用

```powershell
.\Manage-FPGA.ps1 create HW2
```

```powershell
.\Manage-FPGA.ps1 open HW2
```

上板：在 Vivado 按 Generate Bitstream，完成後用 Hardware Manager 燒錄。

模擬：在 Tcl Console 執行 `run all`，約 2.61 ms 後印出 PASS / FAIL。

專案建在 `vivado/HW2/HW2.xpr`，已存在時不要重複執行 `create`。

> **不要對 HW2 執行 `import`。** 舊專案（`project_1`、`project_2`）裡的 `HW_2.vhd` 是改版前的 RGB 版，會蓋掉這裡的檔案。

自己在 Vivado 加檔案時，要把 `HW_2_tb.vhd` 的 File Type 設為 VHDL 2008（Source File Properties → Type），否則無法編譯。

## 檔案

| 路徑 | 內容 |
|---|---|
| `src/HW_2.vhd` | 設計原始碼 |
| `sim/HW_2_tb.vhd` | 自我檢查測試檔（VHDL 2008，xsim 2018.3 已通過） |
| `constraints/HW_2.xdc` | EGO-XZ7 腳位檔 |
| `Create-Project.tcl` | 建立 Vivado 專案（測試檔設為 VHDL 2008、模擬時間 2700 us） |
| `Import-FromVivado.ps1` | 從舊專案匯入，這份作業不要用 |
