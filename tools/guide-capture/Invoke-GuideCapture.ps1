<#
.SYNOPSIS
    Regenerates every image of the user guide with one command.

.DESCRIPTION
    Copies this app to a lab computer, runs the capture steps in an interactive
    session of a lab account (scheduled task, interactive logon), copies the PNG
    files back, and removes the task and the copy. Only the images that already
    exist in docs\images are replaced. Everything of the capture is in the folder
    C:\guide\<app> and in the task GuideShots-<app>. The script never changes the
    folder C:\guide itself, a file of another app or another task.

    One capture runs at a time on a lab computer. The command takes the lock file
    C:\guide\capture.lock (text owner|pid|start) before it registers the first scheduled task and
    waits while another capture holds it. The command never renames, removes or changes the lock
    of another owner, whatever its age. The poll loop refreshes its own lock and stops the run
    when the lock is lost. Only a capture that holds the lock stops its task and its processes,
    deletes its folder and removes the lock.

    The lab computer needs a Configuration Manager console, a reachable SMS
    Provider and PowerShell remoting for the account in the credential script.
    The scan and the Live views only read. The Run Fix dialog is opened and
    cancelled. The capture never confirms a fix.

.PARAMETER CredentialScript
    A script that sets $LabCredential (a PSCredential). Keep it outside the repository.

.PARAMETER Target
    The lab computer name or address.

.PARAMETER LockWaitMinutes
    How long to wait for the capture lock of another capture before the command stops.

.PARAMETER AddNew
    Also copy images that are not in docsimages yet. Use it for the first capture of a new page.

.PARAMETER LogonUser
    The domain account that has the interactive session on the lab computer.

