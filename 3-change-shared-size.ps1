<#
    3-change-shared-size.ps1
    ---------------------------------------------------------------------
    Change the size of the "Shared" drive after it already exists.

    Why it works this way: an exFAT partition cannot be resized in place by
    Windows, and the shared partition sits between C: and the recovery
    partition, so Windows cannot simply grow it into space that C: gives up.
    So the tool does the honest version, unattended:

        copy everything off  ->  delete the partition  ->  give the space to
        C:  ->  create it again at the new size  ->  copy everything back
        ->  verify the file count and byte count at both ends

    Your files exist in two places while it works, and nothing is deleted
    until the copy has been verified.

    Run it by double-clicking  3-Change-Shared-Size.cmd
#>

[CmdletBinding()]
param(
    [int]$SizeGB = 0,          # 0 = ask with a menu
    [string]$Label = 'Shared',
    [switch]$Yes,              # skip the confirmation prompt
    [switch]$DryRun            # show the plan, change nothing
)

$ErrorActionPreference = 'Stop'

function Write-Step($m) { Write-Host "`n== $m" -ForegroundColor Cyan }
function Write-Ok($m)   { Write-Host "   $m" -ForegroundColor Green }
function Write-Note($m) { Write-Host "   $m" -ForegroundColor Yellow }
function Stop-Here($m)  { Write-Host "`nSTOPPED: $m" -ForegroundColor Red; exit 1 }

$LogPath = Join-Path $PSScriptRoot 'resize-shared.log'

# ---------------------------------------------------------------- elevation
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

if (-not $isAdmin -and -not $DryRun) {
    $exe = (Get-Process -Id $PID).Path
    $argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"' + $PSCommandPath + '"'))
    if ($SizeGB -gt 0) { $argList += @('-SizeGB', $SizeGB) }
    if ($Yes)          { $argList += '-Yes' }
    Write-Host 'Windows needs administrator rights to resize a partition.' -ForegroundColor Yellow
    Write-Host 'A Windows prompt will appear - click "Yes".'
    $child = $null
    try { $child = Start-Process -FilePath $exe -Verb RunAs -ArgumentList $argList -PassThru -ErrorAction Stop } catch { $child = $null }
    if (-not $child) {
        Write-Host ''
        Write-Host 'Administrator rights were refused - nothing was changed.' -ForegroundColor Red
        Write-Host 'Right-click 3-Change-Shared-Size.cmd and choose "Run as administrator".' -ForegroundColor Yellow
        exit 1
    }
    Start-Sleep -Seconds 3
    if (-not (Get-Process -Id $child.Id -ErrorAction SilentlyContinue) -and -not (Test-Path -Path $LogPath -NewerThan (Get-Date).AddSeconds(-15))) {
        Write-Host ''
        Write-Host 'The administrator window did not open - the prompt was probably dismissed.' -ForegroundColor Red
        Write-Host 'Right-click 3-Change-Shared-Size.cmd and choose "Run as administrator".' -ForegroundColor Yellow
        exit 1
    }
    exit 0
}

if (-not $DryRun) { try { Start-Transcript -Path $LogPath -Append | Out-Null } catch { } }

Write-Host ''
Write-Host '  Change the size of the Shared drive' -ForegroundColor White
Write-Host '  -----------------------------------' -ForegroundColor DarkGray

# ------------------------------------------------------------- where are we
$vol = Get-Volume -ErrorAction SilentlyContinue | Where-Object { $_.FileSystemLabel -eq $Label -and $_.DriveLetter }
if (-not $vol) {
    Stop-Here @"
There is no drive labelled "$Label" on this PC yet.

This tool changes the size of an existing Shared drive; it does not create
the first one. Run 1-Setup-Windows.cmd first, then come back here.
"@
}

$letter    = [string]$vol.DriveLetter
$root      = "${letter}:\"
$part      = Get-Partition -DriveLetter $letter
$diskNum   = $part.DiskNumber
$currentGB = [math]::Round($part.Size / 1GB, 1)
$currentB  = $part.Size

$cPart = Get-Partition -DriveLetter C -ErrorAction SilentlyContinue
if (-not $cPart -or $cPart.DiskNumber -ne $diskNum) {
    Stop-Here "The Shared drive must be on the same disk as C:. It is not, so this tool will not touch it."
}
$freeCGB = [math]::Round((Get-Volume -DriveLetter C).SizeRemaining / 1GB, 1)

