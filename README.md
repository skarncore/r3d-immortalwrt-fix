# Xiaomi Mi Router HD (R3D): WAN receive stall on OpenWrt/ImmortalWrt 24.10

[Русская версия →](README.ru.md)

Patches, ready images and a detailed guide for Xiaomi Mi Router HD (R3D,
IPQ8064 + QCA8337). Fixes the **receive** side of the WAN link stalling on
OpenWrt/ImmortalWrt 24.10 and documents the whole path: from stock firmware
to a working image.

---

## 0. Two scenarios

**Detailed step-by-step guide with exact commands and expected output:
[`INSTALL.md`](INSTALL.md).** The condensed version follows.

### Option 1: stock firmware (UART + TFTP)

Need: a **3.3 V** USB-TTL adapter, three wires, Ethernet between PC and router,
a TFTP server, a FAT32 USB drive with the images. Takes 40–60 minutes.

1. USB drive: both images + `sha256sums.txt`; on the PC
   `shasum -a 256 -c sha256sums.txt` → `OK` (section 5.5).
2. UART: `GND` → pad 3, adapter `TXD` → pad 2, adapter `RXD` → pad 4, do
   **not** connect `3V3`; `115200 8N1`; verify the adapter with a `TXD`↔`RXD`
   loopback before touching the board (section 5.2).
3. Power the router on and wait for the log to start with `U-Boot 2012.07`
   (section 5.3).
4. If you can get a stock shell (`Ctrl+C` at `Press Ctrl+C to enter RAMFS...`
   `[P]` or SSH via XMiR-Patcher) — **dump NAND** to the drive (section 5.4).
   Without a shell, proceed without a dump and accept the risk.
5. Get to `(IPQ) #` `[P]`: from the stock shell zero both kernel slots
   (`dd if=/dev/zero of=/dev/mtd4 bs=1M count=1`, same for `mtd5`),
   `sync; reboot` (section 5.6).
6. In U-Boot: `setenv ipaddr 169.254.196.50`, `setenv netmask 255.255.0.0`,
   `setenv serverip 169.254.196.113`, `tftpboot 0x44000000
   immortalwrt-ipq806x-generic-xiaomi_mi-router-hd-initramfs-uImage`,
   `bootm 0x44000000` (section 5.6).
7. In RAMFS: `mount /dev/sdb1 /mnt/usb`, `sha256sum -c sha256sums.txt`,
   `sysupgrade -n -v /mnt/usb/immortalwrt-ipq806x-generic-xiaomi_mi-router-hd-squashfs-sysupgrade.bin`
   (section 5.7, option A).
8. After 1–3 minutes: `http://192.168.1.1`, set the root password, configure WAN
   and Wi-Fi (section 5.8), verify the fix (section 6).

Risk: step 5 deliberately breaks boot — until step 7 the router does not boot,
and the only way back is UART + TFTP.

### Option 2: already on OpenWrt/ImmortalWrt 24.10 (no TFTP)

Need: the `…-squashfs-sysupgrade.bin` file (from the drive or the release).
Takes 10–15 minutes.

```sh
# checksums — on the PC or on the router
shasum -a 256 -c sha256sums.txt          # macOS; Linux: sha256sum -c
# flash from the drive (no network) or from /tmp
sysupgrade -n -v /mnt/usb/immortalwrt-ipq806x-generic-xiaomi_mi-router-hd-squashfs-sysupgrade.bin
```

1. `-n` keeps no config; **without** `-n` the config is carried over — then make
   sure the `wanwatch` workaround is stopped or removed.
2. After the reboot verify the fix (section 6): `rx-internal-delay-ps = 0x7d0`
   and `rx_packets` growing while `carrier=1`.
3. Rollback: `sysupgrade` back to the previous image; keep it on the drive
   (section 9).

**Building it yourself** — two commands as well:

```sh
git clone https://github.com/skarncore/r3d-immortalwrt-fix && cd r3d-immortalwrt-fix
./build.sh
```

## 1. In short

- Symptom: 1–15 minutes after boot the internet dies, **receive** on `wan`
  freezes, transmit keeps working, the link stays up (`carrier=1`,
  `speed=1000`).
- Cause: a DSA regression in 24.10 — the QCA8337 switch gets
  `rx-internal-delay-ps = 1000` instead of `2000`.
