# NapiLab APT Repository — Setup Guide

Instructions for deploying an APT repository from scratch on a bare VPS (Ubuntu).

---

## Requirements

- VPS running Ubuntu
- Domain pointing to VPS IP (in our case `repo.napilab.ru`)
- SSH access with root privileges

---

## 1. Install packages

```bash
apt update && apt upgrade -y
apt install -y nginx certbot python3-certbot-nginx reprepro gnupg2 \
               build-essential cmake gcc-aarch64-linux-gnu git \
               autoconf automake libtool autoconf-archive \
               golang-go curl xz-utils
```

---

## 2. GPG key for repository signing

```bash
gpg --full-generate-key
# RSA, 4096, no expiration
# Name: NapiLab
# Email: info@napilab.ru
```

Remove passphrase (for unattended signing):

```bash
gpg --homedir /root/.gnupg --edit-key info@napilab.ru
# passwd → Enter → Enter → save
```

Verify the key:

```bash
gpg --homedir /root/.gnupg --list-keys
```

Export the public key:

```bash
mkdir -p /var/www/apt
gpg --armor --export info@napilab.ru > /var/www/apt/napilab.gpg
```

---

## 3. Configure reprepro

```bash
mkdir -p /var/www/apt/conf
```

`/var/www/apt/conf/distributions`:

```
Origin: NapiLab
Label: NapiLab
Codename: stable
Architectures: amd64 arm64
Components: main
Description: NapiLab APT repository
SignWith: <fingerprint from gpg --list-keys>
```

`/var/www/apt/conf/options`:

```
verbose
basedir /var/www/apt
```

Initialize:

```bash
reprepro -b /var/www/apt export stable
```

---

## 4. Configure nginx

```bash
tee /etc/nginx/sites-available/repo.napilab.ru << 'EOF'
server {
    listen 80;
    server_name repo.napilab.ru;
    root /var/www/apt;
    autoindex on;

    location ~ /(.*)/conf {
        deny all;
    }
    location ~ /(.*)/db {
        deny all;
    }
}
EOF

ln -s /etc/nginx/sites-available/repo.napilab.ru /etc/nginx/sites-enabled/
nginx -t && systemctl reload nginx
```

---

## 5. SSL via Let's Encrypt

```bash
certbot --nginx -d repo.napilab.ru
```

Verify:

```bash
curl https://repo.napilab.ru/napilab.gpg
```

---

## 6. Build scripts

Build scripts are stored as separate files in `scripts/`.

Deploy to VPS:

```bash
mkdir -p /usr/local/lib/napilab-repo
cp scripts/build-*.sh /usr/local/lib/napilab-repo/
chmod +x /usr/local/lib/napilab-repo/build-*.sh

cp scripts/build-napilab-repo.sh /usr/local/bin/build-napilab-repo.sh
chmod +x /usr/local/bin/build-napilab-repo.sh
```

### Packages

