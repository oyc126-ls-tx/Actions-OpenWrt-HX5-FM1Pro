# SPDX-License-Identifier: MIT
# Host: Debian/Ubuntu ARM64 or x86-64 with at least 40 GiB free and case-sensitive FS.
# Usage: bash build-g7615av5.sh /path/to/g7615av5-build
# Scope: local/CI build only. No dependency installation or router access.
set -eu
[ "$#" -eq 1 ] || { echo "Usage: $0 <empty build directory>" >&2; exit 2; }
[ "$(id -u)" -ne 0 ] || { echo "Build as a non-root user; this script never needs host-root privileges." >&2; exit 1; }
HERE="$(cd -- "$(dirname -- "$0")" && pwd)"
OUT="$(realpath -m -- "$1")"
case "$(stat -f -c %T -- "$OUT")" in ntfs*|vfat*|exfat*) echo "Use a native, case-sensitive Linux filesystem, not a Windows mount." >&2; exit 1;; esac
REPO="${ZWRT_REPO:-https://github.com/fxfall/ZWRT.git}"
# ZWRT next as of 2026-12-26. Pin the exact commit so the G7615AV5 DTS and
# package tree do not move under a queued CI build.
PATCH_SHA="${ZWRT_SHA:-13e8d55d50388b74bf5a157f895ece84c8462698}"
if [ -d "$OUT" ] && [ -n "$(find "$OUT" -mindepth 1 -maxdepth 1 -print -quit)" ]; then
  echo "Refusing to reuse non-empty directory: $OUT" >&2; exit 1
fi
mkdir -p -- "$OUT"
SRC="$OUT/ZWRT"
mkdir -p -- "$SRC"
git -C "$SRC" init -q
git -C "$SRC" remote add origin "$REPO"
git -C "$SRC" fetch -q --depth 1 origin "$PATCH_SHA"
git -C "$SRC" checkout -q --detach --force FETCH_HEAD
[ "$(git -C "$SRC" rev-parse HEAD)" = "$PATCH_SHA" ] || { echo "Pinned ZWRT revision checkout failed." >&2; exit 1; }
cd -- "$SRC"

# --- Optional external cache (dl/ + ccache) ----------------------------------
if [ -n "${G7615_CACHE_DIR:-}" ] && [ -d "$G7615_CACHE_DIR" ]; then
  mkdir -p -- "$G7615_CACHE_DIR/dl" "$G7615_CACHE_DIR/ccache"
  [ -e "$SRC/dl" ] || ln -s -- "$G7615_CACHE_DIR/dl" "$SRC/dl"
  [ -e "$SRC/.ccache" ] || ln -s -- "$G7615_CACHE_DIR/ccache" "$SRC/.ccache"
fi

# --- G7615AV5 DTS: BootWeb layout + vhu231 hardware fixes --------------------
# The DTS starts from the pinned ZWRT G7615AV5 tree (verified hardware), adds
# the vhu231/ZWRT-Mod fixes (CPU OPP/boost-off, Wi-Fi supply GPIO hogs, 5G
# antenna switch), and labels the OEM kernel1 slot "oem-kernel" read-only so
# Linux never writes a bare FIT there. BootWeb boots ubi0:kernel and online
# sysupgrade uses platform.sh's pure-UBI branch.
DTS=target/linux/zte/files/arch/arm64/boot/dts/zte/zx279133-zte-g7615av5.dts
[ -f "$DTS" ] || { echo "G7615AV5 DTS missing; refusing to build." >&2; exit 1; }
cp -- "$HERE/g7615av5/files/dts/zx279133-zte-g7615av5.dts" "$DTS"
grep -q 'label = "oem-kernel";' "$DTS" || { echo "BootWeb DTS oem-kernel label missing." >&2; exit 1; }
if grep -q 'label = "kernel";' "$DTS"; then
  echo "DTS still exposes a raw kernel MTD; BootWeb sysupgrade would write the wrong target." >&2; exit 1
fi
python3 - "$DTS" <<'PY' || { echo "DTS hardware/BootWeb assertions failed." >&2; exit 1; }
import sys
s = open(sys.argv[1], encoding="utf-8").read()
checks = [
    ('middle read-only', 'partition@1100000 {\n\t\t\t\tlabel = "middle";\n\t\t\t\treg = <0x01100000 0x00600000>;\n\t\t\t\tread-only;'),
    ('CPU OPP 1400 removal', '/delete-node/ opp-1400000000;'),
    ('Wi-Fi 3.3V hog', 'line-name = "wifi-3v3";'),
    ('Wi-Fi 1.8V hog', 'line-name = "wifi-1v8";'),
    ('Wi-Fi 1V hog', 'line-name = "wifi-1v";'),
    ('5G antenna switch hog', 'line-name = "ant-sw-5g";'),
    ('ZX279201 gpio init', 'zte,gpio-init = <0x00030003 0x00000000>;'),
    ('BootWeb UBI partition', 'compatible = "linux,ubi";\n\t\t\t\tlabel = "ubi";'),
]
for name, needle in checks:
    if needle not in s:
        sys.exit(f"missing DTS feature: {name}")
