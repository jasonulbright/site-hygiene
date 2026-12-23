#Requires -Modules Pester
# Q-276 hardening: the re-check before a delete fix, the delete by id, the age limit of the scan, the stop flag of the
# fix batch, and the certificate default of the SQL connection. Every ConfigMgr and SQL call is mocked.

BeforeAll {
    . "$PSScriptRoot\TestHelpers.ps1"
    Import-AppModule
    $script:Stubs = New-CmStub -Name 'Remove-CMApplication', 'Remove-CMPackage', 'Remove-CMCollection', 'Remove-CMApplicationDeployment', 'Get-CMApplicationDeployment',
    'Remove-CMSoftwareUpdateAutoDeploymentRule', 'Remove-CMMaintenanceWindow', 'Get-CMMaintenanceWindow', 'Invoke-CMWmiQuery'
    $script:Stubs += New-CmStub -Name 'Invoke-Sqlcmd' -Definition { [CmdletBinding()] param($ServerInstance, $Database, $Query, $QueryTimeout, [switch]$TrustServerCertificate) }

    # A finding as the GUI hands it to the batch: the detached copy with the ids.
    function New-TestFinding {
        param([string]$CheckId, [string]$ObjectType = 'Application', [string]$ObjectId = '', [string]$Name = 'x', [string]$FixScript, $FixData = $null, [string]$Key = '')
        [pscustomobject]@{ CheckId = $CheckId; ObjectType = $ObjectType; ObjectId = $ObjectId; ObjectName = $Name; FixScript = $FixScript; FixData = $FixData; SuppressKey = $(if ($Key) { $Key } else { $CheckId + '|' + $Name }) }
    }
}

AfterAll { Remove-CmStub -Name $script:Stubs }

Describe 'Test-HygieneScanFresh' {
    BeforeAll { $script:Now = [datetime]'2026-12-23T12:00:00' }

    It 'accepts a scan that is <Hours> hours old with the limit of <Max> hours' -ForEach @(
        @{ Hours = 0; Max = 24 }
        @{ Hours = 2; Max = 24 }
        @{ Hours = 24; Max = 24 }
        @{ Hours = 5; Max = 6 }
    ) {
        $r = Test-HygieneScanFresh -ScanTime $script:Now.AddHours(-$Hours) -Now $script:Now -MaxAgeHours $Max
        $r.Fresh | Should -BeTrue
        $r.Message | Should -Be ''
    }

    It 'refuses a scan that is <Hours> hours old with the limit of <Max> hours, and says to scan again' -ForEach @(
        @{ Hours = 25; Max = 24 }
        @{ Hours = 240; Max = 24 }
        @{ Hours = 7; Max = 6 }
    ) {
        $r = Test-HygieneScanFresh -ScanTime $script:Now.AddHours(-$Hours) -Now $script:Now -MaxAgeHours $Max
        $r.Fresh | Should -BeFalse
        $r.Message | Should -Match 'Scan again'
    }

    It 'refuses a missing scan time' {
        $r = Test-HygieneScanFresh -ScanTime $null -Now $script:Now
        $r.Fresh | Should -BeFalse
        $r.Message | Should -Match 'Scan again'
    }

    It 'refuses a scan time that is later than the clock' {
        (Test-HygieneScanFresh -ScanTime $script:Now.AddHours(1) -Now $script:Now).Fresh | Should -BeFalse
    }

    It 'uses a limit of 24 hours when the call names none' {
        (Test-HygieneScanFresh -ScanTime $script:Now.AddHours(-23) -Now $script:Now).Fresh | Should -BeTrue
        (Test-HygieneScanFresh -ScanTime $script:Now.AddHours(-25) -Now $script:Now).Fresh | Should -BeFalse
    }
}

Describe 'Get-HygieneMaxScanAgeHour' {
    It 'defaults to 24 hours in the default prefs' {
        (Get-HygienePreferenceDefault).FixMaxScanAgeHours | Should -Be 24
        Get-HygieneMaxScanAgeHour -Prefs (Get-HygienePreferenceDefault) | Should -Be 24
    }
    It 'reads the pref <Value> as <Expected>' -ForEach @(
        @{ Value = 12; Expected = 12 }
        @{ Value = '6'; Expected = 6 }
        @{ Value = 0; Expected = 24 }
        @{ Value = -3; Expected = 24 }
        @{ Value = 'abc'; Expected = 24 }
        @{ Value = 100000; Expected = 24 }
    ) {
        Get-HygieneMaxScanAgeHour -Prefs @{ FixMaxScanAgeHours = $Value } | Should -Be $Expected
    }
    It 'gives 24 for no prefs and for prefs without the key' {
        Get-HygieneMaxScanAgeHour -Prefs $null | Should -Be 24
        Get-HygieneMaxScanAgeHour -Prefs @{ A = 1 } | Should -Be 24
    }
}

