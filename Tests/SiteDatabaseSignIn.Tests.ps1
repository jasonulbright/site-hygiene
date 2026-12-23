#Requires -Modules Pester
# The site database account: the password stays protected and bound to the site and the SQL Server, the signed-in
# account is never used in place of another one, and a timed refresh does not repeat a refused sign-in.
# No SQL Server and no site: the prefs files are in temp folders.

BeforeDiscovery {
    $script:Damaged = @(
        @{ Name = 'a damaged global prefs file'; Damage = 'global' }
        @{ Name = 'a damaged prefs file of the site'; Damage = 'site' }
        @{ Name = 'a locked prefs file of the site'; Damage = 'locked' }
        @{ Name = 'a missing prefs file of the site with a copy that names another account'; Damage = 'sidecar' }
    )
}

BeforeAll {
    Add-Type -AssemblyName System.Security, PresentationCore
    # A network logon, for example a remote session, can have no DPAPI user key. Each test that protects a password
    # asks when it runs: the answer can change during a long run.
    function script:Skip-WithoutDpapi {
        try { [void][System.Security.Cryptography.ProtectedData]::Protect([byte[]](1, 2), $null, [System.Security.Cryptography.DataProtectionScope]::CurrentUser) }
        catch { Set-ItResult -Skipped -Because ('DPAPI cannot protect in this session: ' + $_.Exception.GetBaseException().Message) }
    }

    . "$PSScriptRoot\TestHelpers.ps1"
    Import-AppModule
    Import-Module (Join-Path $script:AppRoot 'Module\SiteDatabaseSignIn.psm1') -Force -DisableNameChecking -Global

    function script:New-TestSecret {
        $text = 'Pw-' + [guid]::NewGuid().ToString('N')
        $secure = New-Object System.Security.SecureString
        foreach ($c in $text.ToCharArray()) { $secure.AppendChar($c) }
        [pscustomobject]@{ Text = $text; Secure = $secure }
    }
    function script:New-Fixture {
        $root = Join-Path ([System.IO.Path]::GetTempPath()) ('hyg-sql-' + [guid]::NewGuid().ToString('N'))
        $toolFolder = Join-Path $root 'sites\AB1\tools\site-hygiene'
        New-Item -ItemType Directory -Path $toolFolder, (Join-Path $root 'app') -Force | Out-Null
        [pscustomobject]@{
            Root = $root
            Path = Join-Path $root 'app\SiteHygiene.prefs.json'
            SitePath = Join-Path $toolFolder 'prefs.json'
            Site = [pscustomobject]@{ Active = $true; SiteCode = 'AB1'; SiteFolder = 'AB1'; ToolFolder = $toolFolder; SiteRoot = (Join-Path $root 'sites\AB1'); DataRoot = $root; Provider = '' }
        }
    }
    # Saves another account for AB1, as the Options dialog does.
    function script:Save-TestAccount {
        param($Fixture, [string]$Account = 'WindowsAccount', [string]$UserName = 'EXAMPLE\reader', [securestring]$Password, [string]$SqlServer = 'sql01.example.com')
        $prefs = Read-HygienePreference -Path $Fixture.Path -Site $Fixture.Site
        $prefs.SQLServer = $SqlServer
        $prefs.SiteDatabaseAccount = $Account
        $prefs.SiteDatabaseUserName = $UserName
        Save-HygieneSiteDatabasePassword -Prefs $prefs -Site $Fixture.Site -Password $Password
        $key = ''
        if ($Password -or $Account -eq 'SignedInAccount') { $key = Get-HygieneSiteDatabaseKey -Site $Fixture.Site -SiteCode $prefs.SiteCode }
        [void](Save-HygienePreference -Path $Fixture.Path -Prefs $prefs -Site $Fixture.Site -DatabaseChanged -EntryName $key)
    }
    function script:Get-TestSignIn {
        param($Fixture)
        $prefs = Read-HygienePreference -Path $Fixture.Path -Site $Fixture.Site
        Get-HygieneSiteDatabaseSignIn -Prefs $prefs -Path $Fixture.Path -Site $Fixture.Site
    }
}

