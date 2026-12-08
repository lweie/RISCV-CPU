# RV32IM裸机软件环境

使用街机版时，请先阅读 [RV32 Arcade 软件使用说明](../docs/arcade/README.md)。其中包含双人和单人游戏规则、CPU 评测对照表及 UART 程序加载示例。构建与回归测试见[街机固件开发说明](arcade/README.md)。

## Basys 3 键盘与 VGA 演示

板级默认加载 `keyboard_vga.hex`。程序从地址 0 执行，使用寄存器保存坐标，无需 C 启动代码或栈。复位后程序清空 1200 个图块，在 (20, 15) 画一个红块，随后轮询 UART。接线、下载和按键见[主 README](../README.md#basys-3-红方块版实物验收)。

修改 `keyboard_vga.S` 后，在 `software/` 运行 `make keyboard` 或 `make keyboard CROSS=riscv64-unknown-elf-` 重新生成 HEX，再构建位流。也可使用本次验证的 LLVM 工具链。以下命令适用于当前单一代码段、分支均已在段内解析的程序。

```text
llvm-mc -triple=riscv32 -filetype=obj keyboard_vga.S -o keyboard_vga.o
llvm-objcopy -O binary -j .text keyboard_vga.o keyboard_vga.bin
python scripts/bin2hex.py keyboard_vga.bin keyboard_vga.hex
```

### 在板上运行自定义 C 程序

在 `software/` 执行 `make BOARD=basys3`，得到 `build/basys3/program.hex`。该配置将 `RAM_SIZE` 和 `_stack_top` 设为 `0x4000`，4 KiB 栈占用 `0x3000` 至 `0x3FFF`。链接脚本在程序或静态数据侵入栈区时报错。回到仓库根目录，在 Vivado 命令行执行以下命令，选用新的工程目录。

```text
vivado -mode batch -source fpga/create_project.tcl -tclargs . software/build/basys3/program.hex D:/b3_custom bit
```

默认 `main.c` 演示整数求和。将以下片段放入包含 `mmio.h` 的主循环中，可在收到小写 w 时将左上角图块改为红色。

```c
if (mmio_read32(UART_STATUS) & 1u) {
    uint8_t key = (uint8_t)mmio_read32(UART_RX_DATA);
    mmio_write32(UART_RX_POP, 0);
    if (key == 'w') {
        mmio_write8(VGA_FB_BASE, 2);
    }
}
```

## 通用 C 程序

该目录提供当前CPU使用的最小Bare-metal C构建环境。软件在开发主机上通过RISC-V GCC交叉编译，生成ELF、BIN、HEX、反汇编和Map文件；CPU本身不运行编译器，也不依赖操作系统或C运行库。

## 工具链

默认工具链前缀为：

```text
riscv32-unknown-elf-
```

编译参数与当前CPU实际支持的ISA一致：

```text
-march=rv32im
-mabi=ilp32
```

如果环境只安装了64位前缀的交叉工具链，可以使用：

```bash
make CROSS=riscv64-unknown-elf-
```

不要把`ARCH`改为包含C、A、F、D、V或Zicsr等当前CPU未实现的扩展。

## 构建

```bash
make
make dump
make clean
```

Windows环境如果命令名为`python`，可以执行：

```bash
make PYTHON=python
```

构建完成后生成：

```text
build/program.elf
build/program.bin
build/program.hex
build/program.dump
build/program.map
```

`program.dump`由`objdump -d -S`生成，应检查其中不存在当前CPU未支持的指令。

## 启动流程

`start.S`中的`_start`位于地址`0x00000000`，依次完成：

1. 将`sp`设置为`_stack_top`
2. 清零`_bss_start`到`_bss_end`
3. 调用`main`
4. `main`返回后进入无限循环

不包含CSR、异常、中断或操作系统初始化。

## Memory Layout

通用配置的完整程序链接到 64 KiB Main RAM，以下地址对应默认 `make` 的布局。

```text
0x00000000  .text / .rodata / .data / .bss
             ...
0x0000F000  4 KiB stack reserved area
0x00010000  _stack_top
```

Instruction Port和Data Port访问同一个Main Memory数组，因此软件使用统一地址空间。`program.bin`包含已经位于最终RAM地址的`.text/.rodata/.data`内容，启动代码不执行ROM到RAM的`.data`复制；`.bss`仍由`start.S`清零。

## BIN转HEX

`scripts/bin2hex.py`每次读取4个little-endian byte并输出一个32位`$readmemh` word。例如：

```text
13 05 00 00 -> 00000513
```

最后不足4字节时自动补零。

## 加载program.hex

SoC仿真顶层通过参数指定初始化文件：

```verilog
soc_top #(
    .MEM_INIT_FILE("software/build/program.hex")
) dut (
    .clk   (clk),
    .reset (reset)
    // 其余预留端口按仿真需要连接
);
```

`$readmemh`路径相对于仿真器工作目录。FPGA工程中应将同一个HEX文件加入工程，并把参数或Memory初始化路径指向该文件。

## MMIO

`include/mmio.h` 提供 8/16/32 位 volatile MMIO 访问函数和地址常量。`soc_vga_top` 实现 UART 接收和 VGA 图块访问，`soc_top` 提供基础地址译码。UART 的 POP 和错误清除要求对齐的 32 位写，图块编号可逐字节写入。
