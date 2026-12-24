<#
.SYNOPSIS
    Live monitoring functions for Site Hygiene, nested under
    SiteHygieneCommon.

.DESCRIPTION
    Read-only queries behind the Live area: deployment status, content
    distribution status, distribution point status, client health and
    inactive devices (SQL), site component and site system status, the
    metrics history behind the Trends view, and table export. Every
    function needs an established CM connection. WMI reads run through
    Invoke-CMWmiQuery on the site drive, the provider connection a scan
    uses, so the Live views need no WinRM access to the SMS Provider.
    The SQL functions need read access to the site database. With the
    signed-in account they use Invoke-Sqlcmd. With another site database
    account they use SiteDatabaseSignIn.psm1.
#>
Import-Module (Join-Path $PSScriptRoot 'SiteDatabaseSignIn.psm1') -DisableNameChecking

# The query timeout of the site database reads, in seconds. 0 means no limit. The default is 300 s. The shell sets it from
# the preference SqlQueryTimeoutSeconds (settings file) when it starts.
$script:HygieneSqlTimeoutSeconds = 300

function Set-HygieneSqlTimeout {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification='Sets a module value only.')]
    param([Parameter(Mandatory)][ValidateRange(0, 86400)][int]$Seconds)
    $script:HygieneSqlTimeoutSeconds = $Seconds
}

function Get-HygieneSqlTimeout {
    return [int]$script:HygieneSqlTimeoutSeconds
}

function New-HygieneSqlParameter {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification='Builds a value in memory; changes no state.')]
    <#
    .SYNOPSIS
        Builds the Invoke-Sqlcmd parameter set for a site database query.
    .DESCRIPTION
        SqlServer module v22 encrypts by default and rejects a server
        certificate it cannot validate. The default of the tool is to
        validate: TrustServerCertificate is off. When a person turns it on in
        Options (a lab with a self-signed certificate), TrustServerCertificate
        keeps the connection encrypted and skips the validation; it is passed
        only when the installed Invoke-Sqlcmd has the parameter, because v21
        and SQLPS reject it.
    #>
    param(
        [Parameter(Mandatory)][string]$SQLServer,
        [Parameter(Mandatory)][string]$SiteCode,
        [Parameter(Mandatory)][string]$Query,
        [bool]$TrustServerCertificate,
        [int]$QueryTimeoutSeconds = $script:HygieneSqlTimeoutSeconds
    )

    # The timeout is a configured value (Set-HygieneSqlTimeout), not unlimited: 0 means no limit and is a choice.
    $p = @{ ServerInstance = $SQLServer; Database = "CM_$SiteCode"; Query = $Query; QueryTimeout = $QueryTimeoutSeconds; ErrorAction = 'Stop' }
    if ($TrustServerCertificate) {
        $cmd = Get-Command Invoke-Sqlcmd -ErrorAction SilentlyContinue
        if ($cmd -and $cmd.Parameters.ContainsKey('TrustServerCertificate')) { $p['TrustServerCertificate'] = $true }
    }
    return $p
}

# The last failure of a site database read with another account. SignInFailure says that Windows or SQL Server refused
# the account: the timed refresh then does not try it again.
$script:HygieneSqlSignInFailed = $false
# The text of the last failure with another account that is written for the user. It holds no password.
$script:HygieneSqlFailureText = ''

function Test-HygieneSqlSignInFailed {
    return [bool]$script:HygieneSqlSignInFailed
}

function New-HygieneSqlConnectionString {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification='Builds a string in memory; changes no state.')]
    <#
    .SYNOPSIS
        The connection string of a site database read with another account.
    .DESCRIPTION
        The connection is always encrypted (Encrypt is on). TrustServerCertificate is off unless the caller passes true: with
        it off, the client validates the certificate of the SQL Server. The password is not part of the string.
    #>
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$SQLServer,
        [Parameter(Mandatory)][string]$SiteCode,
        [bool]$TrustServerCertificate
    )
    $builder = New-Object System.Data.SqlClient.SqlConnectionStringBuilder
    $builder['Data Source'] = $SQLServer
    $builder['Initial Catalog'] = "CM_$SiteCode"
    $builder['Integrated Security'] = $true
    $builder['Encrypt'] = $true
    $builder['TrustServerCertificate'] = $TrustServerCertificate
    $builder['ApplicationIntent'] = 'ReadOnly'
    $builder['Application Name'] = 'Site Hygiene'
    $builder['Connect Timeout'] = 30
    return $builder.ConnectionString
}

function Get-HygieneSqlCertificateMessage {
    <#
    .SYNOPSIS
        The text for the user when a SQL Server connection fails because of the server certificate, or an empty string.

    .DESCRIPTION
        The connection is encrypted and validates the certificate of the SQL Server (Encrypt is on and TrustServerCertificate
        is off). The connection fails when the certificate is self-signed, has expired, comes from an authority that this
        computer does not trust, or does not name the server. The text names the problem and the setting in Options.
        It holds no password.
    #>
    [OutputType([string])]
    param([Parameter(Mandatory)][System.Exception]$Exception, [string]$Server = '')
    $all = New-Object System.Text.StringBuilder
    $e = $Exception
    $depth = 0
    while ($null -ne $e -and $depth -lt 8) { [void]$all.Append([string]$e.Message).Append(' '); $e = $e.InnerException; $depth++ }
    if ($all.ToString() -notmatch '(?i)certificate|SSL Provider|target principal name is incorrect') { return '' }
    $on = $(if ($Server) { (' to {0}' -f $Server) } else { '' })
    return ('The connection{0} failed because of the SQL Server certificate. This computer does not trust the certificate, or the certificate does not name the server. Install a certificate that this computer trusts on the SQL Server. In a lab with a self-signed certificate, select Trust the SQL Server Certificate in Options, Connection. That choice turns off the check of the certificate.' -f $on)
}

function Invoke-HygieneSqlQuery {
    # One site database read. SignIn is the account from Get-SiteDatabaseSignIn; $null is the signed-in account.
    param(
        [Parameter(Mandatory)][string]$SQLServer,
        [Parameter(Mandatory)][string]$SiteCode,
        [Parameter(Mandatory)][string]$Query,
        [bool]$TrustServerCertificate,
        $SignIn
    )

    if (-not $SignIn) {
        $sqlArgs = New-HygieneSqlParameter -SQLServer $SQLServer -SiteCode $SiteCode -Query $Query -TrustServerCertificate $TrustServerCertificate
        try { return Invoke-Sqlcmd @sqlArgs }
        catch {
            $certificate = Get-HygieneSqlCertificateMessage -Exception $_.Exception -Server $SQLServer
            if (-not $certificate) { throw }
            $script:HygieneSqlFailureText = $certificate
            throw (New-Object System.InvalidOperationException -ArgumentList $certificate, $_.Exception)
        }
    }
    $connectionString = New-HygieneSqlConnectionString -SQLServer $SQLServer -SiteCode $SiteCode -TrustServerCertificate $TrustServerCertificate
    try {
        Invoke-SiteDatabaseQuery -ConnectionString $connectionString -Query $Query -SignIn $SignIn -TimeoutSeconds $script:HygieneSqlTimeoutSeconds
    }
    catch {
        if (Test-SiteDatabaseSignInFailure -Exception $_.Exception) { $script:HygieneSqlSignInFailed = $true }
        $message = Get-HygieneSqlCertificateMessage -Exception $_.Exception -Server $SQLServer
        if (-not $message) { $message = Get-SiteDatabaseErrorMessage -Exception $_.Exception -SignIn $SignIn -Server $SQLServer -Database "CM_$SiteCode" }
        if (-not $message) { throw }
        $script:HygieneSqlFailureText = $message
        throw (New-Object System.InvalidOperationException -ArgumentList $message, $_.Exception)
    }
}

