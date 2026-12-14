# Xiaomi Mi Router HD (R3D): заморозка приёма WAN на OpenWrt/ImmortalWrt 24.10

[English version →](README.md)

Патчи, готовые образы и подробная инструкция для Xiaomi Mi Router HD (R3D,
IPQ8064 + QCA8337). Лечит остановку **приёма** на WAN в OpenWrt/ImmortalWrt
24.10 и описывает весь путь: от заводской прошивки до рабочего образа.

---

## 0. Быстрый путь

**Уже стоит OpenWrt/ImmortalWrt 24.10** — две команды:

```sh
wget -O /tmp/fw.bin https://github.com/skarncore/r3d-immortalwrt-fix/releases/download/v24.10.7-r3dfix1/immortalwrt-ipq806x-generic-xiaomi_mi-router-hd-squashfs-sysupgrade.bin
sysupgrade -v /tmp/fw.bin          # -n — не сохранять конфиг
```

**Заводская прошивка** — парой команд не обойтись: SSH на стоке не
включается, нужен UART (раздел 5).

**Своя сборка** — тоже две команды:

```sh
git clone https://github.com/skarncore/r3d-immortalwrt-fix && cd r3d-immortalwrt-fix
./build.sh
```

## 1. Коротко

- Симптом: через 1–15 минут после загрузки интернет пропадает, **приём** на
  `wan` встаёт, передача продолжается, линк живой (`carrier=1`, `speed=1000`).
- Причина: регресс DSA в 24.10 — коммутатор QCA8337 получает
  `rx-internal-delay-ps = 1000` вместо `2000`.
- Лечение: два патча (DTS + драйвер `qca8k`) и своя сборка из тега `v24.10.7`.
- Готовые образы: в релизе этого репозитория; ставить со стока — только через
  UART 3,3 В (SSH на стоке не включается).

## 2. История: с чего началось и что мешало

### 2.1. Исходная проблема — маршрутный кэш стоковой прошивки

Стоковый R3D (OEM на ядре ≤ 3.5, сборка OpenWrt 12.09) страдал переполнением
маршрутного кэша ядра:

```text
IPv4: eth0: 5 rebuilds is over limit, route caching disabled
IPv4: Route hash chain too long!
trafficd: connect error : No buffer space available
dnsmasq: failed to send packet: Operation not permitted
```

После пятого сброса кэш маршрутов отключался до перезагрузки, затем
исчерпывались сокетные буферы — трафик наружу пропадал. Wi-Fi оставался
ассоциированным, LAN работал и роутер отвечал на ping, но **веб-интерфейс
уже не открывался**: снаружи это выглядело как «роутер подключён, но
интернета нет».

Почему настройками не лечится:

- механизм удалён из Linux в 3.6 — на современном ядре его нет вовсе;
- на R3D он есть и упирается в `/proc/sys/net/ipv4/rt_cache_rebuild_count`
  (по умолчанию 4);
- официальной поддержки R3D в OpenWrt нет (в 23.05.5 и 24.10.4 профиля нет);
- режим «wired relay» (мост) сделал хуже: 516 обрывов за 12 часов, 25 %
  времени без связи;
- плановые/сторожевые перезагрузки — маска: кэш возвращается, причина нет.

Отсюда решение уйти на ядро 6.6 (ImmortalWrt 24.10.x).

### 2.2. Хронология проблем и их решений

