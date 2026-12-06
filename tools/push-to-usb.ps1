# push-to-usb.ps1
# 把安装文件从电脑推送到「插在路由器上」的 U 盘
#
# 路由器的 dropbear 通常没有 sftp-server / scp，所以这里统一用
# `ssh ... "cat > 目标文件"` 的方式传文件，最稳。
#
# 用法（Windows PowerShell 7）：
#   .\tools\push-to-usb.ps1 -RouterIp 192.168.31.1 -Password '<root密码>'
#
# 可选参数：
#   -HostKey   PuTTY 主机指纹（首次连接可先手动 plink 接受）
#   -FilesDir  文件所在目录（默认仓库根目录）
#   -Files     要传的文件（默认 install.sh、app/WOL-2.0.apk、AI-GUIDE.md）
#   -UsbPath   手动指定挂载点（默认自动探测 /mnt/usb-*）
#
# 依赖：PuTTY 的 plink（推荐），或 Windows 自带 OpenSSH 的 ssh

param(
    [string]$RouterIp = '192.168.31.1',
    [string]$User = 'root',
    [string]$Password = '',
    [int]$SshPort = 22,
    [string]$HostKey = '',
    [string]$FilesDir = (Split-Path $PSScriptRoot -Parent),
    [string[]]$Files = @('install.sh', 'app/WOL-2.0.apk', 'AI-GUIDE.md'),
    [string]$UsbPath = ''
)

$ErrorActionPreference = 'Stop'

function Find-Tool([string]$name) {
    $cmd = Get-Command $name -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    foreach ($p in @(
        "C:\Program Files\PuTTY\$name.exe",
        "C:\Program Files (x86)\PuTTY\$name.exe",
        "$env:LOCALAPPDATA\Programs\PuTTY\$name.exe"
    )) { if (Test-Path $p) { return $p } }
    return $null
}

function Invoke-Remote([string]$command) {
    if ($script:plink) {
        return (& $script:plink @($script:baseArgs + $command) 2>&1) -join "`n"
    }
    return (& $script:ssh @($script:baseArgs + $command) 2>&1) -join "`n"
}

function Send-File([string]$local, [string]$remote) {
    $exe = if ($script:plink) { $script:plink } else { $script:ssh }
    $psi = [System.Diagnostics.ProcessStartInfo]::new()
    $psi.FileName = $exe
    $psi.UseShellExecute = $false
    $psi.RedirectStandardInput = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true
    foreach ($a in $script:baseArgs) { $psi.ArgumentList.Add($a) }
    $psi.ArgumentList.Add("cat > '$remote'")
    $p = [System.Diagnostics.Process]::Start($psi)
    $fs = [IO.File]::OpenRead($local)
    try { $fs.CopyTo($p.StandardInput.BaseStream) } finally { $fs.Close() }
    $p.StandardInput.Close()
    $p.WaitForExit()
    return $p.ExitCode
}

if (-not $Password) {
    $sec = Read-Host "路由器的 root 密码" -AsSecureString
    $Password = [Runtime.InteropServices.Marshal]::PtrToStringAuto(
        [Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec))
}

$plink = Find-Tool 'plink'
$ssh   = Find-Tool 'ssh'
if (-not $plink -and -not $ssh) {
    throw "找不到 plink 或 ssh，请安装 PuTTY 或启用 Windows OpenSSH 客户端"
}

$hkArgs = @()
if ($HostKey) { $hkArgs = @('-hostkey', $HostKey) }

if ($plink) {
    $baseArgs = @('-ssh', '-l', $User, '-pw', $Password, '-P', "$SshPort", '-batch') + $hkArgs + @($RouterIp)
} else {
    $baseArgs = @('-p', "$SshPort", "$User@$RouterIp")
}

Write-Host "==> 检查 SSH 连接"
$probe = Invoke-Remote "echo ok"
if ($probe -notmatch 'ok') {
    Write-Host "提示：首次连接需要信任路由器指纹。" -ForegroundColor Yellow
    Write-Host "  1) 先手动执行一次：plink root@$RouterIp（输入 y 接受）" -ForegroundColor Yellow
    Write-Host "  2) 或者加参数 -HostKey SHA256:..." -ForegroundColor Yellow
    Write-Host "原始输出：$probe"
    throw "SSH 连接失败"
}

Write-Host "==> 探测 U 盘挂载点"
if (-not $UsbPath) {
    $UsbPath = (Invoke-Remote "ls -d /mnt/usb-* 2>/dev/null | head -1").Trim()
}
if (-not $UsbPath) {
    throw "没找到 /mnt/usb-*，请确认 U 盘已插在路由器上并已挂载"
}
Write-Host "    挂载点: $UsbPath"

Write-Host "==> 上传文件"
$uploaded = 0
foreach ($f in $Files) {
    $local = Join-Path $FilesDir $f
    if (-not (Test-Path $local)) {
        Write-Warning "跳过（不存在）: $local"
        continue
    }
    $remoteName = Split-Path $f -Leaf
    if ($f -eq 'install.sh') { $remoteName = 'wol_install.sh' }
    $remote = "$UsbPath/$remoteName"
    Write-Host "    $f -> $remote"
    $rc = Send-File $local $remote
    if ($rc -ne 0) { throw "上传失败: $f (exit $rc)" }
    $uploaded++
}

Write-Host "==> 校验"
Write-Host (Invoke-Remote "ls -la $UsbPath/wol_install.sh $UsbPath/WOL-2.0.apk $UsbPath/AI-GUIDE.md 2>/dev/null")

Write-Host ""
Write-Host "完成，共上传 $uploaded 个文件。SSH 登录路由器后执行：" -ForegroundColor Green
Write-Host "  sh $UsbPath/wol_install.sh"
