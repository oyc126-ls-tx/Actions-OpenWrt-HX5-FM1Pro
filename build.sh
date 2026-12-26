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
PATCH_SHA=be7b78fa32415a12530229565da06506326e5eeb
if [ -d "$OUT" ] && [ -n "$(find "$OUT" -mindepth 1 -maxdepth 1 -print -quit)" ]; then
  echo "Refusing to reuse non-empty directory: $OUT" >&2; exit 1
fi
mkdir -p -- "$OUT"
SRC="$OUT/immortalwrt-wen"
# Fetch and checkout the exact pinned commit directly (not the moving default
# branch tip). Upstream pushed a new HX5 DTS revision during run #20, which made
# `git clone --depth 1` fail the PATCH_SHA guard. Pinned SHA is now be7b78fa
# (upstream OEM GPIO/LED/BOSA DTS + caldata/PCIe/SPI-NAND hardening), verified
# with a cold boot with fiber on 192.168.1.1 reaching O5.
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

# --- Verify upstream OEM GPIO/LED/BOSA DTS (be7b78fa) ------------------------
# Upstream be7b78fa restored the HX5-FM1Pro OEM GPIOs: Wi-Fi 3.3V/1.0V on
# gpio0 54/48, LAN1/WPS/WLAN/POWER/USB LEDs on gpio0 37/38/47/50/65, BOSA
# pon-power=gpio0 3, bob-en=gpio0 53, reset=gpio0 52, and Ethernet
# phy-reset=gpio0 36. Cold boot with fiber verified on 192.168.1.1 reaching O5.
DTS=target/linux/zx279132/dts/zx279132-hx5-fm1pro.dts
XPONSRC=package/kernel/zx279132-xpon/src
[ -f "$DTS" ] || { echo "HX5-FM1Pro DTS missing; refusing to build." >&2; exit 1; }
[ -f "$XPONSRC/zx279132-bosa.c" ] || { echo "zx279132-xpon source missing; refusing to build." >&2; exit 1; }
grep -q 'wifi-3v3-gpios = <&gpio0 54 GPIO_ACTIVE_HIGH>;' "$DTS" || { echo "Wi-Fi 3.3V GPIO missing upstream." >&2; exit 1; }
grep -q 'wifi-1v0-gpios = <&gpio0 48 GPIO_ACTIVE_HIGH>;' "$DTS" || { echo "Wi-Fi 1.0V GPIO missing upstream." >&2; exit 1; }
grep -q 'pon-power-gpios = <&gpio0 3 GPIO_ACTIVE_HIGH>;' "$DTS" || { echo "BOSA pon-power GPIO missing upstream." >&2; exit 1; }
grep -q 'bob-en-gpios = <&gpio0 53 GPIO_ACTIVE_HIGH>;' "$DTS" || { echo "BOSA bob-en GPIO missing upstream." >&2; exit 1; }
grep -q 'reset-gpios = <&gpio0 52 GPIO_ACTIVE_LOW>;' "$DTS" || { echo "BOSA reset GPIO missing upstream." >&2; exit 1; }
grep -q 'phy-reset-gpios = <&gpio0 36 GPIO_ACTIVE_LOW>;' "$DTS" || { echo "Ethernet phy-reset GPIO missing upstream." >&2; exit 1; }
python3 - "$DTS" <<'PY' || { echo "OEM LED GPIOs missing upstream." >&2; exit 1; }
import re, sys
s = open(sys.argv[1]).read()
for name, pin in (("led_lan1", 37), ("led_wps", 38), ("led_wlan", 47),
                  ("led_power", 50), ("led_usb", 65)):
    want = "gpios = <&gpio0 " + str(pin) + " GPIO_ACTIVE_LOW>;"
    if not re.search(name + ":[^}]*" + re.escape(want), s):
        sys.exit(1)
PY

# --- Fix PON registration/WAN LEDs staying dark after trigger re-bind --------
# zx279132-xpon-leds.c cached state and only emitted on change, while using
# led_trigger_register_simple() (no ->activate). Re-binding the LED (LuCI LED
# save, /etc/init.d/led restart) left brightness at 0 even when ONU was in O5.
if ! grep -q 'zx_xpon_led_activate' "$XPONSRC/zx279132-xpon-leds.c"; then
  patch -p1 --forward < "$HERE/patches/0500-hx5-fm1pro-pon-led-activate.patch"