| Package | Description | Upstream | Build |
|---------|-------------|----------|-------|
| `mbusd` | Modbus TCP → RTU gateway | [3cky/mbusd](https://github.com/3cky/mbusd) | CMake + cross-toolchain |
| `mbscan` | Modbus RTU bus scanner | [lab240/mbscan](https://github.com/lab240/mbscan) | gcc, static |
| `modbus-slave` | Modbus RTU slave emulator | [lab240/modbus-slave](https://github.com/lab240/modbus-slave) | gcc, static |
| `gpiod` | libgpiod v2 — tools and library | [brgl/libgpiod](https://github.com/brgl/libgpiod) (branch `v2.2.x`) | autotools + cross-compile |
| `napi-mac` | NAPI board MACs from EEPROM, `lanusb1..4` names | [lab240/napi-macs-from-eeprom](https://github.com/lab240/napi-macs-from-eeprom) (branch `c-port`) | `make test` + `make deb`, static, arm64 only |
| `modlink` | Modbus TCP → RTU bridge (polls TCP devices, serves RTU) | napilab/modlink | Go, amd64 + arm64 |
| `mbusgw-t2r` | Multithreaded Modbus TCP → RTU gateway | [napilab/mbus-gw-t2r](https://github.com/napilab/mbus-gw-t2r) | not built here: the upstream release `.deb` as is, `scripts/publish-mbusgw-t2r.sh` (amd64 + arm64). Replaces our own `mbus-gw-t2r` 1:0.13.x (`build-mbus-gw-t2r.sh`, no longer used): other name, paths and unit, remove the old package first |
| `i2cscan` | I2C bus scanner, identifies chips by ID registers | [lab240/i2cscan](https://github.com/lab240/i2cscan) | gcc, static |
| `rkdeveloptool` | Rockchip USB flashing tool (maskrom / loader), udev rule for non-root use | [rockchip-linux/rkdeveloptool](https://github.com/rockchip-linux/rkdeveloptool) | docker, Debian bullseye (glibc 2.31): Ubuntu 20.04+ / Debian 11+ |
| `napi-switchd` | NAPI-Switch management daemon: REST API, web UI, health watchdog | [lab240/napiswitch](https://github.com/lab240/napiswitch) (`backend/`) | Go, arm64 only; script `build-napi-switch.sh` |
| `napi-mrp` | MRP (IEC 62439-2) ring daemon: Microchip `mrp_server` + `mrp` | [microchip-ung/mrp](https://github.com/microchip-ung/mrp), pinned in napiswitch `backend/deploy/build-deb.sh` | CMake, Debian trixie sysroot, arm64 + amd64; built with `napi-switchd` |
| `telegraf-light` | Telegraf with NaPi plugins only (cpu, modbus, snmp, mqtt_consumer, host metrics → influxdb_v2): 22 MB instead of 300, ~20 MB RSS. Replaces the `telegraf` package | [lab240/telegraf-ligth](https://github.com/lab240/telegraf-ligth), Telegraf version and plugins in `version.env`, `plugins.txt` | Go, arm64 + amd64 |
| `napi-discovery` (formerly `napi-avahi`) | NAPI on the LAN without knowing its IP: mDNS name `napi<SoC>-<MAC>.local`, service `_napi._tcp` with model, SoC, OS, role, MAC; `napi-avahi list`. Finders for PCs (`napi-finder.exe`) in the upstream repo | [lab240/napi-avahi](https://github.com/lab240/napi-avahi) | `make test` + `make deb`, shell, Architecture all |
| `influxdb2`, `influxdb2-cli` | InfluxDB 2 time-series database and its CLI: the official InfluxData packages, put into the repo as they are after the signature check (not in Ubuntu/Debian) | [influxdata/influxdb](https://github.com/influxdata/influxdb), version pinned in the script | download + GPG check, arm64 + amd64 |
| `donoff-server` | Local server of the donoff sockets: mosquitto for the LAN (avahi `_mqtt._tcp donoff=1`), InfluxDB 2 history, donoff-panel (tiles, commands, history graphs on :8090); `donoff-server show/passwd/bridge` | [dmnovikov/donoff-plate](https://github.com/dmnovikov/donoff-plate) (`packaging/donoff-server`) | Go, arm64 + amd64; depends on `influxdb2` |

---

## 7. Usage

### Rebuild all packages

```bash
sudo build-napilab-repo.sh
```

### Rebuild a single package

```bash
sudo build-napilab-repo.sh mbusd
sudo build-napilab-repo.sh mbscan
sudo build-napilab-repo.sh modbus-slave
sudo build-napilab-repo.sh gpiod
sudo build-napilab-repo.sh modlink
sudo build-napilab-repo.sh i2cscan
sudo build-napilab-repo.sh napi-mac
sudo build-napilab-repo.sh napi-switch     # napi-switchd + napi-mrp
sudo build-napilab-repo.sh telegraf-light
sudo build-napilab-repo.sh napi-discovery
sudo build-napilab-repo.sh influxdb2
sudo build-napilab-repo.sh donoff-server
```

`rkdeveloptool` is built on a host with docker, not on the VPS (the binaries must run on
Ubuntu 20.04/22.04, which have no rkdeveloptool package):

```bash
PUBLISH=1 scripts/build-rkdeveloptool.sh   # builds amd64 + arm64, scp + reprepro includedeb
```

### Add a new package

1. Create `scripts/build-<name>.sh`
2. Copy to `/usr/local/lib/napilab-repo/` on VPS
3. Add `<name>` to the `PACKAGES` array in `build-napilab-repo.sh`

---

## 8. Connect the repository on a client

### x86_64

```bash
curl -fsSL https://repo.napilab.ru/napilab.gpg | gpg --dearmor | sudo tee /usr/share/keyrings/napilab.gpg > /dev/null
echo "deb [arch=amd64 signed-by=/usr/share/keyrings/napilab.gpg] https://repo.napilab.ru stable main" | sudo tee /etc/apt/sources.list.d/napilab.list
sudo apt update
```

### ARM64 (Armbian)

```bash
curl -fsSL https://repo.napilab.ru/napilab.gpg | gpg --dearmor | sudo tee /usr/share/keyrings/napilab.gpg > /dev/null
echo "deb [arch=arm64 signed-by=/usr/share/keyrings/napilab.gpg] https://repo.napilab.ru stable main" | sudo tee /etc/apt/sources.list.d/napilab.list
sudo apt update
```

### Install packages

```bash
sudo apt install mbusd mbscan modbus-slave gpiod modlink mbusgw-t2r i2cscan
sudo apt install napi-mac        # NAPI board only (arm64)
sudo apt install napi-switchd    # NAPI-Switch only (arm64), pulls napi-mrp
sudo apt install napi-mrp        # MRP ring node or test PC (arm64, amd64); kernel needs CONFIG_BRIDGE_MRP
sudo apt install telegraf-light  # Telegraf for NaPi, replaces InfluxData telegraf
sudo apt install napi-discovery  # NAPI boards: mDNS name napi<SoC>-<MAC>.local, _napi._tcp
sudo apt install donoff-server   # local donoff server: mosquitto + InfluxDB 2 + panel :8090
```

### Remove the repository

```bash
sudo rm /etc/apt/sources.list.d/napilab.list /usr/share/keyrings/napilab.gpg
sudo apt update
```

---

## 9. Verify the repository

```bash
# Repository contents
reprepro -b /var/www/apt list stable

# HTTPS availability
curl https://repo.napilab.ru/dists/stable/Release | head -5
```

---

## File structure

### This repository

```
scripts/
    build-mbusd.sh
    build-mbscan.sh
    build-modbus-slave.sh
    build-gpiod.sh
    build-modlink.sh
    build-mbus-gw-t2r.sh
    build-i2cscan.sh
    build-napi-mac.sh
    build-napi-switch.sh
    build-telegraf-light.sh
    build-napi-discovery.sh
    build-influxdb2.sh
    build-donoff-server.sh
    build-rkdeveloptool.sh           # runs on a docker host, not on the VPS
    build-napilab-repo.sh            # orchestrator script
```

### VPS

```
/var/www/apt/                        # APT repository root (nginx)
    napilab.gpg                      # public GPG key
    conf/
        distributions
        options
    dists/                           # indices (generated by reprepro)
    pool/                            # .deb files

/usr/local/bin/
    build-napilab-repo.sh            # orchestrator script

/usr/local/lib/napilab-repo/
    build-mbusd.sh
    build-mbscan.sh
    build-modbus-slave.sh
    build-gpiod.sh
    build-modlink.sh
    build-mbus-gw-t2r.sh
    build-i2cscan.sh
    build-napi-mac.sh
    build-napi-switch.sh
    build-telegraf-light.sh

/root/napilab-build/                 # build working directory
    mbusd/
    mbscan/
    modbus-slave/
    gpiod/
    modlink/
    mbus-gw-t2r/
    i2cscan/
    napi-mac/
    napi-switch/
    telegraf-light/
```