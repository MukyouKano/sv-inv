#!/usr/bin/env bash
# =============================================================================
# sv-inv / proxmox/collect.sh
#   Proxmox VE / Proxmox Backup Server / Debian 系ホストのハードウェア・構成情報を
#   収集し、Obsidian 用 Markdown（frontmatter 付き）で出力する。
#
#   使い方:
#     bash -c "$(curl -fsSL https://raw.githubusercontent.com/<USER>/sv-inv/main/proxmox/collect.sh)"
#
#   環境変数:
#     OUT_DIR=/path      保存先ディレクトリ（既定: カレントディレクトリ）
#     NO_SAVE=1          ファイルに保存せず標準出力のみ
#     SHOW_GLOBAL_IP=1   グローバルIPを取得して記載（既定: 伏せ字）
#     ISP=eo             グローバルIPの後ろに付ける回線名（例: eo）
# =============================================================================
set -u
export LC_ALL=C

SCRIPT_VERSION="1.0.0"
HOST="$(hostname -s 2>/dev/null || hostname)"
NOW="$(date '+%Y-%m-%d %H:%M')"
TODAY="$(date '+%Y-%m-%d')"
OUT_DIR="${OUT_DIR:-$PWD}"
TMP="$(mktemp)"
trap 'rm -f "$TMP"' EXIT

has() { command -v "$1" >/dev/null 2>&1; }
out() { printf '%s\n' "$*" >>"$TMP"; }
warn() { printf '\033[33m[warn]\033[0m %s\n' "$*" >&2; }
info() { printf '\033[36m[info]\033[0m %s\n' "$*" >&2; }
cell() { printf '%s' "${1:-}" | tr -s ' \t\n' ' ' | sed -e 's/|/\\|/g' -e 's/^ *//' -e 's/ *$//'; }
dmi() { local v; v="$(cat "/sys/class/dmi/id/$1" 2>/dev/null)"; case "$v" in ""|"To be filled"*|"Default string"|"Not Specified"|"None") echo "" ;; *) echo "$v" ;; esac; }

# 10進単位で容量表記（例: 512.11GB / 1.02TB）
human_bytes() {
  awk -v b="${1:-0}" 'BEGIN{
    if (b>=1e12) printf "%.2fTB", b/1e12;
    else if (b>=1e9) printf "%.2fGB", b/1e9;
    else if (b>=1e6) printf "%.0fMB", b/1e6;
    else printf "%dB", b }'
}
speed_label() {
  case "${1:-}" in
    ""|-1|0) echo "" ;;
    10) echo "10Mb" ;; 100) echo "100Mb" ;;
    1000) echo "1GbE" ;; 2500) echo "2.5GbE" ;; 5000) echo "5GbE" ;;
    10000) echo "10GbE" ;; 25000) echo "25GbE" ;; 40000) echo "40GbE" ;; 100000) echo "100GbE" ;;
    *) echo "${1}Mb" ;;
  esac
}

[ "$(id -u)" -eq 0 ] || warn "root で実行していないため、シリアル番号・RAM・SMART などが取得できません。"
for c in dmidecode lspci ethtool smartctl lsblk; do has "$c" || warn "$c が見つかりません（該当項目はスキップ）"; done
info "情報を収集しています..."

# ---------------------------------------------------------------- 基本情報
SYS_VENDOR="$(dmi sys_vendor)"; SYS_MODEL="$(dmi product_name)"; SYS_SERIAL="$(dmi product_serial)"
BOARD_VENDOR="$(dmi board_vendor)"; BOARD_NAME="$(dmi board_name)"; BOARD_VER="$(dmi board_version)"; BOARD_SERIAL="$(dmi board_serial)"
BIOS_VENDOR="$(dmi bios_vendor)"; BIOS_VER="$(dmi bios_version)"; BIOS_DATE="$(dmi bios_date)"
MODEL="$(echo "$SYS_VENDOR $SYS_MODEL" | sed -e 's/^Hewlett-Packard /HP /' -e 's/^ *//')"

OS_NAME="Linux"
if has pveversion; then OS_NAME="Proxmox VE"
elif has proxmox-backup-manager; then OS_NAME="Proxmox Backup Server"
elif [ -r /etc/os-release ]; then OS_NAME="$(. /etc/os-release; echo "$NAME")"; fi
OS_PRETTY="$( [ -r /etc/os-release ] && (. /etc/os-release; echo "$PRETTY_NAME") )"