# ------------------------------------------------------------------ measure
Write-Step 'Measuring'
$tree = @(Get-ChildItem -LiteralPath $root -Recurse -Force -File -ErrorAction SilentlyContinue)
$usedBytes = 0
if ($tree.Count -gt 0) { $usedBytes = ($tree | Measure-Object -Property Length -Sum).Sum }
$usedGB = [math]::Round($usedBytes / 1GB, 2)
Write-Ok ("Shared drive {0,6} GB   {1,6} GB used by {2} files" -f $currentGB, $usedGB, $tree.Count)
Write-Ok ("Windows C:    {0,6} GB   {1,6} GB free" -f [math]::Round($cPart.Size/1GB,1), $freeCGB)

$minGB = [math]::Ceiling($usedGB) + 1
if ($minGB -lt 8) { $minGB = 8 }
$maxGB = [math]::Floor($currentGB) + [math]::Floor($freeCGB) - 3
if ($maxGB -le $minGB) {
    Stop-Here @"
There is not enough free space to resize safely right now.
  files on the Shared drive : $usedGB GB  (needs at least $minGB GB)
  free space on C:          : $freeCGB GB
Free up space on C:, or delete files from the Shared drive, and try again.
"@
}
Write-Host ("   Size can go from {0} GB to {1} GB" -f $minGB, $maxGB) -ForegroundColor DarkGray

# --------------------------------------------------------------- choose size
$targetGB = $SizeGB
if ($targetGB -le 0) {
    Write-Step 'Choose a size'
    $offers = @(10, 20, 30, 40, 60)
    $n = 0
    foreach ($o in $offers) {
        $n++
        $mark = ''
        if ([math]::Abs($o - $currentGB) -lt 0.6) { $mark = '  <- now' }
        if ($o -lt $minGB)     { $mark = '  (too small)' }
        elseif ($o -gt $maxGB) { $mark = '  (too big)' }
        $cAfter = $freeCGB - ($o - $currentGB)
        $line = "   [{0}] {1,3} GB   C: would have {2} GB free{3}" -f $n, $o, [math]::Round($cAfter,1), $mark
        if ($mark -like '*too*') { Write-Host $line -ForegroundColor DarkGray } else { Write-Host $line }
    }
    Write-Host '     You can also type any number of GB, for example 25.' -ForegroundColor DarkGray
    Write-Host ''
    $answer = Read-Host ("   Type 1-5, a number of GB, or Enter to keep {0} GB" -f $currentGB)
    if ([string]::IsNullOrWhiteSpace($answer)) { $targetGB = [int][math]::Round($currentGB) }
    elseif ($answer -match '^\s*[1-5]\s*$')   { $targetGB = $offers[[int]$answer - 1] }
    elseif ($answer -match '^\s*\d+\s*$')     { $targetGB = [int]$answer.Trim() }
    else { Stop-Here "I did not understand '$answer'. Run it again and type a number." }
}

# ---------------------------------------------------------------- validate
if ($targetGB -lt $minGB) {
    Stop-Here ("{0} GB is too small: {1} GB of files are on the drive, so the smallest safe size is {2} GB." -f $targetGB, $usedGB, $minGB)
}
if ($targetGB -gt $maxGB) {
    Stop-Here ("{0} GB is too big: C: only has {1} GB free, so the largest possible is {2} GB." -f $targetGB, $freeCGB, $maxGB)
}
if ([math]::Abs($targetGB - $currentGB) -lt 0.6) {
    Write-Step "It is already $currentGB GB - nothing to do."
    if (-not $DryRun) { try { Stop-Transcript | Out-Null } catch { } }
    exit 0
}

$targetB = [int64]$targetGB * 1GB
$deltaB  = $targetB - $currentB                 # >0 grow, <0 shrink
$newCB   = $cPart.Size - $deltaB                # C: absorbs the difference