function Test-SQLConnection {
    <#
    .SYNOPSIS
        Tests SQL connectivity to the ConfigMgr site database.
    .DESCRIPTION
        Returns $true if CM_<SiteCode> on the specified SQL server answers for the account.
    #>
    param(
        [Parameter(Mandatory)][string]$SQLServer,
        [Parameter(Mandatory)][string]$SiteCode,
        [bool]$TrustServerCertificate,
        $SignIn
    )

    $dbName = "CM_$SiteCode"
    $script:HygieneSqlSignInFailed = $false
    $script:HygieneSqlFailureText = ''

    try {
        $result = Invoke-HygieneSqlQuery -SQLServer $SQLServer -SiteCode $SiteCode -Query 'SELECT 1 AS Test' -TrustServerCertificate $TrustServerCertificate -SignIn $SignIn
        if ($result.Test -eq 1) {
            Write-Log "SQL connection verified: $SQLServer / $dbName"
            return $true
        }
        return $false
    }
    catch {
        Write-Log "SQL connection failed to $SQLServer / $dbName : $_" -Level ERROR -Quiet
        if ($script:HygieneSqlFailureText) { Write-Log ('SQL connection failed. {0}' -f $script:HygieneSqlFailureText) -Level ERROR }
        else { Write-Log 'SQL connection failed. The log file has the details.' -Level ERROR }
        return $false
    }
}

# ---------------------------------------------------------------------------
# Deployment Health
# ---------------------------------------------------------------------------

function Get-DeploymentHealth {
    <#
    .SYNOPSIS
        Returns all deployments with status counts.
    #>
    Write-Log "Querying deployment health..."

    $deployments = Get-CMDeployment -ErrorAction Stop

    $results = foreach ($d in $deployments) {
        $targeted   = [int]$d.NumberTargeted
        $success    = [int]$d.NumberSuccess
        $errors     = [int]$d.NumberErrors
        $inProg     = [int]$d.NumberInProgress
        $unknown    = [int]$d.NumberUnknown
        $pctCompliant = if ($targeted -gt 0) { [math]::Round(($success / $targeted) * 100, 1) } else { 0 }

        # SMS_DeploymentSummary.FeatureType values per
        # learn.microsoft.com/intune/configmgr/develop/reference/apps/sms_deploymentsummary-server-wmi-class
        $deployType = switch ([int]$d.FeatureType) {
            1  { 'Application' }
            2  { 'Program' }
            3  { 'Mobile Program' }
            4  { 'Script' }
            5  { 'Software Update' }
            6  { 'Baseline' }
            7  { 'Task Sequence' }
            8  { 'Content Distribution' }
            9  { 'DP Group' }
            10 { 'DP Health' }
            11 { 'Configuration Policy' }
            default { "Other ($($d.FeatureType))" }
        }

        # DeploymentIntent values per SMS_AppDeploymentAssetDetails.
        $purpose = switch ([int]$d.DeploymentIntent) {
            1 { 'Required' }
            2 { 'Available' }
            3 { 'Simulate' }
            default { 'Unknown' }
        }

        # SoftwareName is populated for every deployment type; ApplicationName
        # only for application deployments.
        $name = if ($d.SoftwareName) { $d.SoftwareName }
                elseif ($d.ApplicationName) { $d.ApplicationName }
                else { $d.DeploymentID }

        [PSCustomObject]@{
            DeploymentId    = $d.DeploymentID
            DeploymentName  = $name
            DeploymentType  = $deployType
            CollectionName  = $d.CollectionName
            Purpose         = $purpose
            NumberTargeted  = $targeted
            NumberSuccess   = $success
            NumberErrors    = $errors
            NumberInProgress = $inProg
            NumberUnknown   = $unknown
            PercentCompliant = $pctCompliant
        }
    }

    Write-Log "Found $(@($results).Count) deployments"
    return $results
}

function Get-DeploymentDetails {
    <#
    .SYNOPSIS
        Returns per-device status for a specific deployment.
    .DESCRIPTION
        Get-CMDeploymentStatusDetails only accepts -InputObject (a per-state
        status object), so the chain is: Get-CMDeployment -DeploymentId ->
        feature-type-specific status cmdlet -> Get-CMDeploymentStatusDetails.
    #>
    param(
        [Parameter(Mandatory)][string]$DeploymentId
    )

    Write-Log "Querying deployment details for $DeploymentId..."

    try {
        $deployment = Get-CMDeployment -DeploymentId $DeploymentId -ErrorAction Stop
        if (-not $deployment) {
            Write-Log "Deployment $DeploymentId not found" -Level WARN
            return @()
        }

        # Pick the status cmdlet for the feature type (SMS_DeploymentSummary.FeatureType).
        $statusRows = switch ([int]$deployment.FeatureType) {
            1       { Get-CMApplicationDeploymentStatus -InputObject $deployment -ErrorAction Stop }
            5       { Get-CMSoftwareUpdateDeploymentStatus -InputObject $deployment -ErrorAction Stop }
            6       { Get-CMBaselineDeploymentStatus -InputObject $deployment -ErrorAction Stop }
            default { Get-CMPackageDeploymentStatus -DeploymentId $DeploymentId -ErrorAction Stop }
        }

        $details = @($statusRows) | Where-Object { $_ } |
            Get-CMDeploymentStatusDetails -ErrorAction Stop

        $results = foreach ($d in @($details)) {
            $device = if ($d.PSObject.Properties['DeviceName'] -and $d.DeviceName) { $d.DeviceName }
                      elseif ($d.PSObject.Properties['MachineName']) { $d.MachineName }
                      else { '' }
            $statusType = if ($d.PSObject.Properties['AppStatusType']) { [int]$d.AppStatusType }
                          elseif ($d.PSObject.Properties['StatusType']) { [int]$d.StatusType }
                          else { 4 }

            [PSCustomObject]@{
                DeviceName        = $device
                StatusType        = $statusType
                # AppStatusType values per SMS_AppDeploymentAssetDetails.
                StatusDescription = switch ($statusType) {
                    1 { 'Success' }
                    2 { 'In Progress' }
                    3 { 'Requirements Not Met' }
                    4 { 'Unknown' }
                    5 { 'Error' }
                    default { "Status $statusType" }
                }
                LastStatusTime    = if ($d.PSObject.Properties['StatusTime']) { $d.StatusTime } else { $null }
            }
        }

        Write-Log "Retrieved $(@($results).Count) device status records"
        return $results
    }
    catch {
        Write-Log "Failed to get deployment details: $_" -Level WARN -Quiet
        Write-Log 'Deployment details are unavailable. The log file has the details.' -Level WARN
        return @()
    }
}

function Get-DeploymentHealthCounts {
    <#
    .SYNOPSIS
        Returns aggregate deployment health counts.
    #>
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][PSCustomObject[]]$DeploymentData
    )

    $total = $DeploymentData.Count
    $withErrors = @($DeploymentData | Where-Object { $_.NumberErrors -gt 0 }).Count
    $totalTargeted = ($DeploymentData | Measure-Object -Property NumberTargeted -Sum).Sum
    $totalSuccess  = ($DeploymentData | Measure-Object -Property NumberSuccess -Sum).Sum
    $overallPct = if ($totalTargeted -gt 0) { [math]::Round(($totalSuccess / $totalTargeted) * 100, 1) } else { 0 }

    return [PSCustomObject]@{
        TotalDeployments  = $total
        FailedDeployments = $withErrors
        OverallCompliance = $overallPct
    }
}

