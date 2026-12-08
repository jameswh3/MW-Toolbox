#Requires -Modules Microsoft.PowerApps.Administration.PowerShell, Az.Accounts

function Export-InventoryCsv {
	param (
		[object[]]$Rows,
		[string[]]$Columns,
		[string]$Path
	)

	if ($Rows.Count -gt 0) {
		$Rows | Export-Csv -LiteralPath $Path -NoTypeInformation -Encoding UTF8
		return
	}

	$emptyRow = [ordered]@{}
	foreach ($column in $Columns) {
		$emptyRow[$column] = $null
	}
	([pscustomobject]$emptyRow | ConvertTo-Csv -NoTypeInformation)[0] |
		Set-Content -LiteralPath $Path -Encoding UTF8
}

function Export-PowerPlatformFlowAndConnectorInventory {
	<#
	.SYNOPSIS
	Exports flow, connector, and flow/Power App/Copilot Studio connection-reference inventory.
	.DESCRIPTION
	Uses an authenticated Power Apps administrator session. Agent references also
	require an Az.Accounts administrator session in the same tenant and
	organization-wide Dataverse read access.
	.PARAMETER FlowName
	Limits the flows processed. Power App and agent references remain environment-wide.
	#>
	[CmdletBinding()]
	param (
		[Parameter(Mandatory)]
		[ValidateNotNullOrEmpty()]
		[string]$EnvironmentName,

		[Parameter(Mandatory)]
		[ValidateNotNullOrEmpty()]
		[string]$OutputDirectory,

		[ValidateNotNullOrEmpty()]
		[string[]]$FlowName
	)

	function Get-AgentConnectionReference {
		$ErrorActionPreference = 'Stop'
		$instanceUrl = $environment.Internal.properties.linkedEnvironmentMetadata.instanceUrl
		if (-not $instanceUrl) {
			if ($environment.OrganizationId) {
				throw "Dataverse URL missing for environment '$EnvironmentName'; agent references cannot be inventoried."
			}
			return
		}
		$parsedUrl = $null
		if (-not [uri]::TryCreate($instanceUrl, [UriKind]::Absolute, [ref]$parsedUrl) -or
			$parsedUrl.Scheme -ne 'https' -or $parsedUrl.UserInfo -or
			$parsedUrl.AbsolutePath.Trim('/') -or $parsedUrl.Query -or $parsedUrl.Fragment) {
			throw "Invalid Dataverse URL for environment '$EnvironmentName'."
		}
		$instanceUrl = $parsedUrl.GetLeftPart([UriPartial]::Authority)
		$powerAppsToken = Get-JwtToken -Audience 'https://service.powerapps.com/'
		$tokenParts = @($powerAppsToken -split '\.')
		if ($tokenParts.Count -ne 3 -or [string]::IsNullOrWhiteSpace($tokenParts[1])) {
			throw 'The Power Apps session did not return a valid tenant token.'
		}
		$payload = $tokenParts[1].Replace('-', '+').Replace('_', '/')
		$payload = $payload.PadRight($payload.Length + (4 - $payload.Length % 4) % 4, '=')
		$tenantId = ([Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($payload)) | ConvertFrom-Json).tid
		$azContext = Get-AzContext -ErrorAction Stop
		if (-not $tenantId -or -not $azContext -or $azContext.Account.Type -ne 'User' -or $azContext.Tenant.Id -ne $tenantId) {
			throw "Run Connect-AzAccount -Tenant '$tenantId' -SkipContextPopulation with an administrator in the Power Apps tenant before exporting."
		}

		function Invoke-AgentDataverseGet([string]$RelativeUri) {
			$tokenResult = Get-AzAccessToken -ResourceUrl "$instanceUrl/" -TenantId $tenantId -DefaultProfile $azContext -ErrorAction Stop
			$token = if ($tokenResult.Token -is [securestring]) {
				[System.Net.NetworkCredential]::new('', $tokenResult.Token).Password
			}
			else { $tokenResult.Token }
			if ([string]::IsNullOrWhiteSpace($token)) { throw 'Dataverse authentication did not return a token.' }
			Invoke-RestMethod -Method Get -Uri "$instanceUrl/api/data/v9.2/$RelativeUri" -Headers @{
				Authorization = "Bearer $token"
				Accept = 'application/json'
				'OData-MaxVersion' = '4.0'
				'OData-Version' = '4.0'
				Prefer = 'odata.include-annotations="Microsoft.Dynamics.CRM.fetchxmlpagingcookie,Microsoft.Dynamics.CRM.morerecords"'
			} -ErrorAction Stop
		}

		$organization = Invoke-AgentDataverseGet 'WhoAmI'
		if (-not $environment.OrganizationId -or [string]$organization.OrganizationId -ne [string]$environment.OrganizationId) {
			throw "Dataverse organization mismatch for environment '$EnvironmentName'; no agent records were queried."
		}

		[xml]$fetch = @'
<fetch count="5000" page="1">
  <entity name="botcomponent_connectionreference">
    <attribute name="botcomponent_connectionreferenceid" />
    <order attribute="botcomponent_connectionreferenceid" />
    <filter><condition attribute="componentstate" operator="in"><value>0</value><value>1</value></condition></filter>
    <link-entity name="botcomponent" from="botcomponentid" to="botcomponentid">
      <filter><condition attribute="componentstate" operator="in"><value>0</value><value>1</value></condition></filter>
      <link-entity name="bot" from="botid" to="parentbotid" alias="agent">
        <attribute name="botid" />
        <attribute name="name" />
        <filter><condition attribute="componentstate" operator="in"><value>0</value><value>1</value></condition></filter>
      </link-entity>
    </link-entity>
    <link-entity name="connectionreference" from="connectionreferenceid" to="connectionreferenceid" alias="reference">
      <attribute name="connectionreferenceid" />
      <attribute name="connectionreferencelogicalname" />
      <attribute name="connectionid" />
      <attribute name="connectorid" />
      <filter><condition attribute="componentstate" operator="in"><value>0</value><value>1</value></condition></filter>
    </link-entity>
  </entity>
</fetch>
'@
		$seenReferences = @{}
		$page = 1
		do {
			$result = Invoke-AgentDataverseGet ('botcomponent_connectionreferenceset?fetchXml=' + [uri]::EscapeDataString($fetch.OuterXml))
			if ($null -eq $result -or $result.value -isnot [array] -or
				($null -ne $result.'@Microsoft.Dynamics.CRM.morerecords' -and
					$result.'@Microsoft.Dynamics.CRM.morerecords' -isnot [bool])) {
				throw 'The agent reference query did not return a collection with paging metadata.'
			}
			foreach ($record in $result.value) {
				if (-not $record.'agent.botid' -or -not $record.'reference.connectionreferenceid') {
					throw 'An agent connection reference is missing its agent or reference ID.'
				}
				$key = "$($record.'agent.botid')|$($record.'reference.connectionreferenceid')|$($record.'reference.connectorid')|$($record.'reference.connectionid')"
				if (-not $seenReferences.ContainsKey($key)) {
					$seenReferences[$key] = $true
					$record
				}
			}
			if ($result.'@Microsoft.Dynamics.CRM.morerecords') {
				$cookieXml = $result.'@Microsoft.Dynamics.CRM.fetchxmlpagingcookie'
				if (-not $cookieXml) { throw 'Dataverse returned more agent references without a paging cookie.' }
				$cookie = ([xml]$cookieXml).DocumentElement.GetAttribute('pagingcookie')
				if (-not $cookie) { throw 'Dataverse returned an empty agent-reference paging cookie.' }
				$fetch.DocumentElement.SetAttribute('paging-cookie', [uri]::UnescapeDataString([uri]::UnescapeDataString($cookie)))
				$fetch.DocumentElement.SetAttribute('page', [string](++$page))
			}
		} while ($result.'@Microsoft.Dynamics.CRM.morerecords')
	}

	function Get-ConnectionSharing($Connection) {
		$key = "$($Connection.ConnectorName)|$($Connection.ConnectionName)"
		if (-not $connectionRoleAssignmentsByName.ContainsKey($key)) {
			$connectionRoleAssignmentsByName[$key] = @(
				Get-AdminPowerAppConnectionRoleAssignment `
					-EnvironmentName $EnvironmentName `
					-ConnectorName $Connection.ConnectorName `
					-ConnectionName $Connection.ConnectionName `
					-ErrorAction Stop
			)
		}
		$connectionRoleAssignmentsByName[$key]
	}

	$environment = Get-AdminPowerAppEnvironment -EnvironmentName $EnvironmentName -ErrorAction Stop
	if ($null -eq $environment) {
		throw "Environment '$EnvironmentName' was not found."
	}
	$agentReferences = @(Get-AgentConnectionReference)
	$environmentDisplayName = $environment.DisplayName
	$invalidFileNameCharacters = [System.IO.Path]::GetInvalidFileNameChars()
	$invalidCharacterPattern = '[{0}]' -f [regex]::Escape((-join $invalidFileNameCharacters))
	$environmentFolderName = ($environmentDisplayName -replace $invalidCharacterPattern, '_').Trim().TrimEnd('.')
	if ([string]::IsNullOrWhiteSpace($environmentFolderName)) {
		$environmentFolderName = $EnvironmentName
	}
	$environmentOutputDirectory = Join-Path $OutputDirectory $environmentFolderName
	if (-not (Test-Path -LiteralPath $environmentOutputDirectory)) {
		$null = New-Item -Path $environmentOutputDirectory -ItemType Directory -Force
	}

	$flowPath = Join-Path $environmentOutputDirectory 'flows.csv'
	$connectorPath = Join-Path $environmentOutputDirectory 'custom-connectors.csv'
	$referencePath = Join-Path $environmentOutputDirectory 'connection-references.csv'
	$issuePath = Join-Path $environmentOutputDirectory 'issues.csv'

	$connections = @(Get-AdminPowerAppConnection -EnvironmentName $EnvironmentName -ErrorAction Stop)
	$connectionsByName = @{}
	$connectionsByConnectorAndName = @{}
	$connectionRoleAssignmentsByName = @{}
	foreach ($connection in $connections) {
		$connectionsByName[$connection.ConnectionName] = $connection
		$connectionsByConnectorAndName["$($connection.ConnectorName)|$($connection.ConnectionName)"] = $connection
	}

	$flows = if ($FlowName) {
		@(foreach ($currentFlowName in $FlowName) {
			$flow = Get-AdminFlow `
				-EnvironmentName $EnvironmentName `
				-FlowName $currentFlowName `
				-ErrorAction Stop
			if ($null -eq $flow) {
				throw "Flow '$currentFlowName' was not found in environment '$EnvironmentName'."
			}
			$flow
		})
	}
	else {
		@(Get-AdminFlow -EnvironmentName $EnvironmentName -ErrorAction Stop)
	}

	$flowDetailsByName = @{}
	foreach ($flow in $flows) {
		$flowDetailsByName[$flow.FlowName] = Get-AdminFlow `
			-EnvironmentName $EnvironmentName `
			-FlowName $flow.FlowName `
			-ErrorAction Stop
	}

	$customConnectors = @(Get-AdminPowerAppConnector -EnvironmentName $EnvironmentName -ErrorAction Stop)
	$customConnectorsByName = @{}
	$connectorRoleAssignmentsByName = @{}
	foreach ($connector in $customConnectors) {
		$customConnectorsByName[$connector.ConnectorName] = $connector
		$connectorRoleAssignmentsByName[$connector.ConnectorName] = @(
			Get-AdminPowerAppConnectorRoleAssignment `
				-EnvironmentName $EnvironmentName `
				-ConnectorName $connector.ConnectorName `
				-ErrorAction Stop
		)
	}

	$issues = @()
	$connectorRows = @(
		foreach ($connector in $customConnectors) {
			$assignments = @($connectorRoleAssignmentsByName[$connector.ConnectorName])
			$oauthSettings = $connector.Internal.connectionParameters.token.oAuthSettings

			[pscustomobject]@{
				EnvironmentName             = $EnvironmentName
				ConnectorName               = $connector.ConnectorName
				DisplayName                 = $connector.DisplayName
				Description                 = $connector.Internal.description
				AlmMode                     = $connector.Internal.almMode
				Tier                        = $connector.Internal.tier
				BackendServiceUrl           = $connector.Internal.backendService.serviceUrl
				OAuthIdentityProvider       = $oauthSettings.identityProvider
				OAuthClientId               = $oauthSettings.clientId
				OAuthResourceId             = $oauthSettings.properties.AzureActiveDirectoryResourceId
				OAuthScopes                 = @($oauthSettings.scopes) -join '; '
				OAuthRedirectMode           = $oauthSettings.redirectMode
				CreatedTime                 = $connector.CreatedTime
				LastModifiedTime            = $connector.LastModifiedTime
				CreatedByObjectId           = $connector.CreatedBy.id
				CreatedByDisplayName        = $connector.CreatedBy.displayName
				CreatedByEmail              = $connector.CreatedBy.email
				ExplicitRoleAssignmentCount = $assignments.Count
				AssignedRoles               = @($assignments.RoleType | Sort-Object -Unique) -join '; '
				AssignedPrincipalObjectIds  = @($assignments.PrincipalObjectId | Sort-Object -Unique) -join '; '
				AssignedPrincipalTypes      = @($assignments.PrincipalType | Sort-Object -Unique) -join '; '
			}
		}
	)

	$flowRows = @()
	$referenceRows = @()
	foreach ($flow in $flows) {
		$flowDetail = $flowDetailsByName[$flow.FlowName]
		$properties = $flowDetail.Internal.properties
		$flowRoles = @(
			Get-AdminFlowOwnerRole `
				-EnvironmentName $EnvironmentName `
				-FlowName $flow.FlowName `
				-ErrorAction Stop
		)
		$references = $properties.connectionReferences
		$referenceCount = if ($null -eq $references) { 0 } else { @($references.PSObject.Properties).Count }

		$flowRows += [pscustomobject]@{
			EnvironmentName           = $EnvironmentName
			FlowName                  = $flow.FlowName
			DisplayName               = $flow.DisplayName
			Enabled                   = $flow.Enabled
			State                     = $properties.state
			SuspensionReason          = $properties.flowSuspensionReason
			IsManaged                 = $properties.isManaged
			ComponentState            = $properties.componentState
			CreatedTime               = $flow.CreatedTime
			LastModifiedTime          = $flow.LastModifiedTime
			CreatorObjectId           = $properties.creator.objectId
			OwningUserObjectId        = $properties.owningUser.azureActiveDirectoryObjectId
			WorkflowEntityId          = $flow.WorkflowEntityId
			ConnectionReferenceCount  = $referenceCount
			RoleAssignmentCount       = $flowRoles.Count
			AssignedRoles             = @($flowRoles.RoleType | Sort-Object -Unique) -join '; '
			AssignedPrincipalObjectIds = @($flowRoles.PrincipalObjectId | Sort-Object -Unique) -join '; '
		}

		if (-not $flow.Enabled -or $properties.state -ne 'Started') {
			$issues += [pscustomobject]@{
				Severity = 'Error'
				EnvironmentName = $EnvironmentName
				FlowName = $flow.FlowName
				FlowDisplayName = $flow.DisplayName
				ReferenceKey = $null
				ConnectorName = $null
				Issue = 'Flow is not enabled or started.'
			}
		}

		if ($properties.flowSuspensionReason -and $properties.flowSuspensionReason -ne 'None') {
			$issues += [pscustomobject]@{
				Severity = 'Error'
				EnvironmentName = $EnvironmentName
				FlowName = $flow.FlowName
				FlowDisplayName = $flow.DisplayName
				ReferenceKey = $null
				ConnectorName = $null
				Issue = "Flow suspension reason: $($properties.flowSuspensionReason)"
			}
		}

		if ($null -eq $references) {
			continue
		}

		foreach ($referenceProperty in $references.PSObject.Properties) {
			$reference = $referenceProperty.Value
			$connectorName = ($reference.id -split '/')[-1]
			$isCustomConnector = $customConnectorsByName.ContainsKey($connectorName)
			$customConnector = if ($isCustomConnector) { $customConnectorsByName[$connectorName] } else { $null }
			$connectorAssignments = if ($isCustomConnector) { @($connectorRoleAssignmentsByName[$connectorName]) } else { @() }
			$connectionFound = -not [string]::IsNullOrWhiteSpace($reference.connectionName) -and
				$connectionsByName.ContainsKey($reference.connectionName)
			$connection = if ($connectionFound) { $connectionsByName[$reference.connectionName] } else { $null }
			$connectionAssignments = if ($connectionFound) {
				@(Get-ConnectionSharing $connection)
			}
			else {
				@()
			}
			$connectionStatus = @($connection.Statuses | ForEach-Object { $_.status }) -join '; '

			$referenceRows += [pscustomobject]@{
				EnvironmentName               = $EnvironmentName
				ResourceType                  = 'Flow'
				ResourceName                  = $flow.FlowName
				ResourceDisplayName           = $flow.DisplayName
				FlowName                     = $flow.FlowName
				FlowDisplayName              = $flow.DisplayName
				ReferenceKey                 = $referenceProperty.Name
				RuntimeSource                = $reference.source
				ConnectionName               = $reference.connectionName
				ConnectionFound              = $connectionFound
				ConnectionStatus             = $connectionStatus
				ConnectionOwnerObjectId       = $connection.CreatedBy.id
				ConnectionRoleAssignmentCount = $connectionAssignments.Count
				ConnectionAssignedRoles       = @($connectionAssignments.RoleType | Sort-Object -Unique) -join '; '
				ConnectionAssignedPrincipalObjectIds = @($connectionAssignments.PrincipalObjectId | Sort-Object -Unique) -join '; '
				ConnectionAssignedPrincipalTypes = @($connectionAssignments.PrincipalType | Sort-Object -Unique) -join '; '
				ConnectorName                = $connectorName
				ConnectorDisplayName         = $reference.displayName
				ConnectorId                  = $reference.id
				ConnectorTier                = $reference.tier
				IsCustomConnector            = $isCustomConnector
				CustomConnectorFound         = $null -ne $customConnector
				ConnectorRoleAssignmentCount = $connectorAssignments.Count
			}

			if ($reference.connectionName -and -not $connectionFound) {
				$issues += [pscustomobject]@{
					Severity = 'Error'
					EnvironmentName = $EnvironmentName
					FlowName = $flow.FlowName
					FlowDisplayName = $flow.DisplayName
					ReferenceKey = $referenceProperty.Name
					ConnectorName = $connectorName
					Issue = "Referenced connection '$($reference.connectionName)' was not found."
				}
			}

			if ($connectionFound -and $connectionStatus -notmatch 'Connected') {
				$issues += [pscustomobject]@{
					Severity = 'Error'
					EnvironmentName = $EnvironmentName
					FlowName = $flow.FlowName
					FlowDisplayName = $flow.DisplayName
					ReferenceKey = $referenceProperty.Name
					ConnectorName = $connectorName
					Issue = "Referenced connection is not Connected. Status: $connectionStatus"
				}
			}

			if ($reference.source -eq 'Invoker' -and $isCustomConnector -and $connectorAssignments.Count -eq 0) {
				$issues += [pscustomobject]@{
					Severity = 'Warning'
					EnvironmentName = $EnvironmentName
					FlowName = $flow.FlowName
					FlowDisplayName = $flow.DisplayName
					ReferenceKey = $referenceProperty.Name
					ConnectorName = $connectorName
					Issue = 'Invoker reference uses a custom connector with no explicit role assignments; only the connector owner has implicit access.'
				}
			}
		}
	}

	$apps = @(Get-AdminPowerApp -EnvironmentName $EnvironmentName -ErrorAction Stop)
	foreach ($app in $apps) {
		foreach ($referenceContainer in @($app.Internal.properties.connectionReferences)) {
			foreach ($referenceProperty in $referenceContainer.PSObject.Properties) {
				$reference = $referenceProperty.Value
				$connectorId = if ($reference.id) { $reference.id } else { $reference.api.id }
				$connectorName = ($connectorId -split '/')[-1]
				$connectionName = if ($reference.connectionName) {
					$reference.connectionName
				}
				else {
					$reference.connection.name
				}
				$isCustomConnector = $customConnectorsByName.ContainsKey($connectorName)
				$connectorAssignments = if ($isCustomConnector) {
					@($connectorRoleAssignmentsByName[$connectorName])
				}
				else {
					@()
				}
				$connectionFound = -not [string]::IsNullOrWhiteSpace($connectionName) -and
					$connectionsByName.ContainsKey($connectionName)
				$connection = if ($connectionFound) { $connectionsByName[$connectionName] } else { $null }
				$connectionAssignments = if ($connectionFound) {
					@(Get-ConnectionSharing $connection)
				}
				else {
					@()
				}
				$connectionStatus = @($connection.Statuses | ForEach-Object { $_.status }) -join '; '

				$referenceRows += [pscustomobject]@{
					EnvironmentName               = $EnvironmentName
					ResourceType                  = 'PowerApp'
					ResourceName                  = $app.AppName
					ResourceDisplayName           = $app.DisplayName
					FlowName                     = $null
					FlowDisplayName              = $null
					ReferenceKey                 = $referenceProperty.Name
					RuntimeSource                = $reference.source
					ConnectionName               = $connectionName
					ConnectionFound              = $connectionFound
					ConnectionStatus             = $connectionStatus
					ConnectionOwnerObjectId       = $connection.CreatedBy.id
					ConnectionRoleAssignmentCount = $connectionAssignments.Count
					ConnectionAssignedRoles       = @($connectionAssignments.RoleType | Sort-Object -Unique) -join '; '
					ConnectionAssignedPrincipalObjectIds = @($connectionAssignments.PrincipalObjectId | Sort-Object -Unique) -join '; '
					ConnectionAssignedPrincipalTypes = @($connectionAssignments.PrincipalType | Sort-Object -Unique) -join '; '
					ConnectorName                = $connectorName
					ConnectorDisplayName         = $reference.displayName
					ConnectorId                  = $connectorId
					ConnectorTier                = $reference.tier
					IsCustomConnector            = $isCustomConnector
					CustomConnectorFound         = $isCustomConnector
					ConnectorRoleAssignmentCount = $connectorAssignments.Count
				}

				if ($connectionName -and -not $connectionFound) {
					$issues += [pscustomobject]@{
						Severity = 'Error'
						EnvironmentName = $EnvironmentName
						FlowName = $null
						FlowDisplayName = $null
						ReferenceKey = $referenceProperty.Name
						ConnectorName = $connectorName
						Issue = "Power App '$($app.DisplayName)' references missing connection '$connectionName'."
					}
				}

				if ($connectionFound -and $connectionStatus -notmatch 'Connected') {
					$issues += [pscustomobject]@{
						Severity = 'Error'
						EnvironmentName = $EnvironmentName
						FlowName = $null
						FlowDisplayName = $null
						ReferenceKey = $referenceProperty.Name
						ConnectorName = $connectorName
						Issue = "Power App '$($app.DisplayName)' connection is not Connected. Status: $connectionStatus"
					}
				}
			}
		}
	}

	foreach ($reference in $agentReferences) {
		$agentId = [string]$reference.'agent.botid'
		$agentName = [string]$reference.'agent.name'
		$referenceKey = [string]$reference.'reference.connectionreferencelogicalname'
		if (-not $referenceKey) { $referenceKey = [string]$reference.'reference.connectionreferenceid' }
		$connectorId = [string]$reference.'reference.connectorid'
		$connectorName = ($connectorId.TrimEnd('/') -split '/')[-1]
		$connectionName = (([string]$reference.'reference.connectionid').TrimEnd('/') -split '/')[-1]
		$isCustomConnector = $customConnectorsByName.ContainsKey($connectorName)
		$customConnector = if ($isCustomConnector) { $customConnectorsByName[$connectorName] } else { $null }
		$connectorAssignments = if ($isCustomConnector) { @($connectorRoleAssignmentsByName[$connectorName]) } else { @() }
		$connection = if ($connectorName -and $connectionName) {
			$connectionsByConnectorAndName["$connectorName|$connectionName"]
		}
		else { $null }
		$connectionFound = $null -ne $connection
		$connectionAssignments = if ($connectionFound) { @(Get-ConnectionSharing $connection) } else { @() }
		$connectionStatus = @($connection.Statuses | ForEach-Object { $_.status }) -join '; '

		$referenceRows += [pscustomobject]@{
			EnvironmentName               = $EnvironmentName
			ResourceType                  = 'Agent'
			ResourceName                  = $agentId
			ResourceDisplayName           = $agentName
			FlowName                      = $null
			FlowDisplayName               = $null
			ReferenceKey                  = $referenceKey
			RuntimeSource                 = $null
			ConnectionName                = $connectionName
			ConnectionFound               = $connectionFound
			ConnectionStatus              = $connectionStatus
			ConnectionOwnerObjectId       = $connection.CreatedBy.id
			ConnectionRoleAssignmentCount = $connectionAssignments.Count
			ConnectionAssignedRoles       = @($connectionAssignments.RoleType | Sort-Object -Unique) -join '; '
			ConnectionAssignedPrincipalObjectIds = @($connectionAssignments.PrincipalObjectId | Sort-Object -Unique) -join '; '
			ConnectionAssignedPrincipalTypes = @($connectionAssignments.PrincipalType | Sort-Object -Unique) -join '; '
			ConnectorName                 = $connectorName
			ConnectorDisplayName          = $customConnector.DisplayName
			ConnectorId                   = $connectorId
			ConnectorTier                 = $customConnector.Internal.tier
			IsCustomConnector             = $isCustomConnector
			CustomConnectorFound          = $isCustomConnector
			ConnectorRoleAssignmentCount  = $connectorAssignments.Count
		}

		$agentIssue = if (-not $connectorName) {
			'has no connector ID.'
		}
		elseif (-not $connectionName) {
			'has no saved connection binding; a specific connection cannot be resolved.'
		}
		elseif (-not $connectionFound) {
			"references missing connection '$connectionName' for connector '$connectorName'."
		}
		elseif ('Connected' -notin @($connection.Statuses | ForEach-Object { $_.status })) {
			"connection is not Connected. Status: $connectionStatus"
		}
		if ($agentIssue) {
			$issues += [pscustomobject]@{
				Severity = if (-not $connectionName -and $connectorName) { 'Warning' } else { 'Error' }
				EnvironmentName = $EnvironmentName
				FlowName = $null
				FlowDisplayName = $null
				ReferenceKey = $referenceKey
				ConnectorName = $connectorName
				Issue = "Agent '$agentName' ($agentId) reference '$referenceKey' $agentIssue"
			}
		}
	}

	Export-InventoryCsv -Rows $flowRows -Columns @(
		'EnvironmentName', 'FlowName', 'DisplayName', 'Enabled', 'State', 'SuspensionReason',
		'IsManaged', 'ComponentState', 'CreatedTime', 'LastModifiedTime', 'CreatorObjectId',
		'OwningUserObjectId', 'WorkflowEntityId',
		'ConnectionReferenceCount', 'RoleAssignmentCount', 'AssignedRoles', 'AssignedPrincipalObjectIds'
	) -Path $flowPath
	Export-InventoryCsv -Rows $connectorRows -Columns @(
		'EnvironmentName', 'ConnectorName', 'DisplayName', 'Description', 'AlmMode', 'Tier',
		'BackendServiceUrl', 'OAuthIdentityProvider', 'OAuthClientId', 'OAuthResourceId',
		'OAuthScopes', 'OAuthRedirectMode', 'CreatedTime', 'LastModifiedTime', 'CreatedByObjectId',
		'CreatedByDisplayName', 'CreatedByEmail', 'ExplicitRoleAssignmentCount', 'AssignedRoles',
		'AssignedPrincipalObjectIds', 'AssignedPrincipalTypes'
	) -Path $connectorPath
	Export-InventoryCsv -Rows $referenceRows -Columns @(
		'EnvironmentName', 'ResourceType', 'ResourceName', 'ResourceDisplayName',
		'FlowName', 'FlowDisplayName', 'ReferenceKey', 'RuntimeSource',
		'ConnectionName', 'ConnectionFound', 'ConnectionStatus', 'ConnectionOwnerObjectId',
		'ConnectionRoleAssignmentCount', 'ConnectionAssignedRoles',
		'ConnectionAssignedPrincipalObjectIds', 'ConnectionAssignedPrincipalTypes',
		'ConnectorName', 'ConnectorDisplayName', 'ConnectorId', 'ConnectorTier',
		'IsCustomConnector', 'CustomConnectorFound', 'ConnectorRoleAssignmentCount'
	) -Path $referencePath
	Export-InventoryCsv -Rows $issues -Columns @(
		'Severity', 'EnvironmentName', 'FlowName', 'FlowDisplayName', 'ReferenceKey',
		'ConnectorName', 'Issue'
	) -Path $issuePath

	[pscustomobject]@{
		EnvironmentName          = $EnvironmentName
		EnvironmentDisplayName   = $environmentDisplayName
		OutputDirectory          = $environmentOutputDirectory
		FlowCount                = $flowRows.Count
		PowerAppCount            = $apps.Count
		AgentConnectionReferenceCount = $agentReferences.Count
		CustomConnectorCount     = $connectorRows.Count
		ConnectionReferenceCount = $referenceRows.Count
		IssueCount               = $issues.Count
		FlowReport               = $flowPath
		ConnectorReport          = $connectorPath
		ConnectionReferenceReport = $referencePath
		IssueReport              = $issuePath
	}
}