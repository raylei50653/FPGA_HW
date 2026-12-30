# HW1 雙計數器狀態機

用一個兩狀態 [FSM](https://zh.wikipedia.org/zh-tw/有限狀態機) 輪流驅動兩個計數器：Count1 從 0 上數到 9，換 Count2 從 253 下數到 17，再回到 Count1。

![HW1 架構圖](docs/architecture.svg)

| 狀態 | 動作 | 什麼時候換狀態 |
|---|---|---|
| `COUNT1_STATE` | `count1` 由 0 上數，`count2` 停在 253 | `count1` 數到 9 |
| `COUNT2_STATE` | `count2` 由 253 下數，`count1` 停在 0 | `count2` 數到 17 |

一個循環共 247 個 clk。`reset` 為同步、高電位有效，之後從 `COUNT1_STATE` 開始。

## 使用

```powershell
.\Manage-FPGA.ps1 create HW1
```

```powershell
.\Manage-FPGA.ps1 open HW1
```

設計在 `src/HW_1.vhd`，測試檔在 `sim/HW_1_tb.vhd`（模擬 3000 ns，約 1.2 個循環）。這份作業只有模擬，沒有腳位檔。
