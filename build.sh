# SPDX-License-Identifier: MIT
# Host: Debian/Ubuntu ARM64 or x86-64 with at least 40 GiB free and case-sensitive FS.
# Usage: bash hx5-fm1pro/build.sh /path/to/hx5-fm1pro-build
# Optional: PONWRT_REPO=https://github.com/your-account/immortalwrt-wen.git bash hx5-fm1pro/build.sh ...
# Scope: local build only. No dependency installation or router access.
set -eu
[ "$#" -eq 1 ] || { echo "Usage: $0 <empty build directory>" >&2; exit 2; }
[ "$(id -u)" -ne 0 ] || { echo "Build as a non-root user; this script never needs host-root privileges." >&2; exit 1; }
HERE="$(cd -- "$(dirname -- "$0")" && pwd)"
OUT="$(realpath -m -- "$1")"
case "$(stat -f -c %T -- "$OUT")" in ntfs*|vfat*|exfat*) echo "Use a native, case-sensitive Linux filesystem, not a Windows mount." >&2; exit 1;; esac
REPO="${PONWRT_REPO:-https://github.com/czghzh/immortalwrt-wen.git}"
PATCH_SHA=2cc2f5bcb62a09cc2553fb7e6179e06aabec0bbc
if [ -d "$OUT" ] && [ -n "$(find "$OUT" -mindepth 1 -maxdepth 1 -print -quit)" ]; then
  echo "Refusing to reuse non-empty directory: $OUT" >&2; exit 1
fi
mkdir -p -- "$OUT"
SRC="$OUT/immortalwrt-wen"
# Fetch and checkout the exact pinned commit directly (not the moving default
# branch tip). Upstream pushed a new HX5 DTS revision during run #20, which made
# `git clone --depth 1` fail the PATCH_SHA guard. Pinned SHA remains 2cc2f5b so
# our DTS GPIO/LED/APD patch stack stays on the reviewed base.
if [ ! -d "$SRC" ]; then
  mkdir -p -- "$SRC"
  git -C "$SRC" init -q
  git -C "$SRC" remote add origin "$REPO"
fi
if [ "$REPO" = "https://github.com/czghzh/immortalwrt-wen.git" ]; then
  if [ "$(git -C "$SRC" rev-parse HEAD 2>/dev/null || true)" != "$PATCH_SHA" ]; then
    git -C "$SRC" fetch -q --depth 1 origin "$PATCH_SHA"
    git -C "$SRC" checkout -q --detach --force FETCH_HEAD
  fi
  [ "$(git -C "$SRC" rev-parse HEAD)" = "$PATCH_SHA" ] || { echo "Pinned revision checkout failed." >&2; exit 1; }
fi
if [ -z "${PONWRT_REPO:-}" ] && ! grep -q '^define Device/zte_hx5-fm1pro$' "$SRC/target/linux/zx279132/image/generic.mk"; then
  echo "This source is missing the HX5-FM1Pro profile; stop." >&2; exit 1
fi
cd -- "$SRC"

# --- Optional external cache (dl/ + ccache) ----------------------------------
# GitHub Actions restores these outside $OUT so the empty-directory guard above
# stays intact; symlink them into the source tree so downloads and ccache hit.
if [ -n "${HX5_CACHE_DIR:-}" ] && [ -d "$HX5_CACHE_DIR" ]; then
  mkdir -p -- "$HX5_CACHE_DIR/dl" "$HX5_CACHE_DIR/ccache"
  [ -e "$SRC/dl" ] || ln -s -- "$HX5_CACHE_DIR/dl" "$SRC/dl"
  [ -e "$SRC/.ccache" ] || ln -s -- "$HX5_CACHE_DIR/ccache" "$SRC/.ccache"
fi