Describe 'Test-HygieneFindingStillTrue' {
    BeforeEach {
        $global:HygWql = @{}
        Mock Invoke-CMWmiQuery {
            foreach ($k in @($global:HygWql.Keys)) { if ($Query -like $k) { return $global:HygWql[$k] } }
            return @()
        } -ModuleName SiteHygieneCommon
    }
    AfterAll { Remove-Variable -Name HygWql -Scope Global -ErrorAction SilentlyContinue }

    BeforeAll {
        $script:AppRow = {
            param($Deployed = $false, $Superseded = $false, $Superseding = $false, $Tasks = 0, $Expired = $false)
            [pscustomobject]@{ CI_ID = 7; ModelName = 'ScopeId_A/Application_1'; IsDeployed = $Deployed; IsExpired = $Expired; IsSuperseded = $Superseded; IsSuperseding = $Superseding; NumberOfDependentTS = $Tasks }
        }
        $script:App01 = New-TestFinding -CheckId 'APP-01' -ObjectId 'ScopeId_A/Application_1' -FixScript "Remove-CMApplication -ModelName 'ScopeId_A/Application_1' -Force"
    }

    It 'says true for an application with no deployment, no task sequence, no dependency and no supersedence' {
        $global:HygWql['*FROM SMS_ApplicationLatest*'] = @(& $script:AppRow)
        (Test-HygieneFindingStillTrue -Finding $script:App01).IsTrue | Should -BeTrue
    }

    It 'says false for APP-01 when the application is <Case> now' -ForEach @(
        @{ Case = 'deployed'; Row = @{ Deployed = $true } }
        @{ Case = 'named by a task sequence'; Row = @{ Tasks = 2 } }
        @{ Case = 'superseded'; Row = @{ Superseded = $true } }
        @{ Case = 'superseding'; Row = @{ Superseding = $true } }
    ) {
        $global:HygWql['*FROM SMS_ApplicationLatest*'] = @(& $script:AppRow @Row)
        $r = Test-HygieneFindingStillTrue -Finding $script:App01
        $r.IsTrue | Should -BeFalse
        $r.Reason | Should -Not -BeNullOrEmpty
    }

    It 'says false for APP-01 when another application depends on it now' {
        $global:HygWql['*FROM SMS_ApplicationLatest*'] = @(& $script:AppRow)
        $global:HygWql['*FROM SMS_AppDependenceRelation*'] = @([pscustomobject]@{ ToApplicationCIID = 7 })
        (Test-HygieneFindingStillTrue -Finding $script:App01).IsTrue | Should -BeFalse
    }

    It 'says false when the application does not exist now' {
        (Test-HygieneFindingStillTrue -Finding $script:App01).IsTrue | Should -BeFalse
    }

    It 'says false for <Check> when the model name has another CI_ID now than in the scan' -ForEach @(
        @{ Check = 'APP-02'; Row = @{ Expired = $true; Deployed = $true } }
        @{ Check = 'APP-03'; Row = @{ Superseded = $true; Deployed = $true } }
    ) {
        $f = New-TestFinding -CheckId $Check -ObjectId 'ScopeId_A/Application_1' -FixData ([pscustomobject]@{ CI_ID = 99 }) `
            -FixScript 'Get-CMApplicationDeployment -SmsObjectId 99 | ForEach-Object { Remove-CMApplicationDeployment -DeploymentId $_.AssignmentUniqueID -Force }'
        $global:HygWql['*FROM SMS_ApplicationLatest*'] = @(& $script:AppRow @Row)
        $r = Test-HygieneFindingStillTrue -Finding $f
        $r.IsTrue | Should -BeFalse
        $r.Reason | Should -Match 'another CI_ID'
    }

    It 'says true for <Check> when the CI_ID of the scan is the CI_ID now' -ForEach @(
        @{ Check = 'APP-02'; Row = @{ Expired = $true; Deployed = $true } }
        @{ Check = 'APP-03'; Row = @{ Superseded = $true; Deployed = $true } }
    ) {
        $f = New-TestFinding -CheckId $Check -ObjectId 'ScopeId_A/Application_1' -FixData ([pscustomobject]@{ CI_ID = 7 }) `
            -FixScript 'Get-CMApplicationDeployment -SmsObjectId 7 | ForEach-Object { Remove-CMApplicationDeployment -DeploymentId $_.AssignmentUniqueID -Force }'
        $global:HygWql['*FROM SMS_ApplicationLatest*'] = @(& $script:AppRow @Row)
        (Test-HygieneFindingStillTrue -Finding $f).IsTrue | Should -BeTrue
    }

    It 'says false, and says why, when a query fails' {
        Mock Invoke-CMWmiQuery { throw 'The provider is down.' } -ModuleName SiteHygieneCommon
        $r = Test-HygieneFindingStillTrue -Finding $script:App01
        $r.IsTrue | Should -BeFalse
        $r.Reason | Should -Match 'could not run.*provider is down'
    }

    It 'says false for a finding that has no id' {
        $f = New-TestFinding -CheckId 'APP-01' -ObjectId '' -FixScript "Remove-CMApplication -ModelName 'x' -Force"
        (Test-HygieneFindingStillTrue -Finding $f).IsTrue | Should -BeFalse
    }

    It 'says false for a delete fix of a finding type with no re-check' {
        $f = New-TestFinding -CheckId 'ZZZ-99' -ObjectId 'P1' -FixScript "Remove-CMPackage -Id 'P1' -Force"
        $r = Test-HygieneFindingStillTrue -Finding $f
        $r.IsTrue | Should -BeFalse
        $r.Reason | Should -Match 'No re-check'
    }

    It 'says true for a fix that deletes nothing' {
        $f = New-TestFinding -CheckId 'ZZZ-99' -FixScript "Set-CMCollection -CollectionId 'X' -RefreshType Manual"
        (Test-HygieneFindingStillTrue -Finding $f).IsTrue | Should -BeTrue
    }

    It 'checks a collection: empty and unused is true, and <Case> is false' -ForEach @(
        @{ Case = 'a member'; Key = '*FROM SMS_Collection WHERE CollectionID*'; Rows = @([pscustomobject]@{ CollectionID = 'XYZ00001'; MemberCount = 3 }) }
        @{ Case = 'a deployment'; Key = '*FROM SMS_DeploymentSummary*'; Rows = @([pscustomobject]@{ CollectionID = 'XYZ00001' }) }
        @{ Case = 'an include or exclude rule'; Key = '*FROM SMS_CollectionDependencies*'; Rows = @([pscustomobject]@{ DependentCollectionID = 'XYZ00002' }) }
        @{ Case = 'a limited collection'; Key = '*WHERE LimitToCollectionID*'; Rows = @([pscustomobject]@{ CollectionID = 'XYZ00002' }) }
        @{ Case = 'a variable'; Key = '*FROM SMS_CollectionSettings*'; Rows = @([pscustomobject]@{ CollectionID = 'XYZ00001' }) }
    ) {
        $f = New-TestFinding -CheckId 'COL-01' -ObjectType 'Collection' -ObjectId 'XYZ00001' -FixScript "Remove-CMCollection -Id 'XYZ00001' -Force"
        $global:HygWql['*FROM SMS_Collection WHERE CollectionID*'] = @([pscustomobject]@{ CollectionID = 'XYZ00001'; MemberCount = 0 })
        (Test-HygieneFindingStillTrue -Finding $f).IsTrue | Should -BeTrue
        $global:HygWql[$Key] = $Rows
        (Test-HygieneFindingStillTrue -Finding $f).IsTrue | Should -BeFalse
    }

    It 'checks a package: PKG-01 is false when the package has a program, a deployment or a task sequence now' -ForEach @(
        @{ Key = '*FROM SMS_Program WHERE PackageID*' }
        @{ Key = '*FROM SMS_DeploymentSummary*' }
        @{ Key = '*FROM SMS_TaskSequencePackageReference_All*' }
    ) {
        $f = New-TestFinding -CheckId 'PKG-01' -ObjectType 'Package' -ObjectId 'MCM00001' -FixScript "Remove-CMPackage -Id 'MCM00001' -Force"
        $global:HygWql['*FROM SMS_Package*'] = @([pscustomobject]@{ PackageID = 'MCM00001'; SourceDate = (Get-Date).AddDays(-900) })
        (Test-HygieneFindingStillTrue -Finding $f).IsTrue | Should -BeTrue
        $global:HygWql[$Key] = @([pscustomobject]@{ PackageID = 'MCM00001' })
        (Test-HygieneFindingStillTrue -Finding $f).IsTrue | Should -BeFalse
    }

    It 'checks a deployment: expired is true, and a deployment with a later expiry is false' {
        $f = New-TestFinding -CheckId 'DPL-01' -ObjectType 'Deployment' -ObjectId 'XYZ00001' -FixScript "Remove-CMApplicationDeployment -DeploymentId '{G1}' -Force" -FixData ([pscustomobject]@{ DeploymentId = '{G1}' })
        $global:HygWql['*FROM SMS_ApplicationAssignment*'] = @([pscustomobject]@{ AssignmentUniqueID = '{G1}'; ExpirationTime = (Get-Date).AddDays(-2) })
        (Test-HygieneFindingStillTrue -Finding $f).IsTrue | Should -BeTrue
        $global:HygWql['*FROM SMS_ApplicationAssignment*'] = @([pscustomobject]@{ AssignmentUniqueID = '{G1}'; ExpirationTime = (Get-Date).AddDays(30) })
        (Test-HygieneFindingStillTrue -Finding $f).IsTrue | Should -BeFalse
    }

    It 'checks a disabled automatic deployment rule: enabled now is false' {
        $f = New-TestFinding -CheckId 'UPD-03' -ObjectType 'ADR' -FixScript "Remove-CMSoftwareUpdateAutoDeploymentRule -Id '16777217' -Force" -FixData ([pscustomobject]@{ AutoDeploymentID = '16777217' })
        $global:HygWql['*FROM SMS_AutoDeployment*'] = @([pscustomobject]@{ AutoDeploymentID = 16777217; AutoDeploymentEnabled = $false })
        (Test-HygieneFindingStillTrue -Finding $f).IsTrue | Should -BeTrue
        $global:HygWql['*FROM SMS_AutoDeployment*'] = @([pscustomobject]@{ AutoDeploymentID = 16777217; AutoDeploymentEnabled = $true })
        (Test-HygieneFindingStillTrue -Finding $f).IsTrue | Should -BeFalse
    }

    Context 'maintenance window (the delete takes a name, so the check needs one window with that name and the saved id)' {
        BeforeEach {
            $script:Mw = New-TestFinding -CheckId 'COL-10' -ObjectType 'MaintenanceWindow' -ObjectId 'XYZ00001|Old' `
                -FixScript "Remove-CMMaintenanceWindow -CollectionId 'XYZ00001' -MaintenanceWindowName 'Old' -DisableWildcardHandling -Force" `
                -FixData ([pscustomobject]@{ CollectionID = 'XYZ00001'; Name = 'Old'; ServiceWindowID = 'W-1' })
            $global:HygEnded = (Get-Date).AddDays(-30)
        }
        AfterAll { Remove-Variable -Name HygEnded -Scope Global -ErrorAction SilentlyContinue }
        It 'says true for one window with the saved id that has ended' {
            Mock Get-CMMaintenanceWindow { [pscustomobject]@{ Name = 'Old'; ServiceWindowID = 'W-1'; RecurrenceType = 1; StartTime = $global:HygEnded; Duration = 60 } } -ModuleName SiteHygieneCommon
            (Test-HygieneFindingStillTrue -Finding $script:Mw).IsTrue | Should -BeTrue
        }
        It 'says false when two windows have the same name' {
            Mock Get-CMMaintenanceWindow {
                [pscustomobject]@{ Name = 'Old'; ServiceWindowID = 'W-1'; RecurrenceType = 1; StartTime = $global:HygEnded; Duration = 60 }
                [pscustomobject]@{ Name = 'Old'; ServiceWindowID = 'W-2'; RecurrenceType = 2; StartTime = $global:HygEnded; Duration = 60 }
            } -ModuleName SiteHygieneCommon
            $r = Test-HygieneFindingStillTrue -Finding $script:Mw
            $r.IsTrue | Should -BeFalse
            $r.Reason | Should -Match 'exactly one'
        }
        It 'says false when the window with that name has another id' {
            Mock Get-CMMaintenanceWindow { [pscustomobject]@{ Name = 'Old'; ServiceWindowID = 'W-9'; RecurrenceType = 1; StartTime = $global:HygEnded; Duration = 60 } } -ModuleName SiteHygieneCommon
            (Test-HygieneFindingStillTrue -Finding $script:Mw).IsTrue | Should -BeFalse
        }
        It 'says false when the window recurs now' {
            Mock Get-CMMaintenanceWindow { [pscustomobject]@{ Name = 'Old'; ServiceWindowID = 'W-1'; RecurrenceType = 3; StartTime = $global:HygEnded; Duration = 60 } } -ModuleName SiteHygieneCommon
            (Test-HygieneFindingStillTrue -Finding $script:Mw).IsTrue | Should -BeFalse
        }
    }
}

