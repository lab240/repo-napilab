#!/bin/bash
# mbusgw-t2r (Modbus TCP -> RTU gateway): the release .deb files of the upstream
# project are published as they are, nothing is built here.
#
# Replaces build-mbus-gw-t2r.sh (our own build, package mbus-gw-t2r 1:0.13.x):
# upstream ships .deb with the unit, mbus-ctl and the settings since 1.x.
# Package name, paths and unit differ from the old one, and the upstream package
# does not declare Conflicts/Replaces: remove mbus-gw-t2r before installing it.
#
# Runs on a host with the GitHub CLI (not on the repo server):
#   scripts/publish-mbusgw-t2r.sh [tag]            -> out/mbusgw-t2r_<ver>_{amd64,arm64}.deb
#   PUBLISH=1 scripts/publish-mbusgw-t2r.sh [tag]  -> also scp to repo.napilab.ru + reprepro includedeb
# Without a tag the latest release is taken.
set -e

GH_REPO=napilab/mbus-gw-t2r
REPO_HOST=${REPO_HOST:-repo.napilab.ru}
OUT=${OUT:-$(pwd)/out}
PUBLISH=${PUBLISH:-0}
TAG=${1:-$(gh release view -R "$GH_REPO" --json tagName -q .tagName)}

mkdir -p "$OUT"
rm -f "$OUT"/mbusgw-t2r_*_amd64.deb "$OUT"/mbusgw-t2r_*_arm64.deb
gh release download "$TAG" -R "$GH_REPO" -D "$OUT" \
    -p 'mbusgw-t2r_*_amd64.deb' -p 'mbusgw-t2r_*_arm64.deb'
for f in "$OUT"/mbusgw-t2r_*_amd64.deb "$OUT"/mbusgw-t2r_*_arm64.deb; do
    [ "$(dpkg-deb -f "$f" Package)" = mbusgw-t2r ] || { echo "Not mbusgw-t2r: $f" >&2; exit 1; }
    echo "$TAG: $(basename "$f") $(dpkg-deb -f "$f" Version) $(sha256sum "$f" | cut -c1-16)"
done

if [ "$PUBLISH" = 1 ]; then
    scp -q "$OUT"/mbusgw-t2r_*_amd64.deb "$OUT"/mbusgw-t2r_*_arm64.deb "$REPO_HOST":/tmp/
    ssh "$REPO_HOST" 'for f in /tmp/mbusgw-t2r_*.deb; do sudo reprepro -b /var/www/apt includedeb stable $f; rm -f $f; done; sudo reprepro -b /var/www/apt list stable mbusgw-t2r'
fi