# --- Fix MT7916 PCIe power GPIOs ---------------------------------------------
# Without wifi-3v3-gpios (gpio0 54) and with wifi-1v0 on gpio0 37, the upstream
# DTS never powers the Wi-Fi chip: no /sys/class/ieee80211 radio, no wireless
# page in LuCI. Verified against the working WIFI-FIXED firmware DTB.
DTS=target/linux/zx279132/dts/zx279132-hx5-fm1pro.dts
[ -f "$DTS" ] || { echo "HX5-FM1Pro DTS missing; refusing to build." >&2; exit 1; }
if grep -q 'wifi-1v0-gpios = <&gpio0 37 GPIO_ACTIVE_HIGH>;' "$DTS"; then
  patch -p1 --forward < "$HERE/patches/0100-hx5-fm1pro-wifi-power.patch"
fi
grep -q 'wifi-3v3-gpios = <&gpio0 54 GPIO_ACTIVE_HIGH>;' "$DTS" || { echo "Wi-Fi 3.3V GPIO patch was not applied." >&2; exit 1; }
grep -q 'wifi-1v0-gpios = <&gpio0 48 GPIO_ACTIVE_HIGH>;' "$DTS" || { echo "Wi-Fi 1.0V GPIO patch was not applied." >&2; exit 1; }

# --- Enable PON APD bias supply on HX5-FM1Pro (gpio0.3) ----------------------
# Upstream HX5 DTS has no xgpon-apd-gpios (PON_POWER_ON = gpio0.3), so the
# GN28L95 APD never gets bias: A2 0x6e RX_LOS stays 1, rx_pwr_raw is 0,
# optical_signal stays false and the driver parks in wait-optical-signal
# (red LOS LED forever, no TX, no registration). Patch the DTS and the
# BOSA/xPON drivers; the driver raises gpio0.3 lazily after 3 s of LOS,
# matching ZWRT's approach (an early gpio-hog hangs cold boot with fiber).
XPONSRC=package/kernel/zx279132-xpon/src
[ -f "$XPONSRC/zx279132-bosa.c" ] || { echo "zx279132-xpon source missing; refusing to build." >&2; exit 1; }
if ! grep -q 'xgpon-apd-gpios = <&gpio0 3 GPIO_ACTIVE_HIGH>;' "$DTS"; then
  patch -p1 --forward < "$HERE/patches/0300-hx5-fm1pro-pon-apd-power.patch"
fi
grep -q 'xgpon-apd-gpios = <&gpio0 3 GPIO_ACTIVE_HIGH>;' "$DTS" || { echo "PON APD GPIO DTS patch was not applied." >&2; exit 1; }
# LAN1 (2.5G RTL8221B) LED is gpio0 37 on HX5-FM1Pro, same as G7615 CMCC;
# the upstream HX5 DTS used gpio0 68 (LAN2's line) so LAN1 LED never lit.
python3 - "$DTS" <<'PY' || { echo "LAN1 LED GPIO patch was not applied." >&2; exit 1; }
import re, sys
s = open(sys.argv[1]).read()
m = re.search(r"led_lan1:\s*led-lan1\s*\{[^}]*\}", s)
sys.exit(0 if m and "gpios = <&gpio0 37 GPIO_ACTIVE_LOW>;" in m.group(0) else 1)
PY
grep -q 'devm_gpiod_get_optional(dev, "xgpon-apd"' "$XPONSRC/zx279132-bosa.c" || { echo "PON APD GPIO driver patch was not applied." >&2; exit 1; }
grep -q 'zx_bosa_set_apd_power(xpon->bosa, true)' "$XPONSRC/zx279132-xpon-main.c" || { echo "PON APD lazy power-up patch was not applied." >&2; exit 1; }

# --- Fix PON registration/WAN LEDs staying dark after trigger re-bind --------
# zx279132-xpon-leds.c cached state and only emitted on change, while using
# led_trigger_register_simple() (no ->activate). Re-binding the LED (LuCI LED
# save, /etc/init.d/led restart) left brightness at 0 even when ONU was in O5.
if ! grep -q 'zx_xpon_led_activate' "$XPONSRC/zx279132-xpon-leds.c"; then
  patch -p1 --forward < "$HERE/patches/0500-hx5-fm1pro-pon-led-activate.patch"
fi
grep -q 'static int zx_xpon_led_activate(struct led_classdev \*led)' "$XPONSRC/zx279132-xpon-leds.c" || { echo "PON LED trigger activate patch was not applied." >&2; exit 1; }