Describe 'Invoke-HygieneFix re-check and delete by id' {
    BeforeEach {
        $script:logged = [System.Collections.ArrayList]::new()
        Mock Write-Log { [void]$script:logged.Add(@{ Message = $Message; Level = $Level }) } -ModuleName SiteHygieneCommon
        Mock Get-Location { [PSCustomObject]@{ Provider = [PSCustomObject]@{ Name = 'CMSite' } } } -ModuleName SiteHygieneCommon
        Mock Remove-CMApplication { 'removed' } -ModuleName SiteHygieneCommon
        Mock Remove-CMPackage { 'package removed' } -ModuleName SiteHygieneCommon
        Mock Remove-CMApplicationDeployment { 'deployment removed' } -ModuleName SiteHygieneCommon
        Mock Remove-CMSoftwareUpdateAutoDeploymentRule { 'rule removed' } -ModuleName SiteHygieneCommon
    }

    It 'skips the delete, logs why, and deletes nothing when the finding is false now' {
        Mock Test-HygieneFindingStillTrue { [pscustomobject]@{ IsTrue = $false; Reason = 'The application has a deployment now.' } } -ModuleName SiteHygieneCommon
        $f = New-TestFinding -CheckId 'APP-01' -ObjectId 'ScopeId_A/Application_1' -FixScript "Remove-CMApplication -ModelName 'ScopeId_A/Application_1' -Force"
        $r = Invoke-HygieneFix -Finding $f -Confirm:$false
        $r.Success | Should -BeFalse
        $r.Skipped | Should -BeTrue
        $r.ErrorMessage | Should -Match 'deployment now'
        Should -Invoke Remove-CMApplication -ModuleName SiteHygieneCommon -Times 0 -Exactly
        @($script:logged | Where-Object { $_.Level -eq 'WARN' -and $_.Message -like 'Fix SKIPPED*deployment now*' }).Count | Should -Be 1
    }

    It 'skips the delete when the re-check cannot run (a failed query)' {
        Mock Invoke-CMWmiQuery { throw 'The provider is down.' } -ModuleName SiteHygieneCommon
        $f = New-TestFinding -CheckId 'APP-01' -ObjectId 'ScopeId_A/Application_1' -FixScript "Remove-CMApplication -ModelName 'ScopeId_A/Application_1' -Force"
        $r = Invoke-HygieneFix -Finding $f -Confirm:$false
        $r.Skipped | Should -BeTrue
        Should -Invoke Remove-CMApplication -ModuleName SiteHygieneCommon -Times 0 -Exactly
    }

    It 'runs the delete when the finding is still true, with the model name and without a name' {
        Mock Test-HygieneFindingStillTrue { [pscustomobject]@{ IsTrue = $true; Reason = 'ok' } } -ModuleName SiteHygieneCommon
        $one = [PSCustomObject]@{ CI_ID = 7; ModelName = 'ScopeId_A/Application_1'; Name = 'Same Name'; IsDeployed = $false; IsExpired = $false; IsSuperseded = $false; IsSuperseding = $false; PackageID = ''; DateCreated = (Get-Date).AddDays(-400) }
        $two = [PSCustomObject]@{ CI_ID = 8; ModelName = 'ScopeId_A/Application_2'; Name = 'Same Name'; IsDeployed = $false; IsExpired = $false; IsSuperseded = $false; IsSuperseding = $false; PackageID = ''; DateCreated = (Get-Date).AddDays(-400) }
        $data = [PSCustomObject]@{ Applications = @($one, $two); TaskSequences = @(); DependencyTargetCIIDs = @() }
        $found = @(Test-HygAppNoReferences -Data $data)
        $found.Count | Should -Be 2
        $r = Invoke-HygieneFix -Finding $found[1] -Confirm:$false
        $r.Success | Should -BeTrue
        Should -Invoke Remove-CMApplication -ModuleName SiteHygieneCommon -Times 1 -Exactly -ParameterFilter { $ModelName -eq 'ScopeId_A/Application_2' -and -not $Name }
    }

    It 'deletes a package by id, an expired deployment by deployment id and a disabled rule by rule id' {
        Mock Test-HygieneFindingStillTrue { [pscustomobject]@{ IsTrue = $true; Reason = 'ok' } } -ModuleName SiteHygieneCommon
        $pkgData = [pscustomobject]@{ Programs = @(); Deployments = @(); TaskSequences = @(); Packages = @([pscustomobject]@{ PackageID = 'MCM00010'; Name = 'Dup' }) }
        $pkg = @(Test-HygPackageUnused -Data $pkgData)[0]
        $dplData = [pscustomobject]@{ AppDeployments = @([pscustomobject]@{ ApplicationName = 'Dup'; CollectionName = 'C'; TargetCollectionID = 'XYZ00001'; ExpirationTime = (Get-Date).AddDays(-3); AssignmentUniqueID = '{G-1}' }) }
        $dpl = @(Test-HygDeploymentExpired -Data $dplData)[0]
        $adrData = [pscustomobject]@{ AutoDeploymentRules = @([pscustomobject]@{ Name = 'Dup'; AutoDeploymentID = '16777217'; AutoDeploymentEnabled = $false; LastRunTime = $null; LastErrorCode = 0 }) }
        $adr = @(Test-HygAdrChecks -Data $adrData | Where-Object { $_.Evidence -like '*disabled*' })[0]
        (Invoke-HygieneFix -Finding $pkg -Confirm:$false).Success | Should -BeTrue
        (Invoke-HygieneFix -Finding $dpl -Confirm:$false).Success | Should -BeTrue
        (Invoke-HygieneFix -Finding $adr -Confirm:$false).Success | Should -BeTrue
        Should -Invoke Remove-CMPackage -ModuleName SiteHygieneCommon -Times 1 -Exactly -ParameterFilter { $Id -eq 'MCM00010' -and -not $Name }
        Should -Invoke Remove-CMApplicationDeployment -ModuleName SiteHygieneCommon -Times 1 -Exactly -ParameterFilter { $DeploymentId -eq '{G-1}' }
        Should -Invoke Remove-CMSoftwareUpdateAutoDeploymentRule -ModuleName SiteHygieneCommon -Times 1 -Exactly -ParameterFilter { $Id -eq '16777217' }
    }

    It 'writes the application id, not the name, into the deployment removal of APP-02' {
        $app = [PSCustomObject]@{ CI_ID = 7; ModelName = 'ScopeId_A/Application_1'; Name = 'Same Name'; IsDeployed = $true; IsExpired = $true; IsSuperseded = $false; IsSuperseding = $false; PackageID = ''; DateCreated = (Get-Date).AddDays(-400) }
        $retired = @(Test-HygAppRetiredDeployed -Data ([pscustomobject]@{ Applications = @($app) }))[0]
        $retired.FixScript | Should -Match 'Get-CMApplicationDeployment -SmsObjectId 7 '
        $retired.FixScript | Should -Match 'Remove-CMApplicationDeployment -DeploymentId \$_\.AssignmentUniqueID'
        $retired.FixScript | Should -Not -Match 'Same Name'
    }

    It 'gives a comment, not a name-based delete, when the scan has no deployment id' {
        $dplData = [pscustomobject]@{ AppDeployments = @([pscustomobject]@{ ApplicationName = 'Dup'; CollectionName = 'C'; TargetCollectionID = 'XYZ00001'; ExpirationTime = (Get-Date).AddDays(-3) }) }
        $f = @(Test-HygDeploymentExpired -Data $dplData)[0]
        Test-HygieneFixExecutable -FixScript $f.FixScript | Should -BeFalse
    }

    It 'checks again before a later statement that deletes (APP-08 shape) and stops at a false check' {
        $global:HygCalls = 0
        Mock Test-HygieneFindingStillTrue { $global:HygCalls++; [pscustomobject]@{ IsTrue = ($global:HygCalls -lt 2); Reason = 'The application has a deployment now.' } } -ModuleName SiteHygieneCommon
        $f = New-TestFinding -CheckId 'APP-08' -ObjectId 'S/Application_1' -FixScript "Remove-CMPackage -Id 'P1' -Force`r`nRemove-CMApplication -ModelName 'S/Application_1' -Force"
        $r = Invoke-HygieneFix -Finding $f -Confirm:$false
        $r.Skipped | Should -BeTrue
        Should -Invoke Remove-CMPackage -ModuleName SiteHygieneCommon -Times 1 -Exactly
        Should -Invoke Remove-CMApplication -ModuleName SiteHygieneCommon -Times 0 -Exactly
        Should -Invoke Test-HygieneFindingStillTrue -ModuleName SiteHygieneCommon -Times 1 -Exactly -ParameterFilter { $BeforeDelete }
        Remove-Variable -Name HygCalls -Scope Global -ErrorAction SilentlyContinue
    }
}

