# Installing the firmware on Xiaomi Mi Router HD (R3D): step by step, with commands and expected output

This is the detailed version for a computer-literate person who is not a network
engineer. `README.md` has the short summary and technical details.

Two scenarios:

- **Option 1** — the router runs stock firmware: a USB-TTL adapter, an Ethernet
  cable and TFTP are needed; 40–60 minutes.
- **Option 2** — OpenWrt/ImmortalWrt 24.10 is already installed: only the
  firmware file is needed; 10–15 minutes, no disassembly.

`[P]` marks a step we have not verified on a live stock device (it follows from
the documented bootloader behaviour). Everything else was verified on
2026‑12‑14.

Below, `$` is your computer's prompt and `#` is the router's. Do not type those.

---

## Glossary

| Word | In plain words |
| --- | --- |
| UART | a serial port on the board: 3 wires that show the boot text |
| USB-TTL adapter | a small board that connects that port to the computer's USB |
| U-Boot | a tiny program that starts the main system at power-on |
| TFTP | file transfer over the local network; no internet or ISP needed |
| initramfs | a system running entirely in RAM, it does not touch NAND |
| sysupgrade | the standard command "write the firmware and reboot" |
| NAND / UBI | the router's flash chip / the format the firmware is stored in |

---

# Option 1: stock firmware on the router

## What to prepare

| Item | Why |
| --- | --- |
| USB-TTL adapter **3.3 V** (CP2102/CH340 with a switch) | talk to the router |
| 3 Dupont female-female wires | connect adapter and board |
| 2.54 mm header + soldering iron (optional) | reliable contact |
| Multimeter with continuity mode | find ground, check contact |
| USB drive 8 GB+, FAT32 | images and a memory dump |
| Ethernet cable | TFTP from the computer |
| Computer (macOS/Windows/Linux) | terminal, TFTP, checksums |

> **Never:** use the adapter's 5 V supply, connect the adapter's `3V3` to the
> board, or power the router from the adapter. Power comes only from the stock
> 12 V PSU.

## Step 1. Download and verify the files

Download from
`https://github.com/skarncore/r3d-immortalwrt-fix/releases/tag/v24.10.7-r3dfix1`
into `~/r3d`: `…initramfs-uImage`, `…squashfs-sysupgrade.bin`, `sha256sums.txt`.

macOS (Terminal):

```sh
$ cd ~/r3d
$ shasum -a 256 -c sha256sums.txt
immortalwrt-ipq806x-generic-xiaomi_mi-router-hd-initramfs-uImage: OK
immortalwrt-ipq806x-generic-xiaomi_mi-router-hd-squashfs-sysupgrade.bin: OK
```

Linux: `sha256sum -c sha256sums.txt`. Windows (PowerShell):
`Get-FileHash .\file -Algorithm SHA256` and compare with `sha256sums.txt` by eye.

**Expect:** two `OK` lines. On `FAILED`, download again — do not copy the file
to the drive.

## Step 2. Prepare the USB drive

Format as **FAT32**. macOS: Disk Utility → select the drive → Erase → "MS-DOS
(FAT)", name `R3D`. Windows: right click → Format → FAT32.

Check you picked the drive, not your system disk (macOS):

```sh
$ diskutil list
/dev/disk4 (external, physical):
   #:  TYPE NAME    SIZE
   0:  FDisk_partition_scheme   *15.6 GB
   1:  DOS_FAT_32 R3D           15.6 GB
```

**Expect:** `external` and a size matching your drive. Do not touch `disk0`
(`internal`).

Copy both images and `sha256sums.txt` to the drive, then eject it.

## Step 3. Open the case and find the pads

1. Pry off 4 rubber feet — 4 screws under them.
2. Remove the name sticker — 2 more screws (warm it with a hairdryer).
3. Remove both side grilles (4 clips each).
4. Slide the aluminium body towards the fan grille.
5. Near the right edge of the board, next to the power jack — a row of
   **4 pads**.

## Step 4. Connect the adapter

1. Adapter switch — **3.3 V**.
2. Find ground with the multimeter: continuity mode, one probe on a metal screw,
   the other across the pads.
   **Expect:** one pad beeps at ≈0 Ω (`GND`), the others do not beep.
