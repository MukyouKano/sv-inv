# =============================================================================
# sv-inv / windows/collect.ps1
#   Windows ホストのハードウェア・構成情報を収集し、Obsidian 用 Markdown
#  （frontmatter 付き）で出力する。PowerShell 5.1 / 7 対応。
#
#   使い方（管理者 PowerShell 推奨）:
#     iex ([Text.Encoding]::UTF8.GetString((iwr -useb https://raw.githubusercontent.com/<USER>/sv-inv/main/windows/collect.ps1).RawContentStream.ToArray()).TrimStart([char]0xFEFF))
#
#   環境変数:
#     $env:SVINV_OUT = 'C:\path'   保存先フォルダ（既定: デスクトップ）
#     $env:SVINV_NOSAVE = '1'      ファイルに保存しない
#     $env:SVINV_GLOBALIP = '1'    グローバルIPを取得して記載（既定: 伏せ字）
#     $env:SVINV_ISP = 'eo'        グローバルIPの後ろに付ける回線名
# =============================================================================
& {  # 呼び出し元のセッションを汚さないようにスコープを分ける
$ErrorActionPreference = 'SilentlyContinue'
$ProgressPreference = 'SilentlyContinue'
$ScriptVersion = '1.0.0'

function Cell($v) {
    if ($null -eq $v) { return '' }
    return (("$v" -replace '[\r\n\t]+', ' ') -replace '\|', '\|').Trim()
}
function Bytes($b) {
    $b = [double]$b
    if ($b -ge 1e12) { return ('{0:N2}TB' -f ($b / 1e12)) }
    if ($b -ge 1e9) { return ('{0:N2}GB' -f ($b / 1e9)) }
    if ($b -ge 1e6) { return ('{0:N0}MB' -f ($b / 1e6)) }
    return "$($b)B"
}
function SpeedLabel([double]$bps) {
    if ($bps -le 0) { return '' }
    $m = $bps / 1e6
    switch ($m) {
        10 { return '10Mb' }  100 { return '100Mb' }
        1000 { return '1GbE' } 2500 { return '2.5GbE' } 5000 { return '5GbE' }
        10000 { return '10GbE' } 25000 { return '25GbE' } 40000 { return '40GbE' }
    }
    if ($m -ge 1000) { return ('{0}GbE' -f ($m / 1000)) }
    return ('{0}Mb' -f $m)
}

$sb = New-Object System.Text.StringBuilder
function Out-Line([string]$s = '') { [void]$sb.AppendLine($s) }

$IsAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $IsAdmin) { Write-Host '[warn] 管理者として実行していないため、SMART・TPM・Secure Boot・BitLocker などが取得できません。' -ForegroundColor Yellow }
Write-Host '[info] 情報を収集しています...' -ForegroundColor Cyan

$Now = Get-Date -Format 'yyyy-MM-dd HH:mm'
$Today = Get-Date -Format 'yyyy-MM-dd'
$HostName = $env:COMPUTERNAME

$cs = Get-CimInstance Win32_ComputerSystem
$bios = Get-CimInstance Win32_BIOS
$board = Get-CimInstance Win32_BaseBoard
$osi = Get-CimInstance Win32_OperatingSystem
$cpus = @(Get-CimInstance Win32_Processor)
$cv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'

$Model = ("$($cs.Manufacturer) $($cs.Model)" -replace '^Hewlett-Packard ', 'HP ').Trim()
$OsName = "$($osi.Caption)".Trim()
$OsDetail = "$($cv.DisplayVersion) / Build $($osi.BuildNumber).$($cv.UBR)"