CPU_MODEL="$(lscpu 2>/dev/null | awk -F: '/^Model name/{sub(/^[ \t]+/,"",$2); print $2; exit}')"
CPU_SOCKETS="$(lscpu 2>/dev/null | awk -F: '/^Socket\(s\)/{gsub(/ /,"",$2); print $2; exit}')"
CPU_CPS="$(lscpu 2>/dev/null | awk -F: '/^Core\(s\) per socket/{gsub(/ /,"",$2); print $2; exit}')"
CPU_THREADS="$(nproc --all 2>/dev/null)"
CPU_CORES=$(( ${CPU_SOCKETS:-1} * ${CPU_CPS:-0} ))
MEM_TOTAL_KB="$(awk '/^MemTotal/{print $2}' /proc/meminfo)"

# ---------------------------------------------------------------- frontmatter
out "---"
out "tags:"
out "  - computer"
out "  - server"
out "type: server"
out "hostname: $HOST"
out "os: $OS_NAME"
out "model: $MODEL"
out "serial: $SYS_SERIAL"
out "status: 稼働中"
out "role: "
out "location: "
out "ups: "
out "purchased: "
out "price: "
out "warranty: "
out "collected: $NOW"
out "---"
out "> [!info] $NOW に collect.sh v$SCRIPT_VERSION で自動収集。空欄は手動で記入。"
out ""

# ---------------------------------------------------------------- ハードウェア
out "## ハードウェア"
out "- OS: $OS_NAME（$OS_PRETTY）"
out "- Model: $MODEL（S/N: $SYS_SERIAL）"
out "- Motherboard: $(echo "$BOARD_VENDOR $BOARD_NAME" | sed 's/^ *//')${BOARD_VER:+ Rev.$BOARD_VER}（S/N: $BOARD_SERIAL）"
out "- BIOS: $BIOS_VENDOR $BIOS_VER（$BIOS_DATE）"
out "- CPU: $CPU_MODEL（${CPU_CORES}C/${CPU_THREADS}T${CPU_SOCKETS:+, ${CPU_SOCKETS}ソケット}）"

# RAM
if has dmidecode && [ "$(id -u)" -eq 0 ]; then
  RAM_MAX="$(dmidecode -t 16 2>/dev/null | awk -F': ' '/Maximum Capacity/{print $2; exit}')"
  RAM_SLOTS="$(dmidecode -t 16 2>/dev/null | awk -F': ' '/Number Of Devices/{s+=$2} END{print s+0}')"
  # 1行1DIMM: locator|size|type|speed|conf_speed|maker|part|serial
  RAM_LINES="$(dmidecode -t 17 2>/dev/null | awk -F': ' '
    function flush(){ if(inblk){ print loc"|"size"|"type"|"spd"|"cspd"|"mfr"|"pn"|"sn } }
    /^Memory Device/{ flush(); inblk=1; loc=size=type=spd=cspd=mfr=pn=sn=""; next }
    inblk && /^\tSize:/{size=$2}
    inblk && /^\tLocator:/{loc=$2}
    inblk && /^\tType:/{type=$2}
    inblk && /^\tSpeed:/{spd=$2}
    inblk && /^\tConfigured (Memory|Clock) Speed:/{cspd=$2}
    inblk && /^\tManufacturer:/{mfr=$2}
    inblk && /^\tPart Number:/{pn=$2}
    inblk && /^\tSerial Number:/{sn=$2}
    END{ flush() }')"
  RAM_USED="$(printf '%s\n' "$RAM_LINES" | awk -F'|' '$2!="" && $2!~/No Module/' | wc -l)"
  RAM_SUMMARY="$(printf '%s\n' "$RAM_LINES" | awk -F'|' '$2!="" && $2!~/No Module/{
      k=$3" "($5!=""&&$5!~/Unknown/?$5:$4)" "$2; c[k]++ }
      END{ n=0; for(k in c){ printf "%s%s x%d", (n++?" + ":""), k, c[k] } }')"
  out "- RAM: ${RAM_SUMMARY:-不明}（スロット ${RAM_USED} / ${RAM_SLOTS} 使用・最大 ${RAM_MAX:-不明}・OS認識 $(awk -v k="$MEM_TOTAL_KB" 'BEGIN{printf "%.1fGiB", k/1048576}')）"
  printf '%s\n' "$RAM_LINES" | while IFS='|' read -r loc size type spd cspd mfr pn sn; do
    [ -z "$loc$size" ] && continue
    if [ -z "$size" ] || echo "$size" | grep -q "No Module"; then
      out "	- ${loc}: 空き"
    else
      out "	- ${loc}: ${size} ${type} $( [ -n "$cspd" ] && echo "$cspd" || echo "$spd") $(cell "$mfr") $(cell "$pn")（S/N: $(cell "$sn")）"
    fi
  done