# ---------------------------------------------------------------------------
# Content Distribution Health
# ---------------------------------------------------------------------------

function Get-ContentDistributionHealth {
    <#
    .SYNOPSIS
        Bulk WMI query for content distribution status, returns only items with failures or in-progress.
    #>
    Write-Log "Running bulk content distribution status query..."

    $raw = Invoke-CMWmiQuery -Query 'SELECT PackageID, State FROM SMS_PackageStatusDistPointsSummarizer' -Option Fast -ErrorAction Stop

    # Aggregate per PackageID using hashtable
    $byPackage = @{}
    foreach ($row in $raw) {
        $pkgId = $row.PackageID
        if (-not $byPackage.ContainsKey($pkgId)) {
            $byPackage[$pkgId] = @{ TotalDPs = 0; Installed = 0; InProgress = 0; Failed = 0 }
        }
        $byPackage[$pkgId].TotalDPs++

        # State values per SMS_PackageStatusDistPointsSummarizer:
        # 0 INSTALLED, 1 INSTALL_PENDING, 2 INSTALL_RETRYING, 3 INSTALL_FAILED,
        # 4 REMOVAL_PENDING, 5 REMOVAL_RETRYING, 6 REMOVAL_FAILED,
        # 7 CONTENT_UPDATING, 8 CONTENT_MONITORING.
        switch ([int]$row.State) {
            0       { $byPackage[$pkgId].Installed++ }
            8       { $byPackage[$pkgId].Installed++ }
            { $_ -in 1, 2, 4, 5, 7 } { $byPackage[$pkgId].InProgress++ }
            { $_ -in 3, 6 }          { $byPackage[$pkgId].Failed++ }
        }
    }

    # Filter to only items with failures or in-progress
    $results = foreach ($pkgId in $byPackage.Keys) {
        $s = $byPackage[$pkgId]
        if ($s.Failed -gt 0 -or $s.InProgress -gt 0) {
            $pct = if ($s.TotalDPs -gt 0) { [math]::Round(($s.Installed / $s.TotalDPs) * 100, 1) } else { 0 }

            [PSCustomObject]@{
                PackageID       = $pkgId
                TotalDPs        = $s.TotalDPs
                InstalledCount  = $s.Installed
                InProgressCount = $s.InProgress
                FailedCount     = $s.Failed
                PctComplete     = "$pct%"
            }
        }
    }

    Write-Log "Content health: $(@($results).Count) items with failures or in-progress out of $($byPackage.Count) total"
    return $results
}

function Get-ContentHealthCounts {
    <#
    .SYNOPSIS
        Returns aggregate content distribution health counts.
    #>
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][PSCustomObject[]]$ContentData
    )

    $totalWithIssues = $ContentData.Count
    $totalFailedPairs = ($ContentData | Measure-Object -Property FailedCount -Sum).Sum

    return [PSCustomObject]@{
        TotalContentWithIssues = $totalWithIssues
        TotalFailedPairs       = [int]$totalFailedPairs
    }
}

# ---------------------------------------------------------------------------
# Content Name Resolution
# ---------------------------------------------------------------------------

function Get-ContentNameMap {
    <#
    .SYNOPSIS
        Builds a hashtable mapping PackageID to content name and type.
    .DESCRIPTION
        Queries SMS_PackageBaseclass for all non-application content (packages, task sequences,
        boot images, OS images, driver packages, software update groups). Unresolved IDs
        (typically application deployment type content) can be labeled by the caller.
    #>
    Write-Log "Building content name lookup..."
    $map = @{}

    try {
        $packages = Invoke-CMWmiQuery -Query 'SELECT PackageID, Name, PackageType FROM SMS_PackageBaseclass' -Option Fast -ErrorAction Stop

        foreach ($p in $packages) {
            # PackageType values per SMS_PackageBaseclass.
            $typeName = switch ([int]$p.PackageType) {
                0   { 'Package' }
                3   { 'Driver Package' }
                4   { 'Task Sequence' }
                5   { 'Software Update' }
                6   { 'Device Setting' }
                7   { 'Virtual App' }
                8   { 'Application' }
                257 { 'OS Image' }
                258 { 'Boot Image' }
                259 { 'OS Upgrade' }
                default { "Type $($p.PackageType)" }
            }
            $map[$p.PackageID] = @{ Name = $p.Name; Type = $typeName }
        }

        Write-Log "Content name lookup: $($map.Count) items resolved"
    }
    catch {
        Write-Log "Failed to build content name lookup: $_" -Level WARN -Quiet
        Write-Log 'The content name lookup failed. The log file has the details.' -Level WARN
    }

    return $map
}

# ---------------------------------------------------------------------------
# Site inventory export
# ---------------------------------------------------------------------------