Describe 'Maintenance window delete in one statement (COL-10)' {
    BeforeAll {
        $windowData = [pscustomobject]@{
            Collections        = @([pscustomobject]@{ CollectionID = 'XYZ00001'; Name = 'Servers' })
            MaintenanceWindows = @([pscustomobject]@{ CollectionID = 'XYZ00001'; Name = 'Old'; ServiceWindowID = 'W-1'; RecurrenceType = 1; StartTime = (Get-Date).AddDays(-40); Duration = 60 })
        }
        $script:Col10 = @(Test-HygMaintenanceWindowExpired -Data $windowData)[0]
    }
    BeforeEach {
        Mock Write-Log { } -ModuleName SiteHygieneCommon
        Mock Get-Location { [PSCustomObject]@{ Provider = [PSCustomObject]@{ Name = 'CMSite' } } } -ModuleName SiteHygieneCommon
        Mock Test-HygieneFindingStillTrue { [pscustomobject]@{ IsTrue = $true; Reason = 'ok' } } -ModuleName SiteHygieneCommon
        Mock Remove-CMMaintenanceWindow { 'window removed' } -ModuleName SiteHygieneCommon
    }

    It 'puts the read, the id compare and the delete into one top-level statement' {
        $ast = [System.Management.Automation.Language.Parser]::ParseInput([string]$script:Col10.FixScript, [ref]$null, [ref]$null)
        @($ast.EndBlock.Statements).Count | Should -Be 1
        $script:Col10.FixScript | Should -Match 'Get-CMMaintenanceWindow .*ServiceWindowID.*Remove-CMMaintenanceWindow'
    }

    It 'deletes when exactly one window has the name and the saved id' {
        Mock Get-CMMaintenanceWindow { [pscustomobject]@{ Name = 'Old'; ServiceWindowID = 'W-1' } } -ModuleName SiteHygieneCommon
        (Invoke-HygieneFix -Finding $script:Col10 -Confirm:$false).Success | Should -BeTrue
        Should -Invoke Remove-CMMaintenanceWindow -ModuleName SiteHygieneCommon -Times 1 -Exactly -ParameterFilter { $CollectionId -eq 'XYZ00001' -and $MaintenanceWindowName -eq 'Old' }
    }

    It 'deletes nothing when a window with the same name and another id has come in between' {
        Mock Get-CMMaintenanceWindow {
            [pscustomobject]@{ Name = 'Old'; ServiceWindowID = 'W-1' }
            [pscustomobject]@{ Name = 'Old'; ServiceWindowID = 'W-2' }
        } -ModuleName SiteHygieneCommon
        $r = Invoke-HygieneFix -Finding $script:Col10 -Confirm:$false
        $r.Success | Should -BeFalse
        $r.ErrorMessage | Should -Match 'not the window of the scan'
        Should -Invoke Remove-CMMaintenanceWindow -ModuleName SiteHygieneCommon -Times 0 -Exactly
    }

    It 'deletes nothing when the one window with the name has another id' {
        Mock Get-CMMaintenanceWindow { [pscustomobject]@{ Name = 'Old'; ServiceWindowID = 'W-9' } } -ModuleName SiteHygieneCommon
        (Invoke-HygieneFix -Finding $script:Col10 -Confirm:$false).Success | Should -BeFalse
        Should -Invoke Remove-CMMaintenanceWindow -ModuleName SiteHygieneCommon -Times 0 -Exactly
    }
}