# ---------------------------------------------------------------- frontmatter
Out-Line '---'
Out-Line 'tags:'
Out-Line '  - computer'
Out-Line '  - server'
Out-Line 'type: server'
Out-Line "hostname: $HostName"
Out-Line "os: $OsName"
Out-Line "model: $Model"
Out-Line "serial: $($bios.SerialNumber)"
Out-Line 'status: 稼働中'
Out-Line 'role: '
Out-Line 'location: '
Out-Line 'ups: '
Out-Line 'purchased: '
Out-Line 'price: '
Out-Line 'warranty: '
Out-Line "collected: $Now"
Out-Line '---'
Out-Line "> [!info] $Now に collect.ps1 v$ScriptVersion で自動収集。空欄は手動で記入。"
Out-Line

# ---------------------------------------------------------------- ハードウェア
Out-Line '## ハードウェア'
Out-Line "- OS: $OsName（$OsDetail）"
Out-Line "- Model: $Model（S/N: $($bios.SerialNumber)）"
$bver = ''; if ($board.Version) { $bver = " Rev.$($board.Version)" }
Out-Line "- Motherboard: $($board.Manufacturer) $($board.Product)$bver（S/N: $($board.SerialNumber)）"
$bdate = ''; if ($bios.ReleaseDate) { $bdate = ([datetime]$bios.ReleaseDate).ToString('yyyy-MM-dd') }
Out-Line "- BIOS: $($bios.Manufacturer) $($bios.SMBIOSBIOSVersion)（$bdate）"
foreach ($c in $cpus) {
    Out-Line "- CPU: $(($c.Name -replace '\s+', ' ').Trim())（$($c.NumberOfCores)C/$($c.NumberOfLogicalProcessors)T）"
}

# RAM
$memTypes = @{ 20 = 'DDR'; 21 = 'DDR2'; 24 = 'DDR3'; 26 = 'DDR4'; 27 = 'LPDDR'; 28 = 'LPDDR2'; 29 = 'LPDDR3'; 30 = 'LPDDR4'; 34 = 'DDR5'; 35 = 'LPDDR5' }
$dimms = @(Get-CimInstance Win32_PhysicalMemory)
$arr = @(Get-CimInstance Win32_PhysicalMemoryArray)
$slotsTotal = ($arr | Measure-Object -Property MemoryDevices -Sum).Sum
$maxKB = ($arr | Measure-Object -Property MaxCapacityEx -Sum).Sum
if (-not $maxKB) { $maxKB = ($arr | Measure-Object -Property MaxCapacity -Sum).Sum }
$maxStr = '不明'; if ($maxKB) { $maxStr = '{0} GB' -f [math]::Round($maxKB / 1MB) }
$groups = $dimms | ForEach-Object {
    $t = $memTypes[[int]$_.SMBIOSMemoryType]; if (-not $t) { $t = 'DDR?' }
    $sp = $_.ConfiguredClockSpeed; if (-not $sp) { $sp = $_.Speed }
    '{0} {1}MT/s {2}GB' -f $t, $sp, ([math]::Round($_.Capacity / 1GB))
} | Group-Object | ForEach-Object { '{0} x{1}' -f $_.Name, $_.Count }
$osMem = '{0:N1}GiB' -f ($cs.TotalPhysicalMemory / 1GB)
Out-Line "- RAM: $($groups -join ' + ')（スロット $($dimms.Count) / $slotsTotal 使用・最大 $maxStr・OS認識 $osMem）"
foreach ($d in $dimms) {
    $t = $memTypes[[int]$d.SMBIOSMemoryType]; if (-not $t) { $t = '' }
    $sp = $d.ConfiguredClockSpeed; if (-not $sp) { $sp = $d.Speed }
    Out-Line ("`t- {0}: {1}GB {2} {3}MT/s {4} {5}（S/N: {6}）" -f $d.DeviceLocator, [math]::Round($d.Capacity / 1GB), $t, $sp, (Cell $d.Manufacturer), (Cell $d.PartNumber), (Cell $d.SerialNumber))
}

