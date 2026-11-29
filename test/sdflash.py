#!/usr/bin/env python3
"""Write images to the microSD card of a running fail-safe test kernel over the USB shell.

usage:
  sdflash.py check                   show the card, verify it is the expected SD card
  sdflash.py mbr <layout>            write an MBR partition table, layout e.g. "4096M,rest" (MiB sizes)
  sdflash.py write <image> <part>    stream <image> into /dev/mmcblk1p<part> in 32 MiB chunks (sha256 per chunk)

Safety: every remote write first checks that /dev/mmcblk1 is an SD card on the sdhc_2 controller
(7864900.mmc) and that its size is within TB_SD_MIN..TB_SD_MAX sectors (default: 29..33 GB).
The eMMC (mmcblk0) is never addressed.
"""
import hashlib, os, subprocess, sys, tempfile

USBSH = [sys.executable, os.path.join(os.path.dirname(os.path.abspath(__file__)), "usbsh.py")]
SD_MIN = int(os.environ.get("TB_SD_MIN", 29 * 10**9 // 512))
SD_MAX = int(os.environ.get("TB_SD_MAX", 33 * 10**9 // 512))
CHUNK = 32 * 1024 * 1024

GUARD = (
    "D=/sys/block/mmcblk1; "
    "case \"$(readlink -f $D/device)\" in *7864900.mmc*) ;; *) echo GUARD''-FAIL-controller; exit 1;; esac; "
    "[ \"$(cat $D/device/type)\" = SD ] || { echo GUARD''-FAIL-type; exit 1; }; "
    "s=$(cat $D/size); [ $s -ge %d ] && [ $s -le %d ] || { echo GUARD''-FAIL-size-$s; exit 1; }; "
    "grep -q '^/dev/mmcblk1' /proc/mounts && { echo GUARD''-FAIL-mounted; exit 1; }; " % (SD_MIN, SD_MAX)
)


def run(cmd, timeout=60):
    # subshell: a failing guard must not exit the USB login shell itself
    r = subprocess.run(USBSH + ["run", "( " + cmd + " )", str(timeout)], capture_output=True, text=True)
    out = r.stdout
    if "GUARD-FAIL" in out:
        sys.exit("ABORT: " + out.strip())
    if "GUARD-OK" not in out and "GUARD" in cmd and "echo GUARD''-OK" in cmd:
        sys.exit("ABORT: guard did not confirm: " + out.strip())
    return out


def put(local, remote):
    r = subprocess.run(USBSH + ["put", local, remote], capture_output=True, text=True)
    if r.returncode != 0 or "OK" not in r.stdout:
        sys.exit("put failed: " + r.stdout + r.stderr)


def check():
    print(run(GUARD + "echo GUARD''-OK; cat $D/size; cat $D/device/name; cat /proc/partitions | grep mmcblk1"))


def mbr(layout):
    out = run(GUARD + "cat $D/size")
    sectors = int([l for l in out.split() if l.isdigit()][-1])
    parts, start = [], 2048
    for i, f in enumerate(layout.split(",")):
        if f == "rest":
            size = (sectors - start) // 2048 * 2048
        else:
            size = int(f.rstrip("M")) * 2048
        parts.append((start, size))
        start += size
    if start > sectors or len(parts) > 4:
        sys.exit("layout does not fit")
    mbrb = bytearray(512)
    for i, (st, sz) in enumerate(parts):
        e = bytearray(16)
        e[0] = 0
        e[1:4] = b"\xfe\xff\xff"
        e[4] = 0x83
        e[5:8] = b"\xfe\xff\xff"
        e[8:12] = st.to_bytes(4, "little")
        e[12:16] = sz.to_bytes(4, "little")
        mbrb[446 + 16 * i: 462 + 16 * i] = e
    mbrb[440:444] = os.urandom(4)  # disk signature
    mbrb[510:512] = b"\x55\xaa"
    with tempfile.NamedTemporaryFile(delete=False) as t:
        t.write(bytes(mbrb) + bytes(2048 * 512 - 512))  # MBR + zeroed gap up to 1 MiB
    put(t.name, "/tmp/mbr.bin")
    os.unlink(t.name)
    print(run(GUARD + "dd if=/tmp/mbr.bin of=/dev/mmcblk1 bs=1M count=1 conv=fsync 2>&1 && rm /tmp/mbr.bin && "
              "blockdev --rereadpt /dev/mmcblk1; sleep 1; cat /proc/partitions | grep mmcblk1", 60))
    for i, (st, sz) in enumerate(parts):
        print("p%d start=%d sectors size=%d MiB" % (i + 1, st, sz // 2048))


def write(image, part):
    total = os.path.getsize(image)
    dev = "/dev/mmcblk1p%d" % int(part)
    out = run(GUARD + "[ -b %s ] || { echo GUARD''-FAIL-nopart; exit 1; }; blockdev --getsize64 %s" % (dev, dev))
    psize = int([l for l in out.split() if l.isdigit()][-1])
    if total > psize:
        sys.exit("image (%d) larger than %s (%d)" % (total, dev, psize))
    full = hashlib.sha256()
    with open(image, "rb") as f:
        n = 0
        while True:
            data = f.read(CHUNK)
            if not data:
                break
            full.update(data)
            with tempfile.NamedTemporaryFile(delete=False) as t:
                t.write(data)
            put(t.name, "/tmp/chunk.bin")
            os.unlink(t.name)
            run(GUARD + "dd if=/tmp/chunk.bin of=%s bs=1M seek=%d conv=fsync,notrunc 2>/dev/null && rm /tmp/chunk.bin"
                % (dev, n * CHUNK // (1024 * 1024)), 120)
            n += 1
            print("\r%s: %d/%d MiB" % (dev, min(n * 32, (total + 2**20 - 1) // 2**20), (total + 2**20 - 1) // 2**20),
                  end="", flush=True)
    print()
    # verify what is on the card
    out = run(GUARD + "head -c %d %s | sha256sum" % (total, dev), 600)
    remote = out.split()[0] if out.split() else ""
    ok = remote == full.hexdigest()
    print("verify %s: %s" % (dev, "OK" if ok else "MISMATCH %s != %s" % (remote, full.hexdigest())))
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    a = sys.argv[1:]
    if a[:1] == ["check"]:
        check()
    elif a[:1] == ["mbr"] and len(a) == 2:
        mbr(a[1])
    elif a[:1] == ["write"] and len(a) == 3:
        write(a[1], a[2])
    else:
        sys.exit(__doc__)