- Fix: two patches (DTS + `qca8k` driver) and a rebuild from tag `v24.10.7`.
- Ready images: in this repository's release; installing from stock requires
  3.3 V UART (stock SSH cannot be enabled: `ssh_en=0`, Mi-account binding is
  gone; the third-party XMiR-Patcher does give root on `2.29.5` — that is how we
  dumped the flash — but do not rely on it).

## 2. History: how it started and what got in the way

### 2.1. The original problem — stock route cache overflow

The stock R3D (OEM on kernel ≤ 3.5, based on OpenWrt 12.09) suffered from
kernel route cache overflow:

```text
IPv4: eth0: 5 rebuilds is over limit, route caching disabled
IPv4: Route hash chain too long!
trafficd: connect error : No buffer space available
dnsmasq: failed to send packet: Operation not permitted
```

After the fifth rebuild the route cache was disabled until reboot, then socket
buffers ran out — traffic stopped. Wi-Fi stayed associated, LAN kept working
and the router still answered ping, but the **web UI no longer loaded**: from
the outside it looked like "the router is connected, yet there is no
internet".

Why configuration cannot fix it:

- the mechanism was removed from Linux in 3.6 — modern kernels do not have it;
- R3D has it and hits `/proc/sys/net/ipv4/rt_cache_rebuild_count` (default 4);
- R3D has no official OpenWrt support (no profile in 23.05.5 or 24.10.4);
- "wired relay" (bridge) mode made it worse: 516 outages in 12 hours, 25 % of
  the time offline;
- scheduled/watchdog reboots only mask it: the cache comes back, the cause
  does not.

Hence the move to a 6.6 kernel (ImmortalWrt 24.10.x).

### 2.2. Timeline of problems and solutions

| Step | Problem | Finding | Solution |
| --- | --- | --- | --- |
| 1 | Stock degrades (route cache) | cache code exists only in kernels ≤ 3.5 | move to 24.10.x |
| 2 | SSH cannot be enabled on stock | `ssh_en=0` in the defaults, Mi-account binding removed | 3.3 V UART console (XMiR-Patcher gave root on `2.29.5`, but it is a third-party tool, not a guarantee) |
| 3 | UART: TX contact unstable | bare through-holes hold the wire poorly | soldered 2.54 mm header or fixed pins |
| 4 | No pause in U-Boot | keys are not captured during `bootdelay` | enter via `Press Ctrl+C to enter RAMFS...`; on failed kernel boot the `(IPQ) #` prompt appears |
| 5 | TFTP on macOS | stock `tftpd` silently dies in background, port 69 not listening | Python UDP server under `sudo` |
| 6 | Image written straight from U-Boot does not boot | raw UBI without ECC → `ECC error -74` on kernel `6.6.73` (24.10.0) | use 24.10.7 (`6.6.159`) or write via `sysupgrade` from Linux |
| 7 | Internet still dies after install | WAN **receive** stall: DSA `rx-internal-delay-ps` regression | `wanwatch` workaround, then a rebuild with the patch |
| 8 | `unbind`/`bind` test of `qca8k` | the switch dies: all LAN LEDs dark, LAN dead, WAN still pings | power cycle only; never do it remotely |
| 9 | Build: feeds not installed | image without LuCI (no web UI) | `feeds update -a && feeds install -a` before `defconfig` |
| 10 | `make defconfig` | silently switches to the first device of the subtarget | restore `CONFIG_TARGET_ipq806x_generic_DEVICE_xiaomi_mi-router-hd=y` after `defconfig` |
| 11 | Russian LuCI | i18n packages are `HIDDEN:=1`, defconfig drops them | add `CONFIG_PACKAGE_luci-i18n-*-ru=y` to `.config` manually |
| 12 | `luci-ssl` and `libustream` | `opkg: Cannot install package …` — clash on `/lib/libustream-ssl.so` | keep only `libustream-mbedtls` (required by `luci-ssl`) |
| 13 | Hand-typed patch | `patch: **** malformed patch at line N` | generate with `diff -u` from the real source |
| 14 | 19 GB disk | `No space left` mid-build | tree needs ~20–25 GB: separate disk + `mount --bind` |
| 15 | Slow/hung source downloads | `curl` hangs on the CDN, link drops | resumable downloads (`curl -C -`), retries, parallelism where possible |
| 16 | UART console: nothing before the U-Boot banner, and the stock bootloader ignores keys | the early boot stages (SBL1–SBL3) write nothing to UART at all — the log starts with `U-Boot 2012.07`; input is ignored: `uart_en=1`, `boot_wait=on`, `bootdelay=3` are already in the env, yet `Hit any key` never appears | silence before the banner is normal, not a broken link; the `(IPQ) #` prompt appears only if the kernel boot failed |

