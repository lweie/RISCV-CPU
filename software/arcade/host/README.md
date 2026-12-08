# Windows 双人手柄与串口程序发送

使用包含 Tcl/Tk 的标准 Windows Python 3.9 或更新版本。无需安装第三方库。板子使用街机位流，电脑通过 Basys 3 的 J4 USB 数据线连接。先关闭串口终端和旧版红方块演示脚本，避免占用同一串口。

## 连接

双击本目录的 **arcade.cmd**，在终端输入开发板对应的 COM 口，然后保持 **RISC-V ARCADE** 控制窗口在前台。也可以在仓库根目录运行下面的命令，端口号按实际情况替换。

~~~powershell
python -B software/arcade/host/arcade_host.py --list
python -B software/arcade/host/arcade_host.py COM5
~~~

如有多个端口，拔下开发板再插回，比较两次列出的端口。窗口显示当前按键的十六进制位图，方便检查多人组合键。某些普通键盘无法同时识别多个特定键，若有按键丢失可先更换支持多键无冲的键盘。

| 功能 | 按键 |
| --- | --- |
| 玩家一 | W、S、A、D 和 F |
| 玩家二 | 方向键和右 Ctrl |
| 确认、返回、暂停、重开 | Enter、Esc、空格、R，具体功能由当前游戏决定 |
| 发送程序 | F9，仅在 VGA 已进入 UART LOADER 后使用 |
| 退出电脑端 | Ctrl+C 或关闭控制窗口 |

失去焦点时，程序停止采集按键，持续发送全松开状态。正常退出前也会发送一次全松开状态。Esc 留给 FPGA 处理。

## 发送程序

1. 先通过菜单进入 **UART LOADER**，看到 VGA 等待画面后再操作电脑。
2. 按 F9 选择可信的 RV32IM 裸机程序。使用按地址 **0x5000** 链接的原始二进制 .bin，长度 4 到 8192 字节，入口按无参数、返回 uint32_t 的函数约定执行。不要选择 ELF、文本 HEX 或完整街机固件。
3. 工具在串口独占发送期间暂停按键包，然后自动恢复。电脑端只能确认数据已发出。板上接收校验和运行结果以 VGA 为准，当前链路没有 FPGA 回传确认。
4. 同一文件重新编译后，回到板上的接收界面再次按 F9 即可重新读取。要更换文件，重启控制程序。若传输被拔线或复位打断，重新进入接收界面后重发。

也可以预先指定文件，再从控制窗口按 F9。

~~~powershell
python -B software/arcade/host/arcade_host.py COM5 --image .\app.bin
~~~

已在 VGA 接收界面且未运行控制程序时，可无窗口发送一次并退出。

~~~powershell
python -B software/arcade/host/arcade_host.py COM5 --image .\app.bin --send-only
~~~

## 线协议与自测

串口使用 115200、8N1，关闭软硬件流控。两种包共用同一个串口。

- 键盘约 60 Hz，4 字节依次为 A5、低字节、高字节、三者异或。位 0 到 13 依次是 W、S、A、D、F、上、下、左、右、右 Ctrl、Enter、Esc、空格、R。位 14 和 15 为零。全松开为 A5 00 00 A5。
- 程序包为四个 ASCII 字节 RVA1、32 位小端长度、32 位小端 IEEE CRC32、原始数据。长度和 CRC32 只计算数据部分。程序包内不插入按键包，不进行字符编码和转义。

在仓库根目录执行以下离线自测，无需开发板。测试覆盖双人同时操作、失焦和退出、CRC32、长度边界、串口短写、F9 防重复和上传后恢复。Windows 专用用例在其他系统上跳过。

~~~powershell
python -B software/arcade/host/test_host.py -v
~~~