| Шаг | Проблема | Что выяснилось | Решение |
| --- | --- | --- | --- |
| 1 | Сток с деградацией маршрутного кэша | код кэша есть только в ядрах ≤ 3.5 | замена прошивки на 24.10.x |
| 2 | SSH на стоке не включается | образа с `ssh_en` в открытом доступе нет; включение только через NVRAM | UART-консоль 3,3 В |
| 3 | UART: контакт TX нестабилен | на голых сквозных отверстиях провод держится плохо | паяный гребень 2,54 мм или штырьки с фиксацией |
| 4 | Нет паузы в U-Boot | в окне `bootdelay` клавиши не перехватываются | вход через `Press Ctrl+C to enter RAMFS...`, а при неудачной загрузке ядра — приглашение `(IPQ) #` |
| 5 | TFTP на macOS | штатный `tftpd` в фоне молча умирает, порт 69 не слушается | UDP-сервер на Python под `sudo` |
| 6 | Образ, записанный прямо из U-Boot, не грузится | сырой UBI без ECC → `ECC error -74` на ядре `6.6.73` (24.10.0) | ставить 24.10.7 (`6.6.159`) либо писать через `sysupgrade` из Linux |
| 7 | После установки интернет всё равно пропадает | заморозка **приёма** WAN: регресс DSA `rx-internal-delay-ps` | сторож `wanwatch` как обход, затем своя сборка с патчем |
| 8 | Тест `unbind`/`bind` драйвера `qca8k` | коммутатор падает: все LAN-LED гаснут, LAN не отвечает, WAN пингуется | только передёргивание питания; впредь не делать удалённо |
| 9 | Сборка: фиды не установлены | образ собирается без LuCI (нет веб-интерфейса) | `feeds update -a && feeds install -a` до `defconfig` |
| 10 | `make defconfig` | молча меняет устройство на первое в subtarget | вернуть `CONFIG_TARGET_ipq806x_generic_DEVICE_xiaomi_mi-router-hd=y` после `defconfig` |
| 11 | Русский язык LuCI | i18n-пакеты помечены `HIDDEN:=1`, `defconfig` их выбрасывает | прописать `CONFIG_PACKAGE_luci-i18n-*-ru=y` в `.config` вручную |
| 12 | `luci-ssl` и `libustream` | `opkg: Cannot install package …` — clash `/lib/libustream-ssl.so` | оставить только `libustream-mbedtls` (его требует `luci-ssl`) |
| 13 | Патч, набранный руками | `patch: **** malformed patch at line N` | генерировать `diff -u` из настоящего исходника |
| 14 | Диск 19 ГБ | `No space left` в середине сборки | дерево ~20–25 ГБ: отдельный диск и `mount --bind` |
| 15 | Медленные/зависшие загрузки исходников | `curl` висит на CDN, обрывы канала | докачка (`curl -C -`), повторные попытки, где можно — параллельно |
| 16 | Консоль UART: до баннера U-Boot пусто, на клавиши сток не реагирует | ранние стадии загрузчика (SBL1–SBL3) в UART вообще не выводят — сообщений в логе нет, лог начинается строкой `U-Boot 2012.07`; ввод сток игнорирует: `uart_en=1`, `boot_wait=on`, `bootdelay=3` в env уже стоят, но `Hit any key` не появляется | молчание до баннера — норма, это не обрыв; `(IPQ) #` появится, только если загрузка ядра не удалась |

## 3. Симптом и причина подробно

Симптом:

- интернет пропадает через 1–15 минут после загрузки (иногда дольше);
- **приём** на `wan` встаёт, **передача** продолжается;
- линк живой: `carrier=1`, `speed=1000`, IP и шлюз на месте;
- `rx_errors`/`rx_fifo_errors`/`rx_missed_errors` — нули, `softnet_stat`
  `dropped=0`, conntrack и дескрипторы далеко от пределов, `dmesg` чистый;
- LAN и Wi-Fi работают, LuCI открывается;
- восстанавливается только сбросом коммутатора или перезагрузкой.

Проверка за 30 секунд:

```sh
cat /sys/class/net/wan/statistics/rx_packets   # дважды, пауза 20–30 с
cat /sys/class/net/wan/carrier /sys/class/net/wan/speed
```

Причина: при переходе swconfig → DSA (24.10) потерялся фикс 2016 года —
CPU-порт QCA8337 получает `rx-internal-delay-ps = 1000` вместо `2000`.
Ссылки: openwrt/openwrt#18979, PR #26259; платы R3D в PR нет.

