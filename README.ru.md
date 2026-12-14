# Xiaomi Mi Router HD (R3D): заморозка приёма WAN на OpenWrt/ImmortalWrt 24.10

[English version →](README.md)

Патчи и готовые образы для Xiaomi Mi Router HD (R3D, IPQ8064 + QCA8337):
лечат остановку **приёма** на WAN в OpenWrt/ImmortalWrt 24.10.

---

## 1. История: зачем вообще трогали заводскую прошивку

Стоковая прошивка R3D (OEM на ядре ≤ 3.5, сборка OpenWrt 12.09) страдала
переполнением **маршрутного кэша ядра**:

```text
IPv4: eth0: 5 rebuilds is over limit, route caching disabled
IPv4: Route hash chain too long!
trafficd: connect error : No buffer space available
dnsmasq: failed to send packet: Operation not permitted
```

После пятого сброса ядро выключало кэш маршрутов до перезагрузки; дальше
исчерпывались буферы, и трафик наружу пропадал, при этом Wi-Fi оставался
ассоциированным, LAN работал, а веб-интерфейс был жив. То есть «роутер вроде
подключён, но интернета нет».

Почему это не лечится настройками:

- маршрутный кэш удалён из Linux начиная с 3.6 — в современном ядре такого
  механизма просто нет; на R3D он есть и упирается в порог
  `/proc/sys/net/ipv4/rt_cache_rebuild_count` (по умолчанию 4);
- официальной поддержки R3D в OpenWrt нет: в 23.05.5 и 24.10.4 профиля
  нет, существуют только сторонние сборки;
- попытка уйти в режим «wired relay» (мост) сделала хуже: 516 эпизодов
  «Internet access lost» за 12 часов, медиана простоя 14 с, суммарно 25 %
  времени без связи;
- плановая/сторожевая перезагрузка (в том числе «раз в час») — только
  маска: возвращает кэш, причину не убирает.

Отсюда решение перейти на прошивку с современным ядром (6.6), где этого
механизма нет. Так и начался путь, описанный ниже.

## 2. Симптом уже на 24.10.x: заморозка приёма

- интернет пропадает через 1–15 минут после загрузки (иногда дольше);
- **приём** на `wan` встаёт, **передача** продолжается;
- линк живой: `carrier=1`, `speed=1000`, IP и шлюз на месте;
- `rx_errors`, `rx_fifo_errors`, `rx_missed_errors` — нули, `softnet_stat`
  `dropped=0`, conntrack и дескрипторы далеко от пределов, `dmesg` чистый;
- LAN и Wi-Fi работают, LuCI открывается;
- восстанавливается только сбросом коммутатора или перезагрузкой.

Быстрая проверка (30 секунд):

```sh
cat /sys/class/net/wan/statistics/rx_packets   # дважды с паузой 20–30 с
cat /sys/class/net/wan/carrier /sys/class/net/wan/speed
```

`rx_packets` не растёт при `carrier=1` и рабочем IP — это оно.

## 3. Причина: регресс DSA, потерянная RX-задержка

При переходе со swconfig на DSA (OpenWrt 24.10) потерялся фикс 2016 года:
коммутатор QCA8337 получает `rx-internal-delay-ps = 1000` вместо `2000` на
CPU-порту. В 23.05 было 2000. Неверная задержка приёма на RGMII-линке
останавливает приём, но не передачу.

- openwrt/openwrt#18979 — описание;
- PR #26259 — восстановление RX-задержки и `MAC_PWR_SEL` для ipq806x;
- платы Xiaomi R3D в списке PR нет, её DTS правится отдельно.

Проверка на устройстве:

```sh
cat /sys/firmware/devicetree/base/soc/mdio@37000000/switch@10/ports/port@0/rx-internal-delay-ps | hexdump -C
# 0000 03e8 = 1000 — сломано;  0000 07d0 = 2000 — исправлено
```

## 4. Что в этом репозитории

