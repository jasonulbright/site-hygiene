#Requires -Modules Pester
# The distribution point options (DPT-03 LEDBAT, DPT-04 content validation), the software update point services
# (UPD-06), their fixes, and the rule that the optional areas run only when they are named.

BeforeAll {
    . "$PSScriptRoot\TestHelpers.ps1"
    Import-AppModule
    $script:Stubs = @(New-CmStub -Name 'Invoke-CMWmiQuery')
    $script:Stubs += New-CmStub -Name 'Invoke-CMWmiMethod' -Definition { [CmdletBinding()] param($ClassName, $MethodName, $Parameter) }

    function New-Dp {
        param([string]$Name = 'DP01.contoso.com', [bool]$Ledbat = $false, [bool]$Scheduled = $false, [string]$ResourceType = 'Windows NT Server')
        [pscustomobject]@{ Name = $Name; NALPath = "NAL-$Name"; SiteCode = 'ABC'; ResourceType = $ResourceType; LedbatEnabled = $Ledbat; ValidationScheduled = $Scheduled }
    }

    function New-ServiceRow {
        param([string]$Name, [string]$State = 'Running', [string]$StartMode = 'Auto')
        [pscustomobject]@{ Name = $Name; DisplayName = $Name; State = $State; StartMode = $StartMode }
    }

    function New-SupData {
        param([object[]]$Service = @(), [string]$ReadError = '')
        [pscustomobject]@{ SoftwareUpdatePointServices = @([pscustomobject]@{ ServerName = 'SUP01.contoso.com'; Services = $Service; ReadError = $ReadError }) }
    }
}

AfterAll { Remove-CmStub -Name $script:Stubs }

Describe 'Optional scan areas' {
    It 'leaves LEDBAT and content validation out of a scan that names no area' {
        $data = [pscustomobject]@{ DistributionPointSettings = @(New-Dp); DistributionPointContent = @([pscustomobject]@{ PackageID = 'ABC00001'; NALPath = 'NAL-DP01.contoso.com' }) }
        @(Get-HygieneRequiredDataset) | Should -Not -Contain 'DistributionPointSettings'
        @(Invoke-HygieneScan -Data $data | Where-Object CheckId -in 'DPT-03', 'DPT-04').Count | Should -Be 0
    }

    It 'runs an optional area that is named' {
        $data = [pscustomobject]@{ DistributionPointSettings = @(New-Dp); DistributionPointContent = @() }
        @(Invoke-HygieneScan -Data $data -Scopes 'DpLedbat').CheckId | Should -Be 'DPT-03'
    }

    It 'selects each area that is not optional for empty prefs' {
        $s = Resolve-HygieneScanSelection -Prefs @{ ScanScopes = @(); OptionalScanScopes = @() }
        $s.IsFull | Should -BeTrue
        $s.Scopes | Should -Contain 'SoftwareUpdatePoints'
        $s.Scopes | Should -Not -Contain 'DpLedbat'
        $s.Scopes | Should -Not -Contain 'DpContentValidation'
    }

    It 'adds the optional areas that are turned on and stays a full scan' {
        $s = Resolve-HygieneScanSelection -Prefs @{ ScanScopes = @(); OptionalScanScopes = @('DpContentValidation') }
        $s.IsFull | Should -BeTrue
        $s.Scopes | Should -Contain 'DpContentValidation'
        $s.Optional | Should -Be 'DpContentValidation'
    }

    It 'is not a full scan when an area that is not optional is left out' {
        (Resolve-HygieneScanSelection -Prefs @{ ScanScopes = @('Applications') }).IsFull | Should -BeFalse
    }

    It 'names the checks of the optional areas' {
        @(Get-HygieneOptionalCheckId | Sort-Object) | Should -Be @('DPT-03', 'DPT-04')
    }
}