function Get-HygieneInventory {
    <#
    .SYNOPSIS
        Returns a list of applications, packages, task sequences, and collection references.

    .DESCRIPTION
        Reads metadata from the SMS Provider. It never reads or copies content files.
        Size values are the raw values reported by ConfigMgr; SizeField names the
        provider property so the export does not imply a unit conversion.
    #>
    $applications = @(Get-CMApplication -ErrorAction Stop | ForEach-Object {
        [pscustomobject]@{
            CI_ID = [int]$_.CI_ID
            CI_UniqueID = [string]$_.ModelName
            ModelName = [string]$_.ModelName
            LocalizedDisplayName = [string]$_.LocalizedDisplayName
            NumberOfDeploymentTypes = [int]$_.NumberOfDeploymentTypes
            SDMPackageXML = [string]$_.SDMPackageXML
        }
    })
    $packages = @(Get-CMPackage -PackageType RegularPackage -Fast -ErrorAction Stop | ForEach-Object {
        [pscustomobject]@{
            PackageID = [string]$_.PackageID
            Name = [string]$_.Name
            PackageType = [int]$_.PackageType
            PackageSize = $_.PackageSize
            PkgSourcePath = [string]$_.PkgSourcePath
        }
    })
    $taskSequences = @(Get-CMTaskSequence -Fast -ErrorAction Stop | ForEach-Object {
        [pscustomobject]@{
            PackageID = [string]$_.PackageID
            Name = [string]$_.Name
            PackageType = 4
            PackageSize = $_.PackageSize
            PkgSourcePath = [string]$_.PkgSourcePath
        }
    })
    $contentInfo = @(Invoke-CMWmiQuery -Query 'SELECT ObjectID, ObjectType, SourceSize FROM SMS_ObjectContentInfo WHERE ObjectType = 0 OR ObjectType = 4 OR ObjectType = 512' -Option Fast -ErrorAction Stop)
    $applicationAssignments = @(Invoke-CMWmiQuery -Query 'SELECT AssignedCI_UniqueID, CollectionName, TargetCollectionID FROM SMS_ApplicationAssignment' -Option Fast -ErrorAction Stop)
    $advertisements = @(Invoke-CMWmiQuery -Query 'SELECT PackageID, CollectionID FROM SMS_Advertisement' -Option Fast -ErrorAction Stop)
    $collections = @(Invoke-CMWmiQuery -Query 'SELECT CollectionID, Name FROM SMS_Collection' -Option Fast -ErrorAction Stop)
    $collectionDependencies = @(Invoke-CMWmiQuery -Query 'SELECT DependentCollectionID, RelationshipType, SourceCollectionID FROM SMS_CollectionDependencies' -Option Fast -ErrorAction Stop)

    $collectionNames = @{}
    foreach ($collection in $collections) {
        $id = [string]$collection.CollectionID
        if ($id) { $collectionNames[$id] = [string]$collection.Name }
    }

    $contentByObject = @{}
    foreach ($content in $contentInfo) {
        $objectId = [string]$content.ObjectID
        if (-not $objectId) { continue }
        $contentByObject[('{0}|{1}' -f [int]$content.ObjectType, $objectId)] = [long]$content.SourceSize
    }

    $locationsByModel = @{}
    if ($applications.Count -gt 0) {
        $applicationsForParsing = @($applications | ForEach-Object {
            [pscustomobject]@{
                CI_ID = $_.CI_ID
                ModelName = $_.ModelName
                Name = $_.LocalizedDisplayName
                NumberOfDeploymentTypes = $_.NumberOfDeploymentTypes
                SDMPackageXML = $_.SDMPackageXML
            }
        })
        $appByCiId = @{}
        foreach ($app in $applications) { $appByCiId[[int]$app.CI_ID] = $app }
        $parsed = ConvertTo-HygRelationships -Applications $applicationsForParsing
        foreach ($location in @($parsed.ContentLocations)) {
            $app = $appByCiId[[int]$location.AppCIID]
            if (-not $app -or -not $app.ModelName -or -not $location.Location) { continue }
            $model = [string]$app.ModelName
            $locationsByModel[$model] = @($locationsByModel[$model]) + [string]$location.Location
        }
    }

    $appReferences = @{}
    foreach ($assignment in $applicationAssignments) {
        $uniqueId = [string]$assignment.AssignedCI_UniqueID
        if (-not $uniqueId) { continue }
        $collectionId = [string]$assignment.TargetCollectionID
        $collectionName = [string]$assignment.CollectionName
        if (-not $collectionName -and $collectionId) { $collectionName = [string]$collectionNames[$collectionId] }
        $label = 'Application deployment: {0}{1}' -f $collectionName, $(if ($collectionId) { ' [' + $collectionId + ']' } else { '' })
        $appReferences[$uniqueId] = @($appReferences[$uniqueId]) + $label
    }

    $packageReferences = @{}
    foreach ($advertisement in $advertisements) {
        $packageId = [string]$advertisement.PackageID
        if (-not $packageId) { continue }
        $collectionId = [string]$advertisement.CollectionID
        $collectionName = [string]$collectionNames[$collectionId]
        $label = 'Package deployment: {0}{1}' -f $collectionName, $(if ($collectionId) { ' [' + $collectionId + ']' } else { '' })
        $packageReferences[$packageId] = @($packageReferences[$packageId]) + $label
    }

    $rows = New-Object System.Collections.Generic.List[object]
    foreach ($app in $applications) {
        $model = [string]$app.ModelName
        $sourcePaths = @($locationsByModel[$model] | Where-Object { $_ } | Sort-Object -Unique) -join '; '
        $references = @($appReferences[[string]$app.CI_UniqueID] | Where-Object { $_ } | Sort-Object -Unique) -join '; '
        $size = $null
        $contentKey = '512|{0}' -f $model
        if ($contentByObject.ContainsKey($contentKey)) { $size = $contentByObject[$contentKey] }
        $rows.Add([pscustomobject][ordered]@{
            ItemType = 'Application'
            Name = [string]$app.LocalizedDisplayName
            ObjectID = $model
            Size = $size
            SizeField = 'SMS_ObjectContentInfo.SourceSize'
            SourcePath = $sourcePaths
            CollectionReferences = $references
        })
    }

    foreach ($package in @($packages) + @($taskSequences)) {
        $type = [int]$package.PackageType
        $itemType = if ($type -eq 4) { 'Task Sequence' } else { 'Package' }
        $packageId = [string]$package.PackageID
        $references = @($packageReferences[$packageId] | Where-Object { $_ } | Sort-Object -Unique) -join '; '
        $contentKey = '{0}|{1}' -f $type, $packageId
        $size = $null
        $sizeField = ''
        if ($contentByObject.ContainsKey($contentKey)) {
            $size = $contentByObject[$contentKey]
            $sizeField = 'SMS_ObjectContentInfo.SourceSize'
        }
        elseif ($null -ne $package.PackageSize) {
            $size = [long]$package.PackageSize
            $sizeField = if ($type -eq 4) { 'SMS_TaskSequencePackage.PackageSize' } else { 'SMS_Package.PackageSize' }
        }
        $rows.Add([pscustomobject][ordered]@{
            ItemType = $itemType
            Name = [string]$package.Name
            ObjectID = $packageId
            Size = $size
            SizeField = $sizeField
            SourcePath = [string]$package.PkgSourcePath
            CollectionReferences = $references
        })
    }

    foreach ($dependency in $collectionDependencies) {
        $dependentId = [string]$dependency.DependentCollectionID
        $sourceId = [string]$dependency.SourceCollectionID
        $relationship = switch ([int]$dependency.RelationshipType) {
            1 { 'Limiting' }
            2 { 'Include' }
            3 { 'Exclude' }
            default { 'Type {0}' -f [int]$dependency.RelationshipType }
        }
        $dependentName = [string]$collectionNames[$dependentId]
        $sourceName = [string]$collectionNames[$sourceId]
        $rows.Add([pscustomobject][ordered]@{
            ItemType = 'Collection Reference'
            Name = ('{0} -> {1}' -f $dependentName, $sourceName)
            ObjectID = $dependentId
            Size = $null
            SizeField = ''
            SourcePath = ''
            CollectionReferences = ('{0}: {1} [{2}]' -f $relationship, $sourceName, $sourceId)
        })
    }

    return @($rows | Sort-Object ItemType, Name, ObjectID)
}

# ---------------------------------------------------------------------------
# Distribution Point Health
# ---------------------------------------------------------------------------