## 3. Symptom and cause in detail

Symptom:

- internet dies 1–15 minutes after boot (sometimes later);
- **receive** on `wan` freezes, **transmit** continues;
- link is up: `carrier=1`, `speed=1000`, IP and gateway present;
- `rx_errors`/`rx_fifo_errors`/`rx_missed_errors` are zero, `softnet_stat`
  `dropped=0`, conntrack and descriptors far from limits, `dmesg` clean;
- LAN and Wi-Fi work, LuCI is reachable;
- only a switch reset or reboot recovers it.

Quick check (30 seconds):

```sh
cat /sys/class/net/wan/statistics/rx_packets   # twice, 20–30 s apart
cat /sys/class/net/wan/carrier /sys/class/net/wan/speed
```

Cause: the swconfig → DSA conversion (24.10) dropped the 2016 fix — the
QCA8337 CPU port gets `rx-internal-delay-ps = 1000` instead of `2000`.
Links: openwrt/openwrt#18979, PR #26259; the R3D board is not covered there.

```sh
cat /sys/firmware/devicetree/base/soc/mdio@37000000/switch@10/ports/port@0/rx-internal-delay-ps | hexdump -C
# 03e8 = 1000 — broken;  07d0 = 2000 — fixed
```

## 4. What this repository contains

| File | Purpose |
| --- | --- |
| `patches/0001-ipq806x-r3d-rx-internal-delay-2000.patch` | DTS: `port@0/rx-internal-delay-ps = <2000>`, `tx` stays 1000 |
| `patches/0002-net-dsa-qca8k-mac-pwr-sel-rgmii1.patch` | `qca8k`: for `compatible = "xiaomi,mi-router-hd"` select 1.8 V on RGMII1 (bit 18) instead of RGMII0 |
| release assets | `…-squashfs-sysupgrade.bin`, `…-initramfs-uImage`, `sha256sums.txt` |

Honest note on the second patch: upstream assumes that for `qcom,ipq8064`
1.8 V is needed on RGMII0, while this board routes WAN over RGMII1. The effect
of `MAC_PWR_SEL` on the stall is not proven separately `[P]`; the primary fix
is the RX delay.

Images are built from tag `v24.10.7` (kernel `6.6.159`, `r34055`). They
contain only ImmortalWrt defaults: LAN `192.168.1.1`, DHCP, no root password,
LuCI with English and Russian. No third-party configs, MACs or passwords.

## 5. Installing from stock firmware (detailed)

For a first install use [`INSTALL.md`](INSTALL.md) — every step there has a
command and the expected output, with no assumptions about your experience.

### 5.0. Image types and which one actually works

| Image | How it is usually written | Result on R3D |
| --- | --- | --- |
| `…-factory.bin` | from U-Boot: `nand erase` + `nand write` (or "recovery" guides for other Xiaomi models) | **does not boot**: U-Boot writes a raw UBI without ECC, and kernel `6.6.73` (24.10.0) answers `ECC error -74`; kernel `6.6.159` (24.10.7) can read it, but a bootloader-written image is not trustworthy |
| `…-sysupgrade.bin` | from a running OpenWrt/ImmortalWrt or from RAMFS: `sysupgrade -n -v` | proper UBI with ECC and headers, boots normally — **recommended path** |
| `…-initramfs-uImage` | U-Boot: `tftpboot 0x44000000 …` + `bootm 0x44000000` | writes nothing to NAND, runs in RAM; needed to get into a system and run `sysupgrade` from stock |

That is why the release has exactly two images: `initramfs-uImage` (RAM) and
`sysupgrade.bin` (NAND write). `factory.bin` is **not** published on purpose:
"write the factory image from U-Boot" is the path that produces
`ECC error -74`.

### 5.1. What you need

| Item | Why |
| --- | --- |
| USB-TTL **3.3 V** (CP2102/CH340) with voltage switch | console, 115200 8N1 |
| Dupont wires + 2.54 mm header (soldered is better) | stable TX contact |
| USB drive | NAND dump before any change |
| PC with Ethernet | TFTP for U-Boot and HTTP for the image |
| Terminal: `screen`, `minicom` or PuTTY | console |