# GPU
$gpus = @(Get-CimInstance Win32_VideoController | Where-Object { $_.Name -notmatch 'Remote|Mirror|Virtual Display|Parsec|Basic Display' })
if ($gpus.Count -gt 0) {
    Out-Line '- GPU:'
    foreach ($g in $gpus) { Out-Line "`t- $($g.Name)（ドライバ $($g.DriverVersion)）" }
} else { Out-Line '- GPU: ' }
Out-Line '- PSU: （型番 / 容量W）※本体ラベルで確認'
Out-Line '- 消費電力: アイドル W / 高負荷 W'
Out-Line

# ---------------------------------------------------------------- ストレージ
Out-Line '## ストレージ'
Out-Line '| Disk | 種別 | 型番 | 容量 | S/N | 接続 | 状態 | 稼働時間 | 用途 |'
Out-Line '|---|---|---|---|---|---|---|---|---|'
$pdisks = @(Get-PhysicalDisk | Sort-Object { [int]$_.DeviceId })
foreach ($p in $pdisks) {
    $kind = "$($p.MediaType)"
    if ($p.BusType -eq 'NVMe') { $kind = 'NVMe' } elseif ($kind -eq 'Unspecified' -or -not $kind) { $kind = '?' }
    $poh = ''
    $rc = $p | Get-StorageReliabilityCounter
    if ($rc -and $rc.PowerOnHours) { $poh = "$($rc.PowerOnHours)h" }
    $usage = @()
    $parts = @(Get-Partition -DiskNumber $p.DeviceId)
    foreach ($pt in $parts) {
        if ($pt.DriveLetter -and "$($pt.DriveLetter)".Trim()) {
            $v = Get-Volume -DriveLetter $pt.DriveLetter
            $lbl = ''; if ($v.FileSystemLabel) { $lbl = " $($v.FileSystemLabel)" }
            $usage += "$($pt.DriveLetter):$lbl"
        } elseif ($pt.GptType -eq '{c12a7328-f81f-11d2-ba4b-00a0c93ec93b}') { $usage += 'EFI' }
        elseif ($pt.GptType -eq '{de94bba4-06d1-4d40-a16a-bfd50179d6ac}') { $usage += '回復' }
    }
    $usage = $usage | Select-Object -Unique
    Out-Line ('| {0} | {1} | {2} | {3} | {4} | {5} | {6} | {7} | {8} |' -f $p.DeviceId, $kind, (Cell $p.FriendlyName), (Bytes $p.Size), (Cell $p.SerialNumber), $p.BusType, $p.HealthStatus, $poh, (Cell ($usage -join ', ')))
}
if ($IsAdmin) {
    $bl = @(Get-BitLockerVolume)
    if ($bl.Count -gt 0) {
        Out-Line
        Out-Line ('- BitLocker: ' + (($bl | ForEach-Object { "$($_.MountPoint) $($_.ProtectionStatus)" }) -join ' / '))
    }
}
Out-Line

# ---------------------------------------------------------------- 拡張スロット
Out-Line '## 拡張スロット'
$slots = @(Get-CimInstance Win32_SystemSlot)
if ($slots.Count -gt 0) {
    Out-Line '| スロット | 状態 | 搭載デバイス |'
    Out-Line '|---|---|---|'
    foreach ($s in $slots) {
        $u = switch ([int]$s.CurrentUsage) { 3 { '空き' } 4 { '使用中' } default { '不明' } }
        Out-Line "| $(Cell $s.SlotDesignation) | $u |  |"
    }
    Out-Line
    Out-Line '> [!note] 搭載デバイスはネットワーク・GPU の表とあわせて手動で記入。'
}
Out-Line