else
  out "- RAM: $(awk -v k="$MEM_TOTAL_KB" 'BEGIN{printf "%.1fGiB", k/1048576}')（詳細は root + dmidecode が必要）"
fi

# GPU
GPUS="$(lspci 2>/dev/null | grep -E 'VGA compatible|3D controller|Display controller' | sed -E 's/^[0-9a-f:.]+ [^:]+: //')"
if [ -n "$GPUS" ]; then
  out "- GPU:"
  printf '%s\n' "$GPUS" | while read -r g; do out "	- $g"; done
else
  out "- GPU: "
fi
out "- PSU: （型番 / 容量W）※本体ラベルで確認"
out "- 消費電力: アイドル W / 高負荷 W"
out ""

# ---------------------------------------------------------------- ストレージ
out "## ストレージ"
out "| dev | 種別 | 型番 | 容量 | S/N | 接続 | SMART | 稼働時間 | 用途 |"
out "|---|---|---|---|---|---|---|---|---|"
if has lsblk; then
  lsblk -d -n -b -P -o NAME,TYPE,ROTA,TRAN,SIZE,MODEL,SERIAL 2>/dev/null | while read -r line; do
    NAME=""; TYPE=""; ROTA=""; TRAN=""; SIZE=""; MODEL=""; SERIAL=""
    eval "$line"
    [ "$TYPE" = "disk" ] || continue
    case "$NAME" in zd*|rbd*|nbd*|loop*|zram*|sr*) continue ;; esac
    kind="SSD"; [ "$ROTA" = "1" ] && kind="HDD"; case "$NAME" in nvme*) kind="NVMe";; esac
    sysp="$(readlink -f "/sys/block/$NAME" 2>/dev/null)"
    conn="${TRAN:-}"
    port="$(echo "$sysp" | grep -oE 'ata[0-9]+' | head -1)"
    [ -n "$port" ] && conn="${conn} ${port}"
    [ "$conn" = "nvme" ] && conn="NVMe $(echo "$sysp" | grep -oE '[0-9a-f]{4}:[0-9a-f]{2}:[0-9a-f]{2}\.[0-9]' | tail -1)"
    health=""; poh=""
    if has smartctl && [ "$(id -u)" -eq 0 ]; then
      sm="$(smartctl -i -H -A "/dev/$NAME" 2>/dev/null)"
      health="$(echo "$sm" | awk -F': ' '/overall-health|SMART Health Status/{print $2; exit}' | sed 's/ *$//')"
      poh="$(echo "$sm" | awk '/Power_On_Hours/{print $10; exit} /^Power On Hours:/{gsub(/,/,"",$4); print $4; exit}' | grep -oE '^[0-9]+')"
      [ -n "$poh" ] && poh="${poh}h"
      [ -z "$SERIAL" ] && SERIAL="$(echo "$sm" | awk -F': *' '/^Serial Number/{print $2; exit}')"
      [ -z "$MODEL" ] && MODEL="$(echo "$sm" | awk -F': *' '/^(Device Model|Model Number)/{print $2; exit}')"
    fi
    # 用途: ZFS プール / LVM VG / マウントポイント
    usage="$(lsblk -n -r -o NAME,FSTYPE,LABEL,MOUNTPOINT "/dev/$NAME" 2>/dev/null | while read -r pn fs lb mp; do
        lb="$(printf '%b' "${lb//\\x/\\x}")"; mp="$(printf '%b' "${mp//\\x/\\x}")"
        case "$fs" in
          zfs_member) echo "ZFS:${lb}" ;;
          LVM2_member) vg="$(pvs --noheadings -o vg_name "/dev/$pn" 2>/dev/null | tr -d ' ')"; echo "LVM:${vg:-?}" ;;
          ceph_bluestore) echo "Ceph OSD" ;;
          swap) echo "swap" ;;
          vfat) [ -n "$mp" ] && echo "$mp" || echo "EFI" ;;
          *) [ -n "$mp" ] && echo "$mp" ;;
        esac
      done | awk 'NF && !s[$0]++' | paste -sd ',' - | sed 's/,/, /g')"
    out "| $NAME | $kind | $(cell "$MODEL") | $(human_bytes "$SIZE") | $(cell "$SERIAL") | $(cell "$conn") | $(cell "$health") | $poh | $(cell "$usage") |"
  done
