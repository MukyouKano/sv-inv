﻿# sv-inv / windows/collect.ps1
#   Windows の構成情報を Obsidian のサーバーノート形式で画面に出す。PowerShell 5.1 / 7 対応。
#   iex ([Text.Encoding]::UTF8.GetString((iwr -useb https://raw.githubusercontent.com/MukyouKano/sv-inv/main/windows/collect.ps1).RawContentStream.ToArray()).TrimStart([char]0xFEFF))
& {
$ErrorActionPreference = 'SilentlyContinue'
$ProgressPreference = 'SilentlyContinue'

function Cell($v) { if ($null -eq $v) { return '' }; return (("$v" -replace '\s+', ' ') -replace '\|', '\|').Trim() }
function Bytes([double]$b) { if ($b -ge 1e12) { '{0:0.00}TB' -f ($b / 1e12) } elseif ($b -ge 1e9) { '{0:0.00}GB' -f ($b / 1e9) } else { '{0:0}MB' -f ($b / 1e6) } }
function SpeedLabel([double]$mbps) {
    if ($mbps -le 0) { return '' }
    if ($mbps -ge 1000) { return ('{0}GbE' -f ($mbps / 1000)) }
    return ('{0}Mb' -f $mbps)
}

$IsAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $IsAdmin) { Write-Host '[warn] 管理者として実行してください（Secure Boot が取得できません）' -ForegroundColor Yellow }

$cs = Get-CimInstance Win32_ComputerSystem
$bios = Get-CimInstance Win32_BIOS
$board = Get-CimInstance Win32_BaseBoard
$osi = Get-CimInstance Win32_OperatingSystem
$cpu = @(Get-CimInstance Win32_Processor)[0]
$cv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
$model = ("$($cs.Manufacturer) $($cs.Model)" -replace '^Hewlett-Packard ', 'HP ').Trim()
$os = "$($osi.Caption)".Trim()
$L = New-Object System.Collections.Generic.List[string]

# ---- 概要
$vms = ''
if (Get-Command Get-VM) { $vms = (@(Get-VM) | ForEach-Object { $_.Name }) -join ', ' }

# ---- RAM
$memTypes = @{ 20 = 'DDR'; 21 = 'DDR2'; 24 = 'DDR3'; 26 = 'DDR4'; 30 = 'LPDDR4'; 34 = 'DDR5'; 35 = 'LPDDR5' }
$dimms = @(Get-CimInstance Win32_PhysicalMemory)
$arr = @(Get-CimInstance Win32_PhysicalMemoryArray)
$slots = ($arr | Measure-Object -Property MemoryDevices -Sum).Sum
$maxKB = ($arr | Measure-Object -Property MaxCapacityEx -Sum).Sum
$ram = ($dimms | ForEach-Object {
        $sp = $_.ConfiguredClockSpeed; if (-not $sp) { $sp = $_.Speed }
        '{0} {1}MT/s {2}GB' -f $memTypes[[int]$_.SMBIOSMemoryType], $sp, [math]::Round($_.Capacity / 1GB)
    } | Group-Object | ForEach-Object { '{0} x{1}' -f $_.Name, $_.Count }) -join ' + '
$ram += '（スロット {0} / {1} 使用・最大 {2}GB）' -f $dimms.Count, $slots, [math]::Round($maxKB / 1MB)
$gpu = (@(Get-CimInstance Win32_VideoController | Where-Object { $_.Name -notmatch 'Remote|Mirror|Virtual|Parsec|Basic Display' }) | ForEach-Object { $_.Name }) -join ', '

$L.Add('---'); $L.Add('tags:'); $L.Add('  - computer'); $L.Add('  - server'); $L.Add('type: server')
$L.Add("hostname: $($env:COMPUTERNAME)"); $L.Add("os: $os"); $L.Add("model: $model")
foreach ($k in 'status: 稼働中', 'role: ', 'location: ', 'ups: ', 'purchased: ', 'price: ', 'warranty: ', '---') { $L.Add($k) }
$L.Add('## 概要'); $L.Add('- 役割: '); $L.Add("- 稼働VM/CT: $vms"); $L.Add('- クラスタ / HA: '); $L.Add('- バックアップ先: '); $L.Add('')
$L.Add('## ハードウェア')
$L.Add("- OS: $os（$($cv.DisplayVersion) / Build $($osi.BuildNumber)）")
$L.Add("- Model: $model（S/N: $($bios.SerialNumber)）")
$L.Add("- Motherboard: $($board.Manufacturer) $($board.Product)（S/N: $($board.SerialNumber)）")
$bdate = ''; if ($bios.ReleaseDate) { $bdate = ([datetime]$bios.ReleaseDate).ToString('yyyy-MM-dd') }
$L.Add("- BIOS: $($bios.SMBIOSBIOSVersion)（$bdate）")
$L.Add("- CPU: $(($cpu.Name -replace '\s+', ' ').Trim())（$($cpu.NumberOfCores)C/$($cpu.NumberOfLogicalProcessors)T）")
$L.Add("- RAM: $ram")
foreach ($d in $dimms) { $L.Add(("`t- {0}: {1} {2}（S/N: {3}）" -f $d.DeviceLocator, (Cell $d.Manufacturer), (Cell $d.PartNumber), (Cell $d.SerialNumber))) }
$L.Add('- PSU: '); $L.Add("- GPU: $gpu"); $L.Add('- 消費電力: アイドル W / 高負荷 W'); $L.Add('')

