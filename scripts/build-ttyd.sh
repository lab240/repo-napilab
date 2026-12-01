#!/bin/bash
# ttyd (terminal in the browser) for Debian 13 trixie, amd64 and arm64.
#
# trixie has no ttyd package (bookworm and forky/sid do), and napiconfig needs it
# for the web terminal (napi-ttyd: the button gives 503 without /usr/bin/ttyd).
# Built from the upstream source at a release tag against the libraries of trixie
# (libuv, json-c, openssl; libwebsockets is linked in statically, as the upstream
# cmake does, but it still loads its libuv plugin at run time: without the package
# libwebsockets-evlib-uv ttyd exits with "failed to load evlib_uv" - 1.7.7-1napilab
# was published without that dependency and is broken); the web page is the html.h
# of the upstream tree.
# The Debian source package of sid does not build in trixie (wants node-xterm 5.5).
# The version stays below Debian's (1.7.7-8), so the package of a later release wins.
#
# Like build-rkdeveloptool.sh this one runs on a host WITH docker (not on the repo server):
#   scripts/build-ttyd.sh            -> out/ttyd_<ver>_{arm64,amd64}.deb
#   PUBLISH=1 scripts/build-ttyd.sh  -> also scp to repo.napilab.ru + reprepro includedeb
set -e

SRC_URL=https://github.com/tsl0922/ttyd
TAG=${TAG:-1.7.7}
REPO_HOST=${REPO_HOST:-repo.napilab.ru}
OUT=${OUT:-$(pwd)/out}
PKG_REV=${PKG_REV:-2}
PUBLISH=${PUBLISH:-0}
VER="${TAG}-${PKG_REV}napilab"

WORK=$(mktemp -d "${TMPDIR:-/tmp}/ttyd.XXXXXX")
trap 'rm -rf "$WORK"' EXIT
git -c advice.detachedHead=false clone -q --depth 1 --branch "$TAG" "$SRC_URL" "$WORK/src"
echo "Building ttyd $VER from $SRC_URL $TAG ($(git -C "$WORK/src" rev-parse --short HEAD))"
mkdir -p "$OUT"

NATIVE=$(dpkg --print-architecture)
# One container per architecture: the -dev packages of two architectures do not install together.
for ARCH in ${ARCHS:-arm64 amd64}; do
docker run --rm -v "$WORK:/w" -e VER="$VER" -e ARCH="$ARCH" -e HUID="$(id -u)" -e HGID="$(id -g)" debian:trixie bash -euc '
export DEBIAN_FRONTEND=noninteractive
trap "chown -R $HUID:$HGID /w" EXIT
NATIVE=$(dpkg --print-architecture)
T=$([ $ARCH = amd64 ] && echo x86_64-linux-gnu || echo aarch64-linux-gnu)
P=$([ $ARCH = amd64 ] && echo x86_64 || echo aarch64)
B=/w/b-$ARCH; D=/w/deb-$ARCH
[ $ARCH = $NATIVE ] || dpkg --add-architecture $ARCH
apt-get update -qq
apt-get install -y -qq --no-install-recommends build-essential cmake pkg-config dpkg-dev >/dev/null
if [ $ARCH = $NATIVE ]; then X=""; else
    apt-get install -y -qq --no-install-recommends crossbuild-essential-$ARCH >/dev/null
    X="-DCMAKE_SYSTEM_NAME=Linux -DCMAKE_SYSTEM_PROCESSOR=$P -DCMAKE_C_COMPILER=$T-gcc -DCMAKE_FIND_ROOT_PATH_MODE_PROGRAM=NEVER"
    export PKG_CONFIG_LIBDIR=/usr/lib/$T/pkgconfig:/usr/share/pkgconfig
fi
apt-get install -y --no-install-recommends libwebsockets-dev:$ARCH libjson-c-dev:$ARCH libuv1-dev:$ARCH zlib1g-dev:$ARCH >/w/apt-$ARCH.log 2>&1 \
    || { tail -30 /w/apt-$ARCH.log; exit 1; }
cmake -S /w/src -B $B -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=/usr -DCMAKE_LIBRARY_ARCHITECTURE=$T $X >/w/cmake-$ARCH.log 2>&1 \
    || { tail -30 /w/cmake-$ARCH.log; exit 1; }
make -C $B -s -j$(nproc) >/w/make-$ARCH.log 2>&1 || { tail -30 /w/make-$ARCH.log; exit 1; }
install -D -m755 $B/ttyd $D/usr/bin/ttyd
$T-strip $D/usr/bin/ttyd
install -D -m644 /w/src/man/ttyd.1 $D/usr/share/man/man1/ttyd.1 && gzip -9n $D/usr/share/man/man1/ttyd.1
install -D -m644 /w/src/LICENSE $D/usr/share/doc/ttyd/copyright
mkdir -p /w/s-$ARCH/debian && printf "Source: ttyd\n\nPackage: ttyd\nArchitecture: any\n" > /w/s-$ARCH/debian/control
DEPS=$(cd /w/s-$ARCH && dpkg-shlibdeps -O $D/usr/bin/ttyd 2>/w/shlibdeps-$ARCH.log | sed "s/^shlibs:Depends=//")
[ -n "$DEPS" ] || { cat /w/shlibdeps-$ARCH.log; exit 1; }
mkdir -p $D/DEBIAN
cat > $D/DEBIAN/control <<CTRL
Package: ttyd
Version: $VER
Section: web
Priority: optional
Architecture: $ARCH
Maintainer: NapiLab <info@napilab.ru>
Depends: $DEPS, libwebsockets-evlib-uv
Homepage: https://github.com/tsl0922/ttyd
Description: Share a terminal over the web
 ttyd runs a command (a shell, login) and serves it as a terminal in the
 browser. Debian 13 has no ttyd package; this one is built from the upstream
 release for trixie. It ships only the program: no service and no settings
 (napiconfig brings its own unit, napi-ttyd).
CTRL
dpkg-deb --root-owner-group -Zxz --build $D /w/ttyd_${VER}_${ARCH}.deb >/dev/null
'
done
cp "$WORK"/ttyd_"${VER}"_*.deb "$OUT/"
for f in "$OUT"/ttyd_"${VER}"_*.deb; do
    echo "$(basename "$f") $(stat -c %s "$f") bytes: $(dpkg-deb -f "$f" Depends)"
done

if [ "$PUBLISH" = 1 ]; then
    scp -q "$OUT"/ttyd_"${VER}"_*.deb "$REPO_HOST":/tmp/
    ssh "$REPO_HOST" "for f in /tmp/ttyd_${VER}_*.deb; do sudo reprepro -b /var/www/apt includedeb stable \$f; rm -f \$f; done; sudo reprepro -b /var/www/apt list stable ttyd"
fi