Describe 'The account in the prefs files' {
    BeforeEach {
        $script:Fx = New-Fixture
        $script:Secret = New-TestSecret
    }
    AfterEach { Remove-Item -LiteralPath $script:Fx.Root -Recurse -Force -ErrorAction SilentlyContinue }

    It 'uses the signed-in account by default' {
        Get-TestSignIn -Fixture $script:Fx | Should -BeNullOrEmpty
    }

    It 'stores the account with the site and the password only in the global file, without plain text' {
        Skip-WithoutDpapi
        Save-TestAccount -Fixture $script:Fx -Password $script:Secret.Secure

        $global = Get-Content -LiteralPath $script:Fx.Path -Raw
        $site = Get-Content -LiteralPath $script:Fx.SitePath -Raw
        $global | Should -Not -BeLike "*$($script:Secret.Text)*"
        $site | Should -Not -BeLike "*$($script:Secret.Text)*"
        $site | Should -Not -Match 'Protected'
        ($site | ConvertFrom-Json).SiteDatabaseAccount | Should -BeExactly 'WindowsAccount'
        $signIn = Get-TestSignIn -Fixture $script:Fx
        $signIn.Refusal | Should -BeExactly ''
        $signIn.Account | Should -BeExactly 'WindowsAccount'
    }

    It 'does not use the password for another SQL Server' {
        Skip-WithoutDpapi
        Save-TestAccount -Fixture $script:Fx -Password $script:Secret.Secure
        Save-TestAccount -Fixture $script:Fx -SqlServer 'sql02.example.com'
        (Get-TestSignIn -Fixture $script:Fx).Refusal | Should -BeLike '*No password is stored*'
    }

    It 'removes the password when the signed-in account is saved' {
        Skip-WithoutDpapi
        Save-TestAccount -Fixture $script:Fx -Password $script:Secret.Secure
        Save-TestAccount -Fixture $script:Fx -Account 'SignedInAccount' -UserName ''
        Get-TestSignIn -Fixture $script:Fx | Should -BeNullOrEmpty
        (Get-Content -LiteralPath $script:Fx.Path -Raw | ConvertFrom-Json).SiteDatabasePasswordsProtected.PSObject.Properties['AB1'] | Should -BeNullOrEmpty
    }

    It 'refuses an account without a stored password' {
        Save-TestAccount -Fixture $script:Fx -Account 'SqlLogin' -UserName 'reader'
        (Get-TestSignIn -Fixture $script:Fx).Refusal | Should -BeLike '*signed-in account is not used instead*'
    }

    It 'keeps and refuses an account kind that this version does not know' {
        Save-TestAccount -Fixture $script:Fx -Account 'LaterKind' -UserName 'x'
        Save-TestAccount -Fixture $script:Fx -Account 'LaterKind' -UserName 'x'
        (Get-Content -LiteralPath $script:Fx.SitePath -Raw | ConvertFrom-Json).SiteDatabaseAccount | Should -BeExactly 'LaterKind'
        (Get-TestSignIn -Fixture $script:Fx).Refusal | Should -BeLike '*does not know*'
    }

    It 'refuses the signed-in account for <Name>' -ForEach $script:Damaged {
        Save-TestAccount -Fixture $script:Fx
        $lock = $null
        try {
            if ($Damage -eq 'global') { Set-Content -LiteralPath $script:Fx.Path -Value '{ broken' }
            elseif ($Damage -eq 'site') { Set-Content -LiteralPath $script:Fx.SitePath -Value '{ broken' }
            elseif ($Damage -eq 'locked') { $lock = [System.IO.File]::Open($script:Fx.SitePath, 'Open', 'ReadWrite', 'None') }
            else { Move-Item -LiteralPath $script:Fx.SitePath -Destination ($script:Fx.SitePath + '.bak') }

            $signIn = Get-TestSignIn -Fixture $script:Fx

            $signIn | Should -Not -BeNullOrEmpty
            $signIn.Refusal | Should -Not -BeNullOrEmpty
        }
        finally { if ($lock) { $lock.Dispose() } }
    }

    It 'applies an account that was saved before the site had its own folder' {
        ([ordered]@{ SiteCode = 'AB1'; SiteDatabaseAccount = 'SqlLogin'; SiteDatabaseUserName = 'reader' } | ConvertTo-Json) | Set-Content -LiteralPath $script:Fx.Path -Encoding UTF8
        (Get-HygieneSiteDatabaseSetting -Path $script:Fx.Path -Site $script:Fx.Site).Account | Should -BeExactly 'SqlLogin'
    }
}

Describe 'Site database reads with another account' {
    BeforeEach {
        $script:Secret = New-TestSecret
        $global:HygLogLines = New-Object System.Collections.Generic.List[string]
        Mock Write-Log { $global:HygLogLines.Add([string]$Message) } -ModuleName SiteHygieneLive
        $script:SignIn = Get-SiteDatabaseSignIn -Account 'SqlLogin' -UserName 'reader' -TypedPassword $script:Secret.Secure -SiteCode 'AB1' -SqlServer '127.0.0.1,9' -SettingsLocation 'Options, Connection'
    }
    AfterAll { Remove-Variable -Name HygLogLines -Scope Global -ErrorAction SilentlyContinue }

    It 'writes no password to the log when the connection fails' {
        Set-HygieneSqlTimeout -Seconds 5
        Test-SQLConnection -SQLServer '127.0.0.1,9' -SiteCode 'AB1' -SignIn $script:SignIn | Should -BeFalse
        $global:HygLogLines.Count | Should -BeGreaterThan 0
        ($global:HygLogLines -join "`n") | Should -Not -BeLike "*$($script:Secret.Text)*"
        Test-HygieneSqlSignInFailed | Should -BeFalse
    }

    It 'does not call Invoke-Sqlcmd, which would use the signed-in account' {
        function global:Invoke-Sqlcmd { throw 'the signed-in account was used' }
        try {
            $refused = Get-SiteDatabaseSignIn -Account 'SqlLogin' -UserName 'reader' -SiteCode 'AB1' -SqlServer 'sql01.example.com' -SettingsLocation 'Options, Connection'
            Test-SQLConnection -SQLServer 'sql01.example.com' -SiteCode 'AB1' -SignIn $refused | Should -BeFalse
            ($global:HygLogLines -join "`n") | Should -BeLike '*No password is stored*'
            ($global:HygLogLines -join "`n") | Should -Not -BeLike '*signed-in account was used*'
            { Get-InactiveDevices -SQLServer 'sql01.example.com' -SiteCode 'AB1' -SignIn $refused } | Should -Throw '*No password is stored*'
        }
        finally { Remove-Item -Path function:global:Invoke-Sqlcmd -ErrorAction SilentlyContinue }
    }
}