3. Loopback test: short the adapter's `TXD` and `RXD` together (not connected to
   the board), open the terminal (step 5), type `abc`.
   **Expect:** `abc` appears back (echo).
   **If not** — the adapter or wires are the problem, not the router.
4. Connect three wires, crossed:

   ```text
   adapter GND  ── pad 3  (Black / GND)
   adapter TXD  ── pad 2  (Green / RX)
   adapter RXD  ── pad 4  (White / TX)
   pad 1 (3V3)  — leave alone
   ```

5. Find the port name:

   ```sh
   $ ls /dev/tty.usb*
   /dev/tty.usbserial-0001
   ```

   Windows: Device Manager → "Ports (COM & LPT)" → `COM5`.

## Step 5. Open the terminal

CoolTerm (macOS/Windows) or PuTTY (Windows), or:

```sh
$ screen /dev/tty.usbserial-0001 115200
```

Settings: **115200**, 8 data bits, no parity, 1 stop bit, **Flow control =
None**. Enable capture to file (CoolTerm: "Connection → Capture to Textfile").

## Step 6. Power on and see the log

**Expect:**

```text
U-Boot 2012.07 [ ,unknown] (May 24 2018 - 09:44:47)
DRAM:  494 MiB
NAND:  256 MiB
...
Starting kernel ...
```

Silence for the first seconds is normal (the earliest messages are not printed).

**If nothing at all:** check the 3.3 V switch, the `TXD`→2 / `RXD`→4 crossing,
repeat the loopback test, try another USB port.

## Step 7. Get a shell on stock `[P]`

Needed for a memory dump. Two ways:

- at `Press Ctrl+C to enter RAMFS...` (shown for 3.5 s during boot) press
  `Ctrl+C`;
- or XMiR-Patcher (`openwrt-xiaomi/xmir-patcher`): on firmware 2.29.5 it gives
  `root` over SSH (this is the path that worked for us; needs the router's admin
  password).

**Expect:** a prompt like `#` or `root@XiaoQiang:~#`.

**If neither works** — go to step 8 without a dump. That is a risk: recovery
will only be possible by reflashing.

## Step 8. Dump the flash (if you have a shell)

Insert the drive into the router:

```sh
# cat /proc/mtd
dev:    size   erasesize  name
mtd0: 00080000 00020000 "Bdata"
mtd1: 00080000 00020000 "crash"
mtd2: 00080000 00020000 "crash_syslog"
mtd3: 00080000 00020000 "rsvd"
mtd4: 00400000 00020000 "kernel0"
mtd5: 00400000 00020000 "kernel1"
mtd6: 02800000 00020000 "rootfs0"
mtd7: 02800000 00020000 "rootfs1"
mtd8: 0a000000 00020000 "overlay"
...
```

Write the table down or photograph it. The `kernel0`/`kernel1` numbers are needed
in step 10 — use the real ones, not the example.

```sh
# mkdir -p /mnt/usb
# mount /dev/sdb1 /mnt/usb
# dd if=/dev/mtd4 of=/mnt/usb/kernel0.bin bs=1M
# dd if=/dev/mtd5 of=/mnt/usb/kernel1.bin bs=1M
# dd if=/dev/mtd6 of=/mnt/usb/rootfs0.bin bs=1M
# ... and so on for every partition in the table
# md5sum /mnt/usb/*.bin
# sync
# umount /mnt/usb
```

**Expect:** `dd` reports `records in/out` without errors; `md5sum` prints lines
like `d41d8cd9…  /mnt/usb/kernel0.bin`.

**If `mount` says `no such device`:** the drive is not `sdb1` — check
`ls /dev/sd*` and `blkid`. The router's internal disk is `sda1`, leave it alone.

## Step 9. Prepare everything for flashing

- [ ] adapter connected, terminal shows the log;
- [ ] TFTP server ready (step 11);
- [ ] Ethernet cable between computer and a LAN port;
- [ ] images on the drive;
- [ ] PSU connected, computer will not sleep.

## Step 10. Break the boot so U-Boot gives a prompt `[P]`

U-Boot shows `(IPQ) #` only when the system fails to boot.