function Get-DPHealth {
    <#
    .SYNOPSIS
        Returns distribution point health by combining ConfigMgr cmdlets with WMI site system summarizer.
    #>
    Write-Log "Querying distribution point health..."

    # Get DPs from CM
    $dps = Get-CMDistributionPoint -ErrorAction Stop

    # Get site system status via WMI
    $sysStatus = Invoke-CMWmiQuery -Query "SELECT SiteSystem, Status FROM SMS_SiteSystemSummarizer WHERE Role = 'SMS Distribution Point'" -Option Fast -ErrorAction Stop

    # SMS_SiteSystemSummarizer has one instance per storage object, so a DP
    # server can appear multiple times -- keep the worst (highest) status.
    $statusLookup = @{}
    if ($sysStatus) {
        foreach ($ss in $sysStatus) {
            $name = ''
            if ($ss.SiteSystem -match '\\\\([^\\]+)\\?') {
                $name = $Matches[1].ToUpper()
            }
            elseif ($ss.SiteSystem) {
                $name = ([string]$ss.SiteSystem).Trim().ToUpper()
            }
            if ($name) {
                $val = [int]$ss.Status
                if (-not $statusLookup.ContainsKey($name) -or $val -gt $statusLookup[$name]) {
                    $statusLookup[$name] = $val
                }
            }
        }
    }

    $results = foreach ($dp in $dps) {
        $serverName = ''
        if ($dp.NetworkOSPath -match '\\\\(.+)') {
            $serverName = $Matches[1].TrimEnd('\').ToUpper()
        }

        $siteCode = $dp.SiteCode

        # IsPullDP is not a top-level property on SMS_SCI_SysResUse; it lives
        # in the embedded Props array.
        $isPullDP = 'No'
        try {
            $pullProp = @($dp.Props) | Where-Object { $_.PropertyName -eq 'IsPullDP' } | Select-Object -First 1
            if ($pullProp -and [int]$pullProp.Value -ne 0) { $isPullDP = 'Yes' }
        } catch { $null = $_ }

        $statusVal = if ($statusLookup.ContainsKey($serverName)) { $statusLookup[$serverName] } else { -1 }
        $statusText = switch ($statusVal) {
            0 { 'OK' }
            1 { 'Warning' }
            2 { 'Critical' }
            default { 'Unknown' }
        }

        [PSCustomObject]@{
            DPName        = $serverName
            SiteCode      = $siteCode
            Status        = $statusText
            StatusValue   = $statusVal
            IsPullDP      = $isPullDP
            TotalContent  = 0
            FailedContent = 0
        }
    }

    Write-Log "Found $(@($results).Count) distribution points"
    return $results
}

function Get-DPDetails {
    <#
    .SYNOPSIS
        Returns content status for a specific distribution point from cached bulk status data.
    #>
    param(
        [Parameter(Mandatory)][string]$DPName,
        [Parameter(Mandatory)][AllowEmptyCollection()][PSCustomObject[]]$StatusRows
    )

    $dpRows = $StatusRows | Where-Object { $_.DPName -eq $DPName }
    return $dpRows
}

function Get-DPHealthCounts {
    <#
    .SYNOPSIS
        Returns aggregate distribution point health counts.
    #>
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][PSCustomObject[]]$DPData
    )

    $total   = $DPData.Count
    $offline = @($DPData | Where-Object { $_.Status -eq 'Critical' }).Count
    $warning = @($DPData | Where-Object { $_.Status -eq 'Warning' }).Count

    return [PSCustomObject]@{
        TotalDPs      = $total
        OfflineCount  = $offline
        DegradedCount = $warning
    }
}

# ---------------------------------------------------------------------------
# Client Health (SQL)
# ---------------------------------------------------------------------------

function Get-ClientHealthSummary {
    <#
    .SYNOPSIS
        Queries CM database for client health summary data.
    #>
    param(
        [Parameter(Mandatory)][string]$SQLServer,
        [Parameter(Mandatory)][string]$SiteCode,
        [bool]$TrustServerCertificate,
        $SignIn
    )

    Write-Log "Querying client health from SQL ($SQLServer)..."

    # v_CH_ClientSummary has no HealthState or LastOnline column. Health
    # pass/fail comes from LastEvaluationHealthy (1 pass, 2 fail, 3/NULL
    # unknown) and the activity timestamp is LastActiveTime.
    $query = @(
        "SELECT",
        "    sys.Name0 AS DeviceName,",
        "    ISNULL(ch.LastEvaluationHealthy, 3) AS LastEvaluationHealthy,",
        "    ISNULL(ch.ClientActiveStatus, 0) AS ClientActiveStatus,",
        "    ch.LastActiveTime,",
        "    ch.LastDDR,",
        "    ch.LastPolicyRequest,",
        "    ch.LastHW AS LastHWInventory,",
        "    ch.LastHealthEvaluation,",
        "    ch.ClientStateDescription,",
        "    sys.Client_Version0 AS ClientVersion,",
        "    sys.Operating_System_Name_and0 AS OperatingSystem",
        "FROM v_CH_ClientSummary ch",
        "JOIN v_R_System sys ON ch.ResourceID = sys.ResourceID",
        "WHERE sys.Client0 = 1"
    ) -join "`r`n"

    try {
        $rows = Invoke-HygieneSqlQuery -SQLServer $SQLServer -SiteCode $SiteCode -Query $query -TrustServerCertificate $TrustServerCertificate -SignIn $SignIn

        $results = foreach ($r in $rows) {
            $healthVal = [int]$r.LastEvaluationHealthy
            $healthText = switch ($healthVal) {
                1 { 'Healthy' }
                2 { 'Unhealthy' }
                default { 'Unknown' }
            }
            $activeText = switch ([int]$r.ClientActiveStatus) {
                1 { 'Active' }
                0 { 'Inactive' }
                default { 'Unknown' }
            }

            [PSCustomObject]@{
                DeviceName          = $r.DeviceName
                HealthState         = $healthText
                HealthStateValue    = $healthVal
                ActiveStatus        = $activeText
                ActiveStatusValue   = [int]$r.ClientActiveStatus
                LastOnlineTime      = $r.LastActiveTime
                LastDDR             = $r.LastDDR
                LastPolicyRequest   = $r.LastPolicyRequest
                LastHWInventory     = $r.LastHWInventory
                LastHealthEvaluation = $r.LastHealthEvaluation
                ClientState         = [string]$r.ClientStateDescription
                ClientVersion       = $r.ClientVersion
                OperatingSystem     = $r.OperatingSystem
            }
        }

        Write-Log "Retrieved $(@($results).Count) client health records"
        return $results
    }
    catch {
        Write-Log "Client health SQL query failed: $_" -Level ERROR -Quiet
        Write-Log 'Client health SQL query failed. The log file has the details.' -Level ERROR
        throw
    }
}

function Get-ClientHealthCounts {
    <#
    .SYNOPSIS
        Returns aggregate client health counts from cached data.
    #>
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][PSCustomObject[]]$ClientData
    )

    $healthy   = @($ClientData | Where-Object { $_.HealthStateValue -eq 1 }).Count
    $unhealthy = @($ClientData | Where-Object { $_.HealthStateValue -eq 2 }).Count
    $inactive  = @($ClientData | Where-Object { $_.ActiveStatusValue -eq 0 }).Count

    return [PSCustomObject]@{
        HealthyCount   = $healthy
        UnhealthyCount = $unhealthy
        InactiveCount  = $inactive
    }
}

# ---------------------------------------------------------------------------
# Inactive Devices (SQL)
# ---------------------------------------------------------------------------

function Get-InactiveDevices {
    <#
    .SYNOPSIS
        Queries CM database for devices exceeding the inactivity threshold.
    #>
    param(
        [Parameter(Mandatory)][string]$SQLServer,
        [Parameter(Mandatory)][string]$SiteCode,
        [int]$ThresholdDays = 14,
        [bool]$TrustServerCertificate,
        $SignIn
    )

    Write-Log "Querying inactive devices (threshold: $ThresholdDays days)..."

    # v_CH_ClientSummary has no LastOnline column; LastActiveTime is the
    # activity timestamp. COALESCE covers clients that never sent a DDR.
    $query = @(
        "SELECT",
        "    sys.Name0 AS DeviceName,",
        "    ch.LastActiveTime,",
        "    ch.LastDDR,",
        "    DATEDIFF(day, COALESCE(ch.LastDDR, ch.LastActiveTime), GETDATE()) AS DaysSinceContact,",
        "    sys.Operating_System_Name_and0 AS OperatingSystem,",
        "    sys.Client_Version0 AS ClientVersion",
        "FROM v_CH_ClientSummary ch",
        "JOIN v_R_System sys ON ch.ResourceID = sys.ResourceID",
        "WHERE sys.Client0 = 1",
        "  AND (DATEDIFF(day, COALESCE(ch.LastDDR, ch.LastActiveTime), GETDATE()) > $ThresholdDays",
        "       OR COALESCE(ch.LastDDR, ch.LastActiveTime) IS NULL)",
        "ORDER BY DaysSinceContact DESC"
    ) -join "`r`n"

    try {
        $rows = Invoke-HygieneSqlQuery -SQLServer $SQLServer -SiteCode $SiteCode -Query $query -TrustServerCertificate $TrustServerCertificate -SignIn $SignIn

        $results = foreach ($r in $rows) {
            [PSCustomObject]@{
                DeviceName       = $r.DeviceName
                LastOnlineTime   = $r.LastActiveTime
                LastDDR          = $r.LastDDR
                DaysSinceContact = $(if ($r.DaysSinceContact -is [System.DBNull] -or $null -eq $r.DaysSinceContact) { $null } else { [int]$r.DaysSinceContact })
                OperatingSystem  = $r.OperatingSystem
                ClientVersion    = $r.ClientVersion
            }
        }

        Write-Log "Found $(@($results).Count) inactive devices (>$ThresholdDays days)"
        return $results
    }
    catch {
        Write-Log "Inactive devices SQL query failed: $_" -Level ERROR -Quiet
        Write-Log 'Inactive devices SQL query failed. The log file has the details.' -Level ERROR
        throw
    }
}

