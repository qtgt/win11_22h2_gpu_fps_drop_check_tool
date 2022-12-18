[CmdletBinding()]
param(
    [switch]$BlockWuDriver,
    [switch]$UnblockWuDriver
)

$ErrorActionPreference = 'Stop'
$wuPolicyKey = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate'

function Test-Admin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    $p = New-Object Security.Principal.WindowsPrincipal($id)
    return $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Get-RegValue {
    param([string]$Path, [string]$Name)
    try {
        $item = Get-ItemProperty -Path $Path -Name $Name -ErrorAction Stop
        return $item.$Name
    } catch {
        return $null
    }
}

function Get-NvidiaVersion {
    # 比如 31.0.15.2698 这种，取数字后五位 52698 就是 526.98
    param([string]$DriverVersion)
    $digits = ($DriverVersion -replace '[^0-9]', '')
    if ($digits.Length -lt 5) {
        return $null
    }
    $tail = $digits.Substring($digits.Length - 5)
    $major = [int]$tail.Substring(0, 3)
    $minor = [int]$tail.Substring(3, 2)
    return [version]("$major.$minor")
}

function Get-GfeVersion {
    $paths = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
    )
    try {
        $apps = @(Get-ItemProperty -Path $paths -ErrorAction SilentlyContinue | Where-Object { $_.DisplayName -like 'NVIDIA GeForce Experience*' })
        foreach ($app in $apps) {
            if ($app.DisplayVersion) {
                $v = $null
                if ([version]::TryParse([string]$app.DisplayVersion, [ref]$v)) {
                    return $v
                }
            }
        }
    } catch {
        return $null
    }
    return $null
}

if ($BlockWuDriver -or $UnblockWuDriver) {
    if (-not (Test-Admin)) {
        Write-Host '改这个需要管理员权限，请右键开始菜单打开“终端(管理员)”再运行。'
        exit 2
    }
    if ($BlockWuDriver) {
        if (-not (Test-Path -LiteralPath $wuPolicyKey)) {
            New-Item -Path $wuPolicyKey -Force | Out-Null
        }
        New-ItemProperty -Path $wuPolicyKey -Name 'ExcludeWUDriversInQualityUpdate' -PropertyType DWord -Value 1 -Force | Out-Null
        Write-Host '已经设置好：以后 Windows 更新不会再顺带更新显卡驱动。'
        Write-Host '以后想恢复，运行：powershell -ExecutionPolicy Bypass -File .\check-gpu.ps1 -UnblockWuDriver'
    } else {
        $cur = Get-RegValue -Path $wuPolicyKey -Name 'ExcludeWUDriversInQualityUpdate'
        if ($null -eq $cur) {
            Write-Host '本来就没有设置，Windows 更新会照常更新驱动。'
        } else {
            Remove-ItemProperty -Path $wuPolicyKey -Name 'ExcludeWUDriversInQualityUpdate' -ErrorAction SilentlyContinue
            Write-Host '已经删掉 ExcludeWUDriversInQualityUpdate，Windows 更新又会自动更新驱动了。'
        }
    }
    exit 0
}

$build = [Environment]::OSVersion.Version.Build
$os = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction SilentlyContinue
Write-Host ''
Write-Host 'Win11 22H2 游戏掉帧 / 显卡驱动检查' -ForegroundColor Cyan
if ($null -ne $os) {
    Write-Host ('系统：' + $os.Caption + '，版本 ' + $os.Version)
}
$cv = Get-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction SilentlyContinue
$display = ''
$ubr = ''
if ($null -ne $cv) {
    if ($null -ne $cv.PSObject.Properties['DisplayVersion']) { $display = [string]$cv.DisplayVersion }
    if ($null -ne $cv.PSObject.Properties['UBR']) { $ubr = [string]$cv.UBR }
}
Write-Host ('build：' + $build + '.' + $ubr + ' ' + $display)
if ($build -ge 22621) {
    Write-Host '这是 Windows 11 22H2 或更新的版本。'
} else {
    Write-Host '这不是 22H2（build 22621），下面的判断可能用不上。'
}

$gpus = @()
try {
    $gpus = @(Get-CimInstance -ClassName Win32_VideoController -ErrorAction Stop | Where-Object { $_.Name -match 'NVIDIA|GeForce|AMD|Radeon|Intel' })
} catch {
    $gpus = @()
}
Write-Host ''
Write-Host '显卡和驱动：'
if ($gpus.Count -eq 0) {
    Write-Host '  没读到显卡信息。'
}
$nvVersion = $null
$intelVersions = @()
foreach ($g in $gpus) {
    $dateText = ''
    if ($g.DriverDate) { $dateText = ([datetime]$g.DriverDate).ToString('yyyy-MM-dd') }
    Write-Host ('  ' + $g.Name + '  驱动 ' + $g.DriverVersion + '  ' + $dateText)
    if ($g.Name -match 'NVIDIA|GeForce') {
        $nv = Get-NvidiaVersion -DriverVersion ([string]$g.DriverVersion)
        if ($null -ne $nv) {
            $nvVersion = $nv
            Write-Host ('    对应 NVIDIA 驱动版本号大概是 ' + $nv.ToString())
        }
    }
    if ($g.Name -match 'Intel') {
        $v = $null
        if ([version]::TryParse(([string]$g.DriverVersion).Trim(), [ref]$v)) {
            $intelVersions += $v
        }
    }
}