Describe 'Resolve-HygieneSqlHold' {
    BeforeAll {
        $script:A = [pscustomobject]@{ Key = 'WindowsAccount|EXAMPLE\READER|SQL01||stored1' }
        $script:B = [pscustomobject]@{ Key = 'WindowsAccount|EXAMPLE\READER|SQL01||stored2' }
        $script:Refused = (Resolve-HygieneSqlHold -HoldKey '' -SiteCode 'AB1' -SignIn $script:A).Key
    }

    It 'holds the timed refresh after a refused sign-in' {
        (Resolve-HygieneSqlHold -HoldKey $script:Refused -SiteCode 'AB1' -SignIn $script:A -Timed).Held | Should -BeTrue
    }

    It 'tries again when the user refreshes, and clears the hold' {
        $r = Resolve-HygieneSqlHold -HoldKey $script:Refused -SiteCode 'AB1' -SignIn $script:A
        $r.Held | Should -BeFalse
        $r.HoldKey | Should -BeExactly ''
    }

    It 'tries a changed password' {
        (Resolve-HygieneSqlHold -HoldKey $script:Refused -SiteCode 'AB1' -SignIn $script:B -Timed).Held | Should -BeFalse
    }

    It 'never holds the signed-in account' {
        (Resolve-HygieneSqlHold -HoldKey $script:Refused -SiteCode 'AB1' -SignIn $null -Timed).Held | Should -BeFalse
    }
}