# --- Fix WLAN / WPS / USB front-panel LED GPIOs -----------------------------
# Upstream HX5 DTS miswires led_wlan (38 = WPS line), led_usb (0, unused) and
# led_wps (27, unused). Verified against the OEM ZWRT DTB and by pulling the
# candidate pins low on hardware: wlan=gpio0 47, usb=gpio0 65, wps=gpio0 38.
if ! grep -q 'gpios = <&gpio0 47 GPIO_ACTIVE_LOW>;' "$DTS"; then
  patch -p1 --forward < "$HERE/patches/0400-hx5-fm1pro-led-gpios.patch"
fi
python3 - "$DTS" <<'PY' || { echo "LED GPIO patch was not applied." >&2; exit 1; }
import re, sys
s = open(sys.argv[1]).read()
for name, pin in (("led_wlan", 47), ("led_usb", 65), ("led_wps", 38)):
    m = re.search(r"%s:\s*led-[a-z]+\s*\{[^}]*\}" % name, s)
    sys.exit(1) if not (m and "gpios = <&gpio0 %d GPIO_ACTIVE_LOW>;" % pin in m.group(0)) else None
PY

# --- Extra feeds --------------------------------------------------------------
# feeds.conf (if present) overrides feeds.conf.default entirely, so start from
# a copy. Pin MaoFan to a reviewed commit instead of a moving branch.
if [ ! -f feeds.conf ]; then
  cp feeds.conf.default feeds.conf
fi
MAOFAN_SHA=b462e42bf99ee4f79a8592eab0c0f06af734decb
if ! grep -q '^src-git maofan ' feeds.conf; then
  printf '%s\n' "src-git maofan https://github.com/huladabang/luci-theme-maofan.git^$MAOFAN_SHA" >> feeds.conf
fi
./scripts/feeds update -a
./scripts/feeds install -a

# --- Pin Samba to the requested 4.22.7 --------------------------------------
# immortalwrt/packages master ships 4.24.5; 4.22.7 is the requested version.
# upstream tarball sha256 verified locally; all 13 feed patches dry-run clean.
SMBMK=feeds/packages/net/samba4/Makefile
[ -f "$SMBMK" ] || { echo "samba4 feed Makefile missing." >&2; exit 1; }
sed -i -e 's/^PKG_VERSION:=.*/PKG_VERSION:=4.22.7/' \
       -e 's/^PKG_HASH:=.*/PKG_HASH:=12195811d4542f661536e9055b44d58c53020412beafaae205e227bf72f6a497/' "$SMBMK"
grep -q '^PKG_VERSION:=4.22.7$' "$SMBMK" || { echo "Samba version pin failed." >&2; exit 1; }
# RUN #4 failed here: bundled cmocka redefines uintptr_t as "unsigned int" on
# musl/aarch64, conflicting with the toolchain's "unsigned long". Add a feed
# patch (applied last by OpenWrt's patch-kernel.sh) that defers to <stdint.h>.
SMBPATCHDIR=feeds/packages/net/samba4/patches
[ -d "$SMBPATCHDIR" ] || { echo "samba4 feed patches directory missing." >&2; exit 1; }
cp -- "$HERE/patches/0200-samba4-cmocka-uintptr.patch" "$SMBPATCHDIR/999-cmocka-uintptr_t.patch"
grep -q 'UINTPTR_MAX' "$SMBPATCHDIR/999-cmocka-uintptr_t.patch" || { echo "cmocka fix not installed." >&2; exit 1; }

