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
./scripts/feeds update -a
./scripts/feeds install -a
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
if [ "$(stat -c %d -- "$HERE")" -eq "$(stat -c %d -- "$OUT")" ] && [ ! -e files ] && [ ! -L files ]; then
  cp -a -- "$HERE/files" files
else
  # Separate filesystem or prior local override: keep existing destination contents.
  mkdir -p -- files
  tar -C "$HERE" -cf - files | tar -C "$SRC" -k -xf -
fi
chmod 0755 files/etc/uci-defaults/99-hx5-cn-defaults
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
