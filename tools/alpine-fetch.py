#!/usr/bin/env python3
"""Fetch + verify Alpine aarch64 packages WITHOUT executing anything from them.
usage: python3 -I fetch.py <workdir> <keysdir> <rootfs> pkg...
 - index: RSA-SHA1 signature (stream 0) over stream 1, verified with openssl + alpine-keys
 - apk:   signature over control stream, C: (sha1 of control stream) from signed index,
          datahash (sha256 of data stream) from signed .PKGINFO
 - data stream extracted with tar into <rootfs>
"""
import base64, hashlib, io, os, subprocess, sys, tarfile, urllib.request, zlib

MIRROR = "https://dl-cdn.alpinelinux.org/alpine/v3.24"
REPOS = ["main", "community"]


def streams(blob):
    """split concatenated gzip streams -> list of raw byte slices"""
    out, off = [], 0
    while off < len(blob):
        d = zlib.decompressobj(31)
        d.decompress(blob[off:])
        while not d.eof:
            raise ValueError("truncated gzip")
        end = len(blob) - len(d.unused_data)
        out.append(blob[off:end])
        off = end
    return out


def verify_sig(sigstream, signed, keys, what):
    t = tarfile.open(fileobj=io.BytesIO(zlib.decompress(sigstream, 31)), mode="r:")
    m = t.next()
    name = m.name
    assert name.startswith(".SIGN.RSA."), (what, name)
    keyname = name[len(".SIGN.RSA."):]
    if keyname.startswith("256."):
        raise SystemExit(f"{what}: unexpected sha256 sig")
    key = os.path.join(keys, keyname)
    assert os.path.isfile(key), (what, "unknown key", keyname)
    sig = t.extractfile(m).read()
    tmp = os.path.join(WORK, "tmp")
    open(tmp + ".sig", "wb").write(sig)
    open(tmp + ".dat", "wb").write(signed)
    r = subprocess.run(["openssl", "dgst", "-sha1", "-verify", key, "-signature",
                        tmp + ".sig", tmp + ".dat"], capture_output=True, text=True)
    if r.stdout.strip() != "Verified OK":
        raise SystemExit(f"{what}: SIGNATURE FAIL {r.stdout} {r.stderr}")
    return keyname


def get(url, path):
    if not os.path.exists(path):
        with urllib.request.urlopen(url, timeout=60) as r:
            data = r.read()
        open(path, "wb").write(data)
    return open(path, "rb").read()


def load_index(repo, keys):
    blob = get(f"{MIRROR}/{repo}/aarch64/APKINDEX.tar.gz", os.path.join(WORK, f"APKINDEX-{repo}.tar.gz"))
    s = streams(blob)
    k = verify_sig(s[0], b"".join(s[1:]), keys, f"APKINDEX {repo}")
    print(f"index {repo}: signature OK ({k})")
    t = tarfile.open(fileobj=io.BytesIO(zlib.decompress(b"".join(s[1:]), 31)) if len(s) == 2
                     else io.BytesIO(b"".join(zlib.decompress(x, 31) for x in s[1:])), mode="r:")
    txt = t.extractfile("APKINDEX").read().decode()
    pkgs = []
    for block in txt.strip().split("\n\n"):
        p = {"repo": repo}
        for line in block.splitlines():
            if len(line) > 2 and line[1] == ":":
                p[line[0]] = line[2:]
        pkgs.append(p)
    return pkgs


def strip_ver(dep):
    for op in (">=", "<=", "~", "=", ">", "<"):
        if op in dep:
            return dep.split(op)[0]
    return dep


def main():
    global WORK
    WORK, keys, rootfs = sys.argv[1:4]
    want = sys.argv[4:]
    os.makedirs(rootfs, exist_ok=True)
    allp = []
    for r in REPOS:
        allp += load_index(r, keys)
    byname, prov = {}, {}
    for p in allp:
        byname.setdefault(p["P"], p)
        for x in p.get("p", "").split():
            prov.setdefault(strip_ver(x), p)
    sel, todo = {}, list(want)
    while todo:
        d = todo.pop()
        if d.startswith("!"):
            continue
        n = strip_ver(d)
        p = byname.get(n) or prov.get(n)
        if not p:
            raise SystemExit(f"unresolved: {d}")
        if p["P"] in sel:
            continue
        sel[p["P"]] = p
        todo += p.get("D", "").split()
    print("packages:", " ".join(sorted(sel)))
    total = 0
    for name, p in sorted(sel.items()):
        fn = f"{name}-{p['V']}.apk"
        blob = get(f"{MIRROR}/{p['repo']}/aarch64/{fn}", os.path.join(WORK, fn))
        s = streams(blob)
        assert len(s) == 3, (fn, len(s))
        verify_sig(s[0], s[1], keys, fn)
        csum = "Q1" + base64.b64encode(hashlib.sha1(s[1]).digest()).decode()
        if csum != p["C"]:
            raise SystemExit(f"{fn}: control checksum mismatch")
        ct = tarfile.open(fileobj=io.BytesIO(zlib.decompress(s[1], 31)), mode="r:")
        info = ct.extractfile(".PKGINFO").read().decode()
        dh = [l.split(" = ")[1] for l in info.splitlines() if l.startswith("datahash = ")]
        if not dh or hashlib.sha256(s[2]).hexdigest() != dh[0]:
            raise SystemExit(f"{fn}: datahash mismatch")
        data = os.path.join(WORK, fn + ".data.tar.gz")
        open(data, "wb").write(s[2])
        subprocess.run(["tar", "-xzf", data, "-C", rootfs, "--no-same-owner",
                        "--exclude=.PKGINFO", "--exclude=.SIGN.*", "--warning=no-unknown-keyword"],
                       check=True)
        total += len(blob)
        print(f"ok {fn} ({len(blob)} B)")
    print(f"done: {len(sel)} packages, {total} bytes, all signatures/checksums verified")


if __name__ == "__main__":
    main()