Describe 'DPT-03 distribution point without LEDBAT' {
    It 'reports a Windows distribution point with LEDBAT off and writes the supported cmdlet' {
        $f = @(Test-HygDistributionPointLedbat -Data ([pscustomobject]@{ DistributionPointSettings = @(New-Dp) }))
        $f.Count | Should -Be 1
        $f[0].Severity | Should -Be 'Info'
        $f[0].FixScript | Should -Be "Set-CMDistributionPoint -SiteSystemServerName 'DP01.contoso.com' -SiteCode 'ABC' -EnableLedbat `$true -ErrorAction Stop"
    }

    It 'skips a distribution point with LEDBAT on and a cloud distribution point' {
        $data = [pscustomobject]@{ DistributionPointSettings = @((New-Dp -Ledbat $true), (New-Dp -ResourceType 'Windows Azure')) }
        @(Test-HygDistributionPointLedbat -Data $data).Count | Should -Be 0
    }

    It 'changes nothing with -WhatIf' {
        Mock Write-Log {} -ModuleName SiteHygieneCommon
        Mock Get-Location { [pscustomobject]@{ Provider = [pscustomobject]@{ Name = 'CMSite' } } } -ModuleName SiteHygieneCommon
        $stub = New-CmStub -Name 'Set-CMDistributionPoint' -Definition { [CmdletBinding()] param($SiteSystemServerName, $SiteCode, $EnableLedbat) throw 'must not run' }
        try {
            $f = @(Test-HygDistributionPointLedbat -Data ([pscustomobject]@{ DistributionPointSettings = @(New-Dp) }))[0]
            $r = Invoke-HygieneFix -Finding $f -WhatIf
            $r.Success | Should -BeFalse
            $r.ErrorMessage | Should -Match 'WhatIf'
        }
        finally { Remove-CmStub -Name $stub }
    }
}

Describe 'DPT-04 distribution point content validation' {
    It 'reports a distribution point with content and states the schedule' {
        $data = [pscustomobject]@{
            DistributionPointSettings = @((New-Dp -Scheduled $true), (New-Dp -Name 'DP02.contoso.com'))
            DistributionPointContent  = @([pscustomobject]@{ PackageID = 'ABC00001'; NALPath = 'NAL-DP01.contoso.com' }, [pscustomobject]@{ PackageID = 'ABC00002'; NALPath = 'NAL-DP01.contoso.com' })
        }
        $f = @(Test-HygDistributionPointValidation -Data $data)
        $f.Count | Should -Be 1
        $f[0].Evidence | Should -Match '2 content item\(s\).*schedule is on'
        $f[0].FixScript | Should -Be "Start-HygieneContentValidation -ServerName 'DP01.contoso.com'"
    }

    Context 'the fix' {
        BeforeEach {
            Mock Write-Log {} -ModuleName SiteHygieneCommon
            Mock Invoke-CMWmiQuery {
                if ($Query -match 'SMS_DistributionPointInfo') { return [pscustomobject]@{ ServerName = '\\DP01.contoso.com'; NALPath = 'NAL1' } }
                [pscustomobject]@{ PackageID = 'ABC00001'; ServerNALPath = 'NAL1' }
                [pscustomobject]@{ PackageID = 'ABC00002'; ServerNALPath = 'NAL1' }
                [pscustomobject]@{ PackageID = 'ABC00003'; ServerNALPath = 'NAL2' }
            } -ModuleName SiteHygieneCommon
            Mock Invoke-CMWmiMethod { [pscustomobject]@{ ReturnValue = 0 } } -ModuleName SiteHygieneCommon
        }

        It 'calls VerifyPackage once for each content item of that distribution point' {
            Start-HygieneContentValidation -ServerName 'DP01.contoso.com' | Should -Match '2 content item'
            Should -Invoke Invoke-CMWmiMethod -ModuleName SiteHygieneCommon -Times 2 -Exactly
        }

        It 'calls nothing with -WhatIf' {
            Start-HygieneContentValidation -ServerName 'DP01.contoso.com' -WhatIf
            Should -Invoke Invoke-CMWmiMethod -ModuleName SiteHygieneCommon -Times 0 -Exactly
        }

        It 'goes on after a refused item and then fails' {
            Mock Invoke-CMWmiMethod { [pscustomobject]@{ ReturnValue = 5 } } -ModuleName SiteHygieneCommon
            { Start-HygieneContentValidation -ServerName 'DP01.contoso.com' } | Should -Throw '*refused the validation of 2 of 2*'
        }

        It 'fails for a server that is not a distribution point' {
            { Start-HygieneContentValidation -ServerName 'OTHER.contoso.com' } | Should -Throw '*was not found*'
        }
    }
}