.EXAMPLE
    .\tools\guide-capture\Invoke-GuideCapture.ps1 -CredentialScript C:\lab\credentials.local.ps1 -Target CLIENT01 -LogonUser contoso\labadmin
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$CredentialScript,
    [Parameter(Mandatory)][string]$Target,
    [Parameter(Mandatory)][string]$LogonUser,
    [string]$SiteCode = 'MCM',
    [Parameter(Mandatory)][string]$SmsProvider,
    [int]$Minutes = 15,
    [int]$LockWaitMinutes = 90,
    [switch]$AddNew
)
$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
# Stops the processes that earlier runs of this tool recorded in the ledger on the lab VM (process id and start time), and nothing else.
# No process is stopped by a command-line pattern: another session may own a process that matches (vault: testing-policy, 'Process rules on a lab VM').
$stopRecorded = @'
param($ledger)
if (Test-Path -LiteralPath $ledger) {
    foreach ($line in @(Get-Content -LiteralPath $ledger)) {
        $id, $ticks = $line -split '\|', 2
        $p = Get-Process -Id ([int]$id) -ErrorAction SilentlyContinue
        if ($p -and $p.Id -ne $PID -and $p.StartTime.Ticks -eq [long]$ticks) { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue }
    }
    Remove-Item -LiteralPath $ledger -Force -ErrorAction SilentlyContinue
}
'@
$repo = (Resolve-Path (Join-Path $here '..\..')).Path
# The lab folder and the task carry the repository name, not the name of the folder that this copy runs from (a worktree name showed in the images).
$app = 'site-hygiene'
$images = Join-Path $repo 'docs\images'
$base = "C:\guide\$app"
$taskName = "GuideShots-$app"
. $CredentialScript
$prefs = @{ SiteCode = $SiteCode; SMSProvider = $SmsProvider } | ConvertTo-Json
$captureJson = @{ SiteCode = $SiteCode; SmsProvider = $SmsProvider } | ConvertTo-Json
$failed = New-Object System.Collections.Generic.List[string]
$tmp = Join-Path ([IO.Path]::GetTempPath()) ('guide-capture-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory $tmp | Out-Null
$lockPath = 'C:\guide\capture.lock'
$lockText = '{0}|{1}|{2}' -f $app, $PID, (Get-Date).ToString('o')
$haveLock = $false
# After a lost lock the run stops only what it started itself: the processes whose ids it collected while it held the lock, and its
# task. It deletes nothing. When the new holder is a capture of this app, the task and the ledger of the folder are its own.
$stopOwnRun = {
    param($ids, $ledger, $task, $lockPath, $app)
    $sameApp = ([string](Get-Content -LiteralPath $lockPath -Raw -ErrorAction SilentlyContinue)).Trim() -like "$app|*"
    $own = @($ids)
    if (-not $sameApp -and (Test-Path -LiteralPath $ledger)) { $own += @(Get-Content -LiteralPath $ledger) }
    foreach ($line in $own) {
        if (-not $line) { continue }
        $id, $ticks = $line -split '\|', 2
        $p = Get-Process -Id ([int]$id) -ErrorAction SilentlyContinue
        # The open handle keeps the id on this process from the check to the stop.
        if ($p -and $p.Id -ne $PID -and $p.Handle -and $p.StartTime.Ticks -eq [long]$ticks) { try { $p.Kill() } catch { $null = $_ } }
    }
    if (-not $sameApp) { Stop-ScheduledTask -TaskName $task -ErrorAction SilentlyContinue }
}
$ownIds = New-Object 'System.Collections.Generic.HashSet[string]'
$lockLost = $false
$session = New-PSSession -ComputerName $Target -Credential $LabCredential
try {
    # The lock (D-16): C:\guide\capture.lock, text owner|pid|start. New-Item fails with an IOException when the file exists: busy.
    # The script never renames, removes or changes the lock of another owner, whatever its age. After the wait it stops; a person
    # removes a lock that was left behind. The holder refreshes its own lock in its poll loop.
    $lockEnd = (Get-Date).AddMinutes($LockWaitMinutes)
    $heldReported = $false
    while (-not $haveLock) {
        $got = Invoke-Command $session {
            param($path, $text)
            New-Item -ItemType Directory -Path (Split-Path -Path $path -Parent) -Force | Out-Null
            try { $null = New-Item -ItemType File -Path $path -Value $text -ErrorAction Stop; 'taken' }
            catch [System.IO.IOException] {
                $item = Get-Item -LiteralPath $path -ErrorAction SilentlyContinue
                if (-not $item) { 'gone' }
                else {
                    $held = ([string](Get-Content -LiteralPath $path -Raw -ErrorAction SilentlyContinue)).Trim()
                    'held: {0}|{1}' -f [int]((Get-Date) - $item.LastWriteTime).TotalMinutes, $held
                }
            }
        } -ArgumentList $lockPath, $lockText
        if ($got -eq 'taken') { $haveLock = $true; continue }
        if ($got -eq 'gone') { continue }
        if ($got -like 'held:*' -and -not $heldReported) {
            $age, $heldText = $got.Substring(6) -split '\|', 2
            Write-Warning "The lab lock $lockPath is held by ""$heldText"" (last write $age minutes ago). Waiting; the lock is not changed."
            $heldReported = $true
        }
        if ((Get-Date) -gt $lockEnd) { throw "Another capture holds $lockPath. The wait of $LockWaitMinutes minutes is over." }
        Start-Sleep -Seconds 15
    }
    foreach ($run in @(@{ Steps = 'steps-guide.ps1'; Prefs = $false }, @{ Steps = 'steps-console-missing.ps1'; Prefs = $true })) {
        $dest = "$base\$app"
        Invoke-Command $session { param($b, $lock, $token) if (([string](Get-Content -LiteralPath $lock -Raw -ErrorAction SilentlyContinue)).Trim() -ne $token) { throw 'The capture lock is lost.' }; & ([scriptblock]::Create($using:stopRecorded)) (Join-Path $b 'ui\run.pids'); Start-Sleep -Seconds 2; if (Test-Path $b) { Remove-Item $b -Recurse -Force }; New-Item -ItemType Directory "$b\$($using:app)", "$b\ui" -Force | Out-Null } -ArgumentList $base, $lockPath, $lockText
        foreach ($item in Get-ChildItem -LiteralPath $repo -Force | Where-Object { $_.Name -notin '.git', '.claude', '.github', 'Logs', 'History', 'Reports', 'screenshots', 'TestResults', 'docs', 'Tests', 'tools' -and $_.Name -notlike '*.prefs.json' -and $_.Name -notlike '*.windowstate.json' -and $_.Name -notlike '*.lastscan.json' -and $_.Name -notlike '*.suppressions.json' -and $_.Name -notlike '*.local.*' -and $_.Name -notlike '*.png' }) {
            Copy-Item -LiteralPath $item.FullName -Destination "$dest\$($item.Name)" -ToSession $session -Recurse -Force
        }
        # D-72: the lab copy, never the repository, leaves the protected lab objects (CMCO-CANARY*) out of what the app shows.
        Invoke-Command $session -FilePath (Join-Path $here 'Add-CanaryFilter.ps1') -ArgumentList $dest
        Copy-Item (Join-Path $here 'guilib.ps1') "$base\ui\guilib.ps1" -ToSession $session -Force
        Copy-Item (Join-Path $here 'main.ps1') "$base\ui\main.ps1" -ToSession $session -Force
        Copy-Item (Join-Path $here $run.Steps) "$base\ui\steps.ps1" -ToSession $session -Force
        Invoke-Command $session { param($b, $j) Set-Content "$b\ui\capture.json" $j -Encoding UTF8 } -ArgumentList $base, $captureJson
        Invoke-Command $session -ScriptBlock {
            param($a, $b, $user, $json, $task)
            if ($json) { Set-Content "$b\$a\SiteHygiene.prefs.json" $json -Encoding UTF8 }
            Remove-Item "$b\ui\out" -Recurse -Force -ErrorAction SilentlyContinue
            $act = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File $b\ui\main.ps1 -App $a -Base $b"
            $pr = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Highest
            Register-ScheduledTask -TaskName $task -Action $act -Principal $pr -Force | Out-Null
            Start-ScheduledTask $task
        } -ArgumentList $app, $base, $LogonUser, $(if ($run.Prefs) { $prefs } else { $null }), $taskName
        $end = (Get-Date).AddMinutes($Minutes)
        $done = $false
        do {
            Start-Sleep 5
            # The poll also touches the lock, so that a long capture never looks stale. Only its own lock.
            try {
            $state = Invoke-Command $session {
                param($b, $path, $token)
                # The capture stops when its lock is gone or belongs to another capture.
                $lock = Get-Item -LiteralPath $path -ErrorAction SilentlyContinue
                if (-not $lock -or ([string](Get-Content -LiteralPath $path -Raw -ErrorAction SilentlyContinue)).Trim() -ne $token) { throw 'The capture lock is lost.' }
                $lock.LastWriteTime = Get-Date
                [pscustomobject]@{ Done = (Test-Path "$b\ui\out\finished.flag"); Ids = @(Get-Content -LiteralPath "$b\ui\run.pids" -ErrorAction SilentlyContinue) }
            } -ArgumentList $base, $lockPath, $lockText
            }
            catch {
                # A lost lock is not ours: the clean-up must not touch the task, the processes and the folder of another capture.
                if ($_.Exception.Message -match 'The capture lock is lost') { $haveLock = $false; $lockLost = $true }
                throw
            }
            # The run keeps the ids itself: another run of this app can replace the ledger file.
            foreach ($line in @($state.Ids)) { [void]$ownIds.Add([string]$line) }
            $done = $state.Done
        } while (-not $done -and (Get-Date) -lt $end)
        if (-not $done) { throw "The capture did not finish: $($run.Steps)" }
        $out = Join-Path $tmp ([IO.Path]::GetFileNameWithoutExtension($run.Steps))
        New-Item -ItemType Directory $out | Out-Null
        Copy-Item "$base\ui\out\*" $out -FromSession $session -Recurse -Force
        $log = Join-Path $out 'run.log'
        if (Test-Path $log) { Get-Content $log | Where-Object { $_ -cmatch '^\d\d:\d\d:\d\d\s+ERROR[ :]' } | ForEach-Object { Write-Warning $_; $failed.Add($_) } }
        Get-Content $log | Where-Object { $_ -match 'TOOLTIP still shown' } | ForEach-Object { Write-Warning $_ }
    }
    # A failed section stops the capture before any guide image is replaced.
    if ($failed.Count) { throw ("The capture failed. No image was replaced.`n" + ($failed -join "`n")) }
    $captured = @(Get-ChildItem $tmp -Recurse -Filter *.png)
    $missing = @(Get-ChildItem $images -Filter *.png | Where-Object { $captured.Name -notcontains $_.Name } | ForEach-Object { $_.Name })
    if ($missing.Count) { throw ("The capture did not produce these guide images. No image was replaced.`n" + ($missing -join "`n")) }
    foreach ($png in $captured) {
        if ($AddNew -or (Test-Path (Join-Path $images $png.Name))) { Copy-Item $png.FullName (Join-Path $images $png.Name) -Force }
    }
    # One pass is the check run and the capture run (D-21): the steps sample the contrast of the windows they shoot, and
    # the guide image test reads the manifest of the images that this run produced.
    $logs = @(Get-ChildItem $tmp -Recurse -Filter run.log)
    $sampleCount = 0; $warnCount = 0
    foreach ($runLog in $logs) {
        $lines = @(Get-Content $runLog.FullName)
        $sampleCount += @($lines | Where-Object { $_ -match '\sSAMPLE\s' }).Count
        $warnCount += @($lines | Where-Object { $_ -match '\sWARN\s' }).Count
    }
    # Only the images that the guide holds count as produced (an extra shot of a step stays out of the list).
    $names = @($captured | ForEach-Object { $_.Name } | Where-Object { Test-Path (Join-Path $images $_) } | Sort-Object -Unique)
    $manifest = [ordered]@{ Count = $names.Count; Images = $names } | ConvertTo-Json
    [IO.File]::WriteAllText((Join-Path $here 'produced-images.json'), ($manifest -replace "`r?`n", "`r`n"), (New-Object System.Text.UTF8Encoding($false)))
    Write-Output ('Capture verdict: PASS. Images produced {0}, probe samples {1}, warnings {2}, errors 0.' -f $names.Count, $sampleCount, $warnCount)
}
finally {
    # A lock can be lost outside the poll loop too. Without its own lock the run cleans nothing up.
    if ($haveLock -and $session) {
        try {
            $held = Invoke-Command $session { param($path) ([string](Get-Content -LiteralPath $path -Raw -ErrorAction SilentlyContinue)).Trim() } -ArgumentList $lockPath
            if ($held -ne $lockText) { $haveLock = $false; $lockLost = $true }
        } catch { Write-Warning "Reading the capture lock failed: $($_.Exception.Message)" }
    }
    if ($lockLost) {
        try { Invoke-Command $session $stopOwnRun -ArgumentList @($ownIds), (Join-Path $base 'ui\run.pids'), $taskName, $lockPath, $app }
        catch { Write-Warning "Stopping the processes of this run failed: $($_.Exception.Message)" }
    }
    # Only a capture that holds the lock cleans up: without the lock the task, the folder and the processes belong to another capture.
    if ($haveLock) {
        Invoke-Command $session { param($b, $task) Stop-ScheduledTask $task -ErrorAction SilentlyContinue; & ([scriptblock]::Create($using:stopRecorded)) (Join-Path $b 'ui\run.pids'); Unregister-ScheduledTask $task -Confirm:$false -ErrorAction SilentlyContinue; Remove-Item $b -Recurse -Force -ErrorAction SilentlyContinue } -ArgumentList $base, $taskName
    }
    # Release the lock last, and only when this capture took it.
    try {
        if ($haveLock) {
            Invoke-Command $session { param($path, $text) if ((Test-Path -LiteralPath $path) -and (([string](Get-Content -LiteralPath $path -Raw -ErrorAction SilentlyContinue)).Trim() -eq $text)) { Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue } } -ArgumentList $lockPath, $lockText
        }
    } catch { Write-Warning "Release of the capture lock failed: $($_.Exception.Message)" }
    Remove-PSSession $session
    Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
}