```sh
# cat /proc/mtd          # kernel0 — mtd4, kernel1 — mtd5 (check step 8)
# dd if=/dev/zero of=/dev/mtd4 bs=1M count=1
# dd if=/dev/zero of=/dev/mtd5 bs=1M count=1
# sync
# reboot
```

**Expect:** the router reboots and after a few seconds the terminal shows:

```text
(IPQ) #
```

**If there is no prompt** — wait 30 seconds, make sure both slots were zeroed,
then power-cycle.

## Step 11. Configure the network and start TFTP

1. Set the computer's address manually:
   - macOS: System Settings → Network → Ethernet → Manual: IP
     `169.254.196.113`, mask `255.255.0.0`, gateway empty;
   - Windows: Change adapter options → Ethernet → IPv4 → manual, same numbers.
2. Connect the computer to a **LAN port** with the cable.
3. Start the TFTP server in the folder with the images:

   ```sh
   $ sudo python3 tools/tftpd.py ~/r3d
   [15:20:01] TFTP server: root /Users/you/r3d, UDP port 69
   [15:20:01] files: immortalwrt-...-initramfs-uImage, ...-squashfs-sysupgrade.bin, sha256sums.txt
   [15:20:01] waiting for requests from U-Boot (Ctrl+C to stop)
   ```

   **Expect:** the last line `waiting for requests`.
   **If `Address already in use`** — another TFTP server is running; stop it.

## Step 12. Load the system into RAM

In the U-Boot terminal (`(IPQ) #`), one line at a time:

```text
setenv ipaddr 169.254.196.50
setenv netmask 255.255.0.0
setenv serverip 169.254.196.113
tftpboot 0x44000000 immortalwrt-ipq806x-generic-xiaomi_mi-router-hd-initramfs-uImage
bootm 0x44000000
```

**Expect in U-Boot:**

```text
Speed: 1000, full duplex
Using eth0 device
TFTP from server 169.254.196.113; our IP address is 169.254.196.50
Filename 'immortalwrt-ipq806x-generic-xiaomi_mi-router-hd-initramfs-uImage'.
Load address: 0x44000000
Loading: ##################################################  10.3 MiB
done
Bytes transferred = 10844985 (a56a99 hex)
## Booting kernel from Legacy Image at 44000000 ...
Starting kernel ...
```

**Expect in the TFTP window:**

```text
[15:21:10] RRQ immortalwrt-...-initramfs-uImage from 169.254.196.50:12345 blksize=1468
[15:21:13]   sent 10844985 bytes in 3.0 s (3529 KB/s)
```

**If `T T T T T T`** — requests do not arrive: check the cable (LAN port), the
addresses, that the server is running and the firewall allows UDP 69.

**If `File not found`** — the name in the command differs from the file on disk
(copy the name from the server output).

After 10–20 seconds Linux starts — that system lives in RAM, NAND is untouched.

## Step 13. Flash from the USB drive

1. Set the computer back to DHCP (or `192.168.1.2/24`).
2. Insert the drive into the router and, in its terminal:

   ```sh
   # ls /dev/sd*; blkid
   /dev/sda  /dev/sda1  /dev/sdb  /dev/sdb1
   # mkdir -p /mnt/usb
   # mount /dev/sdb1 /mnt/usb
   # ls -l /mnt/usb
   -rw-r--r-- 1 root root 10844985 immortalwrt-...-initramfs-uImage
   -rw-r--r-- 1 root root 11674702 immortalwrt-...-squashfs-sysupgrade.bin
   -rw-r--r-- 1 root root      269 sha256sums.txt
   # cd /mnt/usb && sha256sum -c sha256sums.txt
   immortalwrt-...-initramfs-uImage: OK
   immortalwrt-...-squashfs-sysupgrade.bin: OK
   # sysupgrade -n -v /mnt/usb/immortalwrt-ipq806x-generic-xiaomi_mi-router-hd-squashfs-sysupgrade.bin
   ```

**Expect:** messages about verifying the image and writing NAND, then a reboot
(`Commencing upgrade. Closing all shell sessions.` and similar), then silence for
1–3 minutes. **Do not cut power.**

**If `sha256sum` says `No such file`** — the drive holds a different file name;
do not run the flash.