# ---- ストレージ
$L.Add('## ストレージ')
$L.Add('| dev | 種別 | 型番 | 容量 | S/N | 接続 | 用途 |'); $L.Add('|---|---|---|---|---|---|---|')
foreach ($p in @(Get-PhysicalDisk | Sort-Object { [int]$_.DeviceId })) {
    $kind = "$($p.MediaType)"; if ($p.BusType -eq 'NVMe') { $kind = 'NVMe' } elseif ($kind -eq 'Unspecified') { $kind = '' }
    $use = @(Get-Partition -DiskNumber $p.DeviceId | Where-Object { "$($_.DriveLetter)".Trim() } | ForEach-Object { "$($_.DriveLetter):" }) -join ', '
    $L.Add(('| Disk{0} | {1} | {2} | {3} | {4} | {5} | {6} |' -f $p.DeviceId, $kind, (Cell $p.FriendlyName), (Bytes $p.Size), (Cell $p.SerialNumber), $p.BusType, $use))
}
$L.Add(''); $L.Add('- 空き: SATA  / M.2 '); $L.Add('- ストレージ構成（ZFS / LVM など）: '); $L.Add('')

# ---- 拡張スロット
$L.Add('## 拡張スロット')
$L.Add('| スロット | 搭載 | 型番 | チップ |'); $L.Add('|---|---|---|---|')
foreach ($s in @(Get-CimInstance Win32_SystemSlot)) {
    $u = ''; if ([int]$s.CurrentUsage -eq 3) { $u = '空き' }
    $L.Add("| $(Cell $s.SlotDesignation) | $u |  |  |")
}
$L.Add('')

# ---- ネットワーク
$L.Add('## ネットワーク')
$L.Add('| IF | 速度 | チップ | MAC | Local IP | ブリッジ | スイッチ / ポート |'); $L.Add('|---|---|---|---|---|---|---|')
$wol = @()
foreach ($n in @(Get-NetAdapter -Physical | Sort-Object Name)) {
    $best = 0
    $sd = Get-NetAdapterAdvancedProperty -Name $n.Name -RegistryKeyword '*SpeedDuplex'
    foreach ($v in @($sd.ValidDisplayValues)) {
        if ("$v" -match '([\d\.]+)\s*(G|M)') { $val = [double]$matches[1]; if ($matches[2] -eq 'G') { $val *= 1000 }; if ($val -gt $best) { $best = $val } }
    }
    if ($best -eq 0 -and $n.Status -eq 'Up') { $best = $n.ReceiveLinkSpeed / 1e6 }
    $ip = (@(Get-NetIPAddress -InterfaceIndex $n.ifIndex -AddressFamily IPv4) | ForEach-Object { $_.IPAddress }) -join ', '
    $pm = Get-NetAdapterPowerManagement -Name $n.Name
    if ($pm) { $w = '無効'; if ("$($pm.WakeOnMagicPacket)" -eq 'Enabled') { $w = '有効' }; $wol += "$($n.Name) $w" }
    $L.Add(('| {0} | {1} | {2} | {3} | {4} |  |  |' -f (Cell $n.Name), (SpeedLabel $best), (Cell $n.InterfaceDescription), ($n.MacAddress -replace '-', ':').ToLower(), $ip))
}
$L.Add('')
$L.Add('- Global: \*\*\*.\*\*\*.\*\*\*.\*\*\*（eo）')
$ts = ''; $tsExe = Join-Path $env:ProgramFiles 'Tailscale\tailscale.exe'
if (Test-Path $tsExe) { $ts = (& $tsExe ip -4) | Select-Object -First 1 }
$L.Add("- Tailscale: $ts"); $L.Add('')

# ---- ソフトウェア / BIOS
$L.Add('## ソフトウェア')
$L.Add("- バージョン: $os $($cv.DisplayVersion)"); $L.Add("- カーネル: $($osi.Version).$($cv.UBR)"); $L.Add('')
$vt = '無効'; if ($cs.HypervisorPresent -or $cpu.VirtualizationFirmwareEnabled) { $vt = '有効' }
$sb = ''
if ($IsAdmin) { try { if (Confirm-SecureBootUEFI -ErrorAction Stop) { $sb = '有効' } else { $sb = '無効' } } catch { $sb = '無効（Legacy BIOS）' } }
$L.Add('## BIOS設定')
$L.Add('- AC電源復帰時: '); $L.Add("- Wake on LAN: $($wol -join ', ')"); $L.Add("- VT-x / VT-d: $vt / "); $L.Add("- Secure Boot: $sb"); $L.Add('')
$L.Add('## 変更履歴'); $L.Add("- $(Get-Date -Format 'yyyy-MM-dd') ノート作成")

$L -join [Environment]::NewLine
}