Describe 'A save of a second window (<Layout>)' -ForEach @(@{ Layout = 'with a site folder' }, @{ Layout = 'without a site folder' }) {
    BeforeAll {
        # What another window left in the files: the account, and the protected password of each site.
        function script:Set-OtherWindowSave {
            param($Fixture, [string]$Account, [string]$UserName, [hashtable]$ProtectedValues = @{})
            $global = Get-Content -LiteralPath $Fixture.Path -Raw | ConvertFrom-Json
            $global | Add-Member -NotePropertyName SiteDatabasePasswordsProtected -NotePropertyValue ([pscustomobject]$ProtectedValues) -Force
            $holder = $global
            if ($Fixture.Site.Active) { $holder = Get-Content -LiteralPath $Fixture.SitePath -Raw | ConvertFrom-Json }
            $holder | Add-Member -NotePropertyName SiteDatabaseAccount -NotePropertyValue $Account -Force
            $holder | Add-Member -NotePropertyName SiteDatabaseUserName -NotePropertyValue $UserName -Force
            $global | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $Fixture.Path -Encoding UTF8
            if ($Fixture.Site.Active) { $holder | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $Fixture.SitePath -Encoding UTF8 }
        }
        function script:Get-StoredMap { (Get-Content -LiteralPath $script:Fx.Path -Raw | ConvertFrom-Json).SiteDatabasePasswordsProtected }
        function script:Read-TestPrefs { Read-HygienePreference -Path $script:Fx.Path -Site $script:Fx.Site }
        function script:Get-TestSetting { Get-HygieneSiteDatabaseSetting -Path $script:Fx.Path -Site $script:Fx.Site }
    }
    BeforeEach {
        $script:Fx = New-Fixture
        if ($Layout -eq 'without a site folder') { $script:Fx.Site = [pscustomobject]@{ Active = $false } }
        Save-TestAccount -Fixture $script:Fx -Account 'SignedInAccount' -UserName ''
    }
    AfterEach { Remove-Item -LiteralPath $script:Fx.Root -Recurse -Force -ErrorAction SilentlyContinue }

    It 'keeps the account and the passwords that the other window saved' {
        Set-OtherWindowSave -Fixture $script:Fx -Account 'SignedInAccount' -UserName '' -ProtectedValues @{ AB1 = 'old' }
        $first = Read-TestPrefs
        Set-OtherWindowSave -Fixture $script:Fx -Account 'SqlLogin' -UserName 'reader' -ProtectedValues @{ AB1 = 'new'; CD2 = 'other' }

        $first.DarkMode = $false
        [void](Save-HygienePreference -Path $script:Fx.Path -Prefs $first -Site $script:Fx.Site)

        (Get-TestSetting).Account | Should -BeExactly 'SqlLogin'
        (Get-TestSetting).UserName | Should -BeExactly 'reader'
        (Get-StoredMap).AB1 | Should -BeExactly 'new'
        (Get-StoredMap).CD2 | Should -BeExactly 'other'
    }

    It 'changes only the password entry of its own site when its password changed' {
        Set-OtherWindowSave -Fixture $script:Fx -Account 'SqlLogin' -UserName 'reader' -ProtectedValues @{ AB1 = 'old' }
        $first = Read-TestPrefs
        Set-OtherWindowSave -Fixture $script:Fx -Account 'SqlLogin' -UserName 'reader' -ProtectedValues @{ AB1 = 'old'; CD2 = 'other' }

        $first.SiteCode = 'AB1'
        $first.SiteDatabaseAccount = 'SignedInAccount'
        $first.SiteDatabaseUserName = ''
        Save-HygieneSiteDatabasePassword -Prefs $first -Site $script:Fx.Site
        [void](Save-HygienePreference -Path $script:Fx.Path -Prefs $first -Site $script:Fx.Site -DatabaseChanged -EntryName 'AB1')

        (Get-TestSetting).Account | Should -BeExactly 'SignedInAccount'
        (Get-StoredMap).PSObject.Properties['AB1'] | Should -BeNullOrEmpty
        (Get-StoredMap).CD2 | Should -BeExactly 'other'
    }

    It 'does not write the signed-in account while the file that holds the account cannot be read' {
        $first = Read-TestPrefs
        $damaged = $(if ($script:Fx.Site.Active) { $script:Fx.SitePath } else { $script:Fx.Path })
        Set-Content -LiteralPath $damaged -Value '{ broken'

        [void](Save-HygienePreference -Path $script:Fx.Path -Prefs $first -Site $script:Fx.Site)

        (Get-Content -LiteralPath $damaged -Raw | ConvertFrom-Json).SiteDatabaseAccount | Should -BeExactly 'Unreadable'
    }

    It 'does not give the signed-in account after a save while the global prefs file is damaged' {
        Set-OtherWindowSave -Fixture $script:Fx -Account 'SqlLogin' -UserName 'reader'
        $first = Read-TestPrefs
        Set-Content -LiteralPath $script:Fx.Path -Value '{ broken'

        [void](Save-HygienePreference -Path $script:Fx.Path -Prefs $first -Site $script:Fx.Site)

        (Get-TestSetting).Account | Should -Not -BeIn '', 'SignedInAccount'
    }
}

Describe 'Cancel of a refresh' {
    BeforeAll {
        $tokens = $null; $errors = $null
        $ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $script:AppRoot 'start-sitehygiene.ps1'), [ref]$tokens, [ref]$errors)
        $call = $ast.Find({ param($n) $n -is [System.Management.Automation.Language.InvokeMemberExpressionAst] -and $n.Extent.Text.StartsWith('$btnCancelScan.Add_Click(') }, $true)
        $body = $call.Arguments[0].ScriptBlock.EndBlock.Extent.Text
        $script:CancelClick = [scriptblock]::Create($body)
        # Cancel and Options both end a refresh through this function, so the test runs the real one.
        $reset = $ast.Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Reset-BgConnection' }, $true)
        . ([scriptblock]::Create(($reset.Extent.Text -replace '^function ', 'function script:')))
        # The real teardown: it clears the kind of the work. Only the stop of the pipeline is a stub.
        $dispose = $ast.Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Dispose-BgWork' }, $true)
        . ([scriptblock]::Create(($dispose.Extent.Text -replace '^function ', 'function script:')))
        function script:Stop-SuiteBgWork { param($PowerShell, $Timer, $Graveyard) }
        function script:Close-SuiteBgRunspace { param($Runspace) }
        $script:progressOverlay = [pscustomobject]@{ Visibility = 'Visible' }
        $script:btnScan = [pscustomobject]@{ IsEnabled = $false }
        $script:btnRefreshAll = [pscustomobject]@{ IsEnabled = $false }
        function script:Add-LogLine { param($Text) }
        function script:Set-StatusText { param($Text) }
        function script:Start-AutoRefreshIfEnabled { }
    }
    BeforeEach {
        $script:BgPowerShell = [pscustomobject]@{}
        $script:BgKind = 'Refresh'
        $script:SqlSignInKey = 'AB1|key'
        $script:SqlHoldKey = ''
    }

    It 'keeps the hold after a refused sign-in, so that the timer does not repeat it' {
        $script:BgState = @{ SqlSignInFailed = $true }
        & $script:CancelClick
        $script:SqlHoldKey | Should -BeExactly 'AB1|key'
    }

    It 'sets no hold when the sign-in did not fail' {
        $script:BgState = @{ SqlSignInFailed = $false }
        & $script:CancelClick
        $script:SqlHoldKey | Should -BeExactly ''
    }
}