```sh
cat /sys/firmware/devicetree/base/soc/mdio@37000000/switch@10/ports/port@0/rx-internal-delay-ps | hexdump -C
# 03e8 = 1000 — сломано;  07d0 = 2000 — исправлено
```

## 4. Что в этом репозитории

| Файл | Назначение |
| --- | --- |
| `patches/0001-ipq806x-r3d-rx-internal-delay-2000.patch` | DTS: `port@0/rx-internal-delay-ps = <2000>`, `tx` остаётся 1000 |
| `patches/0002-net-dsa-qca8k-mac-pwr-sel-rgmii1.patch` | `qca8k`: для `compatible = "xiaomi,mi-router-hd"` — 1,8 В на RGMII1 (бит 18) вместо RGMII0 |
| release assets | `…-squashfs-sysupgrade.bin`, `…-initramfs-uImage`, `sha256sums.txt` |

Про второй патч честно: штатный код считает, что для `qcom,ipq8064` 1,8 В
нужны на RGMII0, а у этой платы WAN на RGMII1. Влияние `MAC_PWR_SEL` на
заморозку отдельно не доказано `[П]`; основной фикс — задержка RX.

Образы собраны из тега `v24.10.7` (ядро `6.6.159`, `r34055`). Внутри — только
умолчания ImmortalWrt: LAN `192.168.1.1`, DHCP, root без пароля, LuCI с
русским и английским. Никаких чужих конфигов, MAC и паролей.

## 5. Установка с заводской прошивки (подробно)

### 5.0. Какие образы бывают и какой из них работает

| Образ | Как обычно пишут | Что получается на R3D |
| --- | --- | --- |
| `…-factory.bin` | из U-Boot: `nand erase` + `nand write` (либо «восстановление» по инструкциям других моделей Xiaomi) | **не грузится**: U-Boot пишет сырой UBI без ECC, и ядро `6.6.73` (24.10.0) отвечает `ECC error -74`; ядро `6.6.159` (24.10.7) такую разметку читает, но доверия к записи из загрузчика нет |
| `…-sysupgrade.bin` | из работающей OpenWrt/ImmortalWrt или из RAMFS: `sysupgrade -n -v` | корректный UBI с ECC и служебными заголовками, штатная загрузка — **рекомендуемый путь** |
| `…-initramfs-uImage` | U-Boot: `tftpboot 0x44000000 …` + `bootm 0x44000000` | в NAND не пишет ничего, работает в RAM; нужен, чтобы попасть в систему и запустить `sysupgrade` со стоковой прошивки |

Поэтому в релизе ровно два образа: `initramfs-uImage` (RAM) и
`sysupgrade.bin` (запись в NAND). `factory.bin` мы **не публикуем намеренно**:
именно путь «записать factory-образ из U-Boot» и приводит к `ECC error -74`.

### 5.1. Что понадобится

| Что | Зачем |
| --- | --- |
| USB-TTL **3,3 В** (CP2102/CH340) с переключателем | консоль, 115200 8N1 |
| Dupont-провода + гребень 2,54 мм (лучше паяный) | стабильный контакт TX |
| Флешка/диск | дамп NAND до изменений |
| ПК с Ethernet | TFTP для U-Boot и HTTP с образом |
| Терминал: `screen`, `minicom` или PuTTY | консоль |

### 5.2. Подключение UART

1. Разберите корпус, найдите ряд из 4 площадок с маркировкой
   (`3V3`, `RX`, `GND`, `TX` — порядок смотреть на шелкографии платы; порты и
   внешний вид корпуса — §11).
2. Подключите **только три** провода: `GND` ↔ `GND`, `TX` адаптера → `RX`
   роутера, `RX` адаптера → `TX` роутера. **`3V3` не подключать.**
