<#
    1-setup-windows.ps1
    ---------------------------------------------------------------------
    One-time setup, Windows side.

    What it does:
      1. Turns OFF Windows "Fast Startup" (required - otherwise the other
         system sees a half-written disk and can damage files).
      2. Shrinks C: by 30 GB (adjustable with -SizeGB) and creates a new
         exFAT partition labelled "Shared", mounted as S: (or the next
         free letter).
      3. Creates friendly folders in it and copies this toolkit into
         <drive>:\setup\ so CachyOS can run part 2.

    Run it by double-clicking 1-Setup-Windows.cmd

    Options:
      -SizeGB 30          how much space to take from C:
      -DryRun             print the plan, change nothing
      -KeepHibernate      leave hibernation alone (Fast Startup still goes off)
      -ExistingRoot X:\   skip the disk part and only refresh folders,
                          shortcuts and the setup files on a drive that
                          already exists (no administrator rights needed)

    Administrator rights are only requested when a partition has to be
    created - the folder/shortcut half runs fine without them.
#>

[CmdletBinding()]
param(
    [int]$SizeGB = 30,
    [string]$Label = 'Shared',
    [switch]$DryRun,
    [switch]$KeepHibernate,
    [switch]$Yes,
    [string]$ExistingRoot
)

$ErrorActionPreference = 'Stop'

function Write-Step($m) { Write-Host "`n== $m" -ForegroundColor Cyan }
function Write-Ok($m)   { Write-Host "   $m" -ForegroundColor Green }
function Write-Note($m) { Write-Host "   $m" -ForegroundColor Yellow }
function Stop-Here($m)  { Write-Host "`nSTOPPED: $m" -ForegroundColor Red; exit 1 }

$LogPath = Join-Path $PSScriptRoot 'setup-windows.log'

if ($SizeGB -lt 8) { Stop-Here 'SizeGB must be at least 8 GB.' }

# ------------------------------------------------- which drive are we using?
$root     = $null
$letter   = $null
$existing = $null

if ($ExistingRoot) {
    if (-not (Test-Path -LiteralPath $ExistingRoot)) { Stop-Here "The drive '$ExistingRoot' does not exist." }
    $root   = (Resolve-Path -LiteralPath $ExistingRoot).Path.TrimEnd('\') + '\'
    $letter = $root.Substring(0, 1).ToUpper()
}
else {
    $existing = Get-Volume -ErrorAction SilentlyContinue | Where-Object { $_.FileSystemLabel -eq $Label -and $_.DriveLetter }
    if ($existing) {
        $letter = [string]$existing.DriveLetter
        $root   = "${letter}:\"
    }
}

# ---------------------------------------------------------------- elevation
# Only the partition work needs it; the rest of the script does not.
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

if (-not $root -and -not $isAdmin -and -not $DryRun) {
    $exe = (Get-Process -Id $PID).Path
    $argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"' + $PSCommandPath + '"'),
                 '-SizeGB', $SizeGB, '-Label', ('"' + $Label + '"'))
    if ($KeepHibernate) { $argList += '-KeepHibernate' }
    if ($Yes)           { $argList += '-Yes' }

    Write-Host 'Windows needs administrator rights to create the partition.' -ForegroundColor Yellow
    Write-Host 'A Windows prompt will appear - click "Yes".'

    $child = $null
    try { $child = Start-Process -FilePath $exe -Verb RunAs -ArgumentList $argList -PassThru -ErrorAction Stop }
    catch { $child = $null }

    # Silence here would leave the user staring at a window that did nothing,
    # so say plainly when the elevated run never started.
    if (-not $child) {
        Write-Host ''
        Write-Host 'Administrator rights were refused - nothing was changed.' -ForegroundColor Red
        Write-Host 'Right-click 1-Setup-Windows.cmd and choose "Run as administrator".' -ForegroundColor Yellow
        exit 1
    }
    Start-Sleep -Seconds 3
    $alive    = [bool](Get-Process -Id $child.Id -ErrorAction SilentlyContinue)
    $logFresh = Test-Path -Path $LogPath -NewerThan (Get-Date).AddSeconds(-15)
    if (-not $alive -and -not $logFresh) {
        Write-Host ''
        Write-Host 'The administrator window did not open - the prompt was probably dismissed.' -ForegroundColor Red
        Write-Host 'Right-click 1-Setup-Windows.cmd and choose "Run as administrator".' -ForegroundColor Yellow
        exit 1
    }
    exit 0
}

# ------------------------------------------------------------------ logging
# Started here, not earlier: an unelevated run hands over to an elevated copy
# of itself, and two processes appending to one transcript collide.
if (-not $DryRun) {
    try { Start-Transcript -Path $LogPath -Append | Out-Null } catch { }
}

Write-Host ''
Write-Host '  Shared drive setup for Windows + CachyOS' -ForegroundColor White
Write-Host '  ----------------------------------------' -ForegroundColor DarkGray

