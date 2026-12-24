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
if [ ! -d "$SRC" ]; then
  git clone --depth 1 "$REPO" "$SRC"
fi
if [ "$REPO" = "https://github.com/czghzh/immortalwrt-wen.git" ] && [ "$(git -C "$SRC" rev-parse HEAD)" != "$PATCH_SHA" ]; then
  echo "Pinned revision changed. Review the revised device and build docs, then update PATCH_SHA." >&2; exit 1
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

# Samba and PassWall were intentionally cut (user request: faster build). The
# Samba 4.22.7 pin and cmocka patch from RUN #4/#5 are removed with them; the
# patches stay in patches/ as reference for a future re-add.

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
if grep -qE '^CONFIG_PACKAGE_(luci-app-passwall|samba4-server|samba4)=y$' .config; then
  echo "Samba or PassWall was pulled in despite being cut; refusing slow build." >&2; exit 1
fi
grep -q '^CONFIG_PACKAGE_luci-theme-maofan=y$' .config || { echo "MaoFan theme missing; check the maofan feed." >&2; exit 1; }
grep -q '^CONFIG_PACKAGE_wpad-basic-mbedtls=y$' .config || { echo "WPA supplicant missing; Wi-Fi cannot be enabled." >&2; exit 1; }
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
         files/sbin/hyfy-wifi-defaults; do
  [ -f "$s" ] || { echo "Overlay script missing: $s" >&2; exit 1; }
  chmod 0755 "$s"
done
# Keep the validated settings available for resuming make after a download failure.
if ! make download -j"$(nproc)" V=s </dev/null; then
  echo "Parallel download failed; retrying single-threaded..." >&2
  make download -j1 V=s </dev/null
fi
if ! make -j"$(nproc)" V=s; then
  echo "Parallel build failed; retrying single-threaded to show the real error..." >&2
  make -j1 V=s
fi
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
