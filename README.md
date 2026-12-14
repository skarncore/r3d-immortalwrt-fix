# Xiaomi Mi Router HD (R3D): WAN receive stall on OpenWrt/ImmortalWrt 24.10

[Русская версия →](README.ru.md)

Patches and ready images for Xiaomi Mi Router HD (R3D, IPQ8064 + QCA8337)
that fix the **receive** side of the WAN link stalling on OpenWrt/ImmortalWrt
24.10.

---

## 1. Background: why the stock firmware had to go

The stock R3D firmware (OEM on kernel ≤ 3.5, based on OpenWrt 12.09) suffered
from **kernel route cache overflow**:

```text
IPv4: eth0: 5 rebuilds is over limit, route caching disabled
IPv4: Route hash chain too long!
trafficd: connect error : No buffer space available
dnsmasq: failed to send packet: Operation not permitted
```

After the fifth rebuild the kernel disabled the route cache until reboot;
then socket buffers ran out and traffic stopped while Wi-Fi stayed associated,
LAN kept working and the web UI stayed reachable. In short: "router looks
connected, but there is no internet".

Why configuration cannot fix it:

- the route cache was removed from Linux in 3.6 — modern kernels do not have
  this mechanism at all; R3D does, and it hits
  `/proc/sys/net/ipv4/rt_cache_rebuild_count` (default 4);
- R3D has no official OpenWrt support: neither 23.05.5 nor 24.10.4 lists the
  profile; only third-party builds exist;
- switching to "wired relay" (bridge) mode made things worse: 516
  "Internet access lost" episodes in 12 hours, median outage 14 s, 25 % of
  the time offline;
- scheduled/watchdog reboots (including "once an hour") only mask it: the
  cache is restored, the cause is not.

Hence the move to a modern kernel (6.6), where this mechanism no longer
exists. That is where the story below begins.

## 2. Symptom on 24.10.x: receive stall

- internet dies 1–15 minutes after boot (sometimes later);
- **receive** on `wan` stops, **transmit** keeps working;
- link is up: `carrier=1`, `speed=1000`, IP and gateway present;
- `rx_errors`, `rx_fifo_errors`, `rx_missed_errors` are zero, `softnet_stat`
  `dropped=0`, conntrack and descriptors far from limits, `dmesg` clean;
- LAN and Wi-Fi work, LuCI is reachable;
- only a switch reset or reboot recovers it.

Quick check (30 seconds):

```sh
cat /sys/class/net/wan/statistics/rx_packets   # twice, 20–30 s apart
cat /sys/class/net/wan/carrier /sys/class/net/wan/speed
```

`rx_packets` frozen with `carrier=1` and a valid IP is the bug.

## 3. Cause: DSA regression, lost RX delay

The swconfig → DSA conversion in OpenWrt 24.10 dropped the 2016 fix: the
QCA8337 switch receives `rx-internal-delay-ps = 1000` instead of `2000` on
the CPU port. 23.05 had 2000. A wrong receive delay on the RGMII link stops
the receive path while transmit keeps working.

- openwrt/openwrt#18979 — problem report;
- PR #26259 — restores the RX delay and `MAC_PWR_SEL` for ipq806x;
- the Xiaomi R3D board is not in that PR, its DTS has to be patched
  separately.

Verify on the device:

```sh
cat /sys/firmware/devicetree/base/soc/mdio@37000000/switch@10/ports/port@0/rx-internal-delay-ps | hexdump -C
# 0000 03e8 = 1000 — broken;  0000 07d0 = 2000 — fixed
```

## 4. What this repository contains

| File | Purpose |
| --- | --- |
| `patches/0001-ipq806x-r3d-rx-internal-delay-2000.patch` | DTS: `port@0/rx-internal-delay-ps = <2000>` (tx stays 1000) |
| `patches/0002-net-dsa-qca8k-mac-pwr-sel-rgmii1.patch` | `qca8k` driver: for `compatible = "xiaomi,mi-router-hd"` select 1.8 V on RGMII1 (bit 18) instead of RGMII0 |
| release assets | `squashfs-sysupgrade.bin`, `initramfs-uImage`, `sha256sums.txt` |

Honest note on the second patch: upstream assumes that for `qcom,ipq8064`
1.8 V is needed on RGMII0, while this board routes WAN over RGMII1. The
effect of `MAC_PWR_SEL` on the stall is not proven separately `[P]`; the
primary fix is the RX delay.

## 5. Ready images

Built from tag `v24.10.7` (kernel `6.6.159`, `r34055`). They contain no
third-party configs, passwords or MAC addresses — only ImmortalWrt defaults
(LAN `192.168.1.1`, DHCP, no root password). LuCI with English and Russian
UI translations is included.

| Image | Use |
| --- | --- |
| `...-squashfs-sysupgrade.bin` | flash from a running system/RAMFS with `sysupgrade` |
| `...-initramfs-uImage` | load via U-Boot/TFTP, runs in RAM |

Build it yourself:

