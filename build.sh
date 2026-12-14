#!/bin/sh
# Сборка ImmortalWrt 24.10.7 для Xiaomi Mi Router HD (R3D) с фиксом заморозки
# приёма WAN. Запускать из каталога этого репозитория:
#
#   ./build.sh            # дерево в $HOME/r3d-build
#   WORK=/data/r3d ./build.sh
#
# Требуется: Linux (Ubuntu/Debian), ~25 ГБ диска, 4 ГБ ОЗУ (лучше +swap).
set -eu

REF=${REF:-v24.10.7}
WORK=${WORK:-$HOME/r3d-build}
HERE=$(cd "$(dirname "$0")" && pwd)

DEVICE=xiaomi_mi-router-hd
DTS=target/linux/ipq806x/files-6.6/arch/arm/boot/dts/qcom/qcom-ipq8064-mi-router-hd.dts
DRV_PATCH=target/linux/generic/pending-6.6/900-net-dsa-qca8k-r3d-mac-pwr-sel-rgmii1.patch

echo "== 1/6 зависимости (нужны права root, можно закомментировать)"
if command -v apt-get >/dev/null 2>&1; then
  sudo apt-get update -qq || true
  sudo apt-get install -y -qq build-essential git gawk flex bison libssl-dev \
    libncurses-dev rsync unzip wget file cpio subversion swig libelf-dev zstd \
    device-tree-compiler ccache python3 || true
fi

echo "== 2/6 исходники $REF -> $WORK"
mkdir -p "$WORK"; cd "$WORK"
[ -d immortalwrt/.git ] || git clone --depth 1 -b "$REF" \
  https://github.com/immortalwrt/immortalwrt.git immortalwrt
cd immortalwrt

echo "== 3/6 фиды (без них не будет LuCI)"
./scripts/feeds update -a
./scripts/feeds install -a

echo "== 4/6 патчи"
sed -i 's/rx-internal-delay-ps = <1000>;/rx-internal-delay-ps = <2000>;/' "$DTS"
grep -q 'rx-internal-delay-ps = <2000>;' "$DTS" || { echo "DTS patch failed"; exit 1; }
cp "$HERE/patches/0002-net-dsa-qca8k-mac-pwr-sel-rgmii1.patch" "$DRV_PATCH"
echo "   DTS: $(grep -n 'rx-internal-delay-ps' "$DTS" | tr '\n' ' ')"
echo "   driver: $DRV_PATCH"

echo "== 5/6 конфигурация"
{
  echo "CONFIG_TARGET_ipq806x=y"
  echo "CONFIG_TARGET_ipq806x_generic=y"
  echo "CONFIG_TARGET_ipq806x_generic_DEVICE_${DEVICE}=y"
  echo "CONFIG_PACKAGE_luci=y"
  echo "CONFIG_PACKAGE_luci-ssl=y"
} > .config
make defconfig >/dev/null

# defconfig сбрасывает устройство на первое в subtarget — вернуть своё
sed -i -E "s/^CONFIG_TARGET_ipq806x_generic_DEVICE_[a-z0-9_]+=y/CONFIG_TARGET_ipq806x_generic_DEVICE_${DEVICE}=y/" .config
sed -i -E "s/^CONFIG_TARGET_PROFILE=.*/CONFIG_TARGET_PROFILE=\"DEVICE_${DEVICE}\"/" .config
# i18n-пакеты скрытые (HIDDEN:=1) — defconfig их выбрасывает, добавляем после
grep -q '^CONFIG_PACKAGE_luci-i18n-base-ru=y' .config || echo 'CONFIG_PACKAGE_luci-i18n-base-ru=y' >> .config
grep -q '^CONFIG_PACKAGE_luci-i18n-firewall-ru=y' .config || echo 'CONFIG_PACKAGE_luci-i18n-firewall-ru=y' >> .config
grep -q "^CONFIG_TARGET_ipq806x_generic_DEVICE_${DEVICE}=y" .config || { echo "device selection failed"; exit 1; }
grep -q '^CONFIG_PACKAGE_luci=y' .config || { echo "luci selection failed"; exit 1; }

echo "== 6/6 загрузка и сборка"
make -j"$(nproc)" download
make -j"$(nproc)"

echo
echo "== готово:"
ls -lh bin/targets/ipq806x/generic/*sysupgrade.bin bin/targets/ipq806x/generic/*initramfs-uImage
sha256sum bin/targets/ipq806x/generic/*sysupgrade.bin bin/targets/ipq806x/generic/*initramfs-uImage
