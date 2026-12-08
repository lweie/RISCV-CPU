"""Small blocking, write-only Win32 COM transport. No driver settings inherited."""
import ctypes as c
from ctypes import wintypes as w
import re


class DCB(c.Structure):
    _fields_ = [
        ("DCBlength", w.DWORD), ("BaudRate", w.DWORD), ("flags", w.DWORD),
        ("wReserved", w.WORD), ("XonLim", w.WORD), ("XoffLim", w.WORD),
        ("ByteSize", w.BYTE), ("Parity", w.BYTE), ("StopBits", w.BYTE),
        ("XonChar", c.c_char), ("XoffChar", c.c_char), ("ErrorChar", c.c_char),
        ("EofChar", c.c_char), ("EvtChar", c.c_char), ("wReserved1", w.WORD),
    ]


def port_name(name):
    if not re.fullmatch(r"COM[1-9][0-9]*", name.upper()):
        raise ValueError("Expected a serial port such as COM5")
    return name.upper()


def list_ports():
    import winreg
    try:
        with winreg.OpenKey(winreg.HKEY_LOCAL_MACHINE, r"HARDWARE\DEVICEMAP\SERIALCOMM") as key:
            names = (winreg.EnumValue(key, i)[1] for i in range(winreg.QueryInfoKey(key)[1]))
            ports = {s.upper() for s in names if re.fullmatch(r"COM[1-9][0-9]*", s.upper())}
            return sorted(ports, key=lambda s: int(s[3:]))
    except FileNotFoundError:
        return []


def checked(ok):
    if not ok:
        raise c.WinError(c.get_last_error())


class Serial:
    def __init__(self, name):
        name = port_name(name)
        k = self.api = c.WinDLL("kernel32", use_last_error=True)
        k.CreateFileW.argtypes = [w.LPCWSTR, w.DWORD, w.DWORD, w.LPVOID, w.DWORD,
                                  w.DWORD, w.HANDLE]
        k.CreateFileW.restype = w.HANDLE
        k.GetCommState.argtypes = k.SetCommState.argtypes = [w.HANDLE, c.POINTER(DCB)]
        k.SetCommTimeouts.argtypes = [w.HANDLE, c.POINTER(w.DWORD)]
        k.WriteFile.argtypes = [w.HANDLE, w.LPCVOID, w.DWORD, c.POINTER(w.DWORD), w.LPVOID]
        k.FlushFileBuffers.argtypes = k.CloseHandle.argtypes = [w.HANDLE]
        # Exclusive, synchronous, OPEN_EXISTING. The prefix supports COM10 and above.
        self.handle = k.CreateFileW("\\\\.\\" + name, 0xc0000000, 0, None, 3, 0, None)
        checked(self.handle != w.HANDLE(-1).value)
        try:
            cfg = DCB()
            cfg.DCBlength = c.sizeof(cfg)
            checked(k.GetCommState(self.handle, c.byref(cfg)))
            cfg.BaudRate, cfg.ByteSize, cfg.Parity, cfg.StopBits = 115200, 8, 0, 0
            cfg.flags = 1  # fBinary only; no CTS/DSR or XON/XOFF flow control
            cfg.XonChar, cfg.XoffChar = b"\x11", b"\x13"
            checked(k.SetCommState(self.handle, c.byref(cfg)))
            # Three read fields unused. A full 8204-byte transfer takes ~713 ms.
            checked(k.SetCommTimeouts(self.handle, (w.DWORD * 5)(0, 0, 0, 0, 2000)))
        except BaseException:
            self.close()
            raise

    def write(self, data):
        while data:
            n = w.DWORD()
            checked(self.api.WriteFile(self.handle, data, len(data), c.byref(n), None))
            if not n.value:
                raise TimeoutError("Serial write timed out")
            data = data[n.value:]

    def drain(self):
        checked(self.api.FlushFileBuffers(self.handle))

    def close(self):
        self.api.CloseHandle(self.handle)
