# HW3 VGA 掃描：色塊與旋轉 3D 多面體

成果影片：[在 YouTube 觀看](https://youtu.be/mcsTjfCnu-A)

以 640×480@60 的掃描時序顯示兩種畫面，按 BTNU 切換：

- **色塊**：紅、綠、藍三個矩形，位置與大小可以任意設定。
- **旋轉多面體**（Bonus）：立方體、八面體、十二面體在 3D 空間中翻滾，每個像素即時計算，不用 [framebuffer](https://zh.wikipedia.org/zh-tw/幀緩衝器)。

EGO-XZ7 沒有 [VGA](https://zh.wikipedia.org/zh-tw/視訊圖形陣列) 接頭，畫面從 [HDMI](https://zh.wikipedia.org/zh-tw/HDMI) 輸出。設計細節見 [SPEC.md](SPEC.md)。

![旋轉多面體動畫](docs/spin.gif)

動畫前半是實心打光，後半是全息[點雲](https://zh.wikipedia.org/zh-tw/點雲)。用瀏覽器打開 [docs/preview.html](docs/preview.html) 可以直接操作看看。

## 操作

| 輸入 | 功能 | 對應的 LED |
|---|---|---|
| BTNU | 色塊 ↔ 旋轉多面體 | LD0 亮 = 旋轉多面體 |
| BTND | 實心打光 ↔ 全息點雲 | LD5 亮 = 全息點雲 |
| BTNL | 轉速 ×1 → ×2 → ×4 → ×8 | LD4..LD3 |
| BTNR | 反轉 | LD2 |
| SW0 | 撥上暫停 | LD1 亮 = 轉動中 |
| BTNC | reset | |

另外，LD6 亮表示 HDMI 晶片設定成功，LD7 約 1 Hz 閃爍表示時序在跑。

## 色塊的位置與大小

改 `src/HW_3.vhd` 的 generic，單位是像素。預設把畫面直切成三等分：

| 色塊 | 左上角 | 寬 × 高 |
|---|---|---|
| R | `R_X`、`R_Y` = 0, 0 | `R_W`、`R_H` = 214 × 480 |
| G | `G_X`、`G_Y` = 214, 0 | `G_W`、`G_H` = 212 × 480 |
| B | `B_X`、`B_Y` = 426, 0 | `B_W`、`B_H` = 214 × 480 |

重疊的地方會加色混合。左右邊界請用偶數，否則 HDMI 在交界會有色邊。

## 多面體怎麼算

凸多面體是好幾個平面圍出來的空間。這裡用[光線投射](https://zh.wikipedia.org/zh-tw/光線投射)：每個像素當成一條往螢幕裡射的光線，算出它碰到每個平面的深度：

- 正面取最深的一個，是光線的進入點，也就是看到的面。
- 背面取最淺的一個，是光線的離開點。
- 進入點比離開點淺，光線就打中形體。

這個深度是像素座標的一次式，係數每幀只要算一次，每個像素只剩乘加與比較。圖解推導見 [SPEC §5](SPEC.md#5-多面體管線hw_3_solid)。

## 使用

```powershell
.\Manage-FPGA.ps1 create HW3
```

```powershell
.\Manage-FPGA.ps1 open HW3
```

Run Simulation 約 10 分鐘，最後印出 `HW_3_tb PASS`，擷取的畫面以 [PPM](https://en.wikipedia.org/wiki/Netpbm) 存在 `vivado/HW3/HW3.sim/sim_1/behav/xsim/`。

## 沒有畫面時

| 現象 | 可能原因 |
|---|---|
| LD6 不亮 | HDMI 晶片 ADV7511 的 [I2C](https://zh.wikipedia.org/zh-tw/I²C) 沒接通 |
| LD6 亮但沒畫面 | DE 產生器或同步極性的設定，見 SPEC §6.5 |

要外接 VGA 時，做法見 [SPEC §6.4](SPEC.md#64-vga-輸出目前註解掉)。