# ---------------------------------------------------------------- ネットワーク
Out-Line '## ネットワーク'
Out-Line '| IF | 最大速度 | リンク | チップ | ドライバ | MAC | Local IP | WoL | スイッチ / ポート |'
Out-Line '|---|---|---|---|---|---|---|---|---|'
$nics = @(Get-NetAdapter -Physical | Sort-Object Name)
foreach ($n in $nics) {
    # 最大速度: *SpeedDuplex の選択肢から最大値を取得
    $max = ''
    $sd = Get-NetAdapterAdvancedProperty -Name $n.Name -RegistryKeyword '*SpeedDuplex'
    if ($sd -and $sd.ValidDisplayValues) {
        $best = 0
        foreach ($v in $sd.ValidDisplayValues) {
            if ($v -match '([\d\.]+)\s*(G|M)') {
                $val = [double]$matches[1]; if ($matches[2] -eq 'G') { $val *= 1000 }
                if ($val -gt $best) { $best = $val }
            }
        }
        if ($best -gt 0) { $max = SpeedLabel ($best * 1e6) }
    }
    $link = '未接続'
    if ($n.Status -eq 'Up') { $link = SpeedLabel $n.ReceiveLinkSpeed }
    $ips = @(Get-NetIPAddress -InterfaceIndex $n.ifIndex -AddressFamily IPv4 | ForEach-Object { "$($_.IPAddress)/$($_.PrefixLength)" })
    $pm = Get-NetAdapterPowerManagement -Name $n.Name
    $wol = ''
    if ($pm) { $wol = switch ("$($pm.WakeOnMagicPacket)") { 'Enabled' { '有効' } 'Disabled' { '無効' } 'Unsupported' { '非対応' } default { "$($pm.WakeOnMagicPacket)" } } }
    $mac = ($n.MacAddress -replace '-', ':').ToLower()
    Out-Line ('| {0} | {1} | {2} | {3} | {4} | {5} | {6} | {7} |  |' -f (Cell $n.Name), $max, $link, (Cell $n.InterfaceDescription), (Cell "$($n.DriverProvider) $($n.DriverVersionString)"), $mac, ($ips -join ', '), $wol)
}
# Hyper-V 仮想スイッチ等（IP が仮想アダプタ側にある場合）
$vnics = @(Get-NetAdapter | Where-Object { $_.InterfaceDescription -match 'Hyper-V Virtual Ethernet' -and $_.Status -eq 'Up' })
foreach ($vn in $vnics) {
    $ips = @(Get-NetIPAddress -InterfaceIndex $vn.ifIndex -AddressFamily IPv4 | ForEach-Object { "$($_.IPAddress)/$($_.PrefixLength)" })
    if ($ips.Count -gt 0) { Out-Line ('| {0} | | | 仮想スイッチ | | | {1} | | |' -f (Cell $vn.Name), ($ips -join ', ')) }
}
$gw = (Get-NetRoute -DestinationPrefix '0.0.0.0/0' | Sort-Object RouteMetric | Select-Object -First 1).NextHop
$dns = @(Get-DnsClientServerAddress -AddressFamily IPv4 | Where-Object { $_.ServerAddresses } | ForEach-Object { $_.ServerAddresses }) | Select-Object -Unique
Out-Line
Out-Line "- Gateway: $gw / DNS: $($dns -join ', ')"
$isp = ''; if ($env:SVINV_ISP) { $isp = "（$($env:SVINV_ISP)）" }
if ($env:SVINV_GLOBALIP -eq '1') {
    $gip = ''; try { $gip = (Invoke-RestMethod -Uri 'https://api.ipify.org' -TimeoutSec 5 -ErrorAction Stop) } catch {}
    Out-Line "- Global: $gip$isp"
} else {
    Out-Line "- Global: \*\*\*.\*\*\*.\*\*\*.\*\*\*$isp"
}
$ts = Join-Path $env:ProgramFiles 'Tailscale\tailscale.exe'
if (Test-Path $ts) { Out-Line "- Tailscale: $((& $ts ip -4) | Select-Object -First 1)" } else { Out-Line '- Tailscale: 未インストール' }
Out-Line

