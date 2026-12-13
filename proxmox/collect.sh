#!/usr/bin/env bash
# sv-inv / proxmox/collect.sh
#   Proxmox VE / PBS の構成情報を Obsidian のサーバーノート形式で標準出力に出す。
#   bash -c "$(curl -fsSL https://raw.githubusercontent.com/MukyouKano/sv-inv/main/proxmox/collect.sh)"
set -u
export LC_ALL=C

has()  { command -v "$1" >/dev/null 2>&1; }
cell() { printf '%s' "${1:-}" | tr -s ' \t\n' ' ' | sed -e 's/|/\\|/g' -e 's/^ *//' -e 's/ *$//'; }
dmi()  { local v; v="$(cat "/sys/class/dmi/id/$1" 2>/dev/null)"; case "$v" in "To be filled"*|"Default string"|"Not Specified"|"None") v="" ;; esac; echo "$v"; }
join() { paste -sd ',' - | sed 's/,/, /g'; }
human_bytes() { awk -v b="${1:-0}" 'BEGIN{ if(b>=1e12) printf "%.2fTB",b/1e12; else if(b>=1e9) printf "%.2fGB",b/1e9; else printf "%.0fMB",b/1e6 }'; }
speed_label() { case "${1:-}" in ""|-1|0) ;; 100) echo 100Mb ;; 1000) echo 1GbE ;; 2500) echo 2.5GbE ;; 5000) echo 5GbE ;; 10000) echo 10GbE ;; 25000) echo 25GbE ;; *) echo "${1}Mb" ;; esac; }

[ "$(id -u)" -eq 0 ] || echo "[warn] root で実行してください（シリアル・RAM・スロットが取得できません）" >&2

HOST="$(hostname -s 2>/dev/null || hostname)"
MODEL="$(echo "$(dmi sys_vendor) $(dmi product_name)" | sed -e 's/^Hewlett-Packard /HP /' -e 's/^ *//')"
OS="Linux"; has pveversion && OS="Proxmox VE"; has proxmox-backup-manager && OS="Proxmox Backup Server"
OS_PRETTY="$( [ -r /etc/os-release ] && (. /etc/os-release; echo "$PRETTY_NAME") )"

# ---- 概要
VMS=""; CLUSTER=""; BACKUP=""
if has pvesh && has python3; then
  VMS="$(pvesh get /cluster/resources --type vm --output-format json 2>/dev/null | python3 -c '
import json,sys
try: d=json.load(sys.stdin)
except Exception: sys.exit(0)
print(", ".join("{} {}".format(v["vmid"], v.get("name","")) for v in sorted(d, key=lambda x:x["vmid"]) if v.get("node")==sys.argv[1]))
' "$HOST")"
fi
if has pvecm; then
  CL="$(pvecm status 2>/dev/null)"
  [ -n "$CL" ] && CLUSTER="$(echo "$CL" | awk '/^Name:/{print $2; exit}')（$(echo "$CL" | awk '/^Nodes:/{print $2; exit}')ノード）"
fi
has pvesm && BACKUP="$(pvesm status 2>/dev/null | awk 'NR>1 && $2=="pbs"{print "[["$1"]]"}' | join)"

# ---- RAM
RAM="" ; RAM_DETAIL=""
if has dmidecode && [ "$(id -u)" -eq 0 ]; then
  RAM_MAX="$(dmidecode -t 16 2>/dev/null | awk -F': ' '/Maximum Capacity/{print $2; exit}' | tr -d ' ')"
  RAM_SLOTS="$(dmidecode -t 16 2>/dev/null | awk -F': ' '/Number Of Devices/{s+=$2} END{print s+0}')"
  RAM_LINES="$(dmidecode -t 17 2>/dev/null | awk -F': ' '
    function flush(){ if(b) print loc"|"size"|"type"|"spd"|"mfr"|"pn"|"sn }
    /^Memory Device/{ flush(); b=1; loc=size=type=spd=mfr=pn=sn=""; next }
    b && /^\tSize:/{size=$2}  b && /^\tLocator:/{loc=$2}  b && /^\tType:/{type=$2}
    b && /^\tSpeed:/{spd=$2}  b && /^\tManufacturer:/{mfr=$2}
    b && /^\tPart Number:/{pn=$2}  b && /^\tSerial Number:/{sn=$2}
    END{ flush() }' | sed 's/ MT\/s/MT\/s/; s/ GB/GB/; s/ MB/MB/')"
  USED="$(printf '%s\n' "$RAM_LINES" | awk -F'|' '$2!="" && $2!~/No Module/' | wc -l)"
  RAM="$(printf '%s\n' "$RAM_LINES" | awk -F'|' '$2!="" && $2!~/No Module/{c[$3" "$4" "$2]++} END{n=0; for(k in c) printf "%s%s x%d",(n++?" + ":""),k,c[k]}')"
  RAM="${RAM}（スロット ${USED} / ${RAM_SLOTS} 使用・最大 ${RAM_MAX}）"
  RAM_DETAIL="$(printf '%s\n' "$RAM_LINES" | while IFS='|' read -r loc size _ _ mfr pn sn; do
    [ -z "$loc" ] && continue
    case "$size" in ""|*"No Module"*) printf '\t- %s: 空き\n' "$loc" ;;
      *) printf '\t- %s: %s %s（S/N: %s）\n' "$loc" "$(cell "$mfr")" "$(cell "$pn")" "$(cell "$sn")" ;; esac
  done)"