### 5.2. UART wiring

You need a USB-TTL adapter **rated 3.3 V only** (CP2102 or CH340 with a
3.3/5 V switch) and three Dupont wires. The router is powered only by its own
12 V supply.

#### Diagram

```text
      USB-TTL adapter (switch set to 3.3 V)              Xiaomi R3D board
   ┌──────────────────────────────────┐            ┌──────────────────────────────┐
   │                                  │            │  4-pad row (J12)             │
   │  GND ●───────────────────────────┼────────────┼──● 3   Black / GND           │
   │  TXD ●───────────────────────────┼────────────┼──● 2   Green / RX   ← input  │
   │  RXD ●───────────────────────────┼────────────┼──● 4   White / TX   → output │
   │  3V3 ○   DO NOT CONNECT          │            │  ● 1   3V3         (leave)   │
   └──────────────────────────────────┘            └──────────────────────────────┘
              │                                                    │
              └── USB to the computer               12 V PSU ─────┘  (own power)
```

Signals are **crossed**: adapter output → router input, adapter input → router
output. Never join `TX` to `TX`.

| Pad on the board | Silkscreen label | Wire goes to |
| --- | --- | --- |
| 1 | `1` / `3V3` | **nothing** — the router is not powered from the adapter |
| 2 | `Green/RX` | adapter `TXD` (adapter output → router input) |
| 3 | `Black/GND` | adapter `GND` (mandatory, without it the signal floats) |
| 4 | `White/TX` | adapter `RXD` (router output → adapter input) |

#### Order of connection

1. Power the router off and unplug its PSU.
2. Set the adapter switch to **3.3 V** (5 V TTL can kill the SoC).
3. Connect `GND` (pad 3) first, then the signals: adapter `TXD` → pad 2,
   adapter `RXD` → pad 4. Leave pad 1 (`3V3`) alone.
4. Check with a multimeter: `GND` should beep against the board shield (≈0 Ω),
   `3V3` must **not** beep against `GND` (otherwise there is a short).
5. **Loopback test before touching the board:** short the adapter's `TXD` and
   `RXD` together, type in the terminal — characters must come back. If they do,
   adapter and wires are fine; if not, replace them instead of poking the board.
6. Terminal: `115200 8N1`, **no** flow control (RTS/CTS unused):
   `screen /dev/tty.usbserial-* 115200` (macOS), `picocom -b 115200 /dev/ttyUSB0`.
7. Power the router on. The log starts with `U-Boot 2012.07` (section 5.3).

#### Finding ground with a multimeter

1. Set the multimeter to continuity (beep) or resistance up to 200 Ω.
2. Put one probe on a **known ground**: a metal screw/shield of the board or the
   outer contact of the 12 V power jack.
3. Touch the pads with the other probe: `GND` beeps and reads ≈0 Ω; `3V3` and
   the signal pads do not (tens of kΩ or more).
4. Cross-check with power applied: voltmeter mode, black probe on the ground you
   found, red probe on pad 1 — expect ≈3.3 V; pads 2 and 4 also idle at ≈3.3 V
   (the UART lines are pulled up).
5. Never measure voltage in continuity mode and do not drag probes across
   neighbouring pads with power on — it is easy to short `3V3` into a signal pad.

#### Checking that bytes arrive, without a terminal

This is how we verified the contact on the live R3D: one probe on pad 2
(`Green/RX`), the other on `GND`, then we pushed zero bytes (`0x00`) out of the
adapter.

- idle line ≈**3.3 V**;
- while sending zeros the voltage **drops** (a multimeter averages: `0x00` is
  almost all low bits, so the drop is obvious; with `0x55` it is roughly half);
- transmission stops — back to 3.3 V.

How to read it:

| What you see | Conclusion |
| --- | --- |
| Voltage drops while sending | the wire from the adapter's `TXD` reaches the board, contact is good |
| Stays at 3.3 V, never moves | no contact, or the wires are swapped (`TX` is not on pad 2) |
| Exactly 0 V on pad 2 | the line is shorted to ground — check the probes |
| ≈5 V instead of 3.3 V | the adapter is in 5 V mode — **disconnect immediately** |

A multimeter shows an average, so the number is approximate; a scope or logic
analyser is more precise. The same works in reverse: pad 4 (`White/TX`) shows
activity when the router transmits — handy during boot.

#### Mechanics: why it "works, then stops"

