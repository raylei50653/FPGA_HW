# HW1 雙計數器狀態機

用一個兩狀態 [FSM](https://zh.wikipedia.org/zh-tw/有限狀態機) 輪流驅動兩個計數器：Count1 從 0 上數到 9，換 Count2 從 253 下數到 17，再回到 Count1。
目的是練習 [VHDL](https://zh.wikipedia.org/zh-tw/VHDL) 同步設計的基本寫法：狀態暫存器、下一狀態邏輯、受狀態致能的計數器分開撰寫。

![HW1 架構圖](docs/architecture.png)

| 狀態 | 動作 | 什麼時候換狀態 |
|---|---|---|
| `COUNT1_STATE` | `c1` 由 0 上數到 9，`c2` 保持 253 | `c1 = 9`，`c1` 歸零 |
| `COUNT2_STATE` | `c2` 由 253 下數到 17，`c1` 保持 0 | `c2 = 17`，`c2` 回到 253 |

- 一個循環為 10 + 237 = 247 個 clk。
- 單一時脈域。reset 後回到 `COUNT1_STATE`、`c1 = 0`、`c2 = 253`。
- 目標器件 `xc7k70tfbv676-1`，Top 模組 `HW_1`。這份作業只有模擬，沒有腳位檔。

| Port | 方向 | 寬度 | 說明 |
|---|---|---|---|
| `clk` | in | 1 | 系統時脈 |
| `reset` | in | 1 | 同步 reset，高電位有效 |
| `count1` | out | 4 | Count1 目前值 |
| `count2` | out | 8 | Count2 目前值 |

## 使用

```powershell
.\Manage-FPGA.ps1 create HW1
```

```powershell
.\Manage-FPGA.ps1 open HW1
```

專案建在 `vivado/HW1/HW1.xpr`，已存在時不要重複執行 `create`。要從舊專案匯入，見[根目錄說明](../README.md#從舊專案匯入)。

## 檔案

| 路徑 | 內容 |
|---|---|
| `src/HW_1.vhd` | 設計原始碼 |
| `sim/HW_1_tb.vhd` | 測試檔：10 ns 時脈，reset 2 拍後放開，模擬 3000 ns（約 1.2 個循環） |
| `Create-Project.tcl` | 由本目錄原始碼建立 Vivado 專案 |
| `Import-FromVivado.ps1` | 從舊 Vivado 專案匯入 HW1 檔案 |
