# RV32 Arcade 使用与开发

[主菜单](../../docs/arcade/menu.png) · [双人坦克](../../docs/arcade/tanks.png) · [卡牌战斗](../../docs/arcade/cards.png) · [CPU 实验](../../docs/arcade/perf.png) · [程序加载](../../docs/arcade/loader.png)

## 第一次运行

1. Basys 3 的 J4 接电脑，VGA 接显示器。用 Vivado Hardware Manager 将街机位流下载到 XC7A35T。重新上电后要重新下载。
2. Windows 电脑使用带 Tk 的 Python 3.9+。双击 [host/arcade.cmd](host/arcade.cmd)，输入插入开发板后新增的 COM 口。配套工具在前台读取电脑键盘，送到 FPGA 的 UART RX。请关闭占用该端口的终端和旧版 keyboard.ps1。
3. 看到 RV32 ARCADE 后用 W、S 或上下方向键选择，回车或 F 进入。Esc 返回并保留选择。BTNC 硬复位回首项。在游戏内空格暂停，再按继续，R 重新开始。电脑端用 Ctrl+C 或关窗退出。
4. 如果控制窗口能显示按键变化，屏幕却没有反应，请核对下载的是否为街机位流、COM 口是否对应 J4、窗口是否在前台。某些键盘无法同时识别特定组合键。可观察窗口内的按键位图，逐个增加按键来检查。

## 两个游戏

![双人坦克](../../docs/arcade/tanks.png)

坦克大战为本地双人同屏对战。P1 橙色，W/S 前进或后退、A/D 八向转动、F 发出圆点。P2 蓝色，↑/↓ 前进或后退、←/→ 转动、右 Ctrl 发出圆点。按住可连续操作。地图沿用参考图的暖白底和细墙，按 19×13 网格重新设计。中央十字提供一次护盾，取走后 15 秒刷新。每轮 90 秒，双方同时出局或超时均为平局，先胜两轮赢得比赛，按回车进入下一轮或重赛。当前提供一张双人地图，没有电脑玩家。

![杀戮尖塔](../../docs/arcade/cards.png)