function Get-InactiveDeviceCounts {
    <#
    .SYNOPSIS
        Returns inactive device count from cached data.
    #>
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][PSCustomObject[]]$DeviceData
    )

    return [PSCustomObject]@{
        InactiveCount = $DeviceData.Count
    }
}

# ---------------------------------------------------------------------------
# Site Health (WMI)
# ---------------------------------------------------------------------------

function Get-SiteComponentHealth {
    <#
    .SYNOPSIS
        Queries SMS_ComponentSummarizer for component health status.
    #>
    Write-Log "Querying site component health..."

    try {
        $raw = Invoke-CMWmiQuery -Query "SELECT ComponentName, MachineName, Status, State, AvailabilityState, NextScheduledTime, LastStarted, TallyInterval FROM SMS_ComponentSummarizer WHERE TallyInterval = '0001128000100008'" -Option Fast -ErrorAction Stop

        $results = foreach ($c in $raw) {
            $statusText = switch ([int]$c.Status) {
                0 { 'OK' }
                1 { 'Warning' }
                2 { 'Critical' }
                default { "Unknown ($($c.Status))" }
            }

            $stateText = switch ([int]$c.State) {
                0 { 'Stopped' }
                1 { 'Started' }
                2 { 'Paused' }
                3 { 'Installing' }
                4 { 'Re-installing' }
                5 { 'De-installing' }
                default { "Unknown ($($c.State))" }
            }

            [PSCustomObject]@{
                ComponentName    = $c.ComponentName
                MachineName      = $c.MachineName
                Status           = $statusText
                StatusValue      = [int]$c.Status
                State            = $stateText
                AvailabilityState = [int]$c.AvailabilityState
                LastStarted      = $c.LastStarted
                ItemType         = 'Component'
            }
        }

        Write-Log "Retrieved $(@($results).Count) component status records"
        return $results
    }
    catch {
        Write-Log "Site component health query failed: $_" -Level ERROR -Quiet
        Write-Log 'Site component health query failed. The log file has the details.' -Level ERROR
        throw
    }
}

function Get-SiteSystemHealth {
    <#
    .SYNOPSIS
        Queries SMS_SiteSystemSummarizer for site system role health.
    #>
    Write-Log "Querying site system health..."

    try {
        $raw = Invoke-CMWmiQuery -Query 'SELECT SiteSystem, SiteCode, Role, Status, AvailabilityState FROM SMS_SiteSystemSummarizer' -Option Fast -ErrorAction Stop

        $results = foreach ($s in $raw) {
            $serverName = ''
            if ($s.SiteSystem -match '\\\\([^\\]+)\\?') {
                $serverName = $Matches[1].ToUpper()
            }
            elseif ($s.SiteSystem) {
                $serverName = ([string]$s.SiteSystem).Trim().ToUpper()
            }

            $statusText = switch ([int]$s.Status) {
                0 { 'OK' }
                1 { 'Warning' }
                2 { 'Critical' }
                default { "Unknown ($($s.Status))" }
            }

            [PSCustomObject]@{
                ServerName        = $serverName
                SiteCode          = $s.SiteCode
                RoleName          = $s.Role
                Status            = $statusText
                StatusValue       = [int]$s.Status
                AvailabilityState = [int]$s.AvailabilityState
                ItemType          = 'Site System'
            }
        }

        Write-Log "Retrieved $(@($results).Count) site system status records"
        return $results
    }
    catch {
        Write-Log "Site system health query failed: $_" -Level ERROR -Quiet
        Write-Log 'Site system health query failed. The log file has the details.' -Level ERROR
        throw
    }
}

function Get-SiteHealthCounts {
    <#
    .SYNOPSIS
        Returns aggregate site health counts.
    #>
    param(
        [AllowEmptyCollection()][PSCustomObject[]]$ComponentData = @(),
        [AllowEmptyCollection()][PSCustomObject[]]$SystemData = @()
    )

    $allItems = @($ComponentData) + @($SystemData)
    $ok       = @($allItems | Where-Object { $_.StatusValue -eq 0 }).Count
    $warning  = @($allItems | Where-Object { $_.StatusValue -eq 1 }).Count
    $critical = @($allItems | Where-Object { $_.StatusValue -eq 2 }).Count

    return [PSCustomObject]@{
        OKCount       = $ok
        WarningCount  = $warning
        CriticalCount = $critical
    }
}

# ---------------------------------------------------------------------------
# Metrics history (feeds the Trends view)
# ---------------------------------------------------------------------------

function Add-MetricsHistoryEntry {
    <#
    .SYNOPSIS
        Appends one snapshot row of health counts to the metrics history CSV.
    .DESCRIPTION
        One row per completed refresh. Rows older than 180 days are pruned on
        write so the file stays bounded. Any count object may be $null (for example,
        SQL views skipped); those columns are recorded empty.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification='Appends one row to the app-local history CSV.')]
    param(
        [Parameter(Mandatory)][string]$HistoryPath,
        [PSCustomObject]$DeploymentCounts,
        [PSCustomObject]$ContentCounts,
        [PSCustomObject]$DPCounts,
        [PSCustomObject]$ClientCounts,
        [PSCustomObject]$InactiveCounts,
        [PSCustomObject]$SiteCounts
    )

    try {
        $row = [PSCustomObject]@{
            Timestamp          = (Get-Date).ToString('o')
            DeploymentTotal    = if ($DeploymentCounts) { [int]$DeploymentCounts.TotalDeployments }  else { '' }
            DeploymentFailed   = if ($DeploymentCounts) { [int]$DeploymentCounts.FailedDeployments } else { '' }
            CompliancePct      = if ($DeploymentCounts) { [double]$DeploymentCounts.OverallCompliance } else { '' }
            ContentIssues      = if ($ContentCounts)    { [int]$ContentCounts.TotalContentWithIssues } else { '' }
            ContentFailedPairs = if ($ContentCounts)    { [int]$ContentCounts.TotalFailedPairs }     else { '' }
            DPTotal            = if ($DPCounts)         { [int]$DPCounts.TotalDPs }                  else { '' }
            DPOffline          = if ($DPCounts)         { [int]$DPCounts.OfflineCount }              else { '' }
            DPDegraded         = if ($DPCounts)         { [int]$DPCounts.DegradedCount }             else { '' }
            ClientHealthy      = if ($ClientCounts)     { [int]$ClientCounts.HealthyCount }          else { '' }
            ClientUnhealthy    = if ($ClientCounts)     { [int]$ClientCounts.UnhealthyCount }        else { '' }
            ClientInactive     = if ($ClientCounts)     { [int]$ClientCounts.InactiveCount }         else { '' }
            InactiveDevices    = if ($InactiveCounts)   { [int]$InactiveCounts.InactiveCount }       else { '' }
            SiteOK             = if ($SiteCounts)       { [int]$SiteCounts.OKCount }                 else { '' }
            SiteWarning        = if ($SiteCounts)       { [int]$SiteCounts.WarningCount }            else { '' }
            SiteCritical       = if ($SiteCounts)       { [int]$SiteCounts.CriticalCount }           else { '' }
        }

        # The file is read whole, the new row is added, rows older than 180 days are dropped, and the file is
        # written again in one swap. A write that fails keeps the old file.
        # Two windows add a row without losing each other's row: the read and the swap run under the lock of the file.
        $lock = Enter-SuiteFileLock -Path $HistoryPath
        if (-not $lock) { throw 'The metrics history file is in use by another window.' }
        try {
            $existing = $null
            if (Test-Path -LiteralPath $HistoryPath) {
                # A file that does not read as CSV keeps its text: the new row goes to the end of it.
                try { $existing = @(Import-Csv -LiteralPath $HistoryPath -ErrorAction Stop) }
                catch {
                    Write-Log "The metrics history file does not read as CSV, so the row is appended: $_" -Level WARN -Quiet
                    $line = @($row | ConvertTo-Csv -NoTypeInformation)[1]
                    Add-Content -LiteralPath $HistoryPath -Value $line -Encoding UTF8
                    return
                }
            }
            $cutoff = (Get-Date).AddDays(-180)
            $kept = @(@($existing) + $row | Where-Object {
                $ts = $_.Timestamp -as [datetime]
                $ts -and $ts -ge $cutoff
            })
            Export-SuiteCsv -InputObject $kept -Path $HistoryPath
        }
        finally { Exit-SuiteFileLock -Lock $lock }

        Write-Log "Metrics history: snapshot appended ($($kept.Count) rows retained)" -Quiet
    }
    catch {
        Write-Log "Failed to append metrics history: $_" -Level WARN -Quiet
        Write-Log 'The metrics history was not saved. The log file has the details.' -Level WARN
    }
}

