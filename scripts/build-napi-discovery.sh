#!/bin/bash
set -e

REPO=/var/www/apt
WORKDIR=/root/napilab-build/napi-discovery
# Override for testing an unpublished branch: NAPI_DISCOVERY_GIT=/path/to/repo.git
GIT_URL=${NAPI_DISCOVERY_GIT:-https://github.com/lab240/napi-discovery.git}
BRANCH=${NAPI_DISCOVERY_BRANCH:-main}

mkdir -p $WORKDIR
cd $WORKDIR

if [ -d .git ]; then
    git remote set-url origin "$GIT_URL"
    git fetch origin
    git checkout -q $BRANCH
    git reset -q --hard origin/$BRANCH
else
    git clone -b $BRANCH "$GIT_URL" .
fi

VER=$(grep -E '^VERSION' Makefile | head -1 | grep -oP '[\d.]+')~git.$(git rev-parse --short HEAD)
echo "Building napi-discovery $VER"

# Tests of the script on a fake board, then the packages (shell only: Architecture all):
# napi-discovery and the empty transitional napi-avahi (the old name) that pulls it in on upgrade
make clean
make test
make deb DEB_VERSION=${VER}

reprepro -b $REPO remove stable napi-discovery napi-avahi || true
reprepro -b $REPO includedeb stable build/napi-discovery_${VER}_all.deb
reprepro -b $REPO includedeb stable build/napi-avahi_${VER}_all.deb

echo "napi-discovery $VER done"