3. `GND` проверьте мультиметром на звонкость с экраном/землёй платы.
4. Терминал: `115200 8N1`, без flow control. Пример:
   `screen /dev/tty.usbserial-* 115200` (macOS) или `picocom -b 115200 /dev/ttyUSB0`.

### 5.3. Вход в консоль

Включите роутер, смотрите лог:

> **До строки `U-Boot 2012.07` в консоли пусто** — и это не обрыв связи:
> ранние стадии загрузчика (SBL1–SBL3) на R3D в UART вообще не выводят, их
> сообщений в логе нет. Как только пошёл баннер U-Boot, лог полный (ядро,
> `Starting kernel ...`) — его никто не отключает. Провода не переподключайте.
> На клавиши загрузчик не реагирует: `uart_en=1`, `boot_wait=on`,
> `bootdelay=3` в env есть, но `Hit any key` не печатается.

- в момент загрузки ядра печатается `Press Ctrl+C to enter RAMFS...` —
  нажмите `Ctrl+C`, получите RAMFS-шелл;
- если загрузка ядра не удалась, управление вернётся в U-Boot с приглашением
  `(IPQ) #` — там работают `setenv`, `tftpboot`, `bootm`, `printenv`;
- в окне `bootdelay` клавиши не перехватываются — это норма для R3D.

### 5.4. Бэкап NAND (не пропускать)

```sh
cat /proc/mtd                     # список разделов именно этого устройства
mkdir -p /mnt/usb
mount /dev/sdb1 /mnt/usb          # флешка (внутренний HDD — sda1)
dd if=/dev/mtdblock0 of=/mnt/usb/mtd0.bin bs=1M     # и так по каждому разделу
md5sum /mnt/usb/mtd*.bin
```

Запишите вывод `cat /proc/mtd` в файл: он понадобится для восстановления.
Не совпадайте с раскладками других моделей Xiaomi — у R3D она своя.

У R3D **внутренний диск — `sda`, USB-флешка — `sdb`**: сначала `ls /dev/sd*` и
`blkid`, и только потом `mount`. Иначе дамп ляжет на внутренний HDD, а не на
флешку.

### 5.5. Флешка с образами

Зачем: принести образы на роутер, когда интернета и сети ещё нет (установка со
стока, RAMFS), и держать официальный образ для отката. U-Boot USB не читает —
там только TFTP; флешку видит уже Linux.

1. Файловая система — **FAT32**: её видят macOS, Windows и OpenWrt.
   exFAT/NTFS не надо — без пакетов не смонтируется.

   ```sh
   diskutil list                                  # macOS: найти диск ФЛЕШКИ, не Mac
   diskutil eraseVolume MS-DOS R3D /dev/disk4     # сотрёт диск 4 целиком
   ```

   ```sh
   lsblk                                          # Linux: найти раздел флешки
   sudo mkfs.vfat -F 32 -n R3D /dev/sdX1          # раздел должен быть отмонтирован
   ```

2. Скачать оба образа и суммы в одну папку:

   ```sh
   mkdir -p ~/r3d-flash && cd ~/r3d-flash
   gh release download v24.10.7-r3dfix1 --repo skarncore/r3d-immortalwrt-fix
   ls -l    # initramfs ≈ 10,8 МБ, sysupgrade ≈ 11,7 МБ
   ```

3. **Проверить суммы на ПК — до копирования:**

   ```sh
   shasum -a 256 -c sha256sums.txt      # macOS
   sha256sum -c sha256sums.txt          # Linux
   certutil -hashfile <файл> SHA256     # Windows
   ```

   Обе строки должны дать `OK`. Если `FAILED` — файл докачать и не копировать:
   битый sysupgrade в NAND — это кирпич.

4. Скопировать файлы на флешку (в корень или папку `r3d`), затем `sync` и
   извлечь штатно (`diskutil eject /dev/disk4`).