fi
GPU="$(lspci 2>/dev/null | grep -E 'VGA compatible|3D controller' | sed -E -e 's/^[0-9a-f:.]+ [^:]+: //' -e 's/ \(rev [0-9a-f]+\)$//' | join)"
CPU="$(lscpu 2>/dev/null | awk -F: '/^Model name/{sub(/^[ \t]+/,"",$2); print $2; exit}')"
CPU_CORES="$(lscpu -p=core 2>/dev/null | grep -v '^#' | sort -u | wc -l)"

# ---- 出力
cat <<EOF
---
tags:
  - computer
  - server
type: server
hostname: $HOST
os: $OS
model: $MODEL
status: 稼働中
role:
location:
ups:
purchased:
price:
warranty:
---
## 概要
- 役割:
- 稼働VM/CT: $VMS
- クラスタ / HA: $CLUSTER
- バックアップ先: $BACKUP

## ハードウェア
- OS: $OS（$OS_PRETTY）
- Model: $MODEL（S/N: $(dmi product_serial)）
- Motherboard: $(echo "$(dmi board_vendor) $(dmi board_name)" | sed 's/^ *//')（S/N: $(dmi board_serial)）
- BIOS: $(dmi bios_version)（$(dmi bios_date)）
- CPU: $CPU（${CPU_CORES}C/$(nproc --all)T）
- RAM: $RAM
EOF
[ -n "$RAM_DETAIL" ] && printf '%s\n' "$RAM_DETAIL"
cat <<EOF
- PSU:
- GPU: $GPU
- 消費電力: アイドル W / 高負荷 W

## ストレージ
| dev | 種別 | 型番 | 容量 | S/N | 接続 | 用途 |
|---|---|---|---|---|---|---|
EOF
lsblk -d -n -b -P -o NAME,TYPE,ROTA,TRAN,SIZE,MODEL,SERIAL 2>/dev/null | while read -r line; do
  NAME=""; TYPE=""; ROTA=""; TRAN=""; SIZE=""; MODEL=""; SERIAL=""
  eval "$line"
  [ "$TYPE" = "disk" ] || continue
  case "$NAME" in zd*|rbd*|nbd*|loop*|zram*|sr*) continue ;; esac
  kind="SSD"; [ "$ROTA" = "1" ] && kind="HDD"; case "$NAME" in nvme*) kind="NVMe" ;; esac
  conn="$TRAN"; port="$(readlink -f "/sys/block/$NAME" | grep -oE 'ata[0-9]+' | head -1)"; [ -n "$port" ] && conn="$TRAN $port"
  usage="$(lsblk -n -r -o NAME,FSTYPE,LABEL,MOUNTPOINT "/dev/$NAME" 2>/dev/null | while read -r pn fs lb mp; do
      lb="$(printf '%b' "$lb")"; mp="$(printf '%b' "$mp")"
      case "$fs" in
        zfs_member) echo "ZFS:$lb" ;;
        LVM2_member) echo "LVM:$(pvs --noheadings -o vg_name "/dev/$pn" 2>/dev/null | tr -d ' ')" ;;
        ceph_bluestore) echo "Ceph" ;;
        vfat) echo "EFI" ;;
        swap) ;;
        *) [ -n "$mp" ] && echo "$mp" ;;
      esac
    done | awk 'NF && !s[$0]++' | join)"
  echo "| $NAME | $kind | $(cell "$MODEL") | $(human_bytes "$SIZE") | $(cell "$SERIAL") | $conn | $usage |"
done
ZFS="$(zpool list -H -o name,health 2>/dev/null | awk '{print $1"("$2")"}' | join)"
LVM="$(vgs --noheadings -o vg_name 2>/dev/null | tr -d ' ' | join)"
cat <<EOF

- 空き: SATA  / M.2
- ストレージ構成（ZFS / LVM など）: ${ZFS:+ZFS: $ZFS }${LVM:+LVM: $LVM}

