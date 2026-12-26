# D-72: the screenshots must not show the protected lab objects, whose names start with CMCO-CANARY. The capture runs this on the
# lab computer against its own copy of the app, never against the repository. After each place where the window script of the copy
# receives a result, it adds a line that drops every entry that names such an object. Nothing on the site changes. The script stops
# when the window script no longer has one of those places, so a change of the app cannot turn the filter off unseen.
param([Parameter(Mandatory)][string]$AppRoot)
$ErrorActionPreference = 'Stop'
$path = Join-Path $AppRoot 'start-sitehygiene.ps1'
$text = [IO.File]::ReadAllText($path)
$errors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseInput($text, [ref]$null, [ref]$errors)
if ($errors) { throw "The window script $path does not parse: $($errors[0].Message)" }

# The variable whose assignment gets the line, and the variables that the line filters.
$filters = [ordered]@{
    '$findings'                = @('$findings')
    '$State.RelData'           = @()
    '$State.BlockerData'       = @('$State.BlockerData.Applications', '$State.BlockerData.Deployments', '$State.BlockerData.TaskSequences')
    '$script:SiteRows'         = @('$script:DeploymentRows', '$script:ContentRows', '$script:DPRows', '$script:ClientRows', '$script:InactiveRows', '$script:SiteRows')
}
$drop = '{0} = @({0} | Where-Object {{ ($_ | ConvertTo-Json -Depth 3 -Compress -WarningAction SilentlyContinue) -notmatch ''CMCO-CANARY'' }})'
$inserts = foreach ($left in $filters.Keys) {
    $found = @($ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -eq $left -and $n.Right.Extent.Text -notmatch '^(\$null|@\(\))$' -and ($left -ne '$findings' -or $n.Right.Extent.Text -match 'Invoke-HygieneScan') }, $true))
    # The relationship data: its applications and the edges between them.
    if ($left -eq '$State.RelData') {
        $code = @(
            'if ($State.RelData) {'
            '    foreach ($id in @($State.RelData.Apps.Keys)) { if ([string]$State.RelData.Apps[$id].Name -match ''^CMCO-CANARY'') { $State.RelData.Apps.Remove($id) } }'
            '    $State.RelData.Relationships = @($State.RelData.Relationships | Where-Object { $State.RelData.Apps.ContainsKey($_.FromAppCIID) -and ($_.ToAppCIID -eq 0 -or $State.RelData.Apps.ContainsKey($_.ToAppCIID)) })'
            '}'
        ) -join "`r`n"
    }
    else { $code = ($filters[$left] | ForEach-Object { $drop -f $_ }) -join "`r`n" }
    if ($found.Count -ne 1) { throw "The window script has $($found.Count) assignments to $left; the canary filter (D-72) needs exactly one." }
    [pscustomobject]@{ Offset = $found[0].Extent.EndOffset; Code = "`r`n" + $code }
}
foreach ($i in @($inserts | Sort-Object Offset -Descending)) { $text = $text.Insert($i.Offset, $i.Code) }
$null = [System.Management.Automation.Language.Parser]::ParseInput($text, [ref]$null, [ref]$errors)
if ($errors) { throw "The window script with the canary filter does not parse: $($errors[0].Message)" }
[IO.File]::WriteAllText($path, $text, (New-Object System.Text.UTF8Encoding($true)))
