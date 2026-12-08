# Ubuntu/WSL example: make CC=clang LD=ld.lld-14 OBJCOPY=llvm-objcopy-14
CC = clang
LD = ld.lld
OBJCOPY = llvm-objcopy
BUILD = build
CFLAGS = --target=riscv32-unknown-elf -march=rv32im -mabi=ilp32 -mno-relax \
         -ffreestanding -fno-builtin -msmall-data-limit=0 -Os -Wall -Wextra -Werror
OBJS = $(addprefix $(BUILD)/,start.o main.o benchmark.o tanks.o cards.o)

.PHONY: all
all: arcade.hex $(BUILD)/sample.bin

$(BUILD):
	mkdir -p $@
$(BUILD)/%.o: %.c arcade.h | $(BUILD)
	$(CC) $(CFLAGS) -c $< -o $@
$(BUILD)/tanks.o: tank_map.h tank_beams.h
$(BUILD)/main.o: bench_ui.h workloads.h
$(BUILD)/%.o: %.S | $(BUILD)
	$(CC) $(CFLAGS) -c $< -o $@
$(BUILD)/start.o: ../start.S | $(BUILD)
	$(CC) $(CFLAGS) -c $< -o $@
$(BUILD)/arcade.elf: $(OBJS) arcade.ld
	$(LD) --no-relax -T arcade.ld -Map=$(BUILD)/arcade.map $(OBJS) -o $@
$(BUILD)/sample.elf: $(BUILD)/sample.o
	$(LD) --no-relax --entry=app -Ttext=0x5000 $< -o $@
$(BUILD)/%.bin: $(BUILD)/%.elf
	$(OBJCOPY) -O binary $< $@
arcade.hex: $(BUILD)/arcade.bin
	python3 ../scripts/bin2hex.py $< $@