Describe 'Stop flag of the fix batch' {
    BeforeEach {
        $script:logged = [System.Collections.ArrayList]::new()
        Mock Write-Log { [void]$script:logged.Add(@{ Message = $Message; Level = $Level }) } -ModuleName SiteHygieneCommon
        Mock Get-Location { [PSCustomObject]@{ Provider = [PSCustomObject]@{ Name = 'CMSite' } } } -ModuleName SiteHygieneCommon
        Mock Test-HygieneFindingStillTrue { [pscustomobject]@{ IsTrue = $true; Reason = 'ok' } } -ModuleName SiteHygieneCommon
        Mock Remove-CMPackage { 'package removed' } -ModuleName SiteHygieneCommon
        Mock Remove-CMCollection { 'collection removed' } -ModuleName SiteHygieneCommon
        $global:HygTestState = $null
    }
    AfterAll { Remove-Variable -Name HygTestState -Scope Global -ErrorAction SilentlyContinue }

    It 'ends between statements, runs no later statement and logs the interrupted fix' {
        $global:HygTestState = [hashtable]::Synchronized(@{ Stop = $false })
        Mock Remove-CMPackage { $global:HygTestState['Stop'] = $true; 'first removed' } -ModuleName SiteHygieneCommon
        $f = New-TestFinding -CheckId 'PKG-01' -ObjectType 'Package' -ObjectId 'P1' -Name 'Pkg' -FixScript "Remove-CMPackage -Id 'P1' -Force`r`nRemove-CMCollection -Id 'XYZ00001' -Force"
        $r = Invoke-HygieneFix -Finding $f -State $global:HygTestState -Confirm:$false
        $r.Success | Should -BeFalse
        $r.Interrupted | Should -BeTrue
        $r.ErrorMessage | Should -Match 'before statement 2 of 2'
        Should -Invoke Remove-CMPackage -ModuleName SiteHygieneCommon -Times 1 -Exactly
        Should -Invoke Remove-CMCollection -ModuleName SiteHygieneCommon -Times 0 -Exactly
        @($script:logged | Where-Object { $_.Message -like 'Fix INTERRUPTED [[]PKG-01] Pkg*' }).Count | Should -Be 1
    }

    It 'ends between fixes: the fix in work ends, no later fix starts, each finding has a result' {
        $global:HygTestState = [hashtable]::Synchronized(@{ Stop = $false })
        Mock Remove-CMPackage { $global:HygTestState['Stop'] = $true; 'removed' } -ModuleName SiteHygieneCommon
        $a = New-TestFinding -CheckId 'PKG-01' -ObjectType 'Package' -ObjectId 'P1' -Name 'A' -FixScript "Remove-CMPackage -Id 'P1' -Force"
        $b = New-TestFinding -CheckId 'PKG-01' -ObjectType 'Package' -ObjectId 'P2' -Name 'B' -FixScript "Remove-CMPackage -Id 'P2' -Force"
        $c = New-TestFinding -CheckId 'COL-01' -ObjectType 'Collection' -ObjectId 'XYZ00001' -Name 'C' -FixScript "Remove-CMCollection -Id 'XYZ00001' -Force"
        $results = Invoke-HygieneFixBatch -Finding @($a, $b, $c) -State $global:HygTestState -Confirm:$false
        $results.Count | Should -Be 3
        $results[$a.SuppressKey].Success | Should -BeTrue
        $results[$b.SuppressKey].Success | Should -BeFalse
        $results[$b.SuppressKey].ErrorMessage | Should -BeLike 'Not run:*'
        $results[$c.SuppressKey].ErrorMessage | Should -BeLike 'Not run:*'
        $global:HygTestState['Stopped'] | Should -BeTrue
        Should -Invoke Remove-CMPackage -ModuleName SiteHygieneCommon -Times 1 -Exactly
        Should -Invoke Remove-CMCollection -ModuleName SiteHygieneCommon -Times 0 -Exactly
        @($script:logged | Where-Object { $_.Message -like 'Fix batch stopped by the user*' }).Count | Should -Be 1
    }

    It 'runs every fix when the flag stays off' {
        $global:HygTestState = [hashtable]::Synchronized(@{ Stop = $false })
        $a = New-TestFinding -CheckId 'PKG-01' -ObjectType 'Package' -ObjectId 'P1' -Name 'A' -FixScript "Remove-CMPackage -Id 'P1' -Force"
        $c = New-TestFinding -CheckId 'COL-01' -ObjectType 'Collection' -ObjectId 'XYZ00001' -Name 'C' -FixScript "Remove-CMCollection -Id 'XYZ00001' -Force"
        $results = Invoke-HygieneFixBatch -Finding @($a, $c) -State $global:HygTestState -Confirm:$false
        $results[$a.SuppressKey].Success | Should -BeTrue
        $results[$c.SuppressKey].Success | Should -BeTrue
        $global:HygTestState['Stopped'] | Should -BeNullOrEmpty
    }

    It 'starts no fix when the flag is on before the batch' {
        $global:HygTestState = [hashtable]::Synchronized(@{ Stop = $true })
        $a = New-TestFinding -CheckId 'PKG-01' -ObjectType 'Package' -ObjectId 'P1' -Name 'A' -FixScript "Remove-CMPackage -Id 'P1' -Force"
        $results = Invoke-HygieneFixBatch -Finding @($a) -State $global:HygTestState -Confirm:$false
        $results[$a.SuppressKey].ErrorMessage | Should -BeLike 'Not run:*'
        Should -Invoke Remove-CMPackage -ModuleName SiteHygieneCommon -Times 0 -Exactly
    }

    It 'reports a running fix, and only a running fix, so that the window cannot close' {
        foreach ($text in @(Get-ScriptFunctionText -Path (Join-Path $script:AppRoot 'start-sitehygiene.ps1') -Name 'Test-FixRunning')) { . ([scriptblock]::Create($text)) }
        function Add-LogLine { param($Text, $Level) $null = $Text, $Level }
        function Set-StatusText { param($Text) $null = $Text }
        $script:BgPowerShell = [pscustomobject]@{}
        $script:BgKind = 'Fix'
        Test-FixRunning -Action 'Close' | Should -BeTrue
        $script:BgKind = 'Scan'
        Test-FixRunning -Action 'Close' | Should -BeFalse
        $script:BgPowerShell = $null
        $script:BgKind = 'Fix'
        Test-FixRunning -Action 'Close' | Should -BeFalse
        $script:BgKind = ''
    }

    It 'cancels the Closing event of the window while a fix runs, and tears nothing down' {
        foreach ($text in @(Get-ScriptFunctionText -Path (Join-Path $script:AppRoot 'start-sitehygiene.ps1') -Name 'Test-FixRunning')) { . ([scriptblock]::Create($text)) }
        function Add-LogLine { param($Text, $Level) $null = $Text, $Level }
        function Set-StatusText { param($Text) $null = $Text }
        $script:Disposed = 0
        # The stub has the name of the start script function that the Closing handler calls.
        function Dispose-BgWork {
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseApprovedVerbs', '', Justification = 'Stub with the name of the start script function.')]
            param()
            $script:Disposed++
        }
        $body = Get-EventHandlerBlock -Path (Join-Path $script:AppRoot 'start-sitehygiene.ps1') -Target '$window' -EventName 'Add_Closing'
        $handler = [scriptblock]::Create($body)
        $script:BgPowerShell = [pscustomobject]@{}
        $script:BgKind = 'Fix'
        $e = [pscustomobject]@{ Cancel = $false }
        & $handler $null $e
        $e.Cancel | Should -BeTrue
        $script:Disposed | Should -Be 0
        $script:BgPowerShell = $null
        $script:BgKind = ''
    }

    Context 'Cancel on the progress overlay' {
        BeforeAll {
            $script:CancelBody = Get-EventHandlerBlock -Path (Join-Path $script:AppRoot 'start-sitehygiene.ps1') -Target '$btnCancelScan' -EventName 'Add_Click'
        }
        BeforeEach {
            $script:Logged = New-Object System.Collections.Generic.List[string]
            $script:Resets = 0
            function Reset-BgConnection { $script:Resets++ }
            function Add-LogLine { param($Text, $Level) $null = $Level; $script:Logged.Add([string]$Text) }
            function Set-StatusText { param($Text) $null = $Text }
            function Start-AutoRefreshIfEnabled { }
            $btnCancelScan = [pscustomobject]@{ IsEnabled = $true }
            $txtProgressStep = [pscustomobject]@{ Text = '' }
            $script:BgPowerShell = [pscustomobject]@{}
        }
        AfterEach { $script:BgPowerShell = $null; $script:BgKind = ''; $script:BgState = $null }

        It 'sets the stop flag of a fix batch and keeps the runspace' {
            $script:BgKind = 'Fix'
            $script:BgState = [hashtable]::Synchronized(@{ Stop = $false; Stopped = $false })
            & ([scriptblock]::Create($script:CancelBody))
            $script:BgState['Stop'] | Should -BeTrue
            $script:Resets | Should -Be 0
            $btnCancelScan.IsEnabled | Should -BeFalse
            $txtProgressStep.Text | Should -BeLike 'Stopping after the current step*'
        }

        It 'resets the connection of a scan and sets no stop flag' {
            $script:BgKind = 'Scan'
            $script:BgState = [hashtable]::Synchronized(@{ Stop = $false })
            & ([scriptblock]::Create($script:CancelBody))
            $script:BgState['Stop'] | Should -BeFalse
            $script:Resets | Should -Be 1
        }
    }
}

