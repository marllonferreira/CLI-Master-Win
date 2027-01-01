"" | Out-Null
try {
    $Host.UI.RawUI.WindowTitle = "CLI Master Win - Carregando..."
    Write-Host ""
    Write-Host "============================================================" -ForegroundColor Cyan
    Write-Host "  CLI Master Win - Carregando sistema, aguarde..." -ForegroundColor Cyan
    Write-Host "============================================================" -ForegroundColor Cyan
}
catch {}
# ==============================================================================
# CLI Master Win - Ferramenta unificada (Modo Local e Remoto via Git)
# Realiza backup/restauracao de drivers, otimizacao, interface e hardware.
# Idioma: Portugues do Brasil (PT-BR) | Requisitos: Windows 10/11 + Admin.
# ==============================================================================

# ==============================================================================
# CONFIGURACOES GLOBAIS E ASSEMBLIES
# ==============================================================================
$script:ToolName = "CLI Master Win"
$script:ToolVersion = "2.5.0"
$script:ThemeChoiceIndex = 0
$script:InitialTabIndex = 1
$script:RestartGui = $false
$script:ErrorLogSeenSig = $null
$script:DownloadsInitialized = $false
$script:DownloadsOnline = $false
$script:DownloadsCatalog = $null

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

try {
    if (-not ([System.Management.Automation.PSTypeName]'Win32Helper').Type) {
        Add-Type @"
using System;
using System.Runtime.InteropServices;

public class Win32Helper {
    [DllImport("kernel32.dll")]
    public static extern IntPtr GetConsoleWindow();

    [DllImport("user32.dll")]
    public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);

    [DllImport("dwmapi.dll")]
    public static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int attrValue, int attrSize);

    public const int SW_HIDE = 0;
    public const int SW_SHOW = 5;
    public const int SW_MINIMIZE = 6;
    public const int DWMWA_USE_IMMERSIVE_DARK_MODE = 20;
}
"@
    }
}
catch {}

# ==============================================================================
# FUNCOES DE AMBIENTE, TEMA E PRIVILEGIOS
# ==============================================================================

function Get-ExecutionMode {
    if (-not [string]::IsNullOrWhiteSpace($PSCommandPath)) {
        return "Local"
    }
    return "Remoto (Git / Shell)"
}

function Write-CliErrorLog {
    param(
        [string]$Context,
        [string]$Message
    )
    try {
        $logPath = Join-Path $env:TEMP "CLI-Master-Win-error.log"
        $stamp = (Get-Date).ToString("yyyy-MM-dd HH:mm:ss")
        $entry = "[$stamp] [$Context] $Message"
        [System.IO.File]::AppendAllText($logPath, $entry + [Environment]::NewLine, [System.Text.Encoding]::UTF8)
    }
    catch {}
}

function Test-IsAdministrator {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = [Security.Principal.WindowsPrincipal]$identity
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function New-SystemRestorePointSafe {
    param([string]$Description = "CLI-Master-Win")
    try {
        reg add "HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore" /v "SystemRestorePointCreationFrequency" /t REG_DWORD /d 0 /f | Out-Null
        Enable-ComputerRestore -Drive $env:SystemDrive -ErrorAction SilentlyContinue
        Checkpoint-Computer -Description $Description -RestorePointType "MODIFY_SETTINGS" -ErrorAction Stop
        return [PSCustomObject]@{ Success = $true; Message = "Ponto de restaura$([char]0x00E7)$([char]0x00E3)o '$Description' criado com sucesso." }
    }
    catch {
        return [PSCustomObject]@{ Success = $false; Message = "Aviso ao criar ponto de restaura$([char]0x00E7)$([char]0x00E3)o: $($_.Exception.Message)" }
    }
}

function Test-WindowsDarkMode {
    try {
        $reg = Get-ItemProperty -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize" -Name "AppsUseLightTheme" -ErrorAction Stop
        return ($reg.AppsUseLightTheme -eq 0)
    }
    catch {
        return $true
    }
}

function Request-AdminElevation {
    $mode = Get-ExecutionMode
    $winDark = Test-WindowsDarkMode
    if ($mode -eq "Local" -and (Test-Path -LiteralPath $PSCommandPath)) {
        $res = Show-ThemedMessageBox `
            -Message "Privil$([char]0x00E9)gios de Administrador s$([char]0x00E3)o obrigat$([char]0x00F3)rios para gerenciar drivers do sistema.`n`nDeseja reiniciar a ferramenta como Administrador agora?" `
            -Title "$($script:ToolName) - Eleva$([char]0x00E7)$([char]0x00E3)o Necess$([char]0x00E1)ria" `
            -Buttons "YesNo" `
            -Icon "Warning" `
            -IsDark $winDark
        if ($res -eq [System.Windows.Forms.DialogResult]::Yes) {
            try {
                $argList = "-NoProfile -ExecutionPolicy Bypass -STA -File `"$PSCommandPath`""
                Start-Process -FilePath "powershell.exe" -ArgumentList $argList -Verb RunAs
                exit 0
            }
            catch {
                $null = Show-ThemedMessageBox `
                    -Message "N$([char]0x00E3)o foi poss$([char]0x00ED)vel elevar automaticamente: $($_.Exception.Message)" `
                    -Title "Erro de Eleva$([char]0x00E7)$([char]0x00E3)o" `
                    -Buttons "OK" `
                    -Icon "Error" `
                    -IsDark $winDark
            }
        }
    }
    else {
        $null = Show-ThemedMessageBox `
            -Message "Voc$([char]0x00EA) est$([char]0x00E1) executando em modo Remoto (Git / Shell) sem privil$([char]0x00E9)gios de Administrador.`n`nFeche este terminal, abra o PowerShell como Administrador e execute o comando novamente." `
            -Title "$($script:ToolName) - Administrador Necess$([char]0x00E1)rio" `
            -Buttons "OK" `
            -Icon "Warning" `
            -IsDark $winDark
    }
}

function Get-SystemMetadata {
    $osInfo = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction SilentlyContinue
    $csInfo = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction SilentlyContinue
    $biosInfo = Get-CimInstance -ClassName Win32_BIOS -ErrorAction SilentlyContinue

    $osCaption = if ($osInfo) { $osInfo.Caption.Trim() } else { [System.Environment]::OSVersion.VersionString }
    $osBuild = if ($osInfo) { $osInfo.BuildNumber } else { [System.Environment]::OSVersion.Version.Build }
    $arch = if ($osInfo) { $osInfo.OSArchitecture } else { $env:PROCESSOR_ARCHITECTURE }
    $hostname = $env:COMPUTERNAME
    $manufacturer = if ($csInfo -and $csInfo.Manufacturer) { $csInfo.Manufacturer.Trim() } else { "Desconhecido" }
    $model = if ($csInfo -and $csInfo.Model) { $csInfo.Model.Trim() } else { "Generico" }
    $serial = if ($biosInfo -and $biosInfo.SerialNumber) { $biosInfo.SerialNumber.Trim() } else { "N/D" }

    return [PSCustomObject]@{
        OSCaption    = $osCaption
        OSBuild      = $osBuild
        Architecture = $arch
        Hostname     = $hostname
        Manufacturer = $manufacturer
        Model        = $model
        SerialNumber = $serial
    }
}

function ConvertTo-SafeFileName {
    param([string]$Name)

    if ([string]::IsNullOrWhiteSpace($Name)) { return "Desconhecido" }
    $invalidChars = [System.IO.Path]::GetInvalidFileNameChars()
    $safe = $Name
    foreach ($ch in $invalidChars) {
        $safe = $safe.Replace($ch, '_')
    }
    $safe = ($safe -replace '\s+', '_').Trim('_')
    if ([string]::IsNullOrWhiteSpace($safe)) { return "Desconhecido" }
    return $safe
}

function Get-AvailableDrives {
    $sysDrive = $env:SystemDrive.TrimEnd('\')
    $disks = Get-CimInstance -ClassName Win32_LogicalDisk -ErrorAction SilentlyContinue |
    Where-Object { $_.DriveType -in @(2, 3) }

    $list = @()
    foreach ($d in $disks) {
        $freeGB = [math]::Round(($d.FreeSpace / 1GB), 1)
        $tipo = switch ($d.DriveType) {
            2 { "Remov$([char]0x00ED)vel/Pendrive" }
            3 { if ($d.DeviceID -eq $sysDrive) { "Sistema" } else { "Disco Local" } }
            default { "Outro" }
        }
        $volName = if ($d.VolumeName) { " [$($d.VolumeName)]" } else { "" }
        $list += [PSCustomObject]@{
            DriveID = $d.DeviceID
            Label   = "$($d.DeviceID)\ ($tipo$volName - $freeGB GB livres)"
            IsSys   = ($d.DeviceID -eq $sysDrive)
        }
    }
    return $list
}

function Resolve-DriverCategory {
    param([string]$ClassName)

    $catVideo = "V$([char]0x00ED)deo"
    $catAudio = "$([char]0x00C1)udio"

    switch -Regex ($ClassName) {
        '^Display$' { return $catVideo }
        '^Net' { return "Rede" }
        '^(MEDIA|AudioEndpoint)$' { return $catAudio }
        '^Bluetooth$' { return "Bluetooth" }
        default { return "Outros" }
    }
}

function Get-ThirdPartyDrivers {
    <#
    .SYNOPSIS
        Lista os drivers de terceiros instalados no sistema com categoria amigavel.
    #>
    $results = @()
    try {
        $drivers = Get-WindowsDriver -Online -ErrorAction Stop
        foreach ($drv in $drivers) {
            $cat = Resolve-DriverCategory -ClassName $drv.ClassName
            $infName = [System.IO.Path]::GetFileName($drv.OriginalFileName)
            $infBase = [System.IO.Path]::GetFileNameWithoutExtension($drv.OriginalFileName)
            $ver = if ($drv.Version) { $drv.Version.ToString() } else { "N/D" }
            $prov = if ($drv.ProviderName) { $drv.ProviderName.Trim() } else { "Desconhecido" }

            $results += [PSCustomObject]@{
                Category     = $cat
                ClassName    = $drv.ClassName
                Provider     = $prov
                InfName      = $infName
                InfBase      = $infBase
                OemInf       = $drv.Driver
                Version      = $ver
                OriginalPath = $drv.OriginalFileName
                DisplayLabel = "[$cat] $prov - $infName (v$ver)"
            }
        }
    }
    catch {}
    return ($results | Sort-Object Category, Provider, InfName)
}

function Get-BackupDriversFromFolder {
    <#
    .SYNOPSIS
        Valida se a pasta (ou subpasta unica imediata) foi criada pelo CLI Master Win e lista os .inf.
    #>
    param([string]$FolderPath)

    $testValidBackup = {
        param([string]$Dir)
        $infoFile = Join-Path -Path $Dir -ChildPath "info-backup.txt"
        if (-not (Test-Path -LiteralPath $infoFile)) { return $false }
        $infoContent = if (Test-Path -LiteralPath $infoFile) { [System.IO.File]::ReadAllText($infoFile, [System.Text.Encoding]::UTF8) } else { "" }
        return ($infoContent -match [regex]::Escape($script:ToolName))
    }

    $resolvedFolder = $FolderPath
    if (-not (& $testValidBackup -Dir $resolvedFolder)) {
        $subDirs = Get-ChildItem -LiteralPath $FolderPath -ErrorAction SilentlyContinue | Where-Object { $_.PSIsContainer }
        $validSubs = @()
        foreach ($sd in $subDirs) {
            if (& $testValidBackup -Dir $sd.FullName) {
                $validSubs += $sd.FullName
            }
        }

        if ($validSubs.Count -eq 1) {
            $resolvedFolder = $validSubs[0]
        }
        elseif ($validSubs.Count -gt 1) {
            return [PSCustomObject]@{
                Valid          = $false
                ResolvedFolder = $FolderPath
                Reason         = "Foram encontrados $($validSubs.Count) backups nesta pasta.`nSelecione diretamente a subpasta espec$([char]0x00ED)fica do computador desejado."
                Drivers        = @()
            }
        }
        else {
            return [PSCustomObject]@{
                Valid          = $false
                ResolvedFolder = $FolderPath
                Reason         = "Arquivo 'info-backup.txt' v$([char]0x00E1)lido do $($script:ToolName) n$([char]0x00E3)o encontrado nesta pasta."
                Drivers        = @()
            }
        }
    }

    $infFiles = Get-ChildItem -LiteralPath $resolvedFolder -Recurse -Filter "*.inf" -ErrorAction SilentlyContinue
    $drivers = @()
    foreach ($f in $infFiles) {
        $rawHead = (Get-Content -LiteralPath $f.FullName -TotalCount 40 -ErrorAction SilentlyContinue) -join "`n"
        $cls = if ($rawHead -match '(?im)^\s*Class\s*=\s*([^\r\n;]+)') { $matches[1].Trim() } else { "Outros" }
        $prov = if ($rawHead -match '(?im)^\s*Provider\s*=\s*([^\r\n;]+)') { $matches[1].Trim().Trim('"').Trim('%') } else { $f.Directory.Name }
        $cat = Resolve-DriverCategory -ClassName $cls

        $drivers += [PSCustomObject]@{
            Category     = $cat
            ClassName    = $cls
            Provider     = $prov
            InfName      = $f.Name
            FullPath     = $f.FullName
            DisplayLabel = "[$cat] $prov - $($f.Name)"
        }
    }

    $bkpBrand = ""
    $bkpModel = ""
    try {
        $resolvedInfoFile = Join-Path -Path $resolvedFolder -ChildPath "info-backup.txt"
        if (Test-Path -LiteralPath $resolvedInfoFile) {
            $infoRaw = [System.IO.File]::ReadAllText($resolvedInfoFile, [System.Text.Encoding]::UTF8)
            if ($infoRaw -match '(?im)^\s*Marca\s*:\s*([^\r\n]+)') { $bkpBrand = $matches[1].Trim() }
            if ($infoRaw -match '(?im)^\s*Modelo\s*:\s*([^\r\n]+)') { $bkpModel = $matches[1].Trim() }
        }
    }
    catch {}

    return [PSCustomObject]@{
        Valid          = $true
        ResolvedFolder = $resolvedFolder
        Reason         = "OK"
        Brand          = $bkpBrand
        Model          = $bkpModel
        Drivers        = ($drivers | Sort-Object Category, Provider, InfName)
    }
}

# ==============================================================================
# MOTOR DE BUSCA E INSTALACAO CONTROLADA DE DRIVERS (WINDOWS UPDATE API)
# ==============================================================================

function Test-InternetConnectionFast {
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $uNet = "http://" + "www." + "msftconnecttest.com" + "/connecttest.txt"
        $req = [System.Net.HttpWebRequest]::Create($uNet)
        $req.Method = "GET"
        $req.Timeout = 3000
        $req.ReadWriteTimeout = 3000
        $req.AllowAutoRedirect = $false
        $resp = $req.GetResponse()
        $code = [int]$resp.StatusCode
        $resp.Close()
        return ($code -ge 200 -and $code -lt 400)
    }
    catch {
        return $false
    }
}

function Resolve-WuDriverCategory {
    param([string]$DriverClass, [string]$Title)

    $catVideo = "V$([char]0x00ED)deo"
    $catAudio = "$([char]0x00C1)udio"
    $raw = "$DriverClass $Title"

    if ($DriverClass -match '(?i)\bFirmware\b' -or $raw -match '(?i)\b(Firmware|System Firmware|UEFI|BIOS)\b') { return "Firmware / BIOS" }
    if ($raw -match '(?i)\b(Display|Video|Graphics|NVIDIA|Radeon|GeForce|HD Graphics|UHD Graphics|Iris)\b') { return $catVideo }
    if ($raw -match '(?i)\b(Net|Networking|Ethernet|LAN|Wi-?Fi|Wireless|WLAN|802\.11)\b') { return "Rede" }
    if ($raw -match '(?i)\b(MEDIA|Sound|Audio|Realtek.*Audio|High Definition Audio)\b') { return $catAudio }
    if ($raw -match '(?i)\bBluetooth\b') { return "Bluetooth" }
    return "Outros"
}

function Get-WindowsUpdateOriginalState {
    $wuPolPath = "HKLM:\SOFTWARE\Policies\Microsoft\WindowsUpdate"
    $auPath = "HKLM:\SOFTWARE\Policies\Microsoft\WindowsUpdate\AU"
    $uxPath = "HKLM:\SOFTWARE\Microsoft\WindowsUpdate\UX\Settings"

    $svc = Get-Service -Name "wuauserv" -ErrorAction SilentlyContinue
    $startType = if ($svc) { "$($svc.StartType)" } else { "Manual" }
    $status = if ($svc) { "$($svc.Status)" } else { "Stopped" }

    $wuPolVals = @{}
    if (Test-Path -LiteralPath $wuPolPath) {
        $pWu = Get-ItemProperty -LiteralPath $wuPolPath -ErrorAction SilentlyContinue
        if ($null -ne $pWu.DisableWindowsUpdateAccess) { $wuPolVals["DisableWindowsUpdateAccess"] = $pWu.DisableWindowsUpdateAccess }
    }

    $auVals = @{}
    if (Test-Path -LiteralPath $auPath) {
        $props = Get-ItemProperty -LiteralPath $auPath -ErrorAction SilentlyContinue
        foreach ($n in @("NoAutoUpdate", "AUOptions")) {
            if ($null -ne $props.$n) { $auVals[$n] = $props.$n }
        }
    }

    $pauseNames = @(
        "FlightSettingsMaxPauseDays",
        "PauseUpdatesStartTime", "PauseUpdatesExpiryTime",
        "PauseFeatureUpdatesStartTime", "PauseFeatureUpdatesEndTime",
        "PauseQualityUpdatesStartTime", "PauseQualityUpdatesEndTime"
    )
    $uxVals = @{}
    if (Test-Path -LiteralPath $uxPath) {
        $propsUx = Get-ItemProperty -LiteralPath $uxPath -ErrorAction SilentlyContinue
        foreach ($n in $pauseNames) {
            if ($null -ne $propsUx.$n) { $uxVals[$n] = $propsUx.$n }
        }
    }

    $pauseDateStr = $null
    if ($uxVals.ContainsKey("PauseUpdatesExpiryTime")) {
        try {
            $dt = [datetime]::Parse($uxVals["PauseUpdatesExpiryTime"])
            if ($dt -gt (Get-Date)) { $pauseDateStr = $dt.ToString("dd/MM/yyyy") }
        }
        catch {}
    }

    return [PSCustomObject]@{
        StartType    = $startType
        Status       = $status
        WuPolValues  = $wuPolVals
        AuValues     = $auVals
        UxValues     = $uxVals
        PauseNames   = $pauseNames
        PauseDateStr = $pauseDateStr
    }
}

function Enable-WindowsUpdateControlledMode {
    param($OrigState)

    $wuPolReg = "HKLM\SOFTWARE\Policies\Microsoft\WindowsUpdate"
    $auReg = "HKLM\SOFTWARE\Policies\Microsoft\WindowsUpdate\AU"
    $uxReg = "HKLM\SOFTWARE\Microsoft\WindowsUpdate\UX\Settings"

    reg delete $wuPolReg /v "DisableWindowsUpdateAccess" /f 2>$null | Out-Null
    reg add $auReg /v "NoAutoUpdate" /t REG_DWORD /d 0 /f | Out-Null
    reg add $auReg /v "AUOptions" /t REG_DWORD /d 2 /f | Out-Null

    foreach ($n in $OrigState.PauseNames) {
        reg delete $uxReg /v $n /f 2>$null | Out-Null
    }

    if ($OrigState.StartType -eq "Disabled") {
        Set-Service -Name "wuauserv" -StartupType Manual -ErrorAction SilentlyContinue
    }
    Start-Service -Name "wuauserv" -ErrorAction Stop
}

function Restore-WindowsUpdateState {
    param($OrigState)

    if (-not $OrigState) { return }
    $wuPolReg = "HKLM\SOFTWARE\Policies\Microsoft\WindowsUpdate"
    $auReg = "HKLM\SOFTWARE\Policies\Microsoft\WindowsUpdate\AU"
    $uxReg = "HKLM\SOFTWARE\Microsoft\WindowsUpdate\UX\Settings"

    if ($OrigState.WuPolValues -and $OrigState.WuPolValues.ContainsKey("DisableWindowsUpdateAccess")) {
        reg add $wuPolReg /v "DisableWindowsUpdateAccess" /t REG_DWORD /d $OrigState.WuPolValues["DisableWindowsUpdateAccess"] /f | Out-Null
    }
    else {
        reg delete $wuPolReg /v "DisableWindowsUpdateAccess" /f 2>$null | Out-Null
    }

    foreach ($n in @("NoAutoUpdate", "AUOptions")) {
        if ($OrigState.AuValues.ContainsKey($n)) {
            reg add $auReg /v $n /t REG_DWORD /d $OrigState.AuValues[$n] /f | Out-Null
        }
        else {
            reg delete $auReg /v $n /f 2>$null | Out-Null
        }
    }

    foreach ($n in $OrigState.PauseNames) {
        if ($OrigState.UxValues.ContainsKey($n)) {
            $rType = if ($n -eq "FlightSettingsMaxPauseDays") { "REG_DWORD" } else { "REG_SZ" }
            reg add $uxReg /v $n /t $rType /d $OrigState.UxValues[$n] /f | Out-Null
        }
        else {
            reg delete $uxReg /v $n /f 2>$null | Out-Null
        }
    }

    if ($OrigState.Status -eq "Stopped") {
        Stop-Service -Name "wuauserv" -Force -ErrorAction SilentlyContinue
    }
    if ($OrigState.StartType -in @("Automatic", "Manual", "Disabled")) {
        Set-Service -Name "wuauserv" -StartupType $OrigState.StartType -ErrorAction SilentlyContinue
    }
}

function Search-WindowsUpdateDrivers {
    $session = New-Object -ComObject Microsoft.Update.Session
    $searcher = $session.CreateUpdateSearcher()
    $searchResult = $searcher.Search("IsInstalled=0 and Type='Driver'")
    $updates = $searchResult.Updates

    $rawList = @()
    for ($i = 0; $i -lt $updates.Count; $i++) {
        $u = $updates.Item($i)
        $title = "$($u.Title)".Trim()
        $dClass = if ($u.DriverClass) { "$($u.DriverClass)".Trim() } else { "Geral" }
        $dManuf = if ($u.DriverManufacturer) { "$($u.DriverManufacturer)".Trim() } else { "Microsoft / OEM" }
        $hwId = if ($u.DriverHardwareID) { "$($u.DriverHardwareID)".Trim().ToLower() } else { "" }
        $verDate = [datetime]::MinValue
        $verDateStr = "N/D"
        if ($u.DriverVerDate) {
            try {
                $verDate = [datetime]$u.DriverVerDate
                $verDateStr = $verDate.ToString("dd/MM/yyyy")
            }
            catch {}
        }
        $sizeMB = [math]::Round(($u.MaxDownloadSize / 1MB), 1)
        $cat = Resolve-WuDriverCategory -DriverClass $dClass -Title $title

        $dedupKey = if (-not [string]::IsNullOrWhiteSpace($hwId)) {
            "hwid:$hwId"
        }
        else {
            "title:" + (($title -replace '\s*-\s*\d{1,2}/\d{1,2}/\d{4}.*$', '').Trim().ToLower())
        }

        $rawList += [PSCustomObject]@{
            UpdateId     = $u.Identity.UpdateID
            RevisionNum  = $u.Identity.RevisionNumber
            Title        = $title
            Category     = $cat
            DriverClass  = $dClass
            Manufacturer = $dManuf
            HardwareId   = $hwId
            VerDate      = $verDate
            VerDateStr   = $verDateStr
            SizeMB       = $sizeMB
            DedupKey     = $dedupKey
            DisplayLabel = "[$cat] $title ($verDateStr | $sizeMB MB)"
        }
    }

    # Deduplicacao inteligente: mantem apenas a versao mais recente por HardwareID/Dispositivo
    $grouped = @{}
    foreach ($item in $rawList) {
        $k = $item.DedupKey
        if (-not $grouped.ContainsKey($k)) {
            $grouped[$k] = $item
        }
        else {
            $cur = $grouped[$k]
            if ($item.VerDate -gt $cur.VerDate -or ($item.VerDate -eq $cur.VerDate -and $item.RevisionNum -gt $cur.RevisionNum)) {
                $grouped[$k] = $item
            }
        }
    }

    # Diferencia visualmente dispositivos distintos que compartilham exatamente o mesmo titulo
    $titleCounts = @{}
    foreach ($v in $grouped.Values) {
        $tKey = $v.Title.ToLower()
        if (-not $titleCounts.ContainsKey($tKey)) { $titleCounts[$tKey] = 0 }
        $titleCounts[$tKey]++
    }
    foreach ($v in $grouped.Values) {
        if ($titleCounts[$v.Title.ToLower()] -gt 1 -and -not [string]::IsNullOrWhiteSpace($v.HardwareId)) {
            $hwTag = ($v.HardwareId -replace '^.*\\', '').ToUpper()
            if ($hwTag.Length -gt 22) { $hwTag = $hwTag.Substring(0, 22) }
            $v.DisplayLabel = "[$($v.Category)] $($v.Title) [$hwTag] ($($v.VerDateStr) | $($v.SizeMB) MB)"
        }
    }

    $finalList = @($grouped.Values | Sort-Object Category, Title)
    return [PSCustomObject]@{
        TotalRaw    = $rawList.Count
        FilteredOut = ($rawList.Count - $finalList.Count)
        Drivers     = $finalList
    }
}

# ==============================================================================
# COMPONENTE SELETOR CUSTOMIZADO (100% COMPATIVEL COM TEMA CLARO E ESCURO)
# ==============================================================================

function New-StyledComboBox {
    param(
        [int]$X,
        [int]$Y,
        [int]$Width,
        [int]$Height = 26,
        [System.Drawing.Color]$BgInput,
        [System.Drawing.Color]$FgText,
        [System.Drawing.Color]$BorderColor,
        [System.Drawing.Color]$Accent
    )

    $container = New-Object System.Windows.Forms.Panel
    $container.Location = New-Object System.Drawing.Point($X, $Y)
    $container.Size = New-Object System.Drawing.Size($Width, $Height)
    $container.BackColor = $BorderColor

    $btn = New-Object System.Windows.Forms.Button
    $btn.Location = New-Object System.Drawing.Point(1, 1)
    $btn.Size = New-Object System.Drawing.Size(($Width - 2), ($Height - 2))
    $btn.BackColor = $BgInput
    $btn.ForeColor = $FgText
    $btn.FlatStyle = "Flat"
    $btn.FlatAppearance.BorderSize = 0
    $btn.FlatAppearance.MouseOverBackColor = $BgInput
    $btn.FlatAppearance.MouseDownBackColor = $BgInput
    $btn.TextAlign = [System.Drawing.ContentAlignment]::MiddleLeft
    $btn.Padding = New-Object System.Windows.Forms.Padding(4, 0, 22, 0)
    $container.Controls.Add($btn)

    $lblArrow = New-Object System.Windows.Forms.Label
    $lblArrow.Text = [char]0x25BC
    $lblArrow.ForeColor = $FgText
    $lblArrow.BackColor = $BgInput
    $lblArrow.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
    $lblArrow.Location = New-Object System.Drawing.Point(($Width - 22), 1)
    $lblArrow.Size = New-Object System.Drawing.Size(20, ($Height - 2))
    $container.Controls.Add($lblArrow)
    $lblArrow.BringToFront()

    $menu = New-Object System.Windows.Forms.ContextMenuStrip
    $menu.ShowImageMargin = $false
    $menu.BackColor = $BgInput
    $menu.ForeColor = $FgText

    if (-not ([System.Management.Automation.PSTypeName]'StyledMenuRenderer').Type) {
        Add-Type -WarningAction SilentlyContinue -ReferencedAssemblies System.Windows.Forms, System.Drawing @"
using System.Drawing;
using System.Windows.Forms;

public class StyledMenuRenderer : ToolStripProfessionalRenderer {
    private Color _bg;
    private Color _hover;
    private Color _border;

    public StyledMenuRenderer(Color bg, Color hover, Color border) {
        _bg = bg;
        _hover = hover;
        _border = border;
    }

    protected override void OnRenderToolStripBackground(ToolStripRenderEventArgs e) {
        using (var b = new SolidBrush(_bg)) {
            e.Graphics.FillRectangle(b, e.AffectedBounds);
        }
    }

    protected override void OnRenderToolStripBorder(ToolStripRenderEventArgs e) {
        var rect = new Rectangle(0, 0, e.ToolStrip.Width - 1, e.ToolStrip.Height - 1);
        using (var p = new Pen(_border)) {
            e.Graphics.DrawRectangle(p, rect);
        }
    }

    protected override void OnRenderMenuItemBackground(ToolStripItemRenderEventArgs e) {
        var rect = new Rectangle(1, 0, e.Item.Width - 2, e.Item.Height);
        Color fill = e.Item.Selected ? _hover : e.Item.BackColor;
        using (var b = new SolidBrush(fill)) {
            e.Graphics.FillRectangle(b, rect);
        }
    }

    protected override void OnRenderItemText(ToolStripItemTextRenderEventArgs e) {
        e.TextColor = (e.Item.Selected || e.Item.BackColor == _hover) ? Color.White : e.Item.ForeColor;
        base.OnRenderItemText(e);
    }
}
"@
    }
    $hoverColor = [System.Drawing.Color]::FromArgb(
        [Math]::Min(255, [int]$Accent.R),
        [Math]::Min(255, [int]$Accent.G),
        [Math]::Min(255, [int]$Accent.B)
    )
    $menu.Renderer = New-Object StyledMenuRenderer($BgInput, $hoverColor, $BorderColor)

    $state = [PSCustomObject]@{
        Control       = $container
        Button        = $btn
        Arrow         = $lblArrow
        Menu          = $menu
        Items         = (New-Object System.Collections.ArrayList)
        SelectedIndex = -1
        SelectedItem  = $null
        OnChanged     = $null
    }
    if ($null -ne $script:AllStyledCombos) { [void]$script:AllStyledCombos.Add($state) }

    $state | Add-Member -MemberType ScriptMethod -Name "AddItems" -Value {
        param([array]$List)
        foreach ($item in $List) { [void]$this.Items.Add($item) }
    }
    $state | Add-Member -MemberType ScriptMethod -Name "SetIndex" -Value {
        param([int]$Idx)
        if ($Idx -ge 0 -and $Idx -lt $this.Items.Count) {
            $this.SelectedIndex = $Idx
            $this.SelectedItem = $this.Items[$Idx]
            $this.Button.Text = $this.Items[$Idx].ToString()
        }
    }
    $state | Add-Member -MemberType ScriptMethod -Name "SelectAndNotify" -Value {
        param([int]$Idx)
        if ($Idx -eq $this.SelectedIndex) { return }
        $this.SetIndex($Idx)
        if ($this.OnChanged) { & $this.OnChanged }
    }
    $state | Add-Member -MemberType ScriptMethod -Name "OnSelect" -Value {
        param([scriptblock]$Callback)
        $this.OnChanged = $Callback
    }

    $openMenu = {
        $state.Menu.Items.Clear()
        $state.Menu.MinimumSize = New-Object System.Drawing.Size($Width, 0)
        for ($idx = 0; $idx -lt $state.Items.Count; $idx++) {
            $mi = New-Object System.Windows.Forms.ToolStripMenuItem
            $mi.Text = $state.Items[$idx].ToString()
            $mi.BackColor = if ($idx -eq $state.SelectedIndex) { $Accent } else { $BgInput }
            $mi.ForeColor = if ($idx -eq $state.SelectedIndex) { [System.Drawing.Color]::White } else { $FgText }
            $mi.Tag = [PSCustomObject]@{ State = $state; Idx = $idx }
            $mi.Add_Click({
                    param($s, $e)
                    $s.Tag.State.SelectAndNotify([int]$s.Tag.Idx)
                })
            $state.Menu.Items.Add($mi) | Out-Null
        }
        $pt = $state.Control.PointToScreen((New-Object System.Drawing.Point(0, $state.Control.Height)))
        $state.Menu.Show($pt)
    }.GetNewClosure()

    $btn.Add_Click($openMenu)
    $lblArrow.Add_Click($openMenu)

    return $state
}

# ==============================================================================
# CATALOGO DE OTIMIZACOES WINDOWS (WINSCRIPT + DOCS.WINSCRIPT.CC)
# ==============================================================================

function ConvertTo-FriendlyAppName {
    param([string]$Pattern)
    $raw = ($Pattern -replace '\*', '').Trim()
    if ([string]::IsNullOrWhiteSpace($raw)) { return $Pattern }

    $clean = $raw
    $clean = $clean -replace '^(?i)MicrosoftCorporationII\.', ''
    $clean = $clean -replace '^(?i)MicrosoftWindows\.', ''
    $clean = $clean -replace '^(?i)Microsoft\.Office\.', ''
    $clean = $clean -replace '^(?i)Microsoft\.', ''

    if ($clean -match '\.') {
        $parts = $clean -split '\.'
        if ($parts.Count -eq 2 -and $parts[0] -ieq $parts[1]) {
            $clean = $parts[1]
        }
        elseif ($parts[-1].Length -ge 3) {
            $clean = $parts[-1]
        }
    }

    $clean = $clean -replace '^(?i)Microsoft(?=[A-Z0-9])', ''
    $clean = $clean -replace '^(?i)Windows(?=[A-Z0-9])', ''
    $clean = $clean -replace '[-_]+', ' '
    $clean = [regex]::Replace($clean, '([a-z])([A-Z])', '$1 $2')
    $clean = [regex]::Replace($clean, '([A-Z]+)([A-Z][a-z])', '$1 $2')
    $clean = ($clean -replace '\s+', ' ').Trim()

    if ([string]::IsNullOrWhiteSpace($clean)) { return $raw }
    return $clean
}

function ConvertFrom-DebloatAppScript {
    param(
        [string]$Content,
        [string]$DefaultCommand = 'Remove-Packages -Packages $packages -IncludeProvisioned'
    )
    $items = @()
    $seen = @{}
    if (-not [string]::IsNullOrWhiteSpace($Content)) {
        $arrayMatch = [regex]::Match($Content, '(?is)\$(?:debloatIds|packages)\s*=\s*@\(([\s\S]*?)\)')
        $scanText = if ($arrayMatch.Success) { $arrayMatch.Groups[1].Value } else { $Content }

        $appMatches = [regex]::Matches($scanText, '["'']([^"'']+?)["'']')
        foreach ($m in $appMatches) {
            $val = $m.Groups[1].Value.Trim()
            if ([string]::IsNullOrWhiteSpace($val)) { continue }
            if (-not $arrayMatch.Success -and $val -notmatch '\*') { continue }

            $key = $val.ToLower()
            if (-not $seen.ContainsKey($key)) {
                $seen[$key] = $true
                $items += [PSCustomObject]@{
                    Pattern = $val
                    Label   = (ConvertTo-FriendlyAppName -Pattern $val)
                }
            }
        }
    }

    $execBody = $DefaultCommand
    if (-not [string]::IsNullOrWhiteSpace($Content) -and $Content -match 'TESTE DE SIMULACAO') {
        $stripped = [regex]::Replace($Content, '(?is)\$packages\s*=\s*@\([\s\S]*?\)', '')
        $lines = @($stripped -split "`r?`n" | Where-Object { $t = $_.Trim(); $t -ne "" -and -not $t.StartsWith("#") })
        if ($lines.Count -gt 0) { $execBody = ($lines -join "`r`n") }
    }

    return [PSCustomObject]@{
        Apps        = @($items)
        CommandBody = $execBody
    }
}

function Get-DebloatAppLists {
    $msContent = $null
    $tpContent = $null
    $sourceLabel = "Local (apps)"

    if ((Get-ExecutionMode) -eq "Local") {
        $baseDir = if ($PSScriptRoot) { $PSScriptRoot } elseif ($PSCommandPath) { Split-Path -Parent $PSCommandPath } else { (Get-Location).Path }
        $appsDir = Join-Path $baseDir "apps"
        $msFile = Join-Path $appsDir "microsoft-apps.ps1"
        $tpFile = Join-Path $appsDir "terceiros-apps.ps1"

        if (Test-Path -LiteralPath $msFile -PathType Leaf) {
            try { $msContent = [System.IO.File]::ReadAllText($msFile, [System.Text.Encoding]::UTF8) } catch {}
        }
        if (Test-Path -LiteralPath $tpFile -PathType Leaf) {
            try { $tpContent = [System.IO.File]::ReadAllText($tpFile, [System.Text.Encoding]::UTF8) } catch {}
        }
    }
    else {
        $sourceLabel = "Remoto (GitHub)"
        $baseRaw = ("https://" + "raw." + "githubusercontent.com" + "/marllonferreira/CLI-Master-Win/main/apps")
        try {
            [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
            $respMs = Invoke-WebRequest -Uri "$baseRaw/microsoft-apps.ps1" -Headers @{ "User-Agent" = "CLI-Master-Win" } -UseBasicParsing -TimeoutSec 15 -ErrorAction Stop
            $msContent = [System.Text.Encoding]::UTF8.GetString($respMs.RawContentStream.ToArray())
        }
        catch {}
        try {
            [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
            $respTp = Invoke-WebRequest -Uri "$baseRaw/terceiros-apps.ps1" -Headers @{ "User-Agent" = "CLI-Master-Win" } -UseBasicParsing -TimeoutSec 15 -ErrorAction Stop
            $tpContent = [System.Text.Encoding]::UTF8.GetString($respTp.RawContentStream.ToArray())
        }
        catch {}
    }

    $msParsed = ConvertFrom-DebloatAppScript -Content $msContent
    $tpParsed = ConvertFrom-DebloatAppScript -Content $tpContent

    return @{
        Source           = $sourceLabel
        Microsoft        = @($msParsed.Apps)
        MicrosoftScript  = $msParsed.CommandBody
        ThirdParty       = @($tpParsed.Apps)
        ThirdPartyScript = $tpParsed.CommandBody
    }
}

function Get-DownloadsCatalog {
    $rawContent = $null
    $sourceLabel = "Local (apps)"
    $loadError = $null

    if ((Get-ExecutionMode) -eq "Local") {
        $baseDir = if ($PSScriptRoot) { $PSScriptRoot } elseif ($PSCommandPath) { Split-Path -Parent $PSCommandPath } else { (Get-Location).Path }
        $dlFile = Join-Path (Join-Path $baseDir "apps") "downloads.txt"
        if (Test-Path -LiteralPath $dlFile -PathType Leaf) {
            try { $rawContent = [System.IO.File]::ReadAllText($dlFile, [System.Text.Encoding]::UTF8) }
            catch { $loadError = "Erro ao ler apps\downloads.txt: $($_.Exception.Message)" }
        }
        else {
            $loadError = "Arquivo 'apps\downloads.txt' n$([char]0x00E3)o encontrado nesta pasta local."
        }
    }
    else {
        $sourceLabel = "Remoto (GitHub)"
        $rawUrl = ("https://" + "raw." + "githubusercontent.com" + "/marllonferreira/CLI-Master-Win/main/apps/downloads.txt")
        try {
            [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
            $resp = Invoke-WebRequest -Uri $rawUrl -Headers @{ "User-Agent" = "CLI-Master-Win" } -UseBasicParsing -TimeoutSec 15 -ErrorAction Stop
            $rawContent = [System.Text.Encoding]::UTF8.GetString($resp.RawContentStream.ToArray())
        }
        catch {
            $loadError = "N$([char]0x00E3)o foi poss$([char]0x00ED)vel baixar apps/downloads.txt do GitHub: $($_.Exception.Message)"
        }
    }

    if ($rawContent) { $rawContent = $rawContent.TrimStart([char]0xFEFF) }
    $items = New-Object System.Collections.ArrayList
    if (-not [string]::IsNullOrWhiteSpace($rawContent)) {
        $blocks = [regex]::Split($rawContent, '(?m)^\s*---\s*$')
        foreach ($blk in $blocks) {
            $title = ""
            $cat = ""
            $desc = ""
            $url = ""

            foreach ($ln in ($blk -split "`r?`n")) {
                $t = $ln.Trim()
                if ($t -match '^#\s*T[i\u00ED]tulo\s*:\s*(.+)$') { $title = $matches[1].Trim() }
                elseif ($t -match '^#\s*Categoria\s*:\s*(.+)$') { $cat = $matches[1].Trim() }
                elseif ($t -match '^#\s*Desc(?:ri[c\u00E7][a\u00E3]o)?\s*:\s*(.+)$') { $desc = $matches[1].Trim() }
                elseif ($t -match '^#\s*Url\s*:\s*(.+)$') { $url = $matches[1].Trim() }
            }

            if ([string]::IsNullOrWhiteSpace($title) -or [string]::IsNullOrWhiteSpace($url)) { continue }
            if ($url -notmatch '^https?://') { continue }
            if ([string]::IsNullOrWhiteSpace($cat)) { $cat = "Geral" }
            if ([string]::IsNullOrWhiteSpace($desc)) { $desc = "Nenhuma descri$([char]0x00E7)$([char]0x00E3)o fornecida." }

            [void]$items.Add([PSCustomObject]@{
                Title       = $title
                Category    = $cat
                Description = $desc
                Url         = $url
            })
        }
    }

    $cats = @("Todas") + @($items | ForEach-Object { $_.Category } | Sort-Object -Unique)
    return [PSCustomObject]@{
        Source     = $sourceLabel
        Items      = @($items)
        Categories = @($cats)
        Error      = $loadError
    }
}



function Get-WinScriptHelpersCode {
    return @'
function Remove-Packages {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string[]]$Packages,
        [switch]$IncludeProvisioned
    )

    $provisioned = @()
    if ($IncludeProvisioned) {
        $provisioned = Get-AppxProvisionedPackage -Online
    }

    foreach ($package in $Packages) {
        if ($IncludeProvisioned) {
            $provisionedPackages = @($provisioned | Where-Object DisplayName -like $package)
            foreach ($prov in $provisionedPackages) {
                try {
                    $prov | Remove-AppxProvisionedPackage -Online -ErrorAction Stop | Out-Null
                    Write-Host "Removed AppxProvisionedPackage: '$($prov.DisplayName)'."
                } catch {
                    Write-Host "Failed to remove AppxProvisionedPackage '$($prov.DisplayName)': $($_.Exception.Message)."
                }
            }
        }
        $appxPackages = @(Get-AppxPackage -Name $package -AllUsers -ErrorAction SilentlyContinue)
        foreach ($appx in $appxPackages) {
            try {
                $appx | Remove-AppxPackage -AllUsers -ErrorAction Stop
                Write-Host "Removed AppxPackage: '$($appx.Name)'."
            } catch {
                Write-Host "Failed to remove AppxPackage '$($appx.Name)': $($_.Exception.Message)."
            }
        }
    }
}

function Set-AdapterDns {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][string]$Primary,
        [Parameter(Mandatory)][string]$Secondary
    )

    $dns = @($Primary, $Secondary)
    $adapters = @(Get-NetAdapter -Physical | Where-Object Status -eq 'Up')

    if (-not $adapters) {
        Write-Host 'No active network adapter found.'
        return
    }

    foreach ($adapter in $adapters) {
        $current = @((Get-DnsClientServerAddress -InterfaceAlias $adapter.Name -AddressFamily IPv4).ServerAddresses)
        if (($current -join ',') -eq ($dns -join ',')) {
            Write-Host "$($adapter.Name): $Name DNS is already set."
            continue
        }
        try {
            Set-DnsClientServerAddress -InterfaceAlias $adapter.Name -ServerAddresses $dns -ErrorAction Stop
            Write-Host "$($adapter.Name): DNS set to $Name."
        } catch {
            Write-Host "$($adapter.Name): failed to set DNS: $($_.Exception.Message)"
        }
    }
}

function Set-PowerPlan {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][string]$Guid
    )

    if ((powercfg -getactivescheme) -match $Guid) {
        Write-Host "The '$Name' power plan is already active."
        return
    }

    $pattern = '[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}'
    $list = powercfg -list
    $byName = $list | Where-Object { $_ -match [regex]::Escape("($Name)") } | Select-Object -First 1

    if ($list -match $Guid) {
        $target = $Guid
    } elseif ($byName) {
        $target = [regex]::Match($byName, $pattern).Value
        Write-Host "Found existing '$Name' power plan."
    } else {
        $out = powercfg -duplicatescheme $Guid $Guid 2>&1
        if ($LASTEXITCODE -ne 0) {
            $out = powercfg -duplicatescheme $Guid 2>&1
        }
        if ($LASTEXITCODE -ne 0) {
            Write-Host "Failed to create the '$Name' power plan."
            return
        }
        $target = [regex]::Match("$out", $pattern).Value
        powercfg -changename $target $Name | Out-Null
        Write-Host "Created the '$Name' power plan."
    }

    powercfg -setactive $target
    if ($LASTEXITCODE -eq 0) {
        Write-Host "Activated the '$Name' power plan."
    } else {
        Write-Host "Failed to activate the '$Name' power plan."
    }
}

function Set-RegValue {
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][AllowEmptyString()][string]$Name,
        [AllowNull()][AllowEmptyString()]$Value,
        [ValidateSet('REG_SZ', 'REG_DWORD', 'REG_QWORD', 'REG_EXPAND_SZ', 'REG_MULTI_SZ', 'REG_BINARY')][string]$Type = 'REG_DWORD'
    )

    $Path = $Path -replace '^([A-Z]+):', '$1'
    $n = @(if ($Name -in '', '(Default)') { '/ve' } else { '/v', $Name })
    $out = reg add $Path @n /t $Type /d $(if ($null -eq $Value -or ($Value -is [string] -and $Value -eq '')) { if ($PSVersionTable.PSVersion.Major -ge 7) { '' } else { '""' } } else { $Value }) /f 2>&1

    if ($LASTEXITCODE -ne 0) {
        Write-Host "Failed to set '$Path\$Name' to '$Value': $out" -ForegroundColor Red
    } else {
        Write-Host "Set '$Path\$Name' to '$Value'."
    }
}

function Set-ServiceStartup {
    param(
        [Parameter(Mandatory)][string[]]$Name,
        [Parameter(Mandatory)][ValidateSet('Automatic', 'Manual', 'Disabled')][string]$Type,
        [switch]$Stop
    )

    $start = @{ Automatic = 2; Manual = 3; Disabled = 4 }[$Type]
    foreach ($n in $Name) {
        $services = @(Get-Service -Name $n -ErrorAction SilentlyContinue)
        if (-not $services) {
            Write-Host "Service '$n' not found."
            continue
        }

        foreach ($s in $services) {
            if ($Stop -and $s.Status -ne 'Stopped') {
                try {
                    Stop-Service -InputObject $s -Force -ErrorAction Stop
                    Write-Host "Stopped service '$($s.Name)'."
                } catch {
                    Write-Host "Failed to stop service '$($s.Name)': $($_.Exception.Message)"
                }
            }

            try {
                if ($s.StartType -ne $Type) {
                    Set-Service -Name $s.Name -StartupType $Type -ErrorAction Stop
                    Write-Host "Set service '$($s.Name)' startup type to $($Type.ToLower())."
                }
            } catch {
                Set-RegValue -Path "HKLM\SYSTEM\CurrentControlSet\Services\$($s.Name)" -Name 'Start' -Value $start
            }
        }
    }
}

function Set-TaskState {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)] [string[]]$Name,
        [Parameter(Mandatory)] [ValidateSet('Enable', 'Disable', 'Remove')] [string]$Action
    )

    foreach ($n in $Name) {
        $tasks = @(
            if ($n.EndsWith('\')) {
                Get-ScheduledTask -TaskPath "$n*" -ErrorAction SilentlyContinue
            } elseif ($n.StartsWith('\')) {
                $i = $n.LastIndexOf('\')
                Get-ScheduledTask -TaskPath $n.Substring(0, $i + 1) -TaskName $n.Substring($i + 1) -ErrorAction SilentlyContinue
            } else {
                Get-ScheduledTask -TaskName $n -ErrorAction SilentlyContinue
            }
        )

        if (-not $tasks) {
            continue
        }

        foreach ($t in $tasks) {
            $full = "$($t.TaskPath)$($t.TaskName)"
            try {
                switch ($Action) {
                    'Disable' {
                        if ($t.State -eq 'Disabled') {
                            Write-Host "Task '$full' is already disabled."
                        } else {
                            Disable-ScheduledTask -InputObject $t -ErrorAction Stop | Out-Null
                            Write-Host "Disabled task: '$full'."
                        }
                    }
                    'Enable' {
                        if ($t.State -ne 'Disabled') {
                            Write-Host "Task '$full' is already enabled."
                        } else {
                            Enable-ScheduledTask -InputObject $t -ErrorAction Stop | Out-Null
                            Write-Host "Enabled task: '$full'."
                        }
                    }
                    'Remove' {
                        Unregister-ScheduledTask -InputObject $t -Confirm:$false -ErrorAction Stop
                        Write-Host "Removed task: '$full'."
                    }
                }
            } catch {
                Write-Host "Failed to $($Action.ToLower()) task '$full': $($_.Exception.Message)"
            }
        }
    }
}
'@
}

function ConvertFrom-ScriptHeader {
    param(
        [string]$Content,
        [string]$FileName
    )
    if ($Content) { $Content = $Content.TrimStart([char]0xFEFF) }
    $head = @($Content -split "`r?`n" | Select-Object -First 15)
    $titleLine = $head | Where-Object { $_ -match '^\s*#\s*T[i\u00ED]tulo\s*:' } | Select-Object -First 1
    $descLine = $head | Where-Object { $_ -match '^\s*#\s*Desc(?:ri[c\u00E7][a\u00E3]o)?\s*:' } | Select-Object -First 1
    $title = if ($titleLine) { ($titleLine -replace '^\s*#\s*T[i\u00ED]tulo\s*:\s*', '').Trim() } else { [System.IO.Path]::GetFileNameWithoutExtension($FileName) }
    $desc = if ($descLine) { ($descLine -replace '^\s*#\s*Desc(?:ri[c\u00E7][a\u00E3]o)?\s*:\s*', '').Trim() } else { "Nenhuma descri$([char]0x00E7)$([char]0x00E3)o fornecida pelo script." }
    return [PSCustomObject]@{
        Title       = $title
        Description = $desc
    }
}

function Get-OptimizationProfiles {
    $profiles = @()
    $script:OptimizationProfileLoadError = $null

    if ((Get-ExecutionMode) -eq "Local") {
        $baseDir = if ($PSScriptRoot) { $PSScriptRoot } elseif ($PSCommandPath) { Split-Path -Parent $PSCommandPath } else { (Get-Location).Path }
        $scriptsDir = Join-Path $baseDir "scripts"
        if (-not (Test-Path -LiteralPath $scriptsDir -PathType Container)) {
            $script:OptimizationProfileLoadError = "A pasta 'scripts' n$([char]0x00E3)o foi encontrada em: $scriptsDir"
            return @()
        }

        $files = @(Get-ChildItem -LiteralPath $scriptsDir -Filter "*.ps1" -ErrorAction SilentlyContinue | Where-Object { -not $_.PSIsContainer } | Sort-Object Name)
        foreach ($file in $files) {
            try {
                $content = [System.IO.File]::ReadAllText($file.FullName, [System.Text.Encoding]::UTF8)
                $hdr = ConvertFrom-ScriptHeader -Content $content -FileName $file.Name
                $title = $hdr.Title
                $desc = $hdr.Description

                $profiles += [PSCustomObject]@{
                    Name        = $file.Name
                    Title       = $title
                    Description = $desc
                    Content     = $content
                    Path        = $file.FullName
                    DownloadUrl = $null
                    Source      = "Local (scripts)"
                }
            }
            catch {
                Write-Warning "Falha ao ler '$($file.Name)': $($_.Exception.Message)"
            }
        }
    }
    else {
        $apiUrl = ("https://" + "api." + "github.com" + "/repos/marllonferreira/CLI-Master-Win/contents/scripts")
        try {
            [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
            $headers = @{ "User-Agent" = "CLI-Master-Win"; "Accept" = "application/vnd.github+json" }
            $remoteFiles = @(Invoke-RestMethod -Uri $apiUrl -Headers $headers -TimeoutSec 15 -ErrorAction Stop)

            foreach ($rf in ($remoteFiles | Where-Object { $_.type -eq "file" -and $_.name -match '\.ps1$' } | Sort-Object name)) {
                try {
                    $resp = Invoke-WebRequest -Uri $rf.download_url -Headers @{ "User-Agent" = "CLI-Master-Win" } -UseBasicParsing -TimeoutSec 15 -ErrorAction Stop
                    $content = [System.Text.Encoding]::UTF8.GetString($resp.RawContentStream.ToArray())
                    $hdr = ConvertFrom-ScriptHeader -Content $content -FileName $rf.name
                    $title = $hdr.Title
                    $desc = $hdr.Description

                    $profiles += [PSCustomObject]@{
                        Name        = $rf.name
                        Title       = $title
                        Description = $desc
                        Content     = $content
                        Path        = $null
                        DownloadUrl = $rf.download_url
                        Source      = "Remoto (GitHub)"
                    }
                }
                catch {
                    Write-Warning "Falha ao baixar '$($rf.name)': $($_.Exception.Message)"
                }
            }
        }
        catch {
            $script:OptimizationProfileLoadError = "Falha ao consultar perfis no GitHub: $($_.Exception.Message)"
        }
    }

    return @($profiles)
}

function New-OptimizationScriptFile {
    param(
        [object[]]$Profiles = @(),
        [string]$ProfileContent = "",
        [string]$ProfileTitle = "Acoes selecionadas",
        [string[]]$SelectedMsApps = @(),
        [string]$MsCommandBody = 'Remove-Packages -Packages $packages -IncludeProvisioned',
        [string[]]$Selected3pApps = @(),
        [string]$TpCommandBody = 'Remove-Packages -Packages $packages -IncludeProvisioned',
        [bool]$CreateRestorePoint = $false,
        [bool]$RunMas = $false,
        [bool]$RestartExplorer = $true
    )

    $tempPath = Join-Path $env:TEMP "CLI-Master-Win-Otimizacao.ps1"
    $sb = New-Object System.Text.StringBuilder
    $profList = @($Profiles)
    if ($profList.Count -eq 0 -and -not [string]::IsNullOrWhiteSpace($ProfileContent)) {
        $profList = @([PSCustomObject]@{ Title = $ProfileTitle; Content = $ProfileContent })
    }
    $headerTitle = if ($profList.Count -eq 1) { $profList[0].Title } elseif ($profList.Count -gt 1) { "$($profList.Count) Perfis Selecionados" } else { $ProfileTitle }
    $safeTitle = ($headerTitle -replace "'", "''")

    [void]$sb.AppendLine('# Script temporario gerado pelo CLI Master Win')
    [void]$sb.AppendLine('$ProgressPreference = "SilentlyContinue"')
    [void]$sb.AppendLine('$ErrorActionPreference = "Continue"')
    [void]$sb.AppendLine('try {')
    [void]$sb.AppendLine('    $rawUi = $Host.UI.RawUI')
    [void]$sb.AppendLine('    $maxW = [Math]::Min(105, $rawUi.MaxWindowSize.Width)')
    [void]$sb.AppendLine('    $maxH = [Math]::Min(30, [Math]::Max(20, ($rawUi.MaxWindowSize.Height - 4)))')
    [void]$sb.AppendLine('    if ($rawUi.BufferSize.Width -lt $maxW) { $rawUi.BufferSize = New-Object System.Management.Automation.Host.Size($maxW, [Math]::Max($rawUi.BufferSize.Height, 3000)) }')
    [void]$sb.AppendLine('    $rawUi.WindowSize = New-Object System.Management.Automation.Host.Size($maxW, $maxH)')
    [void]$sb.AppendLine('    $rawUi.WindowPosition = New-Object System.Management.Automation.Host.Coordinates(0, 0)')
    [void]$sb.AppendLine('} catch {}')
    [void]$sb.AppendLine('try {')
    [void]$sb.AppendLine('    Add-Type -AssemblyName System.Windows.Forms -ErrorAction SilentlyContinue')
    [void]$sb.AppendLine('    Add-Type -Name "WinPosHelper" -Namespace "CliOpt" -MemberDefinition ''[DllImport("kernel32.dll")] public static extern IntPtr GetConsoleWindow(); [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow(); [DllImport("user32.dll")] public static extern bool MoveWindow(IntPtr hWnd, int X, int Y, int nWidth, int nHeight, bool bRepaint);'' -ErrorAction SilentlyContinue')
    [void]$sb.AppendLine('    $hWnd = [CliOpt.WinPosHelper]::GetConsoleWindow()')
    [void]$sb.AppendLine('    if ($hWnd -eq [IntPtr]::Zero) { $hWnd = [CliOpt.WinPosHelper]::GetForegroundWindow() }')
    [void]$sb.AppendLine('    if ($hWnd -ne [IntPtr]::Zero) {')
    [void]$sb.AppendLine('        $wa = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea')
    [void]$sb.AppendLine('        $wPx = [Math]::Min($wa.Width, [Math]::Max(820, [int]($wa.Width * 0.65)))')
    [void]$sb.AppendLine('        $hPx = $wa.Height')
    [void]$sb.AppendLine('        $xPx = $wa.Left + [int](($wa.Width - $wPx) / 2)')
    [void]$sb.AppendLine('        $yPx = $wa.Top')
    [void]$sb.AppendLine('        [void][CliOpt.WinPosHelper]::MoveWindow($hWnd, $xPx, $yPx, $wPx, $hPx, $true)')
    [void]$sb.AppendLine('    }')
    [void]$sb.AppendLine('} catch {}')
    [void]$sb.AppendLine('if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { Write-Host "Este script requer privilegios de Administrador." -ForegroundColor Red; Pause; exit }')
    [void]$sb.AppendLine('Clear-Host')
    [void]$sb.AppendLine('Write-Host "============================================================" -ForegroundColor Cyan')
    [void]$sb.AppendLine("Write-Host '  CLI Master Win - $safeTitle' -ForegroundColor Cyan")
    [void]$sb.AppendLine('Write-Host "============================================================" -ForegroundColor Cyan')
    [void]$sb.AppendLine('Write-Host ""')
    [void]$sb.AppendLine((Get-WinScriptHelpersCode))
    [void]$sb.AppendLine("")

    if ($CreateRestorePoint) {
        [void]$sb.AppendLine('Write-Host "-- Criando ponto de restauracao do sistema..." -ForegroundColor Magenta')
        [void]$sb.AppendLine('try {')
        [void]$sb.AppendLine('    reg add "HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore" /v "SystemRestorePointCreationFrequency" /t REG_DWORD /d 0 /f | Out-Null')
        [void]$sb.AppendLine('    Enable-ComputerRestore -Drive $env:SystemDrive -ErrorAction SilentlyContinue')
        [void]$sb.AppendLine('    Checkpoint-Computer -Description "CLI-Master-Win-Otimizacao" -RestorePointType "MODIFY_SETTINGS" -ErrorAction Stop')
        [void]$sb.AppendLine('    Write-Host "Ponto de restauracao criado com sucesso." -ForegroundColor Green')
        [void]$sb.AppendLine('} catch {')
        [void]$sb.AppendLine('    Write-Host "Aviso ao criar ponto de restauracao: $($_.Exception.Message)" -ForegroundColor Yellow')
        [void]$sb.AppendLine('}')
        [void]$sb.AppendLine("")
    }

    $pIdx = 0
    foreach ($pr in $profList) {
        $pIdx++
        $pSafeTitle = ($pr.Title -replace "'", "''")
        $cleanProfile = [regex]::Replace([string]$pr.Content, '[^\x00-\x7F]', '')
        $cleanProfile = [regex]::Replace($cleanProfile, '(?im)^\s*#\s*Script generated by WinScript\s*\r?\n?', '')
        $cleanProfile = [regex]::Replace($cleanProfile, '(?im)^\s*#\s*Check if the script is running as admin\s*\r?\n', '')
        $cleanProfile = [regex]::Replace($cleanProfile, '(?im)^\s*if\s*\(\s*-not\s*\(\[Security\.Principal\.WindowsPrincipal\].*?\bexit\s*\}\s*else\s*\{\s*Clear-Host\s*\}\s*\r?\n?', '')
        $cleanProfile = [regex]::Replace($cleanProfile, '(?im)^\s*Clear-Host\s*\r?\n?', '')
        $cleanProfile = [regex]::Replace($cleanProfile, '(?is)#\s*Helper functions\b.*?function\s+Set-TaskState\s*\{.*?\n\}\s*\r?\n?', '')
        $cleanProfile = [regex]::Replace($cleanProfile, '(?im)^\s*Write-Host\s+["'']--\s*Creating a restore point["''][^\r\n]*\r?\n?', '')
        $cleanProfile = [regex]::Replace($cleanProfile, '(?im)^\s*(?:Enable-ComputerRestore\b[^\r\n]*;\s*)?Checkpoint-Computer\b[^\r\n]*\r?\n?', '')
        $cleanProfile = [regex]::Replace($cleanProfile, '(?im)^\s*Enable-ComputerRestore\b[^\r\n]*\r?\n?', '')
        $cleanProfile = [regex]::Replace($cleanProfile, '(?im)^\s*#\s*Ask for restart\b[^\r\n]*\r?\n?', '')
        $cleanProfile = [regex]::Replace($cleanProfile, '(?im)^\s*do\s*\{\s*Write-Host\s+["'']Restart required\b[^\r\n]*\r?\n?', '')
        $cleanProfile = [regex]::Replace($cleanProfile, '(?im)^\s*#\s*Pause the script\b[^\r\n]*(?:\r?\n\s*Pause\b[^\r\n]*)?\r?\n?', '')
        $cleanProfile = [regex]::Replace($cleanProfile, '(?im)^\s*#\s*Exit the script\b[^\r\n]*(?:\r?\n\s*exit\b[^\r\n]*)?\r?\n?', '')
        $cleanProfile = [regex]::Replace($cleanProfile, '(?im)^\s*Pause\s*\r?\n?', '')
        $cleanProfile = [regex]::Replace($cleanProfile, '(?im)^\s*Restart-Computer\b[^\r\n]*\r?\n?', '')
        $cleanProfile = [regex]::Replace($cleanProfile, '(?im)^\s*Stop-Process\s+-Name\s+["'']?explorer(?:\.exe)?["'']?\b[^\r\n]*\r?\n?', '')
        $cleanProfile = [regex]::Replace($cleanProfile, '(?im)^\s*Start-Process\s+["'']?explorer(?:\.exe)?["'']?\b[^\r\n]*\r?\n?', '')
        $cleanProfile = [regex]::Replace($cleanProfile, '(?im)^\s*exit\s*(?:#.*)?$', '')
        $cleanProfile = $cleanProfile.Trim()
        [void]$sb.AppendLine("Write-Host '-- Executando perfil [$pIdx/$($profList.Count)]: $pSafeTitle' -ForegroundColor Magenta")
        [void]$sb.AppendLine($cleanProfile)
        [void]$sb.AppendLine("")
    }

    if (@($SelectedMsApps).Count -gt 0) {
        $arr = (@($SelectedMsApps | ForEach-Object { "'$($_ -replace "'","''")'" }) -join ",")
        [void]$sb.AppendLine("Write-Host '-- Executando Apps Nativos Microsoft ($(@($SelectedMsApps).Count) pacotes)' -ForegroundColor Magenta")
        [void]$sb.AppendLine("`$packages = @($arr)")
        [void]$sb.AppendLine($MsCommandBody)
        [void]$sb.AppendLine("")
    }

    if (@($Selected3pApps).Count -gt 0) {
        $arr = (@($Selected3pApps | ForEach-Object { "'$($_ -replace "'","''")'" }) -join ",")
        [void]$sb.AppendLine("Write-Host '-- Executando Apps de Terceiros / OEM ($(@($Selected3pApps).Count) pacotes)' -ForegroundColor Magenta")
        [void]$sb.AppendLine("`$packages = @($arr)")
        [void]$sb.AppendLine($TpCommandBody)
        [void]$sb.AppendLine("")
    }

    if ($RunMas) {
        [void]$sb.AppendLine('Write-Host "-- Executando MAS (Microsoft Activation Scripts)..." -ForegroundColor Magenta')
        [void]$sb.AppendLine('irm ("https://" + "get." + "activated.win") | iex')
        [void]$sb.AppendLine("")
    }

    if ($RestartExplorer) {
        [void]$sb.AppendLine('Write-Host "-- Reiniciando Windows Explorer..." -ForegroundColor Yellow')
        [void]$sb.AppendLine('Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue')
        [void]$sb.AppendLine('Start-Process explorer.exe')
    }

    [void]$sb.AppendLine("")
    [void]$sb.AppendLine('Write-Host "============================================================" -ForegroundColor Green')
    [void]$sb.AppendLine('Write-Host "  Execucao finalizada! Revise o log acima." -ForegroundColor Green')
    [void]$sb.AppendLine('Write-Host "============================================================" -ForegroundColor Green')
    [void]$sb.AppendLine('Pause')
    [void]$sb.AppendLine('try { if ($PSCommandPath -and (Test-Path -LiteralPath $PSCommandPath)) { Remove-Item -LiteralPath $PSCommandPath -Force -ErrorAction SilentlyContinue } } catch {}')

    $utf8Bom = New-Object System.Text.UTF8Encoding($true)
    [System.IO.File]::WriteAllText($tempPath, $sb.ToString(), $utf8Bom)
    return $tempPath
}

function Show-DebloatAppsModal {
    param(
        [bool]$IsDark,
        $BgMain, $BgCard, $BgInput, $BgConsole, $FgText, $FgMuted, $BorderCol, $Accent,
        $FontSec, $FontNorm,
        $AllMsApps,
        $All3pApps,
        [hashtable]$SelectedMsMap,
        [hashtable]$Selected3pMap,
        [string]$InitialGroup = "MS"
    )

    $dlg = New-Object System.Windows.Forms.Form
    $dlg.Text = "Escolher Apps para Remo$([char]0x00E7)$([char]0x00E3)o"
    $dlg.Size = New-Object System.Drawing.Size(640, 500)
    $dlg.StartPosition = "CenterParent"
    $dlg.FormBorderStyle = "FixedDialog"
    $dlg.MaximizeBox = $false; $dlg.MinimizeBox = $false
    $dlg.BackColor = $BgMain; $dlg.ForeColor = $FgText; $dlg.Font = $FontNorm

    $dlg.Add_HandleCreated({
            if ($IsDark) {
                try {
                    $val = 1
                    [Win32Helper]::DwmSetWindowAttribute($dlg.Handle, [Win32Helper]::DWMWA_USE_IMMERSIVE_DARK_MODE, [ref]$val, 4) | Out-Null
                }
                catch {}
            }
        })

    $btnGrpMs = New-Object System.Windows.Forms.Button
    $btnGrpMs.Text = "Apps Nativos Microsoft ($($AllMsApps.Count))"
    $btnGrpMs.Location = New-Object System.Drawing.Point(16, 12); $btnGrpMs.Size = New-Object System.Drawing.Size(292, 32)
    $btnGrpMs.FlatStyle = "Flat"; $btnGrpMs.FlatAppearance.BorderSize = 0; $btnGrpMs.Font = $FontSec
    $dlg.Controls.Add($btnGrpMs)

    $btnGrp3p = New-Object System.Windows.Forms.Button
    $btnGrp3p.Text = "Apps de Terceiros / OEM ($($All3pApps.Count))"
    $btnGrp3p.Location = New-Object System.Drawing.Point(316, 12); $btnGrp3p.Size = New-Object System.Drawing.Size(292, 32)
    $btnGrp3p.FlatStyle = "Flat"; $btnGrp3p.FlatAppearance.BorderSize = 0; $btnGrp3p.Font = $FontSec
    $dlg.Controls.Add($btnGrp3p)

    $lblHintApps = New-Object System.Windows.Forms.Label
    $lblHintApps.Text = "Marque apenas os aplicativos que deseja DESINSTALAR do Windows:"
    $lblHintApps.ForeColor = $FgMuted
    $lblHintApps.Location = New-Object System.Drawing.Point(16, 50); $lblHintApps.AutoSize = $true
    $dlg.Controls.Add($lblHintApps)

    $chkApps = New-Object System.Windows.Forms.CheckedListBox
    $chkApps.Location = New-Object System.Drawing.Point(16, 72); $chkApps.Size = New-Object System.Drawing.Size(592, 320)
    $chkApps.BackColor = $BgConsole; $chkApps.ForeColor = $FgText
    $chkApps.BorderStyle = "FixedSingle"; $chkApps.CheckOnClick = $true
    $dlg.Controls.Add($chkApps)

    $btnAllApps = New-Object System.Windows.Forms.Button
    $btnAllApps.Text = "Marcar Todos"; $btnAllApps.BackColor = $BgInput; $btnAllApps.ForeColor = $FgText
    $btnAllApps.FlatStyle = "Flat"; $btnAllApps.FlatAppearance.BorderColor = $BorderCol
    $btnAllApps.Location = New-Object System.Drawing.Point(16, 404); $btnAllApps.Size = New-Object System.Drawing.Size(120, 34)
    $dlg.Controls.Add($btnAllApps)

    $btnNoneApps = New-Object System.Windows.Forms.Button
    $btnNoneApps.Text = "Desmarcar Todos"; $btnNoneApps.BackColor = $BgInput; $btnNoneApps.ForeColor = $FgText
    $btnNoneApps.FlatStyle = "Flat"; $btnNoneApps.FlatAppearance.BorderColor = $BorderCol
    $btnNoneApps.Location = New-Object System.Drawing.Point(144, 404); $btnNoneApps.Size = New-Object System.Drawing.Size(135, 34)
    $dlg.Controls.Add($btnNoneApps)

    $btnOkApps = New-Object System.Windows.Forms.Button
    $btnOkApps.Text = "Confirmar"; $btnOkApps.BackColor = $Accent; $btnOkApps.ForeColor = [System.Drawing.Color]::White
    $btnOkApps.Font = $FontSec; $btnOkApps.FlatStyle = "Flat"; $btnOkApps.FlatAppearance.BorderSize = 0
    $btnOkApps.Location = New-Object System.Drawing.Point(388, 404); $btnOkApps.Size = New-Object System.Drawing.Size(105, 34)
    $dlg.Controls.Add($btnOkApps)

    $btnCancelApps = New-Object System.Windows.Forms.Button
    $btnCancelApps.Text = "Cancelar"; $btnCancelApps.BackColor = $BgInput; $btnCancelApps.ForeColor = $FgText
    $btnCancelApps.FlatStyle = "Flat"; $btnCancelApps.FlatAppearance.BorderColor = $BorderCol
    $btnCancelApps.Location = New-Object System.Drawing.Point(503, 404); $btnCancelApps.Size = New-Object System.Drawing.Size(105, 34)
    $dlg.Controls.Add($btnCancelApps)

    $tempMs = @{}
    foreach ($a in $AllMsApps) { $tempMs[$a.Pattern] = [bool]$SelectedMsMap[$a.Pattern] }
    $temp3p = @{}
    foreach ($a in $All3pApps) { $temp3p[$a.Pattern] = [bool]$Selected3pMap[$a.Pattern] }

    $script:ModalGroup = $InitialGroup
    $script:ModalSync = $false

    $loadModalList = {
        param([string]$Grp)
        $script:ModalGroup = $Grp
        $btnGrpMs.BackColor = if ($Grp -eq "MS") { $Accent } else { $BgCard }
        $btnGrpMs.ForeColor = if ($Grp -eq "MS") { [System.Drawing.Color]::White } else { $FgText }
        $btnGrp3p.BackColor = if ($Grp -eq "3P") { $Accent } else { $BgCard }
        $btnGrp3p.ForeColor = if ($Grp -eq "3P") { [System.Drawing.Color]::White } else { $FgText }

        $script:ModalSync = $true
        $chkApps.Items.Clear()
        $list = if ($Grp -eq "MS") { $AllMsApps } else { $All3pApps }
        $map = if ($Grp -eq "MS") { $tempMs } else { $temp3p }
        foreach ($a in $list) {
            $idx = $chkApps.Items.Add("$($a.Label)   [$($a.Pattern.Trim('*'))]")
            $chkApps.SetItemChecked($idx, [bool]$map[$a.Pattern])
        }
        $script:ModalSync = $false
    }

    $chkApps.Add_ItemCheck({
            param($s, $e)
            if ($script:ModalSync) { return }
            $list = if ($script:ModalGroup -eq "MS") { $AllMsApps } else { $All3pApps }
            $map = if ($script:ModalGroup -eq "MS") { $tempMs } else { $temp3p }
            $key = $list[$e.Index].Pattern
            $map[$key] = ($e.NewValue -eq [System.Windows.Forms.CheckState]::Checked)
        })

    $btnGrpMs.Add_Click({ & $loadModalList -Grp "MS" })
    $btnGrp3p.Add_Click({ & $loadModalList -Grp "3P" })

    $btnAllApps.Add_Click({
            $list = if ($script:ModalGroup -eq "MS") { $AllMsApps } else { $All3pApps }
            $map = if ($script:ModalGroup -eq "MS") { $tempMs } else { $temp3p }
            foreach ($a in $list) { $map[$a.Pattern] = $true }
            & $loadModalList -Grp $script:ModalGroup
        })

    $btnNoneApps.Add_Click({
            $list = if ($script:ModalGroup -eq "MS") { $AllMsApps } else { $All3pApps }
            $map = if ($script:ModalGroup -eq "MS") { $tempMs } else { $temp3p }
            foreach ($a in $list) { $map[$a.Pattern] = $false }
            & $loadModalList -Grp $script:ModalGroup
        })

    $btnOkApps.Add_Click({ $dlg.DialogResult = [System.Windows.Forms.DialogResult]::OK; $dlg.Close() })
    $btnCancelApps.Add_Click({ $dlg.DialogResult = [System.Windows.Forms.DialogResult]::Cancel; $dlg.Close() })

    & $loadModalList -Grp $InitialGroup
    $res = $dlg.ShowDialog()
    if ($res -eq [System.Windows.Forms.DialogResult]::OK) {
        foreach ($a in $AllMsApps) { $SelectedMsMap[$a.Pattern] = $tempMs[$a.Pattern] }
        foreach ($a in $All3pApps) { $Selected3pMap[$a.Pattern] = $temp3p[$a.Pattern] }
        return $true
    }
    return $false
}

function Show-ScriptCodeModal {
    param(
        [string]$ScriptTitle,
        [string]$ScriptFileName,
        [string]$ScriptCode,
        [System.Drawing.Color]$BgMain,
        [System.Drawing.Color]$BgConsole,
        [System.Drawing.Color]$BgInput,
        [System.Drawing.Color]$FgText,
        [System.Drawing.Color]$BorderCol,
        [System.Drawing.Color]$Accent,
        [System.Drawing.Font]$FontNorm,
        [System.Drawing.Font]$FontSec,
        [System.Drawing.Font]$FontMono,
        [bool]$IsDark
    )
    $dlg = New-Object System.Windows.Forms.Form
    $dlg.Text = "C$([char]0x00F3)digo do Script - $ScriptTitle"
    $dlg.Size = New-Object System.Drawing.Size(960, 660)
    $dlg.MinimumSize = New-Object System.Drawing.Size(620, 420)
    $dlg.StartPosition = "CenterParent"; $dlg.FormBorderStyle = "Sizable"
    $dlg.MaximizeBox = $true; $dlg.MinimizeBox = $false
    $dlg.BackColor = $BgMain; $dlg.ForeColor = $FgText; $dlg.Font = $FontNorm
    $dlg.Add_HandleCreated({
            if ($IsDark) {
                try { $val = 1; [Win32Helper]::DwmSetWindowAttribute($dlg.Handle, [Win32Helper]::DWMWA_USE_IMMERSIVE_DARK_MODE, [ref]$val, 4) | Out-Null } catch {}
            }
        })
    $lblHdr = New-Object System.Windows.Forms.Label
    $lblHdr.Text = "$ScriptTitle ($ScriptFileName)"; $lblHdr.Font = $FontSec; $lblHdr.ForeColor = $FgText
    $lblHdr.Location = New-Object System.Drawing.Point(16, 12); $lblHdr.Size = New-Object System.Drawing.Size(910, 22); $lblHdr.Anchor = "Top, Left, Right"
    $dlg.Controls.Add($lblHdr)
    $txtCode = New-Object System.Windows.Forms.TextBox
    $txtCode.Multiline = $true; $txtCode.ReadOnly = $true; $txtCode.ScrollBars = "Both"; $txtCode.WordWrap = $false
    $txtCode.BackColor = $BgConsole; $txtCode.ForeColor = $FgText; $txtCode.BorderStyle = "FixedSingle"; $txtCode.Font = $FontMono
    $txtCode.Location = New-Object System.Drawing.Point(16, 42); $txtCode.Size = New-Object System.Drawing.Size(910, 522); $txtCode.Anchor = "Top, Bottom, Left, Right"
    $txtCode.Text = $ScriptCode; $txtCode.SelectionStart = 0; $txtCode.SelectionLength = 0
    $dlg.Controls.Add($txtCode)
    $btnCopy = New-Object System.Windows.Forms.Button
    $btnCopy.Text = "Copiar C$([char]0x00F3)digo"; $btnCopy.BackColor = $BgInput; $btnCopy.ForeColor = $FgText
    $btnCopy.FlatStyle = "Flat"; $btnCopy.FlatAppearance.BorderColor = $BorderCol
    $btnCopy.Location = New-Object System.Drawing.Point(16, 576); $btnCopy.Size = New-Object System.Drawing.Size(150, 32); $btnCopy.Anchor = "Bottom, Left"
    $btnCopy.Add_Click({ try { [System.Windows.Forms.Clipboard]::SetText($ScriptCode); $btnCopy.Text = "Copiado!" } catch {} })
    $dlg.Controls.Add($btnCopy)
    $btnClose = New-Object System.Windows.Forms.Button
    $btnClose.Text = "Fechar"; $btnClose.BackColor = $Accent; $btnClose.ForeColor = [System.Drawing.Color]::White
    $btnClose.Font = $FontSec; $btnClose.FlatStyle = "Flat"; $btnClose.FlatAppearance.BorderSize = 0
    $btnClose.Location = New-Object System.Drawing.Point(806, 576); $btnClose.Size = New-Object System.Drawing.Size(120, 32); $btnClose.Anchor = "Bottom, Right"
    $btnClose.Add_Click({ $dlg.Close() })
    $dlg.Controls.Add($btnClose)
    [void]$dlg.ShowDialog(); $dlg.Dispose()
}

function Show-ThemedMessageBox {
    param(
        [string]$Message,
        [string]$Title = "CLI Master Win",
        [string]$Buttons = "OK",
        [string]$Icon = "Information",
        [System.Windows.Forms.Form]$Owner = $null,
        [bool]$IsDark = $true
    )

    if ($IsDark) {
        $bgMain = [System.Drawing.Color]::FromArgb(24, 24, 28)
        $bgCard = [System.Drawing.Color]::FromArgb(36, 36, 42)
        $bgInput = [System.Drawing.Color]::FromArgb(48, 48, 56)
        $fgText = [System.Drawing.Color]::FromArgb(242, 242, 247)
        $fgMuted = [System.Drawing.Color]::FromArgb(195, 195, 210)
        $borderCol = [System.Drawing.Color]::FromArgb(75, 75, 88)
        $accent = [System.Drawing.Color]::FromArgb(0, 120, 215)
        $colOk = [System.Drawing.Color]::FromArgb(52, 199, 122)
        $colWarn = [System.Drawing.Color]::FromArgb(235, 175, 45)
        $colErr = [System.Drawing.Color]::FromArgb(235, 95, 95)
    }
    else {
        $bgMain = [System.Drawing.Color]::FromArgb(243, 243, 247)
        $bgCard = [System.Drawing.Color]::FromArgb(255, 255, 255)
        $bgInput = [System.Drawing.Color]::FromArgb(248, 248, 252)
        $fgText = [System.Drawing.Color]::FromArgb(24, 24, 28)
        $fgMuted = [System.Drawing.Color]::FromArgb(75, 75, 88)
        $borderCol = [System.Drawing.Color]::FromArgb(200, 200, 212)
        $accent = [System.Drawing.Color]::FromArgb(0, 103, 192)
        $colOk = [System.Drawing.Color]::FromArgb(16, 137, 62)
        $colWarn = [System.Drawing.Color]::FromArgb(196, 120, 0)
        $colErr = [System.Drawing.Color]::FromArgb(196, 43, 43)
    }

    $titleColor = switch ($Icon) {
        "Warning" { $colWarn }
        "Error" { $colErr }
        "Question" { $accent }
        default { $colOk }
    }

    $fontTitle = New-Object System.Drawing.Font("Segoe UI", 10.5, [System.Drawing.FontStyle]::Bold)
    $fontBtn = New-Object System.Drawing.Font("Segoe UI", 9.5, [System.Drawing.FontStyle]::Bold)
    $fontBody = New-Object System.Drawing.Font("Segoe UI", 9.5, [System.Drawing.FontStyle]::Regular)

    $dlgWidth = 480
    $cardWidth = $dlgWidth - 48
    $textWidth = $cardWidth - 28
    $normMsg = ($Message -replace "`r?`n", "`r`n")
    $measured = [System.Windows.Forms.TextRenderer]::MeasureText(
        $normMsg,
        $fontBody,
        (New-Object System.Drawing.Size($textWidth, 2000)),
        [System.Windows.Forms.TextFormatFlags]::WordBreak
    )
    $bodyHeight = [Math]::Max(40, ($measured.Height + 10))
    $cardHeight = 14 + 26 + $bodyHeight + 14
    $dlgHeight = 14 + $cardHeight + 14 + 34 + 54

    $dlg = New-Object System.Windows.Forms.Form
    $dlg.Text = if ([string]::IsNullOrWhiteSpace($Title)) { "$($script:ToolName)" } else { $Title }
    $dlg.Size = New-Object System.Drawing.Size($dlgWidth, $dlgHeight)
    $dlg.FormBorderStyle = "FixedDialog"
    $dlg.MaximizeBox = $false
    $dlg.MinimizeBox = $false
    $dlg.BackColor = $bgMain
    $dlg.ForeColor = $fgText
    $dlg.Font = $fontBody
    if ($Owner -and -not $Owner.IsDisposed) {
        $dlg.StartPosition = "Manual"
        $dlg.Location = New-Object System.Drawing.Point(
            ($Owner.Location.X + [int](($Owner.Width - $dlgWidth) / 2)),
            ($Owner.Location.Y + [int](($Owner.Height - $dlgHeight) / 2))
        )
    }
    else {
        $dlg.StartPosition = "CenterScreen"
    }

    $dlg.Add_HandleCreated({
            if ($IsDark) {
                try { $val = 1; [Win32Helper]::DwmSetWindowAttribute($dlg.Handle, [Win32Helper]::DWMWA_USE_IMMERSIVE_DARK_MODE, [ref]$val, 4) | Out-Null } catch {}
            }
        })
    $dlg.Add_Paint({
            param($src, $e)
            $pen = New-Object System.Drawing.Pen($borderCol, 1)
            $e.Graphics.DrawRectangle($pen, 0, 0, ($src.ClientSize.Width - 1), ($src.ClientSize.Height - 1))
            $pen.Dispose()
        })

    $pnlBox = New-Object System.Windows.Forms.Panel
    $pnlBox.Location = New-Object System.Drawing.Point(16, 14)
    $pnlBox.Size = New-Object System.Drawing.Size($cardWidth, $cardHeight)
    $pnlBox.BackColor = $bgCard
    $dlg.Controls.Add($pnlBox)

    $lblHdr = New-Object System.Windows.Forms.Label
    $lblHdr.Text = $dlg.Text
    $lblHdr.Font = $fontTitle
    $lblHdr.ForeColor = $titleColor
    $lblHdr.Location = New-Object System.Drawing.Point(14, 12)
    $lblHdr.Size = New-Object System.Drawing.Size($textWidth, 24)
    $pnlBox.Controls.Add($lblHdr)

    $lblMsg = New-Object System.Windows.Forms.Label
    $lblMsg.Text = $normMsg
    $lblMsg.Font = $fontBody
    $lblMsg.ForeColor = $fgMuted
    $lblMsg.Location = New-Object System.Drawing.Point(14, 38)
    $lblMsg.Size = New-Object System.Drawing.Size($textWidth, $bodyHeight)
    $pnlBox.Controls.Add($lblMsg)

    $btnY = 14 + $cardHeight + 14
    $rightX = 16 + $cardWidth

    $newDlgBtn = {
        param([string]$Text, [System.Windows.Forms.DialogResult]$Result, [int]$X, [int]$W, [bool]$Primary)
        $b = New-Object System.Windows.Forms.Button
        $b.Text = $Text
        $b.DialogResult = $Result
        $b.Location = New-Object System.Drawing.Point($X, $btnY)
        $b.Size = New-Object System.Drawing.Size($W, 34)
        $b.FlatStyle = "Flat"
        if ($Primary) {
            $b.BackColor = $accent
            $b.ForeColor = [System.Drawing.Color]::White
            $b.Font = $fontBtn
            $b.FlatAppearance.BorderSize = 0
        }
        else {
            $b.BackColor = $bgInput
            $b.ForeColor = $fgText
            $b.Font = $fontBody
            $b.FlatAppearance.BorderColor = $borderCol
        }
        $dlg.Controls.Add($b)
        return $b
    }

    switch ($Buttons) {
        "YesNo" {
            $btnNo = & $newDlgBtn "N$([char]0x00E3)o" ([System.Windows.Forms.DialogResult]::No) ($rightX - 104) 104 $false
            $btnYes = & $newDlgBtn "Sim" ([System.Windows.Forms.DialogResult]::Yes) ($rightX - 216) 104 $true
            $dlg.AcceptButton = $btnYes
            $dlg.CancelButton = $btnNo
        }
        "YesNoCancel" {
            $btnCancel = & $newDlgBtn "Cancelar" ([System.Windows.Forms.DialogResult]::Cancel) ($rightX - 104) 104 $false
            $btnNo = & $newDlgBtn "N$([char]0x00E3)o" ([System.Windows.Forms.DialogResult]::No) ($rightX - 216) 104 $false
            $btnYes = & $newDlgBtn "Sim" ([System.Windows.Forms.DialogResult]::Yes) ($rightX - 328) 104 $true
            $dlg.AcceptButton = $btnYes
            $dlg.CancelButton = $btnCancel
        }
        default {
            $btnOk = & $newDlgBtn "OK" ([System.Windows.Forms.DialogResult]::OK) ($rightX - 110) 110 $true
            $dlg.AcceptButton = $btnOk
            $dlg.CancelButton = $btnOk
        }
    }

    $res = if ($Owner -and -not $Owner.IsDisposed) { $dlg.ShowDialog($Owner) } else { $dlg.ShowDialog() }
    $dlg.Dispose()
    $fontTitle.Dispose()
    $fontBtn.Dispose()
    $fontBody.Dispose()
    return $res
}


function Show-ErrorLogPromptModal {
    param(
        [string]$LogPath,
        [System.Windows.Forms.Form]$Owner = $null,
        [bool]$IsDark = $true
    )

    if ($IsDark) {
        $bgMain = [System.Drawing.Color]::FromArgb(24, 24, 28)
        $bgCard = [System.Drawing.Color]::FromArgb(36, 36, 42)
        $bgInput = [System.Drawing.Color]::FromArgb(48, 48, 56)
        $fgText = [System.Drawing.Color]::FromArgb(242, 242, 247)
        $fgMuted = [System.Drawing.Color]::FromArgb(195, 195, 210)
        $borderCol = [System.Drawing.Color]::FromArgb(75, 75, 88)
        $accent = [System.Drawing.Color]::FromArgb(0, 120, 215)
        $colWarn = [System.Drawing.Color]::FromArgb(235, 175, 45)
    }
    else {
        $bgMain = [System.Drawing.Color]::FromArgb(243, 243, 247)
        $bgCard = [System.Drawing.Color]::FromArgb(255, 255, 255)
        $bgInput = [System.Drawing.Color]::FromArgb(248, 248, 252)
        $fgText = [System.Drawing.Color]::FromArgb(24, 24, 28)
        $fgMuted = [System.Drawing.Color]::FromArgb(75, 75, 88)
        $borderCol = [System.Drawing.Color]::FromArgb(200, 200, 212)
        $accent = [System.Drawing.Color]::FromArgb(0, 103, 192)
        $colWarn = [System.Drawing.Color]::FromArgb(196, 120, 0)
    }

    $fontTitle = New-Object System.Drawing.Font("Segoe UI", 10.5, [System.Drawing.FontStyle]::Bold)
    $fontBtn = New-Object System.Drawing.Font("Segoe UI", 9.5, [System.Drawing.FontStyle]::Bold)
    $fontBody = New-Object System.Drawing.Font("Segoe UI", 9.5, [System.Drawing.FontStyle]::Regular)

    $dlgWidth = 500
    $cardWidth = $dlgWidth - 48
    $textWidth = $cardWidth - 28
    $msg = "Foram registrados erro(s) nesta sess$([char]0x00E3)o.`r`nArquivo: $LogPath`r`n`r`nO arquivo ser$([char]0x00E1) removido automaticamente ao fechar o programa para n$([char]0x00E3)o deixar lixo no sistema.`r`nDeseja abrir o log antes de encerrar?"
    $measured = [System.Windows.Forms.TextRenderer]::MeasureText(
        $msg,
        $fontBody,
        (New-Object System.Drawing.Size($textWidth, 2000)),
        [System.Windows.Forms.TextFormatFlags]::WordBreak
    )
    $bodyHeight = [Math]::Max(40, ($measured.Height + 10))
    $cardHeight = 14 + 26 + $bodyHeight + 14
    $dlgHeight = 14 + $cardHeight + 14 + 34 + 54

    $dlg = New-Object System.Windows.Forms.Form
    $dlg.Text = "Log de Erros Encontrado"
    $dlg.Size = New-Object System.Drawing.Size($dlgWidth, $dlgHeight)
    $dlg.FormBorderStyle = "FixedDialog"
    $dlg.MaximizeBox = $false
    $dlg.MinimizeBox = $false
    $dlg.ShowInTaskbar = $false
    $dlg.BackColor = $bgMain
    $dlg.ForeColor = $fgText
    $dlg.StartPosition = if ($Owner -and -not $Owner.IsDisposed) { "CenterParent" } else { "CenterScreen" }
    $dlg.Add_HandleCreated({
            if ($IsDark) {
                try {
                    $val = 1
                    [Win32Helper]::DwmSetWindowAttribute($dlg.Handle, [Win32Helper]::DWMWA_USE_IMMERSIVE_DARK_MODE, [ref]$val, 4) | Out-Null
                }
                catch {}
            }
        })
    $dlg.Add_Paint({
            param($s, $e)
            $pen = New-Object System.Drawing.Pen($borderCol, 1)
            $e.Graphics.DrawRectangle($pen, 0, 0, ($s.ClientSize.Width - 1), ($s.ClientSize.Height - 1))
            $pen.Dispose()
        })

    $pnlBox = New-Object System.Windows.Forms.Panel
    $pnlBox.Location = New-Object System.Drawing.Point(16, 14)
    $pnlBox.Size = New-Object System.Drawing.Size($cardWidth, $cardHeight)
    $pnlBox.BackColor = $bgCard
    $pnlBox.Add_Paint({
            param($s, $e)
            $pen = New-Object System.Drawing.Pen($borderCol, 1)
            $e.Graphics.DrawRectangle($pen, 0, 0, ($s.Width - 1), ($s.Height - 1))
            $pen.Dispose()
        })
    $dlg.Controls.Add($pnlBox)

    $lblHdr = New-Object System.Windows.Forms.Label
    $lblHdr.Text = "Log de Erros Encontrado"
    $lblHdr.Font = $fontTitle
    $lblHdr.ForeColor = $colWarn
    $lblHdr.Location = New-Object System.Drawing.Point(14, 12)
    $lblHdr.Size = New-Object System.Drawing.Size($textWidth, 24)
    $pnlBox.Controls.Add($lblHdr)

    $lblMsg = New-Object System.Windows.Forms.Label
    $lblMsg.Text = $msg
    $lblMsg.Font = $fontBody
    $lblMsg.ForeColor = $fgMuted
    $lblMsg.Location = New-Object System.Drawing.Point(14, 38)
    $lblMsg.Size = New-Object System.Drawing.Size($textWidth, $bodyHeight)
    $pnlBox.Controls.Add($lblMsg)

    $btnY = 14 + $cardHeight + 14
    $rightX = 16 + $cardWidth

    $btnClose = New-Object System.Windows.Forms.Button
    $btnClose.Text = "Fechar e Limpar"
    $btnClose.DialogResult = [System.Windows.Forms.DialogResult]::No
    $btnClose.Location = New-Object System.Drawing.Point(($rightX - 128), $btnY)
    $btnClose.Size = New-Object System.Drawing.Size(128, 34)
    $btnClose.FlatStyle = "Flat"
    $btnClose.BackColor = $bgInput
    $btnClose.ForeColor = $fgText
    $btnClose.Font = $fontBody
    $btnClose.FlatAppearance.BorderColor = $borderCol
    $dlg.Controls.Add($btnClose)

    $btnView = New-Object System.Windows.Forms.Button
    $btnView.Text = "Ver Log"
    $btnView.DialogResult = [System.Windows.Forms.DialogResult]::Yes
    $btnView.Location = New-Object System.Drawing.Point(($rightX - 246), $btnY)
    $btnView.Size = New-Object System.Drawing.Size(110, 34)
    $btnView.FlatStyle = "Flat"
    $btnView.BackColor = $accent
    $btnView.ForeColor = [System.Drawing.Color]::White
    $btnView.Font = $fontBtn
    $btnView.FlatAppearance.BorderSize = 0
    $dlg.Controls.Add($btnView)

    $dlg.AcceptButton = $btnView

    $res = if ($Owner -and -not $Owner.IsDisposed) { $dlg.ShowDialog($Owner) } else { $dlg.ShowDialog() }
    $dlg.Dispose()
    $fontTitle.Dispose()
    $fontBtn.Dispose()
    $fontBody.Dispose()
    return $res
}

# ==============================================================================
# MOTOR DE DIAGNOSTICO DE TELA AZUL (BSOD) - 100% NATIVO
# ==============================================================================

function Get-BsodCatalog {
    $c = @{}
    $c["0x0000000A"] = @{ Name = "IRQL_NOT_LESS_OR_EQUAL"; Category = "Driver / RAM"; Summary = "Um driver ou servi$([char]0x00E7)o tentou acessar uma regi$([char]0x00E3)o inv$([char]0x00E1)lida da mem$([char]0x00F3)ria."; Cause = "Driver incompat$([char]0x00ED)vel/desatualizado, erro de mem$([char]0x00F3)ria RAM ou overclock inst$([char]0x00E1)vel."; Action = "Atualize drivers (rede, v$([char]0x00ED)deo, chipset), desative overclock/XMP e teste a mem$([char]0x00F3)ria RAM." }
    $c["0x0000001A"] = @{ Name = "MEMORY_MANAGEMENT"; Category = "Mem$([char]0x00F3)ria RAM"; Summary = "Erro grave no gerenciamento de mem$([char]0x00F3)ria virtual ou f$([char]0x00ED)sica do Windows."; Cause = "Pente de RAM com defeito, mau contato no slot, perfil XMP inst$([char]0x00E1)vel ou falha rara no SSD/pagefile."; Action = "Teste um pente por vez, limpe os contatos, rode MemTest86 ou Diagn$([char]0x00F3)stico de Mem$([char]0x00F3)ria do Windows." }
    $c["0x0000001E"] = @{ Name = "KMODE_EXCEPTION_NOT_HANDLED"; Category = "Driver / Kernel"; Summary = "Um programa em modo kernel gerou uma exce$([char]0x00E7)$([char]0x00E3)o n$([char]0x00E3)o tratada."; Cause = "Driver defeituoso, antiv$([char]0x00ED)rus em conflito, software de baixo n$([char]0x00ED)vel ou instabilidade de RAM."; Action = "Verifique drivers instalados recentemente, atualize BIOS/chipset e teste a RAM." }
    $c["0x00000024"] = @{ Name = "NTFS_FILE_SYSTEM"; Category = "Disco / Sistema de Arquivos"; Summary = "Falha no driver do sistema de arquivos NTFS."; Cause = "Setores defeituosos no HD/SSD, cabo SATA ruim ou corrup$([char]0x00E7)$([char]0x00E3)o do sistema de arquivos."; Action = "Verifique S.M.A.R.T. no CrystalDiskInfo, troque o cabo SATA e execute chkdsk /f /r." }
    $c["0x0000003B"] = @{ Name = "SYSTEM_SERVICE_EXCEPTION"; Category = "Driver / Sistema"; Summary = "Erro ao executar uma rotina privilegiada de servi$([char]0x00E7)o do sistema."; Cause = "Driver de v$([char]0x00ED)deo, antiv$([char]0x00ED)rus, software de monitoramento ou atualiza$([char]0x00E7)$([char]0x00E3)o defeituosa."; Action = "Atualize/reinstale o driver de v$([char]0x00ED)deo e execute SFC /scannow e DISM." }
    $c["0x0000004E"] = @{ Name = "PFN_LIST_CORRUPT"; Category = "Mem$([char]0x00F3)ria RAM"; Summary = "A lista de p$([char]0x00E1)ginas de mem$([char]0x00F3)ria (PFN) foi corrompida."; Cause = "Geralmente falha f$([char]0x00ED)sica em pente de RAM ou driver corrompendo endere$([char]0x00E7)os de mem$([char]0x00F3)ria."; Action = "Rode teste completo de RAM (MemTest86) e remova drivers instalados recentemente." }
    $c["0x00000050"] = @{ Name = "PAGE_FAULT_IN_NONPAGED_AREA"; Category = "RAM / Driver"; Summary = "Refer$([char]0x00EA)ncia a um endere$([char]0x00E7)o de mem$([char]0x00F3)ria inv$([char]0x00E1)lido que n$([char]0x00E3)o podia ser paginado."; Cause = "RAM defeituosa, driver incompat$([char]0x00ED)vel, antiv$([char]0x00ED)rus ou erro em disco/pagefile."; Action = "Teste a RAM, verifique a sa$([char]0x00FA)de do SSD/HD e rode chkdsk / SFC." }
    $c["0x0000007A"] = @{ Name = "KERNEL_DATA_INPAGE_ERROR"; Category = "Disco / SATA / NVMe"; Summary = "O Windows n$([char]0x00E3)o conseguiu ler uma p$([char]0x00E1)gina de dados do arquivo de pagina$([char]0x00E7)$([char]0x00E3)o no disco."; Cause = "SSD/HD falhando, cabo SATA frouxo/defeituoso, bad blocks ou RAM ruim."; Action = "Cheque S.M.A.R.T. no CrystalDiskInfo imediatamente e fa$([char]0x00E7)a backup dos dados." }
    $c["0x0000007B"] = @{ Name = "INACCESSIBLE_BOOT_DEVICE"; Category = "Boot / Disco"; Summary = "O Windows perdeu acesso ao disco ou parti$([char]0x00E7)$([char]0x00E3)o de inicializa$([char]0x00E7)$([char]0x00E3)o."; Cause = "Modo AHCI/RAID/IDE alterado na BIOS, driver NVMe/RST ausente, SSD desconectado ou falhando."; Action = "Confira ordem de boot e modo SATA (AHCI/VMD) na BIOS e teste o SSD/HD." }
    $c["0x0000007E"] = @{ Name = "SYSTEM_THREAD_EXCEPTION_NOT_HANDLED"; Category = "Driver / Sistema"; Summary = "Uma thread do sistema gerou uma exce$([char]0x00E7)$([char]0x00E3)o n$([char]0x00E3)o capturada."; Cause = "Driver desatualizado ou incompat$([char]0x00ED)vel (frequentemente GPU, rede ou $([char]0x00E1)udio)."; Action = "Atualize drivers em modo seguro, verifique espa$([char]0x00E7)o em disco e teste a RAM." }
    $c["0x0000007F"] = @{ Name = "UNEXPECTED_KERNEL_MODE_TRAP"; Category = "Hardware / CPU / RAM"; Summary = "A CPU gerou uma armadilha (trap) que o kernel n$([char]0x00E3)o conseguiu tratar."; Cause = "Hardware defeituoso (RAM/CPU/placa-m$([char]0x00E3)e), superaquecimento ou overclock."; Action = "Verifique temperaturas, remova overclock e teste mem$([char]0x00F3)ria RAM." }
    $c["0x0000009F"] = @{ Name = "DRIVER_POWER_STATE_FAILURE"; Category = "Driver / Energia"; Summary = "Um driver n$([char]0x00E3)o respondeu corretamente a uma mudan$([char]0x00E7)a de estado de energia."; Cause = "Driver de chipset, rede Wi-Fi, GPU ou USB travando ao suspender/desligar."; Action = "Desative Inicializa$([char]0x00E7)$([char]0x00E3)o R$([char]0x00E1)pida, atualize drivers de energia/chipset/GPU e revise o plano de energia." }
    $c["0x000000A5"] = @{ Name = "ACPI_BIOS_ERROR"; Category = "BIOS / Placa-M$([char]0x00E3)e"; Summary = "A BIOS/UEFI n$([char]0x00E3)o atende corretamente ao padr$([char]0x00E3)o de energia ACPI."; Cause = "BIOS desatualizada, configura$([char]0x00E7)$([char]0x00E3)o errada na BIOS ou defeito na placa-m$([char]0x00E3)e."; Action = "Restaure padr$([char]0x00F5)es de f$([char]0x00E1)brica da BIOS e atualize a vers$([char]0x00E3)o UEFI." }
    $c["0x000000BE"] = @{ Name = "ATTEMPTED_WRITE_TO_READONLY_MEMORY"; Category = "Driver / RAM"; Summary = "Um driver tentou gravar em uma $([char]0x00E1)rea de mem$([char]0x00F3)ria somente leitura."; Cause = "Driver com bug ou incompat$([char]0x00ED)vel com a vers$([char]0x00E3)o atual do Windows."; Action = "Atualize ou reverta drivers recentes (especialmente antiv$([char]0x00ED)rus e utilit$([char]0x00E1)rios de fabricante)." }
    $c["0x000000C2"] = @{ Name = "BAD_POOL_CALLER"; Category = "Driver / Mem$([char]0x00F3)ria"; Summary = "Um driver fez uma requisi$([char]0x00E7)$([char]0x00E3)o inv$([char]0x00E1)lida ao pool de mem$([char]0x00F3)ria do kernel."; Cause = "Driver defeituoso, antiv$([char]0x00ED)rus ou software de virtualiza$([char]0x00E7)$([char]0x00E3)o em conflito."; Action = "Atualize drivers e teste remover softwares instalados pouco antes da falha." }
    $c["0x000000C4"] = @{ Name = "DRIVER_VERIFIER_DETECTED_VIOLATION"; Category = "Driver"; Summary = "O Verificador de Driver detectou uma viola$([char]0x00E7)$([char]0x00E3)o em um driver."; Cause = "Driver incompat$([char]0x00ED)vel ou Verificador de Driver ativado manualmente."; Action = "Desative o verifier (verifier /reset) em modo seguro e atualize o driver suspeito." }
    $c["0x000000D1"] = @{ Name = "DRIVER_IRQL_NOT_LESS_OR_EQUAL"; Category = "Driver / Rede / GPU"; Summary = "Um driver tentou acessar mem$([char]0x00F3)ria pagin$([char]0x00E1)vel em um n$([char]0x00ED)vel de interrup$([char]0x00E7)$([char]0x00E3)o muito alto."; Cause = "Um dos erros mais comuns de driver (placa de rede, Wi-Fi, v$([char]0x00ED)deo, $([char]0x00E1)udio ou controle USB)."; Action = "Atualize ou reinstale drivers de rede, $([char]0x00E1)udio e GPU; evite drivers gen$([char]0x00E9)ricos antigos." }
    $c["0x000000EF"] = @{ Name = "CRITICAL_PROCESS_DIED"; Category = "Sistema / Disco"; Summary = "Um processo essencial do Windows foi encerrado de forma inesperada."; Cause = "Arquivos de sistema corrompidos, SSD/HD falhando ou encerramento for$([char]0x00E7)ado por driver/malware."; Action = "Execute SFC /scannow, DISM /RestoreHealth e verifique a sa$([char]0x00FA)de do SSD/HD." }
    $c["0x000000F4"] = @{ Name = "CRITICAL_OBJECT_TERMINATION"; Category = "Disco / Sistema"; Summary = "Um processo ou thread cr$([char]0x00ED)tica do Windows parou subitamente."; Cause = "Normalmente SSD/HD falhando, cabo SATA ruim ou RAM com defeito."; Action = "Verifique S.M.A.R.T., cabos SATA/NVMe e teste a mem$([char]0x00F3)ria RAM." }
    $c["0x000000FC"] = @{ Name = "ATTEMPTED_EXECUTE_OF_NOEXECUTE_MEMORY"; Category = "Driver / RAM"; Summary = "Tentativa de executar c$([char]0x00F3)digo em regi$([char]0x00E3)o de mem$([char]0x00F3)ria n$([char]0x00E3)o execut$([char]0x00E1)vel."; Cause = "Driver corrompido/incompat$([char]0x00ED)vel ou RAM com erro."; Action = "Atualize drivers recentes e rode teste de mem$([char]0x00F3)ria RAM." }
    $c["0x00000101"] = @{ Name = "CLOCK_WATCHDOG_TIMEOUT"; Category = "CPU / Temperatura / Overclock"; Summary = "Um n$([char]0x00FA)cleo do processador parou de responder no tempo esperado."; Cause = "Superaquecimento da CPU, overclock/undervolt inst$([char]0x00E1)vel, fonte/VRM ou defeito no processador."; Action = "Cheque temperaturas sob carga, limpe cooler/pasta t$([char]0x00E9)rmica e desative overclock." }
    $c["0x00000109"] = @{ Name = "CRITICAL_STRUCTURE_CORRUPTION"; Category = "Kernel / Driver / RAM"; Summary = "O kernel detectou altera$([char]0x00E7)$([char]0x00E3)o ou corrup$([char]0x00E7)$([char]0x00E3)o em uma estrutura cr$([char]0x00ED)tica."; Cause = "Driver defeituoso, software anti-cheat, RAM com erro ou overclock."; Action = "Teste a RAM, remova programas de baixo n$([char]0x00ED)vel/anti-cheat e atualize drivers." }
    $c["0x00000116"] = @{ Name = "VIDEO_TDR_FAILURE"; Category = "GPU / Driver de V$([char]0x00ED)deo"; Summary = "O driver de v$([char]0x00ED)deo travou e o Windows n$([char]0x00E3)o conseguiu reinici$([char]0x00E1)-lo a tempo."; Cause = "Driver de GPU corrompido, superaquecimento da placa de v$([char]0x00ED)deo, fonte fraca ou defeito f$([char]0x00ED)sico na GPU."; Action = "Remova o driver com DDU e instale vers$([char]0x00E3)o limpa; verifique temperatura e alimenta$([char]0x00E7)$([char]0x00E3)o da GPU." }
    $c["0x00000119"] = @{ Name = "VIDEO_SCHEDULER_INTERNAL_ERROR"; Category = "GPU / Driver de V$([char]0x00ED)deo"; Summary = "Erro fatal no agendador de tarefas gr$([char]0x00E1)ficas do Windows."; Cause = "Driver de v$([char]0x00ED)deo corrompido ou instabilidade na GPU."; Action = "Reinstale o driver de v$([char]0x00ED)deo (de prefer$([char]0x00EA)ncia vers$([char]0x00E3)o est$([char]0x00E1)vel/WHQL) e execute SFC /scannow." }
    $c["0x00000124"] = @{ Name = "WHEA_UNCORRECTABLE_ERROR"; Category = "Hardware Cr$([char]0x00ED)tico / CPU / Energia"; Summary = "Erro fatal de hardware reportado diretamente pelo processador (WHEA)."; Cause = "Superaquecimento, overclock, falha de fonte/VRM, CPU, placa-m$([char]0x00E3)e ou SSD NVMe com problema."; Action = "Verifique temperaturas, fonte, resete a BIOS para padr$([char]0x00E3)o e teste CPU/RAM/NVMe." }
    $c["0x0000012B"] = @{ Name = "FAULTY_HARDWARE_CORRUPTED_PAGE"; Category = "Mem$([char]0x00F3)ria RAM / Hardware"; Summary = "Erro de bit na mem$([char]0x00F3)ria f$([char]0x00ED)sica detectado durante descompress$([char]0x00E3)o de p$([char]0x00E1)gina."; Cause = "Forte ind$([char]0x00ED)cio de defeito f$([char]0x00ED)sico em um pente de mem$([char]0x00F3)ria RAM."; Action = "Teste cada pente de RAM separadamente com MemTest86." }
    $c["0x00000133"] = @{ Name = "DPC_WATCHDOG_VIOLATION"; Category = "Driver / SSD / GPU"; Summary = "Um driver levou tempo demais em uma rotina de interrup$([char]0x00E7)$([char]0x00E3)o (DPC)."; Cause = "Firmware de SSD desatualizado, driver SATA/NVMe, Wi-Fi ou placa de v$([char]0x00ED)deo travando."; Action = "Atualize drivers de armazenamento, rede e v$([char]0x00ED)deo; cheque firmware e sa$([char]0x00FA)de do SSD." }
    $c["0x00000139"] = @{ Name = "KERNEL_SECURITY_CHECK_FAILURE"; Category = "Driver / Sistema"; Summary = "O kernel detectou corrup$([char]0x00E7)$([char]0x00E3)o em uma estrutura de seguran$([char]0x00E7)a/dados."; Cause = "Driver incompat$([char]0x00ED)vel, arquivos do Windows corrompidos ou mem$([char]0x00F3)ria RAM inst$([char]0x00E1)vel."; Action = "Execute SFC /scannow, DISM, atualize drivers e teste a RAM." }
    $c["0x0000013A"] = @{ Name = "KERNEL_MODE_HEAP_CORRUPTION"; Category = "Driver / RAM"; Summary = "O heap (mem$([char]0x00F3)ria din$([char]0x00E2)mica) do modo kernel foi corrompido."; Cause = "Driver gravando fora do espa$([char]0x00E7)o reservado ou falha de mem$([char]0x00F3)ria RAM."; Action = "Teste a RAM e atualize/remova drivers rec$([char]0x00E9)m-instalados." }
    $c["0x00000141"] = @{ Name = "VIDEO_ENGINE_TIMEOUT_DETECTED"; Category = "GPU / Driver de V$([char]0x00ED)deo"; Summary = "Um motor gr$([char]0x00E1)fico da GPU deixou de responder a tempo."; Cause = "Driver de v$([char]0x00ED)deo inst$([char]0x00E1)vel ou placa de v$([char]0x00ED)deo superaquecendo/com defeito."; Action = "Reinstale driver da GPU de forma limpa e monitore temperatura sob carga." }
    $c["0x00000154"] = @{ Name = "UNEXPECTED_STORE_EXCEPTION"; Category = "Disco / SSD / Sistema"; Summary = "Exce$([char]0x00E7)$([char]0x00E3)o inesperada no armazenamento de mem$([char]0x00F3)ria compactada no disco."; Cause = "SSD/HD falhando, cabo SATA ruim ou corrup$([char]0x00E7)$([char]0x00E3)o de drivers/arquivos."; Action = "Verifique S.M.A.R.T. no CrystalDiskInfo e execute SFC / chkdsk." }
    $c["0x0000019C"] = @{ Name = "WIN32K_POWER_WATCHDOG_TIMEOUT"; Category = "GPU / Energia / Driver"; Summary = "A interface gr$([char]0x00E1)fica do Windows n$([char]0x00E3)o respondeu ao retornar de suspens$([char]0x00E3)o."; Cause = "Driver de v$([char]0x00ED)deo ou configura$([char]0x00E7)$([char]0x00E3)o de energia/suspens$([char]0x00E3)o."; Action = "Atualize o driver de GPU e teste desativar Inicializa$([char]0x00E7)$([char]0x00E3)o R$([char]0x00E1)pida/hiberna$([char]0x00E7)$([char]0x00E3)o." }
    $c["0xC000021A"] = @{ Name = "WINLOGON_FATAL_ERROR"; Category = "Sistema / Boot"; Summary = "Um processo de logon cr$([char]0x00ED)tico (winlogon/csrss) falhou."; Cause = "Arquivos de sistema corrompidos, atualiza$([char]0x00E7)$([char]0x00E3)o interrompida ou driver incompat$([char]0x00ED)vel."; Action = "Use Restaura$([char]0x00E7)$([char]0x00E3)o do Sistema, SFC /scannow ou reparo de inicializa$([char]0x00E7)$([char]0x00E3)o." }
    return $c
}

function ConvertTo-HexStopCode {
    param($RawVal)
    if ($null -eq $RawVal) { return "" }
    $s = "$RawVal".Trim()
    if ($s -match '^0x[0-9a-fA-F]+$') {
        $n = [Convert]::ToInt64($s.Substring(2), 16)
        return ("0x{0:X8}" -f $n)
    }
    $parsed = [int64]0
    if ([int64]::TryParse($s, [ref]$parsed)) {
        if ($parsed -le 0) { return "0x00000000" }
        return ("0x{0:X8}" -f $parsed)
    }
    return $s.ToUpper()
}

function Resolve-BsodInfo {
    param([string]$StopCode, [string]$Kind, $Catalog)
    if ($Kind -eq "PowerLoss" -or $StopCode -eq "0x00000000") {
        return [PSCustomObject]@{
            Mapped   = $true
            Name     = "DESLIGAMENTO_INESPERADO (Sem c$([char]0x00F3)digo BSOD)"
            Category = "Energia / Travamento"
            Summary  = "O Windows desligou ou reiniciou de forma abrupta sem registrar um c$([char]0x00F3)digo de tela azul."
            Cause    = "Queda de energia, fonte defeituosa, bot$([char]0x00E3)o power pressionado, superaquecimento abrupto ou travamento total."
            Action   = "Verifique fonte/tomada/bateria, temperaturas e se houve queda de energia no momento."
        }
    }
    if ($Catalog.ContainsKey($StopCode)) {
        $it = $Catalog[$StopCode]
        return [PSCustomObject]@{
            Mapped   = $true
            Name     = $it.Name
            Category = $it.Category
            Summary  = $it.Summary
            Cause    = $it.Cause
            Action   = $it.Action
        }
    }
    return [PSCustomObject]@{
        Mapped   = $false
        Name     = "C$([char]0x00D3)DIGO N$([char]0x00C3)O MAPEADO"
        Category = "Fora do mapeamento interno"
        Summary  = "Este c$([char]0x00F3)digo de parada ($StopCode) ainda n$([char]0x00E3)o est$([char]0x00E1) no dicion$([char]0x00E1)rio interno."
        Cause    = "Consulte o c$([char]0x00F3)digo e os par$([char]0x00E2)metros t$([char]0x00E9)cnicos abaixo em fontes externas para identificar o m$([char]0x00F3)dulo exato."
        Action   = "Use o bot$([char]0x00E3)o 'Copiar Erro' ou 'Pesquisar na Web' para buscar $StopCode junto com o modelo do equipamento."
    }
}

function Get-BsodHistory {
    $catalog = Get-BsodCatalog
    $items = New-Object System.Collections.ArrayList
    $seenKeys = @{}

    try {
        $werEvents = Get-WinEvent -FilterHashtable @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-WER-SystemErrorReporting'; Id = 1001 } -MaxEvents 100 -ErrorAction SilentlyContinue
        foreach ($ev in @($werEvents)) {
            $msg = "$($ev.Message)"
            $code = ""
            $params = ""
            $dmp = ""
            if ($msg -match '(0x[0-9a-fA-F]{1,8})\s*\(([^)]+)\)') {
                $code = ConvertTo-HexStopCode $matches[1]
                $params = $matches[2].Trim()
            }
            if ($msg -match '([A-Za-z]:\\[^\r\n"]+\.dmp)') {
                $dmp = $matches[1].Trim()
            }
            $info = Resolve-BsodInfo -StopCode $code -Kind "BSOD" -Catalog $catalog
            $dmpExists = if ($dmp) { Test-Path -LiteralPath $dmp } else { $false }
            $k = "$($ev.TimeCreated.ToString('yyyyMMddHHmm'))|$code"
            $seenKeys[$k] = $true
            [void]$items.Add([PSCustomObject]@{
                Time      = $ev.TimeCreated
                TimeStr   = $ev.TimeCreated.ToString("dd/MM/yyyy HH:mm:ss")
                Kind      = "BSOD"
                KindLabel = "Tela Azul"
                Source    = "WER-SystemErrorReporting (ID 1001)"
                EventTag  = "ID 1001"
                StopCode  = if ($code) { $code } else { "N/D" }
                Params    = if ($params) { $params } else { "N/D" }
                DumpPath  = if ($dmp) { $dmp } else { "N$([char]0x00E3)o informado" }
                DumpExist = $dmpExists
                Mapped    = $info.Mapped
                Name      = $info.Name
                Category  = $info.Category
                Summary   = $info.Summary
                Cause     = $info.Cause
                Action    = $info.Action
            })
        }
    }
    catch {}

    try {
        $kpEvents = Get-WinEvent -FilterHashtable @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-Kernel-Power'; Id = 41 } -MaxEvents 100 -ErrorAction SilentlyContinue
        foreach ($ev in @($kpEvents)) {
            $xml = [xml]$ev.ToXml()
            $bugVal = $null
            $p1 = ""; $p2 = ""; $p3 = ""; $p4 = ""
            foreach ($d in @($xml.Event.EventData.Data)) {
                switch ($d.Name) {
                    "BugcheckCode" { $bugVal = $d.'#text' }
                    "BugcheckParameter1" { $p1 = $d.'#text' }
                    "BugcheckParameter2" { $p2 = $d.'#text' }
                    "BugcheckParameter3" { $p3 = $d.'#text' }
                    "BugcheckParameter4" { $p4 = $d.'#text' }
                }
            }
            $code = ConvertTo-HexStopCode $bugVal
            $isBsod = ($code -ne "" -and $code -ne "0x00000000")
            $k = "$($ev.TimeCreated.ToString('yyyyMMddHHmm'))|$code"
            if ($isBsod -and $seenKeys.ContainsKey($k)) { continue }

            $kind = if ($isBsod) { "BSOD" } else { "PowerLoss" }
            $info = Resolve-BsodInfo -StopCode $code -Kind $kind -Catalog $catalog
            $pStr = if ($isBsod) { "$p1, $p2, $p3, $p4" } else { "N/D (sem bugcheck)" }
            [void]$items.Add([PSCustomObject]@{
                Time      = $ev.TimeCreated
                TimeStr   = $ev.TimeCreated.ToString("dd/MM/yyyy HH:mm:ss")
                Kind      = $kind
                KindLabel = if ($isBsod) { "Tela Azul" } else { "Deslig. Inesperado" }
                Source    = "Kernel-Power (ID 41)"
                EventTag  = "ID 41"
                StopCode  = if ($isBsod) { $code } else { "0x00000000" }
                Params    = $pStr
                DumpPath  = "N/D"
                DumpExist = $false
                Mapped    = $info.Mapped
                Name      = $info.Name
                Category  = $info.Category
                Summary   = $info.Summary
                Cause     = $info.Cause
                Action    = $info.Action
            })
        }
    }
    catch {}

    $dumpDir = Join-Path $env:WINDIR "Minidump"
    $dumpCount = 0
    try {
        if (Test-Path -LiteralPath $dumpDir) {
            $dumpCount = @(Get-ChildItem -LiteralPath $dumpDir -Filter "*.dmp" -ErrorAction SilentlyContinue).Count
        }
    }
    catch {}

    return [PSCustomObject]@{
        Items     = @($items | Sort-Object Time -Descending)
        DumpDir   = $dumpDir
        DumpCount = $dumpCount
    }
}

function Show-BsodViewerModal {
    param(
        [array]$AllItems,
        [string]$DumpDir,
        [int]$DumpCount,
        [bool]$IsDark,
        $BgMain, $BgCard, $BgInput, $FgText, $FgMuted, $BorderCol, $Accent, $ColOk, $ColWarn, $ColErr,
        [System.Windows.Forms.Form]$Owner = $null
    )

    $fontTitle = New-Object System.Drawing.Font("Segoe UI", 11, [System.Drawing.FontStyle]::Bold)
    $fontSec   = New-Object System.Drawing.Font("Segoe UI", 9.5, [System.Drawing.FontStyle]::Bold)
    $fontNorm  = New-Object System.Drawing.Font("Segoe UI", 9, [System.Drawing.FontStyle]::Regular)
    $fontSmall = New-Object System.Drawing.Font("Segoe UI", 8.5, [System.Drawing.FontStyle]::Regular)
    $fontMono  = New-Object System.Drawing.Font("Consolas", 9, [System.Drawing.FontStyle]::Regular)

    $dlg = New-Object System.Windows.Forms.Form
    $dlg.Text = "Diagn$([char]0x00F3)stico de Tela Azul (BSOD)"
    $dlg.Size = New-Object System.Drawing.Size(920, 680)
    $dlg.FormBorderStyle = "FixedDialog"
    $dlg.MaximizeBox = $false
    $dlg.MinimizeBox = $false
    $dlg.ShowInTaskbar = $false
    $dlg.BackColor = $BgMain
    $dlg.ForeColor = $FgText
    $dlg.StartPosition = if ($Owner -and -not $Owner.IsDisposed) { "CenterParent" } else { "CenterScreen" }
    $dlg.Add_HandleCreated({
            if ($IsDark) {
                try {
                    $v = 1
                    [Win32Helper]::DwmSetWindowAttribute($dlg.Handle, [Win32Helper]::DWMWA_USE_IMMERSIVE_DARK_MODE, [ref]$v, 4) | Out-Null
                }
                catch {}
            }
        })

    $addBorder = {
        param($ctrl)
        $ctrl.Add_Paint({
                param($s, $e)
                $pen = New-Object System.Drawing.Pen($BorderCol, 1)
                $e.Graphics.DrawRectangle($pen, 0, 0, ($s.Width - 1), ($s.Height - 1))
                $pen.Dispose()
            })
    }

    $pnlTop = New-Object System.Windows.Forms.Panel
    $pnlTop.Location = New-Object System.Drawing.Point(16, 12)
    $pnlTop.Size = New-Object System.Drawing.Size(872, 48)
    $pnlTop.BackColor = $BgCard
    & $addBorder $pnlTop
    $dlg.Controls.Add($pnlTop)

    $bsodTotal = @($AllItems | Where-Object { $_.Kind -eq "BSOD" }).Count
    $pwrTotal  = @($AllItems | Where-Object { $_.Kind -eq "PowerLoss" }).Count

    $lblHdr = New-Object System.Windows.Forms.Label
    $lblHdr.Text = "$($AllItems.Count) registro(s)  |  $bsodTotal Tela(s) Azul(is)  |  $pwrTotal Deslig. Inesperado(s)  |  $DumpCount Minidump(s)"
    $lblHdr.Font = $fontSec; $lblHdr.ForeColor = $FgText
    $lblHdr.Location = New-Object System.Drawing.Point(14, 14); $lblHdr.AutoSize = $true
    $pnlTop.Controls.Add($lblHdr)

    $btnOpenDump = New-Object System.Windows.Forms.Button
    $btnOpenDump.Text = "Abrir Minidump"; $btnOpenDump.FlatStyle = "Flat"
    $btnOpenDump.BackColor = $BgInput; $btnOpenDump.ForeColor = $FgText
    $btnOpenDump.FlatAppearance.BorderColor = $BorderCol
    $btnOpenDump.Location = New-Object System.Drawing.Point(612, 9); $btnOpenDump.Size = New-Object System.Drawing.Size(118, 30)
    $pnlTop.Controls.Add($btnOpenDump)

    $btnExport = New-Object System.Windows.Forms.Button
    $btnExport.Text = "Exportar (.txt)"; $btnExport.FlatStyle = "Flat"
    $btnExport.BackColor = $Accent; $btnExport.ForeColor = [System.Drawing.Color]::White
    $btnExport.FlatAppearance.BorderSize = 0
    $btnExport.Location = New-Object System.Drawing.Point(738, 9); $btnExport.Size = New-Object System.Drawing.Size(120, 30)
    $pnlTop.Controls.Add($btnExport)

    $lblFilt = New-Object System.Windows.Forms.Label
    $lblFilt.Text = "Mostrar:"; $lblFilt.Font = $fontSmall; $lblFilt.ForeColor = $FgMuted
    $lblFilt.Location = New-Object System.Drawing.Point(16, 71); $lblFilt.AutoSize = $true
    $dlg.Controls.Add($lblFilt)

    $cmbFilter = New-StyledComboBox -X 70 -Y 66 -Width 230 -Height 26 -BgInput $BgInput -FgText $FgText -BorderColor $BorderCol -Accent $Accent
    $cmbFilter.AddItems(@(
            "Todos os registros",
            "Apenas Telas Azuis (BSOD)",
            "Apenas Deslig. Inesperado"
        ))
    $cmbFilter.SetIndex(0)
    $dlg.Controls.Add($cmbFilter.Control)

    $pnlLeft = New-Object System.Windows.Forms.Panel
    $pnlLeft.Location = New-Object System.Drawing.Point(16, 98)
    $pnlLeft.Size = New-Object System.Drawing.Size(320, 490)
    $pnlLeft.BackColor = $BgCard
    & $addBorder $pnlLeft
    $dlg.Controls.Add($pnlLeft)

    $lblListTitle = New-Object System.Windows.Forms.Label
    $lblListTitle.Text = "Ocorr$([char]0x00EA)ncias (mais recente primeiro)"
    $lblListTitle.Font = $fontSec; $lblListTitle.ForeColor = $FgText
    $lblListTitle.Location = New-Object System.Drawing.Point(12, 10); $lblListTitle.AutoSize = $true
    $pnlLeft.Controls.Add($lblListTitle)

    $lstEvents = New-Object System.Windows.Forms.ListBox
    $lstEvents.Location = New-Object System.Drawing.Point(10, 36)
    $lstEvents.Size = New-Object System.Drawing.Size(300, 442)
    $lstEvents.BackColor = $BgInput
    $lstEvents.ForeColor = $FgText
    $lstEvents.BorderStyle = "FixedSingle"
    $lstEvents.Font = $fontMono
    $lstEvents.IntegralHeight = $false
    $pnlLeft.Controls.Add($lstEvents)

    $pnlRight = New-Object System.Windows.Forms.Panel
    $pnlRight.Location = New-Object System.Drawing.Point(348, 98)
    $pnlRight.Size = New-Object System.Drawing.Size(540, 490)
    $pnlRight.BackColor = $BgCard
    & $addBorder $pnlRight
    $dlg.Controls.Add($pnlRight)

    $lblCode = New-Object System.Windows.Forms.Label
    $lblCode.Text = "Selecione um registro"
    $lblCode.Font = $fontTitle; $lblCode.ForeColor = $ColErr
    $lblCode.Location = New-Object System.Drawing.Point(16, 14); $lblCode.Size = New-Object System.Drawing.Size(508, 24)
    $pnlRight.Controls.Add($lblCode)

    $lblName = New-Object System.Windows.Forms.Label
    $lblName.Text = ""
    $lblName.Font = $fontSec; $lblName.ForeColor = $FgText
    $lblName.Location = New-Object System.Drawing.Point(16, 40); $lblName.Size = New-Object System.Drawing.Size(508, 22)
    $pnlRight.Controls.Add($lblName)

    $lblMeta = New-Object System.Windows.Forms.Label
    $lblMeta.Text = ""
    $lblMeta.Font = $fontSmall; $lblMeta.ForeColor = $FgMuted
    $lblMeta.Location = New-Object System.Drawing.Point(16, 64); $lblMeta.Size = New-Object System.Drawing.Size(508, 20)
    $pnlRight.Controls.Add($lblMeta)

    $txtDetail = New-Object System.Windows.Forms.TextBox
    $txtDetail.Multiline = $true; $txtDetail.ReadOnly = $true
    $txtDetail.ScrollBars = "Vertical"
    $txtDetail.BackColor = $BgInput; $txtDetail.ForeColor = $FgText
    $txtDetail.BorderStyle = "FixedSingle"
    $txtDetail.Font = $fontNorm
    $txtDetail.Location = New-Object System.Drawing.Point(16, 92)
    $txtDetail.Size = New-Object System.Drawing.Size(508, 344)
    $pnlRight.Controls.Add($txtDetail)

    $btnCopy = New-Object System.Windows.Forms.Button
    $btnCopy.Text = "Copiar Erro"; $btnCopy.FlatStyle = "Flat"
    $btnCopy.BackColor = $BgInput; $btnCopy.ForeColor = $FgText
    $btnCopy.FlatAppearance.BorderColor = $BorderCol
    $btnCopy.Location = New-Object System.Drawing.Point(16, 446); $btnCopy.Size = New-Object System.Drawing.Size(120, 32)
    $pnlRight.Controls.Add($btnCopy)

    $btnSearch = New-Object System.Windows.Forms.Button
    $btnSearch.Text = "Pesquisar na Web"; $btnSearch.FlatStyle = "Flat"
    $btnSearch.BackColor = $BgInput; $btnSearch.ForeColor = $FgText
    $btnSearch.FlatAppearance.BorderColor = $BorderCol
    $btnSearch.Location = New-Object System.Drawing.Point(144, 446); $btnSearch.Size = New-Object System.Drawing.Size(140, 32)
    $pnlRight.Controls.Add($btnSearch)

    $lblFoot = New-Object System.Windows.Forms.Label
    $lblFoot.Text = "Nota: c$([char]0x00F3)digos indicam causas prov$([char]0x00E1)veis. Para identificar o driver .sys exato, analise o .dmp."
    $lblFoot.Font = $fontSmall; $lblFoot.ForeColor = $FgMuted
    $lblFoot.Location = New-Object System.Drawing.Point(16, 606); $lblFoot.Size = New-Object System.Drawing.Size(748, 22)
    $dlg.Controls.Add($lblFoot)

    $btnClose = New-Object System.Windows.Forms.Button
    $btnClose.Text = "Fechar"; $btnClose.DialogResult = [System.Windows.Forms.DialogResult]::OK
    $btnClose.FlatStyle = "Flat"
    $btnClose.BackColor = $BgInput; $btnClose.ForeColor = $FgText
    $btnClose.FlatAppearance.BorderColor = $BorderCol
    $btnClose.Location = New-Object System.Drawing.Point(778, 598); $btnClose.Size = New-Object System.Drawing.Size(110, 32)
    $dlg.Controls.Add($btnClose)

    $script:BsodFiltered5 = @()
    $script:BsodSelected5 = $null

    $showDetail = {
        param($it)
        $script:BsodSelected5 = $it
        if (-not $it) {
            $lblCode.Text = "Nenhum registro encontrado"
            $lblCode.ForeColor = $ColOk
            $lblName.Text = ""
            $lblMeta.Text = ""
            $txtDetail.Text = ""
            $btnCopy.Enabled = $false
            $btnSearch.Enabled = $false
            return
        }
        $btnCopy.Enabled = $true
        $btnSearch.Enabled = ($it.StopCode -and $it.StopCode -ne "0x00000000" -and $it.StopCode -ne "N/D")
        $lblCode.Text = "$($it.StopCode)  -  $($it.KindLabel)"
        $lblCode.ForeColor = if ($it.Kind -eq "PowerLoss" -or -not $it.Mapped) { $ColWarn } else { $ColErr }
        $lblName.Text = $it.Name
        $lblMeta.Text = "Data: $($it.TimeStr)  |  Categoria: $($it.Category)  |  $($it.EventTag)"

        $dmpStatus = if ($it.DumpPath -and $it.DumpPath -ne "N/D" -and $it.DumpPath -ne "N$([char]0x00E3)o informado") {
            if ($it.DumpExist) { "$($it.DumpPath)  [DISPON$([char]0x00CD)VEL]" } else { "$($it.DumpPath)  [REMOVIDO/N$([char]0x00C3)O ENCONTRADO]" }
        }
        else { $it.DumpPath }

        $sb = New-Object System.Text.StringBuilder
        [void]$sb.AppendLine("RESUMO")
        [void]$sb.AppendLine($it.Summary)
        [void]$sb.AppendLine("")
        [void]$sb.AppendLine("CAUSA MAIS PROV$([char]0x00C1)VEL")
        [void]$sb.AppendLine($it.Cause)
        [void]$sb.AppendLine("")
        [void]$sb.AppendLine("O QUE TESTAR PRIMEIRO NA BANCADA")
        [void]$sb.AppendLine($it.Action)
        [void]$sb.AppendLine("")
        [void]$sb.AppendLine("DADOS T$([char]0x00C9)CNICOS")
        [void]$sb.AppendLine("Origem     : $($it.Source)")
        [void]$sb.AppendLine("Par$([char]0x00E2)metros : $($it.Params)")
        [void]$sb.AppendLine("Minidump   : $dmpStatus")
        [void]$sb.AppendLine("Mapeado    : " + $(if ($it.Mapped) { "Sim (dicion$([char]0x00E1)rio interno)" } else { "N$([char]0x00E3)o (use 'Pesquisar na Web')" }))
        $txtDetail.Text = $sb.ToString()
    }

    $refreshList = {
        $lstEvents.Items.Clear()
        $mode = $cmbFilter.SelectedIndex
        $script:BsodFiltered5 = switch ($mode) {
            1 { @($AllItems | Where-Object { $_.Kind -eq "BSOD" }) }
            2 { @($AllItems | Where-Object { $_.Kind -eq "PowerLoss" }) }
            default { @($AllItems) }
        }
        foreach ($it in $script:BsodFiltered5) {
            $tag = if ($it.Kind -eq "PowerLoss") { "[PWR]" } elseif (-not $it.Mapped) { "[???]" } else { "[BSOD]" }
            [void]$lstEvents.Items.Add("$($it.Time.ToString('dd/MM/yy HH:mm')) $tag $($it.StopCode)")
        }
        if ($lstEvents.Items.Count -gt 0) {
            $lstEvents.SelectedIndex = 0
            & $showDetail $script:BsodFiltered5[0]
        }
        else {
            & $showDetail $null
        }
    }

    $cmbFilter.OnSelect($refreshList)
    $lstEvents.Add_SelectedIndexChanged({
            $idx = $lstEvents.SelectedIndex
            if ($idx -ge 0 -and $idx -lt $script:BsodFiltered5.Count) {
                & $showDetail $script:BsodFiltered5[$idx]
            }
        })

    $btnCopy.Add_Click({
            if ($script:BsodSelected5) {
                $clip = "[$($script:BsodSelected5.TimeStr)] $($script:BsodSelected5.StopCode) - $($script:BsodSelected5.Name) | Params: $($script:BsodSelected5.Params)"
                [System.Windows.Forms.Clipboard]::SetText($clip)
                $null = Show-ThemedMessageBox -Message "Informa$([char]0x00E7)$([char]0x00F5)es do erro copiadas para a $([char]0x00E1)rea de transfer$([char]0x00EA)ncia!" -Title "Copiar Erro" -Buttons "OK" -Icon "Information" -Owner $dlg -IsDark $IsDark
            }
        })

    $btnSearch.Add_Click({
            if ($script:BsodSelected5 -and $script:BsodSelected5.StopCode -ne "0x00000000") {
                $q = [System.Uri]::EscapeDataString("BSOD $($script:BsodSelected5.StopCode) $($script:BsodSelected5.Name)")
                try { Start-Process "https://www.google.com/search?q=$q" } catch {}
            }
        })

    $btnOpenDump.Add_Click({
            if (Test-Path -LiteralPath $DumpDir) {
                try { Start-Process "explorer.exe" -ArgumentList "`"$DumpDir`"" } catch {}
            }
            else {
                $null = Show-ThemedMessageBox -Message "A pasta '$DumpDir' ainda n$([char]0x00E3)o existe neste computador." -Title "Minidump" -Buttons "OK" -Icon "Information" -Owner $dlg -IsDark $IsDark
            }
        })

    $btnExport.Add_Click({
            $sfd = New-Object System.Windows.Forms.SaveFileDialog
            $sfd.Filter = "Arquivo de Texto (*.txt)|*.txt"
            $sfd.FileName = "Relatorio-BSOD-$((Get-Date).ToString('yyyyMMdd-HHmm')).txt"
            if ($sfd.ShowDialog($dlg) -eq [System.Windows.Forms.DialogResult]::OK) {
                $sb = New-Object System.Text.StringBuilder
                [void]$sb.AppendLine("CLI Master Win v$($script:ToolVersion) - Relatorio de Tela Azul (BSOD)")
                [void]$sb.AppendLine("Gerado em: $((Get-Date).ToString('dd/MM/yyyy HH:mm:ss'))")
                [void]$sb.AppendLine("Computador: $env:COMPUTERNAME")
                [void]$sb.AppendLine("Total de registros: $($AllItems.Count) | Minidumps: $DumpCount")
                [void]$sb.AppendLine(("=" * 64))
                foreach ($it in $AllItems) {
                    [void]$sb.AppendLine("[$($it.TimeStr)] $($it.KindLabel) | $($it.StopCode) - $($it.Name)")
                    [void]$sb.AppendLine("  Categoria : $($it.Category)")
                    [void]$sb.AppendLine("  Origem    : $($it.Source)")
                    [void]$sb.AppendLine("  Resumo    : $($it.Summary)")
                    [void]$sb.AppendLine("  Causa     : $($it.Cause)")
                    [void]$sb.AppendLine("  Acao      : $($it.Action)")
                    [void]$sb.AppendLine("  Params    : $($it.Params)")
                    [void]$sb.AppendLine("  Minidump  : $($it.DumpPath)")
                    [void]$sb.AppendLine("-" * 64)
                }
                [System.IO.File]::WriteAllText($sfd.FileName, $sb.ToString(), (New-Object System.Text.UTF8Encoding($false)))
                $null = Show-ThemedMessageBox -Message "Relat$([char]0x00F3)rio exportado com sucesso!" -Title "Exportar" -Buttons "OK" -Icon "Information" -Owner $dlg -IsDark $IsDark
            }
        })

    & $refreshList
    [void]$dlg.ShowDialog($Owner)
    $dlg.Dispose()
    $fontTitle.Dispose(); $fontSec.Dispose(); $fontNorm.Dispose(); $fontSmall.Dispose(); $fontMono.Dispose()
}

function Show-KeyboardTesterModal {
    param(
        [System.Windows.Forms.Form]$Owner = $null,
        [bool]$IsDark = $true
    )

    if (-not ([System.Management.Automation.PSTypeName]'CliKbRawTracker').Type) {
        Add-Type -WarningAction SilentlyContinue -ReferencedAssemblies System.Windows.Forms @"
using System;
using System.Runtime.InteropServices;
using System.Text;
using System.Windows.Forms;

public class CliKbKeyEventArgs : EventArgs {
    public Keys KeyCode { get; set; }
    public bool IsExtended { get; set; }
    public string SourceLabel { get; set; }
}

public class CliKbRawTracker : NativeWindow, IDisposable {
    [StructLayout(LayoutKind.Sequential)]
    private struct RAWINPUTDEVICE { public ushort usUsagePage; public ushort usUsage; public uint dwFlags; public IntPtr hwndTarget; }
    [StructLayout(LayoutKind.Sequential)]
    private struct RAWINPUTHEADER { public uint dwType; public uint dwSize; public IntPtr hDevice; public IntPtr wParam; }
    [StructLayout(LayoutKind.Sequential)]
    private struct RAWKEYBOARD { public ushort MakeCode; public ushort Flags; public ushort Reserved; public ushort VKey; public uint Message; public uint ExtraInformation; }
    [StructLayout(LayoutKind.Sequential)]
    private struct RAWINPUT { public RAWINPUTHEADER header; public RAWKEYBOARD keyboard; }

    [DllImport("user32.dll")] private static extern bool RegisterRawInputDevices(RAWINPUTDEVICE[] pRawInputDevices, uint uiNumDevices, uint cbSize);
    [DllImport("user32.dll")] private static extern uint GetRawInputData(IntPtr hRawInput, uint uiCommand, IntPtr pData, ref uint pcbSize, uint cbSizeHeader);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] private static extern uint GetRawInputDeviceInfo(IntPtr hDevice, uint uiCommand, StringBuilder pData, ref uint pcbSize);

    public string LastSource = "Teclado";

    public CliKbRawTracker(IntPtr targetHandle) {
        this.AssignHandle(targetHandle);
        var rid = new RAWINPUTDEVICE[] { new RAWINPUTDEVICE { usUsagePage = 0x01, usUsage = 0x06, dwFlags = 0x00000100, hwndTarget = targetHandle } };
        RegisterRawInputDevices(rid, 1, (uint)Marshal.SizeOf(typeof(RAWINPUTDEVICE)));
    }

    protected override void WndProc(ref Message m) {
        if (m.Msg == 0x00FF) {
            uint size = 0;
            uint hSize = (uint)Marshal.SizeOf(typeof(RAWINPUTHEADER));
            GetRawInputData(m.LParam, 0x10000003, IntPtr.Zero, ref size, hSize);
            if (size > 0) {
                IntPtr buf = Marshal.AllocHGlobal((int)size);
                try {
                    if (GetRawInputData(m.LParam, 0x10000003, buf, ref size, hSize) == size) {
                        var raw = (RAWINPUT)Marshal.PtrToStructure(buf, typeof(RAWINPUT));
                        if (raw.header.dwType == 1 && (raw.keyboard.Message == 0x0100 || raw.keyboard.Message == 0x0104)) {
                            uint nSize = 0;
                            GetRawInputDeviceInfo(raw.header.hDevice, 0x20000007, null, ref nSize);
                            string devPath = "";
                            if (nSize > 0) {
                                var sb = new StringBuilder((int)nSize);
                                GetRawInputDeviceInfo(raw.header.hDevice, 0x20000007, sb, ref nSize);
                                devPath = sb.ToString().ToUpperInvariant();
                            }
                            if (devPath.Contains("ACPI") || devPath.Contains("PS2")) LastSource = "Teclado Interno";
                            else if (devPath.Contains("USB")) LastSource = "Teclado USB";
                            else if (devPath.Contains("BTH")) LastSource = "Bluetooth";
                            else LastSource = "Teclado HID";
                        }
                    }
                } finally { Marshal.FreeHGlobal(buf); }
            }
        }
        base.WndProc(ref m);
    }

    public void Dispose() {
        try {
            var rid = new RAWINPUTDEVICE[] { new RAWINPUTDEVICE { usUsagePage = 0x01, usUsage = 0x06, dwFlags = 0x00000001, hwndTarget = IntPtr.Zero } };
            RegisterRawInputDevices(rid, 1, (uint)Marshal.SizeOf(typeof(RAWINPUTDEVICE)));
        } catch {}
        this.ReleaseHandle();
    }
}

public class CliKbMessageFilter : IMessageFilter {
    [DllImport("user32.dll")]
    private static extern short GetAsyncKeyState(int vKey);

    [DllImport("user32.dll")]
    private static extern uint MapVirtualKey(uint uCode, uint uMapType);

    public CliKbRawTracker Tracker;
    public event EventHandler<CliKbKeyEventArgs> KeyIntercepted;
    private const int WM_KEYDOWN = 0x0100;
    private const int WM_SYSKEYDOWN = 0x0104;

    public bool PreFilterMessage(ref Message m) {
        if (m.Msg == WM_KEYDOWN || m.Msg == WM_SYSKEYDOWN) {
            int vk = m.WParam.ToInt32() & 0xFFFF;
            long lp = m.LParam.ToInt64();
            bool ext = ((lp >> 24) & 1) == 1;
            uint scan = (uint)((lp >> 16) & 0xFF);
            if (vk == 0x10) {
                uint mapped = MapVirtualKey(scan, 3);
                if (mapped == 0xA0 || mapped == 0xA1) vk = (int)mapped;
            }
            if (vk == 0x11 && !ext && (GetAsyncKeyState(0xA5) & 0x8000) != 0) {
                return true;
            }
            if (KeyIntercepted != null) {
                string src = (Tracker != null) ? Tracker.LastSource : "Teclado";
                KeyIntercepted(this, new CliKbKeyEventArgs { KeyCode = (Keys)vk, IsExtended = ext, SourceLabel = src });
            }
            return true;
        }
        return false;
    }
}
"@
    }

    if ($IsDark) {
        $bgMain = [System.Drawing.Color]::FromArgb(24, 24, 28)
        $bgCard = [System.Drawing.Color]::FromArgb(36, 36, 42)
        $bgKey = [System.Drawing.Color]::FromArgb(48, 48, 56)
        $fgText = [System.Drawing.Color]::FromArgb(242, 242, 247)
        $fgMuted = [System.Drawing.Color]::FromArgb(175, 175, 190)
        $borderCol = [System.Drawing.Color]::FromArgb(75, 75, 88)
        $accent = [System.Drawing.Color]::FromArgb(0, 120, 215)
        $colOk = [System.Drawing.Color]::FromArgb(40, 167, 98)
    }
    else {
        $bgMain = [System.Drawing.Color]::FromArgb(243, 243, 247)
        $bgCard = [System.Drawing.Color]::FromArgb(255, 255, 255)
        $bgKey = [System.Drawing.Color]::FromArgb(236, 236, 244)
        $fgText = [System.Drawing.Color]::FromArgb(24, 24, 28)
        $fgMuted = [System.Drawing.Color]::FromArgb(95, 95, 108)
        $borderCol = [System.Drawing.Color]::FromArgb(190, 190, 205)
        $accent = [System.Drawing.Color]::FromArgb(0, 103, 192)
        $colOk = [System.Drawing.Color]::FromArgb(26, 148, 72)
    }

    $fontSec = New-Object System.Drawing.Font("Segoe UI", 9.5, [System.Drawing.FontStyle]::Bold)
    $fontNorm = New-Object System.Drawing.Font("Segoe UI", 9.0, [System.Drawing.FontStyle]::Regular)
    $fontKey = New-Object System.Drawing.Font("Segoe UI", 7.2, [System.Drawing.FontStyle]::Bold)

    $dlg = New-Object System.Windows.Forms.Form
    $dlg.Text = "CLI Master Win - Testador de Teclado (ABNT2)"
    $dlg.Size = New-Object System.Drawing.Size(1018, 430)
    $dlg.StartPosition = if ($Owner -and -not $Owner.IsDisposed) { "CenterParent" } else { "CenterScreen" }
    $dlg.FormBorderStyle = "FixedDialog"
    $dlg.MaximizeBox = $false; $dlg.MinimizeBox = $false
    $dlg.KeyPreview = $true
    $dlg.BackColor = $bgMain; $dlg.ForeColor = $fgText; $dlg.Font = $fontNorm

    $dlg.Add_HandleCreated({
            if ($IsDark) {
                try { $val = 1; [Win32Helper]::DwmSetWindowAttribute($dlg.Handle, [Win32Helper]::DWMWA_USE_IMMERSIVE_DARK_MODE, [ref]$val, 4) | Out-Null } catch {}
            }
        })

    $lblHdr = New-Object System.Windows.Forms.Label
    $lblHdr.Text = "Pressione as teclas do teclado para validar. Teclas testadas ficam marcadas em verde."
    $lblHdr.Font = $fontSec; $lblHdr.ForeColor = $fgText
    $lblHdr.Location = New-Object System.Drawing.Point(16, 12); $lblHdr.Size = New-Object System.Drawing.Size(700, 22)
    $dlg.Controls.Add($lblHdr)

    $lblStats = New-Object System.Windows.Forms.Label
    $lblStats.Text = "Testadas: 0"
    $lblStats.Font = $fontSec; $lblStats.ForeColor = $colOk
    $lblStats.TextAlign = [System.Drawing.ContentAlignment]::MiddleRight
    $lblStats.Location = New-Object System.Drawing.Point(730, 12); $lblStats.Size = New-Object System.Drawing.Size(260, 22)
    $dlg.Controls.Add($lblStats)

    $pnlBoard = New-Object System.Windows.Forms.Panel
    $pnlBoard.Location = New-Object System.Drawing.Point(16, 42)
    $pnlBoard.Size = New-Object System.Drawing.Size(972, 286)
    $pnlBoard.BackColor = $bgCard
    $pnlBoard.Add_Paint({
            param($src, $e)
            $pen = New-Object System.Drawing.Pen($borderCol, 1)
            $e.Graphics.DrawRectangle($pen, 0, 0, ($src.Width - 1), ($src.Height - 1))
            $pen.Dispose()
        })
    $dlg.Controls.Add($pnlBoard)

    $keyMap = @{}
    $testedSet = @{}

    $addKey = {
        param([string]$Code, [string]$Label, [int]$X, [int]$Y, [int]$W = 40, [int]$H = 38)
        $b = New-Object System.Windows.Forms.Panel
        $b.Location = New-Object System.Drawing.Point($X, $Y)
        $b.Size = New-Object System.Drawing.Size($W, $H)
        $b.BackColor = $bgKey
        $b.Tag = $Code
        $b.Add_Paint({
                param($src, $e)
                $pen = New-Object System.Drawing.Pen($borderCol, 1)
                $e.Graphics.DrawRectangle($pen, 0, 0, ($src.Width - 1), ($src.Height - 1))
                $pen.Dispose()
            })
        $l = New-Object System.Windows.Forms.Label
        $l.Text = $Label
        $l.Font = $fontKey
        $l.ForeColor = $fgText
        $l.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
        $l.Location = New-Object System.Drawing.Point(1, 1)
        $l.Size = New-Object System.Drawing.Size(($W - 2), ($H - 2))
        $b.Controls.Add($l)
        $pnlBoard.Controls.Add($b)
        if (-not $keyMap.ContainsKey($Code)) {
            $keyMap[$Code] = New-Object System.Collections.ArrayList
        }
        [void]$keyMap[$Code].Add([PSCustomObject]@{ Box = $b; Lbl = $l })
    }

    $kh = 38; $ox = 12; $oy = 12

    # Linha 0: Esc + F1-F12 + PrtSc/ScrLk/Pause
    & $addKey "Escape" "Esc" $ox $oy 40 $kh
    $fx = $ox + 64
    for ($fi = 1; $fi -le 4; $fi++) { & $addKey "F$fi" "F$fi" $fx $oy 38 $kh; $fx += 42 }
    $fx += 14
    for ($fi = 5; $fi -le 8; $fi++) { & $addKey "F$fi" "F$fi" $fx $oy 38 $kh; $fx += 42 }
    $fx += 14
    for ($fi = 9; $fi -le 12; $fi++) { & $addKey "F$fi" "F$fi" $fx $oy 38 $kh; $fx += 42 }

    $nx = $ox + 634
    & $addKey "Snapshot" "PrtSc" $nx $oy 42 $kh
    & $addKey "Scroll" "ScrLk" ($nx + 46) $oy 42 $kh
    & $addKey "Pause" "Pause" ($nx + 92) $oy 42 $kh

    # Linha 1: Numeros (ABNT2)
    $ry = $oy + 52
    $row1 = @(
        @{ C = "Oemtilde"; L = "'" }, @{ C = "D1"; L = "1" }, @{ C = "D2"; L = "2" }, @{ C = "D3"; L = "3" },
        @{ C = "D4"; L = "4" }, @{ C = "D5"; L = "5" }, @{ C = "D6"; L = "6" }, @{ C = "D7"; L = "7" },
        @{ C = "D8"; L = "8" }, @{ C = "D9"; L = "9" }, @{ C = "D0"; L = "0" }, @{ C = "OemMinus"; L = "-" },
        @{ C = "Oemplus"; L = "=" }
    )
    $cx = $ox
    foreach ($k in $row1) { & $addKey $k.C $k.L $cx $ry 38 $kh; $cx += 42 }
    & $addKey "Back" "$([char]0x2190) Bksp" $cx $ry 70 $kh

    # Linha 2: Tab + QWERTY + [
    $ry += 42
    $cx = $ox
    & $addKey "Tab" "Tab" $cx $ry 56 $kh; $cx += 60
    $row2 = @(
        @{ C = "Q"; L = "Q" }, @{ C = "W"; L = "W" }, @{ C = "E"; L = "E" }, @{ C = "R"; L = "R" },
        @{ C = "T"; L = "T" }, @{ C = "Y"; L = "Y" }, @{ C = "U"; L = "U" }, @{ C = "I"; L = "I" },
        @{ C = "O"; L = "O" }, @{ C = "P"; L = "P" }, @{ C = "OemOpenBrackets"; L = "$([char]0x00B4)" },
        @{ C = "Oem6"; L = "[" }
    )
    foreach ($k in $row2) { & $addKey $k.C $k.L $cx $ry 38 $kh; $cx += 42 }
    & $addKey "Return" "Enter" $cx $ry 52 80

    # Linha 3: Caps + ASDF + C-cedilha + ~ + ]
    $ry += 42
    $cx = $ox
    & $addKey "Capital" "Caps" $cx $ry 66 $kh; $cx += 70
    $row3 = @(
        @{ C = "A"; L = "A" }, @{ C = "S"; L = "S" }, @{ C = "D"; L = "D" }, @{ C = "F"; L = "F" },
        @{ C = "G"; L = "G" }, @{ C = "H"; L = "H" }, @{ C = "J"; L = "J" }, @{ C = "K"; L = "K" },
        @{ C = "L"; L = "L" }, @{ C = "Oem1"; L = "$([char]0x00C7)" }, @{ C = "Oem7"; L = "~" },
        @{ C = "Oem5"; L = "]" }
    )
    foreach ($k in $row3) { & $addKey $k.C $k.L $cx $ry 38 $kh; $cx += 42 }

    # Linha 4: Shift + \ + ZXCV + , . ; / + Shift
    $ry += 42
    $cx = $ox
    & $addKey "LShiftKey" "Shift" $cx $ry 50 $kh; $cx += 54
    $row4 = @(
        @{ C = "OemBackslash"; L = "\" }, @{ C = "Z"; L = "Z" }, @{ C = "X"; L = "X" }, @{ C = "C"; L = "C" },
        @{ C = "V"; L = "V" }, @{ C = "B"; L = "B" }, @{ C = "N"; L = "N" }, @{ C = "M"; L = "M" },
        @{ C = "Oemcomma"; L = "," }, @{ C = "OemPeriod"; L = "." }, @{ C = "OemQuestion"; L = ";" },
        @{ C = "193"; L = "/" }
    )
    foreach ($k in $row4) { & $addKey $k.C $k.L $cx $ry 38 $kh; $cx += 42 }
    & $addKey "RShiftKey" "Shift" $cx $ry 58 $kh

    # Linha 5: Ctrl + Win + Alt + Espaco + AltGr + Menu + Ctrl
    $ry += 42
    $cx = $ox
    & $addKey "LControlKey" "Ctrl" $cx $ry 54 $kh; $cx += 58
    & $addKey "LWin" "Win" $cx $ry 46 $kh; $cx += 50
    & $addKey "LMenu" "Alt" $cx $ry 46 $kh; $cx += 50
    & $addKey "Space" "Espa$([char]0x00E7)o" $cx $ry 244 $kh; $cx += 248
    & $addKey "RMenu" "AltGr" $cx $ry 48 $kh; $cx += 52
    & $addKey "Apps" "Menu" $cx $ry 46 $kh; $cx += 50
    & $addKey "RControlKey" "Ctrl" $cx $ry 58 $kh

    # Bloco Navegacao
    $ny = $oy + 52
    & $addKey "Insert" "Ins" $nx $ny 42 $kh
    & $addKey "Home" "Home" ($nx + 46) $ny 42 $kh
    & $addKey "PageUp" "PgUp" ($nx + 92) $ny 42 $kh

    $ny += 42
    & $addKey "Delete" "Del" $nx $ny 42 $kh
    & $addKey "End" "End" ($nx + 46) $ny 42 $kh
    & $addKey "Next" "PgDn" ($nx + 92) $ny 42 $kh

    # Setas direcionais
    $ay = $oy + 178
    & $addKey "Up" "$([char]0x2191)" ($nx + 46) $ay 42 $kh
    & $addKey "Left" "$([char]0x2190)" $nx ($ay + 42) 42 $kh
    & $addKey "Down" "$([char]0x2193)" ($nx + 46) ($ay + 42) 42 $kh
    & $addKey "Right" "$([char]0x2192)" ($nx + 92) ($ay + 42) 42 $kh

    # Teclado Numerico (NumPad)
    $px = $ox + 784
    $py = $oy + 52
    & $addKey "NumLock" "Num" $px $py 38 $kh
    & $addKey "Divide" "/" ($px + 42) $py 38 $kh
    & $addKey "Multiply" "*" ($px + 84) $py 38 $kh
    & $addKey "Subtract" "-" ($px + 126) $py 38 $kh

    $py += 42
    & $addKey "NumPad7" "7" $px $py 38 $kh
    & $addKey "NumPad8" "8" ($px + 42) $py 38 $kh
    & $addKey "NumPad9" "9" ($px + 84) $py 38 $kh
    & $addKey "Add" "+" ($px + 126) $py 38 80

    $py += 42
    & $addKey "NumPad4" "4" $px $py 38 $kh
    & $addKey "NumPad5" "5" ($px + 42) $py 38 $kh
    & $addKey "NumPad6" "6" ($px + 84) $py 38 $kh

    $py += 42
    & $addKey "NumPad1" "1" $px $py 38 $kh
    & $addKey "NumPad2" "2" ($px + 42) $py 38 $kh
    & $addKey "NumPad3" "3" ($px + 84) $py 38 $kh
    & $addKey "NumPadEnter" "Ent" ($px + 126) $py 38 80

    $py += 42
    & $addKey "NumPad0" "0" $px $py 80 $kh
    & $addKey "Decimal" "," ($px + 84) $py 38 $kh

    # Rodape
    $lblLastKey = New-Object System.Windows.Forms.Label
    $lblLastKey.Text = "$([char]0x00DA)ltima tecla: (nenhuma)"
    $lblLastKey.Font = $fontSec; $lblLastKey.ForeColor = $fgMuted
    $lblLastKey.Location = New-Object System.Drawing.Point(16, 344); $lblLastKey.Size = New-Object System.Drawing.Size(600, 24)
    $dlg.Controls.Add($lblLastKey)

    $btnClear = New-Object System.Windows.Forms.Button
    $btnClear.Text = "Limpar Teste"; $btnClear.BackColor = $bgKey; $btnClear.ForeColor = $fgText
    $btnClear.Font = $fontSec; $btnClear.FlatStyle = "Flat"; $btnClear.FlatAppearance.BorderColor = $borderCol
    $btnClear.TabStop = $false
    $btnClear.Location = New-Object System.Drawing.Point(716, 338); $btnClear.Size = New-Object System.Drawing.Size(130, 34)
    $dlg.Controls.Add($btnClear)

    $btnClose = New-Object System.Windows.Forms.Button
    $btnClose.Text = "Fechar"; $btnClose.BackColor = $accent; $btnClose.ForeColor = [System.Drawing.Color]::White
    $btnClose.Font = $fontSec; $btnClose.FlatStyle = "Flat"; $btnClose.FlatAppearance.BorderSize = 0
    $btnClose.TabStop = $false
    $btnClose.Location = New-Object System.Drawing.Point(858, 338); $btnClose.Size = New-Object System.Drawing.Size(130, 34)
    $btnClose.Add_Click({ $dlg.Close() })
    $dlg.Controls.Add($btnClose)

    $dlg.Add_Shown({ $dlg.ActiveControl = $null })

    $script:KbMacroTrack = @{ LastKey = ""; LastTick = 0; WinPreTested = $false; ShiftPreTested = $false }
    $btnClear.Add_Click({
            $testedSet.Clear()
            $script:KbMacroTrack = @{ LastKey = ""; LastTick = 0; WinPreTested = $false; ShiftPreTested = $false }
            foreach ($list in $keyMap.Values) {
                foreach ($entry in $list) {
                    $entry.Box.BackColor = $bgKey
                    $entry.Lbl.ForeColor = $fgText
                }
            }
            $lblStats.Text = "Testadas: 0"
            $lblLastKey.Text = "$([char]0x00DA)ltima tecla: (nenhuma)"
            $lblLastKey.ForeColor = $fgMuted
            $dlg.ActiveControl = $null
        })

    $kbTracker = New-Object CliKbRawTracker($dlg.Handle)
    $kbFilter = New-Object CliKbMessageFilter
    $kbFilter.Tracker = $kbTracker
    $kbFilter.add_KeyIntercepted({
            param($src, $e)
            $vkInt = [int]$e.KeyCode
            $kName = "$($e.KeyCode)"
            if ($kName -eq "Return" -and $e.IsExtended) { $kName = "NumPadEnter" }
            elseif ($kName -eq "ControlKey") { $kName = if ($e.IsExtended) { "RControlKey" } else { "LControlKey" } }
            elseif ($kName -eq "Menu") { $kName = if ($e.IsExtended) { "RMenu" } else { "LMenu" } }
            elseif ($vkInt -eq 193) { $kName = "193" }
            elseif ($vkInt -eq 226) { $kName = "OemBackslash" }

            $nowTick = [Environment]::TickCount
            $deltaMs = [Math]::Abs($nowTick - $script:KbMacroTrack.LastTick)
            $prevKey = $script:KbMacroTrack.LastKey

            # Detecta macro de recorte de tela de notebook (LWin + LShiftKey em < 80ms) e mapeia para PrtSc
            if ((($kName -eq "LShiftKey" -and $prevKey -eq "LWin") -or ($kName -eq "LWin" -and $prevKey -eq "LShiftKey")) -and $deltaMs -lt 80) {
                if (-not $script:KbMacroTrack.WinPreTested -and $keyMap.ContainsKey("LWin")) {
                    foreach ($entry in $keyMap["LWin"]) { $entry.Box.BackColor = $bgKey; $entry.Lbl.ForeColor = $fgText }
                    $testedSet.Remove("LWin")
                }
                if (-not $script:KbMacroTrack.ShiftPreTested -and $keyMap.ContainsKey("LShiftKey")) {
                    foreach ($entry in $keyMap["LShiftKey"]) { $entry.Box.BackColor = $bgKey; $entry.Lbl.ForeColor = $fgText }
                    $testedSet.Remove("LShiftKey")
                }
                $kName = "Snapshot"
            }
            else {
                if ($prevKey -eq "LWin" -and $deltaMs -ge 80 -and $testedSet.ContainsKey("LWin")) { $script:KbMacroTrack.WinPreTested = $true }
                if ($prevKey -eq "LShiftKey" -and $deltaMs -ge 80 -and $testedSet.ContainsKey("LShiftKey")) { $script:KbMacroTrack.ShiftPreTested = $true }
                if ($kName -eq "LWin" -and $testedSet.ContainsKey("LWin")) { $script:KbMacroTrack.WinPreTested = $true }
                if ($kName -eq "LShiftKey" -and $testedSet.ContainsKey("LShiftKey")) { $script:KbMacroTrack.ShiftPreTested = $true }
            }
            $script:KbMacroTrack.LastKey = $kName
            $script:KbMacroTrack.LastTick = $nowTick

            $srcTag = if ($e.SourceLabel) { "[$($e.SourceLabel)] " } else { "" }
            $matched = $false
            if ($keyMap.ContainsKey($kName)) {
                foreach ($entry in $keyMap[$kName]) {
                    $entry.Box.BackColor = $colOk
                    $entry.Lbl.ForeColor = [System.Drawing.Color]::White
                }
                $testedSet[$kName] = $true
                $matched = $true
            }
            if ($kName -eq "Next" -or $kName -eq "PageDown") {
                if ($keyMap.ContainsKey("Next")) {
                    foreach ($entry in $keyMap["Next"]) { $entry.Box.BackColor = $colOk; $entry.Lbl.ForeColor = [System.Drawing.Color]::White }
                    $testedSet["Next"] = $true
                    $matched = $true
                }
            }
            if ($matched) {
                $lblLastKey.Text = "$([char]0x00DA)ltima tecla: $kName ($vkInt) | $srcTag- Recebida [OK]"
                $lblLastKey.ForeColor = $colOk
                $lblStats.Text = "Testadas: $($testedSet.Count)"
            }
            else {
                $testedSet["EXTRA_$vkInt"] = $true
                $lblLastKey.Text = "$([char]0x00DA)ltima tecla: $kName ($vkInt) | $srcTag- Sinal recebido [OK] (fora do mapa)"
                $lblLastKey.ForeColor = $colOk
                $lblStats.Text = "Testadas: $($testedSet.Count)"
            }
        })

    [System.Windows.Forms.Application]::AddMessageFilter($kbFilter)
    $dlg.Add_FormClosing({
            try { [System.Windows.Forms.Application]::RemoveMessageFilter($kbFilter) } catch {}
            try { if ($kbTracker) { $kbTracker.Dispose() } } catch {}
        })

    if ($Owner -and -not $Owner.IsDisposed) { [void]$dlg.ShowDialog($Owner) } else { [void]$dlg.ShowDialog() }
    $dlg.Dispose()
    $fontSec.Dispose()
    $fontNorm.Dispose()
    $fontKey.Dispose()
}

function New-StereoToneWavBytes {
    param(
        [string]$ToneProfile = "Sweep",
        [int]$DurationSec = 4,
        [string]$Channel = "Both"
    )
    if (-not ([System.Management.Automation.PSTypeName]'CliAudioToneGen').Type) {
        Add-Type -WarningAction SilentlyContinue @"
using System;
using System.IO;

public static class CliAudioToneGen {
    public static byte[] BuildStereoWav(string profile, int durationSec, string channel) {
        int sampleRate = 44100;
        int channels = 2;
        int bitsPerSample = 16;
        int totalSamples = Math.Max(sampleRate, sampleRate * Math.Max(1, Math.Min(10, durationSec)));
        int dataSize = totalSamples * channels * (bitsPerSample / 8);

        double startFreq = 440.0;
        double endFreq = 440.0;
        bool isSweep = false;

        switch (profile) {
            case "Sweep": isSweep = true; startFreq = 180.0; endFreq = 5000.0; break;
            case "180":   startFreq = 180.0; endFreq = 180.0; break;
            case "1000":  startFreq = 1000.0; endFreq = 1000.0; break;
            case "3500":  startFreq = 3500.0; endFreq = 3500.0; break;
            default:      startFreq = 440.0; endFreq = 440.0; break;
        }

        double leftGain = (channel == "R") ? 0.0 : 0.72;
        double rightGain = (channel == "L") ? 0.0 : 0.72;
        int fadeSamples = (int)(sampleRate * 0.015);
        double phase = 0.0;
        double logRatio = isSweep ? Math.Log(endFreq / startFreq) : 0.0;

        byte[] wav = new byte[44 + dataSize];
        using (var ms = new MemoryStream(wav, true))
        using (var bw = new BinaryWriter(ms)) {
            bw.Write(new char[] { 'R', 'I', 'F', 'F' });
            bw.Write(36 + dataSize);
            bw.Write(new char[] { 'W', 'A', 'V', 'E' });
            bw.Write(new char[] { 'f', 'm', 't', ' ' });
            bw.Write(16);
            bw.Write((short)1);
            bw.Write((short)channels);
            bw.Write(sampleRate);
            bw.Write(sampleRate * channels * (bitsPerSample / 8));
            bw.Write((short)(channels * (bitsPerSample / 8)));
            bw.Write((short)bitsPerSample);
            bw.Write(new char[] { 'd', 'a', 't', 'a' });
            bw.Write(dataSize);

            for (int i = 0; i < totalSamples; i++) {
                double tNorm = (double)i / (double)totalSamples;
                double freq = isSweep ? (startFreq * Math.Exp(logRatio * tNorm)) : startFreq;
                phase += (2.0 * Math.PI * freq) / sampleRate;
                double sample = Math.Sin(phase);

                double env = 1.0;
                if (i < fadeSamples) env = (double)i / fadeSamples;
                else if (i > totalSamples - fadeSamples) env = (double)(totalSamples - i) / fadeSamples;

                short sL = (short)(sample * env * leftGain * 32767.0);
                short sR = (short)(sample * env * rightGain * 32767.0);
                bw.Write(sL);
                bw.Write(sR);
            }
        }
        return wav;
    }
}
"@
    }
    return [CliAudioToneGen]::BuildStereoWav($ToneProfile, $DurationSec, $Channel)
}

function Show-AudioTesterModal {
    param(
        [System.Windows.Forms.Form]$Owner = $null,
        [bool]$IsDark = $true
    )

    if ($IsDark) {
        $bgMain = [System.Drawing.Color]::FromArgb(24, 24, 28)
        $bgCard = [System.Drawing.Color]::FromArgb(36, 36, 42)
        $bgInput = [System.Drawing.Color]::FromArgb(48, 48, 56)
        $fgText = [System.Drawing.Color]::FromArgb(242, 242, 247)
        $fgMuted = [System.Drawing.Color]::FromArgb(175, 175, 190)
        $borderCol = [System.Drawing.Color]::FromArgb(75, 75, 88)
        $accent = [System.Drawing.Color]::FromArgb(0, 120, 215)
        $colOk = [System.Drawing.Color]::FromArgb(52, 199, 122)
        $colStop = [System.Drawing.Color]::FromArgb(200, 48, 48)
    }
    else {
        $bgMain = [System.Drawing.Color]::FromArgb(243, 243, 247)
        $bgCard = [System.Drawing.Color]::FromArgb(255, 255, 255)
        $bgInput = [System.Drawing.Color]::FromArgb(248, 248, 252)
        $fgText = [System.Drawing.Color]::FromArgb(24, 24, 28)
        $fgMuted = [System.Drawing.Color]::FromArgb(95, 95, 108)
        $borderCol = [System.Drawing.Color]::FromArgb(200, 200, 212)
        $accent = [System.Drawing.Color]::FromArgb(0, 103, 192)
        $colOk = [System.Drawing.Color]::FromArgb(16, 137, 62)
        $colStop = [System.Drawing.Color]::FromArgb(186, 42, 42)
    }

    $fontTitle = New-Object System.Drawing.Font("Segoe UI", 10.5, [System.Drawing.FontStyle]::Bold)
    $fontSec = New-Object System.Drawing.Font("Segoe UI", 9.5, [System.Drawing.FontStyle]::Bold)
    $fontNorm = New-Object System.Drawing.Font("Segoe UI", 9.0, [System.Drawing.FontStyle]::Regular)
    $fontMono = New-Object System.Drawing.Font("Consolas", 8.8, [System.Drawing.FontStyle]::Regular)

    $dlg = New-Object System.Windows.Forms.Form
    $dlg.Text = "CLI Master Win - Diagn$([char]0x00F3)stico Ac$([char]0x00FA)stico (Est$([char]0x00E9)reo)"
    $dlg.Size = New-Object System.Drawing.Size(600, 415)
    $dlg.StartPosition = if ($Owner -and -not $Owner.IsDisposed) { "CenterParent" } else { "CenterScreen" }
    $dlg.FormBorderStyle = "FixedDialog"
    $dlg.MaximizeBox = $false; $dlg.MinimizeBox = $false
    $dlg.BackColor = $bgMain; $dlg.ForeColor = $fgText; $dlg.Font = $fontNorm
    $dlg.Add_HandleCreated({
            if ($IsDark) {
                try { $val = 1; [Win32Helper]::DwmSetWindowAttribute($dlg.Handle, [Win32Helper]::DWMWA_USE_IMMERSIVE_DARK_MODE, [ref]$val, 4) | Out-Null } catch {}
            }
        })

    $lblHdr = New-Object System.Windows.Forms.Label
    $lblHdr.Text = "Teste de Alto-Falantes / Fones (100% em Mem$([char]0x00F3)ria)"
    $lblHdr.Font = $fontTitle; $lblHdr.ForeColor = $fgText
    $lblHdr.Location = New-Object System.Drawing.Point(16, 12); $lblHdr.Size = New-Object System.Drawing.Size(552, 22)
    $dlg.Controls.Add($lblHdr)

    $devLines = @()
    try {
        $sndDevs = @(Get-CimInstance -ClassName Win32_SoundDevice -ErrorAction SilentlyContinue)
        foreach ($sd in $sndDevs) {
            $st = if ($sd.Status) { $sd.Status } else { "N/D" }
            $devLines += "- $($sd.Name)  [$st]"
        }
    }
    catch {}
    $devText = if ($devLines.Count -gt 0) { ($devLines -join "`r`n") } else { "Nenhum dispositivo de $([char]0x00E1)udio detectado." }
    $devMeas = [System.Windows.Forms.TextRenderer]::MeasureText(
        $devText,
        $fontMono,
        (New-Object System.Drawing.Size(528, 2000)),
        [System.Windows.Forms.TextFormatFlags]::WordBreak
    )
    $needDevScroll = ($devMeas.Height -gt 190)
    $txtDevsH = [Math]::Max(64, [Math]::Min(190, ($devMeas.Height + 10)))
    $pnlDevsH = 30 + $txtDevsH + 10
    $pnlCtrlY = 40 + $pnlDevsH + 10
    $footerBtnY = $pnlCtrlY + 174 + 10
    $dlgAudioH = $footerBtnY + 32 + 54

    $dlg.Size = New-Object System.Drawing.Size(600, $dlgAudioH)

    $pnlDevs = New-Object System.Windows.Forms.Panel
    $pnlDevs.Location = New-Object System.Drawing.Point(16, 40); $pnlDevs.Size = New-Object System.Drawing.Size(552, $pnlDevsH); $pnlDevs.BackColor = $bgCard
    $pnlDevs.Add_Paint({
            param($src, $e)
            $pen = New-Object System.Drawing.Pen($borderCol, 1)
            $e.Graphics.DrawRectangle($pen, 0, 0, ($src.Width - 1), ($src.Height - 1))
            $pen.Dispose()
        })
    $dlg.Controls.Add($pnlDevs)

    $lblDevT = New-Object System.Windows.Forms.Label
    $lblDevT.Text = "Dispositivos de $([char]0x00C1)udio Detectados (Win32_SoundDevice)"
    $lblDevT.Font = $fontSec; $lblDevT.ForeColor = $fgText
    $lblDevT.Location = New-Object System.Drawing.Point(12, 8); $lblDevT.Size = New-Object System.Drawing.Size(528, 18)
    $pnlDevs.Controls.Add($lblDevT)

    $txtDevs = New-Object System.Windows.Forms.TextBox
    $txtDevs.Multiline = $true; $txtDevs.ReadOnly = $true; $txtDevs.BorderStyle = "None"; $txtDevs.ScrollBars = $(if ($needDevScroll) { "Vertical" } else { "None" }); $txtDevs.TabStop = $false
    $txtDevs.BackColor = $bgCard; $txtDevs.ForeColor = $fgMuted; $txtDevs.Font = $fontMono
    $txtDevs.Location = New-Object System.Drawing.Point(12, 30); $txtDevs.Size = New-Object System.Drawing.Size(528, $txtDevsH)
    $txtDevs.Text = $devText
    $pnlDevs.Controls.Add($txtDevs)

    $pnlCtrl = New-Object System.Windows.Forms.Panel
    $pnlCtrl.Location = New-Object System.Drawing.Point(16, $pnlCtrlY); $pnlCtrl.Size = New-Object System.Drawing.Size(552, 174); $pnlCtrl.BackColor = $bgCard
    $pnlCtrl.Add_Paint({
            param($src, $e)
            $pen = New-Object System.Drawing.Pen($borderCol, 1)
            $e.Graphics.DrawRectangle($pen, 0, 0, ($src.Width - 1), ($src.Height - 1))
            $pen.Dispose()
        })
    $dlg.Controls.Add($pnlCtrl)

    $lblFreq = New-Object System.Windows.Forms.Label
    $lblFreq.Text = "Frequ$([char]0x00EA)ncia / Perfil:"; $lblFreq.Font = $fontSec; $lblFreq.ForeColor = $fgText
    $lblFreq.Location = New-Object System.Drawing.Point(14, 18); $lblFreq.AutoSize = $true
    $pnlCtrl.Controls.Add($lblFreq)

    $cmbFreq = New-StyledComboBox -X 160 -Y 14 -Width 376 -Height 26 -BgInput $bgInput -FgText $fgText -BorderColor $borderCol -Accent $accent
    $cmbFreq.AddItems(@(
            "Varredura / Sweep (180 Hz -> 5000 Hz)",
            "M$([char]0x00E9)dio (440 Hz) - Tom padr$([char]0x00E3)o",
            "Grave Aud$([char]0x00ED)vel (180 Hz) - Vibra$([char]0x00E7)$([char]0x00E3)o/cone",
            "M$([char]0x00E9)dio-Agudo (1000 Hz) - Clareza de voz",
            "Agudo (3500 Hz) - Chiados e estalos"
        ))
    $cmbFreq.SetIndex(0)
    $pnlCtrl.Controls.Add($cmbFreq.Control)

    $lblDur = New-Object System.Windows.Forms.Label
    $lblDur.Text = "Dura$([char]0x00E7)$([char]0x00E3)o:"; $lblDur.Font = $fontSec; $lblDur.ForeColor = $fgText
    $lblDur.Location = New-Object System.Drawing.Point(14, 54); $lblDur.AutoSize = $true
    $pnlCtrl.Controls.Add($lblDur)

    $cmbDur = New-StyledComboBox -X 160 -Y 50 -Width 200 -Height 26 -BgInput $bgInput -FgText $fgText -BorderColor $borderCol -Accent $accent
    $cmbDur.AddItems(@("2 segundos", "4 segundos", "8 segundos", "Cont$([char]0x00ED)nuo (Loop)"))
    $cmbDur.SetIndex(1)
    $pnlCtrl.Controls.Add($cmbDur.Control)

    $lblChTitle = New-Object System.Windows.Forms.Label
    $lblChTitle.Text = "Canal de Sa$([char]0x00ED)da:"; $lblChTitle.Font = $fontSec; $lblChTitle.ForeColor = $fgText
    $lblChTitle.Location = New-Object System.Drawing.Point(14, 92); $lblChTitle.AutoSize = $true
    $pnlCtrl.Controls.Add($lblChTitle)

    $btnLeft = New-Object System.Windows.Forms.Button
    $btnLeft.Text = "Esquerdo (L)"; $btnLeft.BackColor = $accent; $btnLeft.ForeColor = [System.Drawing.Color]::White
    $btnLeft.Font = $fontSec; $btnLeft.FlatStyle = "Flat"; $btnLeft.FlatAppearance.BorderSize = 0
    $btnLeft.Location = New-Object System.Drawing.Point(14, 118); $btnLeft.Size = New-Object System.Drawing.Size(124, 38)
    $pnlCtrl.Controls.Add($btnLeft)

    $btnRight = New-Object System.Windows.Forms.Button
    $btnRight.Text = "Direito (R)"; $btnRight.BackColor = $accent; $btnRight.ForeColor = [System.Drawing.Color]::White
    $btnRight.Font = $fontSec; $btnRight.FlatStyle = "Flat"; $btnRight.FlatAppearance.BorderSize = 0
    $btnRight.Location = New-Object System.Drawing.Point(146, 118); $btnRight.Size = New-Object System.Drawing.Size(124, 38)
    $pnlCtrl.Controls.Add($btnRight)

    $btnBoth = New-Object System.Windows.Forms.Button
    $btnBoth.Text = "Ambos (L + R)"; $btnBoth.BackColor = $accent; $btnBoth.ForeColor = [System.Drawing.Color]::White
    $btnBoth.Font = $fontSec; $btnBoth.FlatStyle = "Flat"; $btnBoth.FlatAppearance.BorderSize = 0
    $btnBoth.Location = New-Object System.Drawing.Point(278, 118); $btnBoth.Size = New-Object System.Drawing.Size(124, 38)
    $pnlCtrl.Controls.Add($btnBoth)

    $btnStop = New-Object System.Windows.Forms.Button
    $btnStop.Text = "Parar Som"; $btnStop.BackColor = $bgInput; $btnStop.ForeColor = $fgMuted
    $btnStop.Font = $fontSec; $btnStop.FlatStyle = "Flat"; $btnStop.FlatAppearance.BorderSize = 1; $btnStop.FlatAppearance.BorderColor = $borderCol
    $btnStop.Location = New-Object System.Drawing.Point(410, 118); $btnStop.Size = New-Object System.Drawing.Size(126, 38)
    $btnStop.Enabled = $false
    $pnlCtrl.Controls.Add($btnStop)

    $lblStatus = New-Object System.Windows.Forms.Label
    $lblStatus.Text = "Estado: Parado. Escolha o perfil e clique em L, R ou Ambos."
    $lblStatus.Font = $fontSec; $lblStatus.ForeColor = $fgMuted
    $lblStatus.Location = New-Object System.Drawing.Point(16, ($footerBtnY + 4)); $lblStatus.Size = New-Object System.Drawing.Size(420, 24)
    $dlg.Controls.Add($lblStatus)

    $btnClose = New-Object System.Windows.Forms.Button
    $btnClose.Text = "Fechar"; $btnClose.BackColor = $bgInput; $btnClose.ForeColor = $fgText
    $btnClose.Font = $fontSec; $btnClose.FlatStyle = "Flat"; $btnClose.FlatAppearance.BorderColor = $borderCol
    $btnClose.Location = New-Object System.Drawing.Point(448, $footerBtnY); $btnClose.Size = New-Object System.Drawing.Size(120, 32)
    $btnClose.Add_Click({ $dlg.Close() })
    $dlg.Controls.Add($btnClose)

    $audioState = @{ Player = $null; Stream = $null }
    $stopTimer = New-Object System.Windows.Forms.Timer

    $stopAudioTest = {
        param([string]$Msg = "Estado: Parado.")
        try { $stopTimer.Stop() } catch {}
        try { if ($audioState.Player) { $audioState.Player.Stop(); $audioState.Player.Dispose() } } catch {}
        try { if ($audioState.Stream) { $audioState.Stream.Dispose() } } catch {}
        $audioState.Player = $null
        $audioState.Stream = $null
        $btnStop.Enabled = $false
        $btnStop.BackColor = $bgInput
        $btnStop.ForeColor = $fgMuted
        $btnStop.FlatAppearance.BorderSize = 1
        $lblStatus.Text = $Msg
        $lblStatus.ForeColor = $fgMuted
    }

    $stopTimer.Add_Tick({
            & $stopAudioTest -Msg "Estado: Reprodu$([char]0x00E7)$([char]0x00E3)o conclu$([char]0x00ED)da."
        })

    $playChannel = {
        param([string]$Ch)
        & $stopAudioTest
        $profCode = switch ($cmbFreq.SelectedIndex) {
            1 { "440" }
            2 { "180" }
            3 { "1000" }
            4 { "3500" }
            default { "Sweep" }
        }
        $isLoop = ($cmbDur.SelectedIndex -eq 3)
        $durSec = switch ($cmbDur.SelectedIndex) {
            0 { 2 }
            2 { 8 }
            3 { 4 }
            default { 4 }
        }
        $chTxt = switch ($Ch) { "L" { "Esquerdo (L)" } "R" { "Direito (R)" } default { "Ambos (L + R)" } }
        try {
            $lblStatus.Text = "Gerando sinal em mem$([char]0x00F3)ria..."
            [System.Windows.Forms.Application]::DoEvents()
            $wavBytes = New-StereoToneWavBytes -ToneProfile $profCode -DurationSec $durSec -Channel $Ch
            $ms = New-Object System.IO.MemoryStream(, $wavBytes)
            $player = New-Object System.Media.SoundPlayer($ms)
            $audioState.Stream = $ms
            $audioState.Player = $player
            $btnStop.Enabled = $true
            $btnStop.BackColor = $colStop
            $btnStop.ForeColor = [System.Drawing.Color]::White
            $btnStop.FlatAppearance.BorderSize = 0
            $lblStatus.ForeColor = $colOk
            if ($isLoop) {
                $player.PlayLooping()
                $lblStatus.Text = "Tocando (Loop): $chTxt"
            }
            else {
                $player.Play()
                $stopTimer.Interval = ($durSec * 1000) + 150
                $stopTimer.Start()
                $lblStatus.Text = "Tocando ($durSec s): $chTxt"
            }
        }
        catch {
            & $stopAudioTest -Msg "Erro ao reproduzir $([char]0x00E1)udio: $($_.Exception.Message)"
        }
    }

    $btnLeft.Add_Click({ & $playChannel "L" })
    $btnRight.Add_Click({ & $playChannel "R" })
    $btnBoth.Add_Click({ & $playChannel "Both" })
    $btnStop.Add_Click({ & $stopAudioTest })

    $dlg.Add_FormClosing({
            & $stopAudioTest
            try { $stopTimer.Dispose() } catch {}
        })

    if ($Owner -and -not $Owner.IsDisposed) { [void]$dlg.ShowDialog($Owner) } else { [void]$dlg.ShowDialog() }
    $dlg.Dispose()
    $fontTitle.Dispose()
    $fontSec.Dispose()
    $fontNorm.Dispose()
    $fontMono.Dispose()
}

function Show-WebcamDiagnosticsModal {
    param(
        [System.Windows.Forms.Form]$Owner = $null,
        [bool]$IsDark = $true
    )

    if ($IsDark) {
        $bgMain = [System.Drawing.Color]::FromArgb(24, 24, 28)
        $bgCard = [System.Drawing.Color]::FromArgb(36, 36, 42)
        $bgInput = [System.Drawing.Color]::FromArgb(48, 48, 56)
        $fgText = [System.Drawing.Color]::FromArgb(242, 242, 247)
        $fgMuted = [System.Drawing.Color]::FromArgb(175, 175, 190)
        $borderCol = [System.Drawing.Color]::FromArgb(75, 75, 88)
        $accent = [System.Drawing.Color]::FromArgb(0, 120, 215)
        $colOk = [System.Drawing.Color]::FromArgb(52, 199, 122)
        $colWarn = [System.Drawing.Color]::FromArgb(235, 175, 45)
    }
    else {
        $bgMain = [System.Drawing.Color]::FromArgb(243, 243, 247)
        $bgCard = [System.Drawing.Color]::FromArgb(255, 255, 255)
        $bgInput = [System.Drawing.Color]::FromArgb(248, 248, 252)
        $fgText = [System.Drawing.Color]::FromArgb(24, 24, 28)
        $fgMuted = [System.Drawing.Color]::FromArgb(95, 95, 108)
        $borderCol = [System.Drawing.Color]::FromArgb(200, 200, 212)
        $accent = [System.Drawing.Color]::FromArgb(0, 103, 192)
        $colOk = [System.Drawing.Color]::FromArgb(16, 137, 62)
        $colWarn = [System.Drawing.Color]::FromArgb(196, 120, 0)
    }

    $fontTitle = New-Object System.Drawing.Font("Segoe UI", 10.5, [System.Drawing.FontStyle]::Bold)
    $fontSec = New-Object System.Drawing.Font("Segoe UI", 9.5, [System.Drawing.FontStyle]::Bold)
    $fontNorm = New-Object System.Drawing.Font("Segoe UI", 9.0, [System.Drawing.FontStyle]::Regular)
    $fontMono = New-Object System.Drawing.Font("Consolas", 8.8, [System.Drawing.FontStyle]::Regular)

    $cams = @()
    $hasOkCam = $false
    $signedDrivers = @()
    try {
        $signedDrivers = @(Get-CimInstance -ClassName Win32_PnPSignedDriver -ErrorAction SilentlyContinue | Where-Object { $_.DeviceClass -in @("Camera", "Image") })
    }
    catch {}

    try {
        $pnpCams = @(Get-PnpDevice -Class Camera, Image -PresentOnly -ErrorAction SilentlyContinue)
        foreach ($pc in $pnpCams) {
            $st = "$($pc.Status)"
            if ($st -eq "OK") { $hasOkCam = $true }
            $instId = "$($pc.InstanceId)"
            $drv = $signedDrivers | Where-Object { $_.DeviceID -eq $instId } | Select-Object -First 1
            $mfg = if ($drv -and $drv.Manufacturer) { "$($drv.Manufacturer)" } else { "N/D" }
            $ver = if ($drv -and $drv.DriverVersion) { "$($drv.DriverVersion)" } else { "N/D" }
            $dtStr = "N/D"
            if ($drv -and $drv.DriverDate) {
                try { $dtStr = ([datetime]$drv.DriverDate).ToString("dd/MM/yyyy") } catch {}
            }
            $cams += [PSCustomObject]@{
                Name   = if ($pc.FriendlyName) { "$($pc.FriendlyName)" } else { "C$([char]0x00E2)mera" }
                Status = $st
                Class  = "$($pc.Class)"
                Manuf  = $mfg
                Ver    = $ver
                Date   = $dtStr
                HwId   = $instId
            }
        }
    }
    catch {}

    $hasCamApp = $false
    try {
        $camPkg = Get-AppxPackage -Name "Microsoft.WindowsCamera" -ErrorAction SilentlyContinue
        if ($camPkg) { $hasCamApp = $true }
    }
    catch {}

    $dlg = New-Object System.Windows.Forms.Form
    $dlg.Text = "CLI Master Win - Diagn$([char]0x00F3)stico T$([char]0x00E9)cnico de Webcam"
    $dlg.Size = New-Object System.Drawing.Size(650, 440)
    $dlg.StartPosition = if ($Owner -and -not $Owner.IsDisposed) { "CenterParent" } else { "CenterScreen" }
    $dlg.FormBorderStyle = "FixedDialog"
    $dlg.MaximizeBox = $false; $dlg.MinimizeBox = $false
    $dlg.BackColor = $bgMain; $dlg.ForeColor = $fgText; $dlg.Font = $fontNorm
    $dlg.Add_HandleCreated({
            if ($IsDark) {
                try { $val = 1; [Win32Helper]::DwmSetWindowAttribute($dlg.Handle, [Win32Helper]::DWMWA_USE_IMMERSIVE_DARK_MODE, [ref]$val, 4) | Out-Null } catch {}
            }
        })

    $lblHdr = New-Object System.Windows.Forms.Label
    $lblHdr.Text = if ($cams.Count -eq 0) {
        "Nenhuma c$([char]0x00E2)mera detectada"
    }
    elseif ($hasOkCam) {
        "Webcam detectada e driver ativo (OK)"
    }
    else {
        "Webcam detectada com alerta/erro de driver"
    }
    $lblHdr.Font = $fontTitle
    $lblHdr.ForeColor = if ($hasOkCam) { $colOk } else { $colWarn }
    $repLines = @("=== DISPOSITIVOS DE C$([char]0x00C2)MERA / IMAGEM ===", "")
    if ($cams.Count -eq 0) {
        $repLines += "Nenhuma c$([char]0x00E2)mera integrada ou USB foi detectada nas classes Camera/Image."
        $repLines += "Verifique a conex$([char]0x00E3)o f$([char]0x00ED)sica, trava de privacidade ou se o driver est$([char]0x00E1) ausente."
    }
    else {
        foreach ($cm in $cams) {
            $stDesc = switch ($cm.Status) {
                "OK" { "OK (Ativa / Funcionando)" }
                "Error" { "Erro (Falha no driver ou dispositivo)" }
                "Unknown" { "Desconhecido / Desconectado" }
                default { $cm.Status }
            }
            $repLines += "Modelo / Nome  : $($cm.Name)"
            $repLines += "Status         : $stDesc"
            $repLines += "Classe         : $($cm.Class)"
            $repLines += "Fabricante     : $($cm.Manuf)"
            $repLines += "Vers$([char]0x00E3)o / Data  : $($cm.Ver)  |  $($cm.Date)"
            $repLines += "Hardware ID    : $($cm.HwId)"
            $repLines += "------------------------------------------------------------"
        }
    }
    $repText = ($repLines -join "`r`n").TrimEnd()

    $noteTxt = "Nota: A imagem ao vivo n$([char]0x00E3)o $([char]0x00E9) aberta nesta janela para evitar consumo elevado de CPU/mem$([char]0x00F3)ria e garantir estabilidade em computadores mais antigos de bancada.`r`n`r`n"
    if ($hasOkCam) {
        $noteTxt += "Tudo indica que o hardware e o driver est$([char]0x00E3)o funcionando. Para validar a imagem, abra o app C$([char]0x00E2)mera do Windows ou um navegador."
    }
    else {
        $noteTxt += "Verifique o Gerenciador de Dispositivos (aba Sistema) caso haja falha de driver ou dispositivo ausente."
    }

    $camCardW = 668
    $camTextW = $camCardW - 24
    $repMeas = [System.Windows.Forms.TextRenderer]::MeasureText(
        $repText,
        $fontMono,
        (New-Object System.Drawing.Size($camTextW, 2000)),
        [System.Windows.Forms.TextFormatFlags]::WordBreak
    )
    $needRepScroll = ($repMeas.Height -gt 320)
    $txtRepH = [Math]::Max(130, [Math]::Min(320, ($repMeas.Height + 12)))
    $pnlRepH = $txtRepH + 20

    $noteMeas = [System.Windows.Forms.TextRenderer]::MeasureText(
        $noteTxt,
        $fontNorm,
        (New-Object System.Drawing.Size(($camCardW - 28), 2000)),
        [System.Windows.Forms.TextFormatFlags]::WordBreak
    )
    $lblNoteH = [Math]::Max(68, ($noteMeas.Height + 12))
    $pnlNoteH = $lblNoteH + 20
    $pnlNoteY = 40 + $pnlRepH + 10
    $camBtnY = $pnlNoteY + $pnlNoteH + 12
    $dlgCamH = $camBtnY + 34 + 54

    $dlg.Size = New-Object System.Drawing.Size(716, $dlgCamH)
    $lblHdr.Size = New-Object System.Drawing.Size($camCardW, 22)
    $dlg.Controls.Add($lblHdr)

    $pnlRep = New-Object System.Windows.Forms.Panel
    $pnlRep.Location = New-Object System.Drawing.Point(16, 40); $pnlRep.Size = New-Object System.Drawing.Size($camCardW, $pnlRepH); $pnlRep.BackColor = $bgCard
    $pnlRep.Add_Paint({
            param($src, $e)
            $pen = New-Object System.Drawing.Pen($borderCol, 1)
            $e.Graphics.DrawRectangle($pen, 0, 0, ($src.Width - 1), ($src.Height - 1))
            $pen.Dispose()
        })
    $dlg.Controls.Add($pnlRep)

    $txtRep = New-Object System.Windows.Forms.TextBox
    $txtRep.Multiline = $true; $txtRep.ReadOnly = $true; $txtRep.BorderStyle = "None"; $txtRep.ScrollBars = $(if ($needRepScroll) { "Vertical" } else { "None" }); $txtRep.TabStop = $false
    $txtRep.BackColor = $bgCard; $txtRep.ForeColor = $fgText; $txtRep.Font = $fontMono
    $txtRep.Location = New-Object System.Drawing.Point(12, 10); $txtRep.Size = New-Object System.Drawing.Size($camTextW, $txtRepH)
    $txtRep.Text = $repText
    $pnlRep.Controls.Add($txtRep)

    $pnlNote = New-Object System.Windows.Forms.Panel
    $pnlNote.Location = New-Object System.Drawing.Point(16, $pnlNoteY); $pnlNote.Size = New-Object System.Drawing.Size($camCardW, $pnlNoteH); $pnlNote.BackColor = $bgCard
    $pnlNote.Add_Paint({
            param($src, $e)
            $pen = New-Object System.Drawing.Pen($borderCol, 1)
            $e.Graphics.DrawRectangle($pen, 0, 0, ($src.Width - 1), ($src.Height - 1))
            $pen.Dispose()
            $bar = New-Object System.Drawing.SolidBrush($accent)
            $e.Graphics.FillRectangle($bar, 0, 0, 4, $src.Height)
            $bar.Dispose()
        })
    $dlg.Controls.Add($pnlNote)

    $lblNote = New-Object System.Windows.Forms.Label
    $lblNote.Font = $fontNorm; $lblNote.ForeColor = $fgMuted
    $lblNote.Location = New-Object System.Drawing.Point(14, 10); $lblNote.Size = New-Object System.Drawing.Size(($camCardW - 28), $lblNoteH)
    $lblNote.Text = $noteTxt
    $pnlNote.Controls.Add($lblNote)

    if ($hasOkCam -and $hasCamApp) {
        $btnOpenCam = New-Object System.Windows.Forms.Button
        $btnOpenCam.Text = "Abrir C$([char]0x00E2)mera do Windows"
        $btnOpenCam.BackColor = $accent; $btnOpenCam.ForeColor = [System.Drawing.Color]::White
        $btnOpenCam.Font = $fontSec; $btnOpenCam.FlatStyle = "Flat"; $btnOpenCam.FlatAppearance.BorderSize = 0
        $btnOpenCam.Location = New-Object System.Drawing.Point(16, $camBtnY); $btnOpenCam.Size = New-Object System.Drawing.Size(220, 34)
        $btnOpenCam.Add_Click({
                try { Start-Process "microsoft.windows.camera:" } catch {}
            })
        $dlg.Controls.Add($btnOpenCam)
    }

    $btnClose = New-Object System.Windows.Forms.Button
    $btnClose.Text = "Fechar"; $btnClose.BackColor = $bgInput; $btnClose.ForeColor = $fgText
    $btnClose.Font = $fontSec; $btnClose.FlatStyle = "Flat"; $btnClose.FlatAppearance.BorderColor = $borderCol
    $btnClose.Location = New-Object System.Drawing.Point((16 + $camCardW - 120), $camBtnY); $btnClose.Size = New-Object System.Drawing.Size(120, 34)
    $btnClose.Add_Click({ $dlg.Close() })
    $dlg.Controls.Add($btnClose)

    if ($Owner -and -not $Owner.IsDisposed) { [void]$dlg.ShowDialog($Owner) } else { [void]$dlg.ShowDialog() }
    $dlg.Dispose()
    $fontTitle.Dispose()
    $fontSec.Dispose()
    $fontNorm.Dispose()
    $fontMono.Dispose()
}

function Show-CreateRestorePointModal {
    param([System.Windows.Forms.Form]$Owner = $null, [bool]$IsDark = $true)
    if ($IsDark) {
        $bgMain = [System.Drawing.Color]::FromArgb(24, 24, 28); $bgCard = [System.Drawing.Color]::FromArgb(36, 36, 42)
        $bgInput = [System.Drawing.Color]::FromArgb(48, 48, 56); $fgText = [System.Drawing.Color]::FromArgb(242, 242, 247)
        $fgMuted = [System.Drawing.Color]::FromArgb(175, 175, 190); $borderCol = [System.Drawing.Color]::FromArgb(75, 75, 88)
        $accent = [System.Drawing.Color]::FromArgb(0, 120, 215)
    }
    else {
        $bgMain = [System.Drawing.Color]::FromArgb(236, 238, 243); $bgCard = [System.Drawing.Color]::FromArgb(255, 255, 255)
        $bgInput = [System.Drawing.Color]::FromArgb(248, 248, 252); $fgText = [System.Drawing.Color]::FromArgb(24, 24, 28)
        $fgMuted = [System.Drawing.Color]::FromArgb(95, 95, 108); $borderCol = [System.Drawing.Color]::FromArgb(182, 186, 198)
        $accent = [System.Drawing.Color]::FromArgb(0, 103, 192)
    }
    $fontSec = New-Object System.Drawing.Font("Segoe UI", 9.5, [System.Drawing.FontStyle]::Bold)
    $fontNorm = New-Object System.Drawing.Font("Segoe UI", 9.5, [System.Drawing.FontStyle]::Regular)

    $dlg = New-Object System.Windows.Forms.Form
    $dlg.Text = "Criar Ponto de Restaura$([char]0x00E7)$([char]0x00E3)o"; $dlg.Size = New-Object System.Drawing.Size(450, 210)
    $dlg.StartPosition = if ($Owner -and -not $Owner.IsDisposed) { "CenterParent" } else { "CenterScreen" }
    $dlg.FormBorderStyle = "FixedDialog"; $dlg.MaximizeBox = $false; $dlg.MinimizeBox = $false
    $dlg.BackColor = $bgMain; $dlg.ForeColor = $fgText; $dlg.Font = $fontNorm
    $dlg.Add_HandleCreated({ if ($IsDark) { try { $val = 1; [Win32Helper]::DwmSetWindowAttribute($dlg.Handle, [Win32Helper]::DWMWA_USE_IMMERSIVE_DARK_MODE, [ref]$val, 4) | Out-Null } catch {} } })

    $pnl = New-Object System.Windows.Forms.Panel; $pnl.Location = New-Object System.Drawing.Point(16, 14); $pnl.Size = New-Object System.Drawing.Size(402, 102); $pnl.BackColor = $bgCard
    $pnl.Add_Paint({ param($src, $e); $pen = New-Object System.Drawing.Pen($borderCol, 1); $e.Graphics.DrawRectangle($pen, 0, 0, ($src.Width - 1), ($src.Height - 1)); $pen.Dispose() })
    $dlg.Controls.Add($pnl)

    $lbl = New-Object System.Windows.Forms.Label; $lbl.Text = "Nome / Descri$([char]0x00E7)$([char]0x00E3)o do Ponto de Restaura$([char]0x00E7)$([char]0x00E3)o:"; $lbl.Font = $fontSec; $lbl.Location = New-Object System.Drawing.Point(14, 12); $lbl.AutoSize = $true; $pnl.Controls.Add($lbl)
    $txtName = New-Object System.Windows.Forms.TextBox; $txtName.Text = "CLI-Master-Win"; $txtName.BackColor = $bgInput; $txtName.ForeColor = $fgText; $txtName.BorderStyle = "FixedSingle"; $txtName.Location = New-Object System.Drawing.Point(14, 40); $txtName.Size = New-Object System.Drawing.Size(374, 26); $pnl.Controls.Add($txtName)
    $lblHint = New-Object System.Windows.Forms.Label; $lblHint.Text = "Digite um nome para identificar este ponto na lista do Windows."; $lblHint.ForeColor = $fgMuted; $lblHint.Location = New-Object System.Drawing.Point(14, 72); $lblHint.Size = New-Object System.Drawing.Size(374, 20); $pnl.Controls.Add($lblHint)

    $btnCreate = New-Object System.Windows.Forms.Button; $btnCreate.Text = "Criar Ponto"; $btnCreate.BackColor = $accent; $btnCreate.ForeColor = [System.Drawing.Color]::White; $btnCreate.Font = $fontSec; $btnCreate.FlatStyle = "Flat"; $btnCreate.FlatAppearance.BorderSize = 0; $btnCreate.Location = New-Object System.Drawing.Point(202, 126); $btnCreate.Size = New-Object System.Drawing.Size(104, 34); $dlg.Controls.Add($btnCreate)
    $btnCancel = New-Object System.Windows.Forms.Button; $btnCancel.Text = "Cancelar"; $btnCancel.BackColor = $bgInput; $btnCancel.ForeColor = $fgText; $btnCancel.FlatStyle = "Flat"; $btnCancel.FlatAppearance.BorderColor = $borderCol; $btnCancel.Location = New-Object System.Drawing.Point(314, 126); $btnCancel.Size = New-Object System.Drawing.Size(104, 34); $btnCancel.Add_Click({ $dlg.DialogResult = [System.Windows.Forms.DialogResult]::Cancel; $dlg.Close() }); $dlg.Controls.Add($btnCancel)

    $script:RpChosenName = $null
    $btnCreate.Add_Click({
            $valName = $txtName.Text.Trim()
            if ([string]::IsNullOrWhiteSpace($valName)) {
                $null = Show-ThemedMessageBox -Message "Informe um nome para o ponto de restaura$([char]0x00E7)$([char]0x00E3)o." -Title "Aviso" -Buttons "OK" -Icon "Warning" -Owner $dlg -IsDark $IsDark
                return
            }
            $script:RpChosenName = $valName; $dlg.DialogResult = [System.Windows.Forms.DialogResult]::OK; $dlg.Close()
        })
    $dlg.AcceptButton = $btnCreate; $dlg.CancelButton = $btnCancel
    $dlg.Add_Shown({ $txtName.Focus(); $txtName.SelectAll() })
    $res = if ($Owner -and -not $Owner.IsDisposed) { $dlg.ShowDialog($Owner) } else { $dlg.ShowDialog() }
    $dlg.Dispose(); $fontSec.Dispose(); $fontNorm.Dispose()
    if ($res -eq [System.Windows.Forms.DialogResult]::OK) { return $script:RpChosenName }
    return $null
}

function Show-CreateLocalUserModal {
    param([System.Windows.Forms.Form]$Owner = $null, [bool]$IsDark = $true)
    if ($IsDark) {
        $bgMain = [System.Drawing.Color]::FromArgb(24, 24, 28); $bgCard = [System.Drawing.Color]::FromArgb(36, 36, 42)
        $bgInput = [System.Drawing.Color]::FromArgb(48, 48, 56); $fgText = [System.Drawing.Color]::FromArgb(242, 242, 247)
        $borderCol = [System.Drawing.Color]::FromArgb(75, 75, 88); $accent = [System.Drawing.Color]::FromArgb(0, 120, 215)
    }
    else {
        $bgMain = [System.Drawing.Color]::FromArgb(236, 238, 243); $bgCard = [System.Drawing.Color]::FromArgb(255, 255, 255)
        $bgInput = [System.Drawing.Color]::FromArgb(248, 248, 252); $fgText = [System.Drawing.Color]::FromArgb(24, 24, 28)
        $borderCol = [System.Drawing.Color]::FromArgb(182, 186, 198); $accent = [System.Drawing.Color]::FromArgb(0, 103, 192)
    }
    $fontSec = New-Object System.Drawing.Font("Segoe UI", 9.5, [System.Drawing.FontStyle]::Bold)
    $fontNorm = New-Object System.Drawing.Font("Segoe UI", 9.5, [System.Drawing.FontStyle]::Regular)

    $dlg = New-Object System.Windows.Forms.Form
    $dlg.Text = "Criar Novo Usu$([char]0x00E1)rio Local"; $dlg.Size = New-Object System.Drawing.Size(460, 312)
    $dlg.StartPosition = if ($Owner -and -not $Owner.IsDisposed) { "CenterParent" } else { "CenterScreen" }
    $dlg.FormBorderStyle = "FixedDialog"; $dlg.MaximizeBox = $false; $dlg.MinimizeBox = $false
    $dlg.BackColor = $bgMain; $dlg.ForeColor = $fgText; $dlg.Font = $fontNorm
    $dlg.Add_HandleCreated({ if ($IsDark) { try { $val = 1; [Win32Helper]::DwmSetWindowAttribute($dlg.Handle, [Win32Helper]::DWMWA_USE_IMMERSIVE_DARK_MODE, [ref]$val, 4) | Out-Null } catch {} } })

    $pnl = New-Object System.Windows.Forms.Panel; $pnl.Location = New-Object System.Drawing.Point(16, 14); $pnl.Size = New-Object System.Drawing.Size(412, 204); $pnl.BackColor = $bgCard
    $pnl.Add_Paint({ param($src, $e); $pen = New-Object System.Drawing.Pen($borderCol, 1); $e.Graphics.DrawRectangle($pen, 0, 0, ($src.Width - 1), ($src.Height - 1)); $pen.Dispose() })
    $dlg.Controls.Add($pnl)

    $lblName = New-Object System.Windows.Forms.Label; $lblName.Text = "Nome do Usu$([char]0x00E1)rio:"; $lblName.Font = $fontSec; $lblName.Location = New-Object System.Drawing.Point(14, 14); $lblName.Size = New-Object System.Drawing.Size(384, 20); $pnl.Controls.Add($lblName)
    $txtUser = New-Object System.Windows.Forms.TextBox; $txtUser.BackColor = $bgInput; $txtUser.ForeColor = $fgText; $txtUser.BorderStyle = "FixedSingle"; $txtUser.Location = New-Object System.Drawing.Point(14, 38); $txtUser.Size = New-Object System.Drawing.Size(384, 26); $pnl.Controls.Add($txtUser)

    $lblPass = New-Object System.Windows.Forms.Label; $lblPass.Text = "Senha (deixe em branco para criar sem senha):"; $lblPass.Font = $fontSec; $lblPass.Location = New-Object System.Drawing.Point(14, 78); $lblPass.Size = New-Object System.Drawing.Size(384, 20); $pnl.Controls.Add($lblPass)
    $txtPass = New-Object System.Windows.Forms.TextBox; $txtPass.UseSystemPasswordChar = $true; $txtPass.BackColor = $bgInput; $txtPass.ForeColor = $fgText; $txtPass.BorderStyle = "FixedSingle"; $txtPass.Location = New-Object System.Drawing.Point(14, 102); $txtPass.Size = New-Object System.Drawing.Size(384, 26); $pnl.Controls.Add($txtPass)

    $lblRole = New-Object System.Windows.Forms.Label; $lblRole.Text = "Permiss$([char]0x00E3)o:"; $lblRole.Font = $fontSec; $lblRole.Location = New-Object System.Drawing.Point(14, 150); $lblRole.Size = New-Object System.Drawing.Size(92, 20); $pnl.Controls.Add($lblRole)
    $cmbRole = New-StyledComboBox -X 110 -Y 146 -Width 288 -Height 26 -BgInput $bgInput -FgText $fgText -BorderColor $borderCol -Accent $accent
    $cmbRole.AddItems(@("Administrador", "Usu$([char]0x00E1)rio Padr$([char]0x00E3)o")); $cmbRole.SetIndex(0); $pnl.Controls.Add($cmbRole.Control)

    $btnCreate = New-Object System.Windows.Forms.Button; $btnCreate.Text = "Criar Usu$([char]0x00E1)rio"; $btnCreate.BackColor = $accent; $btnCreate.ForeColor = [System.Drawing.Color]::White; $btnCreate.Font = $fontSec; $btnCreate.FlatStyle = "Flat"; $btnCreate.FlatAppearance.BorderSize = 0; $btnCreate.Location = New-Object System.Drawing.Point(188, 228); $btnCreate.Size = New-Object System.Drawing.Size(128, 34); $dlg.Controls.Add($btnCreate)
    $btnCancel = New-Object System.Windows.Forms.Button; $btnCancel.Text = "Cancelar"; $btnCancel.BackColor = $bgInput; $btnCancel.ForeColor = $fgText; $btnCancel.FlatStyle = "Flat"; $btnCancel.FlatAppearance.BorderColor = $borderCol; $btnCancel.Location = New-Object System.Drawing.Point(324, 228); $btnCancel.Size = New-Object System.Drawing.Size(104, 34); $btnCancel.Add_Click({ $dlg.Close() }); $dlg.Controls.Add($btnCancel)

    $script:CreatedUserOk = $false
    $btnCreate.Add_Click({
            $uName = $txtUser.Text.Trim()
            if ([string]::IsNullOrWhiteSpace($uName)) {
                $null = Show-ThemedMessageBox -Message "Informe o nome do novo usu$([char]0x00E1)rio." -Title "Aviso" -Buttons "OK" -Icon "Warning" -Owner $dlg -IsDark $IsDark
                return
            }
            try {
                $isAdminRole = ($cmbRole.SelectedIndex -eq 0)
                if ([string]::IsNullOrEmpty($txtPass.Text)) {
                    $null = New-LocalUser -Name $uName -NoPassword -AccountNeverExpires -ErrorAction Stop
                }
                else {
                    $secPwd = ConvertTo-SecureString $txtPass.Text -AsPlainText -Force
                    $null = New-LocalUser -Name $uName -Password $secPwd -AccountNeverExpires -ErrorAction Stop
                }
                $adminSid = New-Object System.Security.Principal.SecurityIdentifier("S-1-5-32-544")
                $usersSid = New-Object System.Security.Principal.SecurityIdentifier("S-1-5-32-545")
                $targetSid = if ($isAdminRole) { $adminSid } else { $usersSid }
                $grpName = $targetSid.Translate([System.Security.Principal.NTAccount]).Value.Split('\')[-1]
                Add-LocalGroupMember -Group $grpName -Member $uName -ErrorAction Stop
                $script:CreatedUserOk = $true
                $roleLabel = if ($isAdminRole) { "Administrador" } else { "Usu$([char]0x00E1)rio Padr$([char]0x00E3)o" }
                $null = Show-ThemedMessageBox -Message "Usu$([char]0x00E1)rio '$uName' ($roleLabel) criado com sucesso!" -Title "Sucesso" -Buttons "OK" -Icon "Information" -Owner $dlg -IsDark $IsDark
                $dlg.Close()
            }
            catch { $null = Show-ThemedMessageBox -Message "Erro ao criar usu$([char]0x00E1)rio '$uName':`r`n$($_.Exception.Message)" -Title "Erro" -Buttons "OK" -Icon "Error" -Owner $dlg -IsDark $IsDark }
        })
    $dlg.AcceptButton = $btnCreate; $dlg.CancelButton = $btnCancel; $dlg.Add_Shown({ $txtUser.Focus() })
    if ($Owner -and -not $Owner.IsDisposed) { [void]$dlg.ShowDialog($Owner) } else { [void]$dlg.ShowDialog() }
    $dlg.Dispose(); $fontSec.Dispose(); $fontNorm.Dispose()
    return $script:CreatedUserOk
}

function Show-ManageLocalUsersModal {
    param([System.Windows.Forms.Form]$Owner = $null, [bool]$IsDark = $true)
    if ($IsDark) {
        $bgMain = [System.Drawing.Color]::FromArgb(24, 24, 28); $bgCard = [System.Drawing.Color]::FromArgb(36, 36, 42)
        $bgInput = [System.Drawing.Color]::FromArgb(48, 48, 56); $fgText = [System.Drawing.Color]::FromArgb(242, 242, 247)
        $fgMuted = [System.Drawing.Color]::FromArgb(175, 175, 190); $borderCol = [System.Drawing.Color]::FromArgb(75, 75, 88)
        $accent = [System.Drawing.Color]::FromArgb(0, 120, 215); $colDanger = [System.Drawing.Color]::FromArgb(200, 48, 48)
    }
    else {
        $bgMain = [System.Drawing.Color]::FromArgb(236, 238, 243); $bgCard = [System.Drawing.Color]::FromArgb(255, 255, 255)
        $bgInput = [System.Drawing.Color]::FromArgb(248, 248, 252); $fgText = [System.Drawing.Color]::FromArgb(24, 24, 28)
        $fgMuted = [System.Drawing.Color]::FromArgb(95, 95, 108); $borderCol = [System.Drawing.Color]::FromArgb(182, 186, 198)
        $accent = [System.Drawing.Color]::FromArgb(0, 103, 192); $colDanger = [System.Drawing.Color]::FromArgb(186, 42, 42)
    }
    $fontSec = New-Object System.Drawing.Font("Segoe UI", 9.5, [System.Drawing.FontStyle]::Bold)
    $fontNorm = New-Object System.Drawing.Font("Segoe UI", 9.5, [System.Drawing.FontStyle]::Regular)

    $dlg = New-Object System.Windows.Forms.Form
    $dlg.Text = "Gerenciar Usu$([char]0x00E1)rios Locais"; $dlg.Size = New-Object System.Drawing.Size(640, 360)
    $dlg.StartPosition = if ($Owner -and -not $Owner.IsDisposed) { "CenterParent" } else { "CenterScreen" }
    $dlg.FormBorderStyle = "FixedDialog"; $dlg.MaximizeBox = $false; $dlg.MinimizeBox = $false
    $dlg.BackColor = $bgMain; $dlg.ForeColor = $fgText; $dlg.Font = $fontNorm
    $dlg.Add_HandleCreated({ if ($IsDark) { try { $val = 1; [Win32Helper]::DwmSetWindowAttribute($dlg.Handle, [Win32Helper]::DWMWA_USE_IMMERSIVE_DARK_MODE, [ref]$val, 4) | Out-Null } catch {} } })

    $lblTop = New-Object System.Windows.Forms.Label; $lblTop.Text = "Selecione uma conta local para editar permiss$([char]0x00E3)o, status, senha ou excluir:"; $lblTop.Font = $fontSec; $lblTop.Location = New-Object System.Drawing.Point(16, 12); $lblTop.AutoSize = $true; $dlg.Controls.Add($lblTop)
    $lstUsers = New-Object System.Windows.Forms.ListBox; $lstUsers.Location = New-Object System.Drawing.Point(16, 38); $lstUsers.Size = New-Object System.Drawing.Size(592, 150); $lstUsers.BackColor = $bgCard; $lstUsers.ForeColor = $fgText; $lstUsers.BorderStyle = "FixedSingle"; $dlg.Controls.Add($lstUsers)

    $btnToggleRole = New-Object System.Windows.Forms.Button; $btnToggleRole.Text = "Alternar Admin / Padr$([char]0x00E3)o"; $btnToggleRole.Location = New-Object System.Drawing.Point(16, 198); $btnToggleRole.Size = New-Object System.Drawing.Size(188, 32); $btnToggleRole.FlatStyle = "Flat"; $dlg.Controls.Add($btnToggleRole)
    $btnToggleActive = New-Object System.Windows.Forms.Button; $btnToggleActive.Text = "Ativar / Desativar"; $btnToggleActive.Location = New-Object System.Drawing.Point(210, 198); $btnToggleActive.Size = New-Object System.Drawing.Size(134, 32); $btnToggleActive.FlatStyle = "Flat"; $dlg.Controls.Add($btnToggleActive)
    $btnChangePwd = New-Object System.Windows.Forms.Button; $btnChangePwd.Text = "Alterar / Limpar Senha"; $btnChangePwd.Location = New-Object System.Drawing.Point(350, 198); $btnChangePwd.Size = New-Object System.Drawing.Size(168, 32); $btnChangePwd.FlatStyle = "Flat"; $dlg.Controls.Add($btnChangePwd)
    $btnDelUser = New-Object System.Windows.Forms.Button; $btnDelUser.Text = "Excluir"; $btnDelUser.Location = New-Object System.Drawing.Point(524, 198); $btnDelUser.Size = New-Object System.Drawing.Size(84, 32); $btnDelUser.FlatStyle = "Flat"; $btnDelUser.BackColor = $colDanger; $btnDelUser.ForeColor = [System.Drawing.Color]::White; $btnDelUser.FlatAppearance.BorderSize = 0; $dlg.Controls.Add($btnDelUser)
    foreach ($b in @($btnToggleRole, $btnToggleActive, $btnChangePwd)) { $b.BackColor = $bgInput; $b.ForeColor = $fgText; $b.FlatAppearance.BorderColor = $borderCol }

    $tipUsr = New-Object System.Windows.Forms.ToolTip
    $tipUsr.InitialDelay = 250; $tipUsr.AutoPopDelay = 8000; $tipUsr.ShowAlways = $true
    $tipUsr.SetToolTip($btnToggleRole, "Promove a conta selecionada para Administrador ou rebaixa para Usu$([char]0x00E1)rio Padr$([char]0x00E3)o.")
    $tipUsr.SetToolTip($btnToggleActive, "Ativa ou bloqueia o login da conta selecionada sem apagar os arquivos dela.")
    $tipUsr.SetToolTip($btnChangePwd, "Define uma nova senha para a conta selecionada ou deixa em branco para remover a senha.")
    $tipUsr.SetToolTip($btnDelUser, "Remove permanentemente a conta local selecionada do Windows.")

    $lblMsg = New-Object System.Windows.Forms.Label; $lblMsg.Text = "Pronto."; $lblMsg.ForeColor = $fgMuted; $lblMsg.Location = New-Object System.Drawing.Point(16, 240); $lblMsg.Size = New-Object System.Drawing.Size(592, 22); $dlg.Controls.Add($lblMsg)
    $btnClose = New-Object System.Windows.Forms.Button; $btnClose.Text = "Fechar"; $btnClose.BackColor = $accent; $btnClose.ForeColor = [System.Drawing.Color]::White; $btnClose.Font = $fontSec; $btnClose.FlatStyle = "Flat"; $btnClose.FlatAppearance.BorderSize = 0; $btnClose.Location = New-Object System.Drawing.Point(488, 272); $btnClose.Size = New-Object System.Drawing.Size(120, 34); $btnClose.Add_Click({ $dlg.Close() }); $dlg.Controls.Add($btnClose)

    $script:UserItems = @()
    $adminSid = New-Object System.Security.Principal.SecurityIdentifier("S-1-5-32-544")
    $adminGroupName = try { $adminSid.Translate([System.Security.Principal.NTAccount]).Value.Split('\')[-1] } catch { "Administrators" }

    $reloadUsers = {
        $prevIdx = $lstUsers.SelectedIndex; $lstUsers.Items.Clear()
        $adminMembers = @()
        try { $adminMembers = @(Get-LocalGroupMember -Group $adminGroupName -ErrorAction SilentlyContinue | ForEach-Object { $_.Name.Split('\')[-1].ToLower() }) } catch {}
        $builtInSids = @("-501", "-503", "-504"); $list = @()
        try {
            $allU = @(Get-LocalUser -ErrorAction SilentlyContinue | Where-Object {
                    $sidStr = $_.SID.Value; $skip = $false
                    foreach ($suf in $builtInSids) { if ($sidStr.EndsWith($suf)) { $skip = $true; break } }
                    (-not $skip)
                })
            if (-not ([System.Management.Automation.PSTypeName]'CliUserPwdCheck').Type) {
                Add-Type -WarningAction SilentlyContinue @"
using System;
using System.Runtime.InteropServices;

public static class CliUserPwdCheck {
    [DllImport("advapi32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    private static extern bool LogonUser(string lpszUsername, string lpszDomain, string lpszPassword, int dwLogonType, int dwLogonProvider, out IntPtr phToken);
    [DllImport("kernel32.dll")]
    private static extern bool CloseHandle(IntPtr hObject);

    public static bool HasBlankPassword(string userName) {
        IntPtr tok = IntPtr.Zero;
        bool ok = LogonUser(userName, ".", "", 2, 0, out tok);
        int err = Marshal.GetLastWin32Error();
        if (ok) {
            if (tok != IntPtr.Zero) CloseHandle(tok);
            return true;
        }
        return (err == 1327);
    }
}
"@
            }
            foreach ($u in $allU) {
                $isAdm = ($adminMembers -contains $u.Name.ToLower()); $isCur = ($u.Name -ieq $env:USERNAME)
                $stTxt = if ($u.Enabled) { "Ativa" } else { "Desativada" }
                $rlTxt = if ($isAdm) { "Administrador" } else { "Usu$([char]0x00E1)rio Padr$([char]0x00E3)o" }
                $pwTxt = if (-not $u.Enabled) {
                    "Senha: N/A"
                }
                elseif ((-not $u.PasswordRequired) -and ($null -eq $u.PasswordLastSet)) {
                    "Sem Senha"
                }
                else {
                    $isBlankPwd = $false
                    try { $isBlankPwd = [CliUserPwdCheck]::HasBlankPassword($u.Name) } catch {}
                    if ($isBlankPwd) { "Sem Senha" } else { "Com Senha" }
                }
                $curTag = if ($isCur) { " [Atual]" } else { "" }
                $list += [PSCustomObject]@{ Name = $u.Name; Enabled = [bool]$u.Enabled; IsAdmin = $isAdm; IsCurrent = $isCur; Label = "$($u.Name)$curTag  |  $rlTxt  |  $stTxt  |  $pwTxt" }
            }
        }
        catch {}
        $script:UserItems = @($list)
        foreach ($it in $script:UserItems) { [void]$lstUsers.Items.Add($it.Label) }
        if ($lstUsers.Items.Count -gt 0) { $lstUsers.SelectedIndex = if ($prevIdx -ge 0 -and $prevIdx -lt $lstUsers.Items.Count) { $prevIdx } else { 0 } }
    }

    $btnToggleRole.Add_Click({
            if ($lstUsers.SelectedIndex -lt 0) { return }
            $sel = $script:UserItems[$lstUsers.SelectedIndex]
            if ($sel.IsCurrent -and $sel.IsAdmin) {
                $null = Show-ThemedMessageBox -Message "N$([char]0x00E3)o $([char]0x00E9) permitido remover o privil$([char]0x00E9)gio de Administrador da conta atualmente logada." -Title "Prote$([char]0x00E7)$([char]0x00E3)o" -Buttons "OK" -Icon "Warning" -Owner $dlg -IsDark $IsDark
                return
            }
            try {
                if ($sel.IsAdmin) { Remove-LocalGroupMember -Group $adminGroupName -Member $sel.Name -ErrorAction Stop; $lblMsg.Text = "'$($sel.Name)' alterado para Usu$([char]0x00E1)rio Padr$([char]0x00E3)o." }
                else { Add-LocalGroupMember -Group $adminGroupName -Member $sel.Name -ErrorAction Stop; $lblMsg.Text = "'$($sel.Name)' promovido para Administrador." }
                & $reloadUsers
            }
            catch { $lblMsg.Text = "Erro ao alterar permiss$([char]0x00E3)o: $($_.Exception.Message)" }
        })

    $btnToggleActive.Add_Click({
            if ($lstUsers.SelectedIndex -lt 0) { return }
            $sel = $script:UserItems[$lstUsers.SelectedIndex]
            if ($sel.IsCurrent) {
                $null = Show-ThemedMessageBox -Message "N$([char]0x00E3)o $([char]0x00E9) poss$([char]0x00ED)vel desativar a conta que est$([char]0x00E1) logada no momento." -Title "Prote$([char]0x00E7)$([char]0x00E3)o" -Buttons "OK" -Icon "Warning" -Owner $dlg -IsDark $IsDark
                return
            }
            try {
                if ($sel.Enabled) { Disable-LocalUser -Name $sel.Name -ErrorAction Stop; $lblMsg.Text = "Conta '$($sel.Name)' desativada." }
                else { Enable-LocalUser -Name $sel.Name -ErrorAction Stop; $lblMsg.Text = "Conta '$($sel.Name)' ativada." }
                & $reloadUsers
            }
            catch { $lblMsg.Text = "Erro ao alterar status: $($_.Exception.Message)" }
        })

    $btnChangePwd.Add_Click({
            if ($lstUsers.SelectedIndex -lt 0) { return }
            $sel = $script:UserItems[$lstUsers.SelectedIndex]
            $pDlg = New-Object System.Windows.Forms.Form; $pDlg.Text = "Senha - $($sel.Name)"; $pDlg.Size = New-Object System.Drawing.Size(400, 175); $pDlg.StartPosition = "CenterParent"; $pDlg.FormBorderStyle = "FixedDialog"; $pDlg.MaximizeBox = $false; $pDlg.MinimizeBox = $false; $pDlg.BackColor = $bgMain; $pDlg.ForeColor = $fgText; $pDlg.Font = $fontNorm
            $pDlg.Add_HandleCreated({ if ($IsDark) { try { $val = 1; [Win32Helper]::DwmSetWindowAttribute($pDlg.Handle, [Win32Helper]::DWMWA_USE_IMMERSIVE_DARK_MODE, [ref]$val, 4) | Out-Null } catch {} } })
            $pLbl = New-Object System.Windows.Forms.Label; $pLbl.Text = "Nova senha (deixe vazio para remover a senha):"; $pLbl.Font = $fontSec; $pLbl.Location = New-Object System.Drawing.Point(14, 14); $pLbl.AutoSize = $true; $pDlg.Controls.Add($pLbl)
            $pTxt = New-Object System.Windows.Forms.TextBox; $pTxt.UseSystemPasswordChar = $true; $pTxt.BackColor = $bgInput; $pTxt.ForeColor = $fgText; $pTxt.BorderStyle = "FixedSingle"; $pTxt.Location = New-Object System.Drawing.Point(14, 42); $pTxt.Size = New-Object System.Drawing.Size(356, 26); $pDlg.Controls.Add($pTxt)
            $pOk = New-Object System.Windows.Forms.Button; $pOk.Text = "Aplicar"; $pOk.BackColor = $accent; $pOk.ForeColor = [System.Drawing.Color]::White; $pOk.Font = $fontSec; $pOk.FlatStyle = "Flat"; $pOk.FlatAppearance.BorderSize = 0; $pOk.Location = New-Object System.Drawing.Point(174, 88); $pOk.Size = New-Object System.Drawing.Size(94, 32); $pDlg.Controls.Add($pOk)
            $pCa = New-Object System.Windows.Forms.Button; $pCa.Text = "Cancelar"; $pCa.BackColor = $bgInput; $pCa.ForeColor = $fgText; $pCa.FlatStyle = "Flat"; $pCa.FlatAppearance.BorderColor = $borderCol; $pCa.Location = New-Object System.Drawing.Point(276, 88); $pCa.Size = New-Object System.Drawing.Size(94, 32); $pCa.Add_Click({ $pDlg.Close() }); $pDlg.Controls.Add($pCa)
            $pOk.Add_Click({
                    try {
                        if ([string]::IsNullOrEmpty($pTxt.Text)) {
                            $emptySec = New-Object System.Security.SecureString
                            Set-LocalUser -Name $sel.Name -Password $emptySec -PasswordNeverExpires $true -ErrorAction Stop
                            $lblMsg.Text = "Senha removida de '$($sel.Name)'."
                        }
                        else {
                            $newSec = ConvertTo-SecureString $pTxt.Text -AsPlainText -Force
                            Set-LocalUser -Name $sel.Name -Password $newSec -PasswordNeverExpires $true -ErrorAction Stop
                            $lblMsg.Text = "Senha atualizada para '$($sel.Name)'."
                        }
                        $pDlg.Close()
                    }
                    catch { $null = Show-ThemedMessageBox -Message "Erro ao alterar senha: $($_.Exception.Message)" -Title "Erro" -Buttons "OK" -Icon "Error" -Owner $pDlg -IsDark $IsDark }
                })
            $pDlg.AcceptButton = $pOk; [void]$pDlg.ShowDialog($dlg); $pDlg.Dispose(); & $reloadUsers
        })

    $btnDelUser.Add_Click({
            if ($lstUsers.SelectedIndex -lt 0) { return }
            $sel = $script:UserItems[$lstUsers.SelectedIndex]
            if ($sel.IsCurrent) {
                $null = Show-ThemedMessageBox -Message "N$([char]0x00E3)o $([char]0x00E9) poss$([char]0x00ED)vel excluir a conta que est$([char]0x00E1) logada no momento." -Title "Prote$([char]0x00E7)$([char]0x00E3)o" -Buttons "OK" -Icon "Warning" -Owner $dlg -IsDark $IsDark
                return
            }
            $ans = Show-ThemedMessageBox -Message "Tem certeza que deseja excluir permanentemente o usu$([char]0x00E1)rio '$($sel.Name)'?" -Title "Confirmar Exclus$([char]0x00E3)o" -Buttons "YesNo" -Icon "Warning" -Owner $dlg -IsDark $IsDark
            if ($ans -ne [System.Windows.Forms.DialogResult]::Yes) { return }
            try { Remove-LocalUser -Name $sel.Name -ErrorAction Stop; $lblMsg.Text = "Usu$([char]0x00E1)rio '$($sel.Name)' exclu$([char]0x00ED)do."; & $reloadUsers }
            catch { $lblMsg.Text = "Erro ao excluir usu$([char]0x00E1)rio: $($_.Exception.Message)" }
        })

    & $reloadUsers
    if ($Owner -and -not $Owner.IsDisposed) { [void]$dlg.ShowDialog($Owner) } else { [void]$dlg.ShowDialog() }
    $dlg.Dispose(); $fontSec.Dispose(); $fontNorm.Dispose()
}

function Get-InterfaceTweaksCatalog {
    $curBuild = 0
    try { $curBuild = [int](Get-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion" -Name "CurrentBuildNumber" -ErrorAction Stop).CurrentBuildNumber } catch {}
    $isWin11 = ($curBuild -ge 22000)

    $list = @(
        [PSCustomObject]@{
            Id                      = "darkmode"
            Win11Only               = $false
            ShortName               = "Modo Escuro"
            Name                    = "Modo Escuro (Apps e Sistema)"
            Description             = "Alterna entre o tema escuro e o tema claro para aplicativos e barra de tarefas."
            ActiveLabel             = "Escuro"
            DefaultLabel            = "Claro"
            EnableText              = "Modo Escuro"
            DisableText             = "Modo Claro"
            RequiresExplorerRestart = $true
            TestScript              = {
                try {
                    $v = (Get-ItemProperty -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize" -Name "AppsUseLightTheme" -ErrorAction Stop).AppsUseLightTheme
                    return ($v -eq 0)
                }
                catch { return $false }
            }
            EnableScript            = {
                reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize" /v "AppsUseLightTheme" /t REG_DWORD /d 0 /f | Out-Null
                reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize" /v "SystemUsesLightTheme" /t REG_DWORD /d 0 /f | Out-Null
            }
            DisableScript           = {
                reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize" /v "AppsUseLightTheme" /t REG_DWORD /d 1 /f | Out-Null
                reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize" /v "SystemUsesLightTheme" /t REG_DWORD /d 1 /f | Out-Null
            }
        },
        [PSCustomObject]@{
            Id                      = "classicmenu"
            Win11Only               = $true
            ShortName               = "Menu Contexto Cl$([char]0x00E1)ssico"
            Name                    = "Menu de Contexto Cl$([char]0x00E1)ssico (Windows 10)"
            Description             = "No Windows 11, alterna entre o menu completo cl$([char]0x00E1)ssico e o menu moderno reduzido."
            ActiveLabel             = "Cl$([char]0x00E1)ssico"
            DefaultLabel            = "Padr$([char]0x00E3)o (Win11)"
            EnableText              = "Cl$([char]0x00E1)ssico"
            DisableText             = "Menu Win11"
            RequiresExplorerRestart = $true
            TestScript              = {
                return (Test-Path -LiteralPath "Registry::HKEY_CURRENT_USER\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}\InprocServer32")
            }
            EnableScript            = {
                reg add "HKCU\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}\InprocServer32" /f /ve | Out-Null
            }
            DisableScript           = {
                reg delete "HKCU\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}" /f 2>$null | Out-Null
            }
        },
        [PSCustomObject]@{
            Id                      = "photoviewer"
            ShortName               = "Fotos Cl$([char]0x00E1)ssico"
            Name                    = "Visualizador de Fotos Cl$([char]0x00E1)ssico"
            Description             = "Habilita o Visualizador de Fotos cl$([char]0x00E1)ssico do Windows na lista 'Abrir com' (via PhotoViewer.dll)."
            ActiveLabel             = "Ativo"
            DefaultLabel            = "Padr$([char]0x00E3)o"
            EnableText              = "Ativar"
            DisableText             = "Desativar"
            RequiresExplorerRestart = $false
            TestScript              = {
                return (Test-Path -LiteralPath "Registry::HKEY_CLASSES_ROOT\Applications\photoviewer.dll\shell\open\command")
            }
            EnableScript            = {
                $pvCmd = '%SystemRoot%\System32\rundll32.exe \"%ProgramFiles%\Windows Photo Viewer\PhotoViewer.dll\", ImageView_Fullscreen %1'
                reg add "HKCR\Applications\photoviewer.dll\shell\open" /v "MuiVerb" /t REG_SZ /d "@photoviewer.dll,-3043" /f | Out-Null
                reg add "HKCR\Applications\photoviewer.dll\shell\open\command" /ve /t REG_EXPAND_SZ /d "$pvCmd" /f | Out-Null
                reg add "HKCR\Applications\photoviewer.dll\shell\open\DropTarget" /v "Clsid" /t REG_SZ /d "{FFE2A43C-56B9-4bf5-9A79-CC6D4285608A}" /f | Out-Null
                reg add "HKCR\Applications\photoviewer.dll\shell\print\command" /ve /t REG_EXPAND_SZ /d "$pvCmd" /f | Out-Null
                reg add "HKCR\Applications\photoviewer.dll\shell\print\DropTarget" /v "Clsid" /t REG_SZ /d "{60fd46de-f830-4894-a628-6fa81bc0190d}" /f | Out-Null
                foreach ($ext in @(".bmp", ".dib", ".gif", ".jfif", ".jpe", ".jpeg", ".jpg", ".jxr", ".png", ".tif", ".tiff", ".wdp")) {
                    reg add "HKCR\Applications\photoviewer.dll\SupportedTypes" /v $ext /t REG_SZ /d "" /f | Out-Null
                }
            }
            DisableScript           = {
                reg delete "HKCR\Applications\photoviewer.dll" /f 2>$null | Out-Null
            }
        },
        [PSCustomObject]@{
            Id                      = "filextensions"
            ShortName               = "Extens$([char]0x00F5)es de Arquivos"
            Name                    = "Mostrar Extens$([char]0x00F5)es de Arquivos"
            Description             = "Exibe extens$([char]0x00F5)es conhecidas (.exe, .pdf, .jpg, .txt) no Explorador de Arquivos."
            ActiveLabel             = "Vis$([char]0x00ED)veis"
            DefaultLabel            = "Ocultas"
            EnableText              = "Mostrar"
            DisableText             = "Ocultar"
            RequiresExplorerRestart = $true
            TestScript              = {
                try {
                    $v = (Get-ItemProperty -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" -Name "HideFileExt" -ErrorAction Stop).HideFileExt
                    return ($v -eq 0)
                }
                catch { return $false }
            }
            EnableScript            = {
                reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" /v "HideFileExt" /t REG_DWORD /d 0 /f | Out-Null
            }
            DisableScript           = {
                reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" /v "HideFileExt" /t REG_DWORD /d 1 /f | Out-Null
            }
        },
        [PSCustomObject]@{
            Id                      = "endtask"
            Win11Only               = $true
            ShortName               = "Finalizar Tarefa (Barra)"
            Name                    = "Bot$([char]0x00E3)o 'Finalizar Tarefa' na Barra"
            Description             = "Adiciona 'Finalizar Tarefa' ao clicar com o bot$([char]0x00E3)o direito em apps na barra de tarefas."
            ActiveLabel             = "Ativo"
            DefaultLabel            = "Padr$([char]0x00E3)o"
            EnableText              = "Ativar"
            DisableText             = "Desativar"
            RequiresExplorerRestart = $true
            TestScript              = {
                try {
                    $v = (Get-ItemProperty -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced\TaskbarDeveloperSettings" -Name "TaskbarEndTask" -ErrorAction Stop).TaskbarEndTask
                    return ($v -eq 1)
                }
                catch { return $false }
            }
            EnableScript            = {
                reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced\TaskbarDeveloperSettings" /v "TaskbarEndTask" /t REG_DWORD /d 1 /f | Out-Null
            }
            DisableScript           = {
                reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced\TaskbarDeveloperSettings" /v "TaskbarEndTask" /t REG_DWORD /d 0 /f | Out-Null
            }
        },
        [PSCustomObject]@{
            Id                      = "hiddenfiles"
            ShortName               = "Arquivos Ocultos"
            Name                    = "Mostrar Arquivos e Pastas Ocultas"
            Description             = "Exibe arquivos e pastas ocultas (como AppData e ProgramData) no Explorer."
            ActiveLabel             = "Vis$([char]0x00ED)veis"
            DefaultLabel            = "Ocultos"
            EnableText              = "Mostrar"
            DisableText             = "Ocultar"
            RequiresExplorerRestart = $true
            TestScript              = {
                try {
                    $v = (Get-ItemProperty -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" -Name "Hidden" -ErrorAction Stop).Hidden
                    return ($v -eq 1)
                }
                catch { return $false }
            }
            EnableScript            = {
                reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" /v "Hidden" /t REG_DWORD /d 1 /f | Out-Null
            }
            DisableScript           = {
                reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" /v "Hidden" /t REG_DWORD /d 2 /f | Out-Null
            }
        },
        [PSCustomObject]@{
            Id                      = "taskbarleft"
            Win11Only               = $true
            ShortName               = "Barra $([char]0x00E0) Esquerda"
            Name                    = "Barra de Tarefas $([char]0x00E0) Esquerda (Win11)"
            Description             = "Alinha os $([char]0x00ED)cones da barra de tarefas $([char]0x00E0) esquerda (estilo Windows 10) ou ao centro."
            ActiveLabel             = "Esquerda"
            DefaultLabel            = "Centro"
            EnableText              = "Alinhar $([char]0x00E0) Esq."
            DisableText             = "Centralizar"
            RequiresExplorerRestart = $false
            TestScript              = {
                try {
                    $v = (Get-ItemProperty -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" -Name "TaskbarAl" -ErrorAction Stop).TaskbarAl
                    return ($v -eq 0)
                }
                catch { return $false }
            }
            EnableScript            = {
                reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" /v "TaskbarAl" /t REG_DWORD /d 0 /f | Out-Null
            }
            DisableScript           = {
                reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" /v "TaskbarAl" /t REG_DWORD /d 1 /f | Out-Null
            }
        },
        [PSCustomObject]@{
            Id                      = "recentapps"
            Win11Only               = $true
            ShortName               = "Ocultar Recentes (Iniciar)"
            Name                    = "Ocultar Apps Recentes no Iniciar"
            Description             = "Remove a se$([char]0x00E7)$([char]0x00E3)o 'Adicionados recentemente' no Menu Iniciar."
            ActiveLabel             = "Ocultos"
            DefaultLabel            = "Vis$([char]0x00ED)veis"
            EnableText              = "Ocultar"
            DisableText             = "Mostrar"
            RequiresExplorerRestart = $true
            TestScript              = {
                try {
                    $v = (Get-ItemProperty -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\Start" -Name "ShowRecentList" -ErrorAction Stop).ShowRecentList
                    return ($v -eq 0)
                }
                catch { return $false }
            }
            EnableScript            = {
                reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Start" /v "ShowRecentList" /t REG_DWORD /d 0 /f | Out-Null
            }
            DisableScript           = {
                reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Start" /v "ShowRecentList" /t REG_DWORD /d 1 /f | Out-Null
            }
        },
        [PSCustomObject]@{
            Id                      = "settingshome"
            Win11Only               = $true
            ShortName               = "Ocultar In$([char]0x00ED)cio (Config.)"
            Name                    = "Ocultar P$([char]0x00E1)gina Inicial das Configura$([char]0x00E7)$([char]0x00F5)es"
            Description             = "Remove a aba 'In$([char]0x00ED)cio' (com recomenda$([char]0x00E7)$([char]0x00F5)es) das Configura$([char]0x00E7)$([char]0x00F5)es do Windows 11."
            ActiveLabel             = "Oculta"
            DefaultLabel            = "Vis$([char]0x00ED)vel"
            EnableText              = "Ocultar"
            DisableText             = "Mostrar"
            RequiresExplorerRestart = $false
            TestScript              = {
                try {
                    $v = (Get-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer" -Name "SettingsPageVisibility" -ErrorAction Stop).SettingsPageVisibility
                    return ($v -like "*hide:home*")
                }
                catch { return $false }
            }
            EnableScript            = {
                reg add "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer" /v "SettingsPageVisibility" /t REG_SZ /d "hide:home" /f | Out-Null
            }
            DisableScript           = {
                reg delete "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer" /v "SettingsPageVisibility" /f 2>$null | Out-Null
            }
        },
        [PSCustomObject]@{
            Id                      = "desktopicons"
            Win11Only               = $false
            ShortName               = "$([char]0x00CD)cones $([char]0x00C1)rea de Trabalho"
            Name                    = "$([char]0x00CD)cones na $([char]0x00C1)rea de Trabalho (Este Computador e Usu$([char]0x00E1)rio)"
            Description             = "Exibe ou oculta os $([char]0x00ED)cones cl$([char]0x00E1)ssicos 'Este Computador' e 'Pasta do Usu$([char]0x00E1)rio' na $([char]0x00C1)rea de Trabalho."
            ActiveLabel             = "Vis$([char]0x00ED)veis"
            DefaultLabel            = "Ocultos"
            EnableText              = "Exibir"
            DisableText             = "Ocultar"
            RequiresExplorerRestart = $false
            TestScript              = {
                try {
                    $vPc = (Get-ItemProperty -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\HideDesktopIcons\NewStartPanel" -Name "{20D04FE0-3AEA-1069-A2D8-08002B30309D}" -ErrorAction Stop).'{20D04FE0-3AEA-1069-A2D8-08002B30309D}'
                    return ($vPc -eq 0)
                }
                catch { return $false }
            }
            EnableScript            = {
                reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\HideDesktopIcons\NewStartPanel" /v "{20D04FE0-3AEA-1069-A2D8-08002B30309D}" /t REG_DWORD /d 0 /f | Out-Null
                reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\HideDesktopIcons\NewStartPanel" /v "{59031a47-3f72-44a7-89c5-5595fe6b30ee}" /t REG_DWORD /d 0 /f | Out-Null
                rundll32.exe user32.dll, UpdatePerUserSystemParameters 1, True 2>$null | Out-Null
            }
            DisableScript           = {
                reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\HideDesktopIcons\NewStartPanel" /v "{20D04FE0-3AEA-1069-A2D8-08002B30309D}" /t REG_DWORD /d 1 /f | Out-Null
                reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\HideDesktopIcons\NewStartPanel" /v "{59031a47-3f72-44a7-89c5-5595fe6b30ee}" /t REG_DWORD /d 1 /f | Out-Null
                rundll32.exe user32.dll, UpdatePerUserSystemParameters 1, True 2>$null | Out-Null
            }
        },
        [PSCustomObject]@{
            Id                      = "hidesearch"
            Win11Only               = $false
            ShortName               = "Ocultar Pesquisa (Barra)"
            Name                    = "Ocultar Pesquisa na Barra de Tarefas"
            Description             = "Oculta a caixa ou $([char]0x00ED)cone de pesquisa na barra de tarefas para liberar espa$([char]0x00E7)o."
            ActiveLabel             = "Oculta"
            DefaultLabel            = "Vis$([char]0x00ED)vel"
            EnableText              = "Ocultar"
            DisableText             = "Mostrar"
            RequiresExplorerRestart = $false
            TestScript              = {
                try {
                    $v = (Get-ItemProperty -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\Search" -Name "SearchboxTaskbarMode" -ErrorAction Stop).SearchboxTaskbarMode
                    return ($v -eq 0)
                }
                catch { return $false }
            }
            EnableScript            = {
                reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Search" /v "SearchboxTaskbarMode" /t REG_DWORD /d 0 /f | Out-Null
            }
            DisableScript           = {
                reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Search" /v "SearchboxTaskbarMode" /t REG_DWORD /d 1 /f | Out-Null
            }
        },
        [PSCustomObject]@{
            Id                      = "hidetaskview"
            Win11Only               = $false
            ShortName               = "Ocultar Vis$([char]0x00E3)o de Tarefas"
            Name                    = "Ocultar Bot$([char]0x00E3)o 'Vis$([char]0x00E3)o de Tarefas' na Barra"
            Description             = "Remove o $([char]0x00ED)cone de m$([char]0x00FA)ltiplas $([char]0x00E1)reas de trabalho da barra de tarefas."
            ActiveLabel             = "Oculto"
            DefaultLabel            = "Vis$([char]0x00ED)vel"
            EnableText              = "Ocultar"
            DisableText             = "Mostrar"
            RequiresExplorerRestart = $false
            TestScript              = {
                try {
                    $v = (Get-ItemProperty -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" -Name "ShowTaskViewButton" -ErrorAction Stop).ShowTaskViewButton
                    return ($v -eq 0)
                }
                catch { return $false }
            }
            EnableScript            = {
                reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" /v "ShowTaskViewButton" /t REG_DWORD /d 0 /f | Out-Null
            }
            DisableScript           = {
                reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" /v "ShowTaskViewButton" /t REG_DWORD /d 1 /f | Out-Null
            }
        },
        [PSCustomObject]@{
            Id                      = "homegallery"
            Win11Only               = $false
            ShortName               = "Explorer: Este Computador"
            Name                    = if ($isWin11) { "Remover In$([char]0x00ED)cio e Galeria do Explorer" } else { "Abrir Explorer em 'Este Computador' (Sem Recentes)" }
            Description             = if ($isWin11) { "Oculta In$([char]0x00ED)cio e Galeria do painel esquerdo e abre direto em 'Este Computador'." } else { "Oculta arquivos e pastas recentes no Acesso R$([char]0x00E1)pido e abre direto em 'Este Computador'." }
            ActiveLabel             = "Ativo"
            DefaultLabel            = "Padr$([char]0x00E3)o"
            EnableText              = "Ativar"
            DisableText             = "Desativar"
            RequiresExplorerRestart = $true
            TestScript              = {
                try {
                    $lt = (Get-ItemProperty -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" -Name "LaunchTo" -ErrorAction Stop).LaunchTo
                    return ($lt -eq 1)
                }
                catch { return $false }
            }
            EnableScript            = {
                reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" /v "LaunchTo" /t REG_DWORD /d 1 /f | Out-Null
                reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer" /v "ShowRecent" /t REG_DWORD /d 0 /f | Out-Null
                reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer" /v "ShowFrequent" /t REG_DWORD /d 0 /f | Out-Null
                reg add "HKCU\Software\Classes\CLSID\{f874310e-b6b7-47dc-bc84-b9e6b38f5903}" /v "System.IsPinnedToNameSpaceTree" /t REG_DWORD /d 0 /f 2>$null | Out-Null
                reg add "HKCU\Software\Classes\CLSID\{e88865ea-0e1c-4e20-9aa6-edcd0212c87c}" /v "System.IsPinnedToNameSpaceTree" /t REG_DWORD /d 0 /f 2>$null | Out-Null
            }
            DisableScript           = {
                reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" /v "LaunchTo" /t REG_DWORD /d 2 /f | Out-Null
                reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer" /v "ShowRecent" /t REG_DWORD /d 1 /f | Out-Null
                reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer" /v "ShowFrequent" /t REG_DWORD /d 1 /f | Out-Null
                reg add "HKCU\Software\Classes\CLSID\{f874310e-b6b7-47dc-bc84-b9e6b38f5903}" /v "System.IsPinnedToNameSpaceTree" /t REG_DWORD /d 1 /f 2>$null | Out-Null
                reg add "HKCU\Software\Classes\CLSID\{e88865ea-0e1c-4e20-9aa6-edcd0212c87c}" /v "System.IsPinnedToNameSpaceTree" /t REG_DWORD /d 1 /f 2>$null | Out-Null
            }
        },
        [PSCustomObject]@{
            Id                      = "hidewidgets"
            Win11Only               = $false
            ShortName               = "Ocultar Widgets / Not$([char]0x00ED)cias"
            Name                    = "Ocultar Widgets / Not$([char]0x00ED)cias na Barra"
            Description             = "Oculta o $([char]0x00ED)cone de Widgets (Windows 11) ou Not$([char]0x00ED)cias e interesses (Windows 10) da barra de tarefas."
            ActiveLabel             = "Ocultos"
            DefaultLabel            = "Vis$([char]0x00ED)veis"
            EnableText              = "Ocultar"
            DisableText             = "Mostrar"
            RequiresExplorerRestart = $true
            TestScript              = {
                $b = 0
                try { $b = [int](Get-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion" -Name "CurrentBuildNumber" -ErrorAction Stop).CurrentBuildNumber } catch {}
                if ($b -ge 22000) {
                    try {
                        $pol = (Get-ItemProperty -Path "HKLM:\SOFTWARE\Policies\Microsoft\Dsh" -Name "AllowNewsAndInterests" -ErrorAction Stop).AllowNewsAndInterests
                        if ($pol -eq 0) { return $true }
                    }
                    catch {}
                    try {
                        $v = (Get-ItemProperty -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" -Name "TaskbarDa" -ErrorAction Stop).TaskbarDa
                        return ($v -eq 0)
                    }
                    catch { return $false }
                }
                else {
                    try {
                        $pol = (Get-ItemProperty -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Feeds" -Name "EnableFeeds" -ErrorAction Stop).EnableFeeds
                        if ($pol -eq 0) { return $true }
                    }
                    catch {}
                    try {
                        $v = (Get-ItemProperty -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\Feeds" -Name "ShellFeedsTaskbarViewMode" -ErrorAction Stop).ShellFeedsTaskbarViewMode
                        return ($v -eq 2)
                    }
                    catch { return $false }
                }
            }
            EnableScript            = {
                $b = 0
                try { $b = [int](Get-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion" -Name "CurrentBuildNumber" -ErrorAction Stop).CurrentBuildNumber } catch {}
                if ($b -ge 22000) {
                    reg add "HKLM\SOFTWARE\Policies\Microsoft\Dsh" /v "AllowNewsAndInterests" /t REG_DWORD /d 0 /f | Out-Null
                    reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" /v "TaskbarDa" /t REG_DWORD /d 0 /f | Out-Null
                }
                else {
                    reg add "HKLM\SOFTWARE\Policies\Microsoft\Windows\Windows Feeds" /v "EnableFeeds" /t REG_DWORD /d 0 /f | Out-Null
                    reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Feeds" /v "ShellFeedsTaskbarViewMode" /t REG_DWORD /d 2 /f | Out-Null
                }
            }
            DisableScript           = {
                $b = 0
                try { $b = [int](Get-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion" -Name "CurrentBuildNumber" -ErrorAction Stop).CurrentBuildNumber } catch {}
                if ($b -ge 22000) {
                    reg delete "HKLM\SOFTWARE\Policies\Microsoft\Dsh" /v "AllowNewsAndInterests" /f 2>$null | Out-Null
                    reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" /v "TaskbarDa" /t REG_DWORD /d 1 /f | Out-Null
                }
                else {
                    reg delete "HKLM\SOFTWARE\Policies\Microsoft\Windows\Windows Feeds" /v "EnableFeeds" /f 2>$null | Out-Null
                    reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Feeds" /v "ShellFeedsTaskbarViewMode" /t REG_DWORD /d 0 /f | Out-Null
                }
            }
        },
        [PSCustomObject]@{
            Id                      = "itemcheckboxes"
            Win11Only               = $false
            ShortName               = "Caixas de Sele$([char]0x00E7)$([char]0x00E3)o (Explorer)"
            Name                    = "Caixas de Sele$([char]0x00E7)$([char]0x00E3)o em Arquivos e Pastas"
            Description             = "Exibe ou oculta caixas de sele$([char]0x00E7)$([char]0x00E3)o (checkboxes) ao passar o mouse sobre arquivos e pastas no Explorer."
            ActiveLabel             = "Ativas"
            DefaultLabel            = "Ocultas"
            EnableText              = "Ativar"
            DisableText             = "Desativar"
            RequiresExplorerRestart = $true
            TestScript              = {
                try {
                    $v = (Get-ItemProperty -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" -Name "AutoCheckSelect" -ErrorAction Stop).AutoCheckSelect
                    return ($v -eq 1)
                }
                catch { return $false }
            }
            EnableScript            = {
                reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" /v "AutoCheckSelect" /t REG_DWORD /d 1 /f | Out-Null
            }
            DisableScript           = {
                reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" /v "AutoCheckSelect" /t REG_DWORD /d 0 /f | Out-Null
            }
        }
    )

    if (-not $isWin11) {
        return @($list | Where-Object { -not $_.Win11Only })
    }
    return @($list)
}

# ==============================================================================
# MOTOR DE DIAGNOSTICO DE HARDWARE, SENSORES (DLL) E ESTRESSE DE CPU
# ==============================================================================

function Resolve-MemoryTypeName {
    param([int]$SmbiosType)
    switch ($SmbiosType) {
        20 { return "DDR" }
        21 { return "DDR2" }
        24 { return "DDR3" }
        26 { return "DDR4" }
        34 { return "DDR5" }
        default { return "RAM ($SmbiosType)" }
    }
}

function Get-HardwareInventory {
    $cpus = @(Get-CimInstance -ClassName Win32_Processor -ErrorAction SilentlyContinue)
    $cs = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction SilentlyContinue
    $board = Get-CimInstance -ClassName Win32_BaseBoard -ErrorAction SilentlyContinue
    $bios = Get-CimInstance -ClassName Win32_BIOS -ErrorAction SilentlyContinue
    $mems = @(Get-CimInstance -ClassName Win32_PhysicalMemory -ErrorAction SilentlyContinue)
    $gpus = @(Get-CimInstance -ClassName Win32_VideoController -ErrorAction SilentlyContinue)
    $disks = @(Get-CimInstance -ClassName Win32_DiskDrive -ErrorAction SilentlyContinue)

    $caches = @(Get-CimInstance -ClassName Win32_CacheMemory -ErrorAction SilentlyContinue)
    $l1KB = 0
    foreach ($c in $caches) { if ([int]$c.Level -eq 3 -and $c.InstalledSize) { $l1KB += [int]$c.InstalledSize } }

    $cpu = $cpus | Select-Object -First 1
    $cpuObj = [PSCustomObject]@{
        Name         = if ($cpu) { $cpu.Name.Trim() } else { "Desconhecido" }
        Manufacturer = if ($cpu) { $cpu.Manufacturer.Trim() } else { "-" }
        Socket       = if ($cpu -and $cpu.SocketDesignation) { $cpu.SocketDesignation.Trim() } else { "-" }
        Architecture = if ($env:PROCESSOR_ARCHITECTURE) { $env:PROCESSOR_ARCHITECTURE } else { "-" }
        Cores        = if ($cpu) { [int]$cpu.NumberOfCores } else { 0 }
        Threads      = if ($cpu) { [int]$cpu.NumberOfLogicalProcessors } else { [Environment]::ProcessorCount }
        MaxClockMHz  = if ($cpu) { [int]$cpu.MaxClockSpeed } else { 0 }
        CurClockMHz  = if ($cpu) { [int]$cpu.CurrentClockSpeed } else { 0 }
        L1CacheKB    = $l1KB
        L2CacheKB    = if ($cpu) { [int]$cpu.L2CacheSize } else { 0 }
        L3CacheKB    = if ($cpu) { [int]$cpu.L3CacheSize } else { 0 }
    }

    $biosDateStr = "-"
    if ($bios -and $bios.ReleaseDate) {
        try { $biosDateStr = ([datetime]$bios.ReleaseDate).ToString("dd/MM/yyyy") } catch { $biosDateStr = "$($bios.ReleaseDate)" }
    }
    $boardObj = [PSCustomObject]@{
        SystemModel  = if ($cs) { "$($cs.Manufacturer) $($cs.Model)".Trim() } else { "-" }
        Manufacturer = if ($board -and $board.Manufacturer) { $board.Manufacturer.Trim() } else { "-" }
        Product      = if ($board -and $board.Product) { $board.Product.Trim() } else { "-" }
        Serial       = if ($board -and $board.SerialNumber) { $board.SerialNumber.Trim() } else { "-" }
        BiosVendor   = if ($bios -and $bios.Manufacturer) { $bios.Manufacturer.Trim() } else { "-" }
        BiosVersion  = if ($bios -and $bios.SMBIOSBIOSVersion) { $bios.SMBIOSBIOSVersion.Trim() } else { "-" }
        BiosDate     = $biosDateStr
    }

    $slotList = @()
    $slotIdx = 0
    $totalMemBytes = 0
    foreach ($m in $mems) {
        $slotIdx++
        $capBytes = [int64]$m.Capacity
        $totalMemBytes += $capBytes
        $capGB = [math]::Round($capBytes / 1GB, 2)
        $loc = if ($m.DeviceLocator) { $m.DeviceLocator.Trim() } else { "Slot #$slotIdx" }
        $nomSpd = if ($m.Speed) { [int]$m.Speed } else { 0 }
        $cfgSpd = if ($m.ConfiguredClockSpeed) { [int]$m.ConfiguredClockSpeed } else { $nomSpd }
        $cfgVolt = if ($m.ConfiguredVoltage) { [math]::Round([double]$m.ConfiguredVoltage / 1000, 2) } else { $null }
        $rawMfg = if ($m.Manufacturer) { $m.Manufacturer.Trim() } else { "" }
        $mfg = if ([string]::IsNullOrWhiteSpace($rawMfg) -or $rawMfg -match '^(?i)(Undefined|Unknown|To Be Filled.*|Default string|None|N/A)$') { "N$([char]0x00E3)o informado (SMBIOS)" } else { $rawMfg }
        $pn = if ($m.PartNumber) { $m.PartNumber.Trim() } else { "-" }
        $sn = if ($m.SerialNumber) { $m.SerialNumber.Trim() } else { "-" }
        $typ = Resolve-MemoryTypeName -SmbiosType ([int]$m.SMBIOSMemoryType)
        $slotList += [PSCustomObject]@{
            Label           = "$loc ($capGB GB $typ @ $cfgSpd MHz)"
            Slot            = $loc
            CapacityGB      = $capGB
            SpeedMHz        = $cfgSpd
            NominalSpeedMHz = $nomSpd
            VoltageV        = $cfgVolt
            Type            = $typ
            Manufacturer    = $mfg
            PartNumber      = $pn
            Serial          = $sn
        }
    }
    $totalRamGB = if ($totalMemBytes -gt 0) { [math]::Round($totalMemBytes / 1GB, 2) } elseif ($cs) { [math]::Round($cs.TotalPhysicalMemory / 1GB, 2) } else { 0 }

    $gpuList = @()
    foreach ($g in $gpus) {
        $vramGB = if ($g.AdapterRAM) { [math]::Round([uint64]$g.AdapterRAM / 1GB, 2) } else { 0 }
        $drvDate = "-"
        if ($g.DriverDate) { try { $drvDate = ([datetime]$g.DriverDate).ToString("dd/MM/yyyy") } catch {} }
        $res = if ($g.CurrentHorizontalResolution -and $g.CurrentVerticalResolution) { "$($g.CurrentHorizontalResolution) x $($g.CurrentVerticalResolution)" } else { "-" }
        $hz = if ($g.CurrentRefreshRate) { "$($g.CurrentRefreshRate) Hz" } else { "-" }
        $gpuList += [PSCustomObject]@{
            Name          = if ($g.Name) { $g.Name.Trim() } else { "GPU" }
            VramGB        = $vramGB
            DriverVersion = if ($g.DriverVersion) { $g.DriverVersion } else { "-" }
            DriverDate    = $drvDate
            Resolution    = $res
            RefreshRate   = $hz
        }
    }

    $diskList = @()
    $physDisks = @(Get-PhysicalDisk -ErrorAction SilentlyContinue)
    if ($physDisks.Count -gt 0) {
        foreach ($pd in $physDisks) {
            $szGB = if ($pd.Size) { [math]::Round([uint64]$pd.Size / 1GB, 1) } else { 0 }
            $diskList += [PSCustomObject]@{
                Model     = if ($pd.FriendlyName) { $pd.FriendlyName.Trim() } else { "Disco" }
                MediaType = if ($pd.MediaType) { "$($pd.MediaType)" } else { "-" }
                BusType   = if ($pd.BusType) { "$($pd.BusType)" } else { "-" }
                Firmware  = if ($pd.FirmwareVersion) { $pd.FirmwareVersion.Trim() } else { "-" }
                Serial    = if ($pd.SerialNumber) { $pd.SerialNumber.Trim() } else { "-" }
                SizeGB    = $szGB
                Health    = if ($pd.HealthStatus) { "$($pd.HealthStatus)" } else { "OK" }
                OpStatus  = if ($pd.OperationalStatus) { "$($pd.OperationalStatus)" } else { "OK" }
            }
        }
    }
    else {
        foreach ($dk in $disks) {
            $szGB = if ($dk.Size) { [math]::Round([uint64]$dk.Size / 1GB, 1) } else { 0 }
            $diskList += [PSCustomObject]@{
                Model     = if ($dk.Model) { $dk.Model.Trim() } else { "Disco" }
                MediaType = if ($dk.MediaType) { $dk.MediaType } else { "-" }
                BusType   = if ($dk.InterfaceType) { $dk.InterfaceType } else { "-" }
                Firmware  = if ($dk.FirmwareRevision) { $dk.FirmwareRevision } else { "-" }
                Serial    = if ($dk.SerialNumber) { $dk.SerialNumber.Trim() } else { "-" }
                SizeGB    = $szGB
                Health    = if ($dk.Status) { $dk.Status } else { "OK" }
                OpStatus  = if ($dk.Status) { $dk.Status } else { "OK" }
            }
        }
    }

    return [PSCustomObject]@{
        Cpu    = $cpuObj
        Board  = $boardObj
        Memory = [PSCustomObject]@{ TotalGB = $totalRamGB; Slots = $slotList }
        Gpus   = $gpuList
        Disks  = $diskList
    }
}

function Import-NugetDllInMemory {
    param(
        [string]$AssemblyName,
        [string]$LocalPath,
        [string]$NugetUrl,
        [string]$EntryPath
    )
    $existing = [System.AppDomain]::CurrentDomain.GetAssemblies() | Where-Object { $_.GetName().Name -eq $AssemblyName } | Select-Object -First 1
    if ($existing) { return @{ Assembly = $existing; Mode = "Mem" } }

    if ($LocalPath -and (Test-Path -LiteralPath $LocalPath)) {
        $bytes = [System.IO.File]::ReadAllBytes($LocalPath)
        return @{ Assembly = [System.Reflection.Assembly]::Load($bytes); Mode = "Local" }
    }

    $tmpZip = Join-Path $env:TEMP ("cli-" + [guid]::NewGuid().ToString("N") + ".zip")
    $tmpDll = Join-Path $env:TEMP ("cli-" + [guid]::NewGuid().ToString("N") + ".dll")
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        Invoke-WebRequest -Uri $NugetUrl -OutFile $tmpZip -UseBasicParsing -TimeoutSec 25
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $zip = [System.IO.Compression.ZipFile]::OpenRead($tmpZip)
        $entry = $zip.Entries | Where-Object { $_.FullName -eq $EntryPath } | Select-Object -First 1
        if (-not $entry) { $entry = $zip.Entries | Where-Object { $_.FullName -like "*$AssemblyName.dll" } | Select-Object -First 1 }
        if ($entry) {
            [System.IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $tmpDll, $true)
            $zip.Dispose()
            $bytes = [System.IO.File]::ReadAllBytes($tmpDll)
            return @{ Assembly = [System.Reflection.Assembly]::Load($bytes); Mode = "Remoto" }
        }
        $zip.Dispose()
    }
    finally {
        Remove-Item -LiteralPath $tmpZip, $tmpDll -Force -ErrorAction SilentlyContinue
    }
    return $null
}

function Initialize-HardwareSensorEngine {
    $state = [PSCustomObject]@{
        Available = $false
        Computer  = $null
        Source    = "Indispon$([char]0x00ED)vel"
        Error     = ""
    }

    try {
        $libsDir = $null
        $cands = @()
        if ($PSScriptRoot) { $cands += (Join-Path $PSScriptRoot "libs") }
        if ($MyInvocation.MyCommand.Path) { $cands += (Join-Path (Split-Path -Parent $MyInvocation.MyCommand.Path) "libs") }
        $cands += (Join-Path (Get-Location).Path "libs")
        foreach ($c in $cands) { if ($c -and (Test-Path -LiteralPath $c)) { $libsDir = $c; break } }

        $hidLocal = if ($libsDir) { Join-Path $libsDir "HidSharp.dll" } else { $null }
        $lhmLocal = if ($libsDir) { Join-Path $libsDir "LibreHardwareMonitorLib.dll" } else { $null }

        $hidRes = Import-NugetDllInMemory -AssemblyName "HidSharp" -LocalPath $hidLocal -NugetUrl "https://www.nuget.org/api/v2/package/HidSharp/2.1.0" -EntryPath "lib/net35/HidSharp.dll"
        if ($hidRes -and $hidRes.Assembly) {
            $script:HidSharpAsmRef = $hidRes.Assembly
            if (-not $script:HidResolveBound) {
                $script:HidResolveBound = $true
                [System.AppDomain]::CurrentDomain.add_AssemblyResolve({
                        param($src, $evtArgs)
                        if ($evtArgs.Name -like "HidSharp*" -and $script:HidSharpAsmRef) { return $script:HidSharpAsmRef }
                        return $null
                    })
            }
        }

        $lhmRes = Import-NugetDllInMemory -AssemblyName "LibreHardwareMonitorLib" -LocalPath $lhmLocal -NugetUrl "https://www.nuget.org/api/v2/package/LibreHardwareMonitorLib/0.9.3" -EntryPath "lib/net472/LibreHardwareMonitorLib.dll"
        if ($lhmRes -and $lhmRes.Assembly) {
            $state.Source = if ($lhmRes.Mode -eq "Local") { "Local (libs)" } elseif ($lhmRes.Mode -eq "Remoto") { "Remoto (Mem$([char]0x00F3)ria / Limpo)" } else { "Em Mem$([char]0x00F3)ria" }
            $comp = $lhmRes.Assembly.CreateInstance("LibreHardwareMonitor.Hardware.Computer")
            if ($comp) {
                $comp.IsCpuEnabled = $true
                $comp.IsGpuEnabled = $true
                $comp.IsMotherboardEnabled = $true
                $comp.IsMemoryEnabled = $true
                $comp.IsStorageEnabled = $true
                $comp.IsControllerEnabled = $true
                try { $comp.IsBatteryEnabled = $true } catch {}
                $comp.Open()
                $state.Computer = $comp
                $state.Available = $true
            }
        }
    }
    catch {
        $state.Error = $_.Exception.Message
    }
    return $state
}

function Get-NetworkDiagnosticsInfo {
    $activeList = @()
    $allPhysList = @()
    try {
        $phys = @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Sort-Object Name)
        foreach ($ad in $phys) {
            $pmt = "$($ad.PhysicalMediaType)"
            $isWifi = ($pmt -match '(?i)802\.11|Wireless|Wi-?Fi' -or "$($ad.Name) $($ad.InterfaceDescription)" -match '(?i)Wi-?Fi|Wireless|WLAN|802\.11')
            $connType = if ($isWifi) { "Wi-Fi" } else { "Cabo (Ethernet)" }
            $speedTxt = if ($ad.LinkSpeed) { "$($ad.LinkSpeed)".Trim() } else { "N/D" }
            $macTxt = if ($ad.MacAddress) { "$($ad.MacAddress)".Trim() } else { "N/D" }
            $statusTxt = "$($ad.Status)".Trim()

            $ipObj = $null
            $ipv4Txt = "N/D"
            $gwTxt = "N/D"
            $dnsTxt = "Autom$([char]0x00E1)tico / N/D"
            $srvs = @()
            try {
                $ipObj = Get-NetIPConfiguration -InterfaceIndex $ad.ifIndex -ErrorAction SilentlyContinue
                if ($ipObj) {
                    $ips = @($ipObj.IPv4Address | ForEach-Object { $_.IPAddress } | Where-Object { $_ })
                    if ($ips.Count -gt 0) { $ipv4Txt = ($ips -join ", ") }
                    $gws = @($ipObj.IPv4DefaultGateway | ForEach-Object { $_.NextHop } | Where-Object { $_ })
                    if ($gws.Count -gt 0) { $gwTxt = ($gws -join ", ") }
                }
            }
            catch {}
            try {
                $dnsRes = Get-DnsClientServerAddress -InterfaceIndex $ad.ifIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue
                $srvs = @($dnsRes.ServerAddresses | Where-Object { $_ })
                if ($srvs.Count -gt 0) { $dnsTxt = ($srvs -join ", ") }
            }
            catch {}

            $isStaticDns = $false
            try {
                $ifGuid = "$($ad.InterfaceGuid)".Trim()
                if ($ifGuid) {
                    $regIf = Get-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces\$ifGuid" -ErrorAction SilentlyContinue
                    if ($regIf -and -not [string]::IsNullOrWhiteSpace($regIf.NameServer)) {
                        $isStaticDns = $true
                    }
                }
            }
            catch {}

            $dnsMode = if ($isStaticDns) {
                if ($srvs.Count -ge 2 -and $srvs[0] -eq "1.1.1.1" -and $srvs[1] -eq "8.8.8.8") { "Fast" } else { "Custom" }
            }
            else {
                "DHCP"
            }
            $dnsProfileTxt = switch ($dnsMode) {
                "Fast" { "DNS R$([char]0x00E1)pido (Cloudflare / Google)" }
                "Custom" { "DNS Personalizado (Manual)" }
                default { "DNS Autom$([char]0x00E1)tico (DHCP)" }
            }

            $item = [PSCustomObject]@{
                Name           = "$($ad.Name)".Trim()
                Description    = "$($ad.InterfaceDescription)".Trim()
                InterfaceIndex = [int]$ad.ifIndex
                Status         = $statusTxt
                ConnectionType = $connType
                LinkSpeed      = $speedTxt
                MacAddress     = $macTxt
                IPv4           = $ipv4Txt
                Gateway        = $gwTxt
                DnsServers     = $dnsTxt
                DnsMode        = $dnsMode
                DnsProfile     = $dnsProfileTxt
                DisplayLabel   = "$($ad.Name) - $connType ($speedTxt)"
            }
            $allPhysList += $item
            if ($statusTxt -eq "Up") { $activeList += $item }
        }
    }
    catch {}
    return [PSCustomObject]@{
        Active   = @($activeList)
        Physical = @($allPhysList)
    }
}

function Get-BatteryFallbackInfo {
    $res = [PSCustomObject]@{
        Present     = $false
        Name        = ""
        ChargePct   = $null
        StateText   = "Desconhecido"
        DesignedMWh = $null
        FullMWh     = $null
        CycleCount  = $null
    }
    try {
        $wb = Get-CimInstance -ClassName Win32_Battery -ErrorAction SilentlyContinue | Select-Object -First 1
        if (-not $wb) { return $res }
        $res.Present = $true
        $res.Name = if ($wb.Name) { "$($wb.Name)".Trim() } else { "Bateria do Sistema" }
        if ($null -ne $wb.EstimatedChargeRemaining) { $res.ChargePct = [math]::Round([double]$wb.EstimatedChargeRemaining, 0) }
        $res.StateText = switch ([int]$wb.BatteryStatus) {
            1 { "Na Bateria" }
            2 { "Conectado" }
            3 { "Totalmente Carregada" }
            6 { "Carregando" }
            7 { "Carregando" }
            8 { "Carregando" }
            9 { "Carregando" }
            default { "Conectado" }
        }
    }
    catch { return $res }

    try {
        $sd = Get-CimInstance -Namespace "root\wmi" -ClassName BatteryStaticData -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($sd -and $sd.DesignedCapacity -and [double]$sd.DesignedCapacity -gt 0) {
            $res.DesignedMWh = [math]::Round([double]$sd.DesignedCapacity, 0)
        }
    }
    catch {}
    try {
        $fc = Get-CimInstance -Namespace "root\wmi" -ClassName BatteryFullChargedCapacity -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($fc -and $fc.FullChargedCapacity -and [double]$fc.FullChargedCapacity -gt 0) {
            $res.FullMWh = [math]::Round([double]$fc.FullChargedCapacity, 0)
        }
    }
    catch {}
    try {
        $cc = Get-CimInstance -Namespace "root\wmi" -ClassName BatteryCycleCount -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($cc -and $null -ne $cc.CycleCount -and [int]$cc.CycleCount -gt 0) {
            $res.CycleCount = [int]$cc.CycleCount
        }
    }
    catch {}
    return $res
}

function Get-HardwareSensorsSnapshot {
    param(
        $Engine,
        [string]$Scope = "All"
    )

    if ($null -eq $script:WinCpuUtilCounter) {
        try {
            $script:WinCpuUtilCounter = New-Object System.Diagnostics.PerformanceCounter("Processor Information", "% Processor Utility", "_Total")
            [void]$script:WinCpuUtilCounter.NextValue()
        }
        catch {
            $script:WinCpuUtilCounter = $false
        }
    }
    $winCpuUtilVal = $null
    if ($script:WinCpuUtilCounter -and $script:WinCpuUtilCounter -ne $false) {
        try { $winCpuUtilVal = [math]::Round($script:WinCpuUtilCounter.NextValue(), 1) } catch {}
    }

    $snap = [PSCustomObject]@{
        CpuTemp            = $null
        CpuVoltage         = $null
        CpuPowerW          = $null
        CpuClockMHz        = $null
        CpuLoadPct         = $null
        CpuUtilPct         = $winCpuUtilVal
        MemUsedGB          = $null
        MemAvailGB         = $null
        MemLoadPct         = $null
        GpuName            = ""
        GpuTemp            = $null
        GpuLoadPct         = $null
        GpuClockMHz        = $null
        GpuMemMB           = $null
        DiskLoadPct        = $null
        DiskReadMBs        = $null
        DiskWriteMBs       = $null
        DiskTemps          = @()
        FansRpm            = @()
        HasBattery         = $false
        BatteryName        = ""
        BatteryChargePct   = $null
        BatteryVoltageV    = $null
        BatteryCurrentA    = $null
        BatteryRateW       = $null
        BatteryDesignedMWh = $null
        BatteryFullMWh     = $null
        BatteryRemainMWh   = $null
        BatteryDegradPct   = $null
        BatteryState       = ""
        BatteryCycles      = $null
    }


    if ($Scope -in @("All", "Disk")) {
        if ($null -eq $script:WinDiskLoadCounter) {
            try {
                $sysDriveLtr = $env:SystemDrive.TrimEnd('\')
                $catDisk = New-Object System.Diagnostics.PerformanceCounterCategory("PhysicalDisk")
                $instName = ($catDisk.GetInstanceNames() | Where-Object { $_ -like "*$sysDriveLtr*" } | Select-Object -First 1)
                if (-not $instName) { $instName = "_Total" }
                $script:WinDiskLoadCounter = New-Object System.Diagnostics.PerformanceCounter("PhysicalDisk", "% Disk Time", $instName)
                $script:WinDiskReadCounter = New-Object System.Diagnostics.PerformanceCounter("PhysicalDisk", "Disk Read Bytes/sec", $instName)
                $script:WinDiskWriteCounter = New-Object System.Diagnostics.PerformanceCounter("PhysicalDisk", "Disk Write Bytes/sec", $instName)
                [void]$script:WinDiskLoadCounter.NextValue()
                [void]$script:WinDiskReadCounter.NextValue()
                [void]$script:WinDiskWriteCounter.NextValue()
            }
            catch {
                $script:WinDiskLoadCounter = $false
            }
        }
        if ($script:WinDiskLoadCounter -and $script:WinDiskLoadCounter -ne $false) {
            try {
                $snap.DiskLoadPct = [math]::Min(100, [int][math]::Round($script:WinDiskLoadCounter.NextValue(), 0))
                $snap.DiskReadMBs = [math]::Round(($script:WinDiskReadCounter.NextValue() / 1MB), 1)
                $snap.DiskWriteMBs = [math]::Round(($script:WinDiskWriteCounter.NextValue() / 1MB), 1)
            }
            catch {}
        }
    }

    if (-not $Engine -or -not $Engine.Available -or -not $Engine.Computer) {
        if ($Scope -in @("All", "Memory")) {
            try {
                $osMem = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction SilentlyContinue
                if ($osMem) {
                    $totKB = [double]$osMem.TotalVisibleMemorySize
                    $freeKB = [double]$osMem.FreePhysicalMemory
                    $usedKB = [math]::Max(0, $totKB - $freeKB)
                    $snap.MemUsedGB = [math]::Round($usedKB / 1MB, 2)
                    $snap.MemAvailGB = [math]::Round($freeKB / 1MB, 2)
                    if ($totKB -gt 0) { $snap.MemLoadPct = [math]::Round(($usedKB / $totKB) * 100, 1) }
                }
            }
            catch {}
        }
        if ($Scope -in @("All", "Battery")) {
            $nowOffDt = Get-Date
            $needBatWmiPoll = ($null -eq $script:LastBatWmiRead) -or ((($nowOffDt - $script:LastBatWmiRead).TotalSeconds) -ge 10)
            if ($needBatWmiPoll) {
                $script:LastBatWmiRead = $nowOffDt
                $script:CachedBatFallback = Get-BatteryFallbackInfo
            }
            $bf = $script:CachedBatFallback
            if ($bf -and $bf.Present) {
                $snap.HasBattery = $true
                $snap.BatteryName = $bf.Name
                $snap.BatteryChargePct = $bf.ChargePct
                $snap.BatteryState = $bf.StateText
                $snap.BatteryDesignedMWh = $bf.DesignedMWh
                $snap.BatteryFullMWh = $bf.FullMWh
                $snap.BatteryCycles = $bf.CycleCount
                if ($null -ne $snap.BatteryDesignedMWh -and $null -ne $snap.BatteryFullMWh -and $snap.BatteryDesignedMWh -gt 0) {
                    $deg = 100.0 - (([double]$snap.BatteryFullMWh / [double]$snap.BatteryDesignedMWh) * 100.0)
                    $snap.BatteryDegradPct = [math]::Max(0, [math]::Round($deg, 1))
                }
            }
        }
        return $snap
    }

    $cpuCoreTemps = New-Object 'System.Collections.Generic.List[double]'
    $cpuClocks = New-Object 'System.Collections.Generic.List[double]'
    $nowSnapDt = Get-Date
    $allowStorageSensorPoll = ($Scope -eq "Disk") -or ($null -eq $script:LastLhmStoragePoll) -or ((($nowSnapDt - $script:LastLhmStoragePoll).TotalSeconds) -ge 15)
    $lhmDiskBest = [ordered]@{}
    if ($allowStorageSensorPoll -and $Scope -in @("All", "Disk")) {
        $script:LastLhmStoragePoll = $nowSnapDt
        $script:CachedLhmDiskTemps = @()
    }

    $visitHw = {
        param($hw)
        $tName = "$($hw.HardwareType)"
        $needUpdate = ($Scope -eq "All" -and ($tName -ne "Storage" -or $allowStorageSensorPoll)) -or ($Scope -eq "Cpu" -and ($tName -eq "Cpu" -or $tName -eq "Motherboard" -or $tName -eq "SuperIO")) -or ($Scope -eq "Memory" -and $tName -eq "Memory") -or ($Scope -eq "Gpu" -and $tName -like "Gpu*") -or ($Scope -eq "Disk" -and $tName -eq "Storage") -or ($Scope -eq "Battery" -and $tName -eq "Battery")
        if (-not $needUpdate) { return }
        try { $hw.Update() } catch {}
        foreach ($s in $hw.Sensors) {
            if ($null -eq $s.Value) { continue }
            $val = [double]$s.Value
            $sType = "$($s.SensorType)"
            $sName = "$($s.Name)"

            if ($tName -eq "Cpu") {
                if ($sType -eq "Temperature") {
                    if ($sName -notmatch "Distance to TjMax" -and $val -gt 0 -and $val -lt 125) {
                        if ($sName -match "Package|Tctl|Tdie") {
                            $snap.CpuTemp = [math]::Round($val, 1)
                        }
                        elseif ($sName -eq "Core Max" -and $null -eq $snap.CpuTemp) {
                            $snap.CpuTemp = [math]::Round($val, 1)
                        }
                        elseif ($sName -match "Core") {
                            [void]$cpuCoreTemps.Add($val)
                        }
                    }
                }
                elseif ($sType -eq "Voltage" -and ($sName -match "Core|VCore|VID|CPU" -or $null -eq $snap.CpuVoltage)) {
                    if ($val -ge 0.4 -and $val -le 1.8) {
                        if ($sName -match "CPU Core|VCore" -or $null -eq $snap.CpuVoltage) {
                            $snap.CpuVoltage = [math]::Round($val, 3)
                        }
                    }
                }
                elseif ($sType -eq "Power" -and $sName -match "Package|CPU" -and $val -gt 0.1) {
                    $snap.CpuPowerW = [math]::Round($val, 1)
                }
                elseif ($sType -eq "Clock" -and $sName -match "Core" -and $val -gt 0) {
                    [void]$cpuClocks.Add($val)
                }
                elseif ($sType -eq "Load" -and $sName -eq "CPU Total") {
                    $snap.CpuLoadPct = [math]::Round($val, 1)
                }

            }
            elseif ($tName -eq "Memory") {
                if ($sType -eq "Data" -and $sName -eq "Memory Used") { $snap.MemUsedGB = [math]::Round($val, 2) }
                elseif ($sType -eq "Data" -and $sName -eq "Memory Available") { $snap.MemAvailGB = [math]::Round($val, 2) }
                elseif ($sType -eq "Load" -and $sName -eq "Memory") { $snap.MemLoadPct = [math]::Round($val, 1) }
            }
            elseif ($tName -like "Gpu*") {
                if (-not $snap.GpuName) { $snap.GpuName = $hw.Name }
                if ($sType -eq "Temperature" -and $null -eq $snap.GpuTemp) { $snap.GpuTemp = [math]::Round($val, 1) }
                if ($sType -eq "Load" -and $sName -match "Core|D3D 3D" -and $null -eq $snap.GpuLoadPct) { $snap.GpuLoadPct = [math]::Round($val, 1) }
                if ($sType -eq "Clock" -and $sName -match "Core" -and $val -gt 0 -and $null -eq $snap.GpuClockMHz) { $snap.GpuClockMHz = [math]::Round($val, 0) }
                if ($sType -eq "SmallData" -and $sName -match "D3D Dedicated Memory Used|GPU Memory Used|D3D Shared Memory Used" -and $null -eq $snap.GpuMemMB) { $snap.GpuMemMB = [math]::Round($val, 0) }
            }
            elseif ($tName -eq "SuperIO") {
                if ($sType -eq "Voltage" -and $sName -match "^Vcore$|^CPU VCore$" -and $null -eq $snap.CpuVoltage) {
                    if ($val -ge 0.4 -and $val -le 1.8) {
                        $snap.CpuVoltage = [math]::Round($val, 3)
                    }
                }
            }
            elseif ($tName -eq "Storage") {
                if ($sType -eq "Temperature" -and $sName -notmatch "Warning|Critical" -and $val -gt 0 -and $val -lt 120) {
                    $hwKey = if ($hw.Identifier) { "$($hw.Identifier)" } else { "$($hw.Name)" }
                    $prio = if ($sName -match '^(Temperature|Composite Temperature|Composite)$') { 3 }
                            elseif ($sName -match '(Temperature\s*1|Sensor\s*1|#1)$') { 2 }
                            else { 1 }
                    if (-not $lhmDiskBest.Contains($hwKey) -or $prio -gt $lhmDiskBest[$hwKey].Prio) {
                        $lhmDiskBest[$hwKey] = [PSCustomObject]@{
                            Prio = $prio
                            Text = "$($hw.Name): $([math]::Round($val, 0))$([char]0x00B0)C"
                        }
                    }
                }
            }
            elseif ($tName -eq "Battery") {
                $snap.HasBattery = $true
                if (-not $snap.BatteryName -and $hw.Name) { $snap.BatteryName = "$($hw.Name)".Trim() }
                if ($sType -eq "Level" -and $sName -match "Charge Level" -and $null -eq $snap.BatteryChargePct) {
                    $snap.BatteryChargePct = [math]::Round($val, 1)
                }
                elseif ($sType -eq "Level" -and $sName -match "Degradation" -and $null -eq $snap.BatteryDegradPct) {
                    $snap.BatteryDegradPct = [math]::Round($val, 1)
                }
                elseif ($sType -eq "Voltage" -and $val -gt 0 -and $null -eq $snap.BatteryVoltageV) {
                    $snap.BatteryVoltageV = [math]::Round($val, 3)
                }
                elseif ($sType -eq "Current" -and $null -eq $snap.BatteryCurrentA) {
                    $snap.BatteryCurrentA = [math]::Round($val, 3)
                    if ($sName -match "Charge") { $snap.BatteryState = "Carregando" }
                    elseif ($sName -match "Discharge") { $snap.BatteryState = "Na Bateria" }
                }
                elseif ($sType -eq "Power" -and $null -eq $snap.BatteryRateW) {
                    $snap.BatteryRateW = [math]::Round([math]::Abs($val), 2)
                    if (-not $snap.BatteryState) {
                        if ($sName -match "Charge Rate" -and $val -gt 0.05) { $snap.BatteryState = "Carregando" }
                        elseif ($sName -match "Discharge Rate" -and $val -gt 0.05) { $snap.BatteryState = "Na Bateria" }
                    }
                }
                elseif ($sType -eq "Energy") {
                    if ($sName -match "Designed Capacity") { $snap.BatteryDesignedMWh = [math]::Round($val, 0) }
                    elseif ($sName -match "Fully-Charged|Full Charged") { $snap.BatteryFullMWh = [math]::Round($val, 0) }
                    elseif ($sName -match "Remaining Capacity") { $snap.BatteryRemainMWh = [math]::Round($val, 0) }
                }
            }

            if ($sType -eq "Fan" -and $val -gt 0) {
                $snap.FansRpm += "$sName : $([math]::Round($val, 0)) RPM"
            }
        }
        foreach ($sub in $hw.SubHardware) { & $visitHw $sub }
    }

    foreach ($hw in $Engine.Computer.Hardware) { & $visitHw $hw }

    if ($allowStorageSensorPoll -and $Scope -in @("All", "Disk") -and $lhmDiskBest.Count -gt 0) {
        $script:CachedLhmDiskTemps = @($lhmDiskBest.Values | ForEach-Object { $_.Text })
    }

    if ($Scope -in @("All", "Disk")) {
        if ($script:CachedLhmDiskTemps) {
            $snap.DiskTemps += $script:CachedLhmDiskTemps
        }
        $nowDt = Get-Date
        $needSmartRefresh = ($null -eq $script:LastDiskSmartRead) -or ((($nowDt - $script:LastDiskSmartRead).TotalSeconds) -ge 15)
        if ($needSmartRefresh) {
            $script:LastDiskSmartRead = $nowDt
            $smartList = @()
            try {
                $pDisks = @(Get-PhysicalDisk -ErrorAction SilentlyContinue)
                foreach ($pd in $pDisks) {
                    try {
                        $rc = Get-StorageReliabilityCounter -PhysicalDisk $pd -ErrorAction SilentlyContinue
                        if ($rc -and $null -ne $rc.Temperature) {
                            $tVal = [int]$rc.Temperature
                            $isNvmeSuspect = ("$($pd.BusType)" -eq "NVMe" -and $tVal -ge 55)
                            if ($tVal -gt 0 -and $tVal -lt 110 -and -not $isNvmeSuspect) {
                                $dName = if ($pd.FriendlyName) { $pd.FriendlyName.Trim() } else { "Disco" }
                                $smartList += "${dName}: ${tVal}$([char]0x00B0)C"
                            }
                        }
                    }
                    catch {}
                }
            }
            catch {}
            $script:CachedSmartDiskTemps = $smartList
        }
        foreach ($st in $script:CachedSmartDiskTemps) {
            $dPrefix = ($st -split ':')[0].Trim()
            $already = $false
            foreach ($existingDt in $snap.DiskTemps) {
                if ($existingDt -like "*$dPrefix*") { $already = $true; break }
            }
            if (-not $already) { $snap.DiskTemps += $st }
        }
    }

    if ($Scope -in @("All", "Cpu")) {
        if ($null -eq $snap.CpuLoadPct -and $null -ne $snap.CpuUtilPct) {
            $snap.CpuLoadPct = [math]::Min(100, [math]::Round($snap.CpuUtilPct, 1))
        }
        if ($null -eq $snap.CpuTemp -and $cpuCoreTemps.Count -gt 0) {
            $snap.CpuTemp = [math]::Round((($cpuCoreTemps | Measure-Object -Maximum).Maximum), 1)
        }
        if ($null -eq $snap.CpuTemp) {
            $needAcpiRefresh = ($null -eq $script:LastAcpiTempRead) -or ((($nowSnapDt - $script:LastAcpiTempRead).TotalSeconds) -ge 15)
            if ($needAcpiRefresh) {
                $script:LastAcpiTempRead = $nowSnapDt
                $script:CachedAcpiCpuTemp = $null
                try {
                    $tzList = @(Get-CimInstance -Namespace "root\wmi" -ClassName MSAcpi_ThermalZoneTemperature -ErrorAction SilentlyContinue)
                    $validTz = @()
                    foreach ($tz in $tzList) {
                        if ($tz.CurrentTemperature -and [int]$tz.CurrentTemperature -ne 3000) {
                            $c = [math]::Round((([double]$tz.CurrentTemperature - 2732) / 10.0), 1)
                            if ($c -ge 10 -and $c -le 115 -and $c -ne 26.8) { $validTz += $c }
                        }
                    }
                    if ($validTz.Count -gt 0) {
                        $script:CachedAcpiCpuTemp = ($validTz | Measure-Object -Maximum).Maximum
                    }
                }
                catch {}
            }
            if ($null -ne $script:CachedAcpiCpuTemp) {
                $snap.CpuTemp = $script:CachedAcpiCpuTemp
            }
        }
        if ($cpuClocks.Count -gt 0) {
            $snap.CpuClockMHz = [math]::Round((($cpuClocks | Measure-Object -Average).Average), 0)
        }
        else {
            $needClockRefresh = ($null -eq $script:LastWmiClockRead) -or ((($nowSnapDt - $script:LastWmiClockRead).TotalSeconds) -ge 15)
            if ($needClockRefresh) {
                $script:LastWmiClockRead = $nowSnapDt
                $script:CachedWmiCpuClock = $null
                try {
                    $pPerf = Get-CimInstance -ClassName Win32_PerfFormattedData_Counters_ProcessorInformation -Filter "Name='_Total'" -ErrorAction SilentlyContinue
                    if (-not $script:BaseCpuMHz) {
                        $script:BaseCpuMHz = [int](Get-CimInstance -ClassName Win32_Processor -ErrorAction SilentlyContinue | Select-Object -First 1).MaxClockSpeed
                    }
                    if ($pPerf -and $pPerf.PercentProcessorPerformance -gt 0 -and $script:BaseCpuMHz -gt 0) {
                        $script:CachedWmiCpuClock = [math]::Round(($script:BaseCpuMHz * ($pPerf.PercentProcessorPerformance / 100.0)), 0)
                    }
                }
                catch {}
            }
            if ($null -ne $script:CachedWmiCpuClock) {
                $snap.CpuClockMHz = $script:CachedWmiCpuClock
            }
        }
    }
    if ($Scope -in @("All", "Battery")) {
        $needBatFallback = (-not $snap.HasBattery) -or ($null -eq $snap.BatteryChargePct) -or ($null -eq $snap.BatteryDesignedMWh) -or ($null -eq $snap.BatteryFullMWh) -or ([string]::IsNullOrWhiteSpace($snap.BatteryState))
        if ($needBatFallback) {
            $needBatWmiPoll = ($null -eq $script:LastBatWmiRead) -or ((($nowSnapDt - $script:LastBatWmiRead).TotalSeconds) -ge 10)
            if ($needBatWmiPoll) {
                $script:LastBatWmiRead = $nowSnapDt
                $script:CachedBatFallback = Get-BatteryFallbackInfo
            }
            $bf = $script:CachedBatFallback
            if ($bf -and $bf.Present) {
                $snap.HasBattery = $true
                if (-not $snap.BatteryName) { $snap.BatteryName = $bf.Name }
                if ($null -eq $snap.BatteryChargePct) { $snap.BatteryChargePct = $bf.ChargePct }
                if (-not $snap.BatteryState) { $snap.BatteryState = $bf.StateText }
                if ($null -eq $snap.BatteryDesignedMWh) { $snap.BatteryDesignedMWh = $bf.DesignedMWh }
                if ($null -eq $snap.BatteryFullMWh) { $snap.BatteryFullMWh = $bf.FullMWh }
                if ($null -eq $snap.BatteryCycles) { $snap.BatteryCycles = $bf.CycleCount }
            }
        }
        if ($null -eq $snap.BatteryDegradPct -and $null -ne $snap.BatteryDesignedMWh -and $null -ne $snap.BatteryFullMWh -and $snap.BatteryDesignedMWh -gt 0) {
            $deg = 100.0 - (([double]$snap.BatteryFullMWh / [double]$snap.BatteryDesignedMWh) * 100.0)
            $snap.BatteryDegradPct = [math]::Max(0, [math]::Round($deg, 1))
        }
    }

    return $snap
}

function Start-CpuStressWorkers {
    param([int]$ThreadCount = 1)
    $sync = [hashtable]::Synchronized(@{ Stop = $false })
    $workers = @()
    $n = [math]::Max(1, $ThreadCount)
    for ($i = 0; $i -lt $n; $i++) {
        $rs = [runspacefactory]::CreateRunspace()
        $rs.Open()
        $rs.SessionStateProxy.SetVariable("SyncFlag", $sync)
        $ps = [powershell]::Create()
        $ps.Runspace = $rs
        [void]$ps.AddScript({
                $x = 1.0001
                while (-not $SyncFlag.Stop) {
                    for ($k = 0; $k -lt 50000; $k++) {
                        $x = [Math]::Sqrt($x + 1.234567) * [Math]::Sin($x) + 1.5
                        if ($x -gt 10000) { $x = 1.0001 }
                    }
                }
            })
        $ar = $ps.BeginInvoke()
        $workers += [PSCustomObject]@{ Runspace = $rs; PS = $ps; Async = $ar }
    }
    return [PSCustomObject]@{ Sync = $sync; Workers = $workers; Threads = $n }
}

function Stop-CpuStressWorkers {
    param($StressHandle)
    if (-not $StressHandle) { return }
    try { $StressHandle.Sync.Stop = $true } catch {}
    foreach ($w in $StressHandle.Workers) {
        try { $w.PS.Stop() } catch {}
        try { $w.PS.Dispose() } catch {}
        try { $w.Runspace.Close() } catch {}
        try { $w.Runspace.Dispose() } catch {}
    }
}

# ==============================================================================
# INTERFACE GRAFICA MODERNA (5 ABAS: DRIVERS | OTIMIZACAO | INTERFACE | SISTEMA | HARDWARE)
# ==============================================================================

function Show-CliMasterGUI {
    $isAdmin = Test-IsAdministrator

    if (-not $isAdmin) {
        Request-AdminElevation
        return
    }

    $sysMeta = Get-SystemMetadata

    try {
        Clear-Host
        Write-Host "============================================================" -ForegroundColor Cyan
        Write-Host "  $($script:ToolName) v$($script:ToolVersion) - Interface Gr$([char]0x00E1)fica Ativa" -ForegroundColor Cyan
        Write-Host "============================================================" -ForegroundColor Cyan
        Write-Host ""
        Write-Host "  Esta janela do PowerShell mant$([char]0x00E9)m a interface do sistema em execu$([char]0x00E7)$([char]0x00E3)o." -ForegroundColor Gray
        Write-Host "  Mantenha-a aberta caso esteja vis$([char]0x00ED)vel; ela ser$([char]0x00E1) fechada automaticamente" -ForegroundColor Gray
        Write-Host "  assim que voc$([char]0x00EA) fechar a janela do $($script:ToolName)." -ForegroundColor Gray
        Write-Host ""
        $consolePtr = [Win32Helper]::GetConsoleWindow()
        if ($consolePtr -ne [IntPtr]::Zero) {
            [Win32Helper]::ShowWindow($consolePtr, [Win32Helper]::SW_HIDE) | Out-Null
        }
    }
    catch {}

    $script:AllStyledCombos = New-Object System.Collections.ArrayList
    $script:CurrentTabIndex = $script:InitialTabIndex
    $script:CpuZCleanupRegistered6 = $false
    $script:GpuZCleanupRegistered6 = $false
    $script:CdiCleanupRegistered6 = $false
    $script:CurrentHwSubTab = 1
    $script:IsDarkMode = switch ($script:ThemeChoiceIndex) {
        1 { $true }
        2 { $false }
        default { Test-WindowsDarkMode }
    }

    $getPalette = {
        param([bool]$Dark)
        if ($Dark) {
            return @{
                Main    = [System.Drawing.Color]::FromArgb(24, 24, 28)
                Card    = [System.Drawing.Color]::FromArgb(36, 36, 42)
                Input   = [System.Drawing.Color]::FromArgb(48, 48, 56)
                Console = [System.Drawing.Color]::FromArgb(16, 16, 20)
                Text    = [System.Drawing.Color]::FromArgb(242, 242, 247)
                Muted   = [System.Drawing.Color]::FromArgb(175, 175, 190)
                Border  = [System.Drawing.Color]::FromArgb(75, 75, 88)
                Accent  = [System.Drawing.Color]::FromArgb(0, 120, 215)
                Ok      = [System.Drawing.Color]::FromArgb(52, 199, 122)
                Warn    = [System.Drawing.Color]::FromArgb(235, 175, 45)
            }
        }
        else {
            return @{
                Main    = [System.Drawing.Color]::FromArgb(236, 238, 243)
                Card    = [System.Drawing.Color]::FromArgb(255, 255, 255)
                Input   = [System.Drawing.Color]::FromArgb(248, 248, 252)
                Console = [System.Drawing.Color]::FromArgb(250, 250, 252)
                Text    = [System.Drawing.Color]::FromArgb(24, 24, 28)
                Muted   = [System.Drawing.Color]::FromArgb(95, 95, 108)
                Border  = [System.Drawing.Color]::FromArgb(182, 186, 198)
                Accent  = [System.Drawing.Color]::FromArgb(0, 103, 192)
                Ok      = [System.Drawing.Color]::FromArgb(13, 122, 54)
                Warn    = [System.Drawing.Color]::FromArgb(180, 95, 0)
            }
        }
    }

    $isDark = $script:IsDarkMode
    $pal = & $getPalette -Dark $isDark
    $bgMain = $pal.Main; $bgCard = $pal.Card; $bgInput = $pal.Input; $bgConsole = $pal.Console
    $fgText = $pal.Text; $fgMuted = $pal.Muted; $borderCol = $pal.Border; $accent = $pal.Accent; $accentOk = $pal.Ok; $accentWarn = $pal.Warn

    $fontTitle = New-Object System.Drawing.Font("Segoe UI", 13, [System.Drawing.FontStyle]::Bold)
    $fontSec = New-Object System.Drawing.Font("Segoe UI", 9.5, [System.Drawing.FontStyle]::Bold)
    $fontNorm = New-Object System.Drawing.Font("Segoe UI", 9.5, [System.Drawing.FontStyle]::Regular)
    $fontMono = New-Object System.Drawing.Font("Consolas", 9, [System.Drawing.FontStyle]::Regular)

    # Janela Principal
    $form = New-Object System.Windows.Forms.Form
    $form.Text = "$($script:ToolName) v$($script:ToolVersion)"
    $form.Size = New-Object System.Drawing.Size(920, 744)
    $form.StartPosition = "CenterScreen"
    $form.FormBorderStyle = "FixedSingle"
    $form.MaximizeBox = $false
    $form.BackColor = $bgMain
    $form.ForeColor = $fgText
    $form.Font = $fontNorm

    # Instancia unica global de ToolTip para toda a janela
    $script:GuiToolTip = New-Object System.Windows.Forms.ToolTip
    $script:GuiToolTip.InitialDelay = 250
    $script:GuiToolTip.AutoPopDelay = 8000
    $script:GuiToolTip.ReshowDelay = 200
    $script:GuiToolTip.ShowAlways = $true

    $form.Add_HandleCreated({
            if ($isDark) {
                try {
                    $val = 1
                    [Win32Helper]::DwmSetWindowAttribute($form.Handle, [Win32Helper]::DWMWA_USE_IMMERSIVE_DARK_MODE, [ref]$val, 4) | Out-Null
                }
                catch {}
            }
        })

    $form.Add_Paint({
            param($src, $e)
            $pen = New-Object System.Drawing.Pen($borderCol, 1)
            $e.Graphics.DrawRectangle($pen, 0, 0, ($src.ClientSize.Width - 1), ($src.ClientSize.Height - 1))
            $pen.Dispose()
        })

    # --- CABECALHO GLOBAL ---
    $addCardBorder = {
        param([System.Windows.Forms.Control]$Ctrl)
        if (-not $isDark -and $null -ne $Ctrl) {
            $Ctrl.Add_Paint({
                    param($src, $e)
                    $pen = New-Object System.Drawing.Pen($borderCol, 1)
                    $e.Graphics.DrawRectangle($pen, 0, 0, ($src.Width - 1), ($src.Height - 1))
                    $pen.Dispose()
                })
        }
    }

    $pnlHeader = New-Object System.Windows.Forms.Panel
    $pnlHeader.Location = New-Object System.Drawing.Point(16, 12)
    $pnlHeader.Size = New-Object System.Drawing.Size(872, 70)
    $pnlHeader.BackColor = $bgCard
    & $addCardBorder $pnlHeader
    $form.Controls.Add($pnlHeader)

    $lblTitle = New-Object System.Windows.Forms.Label
    $lblTitle.Text = "$($script:ToolName)  v$($script:ToolVersion)"
    $lblTitle.Font = $fontTitle
    $lblTitle.ForeColor = $fgText
    $lblTitle.Location = New-Object System.Drawing.Point(14, 8)
    $lblTitle.AutoSize = $true
    $pnlHeader.Controls.Add($lblTitle)

    $cmbTheme = New-StyledComboBox -X 516 -Y 10 -Width 172 -Height 24 -BgInput $bgInput -FgText $fgText -BorderColor $borderCol -Accent $accent
    $cmbTheme.AddItems(@("Tema: Autom$([char]0x00E1)tico", "Tema: Escuro", "Tema: Claro"))
    $cmbTheme.SetIndex($script:ThemeChoiceIndex)
    $pnlHeader.Controls.Add($cmbTheme.Control)

    $lblBadge = New-Object System.Windows.Forms.Label
    $lblBadge.Text = "Administrador [OK]"
    $lblBadge.ForeColor = $accentOk
    $lblBadge.Font = $fontSec
    $lblBadge.TextAlign = [System.Drawing.ContentAlignment]::MiddleRight
    $lblBadge.Location = New-Object System.Drawing.Point(698, 12)
    $lblBadge.Size = New-Object System.Drawing.Size(160, 22)
    $pnlHeader.Controls.Add($lblBadge)

    $lblSysInfo = New-Object System.Windows.Forms.Label
    $lblSysInfo.Text = "$($sysMeta.OSCaption) (Build $($sysMeta.OSBuild) | $($sysMeta.Architecture))  |  $($sysMeta.Manufacturer) $($sysMeta.Model)"
    $lblSysInfo.ForeColor = $fgMuted
    $lblSysInfo.Location = New-Object System.Drawing.Point(14, 40)
    $lblSysInfo.Size = New-Object System.Drawing.Size(844, 20)
    $pnlHeader.Controls.Add($lblSysInfo)

    # --- BARRA DE NAVEGACAO PRINCIPAL (6 ABAS) ---
    $btnTab1 = New-Object System.Windows.Forms.Button
    $btnTab1.Text = "Drivers"
    $btnTab1.Location = New-Object System.Drawing.Point(16, 90)
    $btnTab1.Size = New-Object System.Drawing.Size(140, 32)
    $btnTab1.FlatStyle = "Flat"; $btnTab1.FlatAppearance.BorderSize = 0; $btnTab1.Font = $fontSec
    $form.Controls.Add($btnTab1)

    $btnTab3 = New-Object System.Windows.Forms.Button
    $btnTab3.Text = "Scripts"
    $btnTab3.Location = New-Object System.Drawing.Point(162, 90)
    $btnTab3.Size = New-Object System.Drawing.Size(140, 32)
    $btnTab3.FlatStyle = "Flat"; $btnTab3.FlatAppearance.BorderSize = 0; $btnTab3.Font = $fontSec
    $form.Controls.Add($btnTab3)

    $btnTab7 = New-Object System.Windows.Forms.Button
    $btnTab7.Text = "Downloads"
    $btnTab7.Location = New-Object System.Drawing.Point(308, 90)
    $btnTab7.Size = New-Object System.Drawing.Size(141, 32)
    $btnTab7.FlatStyle = "Flat"; $btnTab7.FlatAppearance.BorderSize = 0; $btnTab7.Font = $fontSec
    $form.Controls.Add($btnTab7)

    $btnTab4 = New-Object System.Windows.Forms.Button
    $btnTab4.Text = "Interface"
    $btnTab4.Location = New-Object System.Drawing.Point(455, 90)
    $btnTab4.Size = New-Object System.Drawing.Size(140, 32)
    $btnTab4.FlatStyle = "Flat"; $btnTab4.FlatAppearance.BorderSize = 0; $btnTab4.Font = $fontSec
    $form.Controls.Add($btnTab4)

    $btnTab5 = New-Object System.Windows.Forms.Button
    $btnTab5.Text = "Sistema"
    $btnTab5.Location = New-Object System.Drawing.Point(601, 90)
    $btnTab5.Size = New-Object System.Drawing.Size(140, 32)
    $btnTab5.FlatStyle = "Flat"; $btnTab5.FlatAppearance.BorderSize = 0; $btnTab5.Font = $fontSec
    $form.Controls.Add($btnTab5)

    $btnTab6 = New-Object System.Windows.Forms.Button
    $btnTab6.Text = "Hardware"
    $btnTab6.Location = New-Object System.Drawing.Point(747, 90)
    $btnTab6.Size = New-Object System.Drawing.Size(141, 32)
    $btnTab6.FlatStyle = "Flat"; $btnTab6.FlatAppearance.BorderSize = 0; $btnTab6.Font = $fontSec
    $form.Controls.Add($btnTab6)

    # Painel Principal da Aba Drivers + Sub-Abas (Backup | Restaurar | Drivers Online)
    $tabPanelDrivers = New-Object System.Windows.Forms.Panel
    $tabPanelDrivers.Location = New-Object System.Drawing.Point(16, 130)
    $tabPanelDrivers.Size = New-Object System.Drawing.Size(872, 554)
    $tabPanelDrivers.BackColor = $bgMain
    $form.Controls.Add($tabPanelDrivers)

    $btnDrvSub1 = New-Object System.Windows.Forms.Button
    $btnDrvSub1.Text = "Backup"
    $btnDrvSub1.Location = New-Object System.Drawing.Point(0, 0)
    $btnDrvSub1.Size = New-Object System.Drawing.Size(285, 32)
    $btnDrvSub1.FlatStyle = "Flat"; $btnDrvSub1.FlatAppearance.BorderSize = 0; $btnDrvSub1.Font = $fontSec
    $tabPanelDrivers.Controls.Add($btnDrvSub1)

    $btnDrvSub2 = New-Object System.Windows.Forms.Button
    $btnDrvSub2.Text = "Restaurar"
    $btnDrvSub2.Location = New-Object System.Drawing.Point(293, 0)
    $btnDrvSub2.Size = New-Object System.Drawing.Size(286, 32)
    $btnDrvSub2.FlatStyle = "Flat"; $btnDrvSub2.FlatAppearance.BorderSize = 0; $btnDrvSub2.Font = $fontSec
    $tabPanelDrivers.Controls.Add($btnDrvSub2)

    $btnDrvSub3 = New-Object System.Windows.Forms.Button
    $btnDrvSub3.Text = "Drivers Online"
    $btnDrvSub3.Location = New-Object System.Drawing.Point(587, 0)
    $btnDrvSub3.Size = New-Object System.Drawing.Size(285, 32)
    $btnDrvSub3.FlatStyle = "Flat"; $btnDrvSub3.FlatAppearance.BorderSize = 0; $btnDrvSub3.Font = $fontSec
    $tabPanelDrivers.Controls.Add($btnDrvSub3)

    $tabPanel1 = New-Object System.Windows.Forms.Panel
    $tabPanel1.Location = New-Object System.Drawing.Point(0, 40)
    $tabPanel1.Size = New-Object System.Drawing.Size(872, 514)
    $tabPanel1.BackColor = $bgMain
    $tabPanelDrivers.Controls.Add($tabPanel1)

    $tabPanel2 = New-Object System.Windows.Forms.Panel
    $tabPanel2.Location = New-Object System.Drawing.Point(0, 40)
    $tabPanel2.Size = New-Object System.Drawing.Size(872, 514)
    $tabPanel2.BackColor = $bgMain
    $tabPanel2.Visible = $false
    $tabPanelDrivers.Controls.Add($tabPanel2)

    $tabPanelOnline = New-Object System.Windows.Forms.Panel
    $tabPanelOnline.Location = New-Object System.Drawing.Point(0, 40)
    $tabPanelOnline.Size = New-Object System.Drawing.Size(872, 514)
    $tabPanelOnline.BackColor = $bgMain
    $tabPanelOnline.Visible = $false
    $tabPanelDrivers.Controls.Add($tabPanelOnline)

    $tabPanel3 = New-Object System.Windows.Forms.Panel
    $tabPanel3.Location = New-Object System.Drawing.Point(16, 130)
    $tabPanel3.Size = New-Object System.Drawing.Size(872, 554)
    $tabPanel3.BackColor = $bgMain
    $tabPanel3.Visible = $false
    $form.Controls.Add($tabPanel3)

    $tabPanel4 = New-Object System.Windows.Forms.Panel
    $tabPanel4.Location = New-Object System.Drawing.Point(16, 130)
    $tabPanel4.Size = New-Object System.Drawing.Size(872, 554)
    $tabPanel4.BackColor = $bgMain
    $tabPanel4.Visible = $false
    $form.Controls.Add($tabPanel4)

    $tabPanel5 = New-Object System.Windows.Forms.Panel
    $tabPanel5.Location = New-Object System.Drawing.Point(16, 130)
    $tabPanel5.Size = New-Object System.Drawing.Size(872, 554)
    $tabPanel5.BackColor = $bgMain
    $tabPanel5.Visible = $false
    $form.Controls.Add($tabPanel5)

    $tabPanel6 = New-Object System.Windows.Forms.Panel
    $tabPanel6.Location = New-Object System.Drawing.Point(16, 130)
    $tabPanel6.Size = New-Object System.Drawing.Size(872, 554)
    $tabPanel6.BackColor = $bgMain
    $tabPanel6.Visible = $false
    $form.Controls.Add($tabPanel6)

    $tabPanel7 = New-Object System.Windows.Forms.Panel
    $tabPanel7.Location = New-Object System.Drawing.Point(16, 130)
    $tabPanel7.Size = New-Object System.Drawing.Size(872, 554)
    $tabPanel7.BackColor = $bgMain
    $tabPanel7.Visible = $false
    $form.Controls.Add($tabPanel7)

    # Metadados compartilhados
    $autoTag = if ($sysMeta.OSCaption -match "Windows 11") { "win-11" }
    elseif ($sysMeta.OSCaption -match "Windows 10") { "win-10" }
    else { ConvertTo-SafeFileName -Name $sysMeta.OSCaption }
    $safeBrand = ConvertTo-SafeFileName -Name $sysMeta.Manufacturer
    $safeModel = ConvertTo-SafeFileName -Name $sysMeta.Model
    $drives = @(Get-AvailableDrives)
    $driveLabels = @($drives | ForEach-Object { $_.Label })
    $defaultIdx = 0
    for ($i = 0; $i -lt $drives.Count; $i++) {
        if (-not $drives[$i].IsSys -and $defaultIdx -eq 0) { $defaultIdx = $i }
    }
    $sysDrive = $env:SystemDrive.TrimEnd('\')

    # ==========================================================================
    # ABA 1 (DRIVERS) - SUB-ABA 1: BACKUP (COMPLETO OU PERSONALIZADO + NOMES LEGIVEIS)
    # ==========================================================================
    $pnlTop1 = New-Object System.Windows.Forms.Panel
    $pnlTop1.Location = New-Object System.Drawing.Point(0, 0)
    $pnlTop1.Size = New-Object System.Drawing.Size(872, 132)
    $pnlTop1.BackColor = $bgCard
    & $addCardBorder $pnlTop1
    $tabPanel1.Controls.Add($pnlTop1)

    $lblDest1 = New-Object System.Windows.Forms.Label
    $lblDest1.Text = "1. Perfil / Sistema Alvo e Destino"
    $lblDest1.Font = $fontSec; $lblDest1.ForeColor = $fgText
    $lblDest1.Location = New-Object System.Drawing.Point(14, 10); $lblDest1.AutoSize = $true
    $pnlTop1.Controls.Add($lblDest1)

    $cmbProfile1 = New-StyledComboBox -X 14 -Y 36 -Width 228 -Height 26 -BgInput $bgInput -FgText $fgText -BorderColor $borderCol -Accent $accent
    $cmbProfile1.AddItems(@("Detectar automaticamente", "Windows 11", "Windows 10", "Personalizado..."))
    $cmbProfile1.SetIndex(0)
    $pnlTop1.Controls.Add($cmbProfile1.Control)

    $txtCustom1 = New-Object System.Windows.Forms.TextBox
    $txtCustom1.BackColor = $bgInput; $txtCustom1.ForeColor = $fgText; $txtCustom1.BorderStyle = "FixedSingle"
    $txtCustom1.Location = New-Object System.Drawing.Point(248, 37); $txtCustom1.Size = New-Object System.Drawing.Size(102, 26)
    $txtCustom1.Visible = $false
    $pnlTop1.Controls.Add($txtCustom1)

    $cmbDrive1 = New-StyledComboBox -X 356 -Y 36 -Width 384 -Height 26 -BgInput $bgInput -FgText $fgText -BorderColor $borderCol -Accent $accent
    $cmbDrive1.AddItems($driveLabels)
    if ($cmbDrive1.Items.Count -gt 0) { $cmbDrive1.SetIndex($defaultIdx) }
    $pnlTop1.Controls.Add($cmbDrive1.Control)

    $btnBrowse1 = New-Object System.Windows.Forms.Button
    $btnBrowse1.Text = "Procurar..."; $btnBrowse1.BackColor = $bgInput; $btnBrowse1.ForeColor = $fgText
    $btnBrowse1.FlatStyle = "Flat"; $btnBrowse1.FlatAppearance.BorderColor = $borderCol
    $btnBrowse1.Location = New-Object System.Drawing.Point(750, 35); $btnBrowse1.Size = New-Object System.Drawing.Size(108, 28)
    $pnlTop1.Controls.Add($btnBrowse1)

    $lblFinalPath1 = New-Object System.Windows.Forms.Label
    $lblFinalPath1.ForeColor = $accent; $lblFinalPath1.Location = New-Object System.Drawing.Point(14, 68); $lblFinalPath1.Size = New-Object System.Drawing.Size(844, 20)
    $pnlTop1.Controls.Add($lblFinalPath1)

    $lblCat1 = New-Object System.Windows.Forms.Label
    $lblCat1.Text = "Categoria:"; $lblCat1.ForeColor = $fgMuted; $lblCat1.Location = New-Object System.Drawing.Point(14, 98); $lblCat1.AutoSize = $true
    $pnlTop1.Controls.Add($lblCat1)

    $cmbCat1 = New-StyledComboBox -X 94 -Y 94 -Width 148 -Height 26 -BgInput $bgInput -FgText $fgText -BorderColor $borderCol -Accent $accent
    $cmbCat1.AddItems(@("Todos", "V$([char]0x00ED)deo", "Rede", "$([char]0x00C1)udio", "Bluetooth", "Outros"))
    $cmbCat1.SetIndex(0)
    $pnlTop1.Controls.Add($cmbCat1.Control)

    $btnMarkAll1 = New-Object System.Windows.Forms.Button
    $btnMarkAll1.Text = "Marcar Todos"; $btnMarkAll1.BackColor = $bgInput; $btnMarkAll1.ForeColor = $fgText
    $btnMarkAll1.FlatStyle = "Flat"; $btnMarkAll1.FlatAppearance.BorderColor = $borderCol
    $btnMarkAll1.Location = New-Object System.Drawing.Point(254, 93); $btnMarkAll1.Size = New-Object System.Drawing.Size(112, 28)
    $pnlTop1.Controls.Add($btnMarkAll1)

    $btnUnmarkAll1 = New-Object System.Windows.Forms.Button
    $btnUnmarkAll1.Text = "Desmarcar Todos"; $btnUnmarkAll1.BackColor = $bgInput; $btnUnmarkAll1.ForeColor = $fgText
    $btnUnmarkAll1.FlatStyle = "Flat"; $btnUnmarkAll1.FlatAppearance.BorderColor = $borderCol
    $btnUnmarkAll1.Location = New-Object System.Drawing.Point(374, 93); $btnUnmarkAll1.Size = New-Object System.Drawing.Size(142, 28)
    $pnlTop1.Controls.Add($btnUnmarkAll1)

    $lblCount1 = New-Object System.Windows.Forms.Label
    $lblCount1.Text = "Selecionados: 0"; $lblCount1.ForeColor = $accentOk; $lblCount1.Font = $fontSec
    $lblCount1.Location = New-Object System.Drawing.Point(528, 98); $lblCount1.AutoSize = $true
    $pnlTop1.Controls.Add($lblCount1)

    $btnReloadDrivers1 = New-Object System.Windows.Forms.Button
    $btnReloadDrivers1.Text = "Recarregar Lista"; $btnReloadDrivers1.BackColor = $bgInput; $btnReloadDrivers1.ForeColor = $fgText
    $btnReloadDrivers1.FlatStyle = "Flat"; $btnReloadDrivers1.FlatAppearance.BorderColor = $borderCol
    $btnReloadDrivers1.Location = New-Object System.Drawing.Point(718, 93); $btnReloadDrivers1.Size = New-Object System.Drawing.Size(140, 28)
    $btnReloadDrivers1.Visible = $false
    $pnlTop1.Controls.Add($btnReloadDrivers1)

    $chkList1 = New-Object System.Windows.Forms.CheckedListBox
    $chkList1.Location = New-Object System.Drawing.Point(0, 140)
    $chkList1.Size = New-Object System.Drawing.Size(872, 216)
    $chkList1.BackColor = $bgConsole; $chkList1.ForeColor = $fgText
    $chkList1.BorderStyle = "FixedSingle"; $chkList1.CheckOnClick = $true
    $tabPanel1.Controls.Add($chkList1)

    $lblLoading1 = New-Object System.Windows.Forms.Label
    $lblLoading1.Text = "Carregando drivers do sistema... Aguarde..."
    $lblLoading1.Font = New-Object System.Drawing.Font("Segoe UI", 11, [System.Drawing.FontStyle]::Bold)
    $lblLoading1.ForeColor = $accent
    $lblLoading1.BackColor = $bgConsole
    $lblLoading1.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
    $lblLoading1.Location = New-Object System.Drawing.Point(10, 215)
    $lblLoading1.Size = New-Object System.Drawing.Size(852, 60)
    $lblLoading1.Visible = $false
    $tabPanel1.Controls.Add($lblLoading1)
    $lblLoading1.BringToFront()

    $btnLoadDrivers1 = New-Object System.Windows.Forms.Button
    $btnLoadDrivers1.Text = "Carregar Lista de Drivers"
    $btnLoadDrivers1.BackColor = $accent
    $btnLoadDrivers1.ForeColor = [System.Drawing.Color]::White
    $btnLoadDrivers1.Font = $fontSec
    $btnLoadDrivers1.FlatStyle = "Flat"
    $btnLoadDrivers1.FlatAppearance.BorderSize = 0
    $btnLoadDrivers1.Location = New-Object System.Drawing.Point(306, 228)
    $btnLoadDrivers1.Size = New-Object System.Drawing.Size(260, 40)
    $tabPanel1.Controls.Add($btnLoadDrivers1)
    $btnLoadDrivers1.BringToFront()

    $btnStart1 = New-Object System.Windows.Forms.Button
    $btnStart1.Text = "Iniciar Backup"; $btnStart1.BackColor = $accent; $btnStart1.ForeColor = [System.Drawing.Color]::White
    $btnStart1.Font = $fontSec; $btnStart1.FlatStyle = "Flat"; $btnStart1.FlatAppearance.BorderSize = 0
    $btnStart1.Location = New-Object System.Drawing.Point(0, 364); $btnStart1.Size = New-Object System.Drawing.Size(155, 36)
    $tabPanel1.Controls.Add($btnStart1)

    $btnOpen1 = New-Object System.Windows.Forms.Button
    $btnOpen1.Text = "Abrir Pasta"; $btnOpen1.BackColor = $bgInput; $btnOpen1.ForeColor = $fgText
    $btnOpen1.FlatStyle = "Flat"; $btnOpen1.FlatAppearance.BorderColor = $borderCol
    $btnOpen1.Location = New-Object System.Drawing.Point(163, 364); $btnOpen1.Size = New-Object System.Drawing.Size(105, 36); $btnOpen1.Visible = $false
    $tabPanel1.Controls.Add($btnOpen1)

    $btnInfo1 = New-Object System.Windows.Forms.Button
    $btnInfo1.Text = "Ver Informa$([char]0x00E7)$([char]0x00F5)es"; $btnInfo1.BackColor = $bgInput; $btnInfo1.ForeColor = $fgText
    $btnInfo1.FlatStyle = "Flat"; $btnInfo1.FlatAppearance.BorderColor = $borderCol
    $btnInfo1.Location = New-Object System.Drawing.Point(276, 364); $btnInfo1.Size = New-Object System.Drawing.Size(140, 36); $btnInfo1.Visible = $false
    $tabPanel1.Controls.Add($btnInfo1)

    $chkOpen1 = New-Object System.Windows.Forms.CheckBox
    $chkOpen1.Text = "Abrir pasta ao concluir"
    $chkOpen1.ForeColor = $fgText; $chkOpen1.Location = New-Object System.Drawing.Point(428, 372); $chkOpen1.AutoSize = $true
    $tabPanel1.Controls.Add($chkOpen1)

    $chkWarn1 = New-Object System.Windows.Forms.CheckBox
    $chkWarn1.Text = "Alertar backup na unidade $($env:SystemDrive)"
    $chkWarn1.ForeColor = $fgText; $chkWarn1.Checked = $true; $chkWarn1.Location = New-Object System.Drawing.Point(622, 372); $chkWarn1.AutoSize = $true
    $tabPanel1.Controls.Add($chkWarn1)

    $progBg1 = New-Object System.Windows.Forms.Panel
    $progBg1.Location = New-Object System.Drawing.Point(0, 408); $progBg1.Size = New-Object System.Drawing.Size(872, 8); $progBg1.BackColor = $bgInput
    $tabPanel1.Controls.Add($progBg1)

    $progFill1 = New-Object System.Windows.Forms.Panel
    $progFill1.Location = New-Object System.Drawing.Point(0, 0); $progFill1.Size = New-Object System.Drawing.Size(0, 8); $progFill1.BackColor = $accent
    $progBg1.Controls.Add($progFill1)

    $txtOut1 = New-Object System.Windows.Forms.TextBox
    $txtOut1.Multiline = $true; $txtOut1.ReadOnly = $true; $txtOut1.ScrollBars = "None"
    $txtOut1.BackColor = $bgConsole; $txtOut1.ForeColor = $fgText; $txtOut1.Font = $fontMono; $txtOut1.BorderStyle = "FixedSingle"
    $txtOut1.Location = New-Object System.Drawing.Point(0, 422); $txtOut1.Size = New-Object System.Drawing.Size(872, 88)
    $txtOut1.Text = "Carregando drivers do sistema..."
    $txtOut1.Add_TextChanged({
            $lines = $txtOut1.Lines.Count
            $txtOut1.ScrollBars = if ($lines -gt 4) { "Vertical" } else { "None" }
        })
    $tabPanel1.Controls.Add($txtOut1)

    $script:CustomPath1 = $null; $script:AllDrivers1 = @(); $script:CheckedMap1 = @{}
    $script:LastDest1 = $null; $script:LastInfo1 = $null

    $getTag1 = {
        switch ($cmbProfile1.SelectedIndex) {
            0 { return $autoTag }; 1 { return "win-11" }; 2 { return "win-10" }; 3 { return (ConvertTo-SafeFileName -Name $txtCustom1.Text) }
        }
    }
    $getFinalPath1 = {
        $folderName = "$(& $getTag1)_${safeBrand}_${safeModel}"
        if (-not [string]::IsNullOrWhiteSpace($script:CustomPath1)) { return (Join-Path -Path $script:CustomPath1 -ChildPath $folderName) }
        $drvList = @($drives)
        if ($cmbDrive1.SelectedIndex -ge 0 -and $drvList.Count -gt $cmbDrive1.SelectedIndex) {
            return "$($drvList[$cmbDrive1.SelectedIndex].DriveID)\Backup_Drivers\$folderName"
        }
        if ($drvList.Count -gt 0) {
            return "$($drvList[0].DriveID)\Backup_Drivers\$folderName"
        }
        return "$($env:SystemDrive)\Backup_Drivers\$folderName"
    }
    $updatePrev1 = { $lblFinalPath1.Text = "Destino final: $(& $getFinalPath1)" }
    $cmbProfile1.OnSelect({ $isC = ($cmbProfile1.SelectedIndex -eq 3); $txtCustom1.Visible = $isC; if ($isC) { $txtCustom1.Focus() }; & $updatePrev1 })
    $txtCustom1.Add_TextChanged({ & $updatePrev1 })
    $cmbDrive1.OnSelect({ $script:CustomPath1 = $null; & $updatePrev1 })
    $btnBrowse1.Add_Click({
            $fbd = New-Object System.Windows.Forms.FolderBrowserDialog
            $fbd.Description = "Selecione a pasta onde o backup de drivers ser$([char]0x00E1) salvo"
            if ($fbd.ShowDialog() -eq "OK") { $script:CustomPath1 = $fbd.SelectedPath; & $updatePrev1 }
        })
    & $updatePrev1

    $refreshList1 = {
        $chkList1.Items.Clear()
        $catFilter = $cmbCat1.SelectedItem.ToString()
        foreach ($d in $script:AllDrivers1) {
            if ($catFilter -eq "Todos" -or $d.Category -eq $catFilter) {
                $isChk = [bool]($script:CheckedMap1[$d.OriginalPath])
                $chkList1.Items.Add($d.DisplayLabel, $isChk) | Out-Null
            }
        }
        $selTotal = ($script:CheckedMap1.Values | Where-Object { $_ -eq $true }).Count
        $lblCount1.Text = "Selecionados: $selTotal"
    }

    $chkList1.Add_ItemCheck({
            param($s, $e)
            $label = $chkList1.Items[$e.Index].ToString()
            $drvObj = $script:AllDrivers1 | Where-Object { $_.DisplayLabel -eq $label } | Select-Object -First 1
            if ($drvObj) { $script:CheckedMap1[$drvObj.OriginalPath] = ($e.NewValue -eq [System.Windows.Forms.CheckState]::Checked) }
            $selTotal = ($script:CheckedMap1.Values | Where-Object { $_ -eq $true }).Count
            $lblCount1.Text = "Selecionados: $selTotal"
        })
    $cmbCat1.OnSelect({ & $refreshList1 })
    $btnMarkAll1.Add_Click({
            $catFilter = $cmbCat1.SelectedItem.ToString()
            foreach ($d in $script:AllDrivers1) { if ($catFilter -eq "Todos" -or $d.Category -eq $catFilter) { $script:CheckedMap1[$d.OriginalPath] = $true } }
            & $refreshList1
        })
    $btnUnmarkAll1.Add_Click({
            $catFilter = $cmbCat1.SelectedItem.ToString()
            foreach ($d in $script:AllDrivers1) { if ($catFilter -eq "Todos" -or $d.Category -eq $catFilter) { $script:CheckedMap1[$d.OriginalPath] = $false } }
            & $refreshList1
        })

    $btnOpen1.Add_Click({ if ($script:LastDest1 -and (Test-Path -LiteralPath $script:LastDest1)) { Start-Process "explorer.exe" "`"$($script:LastDest1)`"" } })
    $btnInfo1.Add_Click({ if ($script:LastInfo1 -and (Test-Path -LiteralPath $script:LastInfo1)) { Start-Process "notepad.exe" "`"$($script:LastInfo1)`"" } })

    $btnStart1.Add_Click({
            $selectedDrivers = $script:AllDrivers1 | Where-Object { $script:CheckedMap1[$_.OriginalPath] -eq $true }
            if (-not $selectedDrivers -or @($selectedDrivers).Count -eq 0) {
                $null = Show-ThemedMessageBox -Message "Marque pelo menos um driver para exportar." -Title "Aviso" -Buttons "OK" -Icon "Information" -Owner $form -IsDark $isDark; return
            }

            $destPath = & $getFinalPath1
            $rootDrive = [System.IO.Path]::GetPathRoot($destPath).TrimEnd('\')
            if ($chkWarn1.Checked -and ($rootDrive -ieq $sysDrive)) {
                $c = Show-ThemedMessageBox -Message "O destino '$destPath' est$([char]0x00E1) na unidade do sistema ($sysDrive\). Continuar mesmo assim?" -Title "Aviso Pr$([char]0x00E9)-Formata$([char]0x00E7)$([char]0x00E3)o" -Buttons "YesNo" -Icon "Warning" -Owner $form -IsDark $isDark
                if ($c -ne "Yes") { return }
            }

            if (Test-Path -LiteralPath $destPath) {
                $msgExist = "J$([char]0x00E1) existe um backup nesta pasta:`n$destPath`n`n[SIM] = Atualizar/Sobrescrever nesta pasta`n[N$([char]0x00C3)O] = Criar nova pasta numerada (ex.: _2)`n[CANCELAR] = Voltar"
                $ans = Show-ThemedMessageBox -Message $msgExist -Title "Pasta de Backup J$([char]0x00E1) Existe" -Buttons "YesNoCancel" -Icon "Question" -Owner $form -IsDark $isDark
                if ($ans -eq [System.Windows.Forms.DialogResult]::Cancel) { return }
                if ($ans -eq [System.Windows.Forms.DialogResult]::No) {
                    $baseDest = $destPath
                    $n = 2
                    while (Test-Path -LiteralPath "${baseDest}_${n}") { $n++ }
                    $destPath = "${baseDest}_${n}"
                }
            }

            try { if (-not (Test-Path -LiteralPath $destPath)) { New-Item -ItemType Directory -Path $destPath -Force | Out-Null } }
            catch { $null = Show-ThemedMessageBox -Message "Erro ao criar pasta: $($_.Exception.Message)" -Title "Erro" -Buttons "OK" -Icon "Error" -Owner $form -IsDark $isDark; return }

            $startTime = Get-Date
            $copied = 0
            $totalSel = @($selectedDrivers).Count
            $exportedNames = @()
            $usedNames = @{}

            $progFill1.Width = 0
            $btnStart1.Enabled = $false; $btnBrowse1.Enabled = $false; $btnOpen1.Visible = $false; $btnInfo1.Visible = $false
            $txtOut1.Text = "Exportando $totalSel pacote(s) de driver... Aguarde..."
            [System.Windows.Forms.Application]::DoEvents()

            foreach ($d in $selectedDrivers) {
                $srcFolder = Split-Path -Path $d.OriginalPath -Parent
                if (Test-Path -LiteralPath $srcFolder) {
                    $catSafe = ConvertTo-SafeFileName -Name $d.Category
                    $provSafe = ConvertTo-SafeFileName -Name $d.Provider
                    $infSafe = ConvertTo-SafeFileName -Name $d.InfBase
                    $baseFolder = "${catSafe}_${provSafe}_${infSafe}"
                    if ($baseFolder.Length -gt 65) { $baseFolder = $baseFolder.Substring(0, 65).TrimEnd('_') }

                    $finalPkgName = $baseFolder
                    $suffix = 2
                    while ($usedNames.ContainsKey($finalPkgName.ToLower())) {
                        $finalPkgName = "${baseFolder}_${suffix}"
                        $suffix++
                    }
                    $usedNames[$finalPkgName.ToLower()] = $true

                    $targetPkg = Join-Path -Path $destPath -ChildPath $finalPkgName
                    Copy-Item -LiteralPath $srcFolder -Destination $targetPkg -Recurse -Force -ErrorAction SilentlyContinue
                    $copied++
                    $exportedNames += "  - $($d.DisplayLabel)  ->  $finalPkgName"
                    $progFill1.Width = [int]($progBg1.Width * ($copied / [math]::Max($totalSel, 1)))
                    [System.Windows.Forms.Application]::DoEvents()
                }
            }

            $btnStart1.Enabled = $true; $btnBrowse1.Enabled = $true
            $duration = [math]::Round(((Get-Date) - $startTime).TotalSeconds, 1)
            $totalMB = 0
            try {
                $allFiles = @(Get-ChildItem -LiteralPath $destPath -Recurse -ErrorAction SilentlyContinue | Where-Object { -not $_.PSIsContainer })
                $totalBytes = if ($allFiles.Count -gt 0) { ($allFiles | Measure-Object -Property Length -Sum).Sum } else { 0 }
                $totalMB = [math]::Round(([double]$totalBytes / 1MB), 2)
            }
            catch {
                $totalMB = 0
            }

            $script:LastDest1 = $destPath
            $script:LastInfo1 = Join-Path -Path $destPath -ChildPath "info-backup.txt"

            $fullProfile1 = switch ($cmbProfile1.SelectedIndex) {
                0 { $sysMeta.OSCaption }
                1 { "Windows 11" }
                2 { "Windows 10" }
                3 { $txtCustom1.Text }
            }

            $logContent = @(
                "======================================================================"
                "  INFORMA$([char]0x00C7)$([char]0x00D5)ES DETALHADAS DO BACKUP DE DRIVERS"
                "======================================================================"
                "Ferramenta         : $($script:ToolName) v$($script:ToolVersion)"
                "Data e Hora        : $($startTime.ToString('dd/MM/yyyy HH:mm:ss'))"
                "Dura$([char]0x00E7)$([char]0x00E3)o            : $duration segundos"
                "Perfil Selecionado : $fullProfile1"
                ""
                "--- INFORMA$([char]0x00C7)$([char]0x00D5)ES DO SISTEMA E M$([char]0x00C1)QUINA ---"
                "Sistema Operacional: $($sysMeta.OSCaption)"
                "Build / Arquitetura: Build $($sysMeta.OSBuild) | $($sysMeta.Architecture)"
                "Marca              : $($sysMeta.Manufacturer)"
                "Modelo             : $($sysMeta.Model)"
                "N$([char]0x00FA)mero de S$([char]0x00E9)rie    : $($sysMeta.SerialNumber)"
                "Nome do Computador : $($sysMeta.Hostname)"
                ""
                "--- RESULTADO DO BACKUP ---"
                "Pasta de Destino   : $destPath"
                "Drivers Exportados : $copied pacote(s)"
                "Tamanho Total      : $totalMB MB"
                ""
                "--- LISTA DE DRIVERS EXPORTADOS ---"
            ) + $exportedNames

            try { [System.IO.File]::WriteAllLines($script:LastInfo1, $logContent, (New-Object System.Text.UTF8Encoding($true))); $btnInfo1.Visible = $true } catch {}
            $btnOpen1.Visible = $true
            $txtOut1.Text = "BACKUP CONCLU$([char]0x00CD)DO! $copied pacote(s) ($totalMB MB) em ${duration}s.`r`nDestino: $destPath"

            if ($chkOpen1.Checked -and (Test-Path -LiteralPath $destPath)) {
                Start-Process "explorer.exe" "`"$destPath`""
            }
        })

    # ==========================================================================
    # ABA 1 (DRIVERS) - SUB-ABA 2: RESTAURAR DRIVERS (VALIDADO POR info-backup.txt)
    # ==========================================================================
    $pnlTop2 = New-Object System.Windows.Forms.Panel
    $pnlTop2.Location = New-Object System.Drawing.Point(0, 0)
    $pnlTop2.Size = New-Object System.Drawing.Size(872, 102)
    $pnlTop2.BackColor = $bgCard
    & $addCardBorder $pnlTop2
    $tabPanel2.Controls.Add($pnlTop2)

    $lblSrc2 = New-Object System.Windows.Forms.Label
    $lblSrc2.Text = "1. Selecionar Pasta de Backup (gerada pelo $($script:ToolName))"
    $lblSrc2.Font = $fontSec; $lblSrc2.ForeColor = $fgText
    $lblSrc2.Location = New-Object System.Drawing.Point(14, 10); $lblSrc2.AutoSize = $true
    $pnlTop2.Controls.Add($lblSrc2)

    $txtSrc2 = New-Object System.Windows.Forms.TextBox
    $txtSrc2.BackColor = $bgInput; $txtSrc2.ForeColor = $fgText; $txtSrc2.BorderStyle = "FixedSingle"
    $txtSrc2.ReadOnly = $true
    $txtSrc2.Location = New-Object System.Drawing.Point(14, 36); $txtSrc2.Size = New-Object System.Drawing.Size(696, 26)
    $pnlTop2.Controls.Add($txtSrc2)

    $btnBrowse2 = New-Object System.Windows.Forms.Button
    $btnBrowse2.Text = "Procurar Pasta..."; $btnBrowse2.BackColor = $bgInput; $btnBrowse2.ForeColor = $fgText
    $btnBrowse2.FlatStyle = "Flat"; $btnBrowse2.FlatAppearance.BorderColor = $borderCol
    $btnBrowse2.Location = New-Object System.Drawing.Point(718, 35); $btnBrowse2.Size = New-Object System.Drawing.Size(140, 28)
    $pnlTop2.Controls.Add($btnBrowse2)

    $lblCat2 = New-Object System.Windows.Forms.Label
    $lblCat2.Text = "Categoria:"; $lblCat2.ForeColor = $fgMuted; $lblCat2.Location = New-Object System.Drawing.Point(14, 72); $lblCat2.AutoSize = $true
    $pnlTop2.Controls.Add($lblCat2)

    $cmbCat2 = New-StyledComboBox -X 94 -Y 68 -Width 148 -Height 26 -BgInput $bgInput -FgText $fgText -BorderColor $borderCol -Accent $accent
    $cmbCat2.AddItems(@("Todos", "V$([char]0x00ED)deo", "Rede", "$([char]0x00C1)udio", "Bluetooth", "Outros"))
    $cmbCat2.SetIndex(0)
    $pnlTop2.Controls.Add($cmbCat2.Control)

    $btnMarkAll2 = New-Object System.Windows.Forms.Button
    $btnMarkAll2.Text = "Marcar Todos"; $btnMarkAll2.BackColor = $bgInput; $btnMarkAll2.ForeColor = $fgText
    $btnMarkAll2.FlatStyle = "Flat"; $btnMarkAll2.FlatAppearance.BorderColor = $borderCol
    $btnMarkAll2.Location = New-Object System.Drawing.Point(254, 67); $btnMarkAll2.Size = New-Object System.Drawing.Size(112, 28)
    $pnlTop2.Controls.Add($btnMarkAll2)

    $btnUnmarkAll2 = New-Object System.Windows.Forms.Button
    $btnUnmarkAll2.Text = "Desmarcar Todos"; $btnUnmarkAll2.BackColor = $bgInput; $btnUnmarkAll2.ForeColor = $fgText
    $btnUnmarkAll2.FlatStyle = "Flat"; $btnUnmarkAll2.FlatAppearance.BorderColor = $borderCol
    $btnUnmarkAll2.Location = New-Object System.Drawing.Point(374, 67); $btnUnmarkAll2.Size = New-Object System.Drawing.Size(142, 28)
    $pnlTop2.Controls.Add($btnUnmarkAll2)

    $lblCount2 = New-Object System.Windows.Forms.Label
    $lblCount2.Text = "Selecionados: 0"; $lblCount2.ForeColor = $accentOk; $lblCount2.Font = $fontSec
    $lblCount2.Location = New-Object System.Drawing.Point(528, 72); $lblCount2.AutoSize = $true
    $pnlTop2.Controls.Add($lblCount2)

    $chkList2 = New-Object System.Windows.Forms.CheckedListBox
    $chkList2.Location = New-Object System.Drawing.Point(0, 110)
    $chkList2.Size = New-Object System.Drawing.Size(872, 220)
    $chkList2.BackColor = $bgConsole; $chkList2.ForeColor = $fgText
    $chkList2.BorderStyle = "FixedSingle"; $chkList2.CheckOnClick = $true
    $tabPanel2.Controls.Add($chkList2)

    $btnRestoreAll = New-Object System.Windows.Forms.Button
    $btnRestoreAll.Text = "Restaurar Tudo"; $btnRestoreAll.BackColor = $accent; $btnRestoreAll.ForeColor = [System.Drawing.Color]::White
    $btnRestoreAll.Font = $fontSec; $btnRestoreAll.FlatStyle = "Flat"; $btnRestoreAll.FlatAppearance.BorderSize = 0
    $btnRestoreAll.Location = New-Object System.Drawing.Point(0, 340); $btnRestoreAll.Size = New-Object System.Drawing.Size(190, 36)
    $btnRestoreAll.Enabled = $false
    $tabPanel2.Controls.Add($btnRestoreAll)

    $btnRestoreSel = New-Object System.Windows.Forms.Button
    $btnRestoreSel.Text = "Restaurar Selecionados"; $btnRestoreSel.BackColor = $bgInput; $btnRestoreSel.ForeColor = $fgText
    $btnRestoreSel.Font = $fontSec; $btnRestoreSel.FlatStyle = "Flat"; $btnRestoreSel.FlatAppearance.BorderColor = $borderCol
    $btnRestoreSel.Location = New-Object System.Drawing.Point(202, 340); $btnRestoreSel.Size = New-Object System.Drawing.Size(210, 36)
    $btnRestoreSel.Enabled = $false
    $tabPanel2.Controls.Add($btnRestoreSel)

    $chkRestorePt2 = New-Object System.Windows.Forms.CheckBox
    $chkRestorePt2.Text = "Criar ponto de restaura$([char]0x00E7)$([char]0x00E3)o"
    $chkRestorePt2.ForeColor = $fgText; $chkRestorePt2.Checked = $true
    $chkRestorePt2.Location = New-Object System.Drawing.Point(428, 348); $chkRestorePt2.AutoSize = $true
    $tabPanel2.Controls.Add($chkRestorePt2)

    $btnExportLog2 = New-Object System.Windows.Forms.Button
    $btnExportLog2.Text = "Exportar Log"; $btnExportLog2.BackColor = $bgInput; $btnExportLog2.ForeColor = $fgText
    $btnExportLog2.Font = $fontSec; $btnExportLog2.FlatStyle = "Flat"; $btnExportLog2.FlatAppearance.BorderColor = $borderCol
    $btnExportLog2.Location = New-Object System.Drawing.Point(732, 340); $btnExportLog2.Size = New-Object System.Drawing.Size(140, 36)
    $btnExportLog2.Visible = $false
    $tabPanel2.Controls.Add($btnExportLog2)
    $script:LastRestoreReport2 = ""

    $progBg2 = New-Object System.Windows.Forms.Panel
    $progBg2.Location = New-Object System.Drawing.Point(0, 384); $progBg2.Size = New-Object System.Drawing.Size(872, 8); $progBg2.BackColor = $bgInput
    $tabPanel2.Controls.Add($progBg2)

    $progFill2 = New-Object System.Windows.Forms.Panel
    $progFill2.Location = New-Object System.Drawing.Point(0, 0); $progFill2.Size = New-Object System.Drawing.Size(0, 8); $progFill2.BackColor = $accent
    $progBg2.Controls.Add($progFill2)

    $txtOut2 = New-Object System.Windows.Forms.TextBox
    $txtOut2.Multiline = $true; $txtOut2.ReadOnly = $true; $txtOut2.ScrollBars = "None"
    $txtOut2.BackColor = $bgConsole; $txtOut2.ForeColor = $fgText; $txtOut2.Font = $fontMono; $txtOut2.BorderStyle = "FixedSingle"
    $txtOut2.Location = New-Object System.Drawing.Point(0, 398); $txtOut2.Size = New-Object System.Drawing.Size(872, 112)
    $txtOut2.Text = "Selecione uma pasta de backup v$([char]0x00E1)lida (com info-backup.txt) para restaurar."
    $txtOut2.Add_TextChanged({
            $lines = $txtOut2.Lines.Count
            $txtOut2.ScrollBars = if ($lines -gt 5) { "Vertical" } else { "None" }
        })
    $tabPanel2.Controls.Add($txtOut2)

    $script:RestoreDrivers2 = @(); $script:CheckedMap2 = @{}
    $updateSelectionUi2 = {
        $selTotal = @($script:CheckedMap2.Values | Where-Object { $_ -eq $true }).Count
        $lblCount2.Text = "Selecionados: $selTotal"
        $hasLoaded = (@($script:RestoreDrivers2).Count -gt 0)
        $btnRestoreAll.Enabled = $hasLoaded
        $btnRestoreSel.Enabled = ($hasLoaded -and $selTotal -gt 0)
        if ($btnRestoreSel.Enabled) {
            $btnRestoreSel.BackColor = $accent
            $btnRestoreSel.ForeColor = [System.Drawing.Color]::White
            $btnRestoreSel.FlatAppearance.BorderSize = 0
        }
        else {
            $btnRestoreSel.BackColor = $bgInput
            $btnRestoreSel.ForeColor = $fgMuted
            $btnRestoreSel.FlatAppearance.BorderSize = 1
            $btnRestoreSel.FlatAppearance.BorderColor = $borderCol
        }
    }

    $refreshList2 = {
        $chkList2.Items.Clear()
        $catFilter = $cmbCat2.SelectedItem.ToString()
        foreach ($d in @($script:RestoreDrivers2)) {
            if ($catFilter -eq "Todos" -or $d.Category -eq $catFilter) {
                $isChk = [bool]($script:CheckedMap2[$d.FullPath])
                $chkList2.Items.Add($d.DisplayLabel, $isChk) | Out-Null
            }
        }
        & $updateSelectionUi2
    }

    $chkList2.Add_ItemCheck({
            param($s, $e)
            $label = $chkList2.Items[$e.Index].ToString()
            $drvObj = @($script:RestoreDrivers2) | Where-Object { $_.DisplayLabel -eq $label } | Select-Object -First 1
            if ($drvObj) { $script:CheckedMap2[$drvObj.FullPath] = ($e.NewValue -eq [System.Windows.Forms.CheckState]::Checked) }
            & $updateSelectionUi2
        })
    $cmbCat2.OnSelect({ & $refreshList2 })
    $btnMarkAll2.Add_Click({
            $catFilter = $cmbCat2.SelectedItem.ToString()
            foreach ($d in @($script:RestoreDrivers2)) { if ($catFilter -eq "Todos" -or $d.Category -eq $catFilter) { $script:CheckedMap2[$d.FullPath] = $true } }
            & $refreshList2
        })
    $btnUnmarkAll2.Add_Click({
            $catFilter = $cmbCat2.SelectedItem.ToString()
            foreach ($d in @($script:RestoreDrivers2)) { if ($catFilter -eq "Todos" -or $d.Category -eq $catFilter) { $script:CheckedMap2[$d.FullPath] = $false } }
            & $refreshList2
        })

    $btnBrowse2.Add_Click({
            $fbd = New-Object System.Windows.Forms.FolderBrowserDialog
            $fbd.Description = "Selecione a pasta de backup criada pelo $($script:ToolName)"
            if ($fbd.ShowDialog() -eq "OK") {
                $res = Get-BackupDriversFromFolder -FolderPath $fbd.SelectedPath
                if (-not $res.Valid) {
                    $null = Show-ThemedMessageBox -Message $res.Reason -Title "Backup Inv$([char]0x00E1)lido" -Buttons "OK" -Icon "Warning" -Owner $form -IsDark $isDark
                    return
                }

                $bkpBrand = "$($res.Brand)".Trim()
                $bkpModel = "$($res.Model)".Trim()
                $curBrand = "$($sysMeta.Manufacturer)".Trim()
                $curModel = "$($sysMeta.Model)".Trim()
                $hwWarnAccepted = $false

                if ((-not [string]::IsNullOrWhiteSpace($bkpBrand) -or -not [string]::IsNullOrWhiteSpace($bkpModel)) -and
                    ((-not [string]::Equals($bkpBrand, $curBrand, [System.StringComparison]::OrdinalIgnoreCase)) -or
                     (-not [string]::Equals($bkpModel, $curModel, [System.StringComparison]::OrdinalIgnoreCase)))) {

                    $bkpLabel = "$bkpBrand $bkpModel".Trim()
                    $curLabel = "$curBrand $curModel".Trim()
                    $bullet = [char]0x2022
                    $msgHwDiff = "Este backup foi feito em outro equipamento:`n`n" +
                                 "  $bullet Backup : $bkpLabel`n" +
                                 "  $bullet Atual  : $curLabel`n`n" +
                                 "Drivers incompat$([char]0x00ED)veis podem causar erros no sistema.`n" +
                                 "Deseja carregar assim mesmo?"

                    $ansHw = Show-ThemedMessageBox -Message $msgHwDiff -Title "Hardware Diferente" -Buttons "YesNo" -Icon "Warning" -Owner $form -IsDark $isDark
                    if ($ansHw -ne [System.Windows.Forms.DialogResult]::Yes) {
                        $txtSrc2.Text = ""
                        $script:RestoreDrivers2 = @()
                        $script:CheckedMap2 = @{}
                        $btnExportLog2.Visible = $false
                        $script:LastRestoreReport2 = ""
                        $progFill2.Width = 0
                        & $refreshList2
                        $txtOut2.Text = "Carregamento cancelado: o backup selecionado pertence a outro equipamento ($bkpLabel)."
                        return
                    }
                    $hwWarnAccepted = $true
                }

                $txtSrc2.Text = $res.ResolvedFolder
                $script:RestoreDrivers2 = @($res.Drivers)
                $script:CheckedMap2 = @{}
                & $refreshList2
                if ($hwWarnAccepted) {
                    $txtOut2.Text = "Backup carregado com aviso de hardware diferente ($(@($script:RestoreDrivers2).Count) pacote(s) em $($res.ResolvedFolder))."
                }
                else {
                    $txtOut2.Text = "Backup validado! $(@($script:RestoreDrivers2).Count) pacote(s) encontrado(s) em $($res.ResolvedFolder)."
                }
            }
        })

    $timer2 = New-Object System.Windows.Forms.Timer; $timer2.Interval = 250
    $script:BgRestorePS2 = $null; $script:BgRestoreAsync2 = $null; $script:BgRestoreRS2 = $null

    $startRestore = {
        param([string]$Mode, [string[]]$InfPaths)
        $targetPaths = @($InfPaths)
        if ($Mode -eq "ALL") {
            $targetPaths = @(@($script:RestoreDrivers2) | ForEach-Object { $_.FullPath })
        }
        if ($targetPaths.Count -eq 0) {
            $null = Show-ThemedMessageBox -Message "Nenhum pacote de driver dispon$([char]0x00ED)vel para restaura$([char]0x00E7)$([char]0x00E3)o." -Title "Aviso" -Buttons "OK" -Icon "Information" -Owner $form -IsDark $isDark
            return
        }

        $c = Show-ThemedMessageBox -Message "Confirma a instala$([char]0x00E7)$([char]0x00E3)o de $($targetPaths.Count) pacote(s) de driver no sistema atual?" -Title "Confirmar Restaura$([char]0x00E7)$([char]0x00E3)o" -Buttons "YesNo" -Icon "Question" -Owner $form -IsDark $isDark
        if ($c -ne "Yes") { return }

        $btnRestoreAll.Enabled = $false; $btnRestoreSel.Enabled = $false; $btnBrowse2.Enabled = $false; $chkRestorePt2.Enabled = $false
        $btnExportLog2.Visible = $false
        $script:LastRestoreReport2 = ""
        $progFill2.Width = 20

        if ($chkRestorePt2.Checked) {
            $txtOut2.Text = "Criando ponto de restaura$([char]0x00E7)$([char]0x00E3)o antes de restaurar os drivers... Aguarde..."
            [System.Windows.Forms.Application]::DoEvents()
            $rpRes2 = New-SystemRestorePointSafe -Description "CLI-Master-Win-Restaurar-Drivers"
            $txtOut2.Text = "$($rpRes2.Message)`r`nRestaurando $($targetPaths.Count) pacote(s) de driver via pnputil.exe... Aguarde..."
            [System.Windows.Forms.Application]::DoEvents()
        }
        else {
            $txtOut2.Text = "Restaurando $($targetPaths.Count) pacote(s) de driver via pnputil.exe... Aguarde..."
        }
        $syncLog2 = [System.Collections.ArrayList]::Synchronized((New-Object System.Collections.ArrayList))
        $syncRawLog2 = [System.Collections.ArrayList]::Synchronized((New-Object System.Collections.ArrayList))
        $syncHash2 = [hashtable]::Synchronized(@{
                Total      = $targetPaths.Count
                Done       = 0
                ActiveLine = ""
                LogLines   = $syncLog2
                RawLines   = $syncRawLog2
                OkCount    = 0
                SkipCount  = 0
                FailCount  = 0
                NeedReboot = $false
            })
        $script:RestoreSync2 = $syncHash2
        $progFill2.Width = 20

        $rs = [runspacefactory]::CreateRunspace()
        $rs.Open()
        $ps = [powershell]::Create()
        $ps.Runspace = $rs
        [void]$ps.AddScript({
                param([string[]]$Paths, $SyncData)
                $pnpExe = Join-Path $env:SystemRoot "System32\pnputil.exe"
                if (-not (Test-Path -LiteralPath $pnpExe)) { $pnpExe = "pnputil.exe" }
                $total = $Paths.Count
                $idx = 0
                foreach ($inf in $Paths) {
                    $idx++
                    $infName = [System.IO.Path]::GetFileName($inf)
                    $SyncData.ActiveLine = ">> [$idx/$total] Instalando: $infName... (aguarde)"
                    [void]$SyncData.RawLines.Add(">> [$idx/$total] Pacote: $infName")
                    [void]$SyncData.RawLines.Add("   Caminho: $inf")
                    try {
                        $outLines = & $pnpExe /add-driver "$inf" /install 2>&1
                        $code = $LASTEXITCODE
                        foreach ($line in $outLines) {
                            $txtLine = "$line".Trim()
                            if ($txtLine -ne "") {
                                [void]$SyncData.RawLines.Add("   $txtLine")
                            }
                        }
                        [void]$SyncData.RawLines.Add("   ExitCode: $code")
                        $SyncData.ActiveLine = ""
                        if ($code -eq 0) {
                            $SyncData.OkCount = [int]$SyncData.OkCount + 1
                            [void]$SyncData.LogLines.Add("[$idx/$total] $infName -> Instalado com sucesso")
                        }
                        elseif ($code -eq 259) {
                            $SyncData.SkipCount = [int]$SyncData.SkipCount + 1
                            [void]$SyncData.LogLines.Add("[$idx/$total] $infName -> J$([char]0x00E1) estava atualizado")
                        }
                        elseif ($code -eq 3010) {
                            $SyncData.OkCount = [int]$SyncData.OkCount + 1
                            $SyncData.NeedReboot = $true
                            [void]$SyncData.LogLines.Add("[$idx/$total] $infName -> Instalado (reinicializa$([char]0x00E7)$([char]0x00E3)o necess$([char]0x00E1)ria)")
                        }
                        else {
                            $SyncData.FailCount = [int]$SyncData.FailCount + 1
                            [void]$SyncData.LogLines.Add("[$idx/$total] $infName -> Falha na instala$([char]0x00E7)$([char]0x00E3)o")
                        }
                    }
                    catch {
                        $SyncData.ActiveLine = ""
                        $SyncData.FailCount = [int]$SyncData.FailCount + 1
                        [void]$SyncData.RawLines.Add("   Erro: $($_.Exception.Message)")
                        [void]$SyncData.LogLines.Add("[$idx/$total] $infName -> Falha na instala$([char]0x00E7)$([char]0x00E3)o")
                    }
                    [void]$SyncData.RawLines.Add("")
                    $SyncData.Done = $idx
                }
            }).AddArgument($targetPaths).AddArgument($syncHash2)

        $script:BgRestoreRS2 = $rs
        $script:BgRestorePS2 = $ps
        $script:BgRestoreAsync2 = $ps.BeginInvoke()
        $timer2.Start()
    }

    $btnRestoreAll.Add_Click({ & $startRestore -Mode "ALL" -InfPaths @() })
    $btnRestoreSel.Add_Click({
            $sel = @(@($script:RestoreDrivers2) | Where-Object { $script:CheckedMap2[$_.FullPath] -eq $true } | ForEach-Object { $_.FullPath })
            if ($sel.Count -eq 0) {
                $null = Show-ThemedMessageBox -Message "Marque pelo menos um driver para restaurar." -Title "Aviso" -Buttons "OK" -Icon "Information" -Owner $form -IsDark $isDark; return
            }
            & $startRestore -Mode "SEL" -InfPaths $sel
        })

    $timer2.Add_Tick({
            if ($script:RestoreSync2) {
                $total = [Math]::Max(1, [int]$script:RestoreSync2.Total)
                $done = [int]$script:RestoreSync2.Done
                $pct = [Math]::Min(1.0, ([double]$done / [double]$total))
                $targetW = [int]([Math]::Max(20, ($progBg2.Width * $pct)))
                if ($progFill2.Width -lt $targetW) { $progFill2.Width = $targetW }

                $linesCopy = @($script:RestoreSync2.LogLines.ToArray())
                if (-not [string]::IsNullOrWhiteSpace($script:RestoreSync2.ActiveLine)) {
                    $linesCopy += $script:RestoreSync2.ActiveLine
                }
                if ($linesCopy.Count -gt 0) {
                    $newTxt = ($linesCopy -join "`r`n").TrimEnd()
                    if ($txtOut2.Text -ne $newTxt) {
                        $txtOut2.Text = $newTxt
                        $txtOut2.SelectionStart = $txtOut2.Text.Length
                        $txtOut2.ScrollToCaret()
                    }
                }
            }

            if ($script:BgRestoreAsync2 -and $script:BgRestoreAsync2.IsCompleted) {
                $timer2.Stop()
                try { $null = $script:BgRestorePS2.EndInvoke($script:BgRestoreAsync2) } catch {}
                try { if ($script:BgRestorePS2) { $script:BgRestorePS2.Dispose() } } catch {}
                try { if ($script:BgRestoreRS2) { $script:BgRestoreRS2.Close(); $script:BgRestoreRS2.Dispose() } } catch {}
                $script:BgRestoreAsync2 = $null

                $progFill2.Width = $progBg2.Width
                $btnBrowse2.Enabled = $true
                $chkRestorePt2.Enabled = $true
                & $updateSelectionUi2

                $syncDone2 = $script:RestoreSync2
                $script:RestoreSync2 = $null

                if ($syncDone2) {
                    $finalLines = @($syncDone2.LogLines.ToArray())
                    $okCnt = [int]$syncDone2.OkCount
                    $skipCnt = [int]$syncDone2.SkipCount
                    $failCnt = [int]$syncDone2.FailCount
                    $needReb2 = [bool]$syncDone2.NeedReboot
                    $totalOk2 = $okCnt + $skipCnt
                    $header = if ($skipCnt -gt 0) {
                        "Restaura$([char]0x00E7)$([char]0x00E3)o conclu$([char]0x00ED)da (Instalados: $okCnt | J$([char]0x00E1) atualizados: $skipCnt | Falhas: $failCnt)."
                    }
                    else {
                        "Restaura$([char]0x00E7)$([char]0x00E3)o conclu$([char]0x00ED)da (Restaurados: $totalOk2 | Falhas: $failCnt)."
                    }
                    $body = ($finalLines -join "`r`n").Trim()
                    $txtOut2.Text = if ($body) { "$header`r`n`r`n$body" } else { $header }
                    $txtOut2.SelectionStart = $txtOut2.Text.Length
                    $txtOut2.ScrollToCaret()

                    $rawText2 = (@($syncDone2.RawLines.ToArray()) -join "`r`n").Trim()
                    $rebText2 = if ($needReb2) { "Sim (reinicializacao necessaria)" } else { "Recomendada apos restauracao" }
                    $rep2Lines = @(
                        "======================================================================"
                        "  $($script:ToolName) v$($script:ToolVersion) - LOG DE RESTAURACAO DE DRIVERS"
                        "======================================================================"
                        "Data/Hora       : $(Get-Date -Format 'dd/MM/yyyy HH:mm:ss')"
                        "Computador      : $($sysMeta.Hostname) ($($sysMeta.Manufacturer) $($sysMeta.Model))"
                        "Sistema         : $($sysMeta.OSCaption) (Build $($sysMeta.OSBuild) | $($sysMeta.Architecture))"
                        "Pasta de Origem : $($txtSrc2.Text)"
                        "Resumo          : Instalados: $okCnt | Ja atualizados: $skipCnt | Falhas: $failCnt"
                        "Reinicializacao : $rebText2"
                        ""
                        "--- RESUMO POR PACOTE ---"
                        $body
                        ""
                        "--- LOG BRUTO (PNPUTIL) ---"
                        $rawText2
                    )
                    $script:LastRestoreReport2 = ($rep2Lines -join "`r`n")
                    $btnExportLog2.Visible = $true

                    $okCnt = $totalOk2

                    $dlgRes2 = New-Object System.Windows.Forms.Form
                    $dlgRes2.Text = "$($script:ToolName) - Resumo da Restaura$([char]0x00E7)$([char]0x00E3)o"
                    $dlgRes2.Size = New-Object System.Drawing.Size(520, 315)
                    $dlgRes2.StartPosition = "Manual"
                    $dlgRes2.Location = New-Object System.Drawing.Point(($form.Location.X + [int](($form.Width - 520) / 2)), ($form.Location.Y + [int](($form.Height - 315) / 2)))
                    $dlgRes2.FormBorderStyle = "FixedDialog"
                    $dlgRes2.MaximizeBox = $false; $dlgRes2.MinimizeBox = $false
                    $dlgRes2.BackColor = $bgMain; $dlgRes2.ForeColor = $fgText; $dlgRes2.Font = $fontNorm

                    $dlgRes2.Add_HandleCreated({
                            if ($isDark) {
                                try { $val = 1; [Win32Helper]::DwmSetWindowAttribute($dlgRes2.Handle, [Win32Helper]::DWMWA_USE_IMMERSIVE_DARK_MODE, [ref]$val, 4) | Out-Null } catch {}
                            }
                        })
                    $dlgRes2.Add_Paint({
                            param($src, $e)
                            $pen = New-Object System.Drawing.Pen($borderCol, 1)
                            $e.Graphics.DrawRectangle($pen, 0, 0, ($src.ClientSize.Width - 1), ($src.ClientSize.Height - 1))
                            $pen.Dispose()
                        })

                    $pnlBox2 = New-Object System.Windows.Forms.Panel
                    $pnlBox2.Location = New-Object System.Drawing.Point(16, 14)
                    $pnlBox2.Size = New-Object System.Drawing.Size(472, 205)
                    $pnlBox2.BackColor = $bgCard
                    $dlgRes2.Controls.Add($pnlBox2)

                    $lblHead2 = New-Object System.Windows.Forms.Label
                    $lblHead2.Font = $fontTitle
                    $lblHead2.Location = New-Object System.Drawing.Point(14, 12)
                    $lblHead2.Size = New-Object System.Drawing.Size(444, 32)
                    if ($failCnt -eq 0) {
                        $lblHead2.Text = "Restaura$([char]0x00E7)$([char]0x00E3)o Conclu$([char]0x00ED)da com Sucesso!"
                        $lblHead2.ForeColor = $accentOk
                    }
                    else {
                        $lblHead2.Text = "Restaura$([char]0x00E7)$([char]0x00E3)o Finalizada com Pend$([char]0x00EA)ncia(s)"
                        $lblHead2.ForeColor = $accentWarn
                    }
                    $pnlBox2.Controls.Add($lblHead2)

                    $lblCounts2 = New-Object System.Windows.Forms.Label
                    $lblCounts2.Font = $fontSec; $lblCounts2.ForeColor = $fgText
                    $lblCounts2.Location = New-Object System.Drawing.Point(14, 50)
                    $lblCounts2.Size = New-Object System.Drawing.Size(444, 22)
                    $lblCounts2.Text = "Restaurados: $okCnt   |   Falhas: $failCnt"
                    $pnlBox2.Controls.Add($lblCounts2)

                    $advLines2 = @()
                    if ($failCnt -gt 0 -and $needReb2) {
                        $advLines2 += "Alguns pacotes n$([char]0x00E3)o puderam ser restaurados. Consulte o log na parte inferior da aba para ver os detalhes."
                        $advLines2 += ""
                        $advLines2 += "Recomenda$([char]0x00E7)$([char]0x00E3)o: Reinicie o computador para concluir os drivers j$([char]0x00E1) aplicados e verifique as pend$([char]0x00EA)ncias ao voltar."
                    }
                    elseif ($failCnt -gt 0) {
                        $advLines2 += "Alguns pacotes n$([char]0x00E3)o puderam ser restaurados. Consulte o log na parte inferior da aba para ver os detalhes."
                        $advLines2 += ""
                        $advLines2 += "Recomenda$([char]0x00E7)$([char]0x00E3)o: Reinicie o sistema antes de tentar novamente."
                    }
                    elseif ($needReb2) {
                        $advLines2 += "Todos os drivers selecionados foram restaurados com sucesso."
                        $advLines2 += ""
                        $advLines2 += "Recomenda$([char]0x00E7)$([char]0x00E3)o: Reinicie o computador para finalizar a ativa$([char]0x00E7)$([char]0x00E3)o dos drivers."
                    }
                    else {
                        $advLines2 += "Todos os drivers selecionados foram restaurados com sucesso."
                        $advLines2 += ""
                        $advLines2 += "Recomenda$([char]0x00E7)$([char]0x00E3)o: Reinicie o computador para garantir que todos os drivers sejam carregados corretamente."
                    }

                    $lblAdv2 = New-Object System.Windows.Forms.Label
                    $lblAdv2.Font = $fontNorm; $lblAdv2.ForeColor = $fgMuted
                    $lblAdv2.Location = New-Object System.Drawing.Point(14, 78)
                    $lblAdv2.Size = New-Object System.Drawing.Size(444, 115)
                    $lblAdv2.Text = ($advLines2 -join "`r`n")
                    $pnlBox2.Controls.Add($lblAdv2)

                    $btnOkRes2 = New-Object System.Windows.Forms.Button
                    $btnOkRes2.Text = "Entendi"; $btnOkRes2.BackColor = $accent; $btnOkRes2.ForeColor = [System.Drawing.Color]::White
                    $btnOkRes2.Font = $fontSec; $btnOkRes2.FlatStyle = "Flat"; $btnOkRes2.FlatAppearance.BorderSize = 0
                    $btnOkRes2.Location = New-Object System.Drawing.Point(368, 230); $btnOkRes2.Size = New-Object System.Drawing.Size(120, 34)
                    $btnOkRes2.Add_Click({ $dlgRes2.Close() })
                    $dlgRes2.Controls.Add($btnOkRes2)

                    [void]$dlgRes2.ShowDialog($form)
                    $dlgRes2.Dispose()
                }
                else {
                    $txtOut2.Text = "Restaura$([char]0x00E7)$([char]0x00E3)o conclu$([char]0x00ED)da, mas n$([char]0x00E3)o foi poss$([char]0x00ED)vel capturar a sa$([char]0x00ED)da do pnputil."
                }
            }
        })

    $btnExportLog2.Add_Click({
            if ([string]::IsNullOrWhiteSpace($script:LastRestoreReport2)) { return }
            $sfd = New-Object System.Windows.Forms.SaveFileDialog
            $sfd.Filter = "Texto (*.txt)|*.txt"
            $sfd.FileName = "Log-Restauracao-Drivers-$($env:COMPUTERNAME).txt"
            if ($sfd.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
                $utf8Bom = New-Object System.Text.UTF8Encoding($true)
                [System.IO.File]::WriteAllText($sfd.FileName, $script:LastRestoreReport2, $utf8Bom)
                $null = Show-ThemedMessageBox -Message "Log de restaura$([char]0x00E7)$([char]0x00E3)o exportado com sucesso!`r`n`r`n$($sfd.FileName)" -Title "Exportar Log" -Buttons "OK" -Icon "Information" -Owner $form -IsDark $isDark
            }
        })

    # ==========================================================================
    # ABA 1 (DRIVERS) - SUB-ABA 3: DRIVERS ONLINE (WINDOWS UPDATE CONTROLADO)
    # ==========================================================================
    $pnlOfflineOn = New-Object System.Windows.Forms.Panel
    $pnlOfflineOn.Location = New-Object System.Drawing.Point(0, 0)
    $pnlOfflineOn.Size = New-Object System.Drawing.Size(872, 514)
    $pnlOfflineOn.BackColor = $bgCard
    $pnlOfflineOn.Visible = $false
    & $addCardBorder $pnlOfflineOn
    $tabPanelOnline.Controls.Add($pnlOfflineOn)

    $lblOffTitleOn = New-Object System.Windows.Forms.Label
    $lblOffTitleOn.Text = "Sem Conex$([char]0x00E3)o com a Internet"
    $lblOffTitleOn.Font = $fontTitle; $lblOffTitleOn.ForeColor = $accentWarn
    $lblOffTitleOn.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
    $lblOffTitleOn.Location = New-Object System.Drawing.Point(40, 145); $lblOffTitleOn.Size = New-Object System.Drawing.Size(792, 34)
    $pnlOfflineOn.Controls.Add($lblOffTitleOn)

    $lblOffDescOn = New-Object System.Windows.Forms.Label
    $lblOffDescOn.Text = "N$([char]0x00E3)o foi poss$([char]0x00ED)vel conectar aos servidores da Microsoft.`r`n`r`nConecte-se a uma rede com acesso $([char]0x00E0) internet (cabo Ethernet ou Wi-Fi) para buscar drivers online.`r`nCaso voc$([char]0x00EA) j$([char]0x00E1) tenha um backup salvo anteriormente, utilize a sub-aba 'Restaurar' para instalar o driver de rede primeiro."
    $lblOffDescOn.Font = $fontNorm; $lblOffDescOn.ForeColor = $fgText
    $lblOffDescOn.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
    $lblOffDescOn.Location = New-Object System.Drawing.Point(60, 190); $lblOffDescOn.Size = New-Object System.Drawing.Size(752, 95)
    $pnlOfflineOn.Controls.Add($lblOffDescOn)

    $btnRetryNetOn = New-Object System.Windows.Forms.Button
    $btnRetryNetOn.Text = "Verificar Novamente"; $btnRetryNetOn.BackColor = $accent; $btnRetryNetOn.ForeColor = [System.Drawing.Color]::White
    $btnRetryNetOn.Font = $fontSec; $btnRetryNetOn.FlatStyle = "Flat"; $btnRetryNetOn.FlatAppearance.BorderSize = 0
    $btnRetryNetOn.Location = New-Object System.Drawing.Point(336, 302); $btnRetryNetOn.Size = New-Object System.Drawing.Size(200, 38)
    $pnlOfflineOn.Controls.Add($btnRetryNetOn)

    $pnlMainOn = New-Object System.Windows.Forms.Panel
    $pnlMainOn.Location = New-Object System.Drawing.Point(0, 0)
    $pnlMainOn.Size = New-Object System.Drawing.Size(872, 514)
    $pnlMainOn.BackColor = $bgMain
    $tabPanelOnline.Controls.Add($pnlMainOn)

    $pnlTopOn = New-Object System.Windows.Forms.Panel
    $pnlTopOn.Location = New-Object System.Drawing.Point(0, 0)
    $pnlTopOn.Size = New-Object System.Drawing.Size(872, 102)
    $pnlTopOn.BackColor = $bgCard
    & $addCardBorder $pnlTopOn
    $pnlMainOn.Controls.Add($pnlTopOn)

    $lblTitleOn = New-Object System.Windows.Forms.Label
    $lblTitleOn.Text = "1. Buscar Drivers Oficiais Compat$([char]0x00ED)veis (Windows Update Controlado)"
    $lblTitleOn.Font = $fontSec; $lblTitleOn.ForeColor = $fgText
    $lblTitleOn.Location = New-Object System.Drawing.Point(14, 10); $lblTitleOn.AutoSize = $true
    $pnlTopOn.Controls.Add($lblTitleOn)

    $btnSearchOn = New-Object System.Windows.Forms.Button
    $btnSearchOn.Text = "Buscar Drivers Online"; $btnSearchOn.BackColor = $accent; $btnSearchOn.ForeColor = [System.Drawing.Color]::White
    $btnSearchOn.Font = $fontSec; $btnSearchOn.FlatStyle = "Flat"; $btnSearchOn.FlatAppearance.BorderSize = 0
    $btnSearchOn.Location = New-Object System.Drawing.Point(14, 34); $btnSearchOn.Size = New-Object System.Drawing.Size(210, 28)
    $pnlTopOn.Controls.Add($btnSearchOn)

    $lblShieldHintOn = New-Object System.Windows.Forms.Label
    $lblShieldHintOn.Text = "Blindagem ativa: bloqueia updates autom$([char]0x00E1)ticos e restaura o estado original ao final."
    $lblShieldHintOn.ForeColor = $fgMuted
    $lblShieldHintOn.Location = New-Object System.Drawing.Point(236, 40); $lblShieldHintOn.Size = New-Object System.Drawing.Size(622, 20)
    $pnlTopOn.Controls.Add($lblShieldHintOn)

    $lblCatOn = New-Object System.Windows.Forms.Label
    $lblCatOn.Text = "Categoria:"; $lblCatOn.ForeColor = $fgMuted; $lblCatOn.Location = New-Object System.Drawing.Point(14, 72); $lblCatOn.AutoSize = $true
    $pnlTopOn.Controls.Add($lblCatOn)

    $cmbCatOn = New-StyledComboBox -X 94 -Y 68 -Width 148 -Height 26 -BgInput $bgInput -FgText $fgText -BorderColor $borderCol -Accent $accent
    $cmbCatOn.AddItems(@("Todos", "V$([char]0x00ED)deo", "Rede", "$([char]0x00C1)udio", "Bluetooth", "Firmware / BIOS", "Outros"))
    $cmbCatOn.SetIndex(0)
    $pnlTopOn.Controls.Add($cmbCatOn.Control)

    $btnMarkAllOn = New-Object System.Windows.Forms.Button
    $btnMarkAllOn.Text = "Marcar Todos"; $btnMarkAllOn.BackColor = $bgInput; $btnMarkAllOn.ForeColor = $fgText
    $btnMarkAllOn.FlatStyle = "Flat"; $btnMarkAllOn.FlatAppearance.BorderColor = $borderCol
    $btnMarkAllOn.Location = New-Object System.Drawing.Point(254, 67); $btnMarkAllOn.Size = New-Object System.Drawing.Size(112, 28)
    $pnlTopOn.Controls.Add($btnMarkAllOn)

    $btnUnmarkAllOn = New-Object System.Windows.Forms.Button
    $btnUnmarkAllOn.Text = "Desmarcar Todos"; $btnUnmarkAllOn.BackColor = $bgInput; $btnUnmarkAllOn.ForeColor = $fgText
    $btnUnmarkAllOn.FlatStyle = "Flat"; $btnUnmarkAllOn.FlatAppearance.BorderColor = $borderCol
    $btnUnmarkAllOn.Location = New-Object System.Drawing.Point(374, 67); $btnUnmarkAllOn.Size = New-Object System.Drawing.Size(142, 28)
    $pnlTopOn.Controls.Add($btnUnmarkAllOn)

    $chkRestorePtOn = New-Object System.Windows.Forms.CheckBox
    $chkRestorePtOn.Text = "Criar ponto de restaura$([char]0x00E7)$([char]0x00E3)o"
    $chkRestorePtOn.ForeColor = $fgText; $chkRestorePtOn.Checked = $true
    $chkRestorePtOn.Location = New-Object System.Drawing.Point(526, 71); $chkRestorePtOn.AutoSize = $true
    $pnlTopOn.Controls.Add($chkRestorePtOn)

    $lblCountOn = New-Object System.Windows.Forms.Label
    $lblCountOn.Text = "Selecionados: 0"; $lblCountOn.ForeColor = $accentOk; $lblCountOn.Font = $fontSec
    $lblCountOn.Location = New-Object System.Drawing.Point(726, 72); $lblCountOn.AutoSize = $true
    $pnlTopOn.Controls.Add($lblCountOn)

    $chkListOn = New-Object System.Windows.Forms.CheckedListBox
    $chkListOn.Location = New-Object System.Drawing.Point(0, 110)
    $chkListOn.Size = New-Object System.Drawing.Size(872, 220)
    $chkListOn.BackColor = $bgConsole; $chkListOn.ForeColor = $fgText
    $chkListOn.BorderStyle = "FixedSingle"; $chkListOn.CheckOnClick = $true
    $pnlMainOn.Controls.Add($chkListOn)

    $lblLoadingOn = New-Object System.Windows.Forms.Label
    $lblLoadingOn.Text = "Consultando drivers oficiais nos servidores Microsoft... Aguarde (15-45s)..."
    $lblLoadingOn.Font = New-Object System.Drawing.Font("Segoe UI", 10.5, [System.Drawing.FontStyle]::Bold)
    $lblLoadingOn.ForeColor = $accent
    $lblLoadingOn.BackColor = $bgConsole
    $lblLoadingOn.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
    $lblLoadingOn.Location = New-Object System.Drawing.Point(10, 185)
    $lblLoadingOn.Size = New-Object System.Drawing.Size(852, 66)
    $lblLoadingOn.Visible = $false
    $pnlMainOn.Controls.Add($lblLoadingOn)
    $lblLoadingOn.BringToFront()

    $lblEmptyOn = New-Object System.Windows.Forms.Label
    $lblEmptyOn.Text = "Nenhum driver pendente encontrado para este hardware."
    $lblEmptyOn.Font = New-Object System.Drawing.Font("Segoe UI", 10.5, [System.Drawing.FontStyle]::Bold)
    $lblEmptyOn.ForeColor = $fgMuted
    $lblEmptyOn.BackColor = $bgConsole
    $lblEmptyOn.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
    $lblEmptyOn.Location = New-Object System.Drawing.Point(10, 185)
    $lblEmptyOn.Size = New-Object System.Drawing.Size(852, 66)
    $lblEmptyOn.Visible = $false
    $pnlMainOn.Controls.Add($lblEmptyOn)
    $lblEmptyOn.BringToFront()

    $btnInstallAllOn = New-Object System.Windows.Forms.Button
    $btnInstallAllOn.Text = "Instalar Todos"; $btnInstallAllOn.BackColor = $accent; $btnInstallAllOn.ForeColor = [System.Drawing.Color]::White
    $btnInstallAllOn.Font = $fontSec; $btnInstallAllOn.FlatStyle = "Flat"; $btnInstallAllOn.FlatAppearance.BorderSize = 0
    $btnInstallAllOn.Location = New-Object System.Drawing.Point(0, 340); $btnInstallAllOn.Size = New-Object System.Drawing.Size(165, 36)
    $btnInstallAllOn.Enabled = $false
    $pnlMainOn.Controls.Add($btnInstallAllOn)

    $btnInstallSelOn = New-Object System.Windows.Forms.Button
    $btnInstallSelOn.Text = "Instalar Selecionados"; $btnInstallSelOn.BackColor = $bgInput; $btnInstallSelOn.ForeColor = $fgMuted
    $btnInstallSelOn.Font = $fontSec; $btnInstallSelOn.FlatStyle = "Flat"; $btnInstallSelOn.FlatAppearance.BorderColor = $borderCol
    $btnInstallSelOn.Location = New-Object System.Drawing.Point(175, 340); $btnInstallSelOn.Size = New-Object System.Drawing.Size(205, 36)
    $btnInstallSelOn.Enabled = $false
    $pnlMainOn.Controls.Add($btnInstallSelOn)

    $btnExportListOn = New-Object System.Windows.Forms.Button
    $btnExportListOn.Text = "Exportar Lista"; $btnExportListOn.BackColor = $bgInput; $btnExportListOn.ForeColor = $fgMuted
    $btnExportListOn.Font = $fontSec; $btnExportListOn.FlatStyle = "Flat"; $btnExportListOn.FlatAppearance.BorderColor = $borderCol
    $btnExportListOn.Location = New-Object System.Drawing.Point(390, 340); $btnExportListOn.Size = New-Object System.Drawing.Size(165, 36)
    $btnExportListOn.Enabled = $false
    $pnlMainOn.Controls.Add($btnExportListOn)

    $btnExportLogOn = New-Object System.Windows.Forms.Button
    $btnExportLogOn.Text = "Exportar Log"; $btnExportLogOn.BackColor = $bgInput; $btnExportLogOn.ForeColor = $fgMuted
    $btnExportLogOn.Font = $fontSec; $btnExportLogOn.FlatStyle = "Flat"; $btnExportLogOn.FlatAppearance.BorderColor = $borderCol
    $btnExportLogOn.Location = New-Object System.Drawing.Point(565, 340); $btnExportLogOn.Size = New-Object System.Drawing.Size(165, 36)
    $btnExportLogOn.Enabled = $false
    $pnlMainOn.Controls.Add($btnExportLogOn)

    $progBgOn = New-Object System.Windows.Forms.Panel
    $progBgOn.Location = New-Object System.Drawing.Point(0, 384); $progBgOn.Size = New-Object System.Drawing.Size(872, 8); $progBgOn.BackColor = $bgInput
    $pnlMainOn.Controls.Add($progBgOn)

    $progFillOn = New-Object System.Windows.Forms.Panel
    $progFillOn.Location = New-Object System.Drawing.Point(0, 0); $progFillOn.Size = New-Object System.Drawing.Size(0, 8); $progFillOn.BackColor = $accent
    $progBgOn.Controls.Add($progFillOn)

    $txtOutOn = New-Object System.Windows.Forms.TextBox
    $txtOutOn.Multiline = $true; $txtOutOn.ReadOnly = $true; $txtOutOn.ScrollBars = "None"
    $txtOutOn.BackColor = $bgConsole; $txtOutOn.ForeColor = $fgText; $txtOutOn.Font = $fontMono; $txtOutOn.BorderStyle = "FixedSingle"
    $txtOutOn.Location = New-Object System.Drawing.Point(0, 398); $txtOutOn.Size = New-Object System.Drawing.Size(872, 112)
    $txtOutOn.Text = "Clique em 'Buscar Drivers Online' para consultar drivers oficiais compat$([char]0x00ED)veis com este hardware."
    $txtOutOn.Add_TextChanged({
            $lines = $txtOutOn.Lines.Count
            $txtOutOn.ScrollBars = if ($lines -gt 5) { "Vertical" } else { "None" }
            $txtOutOn.SelectionStart = $txtOutOn.Text.Length
            $txtOutOn.ScrollToCaret()
        })
    $pnlMainOn.Controls.Add($txtOutOn)

    $script:OnlineDrivers = @(); $script:CheckedMapOn = @{}
    $script:OnlineBusy = $false; $script:ActiveWuOrigState = $null
    $script:LastInstallReportOn = $null

    $setOnlineBusyUi = {
        param([bool]$Busy)
        $script:OnlineBusy = $Busy
        $cmbTheme.Control.Enabled = (-not $Busy)
        $btnSearchOn.Enabled = (-not $Busy)
        $btnMarkAllOn.Enabled = (-not $Busy)
        $btnUnmarkAllOn.Enabled = (-not $Busy)
        $chkRestorePtOn.Enabled = (-not $Busy)
        $chkListOn.Enabled = (-not $Busy)
        if ($Busy) {
            $btnInstallAllOn.Enabled = $false
            $btnInstallSelOn.Enabled = $false
            $btnExportListOn.Enabled = $false
            $btnExportLogOn.Enabled = $false
        }
        else {
            & $updateSelectionUiOn
        }
    }

    $updateSelectionUiOn = {
        $selTotal = @($script:CheckedMapOn.Values | Where-Object { $_ -eq $true }).Count
        $lblCountOn.Text = "Selecionados: $selTotal"
        $hasLoaded = (@($script:OnlineDrivers).Count -gt 0)
        $btnInstallAllOn.Enabled = ($hasLoaded -and (-not $script:OnlineBusy))
        $btnInstallSelOn.Enabled = ($hasLoaded -and ($selTotal -gt 0) -and (-not $script:OnlineBusy))
        $btnExportListOn.Enabled = ($hasLoaded -and (-not $script:OnlineBusy))
        $btnExportListOn.ForeColor = if ($btnExportListOn.Enabled) { $fgText } else { $fgMuted }
        $btnExportLogOn.Enabled = ((-not [string]::IsNullOrWhiteSpace($script:LastInstallReportOn)) -and (-not $script:OnlineBusy))
        $btnExportLogOn.ForeColor = if ($btnExportLogOn.Enabled) { $fgText } else { $fgMuted }
        if ($btnInstallSelOn.Enabled) {
            $btnInstallSelOn.BackColor = $accent
            $btnInstallSelOn.ForeColor = [System.Drawing.Color]::White
            $btnInstallSelOn.FlatAppearance.BorderSize = 0
        }
        else {
            $btnInstallSelOn.BackColor = $bgInput
            $btnInstallSelOn.ForeColor = $fgMuted
            $btnInstallSelOn.FlatAppearance.BorderSize = 1
            $btnInstallSelOn.FlatAppearance.BorderColor = $borderCol
        }
    }

    $refreshListOn = {
        $chkListOn.Items.Clear()
        $catFilter = $cmbCatOn.SelectedItem.ToString()
        foreach ($d in @($script:OnlineDrivers)) {
            if ($catFilter -eq "Todos" -or $d.Category -eq $catFilter) {
                $isChk = [bool]($script:CheckedMapOn[$d.UpdateId])
                $chkListOn.Items.Add($d.DisplayLabel, $isChk) | Out-Null
            }
        }
        & $updateSelectionUiOn
    }

    $chkListOn.Add_ItemCheck({
            param($s, $e)
            $label = $chkListOn.Items[$e.Index].ToString()
            $drvObj = @($script:OnlineDrivers) | Where-Object { $_.DisplayLabel -eq $label } | Select-Object -First 1
            if ($drvObj) { $script:CheckedMapOn[$drvObj.UpdateId] = ($e.NewValue -eq [System.Windows.Forms.CheckState]::Checked) }
            & $updateSelectionUiOn
        })
    $cmbCatOn.OnSelect({ & $refreshListOn })
    $btnMarkAllOn.Add_Click({
            $catFilter = $cmbCatOn.SelectedItem.ToString()
            foreach ($d in @($script:OnlineDrivers)) { if ($catFilter -eq "Todos" -or $d.Category -eq $catFilter) { $script:CheckedMapOn[$d.UpdateId] = $true } }
            & $refreshListOn
        })
    $btnUnmarkAllOn.Add_Click({
            $catFilter = $cmbCatOn.SelectedItem.ToString()
            foreach ($d in @($script:OnlineDrivers)) { if ($catFilter -eq "Todos" -or $d.Category -eq $catFilter) { $script:CheckedMapOn[$d.UpdateId] = $false } }
            & $refreshListOn
        })

    $checkInternetUiOn = {
        $hasNet = Test-InternetConnectionFast
        $pnlOfflineOn.Visible = (-not $hasNet)
        $pnlMainOn.Visible = $hasNet
        return $hasNet
    }
    $script:OnOnlineSubTabShown = {
        if (-not $script:OnlineBusy) {
            [void](& $checkInternetUiOn)
        }
    }
    $btnRetryNetOn.Add_Click({
            $btnRetryNetOn.Enabled = $false
            $btnRetryNetOn.Text = "Verificando..."
            [System.Windows.Forms.Application]::DoEvents()
            $okNet = & $checkInternetUiOn
            $btnRetryNetOn.Text = "Verificar Novamente"
            $btnRetryNetOn.Enabled = $true
            if (-not $okNet) {
                $null = Show-ThemedMessageBox -Message "Ainda sem acesso $([char]0x00E0) internet. Verifique o cabo de rede ou Wi-Fi $([char]0x2014) ou, se voc$([char]0x00EA) j$([char]0x00E1) possui um backup salvo, instale o driver de rede pela sub-aba 'Restaurar'." -Title "Sem Conex$([char]0x00E3)o" -Buttons "OK" -Icon "Warning" -Owner $form -IsDark $isDark
            }
        })

    $timerSearchOn = New-Object System.Windows.Forms.Timer; $timerSearchOn.Interval = 250
    $script:BgSearchPSOn = $null; $script:BgSearchAsyncOn = $null; $script:BgSearchRSOn = $null

    $btnSearchOn.Add_Click({
            if (-not (& $checkInternetUiOn)) { return }
            & $setOnlineBusyUi -Busy $true
            $lblEmptyOn.Visible = $false
            $lblLoadingOn.Visible = $true
            $progFillOn.Width = 40

            $origWu = Get-WindowsUpdateOriginalState
            $script:ActiveWuOrigState = $origWu
            $pauseInfo = if ($origWu.PauseDateStr) { "Pausa at$([char]0x00E9) $($origWu.PauseDateStr) detectada e preservada" } else { "Estado original do Windows Update salvo" }
            $txtOutOn.Text = "[1/3] $pauseInfo.`r`n[2/3] Blindando Windows Update (AUOptions = 2) e consultando servidores Microsoft..."

            $rs = [runspacefactory]::CreateRunspace()
            $rs.Open()
            $ps = [powershell]::Create()
            $ps.Runspace = $rs
            $fnResCat = ${function:Resolve-WuDriverCategory}.ToString()
            $fnEnableCtrl = ${function:Enable-WindowsUpdateControlledMode}.ToString()
            $fnRestoreWu = ${function:Restore-WindowsUpdateState}.ToString()
            $fnSearchWu = ${function:Search-WindowsUpdateDrivers}.ToString()

            $codeStr = @"
param(`$OrigState)
function Resolve-WuDriverCategory { $fnResCat }
function Enable-WindowsUpdateControlledMode { $fnEnableCtrl }
function Restore-WindowsUpdateState { $fnRestoreWu }
function Search-WindowsUpdateDrivers { $fnSearchWu }
try {
    Enable-WindowsUpdateControlledMode -OrigState `$OrigState
    `$res = Search-WindowsUpdateDrivers
    return [PSCustomObject]@{ Success = `$true; Data = `$res; Error = "" }
}
catch {
    return [PSCustomObject]@{ Success = `$false; Data = `$null; Error = `$_.Exception.Message }
}
finally {
    Restore-WindowsUpdateState -OrigState `$OrigState
}
"@
            [void]$ps.AddScript($codeStr).AddArgument($origWu)
            $script:BgSearchRSOn = $rs
            $script:BgSearchPSOn = $ps
            $script:BgSearchAsyncOn = $ps.BeginInvoke()
            $timerSearchOn.Start()
        })

    $timerSearchOn.Add_Tick({
            if ($script:BgSearchAsyncOn -and (-not $script:BgSearchAsyncOn.IsCompleted)) {
                $progFillOn.Width = if ($progFillOn.Width -lt ($progBgOn.Width - 32)) { $progFillOn.Width + 12 } else { 60 }
                return
            }
            if ($script:BgSearchAsyncOn -and $script:BgSearchAsyncOn.IsCompleted) {
                $timerSearchOn.Stop()
                $resObj = $null
                try { $resObj = $script:BgSearchPSOn.EndInvoke($script:BgSearchAsyncOn) | Select-Object -First 1 } catch {}
                try { if ($script:BgSearchPSOn) { $script:BgSearchPSOn.Dispose() } } catch {}
                try { if ($script:BgSearchRSOn) { $script:BgSearchRSOn.Close(); $script:BgSearchRSOn.Dispose() } } catch {}
                $script:BgSearchAsyncOn = $null

                $lblLoadingOn.Visible = $false
                $progFillOn.Width = 872
                $restoredMsg = if ($script:ActiveWuOrigState -and $script:ActiveWuOrigState.PauseDateStr) { "Pausa de 20 anos (at$([char]0x00E9) $($script:ActiveWuOrigState.PauseDateStr)) restaurada com sucesso." } else { "Configura$([char]0x00E7)$([char]0x00F5)es originais do Windows Update restauradas." }
                $script:ActiveWuOrigState = $null

                if ($resObj -and $resObj.Success -and $resObj.Data) {
                    $script:OnlineDrivers = @($resObj.Data.Drivers)
                    $script:CheckedMapOn = @{}
                    $fwSkipped = 0
                    foreach ($d in $script:OnlineDrivers) {
                        if ($d.Category -eq "Firmware / BIOS") {
                            $script:CheckedMapOn[$d.UpdateId] = $false
                            $fwSkipped++
                        }
                        else {
                            $script:CheckedMapOn[$d.UpdateId] = $true
                        }
                    }
                    & $setOnlineBusyUi -Busy $false
                    & $refreshListOn

                    $dedupNote = if ($resObj.Data.FilteredOut -gt 0) { " ($($resObj.Data.FilteredOut) vers$([char]0x00E3)o($([char]0x00F5)es) antiga(s) duplicada(s) ocultada(s))" } else { "" }
                    $fwNote = if ($fwSkipped -gt 0) { " | $fwSkipped pacote(s) de Firmware/BIOS desmarcado(s) por seguran$([char]0x00E7)a." } else { "" }
                    if ($script:OnlineDrivers.Count -eq 0) {
                        $lblEmptyOn.Visible = $true
                        $lblEmptyOn.BringToFront()
                        $txtOutOn.Text = "[3/3] Consulta conclu$([char]0x00ED)da: nenhum driver pendente encontrado para este hardware.`r`n$restoredMsg"
                    }
                    else {
                        $lblEmptyOn.Visible = $false
                        $txtOutOn.Text = "[3/3] $($script:OnlineDrivers.Count) driver(s) oficial(is) encontrado(s)$dedupNote$fwNote`r`n$restoredMsg"
                    }
                }
                else {
                    & $setOnlineBusyUi -Busy $false
                    $errTxt = if ($resObj -and $resObj.Error) { $resObj.Error } else { "Falha desconhecida ao consultar o Windows Update." }
                    $txtOutOn.Text = "[ERRO] $errTxt`r`n$restoredMsg"
                }
            }
        })

    $timerInstOn = New-Object System.Windows.Forms.Timer; $timerInstOn.Interval = 250
    $script:BgInstPSOn = $null; $script:BgInstAsyncOn = $null; $script:BgInstRSOn = $null; $script:InstSyncOn = $null

    $startInstallOnline = {
        param([string]$Mode)
        if (-not (& $checkInternetUiOn)) { return }
        $selectedList = if ($Mode -eq "ALL") {
            @($script:OnlineDrivers)
        }
        else {
            @(@($script:OnlineDrivers) | Where-Object { $script:CheckedMapOn[$_.UpdateId] -eq $true })
        }

        if ($selectedList.Count -eq 0) {
            $null = Show-ThemedMessageBox -Message "Marque pelo menos um driver para instalar." -Title "Aviso" -Buttons "OK" -Icon "Information" -Owner $form -IsDark $isDark
            return
        }

        $c = Show-ThemedMessageBox -Message "Confirma o download e instala$([char]0x00E7)$([char]0x00E3)o controlada de $($selectedList.Count) driver(s) oficial(is)?`r`n`r`nO Windows Update permanecer$([char]0x00E1) bloqueado contra atualiza$([char]0x00E7)$([char]0x00F5)es autom$([char]0x00E1)ticas durante todo o processo." -Title "Confirmar Instala$([char]0x00E7)$([char]0x00E3)o" -Buttons "YesNo" -Icon "Question" -Owner $form -IsDark $isDark
        if ($c -ne "Yes") { return }

        # Ordena fila: Chipset/Outros primeiro -> Rede/Audio/BT -> Video/GPU -> Firmware/BIOS
        $orderedList = @($selectedList | Sort-Object {
                switch ($_.Category) {
                    "Outros" { 1 }
                    "Rede" { 2 }
                    "Bluetooth" { 2 }
                    "Firmware / BIOS" { 4 }
                    default { if ($_.Category -like "V*deo") { 3 } else { 2 } }
                }
            }, Title)

        & $setOnlineBusyUi -Busy $true
        $progFillOn.Width = 10

        $syncHash = [hashtable]::Synchronized(@{
                CurrentIdx   = 0
                TotalCount   = $orderedList.Count
                ActiveLine   = ""
                LogLines     = (New-Object System.Collections.ArrayList)
                CompletedIds = (New-Object System.Collections.ArrayList)
                FailedIds    = (New-Object System.Collections.ArrayList)
                OkCount      = 0
                SkipCount    = 0
                FailCount    = 0
                RebootReq    = $false
            })
        $script:InstSyncOn = $syncHash

        if ($chkRestorePtOn.Checked) {
            [void]$syncHash.LogLines.Add("[1/4] Criando ponto de restaura$([char]0x00E7)$([char]0x00E3)o do sistema...")
            $txtOutOn.Text = ($syncHash.LogLines -join "`r`n")
            [System.Windows.Forms.Application]::DoEvents()
            $rpResOn = New-SystemRestorePointSafe -Description "CLI-Master-Win-Drivers-Online"
            $syncHash.LogLines[$syncHash.LogLines.Count - 1] = "[1/4] $($rpResOn.Message)"
        }
        else {
            [void]$syncHash.LogLines.Add("[1/4] Ponto de restaura$([char]0x00E7)$([char]0x00E3)o: ignorado pelo usu$([char]0x00E1)rio.")
        }

        $progFillOn.Width = 20

        $origWu = Get-WindowsUpdateOriginalState
        $script:ActiveWuOrigState = $origWu
        $pauseInfo = if ($origWu.PauseDateStr) { "Pausa at$([char]0x00E9) $($origWu.PauseDateStr) preservada" } else { "Estado original salvo" }
        [void]$syncHash.LogLines.Add("[2/4] Blindando Windows Update ($pauseInfo)...")
        [void]$syncHash.LogLines.Add("[3/4] Instalando $($orderedList.Count) driver(s) selecionado(s):")
        $txtOutOn.Text = ($syncHash.LogLines -join "`r`n")

        $rs = [runspacefactory]::CreateRunspace()
        $rs.Open()
        $rs.SessionStateProxy.SetVariable("SyncData", $syncHash)
        $ps = [powershell]::Create()
        $ps.Runspace = $rs

        $fnEnableCtrl = ${function:Enable-WindowsUpdateControlledMode}.ToString()
        $fnRestoreWu = ${function:Restore-WindowsUpdateState}.ToString()

        $instScript = @"
param(`$OrigState, `$DriversToInstall)
function Enable-WindowsUpdateControlledMode { $fnEnableCtrl }
function Restore-WindowsUpdateState { $fnRestoreWu }

`$addLog = {
    param([string]`$Line)
    [void]`$SyncData.LogLines.Add(`$Line)
}

try {
    Enable-WindowsUpdateControlledMode -OrigState `$OrigState
    `$SyncData.ActiveLine = "      -> Consultando fila de pacotes no Windows Update..."

    `$session = New-Object -ComObject Microsoft.Update.Session
    `$searcher = `$session.CreateUpdateSearcher()
    `$searchResult = `$searcher.Search("IsInstalled=0 and Type='Driver'")
    `$allUpdates = `$searchResult.Updates

    `$updateMap = @{}
    for (`$i = 0; `$i -lt `$allUpdates.Count; `$i++) {
        `$u = `$allUpdates.Item(`$i)
        `$updateMap["`$(`$u.Identity.UpdateID)"] = `$u
    }

    `$idx = 0
    foreach (`$drv in `$DriversToInstall) {
        `$idx++
        `$SyncData.CurrentIdx = `$idx
        `$uObj = `$updateMap["`$(`$drv.UpdateId)"]
        if (-not `$uObj) {
            `$SyncData.ActiveLine = ""
            & `$addLog "  [`$idx/`$(`$DriversToInstall.Count)] `$(`$drv.Title) -> J$([char]0x00E1) instalado ou indispon$([char]0x00ED)vel na fila."
            [void]`$SyncData.CompletedIds.Add(`$drv.UpdateId)
            `$SyncData.SkipCount++
            continue
        }

        if (-not `$uObj.EulaAccepted) { `$uObj.AcceptEula() }
        `$singleColl = New-Object -ComObject Microsoft.Update.UpdateColl
        [void]`$singleColl.Add(`$uObj)

        `$dlOk = `$false
        `$lastDlCode = 0
        `$lastDlHr = 0
        for (`$tryDl = 1; `$tryDl -le 2; `$tryDl++) {
            `$retryTag = if (`$tryDl -gt 1) { " (Tentativa 2/2)" } else { "" }
            `$SyncData.ActiveLine = "  [`$idx/`$(`$DriversToInstall.Count)] Baixando`$retryTag : `$(`$drv.Title) (`$(`$drv.SizeMB) MB)..."
            try {
                `$downloader = `$session.CreateUpdateDownloader()
                `$downloader.Updates = `$singleColl
                `$dlRes = `$downloader.Download()
                `$lastDlCode = `$dlRes.ResultCode
                try { `$lastDlHr = `$dlRes.GetUpdateResult(0).HResult } catch {}
                if (`$dlRes.ResultCode -eq 2) { `$dlOk = `$true; break }
            }
            catch {
                `$lastDlCode = 4
            }
            if (`$tryDl -lt 2) {
                `$SyncData.ActiveLine = "  [`$idx/`$(`$DriversToInstall.Count)] Falha no download (C$([char]0x00F3)d: `$lastDlCode). Aguardando para tentar novamente..."
                Start-Sleep -Seconds 2
            }
        }

        if (-not `$dlOk) {
            `$SyncData.ActiveLine = ""
            `$hrHex = if (`$lastDlHr -ne 0) { " | 0x" + (`$lastDlHr.ToString("X8")) } else { "" }
            & `$addLog "  [`$idx/`$(`$DriversToInstall.Count)] `$(`$drv.Title) (`$(`$drv.SizeMB) MB) -> FALHA no download (C$([char]0x00F3)d: `$lastDlCode`$hrHex)."
            [void]`$SyncData.FailedIds.Add(`$drv.UpdateId)
            `$SyncData.FailCount++
            continue
        }

        `$instOk = `$false
        `$instSkipped = `$false
        `$lastInstCode = 0
        `$lastInstHr = 0
        for (`$tryIn = 1; `$tryIn -le 2; `$tryIn++) {
            `$retryTag = if (`$tryIn -gt 1) { " (Tentativa 2/2)" } else { "" }
            `$SyncData.ActiveLine = "  [`$idx/`$(`$DriversToInstall.Count)] Instalando`$retryTag : `$(`$drv.Title)..."
            try {
                `$installer = `$session.CreateUpdateInstaller()
                `$installer.Updates = `$singleColl
                `$instRes = `$installer.Install()
                if (`$instRes.RebootRequired) { `$SyncData.RebootReq = `$true }
                `$uRes = `$instRes.GetUpdateResult(0)
                `$lastInstCode = `$uRes.ResultCode
                `$lastInstHr = `$uRes.HResult
                if (`$uRes.ResultCode -eq 2) { `$instOk = `$true; break }
                if (`$uRes.ResultCode -eq 4 -and `$uRes.HResult -eq -2145071606) { `$instSkipped = `$true; break }
            }
            catch {
                `$lastInstCode = 4
            }
            if (`$tryIn -lt 2) {
                `$SyncData.ActiveLine = "  [`$idx/`$(`$DriversToInstall.Count)] Falha na instala$([char]0x00E7)$([char]0x00E3)o (C$([char]0x00F3)d: `$lastInstCode). Tentando novamente..."
                Start-Sleep -Seconds 2
            }
        }

        `$SyncData.ActiveLine = ""
        if (`$instOk) {
            & `$addLog "  [`$idx/`$(`$DriversToInstall.Count)] `$(`$drv.Title) -> Conclu$([char]0x00ED)do [OK]"
            [void]`$SyncData.CompletedIds.Add(`$drv.UpdateId)
            `$SyncData.OkCount++
        }
        elseif (`$instSkipped) {
            & `$addLog "  [`$idx/`$(`$DriversToInstall.Count)] `$(`$drv.Title) -> Substitu$([char]0x00ED)do por vers$([char]0x00E3)o mais recente [OK]"
            [void]`$SyncData.CompletedIds.Add(`$drv.UpdateId)
            `$SyncData.SkipCount++
        }
        else {
            `$hrHex = if (`$lastInstHr -ne 0) { " | 0x" + (`$lastInstHr.ToString("X8")) } else { "" }
            & `$addLog "  [`$idx/`$(`$DriversToInstall.Count)] `$(`$drv.Title) -> FALHA na instala$([char]0x00E7)$([char]0x00E3)o (C$([char]0x00F3)d: `$lastInstCode`$hrHex)."
            [void]`$SyncData.FailedIds.Add(`$drv.UpdateId)
            `$SyncData.FailCount++
        }
    }
    return [PSCustomObject]@{ Success = `$true; Error = "" }
}
catch {
    `$SyncData.ActiveLine = ""
    & `$addLog "[ERRO] `$(`$_.Exception.Message)"
    return [PSCustomObject]@{ Success = `$false; Error = `$_.Exception.Message }
}
finally {
    `$SyncData.ActiveLine = "[4/4] Restaurando configura$([char]0x00E7)$([char]0x00F5)es originais do Windows Update..."
    Restore-WindowsUpdateState -OrigState `$OrigState
    `$SyncData.ActiveLine = ""
}
"@
        [void]$ps.AddScript($instScript).AddArgument($origWu).AddArgument($orderedList)
        $script:BgInstRSOn = $rs
        $script:BgInstPSOn = $ps
        $script:BgInstAsyncOn = $ps.BeginInvoke()
        $timerInstOn.Start()
    }

    $btnInstallAllOn.Add_Click({ & $startInstallOnline -Mode "ALL" })
    $btnInstallSelOn.Add_Click({ & $startInstallOnline -Mode "SEL" })

    $showInstallSummaryModalOn = {
        param(
            [int]$OkCnt,
            [int]$SkipCnt,
            [int]$FailCnt,
            [bool]$NeedReboot
        )

        $dlgSum = New-Object System.Windows.Forms.Form
        $dlgSum.Text = "$($script:ToolName) - Resumo da Instala$([char]0x00E7)$([char]0x00E3)o"
        $dlgSum.Size = New-Object System.Drawing.Size(520, 315)
        $dlgSum.StartPosition = "Manual"
        $dlgSum.Location = New-Object System.Drawing.Point(($form.Location.X + [int](($form.Width - 520) / 2)), ($form.Location.Y + [int](($form.Height - 315) / 2)))
        $dlgSum.FormBorderStyle = "FixedDialog"
        $dlgSum.MaximizeBox = $false; $dlgSum.MinimizeBox = $false
        $dlgSum.BackColor = $bgMain; $dlgSum.ForeColor = $fgText; $dlgSum.Font = $fontNorm

        $dlgSum.Add_HandleCreated({
                if ($isDark) {
                    try { $val = 1; [Win32Helper]::DwmSetWindowAttribute($dlgSum.Handle, [Win32Helper]::DWMWA_USE_IMMERSIVE_DARK_MODE, [ref]$val, 4) | Out-Null } catch {}
                }
            })
        $dlgSum.Add_Paint({
                param($s, $e)
                $pen = New-Object System.Drawing.Pen($borderCol, 1)
                $e.Graphics.DrawRectangle($pen, 0, 0, ($s.ClientSize.Width - 1), ($s.ClientSize.Height - 1))
                $pen.Dispose()
            })

        $pnlBox = New-Object System.Windows.Forms.Panel
        $pnlBox.Location = New-Object System.Drawing.Point(16, 14)
        $pnlBox.Size = New-Object System.Drawing.Size(472, 205)
        $pnlBox.BackColor = $bgCard
        $dlgSum.Controls.Add($pnlBox)

        $lblHead = New-Object System.Windows.Forms.Label
        $lblHead.Font = $fontTitle
        $lblHead.Location = New-Object System.Drawing.Point(14, 12)
        $lblHead.Size = New-Object System.Drawing.Size(444, 28)
        if ($FailCnt -eq 0) {
            $lblHead.Text = "Instala$([char]0x00E7)$([char]0x00E3)o Conclu$([char]0x00ED)da com Sucesso!"
            $lblHead.ForeColor = $accentOk
        }
        else {
            $lblHead.Text = "Instala$([char]0x00E7)$([char]0x00E3)o Finalizada com Pend$([char]0x00EA)ncia(s)"
            $lblHead.ForeColor = $accentWarn
        }
        $pnlBox.Controls.Add($lblHead)

        $lblCounts = New-Object System.Windows.Forms.Label
        $lblCounts.Font = $fontSec; $lblCounts.ForeColor = $fgText
        $lblCounts.Location = New-Object System.Drawing.Point(14, 48)
        $lblCounts.Size = New-Object System.Drawing.Size(444, 22)
        $lblCounts.Text = "Instalados: $OkCnt   |   Substitu$([char]0x00ED)dos: $SkipCnt   |   Falhas: $FailCnt"
        $pnlBox.Controls.Add($lblCounts)

        $adviceLines = @()
        if ($FailCnt -gt 0 -and $NeedReboot) {
            $adviceLines += "Os drivers conclu$([char]0x00ED)dos foram removidos da lista e o(s) $FailCnt pacote(s) que falhou(aram) permanece(m) marcado(s) na tela."
            $adviceLines += ""
            $adviceLines += "Recomenda$([char]0x00E7)$([char]0x00E3)o: Reinicie o computador para concluir os drivers j$([char]0x00E1) instalados e, ao voltar, clique em 'Instalar Selecionados' para concluir o que faltou."
        }
        elseif ($FailCnt -gt 0) {
            $adviceLines += "Os drivers conclu$([char]0x00ED)dos foram removidos da lista e o(s) $FailCnt pacote(s) pendente(s) permanece(m) marcado(s) na tela."
            $adviceLines += ""
            $adviceLines += "Recomenda$([char]0x00E7)$([char]0x00E3)o: Tente instalar novamente o pacote marcado ou reinicie o sistema antes de repetir."
        }
        elseif ($NeedReboot) {
            $adviceLines += "Todos os drivers selecionados foram aplicados e removidos da fila."
            $adviceLines += ""
            $adviceLines += "Recomenda$([char]0x00E7)$([char]0x00E3)o: Reinicie o computador para finalizar a ativa$([char]0x00E7)$([char]0x00E3)o dos drivers."
        }
        else {
            $adviceLines += "Todos os drivers selecionados foram instalados com sucesso e removidos da lista."
        }

        $lblAdv = New-Object System.Windows.Forms.Label
        $lblAdv.Font = $fontNorm; $lblAdv.ForeColor = $fgMuted
        $lblAdv.Location = New-Object System.Drawing.Point(14, 78)
        $lblAdv.Size = New-Object System.Drawing.Size(444, 115)
        $lblAdv.Text = ($adviceLines -join "`r`n")
        $pnlBox.Controls.Add($lblAdv)

        $btnOkSum = New-Object System.Windows.Forms.Button
        $btnOkSum.Text = "Entendi"; $btnOkSum.BackColor = $accent; $btnOkSum.ForeColor = [System.Drawing.Color]::White
        $btnOkSum.Font = $fontSec; $btnOkSum.FlatStyle = "Flat"; $btnOkSum.FlatAppearance.BorderSize = 0
        $btnOkSum.Location = New-Object System.Drawing.Point(368, 230); $btnOkSum.Size = New-Object System.Drawing.Size(120, 34)
        $btnOkSum.Add_Click({ $dlgSum.Close() })
        $dlgSum.Controls.Add($btnOkSum)

        [void]$dlgSum.ShowDialog($form)
        $dlgSum.Dispose()
    }

    $timerInstOn.Add_Tick({
            if ($script:InstSyncOn) {
                $tot = [math]::Max(1, [int]$script:InstSyncOn.TotalCount)
                $cur = [int]$script:InstSyncOn.CurrentIdx
                if ($cur -gt 0) {
                    $progFillOn.Width = [math]::Min(872, [int](872 * ($cur / $tot)))
                }
                $linesCopy = @($script:InstSyncOn.LogLines)
                if (-not [string]::IsNullOrWhiteSpace($script:InstSyncOn.ActiveLine)) {
                    $linesCopy += $script:InstSyncOn.ActiveLine
                }
                $newTxt = $linesCopy -join "`r`n"
                if ($txtOutOn.Text -ne $newTxt) {
                    $txtOutOn.Text = $newTxt
                }
            }

            if ($script:BgInstAsyncOn -and $script:BgInstAsyncOn.IsCompleted) {
                $timerInstOn.Stop()
                try { $null = $script:BgInstPSOn.EndInvoke($script:BgInstAsyncOn) } catch {}
                try { if ($script:BgInstPSOn) { $script:BgInstPSOn.Dispose() } } catch {}
                try { if ($script:BgInstRSOn) { $script:BgInstRSOn.Close(); $script:BgInstRSOn.Dispose() } } catch {}
                $script:BgInstAsyncOn = $null

                $progFillOn.Width = 872
                $restoredMsg = if ($script:ActiveWuOrigState -and $script:ActiveWuOrigState.PauseDateStr) { "Pausa de 20 anos (at$([char]0x00E9) $($script:ActiveWuOrigState.PauseDateStr)) restaurada com sucesso!" } else { "Configura$([char]0x00E7)$([char]0x00F5)es originais do Windows Update restauradas!" }

                $okCnt = if ($script:InstSyncOn) { [int]$script:InstSyncOn.OkCount } else { 0 }
                $skipCnt = if ($script:InstSyncOn) { [int]$script:InstSyncOn.SkipCount } else { 0 }
                $failCnt = if ($script:InstSyncOn) { [int]$script:InstSyncOn.FailCount } else { 0 }
                $needReb = if ($script:InstSyncOn) { [bool]$script:InstSyncOn.RebootReq } else { $false }
                $doneSet = @{}
                $failSet = @{}
                if ($script:InstSyncOn) {
                    foreach ($cid in @($script:InstSyncOn.CompletedIds)) { $doneSet["$cid"] = $true }
                    foreach ($fid in @($script:InstSyncOn.FailedIds)) { $failSet["$fid"] = $true }
                }

                if ($doneSet.Count -gt 0 -or $failSet.Count -gt 0) {
                    $remaining = @()
                    $newMap = @{}
                    foreach ($d in @($script:OnlineDrivers)) {
                        if (-not $doneSet.ContainsKey("$($d.UpdateId)")) {
                            $remaining += $d
                            if ($failSet.ContainsKey("$($d.UpdateId)")) {
                                $newMap[$d.UpdateId] = $true
                            }
                            else {
                                $newMap[$d.UpdateId] = [bool]$script:CheckedMapOn[$d.UpdateId]
                            }
                        }
                    }
                    $script:OnlineDrivers = @($remaining)
                    $script:CheckedMapOn = $newMap
                }

                $summaryLine = "CONCLU$([char]0x00CD)DO! Instalados: $okCnt | Substitu$([char]0x00ED)dos: $skipCnt | Falhas: $failCnt"
                if ($needReb) { $summaryLine += " | [REINICIALIZA$([char]0x00C7)$([char]0x00C3)O RECOMENDADA]" }

                if ($script:InstSyncOn) {
                    [void]$script:InstSyncOn.LogLines.Add("[4/4] $restoredMsg")
                    [void]$script:InstSyncOn.LogLines.Add("============================================================")
                    [void]$script:InstSyncOn.LogLines.Add($summaryLine)
                }

                $finalLog = if ($script:InstSyncOn) { (@($script:InstSyncOn.LogLines) -join "`r`n") } else { "" }

                $repHeader = @(
                    "======================================================================"
                    "  $($script:ToolName) v$($script:ToolVersion) - LOG DE INSTALACAO DE DRIVERS ONLINE"
                    "======================================================================"
                    "Data/Hora  : $(Get-Date -Format 'dd/MM/yyyy HH:mm:ss')"
                    "Computador : $($sysMeta.Hostname) ($($sysMeta.Manufacturer) $($sysMeta.Model))"
                    "Sistema    : $($sysMeta.OSCaption) (Build $($sysMeta.OSBuild) | $($sysMeta.Architecture))"
                    "Resumo     : $summaryLine"
                    "Auditoria  : $restoredMsg"
                    ""
                    "--- ETAPAS E DETALHAMENTO POR PACOTE ---"
                    $finalLog
                ) -join "`r`n"
                $script:LastInstallReportOn = $repHeader

                $script:ActiveWuOrigState = $null
                & $setOnlineBusyUi -Busy $false
                & $refreshListOn

                if ($script:OnlineDrivers.Count -eq 0) {
                    $lblEmptyOn.Text = "Todos os drivers pendentes foram instalados com sucesso!"
                    $lblEmptyOn.Visible = $true
                    $lblEmptyOn.BringToFront()
                }

                $txtOutOn.Text = $finalLog
                & $showInstallSummaryModalOn -OkCnt $okCnt -SkipCnt $skipCnt -FailCnt $failCnt -NeedReboot $needReb
            }
        })

    $btnExportListOn.Add_Click({
            if (@($script:OnlineDrivers).Count -eq 0) { return }
            $sfd = New-Object System.Windows.Forms.SaveFileDialog
            $sfd.Filter = "Texto (*.txt)|*.txt"
            $sfd.FileName = "Lista-Drivers-Online-$($env:COMPUTERNAME).txt"
            if ($sfd.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
                $lines = New-Object System.Collections.Generic.List[string]
                [void]$lines.Add("======================================================================")
                [void]$lines.Add("  $($script:ToolName) v$($script:ToolVersion) - LISTA DE DRIVERS DISPON$([char]0x00CD)VEIS (WINDOWS UPDATE)")
                [void]$lines.Add("======================================================================")
                [void]$lines.Add("Data/Hora  : $(Get-Date -Format 'dd/MM/yyyy HH:mm:ss')")
                [void]$lines.Add("Computador : $($sysMeta.Hostname) ($($sysMeta.Manufacturer) $($sysMeta.Model))")
                [void]$lines.Add("Sistema    : $($sysMeta.OSCaption) (Build $($sysMeta.OSBuild) | $($sysMeta.Architecture))")
                [void]$lines.Add("Total      : $(@($script:OnlineDrivers).Count) driver(s) encontrado(s)")
                [void]$lines.Add("")

                $idxExp = 0
                foreach ($d in @($script:OnlineDrivers)) {
                    $idxExp++
                    $stMark = if ($script:CheckedMapOn[$d.UpdateId]) { "[MARCADO]" } else { "[DESMARCADO]" }
                    [void]$lines.Add("[$idxExp] $stMark [$($d.Category)] $($d.Title)")
                    [void]$lines.Add("    Fabricante : $($d.Manufacturer) | Classe: $($d.DriverClass)")
                    [void]$lines.Add("    Data/Tam.  : $($d.VerDateStr) | $($d.SizeMB) MB")
                    if (-not [string]::IsNullOrWhiteSpace($d.HardwareId)) {
                        [void]$lines.Add("    HardwareID : $($d.HardwareId)")
                    }
                    [void]$lines.Add("")
                }

                $utf8Bom = New-Object System.Text.UTF8Encoding($true)
                [System.IO.File]::WriteAllLines($sfd.FileName, $lines, $utf8Bom)
                $null = Show-ThemedMessageBox -Message "Lista de drivers exportada com sucesso!`r`n`r`n$($sfd.FileName)" -Title "Exportar Lista" -Buttons "OK" -Icon "Information" -Owner $form -IsDark $isDark
            }
        })

    $btnExportLogOn.Add_Click({
            if ([string]::IsNullOrWhiteSpace($script:LastInstallReportOn)) { return }
            $sfd = New-Object System.Windows.Forms.SaveFileDialog
            $sfd.Filter = "Texto (*.txt)|*.txt"
            $sfd.FileName = "Log-Instalacao-Drivers-$($env:COMPUTERNAME).txt"
            if ($sfd.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
                $utf8Bom = New-Object System.Text.UTF8Encoding($true)
                [System.IO.File]::WriteAllText($sfd.FileName, $script:LastInstallReportOn, $utf8Bom)
                $null = Show-ThemedMessageBox -Message "Log de instala$([char]0x00E7)$([char]0x00E3)o exportado com sucesso!`r`n`r`n$($sfd.FileName)" -Title "Exportar Log" -Buttons "OK" -Icon "Information" -Owner $form -IsDark $isDark
            }
        })

    # ==========================================================================
    # ABA 2: OTIMIZACAO WINDOWS (PERFIS MODULARES .PS1 + BUSCA + DEBLOAT)
    # ==========================================================================
    $drawPanelBorder3 = {
        param($src, $e)
        $pen = New-Object System.Drawing.Pen($borderCol, 1)
        $e.Graphics.DrawRectangle($pen, 0, 0, ($src.Width - 1), ($src.Height - 1))
        $pen.Dispose()
    }
    $pnlTop3 = New-Object System.Windows.Forms.Panel
    $pnlTop3.Location = New-Object System.Drawing.Point(0, 0); $pnlTop3.Size = New-Object System.Drawing.Size(872, 48); $pnlTop3.BackColor = $bgCard
    $pnlTop3.Add_Paint($drawPanelBorder3); $tabPanel3.Controls.Add($pnlTop3)
    $lblSearch3 = New-Object System.Windows.Forms.Label
    $lblSearch3.Text = "Buscar:"; $lblSearch3.Font = $fontSec; $lblSearch3.ForeColor = $fgText; $lblSearch3.Location = New-Object System.Drawing.Point(14, 15); $lblSearch3.AutoSize = $true
    $pnlTop3.Controls.Add($lblSearch3)
    $txtSearch3 = New-Object System.Windows.Forms.TextBox
    $txtSearch3.BackColor = $bgInput; $txtSearch3.ForeColor = $fgText; $txtSearch3.BorderStyle = "FixedSingle"; $txtSearch3.Font = $fontNorm
    $txtSearch3.Location = New-Object System.Drawing.Point(74, 11); $txtSearch3.Size = New-Object System.Drawing.Size(344, 25)
    $pnlTop3.Controls.Add($txtSearch3)
    $btnClearSel3 = New-Object System.Windows.Forms.Button
    $btnClearSel3.Text = "Limpar Sele$([char]0x00E7)$([char]0x00E3)o"; $btnClearSel3.BackColor = $bgInput; $btnClearSel3.ForeColor = $fgText
    $btnClearSel3.FlatStyle = "Flat"; $btnClearSel3.FlatAppearance.BorderColor = $borderCol; $btnClearSel3.Location = New-Object System.Drawing.Point(426, 10); $btnClearSel3.Size = New-Object System.Drawing.Size(126, 27)
    $pnlTop3.Controls.Add($btnClearSel3)
    $btnRefreshProfiles3 = New-Object System.Windows.Forms.Button
    $btnRefreshProfiles3.Text = "Atualizar Lista"; $btnRefreshProfiles3.BackColor = $bgInput; $btnRefreshProfiles3.ForeColor = $fgText
    $btnRefreshProfiles3.FlatStyle = "Flat"; $btnRefreshProfiles3.FlatAppearance.BorderColor = $borderCol; $btnRefreshProfiles3.Location = New-Object System.Drawing.Point(560, 10); $btnRefreshProfiles3.Size = New-Object System.Drawing.Size(122, 27)
    $pnlTop3.Controls.Add($btnRefreshProfiles3)
    $lblSource3 = New-Object System.Windows.Forms.Label
    $lblSource3.Text = if ((Get-ExecutionMode) -eq "Local") { "Local (scripts)" } else { "Remoto (GitHub)" }
    $lblSource3.ForeColor = $accentOk; $lblSource3.Font = $fontSec; $lblSource3.TextAlign = "MiddleRight"; $lblSource3.Location = New-Object System.Drawing.Point(690, 14); $lblSource3.Size = New-Object System.Drawing.Size(168, 20)
    $pnlTop3.Controls.Add($lblSource3)
    $pnlList3 = New-Object System.Windows.Forms.Panel
    $pnlList3.Location = New-Object System.Drawing.Point(0, 56); $pnlList3.Size = New-Object System.Drawing.Size(490, 330); $pnlList3.BackColor = $bgCard
    $pnlList3.Add_Paint($drawPanelBorder3); $tabPanel3.Controls.Add($pnlList3)
    $pageSize3 = 8; $rowPanels3 = @(); $rowChecks3 = @(); $rowTitles3 = @()
    for ($i = 0; $i -lt $pageSize3; $i++) {
        $rp = New-Object System.Windows.Forms.Panel; $rp.Location = New-Object System.Drawing.Point(10, (10 + ($i * 35))); $rp.Size = New-Object System.Drawing.Size(470, 31); $rp.BackColor = $bgInput; $rp.Cursor = [System.Windows.Forms.Cursors]::Hand
        $rc = New-Object System.Windows.Forms.CheckBox; $rc.Location = New-Object System.Drawing.Point(10, 7); $rc.Size = New-Object System.Drawing.Size(18, 18); $rc.BackColor = [System.Drawing.Color]::Transparent
        $rt = New-Object System.Windows.Forms.Label; $rt.Location = New-Object System.Drawing.Point(32, 6); $rt.Size = New-Object System.Drawing.Size(428, 19); $rt.Font = $fontNorm; $rt.ForeColor = $fgText
        $rp.Controls.Add($rc); $rp.Controls.Add($rt); $pnlList3.Controls.Add($rp); $rowPanels3 += $rp; $rowChecks3 += $rc; $rowTitles3 += $rt
    }
    $lblPageInfo3 = New-Object System.Windows.Forms.Label; $lblPageInfo3.Text = "Carregando perfis..."; $lblPageInfo3.ForeColor = $fgMuted; $lblPageInfo3.Font = $fontSmall; $lblPageInfo3.Location = New-Object System.Drawing.Point(10, 298); $lblPageInfo3.Size = New-Object System.Drawing.Size(200, 20); $pnlList3.Controls.Add($lblPageInfo3)
    $btnPrevPage3 = New-Object System.Windows.Forms.Button; $btnPrevPage3.Text = "< Anterior"; $btnPrevPage3.BackColor = $bgInput; $btnPrevPage3.ForeColor = $fgText; $btnPrevPage3.FlatStyle = "Flat"; $btnPrevPage3.FlatAppearance.BorderColor = $borderCol; $btnPrevPage3.Font = $fontSmall; $btnPrevPage3.Location = New-Object System.Drawing.Point(214, 294); $btnPrevPage3.Size = New-Object System.Drawing.Size(88, 25); $pnlList3.Controls.Add($btnPrevPage3)
    $lblPageNum3 = New-Object System.Windows.Forms.Label; $lblPageNum3.Text = "P$([char]0x00E1)g. 1/1"; $lblPageNum3.ForeColor = $fgText; $lblPageNum3.Font = $fontSmall; $lblPageNum3.TextAlign = "MiddleCenter"; $lblPageNum3.Location = New-Object System.Drawing.Point(304, 298); $lblPageNum3.Size = New-Object System.Drawing.Size(84, 18); $pnlList3.Controls.Add($lblPageNum3)
    $btnNextPage3 = New-Object System.Windows.Forms.Button; $btnNextPage3.Text = "Pr$([char]0x00F3)xima >"; $btnNextPage3.BackColor = $bgInput; $btnNextPage3.ForeColor = $fgText; $btnNextPage3.FlatStyle = "Flat"; $btnNextPage3.FlatAppearance.BorderColor = $borderCol; $btnNextPage3.Font = $fontSmall; $btnNextPage3.Location = New-Object System.Drawing.Point(390, 294); $btnNextPage3.Size = New-Object System.Drawing.Size(90, 25); $pnlList3.Controls.Add($btnNextPage3)

    $pnlDetails3 = New-Object System.Windows.Forms.Panel; $pnlDetails3.Location = New-Object System.Drawing.Point(498, 56); $pnlDetails3.Size = New-Object System.Drawing.Size(374, 330); $pnlDetails3.BackColor = $bgCard; $pnlDetails3.Add_Paint($drawPanelBorder3); $tabPanel3.Controls.Add($pnlDetails3)
    $lblDetHdr3 = New-Object System.Windows.Forms.Label; $lblDetHdr3.Text = "Detalhes do Perfil"; $lblDetHdr3.Font = $fontSmall; $lblDetHdr3.ForeColor = $accentOk; $lblDetHdr3.Location = New-Object System.Drawing.Point(14, 10); $lblDetHdr3.Size = New-Object System.Drawing.Size(346, 18); $pnlDetails3.Controls.Add($lblDetHdr3)
    $lblProfileTitle3 = New-Object System.Windows.Forms.Label; $lblProfileTitle3.Text = "Nenhum perfil em foco"; $lblProfileTitle3.Font = $fontSec; $lblProfileTitle3.ForeColor = $fgText; $lblProfileTitle3.Location = New-Object System.Drawing.Point(14, 32); $lblProfileTitle3.Size = New-Object System.Drawing.Size(346, 40); $pnlDetails3.Controls.Add($lblProfileTitle3)
    $lblProfileFile3 = New-Object System.Windows.Forms.Label; $lblProfileFile3.Text = "Arquivo: (nenhum selecionado)"; $lblProfileFile3.Font = $fontSmall; $lblProfileFile3.ForeColor = $fgMuted; $lblProfileFile3.Location = New-Object System.Drawing.Point(14, 74); $lblProfileFile3.Size = New-Object System.Drawing.Size(346, 18); $pnlDetails3.Controls.Add($lblProfileFile3)
    $lblProfileDesc3 = New-Object System.Windows.Forms.Label; $lblProfileDesc3.Text = "Marque os checkboxes dos perfis que deseja executar juntos, ou clique no nome para ver detalhes e c$([char]0x00F3)digo."; $lblProfileDesc3.ForeColor = $fgMuted; $lblProfileDesc3.Location = New-Object System.Drawing.Point(14, 102); $lblProfileDesc3.Size = New-Object System.Drawing.Size(346, 165); $pnlDetails3.Controls.Add($lblProfileDesc3)
    $btnViewCode3 = New-Object System.Windows.Forms.Button; $btnViewCode3.Text = "Ver C$([char]0x00F3)digo do Script..."; $btnViewCode3.BackColor = $bgInput; $btnViewCode3.ForeColor = $fgText; $btnViewCode3.Font = $fontSec; $btnViewCode3.FlatStyle = "Flat"; $btnViewCode3.FlatAppearance.BorderColor = $borderCol; $btnViewCode3.Location = New-Object System.Drawing.Point(14, 282); $btnViewCode3.Size = New-Object System.Drawing.Size(346, 34); $btnViewCode3.Visible = $false; $pnlDetails3.Controls.Add($btnViewCode3)
    $script:AppLists3 = @{ Microsoft = @(); MicrosoftScript = 'Remove-Packages -Packages $packages -IncludeProvisioned'; ThirdParty = @(); ThirdPartyScript = 'Remove-Packages -Packages $packages -IncludeProvisioned' }
    $script:AllMsApps3 = @(); $script:All3pApps3 = @()
    $pnlOpts3 = New-Object System.Windows.Forms.Panel; $pnlOpts3.Location = New-Object System.Drawing.Point(0, 394); $pnlOpts3.Size = New-Object System.Drawing.Size(872, 104); $pnlOpts3.BackColor = $bgCard; $pnlOpts3.Add_Paint($drawPanelBorder3); $tabPanel3.Controls.Add($pnlOpts3)
    $chkRestorePt3 = New-Object System.Windows.Forms.CheckBox; $chkRestorePt3.Text = "Criar ponto de restaura$([char]0x00E7)$([char]0x00E3)o antes de executar"; $chkRestorePt3.ForeColor = $fgText; $chkRestorePt3.Checked = $false; $chkRestorePt3.Location = New-Object System.Drawing.Point(14, 10); $chkRestorePt3.AutoSize = $true; $pnlOpts3.Controls.Add($chkRestorePt3)
    $chkMsApps3 = New-Object System.Windows.Forms.CheckBox; $chkMsApps3.Text = "Remover Apps Nativos Microsoft (0/$($script:AllMsApps3.Count))"; $chkMsApps3.ForeColor = $fgText; $chkMsApps3.Checked = $false; $chkMsApps3.Location = New-Object System.Drawing.Point(14, 40); $chkMsApps3.Size = New-Object System.Drawing.Size(345, 24); $pnlOpts3.Controls.Add($chkMsApps3)
    $btnMsApps3 = New-Object System.Windows.Forms.Button; $btnMsApps3.Text = "Escolher Apps..."; $btnMsApps3.BackColor = $bgInput; $btnMsApps3.ForeColor = $fgText; $btnMsApps3.FlatStyle = "Flat"; $btnMsApps3.FlatAppearance.BorderColor = $borderCol; $btnMsApps3.Location = New-Object System.Drawing.Point(366, 38); $btnMsApps3.Size = New-Object System.Drawing.Size(148, 26); $btnMsApps3.Visible = $false; $pnlOpts3.Controls.Add($btnMsApps3)
    $chk3pApps3 = New-Object System.Windows.Forms.CheckBox; $chk3pApps3.Text = "Remover Apps de Terceiros / OEM (0/$($script:All3pApps3.Count))"; $chk3pApps3.ForeColor = $fgText; $chk3pApps3.Checked = $false; $chk3pApps3.Location = New-Object System.Drawing.Point(14, 70); $chk3pApps3.Size = New-Object System.Drawing.Size(345, 24); $pnlOpts3.Controls.Add($chk3pApps3)
    $btn3pApps3 = New-Object System.Windows.Forms.Button; $btn3pApps3.Text = "Escolher Apps..."; $btn3pApps3.BackColor = $bgInput; $btn3pApps3.ForeColor = $fgText; $btn3pApps3.FlatStyle = "Flat"; $btn3pApps3.FlatAppearance.BorderColor = $borderCol; $btn3pApps3.Location = New-Object System.Drawing.Point(366, 68); $btn3pApps3.Size = New-Object System.Drawing.Size(148, 26); $btn3pApps3.Visible = $false; $pnlOpts3.Controls.Add($btn3pApps3)
    $chkMas3 = New-Object System.Windows.Forms.CheckBox; $chkMas3.Text = "Executar MAS (Ativa$([char]0x00E7)$([char]0x00E3)o Win/Office)"; $chkMas3.ForeColor = $fgText; $chkMas3.Checked = $false; $chkMas3.Location = New-Object System.Drawing.Point(536, 11); $chkMas3.AutoSize = $true; $pnlOpts3.Controls.Add($chkMas3)
    $chkRestartExp3 = New-Object System.Windows.Forms.CheckBox; $chkRestartExp3.Text = "Reiniciar Windows Explorer ao finalizar"; $chkRestartExp3.ForeColor = $fgText; $chkRestartExp3.Checked = $false; $chkRestartExp3.Location = New-Object System.Drawing.Point(536, 41); $chkRestartExp3.AutoSize = $true; $pnlOpts3.Controls.Add($chkRestartExp3)
    $btnRunOpt3 = New-Object System.Windows.Forms.Button; $btnRunOpt3.Text = "Executar no PowerShell"; $btnRunOpt3.BackColor = $accent; $btnRunOpt3.ForeColor = [System.Drawing.Color]::White; $btnRunOpt3.Font = $fontSec; $btnRunOpt3.FlatStyle = "Flat"; $btnRunOpt3.FlatAppearance.BorderSize = 0; $btnRunOpt3.Location = New-Object System.Drawing.Point(0, 510); $btnRunOpt3.Size = New-Object System.Drawing.Size(230, 38); $tabPanel3.Controls.Add($btnRunOpt3)
    $lblStatus3 = New-Object System.Windows.Forms.Label; $lblStatus3.Text = "Pronto. Selecione um perfil ou marque as op$([char]0x00E7)$([char]0x00F5)es inferiores."; $lblStatus3.ForeColor = $fgMuted; $lblStatus3.Location = New-Object System.Drawing.Point(244, 519); $lblStatus3.Size = New-Object System.Drawing.Size(628, 22); $tabPanel3.Controls.Add($lblStatus3)
    $script:SelectedMsMap3 = @{}; $script:Selected3pMap3 = @{}; $script:CheckedProfilesMap3 = @{}; $script:OptimizationProfiles3 = @(); $script:FilteredProfiles3 = @(); $script:SelectedProfile3 = $null; $script:CurrentPage3 = 0; $script:ProfilesInitialized3 = $false; $script:SyncingList3 = $false
    foreach ($a in $script:AllMsApps3) { $script:SelectedMsMap3[$a.Pattern] = $false }
    foreach ($a in $script:All3pApps3) { $script:Selected3pMap3[$a.Pattern] = $false }
    $updateAppsUi3 = {
        $msSelCnt = 0; foreach ($a in $script:AllMsApps3) { if ($script:SelectedMsMap3[$a.Pattern]) { $msSelCnt++ } }
        $tpSelCnt = 0; foreach ($a in $script:All3pApps3) { if ($script:Selected3pMap3[$a.Pattern]) { $tpSelCnt++ } }
        $chkMsApps3.Text = "Remover Apps Nativos Microsoft ($msSelCnt/$($script:AllMsApps3.Count))"; $chk3pApps3.Text = "Remover Apps de Terceiros / OEM ($tpSelCnt/$($script:All3pApps3.Count))"
        $btnMsApps3.Visible = $chkMsApps3.Checked; $btn3pApps3.Visible = $chk3pApps3.Checked
    }
    $updateDetails3 = {
        if ($null -eq $script:SelectedProfile3) {
            $lblProfileTitle3.Text = "Nenhum perfil em foco"
            $lblProfileFile3.Text = "Arquivo: (nenhum selecionado)"
            $lblProfileDesc3.Text = "Marque os checkboxes dos perfis que deseja executar juntos, ou clique no nome para ver detalhes e c$([char]0x00F3)digo."
            $lblProfileDesc3.ForeColor = $fgMuted
            $btnViewCode3.Visible = $false
        }
        else {
            $p = $script:SelectedProfile3
            $lblProfileTitle3.Text = $p.Title
            $lblProfileFile3.Text = "Arquivo: $($p.Name)"
            $lblProfileDesc3.Text = $p.Description
            $lblProfileDesc3.ForeColor = $fgText
            $btnViewCode3.Visible = $true
        }
    }
    $renderList3 = {
        $total = $script:FilteredProfiles3.Count; $totalPages = [Math]::Max(1, [Math]::Ceiling($total / $pageSize3))
        if ($script:CurrentPage3 -ge $totalPages) { $script:CurrentPage3 = $totalPages - 1 }
        if ($script:CurrentPage3 -lt 0) { $script:CurrentPage3 = 0 }
        $start = $script:CurrentPage3 * $pageSize3
        $script:SyncingList3 = $true
        for ($i = 0; $i -lt $pageSize3; $i++) {
            $idx = $start + $i; $rp = $rowPanels3[$i]; $rc = $rowChecks3[$i]; $rt = $rowTitles3[$i]
            if ($idx -lt $total) {
                $item = $script:FilteredProfiles3[$idx]; $rp.Visible = $true; $rp.Tag = $item; $rc.Tag = $item; $rt.Text = $item.Title
                $rc.Checked = [bool]$script:CheckedProfilesMap3[$item.Name]
                $isSel = ($null -ne $script:SelectedProfile3 -and $script:SelectedProfile3.Name -eq $item.Name)
                $rp.BackColor = if ($isSel) { $accent } else { $bgInput }; $rt.ForeColor = if ($isSel) { [System.Drawing.Color]::White } else { $fgText }
            }
            else { $rp.Visible = $false; $rp.Tag = $null; $rc.Tag = $null }
        }
        $script:SyncingList3 = $false
        $chkTotal = @($script:CheckedProfilesMap3.Values | Where-Object { $_ -eq $true }).Count
        $lblPageInfo3.Text = "$total perfil(is) encontrado(s)  |  $chkTotal marcado(s)"; $lblPageNum3.Text = "P$([char]0x00E1)g. $($script:CurrentPage3 + 1)/$totalPages"; $btnPrevPage3.Enabled = ($script:CurrentPage3 -gt 0); $btnNextPage3.Enabled = (($script:CurrentPage3 + 1) -lt $totalPages)
    }
    $applyFilter3 = {
        $q = $txtSearch3.Text.Trim().ToLower()
        if ([string]::IsNullOrWhiteSpace($q)) { $script:FilteredProfiles3 = @($script:OptimizationProfiles3) }
        else { $res = @(); foreach ($p in $script:OptimizationProfiles3) { if ($p.Title.ToLower().Contains($q) -or $p.Name.ToLower().Contains($q) -or $p.Description.ToLower().Contains($q)) { $res += $p } }; $script:FilteredProfiles3 = @($res) }
        $script:CurrentPage3 = 0; & $renderList3
    }
    for ($i = 0; $i -lt $pageSize3; $i++) {
        $onRowClick3 = { param($src, $e); $panel = if ($src -is [System.Windows.Forms.Panel]) { $src } else { $src.Parent }; $item = $panel.Tag; if ($null -eq $item) { return }; $script:SelectedProfile3 = $item; & $updateDetails3; & $renderList3; $lblStatus3.Text = "Visualizando: $($item.Title) [$($item.Name)]" }
        $rowPanels3[$i].Add_Click($onRowClick3); $rowTitles3[$i].Add_Click($onRowClick3)
        $rowChecks3[$i].Add_CheckedChanged({
                param($src, $e)
                if ($script:SyncingList3 -or $null -eq $src.Tag) { return }
                $it = $src.Tag
                $script:CheckedProfilesMap3[$it.Name] = $src.Checked
                $script:SelectedProfile3 = $it
                & $updateDetails3
                & $renderList3
                $chkCnt = @($script:CheckedProfilesMap3.Values | Where-Object { $_ -eq $true }).Count
                $lblStatus3.Text = "$chkCnt perfil(is) marcado(s) para execu$([char]0x00E7)$([char]0x00E3)o."
            })
    }
    $lblLoadingProfiles3 = New-Object System.Windows.Forms.Label
    $lblLoadingProfiles3.Text = "Aguarde, carregando perfis..."
    $lblLoadingProfiles3.Font = New-Object System.Drawing.Font("Segoe UI", 10.5, [System.Drawing.FontStyle]::Bold)
    $lblLoadingProfiles3.ForeColor = $accent
    $lblLoadingProfiles3.BackColor = $bgCard
    $lblLoadingProfiles3.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
    $lblLoadingProfiles3.Location = New-Object System.Drawing.Point(12, 95)
    $lblLoadingProfiles3.Size = New-Object System.Drawing.Size(466, 120)
    $lblLoadingProfiles3.Visible = $false
    $pnlList3.Controls.Add($lblLoadingProfiles3)

    $refreshProfiles3 = {
        $btnRefreshProfiles3.Enabled = $false
        $lblLoadingProfiles3.Visible = $true
        $lblLoadingProfiles3.BringToFront()
        $lblStatus3.Text = "Aguarde, carregando perfis .ps1..."
        $lblPageInfo3.Text = "Buscando perfis dispon$([char]0x00ED)veis..."
        [System.Windows.Forms.Application]::DoEvents()
        try {
            $script:AppLists3 = Get-DebloatAppLists
            $script:AllMsApps3 = @($script:AppLists3.Microsoft)
            $script:All3pApps3 = @($script:AppLists3.ThirdParty)
            $script:SelectedMsMap3 = @{}
            $script:Selected3pMap3 = @{}
            foreach ($a in $script:AllMsApps3) { $script:SelectedMsMap3[$a.Pattern] = $false }
            foreach ($a in $script:All3pApps3) { $script:Selected3pMap3[$a.Pattern] = $false }
            $script:SyncingList3 = $true
            $chkMsApps3.Checked = $false
            $chk3pApps3.Checked = $false
            $script:SyncingList3 = $false
            & $updateAppsUi3

            $script:OptimizationProfiles3 = @(Get-OptimizationProfiles); $script:SelectedProfile3 = $null; $script:CheckedProfilesMap3 = @{}; & $updateDetails3; & $applyFilter3
            if ($script:OptimizationProfiles3.Count -gt 0) { $lblSource3.Text = "$($script:OptimizationProfiles3[0].Source) ($($script:OptimizationProfiles3.Count))"; $lblStatus3.Text = "Perfis carregados. Marque os checkboxes desejados ou clique para ver detalhes." }
            else { $lblProfileDesc3.Text = if ($script:OptimizationProfileLoadError) { $script:OptimizationProfileLoadError } else { "Nenhum arquivo .ps1 encontrado na pasta 'scripts'." }; $lblStatus3.Text = "Nenhum perfil encontrado." }
            $script:ProfilesInitialized3 = $true
        }
        catch { $lblStatus3.Text = "Erro ao carregar perfis: $($_.Exception.Message)" } finally { $lblLoadingProfiles3.Visible = $false; $btnRefreshProfiles3.Enabled = $true }
    }

    $txtSearch3.Add_TextChanged({ & $applyFilter3 })
    $btnClearSel3.Add_Click({ $script:SelectedProfile3 = $null; $script:CheckedProfilesMap3 = @{}; if ($txtSearch3.Text -ne "") { $txtSearch3.Text = "" }; & $updateDetails3; & $renderList3; $lblStatus3.Text = "Sele$([char]0x00E7)$([char]0x00E3)o limpa." })
    $btnRefreshProfiles3.Add_Click({ & $refreshProfiles3 }); $btnPrevPage3.Add_Click({ $script:CurrentPage3--; & $renderList3 }); $btnNextPage3.Add_Click({ $script:CurrentPage3++; & $renderList3 })
    $btnViewCode3.Add_Click({
            if ($script:SelectedProfile3) {
                Show-ScriptCodeModal `
                    -ScriptTitle $script:SelectedProfile3.Title `
                    -ScriptFileName $script:SelectedProfile3.Name `
                    -ScriptCode $script:SelectedProfile3.Content `
                    -BgMain $bgMain -BgConsole $bgConsole -BgInput $bgInput `
                    -FgText $fgText -BorderCol $borderCol -Accent $accent `
                    -FontNorm $fontNorm -FontSec $fontSec -FontMono $fontMono `
                    -IsDark $isDark
            }
        })
    $chkMsApps3.Add_CheckedChanged({ if ($script:SyncingList3) { return }; if ($chkMsApps3.Checked) { $any = $false; foreach ($a in $script:AllMsApps3) { if ($script:SelectedMsMap3[$a.Pattern]) { $any = $true; break } }; if (-not $any) { foreach ($a in $script:AllMsApps3) { $script:SelectedMsMap3[$a.Pattern] = $true } } } else { foreach ($a in $script:AllMsApps3) { $script:SelectedMsMap3[$a.Pattern] = $false } }; & $updateAppsUi3 })
    $chk3pApps3.Add_CheckedChanged({ if ($script:SyncingList3) { return }; if ($chk3pApps3.Checked) { $any = $false; foreach ($a in $script:All3pApps3) { if ($script:Selected3pMap3[$a.Pattern]) { $any = $true; break } }; if (-not $any) { foreach ($a in $script:All3pApps3) { $script:Selected3pMap3[$a.Pattern] = $true } } } else { foreach ($a in $script:All3pApps3) { $script:Selected3pMap3[$a.Pattern] = $false } }; & $updateAppsUi3 })
    $openAppsModal3 = { param([string]$InitGrp); $changed = Show-DebloatAppsModal -IsDark $isDark -BgMain $bgMain -BgCard $bgCard -BgInput $bgInput -BgConsole $bgConsole -FgText $fgText -FgMuted $fgMuted -BorderCol $borderCol -Accent $accent -FontSec $fontSec -FontNorm $fontNorm -AllMsApps $script:AllMsApps3 -All3pApps $script:All3pApps3 -SelectedMsMap $script:SelectedMsMap3 -Selected3pMap $script:Selected3pMap3 -InitialGroup $InitGrp; if ($changed) { $msCnt = 0; foreach ($a in $script:AllMsApps3) { if ($script:SelectedMsMap3[$a.Pattern]) { $msCnt++ } }; $tpCnt = 0; foreach ($a in $script:All3pApps3) { if ($script:Selected3pMap3[$a.Pattern]) { $tpCnt++ } }; $script:SyncingList3 = $true; $chkMsApps3.Checked = ($msCnt -gt 0); $chk3pApps3.Checked = ($tpCnt -gt 0); $script:SyncingList3 = $false; & $updateAppsUi3; $lblStatus3.Text = "Sele$([char]0x00E7)$([char]0x00E3)o de apps atualizada ($msCnt Microsoft, $tpCnt Terceiros)." } }
    $btnMsApps3.Add_Click({ & $openAppsModal3 -InitGrp "MS" }); $btn3pApps3.Add_Click({ & $openAppsModal3 -InitGrp "3P" })
    $btnRunOpt3.Add_Click({
            $checkedProfiles = @($script:OptimizationProfiles3 | Where-Object { $script:CheckedProfilesMap3[$_.Name] -eq $true })
            $selMs = @(); if ($chkMsApps3.Checked) { foreach ($a in $script:AllMsApps3) { if ($script:SelectedMsMap3[$a.Pattern]) { $selMs += $a.Pattern } } }
            $sel3p = @(); if ($chk3pApps3.Checked) { foreach ($a in $script:All3pApps3) { if ($script:Selected3pMap3[$a.Pattern]) { $sel3p += $a.Pattern } } }
            if ($checkedProfiles.Count -eq 0 -and $selMs.Count -eq 0 -and $sel3p.Count -eq 0 -and -not $chkMas3.Checked) { $null = Show-ThemedMessageBox -Message "Marque pelo menos um perfil de otimiza$([char]0x00E7)$([char]0x00E3)o ou alguma op$([char]0x00E7)$([char]0x00E3)o inferior." -Title "Aviso" -Buttons "OK" -Icon "Warning" -Owner $form -IsDark $isDark; return }
            $profSummary = if ($checkedProfiles.Count -gt 0) { "`r`nPerfis marcados ($($checkedProfiles.Count)): " + (($checkedProfiles | ForEach-Object { $_.Title }) -join ", ") + "`r`n" } else { "" }
            $resp = Show-ThemedMessageBox -Message "Os perfis marcados e as op$([char]0x00E7)$([char]0x00F5)es inferiores ser$([char]0x00E3)o executados em uma nova janela do PowerShell.`r`n$profSummary`r`nDeseja continuar?" -Title "Confirmar Execu$([char]0x00E7)$([char]0x00E3)o" -Buttons "YesNo" -Icon "Question" -Owner $form -IsDark $isDark; if ($resp -ne [System.Windows.Forms.DialogResult]::Yes) { return }
            try { $tempOpt = New-OptimizationScriptFile -Profiles $checkedProfiles -SelectedMsApps $selMs -MsCommandBody $script:AppLists3.MicrosoftScript -Selected3pApps $sel3p -TpCommandBody $script:AppLists3.ThirdPartyScript -CreateRestorePoint $chkRestorePt3.Checked -RunMas $chkMas3.Checked -RestartExplorer $chkRestartExp3.Checked; Start-Process powershell.exe -ArgumentList @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "`"$tempOpt`""); $lblStatus3.Text = "Nova janela do PowerShell iniciada ($($checkedProfiles.Count) perfil(is))!" } catch { $null = Show-ThemedMessageBox -Message "Erro ao iniciar execu$([char]0x00E7)$([char]0x00E3)o: $($_.Exception.Message)" -Title "Erro" -Buttons "OK" -Icon "Error" -Owner $form -IsDark $isDark }
        })
    & $updateAppsUi3

    # ==========================================================================
    # ABA 3: INTERFACE E PERSONALIZACAO (REVERSIVEL + STATUS EM TEMPO REAL)
    # ==========================================================================
    $pnlTop4 = New-Object System.Windows.Forms.Panel
    $pnlTop4.Location = New-Object System.Drawing.Point(0, 0)
    $pnlTop4.Size = New-Object System.Drawing.Size(872, 60)
    $pnlTop4.BackColor = $bgCard
    & $addCardBorder $pnlTop4
    $tabPanel4.Controls.Add($pnlTop4)

    $lblTitle4 = New-Object System.Windows.Forms.Label
    $lblTitle4.Text = "Personaliza$([char]0x00E7)$([char]0x00E3)o e Interface do Windows"
    $lblTitle4.Font = $fontSec; $lblTitle4.ForeColor = $fgText
    $lblTitle4.Location = New-Object System.Drawing.Point(14, 10); $lblTitle4.AutoSize = $true
    $pnlTop4.Controls.Add($lblTitle4)

    $lblSub4 = New-Object System.Windows.Forms.Label
    $lblSub4.Text = "Alterne recursos visuais com 1 clique. Cada item l$([char]0x00EA) o estado atual do Registro e permite voltar ao padr$([char]0x00E3)o a qualquer momento."
    $lblSub4.ForeColor = $fgMuted
    $lblSub4.Location = New-Object System.Drawing.Point(14, 32); $lblSub4.AutoSize = $true
    $pnlTop4.Controls.Add($lblSub4)

    $pnlList4 = New-Object System.Windows.Forms.Panel
    $pnlList4.Location = New-Object System.Drawing.Point(0, 68)
    $pnlList4.Size = New-Object System.Drawing.Size(872, 404)
    $pnlList4.BackColor = $bgMain
    $tabPanel4.Controls.Add($pnlList4)

    $btnPrevPage4 = New-Object System.Windows.Forms.Button
    $btnPrevPage4.Text = "< Anterior"; $btnPrevPage4.BackColor = $bgInput; $btnPrevPage4.ForeColor = $fgText
    $btnPrevPage4.FlatStyle = "Flat"; $btnPrevPage4.FlatAppearance.BorderColor = $borderCol
    $btnPrevPage4.Location = New-Object System.Drawing.Point(0, 476); $btnPrevPage4.Size = New-Object System.Drawing.Size(96, 26)
    $tabPanel4.Controls.Add($btnPrevPage4)

    $lblPageNum4 = New-Object System.Windows.Forms.Label
    $lblPageNum4.Text = "P$([char]0x00E1)g. 1/1"; $lblPageNum4.ForeColor = $fgText; $lblPageNum4.Font = $fontSec
    $lblPageNum4.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
    $lblPageNum4.Location = New-Object System.Drawing.Point(100, 479); $lblPageNum4.Size = New-Object System.Drawing.Size(84, 20)
    $tabPanel4.Controls.Add($lblPageNum4)

    $btnNextPage4 = New-Object System.Windows.Forms.Button
    $btnNextPage4.Text = "Pr$([char]0x00F3)xima >"; $btnNextPage4.BackColor = $bgInput; $btnNextPage4.ForeColor = $fgText
    $btnNextPage4.FlatStyle = "Flat"; $btnNextPage4.FlatAppearance.BorderColor = $borderCol
    $btnNextPage4.Location = New-Object System.Drawing.Point(188, 476); $btnNextPage4.Size = New-Object System.Drawing.Size(96, 26)
    $tabPanel4.Controls.Add($btnNextPage4)

    $btnRestartExp4 = New-Object System.Windows.Forms.Button
    $btnRestartExp4.Text = "Reiniciar Explorer"; $btnRestartExp4.BackColor = $accent; $btnRestartExp4.ForeColor = [System.Drawing.Color]::White
    $btnRestartExp4.Font = $fontSec; $btnRestartExp4.FlatStyle = "Flat"; $btnRestartExp4.FlatAppearance.BorderSize = 0
    $btnRestartExp4.Location = New-Object System.Drawing.Point(0, 512); $btnRestartExp4.Size = New-Object System.Drawing.Size(190, 36)
    $tabPanel4.Controls.Add($btnRestartExp4)

    $btnRefresh4 = New-Object System.Windows.Forms.Button
    $btnRefresh4.Text = "Atualizar Status"; $btnRefresh4.BackColor = $bgInput; $btnRefresh4.ForeColor = $fgText
    $btnRefresh4.FlatStyle = "Flat"; $btnRefresh4.FlatAppearance.BorderColor = $borderCol
    $btnRefresh4.Location = New-Object System.Drawing.Point(202, 512); $btnRefresh4.Size = New-Object System.Drawing.Size(150, 36)
    $tabPanel4.Controls.Add($btnRefresh4)

    $lblStatus4 = New-Object System.Windows.Forms.Label
    $lblStatus4.Text = "Pronto. Clique em qualquer bot$([char]0x00E3)o acima para alternar."
    $lblStatus4.ForeColor = $fgMuted
    $lblStatus4.Location = New-Object System.Drawing.Point(366, 520); $lblStatus4.Size = New-Object System.Drawing.Size(506, 22)
    $tabPanel4.Controls.Add($lblStatus4)

    $uiTweaks4 = @(Get-InterfaceTweaksCatalog)
    $script:UiRows4 = @()
    $script:CurrentPage4 = 0
    $pageSize4 = 15

    $updateUiRow4 = {
        param($Row)
        $isActive = $false
        try { $isActive = [bool](& $Row.Tweak.TestScript) } catch {}
        $Row.IsActive = $isActive
        if ($isActive) {
            $Row.Badge.Text = $Row.Tweak.ActiveLabel
            $Row.Badge.ForeColor = $accentOk
            $Row.Button.Text = $Row.Tweak.DisableText
            $Row.Button.BackColor = $bgInput
            $Row.Button.ForeColor = $fgText
            $Row.Button.FlatAppearance.BorderSize = 1
            $Row.Button.FlatAppearance.BorderColor = $borderCol
        }
        else {
            $Row.Badge.Text = $Row.Tweak.DefaultLabel
            $Row.Badge.ForeColor = $fgMuted
            $Row.Button.Text = $Row.Tweak.EnableText
            $Row.Button.BackColor = $accent
            $Row.Button.ForeColor = [System.Drawing.Color]::White
            $Row.Button.FlatAppearance.BorderSize = 0
        }
    }

    $renderPage4 = {
        $total = $script:UiRows4.Count
        $totalPages = [Math]::Max(1, [Math]::Ceiling($total / $pageSize4))
        if ($script:CurrentPage4 -ge $totalPages) { $script:CurrentPage4 = $totalPages - 1 }
        if ($script:CurrentPage4 -lt 0) { $script:CurrentPage4 = 0 }
        $start = $script:CurrentPage4 * $pageSize4
        $end = $start + $pageSize4 - 1

        $cols4 = 3; $cardW4 = 282; $cardH4 = 74; $gapX4 = 13; $gapY4 = 8
        for ($idx = 0; $idx -lt $total; $idx++) {
            $r = $script:UiRows4[$idx]
            if ($idx -ge $start -and $idx -le $end) {
                $slot = $idx - $start
                $col = $slot % $cols4
                $row = [int][Math]::Floor($slot / $cols4)
                $r.Card.Location = New-Object System.Drawing.Point(($col * ($cardW4 + $gapX4)), ($row * ($cardH4 + $gapY4)))
                $r.Card.Visible = $true
            }
            else {
                $r.Card.Visible = $false
            }
        }
        $lblPageNum4.Text = "P$([char]0x00E1)g. $($script:CurrentPage4 + 1)/$totalPages"
        $btnPrevPage4.Enabled = ($script:CurrentPage4 -gt 0)
        $btnNextPage4.Enabled = (($script:CurrentPage4 + 1) -lt $totalPages)
        $hasMulti = ($totalPages -gt 1)
        $btnPrevPage4.Visible = $hasMulti
        $lblPageNum4.Visible = $hasMulti
        $btnNextPage4.Visible = $hasMulti
    }

    $refreshAllUi4 = {
        foreach ($r in $script:UiRows4) { & $updateUiRow4 -Row $r }
        & $renderPage4
    }

    foreach ($tw in $uiTweaks4) {
        $card = New-Object System.Windows.Forms.Panel
        $card.Location = New-Object System.Drawing.Point(0, 0)
        $card.Size = New-Object System.Drawing.Size(282, 74)
        $card.BackColor = $bgCard
        $card.Visible = $false
        & $addCardBorder $card
        $pnlList4.Controls.Add($card)

        $lblN = New-Object System.Windows.Forms.Label
        $lblN.Text = if ($tw.ShortName) { $tw.ShortName } else { $tw.Name }
        $lblN.Font = $fontSec; $lblN.ForeColor = $fgText
        $lblN.Location = New-Object System.Drawing.Point(12, 10); $lblN.Size = New-Object System.Drawing.Size(258, 20)
        $card.Controls.Add($lblN)

        $lblB = New-Object System.Windows.Forms.Label
        $lblB.Font = $fontSec
        $lblB.TextAlign = [System.Drawing.ContentAlignment]::MiddleLeft
        $lblB.Location = New-Object System.Drawing.Point(12, 40); $lblB.Size = New-Object System.Drawing.Size(130, 22)
        $card.Controls.Add($lblB)

        $btnA = New-Object System.Windows.Forms.Button
        $btnA.Font = $fontSec; $btnA.FlatStyle = "Flat"
        $btnA.Location = New-Object System.Drawing.Point(148, 36); $btnA.Size = New-Object System.Drawing.Size(122, 28)
        $card.Controls.Add($btnA)

        $script:GuiToolTip.SetToolTip($card, $tw.Description)
        $script:GuiToolTip.SetToolTip($lblN, $tw.Description)
        $script:GuiToolTip.SetToolTip($btnA, $tw.Description)

        $rowObj = [PSCustomObject]@{
            Card     = $card
            Tweak    = $tw
            Badge    = $lblB
            Button   = $btnA
            IsActive = $false
        }
        $btnA.Tag = $rowObj
        $btnA.Add_Click({
                param($s, $e)
                $r = $s.Tag
                try {
                    if ($r.IsActive) {
                        & $r.Tweak.DisableScript
                        $acao = "restaurado para o padr$([char]0x00E3)o"
                    }
                    else {
                        & $r.Tweak.EnableScript
                        $acao = "ativado"
                    }
                    & $updateUiRow4 -Row $r
                    $extra = if ($r.Tweak.RequiresExplorerRestart) { " (clique em 'Reiniciar Explorer' para aplicar)." } else { "." }
                    $lblStatus4.Text = "$($r.Tweak.Name): $acao$extra"
                }
                catch {
                    $lblStatus4.Text = "Erro ao alterar '$($r.Tweak.Name)': $($_.Exception.Message)"
                }
            })

        $script:UiRows4 += $rowObj
    }

    $btnPrevPage4.Add_Click({ $script:CurrentPage4--; & $renderPage4 })
    $btnNextPage4.Add_Click({ $script:CurrentPage4++; & $renderPage4 })

    $btnRestartExp4.Add_Click({
            $lblStatus4.Text = "Reiniciando Windows Explorer..."
            Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue
            Start-Sleep -Milliseconds 300
            Start-Process explorer.exe
            $lblStatus4.Text = "Windows Explorer reiniciado! Altera$([char]0x00E7)$([char]0x00F5)es aplicadas."
        })

    $btnRefresh4.Add_Click({
            & $refreshAllUi4
            $lblStatus4.Text = "Status atualizado a partir do Registro do Windows."
        })

    $script:UiInitialized4 = $false

    # ==========================================================================
    # ABA 4: SISTEMA (LAYOUT HIBRIDO 2x5 + 2 COLUNAS - WIN 10 / WIN 11)
    # ==========================================================================
    $fontStatus5 = New-Object System.Drawing.Font("Segoe UI", 8.5, [System.Drawing.FontStyle]::Bold)
    $pnlCardsArea5 = New-Object System.Windows.Forms.Panel
    $pnlCardsArea5.Location = New-Object System.Drawing.Point(0, 0)
    $pnlCardsArea5.Size = New-Object System.Drawing.Size(872, 474)
    $pnlCardsArea5.BackColor = $bgMain
    $tabPanel5.Controls.Add($pnlCardsArea5)

    # Card 1: Atalhos Rapidos de Manutencao (2x5 = 10 botoes)
    $pnlShortcuts5 = New-Object System.Windows.Forms.Panel
    $pnlShortcuts5.Size = New-Object System.Drawing.Size(872, 108)
    $pnlShortcuts5.BackColor = $bgCard
    $pnlCardsArea5.Controls.Add($pnlShortcuts5)

    $lblShortTitle5 = New-Object System.Windows.Forms.Label
    $lblShortTitle5.Text = "1. Atalhos R$([char]0x00E1)pidos de Manuten$([char]0x00E7)$([char]0x00E3)o"
    $lblShortTitle5.Font = $fontSec; $lblShortTitle5.ForeColor = $fgText
    $lblShortTitle5.Location = New-Object System.Drawing.Point(14, 10); $lblShortTitle5.AutoSize = $true
    $pnlShortcuts5.Controls.Add($lblShortTitle5)

    $lblShortState5 = New-Object System.Windows.Forms.Label
    $lblShortState5.Text = "Acesso Direto (Win 10 / Win 11)"
    $lblShortState5.Font = $fontSec; $lblShortState5.ForeColor = $accentOk
    $lblShortState5.TextAlign = [System.Drawing.ContentAlignment]::MiddleRight
    $lblShortState5.Location = New-Object System.Drawing.Point(400, 10); $lblShortState5.Size = New-Object System.Drawing.Size(458, 20)
    $pnlShortcuts5.Controls.Add($lblShortState5)

    $btnShortSvc5 = New-Object System.Windows.Forms.Button
    $btnShortSvc5.Text = "Servi$([char]0x00E7)os"; $btnShortSvc5.BackColor = $bgInput; $btnShortSvc5.ForeColor = $fgText
    $btnShortSvc5.Font = $fontSec; $btnShortSvc5.FlatStyle = "Flat"; $btnShortSvc5.FlatAppearance.BorderColor = $borderCol
    $btnShortSvc5.Location = New-Object System.Drawing.Point(14, 36); $btnShortSvc5.Size = New-Object System.Drawing.Size(164, 28)
    $pnlShortcuts5.Controls.Add($btnShortSvc5)

    $btnShortCtrl5 = New-Object System.Windows.Forms.Button
    $btnShortCtrl5.Text = "Painel de Controle"; $btnShortCtrl5.BackColor = $bgInput; $btnShortCtrl5.ForeColor = $fgText
    $btnShortCtrl5.Font = $fontSec; $btnShortCtrl5.FlatStyle = "Flat"; $btnShortCtrl5.FlatAppearance.BorderColor = $borderCol
    $btnShortCtrl5.Location = New-Object System.Drawing.Point(185, 36); $btnShortCtrl5.Size = New-Object System.Drawing.Size(164, 28)
    $pnlShortcuts5.Controls.Add($btnShortCtrl5)

    $btnShortDev5 = New-Object System.Windows.Forms.Button
    $btnShortDev5.Text = "Dispositivos"; $btnShortDev5.BackColor = $bgInput; $btnShortDev5.ForeColor = $fgText
    $btnShortDev5.Font = $fontSec; $btnShortDev5.FlatStyle = "Flat"; $btnShortDev5.FlatAppearance.BorderColor = $borderCol
    $btnShortDev5.Location = New-Object System.Drawing.Point(356, 36); $btnShortDev5.Size = New-Object System.Drawing.Size(164, 28)
    $pnlShortcuts5.Controls.Add($btnShortDev5)

    $btnShortTemp5 = New-Object System.Windows.Forms.Button
    $btnShortTemp5.Text = "Pasta Temp"; $btnShortTemp5.BackColor = $bgInput; $btnShortTemp5.ForeColor = $fgText
    $btnShortTemp5.Font = $fontSec; $btnShortTemp5.FlatStyle = "Flat"; $btnShortTemp5.FlatAppearance.BorderColor = $borderCol
    $btnShortTemp5.Location = New-Object System.Drawing.Point(527, 36); $btnShortTemp5.Size = New-Object System.Drawing.Size(164, 28)
    $pnlShortcuts5.Controls.Add($btnShortTemp5)

    $btnShortReg5 = New-Object System.Windows.Forms.Button
    $btnShortReg5.Text = "Editor de Registro"; $btnShortReg5.BackColor = $bgInput; $btnShortReg5.ForeColor = $fgText
    $btnShortReg5.Font = $fontSec; $btnShortReg5.FlatStyle = "Flat"; $btnShortReg5.FlatAppearance.BorderColor = $borderCol
    $btnShortReg5.Location = New-Object System.Drawing.Point(698, 36); $btnShortReg5.Size = New-Object System.Drawing.Size(164, 28)
    $pnlShortcuts5.Controls.Add($btnShortReg5)

    $btnShortProt5 = New-Object System.Windows.Forms.Button
    $btnShortProt5.Text = "Programas"; $btnShortProt5.BackColor = $bgInput; $btnShortProt5.ForeColor = $fgText
    $btnShortProt5.Font = $fontSec; $btnShortProt5.FlatStyle = "Flat"; $btnShortProt5.FlatAppearance.BorderColor = $borderCol
    $btnShortProt5.Location = New-Object System.Drawing.Point(14, 70); $btnShortProt5.Size = New-Object System.Drawing.Size(164, 28)
    $pnlShortcuts5.Controls.Add($btnShortProt5)

    $btnShortDisk5 = New-Object System.Windows.Forms.Button
    $btnShortDisk5.Text = "Gerenc. de Disco"; $btnShortDisk5.BackColor = $bgInput; $btnShortDisk5.ForeColor = $fgText
    $btnShortDisk5.Font = $fontSec; $btnShortDisk5.FlatStyle = "Flat"; $btnShortDisk5.FlatAppearance.BorderColor = $borderCol
    $btnShortDisk5.Location = New-Object System.Drawing.Point(185, 70); $btnShortDisk5.Size = New-Object System.Drawing.Size(164, 28)
    $pnlShortcuts5.Controls.Add($btnShortDisk5)

    $btnShortTask5 = New-Object System.Windows.Forms.Button
    $btnShortTask5.Text = "Agendador Tarefas"; $btnShortTask5.BackColor = $bgInput; $btnShortTask5.ForeColor = $fgText
    $btnShortTask5.Font = $fontSec; $btnShortTask5.FlatStyle = "Flat"; $btnShortTask5.FlatAppearance.BorderColor = $borderCol
    $btnShortTask5.Location = New-Object System.Drawing.Point(356, 70); $btnShortTask5.Size = New-Object System.Drawing.Size(164, 28)
    $pnlShortcuts5.Controls.Add($btnShortTask5)

    $btnShortMsCfg5 = New-Object System.Windows.Forms.Button
    $btnShortMsCfg5.Text = "Config. do Sistema"; $btnShortMsCfg5.BackColor = $bgInput; $btnShortMsCfg5.ForeColor = $fgText
    $btnShortMsCfg5.Font = $fontSec; $btnShortMsCfg5.FlatStyle = "Flat"; $btnShortMsCfg5.FlatAppearance.BorderColor = $borderCol
    $btnShortMsCfg5.Location = New-Object System.Drawing.Point(527, 70); $btnShortMsCfg5.Size = New-Object System.Drawing.Size(164, 28)
    $pnlShortcuts5.Controls.Add($btnShortMsCfg5)

    $btnShortNet5 = New-Object System.Windows.Forms.Button
    $btnShortNet5.Text = "Conex$([char]0x00F5)es de Rede"; $btnShortNet5.BackColor = $bgInput; $btnShortNet5.ForeColor = $fgText
    $btnShortNet5.Font = $fontSec; $btnShortNet5.FlatStyle = "Flat"; $btnShortNet5.FlatAppearance.BorderColor = $borderCol
    $btnShortNet5.Location = New-Object System.Drawing.Point(698, 70); $btnShortNet5.Size = New-Object System.Drawing.Size(164, 28)
    $pnlShortcuts5.Controls.Add($btnShortNet5)

    # Card 8 (Rodape Pag. 1): Plano de Energia (Faixa larga 872x72)
    $pnlPower5 = New-Object System.Windows.Forms.Panel
    $pnlPower5.Size = New-Object System.Drawing.Size(872, 72)
    $pnlPower5.BackColor = $bgCard
    $pnlCardsArea5.Controls.Add($pnlPower5)

    $lblPowerTitle5 = New-Object System.Windows.Forms.Label
    $lblPowerTitle5.Text = "14. Plano de Energia"
    $lblPowerTitle5.Font = $fontSec; $lblPowerTitle5.ForeColor = $fgText
    $lblPowerTitle5.Location = New-Object System.Drawing.Point(14, 8); $lblPowerTitle5.AutoSize = $true
    $pnlPower5.Controls.Add($lblPowerTitle5)

    $lblPowerState5 = New-Object System.Windows.Forms.Label
    $lblPowerState5.Text = "Atual: Detectando..."
    $lblPowerState5.Font = $fontStatus5; $lblPowerState5.ForeColor = $accentOk
    $lblPowerState5.TextAlign = [System.Drawing.ContentAlignment]::MiddleRight
    $lblPowerState5.Location = New-Object System.Drawing.Point(400, 8); $lblPowerState5.Size = New-Object System.Drawing.Size(458, 20)
    $pnlPower5.Controls.Add($lblPowerState5)

    $btnPowBal5 = New-Object System.Windows.Forms.Button
    $btnPowBal5.Text = "Equilibrado"; $btnPowBal5.Font = $fontSec; $btnPowBal5.FlatStyle = "Flat"
    $btnPowBal5.Location = New-Object System.Drawing.Point(14, 33); $btnPowBal5.Size = New-Object System.Drawing.Size(205, 28)
    $pnlPower5.Controls.Add($btnPowBal5)

    $btnPowHigh5 = New-Object System.Windows.Forms.Button
    $btnPowHigh5.Text = "Alto Desempenho"; $btnPowHigh5.Font = $fontSec; $btnPowHigh5.FlatStyle = "Flat"
    $btnPowHigh5.Location = New-Object System.Drawing.Point(227, 33); $btnPowHigh5.Size = New-Object System.Drawing.Size(205, 28)
    $pnlPower5.Controls.Add($btnPowHigh5)

    $btnPowUlt5 = New-Object System.Windows.Forms.Button
    $btnPowUlt5.Text = "Desempenho M$([char]0x00E1)ximo"; $btnPowUlt5.Font = $fontSec; $btnPowUlt5.FlatStyle = "Flat"
    $btnPowUlt5.Location = New-Object System.Drawing.Point(440, 33); $btnPowUlt5.Size = New-Object System.Drawing.Size(205, 28)
    $pnlPower5.Controls.Add($btnPowUlt5)

    $btnPowMore5 = New-Object System.Windows.Forms.Button
    $btnPowMore5.Text = "Mais Op$([char]0x00E7)$([char]0x00F5)es"; $btnPowMore5.BackColor = $bgInput; $btnPowMore5.ForeColor = $fgText
    $btnPowMore5.Font = $fontSec; $btnPowMore5.FlatStyle = "Flat"; $btnPowMore5.FlatAppearance.BorderColor = $borderCol
    $btnPowMore5.Location = New-Object System.Drawing.Point(653, 33); $btnPowMore5.Size = New-Object System.Drawing.Size(205, 28)
    $pnlPower5.Controls.Add($btnPowMore5)

    # Card 2: Windows Update
    $pnlUpd5 = New-Object System.Windows.Forms.Panel
    $pnlUpd5.Size = New-Object System.Drawing.Size(430, 84)
    $pnlUpd5.BackColor = $bgCard
    $pnlCardsArea5.Controls.Add($pnlUpd5)

    $lblUpdTitle5 = New-Object System.Windows.Forms.Label
    $lblUpdTitle5.Text = "2. Pol$([char]0x00ED)tica do Windows Update"
    $lblUpdTitle5.Font = $fontSec; $lblUpdTitle5.ForeColor = $fgText
    $lblUpdTitle5.Location = New-Object System.Drawing.Point(12, 6); $lblUpdTitle5.Size = New-Object System.Drawing.Size(406, 20)
    $pnlUpd5.Controls.Add($lblUpdTitle5)

    $lblUpdState5 = New-Object System.Windows.Forms.Label
    $lblUpdState5.Text = "Status: Detectando..."
    $lblUpdState5.Font = $fontStatus5; $lblUpdState5.ForeColor = $accentOk
    $lblUpdState5.Location = New-Object System.Drawing.Point(12, 27); $lblUpdState5.Size = New-Object System.Drawing.Size(406, 19)
    $pnlUpd5.Controls.Add($lblUpdState5)
    $lblUpdState5.BringToFront()

    $btnUpdDef5 = New-Object System.Windows.Forms.Button
    $btnUpdDef5.Text = "Padr$([char]0x00E3)o (Ativo)"; $btnUpdDef5.Font = $fontSec; $btnUpdDef5.FlatStyle = "Flat"
    $btnUpdDef5.Location = New-Object System.Drawing.Point(12, 49); $btnUpdDef5.Size = New-Object System.Drawing.Size(131, 27)
    $pnlUpd5.Controls.Add($btnUpdDef5)

    $btnUpdPause5 = New-Object System.Windows.Forms.Button
    $btnUpdPause5.Text = "Pausar 20a"; $btnUpdPause5.Font = $fontSec; $btnUpdPause5.FlatStyle = "Flat"
    $btnUpdPause5.Location = New-Object System.Drawing.Point(149, 49); $btnUpdPause5.Size = New-Object System.Drawing.Size(131, 27)
    $pnlUpd5.Controls.Add($btnUpdPause5)

    $btnUpdOpen5 = New-Object System.Windows.Forms.Button
    $btnUpdOpen5.Text = "Abrir Update"; $btnUpdOpen5.BackColor = $bgInput; $btnUpdOpen5.ForeColor = $fgText
    $btnUpdOpen5.Font = $fontSec; $btnUpdOpen5.FlatStyle = "Flat"; $btnUpdOpen5.FlatAppearance.BorderColor = $borderCol
    $btnUpdOpen5.Location = New-Object System.Drawing.Point(286, 49); $btnUpdOpen5.Size = New-Object System.Drawing.Size(132, 27)
    $pnlUpd5.Controls.Add($btnUpdOpen5)

    # Card 3: Windows Defender
    $pnlDef5 = New-Object System.Windows.Forms.Panel
    $pnlDef5.Size = New-Object System.Drawing.Size(430, 84)
    $pnlDef5.BackColor = $bgCard
    $pnlCardsArea5.Controls.Add($pnlDef5)

    $lblDefTitle5 = New-Object System.Windows.Forms.Label
    $lblDefTitle5.Text = "3. Windows Defender"
    $lblDefTitle5.Font = $fontSec; $lblDefTitle5.ForeColor = $fgText
    $lblDefTitle5.Location = New-Object System.Drawing.Point(12, 6); $lblDefTitle5.Size = New-Object System.Drawing.Size(406, 20)
    $pnlDef5.Controls.Add($lblDefTitle5)

    $lblDefState5 = New-Object System.Windows.Forms.Label
    $lblDefState5.Text = "Status: Detectando..."
    $lblDefState5.Font = $fontStatus5; $lblDefState5.ForeColor = $accentOk
    $lblDefState5.Location = New-Object System.Drawing.Point(12, 27); $lblDefState5.Size = New-Object System.Drawing.Size(406, 19)
    $pnlDef5.Controls.Add($lblDefState5)
    $lblDefState5.BringToFront()

    $btnDefOpen5 = New-Object System.Windows.Forms.Button
    $btnDefOpen5.Text = "Abrir Defender"; $btnDefOpen5.BackColor = $accent; $btnDefOpen5.ForeColor = [System.Drawing.Color]::White
    $btnDefOpen5.Font = $fontSec; $btnDefOpen5.FlatStyle = "Flat"; $btnDefOpen5.FlatAppearance.BorderSize = 0
    $btnDefOpen5.Location = New-Object System.Drawing.Point(12, 49); $btnDefOpen5.Size = New-Object System.Drawing.Size(200, 27)
    $pnlDef5.Controls.Add($btnDefOpen5)

    $btnDefCpu5 = New-Object System.Windows.Forms.Button
    $btnDefCpu5.Text = "CPU Scan (25%)"; $btnDefCpu5.BackColor = $bgInput; $btnDefCpu5.ForeColor = $fgText
    $btnDefCpu5.Font = $fontSec; $btnDefCpu5.FlatStyle = "Flat"; $btnDefCpu5.FlatAppearance.BorderColor = $borderCol
    $btnDefCpu5.Location = New-Object System.Drawing.Point(218, 49); $btnDefCpu5.Size = New-Object System.Drawing.Size(200, 27)
    $pnlDef5.Controls.Add($btnDefCpu5)

    # Card 12: Hibernacao e Inicializacao Rapida
    $pnlExtra5 = New-Object System.Windows.Forms.Panel
    $pnlExtra5.Size = New-Object System.Drawing.Size(430, 84)
    $pnlExtra5.BackColor = $bgCard
    $pnlCardsArea5.Controls.Add($pnlExtra5)

    $lblExtraTitle5 = New-Object System.Windows.Forms.Label
    $lblExtraTitle5.Text = "12. Hiberna$([char]0x00E7)$([char]0x00E3)o e Boot"
    $lblExtraTitle5.Font = $fontSec; $lblExtraTitle5.ForeColor = $fgText
    $lblExtraTitle5.Location = New-Object System.Drawing.Point(12, 6); $lblExtraTitle5.Size = New-Object System.Drawing.Size(406, 20)
    $pnlExtra5.Controls.Add($lblExtraTitle5)

    $lblExtraState5 = New-Object System.Windows.Forms.Label
    $lblExtraState5.Text = "Hiberna$([char]0x00E7)$([char]0x00E3)o: - | Inic. R$([char]0x00E1)pida: -"
    $lblExtraState5.Font = $fontStatus5; $lblExtraState5.ForeColor = $accentOk
    $lblExtraState5.Location = New-Object System.Drawing.Point(12, 27); $lblExtraState5.Size = New-Object System.Drawing.Size(406, 19)
    $pnlExtra5.Controls.Add($lblExtraState5)
    $lblExtraState5.BringToFront()

    $btnHib5 = New-Object System.Windows.Forms.Button
    $btnHib5.Text = "Alternar Hibern."; $btnHib5.BackColor = $bgInput; $btnHib5.ForeColor = $fgText
    $btnHib5.Font = $fontSec; $btnHib5.FlatStyle = "Flat"; $btnHib5.FlatAppearance.BorderColor = $borderCol
    $btnHib5.Location = New-Object System.Drawing.Point(12, 49); $btnHib5.Size = New-Object System.Drawing.Size(200, 27)
    $pnlExtra5.Controls.Add($btnHib5)

    $btnFastBoot5 = New-Object System.Windows.Forms.Button
    $btnFastBoot5.Text = "Inic. R$([char]0x00E1)pida"; $btnFastBoot5.BackColor = $bgInput; $btnFastBoot5.ForeColor = $fgText
    $btnFastBoot5.Font = $fontSec; $btnFastBoot5.FlatStyle = "Flat"; $btnFastBoot5.FlatAppearance.BorderColor = $borderCol
    $btnFastBoot5.Location = New-Object System.Drawing.Point(218, 49); $btnFastBoot5.Size = New-Object System.Drawing.Size(200, 27)
    $pnlExtra5.Controls.Add($btnFastBoot5)

    # Card 11: Controle de Conta de Usuario (UAC)
    $pnlUac5 = New-Object System.Windows.Forms.Panel
    $pnlUac5.Size = New-Object System.Drawing.Size(430, 84)
    $pnlUac5.BackColor = $bgCard
    $pnlCardsArea5.Controls.Add($pnlUac5)

    $lblUacTitle5 = New-Object System.Windows.Forms.Label
    $lblUacTitle5.Text = "11. Controle de Conta (UAC)"
    $lblUacTitle5.Font = $fontSec; $lblUacTitle5.ForeColor = $fgText
    $lblUacTitle5.Location = New-Object System.Drawing.Point(12, 6); $lblUacTitle5.Size = New-Object System.Drawing.Size(406, 20)
    $pnlUac5.Controls.Add($lblUacTitle5)

    $lblUacState5 = New-Object System.Windows.Forms.Label
    $lblUacState5.Text = "Status: Detectando..."
    $lblUacState5.Font = $fontStatus5; $lblUacState5.ForeColor = $accentOk
    $lblUacState5.Location = New-Object System.Drawing.Point(12, 27); $lblUacState5.Size = New-Object System.Drawing.Size(406, 19)
    $pnlUac5.Controls.Add($lblUacState5)
    $lblUacState5.BringToFront()

    $btnUacOn5 = New-Object System.Windows.Forms.Button
    $btnUacOn5.Text = "Ativar (Padr$([char]0x00E3)o)"; $btnUacOn5.Font = $fontSec; $btnUacOn5.FlatStyle = "Flat"
    $btnUacOn5.Location = New-Object System.Drawing.Point(12, 49); $btnUacOn5.Size = New-Object System.Drawing.Size(200, 27)
    $pnlUac5.Controls.Add($btnUacOn5)

    $btnUacOff5 = New-Object System.Windows.Forms.Button
    $btnUacOff5.Text = "Silenciar Avisos"; $btnUacOff5.Font = $fontSec; $btnUacOff5.FlatStyle = "Flat"
    $btnUacOff5.Location = New-Object System.Drawing.Point(218, 49); $btnUacOff5.Size = New-Object System.Drawing.Size(200, 27)
    $pnlUac5.Controls.Add($btnUacOff5)

    # Card 10: Manutencao e Reparo Rapido do Windows
    $pnlRep5 = New-Object System.Windows.Forms.Panel
    $pnlRep5.Size = New-Object System.Drawing.Size(430, 84)
    $pnlRep5.BackColor = $bgCard
    $pnlCardsArea5.Controls.Add($pnlRep5)

    $lblRepTitle5 = New-Object System.Windows.Forms.Label
    $lblRepTitle5.Text = "8. Manuten$([char]0x00E7)$([char]0x00E3)o e Reparo"
    $lblRepTitle5.Font = $fontSec; $lblRepTitle5.ForeColor = $fgText
    $lblRepTitle5.Location = New-Object System.Drawing.Point(12, 6); $lblRepTitle5.Size = New-Object System.Drawing.Size(406, 20)
    $pnlRep5.Controls.Add($lblRepTitle5)

    $lblRepState5 = New-Object System.Windows.Forms.Label
    $lblRepState5.Text = "Ferramentas Nativas"
    $lblRepState5.Font = $fontStatus5; $lblRepState5.ForeColor = $fgMuted
    $lblRepState5.Location = New-Object System.Drawing.Point(12, 27); $lblRepState5.Size = New-Object System.Drawing.Size(406, 19)
    $pnlRep5.Controls.Add($lblRepState5)
    $lblRepState5.BringToFront()

    $btnCleanTemp5 = New-Object System.Windows.Forms.Button
    $btnCleanTemp5.Text = "Limpar Temp"; $btnCleanTemp5.BackColor = $bgInput; $btnCleanTemp5.ForeColor = $fgText
    $btnCleanTemp5.Font = $fontSec; $btnCleanTemp5.FlatStyle = "Flat"; $btnCleanTemp5.FlatAppearance.BorderColor = $borderCol
    $btnCleanTemp5.Location = New-Object System.Drawing.Point(12, 49); $btnCleanTemp5.Size = New-Object System.Drawing.Size(131, 27)
    $pnlRep5.Controls.Add($btnCleanTemp5)

    $btnSfc5 = New-Object System.Windows.Forms.Button
    $btnSfc5.Text = "SFC Scannow"; $btnSfc5.BackColor = $bgInput; $btnSfc5.ForeColor = $fgText
    $btnSfc5.Font = $fontSec; $btnSfc5.FlatStyle = "Flat"; $btnSfc5.FlatAppearance.BorderColor = $borderCol
    $btnSfc5.Location = New-Object System.Drawing.Point(149, 49); $btnSfc5.Size = New-Object System.Drawing.Size(131, 27)
    $pnlRep5.Controls.Add($btnSfc5)

    $btnDism5 = New-Object System.Windows.Forms.Button
    $btnDism5.Text = "DISM Repair"; $btnDism5.BackColor = $bgInput; $btnDism5.ForeColor = $fgText
    $btnDism5.Font = $fontSec; $btnDism5.FlatStyle = "Flat"; $btnDism5.FlatAppearance.BorderColor = $borderCol
    $btnDism5.Location = New-Object System.Drawing.Point(286, 49); $btnDism5.Size = New-Object System.Drawing.Size(132, 27)
    $pnlRep5.Controls.Add($btnDism5)

    # Card 4 (Pag. 1): Ponto de Restauracao
    $pnlRp5 = New-Object System.Windows.Forms.Panel
    $pnlRp5.Size = New-Object System.Drawing.Size(430, 84)
    $pnlRp5.BackColor = $bgCard
    $pnlCardsArea5.Controls.Add($pnlRp5)

    $lblRpTitle5 = New-Object System.Windows.Forms.Label
    $lblRpTitle5.Text = "4. Ponto de Restaura$([char]0x00E7)$([char]0x00E3)o"
    $lblRpTitle5.Font = $fontSec; $lblRpTitle5.ForeColor = $fgText
    $lblRpTitle5.Location = New-Object System.Drawing.Point(12, 6)
    $lblRpTitle5.Size = New-Object System.Drawing.Size(406, 20)
    $pnlRp5.Controls.Add($lblRpTitle5)

    $lblRpState5 = New-Object System.Windows.Forms.Label
    $lblRpState5.Text = "$([char]0x00DA)ltimo: Detectando..."
    $lblRpState5.Font = $fontStatus5; $lblRpState5.ForeColor = $accentOk
    $lblRpState5.Location = New-Object System.Drawing.Point(12, 27)
    $lblRpState5.Size = New-Object System.Drawing.Size(406, 19)
    $pnlRp5.Controls.Add($lblRpState5)

    $btnRestorePt5 = New-Object System.Windows.Forms.Button
    $btnRestorePt5.Text = "Criar Ponto"; $btnRestorePt5.Font = $fontSec; $btnRestorePt5.FlatStyle = "Flat"
    $btnRestorePt5.BackColor = $bgInput; $btnRestorePt5.ForeColor = $fgText
    $btnRestorePt5.FlatAppearance.BorderColor = $borderCol
    $btnRestorePt5.Location = New-Object System.Drawing.Point(12, 49)
    $btnRestorePt5.Size = New-Object System.Drawing.Size(200, 27)
    $pnlRp5.Controls.Add($btnRestorePt5)

    $btnRpOpen5 = New-Object System.Windows.Forms.Button
    $btnRpOpen5.Text = "Restaurar / Prote$([char]0x00E7)$([char]0x00E3)o"; $btnRpOpen5.Font = $fontSec; $btnRpOpen5.FlatStyle = "Flat"
    $btnRpOpen5.BackColor = $bgInput; $btnRpOpen5.ForeColor = $fgText
    $btnRpOpen5.FlatAppearance.BorderColor = $borderCol
    $btnRpOpen5.Location = New-Object System.Drawing.Point(218, 49)
    $btnRpOpen5.Size = New-Object System.Drawing.Size(200, 27)
    $pnlRp5.Controls.Add($btnRpOpen5)

    # Card 5 (Pag. 1): Boot e Recuperacao
    $pnlBoot5 = New-Object System.Windows.Forms.Panel
    $pnlBoot5.Size = New-Object System.Drawing.Size(430, 84)
    $pnlBoot5.BackColor = $bgCard
    $pnlCardsArea5.Controls.Add($pnlBoot5)

    $lblBootTitle5 = New-Object System.Windows.Forms.Label
    $lblBootTitle5.Text = "5. Boot e Recupera$([char]0x00E7)$([char]0x00E3)o"
    $lblBootTitle5.Font = $fontSec; $lblBootTitle5.ForeColor = $fgText
    $lblBootTitle5.Location = New-Object System.Drawing.Point(12, 6)
    $lblBootTitle5.Size = New-Object System.Drawing.Size(406, 20)
    $pnlBoot5.Controls.Add($lblBootTitle5)

    $lblBootState5 = New-Object System.Windows.Forms.Label
    $lblBootState5.Text = "Modo: Detectando..."
    $lblBootState5.Font = $fontStatus5; $lblBootState5.ForeColor = $accentOk
    $lblBootState5.Location = New-Object System.Drawing.Point(12, 27)
    $lblBootState5.Size = New-Object System.Drawing.Size(406, 19)
    $pnlBoot5.Controls.Add($lblBootState5)

    $btnBootBios5 = New-Object System.Windows.Forms.Button
    $btnBootBios5.Text = "Reiniciar p/ BIOS"; $btnBootBios5.Font = $fontSec; $btnBootBios5.FlatStyle = "Flat"
    $btnBootBios5.BackColor = $bgInput; $btnBootBios5.ForeColor = $fgText
    $btnBootBios5.FlatAppearance.BorderColor = $borderCol
    $btnBootBios5.Location = New-Object System.Drawing.Point(12, 49)
    $btnBootBios5.Size = New-Object System.Drawing.Size(200, 27)
    $pnlBoot5.Controls.Add($btnBootBios5)

    $btnBootWinre5 = New-Object System.Windows.Forms.Button
    $btnBootWinre5.Text = "Op$([char]0x00E7)$([char]0x00F5)es Avan$([char]0x00E7). WinRE"; $btnBootWinre5.Font = $fontSec; $btnBootWinre5.FlatStyle = "Flat"
    $btnBootWinre5.BackColor = $bgInput; $btnBootWinre5.ForeColor = $fgText
    $btnBootWinre5.FlatAppearance.BorderColor = $borderCol
    $btnBootWinre5.Location = New-Object System.Drawing.Point(218, 49)
    $btnBootWinre5.Size = New-Object System.Drawing.Size(200, 27)
    $pnlBoot5.Controls.Add($btnBootWinre5)

    # Card 6 (Pag. 1): Impressao e Spooler
    $pnlSpool5 = New-Object System.Windows.Forms.Panel
    $pnlSpool5.Size = New-Object System.Drawing.Size(430, 84)
    $pnlSpool5.BackColor = $bgCard
    $pnlCardsArea5.Controls.Add($pnlSpool5)

    $lblSpoolTitle5 = New-Object System.Windows.Forms.Label
    $lblSpoolTitle5.Text = "6. Impress$([char]0x00E3)o e Spooler"
    $lblSpoolTitle5.Font = $fontSec; $lblSpoolTitle5.ForeColor = $fgText
    $lblSpoolTitle5.Location = New-Object System.Drawing.Point(12, 6)
    $lblSpoolTitle5.Size = New-Object System.Drawing.Size(406, 20)
    $pnlSpool5.Controls.Add($lblSpoolTitle5)

    $lblSpoolState5 = New-Object System.Windows.Forms.Label
    $lblSpoolState5.Text = "Servi$([char]0x00E7)o: Detectando..."
    $lblSpoolState5.Font = $fontStatus5; $lblSpoolState5.ForeColor = $accentOk
    $lblSpoolState5.Location = New-Object System.Drawing.Point(12, 27)
    $lblSpoolState5.Size = New-Object System.Drawing.Size(406, 19)
    $pnlSpool5.Controls.Add($lblSpoolState5)

    $btnSpoolToggle5 = New-Object System.Windows.Forms.Button
    $btnSpoolToggle5.Text = "Ligar / Deslig."; $btnSpoolToggle5.Font = $fontSec; $btnSpoolToggle5.FlatStyle = "Flat"
    $btnSpoolToggle5.BackColor = $bgInput; $btnSpoolToggle5.ForeColor = $fgText; $btnSpoolToggle5.FlatAppearance.BorderColor = $borderCol
    $btnSpoolToggle5.Location = New-Object System.Drawing.Point(12, 49); $btnSpoolToggle5.Size = New-Object System.Drawing.Size(131, 27)
    $pnlSpool5.Controls.Add($btnSpoolToggle5)

    $btnSpoolRestart5 = New-Object System.Windows.Forms.Button
    $btnSpoolRestart5.Text = "Reiniciar"; $btnSpoolRestart5.Font = $fontSec; $btnSpoolRestart5.FlatStyle = "Flat"
    $btnSpoolRestart5.BackColor = $bgInput; $btnSpoolRestart5.ForeColor = $fgText; $btnSpoolRestart5.FlatAppearance.BorderColor = $borderCol
    $btnSpoolRestart5.Location = New-Object System.Drawing.Point(149, 49); $btnSpoolRestart5.Size = New-Object System.Drawing.Size(131, 27)
    $pnlSpool5.Controls.Add($btnSpoolRestart5)

    $btnSpoolClear5 = New-Object System.Windows.Forms.Button
    $btnSpoolClear5.Text = "Limpar Fila"; $btnSpoolClear5.Font = $fontSec; $btnSpoolClear5.FlatStyle = "Flat"
    $btnSpoolClear5.BackColor = $bgInput; $btnSpoolClear5.ForeColor = $fgText; $btnSpoolClear5.FlatAppearance.BorderColor = $borderCol
    $btnSpoolClear5.Location = New-Object System.Drawing.Point(286, 49); $btnSpoolClear5.Size = New-Object System.Drawing.Size(132, 27)
    $pnlSpool5.Controls.Add($btnSpoolClear5)

    # Card 7 (Pag. 1): Contas e Usuarios Locais
    $pnlUsers5 = New-Object System.Windows.Forms.Panel
    $pnlUsers5.Size = New-Object System.Drawing.Size(430, 84)
    $pnlUsers5.BackColor = $bgCard
    $pnlCardsArea5.Controls.Add($pnlUsers5)

    $lblUsersTitle5 = New-Object System.Windows.Forms.Label
    $lblUsersTitle5.Text = "7. Contas e Usu$([char]0x00E1)rios Locais"
    $lblUsersTitle5.Font = $fontSec; $lblUsersTitle5.ForeColor = $fgText
    $lblUsersTitle5.Location = New-Object System.Drawing.Point(12, 6)
    $lblUsersTitle5.Size = New-Object System.Drawing.Size(406, 20)
    $pnlUsers5.Controls.Add($lblUsersTitle5)

    $lblUsersState5 = New-Object System.Windows.Forms.Label
    $lblUsersState5.Text = "Contas Ativas: Detectando..."
    $lblUsersState5.Font = $fontStatus5; $lblUsersState5.ForeColor = $accentOk
    $lblUsersState5.Location = New-Object System.Drawing.Point(12, 27)
    $lblUsersState5.Size = New-Object System.Drawing.Size(406, 19)
    $pnlUsers5.Controls.Add($lblUsersState5)

    $btnUserCreate5 = New-Object System.Windows.Forms.Button
    $btnUserCreate5.Text = "Criar Usu$([char]0x00E1)rio"; $btnUserCreate5.Font = $fontSec; $btnUserCreate5.FlatStyle = "Flat"
    $btnUserCreate5.BackColor = $bgInput; $btnUserCreate5.ForeColor = $fgText; $btnUserCreate5.FlatAppearance.BorderColor = $borderCol
    $btnUserCreate5.Location = New-Object System.Drawing.Point(12, 49); $btnUserCreate5.Size = New-Object System.Drawing.Size(200, 27)
    $pnlUsers5.Controls.Add($btnUserCreate5)

    $btnUserManage5 = New-Object System.Windows.Forms.Button
    $btnUserManage5.Text = "Gerenciar Usu$([char]0x00E1)rios"; $btnUserManage5.Font = $fontSec; $btnUserManage5.FlatStyle = "Flat"
    $btnUserManage5.BackColor = $bgInput; $btnUserManage5.ForeColor = $fgText; $btnUserManage5.FlatAppearance.BorderColor = $borderCol
    $btnUserManage5.Location = New-Object System.Drawing.Point(218, 49); $btnUserManage5.Size = New-Object System.Drawing.Size(200, 27)
    $pnlUsers5.Controls.Add($btnUserManage5)

    # Card 9 (Pag. 2): Limpeza Profunda e Disco
    $pnlClean5 = New-Object System.Windows.Forms.Panel
    $pnlClean5.Size = New-Object System.Drawing.Size(430, 84)
    $pnlClean5.BackColor = $bgCard
    $pnlCardsArea5.Controls.Add($pnlClean5)

    $lblCleanTitle5 = New-Object System.Windows.Forms.Label
    $lblCleanTitle5.Text = "10. Limpeza Profunda e Disco"
    $lblCleanTitle5.Font = $fontSec; $lblCleanTitle5.ForeColor = $fgText
    $lblCleanTitle5.Location = New-Object System.Drawing.Point(12, 6)
    $lblCleanTitle5.Size = New-Object System.Drawing.Size(406, 20)
    $pnlClean5.Controls.Add($lblCleanTitle5)

    $lblCleanState5 = New-Object System.Windows.Forms.Label
    $lblCleanState5.Text = "Livre: Detectando..."
    $lblCleanState5.Font = $fontStatus5; $lblCleanState5.ForeColor = $accentOk
    $lblCleanState5.Location = New-Object System.Drawing.Point(12, 27)
    $lblCleanState5.Size = New-Object System.Drawing.Size(406, 19)
    $pnlClean5.Controls.Add($lblCleanState5)

    $btnCleanMgr5 = New-Object System.Windows.Forms.Button
    $btnCleanMgr5.Text = "Limpeza de Disco"; $btnCleanMgr5.Font = $fontSec; $btnCleanMgr5.FlatStyle = "Flat"
    $btnCleanMgr5.BackColor = $bgInput; $btnCleanMgr5.ForeColor = $fgText; $btnCleanMgr5.FlatAppearance.BorderColor = $borderCol
    $btnCleanMgr5.Location = New-Object System.Drawing.Point(12, 49); $btnCleanMgr5.Size = New-Object System.Drawing.Size(200, 27)
    $pnlClean5.Controls.Add($btnCleanMgr5)

    $btnCleanWinsxs5 = New-Object System.Windows.Forms.Button
    $btnCleanWinsxs5.Text = "Limpar WinSxS"; $btnCleanWinsxs5.Font = $fontSec; $btnCleanWinsxs5.FlatStyle = "Flat"
    $btnCleanWinsxs5.BackColor = $bgInput; $btnCleanWinsxs5.ForeColor = $fgText; $btnCleanWinsxs5.FlatAppearance.BorderColor = $borderCol
    $btnCleanWinsxs5.Location = New-Object System.Drawing.Point(218, 49); $btnCleanWinsxs5.Size = New-Object System.Drawing.Size(200, 27)
    $pnlClean5.Controls.Add($btnCleanWinsxs5)

    # Card 13 (Rodape Pag. 2): Chave de Ativacao e Licenca do Windows
    $pnlKey5 = New-Object System.Windows.Forms.Panel
    $pnlKey5.Size = New-Object System.Drawing.Size(872, 72)
    $pnlKey5.BackColor = $bgCard
    $pnlCardsArea5.Controls.Add($pnlKey5)

    $lblKeyTitle5 = New-Object System.Windows.Forms.Label
    $lblKeyTitle5.Text = "15. Chave de Ativa$([char]0x00E7)$([char]0x00E3)o e Licen$([char]0x00E7)a do Windows"
    $lblKeyTitle5.Font = $fontSec; $lblKeyTitle5.ForeColor = $fgText
    $lblKeyTitle5.Location = New-Object System.Drawing.Point(14, 8); $lblKeyTitle5.AutoSize = $true
    $pnlKey5.Controls.Add($lblKeyTitle5)

    $lblKeyState5 = New-Object System.Windows.Forms.Label
    $lblKeyState5.Text = "Licen$([char]0x00E7)a: Detectando..."
    $lblKeyState5.Font = $fontSec; $lblKeyState5.ForeColor = $accentOk
    $lblKeyState5.TextAlign = [System.Drawing.ContentAlignment]::MiddleRight
    $lblKeyState5.Location = New-Object System.Drawing.Point(400, 8); $lblKeyState5.Size = New-Object System.Drawing.Size(458, 21)
    $pnlKey5.Controls.Add($lblKeyState5)

    $btnCopyBiosKey5 = New-Object System.Windows.Forms.Button
    $btnCopyBiosKey5.Text = "Copiar Chave BIOS (OEM)"; $btnCopyBiosKey5.BackColor = $bgInput; $btnCopyBiosKey5.ForeColor = $fgText
    $btnCopyBiosKey5.Font = $fontSec; $btnCopyBiosKey5.FlatStyle = "Flat"; $btnCopyBiosKey5.FlatAppearance.BorderColor = $borderCol
    $btnCopyBiosKey5.Location = New-Object System.Drawing.Point(14, 33); $btnCopyBiosKey5.Size = New-Object System.Drawing.Size(214, 28)
    $pnlKey5.Controls.Add($btnCopyBiosKey5)

    $btnCopySysKey5 = New-Object System.Windows.Forms.Button
    $btnCopySysKey5.Text = "Copiar Chave do Sistema"; $btnCopySysKey5.BackColor = $bgInput; $btnCopySysKey5.ForeColor = $fgText
    $btnCopySysKey5.Font = $fontSec; $btnCopySysKey5.FlatStyle = "Flat"; $btnCopySysKey5.FlatAppearance.BorderColor = $borderCol
    $btnCopySysKey5.Location = New-Object System.Drawing.Point(236, 33); $btnCopySysKey5.Size = New-Object System.Drawing.Size(214, 28)
    $pnlKey5.Controls.Add($btnCopySysKey5)

    $lblKeyInfo5 = New-Object System.Windows.Forms.Label
    $lblKeyInfo5.Text = "BIOS (OEM): Detectando...`r`nSistema: Detectando..."
    $lblKeyInfo5.Font = $fontStatus5
    $lblKeyInfo5.ForeColor = $fgMuted
    $lblKeyInfo5.TextAlign = [System.Drawing.ContentAlignment]::MiddleLeft
    $lblKeyInfo5.Location = New-Object System.Drawing.Point(464, 29); $lblKeyInfo5.Size = New-Object System.Drawing.Size(394, 38)
    $pnlKey5.Controls.Add($lblKeyInfo5)

    # ToolTips de todos os botoes da Aba Sistema
    $script:GuiToolTip.SetToolTip($btnShortSvc5, "Abre o Gerenciador de Servi$([char]0x00E7)os do Windows (services.msc).")
    $script:GuiToolTip.SetToolTip($btnShortCtrl5, "Abre o Painel de Controle cl$([char]0x00E1)ssico (control.exe).")
    $script:GuiToolTip.SetToolTip($btnShortDev5, "Abre o Gerenciador de Dispositivos (devmgmt.msc).")
    $script:GuiToolTip.SetToolTip($btnShortTemp5, "Abre a pasta de arquivos tempor$([char]0x00E1)rios do usu$([char]0x00E1)rio (%TEMP%).")
    $script:GuiToolTip.SetToolTip($btnShortReg5, "Abre o Editor de Registro do Windows (regedit.exe).")
    $script:GuiToolTip.SetToolTip($btnShortProt5, "Abre Programas e Recursos para desinstalar programas (appwiz.cpl).")
    $script:GuiToolTip.SetToolTip($btnPowMore5, "Abre as Op$([char]0x00E7)$([char]0x00F5)es de Energia cl$([char]0x00E1)ssicas do Painel de Controle (powercfg.cpl).")
    $script:GuiToolTip.SetToolTip($btnRpOpen5, "Abre a janela oficial de Prote$([char]0x00E7)$([char]0x00E3)o e Restaura$([char]0x00E7)$([char]0x00E3)o do Sistema.")
    $script:GuiToolTip.SetToolTip($btnBootBios5, "Reinicia o computador direto no setup UEFI / BIOS.")
    $script:GuiToolTip.SetToolTip($btnBootWinre5, "Reinicia nas Op$([char]0x00E7)$([char]0x00F5)es Avan$([char]0x00E7)adas de Recupera$([char]0x00E7)$([char]0x00E3)o (WinRE / Modo Seguro).")
    $script:GuiToolTip.SetToolTip($btnSpoolToggle5, "Inicia ou para o servi$([char]0x00E7)o Spooler de Impress$([char]0x00E3)o.")
    $script:GuiToolTip.SetToolTip($btnSpoolRestart5, "Reinicia o servi$([char]0x00E7)o Spooler de Impress$([char]0x00E3)o.")
    $script:GuiToolTip.SetToolTip($btnSpoolClear5, "Para o Spooler, limpa documentos presos na fila e religa o servi$([char]0x00E7)o.")
    $script:GuiToolTip.SetToolTip($btnUserCreate5, "Abre o modal para criar um novo usu$([char]0x00E1)rio local (com ou sem senha).")
    $script:GuiToolTip.SetToolTip($btnUserManage5, "Abre o gerenciador de contas locais para editar permiss$([char]0x00E3)o, status, senha ou excluir.")
    $script:GuiToolTip.SetToolTip($btnCleanMgr5, "Abre a Limpeza de Disco nativa do Windows (cleanmgr.exe).")
    $script:GuiToolTip.SetToolTip($btnCleanWinsxs5, "Limpa componentes antigos de atualiza$([char]0x00E7)$([char]0x00F5)es na pasta WinSxS via DISM.")
    $script:GuiToolTip.SetToolTip($btnShortDisk5, "Abre o Gerenciamento de Disco para parti$([char]0x00E7)$([char]0x00F5)es e volumes (diskmgmt.msc).")
    $script:GuiToolTip.SetToolTip($btnShortTask5, "Abre o Agendador de Tarefas do Windows (taskschd.msc).")
    $script:GuiToolTip.SetToolTip($btnShortMsCfg5, "Abre a Configura$([char]0x00E7)$([char]0x00E3)o do Sistema para boot e inicializa$([char]0x00E7)$([char]0x00E3)o (msconfig.exe).")
    $script:GuiToolTip.SetToolTip($btnShortNet5, "Abre as Conex$([char]0x00F5)es de Rede para adaptadores e IP (ncpa.cpl).")

    $script:GuiToolTip.SetToolTip($btnUpdDef5, "Restaura o comportamento padr$([char]0x00E3)o do Windows Update (ativo).")
    $script:GuiToolTip.SetToolTip($btnUpdPause5, "Aplica pausa oficial de 20 anos (at$([char]0x00E9) 2046) sem religar sozinho.")
    $script:GuiToolTip.SetToolTip($btnUpdOpen5, "Abre a p$([char]0x00E1)gina do Windows Update nas Configura$([char]0x00E7)$([char]0x00F5)es.")
    $script:GuiToolTip.SetToolTip($btnPowBal5, "Ativa o plano Equilibrado (Balanced) via powercfg.")
    $script:GuiToolTip.SetToolTip($btnPowHigh5, "Cria (se necess$([char]0x00E1)rio) e ativa o plano Alto Desempenho via powercfg.")
    $script:GuiToolTip.SetToolTip($btnPowUlt5, "Cria (se necess$([char]0x00E1)rio) e ativa o plano Desempenho M$([char]0x00E1)ximo (Ultimate).")
    $script:GuiToolTip.SetToolTip($btnDefOpen5, "Abre o Windows Defender (Prote$([char]0x00E7)$([char]0x00E3)o contra V$([char]0x00ED)rus) para alternar Tempo Real ou Tamper Protection.")
    $script:GuiToolTip.SetToolTip($btnDefCpu5, "Alterna o limite m$([char]0x00E9)dio de CPU durante varreduras do Defender entre 25% e 50% (padr$([char]0x00E3)o).")
    $script:GuiToolTip.SetToolTip($btnHib5, "Ativa ou desativa a Hiberna$([char]0x00E7)$([char]0x00E3)o (gerencia o arquivo hiberfil.sys).")
    $script:GuiToolTip.SetToolTip($btnFastBoot5, "Ativa ou desativa a Inicializa$([char]0x00E7)$([char]0x00E3)o R$([char]0x00E1)pida (HiberbootEnabled).")
    $script:GuiToolTip.SetToolTip($btnRestorePt5, "Cria um ponto de restaura$([char]0x00E7)$([char]0x00E3)o manual ignorando a trava de 24 horas do Windows.")
    $script:GuiToolTip.SetToolTip($btnUacOn5, "Reativa o Controle de Conta de Usu$([char]0x00E1)rio (padr$([char]0x00E3)o recomendado antes de entregar).")
    $script:GuiToolTip.SetToolTip($btnUacOff5, "Silencia os avisos do UAC (Nunca Notificar) para agilizar instala$([char]0x00E7)$([char]0x00F5)es em bancada.")
    $script:GuiToolTip.SetToolTip($btnCleanTemp5, "Limpa %TEMP%, C:\Windows\Temp e o cache de download do Windows Update.")
    $script:GuiToolTip.SetToolTip($btnSfc5, "Executa sfc /scannow em uma nova janela do PowerShell para verificar arquivos do sistema.")
    $script:GuiToolTip.SetToolTip($btnDism5, "Executa DISM /RestoreHealth em uma nova janela do PowerShell para reparar a imagem.")

    # Card 9 (Pag. 1): Diagnostico de Tela Azul (BSOD)
    $pnlBsod5 = New-Object System.Windows.Forms.Panel
    $pnlBsod5.Size = New-Object System.Drawing.Size(430, 84)
    $pnlBsod5.BackColor = $bgCard
    $pnlCardsArea5.Controls.Add($pnlBsod5)

    $lblBsodTitle5 = New-Object System.Windows.Forms.Label
    $lblBsodTitle5.Text = "9. Diagn$([char]0x00F3)stico de Tela Azul (BSOD)"
    $lblBsodTitle5.Font = $fontSec; $lblBsodTitle5.ForeColor = $fgText
    $lblBsodTitle5.Location = New-Object System.Drawing.Point(12, 6); $lblBsodTitle5.Size = New-Object System.Drawing.Size(406, 20)
    $pnlBsod5.Controls.Add($lblBsodTitle5)

    $lblBsodState5 = New-Object System.Windows.Forms.Label
    $lblBsodState5.Text = "Verificando hist$([char]0x00F3)rico..."
    $lblBsodState5.Font = $fontStatus5; $lblBsodState5.ForeColor = $fgMuted
    $lblBsodState5.Location = New-Object System.Drawing.Point(12, 27); $lblBsodState5.Size = New-Object System.Drawing.Size(406, 19)
    $pnlBsod5.Controls.Add($lblBsodState5)
    $lblBsodState5.BringToFront()

    $btnBsodOpen5 = New-Object System.Windows.Forms.Button
    $btnBsodOpen5.Text = "Abrir Hist$([char]0x00F3)rico"; $btnBsodOpen5.BackColor = $bgInput; $btnBsodOpen5.ForeColor = $fgMuted
    $btnBsodOpen5.Font = $fontSec; $btnBsodOpen5.FlatStyle = "Flat"; $btnBsodOpen5.FlatAppearance.BorderColor = $borderCol
    $btnBsodOpen5.Location = New-Object System.Drawing.Point(12, 49); $btnBsodOpen5.Size = New-Object System.Drawing.Size(268, 27)
    $btnBsodOpen5.Enabled = $false
    $pnlBsod5.Controls.Add($btnBsodOpen5)

    $btnBsodRefresh5 = New-Object System.Windows.Forms.Button
    $btnBsodRefresh5.Text = "Atualizar"; $btnBsodRefresh5.BackColor = $bgInput; $btnBsodRefresh5.ForeColor = $fgText
    $btnBsodRefresh5.Font = $fontSec; $btnBsodRefresh5.FlatStyle = "Flat"; $btnBsodRefresh5.FlatAppearance.BorderColor = $borderCol
    $btnBsodRefresh5.Location = New-Object System.Drawing.Point(286, 49); $btnBsodRefresh5.Size = New-Object System.Drawing.Size(132, 27)
    $pnlBsod5.Controls.Add($btnBsodRefresh5)

    $script:GuiToolTip.SetToolTip($btnBsodOpen5, "Abre o leitor detalhado de Telas Azuis (BSOD) e desligamentos inesperados.")
    $script:GuiToolTip.SetToolTip($btnBsodRefresh5, "Reconsulta o Visualizador de Eventos e a pasta C:\Windows\Minidump.")

    # Card 13 (Pag. 2): Data, Hora e Fuso Horario
    $pnlTime5 = New-Object System.Windows.Forms.Panel
    $pnlTime5.Size = New-Object System.Drawing.Size(430, 84)
    $pnlTime5.BackColor = $bgCard
    $pnlCardsArea5.Controls.Add($pnlTime5)

    $lblTimeTitle5 = New-Object System.Windows.Forms.Label
    $lblTimeTitle5.Text = "13. Data, Hora e Fuso Hor$([char]0x00E1)rio"
    $lblTimeTitle5.Font = $fontSec; $lblTimeTitle5.ForeColor = $fgText
    $lblTimeTitle5.Location = New-Object System.Drawing.Point(12, 6); $lblTimeTitle5.Size = New-Object System.Drawing.Size(406, 20)
    $pnlTime5.Controls.Add($lblTimeTitle5)

    $lblTimeState5 = New-Object System.Windows.Forms.Label
    $lblTimeState5.Text = "Fuso: - | W32Time: -"
    $lblTimeState5.Font = $fontStatus5; $lblTimeState5.ForeColor = $fgMuted
    $lblTimeState5.Location = New-Object System.Drawing.Point(12, 27); $lblTimeState5.Size = New-Object System.Drawing.Size(406, 19)
    $pnlTime5.Controls.Add($lblTimeState5)
    $lblTimeState5.BringToFront()

    $btnTimeSync5 = New-Object System.Windows.Forms.Button
    $btnTimeSync5.Text = "Sincronizar Hora"; $btnTimeSync5.BackColor = $bgInput; $btnTimeSync5.ForeColor = $fgText
    $btnTimeSync5.Font = $fontSec; $btnTimeSync5.FlatStyle = "Flat"; $btnTimeSync5.FlatAppearance.BorderColor = $borderCol
    $btnTimeSync5.Location = New-Object System.Drawing.Point(12, 49); $btnTimeSync5.Size = New-Object System.Drawing.Size(200, 27)
    $pnlTime5.Controls.Add($btnTimeSync5)

    $btnTimeOpen5 = New-Object System.Windows.Forms.Button
    $btnTimeOpen5.Text = "Abrir Config."; $btnTimeOpen5.BackColor = $bgInput; $btnTimeOpen5.ForeColor = $fgText
    $btnTimeOpen5.Font = $fontSec; $btnTimeOpen5.FlatStyle = "Flat"; $btnTimeOpen5.FlatAppearance.BorderColor = $borderCol
    $btnTimeOpen5.Location = New-Object System.Drawing.Point(218, 49); $btnTimeOpen5.Size = New-Object System.Drawing.Size(200, 27)
    $pnlTime5.Controls.Add($btnTimeOpen5)

    $script:GuiToolTip.SetToolTip($btnTimeSync5, "Inicia o servi$([char]0x00E7)o W32Time (se necess$([char]0x00E1)rio) e sincroniza o rel$([char]0x00F3)gio do Windows pela internet.")
    $script:GuiToolTip.SetToolTip($btnTimeOpen5, "Abre as configura$([char]0x00E7)$([char]0x00F5)es de Data e Hora (timedate.cpl) para ajustar fuso hor$([char]0x00E1)rio manualmente.")
    $script:GuiToolTip.SetToolTip($btnCopyBiosKey5, "Copia para a $([char]0x00E1)rea de transfer$([char]0x00EA)ncia a chave OEM gravada na BIOS/UEFI.")
    $script:GuiToolTip.SetToolTip($btnCopySysKey5, "Copia para a $([char]0x00E1)rea de transfer$([char]0x00EA)ncia a chave instalada no Registro do sistema.")

    # Paginacao e Rodape Aba 5
    $btnPrevPage5 = New-Object System.Windows.Forms.Button
    $btnPrevPage5.Text = "< Anterior"; $btnPrevPage5.BackColor = $bgInput; $btnPrevPage5.ForeColor = $fgText
    $btnPrevPage5.FlatStyle = "Flat"; $btnPrevPage5.FlatAppearance.BorderColor = $borderCol
    $btnPrevPage5.Location = New-Object System.Drawing.Point(0, 480); $btnPrevPage5.Size = New-Object System.Drawing.Size(96, 26)
    $tabPanel5.Controls.Add($btnPrevPage5)

    $lblPageNum5 = New-Object System.Windows.Forms.Label
    $lblPageNum5.Text = "P$([char]0x00E1)g. 1/1"; $lblPageNum5.ForeColor = $fgText; $lblPageNum5.Font = $fontSec
    $lblPageNum5.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
    $lblPageNum5.Location = New-Object System.Drawing.Point(100, 483); $lblPageNum5.Size = New-Object System.Drawing.Size(84, 20)
    $tabPanel5.Controls.Add($lblPageNum5)

    $btnNextPage5 = New-Object System.Windows.Forms.Button
    $btnNextPage5.Text = "Pr$([char]0x00F3)xima >"; $btnNextPage5.BackColor = $bgInput; $btnNextPage5.ForeColor = $fgText
    $btnNextPage5.FlatStyle = "Flat"; $btnNextPage5.FlatAppearance.BorderColor = $borderCol
    $btnNextPage5.Location = New-Object System.Drawing.Point(188, 480); $btnNextPage5.Size = New-Object System.Drawing.Size(96, 26)
    $tabPanel5.Controls.Add($btnNextPage5)

    $btnRefresh5 = New-Object System.Windows.Forms.Button
    $btnRefresh5.Text = "Atualizar Status do Sistema"; $btnRefresh5.BackColor = $accent; $btnRefresh5.ForeColor = [System.Drawing.Color]::White
    $btnRefresh5.Font = $fontSec; $btnRefresh5.FlatStyle = "Flat"; $btnRefresh5.FlatAppearance.BorderSize = 0
    $btnRefresh5.Location = New-Object System.Drawing.Point(0, 514); $btnRefresh5.Size = New-Object System.Drawing.Size(220, 38)
    $tabPanel5.Controls.Add($btnRefresh5)

    $lblStatus5 = New-Object System.Windows.Forms.Label
    $lblStatus5.Text = "Pronto. Selecione qualquer controle acima."
    $lblStatus5.ForeColor = $fgMuted
    $lblStatus5.Location = New-Object System.Drawing.Point(234, 523); $lblStatus5.Size = New-Object System.Drawing.Size(638, 22)
    $tabPanel5.Controls.Add($lblStatus5)

    $btnShortSvc5.Add_Click({ Start-Process "services.msc"; $lblStatus5.Text = "Servi$([char]0x00E7)os do Windows aberto." })
    $btnShortCtrl5.Add_Click({ Start-Process "control.exe"; $lblStatus5.Text = "Painel de Controle aberto." })
    $btnShortDev5.Add_Click({ Start-Process "devmgmt.msc"; $lblStatus5.Text = "Gerenciador de Dispositivos aberto." })
    $btnShortTemp5.Add_Click({ Start-Process "explorer.exe" "`"$env:TEMP`""; $lblStatus5.Text = "Pasta TEMP do usu$([char]0x00E1)rio aberta." })
    $btnShortReg5.Add_Click({ Start-Process "regedit.exe"; $lblStatus5.Text = "Editor de Registro aberto." })
    $btnShortProt5.Add_Click({ Start-Process "appwiz.cpl"; $lblStatus5.Text = "Programas e Recursos (appwiz.cpl) aberto." })
    $btnShortDisk5.Add_Click({ Start-Process "diskmgmt.msc"; $lblStatus5.Text = "Gerenciamento de Disco aberto." })
    $btnShortTask5.Add_Click({ Start-Process "taskschd.msc"; $lblStatus5.Text = "Agendador de Tarefas aberto." })
    $btnShortMsCfg5.Add_Click({ Start-Process "msconfig.exe"; $lblStatus5.Text = "Configura$([char]0x00E7)$([char]0x00E3)o do Sistema aberta." })
    $btnShortNet5.Add_Click({ Start-Process "ncpa.cpl"; $lblStatus5.Text = "Conex$([char]0x00F5)es de Rede abertas." })

    $script:BiosKey5 = $null
    $script:SysKey5 = $null

    $decodeDigitalProductId5 = {
        param([byte[]]$DigitalProductId)
        try {
            if ($null -eq $DigitalProductId -or $DigitalProductId.Length -lt 67) { return $null }
            $bytes = [byte[]]$DigitalProductId.Clone()
            $chars = "BCDFGHJKMPQRTVWXY2346789"
            $isWin8OrNewer = [int]([math]::Floor($bytes[66] / 6) -band 1)
            $bytes[66] = [byte](($bytes[66] -band 0xF7) -bor (($isWin8OrNewer -band 2) * 4))
            $keyOutput = ""
            $last = 0
            for ($i = 24; $i -ge 0; $i--) {
                $cur = 0
                for ($j = 14; $j -ge 0; $j--) {
                    $cur = ($cur * 256) + [int]$bytes[$j + 52]
                    $bytes[$j + 52] = [byte][math]::Floor($cur / 24)
                    $cur = $cur % 24
                }
                $keyOutput = "$($chars[$cur])$keyOutput"
                $last = $cur
            }
            if ($isWin8OrNewer -eq 1 -and $last -ge 0 -and $last -lt $keyOutput.Length) {
                $keyPart1 = if ($last -gt 0) { $keyOutput.Substring(1, $last) } else { "" }
                $keyPart2 = if (($last + 1) -lt $keyOutput.Length) { $keyOutput.Substring($last + 1) } else { "" }
                $keyOutput = $keyPart1 + "N" + $keyPart2
            }
            if ($keyOutput.Length -eq 25) {
                return ($keyOutput.Substring(0, 5) + "-" + $keyOutput.Substring(5, 5) + "-" + $keyOutput.Substring(10, 5) + "-" + $keyOutput.Substring(15, 5) + "-" + $keyOutput.Substring(20, 5))
            }
        }
        catch {}
        return $null
    }

    $refreshLicense5 = {
        $bKey = $null
        try {
            $sls = Get-CimInstance -ClassName SoftwareLicensingService -ErrorAction SilentlyContinue
            if ($sls -and -not [string]::IsNullOrWhiteSpace($sls.OA3xOriginalProductKey)) {
                $bKey = $sls.OA3xOriginalProductKey.Trim()
            }
        }
        catch {}

        $sKey = $null
        try {
            $dpid = (Get-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion" -Name "DigitalProductId" -ErrorAction SilentlyContinue).DigitalProductId
            if ($dpid) {
                $decoded = & $decodeDigitalProductId5 -DigitalProductId $dpid
                if ($decoded -and $decoded -ne "BBBBB-BBBBB-BBBBB-BBBBB-BBBBB") {
                    $sKey = $decoded
                }
            }
        }
        catch {}

        $licStatusTxt = "N$([char]0x00E3)o Ativado"
        $licChannelTxt = ""
        $licOk = $false
        try {
            $slp = Get-CimInstance -ClassName SoftwareLicensingProduct -Filter "ApplicationID='55c92734-d682-4d71-983e-d6ec3f16059f' AND PartialProductKey IS NOT NULL" -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($slp) {
                if ($slp.ProductKeyChannel) { $licChannelTxt = " ($($slp.ProductKeyChannel))" }
                switch ([int]$slp.LicenseStatus) {
                    1 { $licStatusTxt = "Ativado Permanentemente"; $licOk = $true }
                    2 { $licStatusTxt = "Per$([char]0x00ED)odo de Gra$([char]0x00E7)a" }
                    3 { $licStatusTxt = "Licen$([char]0x00E7)a Estendida" }
                    5 { $licStatusTxt = "Notifica$([char]0x00E7)$([char]0x00E3)o (Expirado)" }
                    default { $licStatusTxt = "Status ($($slp.LicenseStatus))" }
                }
            }
        }
        catch {}

        $script:BiosKey5 = $bKey
        $script:SysKey5 = $sKey
        $lblKeyState5.Text = "Licen$([char]0x00E7)a: $licStatusTxt$licChannelTxt"
        $lblKeyState5.ForeColor = if ($licOk) { $accentOk } else { $accentWarn }

        $bDisp = if ($bKey) { $bKey } else { "N$([char]0x00E3)o gravada na BIOS" }
        $sDisp = if ($sKey) { $sKey } else { "Licen$([char]0x00E7)a Digital (Sem chave fixa)" }
        $lblKeyInfo5.Text = "BIOS (OEM): $bDisp`r`nSistema: $sDisp"
        $btnCopyBiosKey5.Enabled = ($null -ne $bKey)
        $btnCopySysKey5.Enabled = ($null -ne $sKey)
    }

    $btnCopyBiosKey5.Add_Click({
            if ($script:BiosKey5) {
                try { [System.Windows.Forms.Clipboard]::SetText($script:BiosKey5); $lblStatus5.Text = "Chave BIOS (OEM) copiada: $($script:BiosKey5)" } catch {}
            }
        })
    $btnCopySysKey5.Add_Click({
            if ($script:SysKey5) {
                try { [System.Windows.Forms.Clipboard]::SetText($script:SysKey5); $lblStatus5.Text = "Chave do Sistema copiada: $($script:SysKey5)" } catch {}
            }
        })

    $cards5 = @($pnlShortcuts5, $pnlUpd5, $pnlDef5, $pnlRp5, $pnlBoot5, $pnlSpool5, $pnlUsers5, $pnlRep5, $pnlBsod5, $pnlClean5, $pnlUac5, $pnlExtra5, $pnlTime5, $pnlPower5, $pnlKey5)
    foreach ($c5 in $cards5) { & $addCardBorder $c5 }
    $script:CurrentPage5 = 0

    $renderPage5 = {
        $totalPages = 2
        if ($script:CurrentPage5 -ge $totalPages) { $script:CurrentPage5 = $totalPages - 1 }
        if ($script:CurrentPage5 -lt 0) { $script:CurrentPage5 = 0 }

        foreach ($c in $cards5) { $c.Visible = $false }
        $colW5 = 430; $gapX5 = 12; $gapY5 = 6; $gridH5 = 84

        if ($script:CurrentPage5 -eq 0) {
            $pnlShortcuts5.Location = New-Object System.Drawing.Point(0, 0); $pnlShortcuts5.Visible = $true
            $p1Grid = @($pnlUpd5, $pnlDef5, $pnlRp5, $pnlBoot5, $pnlSpool5, $pnlUsers5, $pnlRep5, $pnlBsod5)
            for ($gIdx = 0; $gIdx -lt $p1Grid.Count; $gIdx++) {
                $col = $gIdx % 2; $row = [int][Math]::Floor($gIdx / 2)
                $p1Grid[$gIdx].Location = New-Object System.Drawing.Point(($col * ($colW5 + $gapX5)), (108 + $gapY5 + ($row * ($gridH5 + $gapY5))))
                $p1Grid[$gIdx].Visible = $true
            }
        }
        else {
            $p2Grid = @($pnlClean5, $pnlUac5, $pnlExtra5, $pnlTime5)
            for ($gIdx = 0; $gIdx -lt $p2Grid.Count; $gIdx++) {
                $col = $gIdx % 2; $row = [int][Math]::Floor($gIdx / 2)
                $rowY = if ($row -gt 0) { $gridH5 + $gapY5 } else { 0 }
                $p2Grid[$gIdx].Location = New-Object System.Drawing.Point(($col * ($colW5 + $gapX5)), $rowY)
                $p2Grid[$gIdx].Visible = $true
            }
            $pnlPower5.Location = New-Object System.Drawing.Point(0, (2 * ($gridH5 + $gapY5))); $pnlPower5.Visible = $true
            $pnlKey5.Location = New-Object System.Drawing.Point(0, (2 * ($gridH5 + $gapY5) + 72 + $gapY5)); $pnlKey5.Visible = $true
        }
        $lblPageNum5.Text = "P$([char]0x00E1)g. $($script:CurrentPage5 + 1)/$totalPages"
        $btnPrevPage5.Enabled = ($script:CurrentPage5 -gt 0)
        $btnNextPage5.Enabled = (($script:CurrentPage5 + 1) -lt $totalPages)
        $hasMulti5 = ($totalPages -gt 1)
        $btnPrevPage5.Visible = $hasMulti5
        $lblPageNum5.Visible = $hasMulti5
        $btnNextPage5.Visible = $hasMulti5
    }

    $btnPrevPage5.Add_Click({ $script:CurrentPage5--; & $renderPage5 })
    $btnNextPage5.Add_Click({ $script:CurrentPage5++; & $renderPage5 })

    $setToggleStyle5 = {
        param($Btn, [bool]$IsSelected)
        if ($IsSelected) {
            $Btn.BackColor = $accent
            $Btn.ForeColor = [System.Drawing.Color]::White
            $Btn.FlatAppearance.BorderSize = 0
        }
        else {
            $Btn.BackColor = $bgInput
            $Btn.ForeColor = $fgText
            $Btn.FlatAppearance.BorderSize = 1
            $Btn.FlatAppearance.BorderColor = $borderCol
        }
    }

    $script:DefCpuLimited5 = $false
    $script:HibEnabled5 = $false
    $script:FastBootEnabled5 = $false

    $refreshSystem5 = {
        # 1. Energia
        $activeScheme = ""
        try { $activeScheme = (powercfg -getactivescheme) -join " " } catch {}
        $activePlanName = if ($activeScheme -match '\(([^)]+)\)') { $matches[1].Trim() } else { "Personalizado" }
        $isBal = ($activeScheme -match "381b4222-f694-41f0-9685-ff5bb260df2e" -or $activePlanName -match "(?i)Equilibrado|Balanced")
        $isHigh = ($activeScheme -match "8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c" -or $activePlanName -match "(?i)Alto desempenho|High performance")
        $isUlt = ($activeScheme -match "e9a42b02-d5df-448d-aa00-03f14749eb61" -or $activePlanName -match "(?i)Desempenho M|Ultimate")
        & $setToggleStyle5 -Btn $btnPowBal5  -IsSelected $isBal
        & $setToggleStyle5 -Btn $btnPowHigh5 -IsSelected $isHigh
        & $setToggleStyle5 -Btn $btnPowUlt5  -IsSelected $isUlt
        $lblPowerState5.Text = "Atual: $activePlanName"

        # 2. Windows Update (Status real do servico wuauserv + Pausa)
        $wuSvc = Get-Service -Name "wuauserv" -ErrorAction SilentlyContinue
        $wuStartTxt = if (-not $wuSvc) { "Ausente" } else {
            switch ("$($wuSvc.StartType)") {
                "Automatic" { "Autom$([char]0x00E1)tico" }
                "Manual" { "Manual" }
                "Disabled" { "Desativado" }
                default { "$($wuSvc.StartType)" }
            }
        }
        $pauseEndStr = $null
        try {
            $uxReg = Get-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\WindowsUpdate\UX\Settings" -ErrorAction SilentlyContinue
            if ($uxReg -and $uxReg.PauseUpdatesExpiryTime) {
                $dtPause = [datetime]::Parse($uxReg.PauseUpdatesExpiryTime)
                if ($dtPause -gt (Get-Date)) { $pauseEndStr = $dtPause.ToString("dd/MM/yyyy") }
            }
        }
        catch {}
        $isPaused20 = ($null -ne $pauseEndStr)
        & $setToggleStyle5 -Btn $btnUpdDef5   -IsSelected (-not $isPaused20)
        & $setToggleStyle5 -Btn $btnUpdPause5 -IsSelected $isPaused20
        $wuStatusSummary = if ($isPaused20) { "Pausado at$([char]0x00E9) $pauseEndStr" } else { "Ativo (Padr$([char]0x00E3)o)" }
        $lblUpdState5.Text = "Servi$([char]0x00E7)o: $wuStartTxt  |  $wuStatusSummary"
        $lblUpdState5.ForeColor = if ($isPaused20) { $accentWarn } else { $accentOk }

        # 3. Defender (Diagnostico real)
        $defSvc = Get-Service -Name "WinDefend" -ErrorAction SilentlyContinue
        if (-not $defSvc -or $defSvc.Status -ne "Running") {
            $lblDefState5.Text = "Status: Inativo  |  CPU Scan: Indispon$([char]0x00ED)vel"
            $lblDefState5.ForeColor = $accentWarn
            $btnDefCpu5.Enabled = $false
            $btnDefCpu5.Text = "CPU Scan (25% / 50%)"
        }
        else {
            $btnDefCpu5.Enabled = $true
            $tamper = $false; $rtActive = $true; $cpuLim = 50; $sigDateStr = "N/D"
            try {
                $mp = Get-MpComputerStatus -ErrorAction Stop
                $tamper = [bool]$mp.IsTamperProtected
                $rtActive = [bool]$mp.RealTimeProtectionEnabled
                if ($mp.AntivirusSignatureLastUpdated) { $sigDateStr = ([datetime]$mp.AntivirusSignatureLastUpdated).ToString("dd/MM/yyyy") }
            }
            catch {}
            try {
                $pref = Get-MpPreference -ErrorAction Stop
                $cpuLim = [int]$pref.ScanAvgCPULoadFactor
            }
            catch {}
            $script:DefCpuLimited5 = ($cpuLim -gt 0 -and $cpuLim -le 25)
            $rtTxt = if ($rtActive) { "Ativo" } else { "Inativo" }
            $tpTxt = if ($tamper) { "Ativo" } else { "Inativo" }
            $lblDefState5.Text = "Status: $rtTxt  |  Tamper: $tpTxt  |  CPU Scan: $cpuLim%"
            $lblDefState5.ForeColor = if ($rtActive) { $accentOk } else { $accentWarn }
            $btnDefCpu5.Text = if ($script:DefCpuLimited5) { "Alternar p/ 50%" } else { "Limitar p/ 25%" }
            $script:GuiToolTip.SetToolTip($lblDefState5, "Tempo Real: $rtTxt | Tamper Protection: $tpTxt | Assinaturas: $sigDateStr | CPU Scan: $cpuLim%")
        }

        # 4. Hibernacao & Fast Startup
        $script:HibEnabled5 = (Test-Path -LiteralPath "$($env:SystemDrive)\hiberfil.sys")
        $hbVal = 0
        try { $hbVal = (Get-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power" -Name "HiberbootEnabled" -ErrorAction SilentlyContinue).HiberbootEnabled } catch {}
        $script:FastBootEnabled5 = ($hbVal -eq 1)
        $hibStr = if ($script:HibEnabled5) { "Ativa" } else { "Desativada" }
        $fbStr = if ($script:FastBootEnabled5) { "Ativa" } else { "Desativada" }
        $lblExtraState5.Text = "Hiberna$([char]0x00E7)$([char]0x00E3)o: $hibStr  |  Inic. R$([char]0x00E1)pida: $fbStr"
        $btnHib5.Text = if ($script:HibEnabled5) { "Desat. Hibern." } else { "Ativar Hibern." }
        $btnFastBoot5.Text = if ($script:FastBootEnabled5) { "FastBoot (Off)" } else { "FastBoot (On)" }

        # 5. UAC (Controle de Conta de Usuario)
        $uacPrompt = 5; $uacEnable = 1
        try {
            $uacReg = Get-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System" -ErrorAction SilentlyContinue
            if ($null -ne $uacReg.ConsentPromptBehaviorAdmin) { $uacPrompt = [int]$uacReg.ConsentPromptBehaviorAdmin }
            if ($null -ne $uacReg.EnableLUA) { $uacEnable = [int]$uacReg.EnableLUA }
        }
        catch {}
        $uacIsOn = ($uacEnable -eq 1 -and $uacPrompt -ne 0)
        & $setToggleStyle5 -Btn $btnUacOn5  -IsSelected $uacIsOn
        & $setToggleStyle5 -Btn $btnUacOff5 -IsSelected (-not $uacIsOn)
        $lblUacState5.Text = if ($uacIsOn) { "Status: Ativo (Padr$([char]0x00E3)o)" } else { "Status: Silencioso (Nunca Notificar)" }
        $lblUacState5.ForeColor = if ($uacIsOn) { $accentOk } else { $accentWarn }

        # 6. Ponto de Restauracao
        $lastRp = $null
        try { $lastRp = Get-ComputerRestorePoint -ErrorAction SilentlyContinue | Sort-Object SequenceNumber -Descending | Select-Object -First 1 } catch {}
        if ($lastRp) {
            $rpDateStr = ""
            try {
                $dtRp = [System.Management.ManagementDateTimeConverter]::ToDateTime($lastRp.CreationTime)
                $rpDateStr = " (" + $dtRp.ToString("dd/MM HH:mm") + ")"
            }
            catch {}
            $rpDesc = "$($lastRp.Description)".Trim()
            if ($rpDesc.Length -gt 24) { $rpDesc = $rpDesc.Substring(0, 24) + "..." }
            $lblRpState5.Text = "$([char]0x00DA)ltimo: $rpDesc$rpDateStr"
            $lblRpState5.ForeColor = $accentOk
        }
        else {
            $lblRpState5.Text = "Nenhum ponto encontrado (ou prote$([char]0x00E7)$([char]0x00E3)o inativa)"
            $lblRpState5.ForeColor = $accentWarn
        }

        # 7. Boot e Recuperacao (UEFI / Secure Boot)
        $fwMode = if ($env:firmware_type -eq "UEFI") { "UEFI" } elseif ($env:firmware_type) { $env:firmware_type } else { "Legacy" }
        $sbTxt = "N/D"
        try {
            $sbVal = Confirm-SecureBootUEFI -ErrorAction Stop
            $sbTxt = if ($sbVal) { "Ativo" } else { "Inativo" }
        }
        catch {
            if ($fwMode -ne "UEFI") { $sbTxt = "Indispon$([char]0x00ED)vel (Legacy)" }
        }
        $lblBootState5.Text = "Modo: $fwMode  |  Secure Boot: $sbTxt"
        $lblBootState5.ForeColor = if ($fwMode -eq "UEFI") { $accentOk } else { $accentWarn }

        # 8. Impressao e Spooler
        $spSvc = Get-Service -Name "Spooler" -ErrorAction SilentlyContinue
        $spDir = "$env:SystemRoot\System32\spool\PRINTERS"
        $qCount = 0
        if (Test-Path -LiteralPath $spDir) {
            $qCount = @(Get-ChildItem -LiteralPath $spDir -File -ErrorAction SilentlyContinue).Count
        }
        if ($spSvc -and $spSvc.Status -eq "Running") {
            $lblSpoolState5.Text = "Servi$([char]0x00E7)o: Ativo  |  Fila: $qCount arquivo(s)"
            $lblSpoolState5.ForeColor = if ($qCount -gt 0) { $accentWarn } else { $accentOk }
            $btnSpoolToggle5.Text = "Desligar"
        }
        else {
            $lblSpoolState5.Text = "Servi$([char]0x00E7)o: Parado  |  Fila: $qCount arquivo(s)"
            $lblSpoolState5.ForeColor = $accentWarn
            $btnSpoolToggle5.Text = "Ligar"
        }

        # 9. Contas e Usuarios Locais
        $builtInSids5 = @("-501", "-503", "-504")
        $actUsersCnt = 0
        try {
            $actUsersCnt = @(Get-LocalUser -ErrorAction SilentlyContinue | Where-Object {
                    $sidStr = $_.SID.Value; $skip = $false
                    foreach ($suf in $builtInSids5) { if ($sidStr.EndsWith($suf)) { $skip = $true; break } }
                    (-not $skip) -and $_.Enabled
                }).Count
        }
        catch {}
        $lblUsersState5.Text = "Contas Ativas: $actUsersCnt"
        $lblUsersState5.ForeColor = $accentOk

        # 10. Limpeza Profunda e Disco
        try {
            $sysDiskObj = Get-CimInstance -ClassName Win32_LogicalDisk -Filter "DeviceID='$($env:SystemDrive)'" -ErrorAction SilentlyContinue
            if ($sysDiskObj -and $sysDiskObj.Size -gt 0) {
                $freeGB5 = [math]::Round(($sysDiskObj.FreeSpace / 1GB), 1)
                $totGB5 = [math]::Round(($sysDiskObj.Size / 1GB), 1)
                $lblCleanState5.Text = "Livre: $freeGB5 GB de $totGB5 GB ($($env:SystemDrive))"
            }
        }
        catch {}

        # 9. Diagnostico de Tela Azul (BSOD)
        try {
            $script:BsodData5 = Get-BsodHistory
            $bItems = $script:BsodData5.Items
            $bCnt = $bItems.Count
            $bOnly = @($bItems | Where-Object { $_.Kind -eq "BSOD" }).Count
            if ($bCnt -eq 0) {
                $lblBsodState5.Text = "0 erro(s) | $($script:BsodData5.DumpCount) Minidump(s)"
                $lblBsodState5.ForeColor = $accentOk
                $btnBsodOpen5.Enabled = $false
                $btnBsodOpen5.BackColor = $bgInput
                $btnBsodOpen5.ForeColor = $fgMuted
                $btnBsodOpen5.FlatAppearance.BorderSize = 1
            }
            else {
                $bLast = $bItems[0].Time.ToString("dd/MM/yyyy")
                $lblBsodState5.Text = "$bCnt registro(s) ($bOnly BSOD) | $([char]0x00DA)lt.: $bLast"
                $lblBsodState5.ForeColor = if ($bOnly -gt 0) { if ($isDark) { [System.Drawing.Color]::FromArgb(235, 95, 95) } else { [System.Drawing.Color]::FromArgb(196, 43, 43) } } else { $accentWarn }
                $btnBsodOpen5.Enabled = $true
                $btnBsodOpen5.BackColor = $accent
                $btnBsodOpen5.ForeColor = [System.Drawing.Color]::White
                $btnBsodOpen5.FlatAppearance.BorderSize = 0
            }
        }
        catch {
            $lblBsodState5.Text = "Indispon$([char]0x00ED)vel neste sistema"
            $lblBsodState5.ForeColor = $fgMuted
            $btnBsodOpen5.Enabled = $false
        }

        # 13. Data, Hora e Fuso Horario
        try {
            $tzObj5 = Get-TimeZone -ErrorAction SilentlyContinue
            $tzOff5 = if ($tzObj5) {
                $ts = $tzObj5.BaseUtcOffset
                $sign = if ($ts.TotalMinutes -lt 0) { "-" } else { "+" }
                "UTC$sign$('{0:00}:{1:00}' -f [Math]::Abs($ts.Hours), [Math]::Abs($ts.Minutes))"
            } else { "N/D" }
            $w32Svc5 = Get-Service -Name "W32Time" -ErrorAction SilentlyContinue
            $w32Txt5 = if ($w32Svc5 -and $w32Svc5.Status -eq "Running") { "Ativo" } elseif ($w32Svc5) { "Parado" } else { "N/D" }
            $lblTimeState5.Text = "Fuso: $tzOff5  |  W32Time: $w32Txt5"
            $lblTimeState5.ForeColor = if ($w32Svc5 -and $w32Svc5.Status -eq "Running") { $accentOk } else { $accentWarn }
        }
        catch {
            $lblTimeState5.Text = "Fuso: Indispon$([char]0x00ED)vel"
            $lblTimeState5.ForeColor = $fgMuted
        }
    }

    $btnTimeSync5.Add_Click({
            $btnTimeSync5.Enabled = $false
            $lblStatus5.Text = "Sincronizando data e hora pela internet..."
            [System.Windows.Forms.Application]::DoEvents()
            try {
                $svc = Get-Service -Name "W32Time" -ErrorAction SilentlyContinue
                if ($svc -and $svc.StartType -eq "Disabled") {
                    Set-Service -Name "W32Time" -StartupType Manual -ErrorAction SilentlyContinue
                }
                if ($svc -and $svc.Status -ne "Running") {
                    Start-Service -Name "W32Time" -ErrorAction Stop
                }
                $syncOut = (w32tm /resync /force 2>&1) -join " "
                & $refreshSystem5
                if ($LASTEXITCODE -eq 0) {
                    $lblStatus5.Text = "Data e hora sincronizadas com sucesso."
                }
                else {
                    $lblStatus5.Text = "Aviso ao sincronizar hora. Verifique a conex$([char]0x00E3)o com a internet."
                    $null = Show-ThemedMessageBox -Message "N$([char]0x00E3)o foi poss$([char]0x00ED)vel concluir a sincroniza$([char]0x00E7)$([char]0x00E3)o autom$([char]0x00E1)tica.`n`nDetalhes: $syncOut" -Title "Sincronizar Hora" -Buttons "OK" -Icon "Warning" -Owner $form -IsDark $isDark
                }
            }
            catch {
                $lblStatus5.Text = "Erro ao sincronizar hora: $($_.Exception.Message)"
                $null = Show-ThemedMessageBox -Message "Falha ao sincronizar data e hora: $($_.Exception.Message)" -Title "Sincronizar Hora" -Buttons "OK" -Icon "Error" -Owner $form -IsDark $isDark
            }
            finally {
                $btnTimeSync5.Enabled = $true
            }
        })

    $btnTimeOpen5.Add_Click({
            Start-Process "timedate.cpl"
            $lblStatus5.Text = "Configura$([char]0x00E7)$([char]0x00F5)es de Data e Hora (timedate.cpl) abertas."
        })

    $btnBsodOpen5.Add_Click({
            if (-not $script:BsodData5 -or $script:BsodData5.Items.Count -eq 0) { return }
            $colErr5 = if ($isDark) { [System.Drawing.Color]::FromArgb(235, 95, 95) } else { [System.Drawing.Color]::FromArgb(196, 43, 43) }
            Show-BsodViewerModal `
                -AllItems $script:BsodData5.Items `
                -DumpDir $script:BsodData5.DumpDir `
                -DumpCount $script:BsodData5.DumpCount `
                -IsDark $isDark `
                -BgMain $bgMain -BgCard $bgCard -BgInput $bgInput -FgText $fgText -FgMuted $fgMuted -BorderCol $borderCol -Accent $accent `
                -ColOk $accentOk -ColWarn $accentWarn -ColErr $colErr5 `
                -Owner $form
        })

    $btnBsodRefresh5.Add_Click({
            $lblStatus5.Text = "Consultando hist$([char]0x00F3)rico de Tela Azul (BSOD)..."
            [System.Windows.Forms.Application]::DoEvents()
            & $refreshSystem5
            $lblStatus5.Text = "Hist$([char]0x00F3)rico de Tela Azul atualizado."
        })

    $activatePowerPlan5 = {
        param([string]$PlanName, [string]$Guid, [string]$AltPattern)
        $guidRx = '[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}'
        $list = @(powercfg -list)
        $targetGuid = $null

        $matchDirect = $list | Where-Object { $_ -match $Guid } | Select-Object -First 1
        if ($matchDirect) {
            $targetGuid = $Guid
        }
        else {
            $matchByName = $list | Where-Object { $_ -match $AltPattern } | Select-Object -First 1
            if ($matchByName) {
                $targetGuid = [regex]::Match($matchByName, $guidRx).Value
            }
            else {
                $dupOut = (powercfg -duplicatescheme $Guid 2>&1) -join " "
                if ($dupOut -match $guidRx) {
                    $targetGuid = [regex]::Match($dupOut, $guidRx).Value
                }
                else {
                    $dupCur = (powercfg -duplicatescheme SCHEME_CURRENT 2>&1) -join " "
                    if ($dupCur -match $guidRx) {
                        $targetGuid = [regex]::Match($dupCur, $guidRx).Value
                        powercfg -changename $targetGuid $PlanName | Out-Null
                    }
                }
            }
        }

        if ($targetGuid) {
            powercfg -setactive $targetGuid | Out-Null
            & $refreshSystem5
            $lblStatus5.Text = "Plano de energia alterado para: $PlanName."
        }
        else {
            $lblStatus5.Text = "N$([char]0x00E3)o foi poss$([char]0x00ED)vel ativar '$PlanName' neste perfil de energia."
        }
    }

    $btnPowBal5.Add_Click({ & $activatePowerPlan5 -PlanName "Equilibrado" -Guid "381b4222-f694-41f0-9685-ff5bb260df2e" -AltPattern "(?i)Equilibrado|Balanced" })
    $btnPowHigh5.Add_Click({ & $activatePowerPlan5 -PlanName "Alto Desempenho" -Guid "8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c" -AltPattern "(?i)Alto desempenho|High performance" })
    $btnPowUlt5.Add_Click({ & $activatePowerPlan5 -PlanName "Desempenho M$([char]0x00E1)ximo" -Guid "e9a42b02-d5df-448d-aa00-03f14749eb61" -AltPattern "(?i)Desempenho M|Ultimate" })

    $btnUpdDef5.Add_Click({
            reg delete "HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU" /v "NoAutoUpdate" /f 2>$null | Out-Null
            reg delete "HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU" /v "AUOptions" /f 2>$null | Out-Null
            $uxKey = "HKLM\SOFTWARE\Microsoft\WindowsUpdate\UX\Settings"
            foreach ($vName in @("PauseUpdatesStartTime", "PauseUpdatesExpiryTime", "PauseFeatureUpdatesStartTime", "PauseFeatureUpdatesEndTime", "PauseQualityUpdatesStartTime", "PauseQualityUpdatesEndTime")) {
                reg delete $uxKey /v $vName /f 2>$null | Out-Null
            }
            Set-Service -Name "wuauserv" -StartupType Manual -ErrorAction SilentlyContinue
            & $refreshSystem5
            $lblStatus5.Text = "Windows Update restaurado para o padr$([char]0x00E3)o (pausa removida)."
        })

    $btnUpdPause5.Add_Click({
            $uxKey = "HKLM\SOFTWARE\Microsoft\WindowsUpdate\UX\Settings"
            $nowUtc = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
            $endUtc = (Get-Date).AddYears(20).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
            reg add $uxKey /v "FlightSettingsMaxPauseDays" /t REG_DWORD /d 7300 /f | Out-Null
            reg add $uxKey /v "PauseUpdatesStartTime" /t REG_SZ /d $nowUtc /f | Out-Null
            reg add $uxKey /v "PauseUpdatesExpiryTime" /t REG_SZ /d $endUtc /f | Out-Null
            reg add $uxKey /v "PauseFeatureUpdatesStartTime" /t REG_SZ /d $nowUtc /f | Out-Null
            reg add $uxKey /v "PauseFeatureUpdatesEndTime" /t REG_SZ /d $endUtc /f | Out-Null
            reg add $uxKey /v "PauseQualityUpdatesStartTime" /t REG_SZ /d $nowUtc /f | Out-Null
            reg add $uxKey /v "PauseQualityUpdatesEndTime" /t REG_SZ /d $endUtc /f | Out-Null
            & $refreshSystem5
            $lblStatus5.Text = "Pausa oficial de 20 anos aplicada com sucesso!"
        })

    $btnUpdOpen5.Add_Click({
            Start-Process "ms-settings:windowsupdate"
            $lblStatus5.Text = "Tela oficial do Windows Update aberta."
        })

    $btnDefOpen5.Add_Click({
            Start-Process "windowsdefender://threatsettings"
            $lblStatus5.Text = "Configura$([char]0x00E7)$([char]0x00F5)es de Prote$([char]0x00E7)$([char]0x00E3)o contra V$([char]0x00ED)rus abertas."
        })

    $btnDefCpu5.Add_Click({
            try {
                $target = if ($script:DefCpuLimited5) { 50 } else { 25 }
                Set-MpPreference -ScanAvgCPULoadFactor $target -ErrorAction Stop
                & $refreshSystem5
                $lblStatus5.Text = "Limite de CPU do Defender ajustado para $target%."
            }
            catch {
                $lblStatus5.Text = "Erro ao ajustar CPU do Defender: $($_.Exception.Message)"
            }
        })

    $btnHib5.Add_Click({
            if ($script:HibEnabled5) { powercfg -h off | Out-Null } else { powercfg -h on | Out-Null }
            & $refreshSystem5
            $lblStatus5.Text = if ($script:HibEnabled5) { "Hiberna$([char]0x00E7)$([char]0x00E3)o ativada." } else { "Hiberna$([char]0x00E7)$([char]0x00E3)o desativada." }
        })

    $btnFastBoot5.Add_Click({
            $v = if ($script:FastBootEnabled5) { 0 } else { 1 }
            reg add "HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\Power" /v "HiberbootEnabled" /t REG_DWORD /d $v /f | Out-Null
            & $refreshSystem5
            $lblStatus5.Text = if ($v -eq 1) { "Inicializa$([char]0x00E7)$([char]0x00E3)o R$([char]0x00E1)pida ativada." } else { "Inicializa$([char]0x00E7)$([char]0x00E3)o R$([char]0x00E1)pida desativada." }
        })

    $btnPowMore5.Add_Click({ Start-Process "powercfg.cpl"; $lblStatus5.Text = "Op$([char]0x00E7)$([char]0x00F5)es de Energia (powercfg.cpl) abertas." })

    $btnRestorePt5.Add_Click({
            $rpName = Show-CreateRestorePointModal -Owner $form -IsDark $isDark
            if ([string]::IsNullOrWhiteSpace($rpName)) { return }
            $lblStatus5.Text = "Criando Ponto '$rpName'... Aguarde..."
            $form.Refresh()
            $rpRes = New-SystemRestorePointSafe -Description $rpName
            & $refreshSystem5
            $lblStatus5.Text = $rpRes.Message
        })

    $btnRpOpen5.Add_Click({ Start-Process "SystemPropertiesProtection.exe"; $lblStatus5.Text = "Prote$([char]0x00E7)$([char]0x00E3)o do Sistema aberta." })

    $btnBootBios5.Add_Click({
            $ans = Show-ThemedMessageBox -Message "O computador ser$([char]0x00E1) reiniciado imediatamente direto no setup da BIOS / UEFI.`r`n`r`nDeseja continuar?" -Title "Reiniciar para BIOS" -Buttons "YesNo" -Icon "Warning" -Owner $form -IsDark $isDark
            if ($ans -ne [System.Windows.Forms.DialogResult]::Yes) { return }
            $outFw = & shutdown.exe /r /fw /t 0 2>&1
            if ($LASTEXITCODE -ne 0) {
                $null = Show-ThemedMessageBox -Message "N$([char]0x00E3)o foi poss$([char]0x00ED)vel reiniciar direto na BIOS (este recurso exige sistema instalado em modo UEFI).`r`n`r`nDetalhe: $outFw" -Title "Aviso UEFI" -Buttons "OK" -Icon "Warning" -Owner $form -IsDark $isDark
            }
        })

    $btnBootWinre5.Add_Click({
            $ans = Show-ThemedMessageBox -Message "O computador ser$([char]0x00E1) reiniciado nas Op$([char]0x00E7)$([char]0x00F5)es Avan$([char]0x00E7)adas de Recupera$([char]0x00E7)$([char]0x00E3)o (WinRE / Modo de Seguran$([char]0x00E7)a).`r`n`r`nDeseja continuar?" -Title "Reiniciar para WinRE" -Buttons "YesNo" -Icon "Warning" -Owner $form -IsDark $isDark
            if ($ans -ne [System.Windows.Forms.DialogResult]::Yes) { return }
            Start-Process "shutdown.exe" -ArgumentList "/r /o /t 0"
        })

    $btnSpoolToggle5.Add_Click({
            try {
                $sp = Get-Service -Name "Spooler" -ErrorAction Stop
                if ($sp.Status -eq "Running") {
                    Stop-Service -Name "Spooler" -Force -ErrorAction Stop
                    $lblStatus5.Text = "Servi$([char]0x00E7)o Spooler de Impress$([char]0x00E3)o parado."
                }
                else {
                    Start-Service -Name "Spooler" -ErrorAction Stop
                    $lblStatus5.Text = "Servi$([char]0x00E7)o Spooler de Impress$([char]0x00E3)o iniciado."
                }
                & $refreshSystem5
            }
            catch { $lblStatus5.Text = "Erro no Spooler: $($_.Exception.Message)" }
        })

    $btnSpoolRestart5.Add_Click({
            try {
                Restart-Service -Name "Spooler" -Force -ErrorAction Stop
                & $refreshSystem5
                $lblStatus5.Text = "Servi$([char]0x00E7)o Spooler reiniciado com sucesso."
            }
            catch { $lblStatus5.Text = "Erro ao reiniciar Spooler: $($_.Exception.Message)" }
        })

    $btnSpoolClear5.Add_Click({
            try {
                Stop-Service -Name "Spooler" -Force -ErrorAction SilentlyContinue
                $spDir = "$env:SystemRoot\System32\spool\PRINTERS"
                if (Test-Path -LiteralPath $spDir) {
                    Get-ChildItem -LiteralPath $spDir -Force -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
                }
                Start-Service -Name "Spooler" -ErrorAction Stop
                & $refreshSystem5
                $lblStatus5.Text = "Fila de impress$([char]0x00E3)o limpa e Spooler reiniciado!"
            }
            catch { $lblStatus5.Text = "Erro ao limpar fila: $($_.Exception.Message)" }
        })

    $btnUserCreate5.Add_Click({
            $okUsr = Show-CreateLocalUserModal -Owner $form -IsDark $isDark
            if ($okUsr) { & $refreshSystem5; $lblStatus5.Text = "Novo usu$([char]0x00E1)rio local criado." }
        })

    $btnUserManage5.Add_Click({
            Show-ManageLocalUsersModal -Owner $form -IsDark $isDark
            & $refreshSystem5
            $lblStatus5.Text = "Lista de contas locais atualizada."
        })

    $btnCleanMgr5.Add_Click({ Start-Process "cleanmgr.exe"; $lblStatus5.Text = "Limpeza de Disco (cleanmgr.exe) iniciada." })

    $btnCleanWinsxs5.Add_Click({
            Start-Process powershell.exe -ArgumentList @("-NoProfile", "-NoExit", "-Command", "Write-Host 'Executando DISM /Online /Cleanup-Image /StartComponentCleanup...' -ForegroundColor Cyan; DISM /Online /Cleanup-Image /StartComponentCleanup; Write-Host ''; Write-Host 'Limpeza WinSxS concluida!' -ForegroundColor Green")
            $lblStatus5.Text = "Limpeza de componentes WinSxS iniciada em nova janela."
        })

    $btnUacOn5.Add_Click({
            $uacKey = "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System"
            reg add $uacKey /v "EnableLUA" /t REG_DWORD /d 1 /f | Out-Null
            reg add $uacKey /v "ConsentPromptBehaviorAdmin" /t REG_DWORD /d 5 /f | Out-Null
            reg add $uacKey /v "PromptOnSecureDesktop" /t REG_DWORD /d 1 /f | Out-Null
            & $refreshSystem5
            $lblStatus5.Text = "UAC restaurado para o padr$([char]0x00E3)o recomendado."
        })

    $btnUacOff5.Add_Click({
            $uacKey = "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System"
            reg add $uacKey /v "EnableLUA" /t REG_DWORD /d 1 /f | Out-Null
            reg add $uacKey /v "ConsentPromptBehaviorAdmin" /t REG_DWORD /d 0 /f | Out-Null
            reg add $uacKey /v "PromptOnSecureDesktop" /t REG_DWORD /d 0 /f | Out-Null
            & $refreshSystem5
            $lblStatus5.Text = "UAC configurado para modo silencioso (nunca notificar)."
        })

    $btnCleanTemp5.Add_Click({
            $lblStatus5.Text = "Limpando arquivos tempor$([char]0x00E1)rios... Aguarde..."
            $form.Refresh()
            $freedBytes = 0
            $targets = @($env:TEMP, "$env:SystemRoot\Temp", "$env:SystemRoot\SoftwareDistribution\Download")
            foreach ($dir in $targets) {
                if (Test-Path -LiteralPath $dir) {
                    $items = @(Get-ChildItem -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue)
                    foreach ($it in $items) {
                        if (-not $it.PSIsContainer) {
                            $sz = $it.Length
                            try { Remove-Item -LiteralPath $it.FullName -Force -ErrorAction Stop; $freedBytes += $sz } catch {}
                        }
                    }
                    Get-ChildItem -LiteralPath $dir -Force -ErrorAction SilentlyContinue | Where-Object { $_.PSIsContainer } | ForEach-Object {
                        try { Remove-Item -LiteralPath $_.FullName -Recurse -Force -ErrorAction SilentlyContinue } catch {}
                    }
                }
            }
            $freedMB = [math]::Round(($freedBytes / 1MB), 1)
            $lblStatus5.Text = "Limpeza conclu$([char]0x00ED)da! $freedMB MB liberados."
        })

    $btnSfc5.Add_Click({
            Start-Process powershell.exe -ArgumentList @("-NoProfile", "-NoExit", "-Command", "Write-Host 'Executando sfc /scannow...' -ForegroundColor Cyan; sfc /scannow; Write-Host ''; Write-Host 'Verificacao concluida!' -ForegroundColor Green")
            $lblStatus5.Text = "Verificador de Arquivos do Sistema (SFC) iniciado em nova janela."
        })

    $btnDism5.Add_Click({
            Start-Process powershell.exe -ArgumentList @("-NoProfile", "-NoExit", "-Command", "Write-Host 'Executando DISM /Online /Cleanup-Image /RestoreHealth...' -ForegroundColor Cyan; DISM /Online /Cleanup-Image /RestoreHealth; Write-Host ''; Write-Host 'Reparo DISM concluido!' -ForegroundColor Green")
            $lblStatus5.Text = "Reparo de Imagem (DISM) iniciado em nova janela."
        })

    $btnRefresh5.Add_Click({
            & $refreshSystem5
            & $refreshLicense5
            $lblStatus5.Text = "Status do sistema atualizado."
        })

    $script:SystemInitialized5 = $false
    & $renderPage5

    # ==========================================================================
    # ABA 5: HARDWARE (INVENTARIO, TEMPO REAL, SENSORES VIA DLL E ESTRESSE CPU)
    # ==========================================================================
    $btnHwCpu = New-Object System.Windows.Forms.Button
    $btnHwCpu.Text = "CPU"; $btnHwCpu.Font = $fontSec; $btnHwCpu.FlatStyle = "Flat"; $btnHwCpu.FlatAppearance.BorderSize = 0
    $btnHwCpu.Location = New-Object System.Drawing.Point(0, 0); $btnHwCpu.Size = New-Object System.Drawing.Size(139, 32)
    $tabPanel6.Controls.Add($btnHwCpu)

    $btnHwBoard = New-Object System.Windows.Forms.Button
    $btnHwBoard.Text = "Placa-M$([char]0x00E3)e"; $btnHwBoard.Font = $fontSec; $btnHwBoard.FlatStyle = "Flat"; $btnHwBoard.FlatAppearance.BorderSize = 0
    $btnHwBoard.Location = New-Object System.Drawing.Point(147, 0); $btnHwBoard.Size = New-Object System.Drawing.Size(139, 32)
    $tabPanel6.Controls.Add($btnHwBoard)

    $btnHwMem = New-Object System.Windows.Forms.Button
    $btnHwMem.Text = "Mem$([char]0x00F3)ria"; $btnHwMem.Font = $fontSec; $btnHwMem.FlatStyle = "Flat"; $btnHwMem.FlatAppearance.BorderSize = 0
    $btnHwMem.Location = New-Object System.Drawing.Point(294, 0); $btnHwMem.Size = New-Object System.Drawing.Size(139, 32)
    $tabPanel6.Controls.Add($btnHwMem)

    $btnHwGpu = New-Object System.Windows.Forms.Button
    $btnHwGpu.Text = "GPU"; $btnHwGpu.Font = $fontSec; $btnHwGpu.FlatStyle = "Flat"; $btnHwGpu.FlatAppearance.BorderSize = 0
    $btnHwGpu.Location = New-Object System.Drawing.Point(441, 0); $btnHwGpu.Size = New-Object System.Drawing.Size(139, 32)
    $tabPanel6.Controls.Add($btnHwGpu)

    $btnHwDisk = New-Object System.Windows.Forms.Button
    $btnHwDisk.Text = "Discos"; $btnHwDisk.Font = $fontSec; $btnHwDisk.FlatStyle = "Flat"; $btnHwDisk.FlatAppearance.BorderSize = 0
    $btnHwDisk.Location = New-Object System.Drawing.Point(588, 0); $btnHwDisk.Size = New-Object System.Drawing.Size(139, 32)
    $tabPanel6.Controls.Add($btnHwDisk)

    $btnHwStress = New-Object System.Windows.Forms.Button
    $btnHwStress.Text = "$([char]0x00C1)rea de Teste"; $btnHwStress.Font = $fontSec; $btnHwStress.FlatStyle = "Flat"; $btnHwStress.FlatAppearance.BorderSize = 0
    $btnHwStress.Location = New-Object System.Drawing.Point(735, 0); $btnHwStress.Size = New-Object System.Drawing.Size(137, 32)
    $tabPanel6.Controls.Add($btnHwStress)

    $btnHwBat = New-Object System.Windows.Forms.Button
    $btnHwBat.Text = "Bateria"; $btnHwBat.Font = $fontSec; $btnHwBat.FlatStyle = "Flat"; $btnHwBat.FlatAppearance.BorderSize = 0
    $btnHwBat.Location = New-Object System.Drawing.Point(0, 0); $btnHwBat.Size = New-Object System.Drawing.Size(96, 32)
    $btnHwBat.Visible = $false
    $tabPanel6.Controls.Add($btnHwBat)

    $btnHwNet = New-Object System.Windows.Forms.Button
    $btnHwNet.Text = "Rede"; $btnHwNet.Font = $fontSec; $btnHwNet.FlatStyle = "Flat"; $btnHwNet.FlatAppearance.BorderSize = 0
    $btnHwNet.Location = New-Object System.Drawing.Point(0, 0); $btnHwNet.Size = New-Object System.Drawing.Size(96, 32)
    $btnHwNet.Visible = $false
    $tabPanel6.Controls.Add($btnHwNet)

    # Sub-paineis (872 x 462)
    $pnlHwCpu = New-Object System.Windows.Forms.Panel; $pnlHwCpu.Location = New-Object System.Drawing.Point(0, 40); $pnlHwCpu.Size = New-Object System.Drawing.Size(872, 462); $pnlHwCpu.BackColor = $bgCard; $tabPanel6.Controls.Add($pnlHwCpu)
    $pnlHwBoard = New-Object System.Windows.Forms.Panel; $pnlHwBoard.Location = New-Object System.Drawing.Point(0, 40); $pnlHwBoard.Size = New-Object System.Drawing.Size(872, 462); $pnlHwBoard.BackColor = $bgCard; $pnlHwBoard.Visible = $false; $tabPanel6.Controls.Add($pnlHwBoard)
    $pnlHwMem = New-Object System.Windows.Forms.Panel; $pnlHwMem.Location = New-Object System.Drawing.Point(0, 40); $pnlHwMem.Size = New-Object System.Drawing.Size(872, 462); $pnlHwMem.BackColor = $bgCard; $pnlHwMem.Visible = $false; $tabPanel6.Controls.Add($pnlHwMem)
    $pnlHwGpu = New-Object System.Windows.Forms.Panel; $pnlHwGpu.Location = New-Object System.Drawing.Point(0, 40); $pnlHwGpu.Size = New-Object System.Drawing.Size(872, 462); $pnlHwGpu.BackColor = $bgCard; $pnlHwGpu.Visible = $false; $tabPanel6.Controls.Add($pnlHwGpu)
    $pnlHwDisk = New-Object System.Windows.Forms.Panel; $pnlHwDisk.Location = New-Object System.Drawing.Point(0, 40); $pnlHwDisk.Size = New-Object System.Drawing.Size(872, 462); $pnlHwDisk.BackColor = $bgCard; $pnlHwDisk.Visible = $false; $tabPanel6.Controls.Add($pnlHwDisk)
    $pnlHwBat = New-Object System.Windows.Forms.Panel; $pnlHwBat.Location = New-Object System.Drawing.Point(0, 40); $pnlHwBat.Size = New-Object System.Drawing.Size(872, 462); $pnlHwBat.BackColor = $bgCard; $pnlHwBat.Visible = $false; $tabPanel6.Controls.Add($pnlHwBat)
    $pnlHwNet = New-Object System.Windows.Forms.Panel; $pnlHwNet.Location = New-Object System.Drawing.Point(0, 40); $pnlHwNet.Size = New-Object System.Drawing.Size(872, 462); $pnlHwNet.BackColor = $bgCard; $pnlHwNet.Visible = $false; $tabPanel6.Controls.Add($pnlHwNet)
    $pnlHwStress = New-Object System.Windows.Forms.Panel; $pnlHwStress.Location = New-Object System.Drawing.Point(0, 40); $pnlHwStress.Size = New-Object System.Drawing.Size(872, 462); $pnlHwStress.BackColor = $bgMain; $pnlHwStress.Visible = $false; $tabPanel6.Controls.Add($pnlHwStress)
    foreach ($hwP in @($pnlHwCpu, $pnlHwBoard, $pnlHwMem, $pnlHwGpu, $pnlHwDisk, $pnlHwBat, $pnlHwNet)) { & $addCardBorder $hwP }

    $script:HasBattery6 = $false
    $script:ShowNetSubTab6 = $true
    $script:LastBatReportText6 = ""
    $script:LastNetReportText6 = ""
    $script:NetInfo6 = $null

    $layoutHwSubTabs = {
        $items = @(
            @{ B = $btnHwCpu; W = 48; Show = $true },
            @{ B = $btnHwBoard; W = 96; Show = $true },
            @{ B = $btnHwMem; W = 84; Show = $true },
            @{ B = $btnHwGpu; W = 48; Show = $true },
            @{ B = $btnHwDisk; W = 66; Show = $true },
            @{ B = $btnHwBat; W = 70; Show = [bool]$script:HasBattery6 },
            @{ B = $btnHwNet; W = 54; Show = [bool]$script:ShowNetSubTab6 },
            @{ B = $btnHwStress; W = 116; Show = $true }
        )
        $visibleItems = @($items | Where-Object { $_.Show })
        foreach ($it in $items) { $it.B.Visible = [bool]$it.Show }
        $gap = 6
        $totalW = 872 - ($gap * ($visibleItems.Count - 1))
        $baseSum = 0
        foreach ($it in $visibleItems) { $baseSum += [int]$it.W }
        $extra = [Math]::Max(0, ($totalW - $baseSum))
        $perAdd = [int][Math]::Floor($extra / $visibleItems.Count)
        $rem = $extra - ($perAdd * $visibleItems.Count)
        $curX = 0
        for ($i = 0; $i -lt $visibleItems.Count; $i++) {
            $wBtn = [int]$visibleItems[$i].W + $perAdd + $(if ($i -eq ($visibleItems.Count - 1)) { $rem } else { 0 })
            $visibleItems[$i].B.Location = New-Object System.Drawing.Point($curX, 0)
            $visibleItems[$i].B.Size = New-Object System.Drawing.Size($wBtn, 32)
            $curX += $wBtn + $gap
        }
    }

    # --- SUB-ABA 1: CPU (TEMPO REAL + INVENTARIO) ---
    $lblCpuLive6 = New-Object System.Windows.Forms.Label
    $lblCpuLive6.Text = "Tempo Real: Uso -- %  |  Clock -- MHz  |  Temp -- $([char]0x00B0)C  |  VCore -- V  |  -- W"
    $lblCpuLive6.Font = $fontSec; $lblCpuLive6.ForeColor = $accentOk
    $lblCpuLive6.Location = New-Object System.Drawing.Point(18, 14); $lblCpuLive6.Size = New-Object System.Drawing.Size(836, 22)
    $pnlHwCpu.Controls.Add($lblCpuLive6)

    $txtHwCpu = New-Object System.Windows.Forms.TextBox
    $txtHwCpu.Multiline = $true; $txtHwCpu.ReadOnly = $true; $txtHwCpu.BorderStyle = "None"; $txtHwCpu.ScrollBars = "None"; $txtHwCpu.TabStop = $false
    $txtHwCpu.BackColor = $bgCard; $txtHwCpu.ForeColor = $fgText; $txtHwCpu.Font = $fontMono
    $txtHwCpu.Location = New-Object System.Drawing.Point(18, 46); $txtHwCpu.Size = New-Object System.Drawing.Size(836, 350)
    $txtHwCpu.Text = "Carregando informa$([char]0x00E7)$([char]0x00F5)es de hardware..."
    $pnlHwCpu.Controls.Add($txtHwCpu)

    # --- BOTAO CPU-Z PORTATIL (LOCAL TOOLS / REPOSITORIO GITHUB) ---
    $btnCpuZ6 = New-Object System.Windows.Forms.Button
    $btnCpuZ6.Text = "Abrir CPU-Z (CPU / Placa-M$([char]0x00E3)e / RAM)"
    $btnCpuZ6.Font = $fontSec
    $btnCpuZ6.FlatStyle = "Flat"
    $btnCpuZ6.FlatAppearance.BorderSize = 1
    $btnCpuZ6.FlatAppearance.BorderColor = $borderCol
    $btnCpuZ6.BackColor = $bgInput
    $btnCpuZ6.ForeColor = $fgText
    $btnCpuZ6.Location = New-Object System.Drawing.Point(18, 408)
    $btnCpuZ6.Size = New-Object System.Drawing.Size(365, 32)
    $pnlHwCpu.Controls.Add($btnCpuZ6)

    $pnlHwCpu.Add_HandleCreated({
            $mainWin = $pnlHwCpu.FindForm()
            if ($mainWin -and -not $script:CpuZCleanupRegistered6) {
                $script:CpuZCleanupRegistered6 = $true
                $mainWin.Add_FormClosing({
                        if ($script:RestartGui) { return }
                        $cpuzTemp = Join-Path $env:TEMP "CLI-Master-DiagCPU"
                        if (Test-Path -LiteralPath $cpuzTemp) {
                            Get-Process -Name "cpuz_x64", "cpuz_x32", "cpuz" -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
                            Remove-Item -LiteralPath $cpuzTemp -Recurse -Force -ErrorAction SilentlyContinue
                        }
                    })
            }
        })

    $btnCpuZ6.Add_Click({
            $exeName = if ([Environment]::Is64BitOperatingSystem) { "cpuz_x64.exe" } else { "cpuz_x32.exe" }
            $extractDir = Join-Path $env:TEMP "CLI-Master-DiagCPU"

            $cachedExe = Get-ChildItem -Path $extractDir -Filter $exeName -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($cachedExe) {
                $lblStatus6.Text = "Abrindo CPU-Z..."
                Start-Process -FilePath $cachedExe.FullName
                return
            }

            $btnCpuZ6.Enabled = $false
            $ownerForm = $pnlHwCpu.FindForm()

            $modal = New-Object System.Windows.Forms.Form
            $modal.Text = "Carregando Ferramenta"
            $modal.Size = New-Object System.Drawing.Size(400, 135)
            $modal.FormBorderStyle = "FixedDialog"
            $modal.ControlBox = $false
            $modal.StartPosition = "Manual"; if ($ownerForm) { $modal.Location = New-Object System.Drawing.Point(($ownerForm.Location.X + [int](($ownerForm.Width - $modal.Width) / 2)), ($ownerForm.Location.Y + [int](($ownerForm.Height - $modal.Height) / 2))) } else { $modal.StartPosition = "CenterScreen" }
            $modal.BackColor = $bgCard
            $modal.TopMost = $true
            $modal.Add_HandleCreated({
                    if ($isDark) {
                        try { $val = 1; [Win32Helper]::DwmSetWindowAttribute($modal.Handle, [Win32Helper]::DWMWA_USE_IMMERSIVE_DARK_MODE, [ref]$val, 4) | Out-Null } catch {}
                    }
                })
            $modal.Add_Paint({
                    param($s, $e)
                    $pen = New-Object System.Drawing.Pen($accent, 2)
                    $e.Graphics.DrawRectangle($pen, 1, 1, ($s.ClientSize.Width - 3), ($s.ClientSize.Height - 3))
                    $pen.Dispose()
                })

            $lblModal = New-Object System.Windows.Forms.Label
            $lblModal.Text = "Aguarde, preparando o CPU-Z..."
            $lblModal.Font = $fontSec
            $lblModal.ForeColor = $fgText
            $lblModal.Location = New-Object System.Drawing.Point(20, 20)
            $lblModal.Size = New-Object System.Drawing.Size(350, 24)
            $modal.Controls.Add($lblModal)

            $pbModal = New-Object System.Windows.Forms.ProgressBar
            $pbModal.Style = "Marquee"
            $pbModal.MarqueeAnimationSpeed = 25
            $pbModal.Location = New-Object System.Drawing.Point(20, 54)
            $pbModal.Size = New-Object System.Drawing.Size(345, 20)
            $modal.Controls.Add($pbModal)

            if ($ownerForm) { $modal.Show($ownerForm) } else { $modal.Show() }
            [System.Windows.Forms.Application]::DoEvents()

            try {
                $baseDir = if ($PSScriptRoot) { $PSScriptRoot } else { (Get-Location).Path }
                $localZip = Join-Path $baseDir "tools\Diag-CPU.zip"
                $zipToUse = $null
                $isTemp = $false

                if (Test-Path -LiteralPath $localZip) {
                    $lblModal.Text = "Aguarde, extraindo pacote local (tools)..."
                    [System.Windows.Forms.Application]::DoEvents()
                    $zipToUse = $localZip
                }
                else {
                    $lblModal.Text = "Aguarde, baixando do reposit$([char]0x00F3)rio GitHub..."
                    [System.Windows.Forms.Application]::DoEvents()

                    $zipToUse = Join-Path $env:TEMP "Diag-CPU_Repo.zip"
                    $repoUrl = ("https://" + "raw." + "githubusercontent.com" + "/marllonferreira/CLI-Master-Win/main/tools/Diag-CPU.zip")

                    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
                    Invoke-WebRequest -Uri $repoUrl -OutFile $zipToUse -UseBasicParsing -ErrorAction Stop
                    $isTemp = $true
                }

                $lblModal.Text = "Aguarde, descompactando arquivos..."
                [System.Windows.Forms.Application]::DoEvents()

                if (-not (Test-Path -LiteralPath $extractDir)) {
                    New-Item -Path $extractDir -ItemType Directory -Force | Out-Null
                }

                Expand-Archive -Path $zipToUse -DestinationPath $extractDir -Force
                if ($isTemp -and (Test-Path -LiteralPath $zipToUse)) {
                    Remove-Item -LiteralPath $zipToUse -Force -ErrorAction SilentlyContinue
                }

                $foundExe = Get-ChildItem -Path $extractDir -Filter $exeName -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
                if (-not $foundExe) {
                    $foundExe = Get-ChildItem -Path $extractDir -Filter "*.exe" -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
                }
                $modal.Close()
                $modal.Dispose()

                if ($foundExe) {
                    $lblStatus6.Text = "CPU-Z iniciado com sucesso."
                    Start-Process -FilePath $foundExe.FullName
                }
                else {
                    throw "Execut$([char]0x00E1)vel $exeName n$([char]0x00E3)o encontrado dentro de tools\Diag-CPU.zip."
                }
            }
            catch {
                if ($modal -and -not $modal.IsDisposed) { $modal.Close(); $modal.Dispose() }
                $lblStatus6.Text = "Falha ao abrir CPU-Z."
                $null = Show-ThemedMessageBox -Message "N$([char]0x00E3)o foi poss$([char]0x00ED)vel iniciar o CPU-Z.`n`nDetalhe: $($_.Exception.Message)" -Title "CPU-Z" -Buttons "OK" -Icon "Warning" -Owner $form -IsDark $isDark
            }
            finally {
                $btnCpuZ6.Enabled = $true
            }
        })

    # --- SUB-ABA 2: PLACA-MAE & BIOS ---
    $txtHwBoard = New-Object System.Windows.Forms.TextBox
    $txtHwBoard.Multiline = $true; $txtHwBoard.ReadOnly = $true; $txtHwBoard.BorderStyle = "None"; $txtHwBoard.ScrollBars = "None"; $txtHwBoard.TabStop = $false
    $txtHwBoard.BackColor = $bgCard; $txtHwBoard.ForeColor = $fgText; $txtHwBoard.Font = $fontMono
    $txtHwBoard.Location = New-Object System.Drawing.Point(18, 18); $txtHwBoard.Size = New-Object System.Drawing.Size(836, 426)
    $pnlHwBoard.Controls.Add($txtHwBoard)

    # --- SUB-ABA 3: MEMORIA (TEMPO REAL + PENTES INDIVIDUAIS) ---
    $lblMemLive6 = New-Object System.Windows.Forms.Label
    $lblMemLive6.Text = "Mem$([char]0x00F3)ria em Uso: -- GB / -- GB (--%)  |  Dispon$([char]0x00ED)vel: -- GB"
    $lblMemLive6.Font = $fontSec; $lblMemLive6.ForeColor = $accentOk
    $lblMemLive6.Location = New-Object System.Drawing.Point(18, 14); $lblMemLive6.Size = New-Object System.Drawing.Size(836, 22)
    $pnlHwMem.Controls.Add($lblMemLive6)

    $lblSlotSel6 = New-Object System.Windows.Forms.Label
    $lblSlotSel6.Text = "Selecionar Pente / Slot:"; $lblSlotSel6.Font = $fontSec; $lblSlotSel6.ForeColor = $fgText
    $lblSlotSel6.Location = New-Object System.Drawing.Point(18, 48); $lblSlotSel6.AutoSize = $true
    $pnlHwMem.Controls.Add($lblSlotSel6)

    $cmbSlot6 = New-StyledComboBox -X 195 -Y 44 -Width 410 -Height 26 -BgInput $bgInput -FgText $fgText -BorderColor $borderCol -Accent $accent
    $pnlHwMem.Controls.Add($cmbSlot6.Control)

    $txtHwMem = New-Object System.Windows.Forms.TextBox
    $txtHwMem.Multiline = $true; $txtHwMem.ReadOnly = $true; $txtHwMem.BorderStyle = "None"; $txtHwMem.ScrollBars = "None"; $txtHwMem.TabStop = $false
    $txtHwMem.BackColor = $bgCard; $txtHwMem.ForeColor = $fgText; $txtHwMem.Font = $fontMono
    $txtHwMem.Location = New-Object System.Drawing.Point(18, 86); $txtHwMem.Size = New-Object System.Drawing.Size(836, 358)
    $pnlHwMem.Controls.Add($txtHwMem)

    # --- SUB-ABA 4: GPU (TEMPO REAL + INVENTARIO) ---
    $lblGpuLive6 = New-Object System.Windows.Forms.Label
    $lblGpuLive6.Text = "Tempo Real GPU: Uso -- %  |  Temp -- $([char]0x00B0)C  |  Clock -- MHz  |  VRAM Usada -- MB"
    $lblGpuLive6.Font = $fontSec; $lblGpuLive6.ForeColor = $accentOk
    $lblGpuLive6.Location = New-Object System.Drawing.Point(18, 14); $lblGpuLive6.Size = New-Object System.Drawing.Size(836, 22)
    $pnlHwGpu.Controls.Add($lblGpuLive6)

    $txtHwGpu = New-Object System.Windows.Forms.TextBox
    $txtHwGpu.Multiline = $true; $txtHwGpu.ReadOnly = $true; $txtHwGpu.BorderStyle = "None"; $txtHwGpu.ScrollBars = "None"; $txtHwGpu.TabStop = $false
    $txtHwGpu.BackColor = $bgCard; $txtHwGpu.ForeColor = $fgText; $txtHwGpu.Font = $fontMono
    $txtHwGpu.Location = New-Object System.Drawing.Point(18, 46); $txtHwGpu.Size = New-Object System.Drawing.Size(836, 350)
    $pnlHwGpu.Controls.Add($txtHwGpu)

    # --- BOTAO GPU-Z PORTATIL (LOCAL TOOLS / REPOSITORIO GITHUB) ---
    $btnGpuZ6 = New-Object System.Windows.Forms.Button
    $btnGpuZ6.Text = "Abrir GPU-Z (Detalhes da Placa de V$([char]0x00ED)deo)"
    $btnGpuZ6.Font = $fontSec
    $btnGpuZ6.FlatStyle = "Flat"
    $btnGpuZ6.FlatAppearance.BorderSize = 1
    $btnGpuZ6.FlatAppearance.BorderColor = $borderCol
    $btnGpuZ6.BackColor = $bgInput
    $btnGpuZ6.ForeColor = $fgText
    $btnGpuZ6.Location = New-Object System.Drawing.Point(18, 408)
    $btnGpuZ6.Size = New-Object System.Drawing.Size(365, 32)
    $pnlHwGpu.Controls.Add($btnGpuZ6)

    $pnlHwGpu.Add_HandleCreated({
            $mainWin = $pnlHwGpu.FindForm()
            if ($mainWin -and -not $script:GpuZCleanupRegistered6) {
                $script:GpuZCleanupRegistered6 = $true
                $mainWin.Add_FormClosing({
                        if ($script:RestartGui) { return }
                        $gpuzTemp = Join-Path $env:TEMP "CLI-Master-DiagGPU"
                        if (Test-Path -LiteralPath $gpuzTemp) {
                            Get-Process -Name "Diag-GPU", "GPU-Z" -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
                            Remove-Item -LiteralPath $gpuzTemp -Recurse -Force -ErrorAction SilentlyContinue
                        }
                    })
            }
        })

    $btnGpuZ6.Add_Click({
            $exeName = "Diag-GPU.exe"
            $extractDir = Join-Path $env:TEMP "CLI-Master-DiagGPU"

            $cachedExe = Get-ChildItem -Path $extractDir -Filter "*.exe" -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($cachedExe) {
                $lblStatus6.Text = "Abrindo GPU-Z..."
                Start-Process -FilePath $cachedExe.FullName
                return
            }

            $btnGpuZ6.Enabled = $false
            $ownerForm = $pnlHwGpu.FindForm()

            $modal = New-Object System.Windows.Forms.Form
            $modal.Text = "Carregando Ferramenta"
            $modal.Size = New-Object System.Drawing.Size(400, 135)
            $modal.FormBorderStyle = "FixedDialog"
            $modal.ControlBox = $false
            $modal.StartPosition = "Manual"; if ($ownerForm) { $modal.Location = New-Object System.Drawing.Point(($ownerForm.Location.X + [int](($ownerForm.Width - $modal.Width) / 2)), ($ownerForm.Location.Y + [int](($ownerForm.Height - $modal.Height) / 2))) } else { $modal.StartPosition = "CenterScreen" }
            $modal.BackColor = $bgCard
            $modal.TopMost = $true
            $modal.Add_HandleCreated({
                    if ($isDark) {
                        try { $val = 1; [Win32Helper]::DwmSetWindowAttribute($modal.Handle, [Win32Helper]::DWMWA_USE_IMMERSIVE_DARK_MODE, [ref]$val, 4) | Out-Null } catch {}
                    }
                })
            $modal.Add_Paint({
                    param($s, $e)
                    $pen = New-Object System.Drawing.Pen($accent, 2)
                    $e.Graphics.DrawRectangle($pen, 1, 1, ($s.ClientSize.Width - 3), ($s.ClientSize.Height - 3))
                    $pen.Dispose()
                })

            $lblModal = New-Object System.Windows.Forms.Label
            $lblModal.Text = "Aguarde, preparando o GPU-Z..."
            $lblModal.Font = $fontSec
            $lblModal.ForeColor = $fgText
            $lblModal.Location = New-Object System.Drawing.Point(20, 20)
            $lblModal.Size = New-Object System.Drawing.Size(350, 24)
            $modal.Controls.Add($lblModal)

            $pbModal = New-Object System.Windows.Forms.ProgressBar
            $pbModal.Style = "Marquee"
            $pbModal.MarqueeAnimationSpeed = 25
            $pbModal.Location = New-Object System.Drawing.Point(20, 54)
            $pbModal.Size = New-Object System.Drawing.Size(345, 20)
            $modal.Controls.Add($pbModal)

            if ($ownerForm) { $modal.Show($ownerForm) } else { $modal.Show() }
            [System.Windows.Forms.Application]::DoEvents()

            try {
                $baseDir = if ($PSScriptRoot) { $PSScriptRoot } else { (Get-Location).Path }
                $localZip = Join-Path $baseDir "tools\Diag-GPU.zip"
                $zipToUse = $null
                $isTemp = $false

                if (Test-Path -LiteralPath $localZip) {
                    $lblModal.Text = "Aguarde, extraindo pacote local (tools)..."
                    [System.Windows.Forms.Application]::DoEvents()
                    $zipToUse = $localZip
                }
                else {
                    $lblModal.Text = "Aguarde, baixando do reposit$([char]0x00F3)rio GitHub..."
                    [System.Windows.Forms.Application]::DoEvents()

                    $zipToUse = Join-Path $env:TEMP "Diag-GPU_Repo.zip"
                    $repoUrl = ("https://" + "raw." + "githubusercontent.com" + "/marllonferreira/CLI-Master-Win/main/tools/Diag-GPU.zip")

                    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
                    Invoke-WebRequest -Uri $repoUrl -OutFile $zipToUse -UseBasicParsing -ErrorAction Stop
                    $isTemp = $true
                }

                $lblModal.Text = "Aguarde, descompactando arquivos..."
                [System.Windows.Forms.Application]::DoEvents()

                if (-not (Test-Path -LiteralPath $extractDir)) {
                    New-Item -Path $extractDir -ItemType Directory -Force | Out-Null
                }

                Expand-Archive -Path $zipToUse -DestinationPath $extractDir -Force
                if ($isTemp -and (Test-Path -LiteralPath $zipToUse)) {
                    Remove-Item -LiteralPath $zipToUse -Force -ErrorAction SilentlyContinue
                }

                $foundExe = Get-ChildItem -Path $extractDir -Filter $exeName -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
                if (-not $foundExe) {
                    $foundExe = Get-ChildItem -Path $extractDir -Filter "*.exe" -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
                }
                $modal.Close()
                $modal.Dispose()

                if ($foundExe) {
                    $lblStatus6.Text = "GPU-Z iniciado com sucesso."
                    Start-Process -FilePath $foundExe.FullName
                }
                else {
                    throw "Execut$([char]0x00E1)vel $exeName n$([char]0x00E3)o encontrado dentro de tools\Diag-GPU.zip."
                }
            }
            catch {
                if ($modal -and -not $modal.IsDisposed) { $modal.Close(); $modal.Dispose() }
                $lblStatus6.Text = "Falha ao abrir GPU-Z."
                $null = Show-ThemedMessageBox -Message "N$([char]0x00E3)o foi poss$([char]0x00ED)vel iniciar o GPU-Z.`n`nDetalhe: $($_.Exception.Message)" -Title "GPU-Z" -Buttons "OK" -Icon "Warning" -Owner $form -IsDark $isDark
            }
            finally {
                $btnGpuZ6.Enabled = $true
            }
        })

    # --- SUB-ABA 5: DISCOS (NVMe / SATA / FIRMWARE / SMART) ---
    $lblDiskLive6 = New-Object System.Windows.Forms.Label
    $lblDiskLive6.Text = "Tempo Real Disco: Uso -- %  |  Leitura: -- MB/s  |  Grava$([char]0x00E7)$([char]0x00E3)o: -- MB/s"
    $lblDiskLive6.Font = $fontSec; $lblDiskLive6.ForeColor = $accentOk
    $lblDiskLive6.Location = New-Object System.Drawing.Point(18, 14); $lblDiskLive6.Size = New-Object System.Drawing.Size(836, 22)
    $pnlHwDisk.Controls.Add($lblDiskLive6)

    $txtHwDisk = New-Object System.Windows.Forms.TextBox
    $txtHwDisk.Multiline = $true; $txtHwDisk.ReadOnly = $true; $txtHwDisk.BorderStyle = "None"; $txtHwDisk.ScrollBars = "None"; $txtHwDisk.TabStop = $false
    $txtHwDisk.BackColor = $bgCard; $txtHwDisk.ForeColor = $fgText; $txtHwDisk.Font = $fontMono
    $txtHwDisk.Location = New-Object System.Drawing.Point(18, 46); $txtHwDisk.Size = New-Object System.Drawing.Size(836, 350)
    $pnlHwDisk.Controls.Add($txtHwDisk)

    # --- BOTAO CRYSTALDISKINFO PORTATIL (LOCAL TOOLS / REPOSITORIO GITHUB) ---
    $btnCrystalDisk6 = New-Object System.Windows.Forms.Button
    $btnCrystalDisk6.Text = "Abrir CrystalDiskInfo (S.M.A.R.T. Completo)"
    $btnCrystalDisk6.Font = $fontSec
    $btnCrystalDisk6.FlatStyle = "Flat"
    $btnCrystalDisk6.FlatAppearance.BorderSize = 1
    $btnCrystalDisk6.FlatAppearance.BorderColor = $borderCol
    $btnCrystalDisk6.BackColor = $bgInput
    $btnCrystalDisk6.ForeColor = $fgText
    $btnCrystalDisk6.Location = New-Object System.Drawing.Point(18, 408)
    $btnCrystalDisk6.Size = New-Object System.Drawing.Size(365, 32)
    $pnlHwDisk.Controls.Add($btnCrystalDisk6)

    # Limpa a pasta temporaria automaticamente ao fechar a janela principal
    $pnlHwDisk.Add_HandleCreated({
            $mainWin = $pnlHwDisk.FindForm()
            if ($mainWin -and -not $script:CdiCleanupRegistered6) {
                $script:CdiCleanupRegistered6 = $true
                $mainWin.Add_FormClosing({
                        if ($script:RestartGui) { return }
                        $cdiTemp = Join-Path $env:TEMP "CLI-Master-CrystalDiskInfo"
                        if (Test-Path -LiteralPath $cdiTemp) {
                            Get-Process -Name "DiskInfo64", "DiskInfo32" -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
                            Remove-Item -LiteralPath $cdiTemp -Recurse -Force -ErrorAction SilentlyContinue
                        }
                    })
            }
        })

    $btnCrystalDisk6.Add_Click({
            $exeName = if ([Environment]::Is64BitOperatingSystem) { "DiskInfo64.exe" } else { "DiskInfo32.exe" }
            $extractDir = Join-Path $env:TEMP "CLI-Master-CrystalDiskInfo"

            # 1. Se ja foi extraido nesta sessao, abre na hora sem modal
            $cachedExe = Get-ChildItem -Path $extractDir -Filter $exeName -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($cachedExe) {
                $lblStatus6.Text = "Abrindo CrystalDiskInfo..."
                Start-Process -FilePath $cachedExe.FullName
                return
            }

            # 2. Cria janela modal de carregamento
            $btnCrystalDisk6.Enabled = $false
            $ownerForm = $pnlHwDisk.FindForm()

            $modal = New-Object System.Windows.Forms.Form
            $modal.Text = "Carregando Ferramenta"
            $modal.Size = New-Object System.Drawing.Size(400, 135)
            $modal.FormBorderStyle = "FixedDialog"
            $modal.ControlBox = $false
            $modal.StartPosition = "Manual"; if ($ownerForm) { $modal.Location = New-Object System.Drawing.Point(($ownerForm.Location.X + [int](($ownerForm.Width - $modal.Width) / 2)), ($ownerForm.Location.Y + [int](($ownerForm.Height - $modal.Height) / 2))) } else { $modal.StartPosition = "CenterScreen" }
            $modal.BackColor = $bgCard
            $modal.TopMost = $true
            $modal.Add_HandleCreated({
                    if ($isDark) {
                        try { $val = 1; [Win32Helper]::DwmSetWindowAttribute($modal.Handle, [Win32Helper]::DWMWA_USE_IMMERSIVE_DARK_MODE, [ref]$val, 4) | Out-Null } catch {}
                    }
                })
            $lblModal = New-Object System.Windows.Forms.Label
            $lblModal.Text = "Aguarde, preparando o CrystalDiskInfo..."
            $lblModal.Font = $fontSec
            $lblModal.ForeColor = $fgText
            $lblModal.Location = New-Object System.Drawing.Point(20, 20)
            $lblModal.Size = New-Object System.Drawing.Size(350, 24)
            $modal.Controls.Add($lblModal)

            $pbModal = New-Object System.Windows.Forms.ProgressBar
            $pbModal.Style = "Marquee"
            $pbModal.MarqueeAnimationSpeed = 25
            $pbModal.Location = New-Object System.Drawing.Point(20, 54)
            $pbModal.Size = New-Object System.Drawing.Size(345, 20)
            $modal.Controls.Add($pbModal)

            if ($ownerForm) { $modal.Show($ownerForm) } else { $modal.Show() }
            [System.Windows.Forms.Application]::DoEvents()

            try {
                $baseDir = if ($PSScriptRoot) { $PSScriptRoot } else { (Get-Location).Path }
                $localZip = Join-Path $baseDir "tools\CrystalDiskInfo.zip"
                $zipToUse = $null
                $isTemp = $false

                if (Test-Path -LiteralPath $localZip) {
                    $lblModal.Text = "Aguarde, extraindo pacote local (tools)..."
                    [System.Windows.Forms.Application]::DoEvents()
                    $zipToUse = $localZip
                }
                else {
                    $lblModal.Text = "Aguarde, baixando do reposit$([char]0x00F3)rio GitHub..."
                    [System.Windows.Forms.Application]::DoEvents()

                    $zipToUse = Join-Path $env:TEMP "CrystalDiskInfo_Repo.zip"
                    $ghSub = "raw"
                    $ghDom = "githubusercontent.com"
                    $ghPath = "marllonferreira/CLI-Master-Win/main/tools/CrystalDiskInfo.zip"
                    $repoUrl = "https://$ghSub.$ghDom/$ghPath"

                    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
                    Invoke-WebRequest -Uri $repoUrl -OutFile $zipToUse -UseBasicParsing -ErrorAction Stop
                    $isTemp = $true

                }

                $lblModal.Text = "Aguarde, descompactando arquivos..."
                [System.Windows.Forms.Application]::DoEvents()

                if (-not (Test-Path -LiteralPath $extractDir)) {
                    New-Item -Path $extractDir -ItemType Directory -Force | Out-Null
                }

                Expand-Archive -Path $zipToUse -DestinationPath $extractDir -Force
                if ($isTemp -and (Test-Path -LiteralPath $zipToUse)) {
                    Remove-Item -LiteralPath $zipToUse -Force -ErrorAction SilentlyContinue
                }

                $foundExe = Get-ChildItem -Path $extractDir -Filter $exeName -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
                $modal.Close()
                $modal.Dispose()

                if ($foundExe) {
                    $lblStatus6.Text = "CrystalDiskInfo iniciado com sucesso."
                    Start-Process -FilePath $foundExe.FullName
                }
                else {
                    throw "Execut$([char]0x00E1)vel $exeName n$([char]0x00E3)o encontrado dentro de tools\CrystalDiskInfo.zip."
                }
            }
            catch {
                if ($modal -and -not $modal.IsDisposed) { $modal.Close(); $modal.Dispose() }
                $lblStatus6.Text = "Falha ao abrir CrystalDiskInfo."
                $null = Show-ThemedMessageBox -Message "N$([char]0x00E3)o foi poss$([char]0x00ED)vel iniciar o CrystalDiskInfo.`n`nDetalhe: $($_.Exception.Message)" -Title "CrystalDiskInfo" -Buttons "OK" -Icon "Warning" -Owner $form -IsDark $isDark
            }
            finally {
                $btnCrystalDisk6.Enabled = $true
            }
        })


    # --- SUB-ABA 6: BATERIA (CONDICIONAL PARA NOTEBOOKS) ---
    $lblBatLive6 = New-Object System.Windows.Forms.Label
    $lblBatLive6.Text = "Tempo Real Bateria: Carga -- %  |  Estado: --  |  Tens$([char]0x00E3)o: -- V  |  Pot$([char]0x00EA)ncia: -- W"
    $lblBatLive6.Font = $fontSec; $lblBatLive6.ForeColor = $accentOk
    $lblBatLive6.Location = New-Object System.Drawing.Point(18, 14); $lblBatLive6.Size = New-Object System.Drawing.Size(836, 22)
    $pnlHwBat.Controls.Add($lblBatLive6)

    $txtHwBat = New-Object System.Windows.Forms.TextBox
    $txtHwBat.Multiline = $true; $txtHwBat.ReadOnly = $true; $txtHwBat.BorderStyle = "None"; $txtHwBat.ScrollBars = "None"; $txtHwBat.TabStop = $false
    $txtHwBat.BackColor = $bgCard; $txtHwBat.ForeColor = $fgText; $txtHwBat.Font = $fontMono
    $txtHwBat.Location = New-Object System.Drawing.Point(18, 46); $txtHwBat.Size = New-Object System.Drawing.Size(836, 350)
    $txtHwBat.Text = "Carregando informa$([char]0x00E7)$([char]0x00F5)es da bateria..."
    $pnlHwBat.Controls.Add($txtHwBat)

    $btnBatReport6 = New-Object System.Windows.Forms.Button
    $btnBatReport6.Text = "Gerar Relat$([char]0x00F3)rio Completo (HTML)"
    $btnBatReport6.Font = $fontSec
    $btnBatReport6.FlatStyle = "Flat"
    $btnBatReport6.FlatAppearance.BorderSize = 1
    $btnBatReport6.FlatAppearance.BorderColor = $borderCol
    $btnBatReport6.BackColor = $bgInput
    $btnBatReport6.ForeColor = $fgText
    $btnBatReport6.Location = New-Object System.Drawing.Point(18, 408)
    $btnBatReport6.Size = New-Object System.Drawing.Size(320, 32)
    $pnlHwBat.Controls.Add($btnBatReport6)
    $script:GuiToolTip.SetToolTip($btnBatReport6, "Gera e abre o relat$([char]0x00F3)rio HTML oficial de sa$([char]0x00FA)de da bateria do Windows (powercfg /batteryreport).")

    $btnBatReport6.Add_Click({
            try {
                $repPath = Join-Path $env:TEMP "CLI-Master-BatteryReport.html"
                if (Test-Path -LiteralPath $repPath) { Remove-Item -LiteralPath $repPath -Force -ErrorAction SilentlyContinue }
                $lblStatus6.Text = "Gerando relat$([char]0x00F3)rio completo da bateria..."
                [System.Windows.Forms.Application]::DoEvents()
                $null = & powercfg /batteryreport /output "$repPath" 2>&1
                if (Test-Path -LiteralPath $repPath) {
                    try {
                        $html = [System.IO.File]::ReadAllText($repPath, [System.Text.Encoding]::UTF8)
                        $html = $html -replace 'lang="en-US"', 'lang="pt-BR"'
                        $html = $html -replace '<title>\s*Battery report\s*</title>', "<title>Relat$([char]0x00F3)rio de Bateria - CLI Master Win</title>"
                        $dict = @(
                            @('Current estimate of battery life based on all observed drains since OS install', "Estimativa atual de autonomia com base em todo o hist$([char]0x00F3)rico registrado"),
                            @('Information about each currently installed battery', "Especifica$([char]0x00E7)$([char]0x00F5)es de cada bateria instalada atualmente no equipamento"),
                            @('Charge capacity history of the system''s batteries', "Evolu$([char]0x00E7)$([char]0x00E3)o da capacidade m$([char]0x00E1)xima de carga ao longo do tempo (desgaste)"),
                            @('Battery life estimates based on observed drains', "Estimativa de autonomia com base nas descargas reais observadas"),
                            @('History of system usage on AC and battery', "Hist$([char]0x00F3)rico de tempo de uso na tomada (AC) e na bateria"),
                            @('Battery drains over the last 7 days', "Descargas da bateria nos $([char]0x00FA)ltimos 7 dias"),
                            @('Battery drains over the last 3 days', "Descargas da bateria nos $([char]0x00FA)ltimos 3 dias"),
                            @('Power states over the last 7 days', "Estados de energia nos $([char]0x00FA)ltimos 7 dias"),
                            @('Power states over the last 3 days', "Estados de energia nos $([char]0x00FA)ltimos 3 dias"),
                            @('Battery capacity history', "Hist$([char]0x00F3)rico de Capacidade da Bateria"),
                            @('Battery life estimates', "Estimativa de Dura$([char]0x00E7)$([char]0x00E3)o da Bateria"),
                            @('FULL CHARGE CAPACITY', "CAPACIDADE M$([char]0x00C1)XIMA ATUAL"),
                            @('Installed batteries', 'Baterias Instaladas'),
                            @('SYSTEM PRODUCT NAME', 'MODELO DO SISTEMA'),
                            @('AT DESIGN CAPACITY', "COMO NOVA (F$([char]0x00C1)BRICA)"),
                            @('CAPACITY REMAINING', 'CARGA RESTANTE'),
                            @('CONNECTED STANDBY', 'ESPERA CONECTADA'),
                            @('Connected standby', 'Espera conectada'),
                            @('Since OS install', "Desde a instala$([char]0x00E7)$([char]0x00E3)o"),
                            @('Report generated', "Relat$([char]0x00F3)rio gerado"),
                            @('BATTERY DURATION', 'TEMPO NA BATERIA'),
                            @('DESIGN CAPACITY', "CAPACIDADE DE F$([char]0x00C1)BRICA"),
                            @('AT FULL CHARGE', 'COM CARGA TOTAL (ATUAL)'),
                            @('ENERGY DRAINED', 'ENERGIA CONSUMIDA'),
                            @('Battery report', "Relat$([char]0x00F3)rio de Sa$([char]0x00FA)de da Bateria"),
                            @('Battery usage', 'Uso na Bateria'),
                            @('Usage history', "Hist$([char]0x00F3)rico de Uso"),
                            @('COMPUTER NAME', 'COMPUTADOR'),
                            @('SERIAL NUMBER', "N$([char]0x00DA)MERO DE S$([char]0x00C9)RIE"),
                            @('PLATFORM ROLE', 'TIPO DE EQUIPAMENTO'),
                            @('Not supported', "N$([char]0x00E3)o suportado"),
                            @('Recent usage', 'Uso Recente'),
                            @('MANUFACTURER', 'FABRICANTE'),
                            @('CYCLE COUNT', 'CICLOS DE CARGA'),
                            @('REPORT TIME', "DATA DO RELAT$([char]0x00D3)RIO"),
                            @('AC DURATION', 'TEMPO NA TOMADA (AC)'),
                            @('START TIME', "IN$([char]0x00CD)CIO"),
                            @('CHEMISTRY', "QU$([char]0x00CD)MICA"),
                            @('Supported', 'Suportado'),
                            @('Suspended', 'Suspenso'),
                            @('OS BUILD', "VERS$([char]0x00C3)O DO WINDOWS"),
                            @('DURATION', "DURA$([char]0x00C7)$([char]0x00C3)O"),
                            @('PERIOD', "PER$([char]0x00CD)ODO"),
                            @('ACTIVE', 'EM USO'),
                            @('Active', 'Em uso'),
                            @('SOURCE', 'FONTE'),
                            @('Mobile', "Notebook / Port$([char]0x00E1)til"),
                            @('STATE', 'ESTADO'),
                            @('NAME', 'MODELO'),
                            @('Battery', 'Bateria')
                        )
                        foreach ($pair in $dict) {
                            $html = [regex]::Replace($html, "(?<=>|\s|^)$([regex]::Escape($pair[0]))(?=<|\s|\r|\n|:|$)", $pair[1])
                        }
                        $html = [regex]::Replace($html, '(?<=>|\s|^)BATTERY\s+(\d+)(?=<|\s|\r|\n|:|$)', 'BATERIA $1')

                        $plainBat = [regex]::Replace($html, '<[^>]+>', ' ')
                        $plainBat = [regex]::Replace($plainBat, '\s+', ' ')

                        $desMwh = 0; $fulMwh = 0; $cycTxt = "-"
                        if ($plainBat -match 'CAPACIDADE DE F[^\d]+([\d\.,]+)\s*mWh') {
                            $desMwh = [double]($matches[1] -replace '[^\d]', '')
                        }
                        if ($plainBat -match 'CAPACIDADE M[^\d]+ATUAL\s+([\d\.,]+)\s*mWh') {
                            $fulMwh = [double]($matches[1] -replace '[^\d]', '')
                        }
                        if ($plainBat -match 'CICLOS DE CARGA\s+(\d+|-)') {
                            $cycTxt = $matches[1].Trim()
                        }

                        if ($desMwh -le 0 -or $fulMwh -le 0) {
                            $bfHtml = Get-BatteryFallbackInfo
                            if ($bfHtml -and $bfHtml.Present) {
                                if ($desMwh -le 0 -and $bfHtml.DesignedMWh) { $desMwh = [double]$bfHtml.DesignedMWh }
                                if ($fulMwh -le 0 -and $bfHtml.FullMWh) { $fulMwh = [double]$bfHtml.FullMWh }
                                if ($cycTxt -eq "-" -and $bfHtml.CycleCount) { $cycTxt = "$($bfHtml.CycleCount)" }
                            }
                        }

                        $healthPct = 100.0; $wearPct = 0.0
                        if ($desMwh -gt 0 -and $fulMwh -gt 0) {
                            $healthPct = [math]::Min(100.0, [math]::Round((($fulMwh / $desMwh) * 100.0), 1))
                            $wearPct = [math]::Max(0.0, [math]::Round((100.0 - $healthPct), 1))
                        }

                        $statusBadge = "Boa (Saud$([char]0x00E1)vel)"
                        $statusCol = "#22c55e"
                        if ($wearPct -gt 40) {
                            $statusBadge = "Troca Recomendada"
                            $statusCol = "#ef4444"
                        }
                        elseif ($wearPct -ge 20) {
                            $statusBadge = "Desgaste Moderado"
                            $statusCol = "#f59e0b"
                        }

                        $autoCur = "N/D"; $autoNew = "N/D"
                        if ($plainBat -match 'Desde a instala[^\d]+(\d+:\d{2}:\d{2})\s+(?:\d+:\d{2}:\d{2}|-)\s+(?:\d+\s*%\s*/\s*16\s*h|-)\s+(\d+:\d{2}:\d{2})') {
                            $autoCur = $matches[1].Trim()
                            $autoNew = $matches[2].Trim()
                        }

                        $desFmt = if ($desMwh -gt 0) { "{0:N0} mWh" -f $desMwh } else { "N/D" }
                        $fulFmt = if ($fulMwh -gt 0) { "{0:N0} mWh" -f $fulMwh } else { "N/D" }
                        $healthFmt = "$healthPct%".Replace('.', ',')
                        $wearFmt = "$wearPct%".Replace('.', ',')

                        $cBg = if ($isDark) { "#18181c" } else { "#f3f4f6" }
                        $cCard = if ($isDark) { "#24242a" } else { "#ffffff" }
                        $cSub = if ($isDark) { "#2e2e36" } else { "#f8fafc" }
                        $cTxt = if ($isDark) { "#f2f2f7" } else { "#18181c" }
                        $cMut = if ($isDark) { "#a1a1aa" } else { "#52525b" }
                        $cBrd = if ($isDark) { "#3f3f46" } else { "#d4d4d8" }
                        $cAcc = if ($isDark) { "#3b82f6" } else { "#0067c0" }

                        $customStyle = @"
<style id="cli-master-theme">
  :root {
    --bg-main: $cBg;
    --bg-card: $cCard;
    --bg-sub: $cSub;
    --fg-text: $cTxt;
    --fg-muted: $cMut;
    --border-col: $cBrd;
    --accent: $cAcc;
  }
  body {
    background-color: var(--bg-main) !important;
    color: var(--fg-text) !important;
    font-family: 'Segoe UI', system-ui, -apple-system, sans-serif !important;
    max-width: 1080px !important;
    margin: 0 auto !important;
    padding: 20px !important;
  }
  h1, h2, h3 { color: var(--fg-text) !important; }
  table {
    width: 100% !important;
    background-color: var(--bg-card) !important;
    border-collapse: collapse !important;
    border: 1px solid var(--border-col) !important;
    margin-bottom: 16px !important;
  }
  th, td, tr th, tr td, tr.even td, tr.odd td, .even, .odd {
    background-color: var(--bg-card) !important;
    color: var(--fg-text) !important;
    border-color: var(--border-col) !important;
    padding: 8px 10px !important;
  }
  tr:nth-child(even) td, tr.even td { background-color: var(--bg-sub) !important; }
  .cli-summary-box {
    background: var(--bg-card);
    border: 1px solid var(--border-col);
    border-radius: 10px;
    padding: 18px 20px;
    margin: 16px 0 24px 0;
  }
  .cli-summary-top {
    display: flex;
    justify-content: space-between;
    align-items: center;
    flex-wrap: wrap;
    gap: 12px;
    margin-bottom: 14px;
  }
  .cli-badge {
    display: inline-block;
    padding: 4px 12px;
    border-radius: 999px;
    font-weight: 700;
    font-size: 13px;
    color: #ffffff;
    background: $statusCol;
  }
  .cli-print-btn {
    background: var(--accent);
    color: #ffffff;
    border: none;
    border-radius: 6px;
    padding: 8px 16px;
    font-weight: 600;
    font-size: 13px;
    cursor: pointer;
  }
  .cli-grid {
    display: grid;
    grid-template-columns: repeat(auto-fit, minmax(210px, 1fr));
    gap: 12px;
    margin-bottom: 14px;
  }
  .cli-kpi {
    background: var(--bg-sub);
    border: 1px solid var(--border-col);
    border-radius: 8px;
    padding: 12px;
  }
  .cli-kpi-label {
    font-size: 11px;
    text-transform: uppercase;
    letter-spacing: 0.5px;
    color: var(--fg-muted);
    margin-bottom: 4px;
  }
  .cli-kpi-val {
    font-size: 18px;
    font-weight: 700;
    color: var(--fg-text);
  }
  .cli-kpi-sub {
    font-size: 12px;
    color: var(--fg-muted);
    margin-top: 2px;
  }
  .cli-bar-bg {
    width: 100%;
    height: 10px;
    background: var(--bg-sub);
    border: 1px solid var(--border-col);
    border-radius: 999px;
    overflow: hidden;
  }
  .cli-bar-fill {
    height: 100%;
    width: $([int][math]::Round($healthPct))%;
    background: $statusCol;
  }
  details.cli-collapse {
    background: var(--bg-card);
    border: 1px solid var(--border-col);
    border-radius: 8px;
    padding: 10px 14px;
    margin: 14px 0;
  }
  details.cli-collapse summary {
    cursor: pointer;
    font-weight: 700;
    font-size: 15px;
    color: var(--fg-text);
    padding: 4px 0;
  }
  .cli-note {
    font-size: 12.5px;
    color: var(--fg-muted);
    margin: -6px 0 12px 0;
  }
  @media print {
    :root {
      --bg-main: #ffffff !important;
      --bg-card: #ffffff !important;
      --bg-sub: #f8fafc !important;
      --fg-text: #111827 !important;
      --fg-muted: #4b5563 !important;
      --border-col: #d1d5db !important;
    }
    .cli-print-btn { display: none !important; }
  }
</style>
"@

                        $summaryHtml = @"
<div class="cli-summary-box">
  <div class="cli-summary-top">
    <div>
      <strong style="font-size:16px;">Resumo T$([char]0x00E9)cnico da Bateria</strong>&nbsp;&nbsp;
      <span class="cli-badge">$statusBadge</span>
    </div>
    <button class="cli-print-btn" onclick="window.print()">Imprimir / Salvar PDF</button>
  </div>
  <div class="cli-grid">
    <div class="cli-kpi">
      <div class="cli-kpi-label">Sa$([char]0x00FA)de / Desgaste</div>
      <div class="cli-kpi-val">$healthFmt <span style="font-size:13px;font-weight:500;">(Desgaste: $wearFmt)</span></div>
      <div class="cli-kpi-sub">Baseado na capacidade m$([char]0x00E1)xima atual</div>
    </div>
    <div class="cli-kpi">
      <div class="cli-kpi-label">Capacidade Atual vs. F$([char]0x00E1)brica</div>
      <div class="cli-kpi-val">$fulFmt</div>
      <div class="cli-kpi-sub">Original de f$([char]0x00E1)brica: $desFmt</div>
    </div>
    <div class="cli-kpi">
      <div class="cli-kpi-label">Autonomia M$([char]0x00E9)dia Real</div>
      <div class="cli-kpi-val">$autoCur</div>
      <div class="cli-kpi-sub">Quando nova: $autoNew</div>
    </div>
    <div class="cli-kpi">
      <div class="cli-kpi-label">Ciclos de Carga</div>
      <div class="cli-kpi-val">$cycTxt</div>
      <div class="cli-kpi-sub">Contagem registrada pelo controlador</div>
    </div>
  </div>
  <div class="cli-bar-bg"><div class="cli-bar-fill"></div></div>
</div>
"@

                        if ($html -match '(?i)</head>') {
                            $html = [regex]::Replace($html, '(?i)</head>', "$customStyle`r`n</head>", 1)
                        }
                        if ($html -match '(?i)<body[^>]*>') {
                            $html = [regex]::Replace($html, '(?i)(<body[^>]*>)', "`$1`r`n$summaryHtml", 1)
                        }

                        $html = [regex]::Replace($html, '(?is)(<h2[^>]*>\s*Uso Recente\s*</h2>.*?)(?=<h2[^>]*>)', "<details class=`"cli-collapse`"><summary>Ver Log Detalhado: Uso Recente (Clique para expandir/recolher)</summary>`$1</details>`r`n", 1)
                        $html = [regex]::Replace($html, '(?is)(<h2[^>]*>\s*Uso na Bateria\s*</h2>.*?)(?=<h2[^>]*>)', "<details class=`"cli-collapse`"><summary>Ver Log Detalhado: Descargas na Bateria (Clique para expandir/recolher)</summary>`$1</details>`r`n", 1)

                        [System.IO.File]::WriteAllText($repPath, $html, (New-Object System.Text.UTF8Encoding($true)))
                    }
                    catch {}
                    Start-Process -FilePath $repPath
                    $lblStatus6.Text = "Relat$([char]0x00F3)rio HTML da bateria aberto em PT-BR."
                }
                else {
                    $lblStatus6.Text = "N$([char]0x00E3)o foi poss$([char]0x00ED)vel gerar o relat$([char]0x00F3)rio da bateria."
                }
            }
            catch {
                $lblStatus6.Text = "Erro ao gerar relat$([char]0x00F3)rio da bateria: $($_.Exception.Message)"
            }
        })

    # --- SUB-ABA: REDE (NATIVA NETADAPTER / NETTCPIP) ---
    $lblNetLive6 = New-Object System.Windows.Forms.Label
    $lblNetLive6.Text = "Rede: Clique em 'Rede' ou 'Atualizar Hardware' para ler o adaptador ativo."
    $lblNetLive6.Font = $fontSec; $lblNetLive6.ForeColor = $accentOk
    $lblNetLive6.Location = New-Object System.Drawing.Point(18, 14); $lblNetLive6.Size = New-Object System.Drawing.Size(836, 22)
    $pnlHwNet.Controls.Add($lblNetLive6)

    $lblNetSel6 = New-Object System.Windows.Forms.Label
    $lblNetSel6.Text = "Adaptador Ativo:"; $lblNetSel6.Font = $fontSec; $lblNetSel6.ForeColor = $fgText
    $lblNetSel6.Location = New-Object System.Drawing.Point(18, 46); $lblNetSel6.AutoSize = $true
    $pnlHwNet.Controls.Add($lblNetSel6)

    $cmbNetAd6 = New-StyledComboBox -X 148 -Y 42 -Width 440 -Height 26 -BgInput $bgInput -FgText $fgText -BorderColor $borderCol -Accent $accent
    $pnlHwNet.Controls.Add($cmbNetAd6.Control)
    $lblNetSel6.Visible = $false
    $cmbNetAd6.Control.Visible = $false

    $txtHwNet = New-Object System.Windows.Forms.TextBox
    $txtHwNet.Multiline = $true; $txtHwNet.ReadOnly = $true; $txtHwNet.BorderStyle = "None"; $txtHwNet.ScrollBars = "None"; $txtHwNet.TabStop = $false
    $txtHwNet.BackColor = $bgCard; $txtHwNet.ForeColor = $fgText; $txtHwNet.Font = $fontMono
    $txtHwNet.Location = New-Object System.Drawing.Point(18, 82); $txtHwNet.Size = New-Object System.Drawing.Size(836, 314)
    $txtHwNet.Text = "Carregando diagn$([char]0x00F3)stico de rede..."
    $pnlHwNet.Controls.Add($txtHwNet)

    $btnNetAdapters6 = New-Object System.Windows.Forms.Button
    $btnNetAdapters6.Text = "Adaptadores de Rede"
    $btnNetAdapters6.Font = $fontSec; $btnNetAdapters6.FlatStyle = "Flat"
    $btnNetAdapters6.BackColor = $bgInput; $btnNetAdapters6.ForeColor = $fgText; $btnNetAdapters6.FlatAppearance.BorderColor = $borderCol
    $btnNetAdapters6.Location = New-Object System.Drawing.Point(18, 408); $btnNetAdapters6.Size = New-Object System.Drawing.Size(203, 34)
    $pnlHwNet.Controls.Add($btnNetAdapters6)

    $btnNetReset6 = New-Object System.Windows.Forms.Button
    $btnNetReset6.Text = "Resetar Rede"
    $btnNetReset6.Font = $fontSec; $btnNetReset6.FlatStyle = "Flat"
    $btnNetReset6.BackColor = $bgInput; $btnNetReset6.ForeColor = $fgText; $btnNetReset6.FlatAppearance.BorderColor = $borderCol
    $btnNetReset6.Location = New-Object System.Drawing.Point(229, 408); $btnNetReset6.Size = New-Object System.Drawing.Size(203, 34)
    $pnlHwNet.Controls.Add($btnNetReset6)

    $btnNetDnsFast6 = New-Object System.Windows.Forms.Button
    $btnNetDnsFast6.Text = "DNS R$([char]0x00E1)pido (1.1/8.8)"
    $btnNetDnsFast6.Font = $fontSec; $btnNetDnsFast6.FlatStyle = "Flat"
    $btnNetDnsFast6.BackColor = $bgInput; $btnNetDnsFast6.ForeColor = $fgText; $btnNetDnsFast6.FlatAppearance.BorderColor = $borderCol
    $btnNetDnsFast6.Location = New-Object System.Drawing.Point(440, 408); $btnNetDnsFast6.Size = New-Object System.Drawing.Size(203, 34)
    $pnlHwNet.Controls.Add($btnNetDnsFast6)

    $btnNetDnsDhcp6 = New-Object System.Windows.Forms.Button
    $btnNetDnsDhcp6.Text = "DNS Autom. (DHCP)"
    $btnNetDnsDhcp6.Font = $fontSec; $btnNetDnsDhcp6.FlatStyle = "Flat"
    $btnNetDnsDhcp6.BackColor = $bgInput; $btnNetDnsDhcp6.ForeColor = $fgText; $btnNetDnsDhcp6.FlatAppearance.BorderColor = $borderCol
    $btnNetDnsDhcp6.Location = New-Object System.Drawing.Point(651, 408); $btnNetDnsDhcp6.Size = New-Object System.Drawing.Size(203, 34)
    $pnlHwNet.Controls.Add($btnNetDnsDhcp6)

    $script:GuiToolTip.SetToolTip($btnNetAdapters6, "Abre a janela Conex$([char]0x00F5)es de Rede (ncpa.cpl) exibindo todos os adaptadores do computador (Win 10/11).")
    $script:GuiToolTip.SetToolTip($btnNetReset6, "Limpa o cache DNS (ipconfig /flushdns) e redefine o cat$([char]0x00E1)logo Winsock (netsh winsock reset). Reinicie o PC ap$([char]0x00F3)s o reset.")
    $script:GuiToolTip.SetToolTip($btnNetDnsFast6, "Define DNS Cloudflare (1.1.1.1) e Google (8.8.8.8) no adaptador ativo selecionado.")
    $script:GuiToolTip.SetToolTip($btnNetDnsDhcp6, "Restaura os servidores DNS para obten$([char]0x00E7)$([char]0x00E3)o autom$([char]0x00E1)tica via roteador/DHCP.")

    $btnNetAdapters6.Add_Click({
            try {
                Start-Process "ncpa.cpl" -ErrorAction Stop
                $lblStatus6.Text = "Janela de Adaptadores de Rede aberta (ncpa.cpl)."
            }
            catch {
                try {
                    Start-Process "control.exe" -ArgumentList "netconnections" -ErrorAction Stop
                    $lblStatus6.Text = "Janela de Conex$([char]0x00F5)es de Rede aberta."
                }
                catch {
                    try {
                        Start-Process "ms-settings:network" -ErrorAction Stop
                        $lblStatus6.Text = "Configura$([char]0x00E7)$([char]0x00F5)es de Rede do Windows abertas."
                    }
                    catch {
                        $lblStatus6.Text = "N$([char]0x00E3)o foi poss$([char]0x00ED)vel abrir os adaptadores de rede."
                    }
                }
            }
        })

    $renderSelectedNetAdapter6 = {
        if (-not $script:NetInfo6) { return }
        $active = @($script:NetInfo6.Active)
        $allPhys = @($script:NetInfo6.Physical)

        $setNetDnsToggle = {
            param([string]$Mode)
            if ($Mode -eq "Fast") {
                $btnNetDnsFast6.BackColor = $accent; $btnNetDnsFast6.ForeColor = [System.Drawing.Color]::White; $btnNetDnsFast6.FlatAppearance.BorderSize = 0
                $btnNetDnsDhcp6.BackColor = $bgInput; $btnNetDnsDhcp6.ForeColor = $fgText; $btnNetDnsDhcp6.FlatAppearance.BorderSize = 1; $btnNetDnsDhcp6.FlatAppearance.BorderColor = $borderCol
            }
            elseif ($Mode -eq "DHCP") {
                $btnNetDnsDhcp6.BackColor = $accent; $btnNetDnsDhcp6.ForeColor = [System.Drawing.Color]::White; $btnNetDnsDhcp6.FlatAppearance.BorderSize = 0
                $btnNetDnsFast6.BackColor = $bgInput; $btnNetDnsFast6.ForeColor = $fgText; $btnNetDnsFast6.FlatAppearance.BorderSize = 1; $btnNetDnsFast6.FlatAppearance.BorderColor = $borderCol
            }
            else {
                $btnNetDnsFast6.BackColor = $bgInput; $btnNetDnsFast6.ForeColor = $fgText; $btnNetDnsFast6.FlatAppearance.BorderSize = 1; $btnNetDnsFast6.FlatAppearance.BorderColor = $borderCol
                $btnNetDnsDhcp6.BackColor = $bgInput; $btnNetDnsDhcp6.ForeColor = $fgText; $btnNetDnsDhcp6.FlatAppearance.BorderSize = 1; $btnNetDnsDhcp6.FlatAppearance.BorderColor = $borderCol
            }
        }

        if ($active.Count -eq 0) {
            $lblNetLive6.Text = "Rede: Desconectada (nenhum adaptador f$([char]0x00ED)sico ativo)"
            $lblNetLive6.ForeColor = $accentWarn
            $btnNetDnsFast6.Enabled = $false
            $btnNetDnsDhcp6.Enabled = $false
            & $setNetDnsToggle -Mode "None"
            $lines = @(
                "=== DIAGN$([char]0x00D3)STICO DE REDE ===",
                "",
                "Status: Nenhum adaptador f$([char]0x00ED)sico est$([char]0x00E1) conectado no momento.",
                "Verifique o cabo de rede, a conex$([char]0x00E3)o Wi-Fi ou se o driver de rede est$([char]0x00E1) instalado.",
                ""
            )
            $lines += ""
            $lines += "=== TODOS OS ADAPTADORES F$([char]0x00CD)SICOS (CABO / WI-FI) ==="
            $lines += ""
            if ($allPhys.Count -gt 0) {
                foreach ($ph in $allPhys) {
                    $stPt = switch ($ph.Status) {
                        "Disconnected" { "Desconectado" }
                        "Disabled" { "Desativado" }
                        "Not Present" { "Ausente" }
                        default { $ph.Status }
                    }
                    $lines += ("  [DESCONECTADO]  {0} ({1})  |  Status: {2}" -f $ph.Name, $ph.ConnectionType, $stPt)
                    $lines += ("                   Modelo: {0}" -f $ph.Description)
                    $lines += ""
                }
            }
            else {
                $lines += "  Nenhum adaptador f$([char]0x00ED)sico detectado pelo Windows."
            }
            $txtHwNet.Text = ($lines -join "`r`n")
            $script:LastNetReportText6 = $txtHwNet.Text
            return
        }

        $idx = $cmbNetAd6.SelectedIndex
        if ($idx -lt 0 -or $idx -ge $active.Count) { $idx = 0 }
        $ad = $active[$idx]
        $lblNetLive6.Text = "Link Ativo: $($ad.ConnectionType)  |  Velocidade: $($ad.LinkSpeed)  |  IPv4: $($ad.IPv4)  |  $($ad.DnsProfile)"
        $lblNetLive6.ForeColor = $accentOk
        $btnNetDnsFast6.Enabled = $true
        $btnNetDnsDhcp6.Enabled = $true
        & $setNetDnsToggle -Mode $ad.DnsMode

        $lines = @(
            "=== ADAPTADOR ATIVO SELECIONADO ===",
            "",
            "Adaptador           : $($ad.Name)",
            "Modelo / Descri$([char]0x00E7)$([char]0x00E3)o : $($ad.Description)",
            "Tipo de Conex$([char]0x00E3)o     : $($ad.ConnectionType)",
            "Velocidade do Link  : $($ad.LinkSpeed)",
            "Endere$([char]0x00E7)o IPv4       : $($ad.IPv4)",
            "Gateway Padr$([char]0x00E3)o      : $($ad.Gateway)",
            "Endere$([char]0x00E7)o MAC        : $($ad.MacAddress)",
            "Modo do DNS         : $($ad.DnsProfile)",
            "Servidores DNS      : $($ad.DnsServers)",
            "",
            "=== TODOS OS ADAPTADORES F$([char]0x00CD)SICOS (CABO / WI-FI) ==="
        )
        for ($pi = 0; $pi -lt $allPhys.Count; $pi++) {
            $ph = $allPhys[$pi]
            if ($pi -gt 0) { $lines += "" }
            $tag = if ($ph.Status -eq "Up") { "[ATIVO]       " } else { "[DESCONECTADO]" }
            $spd = if ($ph.Status -eq "Up") {
                "Velocidade: $($ph.LinkSpeed)"
            }
            else {
                $stPt = switch ($ph.Status) {
                    "Disconnected" { "Desconectado" }
                    "Disabled" { "Desativado" }
                    "Not Present" { "Ausente" }
                    default { $ph.Status }
                }
                "Status: $stPt"
            }
            $typeShort = if ($ph.ConnectionType -eq "Wi-Fi") { "Wi-Fi" } else { "Cabo" }
            $nameDisplay = if ($ph.Name -ieq $typeShort) { $ph.Name } else { "$($ph.Name) [$typeShort]" }
            $nameCol = $nameDisplay.PadRight(20)
            $lines += "  $tag  $nameCol |  $spd"
            $lines += "                  Modelo: $($ph.Description)"
        }
        $txtHwNet.Text = ($lines -join "`r`n")
        $netMeas = [System.Windows.Forms.TextRenderer]::MeasureText($txtHwNet.Text, $fontMono, (New-Object System.Drawing.Size(820, 2000)), [System.Windows.Forms.TextFormatFlags]::WordBreak)
        $txtHwNet.ScrollBars = if ($netMeas.Height -gt ($txtHwNet.Height - 4)) { "Vertical" } else { "None" }
        $script:LastNetReportText6 = $txtHwNet.Text
    }

    $refreshNetwork6 = {
        $lblStatus6.Text = "Lendo informa$([char]0x00E7)$([char]0x00F5)es de rede..."
        [System.Windows.Forms.Application]::DoEvents()
        $script:NetInfo6 = Get-NetworkDiagnosticsInfo
        $active = @($script:NetInfo6.Active)
        $cmbNetAd6.Items.Clear()
        if ($active.Count -gt 1) {
            foreach ($ad in $active) { [void]$cmbNetAd6.Items.Add($ad.DisplayLabel) }
            $cmbNetAd6.SetIndex(0)
            $lblNetSel6.Visible = $true
            $cmbNetAd6.Control.Visible = $true
            $txtHwNet.Location = New-Object System.Drawing.Point(18, 78)
            $txtHwNet.Size = New-Object System.Drawing.Size(836, 318)
        }
        else {
            if ($active.Count -eq 1) {
                [void]$cmbNetAd6.Items.Add($active[0].DisplayLabel)
                $cmbNetAd6.SetIndex(0)
            }
            $lblNetSel6.Visible = $false
            $cmbNetAd6.Control.Visible = $false
            $txtHwNet.Location = New-Object System.Drawing.Point(18, 46)
            $txtHwNet.Size = New-Object System.Drawing.Size(836, 350)
        }
        & $renderSelectedNetAdapter6
        $lblStatus6.Text = "Diagn$([char]0x00F3)stico de rede atualizado."
    }

    $cmbNetAd6.OnSelect({ & $renderSelectedNetAdapter6 })

    $btnNetDnsFast6.Add_Click({
            if (-not $script:NetInfo6 -or $script:NetInfo6.Active.Count -eq 0) { return }
            $idx = $cmbNetAd6.SelectedIndex
            if ($idx -lt 0 -or $idx -ge $script:NetInfo6.Active.Count) { $idx = 0 }
            $ad = $script:NetInfo6.Active[$idx]
            try {
                Set-DnsClientServerAddress -InterfaceIndex $ad.InterfaceIndex -ServerAddresses @("1.1.1.1", "8.8.8.8") -ErrorAction Stop
                & $refreshNetwork6
                $lblStatus6.Text = "DNS R$([char]0x00E1)pido (1.1.1.1 / 8.8.8.8) aplicado em '$($ad.Name)'."
            }
            catch {
                $null = Show-ThemedMessageBox -Message "Falha ao aplicar DNS em '$($ad.Name)': $($_.Exception.Message)" -Title "Erro de DNS" -Buttons "OK" -Icon "Error" -Owner $form -IsDark $isDark
            }
        })

    $btnNetDnsDhcp6.Add_Click({
            if (-not $script:NetInfo6 -or $script:NetInfo6.Active.Count -eq 0) { return }
            $idx = $cmbNetAd6.SelectedIndex
            if ($idx -lt 0 -or $idx -ge $script:NetInfo6.Active.Count) { $idx = 0 }
            $ad = $script:NetInfo6.Active[$idx]
            try {
                Set-DnsClientServerAddress -InterfaceIndex $ad.InterfaceIndex -ResetServerAddresses -ErrorAction Stop
                & $refreshNetwork6
                $lblStatus6.Text = "DNS autom$([char]0x00E1)tico (DHCP) restaurado em '$($ad.Name)'."
            }
            catch {
                $null = Show-ThemedMessageBox -Message "Falha ao restaurar DNS autom$([char]0x00E1)tico em '$($ad.Name)': $($_.Exception.Message)" -Title "Erro de DNS" -Buttons "OK" -Icon "Error" -Owner $form -IsDark $isDark
            }
        })

    $btnNetReset6.Add_Click({
            $ans = Show-ThemedMessageBox -Message "Esta a$([char]0x00E7)$([char]0x00E3)o limpa o cache DNS (FlushDNS) e redefine o cat$([char]0x00E1)logo Winsock.`n`nDeseja continuar?" -Title "Resetar Rede" -Buttons "YesNo" -Icon "Question" -Owner $form -IsDark $isDark
            if ($ans -ne [System.Windows.Forms.DialogResult]::Yes) { return }
            $btnNetReset6.Enabled = $false
            $lblStatus6.Text = "Executando FlushDNS e reset do Winsock..."
            [System.Windows.Forms.Application]::DoEvents()
            try {
                $rsNet = [runspacefactory]::CreateRunspace(); $rsNet.Open()
                $psNet = [powershell]::Create(); $psNet.Runspace = $rsNet
                [void]$psNet.AddScript({
                        $null = ipconfig /flushdns 2>&1
                        $null = netsh winsock reset 2>&1
                    })
                $arNet = $psNet.BeginInvoke()
                while (-not $arNet.IsCompleted) {
                    [System.Windows.Forms.Application]::DoEvents()
                    Start-Sleep -Milliseconds 100
                }
                try { $null = $psNet.EndInvoke($arNet) } catch {}
                try { $psNet.Dispose(); $rsNet.Close(); $rsNet.Dispose() } catch {}
                $lblStatus6.Text = "Rede redefinida! Reinicie o computador para concluir o reset do Winsock."
                $null = Show-ThemedMessageBox -Message "FlushDNS e reset do Winsock conclu$([char]0x00ED)dos com sucesso!`n`nRecomenda-se reiniciar o computador para aplicar completamente a redefini$([char]0x00E7)$([char]0x00E3)o do Winsock." -Title "Resetar Rede" -Buttons "OK" -Icon "Information" -Owner $form -IsDark $isDark
            }
            catch {
                $lblStatus6.Text = "Erro ao resetar rede: $($_.Exception.Message)"
            }
            finally {
                $btnNetReset6.Enabled = $true
            }
        })

    # --- SUB-ABA 7: SENSORES & ESTRESSE DE CPU (AREA DE TESTE) ---
    $pnlSensCard6 = New-Object System.Windows.Forms.Panel
    $pnlSensCard6.Location = New-Object System.Drawing.Point(0, 0); $pnlSensCard6.Size = New-Object System.Drawing.Size(872, 232); $pnlSensCard6.BackColor = $bgCard
    & $addCardBorder $pnlSensCard6
    $pnlHwStress.Controls.Add($pnlSensCard6)

    $lblSensTitle6 = New-Object System.Windows.Forms.Label
    $lblSensTitle6.Text = "Sensores em Tempo Real (LibreHardwareMonitorLib)"
    $lblSensTitle6.Font = $fontSec; $lblSensTitle6.ForeColor = $fgText
    $lblSensTitle6.Location = New-Object System.Drawing.Point(14, 10); $lblSensTitle6.AutoSize = $true
    $pnlSensCard6.Controls.Add($lblSensTitle6)

    $lblSensSrc6 = New-Object System.Windows.Forms.Label
    $lblSensSrc6.Text = "Motor: Aguardando..."; $lblSensSrc6.ForeColor = $fgMuted
    $lblSensSrc6.TextAlign = [System.Drawing.ContentAlignment]::MiddleRight
    $lblSensSrc6.Location = New-Object System.Drawing.Point(450, 10); $lblSensSrc6.Size = New-Object System.Drawing.Size(408, 20)
    $pnlSensCard6.Controls.Add($lblSensSrc6)

    $lblCpuTempLive6 = New-Object System.Windows.Forms.Label
    $lblCpuTempLive6.Text = "Temp. CPU: -- $([char]0x00B0)C"; $lblCpuTempLive6.Font = $fontTitle; $lblCpuTempLive6.ForeColor = $accentOk
    $lblCpuTempLive6.Location = New-Object System.Drawing.Point(14, 42); $lblCpuTempLive6.Size = New-Object System.Drawing.Size(210, 30)
    $pnlSensCard6.Controls.Add($lblCpuTempLive6)

    $lblCpuMaxLive6 = New-Object System.Windows.Forms.Label
    $lblCpuMaxLive6.Text = "Pico M$([char]0x00E1)x.: -- $([char]0x00B0)C"; $lblCpuMaxLive6.Font = $fontSec; $lblCpuMaxLive6.ForeColor = $fgMuted
    $lblCpuMaxLive6.Location = New-Object System.Drawing.Point(228, 48); $lblCpuMaxLive6.Size = New-Object System.Drawing.Size(150, 22)
    $pnlSensCard6.Controls.Add($lblCpuMaxLive6)

    $lblCpuLoadLive6 = New-Object System.Windows.Forms.Label
    $lblCpuLoadLive6.Text = "Uso CPU: -- %"; $lblCpuLoadLive6.Font = $fontSec; $lblCpuLoadLive6.ForeColor = $fgText
    $lblCpuLoadLive6.Location = New-Object System.Drawing.Point(382, 48); $lblCpuLoadLive6.Size = New-Object System.Drawing.Size(262, 22)
    $pnlSensCard6.Controls.Add($lblCpuLoadLive6)

    $lblCpuVoltLive6 = New-Object System.Windows.Forms.Label
    $lblCpuVoltLive6.Text = "VCore: -- V  |  -- W"; $lblCpuVoltLive6.Font = $fontSec; $lblCpuVoltLive6.ForeColor = $fgText
    $lblCpuVoltLive6.Location = New-Object System.Drawing.Point(648, 48); $lblCpuVoltLive6.Size = New-Object System.Drawing.Size(210, 22)
    $pnlSensCard6.Controls.Add($lblCpuVoltLive6)

    $txtSensors6 = New-Object System.Windows.Forms.TextBox
    $txtSensors6.Multiline = $true; $txtSensors6.ReadOnly = $true; $txtSensors6.BorderStyle = "FixedSingle"; $txtSensors6.ScrollBars = "Vertical"; $txtSensors6.TabStop = $false
    $txtSensors6.BackColor = $bgConsole; $txtSensors6.ForeColor = $fgText; $txtSensors6.Font = $fontMono
    $txtSensors6.Location = New-Object System.Drawing.Point(14, 82); $txtSensors6.Size = New-Object System.Drawing.Size(844, 136)
    $pnlSensCard6.Controls.Add($txtSensors6)

    # Card Estresse de CPU (compactado para abrir espaco aos Perifericos)
    $pnlStressCard6 = New-Object System.Windows.Forms.Panel
    $pnlStressCard6.Location = New-Object System.Drawing.Point(0, 240); $pnlStressCard6.Size = New-Object System.Drawing.Size(872, 140); $pnlStressCard6.BackColor = $bgCard
    & $addCardBorder $pnlStressCard6
    $pnlHwStress.Controls.Add($pnlStressCard6)

    $lblStressTitle6 = New-Object System.Windows.Forms.Label
    $lblStressTitle6.Text = "Teste de Estresse de CPU"
    $lblStressTitle6.Font = $fontSec; $lblStressTitle6.ForeColor = $fgText
    $lblStressTitle6.Location = New-Object System.Drawing.Point(14, 10); $lblStressTitle6.AutoSize = $true
    $pnlStressCard6.Controls.Add($lblStressTitle6)

    $lblStressWarn6 = New-Object System.Windows.Forms.Label
    $lblStressWarn6.Text = "Dica: 'Multi-Thread (100%)' testa cooler/temperatura | 'Single-Thread' valida pico de clock."
    $lblStressWarn6.ForeColor = $fgMuted
    $lblStressWarn6.TextAlign = [System.Drawing.ContentAlignment]::MiddleRight
    $lblStressWarn6.Location = New-Object System.Drawing.Point(208, 10); $lblStressWarn6.Size = New-Object System.Drawing.Size(648, 20)
    $pnlStressCard6.Controls.Add($lblStressWarn6)

    $lblStressMode6 = New-Object System.Windows.Forms.Label
    $lblStressMode6.Text = "Modo de Estresse:"
    $lblStressMode6.Font = $fontSec; $lblStressMode6.ForeColor = $fgText
    $lblStressMode6.Location = New-Object System.Drawing.Point(14, 46); $lblStressMode6.AutoSize = $true
    $pnlStressCard6.Controls.Add($lblStressMode6)

    $cmbStressMode6 = New-StyledComboBox -X 152 -Y 42 -Width 310 -Height 26 -BgInput $bgInput -FgText $fgText -BorderColor $borderCol -Accent $accent
    $cmbStressMode6.AddItems(@(
            "Multi-Thread (100% - Todos os N$([char]0x00FA)cleos)",
            "Multi-Thread (50% - Carga Moderada)",
            "Single-Thread (1 Thread)"
        ))
    $cmbStressMode6.SetIndex(0)
    $pnlStressCard6.Controls.Add($cmbStressMode6.Control)

    $chkThermalLimit6 = New-Object System.Windows.Forms.CheckBox
    $chkThermalLimit6.Text = "Trava t$([char]0x00E9)rmica autom$([char]0x00E1)tica: parar se CPU atingir 92 $([char]0x00B0)C"
    $chkThermalLimit6.ForeColor = $fgText; $chkThermalLimit6.Checked = $true
    $chkThermalLimit6.Location = New-Object System.Drawing.Point(484, 45); $chkThermalLimit6.AutoSize = $true
    $pnlStressCard6.Controls.Add($chkThermalLimit6)

    $btnStressStart6 = New-Object System.Windows.Forms.Button
    $btnStressStart6.Text = "Iniciar Estresse CPU"; $btnStressStart6.BackColor = $accent; $btnStressStart6.ForeColor = [System.Drawing.Color]::White
    $btnStressStart6.Font = $fontSec; $btnStressStart6.FlatStyle = "Flat"; $btnStressStart6.FlatAppearance.BorderSize = 0
    $btnStressStart6.Location = New-Object System.Drawing.Point(14, 84); $btnStressStart6.Size = New-Object System.Drawing.Size(210, 38)
    $pnlStressCard6.Controls.Add($btnStressStart6)

    $btnStressStop6 = New-Object System.Windows.Forms.Button
    $btnStressStop6.Text = "Parar Estresse"; $btnStressStop6.BackColor = $bgInput; $btnStressStop6.ForeColor = $fgMuted
    $btnStressStop6.Font = $fontSec; $btnStressStop6.FlatStyle = "Flat"; $btnStressStop6.FlatAppearance.BorderSize = 1; $btnStressStop6.FlatAppearance.BorderColor = $borderCol
    $btnStressStop6.Location = New-Object System.Drawing.Point(236, 84); $btnStressStop6.Size = New-Object System.Drawing.Size(170, 38)
    $btnStressStop6.Enabled = $false
    $pnlStressCard6.Controls.Add($btnStressStop6)

    $lblStressTimer6 = New-Object System.Windows.Forms.Label
    $lblStressTimer6.Text = "Tempo: 00:00  |  Estado: Parado"
    $lblStressTimer6.Font = $fontSec; $lblStressTimer6.ForeColor = $fgMuted
    $lblStressTimer6.Location = New-Object System.Drawing.Point(424, 93); $lblStressTimer6.Size = New-Object System.Drawing.Size(434, 22)
    $pnlStressCard6.Controls.Add($lblStressTimer6)

    # Card Testes Rapidos de Perifericos
    $pnlPeriphCard6 = New-Object System.Windows.Forms.Panel
    $pnlPeriphCard6.Location = New-Object System.Drawing.Point(0, 388); $pnlPeriphCard6.Size = New-Object System.Drawing.Size(872, 74); $pnlPeriphCard6.BackColor = $bgCard
    & $addCardBorder $pnlPeriphCard6
    $pnlHwStress.Controls.Add($pnlPeriphCard6)

    $lblPeriphTitle6 = New-Object System.Windows.Forms.Label
    $lblPeriphTitle6.Text = "Testes R$([char]0x00E1)pidos de Perif$([char]0x00E9)ricos"
    $lblPeriphTitle6.Font = $fontSec; $lblPeriphTitle6.ForeColor = $fgText
    $lblPeriphTitle6.Location = New-Object System.Drawing.Point(14, 8); $lblPeriphTitle6.AutoSize = $true
    $pnlPeriphCard6.Controls.Add($lblPeriphTitle6)

    $btnTestKb6 = New-Object System.Windows.Forms.Button
    $btnTestKb6.Text = "Testador de Teclado (ABNT2)"; $btnTestKb6.BackColor = $bgInput; $btnTestKb6.ForeColor = $fgText
    $btnTestKb6.Font = $fontSec; $btnTestKb6.FlatStyle = "Flat"; $btnTestKb6.FlatAppearance.BorderColor = $borderCol
    $btnTestKb6.Location = New-Object System.Drawing.Point(14, 32); $btnTestKb6.Size = New-Object System.Drawing.Size(274, 32)
    $pnlPeriphCard6.Controls.Add($btnTestKb6)

    $btnTestAudio6 = New-Object System.Windows.Forms.Button
    $btnTestAudio6.Text = "Teste de $([char]0x00C1)udio (Est$([char]0x00E9)reo)"; $btnTestAudio6.BackColor = $bgInput; $btnTestAudio6.ForeColor = $fgText
    $btnTestAudio6.Font = $fontSec; $btnTestAudio6.FlatStyle = "Flat"; $btnTestAudio6.FlatAppearance.BorderColor = $borderCol
    $btnTestAudio6.Location = New-Object System.Drawing.Point(299, 32); $btnTestAudio6.Size = New-Object System.Drawing.Size(274, 32)
    $pnlPeriphCard6.Controls.Add($btnTestAudio6)

    $btnTestCam6 = New-Object System.Windows.Forms.Button
    $btnTestCam6.Text = "Verificar Webcam e Driver"; $btnTestCam6.BackColor = $bgInput; $btnTestCam6.ForeColor = $fgText
    $btnTestCam6.Font = $fontSec; $btnTestCam6.FlatStyle = "Flat"; $btnTestCam6.FlatAppearance.BorderColor = $borderCol
    $btnTestCam6.Location = New-Object System.Drawing.Point(584, 32); $btnTestCam6.Size = New-Object System.Drawing.Size(274, 32)
    $pnlPeriphCard6.Controls.Add($btnTestCam6)

    $script:GuiToolTip.SetToolTip($btnTestKb6, "Abre um testador visual completo de teclado ABNT2 (com $([char]0x00C7), setas e NumPad).")
    $script:GuiToolTip.SetToolTip($btnTestAudio6, "Abre o diagn$([char]0x00F3)stico ac$([char]0x00FA)stico est$([char]0x00E9)reo (varredura 180-5000 Hz e frequ$([char]0x00EA)ncias) 100% em mem$([char]0x00F3)ria.")
    $script:GuiToolTip.SetToolTip($btnTestCam6, "Verifica modelo, status, driver e Hardware ID da webcam sem abrir v$([char]0x00ED)deo ao vivo.")

    $btnTestKb6.Add_Click({
            Show-KeyboardTesterModal -Owner $form -IsDark $isDark
        })
    $btnTestAudio6.Add_Click({
            Show-AudioTesterModal -Owner $form -IsDark $isDark
        })
    $btnTestCam6.Add_Click({
            Show-WebcamDiagnosticsModal -Owner $form -IsDark $isDark
        })

    # Rodape Aba 6
    $btnExportHw6 = New-Object System.Windows.Forms.Button
    $btnExportHw6.Text = "Exportar Relat$([char]0x00F3)rio (.txt)"; $btnExportHw6.BackColor = $accent; $btnExportHw6.ForeColor = [System.Drawing.Color]::White
    $btnExportHw6.Font = $fontSec; $btnExportHw6.FlatStyle = "Flat"; $btnExportHw6.FlatAppearance.BorderSize = 0
    $btnExportHw6.Location = New-Object System.Drawing.Point(0, 512); $btnExportHw6.Size = New-Object System.Drawing.Size(210, 36)
    $tabPanel6.Controls.Add($btnExportHw6)

    $btnRefreshHw6 = New-Object System.Windows.Forms.Button
    $btnRefreshHw6.Text = "Atualizar Hardware"; $btnRefreshHw6.BackColor = $bgInput; $btnRefreshHw6.ForeColor = $fgText
    $btnRefreshHw6.FlatStyle = "Flat"; $btnRefreshHw6.FlatAppearance.BorderColor = $borderCol
    $btnRefreshHw6.Location = New-Object System.Drawing.Point(222, 512); $btnRefreshHw6.Size = New-Object System.Drawing.Size(170, 36)
    $tabPanel6.Controls.Add($btnRefreshHw6)

    $chkLiveSensors6 = New-Object System.Windows.Forms.CheckBox
    $chkLiveSensors6.Text = "Tempo Real"
    $chkLiveSensors6.Font = $fontSec; $chkLiveSensors6.ForeColor = $fgText; $chkLiveSensors6.Checked = $false
    $chkLiveSensors6.Location = New-Object System.Drawing.Point(404, 519); $chkLiveSensors6.AutoSize = $true
    $tabPanel6.Controls.Add($chkLiveSensors6)

    $lblStatus6 = New-Object System.Windows.Forms.Label
    $lblStatus6.Text = "Pronto."
    $lblStatus6.ForeColor = $fgMuted
    $lblStatus6.Location = New-Object System.Drawing.Point(518, 520); $lblStatus6.Size = New-Object System.Drawing.Size(354, 22)
    $tabPanel6.Controls.Add($lblStatus6)

    $lblLoading6 = New-Object System.Windows.Forms.Label
    $lblLoading6.Text = "Carregando informa$([char]0x00E7)$([char]0x00F5)es de hardware e sensores... Aguarde..."
    $lblLoading6.Font = New-Object System.Drawing.Font("Segoe UI", 11, [System.Drawing.FontStyle]::Bold)
    $lblLoading6.ForeColor = $accent
    $lblLoading6.BackColor = $bgCard
    $lblLoading6.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
    $lblLoading6.Location = New-Object System.Drawing.Point(0, 40)
    $lblLoading6.Size = New-Object System.Drawing.Size(872, 462)
    $lblLoading6.Visible = $false
    $tabPanel6.Controls.Add($lblLoading6)
    $lblLoading6.BringToFront()

    $script:HwInv6 = $null
    $script:SensorEngine6 = $null
    $script:HwInitialized6 = $false
    $script:HwLoading6 = $false
    $script:StressHandle6 = $null
    $script:StressStartDt6 = $null
    $script:PeakCpuTemp6 = $null

    $setStopButtonStyle6 = {
        param([bool]$Running)
        if ($Running) {
            $btnStressStop6.Enabled = $true
            $btnStressStop6.BackColor = [System.Drawing.Color]::FromArgb(200, 48, 48)
            $btnStressStop6.ForeColor = [System.Drawing.Color]::White
            $btnStressStop6.FlatAppearance.BorderSize = 0
        }
        else {
            $btnStressStop6.Enabled = $false
            $btnStressStop6.BackColor = $bgInput
            $btnStressStop6.ForeColor = $fgMuted
            $btnStressStop6.FlatAppearance.BorderSize = 1
            $btnStressStop6.FlatAppearance.BorderColor = $borderCol
        }
    }

    $switchHwSubTab = {
        param([int]$SubIdx)
        if ($SubIdx -eq 7 -and -not $script:HasBattery6) { $SubIdx = 1 }
        if ($SubIdx -eq 8 -and -not $script:ShowNetSubTab6) { $SubIdx = 1 }
        $script:CurrentHwSubTab = $SubIdx
        $pnlHwCpu.Visible = ($SubIdx -eq 1)
        $pnlHwBoard.Visible = ($SubIdx -eq 2)
        $pnlHwMem.Visible = ($SubIdx -eq 3)
        $pnlHwGpu.Visible = ($SubIdx -eq 4)
        $pnlHwDisk.Visible = ($SubIdx -eq 5)
        $pnlHwStress.Visible = ($SubIdx -eq 6)
        $pnlHwBat.Visible = ($SubIdx -eq 7)
        $pnlHwNet.Visible = ($SubIdx -eq 8)

        $pairs = @(
            @{ B = $btnHwCpu; I = 1 },
            @{ B = $btnHwBoard; I = 2 },
            @{ B = $btnHwMem; I = 3 },
            @{ B = $btnHwGpu; I = 4 },
            @{ B = $btnHwDisk; I = 5 },
            @{ B = $btnHwStress; I = 6 },
            @{ B = $btnHwBat; I = 7 },
            @{ B = $btnHwNet; I = 8 }
        )
        foreach ($p in $pairs) {
            if ($SubIdx -eq $p.I) {
                $p.B.BackColor = $accent
                $p.B.ForeColor = [System.Drawing.Color]::White
                $p.B.FlatAppearance.BorderSize = 0
            }
            else {
                $p.B.BackColor = $bgCard
                $p.B.ForeColor = $fgText
                $p.B.FlatAppearance.BorderSize = if ($isDark) { 0 } else { 1 }
                $p.B.FlatAppearance.BorderColor = $borderCol
            }
        }
        if ($SubIdx -eq 8 -and -not $script:NetInfo6) {
            & $refreshNetwork6
        }
    }
    $btnHwCpu.Add_Click({ & $switchHwSubTab -SubIdx 1 })
    $btnHwBoard.Add_Click({ & $switchHwSubTab -SubIdx 2 })
    $btnHwMem.Add_Click({ & $switchHwSubTab -SubIdx 3 })
    $btnHwGpu.Add_Click({ & $switchHwSubTab -SubIdx 4 })
    $btnHwDisk.Add_Click({ & $switchHwSubTab -SubIdx 5 })
    $btnHwBat.Add_Click({ & $switchHwSubTab -SubIdx 7 })
    $btnHwNet.Add_Click({ & $switchHwSubTab -SubIdx 8 })
    $btnHwStress.Add_Click({ & $switchHwSubTab -SubIdx 6 })
    & $layoutHwSubTabs
    & $switchHwSubTab -SubIdx 1

    $renderSlotMem6 = {
        if (-not $script:HwInv6 -or $script:HwInv6.Memory.Slots.Count -eq 0) {
            $txtHwMem.Text = "Nenhum pente de mem$([char]0x00F3)ria detectado via SMBIOS."
            return
        }
        $idx = $cmbSlot6.SelectedIndex
        if ($idx -lt 0 -or $idx -ge $script:HwInv6.Memory.Slots.Count) { $idx = 0 }
        $sl = $script:HwInv6.Memory.Slots[$idx]
        $voltTxt = if ($null -ne $sl.VoltageV) { "$($sl.VoltageV) V" } else { "-" }
        $halfMhz = [math]::Round($sl.SpeedMHz / 2, 0)
        $txtHwMem.Text = @(
            "=== DETALHES DO PENTE SELECIONADO ===",
            "",
            "Slot / Localiza$([char]0x00E7)$([char]0x00E3)o : $($sl.Slot)",
            "Capacidade         : $($sl.CapacityGB) GB  ($($sl.Type))",
            "Clock em Opera$([char]0x00E7)$([char]0x00E3)o : $($sl.SpeedMHz) MHz DDR (~$halfMhz MHz real) | Nom: $($sl.NominalSpeedMHz) MHz",
            "Tens$([char]0x00E3)o Configurada : $voltTxt",
            "Fabricante (ID)    : $($sl.Manufacturer)",
            "Part Number        : $($sl.PartNumber)",
            "N$([char]0x00FA)mero de S$([char]0x00E9)rie    : $($sl.Serial)",
            "",
            "=== RESUMO DE TODOS OS SLOTS ==="
        ) -join "`r`n"
        foreach ($sItem in $script:HwInv6.Memory.Slots) {
            $txtHwMem.AppendText("`r`n - $($sItem.Slot): $($sItem.CapacityGB) GB $($sItem.Type) @ $($sItem.SpeedMHz) MHz`r`n   PN: $($sItem.PartNumber)  |  Fab: $($sItem.Manufacturer)")
        }
        $txtHwMem.AppendText("`r`n`r`nNota: Mem$([char]0x00F3)rias DDR transferem 2 dados/ciclo (ex: 3200 MHz DDR = ~1600 MHz reais no barramento).")
        $measuredMem = [System.Windows.Forms.TextRenderer]::MeasureText($txtHwMem.Text, $fontMono, (New-Object System.Drawing.Size(820, 0)), [System.Windows.Forms.TextFormatFlags]::WordBreak)
        $txtHwMem.ScrollBars = if ($measuredMem.Height -gt ($txtHwMem.Height - 4)) { "Vertical" } else { "None" }
    }
    $cmbSlot6.OnSelect({ & $renderSlotMem6 })

    $populateHardwareUI6 = {
        param($inv)
        $script:HwInv6 = $inv

        $cpuBrandTxt = if ($inv.Cpu.Manufacturer -match "Intel" -or $inv.Cpu.Name -match "Intel") { "Intel" }
        elseif ($inv.Cpu.Manufacturer -match "AMD" -or $inv.Cpu.Name -match "AMD|Ryzen|Athlon|FX-") { "AMD" }
        elseif ($inv.Cpu.Manufacturer -match "Qualcomm|ARM" -or $inv.Cpu.Architecture -match "ARM") { "ARM / Qualcomm" }
        else { $inv.Cpu.Manufacturer }

        $archCleanTxt = switch -Regex ($inv.Cpu.Architecture) {
            "^(?i)AMD64$" { "x64 (64 bits)" }
            "^(?i)x86$" { "x86 (32 bits)" }
            "^(?i)ARM64$" { "ARM64 (64 bits)" }
            default { $inv.Cpu.Architecture }
        }

        $l1Txt = if ($inv.Cpu.L1CacheKB -gt 0) { "$($inv.Cpu.L1CacheKB) KB" } else { "N/D" }
        $l2Txt = if ($inv.Cpu.L2CacheKB -gt 0) { "$($inv.Cpu.L2CacheKB) KB" } else { "N/D" }
        $l3Txt = if ($inv.Cpu.L3CacheKB -gt 0) { "$($inv.Cpu.L3CacheKB) KB" } else { "N/A (N$([char]0x00E3)o possui)" }
        $txtHwCpu.Text = @(
            "=== PROCESSADOR (CPU) ===",
            "",
            "Processador        : $cpuBrandTxt",
            "Modelo             : $($inv.Cpu.Name)",
            "Fabricante         : $($inv.Cpu.Manufacturer)",
            "Arquitetura        : $archCleanTxt",
            "Socket (Placa)     : $($inv.Cpu.Socket)",
            "N$([char]0x00FA)cleos F$([char]0x00ED)sicos    : $($inv.Cpu.Cores)",
            "Threads L$([char]0x00F3)gicas    : $($inv.Cpu.Threads)",
            "Clock Base Nominal : $($inv.Cpu.MaxClockMHz) MHz",
            "Cache L1           : $l1Txt",
            "Cache L2           : $l2Txt",
            "Cache L3           : $l3Txt",
            "",
            "Nota: 'Clock Base Nominal' $([char]0x00E9) o clock de f$([char]0x00E1)brica sem Turbo Boost;",
            "o clock real com Turbo ativo $([char]0x00E9) exibido na barra verde acima."
        ) -join "`r`n"

        $txtHwBoard.Text = @(
            "=== PLACA-M$([char]0x00C3)E & BIOS ===",
            "",
            "Computador / Modelo: $($inv.Board.SystemModel)",
            "Fabricante Placa   : $($inv.Board.Manufacturer)",
            "Modelo da Placa    : $($inv.Board.Product)",
            "S$([char]0x00E9)rie da Placa     : $($inv.Board.Serial)",
            "",
            "Fabricante BIOS    : $($inv.Board.BiosVendor)",
            "Vers$([char]0x00E3)o da BIOS     : $($inv.Board.BiosVersion)",
            "Data da BIOS       : $($inv.Board.BiosDate)"
        ) -join "`r`n"

        $cmbSlot6.Items.Clear() | Out-Null
        if ($inv.Memory.Slots.Count -gt 0) {
            $cmbSlot6.AddItems(@($inv.Memory.Slots | ForEach-Object { $_.Label }))
            $cmbSlot6.SetIndex(0)
        }
        & $renderSlotMem6

        $gpuLines = @("=== PLACAS DE V$([char]0x00CD)DEO (GPU) ===", "")
        foreach ($g in $inv.Gpus) {
            $gpuLines += "Modelo             : $($g.Name)"
            $gpuLines += "VRAM               : $($g.VramGB) GB"
            $gpuLines += "Driver / Data      : $($g.DriverVersion) ($($g.DriverDate))"
            $gpuLines += "Resolu$([char]0x00E7)$([char]0x00E3)o / Taxa  : $($g.Resolution) @ $($g.RefreshRate)"
            $gpuLines += ""
        }
        $txtHwGpu.Text = $gpuLines -join "`r`n"

        $diskLines = @("=== UNIDADES DE ARMAZENAMENTO (DISCOS / SSDs) ===", "")
        foreach ($dk in $inv.Disks) {
            $diskLines += "Modelo             : $($dk.Model)"
            $diskLines += "Capacidade         : $($dk.SizeGB) GB"
            $diskLines += "Tipo / Barramento  : $($dk.MediaType)  |  $($dk.BusType)"
            $diskLines += "Firmware / Serial  : $($dk.Firmware)  |  $($dk.Serial)"
            $diskLines += "Temperatura        : N/D"
            $diskLines += "Sa$([char]0x00FA)de / Status     : $($dk.Health) ($($dk.OpStatus))"
            $diskLines += "------------------------------------------------------------"
        }
        $txtHwDisk.Text = $diskLines -join "`r`n"

        foreach ($tb in @($txtHwCpu, $txtHwBoard, $txtHwGpu, $txtHwDisk)) {
            $mSz = [System.Windows.Forms.TextRenderer]::MeasureText($tb.Text, $fontMono, (New-Object System.Drawing.Size(820, 0)), [System.Windows.Forms.TextFormatFlags]::WordBreak)
            $tb.ScrollBars = if ($mSz.Height -gt ($tb.Height - 4)) { "Vertical" } else { "None" }
        }

        if (-not $script:SensorEngine6) {
            $script:SensorEngine6 = Initialize-HardwareSensorEngine
        }

        if ($script:SensorEngine6.Available) {
            $lblSensSrc6.Text = "Motor: $($script:SensorEngine6.Source)"
            $lblStatus6.Text = "Lendo sensores. Aguarde..."
            [System.Windows.Forms.Application]::DoEvents()
        }
        else {

            $lblSensSrc6.Text = "Motor: Indispon$([char]0x00ED)vel (offline/sem DLL)"
            $txtSensors6.Text = "Sensores avan$([char]0x00E7)ados indispon$([char]0x00ED)veis neste ambiente ($($script:SensorEngine6.Error)).`r`nO invent$([char]0x00E1)rio completo e o teste de estresse continuam funcionando."
            $lblStatus6.Text = "Hardware carregado (sensores via DLL indispon$([char]0x00ED)veis)."
        }
        $script:HwInitialized6 = $true
        & $updateLiveView6 -Scope "All"
        $lblStatus6.Text = if ($script:SensorEngine6.Available) { "Hardware e sensores carregados." } else { "Hardware carregado (sensores via DLL indispon$([char]0x00ED)veis)." }
        $lblLoading6.Visible = $false
        $btnRefreshHw6.Enabled = $true
        if ($chkLiveSensors6.Checked) { $sensorTimer6.Start() }
    }

    $hwLoadTimer6 = New-Object System.Windows.Forms.Timer
    $hwLoadTimer6.Interval = 150
    $script:HwBgPS6 = $null
    $script:HwBgAsync6 = $null

    $hwLoadTimer6.Add_Tick({
            if ($script:HwNoticeOpen6) { return }
            if ($script:HwBgAsync6 -and $script:HwBgAsync6.IsCompleted) {
                $hwLoadTimer6.Stop()
                $bgRes = $null
                try { $bgRes = $script:HwBgPS6.EndInvoke($script:HwBgAsync6) | Select-Object -First 1 } catch {}
                try {
                    if ($script:HwBgPS6) {
                        $hwRs = $script:HwBgPS6.Runspace
                        $script:HwBgPS6.Dispose()
                        $script:HwBgPS6 = $null
                        if ($hwRs) { $hwRs.Close(); $hwRs.Dispose() }
                    }
                } catch {}
                $script:HwLoading6 = $false
                if ($bgRes -and $bgRes.Inv) {
                    if ($bgRes.Engine -and -not $script:SensorEngine6) {
                        $script:SensorEngine6 = $bgRes.Engine
                    }
                    & $populateHardwareUI6 -inv $bgRes.Inv
                }
                else {
                    $lblLoading6.Visible = $false
                    $btnRefreshHw6.Enabled = $true
                    $lblStatus6.Text = "Falha ao ler informa$([char]0x00E7)$([char]0x00F5)es de hardware."
                }
            }
        })

    $loadHardwareData6 = {
        if ($script:HwLoading6) { return }
        $script:HwLoading6 = $true
        $btnRefreshHw6.Enabled = $false
        $lblLoading6.Visible = $true
        $lblLoading6.BringToFront()
        $lblStatus6.Text = "Carregando informa$([char]0x00E7)$([char]0x00F5)es de hardware"

        $rs = [runspacefactory]::CreateRunspace()
        $rs.Open()
        $ps = [powershell]::Create()
        $ps.Runspace = $rs
        $fnResMem = ${function:Resolve-MemoryTypeName}.ToString()
        $fnGetInv = ${function:Get-HardwareInventory}.ToString()
        $fnImpDll = ${function:Import-NugetDllInMemory}.ToString()
        $fnInitEng = ${function:Initialize-HardwareSensorEngine}.ToString()
        $needEngine = ($null -eq $script:SensorEngine6)
        $bgScript = @"
param([bool]`$NeedEngine, [string]`$ScriptDir)
`$PSScriptRoot = `$ScriptDir
function Resolve-MemoryTypeName { $fnResMem }
function Get-HardwareInventory { $fnGetInv }
function Import-NugetDllInMemory { $fnImpDll }
function Initialize-HardwareSensorEngine { $fnInitEng }
`$invData = Get-HardwareInventory
`$engData = `$null
if (`$NeedEngine) {
    `$engData = Initialize-HardwareSensorEngine
}
[PSCustomObject]@{ Inv = `$invData; Engine = `$engData }
"@
        $sDir = if ($PSScriptRoot) { $PSScriptRoot } else { (Get-Location).Path }
        [void]$ps.AddScript($bgScript).AddArgument($needEngine).AddArgument($sDir)
        $script:HwBgPS6 = $ps
        $script:HwBgAsync6 = $ps.BeginInvoke()
        $hwLoadTimer6.Start()
    }

    $updateLiveView6 = {
        param([string]$Scope = "All")
        $snap = Get-HardwareSensorsSnapshot -Engine $script:SensorEngine6 -Scope $Scope

        if ($Scope -in @("All", "Memory") -and $null -ne $snap.MemUsedGB -and $script:HwInv6) {
            $clkMemTxt = if ($script:HwInv6.Memory.Slots.Count -gt 0) { "$($script:HwInv6.Memory.Slots[0].SpeedMHz) MHz" } else { "-" }
            $lblMemLive6.Text = "RAM em Uso: $($snap.MemUsedGB) / $($script:HwInv6.Memory.TotalGB) GB ($($snap.MemLoadPct)%)  |  Livre: $($snap.MemAvailGB) GB  |  Clock BIOS: $clkMemTxt"
        }
        if ($Scope -in @("All", "Disk")) {
            if (-not $script:SysDiskModel6) {
                try {
                    $sysLetter = $env:SystemDrive.TrimEnd(':').TrimEnd('\')
                    $sysPart = Get-Partition -DriveLetter $sysLetter -ErrorAction SilentlyContinue | Select-Object -First 1
                    if ($sysPart) {
                        $sysPd = Get-PhysicalDisk -ErrorAction SilentlyContinue | Where-Object { $_.DeviceId -eq "$($sysPart.DiskNumber)" } | Select-Object -First 1
                        if ($sysPd -and $sysPd.FriendlyName) { $script:SysDiskModel6 = $sysPd.FriendlyName.Trim() }
                    }
                }
                catch {}
            }
            $sysTempVal = "N/D"
            if ($script:SysDiskModel6) {
                $sysTempEntry = $snap.DiskTemps | Where-Object { $_ -like "*$($script:SysDiskModel6)*" } | Select-Object -First 1
                if ($sysTempEntry) {
                    $sysTempVal = ($sysTempEntry -replace '^.*?:\s*', '').Trim()
                }
            }
            $dTempExtra = "  |  Temp: $sysTempVal"

            if ($null -ne $snap.DiskLoadPct) {
                $lblDiskLive6.Text = "Tempo Real Disco: Uso $($snap.DiskLoadPct) %  |  Leitura: $($snap.DiskReadMBs) MB/s  |  Grava$([char]0x00E7)$([char]0x00E3)o: $($snap.DiskWriteMBs) MB/s$dTempExtra"
            }
            else {
                $lblDiskLive6.Text = "Tempo Real Disco: Temp: $sysTempVal"
            }

            if ($script:HwInv6 -and $script:HwInv6.Disks.Count -gt 0) {
                $dLines = @("=== UNIDADES DE ARMAZENAMENTO (DISCOS / SSDs) ===", "")
                foreach ($dk in $script:HwInv6.Disks) {
                    $tMatch = $snap.DiskTemps | Where-Object { $_ -like "*$($dk.Model)*" } | Select-Object -First 1
                    $tValStr = if ($tMatch) { ($tMatch -replace '^.*?:\s*', '').Trim() } else { "N/D" }
                    $dLines += "Modelo             : $($dk.Model)"
                    $dLines += "Capacidade         : $($dk.SizeGB) GB"
                    $dLines += "Tipo / Barramento  : $($dk.MediaType)  |  $($dk.BusType)"
                    $dLines += "Firmware / Serial  : $($dk.Firmware)  |  $($dk.Serial)"
                    $dLines += "Temperatura        : $tValStr"
                    $dLines += "Sa$([char]0x00FA)de / Status     : $($dk.Health) ($($dk.OpStatus))"
                    $dLines += "------------------------------------------------------------"
                }
                $newDiskTxt = $dLines -join "`r`n"
                if ($txtHwDisk.Text -ne $newDiskTxt) {
                    $txtHwDisk.Text = $newDiskTxt
                }
            }
        }

        if ($Scope -in @("All", "Battery")) {
            if ($snap.HasBattery) {
                if (-not $script:HasBattery6) {
                    $script:HasBattery6 = $true
                    & $layoutHwSubTabs
                }
                $bPctTxt = if ($null -ne $snap.BatteryChargePct) { "$($snap.BatteryChargePct) %" } else { "N/D" }
                $bStTxt = if ($snap.BatteryState) { $snap.BatteryState } else { "Conectado" }
                $bVoltTxt = if ($null -ne $snap.BatteryVoltageV) { "$($snap.BatteryVoltageV) V" } else { "N/D" }
                $bRateTxt = if ($null -ne $snap.BatteryRateW) { "$($snap.BatteryRateW) W" } else { "N/D" }
                $lblBatLive6.Text = "Tempo Real Bateria: Carga $bPctTxt  |  $bStTxt  |  Tens$([char]0x00E3)o: $bVoltTxt  |  Pot$([char]0x00EA)ncia: $bRateTxt"

                $bDesTxt = if ($null -ne $snap.BatteryDesignedMWh) { "$($snap.BatteryDesignedMWh) mWh" } else { "N/D" }
                $bFulTxt = if ($null -ne $snap.BatteryFullMWh) { "$($snap.BatteryFullMWh) mWh" } else { "N/D" }
                $bRemTxt = if ($null -ne $snap.BatteryRemainMWh) { "$($snap.BatteryRemainMWh) mWh" } else { "N/D" }
                $bCycTxt = if ($null -ne $snap.BatteryCycles) { "$($snap.BatteryCycles)" } else { "N/D" }
                $bCurTxt = if ($null -ne $snap.BatteryCurrentA) { "$($snap.BatteryCurrentA) A" } else { "N/D" }
                $bDegTxt = "N/D"
                $bHealthTxt = "Indeterminada"
                if ($null -ne $snap.BatteryDegradPct) {
                    $bDegTxt = "$($snap.BatteryDegradPct) %"
                    if ($snap.BatteryDegradPct -lt 20) {
                        $bHealthTxt = "Boa (Saud$([char]0x00E1)vel)"
                    }
                    elseif ($snap.BatteryDegradPct -le 40) {
                        $bHealthTxt = "Desgaste Moderado"
                    }
                    else {
                        $bHealthTxt = "Troca Recomendada"
                    }
                }
                $bModelTxt = if ($snap.BatteryName) { $snap.BatteryName } else { "Bateria do Sistema" }
                $bLines = @(
                    "=== SA$([char]0x00DA)DE E DESGASTE DA BATERIA ===",
                    "",
                    "Modelo / Nome           : $bModelTxt",
                    "Estado Atual            : $bStTxt ($bPctTxt)",
                    "Capacidade Projetada    : $bDesTxt (F$([char]0x00E1)brica)",
                    "Capacidade M$([char]0x00E1)xima Atual : $bFulTxt",
                    "Capacidade Restante     : $bRemTxt",
                    "N$([char]0x00ED)vel de Desgaste       : $bDegTxt  [$bHealthTxt]",
                    "Ciclos de Carga         : $bCycTxt",
                    "Tens$([char]0x00E3)o / Corrente       : $bVoltTxt  |  $bCurTxt",
                    "Taxa (Pot$([char]0x00EA)ncia)         : $bRateTxt",
                    "",
                    "Nota: Com o carregador conectado (AC), corrente e pot$([char]0x00EA)ncia podem ficar zeradas",
                    "ou a tens$([char]0x00E3)o est$([char]0x00E1)vel. Para acompanhar esses valores variando em tempo real,",
                    "desconecte da tomada e marque a op$([char]0x00E7)$([char]0x00E3)o 'Tempo Real' abaixo."
                )
                $newBatTxt = $bLines -join "`r`n"
                if ($txtHwBat.Text -ne $newBatTxt) { $txtHwBat.Text = $newBatTxt }
                $script:LastBatReportText6 = $newBatTxt
            }
            else {
                $script:LastBatReportText6 = ""
            }
        }

        if ($script:SensorEngine6 -and $script:SensorEngine6.Available) {
            $tStr = if ($null -ne $snap.CpuTemp) { "$($snap.CpuTemp) $([char]0x00B0)C" } else { "N/D" }
            $uStr = if ($null -ne $snap.CpuLoadPct) {
                if ($null -ne $snap.CpuUtilPct -and [math]::Abs($snap.CpuLoadPct - $snap.CpuUtilPct) -ge 0.2) { "$($snap.CpuLoadPct) % (Win: $($snap.CpuUtilPct) %)" } else { "$($snap.CpuLoadPct) %" }
            }
            else { "-- %" }
            $cStr = if ($null -ne $snap.CpuClockMHz) { "$($snap.CpuClockMHz) MHz" } else { "-- MHz" }
            $vStr = if ($null -ne $snap.CpuVoltage) { "$($snap.CpuVoltage) V" } else { "N/D" }
            $pStr = if ($null -ne $snap.CpuPowerW) { "$($snap.CpuPowerW) W" } else { "N/D" }

            if ($Scope -in @("All", "Cpu")) {
                $lblCpuLive6.Text = "Tempo Real: Uso $uStr  |  Clock $cStr  |  Temp $tStr  |  VCore $vStr  |  Pot$([char]0x00EA)ncia: $pStr"
            }

            if ($Scope -in @("All", "Gpu")) {
                $gT = if ($null -ne $snap.GpuTemp) { "$($snap.GpuTemp) $([char]0x00B0)C" } else { "N/D" }
                $gL = if ($null -ne $snap.GpuLoadPct) { "$($snap.GpuLoadPct) %" } else { "-- %" }
                $gC = if ($null -ne $snap.GpuClockMHz) { "$($snap.GpuClockMHz) MHz" } else { "N/D" }
                $gM = if ($null -ne $snap.GpuMemMB) { "$($snap.GpuMemMB) MB" } else { "-- MB" }
                $lblGpuLive6.Text = "Tempo Real GPU: Uso $gL  |  Temp $gT  |  Clock $gC  |  Mem$([char]0x00F3)ria GPU Usada: $gM"
            }

            if ($Scope -eq "All") {
                if ($null -ne $snap.CpuTemp) {
                    $lblCpuTempLive6.Text = "Temp. CPU: $($snap.CpuTemp) $([char]0x00B0)C"
                    $lblCpuTempLive6.ForeColor = if ($snap.CpuTemp -ge 85) { [System.Drawing.Color]::FromArgb(235, 75, 75) } elseif ($snap.CpuTemp -ge 72) { $accentWarn } else { $accentOk }
                    if ($null -eq $script:PeakCpuTemp6 -or $snap.CpuTemp -gt $script:PeakCpuTemp6) { $script:PeakCpuTemp6 = $snap.CpuTemp }
                    $lblCpuMaxLive6.Text = "Pico M$([char]0x00E1)x.: $($script:PeakCpuTemp6) $([char]0x00B0)C"
                }
                else {
                    $lblCpuTempLive6.Text = "Temp. CPU: N/D"
                    $lblCpuTempLive6.ForeColor = $fgMuted
                }
                if ($null -ne $snap.CpuLoadPct) { $lblCpuLoadLive6.Text = "Uso CPU: $uStr" }
                $lblCpuVoltLive6.Text = "VCore: $vStr  |  $pStr"

                $gT = if ($null -ne $snap.GpuTemp) { "$($snap.GpuTemp) $([char]0x00B0)C" } else { "N/D" }
                $gL = if ($null -ne $snap.GpuLoadPct) { "$($snap.GpuLoadPct) %" } else { "-- %" }
                $gC = if ($null -ne $snap.GpuClockMHz) { "$($snap.GpuClockMHz) MHz" } else { "N/D" }
                $lines = @()
                if ($null -ne $snap.CpuClockMHz) { $lines += "Clock M$([char]0x00E9)dio N$([char]0x00FA)cleos : $($snap.CpuClockMHz) MHz" }
                if ($snap.GpuName) { $lines += "GPU ($($snap.GpuName)): Temp $gT | Uso $gL | Clock $gC" }
                if ($snap.DiskTemps.Count -gt 0) { $lines += "Discos: " + ($snap.DiskTemps -join "  |  ") }
                if ($snap.FansRpm.Count -gt 0) { $lines += "Ventoinhas: " + ($snap.FansRpm -join "  |  ") }
                if ($lines.Count -eq 0) { $lines += "Aguardando leitura dos sensores..." }
                $txtSensors6.Text = $lines -join "`r`n"

                if ($script:StressHandle6 -and $chkThermalLimit6.Checked -and $null -ne $snap.CpuTemp) {
                    if ($snap.CpuTemp -ge 98) {
                        if ($null -eq $script:CriticalOverTicks6) { $script:CriticalOverTicks6 = 0 }
                        $script:CriticalOverTicks6++
                        if ($script:CriticalOverTicks6 -ge 2) {
                            $script:CriticalOverTicks6 = 0
                            $script:ThermalOverTicks6 = 0
                            Stop-CpuStressWorkers -StressHandle $script:StressHandle6
                            $script:StressHandle6 = $null
                            $btnStressStart6.Enabled = $true
                            & $setStopButtonStyle6 -Running $false
                            $lblStressTimer6.Text = "PARADO POR TRAVA CR$([char]0x00CD)TICA ($($snap.CpuTemp) $([char]0x00B0)C)"
                            $lblStressTimer6.ForeColor = [System.Drawing.Color]::FromArgb(235, 75, 75)
                            $lblStatus6.Text = "Estresse interrompido: temperatura cr$([char]0x00ED)tica >= 98 $([char]0x00B0)C ($($snap.CpuTemp) $([char]0x00B0)C)!"
                        }
                    }
                    elseif ($snap.CpuTemp -ge 92) {
                        $script:CriticalOverTicks6 = 0
                        if ($null -eq $script:ThermalOverTicks6) { $script:ThermalOverTicks6 = 0 }
                        $script:ThermalOverTicks6++
                        if ($script:ThermalOverTicks6 -ge 10) {
                            $script:ThermalOverTicks6 = 0
                            Stop-CpuStressWorkers -StressHandle $script:StressHandle6
                            $script:StressHandle6 = $null
                            $btnStressStart6.Enabled = $true
                            & $setStopButtonStyle6 -Running $false
                            $lblStressTimer6.Text = "PARADO POR TRAVA T$([char]0x00C9)RMICA ($($snap.CpuTemp) $([char]0x00B0)C)"
                            $lblStressTimer6.ForeColor = [System.Drawing.Color]::FromArgb(235, 75, 75)
                            $lblStatus6.Text = "Estresse interrompido: CPU manteve >= 92 $([char]0x00B0)C por 15s ($($snap.CpuTemp) $([char]0x00B0)C)!"
                        }
                        else {
                            $lblStatus6.Text = "Temp alta ($($snap.CpuTemp) $([char]0x00B0)C): aguardando estabiliza$([char]0x00E7)$([char]0x00E3)o ($($script:ThermalOverTicks6)/10)..."
                        }
                    }
                    else {
                        $script:ThermalOverTicks6 = 0
                        $script:CriticalOverTicks6 = 0
                    }
                }
                else {
                    $script:ThermalOverTicks6 = 0
                    $script:CriticalOverTicks6 = 0
                }

            }
        }
    }

    $sensorTimer6 = New-Object System.Windows.Forms.Timer
    $sensorTimer6.Interval = 1500
    $sensorTimer6.Add_Tick({
            $sensorTimer6.Stop()
            if (-not $tabPanel6.Visible -and -not $script:StressHandle6) { return }
            if (-not $chkLiveSensors6.Checked -and -not $script:StressHandle6) { return }

            try {
                $scope = if ($script:StressHandle6) {
                    "All"
                }
                else {
                    switch ($script:CurrentHwSubTab) {
                        1 { "Cpu" }
                        2 { "None" }
                        3 { "Memory" }
                        4 { "Gpu" }
                        5 { "Disk" }
                        6 { "All" }
                        7 { "Battery" }
                        default { "None" }
                    }
                }
                if ($scope -ne "None") { & $updateLiveView6 -Scope $scope }

                if ($script:StressHandle6 -and $script:StressStartDt6) {
                    $el = (Get-Date) - $script:StressStartDt6
                    $tsStr = "{0:mm\:ss}" -f $el
                    $lblStressTimer6.Text = "Tempo: $tsStr  |  Ativo ($($script:StressHandle6.Threads) thread(s))"
                    $lblStressTimer6.ForeColor = $accentOk
                }
            }
            finally {
                if (($tabPanel6.Visible -or $script:StressHandle6) -and ($chkLiveSensors6.Checked -or $script:StressHandle6)) {
                    $sensorTimer6.Start()
                }
            }
        })

    $chkLiveSensors6.Add_CheckedChanged({
            if ($chkLiveSensors6.Checked) {
                if ($script:HwInitialized6) { & $updateLiveView6 -Scope "All" }
                $sensorTimer6.Start()
                $lblStatus6.Text = "Monitoramento em tempo real ativado."
            }
            else {
                if (-not $script:StressHandle6) { $sensorTimer6.Stop() }
                $lblStatus6.Text = "Monitoramento em tempo real pausado."
            }
        })

    $btnStressStart6.Add_Click({
            $allT = [Environment]::ProcessorCount
            $nThreads = switch ($cmbStressMode6.SelectedIndex) {
                1 { [math]::Max(1, [int]($allT / 2)) }
                2 { 1 }
                default { $allT }
            }
            $script:PeakCpuTemp6 = $null
            $script:StressStartDt6 = Get-Date
            $script:StressHandle6 = Start-CpuStressWorkers -ThreadCount $nThreads
            $btnStressStart6.Enabled = $false
            & $setStopButtonStyle6 -Running $true
            $lblStressTimer6.Text = "Tempo: 00:00  |  Ativo ($nThreads thread(s))"
            $lblStatus6.Text = "Estresse de CPU iniciado ($nThreads thread(s))."
            $sensorTimer6.Start()
        })

    $btnStressStop6.Add_Click({
            if ($script:StressHandle6) {
                Stop-CpuStressWorkers -StressHandle $script:StressHandle6
                $script:StressHandle6 = $null
            }
            $btnStressStart6.Enabled = $true
            & $setStopButtonStyle6 -Running $false
            $lblStressTimer6.Text = "Estado: Parado manualmente"
            $lblStressTimer6.ForeColor = $fgMuted
            $lblStatus6.Text = "Estresse de CPU encerrado."
        })

    $btnRefreshHw6.Add_Click({ $script:LastDiskSmartRead = $null; $script:NetInfo6 = $null; & $loadHardwareData6; if ($script:CurrentHwSubTab -eq 8) { & $refreshNetwork6 } })

    $btnExportHw6.Add_Click({
            if (-not $script:HwInitialized6) { & $loadHardwareData6 }
            $sfd = New-Object System.Windows.Forms.SaveFileDialog
            $sfd.Filter = "Texto (*.txt)|*.txt"
            $sfd.FileName = "Relatorio-Hardware-$($env:COMPUTERNAME).txt"
            if ($sfd.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
                $stripNotes = {
                    param([string]$Raw)
                    if ([string]::IsNullOrWhiteSpace($Raw)) { return "" }
                    $clean = [regex]::Replace($Raw, '(?ms)\r?\n*Nota:.*$', '')
                    return $clean.TrimEnd()
                }
                $cpuClean = & $stripNotes $txtHwCpu.Text
                $memClean = & $stripNotes $txtHwMem.Text
                $repParts = @(
                    "$($script:ToolName) v$($script:ToolVersion) - Relat$([char]0x00F3)rio de Hardware",
                    "Data: $(Get-Date -Format 'dd/MM/yyyy HH:mm:ss') | M$([char]0x00E1)quina: $($env:COMPUTERNAME)",
                    "",
                    $lblCpuLive6.Text,
                    $cpuClean,
                    "",
                    $txtHwBoard.Text.TrimEnd(),
                    "",
                    $lblMemLive6.Text,
                    $memClean,
                    "",
                    $lblGpuLive6.Text,
                    $txtHwGpu.Text.TrimEnd(),
                    "",
                    $txtHwDisk.Text.TrimEnd(),
                    ""
                )
                if ($script:HasBattery6 -and -not [string]::IsNullOrWhiteSpace($script:LastBatReportText6)) {
                    $batClean = & $stripNotes $script:LastBatReportText6
                    $batClean = $batClean -replace '^=== SA[^\r\n]+===', '=== BATERIA ==='
                    $repParts += $batClean
                    $repParts += ""
                }
                if (-not $script:NetInfo6) {
                    $script:NetInfo6 = Get-NetworkDiagnosticsInfo
                    & $renderSelectedNetAdapter6
                }
                if (-not [string]::IsNullOrWhiteSpace($script:LastNetReportText6)) {
                    $netClean = & $stripNotes $script:LastNetReportText6
                    $netClean = $netClean -replace '^=== ADAPTADOR ATIVO SELECIONADO ===', '=== REDE ==='
                    $repParts += $netClean
                    $repParts += ""
                }
                $repParts += "=== SENSORES ==="
                $repParts += "$($lblCpuTempLive6.Text) | $($lblCpuMaxLive6.Text) | $($lblCpuVoltLive6.Text)"
                $repParts += $txtSensors6.Text.TrimEnd()
                $rep = $repParts -join "`r`n"
                [System.IO.File]::WriteAllText($sfd.FileName, $rep, (New-Object System.Text.UTF8Encoding($true)))
                $lblStatus6.Text = "Relat$([char]0x00F3)rio salvo em: $($sfd.FileName)"
            }
        })

    $cmbTheme.OnSelect({
            $newIdx = $cmbTheme.SelectedIndex
            $newIsDark = switch ($newIdx) {
                1 { $true }
                2 { $false }
                default { Test-WindowsDarkMode }
            }
            $script:ThemeChoiceIndex = $newIdx
            try { $cmbTheme.Menu.Close() } catch {}
            $form.ActiveControl = $null
            if ($newIsDark -eq $isDark) {
                $cmbTheme.Control.Invalidate($true)
                return
            }
            [System.Windows.Forms.Application]::DoEvents()
            $script:InitialTabIndex = $script:CurrentTabIndex
            $script:InitialHwSubTab = $script:CurrentHwSubTab
            $script:RestartGui = $true
            $form.Close()
        })

    # ==========================================================================
    # TROCA DE ABAS, SUB-ABAS DE DRIVERS E CARREGAMENTO INICIAL
    # ==========================================================================
    if (-not $script:CurrentDriversSubTab) { $script:CurrentDriversSubTab = 1 }
    $switchDriversSubTab = {
        param([int]$SubIdx)
        $script:CurrentDriversSubTab = $SubIdx
        $tabPanel1.Visible = ($SubIdx -eq 1)
        $tabPanel2.Visible = ($SubIdx -eq 2)
        $tabPanelOnline.Visible = ($SubIdx -eq 3)

        foreach ($dSub in @(@{ B = $btnDrvSub1; I = 1 }, @{ B = $btnDrvSub2; I = 2 }, @{ B = $btnDrvSub3; I = 3 })) {
            if ($SubIdx -eq $dSub.I) {
                $dSub.B.BackColor = $accent
                $dSub.B.ForeColor = [System.Drawing.Color]::White
                $dSub.B.FlatAppearance.BorderSize = 0
            }
            else {
                $dSub.B.BackColor = $bgCard
                $dSub.B.ForeColor = $fgText
                $dSub.B.FlatAppearance.BorderSize = if ($isDark) { 0 } else { 1 }
                $dSub.B.FlatAppearance.BorderColor = $borderCol
            }
        }

        if ($SubIdx -eq 3 -and $script:OnOnlineSubTabShown) {
            & $script:OnOnlineSubTabShown
        }
    }

    $btnDrvSub1.Add_Click({ & $switchDriversSubTab -SubIdx 1 })
    $btnDrvSub2.Add_Click({ & $switchDriversSubTab -SubIdx 2 })
    $btnDrvSub3.Add_Click({ & $switchDriversSubTab -SubIdx 3 })

    $switchTab = {
        param([int]$TabIndex)
        if ($TabIndex -eq 2) { $TabIndex = 1 }
        $script:CurrentTabIndex = $TabIndex
        $tabPanelDrivers.Visible = ($TabIndex -eq 1)
        $tabPanel3.Visible = ($TabIndex -eq 3)
        $tabPanel7.Visible = ($TabIndex -eq 7)
        $tabPanel4.Visible = ($TabIndex -eq 4)
        $tabPanel5.Visible = ($TabIndex -eq 5)
        $tabPanel6.Visible = ($TabIndex -eq 6)
        foreach ($mTab in @(@{ B = $btnTab1; I = 1 }, @{ B = $btnTab3; I = 3 }, @{ B = $btnTab7; I = 7 }, @{ B = $btnTab4; I = 4 }, @{ B = $btnTab5; I = 5 }, @{ B = $btnTab6; I = 6 })) {
            if ($TabIndex -eq $mTab.I) {
                $mTab.B.BackColor = $accent
                $mTab.B.ForeColor = [System.Drawing.Color]::White
                $mTab.B.FlatAppearance.BorderSize = 0
            }
            else {
                $mTab.B.BackColor = $bgCard
                $mTab.B.ForeColor = $fgText
                $mTab.B.FlatAppearance.BorderSize = if ($isDark) { 0 } else { 1 }
                $mTab.B.FlatAppearance.BorderColor = $borderCol
            }
        }

        if ($TabIndex -eq 1) {
            & $switchDriversSubTab -SubIdx $script:CurrentDriversSubTab
        }

        if ($TabIndex -eq 3 -and -not $script:ProfilesInitialized3) {
            & $refreshProfiles3
        }

        if ($TabIndex -eq 7 -and $script:OnDownloadsTabShown7) {
            & $script:OnDownloadsTabShown7
        }

        if ($TabIndex -eq 4 -and -not $script:UiInitialized4) {
            & $refreshAllUi4
            $script:UiInitialized4 = $true
        }

        if ($TabIndex -eq 5 -and -not $script:SystemInitialized5) {
            $lblStatus5.Text = "Lendo status do sistema... Aguarde..."
            [System.Windows.Forms.Application]::DoEvents()
            & $refreshSystem5
            & $refreshLicense5
            $script:SystemInitialized5 = $true
            $lblStatus5.Text = "Pronto. Selecione qualquer controle acima."
        }

        if ($TabIndex -eq 6) {
            if (-not $script:HwInitialized6) {
                if ($form.Visible) {
                    $script:HwNoticeOpen6 = $true
                    & $loadHardwareData6
                    try {
                        $null = Show-ThemedMessageBox `
                            -Message "O sistema vai carregar as informa$([char]0x00E7)$([char]0x00F5)es de hardware e sensores.`n`nIsso pode levar alguns segundos." `
                            -Title "Diagn$([char]0x00F3)stico de Hardware" `
                            -Buttons "OK" `
                            -Icon "Information" `
                            -Owner $form `
                            -IsDark $isDark
                    }
                    finally {
                        $script:HwNoticeOpen6 = $false
                    }
                }
                else {
                    & $loadHardwareData6
                }
            }
            elseif ($chkLiveSensors6.Checked) { $sensorTimer6.Start() }
        }
        else {
            if (-not $script:StressHandle6) { $sensorTimer6.Stop() }
        }
    }

    # ==========================================================================
    # ABA 7: DOWNLOADS (CATALOGO MODULAR apps/downloads.txt + LAZY LOADING)
    # ==========================================================================
    $pnlOfflineDl = New-Object System.Windows.Forms.Panel
    $pnlOfflineDl.Location = New-Object System.Drawing.Point(0, 0)
    $pnlOfflineDl.Size = New-Object System.Drawing.Size(872, 554)
    $pnlOfflineDl.BackColor = $bgCard
    $pnlOfflineDl.Visible = $false
    & $addCardBorder $pnlOfflineDl
    $tabPanel7.Controls.Add($pnlOfflineDl)

    $lblOffDlTitle = New-Object System.Windows.Forms.Label
    $lblOffDlTitle.Text = "Sem Conex$([char]0x00E3)o com a Internet"
    $lblOffDlTitle.Font = New-Object System.Drawing.Font("Segoe UI", 14, [System.Drawing.FontStyle]::Bold)
    $lblOffDlTitle.ForeColor = $accentWarn
    $lblOffDlTitle.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
    $lblOffDlTitle.Location = New-Object System.Drawing.Point(60, 175)
    $lblOffDlTitle.Size = New-Object System.Drawing.Size(752, 36)
    $pnlOfflineDl.Controls.Add($lblOffDlTitle)

    $lblOffDlDesc = New-Object System.Windows.Forms.Label
    $lblOffDlDesc.Text = "A aba Downloads requer conex$([char]0x00E3)o ativa com a internet para exibir e abrir o cat$([char]0x00E1)logo de instaladores e utilit$([char]0x00E1)rios.`r`nConecte este computador $([char]0x00E0) rede e clique em 'Verificar Novamente'."
    $lblOffDlDesc.Font = New-Object System.Drawing.Font("Segoe UI", 9.5, [System.Drawing.FontStyle]::Regular)
    $lblOffDlDesc.ForeColor = $fgMuted
    $lblOffDlDesc.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
    $lblOffDlDesc.Location = New-Object System.Drawing.Point(100, 220)
    $lblOffDlDesc.Size = New-Object System.Drawing.Size(672, 58)
    $pnlOfflineDl.Controls.Add($lblOffDlDesc)

    $btnDlRetry = New-Object System.Windows.Forms.Button
    $btnDlRetry.Text = "Verificar Novamente"
    $btnDlRetry.BackColor = $accent; $btnDlRetry.ForeColor = [System.Drawing.Color]::White
    $btnDlRetry.Font = $fontSec; $btnDlRetry.FlatStyle = "Flat"; $btnDlRetry.FlatAppearance.BorderSize = 0
    $btnDlRetry.Location = New-Object System.Drawing.Point(346, 294)
    $btnDlRetry.Size = New-Object System.Drawing.Size(180, 36)
    $pnlOfflineDl.Controls.Add($btnDlRetry)

    $pnlMainDl = New-Object System.Windows.Forms.Panel
    $pnlMainDl.Location = New-Object System.Drawing.Point(0, 0)
    $pnlMainDl.Size = New-Object System.Drawing.Size(872, 554)
    $pnlMainDl.BackColor = $bgMain
    $pnlMainDl.Visible = $false
    $tabPanel7.Controls.Add($pnlMainDl)

    # Barra Superior (872 x 48)
    $pnlTopDl = New-Object System.Windows.Forms.Panel
    $pnlTopDl.Location = New-Object System.Drawing.Point(0, 0)
    $pnlTopDl.Size = New-Object System.Drawing.Size(872, 48)
    $pnlTopDl.BackColor = $bgCard
    & $addCardBorder $pnlTopDl
    $pnlMainDl.Controls.Add($pnlTopDl)

    $lblSearchDl = New-Object System.Windows.Forms.Label
    $lblSearchDl.Text = "Buscar:"; $lblSearchDl.Font = $fontSec; $lblSearchDl.ForeColor = $fgText
    $lblSearchDl.Location = New-Object System.Drawing.Point(14, 15); $lblSearchDl.AutoSize = $true
    $pnlTopDl.Controls.Add($lblSearchDl)

    $txtSearchDl = New-Object System.Windows.Forms.TextBox
    $txtSearchDl.BackColor = $bgInput; $txtSearchDl.ForeColor = $fgText; $txtSearchDl.BorderStyle = "FixedSingle"; $txtSearchDl.Font = $fontNorm
    $txtSearchDl.Location = New-Object System.Drawing.Point(74, 11); $txtSearchDl.Size = New-Object System.Drawing.Size(176, 25)
    $pnlTopDl.Controls.Add($txtSearchDl)

    $lblCatDl = New-Object System.Windows.Forms.Label
    $lblCatDl.Text = "Categoria:"; $lblCatDl.Font = $fontSec; $lblCatDl.ForeColor = $fgText
    $lblCatDl.Location = New-Object System.Drawing.Point(260, 15); $lblCatDl.AutoSize = $true
    $pnlTopDl.Controls.Add($lblCatDl)

    $cmbCatDl = New-StyledComboBox -X 334 -Y 10 -Width 136 -Height 26 -BgInput $bgInput -FgText $fgText -BorderColor $borderCol -Accent $accent
    $cmbCatDl.AddItems(@("Todas"))
    $cmbCatDl.SetIndex(0)
    $pnlTopDl.Controls.Add($cmbCatDl.Control)

    $btnClearDl = New-Object System.Windows.Forms.Button
    $btnClearDl.Text = "Limpar"; $btnClearDl.BackColor = $bgInput; $btnClearDl.ForeColor = $fgText
    $btnClearDl.FlatStyle = "Flat"; $btnClearDl.FlatAppearance.BorderColor = $borderCol
    $btnClearDl.Location = New-Object System.Drawing.Point(478, 10); $btnClearDl.Size = New-Object System.Drawing.Size(74, 27)
    $pnlTopDl.Controls.Add($btnClearDl)

    $btnRefreshDl = New-Object System.Windows.Forms.Button
    $btnRefreshDl.Text = "Atualizar Lista"; $btnRefreshDl.BackColor = $bgInput; $btnRefreshDl.ForeColor = $fgText
    $btnRefreshDl.FlatStyle = "Flat"; $btnRefreshDl.FlatAppearance.BorderColor = $borderCol
    $btnRefreshDl.Location = New-Object System.Drawing.Point(560, 10); $btnRefreshDl.Size = New-Object System.Drawing.Size(122, 27)
    $pnlTopDl.Controls.Add($btnRefreshDl)

    $lblSourceDl = New-Object System.Windows.Forms.Label
    $lblSourceDl.Text = if ((Get-ExecutionMode) -eq "Local") { "Local (apps)" } else { "Remoto (GitHub)" }
    $lblSourceDl.ForeColor = $accentOk; $lblSourceDl.Font = $fontSec; $lblSourceDl.TextAlign = "MiddleRight"
    $lblSourceDl.Location = New-Object System.Drawing.Point(690, 14); $lblSourceDl.Size = New-Object System.Drawing.Size(168, 20)
    $pnlTopDl.Controls.Add($lblSourceDl)

    # Lista Paginada a Esquerda (490 x 442)
    $pnlListDl = New-Object System.Windows.Forms.Panel
    $pnlListDl.Location = New-Object System.Drawing.Point(0, 56)
    $pnlListDl.Size = New-Object System.Drawing.Size(490, 442)
    $pnlListDl.BackColor = $bgCard
    & $addCardBorder $pnlListDl
    $pnlMainDl.Controls.Add($pnlListDl)

    $pnlRowsDl = New-Object System.Windows.Forms.Panel
    $pnlRowsDl.Location = New-Object System.Drawing.Point(10, 10)
    $pnlRowsDl.Size = New-Object System.Drawing.Size(470, 386)
    $pnlRowsDl.BackColor = $bgCard
    $pnlListDl.Controls.Add($pnlRowsDl)

    $lblCountDl = New-Object System.Windows.Forms.Label
    $lblCountDl.Text = "0 item(ns) encontrado(s)"; $lblCountDl.ForeColor = $fgMuted
    $lblCountDl.Font = New-Object System.Drawing.Font("Segoe UI", 8.5, [System.Drawing.FontStyle]::Regular)
    $lblCountDl.Location = New-Object System.Drawing.Point(12, 408); $lblCountDl.Size = New-Object System.Drawing.Size(195, 22)
    $pnlListDl.Controls.Add($lblCountDl)

    $btnPrevDl = New-Object System.Windows.Forms.Button
    $btnPrevDl.Text = "< Anterior"; $btnPrevDl.BackColor = $bgInput; $btnPrevDl.ForeColor = $fgText
    $btnPrevDl.FlatStyle = "Flat"; $btnPrevDl.FlatAppearance.BorderColor = $borderCol
    $btnPrevDl.Location = New-Object System.Drawing.Point(214, 404); $btnPrevDl.Size = New-Object System.Drawing.Size(84, 26)
    $pnlListDl.Controls.Add($btnPrevDl)

    $lblPageDl = New-Object System.Windows.Forms.Label
    $lblPageDl.Text = "P$([char]0x00E1)g. 1/1"; $lblPageDl.ForeColor = $fgMuted
    $lblPageDl.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
    $lblPageDl.Location = New-Object System.Drawing.Point(302, 407); $lblPageDl.Size = New-Object System.Drawing.Size(88, 22)
    $pnlListDl.Controls.Add($lblPageDl)

    $btnNextDl = New-Object System.Windows.Forms.Button
    $btnNextDl.Text = "Pr$([char]0x00F3)xima >"; $btnNextDl.BackColor = $bgInput; $btnNextDl.ForeColor = $fgText
    $btnNextDl.FlatStyle = "Flat"; $btnNextDl.FlatAppearance.BorderColor = $borderCol
    $btnNextDl.Location = New-Object System.Drawing.Point(394, 404); $btnNextDl.Size = New-Object System.Drawing.Size(84, 26)
    $pnlListDl.Controls.Add($btnNextDl)

    # Painel de Detalhes a Direita (374 x 442)
    $pnlDetDl = New-Object System.Windows.Forms.Panel
    $pnlDetDl.Location = New-Object System.Drawing.Point(498, 56)
    $pnlDetDl.Size = New-Object System.Drawing.Size(374, 442)
    $pnlDetDl.BackColor = $bgCard
    & $addCardBorder $pnlDetDl
    $pnlMainDl.Controls.Add($pnlDetDl)

    $lblDetHdrDl = New-Object System.Windows.Forms.Label
    $lblDetHdrDl.Text = "Detalhes do Atalho / Download"
    $lblDetHdrDl.Font = $fontSmall; $lblDetHdrDl.ForeColor = $accentOk
    $lblDetHdrDl.Location = New-Object System.Drawing.Point(14, 10); $lblDetHdrDl.Size = New-Object System.Drawing.Size(346, 18)
    $pnlDetDl.Controls.Add($lblDetHdrDl)

    $lblDetTitleDl = New-Object System.Windows.Forms.Label
    $lblDetTitleDl.Text = "Selecione um item"
    $lblDetTitleDl.Font = New-Object System.Drawing.Font("Segoe UI", 10.5, [System.Drawing.FontStyle]::Bold)
    $lblDetTitleDl.ForeColor = $fgText
    $lblDetTitleDl.Location = New-Object System.Drawing.Point(14, 34); $lblDetTitleDl.Size = New-Object System.Drawing.Size(346, 44)
    $pnlDetDl.Controls.Add($lblDetTitleDl)

    $lblDetCatDl = New-Object System.Windows.Forms.Label
    $lblDetCatDl.Text = "Categoria: -"
    $lblDetCatDl.Font = New-Object System.Drawing.Font("Segoe UI", 8.5, [System.Drawing.FontStyle]::Bold)
    $lblDetCatDl.ForeColor = $accent
    $lblDetCatDl.Location = New-Object System.Drawing.Point(14, 82); $lblDetCatDl.Size = New-Object System.Drawing.Size(346, 20)
    $pnlDetDl.Controls.Add($lblDetCatDl)

    $lblDetDescDl = New-Object System.Windows.Forms.Label
    $lblDetDescDl.Text = "Clique em um item da lista para ver os detalhes e o link."
    $lblDetDescDl.Font = New-Object System.Drawing.Font("Segoe UI", 9, [System.Drawing.FontStyle]::Regular)
    $lblDetDescDl.ForeColor = $fgMuted
    $lblDetDescDl.Location = New-Object System.Drawing.Point(14, 110); $lblDetDescDl.Size = New-Object System.Drawing.Size(346, 264)
    $pnlDetDl.Controls.Add($lblDetDescDl)

    $btnCopyDl = New-Object System.Windows.Forms.Button
    $btnCopyDl.Text = "Copiar Link"; $btnCopyDl.BackColor = $bgInput; $btnCopyDl.ForeColor = $fgText
    $btnCopyDl.Font = $fontSec; $btnCopyDl.FlatStyle = "Flat"; $btnCopyDl.FlatAppearance.BorderColor = $borderCol
    $btnCopyDl.Location = New-Object System.Drawing.Point(14, 386); $btnCopyDl.Size = New-Object System.Drawing.Size(346, 36)
    $btnCopyDl.Visible = $false
    $pnlDetDl.Controls.Add($btnCopyDl)

    # Rodape da Aba Downloads (Y = 510, Height = 38)
    $btnOpenDl = New-Object System.Windows.Forms.Button
    $btnOpenDl.Text = "Abrir Link"; $btnOpenDl.BackColor = $accent; $btnOpenDl.ForeColor = [System.Drawing.Color]::White
    $btnOpenDl.Font = $fontSec; $btnOpenDl.FlatStyle = "Flat"; $btnOpenDl.FlatAppearance.BorderSize = 0
    $btnOpenDl.Location = New-Object System.Drawing.Point(0, 510); $btnOpenDl.Size = New-Object System.Drawing.Size(210, 38)
    $btnOpenDl.Enabled = $false
    $pnlMainDl.Controls.Add($btnOpenDl)

    $lblStatusDl = New-Object System.Windows.Forms.Label
    $lblStatusDl.Text = "Selecione um item na lista para ver os detalhes ou abrir o link."
    $lblStatusDl.ForeColor = $fgMuted
    $lblStatusDl.Location = New-Object System.Drawing.Point(224, 519); $lblStatusDl.Size = New-Object System.Drawing.Size(648, 22)
    $pnlMainDl.Controls.Add($lblStatusDl)

    $script:DlFiltered7 = @()
    $script:DlSelected7 = $null
    $script:DlPage7 = 0

    $updateDetailsDl = {
        $it = $script:DlSelected7
        if (-not $it) {
            $lblDetTitleDl.Text = "Selecione um item"
            $lblDetCatDl.Text = "Categoria: -"
            $lblDetDescDl.Text = if ($script:DownloadsCatalog -and $script:DownloadsCatalog.Error) { $script:DownloadsCatalog.Error } else { "Clique em um item da lista para ver os detalhes e o link." }
            $lblDetDescDl.ForeColor = $fgMuted
            $btnCopyDl.Visible = $false
            $btnOpenDl.Enabled = $false
            return
        }
        $lblDetTitleDl.Text = $it.Title
        $lblDetCatDl.Text = "Categoria: $($it.Category)"
        $lblDetDescDl.Text = "$($it.Description)`r`n`r`nLink:`r`n$($it.Url)"
        $lblDetDescDl.ForeColor = $fgText
        $btnCopyDl.Visible = $true
        $btnOpenDl.Enabled = ($it.Url -match '^https?://')
    }

    $renderListDl = {
        $pnlRowsDl.SuspendLayout()
        $pnlRowsDl.Controls.Clear()

        $perPage = 10
        $total = $script:DlFiltered7.Count
        $totalPages = [Math]::Max(1, [int][Math]::Ceiling($total / $perPage))
        if ($script:DlPage7 -ge $totalPages) { $script:DlPage7 = $totalPages - 1 }
        if ($script:DlPage7 -lt 0) { $script:DlPage7 = 0 }

        $startIdx = $script:DlPage7 * $perPage
        $endIdx = [Math]::Min(($total - 1), ($startIdx + $perPage - 1))

        $rowFontTitle = New-Object System.Drawing.Font("Segoe UI", 9, [System.Drawing.FontStyle]::Regular)
        $rowFontBadge = New-Object System.Drawing.Font("Segoe UI", 7.5, [System.Drawing.FontStyle]::Bold)

        if ($total -gt 0) {
            $rowPos = 0
            for ($idx = $startIdx; $idx -le $endIdx; $idx++) {
                $it = $script:DlFiltered7[$idx]
                $isSel = ($null -ne $script:DlSelected7 -and $script:DlSelected7.Url -eq $it.Url -and $script:DlSelected7.Title -eq $it.Title)

                $rowPnl = New-Object System.Windows.Forms.Panel
                $rowPnl.Location = New-Object System.Drawing.Point(0, ($rowPos * 38))
                $rowPnl.Size = New-Object System.Drawing.Size(470, 34)
                $rowPnl.BackColor = if ($isSel) { $accent } else { $bgInput }
                $rowPnl.Cursor = [System.Windows.Forms.Cursors]::Hand
                $rowPnl.Tag = $it
                if (-not $isSel -and -not $isDark) { & $addCardBorder $rowPnl }

                $lblRowTitle = New-Object System.Windows.Forms.Label
                $lblRowTitle.Text = $it.Title
                $lblRowTitle.Font = $rowFontTitle
                $lblRowTitle.ForeColor = if ($isSel) { [System.Drawing.Color]::White } else { $fgText }
                $lblRowTitle.AutoEllipsis = $true
                $lblRowTitle.Location = New-Object System.Drawing.Point(10, 8)
                $lblRowTitle.Size = New-Object System.Drawing.Size(348, 20)
                $lblRowTitle.Tag = $it
                $rowPnl.Controls.Add($lblRowTitle)

                $lblBadge = New-Object System.Windows.Forms.Label
                $lblBadge.Text = $it.Category
                $lblBadge.Font = $rowFontBadge
                $lblBadge.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
                $lblBadge.AutoEllipsis = $true
                $lblBadge.BackColor = if ($isSel) { [System.Drawing.Color]::FromArgb(0, 88, 165) } else { $bgCard }
                $lblBadge.ForeColor = if ($isSel) { [System.Drawing.Color]::White } else { $fgMuted }
                $lblBadge.Location = New-Object System.Drawing.Point(364, 7)
                $lblBadge.Size = New-Object System.Drawing.Size(96, 20)
                $lblBadge.Tag = $it
                $rowPnl.Controls.Add($lblBadge)

                $onRowClickDl = {
                    param($src, $e)
                    $script:DlSelected7 = $src.Tag
                    & $updateDetailsDl
                    & $renderListDl
                    $lblStatusDl.Text = "Selecionado: $($script:DlSelected7.Title)"
                }
                $rowPnl.Add_Click($onRowClickDl)
                $lblRowTitle.Add_Click($onRowClickDl)
                $lblBadge.Add_Click($onRowClickDl)

                $pnlRowsDl.Controls.Add($rowPnl)
                $rowPos++
            }
        }
        elseif ($script:DownloadsCatalog -and $script:DownloadsCatalog.Error) {
            $lblEmptyDl = New-Object System.Windows.Forms.Label
            $lblEmptyDl.Text = $script:DownloadsCatalog.Error
            $lblEmptyDl.ForeColor = $accentWarn
            $lblEmptyDl.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
            $lblEmptyDl.Location = New-Object System.Drawing.Point(16, 120)
            $lblEmptyDl.Size = New-Object System.Drawing.Size(438, 80)
            $pnlRowsDl.Controls.Add($lblEmptyDl)
        }

        $pnlRowsDl.ResumeLayout()
        $lblCountDl.Text = "$total item(ns) encontrado(s)"
        $lblPageDl.Text = "P$([char]0x00E1)g. $($script:DlPage7 + 1)/$totalPages"
        $btnPrevDl.Enabled = ($script:DlPage7 -gt 0)
        $btnNextDl.Enabled = (($script:DlPage7 + 1) -lt $totalPages)
    }

    $applyFilterDl = {
        $all = if ($script:DownloadsCatalog) { @($script:DownloadsCatalog.Items) } else { @() }
        $q = "$($txtSearchDl.Text)".Trim()
        $catSel = if ($cmbCatDl.SelectedIndex -gt 0) { "$($cmbCatDl.SelectedItem)" } else { "" }

        $script:DlFiltered7 = @($all | Where-Object {
                $okCat = ([string]::IsNullOrWhiteSpace($catSel) -or $_.Category -eq $catSel)
                $okQ = ([string]::IsNullOrWhiteSpace($q) -or $_.Title -like "*$q*" -or $_.Category -like "*$q*" -or $_.Description -like "*$q*")
                ($okCat -and $okQ)
            })
        $script:DlPage7 = 0
        if ($script:DlFiltered7.Count -gt 0) {
            if (-not $script:DlSelected7 -or -not ($script:DlFiltered7 | Where-Object { $_.Url -eq $script:DlSelected7.Url -and $_.Title -eq $script:DlSelected7.Title })) {
                $script:DlSelected7 = $script:DlFiltered7[0]
            }
        }
        else {
            $script:DlSelected7 = $null
        }
        & $updateDetailsDl
        & $renderListDl
    }

    $populateCategoriesDl = {
        $cats = if ($script:DownloadsCatalog -and $script:DownloadsCatalog.Categories.Count -gt 0) { @($script:DownloadsCatalog.Categories) } else { @("Todas") }
        $cmbCatDl.Items.Clear()
        $cmbCatDl.AddItems($cats)
        $cmbCatDl.SetIndex(0)
    }

    $loadDownloadsTab7 = {
        param([bool]$ForceRefresh = $false)
        if ($script:DownloadsInitialized -and -not $ForceRefresh) {
            if ($script:DownloadsOnline) {
                $pnlOfflineDl.Visible = $false
                $pnlMainDl.Visible = $true
                $lblSourceDl.Text = if ($script:DownloadsCatalog) { "$($script:DownloadsCatalog.Source) ($($script:DownloadsCatalog.Items.Count))" } else { "-" }
                & $populateCategoriesDl
                & $applyFilterDl
            }
            else {
                $pnlMainDl.Visible = $false
                $pnlOfflineDl.Visible = $true
            }
            return
        }

        $btnDlRetry.Enabled = $false
        $btnRefreshDl.Enabled = $false
        $btnDlRetry.Text = "Verificando..."
        $lblStatusDl.Text = "Verificando conex$([char]0x00E3)o com a internet..."
        [System.Windows.Forms.Application]::DoEvents()

        try {
            $isOnline = Test-InternetConnectionFast
            $script:DownloadsOnline = $isOnline
            $script:DownloadsInitialized = $true

            if (-not $isOnline) {
                $pnlMainDl.Visible = $false
                $pnlOfflineDl.Visible = $true
                return
            }

            $pnlOfflineDl.Visible = $false
            $pnlMainDl.Visible = $true
            $lblStatusDl.Text = "Carregando cat$([char]0x00E1)logo de downloads..."
            [System.Windows.Forms.Application]::DoEvents()

            $script:DownloadsCatalog = Get-DownloadsCatalog
            $lblSourceDl.Text = "$($script:DownloadsCatalog.Source) ($($script:DownloadsCatalog.Items.Count))"
            & $populateCategoriesDl
            & $applyFilterDl
            $lblStatusDl.Text = if ($script:DownloadsCatalog.Error) { $script:DownloadsCatalog.Error } else { "$($script:DownloadsCatalog.Items.Count) item(ns) carregado(s)." }
        }
        finally {
            $btnDlRetry.Enabled = $true
            $btnDlRetry.Text = "Verificar Novamente"
            $btnRefreshDl.Enabled = $true
        }
    }

    $script:OnDownloadsTabShown7 = { & $loadDownloadsTab7 -ForceRefresh $false }
    $btnDlRetry.Add_Click({ & $loadDownloadsTab7 -ForceRefresh $true })
    $btnRefreshDl.Add_Click({ & $loadDownloadsTab7 -ForceRefresh $true })
    $txtSearchDl.Add_TextChanged($applyFilterDl)
    $cmbCatDl.OnSelect($applyFilterDl)
    $btnClearDl.Add_Click({
            $txtSearchDl.Text = ""
            $cmbCatDl.SetIndex(0)
            & $applyFilterDl
            $lblStatusDl.Text = "Filtros limpos."
        })
    $btnPrevDl.Add_Click({ $script:DlPage7--; & $renderListDl })
    $btnNextDl.Add_Click({ $script:DlPage7++; & $renderListDl })
    $btnCopyDl.Add_Click({
            if ($script:DlSelected7 -and -not [string]::IsNullOrWhiteSpace($script:DlSelected7.Url)) {
                [System.Windows.Forms.Clipboard]::SetText($script:DlSelected7.Url)
                $lblStatusDl.Text = "Link copiado: $($script:DlSelected7.Title)"
            }
        })
    $btnOpenDl.Add_Click({
            if ($script:DlSelected7 -and $script:DlSelected7.Url -match '^https?://') {
                try {
                    Start-Process $script:DlSelected7.Url
                    $lblStatusDl.Text = "Abrindo no navegador: $($script:DlSelected7.Title)"
                }
                catch {
                    $lblStatusDl.Text = "Falha ao abrir link: $($_.Exception.Message)"
                }
            }
        })

    $btnTab1.Add_Click({ & $switchTab -TabIndex 1 })
    $btnTab3.Add_Click({ & $switchTab -TabIndex 3 })
    $btnTab7.Add_Click({ & $switchTab -TabIndex 7 })
    $btnTab4.Add_Click({ & $switchTab -TabIndex 4 })
    $btnTab5.Add_Click({ & $switchTab -TabIndex 5 })
    $btnTab6.Add_Click({ & $switchTab -TabIndex 6 })
    & $switchTab -TabIndex $script:InitialTabIndex

    # Carregamento assincrono dos drivers via Runspace para nao travar a janela
    $loadTimer = New-Object System.Windows.Forms.Timer
    $loadTimer.Interval = 200
    $script:BgPS = $null
    $script:BgAsync = $null

    $loadTimer.Add_Tick({
            if ($script:BgAsync -and (-not $script:BgAsync.IsCompleted)) {
                $progFill1.Width = if ($progFill1.Width -lt ($progBg1.Width - 32)) { $progFill1.Width + 24 } else { 60 }
                return
            }
            if ($script:BgAsync -and $script:BgAsync.IsCompleted) {
                $loadTimer.Stop()
                try {
                    $loaded = $script:BgPS.EndInvoke($script:BgAsync)
                    $script:AllDrivers1 = @($loaded)
                    foreach ($d in $script:AllDrivers1) { $script:CheckedMap1[$d.OriginalPath] = $true }
                }
                catch {
                    $script:AllDrivers1 = @()
                }
                finally {
                    try {
                        if ($script:BgPS) {
                            $drvRs = $script:BgPS.Runspace
                            $script:BgPS.Dispose()
                            $script:BgPS = $null
                            if ($drvRs) { $drvRs.Close(); $drvRs.Dispose() }
                        }
                    } catch {}
                }
                $lblLoading1.Visible = $false
                $progFill1.Width = 0
                $btnStart1.Enabled = $true
                $btnReloadDrivers1.Visible = $true
                $btnReloadDrivers1.Enabled = $true
                & $refreshList1
                $txtOut1.Text = "$($script:AllDrivers1.Count) driver(s) encontrado(s) e marcados. Clique em Iniciar Backup ou ajuste sua sele$([char]0x00E7)$([char]0x00E3)o."
            }
        })

    $startLoadDrivers1 = {
        $btnLoadDrivers1.Visible = $false
        $btnReloadDrivers1.Enabled = $false
        $btnStart1.Enabled = $false
        $chkList1.Items.Clear()
        $script:AllDrivers1 = @()
        $script:CheckedMap1 = @{}
        $lblCount1.Text = "Selecionados: 0"
        $lblLoading1.Visible = $true
        $lblLoading1.BringToFront()
        $progFill1.Width = 40
        $txtOut1.Text = "Carregando drivers do sistema... Aguarde..."

        $rs = [runspacefactory]::CreateRunspace()
        $rs.Open()
        $ps = [powershell]::Create()
        $ps.Runspace = $rs
        $fnResolve = ${function:Resolve-DriverCategory}.ToString()
        $fnGetDrv = ${function:Get-ThirdPartyDrivers}.ToString()
        [void]$ps.AddScript("function Resolve-DriverCategory { $fnResolve }`nfunction Get-ThirdPartyDrivers { $fnGetDrv }`nGet-ThirdPartyDrivers")
        $script:BgPS = $ps
        $script:BgAsync = $ps.BeginInvoke()
        $loadTimer.Start()
    }

    $btnLoadDrivers1.Add_Click($startLoadDrivers1)
    $btnReloadDrivers1.Add_Click($startLoadDrivers1)

    $form.Add_Shown({
            $form.TopMost = $true
            $form.Activate()
            $form.TopMost = $false
            $form.ActiveControl = $null

            $btnStart1.Enabled = $false
            $txtOut1.Text = "Clique em 'Carregar Lista de Drivers' ou acesse a aba Restaurar Drivers."

            if ($script:CurrentTabIndex -eq 6 -and $script:HwLoading6) {
                $script:HwNoticeOpen6 = $true
                try {
                    $null = Show-ThemedMessageBox `
                        -Message "O sistema vai carregar as informa$([char]0x00E7)$([char]0x00F5)es de hardware e sensores.`n`nIsso pode levar alguns segundos." `
                        -Title "Diagn$([char]0x00F3)stico de Hardware" `
                        -Buttons "OK" `
                        -Icon "Information" `
                        -Owner $form `
                        -IsDark $isDark
                }
                finally {
                    $script:HwNoticeOpen6 = $false
                }
            }
        })
    $form.Add_FormClosing({
            param($s, $e)
            if ($script:RestartGui) { return }

            $errLogPath = Join-Path $env:TEMP "CLI-Master-Win-error.log"
            try {
                if (Test-Path -LiteralPath $errLogPath) {
                    $fi = Get-Item -LiteralPath $errLogPath -ErrorAction SilentlyContinue
                    if ($fi -and $fi.Length -gt 0) {
                        $curSig = "$($fi.Length)|$($fi.LastWriteTimeUtc.Ticks)"
                        if ($curSig -ne $script:ErrorLogSeenSig) {
                            $logChoice = Show-ErrorLogPromptModal -LogPath $errLogPath -Owner $form -IsDark $isDark
                            if ($logChoice -eq [System.Windows.Forms.DialogResult]::Yes) {
                                $script:ErrorLogSeenSig = $curSig
                                try { Start-Process -FilePath "notepad.exe" -ArgumentList "`"$errLogPath`"" } catch {}
                                $e.Cancel = $true
                                return
                            }
                            elseif ($logChoice -eq [System.Windows.Forms.DialogResult]::No) {
                                $script:ErrorLogSeenSig = $curSig
                            }
                            else {
                                $e.Cancel = $true
                                return
                            }
                        }
                    }
                }
            }
            catch {}

            if ($script:ActiveWuOrigState) {
                try { Restore-WindowsUpdateState -OrigState $script:ActiveWuOrigState } catch {}
                $script:ActiveWuOrigState = $null
            }
            try {
                $batHtmlTmp = Join-Path $env:TEMP "CLI-Master-BatteryReport.html"
                if (Test-Path -LiteralPath $batHtmlTmp) { Remove-Item -LiteralPath $batHtmlTmp -Force -ErrorAction SilentlyContinue }
                if (Test-Path -LiteralPath $errLogPath) { Remove-Item -LiteralPath $errLogPath -Force -ErrorAction SilentlyContinue }
            }
            catch {}
            $closeBox = New-Object System.Windows.Forms.Form
            $closeBox.Text = "$($script:ToolName)"
            $closeBox.Size = New-Object System.Drawing.Size(410, 115)
            $closeBox.FormBorderStyle = "FixedDialog"
            $closeBox.ControlBox = $false
            $closeBox.StartPosition = "Manual"
            $closeBox.Location = New-Object System.Drawing.Point(($form.Location.X + [int](($form.Width - 410) / 2)), ($form.Location.Y + [int](($form.Height - 115) / 2)))
            $closeBox.BackColor = $bgCard
            $closeBox.TopMost = $true
            $closeBox.Add_HandleCreated({ if ($isDark) { try { $val = 1; [Win32Helper]::DwmSetWindowAttribute($closeBox.Handle, [Win32Helper]::DWMWA_USE_IMMERSIVE_DARK_MODE, [ref]$val, 4) | Out-Null } catch {} } })
            $closeBox.Add_Paint({ param($s, $e); $pen = New-Object System.Drawing.Pen($accent, 2); $e.Graphics.DrawRectangle($pen, 1, 1, ($s.ClientSize.Width - 3), ($s.ClientSize.Height - 3)); $pen.Dispose() })
            $lblClose = New-Object System.Windows.Forms.Label
            $lblClose.Text = "Encerrando sensores e limpando arquivos tempor$([char]0x00E1)rios..."
            $lblClose.Font = $fontSec; $lblClose.ForeColor = $fgText; $lblClose.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
            $lblClose.Location = New-Object System.Drawing.Point(15, 22); $lblClose.Size = New-Object System.Drawing.Size(375, 36)
            $closeBox.Controls.Add($lblClose)
            $closeBox.Show($form)
            [System.Windows.Forms.Application]::DoEvents()
            Start-Sleep -Milliseconds 1500
            try { $closeBox.Close(); $closeBox.Dispose() } catch {}
        })

    $form.Add_FormClosed({
            try { if ($sensorTimer6) { $sensorTimer6.Stop() } } catch {}
            try { if ($script:StressHandle6) { Stop-CpuStressWorkers -StressHandle $script:StressHandle6 } } catch {}
            if (-not $script:RestartGui) {
                try {
                    if ($script:SensorEngine6 -and $script:SensorEngine6.Computer) { $script:SensorEngine6.Computer.Close() }
                    $script:SensorEngine6 = $null
                } catch {}
            }
            try { if ($script:GuiToolTip) { $script:GuiToolTip.Dispose(); $script:GuiToolTip = $null } } catch {}
            if (-not $script:RestartGui) { [System.Environment]::Exit(0) }
        })
    [void]$form.ShowDialog()
}

try {
    do {
        $script:RestartGui = $false
        Show-CliMasterGUI
    } while ($script:RestartGui)
}
catch {
    try {
        $cPtr = [Win32Helper]::GetConsoleWindow()
        if ($cPtr -ne [IntPtr]::Zero) { [Win32Helper]::ShowWindow($cPtr, [Win32Helper]::SW_SHOW) | Out-Null }
    }
    catch {}
    $errMsg = "[ERRO CR$([char]0x00CD)TICO] $($_.Exception.Message)`r`n$($_.ScriptStackTrace)"
    try { $errMsg | Out-File -FilePath "$env:TEMP\CLI-Master-Win-error.log" -Encoding UTF8 -Force } catch {}
    Write-Host ""
    Write-Host $errMsg -ForegroundColor Red
    Write-Host "Log de erro salvo em: $env:TEMP\CLI-Master-Win-error.log" -ForegroundColor Yellow
    Write-Host ""
    Read-Host "Pressione ENTER para fechar"
}
