#Requires -Version 5.1
#Requires -Modules Microsoft.PowerApps.Administration.PowerShell, Az.Accounts

function Export-PowerPlatformCustomAndHttpConnections {
    <#
    .SYNOPSIS
    Exports configured custom and HTTP connector connections across environments.
    .DESCRIPTION
    Inventories connections, including disconnected connections, and checks saved
    flow, app, and Copilot Studio connection-reference metadata for references.
    Referenced does not prove execution. Incomplete checks are reported as Unknown.
    Built-in HTTP steps and service-specific HTTP operations have no distinct
    connection record and are not identified by this report.
    Requires administrator access across environments for tenant-wide coverage.
    Uses Power Apps authentication and an existing Az.Accounts administrator
    session for Dataverse REST queries.
    .PARAMETER OutputFile
    CSV destination. Parent directories are created if needed.
    .PARAMETER SkipLogin
    Uses an existing Add-PowerAppsAccount session instead of prompting for sign-in.
    .PARAMETER EnvironmentName
    Environment IDs to process. Omit to process all accessible environments.
    Unknown or inaccessible IDs stop the export before writing the CSV.
    .EXAMPLE
    Export-PowerPlatformCustomAndHttpConnections -OutputFile 'C:\temp\PowerPlatformConnectors.csv'
    #>
    [CmdletBinding()]
    param (
        [ValidateNotNullOrEmpty()]
        [string]$OutputFile = '.\PowerPlatformConnectors.csv',
        [switch]$SkipLogin,
        [ValidateNotNullOrEmpty()]
        [ValidateScript({ -not [string]::IsNullOrWhiteSpace($_) })]
        [string[]]$EnvironmentName
    )

    $ErrorActionPreference = 'Stop'

    function Get-ResourceName([string]$Id) {
        ($Id.TrimEnd('/') -split '/')[-1]
    }

    function Get-ConnectionReferenceUsage($Environment, $Connections) {
        $referenced = @{}
        $unresolved = @{}
        $issues = [System.Collections.Generic.List[string]]::new()
        $solutionReferences = @{}
        $canvasApps = @{}
        $knownConnections = @{}
        foreach ($connection in $Connections) {
            $knownConnections["$($connection.ConnectorName)|$($connection.ConnectionName)"] = $true
        }

        function Add-ScanIssue([string]$Source, $Failure) {
            $note = "$Source reference check incomplete."
            if (-not $issues.Contains($note)) { $issues.Add($note) }
            Write-Warning "$note Environment '$($Environment.EnvironmentName)': $($Failure.Exception.Message)"
        }

        function Add-Reference([string]$ConnectorId, [string]$ConnectionId, [bool]$Dynamic = $false) {
            $connectorName = Get-ResourceName $ConnectorId
            $connectionName = Get-ResourceName $ConnectionId
            if (-not $connectorName) {
                $unresolved['*'] = $true
            }
            elseif ($Dynamic -or -not $connectionName -or $ConnectionId.StartsWith('@')) {
                $unresolved[$connectorName] = $true
            }
            else {
                $referenced["$connectorName|$connectionName"] = $true
            }
        }

        function Read-ReferenceMap($Node, [string]$Key) {
            if ($null -eq $Node) { return }
            if ($Node -is [string]) {
                Read-ReferenceMap ($Node | ConvertFrom-Json -ErrorAction Stop) $Key
                return
            }
            if ($Node -is [System.Collections.IDictionary]) { $Node = [pscustomobject]$Node }
            if ($Node -is [array]) {
                foreach ($item in $Node) { Read-ReferenceMap $item $Key }
                return
            }
            if ($Node -isnot [System.Management.Automation.PSCustomObject]) {
                throw 'Unrecognized connection-reference metadata type.'
            }
            $connectorId = @($Node.apiId, $Node.connectorId, $Node.id, $Node.apiDefinition.id, $Node.apiName | Where-Object { $_ -is [string] -and $_ }) | Select-Object -First 1
            $connectionId = @($Node.connectionName, $Node.connectionInstanceId, $Node.connectionId, $Node.connectionRefId | Where-Object { $_ -is [string] -and $_ }) | Select-Object -First 1
            if ($connectorId -match '^(.*?/apis/[^/]+)/connections/([^/]+)/?$') {
                $connectorId = $Matches[1]
                if (-not $connectionId) { $connectionId = $Matches[2] }
            }
            if ($connectorId -or $connectionId -or $Node.connectionReferenceLogicalName) {
                $logicalName = [string]$Node.connectionReferenceLogicalName
                if ($logicalName) {
                    if ($solutionReferences.ContainsKey($logicalName)) {
                        $resolved = $solutionReferences[$logicalName]
                        $connectorId = $resolved.connectorid
                        $connectionId = $resolved.connectionid
                    }
                    else { $connectionId = $null }
                }
                elseif (-not $connectionId -and $knownConnections.ContainsKey("$(Get-ResourceName $connectorId)|$Key")) {
                    $connectionId = $Key
                }
                Add-Reference $connectorId $connectionId ($Node.source -eq 'Invoker' -or $Node.runtimeSource -eq 'Invoker')
                return
            }
            foreach ($property in $Node.PSObject.Properties) {
                if ($property.Value -is [string]) {
                    throw 'Unrecognized connection-reference metadata.'
                }
                Read-ReferenceMap $property.Value $property.Name
            }
        }

        function Get-ApiCollection([string]$Route) {
            $result = InvokeApi -Method GET -Route $Route -ThrowOnFailure -ErrorAction Stop
            if ($null -eq $result -or 'value' -notin $result.PSObject.Properties.Name) {
                throw 'The reference query did not return a collection.'
            }
            $result.value
        }

        function Invoke-DataverseGet([string]$Uri) {
            $target = [uri]$Uri
            if (-not $target.IsAbsoluteUri -or $target.GetLeftPart([UriPartial]::Authority) -ne $instanceUrl -or
                $target.UserInfo -or -not $target.AbsolutePath.StartsWith('/api/data/v9.2/')) {
                throw 'Dataverse returned a query URL outside the selected environment.'
            }
            $tokenResult = Get-AzAccessToken -ResourceUrl "$instanceUrl/" -TenantId $tenantId -DefaultProfile $azContext -ErrorAction Stop
            $token = if ($tokenResult.Token -is [securestring]) {
                [System.Net.NetworkCredential]::new('', $tokenResult.Token).Password
            }
            else { $tokenResult.Token }
            if ([string]::IsNullOrWhiteSpace($token)) { throw 'Dataverse authentication did not return a token.' }
            Invoke-RestMethod -Method Get -Uri $Uri -Headers @{
                Authorization = "Bearer $token"
                Accept = 'application/json'
                'OData-MaxVersion' = '4.0'
                'OData-Version' = '4.0'
                Prefer = 'odata.maxpagesize=5000'
            } -ErrorAction Stop
        }

        function Get-DataverseRecords([string]$RelativeUri) {
            $nextUri = "$instanceUrl/api/data/v9.2/$RelativeUri"
            $visited = @{}
            while ($nextUri) {
                if ($visited.ContainsKey($nextUri)) { throw 'Dataverse returned a repeated paging URL.' }
                $visited[$nextUri] = $true
                $result = Invoke-DataverseGet $nextUri
                if ($null -eq $result -or 'value' -notin $result.PSObject.Properties.Name) {
                    throw 'Dataverse did not return a collection.'
                }
                $result.value
                $nextUri = $result.'@odata.nextLink'
            }
        }

        $instanceUrl = $Environment.Internal.properties.linkedEnvironmentMetadata.instanceUrl
        if ($Environment.OrganizationId -and -not $instanceUrl) {
            $issues.Add('Dataverse reference checks could not locate the environment URL.')
            Write-Warning "Dataverse URL missing for '$($Environment.EnvironmentName)'; negative reference results will be Unknown."
        }
        if ($instanceUrl) {
            $parsedUrl = $null
            if (-not [uri]::TryCreate($instanceUrl, [UriKind]::Absolute, [ref]$parsedUrl) -or
                $parsedUrl.Scheme -ne 'https' -or $parsedUrl.UserInfo -or $parsedUrl.AbsolutePath.Trim('/')) {
                throw "Invalid Dataverse environment URL for '$($Environment.EnvironmentName)'."
            }
            $instanceUrl = $parsedUrl.GetLeftPart([UriPartial]::Authority)
            $powerAppsToken = Get-JwtToken -Audience 'https://service.powerapps.com/'
            $tokenParts = @($powerAppsToken -split '\.')
            if ($tokenParts.Count -ne 3 -or [string]::IsNullOrWhiteSpace($tokenParts[1])) {
                throw 'The Power Apps session did not return a valid tenant token.'
            }
            $payload = $tokenParts[1].Replace('-', '+').Replace('_', '/')
            $payload = $payload.PadRight($payload.Length + (4 - $payload.Length % 4) % 4, '=')
            $tenantId = ([Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($payload)) | ConvertFrom-Json -ErrorAction Stop).tid
            $azContext = Get-AzContext -ErrorAction Stop
            if (-not $tenantId -or -not $azContext -or $azContext.Account.Type -ne 'User' -or $azContext.Tenant.Id -ne $tenantId) {
                throw "Authenticate an administrator with Connect-AzAccount -Tenant '$tenantId' -SkipContextPopulation before exporting. The Az and Power Apps sessions must use the same tenant."
            }
            $organization = Invoke-DataverseGet "$instanceUrl/api/data/v9.2/WhoAmI"
            if (-not $Environment.OrganizationId -or [string]$organization.OrganizationId -ne [string]$Environment.OrganizationId) {
                throw "Dataverse organization mismatch for '$($Environment.EnvironmentName)'. No workload records were queried."
            }
            try {
                foreach ($record in @(Get-DataverseRecords 'connectionreferences?$select=connectionreferencelogicalname,connectionid,connectorid')) {
                    $logicalName = [string]$record.connectionreferencelogicalname
                    if (-not $logicalName) { throw 'A solution connection reference has no logical name.' }
                    $solutionReferences[$logicalName] = $record
                }
            }
            catch { Add-ScanIssue 'Solution binding' $_ }
            try {
                foreach ($record in @(Get-DataverseRecords 'canvasapps?$select=canvasappid,connectionreferences&$filter=componentstate%20eq%200%20or%20componentstate%20eq%201')) {
                    $appId = [string]$record.canvasappid
                    if (-not $appId) { throw 'A Dataverse canvas app has no ID.' }
                    $canvasApps[$appId] = $true
                    if ($null -eq $record.connectionreferences) { throw 'Canvas-app connection-reference metadata was not returned.' }
                    Read-ReferenceMap $record.connectionreferences
                }
            }
            catch { Add-ScanIssue 'Dataverse app' $_ }
            try {
                $fetch = '<fetch distinct="true"><entity name="connectionreference"><attribute name="connectionid"/><attribute name="connectorid"/><link-entity name="botcomponent_connectionreference" from="connectionreferenceid" to="connectionreferenceid" intersect="true"><link-entity name="botcomponent" from="botcomponentid" to="botcomponentid"><filter><condition attribute="componentstate" operator="in"><value>0</value><value>1</value></condition></filter></link-entity></link-entity></entity></fetch>'
                foreach ($record in @(Get-DataverseRecords ('connectionreferences?fetchXml=' + [uri]::EscapeDataString($fetch)))) {
                    Add-Reference $record.connectorid $record.connectionid
                }
            }
            catch { Add-ScanIssue 'Agent' $_ }
        }

        $environmentId = [uri]::EscapeDataString($Environment.EnvironmentName)
        try {
            $flows = @(Get-ApiCollection "https://{flowEndpoint}/providers/Microsoft.ProcessSimple/scopes/admin/environments/$environmentId/v2/flows?api-version=2016-11-01")
            foreach ($flow in $flows) {
                try {
                    if (-not $flow.name) { throw 'A flow has no ID.' }
                    $flowId = [uri]::EscapeDataString($flow.name)
                    $detail = InvokeApi -Method GET -Route "https://{flowEndpoint}/providers/Microsoft.ProcessSimple/scopes/admin/environments/$environmentId/flows/$flowId`?api-version=2016-11-01" -ThrowOnFailure -ErrorAction Stop
                    if (-not $detail.properties.definition -or 'connectionReferences' -notin $detail.properties.PSObject.Properties.Name) {
                        throw 'Flow definition or connection-reference metadata was not returned.'
                    }
                    Read-ReferenceMap $detail.properties.connectionReferences
                }
                catch { Add-ScanIssue 'Flow' $_ }
            }
        }
        catch { Add-ScanIssue 'Flow' $_ }
        try {
            $apps = @(Get-ApiCollection "https://{powerAppsEndpoint}/providers/Microsoft.PowerApps/scopes/admin/environments/$environmentId/apps?api-version=2016-11-01")
            foreach ($app in $apps) {
                try {
                    if (-not $app.name) { throw 'An app has no ID.' }
                    $appId = [uri]::EscapeDataString($app.name)
                    $detail = InvokeApi -Method GET -Route "https://{powerAppsEndpoint}/providers/Microsoft.PowerApps/scopes/admin/environments/$environmentId/apps/$appId`?api-version=2016-11-01&`$expand=unpublishedAppDefinition" -ThrowOnFailure -ErrorAction Stop
                    if ('connectionReferences' -notin $detail.properties.PSObject.Properties.Name -and -not $canvasApps.ContainsKey([string]$app.name)) {
                        throw 'App connection-reference metadata was not returned.'
                    }
                    Read-ReferenceMap $detail.properties.connectionReferences
                    Read-ReferenceMap $detail.properties.unpublishedAppDefinition.connectionReferences
                }
                catch { Add-ScanIssue 'App' $_ }
            }
        }
        catch { Add-ScanIssue 'App' $_ }
        [pscustomobject]@{ Referenced = $referenced; Unresolved = $unresolved; Issues = $issues }
    }

    if (-not $SkipLogin) {
        $null = Add-PowerAppsAccount -Endpoint prod -UseSystemBrowser $true -ErrorAction Stop
    }
    $environments = @(Get-AdminPowerAppEnvironment -ErrorAction Stop)
    if ($PSBoundParameters.ContainsKey('EnvironmentName')) {
        $missingEnvironmentNames = @($EnvironmentName | Where-Object { $_ -notin $environments.EnvironmentName } | Select-Object -Unique)
        if ($missingEnvironmentNames.Count -gt 0) {
            throw "Unknown or inaccessible environment IDs: $($missingEnvironmentNames -join ', ')."
        }
        $environments = @($environments | Where-Object { $_.EnvironmentName -in $EnvironmentName })
    }
    $rows = [System.Collections.Generic.List[object]]::new()
    $collectedTimeUtc = [datetime]::UtcNow.ToString('o')
    $columns = @(
        'CollectedTimeUtc', 'EnvironmentName', 'EnvironmentDisplayName',
        'EnvironmentType', 'ConnectorType', 'ConnectorName', 'ConnectorId',
        'ConnectorDisplayName', 'ConnectorDescription', 'ConnectorAlmMode',
        'BackendServiceOrigin', 'ConnectorCreatedTime', 'ConnectorLastModifiedTime',
        'ConnectorCreatedByObjectId', 'ConnectorCreatedByDisplayName', 'ConnectorCreatedByEmail',
        'OAuthIdentityProvider', 'OAuthClientId', 'OAuthResourceId', 'OAuthScopes',
        'ConnectionName', 'ConnectionId', 'ConnectionDisplayName', 'ConnectionStatus',
        'ConnectionCreatedTime', 'ConnectionLastModifiedTime', 'ConnectionCreatedByObjectId',
        'ConnectionCreatedByDisplayName', 'ConnectionCreatedByEmail',
        'DefinitionReferenceStatus', 'ReferenceCheckNotes'
    )

    foreach ($environment in $environments) {
        if ([string]::IsNullOrWhiteSpace($environment.EnvironmentName)) {
            throw 'The environment query returned a result without an EnvironmentName.'
        }
        Write-Verbose "Getting connections in '$($environment.DisplayName)' ($($environment.EnvironmentName))."
        $customConnectors = @{}
        foreach ($connector in @(Get-AdminPowerAppConnector -EnvironmentName $environment.EnvironmentName -ErrorAction Stop)) {
            if ([string]::IsNullOrWhiteSpace($connector.ConnectorName)) {
                throw "A custom connector in '$($environment.EnvironmentName)' has no ConnectorName."
            }
            $customConnectors[$connector.ConnectorName] = $connector
        }

        $connections = @(Get-AdminPowerAppConnection -EnvironmentName $environment.EnvironmentName -ErrorAction Stop)
        foreach ($connection in $connections) {
            if (-not $connection.ConnectionName -or -not $connection.ConnectorName) {
                throw "A connection in '$($environment.EnvironmentName)' is missing its connection or connector name."
            }
        }
        $connections = @($connections | Where-Object {
            $customConnectors.ContainsKey($_.ConnectorName) -or $_.ConnectorName -match '^shared_(http.*|webcontents.*)$'
        })
        if ($connections.Count -eq 0) { continue }
        $usage = Get-ConnectionReferenceUsage $environment $connections
        foreach ($connection in $connections) {
            $isCustom = $customConnectors.ContainsKey($connection.ConnectorName)
            $referenceNotes = @($usage.Issues)
            if ($usage.Unresolved.ContainsKey('*') -or $usage.Unresolved.ContainsKey($connection.ConnectorName)) {
                $referenceNotes += 'A dynamic or unresolved binding prevents ruling out references to this connection.'
            }
            $referenceStatus = if ($usage.Referenced.ContainsKey("$($connection.ConnectorName)|$($connection.ConnectionName)")) {
                'Referenced'
            }
            elseif ($referenceNotes.Count -gt 0) { 'Unknown' }
            else { 'NoReferenceFound' }

            $connector = $customConnectors[$connection.ConnectorName]
            $properties = $connector.Internal
            $oauthSettings = $properties.connectionParameters.token.oAuthSettings
            $backendUri = $null
            $backendOrigin = if ([uri]::TryCreate([string]$properties.backendService.serviceUrl, [UriKind]::Absolute, [ref]$backendUri) -and $backendUri.Scheme -in @('http', 'https')) {
                '{0}://{1}' -f $backendUri.Scheme, $backendUri.Authority
            }
            $rows.Add([pscustomobject][ordered]@{
                CollectedTimeUtc               = $collectedTimeUtc
                EnvironmentName                = $environment.EnvironmentName
                EnvironmentDisplayName         = $environment.DisplayName
                EnvironmentType                = $environment.EnvironmentType
                ConnectorType                  = if ($isCustom) { 'Custom' } else { 'HTTP' }
                ConnectorName                  = $connection.ConnectorName
                ConnectorId                    = $connection.FullConnectorName
                ConnectorDisplayName           = $connector.DisplayName
                ConnectorDescription           = $properties.description
                ConnectorAlmMode               = $properties.almMode
                BackendServiceOrigin           = $backendOrigin
                ConnectorCreatedTime           = $connector.CreatedTime
                ConnectorLastModifiedTime      = $connector.LastModifiedTime
                ConnectorCreatedByObjectId     = $connector.CreatedBy.id
                ConnectorCreatedByDisplayName  = $connector.CreatedBy.displayName
                ConnectorCreatedByEmail        = $connector.CreatedBy.email
                OAuthIdentityProvider          = $oauthSettings.identityProvider
                OAuthClientId                  = $oauthSettings.clientId
                OAuthResourceId                = $oauthSettings.properties.AzureActiveDirectoryResourceId
                OAuthScopes                    = @($oauthSettings.scopes) -join '; '
                ConnectionName                 = $connection.ConnectionName
                ConnectionId                   = $connection.ConnectionId
                ConnectionDisplayName          = $connection.DisplayName
                ConnectionStatus               = @($connection.Statuses | ForEach-Object { $_.status }) -join '; '
                ConnectionCreatedTime          = $connection.CreatedTime
                ConnectionLastModifiedTime     = $connection.LastModifiedTime
                ConnectionCreatedByObjectId    = $connection.CreatedBy.id
                ConnectionCreatedByDisplayName = $connection.CreatedBy.displayName
                ConnectionCreatedByEmail       = $connection.CreatedBy.email
                DefinitionReferenceStatus      = $referenceStatus
                ReferenceCheckNotes            = $referenceNotes -join ' '
            })
        }
    }

    if ($environments.Count -eq 0) {
        Write-Warning 'No environments were returned. Check the signed-in account and its administrator permissions.'
    }
    $parentDirectory = Split-Path -Path $OutputFile -Parent
    if ($parentDirectory -and -not (Test-Path -LiteralPath $parentDirectory)) {
        $null = New-Item -Path $parentDirectory -ItemType Directory -Force -ErrorAction Stop
    }
    if ($rows.Count -gt 0) {
        $rows | Sort-Object EnvironmentName, ConnectorType, ConnectorName, ConnectionName |
            Select-Object -Property $columns |
            Export-Csv -LiteralPath $OutputFile -NoTypeInformation -Encoding UTF8 -ErrorAction Stop
    }
    else {
        $emptyRow = [ordered]@{}
        foreach ($column in $columns) { $emptyRow[$column] = $null }
        ([pscustomobject]$emptyRow | ConvertTo-Csv -NoTypeInformation)[0] |
            Set-Content -LiteralPath $OutputFile -Encoding UTF8 -ErrorAction Stop
    }
    [pscustomobject]@{
        OutputFile = $OutputFile
        EnvironmentCount = $environments.Count
        CustomConnectionCount = @($rows | Where-Object ConnectorType -eq 'Custom').Count
        HttpConnectionCount = @($rows | Where-Object ConnectorType -eq 'HTTP').Count
        TotalConnectionCount = $rows.Count
        ReferencedConnectionCount = @($rows | Where-Object DefinitionReferenceStatus -eq 'Referenced').Count
        NoReferenceFoundConnectionCount = @($rows | Where-Object DefinitionReferenceStatus -eq 'NoReferenceFound').Count
        UnknownReferenceConnectionCount = @($rows | Where-Object DefinitionReferenceStatus -eq 'Unknown').Count
    }
}