Describe 'Every delete command of a fix script has a re-check' {
    It 'matches each Remove-CM command of the module source, or lists it as one that deletes nothing' {
        $src = [System.IO.File]::ReadAllText((Join-Path $script:AppRoot 'Module\SiteHygieneCommon.psm1'))
        $pattern = InModuleScope SiteHygieneCommon { $script:HygDeleteCmdletPattern }
        # These remove a rule inside an application, or they stand in guidance text. The finding checks that use them have
        # their own re-check through the revision cleanup statement, or they are display-only.
        $notDeletes = @('Remove-CMDeploymentTypeDependency', 'Remove-CMDeploymentTypeSupersedence', 'Remove-CMDevice')
        $names = [regex]::Matches($src, 'Remove-CM[A-Za-z]+') | ForEach-Object { $_.Value } | Sort-Object -Unique
        $names.Count | Should -BeGreaterThan 5
        $missing = @($names | Where-Object { $_ -notmatch $pattern -and $_ -notin $notDeletes })
        $missing | Should -BeNullOrEmpty -Because 'a delete command outside the pattern runs with no re-check'
    }

    It 'has no .Delete( call in a fix script' {
        $src = [System.IO.File]::ReadAllText((Join-Path $script:AppRoot 'Module\SiteHygieneCommon.psm1'))
        $src | Should -Not -Match '(?i)-FixScript[^\r\n]*\.Delete\('
    }

    It 'checks the old revisions of an application before APP-05 deletes them' {
        $f = New-TestFinding -CheckId 'APP-05' -ObjectId 'ScopeId_X/Application_1' -FixScript 'Remove-CMApplicationRevisionHistory -Id 5 -Revision 1 -Force'
        Mock Invoke-CMWmiQuery { @() } -ModuleName SiteHygieneCommon
        $r = Test-HygieneFindingStillTrue -Finding $f
        $r.IsTrue | Should -BeFalse
        $r.Reason | Should -Match 'no old revision'
    }

    It 'does not run a revision cleanup of SUP-04 when the application is gone' {
        $f = New-TestFinding -CheckId 'SUP-04' -ObjectType 'Supersedence' -ObjectId 'ScopeId_X/Application_1' -FixScript "Remove-CMApplicationRevisionHistory -Id 5 -Revision 1 -Force"
        Mock Invoke-CMWmiQuery { @() } -ModuleName SiteHygieneCommon
        (Test-HygieneFindingStillTrue -Finding $f).IsTrue | Should -BeFalse
    }
}

