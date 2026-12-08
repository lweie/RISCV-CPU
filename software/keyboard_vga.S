    .section .text
    .globl _start
    .option norvc
    .option norelax

    # RV32I, reset PC = 0. One byte per tile, 40 columns by 30 rows.
    # s0 = UART, s1 = tile base, s2/s3 = x/y, s4 = current tile address.
_start:
    lui   s0, 0x10000
    lui   s1, 0x20000
    addi  t0, s1, 0
    addi  t1, s1, 1200
clear_screen:
    sw    zero, 0(t0)          # Four blue tiles per store, including on warm reset.
    addi  t0, t0, 4
    bne   t0, t1, clear_screen
    addi  s2, zero, 20
    addi  s3, zero, 15
    addi  s4, s1, 620          # 15 * 40 + 20
    addi  s5, zero, 2          # Red tile ID
    sb    s5, 0(s4)

poll:
    lw    t0, 0(s0)            # STATUS bit 0 is set when a byte is available.
    andi  t0, t0, 1
    beq   t0, zero, poll
    lw    t0, 4(s0)            # RX_DATA only peeks at the oldest byte.
    sw    zero, 8(s0)          # A full-word write to RX_POP consumes it once.
    ori   t0, t0, 32           # Fold ASCII uppercase to lowercase.
    addi  t1, zero, 119        # w
    beq   t0, t1, up
    addi  t1, zero, 97         # a
    beq   t0, t1, left
    addi  t1, zero, 115        # s
    beq   t0, t1, down
    addi  t1, zero, 100        # d
    beq   t0, t1, right
    addi  t1, zero, 114        # r
    bne   t0, t1, poll
    addi  s2, zero, 20
    addi  s3, zero, 15
    jal   zero, redraw
up:
    beq   s3, zero, poll
    addi  s3, s3, -1
    jal   zero, redraw
left:
    beq   s2, zero, poll
    addi  s2, s2, -1
    jal   zero, redraw
down:
    addi  t1, zero, 29
    beq   s3, t1, poll
    addi  s3, s3, 1
    jal   zero, redraw
right:
    addi  t1, zero, 39
    beq   s2, t1, poll
    addi  s2, s2, 1
redraw:
    sb    zero, 0(s4)
    slli  t0, s3, 5
    slli  t1, s3, 3
    add   t0, t0, t1           # y * 40 = y * 32 + y * 8
    add   t0, t0, s2
    add   s4, s1, t0
    sb    s5, 0(s4)
    jal   zero, poll
