# HW6 雙板對打乒乓球

成果影片：[在 YouTube 觀看](https://youtu.be/nqjtZlq2E7Q)

把 HW5 的乒乓球拆到兩塊 EGO-XZ7 上，兩個人各看自己的螢幕、各用自己的鍵盤對打同一局。
兩塊板子之間只接**一條訊號線和一條地線**。

兩塊板子燒同一份 bitstream，也都跑完整的遊戲。線上只傳玩家的按鍵，兩邊每一幀都用相同的按鍵推進遊戲，
所以畫面永遠一致（[lockstep](https://en.wikipedia.org/wiki/Netcode#Delay-based)）。設計細節見 [SPEC.md](SPEC.md)。

![模擬畫面](docs/sim_play.png)

## 接線

接在 **JA2**，也就是板子左邊 2×20 的 Pi-CON 排針，不是有外框的 J11。用兩條母對母[杜邦線](https://en.wikipedia.org/wiki/Jump_wire)：

| 板子 A | 板子 B | 用途 |
|---|---|---|
| 第 18 腳 | 第 18 腳 | 訊號 |
| 第 20 腳 | 第 20 腳 | GND，**一定要接** |

> **不要接到第 1、17 腳（+3.3V）和第 2、4 腳（+5V）。** 插之前先對照 [JA2 腳位圖](docs/ja2-pinout.svg)數清楚。

![接線與封包時序](docs/link.svg)

## 開關設定

| 開關 | 功能 |
|---|---|
| SW0 | 板對板通訊，**兩塊都要撥上** |
| SW1 | 撥上是左方、撥下是右方，**兩塊要撥不同邊** |
| SW2 | 多球模式，只看左方板 |
| SW3 | 起始球速，撥上快、撥下慢，只看左方板 |
| SW7 | 撥上時 LED 改成連線診斷 |

## 怎麼玩

兩塊板子的操作相同，每個人只控制自己的球拍：

| 輸入 | 功能 |
|---|---|
| W / S、↑ / ↓、BTNU / BTND | 球拍上 / 下（按住） |
| D、←、BTNL、BTNR | 發球、重新開局 |
| BTNC | 兩塊一起重新開局 |

1. 接好線、撥好開關後開機。連上時 LD4 亮，螢幕中線由紅變灰。
2. 左方先發球，之後由得分方發球，先到 5 分獲勝，規則和 HW5 相同。
3. 多球模式會發兩顆球：第一顆過了中線才發第二顆。每顆出界都算 1 分，兩顆都出界才換下一球。

還沒連上時遊戲不會開始，但自己的球拍可以動，用來確認鍵盤有作用。
玩到一半斷線，兩邊會停在原地，接回來繼續玩。

## 上板

兩塊板子都要做：

**1. 設定板子**：USB 旁的開關 S11 和跳線 JP11 都撥到 **HOST / OTG**。

**2. 建置**，只要做一次，在儲存庫根目錄依序執行：

```powershell
.\Manage-FPGA.ps1 create HW6
```

```powershell
C:\Xilinx\Vivado\2018.3\bin\vivado.bat -mode batch -source HW6/Build-Hardware.tcl
```

```powershell
C:\Xilinx\SDK\2018.3\bin\xsct.bat HW6/sw/Build-Software.tcl
```

**3. 開機**，二選一：

- **SD 卡**：兩塊都用同一個 `vivado/HW6/sdk/BOOT.bin`。
- **[JTAG](https://zh.wikipedia.org/zh-tw/JTAG)**：一次接一塊板子，執行：

  ```powershell
  C:\Xilinx\SDK\2018.3\bin\xsct.bat HW6/sw/Run-JTAG.tcl
  ```

只用 Vivado 燒 bitstream 也能玩，但鍵盤沒有作用，要用按鈕。

## LED 與除錯

| LED | 亮或閃爍代表 |
|---|---|
| LD0 | 本板 SW0 撥上 |
| LD1 | 鍵盤已連線 |
| LD2 | PS 程式在跑（閃爍） |
| LD3 | 這塊是左方 |
| LD4 | 兩塊板子已連線 |
| LD5 | 連線錯誤 |
| LD6 | [HDMI](https://zh.wikipedia.org/zh-tw/HDMI) 晶片設定成功 |
| LD7 | PL 在跑（閃爍） |

得分與比賽結束時，8 顆 LED 改成閃爍得分方的分數長條。

連不上時：

| 現象 | 處理 |
|---|---|
| LD0 不亮 | 把那塊的 SW0 撥上 |
| LD5 亮，兩塊的 LD3 相同 | 兩塊撥成同一方，改其中一塊的 SW1 |
| LD5 亮，SW1 沒撥錯 | 線被接到電源腳，或對面燒的不是 HW6。排除後按 BTNC |
| LD4、LD5 都不亮 | 訊號線或 GND 沒接好，把 SW7 撥上看診斷 |

SW7 撥上後的判讀（完整定義見 [SPEC §10.4](SPEC.md#104-連線診斷sw7)）：

| 現象 | 原因 |
|---|---|
| 兩塊 LD1 都閃，LD0 都不亮 | 訊號沒傳到對面：檢查線、腳位、GND |
| LD0 會亮，但只有 LD4 亮、LD2 不亮 | 收到的資料是錯的：線太長或有雜訊 |
| LD7 一直不亮 | 線被拉在低電位：可能插到 GND |

## 架構

![HW6 架構圖](docs/architecture.svg)

## 模擬

| 測試檔 | 檢查什麼 |
|---|---|
| `HW_6_tb`（預設） | 兩塊板子實際對打，兩邊的遊戲與畫面 |
| `HW_6_link_tb` | 連線協定：斷線、雜訊、重新開局、撥錯邊 |
| `HW_6_game_tb` | 遊戲規則，包含多球模式 |

開啟專案後按 Run Simulation。要跑另外兩個時，先把它設成模擬 top。最後都印出 PASS / FAIL。