```sh
# Ubuntu/Debian, ~25 GB of disk
sudo apt install build-essential git gawk flex bison libssl-dev libncurses-dev \
  rsync unzip wget file cpio subversion swig libelf-dev zstd device-tree-compiler ccache python3

git clone --depth 1 -b v24.10.7 https://github.com/immortalwrt/immortalwrt.git
cd immortalwrt
./scripts/feeds update -a && ./scripts/feeds install -a   # otherwise there is no LuCI

# DTS patch: apply 0001 from the source root (patch -p1), or edit the line in
# target/linux/ipq806x/files-6.6/arch/arm/boot/dts/qcom/qcom-ipq8064-mi-router-hd.dts
cp <path>/patches/0002-net-dsa-qca8k-mac-pwr-sel-rgmii1.patch target/linux/generic/pending-6.6/

echo 'CONFIG_TARGET_ipq806x=y' > .config
echo 'CONFIG_TARGET_ipq806x_generic=y' >> .config
echo 'CONFIG_TARGET_ipq806x_generic_DEVICE_xiaomi_mi-router-hd=y' >> .config
echo 'CONFIG_PACKAGE_luci=y' >> .config
echo 'CONFIG_PACKAGE_luci-ssl=y' >> .config
make defconfig
# IMPORTANT: defconfig silently selects the first device of the subtarget.
# Restore yours and do not call defconfig again:
sed -i 's/DEVICE_<first_in_list>/DEVICE_xiaomi_mi-router-hd/g' .config
grep '^CONFIG_TARGET_ipq806x_generic_DEVICE_' .config

make -j$(nproc) download
make -j$(nproc)
ls bin/targets/ipq806x/generic/*sysupgrade.bin
```

## 6. Installing **from stock firmware**

SSH cannot be enabled on the stock R3D, so the only path is **3.3 V UART**.
It is safe when done step by step and without powering from the adapter.

### 6.1. Hardware

- USB-TTL **3.3 V** (CP2102/CH340) with a voltage switch;
- Dupont wires, preferably a soldered 2.54 mm header (bare holes lose TX
  contact);
- a USB drive for the NAND dump;
- a PC with Ethernet: it runs TFTP for the bootloader and HTTP for the image.

Wiring: `GND`, `TX`, `RX` only (adapter TX → router RX, adapter RX → router
TX). Do **not** connect `3V3`. Terminal: `115200 8N1`, no flow control.

### 6.2. Getting a console

- on stock firmware the kernel prints `Press Ctrl+C to enter RAMFS...` —
  `Ctrl+C` gives a RAMFS shell;
- if the kernel boot fails, control returns to U-Boot with the `(IPQ) #`
  prompt (`setenv`, `tftpboot`, `bootm` all work);
- keys are not captured during the `bootdelay` window — normal for R3D.

### 6.3. NAND backup (mandatory)

```sh
cat /proc/mtd          # R3D layout differs from other Xiaomi boards
dd if=/dev/mtdblockN of=/mnt/usb/mtdN.bin bs=1M    # per partition
md5sum /mnt/usb/mtdN.bin
```

### 6.4. Load initramfs via U-Boot

```text
setenv ipaddr 169.254.196.50
setenv netmask 255.255.0.0
setenv serverip 169.254.196.113
tftpboot 0x44000000 immortalwrt-ipq806x-generic-xiaomi_mi-router-hd-initramfs-uImage
bootm 0x44000000
```

`169.254.x.x` is deliberately link-local: no DHCP needed. TFTP uses UDP/69.
On macOS the stock `/usr/libexec/tftpd` silently dies in background; use a
Python UDP server under `sudo` (port 69 needs root) so you can see RRQs.

### 6.5. Flash from RAMFS

```sh
# RAMFS brings up LAN 192.168.1.1/24; connect the PC by cable
cd /tmp
wget http://<PC-ip>/immortalwrt-ipq806x-generic-xiaomi_mi-router-hd-squashfs-sysupgrade.bin
sha256sum -c sha256sums.txt --ignore-missing
sysupgrade -n -v /tmp/immortalwrt-ipq806x-generic-xiaomi_mi-router-hd-squashfs-sysupgrade.bin
```

`-n` means "do not keep config" (nothing to keep on stock). The router
reboots; open `http://192.168.1.1` and set the root password first.

## 7. Pitfalls we hit ourselves

| Situation | What happens | Workaround |
| --- | --- | --- |
| Stock: `route caching disabled` | cache off until reboot, then buffers and traffic loss | only a firmware change; rebooting masks it |
| `ECC error -74` | NAND was written from U-Boot without ECC; kernel `6.6.73` (24.10.0) cannot read it | use 24.10.7 (`6.6.159`), or write via `sysupgrade` from Linux — the error does not come back |
| "Firmware does not boot" after a U-Boot write | the same raw UBI | load initramfs over TFTP and install with `sysupgrade` |
| `unbind`/`bind` test of the `qca8k` driver | the switch dies: **all LAN LEDs go dark**, LAN dead, WAN still answers ping, ssh hangs | power cycle only; never do it remotely without physical access |
| Building without `feeds install` | image without LuCI (no web UI) | `feeds update -a && feeds install -a` before `defconfig` |
| `make defconfig` | silently switches to the first device of the subtarget | set `CONFIG_TARGET_ipq806x_generic_DEVICE_xiaomi_mi-router-hd=y` after defconfig |
| `luci-ssl` + `libustream-openssl` | `opkg: Cannot install package …` (file clash on `/lib/libustream-ssl.so`) | keep `libustream-mbedtls` only |
| Hand-typed patch | `patch: **** malformed patch at line N` | generate with `diff -u` from the real source |
| Not enough disk | `No space left` mid-build | tree is ~20–25 GB; separate disk + `mount --bind` |

## 8. Rollback

- system boots: `sysupgrade` back to the official image (keep it on the
  router's USB drive — offline rollback);
- network broken: failsafe via reset button → `192.168.1.1` → same
  `sysupgrade`;
- kernel does not boot: UART + U-Boot/TFTP as in §6.4.

## 9. Verified

- 45 minutes of continuous WAN receive load: `rx_packets` grows without
  pauses, `carrier=1`, `speed=1000`, zero stall windows;
- before the fix the stall appeared at 108–650 s;
- a 24-hour uptime was not confirmed at publication time `[P]`.

## Disclaimer

Third-party firmware; use at your own risk. Dump NAND before writing.
The authors are not responsible for bricked devices, data loss or ISP
blocking.