# the partition table has to accept the new C: size, or we stop before copying
$supported = $null
try { $supported = Get-PartitionSupportedSize -DiskNumber $diskNum -PartitionNumber $cPart.PartitionNumber } catch { }
if ($supported) {
    if ($newCB -lt $supported.SizeMin) {
        Stop-Here ("C: cannot shrink that far - Windows needs to keep {0} GB of it. Choose a smaller shared size." -f [math]::Round($supported.SizeMin/1GB,1))
    }
    if ($newCB -gt $supported.SizeMax) {
        Stop-Here ("C: cannot grow that far - the most it can become is {0} GB." -f [math]::Round($supported.SizeMax/1GB,1))
    }
}
if ($freeCGB -lt $usedGB + 2) {
    Stop-Here ("There is not enough room on C: to hold a copy of the files while this runs: need about {0} GB free, C: has {1} GB." -f [math]::Round($usedGB+2,1), $freeCGB)
}

$stamp   = Get-Date -Format 'yyyyMMdd-HHmm'
$tempDir = Join-Path $env:SystemDrive ("SharedTemp-" + $stamp)

# -------------------------------------------------------------------- plan
Write-Step 'The plan'
Write-Host ("   Shared drive     : {0} GB  ->  {1} GB" -f $currentGB, $targetGB)
Write-Host ("   Windows C:       : {0} GB  ->  {1} GB" -f [math]::Round($cPart.Size/1GB,1), [math]::Round($newCB/1GB,1))
Write-Host ("   Files to move    : {0} files, {1} GB" -f $tree.Count, $usedGB)
Write-Host ("   Temporary copy   : {0}" -f $tempDir)
Write-Host  '   Then             : partition deleted, C: resized, drive rebuilt, files copied back'
Write-Host  '   Finally          : file count and byte count checked at both ends'
Write-Host ''
Write-Host  '   Nothing is deleted before the copy has been checked.' -ForegroundColor Yellow

if ($DryRun) { Write-Step 'Dry run - stopping before any change'; exit 0 }

if (-not $Yes) {
    $answer = Read-Host '   Type  yes  to continue'
    if ($answer -notmatch '^yes$') { Write-Host 'Cancelled - nothing was changed.'; try { Stop-Transcript | Out-Null } catch { }; exit 0 }
}

# --------------------------------------------------------------- 1. copy off
Write-Step "Copying the files to $tempDir"
New-Item -ItemType Directory -Force -Path $tempDir | Out-Null
& robocopy.exe $root $tempDir /E /R:1 /W:1 /NFL /NDL /NJH /NJS /NP | Out-Null
$rc = $LASTEXITCODE
if ($rc -ge 8) {
    Stop-Here "Copying failed (robocopy exit $rc). Nothing was deleted. Your files are still on ${root}."
}

$back = @(Get-ChildItem -LiteralPath $tempDir -Recurse -Force -File -ErrorAction SilentlyContinue)
$backBytes = 0
if ($back.Count -gt 0) { $backBytes = ($back | Measure-Object -Property Length -Sum).Sum }

if ($back.Count -ne $tree.Count -or $backBytes -ne $usedBytes) {
    Stop-Here @"
The copy does not match the original, so nothing was deleted.
  original : $($tree.Count) files, $usedBytes bytes
  copy     : $($back.Count) files, $backBytes bytes
Your files are untouched on $root. The partial copy is at $tempDir - you can delete it.
"@
}
Write-Ok ("Copied and verified: {0} files, {1} bytes" -f $back.Count, $backBytes)

