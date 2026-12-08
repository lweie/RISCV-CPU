"""Run the UART, VGA and CPU integration checks using Icarus Verilog."""

from pathlib import Path
from shutil import copyfile
from subprocess import PIPE, run
from tempfile import TemporaryDirectory


ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT / "src"
TESTS = [
    ("tb/uart_tb.v", "PASS latest UART MMIO"),
    ("sim/tb_vga_tile_slave.sv", "PASS_UNIT"),
    ("sim/tb_soc_vga_top.sv", "PASS_SOC"),
    ("sim/tb_keyboard_vga.sv", "PASS_KEYBOARD_VGA"),
]


def main():
    with TemporaryDirectory() as tmp:
        for image in ("software/keyboard_vga.hex", "sim/cpu_smoke.hex"):
            copyfile(ROOT / image, Path(tmp) / Path(image).name)
        for bench, expected in TESTS:
            top = Path(bench).stem
            run(["iverilog", "-g2012", "-I", SRC / "soc", "-s", top,
                 "-o", "test.vvp", *sorted(SRC.rglob("*.v")), ROOT / bench],
                cwd=tmp, check=True)
            result = run(["vvp", "test.vvp"], cwd=tmp, text=True,
                         stdout=PIPE, timeout=120)
            print(result.stdout, end="")
            result.check_returncode()
            if expected not in result.stdout:
                raise SystemExit(f"{top} did not report success")


if __name__ == "__main__":
    main()