# --- ZMesh / XxEasyMesh native source packages -------------------------------
# Build xxxpush/xxmesh (zmeshd + luci-app-zmesh with xxeasymesh H3C/Realtek module
# and zh-cn l10n) and xxxpush/xxmesh-agent from pinned commits into package/ so
# they are compiled natively and signed with this build's own key, replacing the
# former 14 unsigned prebuilt ZWRT snapshot APKs in files/usr/share/zmesh-pkgs.
XZM_REPO=https://github.com/xxxpush/xxmesh.git
XZM_SHA=28465e640a1cb16a3d420ba36717b3588cd6be2e
XZMA_REPO=https://github.com/xxxpush/xxmesh-agent.git
XZMA_SHA=c28b8aa9c929a401bcf601a1bfad7a1b29044ba6
fetch_pinned() { # <repo> <sha> <dir>
  rm -rf -- "$3"
  mkdir -p -- "$3"
  git -C "$3" init -q
  git -C "$3" remote add origin "$1"
  git -C "$3" fetch -q --depth 1 origin "$2"
  git -C "$3" checkout -q --detach --force FETCH_HEAD
}
fetch_pinned "$XZM_REPO" "$XZM_SHA" "$OUT/zxmesh-src"
fetch_pinned "$XZMA_REPO" "$XZMA_SHA" "$OUT/zxmesh-agent-src"
rm -rf -- package/zmesh-hx5
mkdir -p -- package/zmesh-hx5
cp -a -- "$OUT/zxmesh-src/zmesh" package/zmesh-hx5/zmesh
cp -a -- "$OUT/zxmesh-src/luci-app-zmesh" package/zmesh-hx5/luci-app-zmesh
cp -a -- "$OUT/zxmesh-agent-src/zmesh-agent" package/zmesh-hx5/zmesh-agent
for m in zmesh luci-app-zmesh zmesh-agent; do
  [ -f "package/zmesh-hx5/$m/Makefile" ] || { echo "ZMesh package Makefile missing: $m" >&2; exit 1; }
done

# Preserve upstream packages and calibration support; merge only our extra options.
cat > .config <<'EOF'
CONFIG_TARGET_zx279132=y
CONFIG_TARGET_zx279132_generic=y
CONFIG_TARGET_zx279132_generic_DEVICE_zte_hx5-fm1pro=y
EOF
make defconfig
cat .config "$HERE/custom.fragment" > .config.next
mv .config.next .config
make defconfig
grep -q '^CONFIG_TARGET_zx279132_generic_DEVICE_zte_hx5-fm1pro=y$' .config || { echo "Wrong selected profile." >&2; exit 1; }
grep -q '^CONFIG_VERSION_DIST="immortalwrt-Hyfy"$' .config || { echo "Firmware name was not applied; check CONFIG_IMAGEOPT/CONFIG_VERSIONOPT." >&2; exit 1; }
grep -q '^CONFIG_PACKAGE_luci-app-pon=y$' .config || { echo "PON UI unavailable; do not make a flashable build." >&2; exit 1; }
grep -q '^CONFIG_PACKAGE_kmod-mt7916-firmware=y$' .config || { echo "Wi-Fi calibration/firmware package unavailable." >&2; exit 1; }
grep -q '^CONFIG_PACKAGE_tcpdump=y$' .config || { echo "Custom tools not selected; stopping." >&2; exit 1; }
grep -q '^CONFIG_USE_RUST_TOOLCHAIN=y$' .config || { echo "Rust toolchain not enabled; airoha-pon-daemons will fail without cargo." >&2; exit 1; }
grep -q '^CONFIG_PACKAGE_luci-app-passwall=y$' .config || { echo "PassWall missing; check the luci feed." >&2; exit 1; }
grep -q '^CONFIG_PACKAGE_samba4-server=y$' .config || { echo "samba4-server missing; check the packages feed." >&2; exit 1; }
grep -q '^CONFIG_PACKAGE_luci-theme-maofan=y$' .config || { echo "MaoFan theme missing; check the maofan feed." >&2; exit 1; }
grep -q '^CONFIG_PACKAGE_wpad-basic-mbedtls=y$' .config || { echo "WPA supplicant missing; Wi-Fi cannot be enabled." >&2; exit 1; }
grep -q '^CONFIG_PACKAGE_kmod-dummy=y$' .config || { echo "kmod-dummy missing; check the linux kernel modules feed." >&2; exit 1; }
grep -q '^CONFIG_PACKAGE_zmeshd=y$' .config || { echo "zmeshd missing from package selection." >&2; exit 1; }
grep -q '^CONFIG_PACKAGE_luci-app-zmesh=y$' .config || { echo "luci-app-zmesh missing from package selection." >&2; exit 1; }
grep -q '^CONFIG_PACKAGE_luci-i18n-zmesh-zh-cn=y$' .config || { echo "luci-i18n-zmesh-zh-cn missing from package selection." >&2; exit 1; }
grep -q '^CONFIG_PACKAGE_zmesh-agent=y$' .config || { echo "zmesh-agent missing from package selection." >&2; exit 1; }
grep -q '^CONFIG_ZMESH_BUILD_FULL=y$' .config || { echo "CONFIG_ZMESH_BUILD_FULL not enabled." >&2; exit 1; }
if [ "$(stat -c %d -- "$HERE")" -eq "$(stat -c %d -- "$OUT")" ] && [ ! -e files ] && [ ! -L files ]; then
  cp -a -- "$HERE/files" files