Describe 'A value that names no account (<Layout>)' -ForEach @(@{ Layout = 'with a site folder' }, @{ Layout = 'without a site folder' }) {
    BeforeEach {
        $script:Fx = New-Fixture
        if ($Layout -ne 'with a site folder') { $script:Fx.Site = [pscustomobject]@{ Active = $false } }
        $script:AccountFile = $(if ($script:Fx.Site.Active) { $script:Fx.SitePath } else { $script:Fx.Path })
        $script:Key = $(if ($script:Fx.Site.Active) { 'AB1' } else { 'default' })
        Save-TestAccount -Fixture $script:Fx -Account 'SignedInAccount' -UserName ''
    }
    AfterEach { Remove-Item -LiteralPath $script:Fx.Root -Recurse -Force -ErrorAction SilentlyContinue }

    BeforeAll {
        # Puts a JSON text in place of the account, or removes it, in every prefs file.
        function script:Set-AccountValue {
            param($Fixture, [string]$Json, [switch]$Remove)
            foreach ($file in @($Fixture.Path, $Fixture.SitePath)) {
                if (-not (Test-Path -LiteralPath $file)) { continue }
                $data = Get-Content -LiteralPath $file -Raw | ConvertFrom-Json
                if ($Remove) { $data.PSObject.Properties.Remove('SiteDatabaseAccount') }
                else { $data | Add-Member -NotePropertyName SiteDatabaseAccount -NotePropertyValue (ConvertFrom-Json -InputObject ('{"v":' + $Json + '}')).v -Force }
                $data | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $file -Encoding UTF8
            }
        }
        # A protected value in the global prefs file. No test opens it.
        function script:Add-StoredValue {
            param($Fixture, [string]$Key)
            $data = Get-Content -LiteralPath $Fixture.Path -Raw | ConvertFrom-Json
            $data | Add-Member -NotePropertyName SiteDatabasePasswordsProtected -NotePropertyValue ([pscustomobject]@{ $Key = 'kept' }) -Force
            $data | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $Fixture.Path -Encoding UTF8
        }
    }

    It 'refuses the account value <Json>' -ForEach @(
        @{ Json = '["SignedInAccount"]' }
        @{ Json = '{"Account":"SignedInAccount"}' }
        @{ Json = '5' }
    ) {
        Set-AccountValue -Fixture $script:Fx -Json $Json

        (Get-TestSignIn -Fixture $script:Fx).Refusal | Should -Not -BeNullOrEmpty
    }

    It 'refuses when the account is <Name> and a password is stored' -ForEach @(
        @{ Name = 'lost'; Remove = $true }
        @{ Name = 'empty'; Remove = $false }
    ) {
        if ($Remove) { Set-AccountValue -Fixture $script:Fx -Remove } else { Set-AccountValue -Fixture $script:Fx -Json '""' }
        Add-StoredValue -Fixture $script:Fx -Key $script:Key

        (Get-TestSignIn -Fixture $script:Fx).Refusal | Should -BeLike '*password is stored*'
        [void](Save-HygienePreference -Path $script:Fx.Path -Prefs (Read-HygienePreference -Path $script:Fx.Path -Site $script:Fx.Site) -Site $script:Fx.Site)
        (Get-TestSignIn -Fixture $script:Fx).Refusal | Should -Not -BeNullOrEmpty
    }

    It 'keeps the default when no account is named and no password is stored' {
        Set-AccountValue -Fixture $script:Fx -Remove

        Get-TestSignIn -Fixture $script:Fx | Should -BeNullOrEmpty
    }

    It 'keeps an explicit signed-in account beside a stored password' {
        Add-StoredValue -Fixture $script:Fx -Key $script:Key

        Get-TestSignIn -Fixture $script:Fx | Should -BeNullOrEmpty
    }

    It 'refuses a file that names a user name and no account' {
        foreach ($file in @($script:Fx.Path, $script:Fx.SitePath)) {
            if (-not (Test-Path -LiteralPath $file)) { continue }
            $data = Get-Content -LiteralPath $file -Raw | ConvertFrom-Json
            $data.PSObject.Properties.Remove('SiteDatabaseAccount')
            if ($file -eq $script:AccountFile) { $data | Add-Member -NotePropertyName SiteDatabaseUserName -NotePropertyValue 'EXAMPLE\reader' -Force }
            $data | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $file -Encoding UTF8
        }

        (Get-TestSignIn -Fixture $script:Fx).Refusal | Should -BeLike '*user name and no site database account*'
    }

    It 'refuses a prefs file that holds no object' {
        Set-Content -LiteralPath $script:AccountFile -Value '"text"'

        (Get-TestSignIn -Fixture $script:Fx).Refusal | Should -Not -BeNullOrEmpty
    }

    It 'gives a refresh the password that another window saved' {
        Skip-WithoutDpapi
        $first = New-TestSecret
        $second = New-TestSecret
        Save-TestAccount -Fixture $script:Fx -Password $first.Secure
        $old = Read-HygienePreference -Path $script:Fx.Path -Site $script:Fx.Site
        Save-TestAccount -Fixture $script:Fx -Password $second.Secure

        $signIn = Get-HygieneSiteDatabaseSignIn -Prefs $old -Path $script:Fx.Path -Site $script:Fx.Site

        (New-Object System.Net.NetworkCredential('', $signIn.Password)).Password | Should -BeExactly $second.Text
    }
}