# ---------------------------------------------------------------- ソフトウェア
Out-Line '## ソフトウェア'
Out-Line "- OS: $OsName $OsDetail（$($osi.OSArchitecture)）"
if ($osi.InstallDate) { Out-Line "- インストール日: $(([datetime]$osi.InstallDate).ToString('yyyy-MM-dd'))" }
$up = (Get-Date) - [datetime]$osi.LastBootUpTime
Out-Line ('- 稼働時間: {0}日 {1}時間' -f $up.Days, $up.Hours)
if ($cs.PartOfDomain) { Out-Line "- ドメイン: $($cs.Domain)" } else { Out-Line "- ワークグループ: $($cs.Workgroup)" }
Out-Line

if (Get-Command Get-VM -ErrorAction SilentlyContinue) {
    $vms = @(Get-VM)
    Out-Line '### 稼働VM（Hyper-V）'
    if ($vms.Count -gt 0) {
        Out-Line '| 名前 | 状態 | vCPU | メモリ |'
        Out-Line '|---|---|---|---|'
        foreach ($vm in $vms) { Out-Line ('| {0} | {1} | {2} | {3:N1}GiB |' -f (Cell $vm.Name), $vm.State, $vm.ProcessorCount, ($vm.MemoryStartup / 1GB)) }
    } else { Out-Line 'なし' }
    Out-Line
}
$wsl = Join-Path $env:WINDIR 'System32\wsl.exe'
if (Test-Path $wsl) {
    $dist = @((& $wsl -l -q 2>$null) | ForEach-Object { ($_ -replace "`0", '').Trim() } | Where-Object { $_ })
    if ($dist.Count -gt 0) { Out-Line "- WSL: $($dist -join ', ')"; Out-Line }
}

# ---------------------------------------------------------------- BIOS / ファームウェア
Out-Line '## BIOS設定'
$fw = $env:firmware_type; if (-not $fw) { $fw = '不明' }
Out-Line "- ブートモード: $fw"
$secure = '不明（要管理者）'
if ($IsAdmin) {
    try { if (Confirm-SecureBootUEFI -ErrorAction Stop) { $secure = '有効' } else { $secure = '無効' } } catch { $secure = '非対応（Legacy）' }
}
Out-Line "- Secure Boot: $secure"
$vt = '無効'
if ($cs.HypervisorPresent) { $vt = '有効（ハイパーバイザー稼働中）' }
elseif ($cpus[0].VirtualizationFirmwareEnabled) { $vt = '有効' }
Out-Line "- VT-x / AMD-V: $vt"
Out-Line '- VT-d / IOMMU: （BIOSで確認）'
$tpmStr = '不明（要管理者）'
if ($IsAdmin) {
    $tpm = Get-CimInstance -Namespace 'root/cimv2/Security/MicrosoftTpm' -ClassName Win32_Tpm
    if ($tpm) { $tpmStr = "あり（TPM $((("$($tpm.SpecVersion)") -split ',')[0].Trim())、有効: $($tpm.IsEnabled_InitialValue)）" } else { $tpmStr = 'なし' }
}
Out-Line "- TPM: $tpmStr"
Out-Line '- AC電源復帰時: （BIOSで確認）'
Out-Line '- Wake on LAN: ネットワーク表の WoL 列を参照'
Out-Line

# ---------------------------------------------------------------- 変更履歴
Out-Line '## 変更履歴'
Out-Line "- $Today collect.ps1 で情報収集"

# ---------------------------------------------------------------- 出力
$md = $sb.ToString()
Write-Output $md
try { Set-Clipboard -Value $md; Write-Host '[info] クリップボードにコピーしました' -ForegroundColor Cyan } catch {}
if ($env:SVINV_NOSAVE -ne '1') {
    $dir = $env:SVINV_OUT
    if (-not $dir) { $dir = [Environment]::GetFolderPath('Desktop') }
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $file = Join-Path $dir "$HostName.md"
    try {
        [IO.File]::WriteAllText($file, $md, (New-Object System.Text.UTF8Encoding $false))
        Write-Host "[info] 保存しました: $file" -ForegroundColor Cyan
    } catch { Write-Host "[warn] 保存できませんでした: $file" -ForegroundColor Yellow }
}
}