A female Dupont connector on a bare through-hole holds poorly: receive (`RX`)
usually works while transmit (`TX`) drops until you press the wire. For dumping
and flashing, solder a 2.54 mm header or use pins with a lock. Keep the wires
short (10–20 cm) — at 115200 a long tail adds garbage to the log.

On a working firmware there will be no `(IPQ) #` prompt: the console is a
monitor only. The prompt appears only when the kernel boot failed — then U-Boot
accepts `setenv`, `tftpboot`, `bootm` (section 5.6).

### 5.3. Getting a console

Power the router on and watch the log:

> **Nothing appears before `U-Boot 2012.07`** — and that is not a broken link:
> the early boot stages (SBL1–SBL3) on R3D write nothing to UART at all, so
> their messages are simply not in the log. Once the U-Boot banner is printed
> the log is complete (kernel, `Starting kernel ...`) — nothing suppresses it.
> Do not re-plug the wires. The bootloader ignores keys: `uart_en=1`,
> `boot_wait=on`, `bootdelay=3` are in the env, but `Hit any key` is never
> printed.

- during kernel boot it prints `Press Ctrl+C to enter RAMFS...` — press
  `Ctrl+C` to get a RAMFS shell;
- if the kernel boot fails, control returns to U-Boot with the `(IPQ) #`
  prompt (`setenv`, `tftpboot`, `bootm`, `printenv` work);
- keys are not captured during the `bootdelay` window — normal for R3D.

### 5.4. NAND backup (do not skip)

```sh
cat /proc/mtd                     # partition list of this exact device
mkdir -p /mnt/usb
mount /dev/sdb1 /mnt/usb          # USB drive (the internal HDD is sda1)
dd if=/dev/mtdblock0 of=/mnt/usb/mtd0.bin bs=1M     # repeat for every partition
md5sum /mnt/usb/mtd*.bin
```

Save the `cat /proc/mtd` output too. R3D's layout differs from other Xiaomi
models — do not reuse their numbers.

On R3D the **internal HDD is `sda`, the USB drive is `sdb`**: run `ls /dev/sd*`
and `blkid` first, then `mount`. Otherwise the dump lands on the internal disk.

### 5.5. The USB drive with the images

Why: to carry the images to the router when there is no network yet (install
from stock, RAMFS) and to keep the official image for rollback.

> **Important: U-Boot does not read the USB drive.** It has no USB commands for
> that; the only channel is `tftpboot` over Ethernet. The drive is read by Linux
> (RAMFS or OpenWrt), and `sysupgrade` runs straight from it (section 5.7,
> option A).

1. Filesystem — **FAT32**: readable by macOS, Windows and OpenWrt. Avoid
   exFAT/NTFS, they need extra packages.

   ```sh
   diskutil list                                  # macOS: find the FLASH disk, not your Mac's
   diskutil eraseVolume MS-DOS R3D /dev/disk4     # wipes disk 4 completely
   ```

   ```sh
   lsblk                                          # Linux: find the flash partition
   sudo mkfs.vfat -F 32 -n R3D /dev/sdX1          # unmount the partition first
   ```

2. Download both images and the checksums into one folder:

   ```sh
   mkdir -p ~/r3d-flash && cd ~/r3d-flash
   gh release download v24.10.7-r3dfix1 --repo skarncore/r3d-immortalwrt-fix
   ls -l    # initramfs ≈ 10.8 MB, sysupgrade ≈ 11.7 MB
   ```

3. **Verify the checksums on the PC, before copying:**

   ```sh
   shasum -a 256 -c sha256sums.txt      # macOS
   sha256sum -c sha256sums.txt          # Linux
   certutil -hashfile <file> SHA256     # Windows
   ```

   Both lines must say `OK`. On `FAILED` — re-download, do not copy: a corrupt
   sysupgrade image in NAND means a brick.

4. Copy the files to the drive (root or `r3d` folder), then `sync` and eject
   properly (`diskutil eject /dev/disk4`).

5. **Check on the router** before flashing:

   ```sh
   ls /dev/sd*; blkid                 # flash is sdb1, internal disk is sda1
   mkdir -p /mnt/usb
   mount /dev/sdb1 /mnt/usb
   ls -l /mnt/usb                     # both images present, sizes are not zero
   cd /mnt/usb && sha256sum -c sha256sums.txt   # expect: OK, OK
   df -h /mnt/usb /tmp                # /tmp is RAM; ~12 MB free for the image
   ```

   `No such file` from `sha256sum -c` means the file name differs or the copy is
   incomplete — do not run `sysupgrade` on such a file.