Describe 'UPD-06 software update point services' {
    It 'reports nothing when the services run' {
        @(Test-HygSoftwareUpdatePointService -Data (New-SupData -Service @((New-ServiceRow 'WsusService'), (New-ServiceRow 'W3SVC')))).Count | Should -Be 0
    }

    It 'reports stopped services in one finding and names them in the fix' {
        $f = @(Test-HygSoftwareUpdatePointService -Data (New-SupData -Service @((New-ServiceRow 'WsusService' 'Stopped'), (New-ServiceRow 'W3SVC' 'Stopped' 'Manual'))))
        $f.Count | Should -Be 1
        $f[0].Severity | Should -Be 'Error'
        $f[0].FixScript | Should -Be "Start-HygieneSoftwareUpdatePointService -ServerName 'SUP01.contoso.com' -ServiceName 'WsusService', 'W3SVC'"
    }

    It 'ignores a stopped database service that does not start automatically' {
        $rows = @((New-ServiceRow 'WsusService'), (New-ServiceRow 'W3SVC'), (New-ServiceRow 'MSSQL$MICROSOFT##WID' 'Stopped' 'Disabled'))
        @(Test-HygSoftwareUpdatePointService -Data (New-SupData -Service $rows)).Count | Should -Be 0
    }

    It 'gives guidance only for a disabled service' {
        $rows = @((New-ServiceRow 'WsusService' 'Stopped' 'Disabled'), (New-ServiceRow 'W3SVC' 'Stopped' 'Manual'))
        $f = @(Test-HygSoftwareUpdatePointService -Data (New-SupData -Service $rows))
        Test-HygieneFixExecutable -FixScript $f[0].FixScript | Should -BeFalse
    }

    It 'reports a required service that is not installed, with guidance only' {
        $f = @(Test-HygSoftwareUpdatePointService -Data (New-SupData -Service @(New-ServiceRow 'W3SVC')))
        $f[0].Evidence | Should -Match 'WSUS Service \(not installed\)'
        Test-HygieneFixExecutable -FixScript $f[0].FixScript | Should -BeFalse
    }

    It 'does not resolve the saved finding of a server that cannot be read' {
        $saved = @(Test-HygSoftwareUpdatePointService -Data (New-SupData -Service @((New-ServiceRow 'WsusService' 'Stopped'), (New-ServiceRow 'W3SVC'))))
        $now = @(Test-HygSoftwareUpdatePointService -Data (New-SupData -ReadError 'Access is denied.'))
        $previous = [pscustomobject]@{ Findings = $saved }
        $compared = @(Add-HygieneUnreadFinding -Findings $now -Previous $previous)
        $compared.Count | Should -Be 2
        @((Get-HygieneScanDelta -Findings $compared -Previous $previous).Resolved).Count | Should -Be 0
    }

    It 'reports a server that cannot be read as a skipped check' {
        $f = @(Test-HygSoftwareUpdatePointService -Data (New-SupData -ReadError 'Access is denied.'))
        $f[0].Category | Should -Be 'Scan'
        $f[0].Evidence | Should -Match 'Access is denied'
    }

    Context 'the fix' {
        BeforeEach {
            Mock Write-Log {} -ModuleName SiteHygieneCommon
            $global:HygServiceState = @{}
            Mock Get-CimInstance {
                $null = $Filter -match "Name='(.+)'"
                $name = $Matches[1]
                $state = $(if ($global:HygServiceState[$name]) { 'Running' } else { 'Stopped' })
                New-CimInstance -ClassName Win32_Service -ClientOnly -Property @{ Name = $name; State = $state; StartMode = 'Auto' }
            } -ModuleName SiteHygieneCommon
            Mock Invoke-CimMethod {
                $global:HygServiceState[[string]$InputObject.Name] = $true
                [pscustomobject]@{ ReturnValue = 0 }
            } -ModuleName SiteHygieneCommon
        }
        AfterAll { Remove-Variable -Name HygServiceState -Scope Global -ErrorAction SilentlyContinue }

        It 'starts the web server before the WSUS Service' {
            $out = @(Start-HygieneSoftwareUpdatePointService -ServerName 'SUP01.contoso.com' -ServiceName 'WsusService', 'W3SVC')
            $out[0] | Should -Match '^Started W3SVC'
            $out[1] | Should -Match '^Started WsusService'
        }

        It 'starts nothing with -WhatIf' {
            Start-HygieneSoftwareUpdatePointService -ServerName 'SUP01.contoso.com' -ServiceName 'W3SVC' -WhatIf
            Should -Invoke Invoke-CimMethod -ModuleName SiteHygieneCommon -Times 0 -Exactly
        }

        It 'fails when the start is refused' {
            Mock Invoke-CimMethod { [pscustomobject]@{ ReturnValue = 7 } } -ModuleName SiteHygieneCommon
            { Start-HygieneSoftwareUpdatePointService -ServerName 'SUP01.contoso.com' -ServiceName 'W3SVC' } | Should -Throw '*returned 7*'
        }
    }
}