5. **Проверить на роутере** перед прошивкой:

   ```sh
   ls /dev/sd*; blkid                  # флешка — sdb1, внутренний диск — sda1
   mkdir -p /mnt/usb
   mount /dev/sdb1 /mnt/usb
   ls -l /mnt/usb                      # оба образа на месте, размеры не нулевые
   cd /mnt/usb && sha256sum -c sha256sums.txt   # ожидаемо: OK, OK
   df -h /mnt/usb /tmp                 # в /tmp (RAM) нужно ~12 МБ под образ
   ```

   Если `sha256sum -c` пишет `No such file` — на флешке другое имя файла (или
   он не скопировался целиком); `sysupgrade` на таком файле не запускать.

6. Прошивка прямо с флешки (система уже OpenWrt/ImmortalWrt или RAMFS):

   ```sh
   sysupgrade -n -v /mnt/usb/immortalwrt-ipq806x-generic-xiaomi_mi-router-hd-squashfs-sysupgrade.bin
   ```

   `-n` — без сохранения конфига. Флешку можно держать смонтированной
   read-only: `sysupgrade` её только читает.

### 5.6. Загрузка initramfs через U-Boot/TFTP

На ПК поднимите TFTP (UDP/69) в каталоге с `…-initramfs-uImage`:

```sh
# macOS/Linux: штатный tftpd в фоне ненадёжен, проще так:
python3 - <<'PY'
import socket
addr=('0.0.0.0',69)
s=socket.socket(socket.AF_INET,socket.SOCK_DGRAM); s.bind(addr)
print('TFTP на 69, каталог: текущий')
# ... минимальный сервер или используйте tftpd-hpa / Tftpd64 на Windows
PY
```

Проще взять `tftpd-hpa` (Linux) или Tftpd64 (Windows). На macOS удобнее
`dnsmasq --enable-tftp --tftp-root=<каталог> --port=0` либо Python-сервер:
главное — видеть входящий RRQ, иначе непонятно, дошёл ли запрос.

В консоли U-Boot:

```text
setenv ipaddr 169.254.196.50
setenv netmask 255.255.0.0
setenv serverip 169.254.196.113
tftpboot 0x44000000 immortalwrt-ipq806x-generic-xiaomi_mi-router-hd-initramfs-uImage
bootm 0x44000000
```

`169.254.x.x` — намеренно link-local: работает без DHCP. ПК должен быть в том
же L2 (кабель напрямую или через коммутатор без VLAN-фильтрации).

### 5.7. Прошивка из RAMFS

После `bootm` поднимется RAMFS с LAN `192.168.1.1/24`.

```sh
# на ПК: отдать образ и суммы по HTTP
python3 -m http.server 8000    # в каталоге с sysupgrade.bin и sha256sums.txt
```

```sh
# на роутере (RAMFS)
cd /tmp
wget http://192.168.1.2:8000/immortalwrt-ipq806x-generic-xiaomi_mi-router-hd-squashfs-sysupgrade.bin
wget http://192.168.1.2:8000/sha256sums.txt
sha256sum -c sha256sums.txt --ignore-missing
sysupgrade -n -v /tmp/immortalwrt-ipq806x-generic-xiaomi_mi-router-hd-squashfs-sysupgrade.bin
```

`-n` — не сохранять конфиг (на стоке сохранять нечего). Роутер перезапишет
NAND и перезагрузится; первый старт занимает 1–3 минуты.

### 5.8. Первый вход

1. Кабель в LAN-порт, адрес по DHCP или вручную `192.168.1.2/24`.
2. `http://192.168.1.1` — сразу задайте пароль root.
3. Настройте WAN под своего провайдера (DHCP/PPPoE), Wi-Fi, часовой пояс.
4. Проверьте, что фикс на месте (раздел 6).

## 6. Проверка после установки

```sh
# 1. задержка RX = 2000 (0x7d0)
cat /sys/firmware/devicetree/base/soc/mdio@37000000/switch@10/ports/port@0/rx-internal-delay-ps | hexdump -C

# 2. драйвер коммутатора встроен
zcat /proc/config.gz 2>/dev/null | grep QCA8K || echo "проверьте CONFIG_NET_DSA_QCA8K"

# 3. приём не стоит под нагрузкой
for i in 1 2 3 4 5; do
  cat /sys/class/net/wan/statistics/rx_packets
  sleep 20
done
```

