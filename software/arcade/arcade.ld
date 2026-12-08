OUTPUT_ARCH(riscv)
ENTRY(_start)
MEMORY {
    FLASH (rx) : ORIGIN = 0, LENGTH = 20K
    /* 0x5000..0x6fff is dedicated to the serial payload. */
    RAM (rw) : ORIGIN = 0x7000, LENGTH = 4K
}
SECTIONS {
    .text : ALIGN(4) { KEEP(*(.text.init)) *(.text .text.*) } > FLASH
    .rodata : ALIGN(4) { *(.rodata .rodata.* .srodata .srodata.*) } > FLASH
    .data : ALIGN(4) { *(.data .data.* .sdata .sdata.*) } > RAM
    .bss (NOLOAD) : ALIGN(4) {
        _bss_start = .;
        *(.bss .bss.* .sbss .sbss.*) *(COMMON)
        . = ALIGN(4);
        _bss_end = .;
    } > RAM
    _stack_top = 0x8000;
    ASSERT(SIZEOF(.data) == 0, "Use constants or explicit initialization on reset")
    ASSERT(_bss_end <= 0x7800, "Need at least 2 KiB of stack")
}
