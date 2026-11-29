# shared helpers for prepare-initramfs.sh / mkoverlay.sh / mkrootfs.sh (sourced)
REPO=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
DL=${TB_CACHE:-$REPO/out/dl}
mkdir -p "$DL"

# Ubuntu busybox-static (arm64) as used for the initramfs. Pinned by sha256 (taken from the signed
# Ubuntu "resolute" Packages index).
BB_DEB=busybox-static_1.37.0-7ubuntu1_arm64.deb
BB_SHA=fcf50794faf920455895d7ef103d1c54b9ebf7f18d2e52982dbf3903b7769592

# fetch_busybox <outdir>: extracts usr/bin/busybox -> <outdir>/busybox, copyright -> <outdir>/copyright
fetch_busybox() {
    local out=$1 deb=$DL/$BB_DEB u
    if [ ! -f "$deb" ] || [ "$(sha256sum "$deb" | cut -d' ' -f1)" != "$BB_SHA" ]; then
        for u in ${TB_BUSYBOX_URL:-} "https://ports.ubuntu.com/pool/main/b/busybox/$BB_DEB" \
                 "https://launchpad.net/ubuntu/+archive/primary/+files/$BB_DEB"; do
            [ -n "$u" ] || continue
            curl -fsSL -m 120 -o "$deb" "$u" && [ "$(sha256sum "$deb" | cut -d' ' -f1)" = "$BB_SHA" ] && break
            rm -f "$deb"
        done
    fi
    [ -f "$deb" ] || { echo "ERROR: cannot download $BB_DEB with the pinned sha256" >&2; return 1; }
    local t; t=$(mktemp -d)
    dpkg-deb -x "$deb" "$t"
    mkdir -p "$out"
    install -m 755 "$t/usr/bin/busybox" "$out/busybox"
    install -m 644 "$t/usr/share/doc/busybox-static/copyright" "$out/copyright"
    rm -rf "$t"
}

# alpine_fetch <rootfs> pkg...   (verified download, nothing is executed; keys: keys/alpine)
alpine_fetch() {
    local root=$1; shift
    mkdir -p "$DL/alpine"
    python3 -I "$REPO/tools/alpine-fetch.py" "$DL/alpine" "$REPO/keys/alpine" "$root" "$@"
}