卡牌游戏复用 [game_demo 的美术与场景](https://github.com/lweie/RISCV-CPU/tree/929f7cdf423638edb2d55e0594412e952d25d35e/game_demo)，[cards.c](cards.c) 接管原 game_core.v 的规则。回车或 F 开局，A/D 或左右键选牌，回车或 F 出牌，S 或下方向键结束回合。动画期间锁定操作。每回合有两点能量，前两关胜利后选择攻击或防御强化。通过三关获胜。输赢后回车重新开始。

## CPU 实验与上传

CPU TEST 实际执行 [benchmark.S](benchmark.S)，将 100 个 32 位整数逆序求和。每组开始时清空预测表，NT 让条件分支预测为不跳转，BHT 启用原预测器。OPT 把指针更新放在读取和累加之间。两个分支策略都保留 JAL 和 JALR 的原有处理。计数不包含按键轮询、画面刷新和数组初始化。回车重复测试。

| 模式 | 周期 | 条件分支误判 | 读后立即使用造成的停顿 | 和 |
| --- | ---: | ---: | ---: | ---: |
| NT | 700 | 99 | 100 | 5050 |
| NT + OPT | 600 | 99 | 0 | 5050 |
| BHT | 506 | 2 | 100 | 5050 |
| BHT + OPT | 406 | 2 | 0 | 5050 |

表中为随附固件的 RTL 仿真结果。计数起止由两个 MMIO 写操作界定，边界留有空指令，与从复位计到结果写入的独立测试台口径不同。每组记录 402 个有效写回周期和 100 次条件分支。另运行 37 × 43 再除以 37，核验中间结果 1591 和返回值 43，记录 33 个除法等待周期。该循环的收益不等于游戏整体提速。

UART LOADER 只在选中该页时识别程序包。在 VGA 显示 READY 后，按电脑端 F9 选择 `build/sample.bin` 或验收包中的 `sample.bin`。示例在板上重新求和，VGA 应显示 RETURN 5050。错误长度或 CRC 校验失败时不会调用该包。连续 90 多帧没有后续字节会触发超时。详见[主机协议](host/README.md)。

自定义程序必须是按 `0x5000` 链接的 4 至 8192 字节裸机 RV32IM 原始二进制。首条指令对应无参数函数，遵循 ILP32 调用约定，保留被调用者寄存器和原栈指针，在 a0 中返回无符号整数。没有独立启动环境、操作系统、内存隔离或签名认证，只应上传可信代码。程序阻塞时可用 BTNC 恢复菜单。UART 仅接收，发送成功与否以 VGA 结果为准。

## 构建与回归

仓库自带 arcade.hex，生成位流无需 C 工具链。在仓库根目录运行，指定新的短路径工程目录。最后一个参数使用 `project` 可只建工程。

~~~powershell
vivado -mode batch -source fpga/create_project.tcl -tclargs . arcade D:/rv_arcade bit
python -B sim/run.py
python -B sim/run_arcade.py --board-baud --screens build/screens
~~~

修改固件后，先在 Linux 或 WSL 的仓库根目录运行以下命令。已验证 Clang、LLD 和 LLVM 14。使用无版本后缀的工具时可以省略对应变量。

~~~sh
make -C software/arcade LD=ld.lld-14 OBJCOPY=llvm-objcopy-14
cc -std=c11 -O2 sim/test_tank.c -o software/arcade/build/test_tank
cc -std=c11 -O2 sim/test_cards.c -o software/arcade/build/test_cards
software/arcade/build/test_tank
software/arcade/build/test_cards
~~~

构建会生成 `arcade.hex`、`build/arcade.elf`、`build/arcade.map`、`build/arcade.bin` 和 `build/sample.bin`。更换内置游戏后需要重新生成位流。额外上传的程序使用独立运行区，无需重新综合。

Python 仿真依赖 Icarus Verilog 和 vvp。加 `--cc gcc` 可同时运行两项原生游戏测试。默认每 UART 位 20 拍，`--board-baud` 改为真实分频 219 拍。集成测试仅将扫描位置推进到垂直消隐以缩短等待，输入始终经过串行引脚、接收器、FIFO 和 CPU。五张 PNG 由另一个测试台还原固件写出的寄存器和文字，再逐像素跑完 800×525 个时钟，校验同步、消隐和可见 RGB。星空动画从第 0 帧回放。短 HEX 的未载入区域由 RTL 预先清零。

## 街机版硬件与地址

街机版与默认红方块版共用 25.2 MHz 时钟、RV32IM 核、地址译码和 UART。街机版独立使用双口块 RAM，CPU 上升沿更新总线，RAM 下降沿采样，下一上升沿 CPU 取回数据。两个半周期都由 Vivado 检查。VGA 每次进入垂直消隐时增加帧号，固件据此推进游戏并更新显示状态。无操作系统或中断依赖。

| 地址 | 用途 |
| --- | --- |
| `0x0000–0x4FFF` | 20 KiB 常驻固件与常量，硬件阻止写入 |
| `0x5000–0x6FFF` | 8 KiB 串口加载区，可读、写和执行 |
| `0x7000–0x7FFF` | 4 KiB 全局变量和栈，启动时清 BSS，栈顶为 0x8000 |
| `0x10000000` | UART，字节偏移 0/4/8/12 对应状态、队首、弹出、清错 |
| `0x10001000` | 读帧号，偏移 4 为实验控制，写 1 开始动态预测、3 开始静态预测、0 停止 |
| `0x10001008–0x1000101C` | 六个 32 位计数器，依次是周期、有效写回、条件分支、误判、读后使用停顿、除法停顿 |
| `0x10003000` | 页面选择、主菜单选项和提示框。偏移 0x40 起的 16 个字是游戏对象寄存器 |
| `0x20000000` | 40×30 字符显示区，每格一个 32 位整字写，低 8 位为字符，位 11 至 8 为颜色，地址步长 4 |