Норма: `rx_packets` растёт на каждом шаге при `carrier=1`.

## 7. Если что-то не так

| Признак | Причина | Действие |
| --- | --- | --- |
| `ECC error -74`, UBI не поднимается | NAND записан из U-Boot без ECC; ядро 24.10.0 (`6.6.73`) это не читает | грузить initramfs 24.10.7 и ставить `sysupgrade` из Linux |
| `No space left` при сборке | мало места под `build_dir` | отдельный диск + `mount --bind` |
| Образ без веб-интерфейса | не установлены фиды | `feeds update -a && feeds install -a`, пересобрать |
| Собралось не то устройство | `defconfig` сбросил выбор | вернуть `CONFIG_TARGET_ipq806x_generic_DEVICE_xiaomi_mi-router-hd=y` |
| `Cannot install package …libustream…` | clash `/lib/libustream-ssl.so` | оставить `libustream-mbedtls` только |
| LAN-LED погасли, WAN пингуется | упал коммутатор после `unbind`/`bind` `qca8k` | передёрнуть питание; не повторять удалённо |
| Заморозка осталась | образ без патча | проверить §6: должно быть `0x7d0` |
| Консоль UART «молчит», связи нет | до баннера U-Boot пусто: SBL1–SBL3 в UART не выводят; вывод ядра при этом полный | не обрыв: ждать `U-Boot 2012.07`, провода не трогать |
| Клавиши в UART не работают | сток не принимает ввод, хотя `uart_en=1`, `boot_wait=on`, `bootdelay=3` в env | `(IPQ) #` — только когда загрузка ядра не удалась; `setenv uart_en` не нужен |

## 8. Сборка своими руками

```sh
sudo apt install build-essential git gawk flex bison libssl-dev libncurses-dev \
  rsync unzip wget file cpio subversion swig libelf-dev zstd device-tree-compiler ccache python3

git clone --depth 1 -b v24.10.7 https://github.com/immortalwrt/immortalwrt.git
cd immortalwrt
./scripts/feeds update -a && ./scripts/feeds install -a

# патч DTS: применить patches/0001 из корня дерева (patch -p1) либо поправить строку
#   target/linux/ipq806x/files-6.6/arch/arm/boot/dts/qcom/qcom-ipq8064-mi-router-hd.dts
cp <путь>/patches/0002-net-dsa-qca8k-mac-pwr-sel-rgmii1.patch target/linux/generic/pending-6.6/

echo 'CONFIG_TARGET_ipq806x=y' > .config
echo 'CONFIG_TARGET_ipq806x_generic=y' >> .config
echo 'CONFIG_TARGET_ipq806x_generic_DEVICE_xiaomi_mi-router-hd=y' >> .config
echo 'CONFIG_PACKAGE_luci=y' >> .config
echo 'CONFIG_PACKAGE_luci-ssl=y' >> .config
echo 'CONFIG_PACKAGE_luci-i18n-base-ru=y' >> .config
echo 'CONFIG_PACKAGE_luci-i18n-firewall-ru=y' >> .config
make defconfig
# defconfig сбросит устройство и выкинет скрытые i18n-пакеты — вернуть всё это
# после defconfig и больше его не вызывать:
sed -i 's/DEVICE_<первое_в_списке>/DEVICE_xiaomi_mi-router-hd/g' .config
grep -q 'luci-i18n-base-ru=y' .config || echo 'CONFIG_PACKAGE_luci-i18n-base-ru=y' >> .config
grep -q 'luci-i18n-firewall-ru=y' .config || echo 'CONFIG_PACKAGE_luci-i18n-firewall-ru=y' >> .config

make -j$(nproc) download     # качает все исходники (несколько сотен МБ)
make -j$(nproc)              # сборка
ls -lh bin/targets/ipq806x/generic/*sysupgrade.bin
```