else
  # Separate filesystem or prior local override: keep existing destination contents.
  mkdir -p -- files
  tar -C "$HERE" -cf - files | tar -C "$SRC" -k -xf -
fi
# Files pushed through the GitHub contents API lose their executable bit.
for s in files/etc/uci-defaults/99-hx5-cn-defaults \
         files/etc/hotplug.d/ieee80211/20-hyfy-wifi \
         files/etc/init.d/usb3-retrain \
         files/etc/hotplug.d/usb/50-usbled-retrigger \
         files/sbin/hyfy-wifi-defaults \
         files/usr/bin/usb3-retrain; do
  [ -f "$s" ] || { echo "Overlay script missing: $s" >&2; exit 1; }
  chmod 0755 "$s"
done
grep -q 'hx5_usb_swap' files/usr/share/maofan/snapshot.uc || {
  echo "MaoFan USB card order fix missing." >&2; exit 1;
}
# Keep the validated settings available for resuming make after a download failure.
if ! make download -j"$(nproc)" V=s </dev/null; then
  echo "Parallel download failed; retrying single-threaded..." >&2
  make download -j1 V=s </dev/null
fi
if ! make -j"$(nproc)" V=s; then
  echo "Parallel build failed; retrying single-threaded to show the real error..." >&2
  make -j1 V=s
fi
# Confirm the MaoFan USB card order fix actually landed in the assembled rootfs
# (files/ must override the file shipped by maofan-data).
for root_snap in "$SRC"/build_dir/target-*/root-*/usr/share/maofan/snapshot.uc; do
  [ -f "$root_snap" ] || continue
  grep -q 'hx5_usb_swap' "$root_snap" || {
    echo "Assembled rootfs has unpatched maofan snapshot.uc: $root_snap" >&2; exit 1;
  }
  found_root_snap=1
done
[ "${found_root_snap:-0}" = "1" ] || { echo "Assembled rootfs snapshot.uc not found." >&2; exit 1; }

ART="$SRC/bin/targets/zx279132/generic"
# OpenWrt lowercases VERSION_DIST in filenames; expose the requested "immortalwrt-Hyfy" casing.
if [ -d "$ART" ]; then
  for f in "$ART"/immortalwrt-hyfy-*; do
    [ -e "$f" ] || continue
    mv -- "$f" "$ART/immortalwrt-Hyfy-${f##*/immortalwrt-hyfy-}"
  done
  if [ -f "$ART/profiles.json" ]; then
    sed -i 's/immortalwrt-hyfy-/immortalwrt-Hyfy-/g' "$ART/profiles.json"
  fi
  rm -f "$ART/sha256sums"
  (cd "$ART" && find . -maxdepth 1 -type f ! -name sha256sums -printf '%P\0' | LC_ALL=C sort -z | xargs -0 sha256sum > sha256sums)
fi
ls "$ART"/immortalwrt-Hyfy-*zte_hx5-fm1pro* >/dev/null 2>&1 || { echo "No HX5-FM1Pro image with the expected name was produced." >&2; exit 1; }
find "$ART" -maxdepth 1 -type f \( -name 'immortalwrt-Hyfy-*' -o -name 'sha256sums' \) -print