Describe 'OK of the Options dialog' {
    BeforeAll {
        $tokens = $null; $errors = $null
        $script:Ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $script:AppRoot 'start-sitehygiene.ps1'), [ref]$tokens, [ref]$errors)
        $save = $script:Ast.Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Save-ShPreferences' }, $true)
        . ([scriptblock]::Create(($save.Extent.Text -replace '^function ', 'function script:')))
        $call = $script:Ast.Find({ param($n) $n -is [System.Management.Automation.Language.InvokeMemberExpressionAst] -and $n.Extent.Text.StartsWith('$btnOk.Add_Click(') }, $true)
        $body = $call.Arguments[0].ScriptBlock.EndBlock.Extent.Text
        # No message box in a test: a stand-in records the text.
        $script:OkClick = [scriptblock]::Create($body.Replace('[System.Windows.MessageBox]::Show(', '$script:Box.Show('))
        function script:Write-Log { param($Message, $Level, [switch]$Quiet) }
        function script:Add-LogLine { param($Text, $Level) $script:Lines += $Text }
        function script:Sync-FooterSite { }
        function script:Reset-BgConnection { $script:Resets++ }
        function script:Stop-AutoRefresh { }
        function script:Start-AutoRefreshIfEnabled { }
    }
    BeforeEach {
        $script:Fx = New-Fixture
        $script:Secret = New-TestSecret
        Save-TestAccount -Fixture $script:Fx -Account 'SignedInAccount' -UserName ''
        $global:PrefsPath = $script:Fx.Path
        $script:Site = $script:Fx.Site
        $global:Prefs = Read-HygienePreference -Path $script:Fx.Path -Site $script:Fx.Site
        $script:Lines = @()
        $script:Messages = @()
        $script:Resets = 0
        $script:Box = [pscustomobject]@{} | Add-Member -MemberType ScriptMethod -Name Show -Value { $script:Messages += [string]$args[1] } -PassThru
        $script:dlg = [pscustomobject]@{ DialogResult = $null; Closed = $false } | Add-Member -MemberType ScriptMethod -Name Close -Value { $this.Closed = $true } -PassThru
        $script:scopeBoxes = @([pscustomobject]@{ IsChecked = $true; Tag = 'a' })
        $script:txtPacing = [pscustomobject]@{ Text = '0' }
        $script:txtDeploymentOldDays = [pscustomobject]@{ Text = '365' }
        $script:txtSiteCode = [pscustomobject]@{ Text = 'AB1' }
        $script:txtSmsProvider = [pscustomobject]@{ Text = 'cm01.example.com' }
        $script:txtSqlServer = [pscustomobject]@{ Text = 'sql01.example.com' }
        $script:chkSqlTrustCert = [pscustomobject]@{ IsChecked = $true }
        $script:cboRefreshInterval = [pscustomobject]@{ SelectedItem = $null }
        $script:cboInactiveDays = [pscustomobject]@{ SelectedItem = $null }
        $script:cboAlertCompliance = [pscustomobject]@{ SelectedItem = $null }
        $script:chkAlertsEnabled = [pscustomobject]@{ IsChecked = $true }
        $script:cboSqlAccount = [pscustomobject]@{ SelectedItem = [pscustomobject]@{ Tag = 'SqlLogin' } }
        $script:txtSqlUser = [pscustomobject]@{ Text = 'reader' }
        $script:pwdSqlPassword = [pscustomobject]@{ SecurePassword = $script:Secret.Secure }
        $script:loadedKind = 'SignedInAccount'
        $script:database = [pscustomobject]@{ UserName = '' }
    }
    AfterEach {
        if (Test-Path -LiteralPath $script:Fx.Path) { Set-ItemProperty -LiteralPath $script:Fx.Path -Name IsReadOnly -Value $false }
        Remove-Item -LiteralPath $script:Fx.Root -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Variable -Name PrefsPath, Prefs -Scope Global -ErrorAction SilentlyContinue
    }

    It 'leaves every file as it was when the <Name> cannot be written' -ForEach @(
        @{ Name = 'prefs file beside the script'; ReadOnly = 'Path' }
        @{ Name = 'prefs file of the site'; ReadOnly = 'SitePath' }
    ) {
        Save-TestAccount -Fixture $script:Fx -Account 'SqlLogin' -UserName 'reader'
        $global:Prefs = Read-HygienePreference -Path $script:Fx.Path -Site $script:Fx.Site
        $script:loadedKind = 'SqlLogin'
        $script:database = [pscustomobject]@{ UserName = 'reader' }
        $script:cboSqlAccount.SelectedItem = [pscustomobject]@{ Tag = 'SignedInAccount' }
        $script:pwdSqlPassword = [pscustomobject]@{ SecurePassword = New-Object System.Security.SecureString }
        $script:txtSqlServer.Text = 'sql02.example.com'
        $path = [System.IO.File]::ReadAllText($script:Fx.Path)
        $site = [System.IO.File]::ReadAllText($script:Fx.SitePath)
        $file = $script:Fx.$ReadOnly
        Set-ItemProperty -LiteralPath $file -Name IsReadOnly -Value $true
        try { & $script:OkClick }
        finally { Set-ItemProperty -LiteralPath $file -Name IsReadOnly -Value $false }

        $script:dlg.Closed | Should -BeFalse
        [System.IO.File]::ReadAllText($script:Fx.Path) | Should -BeExactly $path
        [System.IO.File]::ReadAllText($script:Fx.SitePath) | Should -BeExactly $site
    }

    It 'records the certificate choice of a person who selects the box, and records no trust when the box is clear' -ForEach @(
        @{ Checked = $true }
        @{ Checked = $false }
    ) {
        $script:cboSqlAccount.SelectedItem = [pscustomobject]@{ Tag = 'SignedInAccount' }
        $script:pwdSqlPassword = [pscustomobject]@{ SecurePassword = New-Object System.Security.SecureString }
        $script:chkSqlTrustCert.IsChecked = $Checked

        & $script:OkClick

        $script:dlg.Closed | Should -BeTrue
        [bool]$global:Prefs.SqlTrustCertificateChosen | Should -Be $Checked
        [bool]$global:Prefs.SqlTrustServerCertificate | Should -Be $Checked
        $saved = Read-HygienePreference -Path $script:Fx.Path -Site $script:Fx.Site
        [bool]$saved.SqlTrustServerCertificate | Should -Be $Checked
    }

    It 'keeps the live settings when the save fails, so that Cancel does not use the typed ones' {
        $script:cboSqlAccount.SelectedItem = [pscustomobject]@{ Tag = 'SignedInAccount' }
        $script:pwdSqlPassword = [pscustomobject]@{ SecurePassword = New-Object System.Security.SecureString }
        $script:txtSqlServer.Text = 'sql02.example.com'
        $script:txtPacing.Text = '50'
        Set-ItemProperty -LiteralPath $script:Fx.SitePath -Name IsReadOnly -Value $true
        try { & $script:OkClick }
        finally { Set-ItemProperty -LiteralPath $script:Fx.SitePath -Name IsReadOnly -Value $false }

        $script:dlg.Closed | Should -BeFalse
        [string]$global:Prefs.SQLServer | Should -BeExactly 'sql01.example.com'
        [int]$global:Prefs.ProviderPacingMs | Should -Be 0
        $script:Resets | Should -Be 0

        & $script:OkClick

        $script:dlg.Closed | Should -BeTrue
        [string]$global:Prefs.SQLServer | Should -BeExactly 'sql02.example.com'
        $script:Resets | Should -Be 1
    }

    It 'stays open and says so when a prefs file cannot be written, and saves on the next OK' {
        Skip-WithoutDpapi
        Set-ItemProperty -LiteralPath $script:Fx.Path -Name IsReadOnly -Value $true

        & $script:OkClick

        $script:dlg.Closed | Should -BeFalse
        $script:Messages.Count | Should -Be 1
        @($script:Lines | Where-Object { $_ -like 'Options saved*' }) | Should -BeNullOrEmpty

        Set-ItemProperty -LiteralPath $script:Fx.Path -Name IsReadOnly -Value $false
        & $script:OkClick

        $script:dlg.Closed | Should -BeTrue
        $signIn = Get-TestSignIn -Fixture $script:Fx
        $signIn.Refusal | Should -BeExactly ''
        (New-Object System.Net.NetworkCredential('', $signIn.Password)).Password | Should -BeExactly $script:Secret.Text
    }
}