Describe 'SQL certificate trust default (G2-08)' {
    It 'defaults SqlTrustServerCertificate to false and records no choice' {
        $d = Get-HygienePreferenceDefault
        $d.SqlTrustServerCertificate | Should -BeFalse
        $d.SqlTrustCertificateChosen | Should -BeFalse
    }

    Context 'saved prefs' {
        BeforeEach { $script:PrefsFile = Join-Path $TestDrive ('p{0}.json' -f [guid]::NewGuid().ToString('N')) }
        It 'reads a missing key as false' {
            Set-Content -LiteralPath $script:PrefsFile -Value '{"SiteCode":"ABC"}'
            (Read-HygienePreference -Path $script:PrefsFile -Site $null).SqlTrustServerCertificate | Should -BeFalse
        }
        It 'reads a saved true with no recorded choice as false (the old default was saved with it)' {
            Set-Content -LiteralPath $script:PrefsFile -Value '{"SiteCode":"ABC","SqlTrustServerCertificate":true}'
            (Read-HygienePreference -Path $script:PrefsFile -Site $null).SqlTrustServerCertificate | Should -BeFalse
        }
        It 'keeps a saved true that Options recorded as a choice' {
            Set-Content -LiteralPath $script:PrefsFile -Value '{"SiteCode":"ABC","SqlTrustServerCertificate":true,"SqlTrustCertificateChosen":true}'
            (Read-HygienePreference -Path $script:PrefsFile -Site $null).SqlTrustServerCertificate | Should -BeTrue
        }
        It 'logs one warning when it reads a saved true with no recorded choice as false, and tells where to select the box again' {
            $script:logged = [System.Collections.ArrayList]::new()
            Mock Write-Log { [void]$script:logged.Add(@{ Message = $Message; Level = $Level }) } -ModuleName SiteHygieneCommon
            InModuleScope SiteHygieneCommon { $script:HygieneTrustResetLogged = $false }
            Set-Content -LiteralPath $script:PrefsFile -Value '{"SiteCode":"ABC","SqlTrustServerCertificate":true}'
            [void](Read-HygienePreference -Path $script:PrefsFile -Site $null)
            [void](Read-HygienePreference -Path $script:PrefsFile -Site $null)
            $warn = @($script:logged | Where-Object { $_.Level -eq 'WARN' -and $_.Message -like '*Select the box again in Options*' })
            $warn.Count | Should -Be 1
        }
        It 'logs no warning for a prefs file with no saved trust' {
            $script:logged = [System.Collections.ArrayList]::new()
            Mock Write-Log { [void]$script:logged.Add(@{ Message = $Message; Level = $Level }) } -ModuleName SiteHygieneCommon
            InModuleScope SiteHygieneCommon { $script:HygieneTrustResetLogged = $false }
            Set-Content -LiteralPath $script:PrefsFile -Value '{"SiteCode":"ABC"}'
            [void](Read-HygienePreference -Path $script:PrefsFile -Site $null)
            @($script:logged | Where-Object { $_.Message -like '*Select the box again*' }).Count | Should -Be 0
        }
        It 'keeps a saved false' {
            Set-Content -LiteralPath $script:PrefsFile -Value '{"SqlTrustServerCertificate":false,"SqlTrustCertificateChosen":true}'
            (Read-HygienePreference -Path $script:PrefsFile -Site $null).SqlTrustServerCertificate | Should -BeFalse
        }
    }

    It 'builds the connection string with Encrypt on and TrustServerCertificate off by default' {
        $cs = InModuleScope SiteHygieneLive { New-HygieneSqlConnectionString -SQLServer 'sql01' -SiteCode 'MCM' }
        $b = New-Object System.Data.SqlClient.SqlConnectionStringBuilder -ArgumentList $cs
        $b.Encrypt | Should -BeTrue
        $b.TrustServerCertificate | Should -BeFalse
        $b.InitialCatalog | Should -Be 'CM_MCM'
        $cs | Should -Not -Match '(?i)password|pwd'
    }

    It 'turns TrustServerCertificate on in the connection string only when asked' {
        $cs = InModuleScope SiteHygieneLive { New-HygieneSqlConnectionString -SQLServer 'sql01' -SiteCode 'MCM' -TrustServerCertificate $true }
        $b = New-Object System.Data.SqlClient.SqlConnectionStringBuilder -ArgumentList $cs
        $b.TrustServerCertificate | Should -BeTrue
        $b.Encrypt | Should -BeTrue
    }

    It 'leaves TrustServerCertificate out of the Invoke-Sqlcmd parameters by default and passes it when the setting is on' {
        $off = InModuleScope SiteHygieneLive { New-HygieneSqlParameter -SQLServer 's' -SiteCode 'ABC' -Query 'q' }
        $off.ContainsKey('TrustServerCertificate') | Should -BeFalse
        $on = InModuleScope SiteHygieneLive { New-HygieneSqlParameter -SQLServer 's' -SiteCode 'ABC' -Query 'q' -TrustServerCertificate $true }
        $on.ContainsKey('TrustServerCertificate') | Should -BeTrue
    }

    It 'names the certificate problem and the Options setting for a certificate failure' {
        $ex = New-Object System.InvalidOperationException 'A connection was successfully established with the server, but then an error occurred during the login process. (provider: SSL Provider, error: 0 - The certificate chain was issued by an authority that is not trusted.)'
        $text = InModuleScope SiteHygieneLive -Parameters @{ Ex = $ex } { Get-HygieneSqlCertificateMessage -Exception $Ex -Server 'sql01' }
        $text | Should -Match 'SQL Server certificate'
        $text | Should -Match 'Trust the SQL Server Certificate in Options'
    }

    It 'gives no certificate text for another failure' {
        $ex = New-Object System.InvalidOperationException 'Login failed for user.'
        (InModuleScope SiteHygieneLive -Parameters @{ Ex = $ex } { Get-HygieneSqlCertificateMessage -Exception $Ex }) | Should -Be ''
    }

    It 'throws the certificate text when the query fails because of the certificate' {
        Mock Write-Log { } -ModuleName SiteHygieneLive
        Mock Invoke-Sqlcmd { throw 'SSL Provider, error: 0 - The certificate chain was issued by an authority that is not trusted.' } -ModuleName SiteHygieneLive
        $err = $null
        try { InModuleScope SiteHygieneLive { Invoke-HygieneSqlQuery -SQLServer 'sql01' -SiteCode 'MCM' -Query 'SELECT 1' } } catch { $err = $_ }
        $err | Should -Not -BeNullOrEmpty
        $err.Exception.Message | Should -Match 'Trust the SQL Server Certificate in Options'
    }

    It 'shows the certificate text in the log when the connection test fails' {
        $script:logged = [System.Collections.ArrayList]::new()
        Mock Write-Log { [void]$script:logged.Add(@{ Message = $Message; Level = $Level }) } -ModuleName SiteHygieneLive
        Mock Invoke-Sqlcmd { throw 'SSL Provider, error: 0 - The certificate chain was issued by an authority that is not trusted.' } -ModuleName SiteHygieneLive
        Test-SQLConnection -SQLServer 'sql01' -SiteCode 'MCM' | Should -BeFalse
        @($script:logged | Where-Object { $_.Level -eq 'ERROR' -and $_.Message -like '*Trust the SQL Server Certificate in Options*' }).Count | Should -BeGreaterThan 0
    }
}