6. Flash straight from the drive (already on OpenWrt/ImmortalWrt, or RAMFS):

   ```sh
   sysupgrade -n -v /mnt/usb/immortalwrt-ipq806x-generic-xiaomi_mi-router-hd-squashfs-sysupgrade.bin
   ```

   `-n` keeps no config. The drive may stay mounted read-only: `sysupgrade` only
   reads it.

### 5.6. Loading initramfs via U-Boot/TFTP

#### If the router still boots stock firmware `[P]`

We **never did this part on a live stock device**: our `(IPQ) #` appeared after
the kernel slots had already been overwritten. Below is the order that follows
from the verified bootloader behaviour; the unverified step is marked `[P]`.

Why you cannot "just enter U-Boot": there is no `bootdelay` pause, keys are not
captured during boot, and stock ignores input. The prompt appears only when the
kernel fails to boot.

1. **Prepare everything before rebooting** — after step 3 the router will not
   boot on its own: a TFTP server with `…-initramfs-uImage`, Ethernet between PC
   and router (link-local `169.254.x.x`), UART with logging, the sysupgrade image
   over HTTP or on a USB drive. A NAND dump should already exist.
2. **Get a shell on stock**, one of two ways:
   - UART: press `Ctrl+C` at `Press Ctrl+C to enter RAMFS...` — per §8.1.4 stock
     then gives a RAMFS shell `[P]`;
   - over the network: XMiR-Patcher (`openwrt-xiaomi/xmir-patcher`) on stock
     `2.29.5` gives `root` over SSH without UART — this path worked for us.
3. **Make both kernel slots unbootable** so U-Boot drops to its prompt:

   ```sh
   cat /proc/mtd                                  # confirm kernel0/kernel1 numbers
   dd if=/dev/zero of=/dev/mtd4 bs=1M count=1     # kernel0
   dd if=/dev/zero of=/dev/mtd5 bs=1M count=1     # kernel1
   sync; reboot
   ```

   This deliberately breaks boot: without a working UART and TFTP there is no
   way back. Breaking only one slot is useless — U-Boot boots the other one.
4. After the reboot the console shows `(IPQ) #` — the commands below follow.

**Why TFTP and not the USB drive.** The R3D bootloader itself (`APPSBL`, 1 MB)
contains the `tftpboot` string but has no `usb`, `fatload`, `loady` or `xmodem`
(checked with `strings` on the partition dump). So U-Boot has no other channel:
the drive and its images are read by Linux, not by U-Boot.

Run a TFTP server (UDP/69) on the PC in the directory with the initramfs:

```sh
# macOS: use dnsmasq with TFTP enabled, or a small Python server; the stock
# /usr/libexec/tftpd does not work in background reliably.
# Linux: tftpd-hpa. Windows: Tftpd64.
```

In the U-Boot console:

```text
setenv ipaddr 169.254.196.50
setenv netmask 255.255.0.0
setenv serverip 169.254.196.113
tftpboot 0x44000000 immortalwrt-ipq806x-generic-xiaomi_mi-router-hd-initramfs-uImage
bootm 0x44000000
```

`169.254.x.x` is deliberately link-local: it works without DHCP. Keep the PC
on the same L2 segment (direct cable or a plain switch).

### 5.7. Flashing from RAMFS

`bootm` brings up RAMFS with LAN `192.168.1.1/24`. From there the image can come
from two places — **the USB drive** (recommended if you prepared it per section
5.5) or over HTTP from the PC.

#### Option A: the images are already on the USB drive

```sh
# on the router (RAMFS)
ls /dev/sd*; blkid                       # flash is sdb1, internal disk is sda1
mkdir -p /mnt/usb
mount /dev/sdb1 /mnt/usb
cd /mnt/usb
sha256sum -c sha256sums.txt              # expect OK, OK
sysupgrade -n -v /mnt/usb/immortalwrt-ipq806x-generic-xiaomi_mi-router-hd-squashfs-sysupgrade.bin
```

No HTTP, no wget: RAMFS reads the drive directly.

#### Option B: over HTTP from the PC

```sh
# on the PC: serve the image and checksums over HTTP
python3 -m http.server 8000    # run in the directory with the files
```

