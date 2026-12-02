# 不用 SD 卡，直接經 JTAG 燒 bitstream、初始化 PS、載入並執行 usb_kbd（板子的開機模式設成 JTAG）
# 先跑 HW6/sw/Build-Software.tcl，再在儲存庫根目錄執行：
#   C:\Xilinx\SDK\2018.3\bin\xsct.bat HW6/sw/Run-JTAG.tcl
# 已有 SDK 產物時，可以直接指定另一份 bitstream：
#   C:\Xilinx\SDK\2018.3\bin\xsct.bat HW6/sw/Run-JTAG.tcl path/to/HW_6.bit
if {$argc > 1} {
    error "Usage: xsct Run-JTAG.tcl ?bitstream.bit?"
}

set repo_root [file normalize [file join [file dirname [info script]] .. ..]]
set ws [file join $repo_root vivado HW6 sdk]
set hw [file join $ws hw]
if {$argc == 1} {
    set bit [file normalize [lindex $argv 0]]
} else {
    set bit [lindex [glob -nocomplain -types f -directory $hw *.bit] 0]
    if {$bit eq ""} {
        error "No bitstream found in $hw. Pass a bitstream path or run HW6/sw/Build-Software.tcl first."
    }
}
set init [file join $hw ps7_init.tcl]
set elf [file join $ws usb_kbd Debug usb_kbd.elf]
foreach asset [list $bit $init $elf] {
    if {![file isfile $asset]} {
        error "Required JTAG file not found: $asset"
    }
}

connect
set apu_filter {name =~ "APU*"}
set apu [targets -nocase -target-properties -filter $apu_filter]
for {set retry 0} {[llength $apu] == 0 && $retry < 4} {incr retry} {
    after 500
    set apu [targets -nocase -target-properties -filter $apu_filter]
}
if {[llength $apu] == 0} {
    set chain [string trim [jtag targets]]
    if {$chain eq ""} {
        set chain "(none)"
    }
    error "No Zynq APU detected. JTAG targets: $chain\nCheck board power (S1), the JTAG micro-USB connection, and JTAG boot mode. Retry with one board connected."
}
targets -set -nocase -filter $apu_filter
puts "Programming $bit"
rst -system
after 1000
fpga -file $bit
source $init
ps7_init
ps7_post_config
targets -set -nocase -filter {name =~ "*A9*#0"}
dow $elf
con
puts "usb_kbd is running; open UART1 (USB-UART, 115200 8N1) to see the log"
