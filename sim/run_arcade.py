"""Reproduce the game renderer, Windows host protocol and full-system tests."""
import argparse
import re
from pathlib import Path
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory

ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT / "src"
FW = ROOT / "software" / "arcade"


def run(args, cwd, expect=None, timeout=600):
    result = subprocess.run(args, cwd=cwd, text=True, stdout=subprocess.PIPE,
                            stderr=subprocess.STDOUT, timeout=timeout)
    print(result.stdout, end="", flush=True)
    result.check_returncode()
    if expect and expect not in result.stdout:
        raise SystemExit(f"Missing test marker {expect}")
    return result.stdout


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--screens", type=Path, help="Replay VGA frames as PNGs in this directory")
    ap.add_argument("--cc", help="Also compile the native game tests, e.g. --cc gcc")
    ap.add_argument("--board-baud", action="store_true", help="Use 219 clocks per serial bit")
    ap.add_argument("--effects", action="store_true", help="Test pickups and match results using the locally built linker map")
    args = ap.parse_args()
    run([sys.executable, "-B", FW / "host/test_host.py", "-v"], ROOT)
    sample = FW / "build/sample.bin"
    if sample.exists() and sample.read_bytes() != (FW / "sample.bin").read_bytes():
        raise SystemExit("Rebuilt sample.bin differs from the checked-in UART example")
    with TemporaryDirectory(prefix="rv-arcade-") as tmp:
        wd = Path(tmp)
        if args.cc:
            for test in ("test_cards", "test_tank", "test_tank_map", "test_tank_beams", "test_workloads"):
                exe = wd / (test + ".exe")
                run([args.cc, "-std=c11", "-O2", "-Wall", "-Wextra", "-Werror",
                     ROOT / f"sim/{test}.c", "-o", exe], wd)
                run([exe], wd, "PASS")
        shutil.copyfile(FW / "arcade.hex", wd / "arcade.hex")
        for top, marker in (("tb_card_renderer", "PASS_CARD_RENDERER"),
                            ("tb_tank_renderer", "PASS_TANK_RENDERER"),
                            ("tb_tank_beams", "PASS_TANK_BEAMS_RTL"),
                            ("tb_arcade", "PASS_ARCADE cycles=")):
            extra = ["-Ptb_arcade.BOARD_BAUD=1"] if top == "tb_arcade" and args.board_baud else []
            run(["iverilog", "-g2012", "-I", SRC / "soc", "-s", top, *extra, "-o", "test.vvp",
                 *sorted(SRC.rglob("*.v")), ROOT / f"sim/{top}.sv"], wd)
            plus = []
            if top=="tb_arcade" and args.effects:
                layout = (FW/"build/arcade.map").read_text(encoding="utf-8")
                for name,size in (("players",80), ("drops",48), ("ticks",4), ("match_ticks",4)):
                    entry = re.search(r"^\s*([\da-f]+)\s+[\da-f]+\s+([\da-f]+)\s+\d+\s+"+name+r"$", layout, re.M)
                    if not entry or int(entry[2],16)!=size:
                        raise SystemExit("Unexpected game layout. Rebuild firmware before --effects.")
                    plus.append(f"+{name.upper()}={int(entry[1],16)//4}")
            # The full benchmark executes all 200 samples on the RTL CPU.
            output = run(["vvp", "test.vvp", *plus], wd, marker, timeout=3600 if top=="tb_arcade" else 600)
            if plus:
                for check in ("PASS_TANK_RESULTS", "PASS_NORMAL_DOTS", "PASS_RAY_SELF_HIT"):
                    if check not in output:
                        raise SystemExit(f"Missing test marker {check}")
        if args.screens:
            names = ["menu", "tanks", "cards", "progress", "perf", "pipeline", "loader"]
            if args.effects:
                names += ["pickup", "full", "mine", "charge", "laser", "ray", "stamp", "results", "results_p2"]
            run([sys.executable, "-B", ROOT / "sim/render_arcade.py", "--input", wd,
                 "--out", args.screens.resolve(), "--screens", *names], wd, "PASS_ARCADE_SCREEN")


if __name__ == "__main__":
    main()