Требуется ~25 ГБ диска и 4 ГБ ОЗУ (при меньшем объёме поможет swap).

## 9. Откат

- система грузится: `sysupgrade` на официальный образ — держите файл на флешке
  роутера, откат работает без интернета;
- сеть сломана: failsafe по кнопке reset → `192.168.1.1` → тот же `sysupgrade`;
- не грузится ядро: UART и U-Boot/TFTP (§5.6).

## 10. Результат проверки

- 45 минут непрерывной нагрузки на приём через WAN: `rx_packets` растёт без
  пауз, `carrier=1`, `speed=1000`, окон с нулевым приёмом — 0;
- до фикса заморозка наступала на 108–650-й секунде;
- суточный аптайм на момент публикации не подтверждён `[П]`.

## 11. Устройство и порты (схема)

Это **схема**, а не фотография: файлы чужих фото в репозиторий не кладём.
Фотографии корпуса и платы есть в базе FCC по ID `2AIMRMIWIFIR3D`
(`fccid.io/2AIMRMIWIFIR3D`) и на странице продукта Xiaomi.

```text
                      передняя панель
             ┌──────────────────────────────────┐
             │        ●  индикатор (3 цвета)    │
             └──────────────────────────────────┘

                       задняя панель
  ┌──────────────────────────────────────────────────────────┐
  │   ○      ▭       ▭       ▭       ▭       ▭        ⌾      │
  │  12 В   WAN    LAN1    LAN2    LAN3    USB 3.0   Reset   │
  └──────────────────────────────────────────────────────────┘
```

| Элемент | Что это |
| --- | --- |
| Питание | 12 В постоянного тока, 3 А, цилиндрический разъём |
| WAN | 1 порт 1 Гбит/с RJ-45 — сюда кабель от ONT/провайдера |
| LAN1–LAN3 | 3 порта 1 Гбит/с RJ-45 (в DSA это `lan1`–`lan3`; `lan4` отсутствует) |
| USB 3.0 | один порт |
| Reset | кнопка сброса (`KEY_RESTART` в DTS) |
| Power | вторая кнопка, подписана на корпусе как POWER; в OpenWrt работает как `KEY_POWER` (сон), не как питание |
| Индикатор | один индикатор на передней панели, три светодиода: красный, синий, жёлтый |
| Внутри | HDD 2,5″ на 1 ТБ, вентилятор, 4 площадки UART 3,3 В (115200 8N1) |

Платформа: IPQ8064 (2 ядра, 1,4 ГГц), 512 МБ ОЗУ, 256 МБ NAND, коммутатор
QCA8337 (7 портов, наружу выведены 4), Wi-Fi QCA9980 (2,4 ГГц) + QCA9984
(5 ГГц), оба 4×4. Источник характеристик: WikiDevi, `Xiaomi MiWiFi HD (R3D)`
(CC BY-SA 3.0); кнопки, светодиоды и порты сверены с DTS платы
(`v24.10.7`, `qcom-ipq8064-mi-router-hd.dts`).

## Лицензия и что мы не распространяем

- Патчи и скрипты — **GPL-2.0** (как ядро Linux и OpenWrt/ImmortalWrt).
- Образы — сборка ImmortalWrt (GPL-2.0). Полный исходник доступен: тег
  `v24.10.7` upstream + патчи из этого репозитория + `build.sh`.
- Заводские образы Xiaomi **не** распространяются; чужих конфигов, паролей
  и MAC-адресов в образах нет.
- Прошивка ставится на ваше устройство и на ваш риск.

## Отказ от гарантий

Сторонняя прошивка, выполняется на ваш риск. Перед записью сделайте дамп
NAND. Авторы не отвечают за кирпич, потерю данных и последствия для
провайдерского подключения.