fi
out ""

# ZFS
if has zpool && [ -n "$(zpool list -H 2>/dev/null)" ]; then
  out "### ZFS プール"
  out "| プール | 構成 | 容量 | 使用 | 空き | 状態 |"
  out "|---|---|---|---|---|---|"
  zpool list -H -o name,size,alloc,free,health 2>/dev/null | while IFS=$'\t' read -r n s a f h; do
    layout="$(zpool status "$n" 2>/dev/null | awk '/^\t  (mirror|raidz|draid)/{split($1,x,"-"); print x[1]}' | sort | uniq -c | awk '{printf "%s%s x%s", (NR>1?", ":""), $2, $1}')"
    out "| $n | ${layout:-single/stripe} | $s | $a | $f | $h |"
  done
  out ""
fi

# ---------------------------------------------------------------- 拡張スロット
out "## 拡張スロット"
SLOTS=""
if has dmidecode && [ "$(id -u)" -eq 0 ]; then
  SLOTS="$(dmidecode -t 9 2>/dev/null | awk -F': ' '
    function flush(){ if(inblk) print d"|"t"|"u"|"b }
    /^System Slot Information/{ flush(); inblk=1; d=t=u=b=""; next }
    inblk && /^\tDesignation:/{d=$2}
    inblk && /^\tType:/{t=$2}
    inblk && /^\tCurrent Usage:/{u=$2}
    inblk && /^\tBus Address:/{b=$2}
    END{ flush() }')"
fi
if [ -n "$SLOTS" ]; then
  out "| スロット | 規格 | 状態 | 搭載デバイス |"
  out "|---|---|---|---|"
  printf '%s\n' "$SLOTS" | while IFS='|' read -r d t u b; do
    dev=""
    if [ "$u" = "In Use" ] && [ -n "$b" ] && has lspci; then
      dev="$(lspci -s "$b" 2>/dev/null | sed -E 's/^[0-9a-f:.]+ //' | head -1)"
      # ブリッジの場合は配下のデバイスを表示
      if echo "$dev" | grep -q "PCI bridge"; then
        sec="$(cat /sys/bus/pci/devices/$b/subordinate_bus_number 2>/dev/null)"
        [ -n "$sec" ] && dev="$(lspci -s "$(printf '%02x' "$sec"):" 2>/dev/null | sed -E 's/^[0-9a-f:.]+ //' | head -1)"
      fi
    fi
    ustat="$u"; [ "$u" = "In Use" ] && ustat="使用中"; [ "$u" = "Available" ] && ustat="空き"
    out "| $(cell "$d") | $(cell "$t") | $ustat | $(cell "$dev") |"
  done
  out ""
  out "> [!note] dmidecode のスロット情報は機種によって不正確なことがある。下の「PCIデバイス」とあわせて確認。"
fi
if has lspci; then
  out ""
  out "### PCIデバイス（オンボード以外の候補）"
  lspci 2>/dev/null | grep -vE '^00:' | grep -vE 'PCI bridge|Host bridge|ISA bridge|SMBus|Signal processing' \
    | sed -E 's/ \(rev [0-9a-f]+\)$//' | while read -r l; do out "- \`$l\`"; done
fi
out ""

