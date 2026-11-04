# Reference listing for cpu_smoke.hex; test image is supplied pre-encoded.
# No startup code or GCC required for this simulation.
.text
.globl _start
_start:
    lui x1, 0x20000
    addi x2, x0, 1
    sb x2, 80(x1)
    addi x2, x0, 2
    sb x2, 81(x1)
    sb x2, 82(x1)
    addi x2, x0, 1
    sb x2, 83(x1)
    addi x2, x0, 2
    sb x2, 1199(x1)
    addi x2, x0, 1
    sb x2, 1200(x1)
    lbu x3, 82(x1)
    sw x2, 84(x1)
    sh x2, 88(x1)
    lui x4, 0x10003
    sb x2, 0(x4)
    lui x4, 0x20001
    sb x2, 82(x4)
    lui x4, 0
    sb x2, 256(x4)
    loop: jal x0, loop