Describe 'The saved-password notice' {
    BeforeAll {
        $tokens = $null; $errors = $null
        $ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $script:AppRoot 'start-sitehygiene.ps1'), [ref]$tokens, [ref]$errors)
        $assign = $ast.Find({ param($n) $n -is [System.Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -eq '$noticeChanged' }, $true)
        $script:NoticeChanged = $(if ($assign) { [scriptblock]::Create($assign.Right.Extent.Text.Trim().TrimStart('{').TrimEnd('}')) } else { $null })
        $script:Wiring = $ast.Extent.Text
    }

    It 'shows only while the account, the user name, the SQL server and the site are the saved ones' {
        $script:NoticeChanged | Should -Not -BeNullOrEmpty
        $script:noticeLoaded = @{ Fits = $true; Account = 'SqlLogin'; UserName = 'reader'; SqlServer = 'sql01.example.com'; SiteCode = 'AB1' }
        $script:txtSqlPasswordSaved = [pscustomobject]@{ Visibility = [System.Windows.Visibility]::Visible }
        $script:cboSqlAccount = [pscustomobject]@{ SelectedItem = [pscustomobject]@{ Tag = 'SqlLogin' } }
        $script:txtSqlUser = [pscustomobject]@{ Text = 'READER' }
        $script:txtSqlServer = [pscustomobject]@{ Text = 'sql02.example.com' }
        $script:txtSiteCode = [pscustomobject]@{ Text = 'AB1' }

        & $script:NoticeChanged
        [string]$script:txtSqlPasswordSaved.Visibility | Should -BeExactly 'Collapsed'
        $script:txtSqlServer.Text = 'SQL01.example.com'
        & $script:NoticeChanged
        [string]$script:txtSqlPasswordSaved.Visibility | Should -BeExactly 'Visible'
        $script:txtSqlUser.Text = 'other'
        & $script:NoticeChanged
        [string]$script:txtSqlPasswordSaved.Visibility | Should -BeExactly 'Collapsed'
    }

    It 'follows every box that binds the password' {
        foreach ($wire in '$cboSqlAccount.Add_SelectionChanged($noticeChanged)', '$txtSqlUser.Add_TextChanged($noticeChanged)', '$txtSqlServer.Add_TextChanged($noticeChanged)', '$txtSiteCode.Add_TextChanged($noticeChanged)') {
            $script:Wiring.Contains($wire) | Should -BeTrue -Because $wire
        }
    }
}