# ---------------------------------------------------------------- ネットワーク
out "## ネットワーク"
out "| IF | 最大速度 | リンク | チップ | ドライバ | MAC | Local IP | ブリッジ | WoL | スイッチ / ポート |"
out "|---|---|---|---|---|---|---|---|---|---|"
for p in /sys/class/net/*; do
  i="$(basename "$p")"
  [ -e "$p/device" ] || continue
  devpath="$(readlink -f "$p/device")"
  pciaddr="$(basename "$devpath")"
  chip=""
  if has lspci && echo "$pciaddr" | grep -qE '^[0-9a-f]{4}:'; then
    chip="$(lspci -s "$pciaddr" 2>/dev/null | sed -E -e 's/^[0-9a-f:.]+ [^:]+: //' -e 's/ \(rev [0-9a-f]+\)$//')"
  elif echo "$devpath" | grep -q usb; then
    chip="USB: $(cat "$devpath/../product" 2>/dev/null)"
  fi
  drv="$(basename "$(readlink -f "$devpath/driver" 2>/dev/null)" 2>/dev/null)"
  mac="$(ethtool -P "$i" 2>/dev/null | awk '{print $NF}')"
  { [ -z "$mac" ] || [ "$mac" = "00:00:00:00:00:00" ]; } && mac="$(cat "$p/address" 2>/dev/null)"
  maxs=""; wol=""
  if has ethtool; then
    et="$(ethtool "$i" 2>/dev/null)"
    maxs="$(echo "$et" | sed -n '/Supported link modes:/,/Supported pause frame use:/p' | grep -oE '[0-9]+base' | tr -d 'base' | sort -n | tail -1)"
    w="$(echo "$et" | awk -F': ' '/^[ \t]*Wake-on:/{print $2}')"
    case "$w" in *g*) wol="有効(g)" ;; d) wol="無効" ;; "") wol="" ;; *) wol="$w" ;; esac
  fi
  cur=""
  case "$(cat "$p/operstate" 2>/dev/null)" in
    down|lowerlayerdown|notpresent) cur="未接続" ;;
    *) cur="$(speed_label "$(cat "$p/speed" 2>/dev/null)")" ;;
  esac
  # IP は自身 → master（bond/bridge）→ その master の順に探す
  br=""; ip4=""; cand="$i"
  for _ in 1 2 3; do
    a="$(ip -4 -o addr show dev "$cand" 2>/dev/null | awk '{print $4}' | paste -sd ',' - | sed 's/,/, /g')"
    [ -n "$a" ] && { ip4="$a"; break; }
    m="$(basename "$(readlink -f "/sys/class/net/$cand/master" 2>/dev/null)" 2>/dev/null)"
    [ -z "$m" ] || [ "$m" = "$cand" ] || [ ! -e "/sys/class/net/$m" ] && break
    br="${br:+$br → }$m"; cand="$m"
  done
  out "| $i | $(speed_label "$maxs") | $cur | $(cell "$chip") | $drv | $mac | $ip4 | $br | $wol |  |"
done
GW="$(ip -4 route show default 2>/dev/null | awk '{print $3; exit}')"
DNS="$(awk '/^nameserver/{print $2}' /etc/resolv.conf 2>/dev/null | paste -sd ',' - | sed 's/,/, /g')"
out ""
out "- Gateway: $GW / DNS: $DNS"
if [ "${SHOW_GLOBAL_IP:-0}" = "1" ] && has curl; then
  out "- Global: $(curl -fsS --max-time 5 https://api.ipify.org 2>/dev/null)${ISP:+（$ISP）}"
else
  out "- Global: \\*\\*\\*.\\*\\*\\*.\\*\\*\\*.\\*\\*\\*${ISP:+（$ISP）}"
fi
if has tailscale; then
  out "- Tailscale: $(tailscale ip -4 2>/dev/null | head -1) $(tailscale status --self --peers=false 2>/dev/null | awk 'NR==1{print $2}')"
else
  out "- Tailscale: 未インストール"
fi
out ""

# ---------------------------------------------------------------- ソフトウェア
out "## ソフトウェア"
if has pveversion; then out "- バージョン: $(pveversion 2>/dev/null)"; fi
if has proxmox-backup-manager; then out "- バージョン: $(proxmox-backup-manager versions 2>/dev/null | head -1)"; fi
out "- OS: $OS_PRETTY"
out "- カーネル: $(uname -r)"
out "- 稼働時間: $(uptime -p 2>/dev/null | sed 's/^up //')"

if has pvecm; then
  CL="$(pvecm status 2>/dev/null)"
  if [ -n "$CL" ]; then
    out "- クラスタ: $(echo "$CL" | awk '/^Name:/{print $2; exit}')（ノード数 $(echo "$CL" | awk '/^Nodes:/{print $2; exit}')、Quorate: $(echo "$CL" | awk '/^Quorate:/{print $2; exit}')）"
  else
    out "- クラスタ: なし（単体）"
  fi
fi
if has ha-manager; then
  HA="$(ha-manager status 2>/dev/null | grep -E "^service .*\($HOST," )"
  [ -n "$HA" ] && { out "- HA リソース:"; printf '%s\n' "$HA" | while read -r l; do out "	- $l"; done; }
fi
out ""

if has pvesm; then
  out "### ストレージ（pvesm）"
  out "| 名前 | タイプ | 状態 | 合計 | 使用 | 使用率 |"
  out "|---|---|---|---|---|---|"
  pvesm status 2>/dev/null | awk 'NR>1{ printf "| %s | %s | %s | %.1fGB | %.1fGB | %s |\n", $1, $2, $3, $4*1024/1e9, $5*1024/1e9, $7 }' >>"$TMP"
  out ""
fi

if has pvesh && has python3; then
  VMS="$(pvesh get /cluster/resources --type vm --output-format json 2>/dev/null | python3 -c '
import json,sys
host=sys.argv[1]
try: d=json.load(sys.stdin)
except Exception: sys.exit(0)
for v in sorted([x for x in d if x.get("node")==host], key=lambda x:x.get("vmid",0)):
    print("| {} | {} | {} | {} | {} | {:.1f}GiB | {:.0f}GiB |".format(
        v.get("vmid",""), "VM" if v.get("type")=="qemu" else "CT", v.get("name",""),
        v.get("status",""), v.get("maxcpu",""), v.get("maxmem",0)/1073741824, v.get("maxdisk",0)/1073741824))
' "$HOST")"
  out "### 稼働VM / CT"
  if [ -n "$VMS" ]; then
    out "| ID | 種別 | 名前 | 状態 | vCPU | メモリ | ディスク |"
    out "|---|---|---|---|---|---|---|"
    printf '%s\n' "$VMS" >>"$TMP"
  else
    out "なし"
  fi
  out ""
fi

if has proxmox-backup-manager; then
  out "### データストア（PBS）"
  proxmox-backup-manager datastore list --output-format json 2>/dev/null | python3 -c '
import json,sys
try: d=json.load(sys.stdin)
except Exception: sys.exit(0)
for x in d: print("- {}: `{}`".format(x.get("name",""), x.get("path","")))
' >>"$TMP"
  out ""
fi

# ---------------------------------------------------------------- BIOS / ファームウェア
out "## BIOS設定"
if [ -d /sys/firmware/efi ]; then
  BOOT="UEFI"
  SB_FILE="$(ls /sys/firmware/efi/efivars/SecureBoot-* 2>/dev/null | head -1)"
  SB=""; [ -n "$SB_FILE" ] && SB="$(od -An -t u1 -j4 -N1 "$SB_FILE" 2>/dev/null | tr -d ' ')"
  case "$SB" in 1) SB="有効" ;; 0) SB="無効" ;; *) SB="不明" ;; esac
else
  BOOT="Legacy BIOS"; SB="—（Legacy）"
fi
VTX="無効または非対応"; grep -qE '\b(vmx|svm)\b' /proc/cpuinfo && VTX="有効"
IOMMU="無効または未設定"; [ -n "$(ls /sys/class/iommu 2>/dev/null)" ] && IOMMU="有効"
TPM="なし"; [ -e /sys/class/tpm/tpm0 ] && TPM="あり（TPM $(cat /sys/class/tpm/tpm0/tpm_version_major 2>/dev/null || echo '?')）"
out "- ブートモード: $BOOT"
out "- Secure Boot: $SB"
out "- VT-x / AMD-V: $VTX"
out "- VT-d / IOMMU: $IOMMU"
out "- TPM: $TPM"
out "- AC電源復帰時: （BIOSで確認）"
out "- Wake on LAN: ネットワーク表の WoL 列を参照"
out ""

# ---------------------------------------------------------------- 変更履歴
out "## 変更履歴"
out "- $TODAY collect.sh で情報収集"

# ---------------------------------------------------------------- 出力
cat "$TMP"
if [ "${NO_SAVE:-0}" != "1" ]; then
  mkdir -p "$OUT_DIR" 2>/dev/null
  FILE="$OUT_DIR/${HOST}.md"
  if cp "$TMP" "$FILE" 2>/dev/null; then info "保存しました: $FILE"; else warn "保存できませんでした: $FILE"; fi
fi