if ($ExistingRoot) {
    Write-Step "Using the existing drive $root"
}
elseif ($existing) {
    Write-Step "A shared drive already exists: $root ($($existing.FileSystem), $([math]::Round($existing.Size/1GB,1)) GB)"
    Write-Note 'Skipping the disk part - only refreshing folders and the setup files.'
}

# ----------------------------------------------------- create the partition
if (-not $root) {
    $sysPart = Get-Partition -DriveLetter C
    $diskNum = $sysPart.DiskNumber
    $disk    = Get-Disk -Number $diskNum

    $supported = $null
    try { $supported = Get-PartitionSupportedSize -DiskNumber $diskNum -PartitionNumber $sysPart.PartitionNumber } catch { }

    $currentGB = [math]::Round($sysPart.Size / 1GB, 1)
    if ($supported) {
        $maxShrink = [math]::Floor(($sysPart.Size - $supported.SizeMin) / 1GB)
        $estimate  = $false
    }
    else {
        # No admin (dry run) - estimate from free space; the real run re-checks.
        $freeGB    = (Get-Volume -DriveLetter C).SizeRemaining / 1GB
        $maxShrink = [math]::Floor($freeGB) - 2
        $estimate  = $true
    }

    if ($maxShrink -lt 8) {
        Stop-Here @"
Windows will only give up $maxShrink GB right now, which is too little.
Fix: open an admin Command Prompt and run     defrag C: /X
then run this script again. (A reboot first also helps.)
"@
    }

    # Clamp BEFORE showing the plan, so the numbers on screen are the numbers
    # that will be used.
    if ($SizeGB -gt $maxShrink) {
        Write-Host ''
        Write-Note "Only $maxShrink GB can be freed - using $maxShrink GB instead of $SizeGB GB."
        $SizeGB = $maxShrink
    }

    Write-Step 'The plan'
    Write-Host ("   Disk            : {0}" -f $disk.FriendlyName)
    Write-Host ("   C: size now     : {0} GB" -f $currentGB)
    Write-Host ("   Room to shrink  : up to {0} GB{1}" -f $maxShrink, $(if ($estimate) { ' (estimate)' } else { '' }))
    Write-Host ("   New shared drive: {0} GB, exFAT, label '{1}'" -f $SizeGB, $Label)
    Write-Host  '   Fast Startup    : turned off'
    if (-not $KeepHibernate) { Write-Host '   Hibernation     : turned off (recommended for dual boot)' }

    if ($disk.PartitionStyle -ne 'GPT') {
        Write-Note "This disk is $($disk.PartitionStyle), not GPT. Creating the partition may fail - your data is not at risk either way."
    }

    if (-not $Yes -and -not $DryRun) {
        Write-Host ''
        Write-Host '   Your files are not deleted by shrinking, but changing' -ForegroundColor Yellow
        Write-Host '   partitions is never risk-free. Close other programs.' -ForegroundColor Yellow
        $answer = Read-Host '   Type  yes  to continue'
        if ($answer -notmatch '^yes$') { Write-Host 'Cancelled - nothing was changed.'; exit 0 }
    }

    if ($DryRun) {
        Write-Step 'Dry run - stopping before any change'
        exit 0
    }

    # --------------------------------------------------- 1. fast startup off
    Write-Step 'Turning off Fast Startup'
    $powerKey = 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power'
    Set-ItemProperty -Path $powerKey -Name HiberbootEnabled -Value 0 -Type DWord
    Write-Ok 'Fast Startup is now off.'

    if (-not $KeepHibernate) {
        Write-Step 'Turning off hibernation'
        & powercfg.exe /h off 2>$null
        Write-Ok 'Hibernation is off (this also frees the hiberfil.sys space).'
    }

    # --------------------------------------------------- 2. shrink + create
    Write-Step "Shrinking C: by $SizeGB GB"
    $newSize = $sysPart.Size - ($SizeGB * 1GB)
    try {
        Resize-Partition -DiskNumber $diskNum -PartitionNumber $sysPart.PartitionNumber -Size $newSize
        Write-Ok ("C: is now {0} GB." -f [math]::Round((Get-Partition -DriveLetter C).Size / 1GB, 1))
    }
    catch {
        Stop-Here @"
Windows could not shrink C: - usually because a file cannot be moved.
Nothing was damaged. Try this, then run the script again:
     defrag C: /X
     (or reboot and run the script again)
Details: $($_.Exception.Message)
"@
    }

    Write-Step 'Creating the shared partition'
    $usedLetters = @()
    $usedLetters += (Get-Volume -ErrorAction SilentlyContinue | Where-Object { $_.DriveLetter } | ForEach-Object { [string]$_.DriveLetter })
    $usedLetters += (Get-Partition -ErrorAction SilentlyContinue | Where-Object { $_.DriveLetter } | ForEach-Object { [string]$_.DriveLetter })

    $candidates = @('S','T','U','V','W','X','Y','Z') | Where-Object { $usedLetters -notcontains $_ }
    if (-not $candidates) { Stop-Here 'No free drive letter available (S-Z all in use).' }
    $letter = [string]$candidates[0]

    New-Partition -DiskNumber $diskNum -UseMaximumSize -DriveLetter $letter | Out-Null
    Start-Sleep -Seconds 2
    Format-Volume -DriveLetter $letter -FileSystem exFAT -NewFileSystemLabel $Label -Confirm:$false | Out-Null
    Start-Sleep -Seconds 2

    $vol = Get-Volume -DriveLetter $letter -ErrorAction SilentlyContinue
    if (-not $vol) { Stop-Here 'The partition was created but Windows did not give it a drive letter. Open Disk Management and assign one.' }
    $root = "${letter}:\"
    Write-Ok ("$root is ready - {0} GB, {1}, label '{2}'." -f [math]::Round($vol.Size/1GB,1), $vol.FileSystem, $vol.FileSystemLabel)
}