```sh
# on the router (RAMFS)
cd /tmp
wget http://192.168.1.2:8000/immortalwrt-ipq806x-generic-xiaomi_mi-router-hd-squashfs-sysupgrade.bin
wget http://192.168.1.2:8000/sha256sums.txt
sha256sum -c sha256sums.txt --ignore-missing
sysupgrade -n -v /tmp/immortalwrt-ipq806x-generic-xiaomi_mi-router-hd-squashfs-sysupgrade.bin
```

`-n` means "do not keep config" (nothing to keep on stock). The router writes
NAND and reboots; first boot takes 1–3 minutes.

### 5.8. First login

1. LAN cable, DHCP address or manual `192.168.1.2/24`.
2. `http://192.168.1.1` — set the root password immediately.
3. Configure WAN (DHCP/PPPoE), Wi-Fi, timezone.
4. Verify the fix (section 6).

## 6. Post-install verification

```sh
# 1. RX delay must be 2000 (0x7d0)
cat /sys/firmware/devicetree/base/soc/mdio@37000000/switch@10/ports/port@0/rx-internal-delay-ps | hexdump -C

# 2. switch driver built in
zcat /proc/config.gz 2>/dev/null | grep QCA8K || echo "check CONFIG_NET_DSA_QCA8K"

# 3. receive keeps working under load
for i in 1 2 3 4 5; do
  cat /sys/class/net/wan/statistics/rx_packets
  sleep 20
done
```

Expected: `rx_packets` grows at every step while `carrier=1`.

## 7. Troubleshooting

| Symptom | Cause | Action |
| --- | --- | --- |
| `ECC error -74`, UBI does not attach | NAND was written from U-Boot without ECC; kernel 24.10.0 (`6.6.73`) cannot read it | load 24.10.7 initramfs and install via `sysupgrade` from Linux |
| `No space left` during build | not enough space for `build_dir` | separate disk + `mount --bind` |
| Image without web UI | feeds not installed | `feeds update -a && feeds install -a`, rebuild |
| Wrong device built | `defconfig` reset the selection | restore `CONFIG_TARGET_ipq806x_generic_DEVICE_xiaomi_mi-router-hd=y` |
| `Cannot install package …libustream…` | clash on `/lib/libustream-ssl.so` | keep only `libustream-mbedtls` |
| LAN LEDs dark, WAN still pings | switch died after `unbind`/`bind` of `qca8k` | power cycle; do not repeat remotely |
| UART console "silent", no link | nothing until the U-Boot banner: SBL1–SBL3 write nothing to UART; the kernel output itself is complete | not a broken link: wait for `U-Boot 2012.07`, leave the wires alone |
| Keys do not work on UART | stock ignores input even though `uart_en=1`, `boot_wait=on`, `bootdelay=3` are in the env | `(IPQ) #` only appears when the kernel boot fails; `setenv uart_en` is not needed |
| Stall persists | image without the patch | check section 6 for `0x7d0` |

## 8. Building it yourself

```sh
sudo apt install build-essential git gawk flex bison libssl-dev libncurses-dev \
  rsync unzip wget file cpio subversion swig libelf-dev zstd device-tree-compiler ccache python3

git clone --depth 1 -b v24.10.7 https://github.com/immortalwrt/immortalwrt.git
cd immortalwrt
./scripts/feeds update -a && ./scripts/feeds install -a

# DTS patch: apply patches/0001 from the source root (patch -p1), or edit the line in
#   target/linux/ipq806x/files-6.6/arch/arm/boot/dts/qcom/qcom-ipq8064-mi-router-hd.dts
cp <path>/patches/0002-net-dsa-qca8k-mac-pwr-sel-rgmii1.patch target/linux/generic/pending-6.6/

echo 'CONFIG_TARGET_ipq806x=y' > .config
echo 'CONFIG_TARGET_ipq806x_generic=y' >> .config
echo 'CONFIG_TARGET_ipq806x_generic_DEVICE_xiaomi_mi-router-hd=y' >> .config
echo 'CONFIG_PACKAGE_luci=y' >> .config
echo 'CONFIG_PACKAGE_luci-ssl=y' >> .config
echo 'CONFIG_PACKAGE_luci-i18n-base-ru=y' >> .config
echo 'CONFIG_PACKAGE_luci-i18n-firewall-ru=y' >> .config
make defconfig
# defconfig resets the device and drops hidden i18n packages — restore them
# after defconfig and do not call it again:
sed -i 's/DEVICE_<first_in_list>/DEVICE_xiaomi_mi-router-hd/g' .config
grep -q 'luci-i18n-base-ru=y' .config || echo 'CONFIG_PACKAGE_luci-i18n-base-ru=y' >> .config
grep -q 'luci-i18n-firewall-ru=y' .config || echo 'CONFIG_PACKAGE_luci-i18n-firewall-ru=y' >> .config

make -j$(nproc) download     # fetch all sources (several hundred MB)
make -j$(nproc)              # build
ls -lh bin/targets/ipq806x/generic/*sysupgrade.bin
```

