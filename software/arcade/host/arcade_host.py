"""Basys 3 game controller and RVA1 sender. Requires standard Windows Python 3."""
import argparse
from contextlib import closing
import ctypes as c
from pathlib import Path
import struct
import sys
import time
import zlib

from winserial import Serial, list_ports


MAX_IMAGE = 8192
# One group per wire bit. Aliases share the same held state and rising edge.
KEYS = (
    (ord("W"),), (ord("S"),), (ord("A"),), (ord("D"),), (ord("J"),),
    (0x26,), (0x28,), (0x25,), (0x27,), (0x61, 0xBC),  # VK_NUMPAD1 / VK_OEM_COMMA
    (0x0D, ord("F")), (0x1B,), (0x20,), (ord("R"),),  # Enter / F confirm
)
F9 = 0x78


def sample(down, focused):
    if not focused:
        return 0
    return sum(1 << i for i, group in enumerate(KEYS) if any(down(vk) for vk in group))


def keyboard_packet(mask):
    lo, hi = mask & 255, mask >> 8
    return bytes((0xA5, lo, hi, 0xA5 ^ lo ^ hi))


def read_image(path):
    if path.suffix.lower() != ".bin":
        raise ValueError("请选择链接到 0x5000 的 .bin 文件")
    with path.open("rb") as f:
        data = f.read(MAX_IMAGE + 1)
    if not 4 <= len(data) <= MAX_IMAGE:
        raise ValueError(f"程序大小应为 4 到 {MAX_IMAGE} 字节")
    return data


def upload(port, data):
    crc = zlib.crc32(data)
    port.write(struct.pack("<4sII", b"RVA1", len(data), crc) + data)
    port.drain()
    return f"电脑已发送 {len(data)} 字节，CRC32 {crc:08X}。请在 VGA 上确认结果。"


def release_all(port):
    port.write(keyboard_packet(0))
    port.drain()


def controller(port, name, image):
    import tkinter as tk
    from tkinter import filedialog

    user = c.WinDLL("user32")
    user.GetForegroundWindow.restype = c.c_void_p
    user.GetAncestor.argtypes = [c.c_void_p, c.c_uint]
    user.GetAncestor.restype = c.c_void_p
    user.GetAsyncKeyState.argtypes = [c.c_int]
    user.GetAsyncKeyState.restype = c.c_short

    def down(vk):
        return bool(user.GetAsyncKeyState(vk) & 0x8000)

    running = True

    def stop(event=None):
        nonlocal running
        running = False

    root = tk.Tk()
    root.title(f"RISC-V ARCADE   /   {name.upper()}    115200 8N1")
    root.configure(bg="#101526", padx=26, pady=18)
    root.protocol("WM_DELETE_WINDOW", stop)
    root.bind("<Control-c>", stop)
    root.bind("<Control-C>", stop)

    def line(text="", color="#EDF1FF", font=("Microsoft YaHei UI", 11)):
        label = tk.Label(root, text=text, bg="#101526", fg=color, anchor="w",
                         justify="left", font=font, wraplength=500)
        label.pack(anchor="w", pady=4)
        return label

    line("RISC-V  /  ARCADE", "#58E2CF", ("Consolas", 22, "bold"))
    line("P1    W A S D  +  J       P2    方向键  +  小键盘 1 或逗号键 (,)")
    line("小键盘 1 需开启 Num Lock。", "#58E2CF")
    line("Enter / F 确认    Esc 返回    空格 暂停    R 重开    Ctrl+C 退出")
    line("先在 VGA 进入 UART LOADER，再按 F9 发送程序。", "#FFD37F")
    info = line(image.name if image else "未指定程序，F9 时选择 .bin 文件", "#FFD37F")
    status = line()
    root.update_idletasks()
    # GA_ROOT finds the actual Tk top-level HWND even under Windows Terminal.
    hwnd = user.GetAncestor(root.winfo_id(), 2)
    if not hwnd:
        root.destroy()
        raise OSError("无法取得控制窗口句柄")

    previous_f9 = False
    deadline = time.monotonic()
    last = None
    try:
        while running:
            root.update()
            if not running:
                break
            focused = user.GetForegroundWindow() == hwnd
            f9 = focused and down(F9)
            if f9 and not previous_f9:
                # One thread owns the port, including the entire blocking upload.
                release_all(port)
                if not image:
                    choice = filedialog.askopenfilename(parent=root, filetypes=[("RV32IM", "*.bin")])
                    if choice:
                        image = Path(choice)
                if image:
                    try:
                        data = read_image(image)
                    except (OSError, ValueError) as exc:
                        info.config(text=str(exc))
                        image = None
                    else:
                        info.config(text=f"正在发送 {image.name} …")
                        root.update_idletasks()
                        info.config(text=upload(port, data))
                previous_f9 = True
                deadline = time.monotonic()
                continue
            # Refocusing with F9 already held must not start an upload.
            previous_f9 = f9 or not focused
            mask = sample(down, focused)
            port.write(keyboard_packet(mask))
            if last != (focused, mask):
                status.config(text=(f"已连接   ·   按键 {mask:04X}" if focused else "窗口失焦   ·   按键已清空"),
                              fg="#58E2CF" if focused else "#FFD37F")
                last = (focused, mask)
            deadline += 1 / 60
            now = time.monotonic()
            if deadline <= now:
                deadline = now + 1 / 60
            time.sleep(deadline - now)
    finally:
        root.destroy()
        release_all(port)


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("port", nargs="?", help="COM port, e.g. COM5")
    ap.add_argument("--list", action="store_true", help="list serial ports and exit")
    ap.add_argument("--image", type=Path, help="RV32IM .bin linked at 0x5000")
    ap.add_argument("--send-only", action="store_true", help="send once without starting the controller")
    args = ap.parse_args()
    if sys.platform != "win32":
        ap.error("Run this tool on Windows")
    if args.list or not args.port:
        print("Available ports:", ", ".join(list_ports()) or "(none)")
        if args.list:
            return
        args.port = input("Basys 3 COM port: ").strip()
    if args.send_only:
        if not args.image:
            ap.error("--send-only requires --image")
        data = read_image(args.image)
        with closing(Serial(args.port)) as port:
            print(upload(port, data))
    else:
        with closing(Serial(args.port)) as port:
            controller(port, args.port, args.image)


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        sys.exit(130)
    except (OSError, ValueError, ImportError, EOFError) as exc:
        sys.exit(f"Arcade host: {exc}")