# ------------------------------------------------- 2. rebuild the partition
try {
    Write-Step 'Removing the old partition'
    Remove-Partition -DriveLetter $letter -Confirm:$false
    Write-Ok 'Removed'

    Write-Step 'Resizing C:'
    Resize-Partition -DriveLetter C -Size $newCB
    Write-Ok ("C: is now {0} GB" -f [math]::Round((Get-Partition -DriveLetter C).Size/1GB,1))

    Write-Step ("Creating the drive again at {0} GB" -f $targetGB)
    New-Partition -DiskNumber $diskNum -Size $targetB -DriveLetter $letter | Out-Null
    Start-Sleep -Seconds 2
    Format-Volume -DriveLetter $letter -FileSystem exFAT -NewFileSystemLabel $Label -Confirm:$false | Out-Null
    Start-Sleep -Seconds 2
    $newVol = Get-Volume -DriveLetter $letter -ErrorAction SilentlyContinue
    if (-not $newVol) { throw "Windows did not give the new partition a drive letter." }
    Write-Ok ("{0}: is {1} GB, {2}, label '{3}'" -f $letter, [math]::Round($newVol.Size/1GB,1), $newVol.FileSystem, $newVol.FileSystemLabel)
}
catch {
    Write-Host ''
    Write-Host '  SOMETHING WENT WRONG WHILE REBUILDING THE DRIVE' -ForegroundColor Red
    Write-Host ("  Your files are safe in: {0}" -f $tempDir) -ForegroundColor Yellow
    Write-Host '  Nothing was lost. To finish by hand: open Disk Management, create a' -ForegroundColor Yellow
    Write-Host '  new simple volume on this disk, format it exFAT, label it "Shared",' -ForegroundColor Yellow
    Write-Host ("  then copy the contents of {0} back onto it." -f $tempDir) -ForegroundColor Yellow
    Write-Host ("  Details: {0}" -f $_.Exception.Message) -ForegroundColor DarkGray
    try { Stop-Transcript | Out-Null } catch { }
    exit 1
}

# -------------------------------------------------------------- 3. copy back
Write-Step 'Copying the files back'
& robocopy.exe $tempDir $root /E /R:1 /W:1 /NFL /NDL /NJH /NJS /NP | Out-Null
$rc2 = $LASTEXITCODE
if ($rc2 -ge 8) {
    Write-Host ("  Copy back failed (robocopy exit {0})." -f $rc2) -ForegroundColor Red
    Write-Host ("  Your files are still in {0} - copy them onto {1} by hand." -f $tempDir, $root) -ForegroundColor Yellow
    try { Stop-Transcript | Out-Null } catch { }
    exit 1
}

$restored = @(Get-ChildItem -LiteralPath $root -Recurse -Force -File -ErrorAction SilentlyContinue)
$restoredBytes = 0
if ($restored.Count -gt 0) { $restoredBytes = ($restored | Measure-Object -Property Length -Sum).Sum }
if ($restored.Count -ne $tree.Count -or $restoredBytes -ne $usedBytes) {
    Write-Host ("  The copy back does not match: {0} files / {1} bytes, expected {2} / {3}" -f $restored.Count, $restoredBytes, $tree.Count, $usedBytes) -ForegroundColor Red
    Write-Host ("  The original copy is still in {0} - do not delete it." -f $tempDir) -ForegroundColor Yellow
    try { Stop-Transcript | Out-Null } catch { }
    exit 1
}
Write-Ok ("Verified: {0} files, {1} bytes" -f $restored.Count, $restoredBytes)

# --------------------------------------------------------- 4. stage part two
Write-Step 'Putting the Linux setup file back on the drive'
$stage = Join-Path $root 'setup'
New-Item -ItemType Directory -Force -Path $stage | Out-Null
Get-ChildItem -Path $PSScriptRoot -File | Where-Object { $_.Extension -in @('.sh', '.md') } |
    ForEach-Object { Copy-Item $_.FullName -Destination $stage -Force }
$utf8 = New-Object System.Text.UTF8Encoding $false
Get-ChildItem -Path $stage -Filter *.sh | ForEach-Object {
    $txt = [System.IO.File]::ReadAllText($_.FullName) -replace "`r`n", "`n"
    [System.IO.File]::WriteAllText($_.FullName, $txt, $utf8)
}
Write-Ok "Copied to ${stage}\"

# ----------------------------------------------------------- 5. tidy up
Write-Step 'Removing the temporary copy'
try {
    Remove-Item -LiteralPath $tempDir -Recurse -Force
    Write-Ok 'Removed'
}
catch { Write-Note "Could not delete $tempDir - remove it yourself, it is no longer needed." }

Write-Step 'Done'
Write-Host ("   Shared drive : {0} GB  ({1})" -f $targetGB, $root)
Write-Host ("   Windows C:   : {0} GB  ({1} GB free)" -f [math]::Round((Get-Partition -DriveLetter C).Size/1GB,1), [math]::Round((Get-Volume -DriveLetter C).SizeRemaining/1GB,1))
Write-Host ''

try { Stop-Transcript | Out-Null } catch { }