Needs ~25 GB of disk and 4 GB of RAM (add swap if less).

## 9. Rollback

- system boots: `sysupgrade` back to the official image — keep it on the
  router's USB drive, so rollback works offline;
- network broken: failsafe via reset button → `192.168.1.1` → same
  `sysupgrade`;
- kernel does not boot: UART and U-Boot/TFTP (section 5.6).

## 10. Test results

Measured on the live R3D on 2026-12-14, build from this release, with the
`wanwatch` workaround stopped (so it could not mask a stall), under WAN receive
load.

| Metric | Value |
| --- | --- |
| Window | 15:05:25 → 15:50:29, uptime 224 → 2898 s (**~44.6 min** under load) |
| Samples (every 30 s) | 90 |
| `rx_packets` | 656,277 → 13,060,283 (**+12.4 M packets**) |
| Stall windows | **0** |
| 30 s delta | min 72,278, max 256,801 packets |
| Link | `carrier=1`, `speed=1000` throughout |
| `rx_bytes` | ≈3.1 GB |

Before the fix the stall appeared at 108–650 s of uptime — the test window
covers the worst observed case more than four times over. A 24-hour uptime was
not confirmed at publication time `[P]`.

## 11. The device and its ports (diagram)

This is a **diagram**, not a photograph: no third-party photos are stored in this
repository. Case and PCB photos are available in the FCC database under ID
`2AIMRMIWIFIR3D` (`fccid.io/2AIMRMIWIFIR3D`) and on Xiaomi's product page.

```text
                          front panel
             ┌──────────────────────────────────┐
             │      ●  indicator (3 colours)    │
             └──────────────────────────────────┘

                           rear panel
  ┌──────────────────────────────────────────────────────────┐
  │   ○      ▭       ▭       ▭       ▭       ▭        ⌾      │
  │  12 V   WAN    LAN1    LAN2    LAN3   USB 3.0    Reset   │
  └──────────────────────────────────────────────────────────┘
```

| Item | What it is |
| --- | --- |
| Power | 12 V DC, 3 A, barrel jack |
| WAN | one 1 GbE RJ-45 port — the ISP/ONT cable goes here |
| LAN1–LAN3 | three 1 GbE RJ-45 ports (`lan1`–`lan3` in DSA; there is no `lan4`) |
| USB 3.0 | one port |
| Reset | reset button (`KEY_RESTART` in the DTS) |
| Power | a second button, labelled POWER on the case; OpenWrt maps it to `KEY_POWER` (sleep), it does not cut power |
| Indicator | one front indicator with three LEDs: red, blue, yellow |
| Inside | 2.5″ 1 TB HDD, a fan, a 4-pad 3.3 V UART (115200 8N1) |

Platform: IPQ8064 (2 cores, 1.4 GHz), 512 MB RAM, 256 MB NAND, QCA8337 switch
(7 ports, 4 exposed), Wi-Fi QCA9980 (2.4 GHz) + QCA9984 (5 GHz), both 4×4.
Specs source: WikiDevi, `Xiaomi MiWiFi HD (R3D)` (CC BY-SA 3.0); buttons, LEDs
and ports checked against the board DTS (`v24.10.7`,
`qcom-ipq8064-mi-router-hd.dts`).

## License and what we do not distribute

- Patches and scripts are **GPL-2.0** (same as the Linux kernel and
  OpenWrt/ImmortalWrt).
- Images are ImmortalWrt builds (GPL-2.0). Full source is available: upstream
  tag `v24.10.7` + the patches in this repository + `build.sh`.
- Xiaomi stock images are **not** distributed; the images contain no
  third-party configs, passwords or MAC addresses.
- Flashing is done on your own device and at your own risk.

## Disclaimer

Third-party firmware; use at your own risk. Dump NAND before writing. The
authors are not responsible for bricked devices, data loss or ISP-related
consequences.