PY

# --- ZMesh: WiFi 802.11k/v fix + cold-boot L2 readiness ----------------------
# Same two fixes validated on HX5-FM1Pro (#24/#25). ZWRT's zmesh is a newer
# tree, so patch by exact source anchors and fail loudly if upstream moved.
SYNC_UC=package/fxfall/zmesh/zmesh/files/sync-local-wifi.uc
ZINIT=package/fxfall/zmesh/zmesh/files/zmeshd.init
[ -f "$SYNC_UC" ] && [ -f "$ZINIT" ] || { echo "ZWRT zmesh sources missing." >&2; exit 1; }
python3 - "$SYNC_UC" "$ZINIT" <<'PY' || { echo "ZMesh patch failed." >&2; exit 1; }
import re, sys
p, z = sys.argv[1], sys.argv[2]

s = open(p, encoding="utf-8").read()
old = ("\t\tset_if_diff(psec, 'ieee80211k', r11k);\n"
       "\t\tset_if_diff(psec, 'bss_transition', r11v);\n"
       "\t\tset_if_diff(psec, 'wnm_sleep_mode', r11v);")
new = ("\t\tif (r11k == '1') set_if_diff(psec, 'ieee80211k', '1'); else del_if_set(psec, 'ieee80211k');\n"
       "\t\tif (r11v == '1') set_if_diff(psec, 'bss_transition', '1'); else del_if_set(psec, 'bss_transition');\n"
       "\t\tif (r11v == '1') set_if_diff(psec, 'wnm_sleep_mode', '1'); else del_if_set(psec, 'wnm_sleep_mode');")
if old in s:
    s = s.replace(old, new, 1)
elif "del_if_set(psec, 'bss_transition')" not in s:
    # Tolerate whitespace-only drift while keeping the exact three calls.
    pat = re.compile(r"([ \t]*)set_if_diff\(psec, 'ieee80211k', r11k\);\s*\n"
                     r"[ \t]*set_if_diff\(psec, 'bss_transition', r11v\);\s*\n"
                     r"[ \t]*set_if_diff\(psec, 'wnm_sleep_mode', r11v\);")
    m = pat.search(s)
    if not m:
        sys.exit("sync-local-wifi 802.11k/v anchor not found")
    ind = m.group(1)
    repl = (f"{ind}if (r11k == '1') set_if_diff(psec, 'ieee80211k', '1'); else del_if_set(psec, 'ieee80211k');\n"
            f"{ind}if (r11v == '1') set_if_diff(psec, 'bss_transition', '1'); else del_if_set(psec, 'bss_transition');\n"
            f"{ind}if (r11v == '1') set_if_diff(psec, 'wnm_sleep_mode', '1'); else del_if_set(psec, 'wnm_sleep_mode');")
    s = s[:m.start()] + repl + s[m.end():]
open(p, "w", encoding="utf-8", newline="\n").write(s)
if "del_if_set(psec, 'bss_transition')" not in s:
    sys.exit("802.11k/v patch did not land")

zsrc = open(z, encoding="utf-8").read()
if "_zmesh_wait_i" not in zsrc:
    anchor = '\techo full > "$MODE_FILE"\n\tprocd_open_instance zmeshd\n'
    if anchor not in zsrc:
        sys.exit("zmeshd.init start_service anchor not found")
    wait = ('\techo full > "$MODE_FILE"\n'
            '\n\t# Wait up to 25s for the LAN bridge to exist and be UP before L2 bind.\n'
            '\tfor _zmesh_wait_i in $(seq 1 25); do\n'
            '\t\tip -o link show dev "$bridge" up >/dev/null 2>&1 && break\n'
            '\t\tsleep 1\n'
            '\tdone\n'
            '\n\tprocd_open_instance zmeshd\n')
    zsrc = zsrc.replace(anchor, wait, 1)
if "procd_add_interface_trigger" not in zsrc:
    anchor = 'procd_add_reload_trigger "zmesh" "zte_fttr"'
    if anchor not in zsrc:
        sys.exit("zmeshd.init service_triggers anchor not found")
    zsrc = zsrc.replace(anchor, anchor + '\n\tprocd_add_interface_trigger "interface.*" lan /etc/init.d/zmeshd restart', 1)
open(z, "w", encoding="utf-8", newline="\n").write(zsrc)
if "_zmesh_wait_i" not in zsrc or "procd_add_interface_trigger" not in zsrc:
    sys.exit("zmeshd.init L2 patch did not land")
PY

# --- Extra feeds --------------------------------------------------------------
# feeds.conf (if present) overrides feeds.conf.default entirely, so start from
# a copy. MaoFan theme/dashboard, same pinned feed as the HX5-FM1Pro build.
if [ ! -f feeds.conf ]; then
  cp feeds.conf.default feeds.conf
