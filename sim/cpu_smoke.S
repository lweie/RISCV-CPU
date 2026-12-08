# VGA接口测试程序，对应cpu_smoke.hex；改指令后需同步机器码。
# 检查SB/SH/SW与LB/LBU/LH/LHU/LW，半字和整字自然对齐。
.text
.globl _start
_start:
    # 设置VGA基址和图块编号。
    lui x1, 0x20000
    addi x2, x0, 1
    # 测试四个字节通道。
    sb x2, 80(x1)
    addi x2, x0, 2
    sb x2, 81(x1)
    sb x2, 82(x1)
    addi x2, x0, 1
    sb x2, 83(x1)
    addi x2, x0, 2
    # 测试合法末端与越界访问。
    sb x2, 1199(x1)
    addi x2, x0, 1
    sb x2, 1200(x1)
    # 读取图块82。
    lbu x3, 82(x1)
    # 测试整字、半字写入。
    sw x2, 84(x1)
    sh x2, 88(x1)
    # 访问未实现控制区及图块范围外地址。
    lui x4, 0x10003
    sb x2, 0(x4)
    lui x4, 0x20001
    sb x2, 82(x4)
    # 测试普通主存写入。
    lui x4, 0
    sb x2, 256(x4)
    # 写入带符号位的数据，检查不同宽度的读取。
    lui x5, 0x80ff8
    addi x5, x5, 0x201
    sw x5, 92(x1)
    lb x6, 93(x1)
    lbu x7, 93(x1)
    lh x8, 94(x1)
    lhu x9, 94(x1)
    lw x10, 92(x1)
    lbu x11, 1199(x1)
    lbu x12, 1200(x1)
    # 同一存储字的高、低半字分别写入，随后整字读回。
    addi x2, x0, 2
    sh x2, 90(x1)
    lw x13, 88(x1)
    # 原地循环，由测试平台结束。
    loop: jal x0, loop

