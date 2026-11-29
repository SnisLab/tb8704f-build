#!/usr/bin/env python3
"""Talk to the TB-8704F test kernel's g_serial shell directly via usbfs.

usbsh.py probe                 -> exit 0 if gadget present
usbsh.py run 'cmd' [timeout]   -> run shell command, print output
usbsh.py get /remote/file out  -> copy a (text/binary) file via base64
usbsh.py put local /remote/file -> upload via base64 heredoc (sha256 checked)
"""
import ctypes, fcntl, glob, os, sys, time, base64

VID, PID = 0x18D1, 0x5AF0
EP_OUT, EP_IN = 0x01, 0x81
DATA_IF, CTRL_IF = 1, 0

class Bulk(ctypes.Structure):
    _fields_ = [("ep", ctypes.c_uint), ("len", ctypes.c_uint),
                ("timeout", ctypes.c_uint), ("data", ctypes.c_void_p)]
class Ctrl(ctypes.Structure):
    _fields_ = [("bRequestType", ctypes.c_uint8), ("bRequest", ctypes.c_uint8),
                ("wValue", ctypes.c_uint16), ("wIndex", ctypes.c_uint16),
                ("wLength", ctypes.c_uint16), ("timeout", ctypes.c_uint32),
                ("data", ctypes.c_void_p)]
class DiscClaim(ctypes.Structure):
    _fields_ = [("interface", ctypes.c_uint), ("flags", ctypes.c_uint),
                ("driver", ctypes.c_char * 256)]

USBDEVFS_CONTROL = 0xC0185500
USBDEVFS_BULK = 0xC0185502
USBDEVFS_DISCONNECT_CLAIM = 0x8108551B


def find():
    for d in glob.glob("/sys/bus/usb/devices/*"):
        try:
            v = int(open(d + "/idVendor").read(), 16)
            p = int(open(d + "/idProduct").read(), 16)
        except OSError:
            continue
        if (v, p) == (VID, PID):
            b = int(open(d + "/busnum").read()); n = int(open(d + "/devnum").read())
            return "/dev/bus/usb/%03d/%03d" % (b, n)
    return None


class Dev:
    def __init__(self, path):
        self.fd = os.open(path, os.O_RDWR)
        for itf in (CTRL_IF, DATA_IF):
            dc = DiscClaim(itf, 0, b"")
            fcntl.ioctl(self.fd, USBDEVFS_DISCONNECT_CLAIM, dc)
        c = Ctrl(0x21, 0x22, 3, CTRL_IF, 0, 1000, None)  # SET_CONTROL_LINE_STATE DTR|RTS
        try:
            fcntl.ioctl(self.fd, USBDEVFS_CONTROL, c)
        except OSError:
            pass

    def write(self, data: bytes):
        buf = ctypes.create_string_buffer(data, len(data))
        b = Bulk(EP_OUT, len(data), 30000, ctypes.addressof(buf))
        fcntl.ioctl(self.fd, USBDEVFS_BULK, b)

    def read(self, timeout_ms=200) -> bytes:
        buf = ctypes.create_string_buffer(16384)
        b = Bulk(EP_IN, 16384, timeout_ms, ctypes.addressof(buf))
        try:
            n = fcntl.ioctl(self.fd, USBDEVFS_BULK, b)
        except OSError:
            return b""
        return buf.raw[:n]

    def run(self, cmd, timeout=30):
        tag = "TBEND%d" % int(time.time() * 1000 % 1e9)
        # quoted split so the echoed command line does not contain the marker
        self.write(("%s; echo %s''%s\n" % (cmd, tag[:3], tag[3:])).encode())
        out = b""; t = time.time() + timeout
        while time.time() < t:
            out += self.read()
            i = out.find(tag.encode() + b"\r\n")
            if i < 0:
                i = out.find(tag.encode() + b"\n")
            if i >= 0:
                out = out[:i]
                break
        txt = out.decode(errors="replace").replace("\r\n", "\n")
        lines = txt.split("\n")
        # drop echoed command line(s) and prompts
        lines = [l for l in lines if tag[:3] + "''" not in l]
        return "\n".join(lines).strip("\n")


def main():
    a = sys.argv[1:]
    p = find()
    if a[0] == "probe":
        print(p or ""); sys.exit(0 if p else 1)
    if not p:
        print("gadget not found", file=sys.stderr); sys.exit(2)
    d = Dev(p)
    d.write(b"\n"); time.sleep(0.3); d.read()
    if a[0] == "run":
        print(d.run(a[1], int(a[2]) if len(a) > 2 else 30))
    elif a[0] == "get":
        txt = d.run("echo B''EGIN64; base64 %s; echo E''ND64" % a[1], 180)
        body = txt.split("BEGIN64\n", 1)[1].split("END64", 1)[0]
        open(a[2], "wb").write(base64.b64decode("".join(body.split())))
        print("saved", a[2])
    elif a[0] == "put":  # put local /remote/file  (base64 heredoc, echo off, sha256 check)
        import hashlib
        data = open(a[1], "rb").read()
        d.run("stty -echo 2>/dev/null; true", 5)
        b64 = base64.encodebytes(data)  # 76-char lines
        t0 = time.time()
        d.write(("base64 -d > %s <<'B64EOF'\n" % a[2]).encode())
        for i in range(0, len(b64), 16384):
            d.write(b64[i:i + 16384])
        d.write(b"B64EOF\n")
        rem = d.run("sha256sum %s" % a[2], 600)
        dt = time.time() - t0
        ok = hashlib.sha256(data).hexdigest() in rem
        print("put %s -> %s: %d bytes in %.1fs (%.0f KB/s) %s" % (
            a[1], a[2], len(data), dt, len(data) / 1024 / max(dt, 0.001), "OK" if ok else "MISMATCH " + rem))
        sys.exit(0 if ok else 1)

main()