## Step 14. First login and verification

1. Cable from a LAN port to the computer; address via DHCP or `192.168.1.2/24`.
2. `http://192.168.1.1` → set the root password → configure WAN (DHCP), Wi-Fi,
   timezone.
3. Verify the fix:

   ```sh
   # cat /sys/firmware/devicetree/base/soc/mdio@37000000/switch@10/ports/port@0/rx-internal-delay-ps | hexdump -C
   00000000  00 00 07 d0                                       |....|
   ```

   **Expect:** `07 d0` (2000). **If `03 e8`** — the image has no patch.

4. Verify receive (three times, 20 s apart):

   ```sh
   # cat /sys/class/net/wan/statistics/rx_packets; sleep 20
   12453627
   # cat /sys/class/net/wan/statistics/rx_packets; sleep 20
   12531290
   ```

   **Expect:** the number grows. `cat /sys/class/net/wan/carrier` → `1`,
   `.../speed` → `1000`.

---

# Option 2: OpenWrt/ImmortalWrt 24.10 already installed

## Step 1. Download and verify

Download `…-squashfs-sysupgrade.bin` and `sha256sums.txt`, verify (Option 1,
step 1). **Expect:** `…squashfs-sysupgrade.bin: OK`.

## Step 2. Flash via the web UI (simplest)

1. `http://192.168.1.1` → log in.
2. **System → Backup / Flash Firmware**.
3. "Flash new firmware image" → choose the `.bin`.
4. **Uncheck "Keep settings"** (otherwise the `wanwatch` workaround is carried
   over and hides the problem).
5. "Flash image" → confirm.

**Expect:** a progress page, then a 1–3 minute reboot and a fresh login.

## Step 3. Or from an SSH shell

```sh
# sysupgrade -n -v /tmp/immortalwrt-ipq806x-generic-xiaomi_mi-router-hd-squashfs-sysupgrade.bin
```

**Expect:** image checks, the NAND write, `Commencing upgrade`, reboot.

## Step 4. After flashing

1. Set the root password, configure WAN and Wi-Fi (or restore your config).
2. Verify — Option 1, step 14 (`07d0` and growing `rx_packets`).
3. If you kept the config, remove the workaround:

   ```sh
   # /etc/init.d/wanwatch stop; /etc/init.d/wanwatch disable
   # rm -f /etc/init.d/wanwatch /usr/sbin/wanwatch.sh
   ```

   **Expect:** after removal `/etc/init.d/wanwatch: not found` — that is normal.

## Rollback

- `sysupgrade` back to the previous file (or via the web UI); keep it on the
  router's drive so rollback works offline;
- network does not come up: failsafe (hold reset while booting) →
  `http://192.168.1.1` → flash the same file;
- does not boot at all: UART + TFTP (Option 1, steps 11–12).

---

## Troubleshooting

| Symptom | What to check |
| --- | --- |
| Terminal is empty | 3.3 V switch; `TXD`→2, `RXD`→4; loopback test; another USB port |
| Log works, keys do not | stock ignores input; in U-Boot only the `(IPQ) #` prompt accepts keys |
| `T T T T` in `tftpboot` | addresses, cable in a LAN port, server running, firewall on UDP 69 |
| `File not found` | the name in the command differs from the file on disk |
| `ECC error -74` | written the wrong way; boot initramfs and use `sysupgrade` |
| `No space left` while building | ~25 GB are needed for the build tree |
| No web UI after flashing | wrong file; use `squashfs-sysupgrade.bin` from the release |
| Stalls persist | `hexdump` shows `03 e8` instead of `07 d0` — image without the patch |
| No boot after step 10 | expected; continue from step 11 |

## How this was verified

- 90 receive samples every 30 s, ~44.6 minutes, +12.4 M packets, zero stall
  windows (2026‑12‑14, live R3D);
- the `APPSBL` dump contains `tftpboot` but no `usb`, `fatload`, `loady`,
  `xmodem` — hence TFTP is mandatory;
- `[P]` steps (stock shell, zeroing kernel slots) were not tested on a live
  stock device.

## Disclaimer

Third-party firmware, use at your own risk. Dump the flash first. The authors are
not responsible for bricked devices, data loss or ISP consequences.