fi
grep -q 'static int zx_xpon_led_activate(struct led_classdev \*led)' "$XPONSRC/zx279132-xpon-leds.c" || { echo "PON LED trigger activate patch was not applied." >&2; exit 1; }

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
# --- Patch ZMesh sync-local-wifi for wpad-basic compatibility ------------------
# The stock script unconditionally writes bss_transition and wnm_sleep_mode
# (even =0), which wpad-basic hostapd rejects, dropping both Wi-Fi APs. Only
# write 802.11k/v options when enabled; also accept passphrase_5g for 5G key.
SYNC_UC=package/zmesh-hx5/zmesh/files/sync-local-wifi.uc
[ -f "$SYNC_UC" ] || { echo "sync-local-wifi.uc missing." >&2; exit 1; }
python3 - "$SYNC_UC" <<'PY' || { echo "sync-local-wifi.uc patch failed." >&2; exit 1; }
import sys
p = sys.argv[1]
s = open(p, encoding="utf-8").read()
old_key5 = "t_key = (g.key_5g != null && length(trim('' + g.key_5g)) > 0) ? trim('' + g.key_5g) : key;"
new_key5 = "const k5g = (g.key_5g != null && length(trim('' + g.key_5g)) > 0) ? g.key_5g : (g.passphrase_5g || '');\n\t\t\tt_key = (length(trim('' + k5g)) > 0) ? trim('' + k5g) : key;"
old_roam = "set_if_diff(psec, 'ieee80211k', r11k);\n\t\tset_if_diff(psec, 'bss_transition', r11v);\n\t\tset_if_diff(psec, 'wnm_sleep_mode', r11v);"
new_roam = "if (r11k == '1') set_if_diff(psec, 'ieee80211k', '1'); else del_if_set(psec, 'ieee80211k');\n\t\tif (r11v == '1') set_if_diff(psec, 'bss_transition', '1'); else del_if_set(psec, 'bss_transition');\n\t\tif (r11v == '1') set_if_diff(psec, 'wnm_sleep_mode', '1'); else del_if_set(psec, 'wnm_sleep_mode');"
if old_key5 in s:
    s = s.replace(old_key5, new_key5, 1)
if old_roam in s:
    s = s.replace(old_roam, new_roam, 1)
open(p, "w", encoding="utf-8", newline="\n").write(s)
PY
grep -q "del_if_set(psec, 'bss_transition')" "$SYNC_UC" || { echo "sync-local-wifi 802.11k/v patch missing." >&2; exit 1; }

# --- Patch zmeshd init for cold-boot L2 bridge readiness ------------------------
# At S85 boot zmeshd can start before br-lan is UP, leaving l2_active=false with
# fallback AL-MAC 02:5a:4d:00:00:01 until manually restarted. Wait for the
# configured bridge to come UP before procd_open_instance, and rebind on lan ifup.
ZINIT=package/zmesh-hx5/zmesh/files/zmeshd.init
[ -f "$ZINIT" ] || { echo "zmeshd.init missing." >&2; exit 1; }
python3 - "$ZINIT" <<'PY' || { echo "zmeshd.init patch failed." >&2; exit 1; }
import sys
p = sys.argv[1]
s = open(p, encoding="utf-8").read()
old_start = "\tprocd_open_instance zmeshd\n"
new_start = (
    "\t# Wait up to 25s for LAN bridge to exist and be UP before L2 bind\n"
    "\tfor _zmesh_wait_i in $(seq 1 25); do\n"
    "\t\tip -o link show dev \"$bridge\" up >/dev/null 2>&1 && break\n"
    "\t\tsleep 1\n"
    "\tdone\n"
    "\n\tprocd_open_instance zmeshd\n"
)
if old_start in s and "_zmesh_wait_i" not in s:
    s = s.replace(old_start, new_start, 1)
old_tr = "service_triggers() {\n\tprocd_add_reload_trigger \"zmesh\"\n}\n"
new_tr = (
    "service_triggers() {\n"
    "\tprocd_add_reload_trigger \"zmesh\"\n"
    "\tprocd_add_interface_trigger \"interface.*\" lan /etc/init.d/zmeshd restart\n"
    "}\n"
)
if old_tr in s and "procd_add_interface_trigger" not in s:
    s = s.replace(old_tr, new_tr, 1)
open(p, "w", encoding="utf-8", newline="\n").write(s)
PY
grep -q "_zmesh_wait_i" "$ZINIT" || { echo "zmeshd.init bridge wait patch missing." >&2; exit 1; }
grep -q "procd_add_interface_trigger" "$ZINIT" || { echo "zmeshd.init interface trigger missing." >&2; exit 1; }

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
