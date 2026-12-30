# FPGA 作業

用 [VHDL](https://zh.wikipedia.org/zh-tw/VHDL) 與 Vivado 2018.3 完成的課程作業。每份作業一個資料夾，HW2 起都在 EGO-XZ7 開發板上執行。

## 成果

點縮圖到 YouTube 觀看。影片標題的 Lab 編號比作業編號多 1。

| 作業 | 影片 | 內容 |
|---|---|---|
| [HW2](HW2/README.md) | <a href="https://youtu.be/cXtD-yu5VEk"><img src="https://i.ytimg.com/vi/cXtD-yu5VEk/mqdefault.jpg" width="280" alt="HW2 呼吸燈影片"></a> | **呼吸燈**（Lab3）<br>[PWM](https://zh.wikipedia.org/zh-tw/脈衝寬度調變) 控制 8 顆 LED 漸亮漸暗，用按鈕切換同步呼吸與流水 |
| [HW3](HW3/README.md) | <a href="https://youtu.be/mcsTjfCnu-A"><img src="https://i.ytimg.com/vi/mcsTjfCnu-A/mqdefault.jpg" width="280" alt="HW3 VGA 掃描影片"></a> | **VGA 掃描**（Lab4）<br>640×480 畫面即時算出旋轉的立方體、八面體與十二面體，從 [HDMI](https://zh.wikipedia.org/zh-tw/HDMI) 輸出 |
| [HW4](HW4/README.md) | <a href="https://youtube.com/shorts/p5TsoXxbZS0"><img src="https://i.ytimg.com/vi/p5TsoXxbZS0/mqdefault.jpg" width="280" alt="HW4 LED 乒乓球影片"></a> | **LED 乒乓球**（Lab5）<br>8 顆 LED 當球桌，左右兩顆按鈕當球拍的雙人對打 |
| [HW5](HW5/README.md) | <a href="https://youtu.be/L0rkgwjnV50"><img src="https://i.ytimg.com/vi/L0rkgwjnV50/mqdefault.jpg" width="280" alt="HW5 HDMI 乒乓球影片"></a> | **HDMI 乒乓球**（Lab6）<br>把乒乓球搬到螢幕上，用 USB 鍵盤控制球拍 |
| [HW6](HW6/README.md) | <a href="https://youtu.be/nqjtZlq2E7Q"><img src="https://i.ytimg.com/vi/nqjtZlq2E7Q/mqdefault.jpg" width="280" alt="HW6 雙板對打乒乓球影片"></a> | **雙板對打乒乓球**（Lab7）<br>兩塊板子只接一條訊號線和一條地線，兩人各用自己的螢幕與鍵盤對打同一局 |

沒有影片的作業：[HW1](HW1/README.md) 雙計數器[狀態機](https://zh.wikipedia.org/zh-tw/有限狀態機)、[HW2_a](HW2_a/README.md) 白板架構版的呼吸燈。

## 建立與開啟專案

在儲存庫根目錄的 PowerShell 執行，`HW1` 換成要用的作業：

```powershell
.\Manage-FPGA.ps1 create HW1
```

```powershell
.\Manage-FPGA.ps1 open HW1
```

專案會建在 `vivado/HW1/`，直接引用這裡的原始碼。`vivado/` 不納入 Git。

## 資料夾結構

```text
HW<n>/
├── README.md      這份作業在做什麼、怎麼用
├── SPEC.md        設計規格（部分作業沒有）
├── src/           設計原始碼
├── sim/           測試檔
├── constraints/   腳位
└── docs/          圖片
```

資料夾名稱後面的小寫字母（如 `HW2_a`）表示同一份作業的另一個版本。

## 從舊專案匯入

原本在 `D:\Documents\vivado_2\project_1` 寫的檔案，可以依檔名中的作業編號複製進來：

```powershell
.\Manage-FPGA.ps1 import HW1
```

只複製 HDL 與 XDC。遇到同名但內容不同的檔案會停止，確定要覆蓋再加 `-Update`。