## 拡張スロット
| スロット | 搭載 | 型番 | チップ |
|---|---|---|---|
EOF
if has dmidecode && [ "$(id -u)" -eq 0 ]; then
  dmidecode -t 9 2>/dev/null | awk -F': ' '
    function flush(){ if(b) print d"|"u"|"a }
    /^System Slot Information/{ flush(); b=1; d=u=a=""; next }
    b && /^\tDesignation:/{d=$2}  b && /^\tCurrent Usage:/{u=$2}  b && /^\tBus Address:/{a=$2}
    END{ flush() }' | while IFS='|' read -r d u a; do
    cls=""; chip=""
    if [ "$u" = "In Use" ] && [ -n "$a" ]; then
      l="$(lspci -s "$a" 2>/dev/null | head -1)"
      if echo "$l" | grep -q "PCI bridge"; then
        sec="$(cat "/sys/bus/pci/devices/$a/subordinate_bus_number" 2>/dev/null)"
        [ -n "$sec" ] && l="$(lspci -s "$(printf '%02x' "$sec"):" 2>/dev/null | head -1)"
      fi
      cls="$(echo "$l" | sed -E 's/^[0-9a-f:.]+ ([^:]+): .*/\1/')"
      chip="$(echo "$l" | sed -E -e 's/^[0-9a-f:.]+ [^:]+: //' -e 's/ \(rev [0-9a-f]+\)$//')"
    fi
    [ "$u" = "Available" ] && cls="空き"
    echo "| $(cell "$d") | $(cell "$cls") |  | $(cell "$chip") |"
  done
fi
cat <<EOF

## ネットワーク
| IF | 速度 | チップ | MAC | Local IP | ブリッジ | スイッチ / ポート |
|---|---|---|---|---|---|---|
EOF
WOL=""
for p in /sys/class/net/*; do
  i="$(basename "$p")"; [ -e "$p/device" ] || continue
  addr="$(basename "$(readlink -f "$p/device")")"
  chip="$(lspci -s "$addr" 2>/dev/null | sed -E -e 's/^[0-9a-f:.]+ [^:]+: //' -e 's/ \(rev [0-9a-f]+\)$//')"
  mac="$(ethtool -P "$i" 2>/dev/null | awk '{print $NF}')"; case "$mac" in ""|00:00:00:00:00:00) mac="$(cat "$p/address")" ;; esac
  et="$(ethtool "$i" 2>/dev/null)"
  maxs="$(echo "$et" | sed -n '/Supported link modes:/,/Supported pause frame use:/p' | grep -oE '[0-9]+base' | tr -d 'base' | sort -n | tail -1)"
  w="$(echo "$et" | awk -F': ' '/^[ \t]*Wake-on:/{print $2}')"
  case "$w" in *g*) WOL="${WOL:+$WOL, }$i 有効" ;; d) WOL="${WOL:+$WOL, }$i 無効" ;; esac
  br=""; ip4=""; cand="$i"
  for _ in 1 2 3; do
    a="$(ip -4 -o addr show dev "$cand" 2>/dev/null | awk '{print $4}' | sed 's#/.*##' | join)"
    [ -n "$a" ] && { ip4="$a"; break; }
    m="$(basename "$(readlink -f "/sys/class/net/$cand/master" 2>/dev/null)" 2>/dev/null)"
    { [ -z "$m" ] || [ "$m" = "$cand" ] || [ ! -e "/sys/class/net/$m" ]; } && break
    br="${br:+$br→}$m"; cand="$m"
  done
  echo "| $i | $(speed_label "$maxs") | $(cell "$chip") | $mac | $ip4 | $br |  |"
done
VTX="無効"; grep -qE '\b(vmx|svm)\b' /proc/cpuinfo && VTX="有効"
VTD="無効"; [ -n "$(ls /sys/class/iommu 2>/dev/null)" ] && VTD="有効"
if [ -d /sys/firmware/efi ]; then
  SB="$(od -An -t u1 -j4 -N1 /sys/firmware/efi/efivars/SecureBoot-* 2>/dev/null | tr -d ' ')"
  case "$SB" in 1) SB="有効" ;; 0) SB="無効" ;; *) SB="" ;; esac
else SB="無効（Legacy BIOS）"; fi
VER=""; has pveversion && VER="$(pveversion 2>/dev/null | cut -d/ -f1-2)"
has proxmox-backup-manager && VER="$(proxmox-backup-manager versions 2>/dev/null | head -1 | awk '{print $1" "$2}')"
cat <<EOF

- Global: \\*\\*\\*.\\*\\*\\*.\\*\\*\\*.\\*\\*\\*（eo）
- Tailscale: $(tailscale ip -4 2>/dev/null | head -1)

## ソフトウェア
- バージョン: $VER
- カーネル: $(uname -r)

## BIOS設定
- AC電源復帰時:
- Wake on LAN: $WOL
- VT-x / VT-d: $VTX / $VTD
- Secure Boot: $SB

## 変更履歴
- $(date +%F) ノート作成
EOF