fi
MAOFAN_SHA=b462e42bf99ee4f79a8592eab0c0f06af734decb
if ! grep -q '^src-git maofan ' feeds.conf; then
  printf '%s\n' "src-git maofan https://github.com/huladabang/luci-theme-maofan.git^$MAOFAN_SHA" >> feeds.conf
fi
./scripts/feeds update -a
./scripts/feeds install -a

# --- Samba 4.22.7 cmocka uintptr_t fix ---------------------------------------
# immortalwrt/packages at the pinned ZWRT SHA already ships samba4 4.22.7.
# Inject the same feed patch that let the HX5 build cross this waf/cmocka bug.
SMBMK=feeds/packages/net/samba4/Makefile
[ -f "$SMBMK" ] || { echo "samba4 feed Makefile missing." >&2; exit 1; }
grep -q '^PKG_VERSION:=4.22.7$' "$SMBMK" || { echo "samba4 feed is no longer 4.22.7; re-check the cmocka patch." >&2; exit 1; }
SMBPATCHDIR=feeds/packages/net/samba4/patches
[ -d "$SMBPATCHDIR" ] || { echo "samba4 feed patches directory missing." >&2; exit 1; }
cp -- "$HERE/g7615av5/patches/0200-samba4-cmocka-uintptr.patch" "$SMBPATCHDIR/999-cmocka-uintptr_t.patch"
grep -q 'UINTPTR_MAX' "$SMBPATCHDIR/999-cmocka-uintptr_t.patch" || { echo "cmocka fix not installed." >&2; exit 1; }

# --- Configure ---------------------------------------------------------------
cat > .config <<'EOF'
CONFIG_TARGET_zte=y
CONFIG_TARGET_zte_zx279133=y
CONFIG_TARGET_zte_zx279133_DEVICE_zte_g7615av5=y
CONFIG_LUCI_LANG_zh_Hans=y
CONFIG_DEVEL=y
CONFIG_CCACHE=y
EOF
make defconfig
cat .config "$HERE/g7615av5/custom.fragment" > .config.next
mv .config.next .config
make defconfig

for sym in \
  CONFIG_TARGET_zte_zx279133_DEVICE_zte_g7615av5=y \
  CONFIG_VERSION_DIST='"immortalwrt-Hyfy"' \
  CONFIG_PACKAGE_luci-app-passwall=y \
  CONFIG_PACKAGE_luci-app-passwall_INCLUDE_Xray=y \
  CONFIG_PACKAGE_luci-app-passwall_INCLUDE_SingBox=y \
  CONFIG_PACKAGE_luci-theme-maofan=y \
  CONFIG_PACKAGE_luci-app-maofan=y \
  CONFIG_PACKAGE_luci-app-samba4=y \
  CONFIG_PACKAGE_samba4-server=y \
  CONFIG_PACKAGE_zmeshd=y \
  CONFIG_PACKAGE_zmeshd-ir=y \
  CONFIG_PACKAGE_zmesh-ctl=y \
  CONFIG_PACKAGE_luci-app-zmesh=y \
  CONFIG_PACKAGE_luci-i18n-zmesh-zh-cn=y \
  CONFIG_PACKAGE_zmesh-agent=y \
  CONFIG_ZMESH_AGENT_MOD_ZWRT=y \
  CONFIG_PACKAGE_zmesh-backhaul=y \
  CONFIG_ZMESH_BUILD_FULL=y \
  CONFIG_PACKAGE_kmod-mt7915e=y \
  CONFIG_PACKAGE_kmod-mt7916-firmware=y \
  CONFIG_PACKAGE_zte-wlan-caldata=y; do
  grep -q "^${sym}$" .config || { echo "Required config missing: ${sym}" >&2; exit 1; }
done
grep -q '^# CONFIG_TARGET_ROOTFS_INITRAMFS is not set$' .config || { echo "Initramfs was unexpectedly enabled." >&2; exit 1; }

# --- Rootfs overlay ----------------------------------------------------------
mkdir -p -- files
cp -a -- "$HERE/g7615av5/files/rootfs/." files/
for s in \
  files/etc/uci-defaults/99-g7615av5-hyfy-defaults \
  files/sbin/hyfy-wifi-defaults \
  files/etc/hotplug.d/ieee80211/20-hyfy-wifi \
  files/etc/hotplug.d/iface/95-zmesh-l2-recover; do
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

ART="$SRC/bin/targets/zte/zx279133"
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
ls "$ART"/immortalwrt-Hyfy-*zte_g7615av5*squashfs-sysupgrade.bin >/dev/null 2>&1 || { echo "No G7615AV5 sysupgrade image with the expected name was produced." >&2; exit 1; }
find "$ART" -maxdepth 1 -type f \( -name 'immortalwrt-Hyfy-*' -o -name 'sha256sums' \) -print
