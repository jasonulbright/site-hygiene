#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.1.0' }
# D-72: the capture keeps the names of the protected lab objects (CMCO-CANARY*) out of saved images. Nothing here reads a site.
BeforeAll {
    $script:Root = Split-Path -Parent $PSScriptRoot
    $script:Dir = Join-Path $script:Root 'tools\guide-capture'
}

Describe 'The canary filter of the lab copy' {
    BeforeAll {
        $app = Join-Path $TestDrive 'app'
        New-Item -ItemType Directory $app -Force | Out-Null
        Copy-Item -LiteralPath (Join-Path $script:Root 'start-sitehygiene.ps1') -Destination $app
        & (Join-Path $script:Dir 'Add-CanaryFilter.ps1') -AppRoot $app
        $script:Filtered = Get-Content -LiteralPath (Join-Path $app 'start-sitehygiene.ps1') -Raw
        $script:Ast = [System.Management.Automation.Language.Parser]::ParseInput($script:Filtered, [ref]$null, [ref]$null)
        # The added statements, in the order of the window script.
        $script:Added = @($script:Ast.FindAll({ param($n) ($n -is [System.Management.Automation.Language.AssignmentStatementAst] -or $n -is [System.Management.Automation.Language.IfStatementAst]) -and $n.Extent.Text -match 'CMCO-CANARY' }, $true))
    }

    It 'adds a filter for every result list of the current window script' {
        $errors = $null
        [void][System.Management.Automation.Language.Parser]::ParseInput($script:Filtered, [ref]$null, [ref]$errors)
        @($errors) | Should -BeNullOrEmpty
        foreach ($left in '$findings', '$State.BlockerData.Applications', '$State.BlockerData.Deployments', '$State.BlockerData.TaskSequences', '$script:DeploymentRows', '$script:ContentRows', '$script:DPRows', '$script:ClientRows', '$script:InactiveRows', '$script:SiteRows') {
            $script:Filtered | Should -Match ([regex]::Escape("$left = @($left | Where-Object"))
        }
        $script:Filtered | Should -Match 'if \(\$State\.RelData\) \{'
    }

    It 'drops an entry that names a protected object and keeps the others' {
        $findings = @([pscustomobject]@{ ObjectName = 'CMCO-CANARY-App' }, [pscustomobject]@{ ObjectName = 'x'; Evidence = 'uses CMCO-CANARY-SWU' }, [pscustomobject]@{ ObjectName = '7-Zip' })
        $code = @($script:Added | Where-Object { $_ -is [System.Management.Automation.Language.AssignmentStatementAst] -and $_.Left.Extent.Text -eq '$findings' })[0].Extent.Text
        . ([scriptblock]::Create($code))
        $findings.Count | Should -Be 1
        $findings[0].ObjectName | Should -Be '7-Zip'
    }

    It 'drops a protected application and its edges from the relationship data' {
        $State = @{ RelData = [pscustomobject]@{
            Apps = @{ 1 = [pscustomobject]@{ Name = 'CMCO-CANARY-App' }; 2 = [pscustomobject]@{ Name = 'Tool 2' }; 3 = [pscustomobject]@{ Name = 'Tool 3' } }
            Relationships = @([pscustomobject]@{ FromAppCIID = 2; ToAppCIID = 1 }, [pscustomobject]@{ FromAppCIID = 1; ToAppCIID = 3 }, [pscustomobject]@{ FromAppCIID = 2; ToAppCIID = 3 }, [pscustomobject]@{ FromAppCIID = 3; ToAppCIID = 0 })
        } }
        $code = @($script:Added | Where-Object { $_ -is [System.Management.Automation.Language.IfStatementAst] -and $_.Extent.Text -match '^if \(\$State\.RelData\)' })[0].Extent.Text
        . ([scriptblock]::Create($code))
        @($State.RelData.Apps.Keys | Sort-Object) | Should -Be @(2, 3)
        @($State.RelData.Relationships).Count | Should -Be 2
    }

    It 'stops when the window script no longer has one of the places' {
        $app = Join-Path $TestDrive 'changed'
        New-Item -ItemType Directory $app -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $app 'start-sitehygiene.ps1') -Value '$findings = @(1)'
        { & (Join-Path $script:Dir 'Add-CanaryFilter.ps1') -AppRoot $app } | Should -Throw '*canary filter*'
    }
}

Describe 'No saved image shows a CMCO-CANARY name (D-72)' {
    It 'checks the window text before every screenshot function copies the screen' {
        $lib = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $script:Dir 'guilib.ps1'), [ref]$null, [ref]$null)
        $shots = @($lib.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Body.Extent.Text -match 'CopyFromScreen\(' -and $n.Name -like 'Shot*' }, $true))
        $shots.Count | Should -BeGreaterThan 0
        foreach ($f in $shots) {
            $body = $f.Body.Extent.Text
            $check = $body.IndexOf('if (Test-CanaryShot ')
            $check | Should -BeGreaterThan -1 -Because $f.Name
            $check | Should -BeLessThan $body.IndexOf('CopyFromScreen(') -Because $f.Name
        }
    }

    It 'writes an ERROR line that fails the run, also when the window cannot be read' {
        $lib = Get-Content -LiteralPath (Join-Path $script:Dir 'guilib.ps1') -Raw
        $lib | Should -Match 'Log \(''ERROR: '' \+ \$Name \+ '' shows a CMCO-CANARY name'
        $lib | Should -Match 'Log \(''ERROR: '' \+ \$Name \+ '' could not be checked'
    }

    It 'filters the copy on the lab computer after the app is copied, in every run' {
        $invoke = Get-Content -LiteralPath (Join-Path $script:Dir 'Invoke-GuideCapture.ps1') -Raw
        $filter = $invoke.IndexOf("-FilePath (Join-Path `$here 'Add-CanaryFilter.ps1')")
        $filter | Should -BeGreaterThan $invoke.IndexOf('Copy-Item -LiteralPath $item.FullName')
        $filter | Should -BeLessThan $invoke.IndexOf('Register-ScheduledTask')
    }
}
