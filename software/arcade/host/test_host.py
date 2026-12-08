"""Offline checks. No real port, display or keyboard is accessed."""
import ctypes as c
from pathlib import Path
import struct
import sys
import tempfile
import unittest
from unittest.mock import Mock, patch

import arcade_host as host
from winserial import DCB, Serial, port_name


class WireTests(unittest.TestCase):
    def test_keyboard_order_and_simultaneous_keys(self):
        for i, key in enumerate((87, 83, 65, 68, 74, 38, 40, 37, 39, 0x61, 13, 27, 32, 82)):
            self.assertEqual(host.sample({key}.__contains__, True), 1 << i)
        held = {87, 74, 38, 0xBC}  # W, J, Up, comma
        self.assertEqual(host.keyboard_packet(host.sample(held.__contains__, True)),
                         bytes.fromhex("a5 31 02 96"))

    def test_action_aliases_and_confirm(self):
        def sample(*keys):
            return host.sample(keys.__contains__, True)

        self.assertEqual(sample(ord("J")), 0x10)
        self.assertEqual(sample(ord("F")), 0x400)
        self.assertEqual(sample(ord("F"), 0x0D), 0x400)
        # Top-row 1, both Ctrl keys, End, period and numpad decimal.
        self.assertEqual(sample(ord("1"), 0xA2, 0xA3, 0x23, 0xBE, 0x6E), 0)
        for keys in ((0x61,), (0xBC,), (0x61, 0xBC)):
            self.assertEqual(sample(*keys), 0x200)
            self.assertEqual(host.keyboard_packet(sample(ord("W"), ord("J"), 0x26, *keys)),
                             bytes.fromhex("a5 31 02 96"))
            self.assertEqual(host.sample(keys.__contains__, False), 0)
        # Overlap, then release either physical key: no new action edge.
        for a, b in ((0xBC, 0x61), (0x61, 0xBC)):
            self.assertEqual([sample(*s) for s in ((), (a,), (a, b), (b,), ())],
                             [0, 0x200, 0x200, 0x200, 0])

    def test_uart_example_from_checkout(self):
        # Match the exact on-wire program exercised by tb_arcade.sv.
        port = Mock()
        image = host.read_image(Path(__file__).resolve().parents[1] / "sample.bin")
        host.upload(port, image)
        port.write.assert_called_once_with(
            b"RVA1" + struct.pack("<II", 24, 0xabf2f3d8) +
            bytes.fromhex("1305000093024006330555009382f2ffe39c02fe67800000"))

    def test_focus_release(self):
        down = Mock(return_value=True)
        self.assertEqual(host.sample(down, False), 0)
        down.assert_not_called()
        port = Mock()
        host.release_all(port)
        port.write.assert_called_once_with(bytes.fromhex("a5 00 00 a5"))
        port.drain.assert_called_once()

    def test_header_and_standard_crc_vector(self):
        port = Mock()
        host.upload(port, b"123456789")
        port.write.assert_called_once_with(b"RVA1" + bytes.fromhex("09 00 00 00 26 39 f4 cb") + b"123456789")
        port.drain.assert_called_once()

    def test_image_bounds_and_binary_transparency(self):
        with tempfile.TemporaryDirectory() as d:
            file = Path(d) / "app.bin"
            for n in (0, 3, 8193):
                file.write_bytes(bytes(n))
                with self.assertRaises(ValueError):
                    host.read_image(file)
            for n in (4, 7, 8192):
                payload = (bytes(range(256)) * 32)[:n]
                file.write_bytes(payload)
                port = Mock()
                host.upload(port, host.read_image(file))
                sent = port.write.call_args.args[0]
                self.assertEqual(sent[:8], b"RVA1" + struct.pack("<I", n))
                self.assertEqual(sent[12:], payload)
            with self.assertRaises(ValueError):
                host.read_image(file.with_suffix(".elf"))

    def test_invalid_port_and_partial_writes(self):
        self.assertEqual(port_name("com12"), "COM12")
        for name in ("COM0", "COM1.txt", "C:/file"):
            with self.assertRaises(ValueError):
                port_name(name)
        port = Serial.__new__(Serial)
        port.api, port.handle = Mock(), 42
        wire = bytearray()

        def short_write(handle, buf, count, written, _):
            self.assertEqual(handle, 42)
            n = min(3, count)
            wire.extend(buf[:n])
            written._obj.value = n
            return 1

        port.api.WriteFile.side_effect = short_write
        port.write(b"\0a\0b\0c\0")
        self.assertEqual(wire, b"\0a\0b\0c\0")
        port.api.WriteFile.side_effect = lambda *_: 1
        with self.assertRaises(TimeoutError):
            port.write(b"a")

    @unittest.skipUnless(sys.platform == "win32", "Windows ABI")
    def test_exclusive_8n1_nontruncated_handle(self):
        k = Mock()
        handle = 0x123456789
        k.CreateFileW.return_value = handle
        with patch("ctypes.WinDLL", return_value=k):
            port = Serial("com17")
            port.close()
        k.CreateFileW.assert_called_once_with(r"\\.\COM17", 0xC0000000, 0, None, 3, 0, None)
        self.assertEqual(c.sizeof(DCB), 28)
        cfg = k.SetCommState.call_args.args[1]._obj
        self.assertEqual((cfg.BaudRate, cfg.ByteSize, cfg.Parity, cfg.StopBits, cfg.flags),
                         (115200, 8, 0, 0, 1))
        k.CloseHandle.assert_called_once_with(handle)

    @unittest.skipUnless(sys.platform == "win32", "Windows controller")
    def test_single_f9_transfer_and_resume(self):
        # Exercise the real polling loop with fake Tk and Win32 functions.
        import tkinter as tk
        gui, user, port = Mock(), Mock(), Mock()
        user.GetAncestor.return_value = 20
        user.GetForegroundWindow.side_effect = [20, 20, 20, 30, 20]
        user.GetAsyncKeyState.side_effect = lambda k: 0x8000 if k in (host.F9, ord("W")) else 0
        gui.update.side_effect = [None] * 5 + [KeyboardInterrupt]
        with patch("ctypes.WinDLL", return_value=user), patch.object(tk, "Tk", return_value=gui), \
             patch.object(tk, "Label"), patch("arcade_host.read_image", return_value=b"1234"), \
             patch("time.sleep"), self.assertRaises(KeyboardInterrupt):
            host.controller(port, "COM9", Path("demo.bin"))
        sent = [call.args[0] for call in port.write.call_args_list]
        self.assertEqual(len(sent), 7)
        self.assertEqual(sent[1][:4], b"RVA1")
        self.assertEqual(sent[1][12:], b"1234")
        self.assertEqual(sent[:1] + sent[2:], [host.keyboard_packet(i) for i in (0, 1, 1, 0, 1, 0)])


if __name__ == "__main__":
    unittest.main()