if ($DryRun) { Write-Step 'Dry run - stopping before any change'; exit 0 }

# --------------------------------------------------------------- 3. folders
Write-Step 'Creating folders'
foreach ($f in @('Documents', 'Media', 'Projects')) {
    $p = Join-Path $root $f
    if (-not (Test-Path -LiteralPath $p)) { New-Item -ItemType Directory -Path $p | Out-Null }
}
Write-Ok 'Documents, Media, Projects'

# ------------------------------------------------ 4. shortcut + quick access
Write-Step 'Adding shortcuts'
try {
    $desktop = [Environment]::GetFolderPath('Desktop')
    $lnk = Join-Path $desktop 'Shared (Windows + Linux).lnk'
    $ws = New-Object -ComObject WScript.Shell
    $sc = $ws.CreateShortcut($lnk)
    $sc.TargetPath = $root
    $sc.IconLocation = "$env:SystemRoot\System32\imageres.dll,3"
    $sc.Save()
    Write-Ok 'Desktop shortcut'
}
catch { Write-Note "Could not create the desktop shortcut: $($_.Exception.Message)" }

try {
    $shellApp = New-Object -ComObject Shell.Application
    $shellApp.Namespace(0).ParseName($root).InvokeVerb('pintohome')
    Write-Ok 'Pinned to File Explorer Quick access'
}
catch { Write-Note 'Could not pin to Quick access (you can drag the drive there yourself).' }

# ------------------------------------------------------ 5. stage part two
Write-Step 'Copying the Linux setup file onto the shared drive'
$stage = Join-Path $root 'setup'
New-Item -ItemType Directory -Force -Path $stage | Out-Null
Get-ChildItem -Path $PSScriptRoot -File | Where-Object { $_.Extension -in @('.sh', '.md', '.ps1', '.cmd') } |
    ForEach-Object { Copy-Item $_.FullName -Destination $stage -Force }

# Linux scripts must be pure LF, and batch files need CRLF - fix them here so
# the copy on the shared drive is always runnable.
try {
    $utf8 = New-Object System.Text.UTF8Encoding $false
    Get-ChildItem -Path $stage -Filter *.sh | ForEach-Object {
        $txt = [System.IO.File]::ReadAllText($_.FullName) -replace "`r`n", "`n"
        [System.IO.File]::WriteAllText($_.FullName, $txt, $utf8)
    }
    Get-ChildItem -Path $stage -Filter *.cmd | ForEach-Object {
        $txt = ([System.IO.File]::ReadAllText($_.FullName) -replace "`r`n", "`n") -replace "`n", "`r`n"
        [System.IO.File]::WriteAllText($_.FullName, $txt, $utf8)
    }
}
catch { Write-Note "Could not normalise line endings: $($_.Exception.Message)" }

Write-Ok "Copied to ${stage}\"

$startHere = @"
SHARED DRIVE - START HERE
=========================

Windows side: this drive is ready. Put files you want on both systems here.
Linux side  : still needs ONE step - see below (takes ~1 minute).

In CachyOS, open a terminal and paste these three lines:

    sudo mkdir -p /mnt/shared
    sudo mount /dev/disk/by-label/$Label /mnt/shared
    cp /mnt/shared/setup/2-setup-cachyos.sh /tmp/ && sudo bash /tmp/2-setup-cachyos.sh

After that the drive appears automatically on both systems, every boot,
as ${letter}: on Windows and as ~/Shared in your Linux home folder.
"@
Set-Content -Path (Join-Path $root 'START HERE.txt') -Value $startHere -Encoding UTF8

# ------------------------------------------------------------------ summary
Write-Step 'Done on the Windows side'
Write-Host ("   New drive        : {0}  (label '{1}')" -f $root, $Label)
Write-Host  '   Next step        : restart Windows, then boot CachyOS'
Write-Host  "   In CachyOS run   : see 'START HERE.txt' on the ${letter}: drive"
Write-Host ''
Write-Host '   Reminder: always shut Windows down completely - never "Hibernate"' -ForegroundColor Yellow
Write-Host '   or "Sleep" - before starting CachyOS.' -ForegroundColor Yellow
Write-Host ''

if (-not $DryRun) { try { Stop-Transcript | Out-Null } catch { } }
