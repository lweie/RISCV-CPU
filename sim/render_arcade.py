"""Replay tb_arcade snapshots through the actual arcade_video RTL.

python sim/render_arcade.py --input snapshots --out screenshots
Requires only the Python standard library, Icarus Verilog and vvp.
"""

import argparse
from concurrent.futures import ThreadPoolExecutor
import os
from pathlib import Path
import re
import struct
from subprocess import run
from tempfile import TemporaryDirectory
import zlib


ROOT = Path(__file__).resolve().parents[1]
# The CPU pages share mode 3. Bit 9 selects the pipeline view.
MODES = {"menu": 0, "tanks": 1, "cards": 2, "progress": 3, "perf": 3, "pipeline": 0x203, "loader": 4}
SCREENS = tuple(MODES)
EXTRAS = ("pickup", "full", "mine", "charge", "laser", "ray", "stamp", "results", "results_p2")
MODES.update({name: 5 if name.startswith("results") else 1 for name in EXTRAS})


def read_snapshot(path, mode):
    words = path.read_text(encoding="ascii").split()
    if len(words) != 1202:
        raise ValueError(f"{path}: expected view, objects and 1200 text cells")
    # Bit 9 selects a CPU page, but on the results screen either winner
    # is valid. All other screens are identified by the mode alone.
    mask = 0x207 if (mode & 7) == 3 else 7
    # Text RAM is deliberately uninitialized on the FPGA. Unused X nibbles
    # in the simulation are represented by zero in the replay.
    for i, word in enumerate(words):
        if not re.fullmatch(r"[0-9a-fA-FxX]+", word):
            raise ValueError(f"{path}: invalid hex word {i}")
        n = int(word.lower().replace("x", "0"), 16)
        bits = 32 if i == 0 else 112 * 32 if i == 1 else 12
        if n.bit_length() > bits:
            raise ValueError(f"{path}: word {i} does not fit in {bits} bits")
        if i == 0 and n & mask != mode:
            raise ValueError(f"{path}: expected view {mode:#x}, found {n & mask:#x}")
        words[i] = f"{n:x}"
    return "\n".join(words) + "\n"


def png_bytes(rgb):
    if len(rgb) != 640 * 480 * 3:
        raise ValueError(f"incomplete RGB frame: {len(rgb)} bytes")

    def chunk(tag, payload):
        return (struct.pack(">I", len(payload)) + tag + payload
                + struct.pack(">I", zlib.crc32(tag + payload)))

    hdr = struct.pack(">IIBBBBB", 640, 480, 8, 2, 0, 0, 0)
    stride = 640 * 3
    rows = b"".join(b"\0" + rgb[i:i+stride] for i in range(0, len(rgb), stride))
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", hdr)
            + chunk(b"IDAT", zlib.compress(rows)) + chunk(b"IEND", b""))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--input", type=Path, default=Path("."))
    parser.add_argument("--out", type=Path, default=Path("screenshots"))
    parser.add_argument("--screens", choices=SCREENS + EXTRAS, nargs="+", default=SCREENS)
    parser.add_argument("--jobs", type=int, default=min(5, os.cpu_count() or 1))
    args = parser.parse_args()
    if args.jobs < 1:
        parser.error("--jobs must be positive")
    states = {name: read_snapshot(args.input / (name + ".txt"), MODES[name])
              for name in args.screens}
    args.out.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(prefix="arcade-video-") as tmp:
        build = Path(tmp)
        rtl = ROOT / "src" / "arcade"
        run(["iverilog", "-g2012", "-s", "tb_arcade_screen", "-o", "frame.vvp",
             *sorted(rtl.glob("*.v")), ROOT / "sim" / "tb_arcade_screen.sv"],
            cwd=build, check=True)

        def capture(name):
            wd = build / name
            wd.mkdir()
            (wd / "snapshot.mem").write_text(states[name], encoding="ascii")
            result = run(["vvp", "../frame.vvp"], cwd=wd, text=True,
                         capture_output=True, timeout=300)
            if result.returncode or "PASS_ARCADE_SCREEN" not in result.stdout:
                raise RuntimeError(f"{name}: {result.stdout} {result.stderr}")
            target = args.out / (name + ".png")
            target.write_bytes(png_bytes((wd / "screen.rgb").read_bytes()))
            print(f"{target}  {result.stdout.splitlines()[0]}", flush=True)

        with ThreadPoolExecutor(max_workers=args.jobs) as pool:
            list(pool.map(capture, states))


if __name__ == "__main__":
    main()