$gfe = Get-GfeVersion
if ($null -eq $gfe) {
    Write-Host 'GeForce Experience：没装或者没读到版本'
} else {
    Write-Host ('GeForce Experience 版本：' + $gfe.ToString())
}

$kbs = @{}
try {
    foreach ($h in @(Get-CimInstance -ClassName Win32_QuickFixEngineering -ErrorAction Stop)) {
        if ($h.HotFixID) { $kbs[[string]$h.HotFixID] = $true }
    }
} catch {
    Write-Host '读取更新记录失败。'
}
$hasKb5019980 = $kbs.ContainsKey('KB5019980')
$hasKb5020044 = $kbs.ContainsKey('KB5020044')
$hasKb5021255 = $kbs.ContainsKey('KB5021255')
Write-Host ''
Write-Host ('KB5019980（2022-11 累积更新）：' + $(if ($hasKb5019980) { '已装' } else { '没装或读不到' }))
Write-Host ('KB5020044（2022-11 预览更新）：' + $(if ($hasKb5020044) { '已装' } else { '没装或读不到' }))
Write-Host ('KB5021255（2022-12 累积更新）：' + $(if ($hasKb5021255) { '已装' } else { '没装或读不到' }))

$vbs = Get-RegValue -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard' -Name 'EnableVirtualizationBasedSecurity'
$hvci = Get-RegValue -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity' -Name 'Enabled'
$hags = Get-RegValue -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' -Name 'HwSchMode'
$excludeDrv = Get-RegValue -Path $wuPolicyKey -Name 'ExcludeWUDriversInQualityUpdate'
Write-Host ''
Write-Host ('VBS（基于虚拟化的安全）：' + $(if ($vbs -eq 1) { '开着' } else { '关着或没读到' }))
Write-Host ('内核隔离 HVCI：' + $(if ($hvci -eq 1) { '开着' } else { '关着或没读到' }))
if ($hags -eq 2) {
    Write-Host '硬件加速 GPU 计划：开着'
} elseif ($hags -eq 1) {
    Write-Host '硬件加速 GPU 计划：关着'
} else {
    Write-Host '硬件加速 GPU 计划：没读到'
}
Write-Host ('Windows 更新附带更新驱动：' + $(if ($excludeDrv -eq 1) { '已禁止（ExcludeWUDriversInQualityUpdate=1）' } else { '允许（默认）' }))

Write-Host ''
Write-Host '检查结果：'
$found = 0

if ($null -ne $nvVersion) {
    if ($nvVersion -lt [version]'517.48') {
        $found++
        Write-Host ('  [!] NVIDIA 驱动 ' + $nvVersion.ToString() + ' 比 517.48 旧。22H2 刚发布时 NVIDIA 承认部分游戏会掉帧，517.48 之后的驱动才修，建议去官网更新。') -ForegroundColor Yellow
    }
    if ($nvVersion -eq [version]'526.47' -or $nvVersion -eq [version]'526.98') {
        $found++
        Write-Host ('  [!] 你现在是 ' + $nvVersion.ToString() + '，当时论坛里不少人反馈这个版本 Premiere 导入 iPhone 视频失败、AE 里 mp4 发绿、Afterburner 设置存不住。剪视频的话建议换 Studio 驱动，或者先退回 522.25。') -ForegroundColor Yellow
    }
}
if ($null -ne $gfe -and $gfe -lt [version]'3.26') {
    $found++
    Write-Host ('  [!] GeForce Experience 是 ' + $gfe.ToString() + '，22H2 那会儿 NVIDIA 推荐更到 3.26，说是能解决一部分性能问题。') -ForegroundColor Yellow
}

$intelLow = [version]'26.20.100.7463'
$intelHigh = [version]'30.0.101.1190'
foreach ($iv in $intelVersions) {
    if ($iv -ge $intelLow -and $iv -le $intelHigh -and $hasKb5019980) {
        $found++
        Write-Host ('  [!] Intel 显卡驱动 ' + $iv.ToString() + ' 在 26.20.100.7463 到 30.0.101.1190 之间，又装了 KB5019980，DirectX 程序会间歇性弹 apphelp.dll 错误，Photoshop、Office 也会中招。装一个比 30.0.101.1190 新的 Intel 驱动就行。') -ForegroundColor Yellow
    }
}

if ($build -ge 22621 -and -not $hasKb5020044 -and -not $hasKb5021255) {
    $found++
    Write-Host '  [!] 没装 KB5020044 或 KB5021255。22H2 刚出来时部分游戏帧数偏低的问题，微软是在这两个更新里修掉的，建议把系统更新到最新。' -ForegroundColor Yellow
}

if ($found -eq 0) {
    Write-Host '  [OK] 按 2022 年 12 月的规则没发现明显问题。'
}

Write-Host ''
Write-Host '还有两个可以自己试的开关（不是所有人都有用）：'
Write-Host '  1. 设置 -> 系统 -> 屏幕 -> 显示卡 -> 更改默认图形设置，把“硬件加速 GPU 计划”开关切一下再测游戏。'
Write-Host '  2. 笔记本的话，驱动优先用笔记本厂商官网给的版本，别直接用 NVIDIA 官网最新的。'
Write-Host ''
Write-Host '如果回滚了驱动，Windows 更新过两天又给装回去了，可以运行（管理员）：'
Write-Host '  powershell -ExecutionPolicy Bypass -File .\check-gpu.ps1 -BlockWuDriver'
Write-Host '想恢复自动更新驱动：'
Write-Host '  powershell -ExecutionPolicy Bypass -File .\check-gpu.ps1 -UnblockWuDriver'
