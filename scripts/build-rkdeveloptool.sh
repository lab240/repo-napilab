#!/bin/bash
# rkdeveloptool (Rockchip USB flashing tool: maskrom / loader mode) for amd64 and arm64.
#
# Unlike the other scripts this one runs on a host WITH docker (not on the repo server):
# the binaries are built in Debian bullseye (glibc 2.31), so the package installs on
# Ubuntu 20.04 / 22.04 / 24.04 / 26.04 and Debian 11-13. Ubuntu < 24.04 has no
# rkdeveloptool package at all.
#
#   scripts/build-rkdeveloptool.sh            -> out/rkdeveloptool_<ver>_{amd64,arm64}.deb
#   PUBLISH=1 scripts/build-rkdeveloptool.sh  -> also scp to repo.napilab.ru + reprepro includedeb
set -e

SRC_URL=https://github.com/rockchip-linux/rkdeveloptool
REPO_HOST=${REPO_HOST:-repo.napilab.ru}
OUT=${OUT:-$(pwd)/out}
PKG_REV=${PKG_REV:-1}
PUBLISH=${PUBLISH:-0}

WORK=$(mktemp -d "${TMPDIR:-/tmp}/rkdeveloptool.XXXXXX")
trap 'rm -rf "$WORK"' EXIT
git clone -q "$SRC_URL" "$WORK/src"
HASH=$(git -C "$WORK/src" rev-parse --short HEAD)
DATE=$(git -C "$WORK/src" log -1 --format=%cd --date=format:%Y%m%d)
UPVER=$(sed -n 's/^AC_INIT(\[[^]]*\], *\([0-9.]*\).*/\1/p' "$WORK/src/configure.ac")
# Below the Debian/Ubuntu package (1.32+pine64git...): if the distro has one, apt may take it.
VER="${UPVER}+git${DATE}.${HASH}-${PKG_REV}napilab"
echo "Building rkdeveloptool $VER"
mkdir -p "$OUT"

docker run --rm -v "$WORK:/w" -e VER="$VER" -e HUID="$(id -u)" -e HGID="$(id -g)" debian:bullseye bash -euc '
NATIVE=$(dpkg --print-architecture)
CROSS=$([ "$NATIVE" = arm64 ] && echo amd64 || echo arm64)
dpkg --add-architecture $CROSS
# bullseye is end of life: its packages live on archive.debian.org
rm -f /etc/apt/sources.list.d/*
printf "%s\n" "deb http://archive.debian.org/debian bullseye main" \
    "deb http://archive.debian.org/debian bullseye-updates main" \
    "deb http://archive.debian.org/debian-security bullseye-security main" > /etc/apt/sources.list
apt-get -o Acquire::Check-Valid-Until=false update -qq
apt-get install -y -qq --no-install-recommends build-essential autoconf automake pkg-config \
    libusb-1.0-0-dev libusb-1.0-0-dev:$CROSS crossbuild-essential-$CROSS ca-certificates >/dev/null
cd /w/src && autoreconf --force --install >/dev/null 2>&1
for ARCH in $NATIVE $CROSS; do
    rm -rf /w/b-$ARCH && cp -a /w/src /w/b-$ARCH && cd /w/b-$ARCH
    if [ $ARCH = $NATIVE ]; then HOSTOPT=""; else
        T=$([ $ARCH = amd64 ] && echo x86_64-linux-gnu || echo aarch64-linux-gnu)
        HOSTOPT="--host=$T"; export PKG_CONFIG_LIBDIR=/usr/lib/$T/pkgconfig:/usr/share/pkgconfig
    fi
    ./configure -q $HOSTOPT CXXFLAGS="-O2 -Wno-format-truncation" >/dev/null
    make -s -j$(nproc) >/dev/null 2>&1 || make
    unset PKG_CONFIG_LIBDIR
    D=/w/deb-$ARCH
    install -D -m755 rkdeveloptool $D/usr/bin/rkdeveloptool
    ${T:+$T-}strip $D/usr/bin/rkdeveloptool 2>/dev/null || strip $D/usr/bin/rkdeveloptool
    install -D -m644 99-rk-rockusb.rules $D/lib/udev/rules.d/60-rkdeveloptool.rules
    install -D -m644 license.txt $D/usr/share/doc/rkdeveloptool/copyright
    install -D -m644 Readme.txt $D/usr/share/doc/rkdeveloptool/README
    mkdir -p $D/DEBIAN
    cat > $D/DEBIAN/control <<CTRL
Package: rkdeveloptool
Version: $VER
Section: utils
Priority: optional
Architecture: $ARCH
Maintainer: NapiLab <info@napilab.ru>
Depends: libc6 (>= 2.31), libgcc-s1, libstdc++6 (>= 10), libusb-1.0-0 (>= 2:1.0.12)
Homepage: https://github.com/rockchip-linux/rkdeveloptool
Description: Rockchip USB flashing tool (maskrom / loader mode)
 rkdeveloptool talks to Rockchip SoCs (RK3308, RK3566, RK3588, ...) in maskrom or
 loader mode over USB: download a loader (db), write/read flash and images (wl, rl,
 wl by partition), erase, reboot. Built from rockchip-linux/rkdeveloptool.
 The udev rule gives users access to the device without root.
CTRL
    cat > $D/DEBIAN/postinst <<"PI"
#!/bin/sh
set -e
if [ "$1" = configure ] && command -v udevadm >/dev/null 2>&1; then
    udevadm control --reload-rules 2>/dev/null || true
    udevadm trigger --subsystem-match=usb --attr-match=idVendor=2207 2>/dev/null || true
fi
PI
    chmod 755 $D/DEBIAN/postinst
    dpkg-deb --root-owner-group -Zxz --build $D /w/rkdeveloptool_${VER}_${ARCH}.deb >/dev/null
    unset T
done
chown -R $HUID:$HGID /w
'
cp "$WORK"/rkdeveloptool_*.deb "$OUT/"
ls -l "$OUT"/rkdeveloptool_"${VER}"_*.deb

if [ "$PUBLISH" = 1 ]; then
    scp -q "$OUT"/rkdeveloptool_"${VER}"_*.deb "$REPO_HOST":/tmp/
    ssh "$REPO_HOST" "for f in /tmp/rkdeveloptool_${VER}_*.deb; do sudo reprepro -b /var/www/apt includedeb stable \$f; rm -f \$f; done; sudo reprepro -b /var/www/apt list stable rkdeveloptool"
fi