Describe 'A copy that stands for a missing prefs file' {
    BeforeEach { $script:Fx = New-Fixture }
    AfterEach { Remove-Item -LiteralPath $script:Fx.Root -Recurse -Force -ErrorAction SilentlyContinue }

    It 'refuses the signed-in account for a copy of the <Name> with <Value>' -ForEach @(
        @{ Name = 'prefs file of the site'; Where = 'SitePath'; Value = '"SiteDatabaseUserName": "EXAMPLE\\reader"' }
        @{ Name = 'prefs file beside the script'; Where = 'Path'; Value = '"SiteDatabaseUserName": "EXAMPLE\\reader"' }
        @{ Name = 'prefs file of the site'; Where = 'SitePath'; Value = '"SiteDatabaseAccount": 1' }
    ) {
        Set-Content -LiteralPath ($script:Fx.$Where + '.bak') -Value ('{ ' + $Value + ' }')

        (Get-HygieneSiteDatabaseSetting -Path $script:Fx.Path -Site $script:Fx.Site).Problem | Should -BeLike '*a copy of it names another site database account*'
    }

    It 'keeps the signed-in account for a copy that names no account' {
        Set-Content -LiteralPath ($script:Fx.SitePath + '.bak') -Value '{ "SiteDatabaseAccount": "SignedInAccount", "SiteDatabaseUserName": "" }'

        (Get-HygieneSiteDatabaseSetting -Path $script:Fx.Path -Site $script:Fx.Site).Problem | Should -BeNullOrEmpty
    }
}

Describe 'A save beside another window' {
    BeforeEach {
        $script:Fx = New-Fixture
        Save-TestAccount -Fixture $script:Fx -Account 'SignedInAccount' -UserName ''
    }
    AfterEach { Remove-Item -LiteralPath $script:Fx.Root -Recurse -Force -ErrorAction SilentlyContinue }

    It 'writes nothing while another save holds the lock of the prefs file' {
        $state = [hashtable]::Synchronized(@{ Seen = $null })
        $held = New-Object System.Threading.ManualResetEventSlim
        $shell = [powershell]::Create()
        [void]$shell.AddScript({
                param($Library, $Path, $SitePath, $State, $Held)
                Import-Module $Library -DisableNameChecking
                $lock = Enter-SuiteFileLock -Path $Path
                $Held.Set()
                Start-Sleep -Milliseconds 1500
                $State.Seen = [System.IO.File]::ReadAllText($SitePath)
                Exit-SuiteFileLock -Lock $lock
            }).AddArgument((Join-Path $script:AppRoot 'Lib\SuiteCommon\SuiteCommon.psd1')).AddArgument($script:Fx.Path).AddArgument($script:Fx.SitePath).AddArgument($state).AddArgument($held)
        $before = [System.IO.File]::ReadAllText($script:Fx.SitePath)
        $prefs = Read-HygienePreference -Path $script:Fx.Path -Site $script:Fx.Site
        $prefs.SQLServer = 'sql09.example.com'
        $run = $shell.BeginInvoke()
        try {
            if (-not $held.Wait(30000)) { throw 'The holder did not take the lock.' }
            Save-HygienePreference -Path $script:Fx.Path -Prefs $prefs -Site $script:Fx.Site | Should -BeTrue
        }
        finally { [void]$shell.EndInvoke($run); $shell.Dispose() }

        $state.Seen | Should -BeExactly $before
        [System.IO.File]::ReadAllText($script:Fx.SitePath) | Should -BeLike '*sql09*'
    }
}