| Файл | Назначение |
| --- | --- |
| `patches/0001-ipq806x-r3d-rx-internal-delay-2000.patch` | DTS: `port@0/rx-internal-delay-ps = <2000>` (tx остаётся 1000) |
| `patches/0002-net-dsa-qca8k-mac-pwr-sel-rgmii1.patch` | драйвер `qca8k`: для `compatible = "xiaomi,mi-router-hd"` — 1,8 В на RGMII1 (бит 18) вместо RGMII0 |
| release assets | `squashfs-sysupgrade.bin`, `initramfs-uImage`, `sha256sums.txt` |

Про второй патч честно: штатный код считает, что для `qcom,ipq8064` 1,8 В
нужны на RGMII0, а у этой платы WAN висит на RGMII1. Влияние `MAC_PWR_SEL`
на заморозку отдельно не доказано `[П]`; основной фикс — задержка RX.

## 5. Готовые образы

Собраны из тега `v24.10.7` (ядро `6.6.159`, `r34055`). Внутри нет чужих
конфигов, паролей и MAC: только умолчания ImmortalWrt (LAN `192.168.1.1`,
DHCP, root без пароля). Есть LuCI и русский язык интерфейса.

| Образ | Куда |
| --- | --- |
| `...-squashfs-sysupgrade.bin` | ставится из системы/RAMFS через `sysupgrade` |
| `...-initramfs-uImage` | грузится через U-Boot/TFTP, работает в RAM |

Сборка своими руками:

```sh
# Ubuntu/Debian, ~25 ГБ диска
sudo apt install build-essential git gawk flex bison libssl-dev libncurses-dev \
  rsync unzip wget file cpio subversion swig libelf-dev zstd device-tree-compiler ccache python3

git clone --depth 1 -b v24.10.7 https://github.com/immortalwrt/immortalwrt.git
cd immortalwrt
./scripts/feeds update -a && ./scripts/feeds install -a   # без этого не будет LuCI

# патч DTS: либо применить 0001 из корня дерева (patch -p1), либо поправить строку в
# target/linux/ipq806x/files-6.6/arch/arm/boot/dts/qcom/qcom-ipq8064-mi-router-hd.dts
cp <путь>/patches/0002-net-dsa-qca8k-mac-pwr-sel-rgmii1.patch target/linux/generic/pending-6.6/

echo 'CONFIG_TARGET_ipq806x=y' > .config
echo 'CONFIG_TARGET_ipq806x_generic=y' >> .config
echo 'CONFIG_TARGET_ipq806x_generic_DEVICE_xiaomi_mi-router-hd=y' >> .config
echo 'CONFIG_PACKAGE_luci=y' >> .config
echo 'CONFIG_PACKAGE_luci-ssl=y' >> .config
make defconfig
# ВАЖНО: defconfig молча ставит первое устройство subtarget'а.
# Вернуть своё и больше defconfig не вызывать:
sed -i 's/DEVICE_<первое_в_списке>/DEVICE_xiaomi_mi-router-hd/g' .config
grep '^CONFIG_TARGET_ipq806x_generic_DEVICE_' .config

make -j$(nproc) download
make -j$(nproc)
ls bin/targets/ipq806x/generic/*sysupgrade.bin
```

## 6. Установка **с заводской прошивки**

SSH на стоке включить нельзя, поэтому путь один — **UART 3,3 В**. Это
безопасно, если делать по шагам и не подключать питание от адаптера.

### 6.1. Железо

- USB-TTL **3,3 В** (CP2102/CH340) с переключателем напряжения;
- Dupont-провода, лучше паяный гребень 2,54 мм (на голых отверстиях контакт
  TX пропадает);
- флешка/диск для дампа NAND;
- ПК с Ethernet: на нём TFTP для загрузчика и HTTP с образом.

Подключение: только `GND`, `TX`, `RX` (TX адаптера → RX роутера, RX
адаптера → TX роутера). `3V3` **не подключать**. Терминал `115200 8N1`,
без flow control.

### 6.2. Вход в консоль

- на стоке при загрузке ядра печатается `Press Ctrl+C to enter RAMFS...` —
  `Ctrl+C` даёт RAMFS-шелл;
- если загрузка ядра не удалась, управление возвращается в U-Boot с
  приглашением `(IPQ) #` (`setenv`, `tftpboot`, `bootm` работают);
- в окне `bootdelay` клавиши не перехватываются — для R3D это норма.