function Get-MetricsHistory {
    <#
    .SYNOPSIS
        Returns metrics history rows within the last N days, oldest first.
    #>
    param(
        [Parameter(Mandatory)][string]$HistoryPath,
        [int]$Days = 30
    )

    if (-not (Test-Path -LiteralPath $HistoryPath)) { return @() }

    try {
        $cutoff = (Get-Date).AddDays(-$Days)
        $rows = @(Import-Csv -LiteralPath $HistoryPath) | ForEach-Object {
            $ts = $_.Timestamp -as [datetime]
            if ($ts -and $ts -ge $cutoff) {
                $_ | Add-Member -NotePropertyName TimestampValue -NotePropertyValue $ts -PassThru
            }
        }
        return @($rows | Sort-Object TimestampValue)
    }
    catch {
        Write-Log "Failed to read metrics history: $_" -Level WARN -Quiet
        Write-Log 'The metrics history was not read. The log file has the details.' -Level WARN
        return @()
    }
}

function Get-MetricsSeries {
    <#
    .SYNOPSIS
        Returns one metric's samples within the last N days, oldest first,
        as T (timestamp) and V (value) pairs. A blank or nonnumeric value
        is skipped.
    #>
    param(
        [Parameter(Mandatory)][string]$HistoryPath,
        [Parameter(Mandatory)][string]$Column,
        [int]$Days = 30
    )

    $value = 0.0
    foreach ($r in @(Get-MetricsHistory -HistoryPath $HistoryPath -Days $Days)) {
        $p = $r.PSObject.Properties[$Column]
        if ($p -and [double]::TryParse([string]$p.Value, [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$value)) {
            [PSCustomObject]@{ T = $r.TimestampValue; V = $value }
        }
    }
}

# ---------------------------------------------------------------------------
# Export
# ---------------------------------------------------------------------------

function Export-HygieneTableCsv {
    <#
    .SYNOPSIS
        Exports a DataTable to CSV.
    #>
    param(
        [Parameter(Mandatory)][System.Data.DataTable]$DataTable,
        [Parameter(Mandatory)][string]$OutputPath
    )

    $rows = @()
    foreach ($row in $DataTable.Rows) {
        $obj = [ordered]@{}
        foreach ($col in $DataTable.Columns) {
            $obj[$col.ColumnName] = $row[$col.ColumnName]
        }
        $rows += [PSCustomObject]$obj
    }

    if ($rows.Count -eq 0) {
        # Export-SuiteCsv writes an empty file for no rows; the file keeps the column names.
        $header = (($DataTable.Columns | ForEach-Object { '"{0}"' -f ($_.ColumnName -replace '"', '""') }) -join ',') + "`r`n"
        $fullPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputPath)
        [void][System.IO.Directory]::CreateDirectory([System.IO.Path]::GetDirectoryName($fullPath))
        [System.IO.File]::WriteAllText($fullPath, $header, (New-Object System.Text.UTF8Encoding($true)))
    }
    else { Export-SuiteCsv -InputObject $rows -Path $OutputPath }
    Write-Log "Exported CSV to $OutputPath"
}

function Export-HygieneTableHtml {
    <#
    .SYNOPSIS
        Exports a DataTable to a self-contained HTML report. Status conveyed
        by glyph prefix (and bold for nonzero failure counts), not color
        (WCAG SC 1.4.1: no red / yellow / green status coloring).
    #>
    param(
        [Parameter(Mandatory)][System.Data.DataTable]$DataTable,
        [Parameter(Mandatory)][string]$OutputPath,
        [string]$ReportTitle = 'Health Status Report'
    )

    $parentDir = Split-Path -Path $OutputPath -Parent
    if ($parentDir -and -not (Test-Path -LiteralPath $parentDir)) {
        New-Item -ItemType Directory -Path $parentDir -Force | Out-Null
    }

    # Brand: glyph + bold weight communicate severity, not color (WCAG SC
    # 1.4.1). Accent #0078D4 used only for the H1 / table header chrome,
    # which is brand-permitted (it's not status).
    $css = @(
        '<style>',
        'body { font-family: "Segoe UI", Arial, sans-serif; margin: 20px; background: #fafafa; color: #1f1f1f; }',
        'h1 { color: #0078D4; margin-bottom: 4px; }',
        '.summary { color: #666; margin-bottom: 12px; font-size: 0.9em; }',
        'table { border-collapse: collapse; width: 100%; margin-top: 12px; }',
        'th { background: #0078D4; color: #fff; padding: 8px 12px; text-align: left; }',
        'td { padding: 6px 12px; border-bottom: 1px solid #e0e0e0; }',
        'tr:nth-child(even) { background: #f5f5f5; }',
        '.attn { font-weight: bold; }',
        '.glyph { font-family: "Segoe UI Symbol", "Segoe UI", sans-serif; padding-right: 4px; }',
        '</style>'
    ) -join "`r`n"

    # Glyphs: U+2713 U+2713, U+26A0 U+26A0, U+2717 U+2717, U+22EF U+22EF.
    $glyphOK    = [char]0x2713
    $glyphWarn  = [char]0x26A0
    $glyphErr   = [char]0x2717

    # Every value comes from the site (a device, a deployment, a collection) and goes into markup as text.
    $encode = { param($Text) [System.Net.WebUtility]::HtmlEncode([string]$Text) }
    $safeTitle = & $encode $ReportTitle
    $headerRow = ($DataTable.Columns | ForEach-Object { "<th>$(& $encode $_.ColumnName)</th>" }) -join ''
    $bodyRows = foreach ($row in $DataTable.Rows) {
        $cells = foreach ($col in $DataTable.Columns) {
            $val = [string]$row[$col.ColumnName]
            $prefix = ''
            $cssClass = ''

            if ($col.ColumnName -match 'Failed|Error|Critical|Unhealthy' -and $val -match '^\d+$' -and [int]$val -gt 0) {
                $prefix = '<span class="glyph">' + $glyphErr + '</span>'
                $cssClass = ' class="attn"'
            }
            elseif ($col.ColumnName -match 'InProgress|Warning|Degraded' -and $val -match '^\d+$' -and [int]$val -gt 0) {
                $prefix = '<span class="glyph">' + $glyphWarn + '</span>'
                $cssClass = ' class="attn"'
            }
            elseif ($val -in 'OK', 'Healthy', 'Active') {
                $prefix = '<span class="glyph">' + $glyphOK + '</span>'
            }
            elseif ($val -in 'Critical', 'Error', 'Unhealthy', 'Failed') {
                $prefix = '<span class="glyph">' + $glyphErr + '</span>'
                $cssClass = ' class="attn"'
            }
            elseif ($val -in 'Warning', 'Degraded', 'In Progress') {
                $prefix = '<span class="glyph">' + $glyphWarn + '</span>'
                $cssClass = ' class="attn"'
            }
            "<td$cssClass>$prefix$(& $encode $val)</td>"
        }
        "<tr>$($cells -join '')</tr>"
    }

    $html = @(
        '<!DOCTYPE html>',
        '<html><head><meta charset="utf-8"><title>' + $safeTitle + '</title>',
        $css,
        '</head><body>',
        "<h1>$safeTitle</h1>",
        "<div class='summary'>Generated: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') | Rows: $($DataTable.Rows.Count)</div>",
        "<table><thead><tr>$headerRow</tr></thead>",
        "<tbody>$($bodyRows -join "`r`n")</tbody></table>",
        '</body></html>'
    ) -join "`r`n"

    Set-Content -LiteralPath $OutputPath -Value $html -Encoding UTF8
    Write-Log "Exported HTML to $OutputPath"
}