### 6.3. Бэкап NAND (обязательно)

```sh
cat /proc/mtd          # у R3D раскладка не как у других Xiaomi
dd if=/dev/mtdblockN of=/mnt/usb/mtdN.bin bs=1M    # по каждому разделу
md5sum /mnt/usb/mtdN.bin
```

### 6.4. Загрузка initramfs через U-Boot

```text
setenv ipaddr 169.254.196.50
setenv netmask 255.255.0.0
setenv serverip 169.254.196.113
tftpboot 0x44000000 immortalwrt-ipq806x-generic-xiaomi_mi-router-hd-initramfs-uImage
bootm 0x44000000
```

`169.254.x.x` намеренно link-local: работает без DHCP. TFTP — UDP/69.
На macOS штатный `/usr/libexec/tftpd` в фоне молча умирает; рабочий вариант —
UDP-сервер на Python под `sudo` (порт 69 требует root), чтобы видеть RRQ.

### 6.5. Прошивка из RAMFS

```sh
# RAMFS поднимает LAN 192.168.1.1/24, кабель от ПК
cd /tmp
wget http://<ip-ПК>/immortalwrt-ipq806x-generic-xiaomi_mi-router-hd-squashfs-sysupgrade.bin
sha256sum -c sha256sums.txt --ignore-missing
sysupgrade -n -v /tmp/immortalwrt-ipq806x-generic-xiaomi_mi-router-hd-squashfs-sysupgrade.bin
```

`-n` — без сохранения конфига (на стоке сохранять нечего). После записи
роутер перезагрузится; первый вход — `http://192.168.1.1`, сразу задать
пароль root.

## 7. Подводные камни, на которые мы наступили

| Ситуация | Что происходит | Как обойти |
| --- | --- | --- |
| Сток: `route caching disabled` | кэш выключается до ребута, потом буферы и пропажа трафика | только смена прошивки; ребут — маска |
| `ECC error -74` | NAND когда-то записан из U-Boot без ECC; ядро `6.6.73` (24.10.0) такую разметку не читает | взять 24.10.7 (`6.6.159`) либо писать через `sysupgrade` из Linux — после этого ошибка не возвращается |
| «Прошивка не грузится» после записи U-Boot-образом | тот же сырой UBI | грузить initramfs по TFTP и ставить `sysupgrade` |
| Тест `unbind`/`bind` драйвера `qca8k` | коммутатор падает: **все LAN-LED гаснут**, LAN не отвечает, WAN пингуется, ssh виснет | только передёргивание питания; не делать удалённо без физического доступа |
| Сборка без `feeds install` | образ без LuCI (нет веб-интерфейса) | `feeds update -a && feeds install -a` до `defconfig` |
| `make defconfig` | меняет устройство на первое в subtarget | вернуть `CONFIG_TARGET_ipq806x_generic_DEVICE_xiaomi_mi-router-hd=y` после defconfig |
| `luci-ssl` + `libustream-openssl` | `opkg: Cannot install package …` (clash `/lib/libustream-ssl.so`) | оставить только `libustream-mbedtls` |
| Патч, набранный руками | `patch: **** malformed patch at line N` | генерировать `diff -u` из настоящего исходника |
| Мало места | `No space left` в середине сборки | дерево ~20–25 ГБ, отдельный диск + `mount --bind` |

## 8. Откат

- система грузится: `sysupgrade` на официальный образ (держите его на флешке
  роутера — откат без интернета);
- сеть сломана: failsafe по reset → `192.168.1.1` → тот же `sysupgrade`;
- не грузится ядро: UART + U-Boot/TFTP по §6.4.

## 9. Проверено

- 45 минут непрерывной нагрузки на приём через WAN: `rx_packets` растёт без
  пауз, `carrier=1`, `speed=1000`, нулевых окон нет;
- до фикса заморозка наступала на 108–650-й секунде;
- суточный аптайм на момент публикации не подтверждён `[П]`.

## Отказ от гарантий

Прошивка сторонняя, выполняется на ваш риск. Перед записью сделайте дамп
NAND. Авторы не отвечают за кирпич, потерю данных и блокировку со стороны
провайдера.