function New-HygieneLiveSummaryText {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification='Builds a value in memory; changes no state.')]
    <#
    .SYNOPSIS
        Returns a plain text summary of all health counts for clipboard/log.
    #>
    param(
        [PSCustomObject]$DeploymentCounts,
        [PSCustomObject]$ContentCounts,
        [PSCustomObject]$DPCounts,
        [PSCustomObject]$ClientCounts,
        [PSCustomObject]$InactiveCounts,
        [PSCustomObject]$SiteCounts
    )

    $lines = @(
        "ConfigMgr Environment Health Summary - $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')",
        ("-" * 60),
        "Deployments:  $($DeploymentCounts.TotalDeployments) total, $($DeploymentCounts.FailedDeployments) with errors ($($DeploymentCounts.OverallCompliance)% compliant)",
        "Content:      $($ContentCounts.TotalContentWithIssues) items with issues, $($ContentCounts.TotalFailedPairs) failed DP-content pairs",
        "DPs:          $($DPCounts.TotalDPs) total, $($DPCounts.OfflineCount) offline, $($DPCounts.DegradedCount) degraded",
        "Clients:      $($ClientCounts.HealthyCount) healthy, $($ClientCounts.UnhealthyCount) unhealthy, $($ClientCounts.InactiveCount) inactive",
        "Devices:      $($InactiveCounts.InactiveCount) inactive (exceeding threshold)",
        "Site Health:  $($SiteCounts.OKCount) OK, $($SiteCounts.WarningCount) warning, $($SiteCounts.CriticalCount) critical"
    )

    return ($lines -join "`r`n")
}


# ---------------------------------------------------------------------------
# Legacy dashboard state
# ---------------------------------------------------------------------------

function Import-HygieneLegacyDashboardState {
    <#
    .SYNOPSIS
        Fills Live settings and the metrics history from a retired
        ConfigMgr Health Dashboard folder. Reads the legacy files; never
        moves or deletes them.

    .DESCRIPTION
        A Live setting is imported only when the preferences file has no
        value for it, and the history file only when none exists yet, so
        a second run changes nothing. Returns the keys imported and
        whether the history was copied.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification='Writes the tool-local preferences and history files; no site state.')]
    param(
        [Parameter(Mandatory)][string]$LegacyRoot,
        [Parameter(Mandatory)][string]$PrefsPath,
        [Parameter(Mandatory)][string]$HistoryPath
    )

    $imported = New-Object System.Collections.Generic.List[string]
    $historyCopied = $false
    $legacyPrefs   = Join-Path $LegacyRoot 'MECMHealthDash.prefs.json'
    $legacyHistory = Join-Path $LegacyRoot 'History\metrics-history.csv'

    if (Test-Path -LiteralPath $legacyPrefs) {
        try {
            $old = Get-Content -LiteralPath $legacyPrefs -Raw -Encoding UTF8 | ConvertFrom-Json -ErrorAction Stop
            $current = [ordered]@{}
            if (Test-Path -LiteralPath $PrefsPath) {
                $doc = Get-Content -LiteralPath $PrefsPath -Raw -Encoding UTF8 | ConvertFrom-Json -ErrorAction Stop
                foreach ($p in $doc.PSObject.Properties) { $current[$p.Name] = $p.Value }
            }
            foreach ($key in 'SQLServer', 'AutoRefreshMinutes', 'InactiveThresholdDays', 'AlertsEnabled', 'AlertCompliancePct') {
                $src = $old.PSObject.Properties[$key]
                if (-not $src -or $null -eq $src.Value) { continue }
                if ($current.Contains($key)) { continue }
                $current[$key] = $src.Value
                $imported.Add($key)
            }
            if ($imported.Count -gt 0) {
                $parent = Split-Path -Path $PrefsPath -Parent
                if ($parent -and -not (Test-Path -LiteralPath $parent)) { New-Item -ItemType Directory -Path $parent -Force | Out-Null }
                ([pscustomobject]$current | ConvertTo-Json -Depth 4) | Set-Content -LiteralPath $PrefsPath -Encoding UTF8
                Write-Log ("Imported Live settings from {0}: {1}" -f $legacyPrefs, ($imported -join ', '))
            }
        }
        catch {
            Write-Log ("Legacy dashboard preferences not imported ({0}): {1}" -f $legacyPrefs, $_.Exception.Message) -Level WARN -Quiet
            Write-Log 'The legacy dashboard preferences were not imported. The log file has the details.' -Level WARN
        }
    }

    if ((Test-Path -LiteralPath $legacyHistory) -and -not (Test-Path -LiteralPath $HistoryPath)) {
        try {
            $parent = Split-Path -Path $HistoryPath -Parent
            if ($parent -and -not (Test-Path -LiteralPath $parent)) { New-Item -ItemType Directory -Path $parent -Force | Out-Null }
            Copy-Item -LiteralPath $legacyHistory -Destination $HistoryPath
            $historyCopied = $true
            Write-Log ("Imported metrics history from {0}" -f $legacyHistory)
        }
        catch {
            Write-Log ("Legacy metrics history not imported ({0}): {1}" -f $legacyHistory, $_.Exception.Message) -Level WARN -Quiet
            Write-Log 'The legacy metrics history was not imported. The log file has the details.' -Level WARN
        }
    }

    return [pscustomobject]@{
        ImportedKeys  = $imported.ToArray()
        HistoryCopied = $historyCopied
    }
}
