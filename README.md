# MW-Toolbox

A collection of scripts and files that I use as part of my role as a Copilot Solution Engineer.

Scripts are intended to be downloaded and used individually wherever possible,
without other repository files. Required PowerShell modules, authentication, and
service permissions still apply. [Menu.ps1](Menu.ps1) is the exception: it
orchestrates scripts from the repository and requires the repository layout.

## Environment Configuration

### Setting Up Your .env File

Many scripts in this toolbox use environment variables for configuration. These variables can be set using a `.env` file in the root directory of the repository.

#### Creating Your .env File

1. Copy the `.env.example` file to create your own `.env` file:

   ```powershell
    Copy-Item .env.example .env
   ```

2. Edit the `.env` file and replace the placeholder values with your actual configuration:

   ```plaintext
   # Multiple Scripts
   TENANT_ID=your-tenant-id-guid

   # Compliance scripts
   UPN=admin@yourtenant.onmicrosoft.com
    PURVIEW_LABEL_GUID=11111111-2222-3333-4444-555555555555

   # Blob storage scripts
   STORAGE_ACCOUNT_NAME=yourstorageaccount
   RESOURCE_GROUP_NAME=your-resource-group
   CONTAINER_NAME=yourcontainer

   # And so on...
   ```

3. The `Menu.ps1` script will automatically load these variables when executed.

#### Available Environment Variables

The `.env.example` file includes configuration for:

- **Multiple Scripts**: `TENANT_ID`
- **Compliance Scripts**: `UPN`, `PURVIEW_LABEL_GUID`, `COPILOT_CONTENT_SEARCH_MAILBOX`, `COPILOT_CONTENT_SEARCH_UPN`, `COPILOT_CONTENT_SEARCH_QUERY`, `COPILOT_CONTENT_SEARCH_NAME_PREFIX`, `COPILOT_CONTENT_SEARCH_OUTPUT_DIRECTORY`
- **Blob Storage Scripts**: `STORAGE_ACCOUNT_NAME`, `RESOURCE_GROUP_NAME`, `CONTAINER_NAME`
- **Database Scripts**: `SQL_SERVER_NAME`, `SQL_RESOURCE_GROUP_NAME`
- **Fabric Scripts**: `FABRIC_RESOURCE_GROUP_NAME`, `FABRIC_NAME`
- **Power Platform Scripts**: `POWER_PLAT_CLIENT_ID`, `POWER_PLAT_CLIENT_SECRET`, `POWER_PLAT_TENANT_DOMAIN`
- **Power Platform Transcript Scripts**: `POWER_PLAT_ORG_URL`
- **Azure VM Scripts**: `AZURE_SUBSCRIPTION_ID`, `AZURE_VM_RESOURCE_GROUP_NAME`
- **SharePoint Online Scripts (General)**: `SHAREPOINT_ONLINE_CLIENT_ID`, `SHAREPOINT_ONLINE_CERTIFICATE_THUMBPRINT`, `SHAREPOINT_ONLINE_CERTIFICATE_PATH`, `SHAREPOINT_ONLINE_CERTIFICATE_PASSWORD`, `SHAREPOINT_ONLINE_SITE_ID`, `SHAREPOINT_ONLINE_DRIVE_ID`, `SHAREPOINT_ONLINE_FOLDER_PATH`, `SHAREPOINT_ONLINE_ADMIN_URL`, `SHAREPOINT_ONLINE_SITE`, `SHAREPOINT_ONLINE_TENANT_DOMAIN`, `SHAREPOINT_ONLINE_LIBRARY`
- **SharePoint Online Scripts (Sites.Selected transcript flow)**: `SHAREPOINT_ONLINE_SELECTED_SITES_AUTH_MODE`, `SHAREPOINT_ONLINE_SELECTED_SITES_TENANT_ID`, `SHAREPOINT_ONLINE_SELECTED_SITES_CLIENT_ID`, `SHAREPOINT_ONLINE_SELECTED_SITES_CLIENT_SECRET`, `SHAREPOINT_ONLINE_SELECTED_SITES_CERTIFICATE_THUMBPRINT`, `SHAREPOINT_ONLINE_SELECTED_SITES_CERTIFICATE_PATH`, `SHAREPOINT_ONLINE_SELECTED_SITES_CERTIFICATE_PASSWORD`, `SHAREPOINT_ONLINE_SELECTED_SITES_TARGET_SITE_URL`, `SHAREPOINT_ONLINE_SELECTED_SITES_APP_DISPLAY_NAME`, `SHAREPOINT_ONLINE_SELECTED_SITES_PERMISSION_ROLE`
- **Azure Key Vault Scripts**: `KEY_VAULT_NAME`, `KEY_VAULT_RESOURCE_GROUP_NAME`
- **Salesforce Scripts**: `SF_AUTH_METHOD`, `SF_MY_DOMAIN`, `SF_API_BATCH_SIZE`, `SF_OUTPUT_DIR`, `SF_CLIENT_ID`, `SF_CLIENT_SECRET`, `SF_USERNAME`, `SF_PASSWORD`, `SF_SECURITY_TOKEN`

> **Note**: The `.env` file is included in `.gitignore` to prevent accidentally committing sensitive credentials to version control.

## Bootstrap Scripts

### [Import-DotEnv.ps1](scripts/bootstrap/Import-DotEnv.ps1)

Provides a reusable `Import-DotEnv` function that loads environment variables from a `.env` file into the current PowerShell process. Used by other scripts in the toolbox to load configuration without hard-coding credentials.

#### Import-DotEnv.ps1 Example

```PowerShell
# Dot-source the function and load variables from .env in the current directory
. .\scripts\bootstrap\Import-DotEnv.ps1
Import-DotEnv

# Load from a specific path
Import-DotEnv -Path "C:\MyProject\.env"
```

### [Menu.ps1](Menu.ps1)

Central configuration file that sets up environment variables and common configuration used by multiple scripts. Includes functionality to load settings from a .env file.

#### Menu.ps1 Example

```PowerShell
# Load the configuration file
. .\Menu.ps1

# Environment variables will be loaded from .env file if present
# Variables include: UPN, TENANT_ID, STORAGE_ACCOUNT_NAME, etc.
```

## Purview audit search migration

The six Copilot, SharePoint agent, and Compliance audit retrieval scripts use the
[Microsoft Graph v1.0 Audit Search API](https://learn.microsoft.com/graph/api/resources/security-auditlogquery?view=graph-rest-1.0),
not Exchange Online audit search. Message Center announcement **MC1505599**
([public mirror](https://mc.merill.net/message/MC1505599)) schedules
`Search-UnifiedAuditLog` retirement for **October 15, 2027**.

### Authentication and prerequisites

```powershell
Install-Module Microsoft.Graph.Authentication -Scope CurrentUser
Connect-MgGraph -Scopes 'AuditLogsQuery.Read.All' -ContextScope Process
```

Admin consent is required for `AuditLogsQuery.Read.All`; `AuditLog.Read.All`
is a different permission and is not a substitute. Delegated users also need
the applicable Purview audit access (Audit Reader/Audit Manager role groups).
Auditing must be enabled and the requested data must still be within the
tenant's licensed retention period. The API currently supports the Global
cloud, not sovereign clouds.

The scripts connect interactively if no Graph context exists. They reuse an
existing context, including an app-only certificate or managed identity connection
with consented application permissions. For SharePoint-only use, you can
preconnect with `AuditLogsQuery-SharePoint.Read.All` instead of the tenant-wide
permission. Do not use that narrower permission for full-tenant or Copilot searches.
An existing context with insufficient permissions fails rather than silently
reconnecting or returning an empty report.

`UserPrincipalName` checks the expected
signed-in account for delegated authentication; it is **not** an audited-user
filter and does not select the account in the Graph sign-in window. Use
`Disconnect-MgGraph` and reconnect to switch accounts.

#### Authentication troubleshooting

An authenticated Azure CLI (`az`) session does not automatically authenticate
Microsoft Graph PowerShell. Its Graph token must include the audit-query
permission to access this API; `AuditLog.Read.All` alone is insufficient.

Do not use `az login --scope https://graph.microsoft.com/AuditLogsQuery.Read.All`
for this workflow. During validation, Azure CLI's first-party application was
not preauthorized for that scope and returned **AADSTS65002**. Use
`Connect-MgGraph` as shown above instead; that Azure CLI error does not mean the
audit scripts failed or that an additional user role will resolve the login.

If interactive sign-in fails with **A window handle must be configured** in an
embedded Windows terminal, explicitly connect using device-code authentication
before running a script:

```powershell
Connect-MgGraph -Scopes 'AuditLogsQuery.Read.All' -UseDeviceCode -ContextScope Process
```

Open the URL printed by the command and enter its code. The audit scripts reuse
that connection when run in the **same PowerShell process**.

### Query behavior and compatibility

Each of the six audit scripts defines one self-contained function with the
same name as the file (without `.ps1`). Dot-source a downloaded script to load
its command, then call that command with parameters. Loading a script does not
connect, search, or export anything. Multiple audit commands can coexist in one
session without shared helper functions or dependencies on other repository files:

```powershell
. .\Get-AuditLogResults.ps1
. .\Get-CopilotInteractionAuditLogItems.ps1

Get-AuditLogResults -StartDate '2026-10-01' -EndDate '2026-10-02'
Get-CopilotInteractionAuditLogItems -StartDate '2026-10-01' -EndDate '2026-10-02'
```

Each function submits a `POST /v1.0/security/auditLog/queries`, polls status (every 10 seconds, for up to
30 minutes), and follows every records page's `@odata.nextLink`. API errors,
failed/cancelled/unknown statuses, timeouts, malformed records, and a reported
record-count overflow stop retrieval before any report is exported. Graph SDK
retry handling applies to transient HTTP failures; exhausted retries surface as
errors. Every audit command exposes `TimeoutSeconds` and `PollIntervalSeconds`
to control polling.

The API supports up to **1 million records per query**. A successful status alone
does not guarantee completeness: each command checks `isRecordCountLimitExceeded`.
For an overflow, narrow the date range or filters and rerun; the scripts do not
automatically resubmit/split searches and consume additional query allocations.
Tenant limits include a baseline 200 submissions per rolling 24 hours and 50
queued/running searches; HTTP 429 responses provide retry guidance. See
[service limits](https://learn.microsoft.com/graph/throttling-limits#security-audit-log-query-service-limits).

Use ISO 8601 dates, preferably with an explicit UTC offset (for example
`2026-10-01T00:00:00Z`). Inputs are converted to UTC; dates without an offset use
the local time zone. `StartDate` must be earlier than `EndDate`.

Existing CSV column names, append behavior, bot-icon exclusion, and SharePoint
`.agent` filtering are retained. The helper maps Graph record fields to the
existing `CreationDate`, `Identity`, `UserIds`, `UserId`, `Operations`,
`RecordType`, and JSON-string `AuditData` properties. `RecordType` contains the
Graph record-type name. Copilot searches use documented operation names
(`CopilotInteraction`, `BotCreate`, `BotUpdateOperation-BotShare`) rather than
assuming Exchange record-type names are supported Graph enum values. Sharing
searches now filter on the server, avoiding the old mixed-batch filtering bug.

For continuous bulk ingestion instead of an on-demand investigation/report, use
the [Office 365 Management Activity API](https://learn.microsoft.com/office/office-365-management-api/office-365-management-activity-api-reference).
It is a subscription/content-feed API, not a drop-in historical search replacement.

## Repository Tooling

### [clear_notebook_outputs.py](scripts/notebooks/clear_notebook_outputs.py)

Python script invoked by the pre-commit hook to strip all cell outputs and execution counts from staged Jupyter notebooks before they are committed. Prevents binary output data and tokens from being stored in version control.

### [install-hooks.ps1](scripts/git/install-hooks.ps1)

One-time setup script that copies the `pre-commit` hook from the repo root into `.git/hooks/`. Run this after cloning the repository to activate automatic notebook output stripping on commit.

#### install-hooks.ps1 Example

```PowerShell
# Run once after cloning
.\scripts\git\install-hooks.ps1
```

### [pre-commit](pre-commit)

Git pre-commit hook (shell script) kept in version control so it can be shared across clones. Calls `scripts/notebooks/clear_notebook_outputs.py` against all staged `.ipynb` files and re-stages the cleaned files automatically. Install it with `scripts/git/install-hooks.ps1`.

## Azure

### [Get-AzureAppRegistrations.ps1](Azure/Get-AzureAppRegistrations.ps1)

Retrieves all Azure App Registrations and displays their names and App IDs.

#### Get-AzureAppRegistrations.ps1 Example

```PowerShell
# Run the script directly - it handles authentication and retrieval
.\Azure\Get-AzureAppRegistrations.ps1
```

### [Get-AzureAgentInventory.ps1](Azure/Get-AzureAgentInventory.ps1)

Queries Azure Resource Graph to inventory agent-related resources across one or more subscriptions, including Bot Services, Azure AI/Cognitive Services accounts, Health Bots, and Machine Learning workspaces. Supports filtering by resource type and optional CSV export.

#### Get-AzureAgentInventory.ps1 Example

```PowerShell
# Query all supported agent resources in the current Azure context
Get-AzureAgentInventory

# Export only Azure AI/Cognitive Services resources to CSV
Get-AzureAgentInventory -ResourceType CognitiveServices `
    -OutputPath "C:\temp\azure-agent-inventory.csv"
```

### [Get-AzureBlobFiles.ps1](Azure/Get-AzureBlobFiles.ps1)

Retrieves information about files stored in Azure Blob Storage containers.

#### Get-AzureBlobFiles.ps1 Example

```PowerShell
# Set your Azure storage parameters
$storageAccountName = "yourstorageaccount"
$containerName = "yourcontainer"

# Run the script
.\Azure\Get-AzureBlobFiles.ps1
```

### [Get-CostReportsByResourceGroups.ps1](Azure/Get-CostReportsByResourceGroups.ps1)

Retrieves cost reports for Azure resource groups for a specified date range using Azure Cost Management API. Allows selection of resource groups and provides detailed cost breakdown by resource type.

#### Get-CostReportsByResourceGroups.ps1 Example

```PowerShell
# Get cost reports for the last 7 days with resource group selection prompt
Get-AzureCostReportsByResourceGroups

# Get cost reports for a specific date range
Get-AzureCostReportsByResourceGroups -StartDate "2025-12-01" -EndDate "2025-12-17"

# Specify subscription and output directory
Get-AzureCostReportsByResourceGroups -SubscriptionId "your-subscription-id" `
    -OutputDirectory "C:\temp\CostReports"
```

### [Set-AzureCostManagementExport.ps1](Azure/Set-AzureCostManagementExport.ps1)

Creates or reuses a StorageV2 account and configures an idempotent subscription-level Azure Cost Management export. The script automatically registers `Microsoft.CostManagementExports`, waits for registration to finish, and assigns the export's managed identity access to the destination container.

Exports are written as partitioned, Gzip-compressed CSV files under `<container>/<root folder>/<export name>`. Daily schedules export month-to-date actual costs; monthly schedules export the previous month's actual costs. Existing exports are updated using their ETag.

Requires the `Az.Accounts`, `Az.Resources`, and `Az.Storage` modules. New storage accounts enforce HTTPS, TLS 1.2, and disabled public Blob access. Use `-WhatIf` to preview changes and `-RunNow` to queue an immediate export after configuration.

```PowerShell
# Preview the resources and export configuration
.\Azure\Set-AzureCostManagementExport.ps1 `
    -SubscriptionId faf3e411-9c6e-4f10-b12b-a1f2f725ac39 `
    -ResourceGroupName rg-sharedservices `
    -Location eastus `
    -WhatIf

# Configure a daily month-to-date export and queue the first run
.\Azure\Set-AzureCostManagementExport.ps1 `
    -SubscriptionId faf3e411-9c6e-4f10-b12b-a1f2f725ac39 `
    -ResourceGroupName rg-sharedservices `
    -Location eastus `
    -RunNow
```

### [Get-EntraGroupMembers.ps1](Azure/Get-EntraGroupMembers.ps1)

Retrieves members of an Entra ID (Azure AD) group by name or email. Displays users, groups, and service principals with categorized output.

#### Get-EntraGroupMembers.ps1 Example

```PowerShell
# Get members of a group by display name
.\Azure\Get-EntraGroupMembers.ps1 -GroupNameOrEmail "Marketing Team"

# Get members of a group by email
.\Azure\Get-EntraGroupMembers.ps1 -GroupNameOrEmail "marketing@contoso.com"
```

### [Set-AzureBlobStorageAccess.ps1](Azure/Set-AzureBlobStorageAccess.ps1)

Configures network access rules for Azure Blob Storage accounts. Enables or disables public access and manages IP firewall rules.

#### Set-AzureBlobStorageAccess.ps1 Example

```PowerShell
# Enable network restrictions and add current IP
Set-AzureBlobStorageAccess -ResourceGroupName "myResourceGroup" `
    -StorageAccountName "mystorageaccount" `
    -Enable

# Disable network restrictions
Set-AzureBlobStorageAccess -ResourceGroupName "myResourceGroup" `
    -StorageAccountName "mystorageaccount"
```

### [Set-AzureKeyVaultNetworkAccess.ps1](Azure/Set-AzureKeyVaultNetworkAccess.ps1)

Configures Azure Key Vault public network access and firewall rules. Supports disabling public access entirely, allowing all networks, or restricting access to selected IP ranges including the caller's current public IP.

#### Set-AzureKeyVaultNetworkAccess.ps1 Example

```PowerShell
# Restrict Key Vault access to selected networks and add your current public IP
Set-AzureKeyVaultNetworkAccess -ResourceGroupName "myResourceGroup" `
    -KeyVaultName "myKeyVault" `
    -Enable `
    -AddCurrentIP

# Disable all public network access
Set-AzureKeyVaultNetworkAccess -ResourceGroupName "myResourceGroup" `
    -KeyVaultName "myKeyVault" `
    -Disable
```

### [Set-AzureSQLServerAccess.ps1](Azure/Set-AzureSQLServerAccess.ps1)

Configures Azure SQL Server access settings and firewall rules.

#### Set-AzureSQLServerAccess.ps1 Example

```PowerShell
# Configure SQL Server access
Set-AzureSQLServerAccess -ServerName "yoursqlserver" `
    -ResourceGroupName "your-resource-group"
```

### [Set-FabricCapacityState.ps1](Azure/Set-FabricCapacityState.ps1)

Manages the state (start/stop) of Microsoft Fabric capacities in Azure.

Reuses the current Azure account and subscription context. If either is missing,
prompts for interactive sign-in with `Connect-AzAccount` before querying the
capacity. If sign-in fails or no subscription is selected, stops with an explicit
error. This applies to both the start and stop menu options.

#### Set-FabricCapacityState.ps1 Example

```PowerShell
# Set your Fabric capacity parameters
$subscriptionId = "your-subscription-id"
$resourceGroupName = "your-resource-group"
$capacityName = "your-fabric-capacity"
$state = "Active" # or "Paused"

# Run the script
.\Azure\Set-FabricCapacityState.ps1
Set-FabricCapacityState -ResourceGroupName $resourceGroupName `
        -FabricName $fabricName `
        -State "Active"
```

### [Start-AzureVMs.ps1](Azure/Start-AzureVMs.ps1)

Starts Azure Virtual Machines across resource groups.

#### Start-AzureVMs.ps1 Example

```PowerShell
# Run the script
.\Azure\Start-AzureVMs.ps1

Start-AzureVMs -ResourceGroupName "<your resource group>" `
    -SubscriptionId "<your subscription id>"

```

### [Stop-AzureVMs.ps1](Azure/Stop-AzureVMs.ps1)

Stops Azure Virtual Machines across resource groups.

#### Stop-AzureVMs.ps1 Example

```PowerShell
# Stop VMs in a resource group
Stop-AzureVMs -ResourceGroupName "<your resource group>" `
    -SubscriptionId "<your subscription id>"
```

### [Request-AzVMJitAccess.ps1](Azure/Request-AzVMJitAccess.ps1)

Requests Just-In-Time (JIT) VM access for all VMs defined in a resource group's JIT network access policy. Automatically detects the caller's current public IP as the allowed source address. Requires the `Az.Security` module.

#### Request-AzVMJitAccess.ps1 Example

```PowerShell
# Request JIT access for all VMs in a resource group (auto-detects public IP)
Request-AzVMJitAccess -ResourceGroupName "rg-sharepoint-farm"

# Specify subscription, duration, and source IP explicitly
Request-AzVMJitAccess -ResourceGroupName "rg-sharepoint-farm" `
    -SubscriptionId "your-subscription-id" `
    -DurationHours 2 `
    -SourceAddressPrefix "203.0.113.10"
```

### [azure-maps-render-api.swagger.yaml](Azure/azure-maps-render-api.swagger.yaml)

A Swagger 2.0/OpenAPI definition file for the Azure Maps Render API. This file describes the API endpoints for generating static map images with customizable pins, paths, and styling. Can be used to create a custom Power Platform connector to the Azure Maps API.

#### azure-maps-render-api.swagger.yaml Example

Import this file into Power Platform to create a custom connector, or use a Swagger UI viewer to visualize and interact with the API.

### [azure-maps-render.ipynb](Azure/azure-maps-render.ipynb)

A Jupyter Notebook demonstrating how to authenticate with Azure and call the Azure Maps Render API to generate static map images. Works in conjunction with the `azure-maps-render-api.swagger.yaml` definition file.

#### azure-maps-render.ipynb Example

Open the notebook in VS Code and run cells sequentially. Ensure your `.env` file contains the required Azure Maps credentials.

## Compliance

### [Get-AllRetentionPoliciesAndRules.ps1](Compliance/Get-AllRetentionPoliciesAndRules.ps1)

Retrieves all retention policies and their associated rules from Microsoft 365 Compliance Center.

#### Get-AllRetentionPoliciesAndRules.ps1 Example

```PowerShell
# Set your parameters
$upn = "admin@yourdomain.com"

# Run the script
.\Compliance\Get-AllRetentionPoliciesAndRules.ps1
```

### [Get-AuditLogResults.ps1](Compliance/Get-AuditLogResults.ps1)

Searches the unified audit log through Microsoft Graph and retrieves results for specified date ranges.
Defaults to five days ago through tomorrow, excludes bot-icon updates, and exports
to `C:\temp\audit.csv`. Pass `-OutputPath ''` to return objects instead, or
`-ExcludeBotIconUpdates $false` to include icon updates. See
[authentication and prerequisites](#authentication-and-prerequisites) before running.

#### Get-AuditLogResults.ps1 Example

```PowerShell
# Set your parameters
$startDate = "2025-06-01"
$endDate = "2025-06-24"

# Load the function and run the search
. .\Compliance\Get-AuditLogResults.ps1
Get-AuditLogResults -StartDate $startDate -EndDate $endDate

# Return objects without writing a CSV
$results = @(Get-AuditLogResults -StartDate $startDate -EndDate $endDate -OutputPath '')
```

### [New-ContentSearch.ps1](Compliance/New-ContentSearch.ps1)

Creates a compliance content search in Microsoft 365, waits for it to complete, then exports the results. Supports searching specific mailboxes or all mailboxes using a KQL query. Monitors both the search and export operations until completion.

#### New-ContentSearch.ps1 Example

```PowerShell
# Search a specific mailbox for emails with "confidential" in the subject
New-ContentSearch -SearchName "Investigation001" `
    -Query "subject:confidential" `
    -Mailbox "user@contoso.com"

# Search all mailboxes for Q4 2025 content
New-ContentSearch -SearchName "Q4Search" `
    -Query "date>=2025-10-01" `
    -Mailbox "All" `
    -UserPrincipalName "admin@contoso.com"
```

### [Set-PurviewSensitivityLabel.ps1](Compliance/Set-PurviewSensitivityLabel.ps1)

Applies a Microsoft Purview sensitivity label to files in a folder using a label GUID.

Requires the Microsoft Purview Information Protection client. PowerShell 7 delegates
labeling to Windows PowerShell 5.1. If the client reports that its engine is not
initialized, the script runs `Set-Authentication` and retries status retrieval once.
Sign in with a work account that has the required sensitivity label policy published
to it. Files are enumerated locally and their status is checked individually, so
status failures identify the affected file. All status checks must succeed before
any labels are applied; authentication, folder enumeration, or status retrieval
failures stop the operation instead of reporting an empty folder. `-NoRecurse`
limits both enumeration and status checks to files directly in the target folder.

For a file-access error in a OneDrive/SharePoint-synced folder, choose **Always keep
on this device** in File Explorer and wait for downloads to finish. Close apps using
the affected file, confirm you can open it, and verify file permissions and any
encryption rights. An acquired access token does not establish access to every file.

If initialization still fails, verify the account and label policy with your
administrator and try signing in through the client's **Classify and protect** UI
on a file. See Microsoft's [Set-Authentication documentation](https://learn.microsoft.com/en-us/powershell/module/purviewinformationprotection/set-authentication).

#### Set-PurviewSensitivityLabel.ps1 Example

```PowerShell
# Dot-source helper to load .env variables if needed
. .\Import-DotEnv.ps1
Import-DotEnv

# Apply the label GUID from .env to all files under a folder
Set-PurviewSensitivityLabel -FolderPath "C:\Data" `
    -LabelId $env:PURVIEW_LABEL_GUID `
    -Confirm:$false
```

## Copilot

### [Get-CopilotCreationAuditLogItems.ps1](Copilot/Get-CopilotCreationAuditLogItems.ps1)

Retrieves Copilot Studio `BotCreate` events through Graph and exports event date,
user ID, and environment ID to `C:\temp\copilotaudit.csv` by default. Dot-source
the script, then call its matching function with explicit parameters.
Use `-OutputFile` to change the destination; the output directory must already
exist. Dates default to the last 14 days.

#### Get-CopilotCreationAuditLogItems.ps1 Example

```PowerShell
# Set your parameters
$upn = "admin@yourdomain.com"
$startDate = "2025-06-01"
$endDate = "2025-06-24"

# Load the function, then run it
. .\Copilot\Get-CopilotCreationAuditLogItems.ps1
Get-CopilotCreationAuditLogItems -StartDate $startDate -EndDate $endDate `
    -UserPrincipalName $upn -OutputFile 'C:\temp\copilotcreationaudit.csv'
```

### [Get-CopilotInteractionAuditLogItems.ps1](Copilot/Get-CopilotInteractionAuditLogItems.ps1)

Retrieves `CopilotInteraction` events through Graph, including agent, plugin,
message-count, and accessed-resource details. Dot-source the function before
calling it; `-Append` retains the existing CSV upgrade/append behavior.
Supports Windows PowerShell 5.1 and PowerShell 7 with the
`Microsoft.Graph.Authentication` module installed.

#### Get-CopilotInteractionAuditLogItems.ps1 Example

```PowerShell

# Load the function, then run it with parameters
. .\Copilot\Get-CopilotInteractionAuditLogItems.ps1
Get-CopilotInteractionAuditLogItems -StartDate '2025-06-01' `
    -EndDate '2025-06-30' `
    -UserPrincipalName 'admin@yourdomain.com' `
    -OutputFile 'c:\temp\copilotinteractionauditlog.csv' `
    -Append
```

### [copilot_retrieval_api.ipynb](Copilot/copilot_retrieval_api.ipynb)

A Jupyter Notebook for interacting with a Copilot retrieval API.

#### copilot_retrieval_api.ipynb Example

Open the notebook in a compatible environment like VS Code to see the documented steps for API interaction.

### [copilot-retrieval-api.swagger.yaml](Copilot/copilot-retrieval-api.swagger.yaml)

A Swagger/OpenAPI definition file for a Copilot retrieval API. This file describes the API endpoints, parameters, and responses & can be used to create a custom Power Platform connector to this API.

#### copilot-retrieval-api.swagger.yaml Example

Use a Swagger UI viewer to visualize and interact with the API defined in this file.

### [copilot_usage_reports_api.ipynb](Copilot/copilot_usage_reports_api.ipynb)

A Jupyter Notebook for retrieving Microsoft 365 Copilot usage reports via Microsoft Graph API using application permissions. Demonstrates authentication with client credentials and accessing Reports.Read.All API endpoints.

#### copilot_usage_reports_api.ipynb Example

Open the notebook in VS Code or Jupyter. Ensure your .env file contains:

- `CopilotReportAPIPythonClient_Id`
- `CopilotReportAPIPythonClient_Secret`
- `CopilotAPIPythonClient_Tenant`

Grant `Reports.Read.All` application permission in your Entra App Registration.

### [meeting_insights_api.ipynb](Copilot/meeting_insights_api.ipynb)

A Jupyter Notebook for retrieving Microsoft Teams meeting insights and transcripts using Microsoft Graph API with delegated user permissions. Demonstrates how to access meeting transcripts and AI-generated insights.

#### meeting_insights_api.ipynb Example

Open the notebook in VS Code or Jupyter. Configure your Entra App Registration with delegated permissions:

- `User.Read`
- `Calendars.Read`
- `OnlineMeetings.Read`
- `OnlineMeetingTranscript.Read.All`
- `OnlineMeetingAiInsight.Read.All`

Enable public client flow in your App Registration authentication settings.

### [copilot_packages_api.ipynb](Copilot/copilot_packages_api.ipynb)

A Jupyter Notebook for listing Copilot packages available in the tenant catalog via the Microsoft Graph beta API (`/copilot/admin/catalog/packages`). Supports optional OData `$filter` parameters to filter by supported host, element type, or last modified date. Displays results as both raw JSON and a formatted summary table.

#### copilot_packages_api.ipynb Example

Open the notebook in VS Code. Ensure your `.env` file contains:

- `CopilotAPIPythonClient_Id`
- `CopilotAPIPythonClient_Tenant`

Grant `CopilotPackages.ReadWrite.All` delegated permission (with admin consent) in your Entra App Registration. Enable public client flow in your App Registration authentication settings.

### [Get-CopilotSharingAuditLogItems.ps1](Copilot/Get-CopilotSharingAuditLogItems.ps1)

Retrieves Copilot Studio sharing events through Graph using the server-side
`BotUpdateOperation-BotShare` operation filter. Dot-source the function before
calling it; `-Append` adds rows to an existing CSV.

#### Get-CopilotSharingAuditLogItems.ps1 Example

```PowerShell
# Set your parameters
$upn = "admin@yourdomain.com"
$startDate = "2025-06-01"
$endDate = "2025-06-24"

# Load the function, then run it
. .\Copilot\Get-CopilotSharingAuditLogItems.ps1
Get-CopilotSharingAuditLogItems -StartDate $startDate `
    -EndDate $endDate `
    -UserPrincipalName $upn `
    -OutputFile 'c:\temp\copilotsharingauditlog.csv'
```

## Entra

### [Get-EntraUserInfo.ps1](Entra/Get-EntraUserInfo.ps1)

Retrieves detailed information about an Entra ID user.

#### Get-EntraUserInfo.ps1 Example

```PowerShell
# Set the user UPN
$upn = "user@yourdomain.com"

# Run the script
.\Entra\Get-EntraUserInfo.ps1
```

### [Get-EntraUserLicenseInfo.ps1](Entra/Get-EntraUserLicenseInfo.ps1)

Gets license information for Entra ID users.

#### Get-EntraUserLicenseInfo.ps1 Example

```PowerShell
# Set the user UPN
$upn = "user@yourdomain.com"

# Run the script
.\Entra\Get-EntraUserLicenseInfo.ps1
```

### [New-EntraAppCertificate.ps1](Entra/New-EntraAppCertificate.ps1)

Creates a self-signed certificate for Entra (Azure AD) app registration authentication. Generates both PFX (with private key) and CER (public key) files with configurable validity period. Optionally installs the certificate to CurrentUser or LocalMachine certificate store.

#### New-EntraAppCertificate.ps1 Example

```PowerShell
# Create certificate with default settings (exports to C:\temp)
.\Entra\New-EntraAppCertificate.ps1

# Create certificate for specific app and install to CurrentUser store
.\Entra\New-EntraAppCertificate.ps1 -SubjectName "CN=SharePoint Scripts" -InstallToStore

# Create certificate with custom validity and install to LocalMachine (requires admin)
.\Entra\New-EntraAppCertificate.ps1 -SubjectName "CN=MyApp" `
    -ValidityYears 3 `
    -InstallToStore `
    -StoreLocation LocalMachine

# Specify custom export location and certificate name
.\Entra\New-EntraAppCertificate.ps1 -SubjectName "CN=MyApp" `
    -ExportPath "C:\Certificates" `
    -CertificateName "MyAppCert"
```

### [Update-AzureADUserUPN.ps1](Entra/Update-AzureADUserUPN.ps1)

Updates the User Principal Name (UPN) for Azure AD users.

#### Update-AzureADUserUPN.ps1 Example

```PowerShell
# Set the old and new UPN values
Update-AADUserUPN -originalUpn "user@olddomain.com" `
    -newUpn "user@newdomain.com" `
    -applyChanges `
    -logFolder 'c:\temp\upnupdatelog.csv'
```

## Misc

### [Switch-WindowsTheme.ps1](Misc/Switch-WindowsTheme.ps1)

Toggles Windows 11 dark/light mode for the current user, setting both the Windows
and app themes. No administrator rights or environment variables are required.
Run it directly or select **System > Toggle Windows Dark/Light Mode** in the menu.

```powershell
# Toggle based on the current app theme
.\Misc\Switch-WindowsTheme.ps1

# Set a specific mode
.\Misc\Switch-WindowsTheme.ps1 -Mode Dark
.\Misc\Switch-WindowsTheme.ps1 -Mode Light

# Preview without changing settings
.\Misc\Switch-WindowsTheme.ps1 -WhatIf
```

An unset app theme is treated as light; a mixed Windows/app theme is toggled based
on the app theme and synchronized. The script notifies running apps without
restarting Explorer. Some apps may need to be reopened, and apps with independent
theme settings may not follow Windows. Contrast themes and organization policies
may override the appearance.

Run the isolated registry/notification tests with Pester:

```powershell
Invoke-Pester .\scripts\tests\Switch-WindowsTheme.Tests.ps1
```

### [countdown_timer_video.py](Misc/countdown_timer_video.py)

Generates a square MP4 countdown timer video with a dark background and centered mm:ss text. Supports duration input in seconds, mm:ss, or hh:mm:ss. These can be added to PowerPoint slides to provide a countdown timer on a slide.

#### countdown_timer_video.py Example

```PowerShell
# 90-second countdown at 1080x1080 (default 30 FPS)
python .\Misc\countdown_timer_video.py --duration 90 --output .\Misc\countdown-90s.mp4

# 10-minute countdown at 720x720 and 24 FPS
python .\Misc\countdown_timer_video.py --duration 00:10:00 --size 720 --fps 24 --output .\Misc\countdown-10m.mp4
```

### [Get-SystemPerformanceAnalysis.ps1](Misc/Get-SystemPerformanceAnalysis.ps1)

Analyzes system performance metrics and provides detailed performance insights.

#### Get-SystemPerformanceAnalysis.ps1 Example

```PowerShell
# Run the script to analyze system performance
.\Misc\Get-SystemPerformanceAnalysis.ps1
```

### [Update-InstalledModules.ps1](Misc/Update-InstalledModules.ps1)

Inventories all PowerShell modules installed via PowerShellGet/PSGallery, checks for available updates, and optionally applies them. Displays a formatted report showing installed vs. latest versions and a summary of update status. Untrusted repository prompts are automatically suppressed since the user is making an explicit approval decision within the script itself.

When run interactively, each outdated module presents a streamlined prompt:

- **Y** — update this module, continue prompting for remaining modules
- **A** — update this module and all remaining modules without further prompting
- **N** — skip this module
- **Q** — quit the update loop

#### Update-InstalledModules.ps1 Example

```PowerShell
# Show inventory and prompt before updating each outdated module (Y/A/N/Q per module)
.\Misc\Update-InstalledModules.ps1

# Display inventory report only — no changes made
.\Misc\Update-InstalledModules.ps1 -InventoryOnly

# Automatically update all outdated modules without prompting
.\Misc\Update-InstalledModules.ps1 -UpdateAll

# Update all modules in the AllUsers scope, excluding specific modules
.\Misc\Update-InstalledModules.ps1 -UpdateAll -Scope AllUsers -ExcludeModules @('Az', 'AzureAD')

# Dry-run to see what would be updated without applying changes
.\Misc\Update-InstalledModules.ps1 -UpdateAll -WhatIf
```

### [Update-RDCManFile.ps1](Misc/Update-RDCManFile.ps1)

Imports `.rdp` files from a source folder into an existing Remote Desktop Connection Manager (RDCMan) `.rdg` file, creating or updating server entries under a dedicated group. Reads usernames and domain information from each `.rdp` file and writes them into the RDCMan `logonCredentials` element. Configured via `.env` variables: `RDCMAN_SOURCE_PATH`, `RDCMAN_DESTINATION_PATH`, `RDCMAN_RDG_FILENAME`, `RDCMAN_GROUP_NAME`.

#### Update-RDCManFile.ps1 Example

```PowerShell
# Import .rdp files using .env defaults
.\Misc\Update-RDCManFile.ps1

# Preview changes without writing to the .rdg file
.\Misc\Update-RDCManFile.ps1 -WhatIf

# Specify paths explicitly
.\Misc\Update-RDCManFile.ps1 -SourcePath "C:\RDPFiles" `
    -DestinationPath "C:\Users\you\Documents" `
    -RdgFileName "mylab.rdg" `
    -GroupName "Lab Servers"
```

### [csv-to-word-documents.ipynb](Misc/csv-to-word-documents.ipynb)

A Jupyter Notebook that reads a CSV file and generates an individual Word document for each row. Column names become section headings, and the configured title column is used to name each output file.

#### csv-to-word-documents.ipynb Example

Open the notebook in VS Code, update `CSV_FILE_PATH`, `OUTPUT_DIR`, and `TITLE_COLUMN`, then run all cells to generate the Word documents.

### [csv-to-word-documents-simplified.ipynb](Misc/csv-to-word-documents-simplified.ipynb)

A streamlined version of the CSV-to-Word workflow for quickly converting structured CSV data into one Word document per record.

#### csv-to-word-documents-simplified.ipynb Example

Open the notebook in VS Code, update the input CSV and output folder paths, and run the cells in order.

### [pst_calendar_extraction.ipynb](Misc/pst_calendar_extraction.ipynb)

A Jupyter Notebook for extracting calendar event details from PST files for meeting analysis. Includes a Windows-friendly `pywin32` approach and guidance for using `readpst` when needed.

#### pst_calendar_extraction.ipynb Example

Open the notebook in VS Code, update the PST file path and export settings, then run the cells sequentially to extract and analyze calendar events.

### [icon_generator.py](Misc/icon_generator.py)

A Python tool to generate icons with circular backgrounds using Microsoft's Fluent UI System Icons library. Fetches icons on-demand from GitHub in real-time, creates square PNG images (with transparent backgrounds) with a colored circular background and the icon centered inside. Access to 1000+ professional Microsoft-designed icons.

#### icon_generator.py Requirements

```bash
pip install svglib reportlab Pillow
```

#### icon_generator.py Usage

List all available icons:

```bash
python .\Misc\icon_generator.py --list
```

Generate specific icons (default: 256px, Microsoft Blue circle, regular style):

```bash
python .\Misc\icon_generator.py --icon "Agents" "Archive" "Apps"
```

Generate icons with custom size and color:

```bash
python .\Misc\icon_generator.py --icon "Agents" "Archive" --size 512 --circle-color "#1f883d"
```

Generate with filled style instead of regular:

```bash
python .\Misc\icon_generator.py --icon "Backspace" "Badge" --icon-style "filled"
```

Generate with larger icons (32px instead of default 24px):

```bash
python .\Misc\icon_generator.py --icon "Agents" --size 512 --icon-size 32
```

#### icon_generator.py Command-Line Options

- `--icon ICON [ICON ...]` — Specific icon name(s) to generate (space-separated). Supports icon names with spaces, e.g., "Access Time", "Agents Sync"
- `--output PATH` — Output directory (default: `./icons`)
- `--size SIZE` — Output image size in pixels (default: 256)
- `--circle-color COLOR` — Hex color for circle background (default: `#0078d4` - Microsoft Blue)
- `--icon-size SIZE` — Fluent UI icon size: 16, 20, 24, 32, or 48 px (default: 24)
- `--icon-style STYLE` — Icon style: `regular` or `filled` (default: regular)
- `--no-cache` — Disable local caching (always fetch from GitHub)
- `--list` — List all 1000+ available icons and exit
- `--help` — Show help message

#### icon_generator.py Features

- **1000+ Icons** — Access all Microsoft Fluent UI System Icons
- **Real-time Fetching** — Icons fetched on-demand from GitHub (no bundling required)
- **Smart Caching** — First fetch caches locally (~/.icon_generator_cache/), subsequent runs are instant
- **Transparent Background** — PNG files with RGBA support for transparency
- **Circular Backgrounds** — Professional circular design with customizable colors
- **Multiple Sizes** — Output size configurable from 64px to 2048px
- **Flexible Styles** — Choose between regular and filled icon variants
- **Icon Sizing** — Fluent UI icons available at 16, 20, 24, 32, and 48 px

#### icon_generator.py Examples

### Example 1: Generate a basic UI kit

```bash
python .\Misc\icon_generator.py --list  # See available icons
python .\Misc\icon_generator.py --icon "Agents" "Archive" "Apps" "Backspace" --size 256
```

### Example 2: Create dark mode icons with green circle

```bash
python .\Misc\icon_generator.py `
  --icon "Agents" "Archive" "Apps" `
  --size 512 `
  --circle-color "#1f883d" `
  --output ./dark-mode-icons
```

### Example 3: Generate filled-style icons at 32px base size

```bash
python .\Misc\icon_generator.py `
  --icon "Badge" "Backspace" "Basketball" `
  --icon-size 32 `
  --icon-style filled `
  --output ./filled-icons
```

### Example 4: Batch generate icons with caching

```bash
# First run fetches from GitHub and caches locally (~5 seconds)
python .\Misc\icon_generator.py --icon "Agents" "Archive" --size 256

# Second run uses cache (instant)
python .\Misc\icon_generator.py --icon "Archive" --size 512

# Force fresh fetch (bypass cache)
python .\Misc\icon_generator.py --icon "Agents" --no-cache
```

#### icon_generator.py Icon Naming

Icons are referred to by their Fluent UI names, which support spaces and title casing:

- Single word: `Archive`, `Backspace`, `Badge`
- Multiple words: `Access Time`, `Agents Sync`, `Animal Cat`
- Use exact names from `--list` output

#### icon_generator.py Architecture

The tool follows this workflow:

1. **Fetch** — Download icon SVG from GitHub Fluent UI repository
2. **Cache** — Store locally to ~/.icon_generator_cache/fluent-ui/ for fast reuse
3. **Convert** — Transform SVG to PNG using svglib + reportlab
4. **Composite** — Place icon on circular background using PIL
5. **Export** — Save as PNG with transparent background (RGBA)

## MsGraph

### [Get-OnlineMeetingRecordings.ps1](MsGraph/Get-OnlineMeetingRecordings.ps1)

Retrieves online meeting recordings for a specific user within a date range using Microsoft Graph.

#### Get-OnlineMeetingRecordings.ps1 Example

```PowerShell
# Set your parameters
$clientId = "your-app-registration-id"
$tenantId = "your-tenant-id"
$cert = Get-ChildItem -Path "Cert:\CurrentUser\My" | Where-Object {$_.Subject -like "*YourCertName*"}
$meetingOrganizerUserId = "user@yourdomain.com"

# Run the script
.\MsGraph\Get-OnlineMeetingRecordings.ps1
```

### [M365Reporting.ps1](MsGraph/M365Reporting.ps1)

Generates comprehensive Microsoft 365 usage and activity reports using Microsoft Graph.

#### M365Reporting.ps1 Example

```PowerShell
# Set your reporting parameters
$tenantId = "your-tenant-id"
$clientId = "your-app-registration-id"

# Run the script
.\MsGraph\M365Reporting.ps1
```

## Power-Platform

### [Add-AppUserViaCLI.ps1](Power-Platform/Add-AppUserViaCLI.ps1)

Adds an application user to Power Platform environment(s) using the Power Platform CLI. Supports adding to a single environment or all environments in a tenant with a specified security role. Requires Power Platform CLI (pac) to be installed.

#### Add-AppUserViaCLI.ps1 Example

```PowerShell
# Add app user to a specific environment
.\Power-Platform\Add-AppUserViaCLI.ps1 -AppId "12345678-1234-1234-1234-123456789012" `
    -OrgUrl "https://org.crm.dynamics.com"

# Add app user to ALL environments in the tenant
.\Power-Platform\Add-AppUserViaCLI.ps1 -AppId "12345678-1234-1234-1234-123456789012" `
    -AllEnvironments

# Use custom role and skip authentication
.\Power-Platform\Add-AppUserViaCLI.ps1 -AppId "12345678-1234-1234-1234-123456789012" `
    -OrgUrl "https://org.crm.dynamics.com" `
    -Role "Basic User" `
    -SkipAuth
```

### [ConvertFrom-AgentTranscript.ps1](Power-Platform/ConvertFrom-AgentTranscript.ps1)

Converts conversation transcript data from Power Platform to human-readable format, reconstructing chronological conversations between users and bots.

#### ConvertFrom-AgentTranscript.ps1 Example

```PowerShell
# Convert transcript data to readable format
.\Power-Platform\ConvertFrom-AgentTranscript.ps1 -InputFile "C:\temp\conversationtranscripts.txt" `
    -OutputFile "C:\temp\readable_transcripts.txt"
```

### [Diagnose-CopilotStudioMDCA.ps1](Power-Platform/Diagnose-CopilotStudioMDCA.ps1)

Runs a diagnostic workflow for Copilot Studio custom agent and Microsoft Defender for Cloud Apps integration issues. Checks the app registration, service principal state, admin consent, conditional access impact, and recent sign-in activity, then writes the results to a diagnostic log file.

#### Diagnose-CopilotStudioMDCA.ps1 Example

```PowerShell
# Run the diagnostic for a specific tenant and app registration
.\Power-Platform\Diagnose-CopilotStudioMDCA.ps1 -AppRegistrationId "12345678-1234-1234-1234-123456789012" `
    -TenantId "your-tenant-id" `
    -OutputPath "C:\temp\DiagnosticOutput.txt"
```

### [Get-AgentMessageConsumptionReport.ps1](Power-Platform/Get-AgentMessageConsumptionReport.ps1)

Retrieves Copilot Studio message consumption for Power Platform environments over a reporting period using the Licensing API. Useful for reviewing billed and non-billed credits by environment and feature.

#### Get-AgentMessageConsumptionReport.ps1 Example

```PowerShell
# Load the script and review the collected consumption data
. .\Power-Platform\Get-AgentMessageConsumptionReport.ps1

# Export the results if needed
$consumption | Export-Csv -Path "C:\temp\agent-message-consumption.csv" -NoTypeInformation
```

### [Get-AllDataPolicyConnectorInfo.ps1](Power-Platform/Get-AllDataPolicyConnectorInfo.ps1)

Retrieves information about all data policy connectors in the Power Platform tenant.

#### Get-AllDataPolicyConnectorInfo.ps1 Example

```PowerShell
# Run the script directly - it handles authentication and data retrieval
Get-AllDataPolicyConnectorInfo | Export-Csv -Path "C:\temp\PowerPlatformDataPolicyConnectors.csv" -NoTypeInformation -Force
```

### [Get-BillingPlansViaAPI.ps1](Power-Platform/Get-BillingPlansViaAPI.ps1)

Retrieves all billing policies for a Power Platform tenant via the Power Platform Licensing REST API. Handles pagination automatically.

#### Get-BillingPlansViaAPI.ps1 Example

```PowerShell
# Get all billing policies
Get-BillingPlansViaAPI -ClientId "your-client-id" `
    -ClientSecret "your-secret" `
    -TenantDomain "contoso.onmicrosoft.com"

# Limit results per page
Get-BillingPlansViaAPI -ClientId "your-client-id" `
    -ClientSecret "your-secret" `
    -TenantDomain "contoso.onmicrosoft.com" `
    -Top 10
```

### [Get-BotComponentsViaAPI.ps1](Power-Platform/Get-BotComponentsViaAPI.ps1)

Gets bot components information using Power Platform APIs.

#### Get-BotComponentsViaAPI.ps1 Example

```PowerShell
# Set your environment parameters
$clientId="<your client id>"
$clientSecret="<your client secret>"
$orgUrl="<your org>.crm.dynamics.com"
$tenantDomain="<your tenant domain>.onmicrosoft.com"

# Run the script
Get-BotComponentsViaAPI -ClientId $clientId `
    -ClientSecret $clientSecret `
    -OrgUrl $orgUrl `
    -TenantDomain $tenantDomain `
    -FieldList $fieldList
```

### [Get-ConversationTranscriptsViaAPI.ps1](Power-Platform/Get-ConversationTranscriptsViaAPI.ps1)

Retrieves conversation transcripts from Power Platform bots via API within a specified date range.

#### Get-ConversationTranscriptsViaAPI.ps1 Example

```PowerShell
# Set your environment parameters
$clientId = "<your client id>"
$clientSecret = "<your client secret>"
$orgUrl = "<your org>.crm.dynamics.com"
$tenantDomain = "<your tenant domain>.onmicrosoft.com"
$endDate = (Get-Date).ToString("yyyy-MM-dd")
$startDate = (Get-Date).AddDays(-30).ToString("yyyy-MM-dd")

# Run the script
Get-ConversationTranscriptsViaAPI -ClientId $clientId `
    -ClientSecret $clientSecret `
    -OrgUrl $orgUrl `
    -TenantDomain $tenantDomain `
    -StartDate $startDate `
    -EndDate $endDate `
    -FieldList "content,createdon,conversationtranscriptid,_bot_conversationtranscriptid_value,metadata" `
    | Export-Csv -Path "C:\temp\conversation-transcripts.csv" -NoTypeInformation
```

### [Get-CopilotAgentConsumption.ps1](Power-Platform/Get-CopilotAgentConsumption.ps1)

Exports agent-level Copilot Credit consumption from the documented Power Platform Licensing API. Reports each agent's resource ID, environment, billed and non-billed consumption, and available metadata. Handles continuation-token paging automatically and writes to `C:\temp\CopilotAgentConsumption.csv` by default.

#### Get-CopilotAgentConsumption.ps1 Example

```PowerShell
$token = (Get-AzAccessToken -ResourceUrl 'https://api.powerplatform.com').Token

. .\Power-Platform\Get-CopilotAgentConsumption.ps1

# Export month-to-date consumption using the MCSMessages entitlement
Get-CopilotAgentConsumption -AccessToken $token

# Export a specific date range
Get-CopilotAgentConsumption -AccessToken $token `
    -StartDate '2026-08-01' `
    -EndDate '2026-08-31' `
    -OutputPath 'C:\temp\CopilotAgentConsumption-August.csv'
```

### [Set-CopilotAgentConsumptionLimit.ps1](Power-Platform/Set-CopilotAgentConsumptionLimit.ps1)

Sets an individual Copilot Studio agent's monthly Copilot Credit limit through the documented Power Platform Licensing API. The command can notify administrators near the limit, enforce a hard stop at the limit, or explicitly disable the agent. It reads the current threshold before changing it and supports `-WhatIf`.

The access token must target `https://api.powerplatform.com`. The caller must have permission to manage Power Platform licensing allocations, such as the Power Platform Administrator role or equivalent API authorization.

#### Set-CopilotAgentConsumptionLimit.ps1 Example

```PowerShell
$token = (Get-AzAccessToken -ResourceUrl 'https://api.powerplatform.com').Token

. .\Power-Platform\Set-CopilotAgentConsumptionLimit.ps1

# Preview the change without updating the agent
Set-CopilotAgentConsumptionLimit -AccessToken $token `
    -EnvironmentId '<environment-guid>' `
    -AgentId '<agent-guid>' `
    -MonthlyLimit 25000 `
    -HardStopEnabled $true `
    -WhatIf

# Apply an 80% notification threshold and hard stop at 25,000 credits
Set-CopilotAgentConsumptionLimit -AccessToken $token `
    -EnvironmentId '<environment-guid>' `
    -AgentId '<agent-guid>' `
    -MonthlyLimit 25000 `
    -NotificationsEnabled $true `
    -NotificationThreshold 80 `
    -HardStopEnabled $true
```

### [Set-CopilotEnvironmentCreditAllocation.ps1](Power-Platform/Set-CopilotEnvironmentCreditAllocation.ps1)

Sets an environment's Copilot Credit allocation through the documented Power Platform Licensing API. It also controls **Draw from the available capacity in my tenant**. Tenant-capacity overage is disabled by default so the environment is capped at its allocation. The command supports `-WhatIf`.

If an environment group policy governs tenant-pool consumption, Power Platform rejects environment-level changes with `TenantPoolLockedByPolicy`. Update the environment group rule or remove the environment from that group before retrying.

#### Set-CopilotEnvironmentCreditAllocation.ps1 Example

```PowerShell
$token = (Get-AzAccessToken -ResourceUrl 'https://api.powerplatform.com').Token

. .\Power-Platform\Set-CopilotEnvironmentCreditAllocation.ps1

# Preview an allocation that prevents fallback to unallocated tenant capacity
Set-CopilotEnvironmentCreditAllocation -AccessToken $token `
    -EnvironmentId '<environment-guid>' `
    -CreditAllocation 5000 `
    -DrawFromTenantCapacity $false `
    -WhatIf

# Apply the allocation and cap the environment at 5,000 credits
Set-CopilotEnvironmentCreditAllocation -AccessToken $token `
    -EnvironmentId '<environment-guid>' `
    -CreditAllocation 5000
```

### [Get-CopilotAgentsViaAPI.ps1](Power-Platform/Get-CopilotAgentsViaAPI.ps1)

Retrieves Copilot agents information via Power Platform APIs.

#### Get-CopilotAgentsViaAPI.ps1 Example

```PowerShell
# Run the script

Get-CopilotAgentsViaAPI -ClientId "<your client id>" `
    -ClientSecret "<your client secret>" `
    -OrgUrl "<your org>.crm.dynamics.com" `
    -TenantDomain "<your domain>.onmicrosoft.com" `
    -FieldList "botid,componentidunique,applicationmanifestinformation,name,configuration,createdon,publishedon,_ownerid_value,_createdby_value,solutionid,modifiedon,_owninguser_value,schemaname,_modifiedby_value,_publishedby_value,authenticationmode,synchronizationstatus,ismanaged" `
    | Out-File "c:\temp\bots.txt"
```

### [Get-CopilotsAndComponentsFromAllEnvironments.ps1](Power-Platform/Get-CopilotsAndComponentsFromAllEnvironments.ps1)

Retrieves a comprehensive list of all Copilot agents and their components from all Power Platform environments.

#### Get-CopilotsAndComponentsFromAllEnvironments.ps1 Example

```PowerShell
# Run the script to get all copilots and components
.\Power-Platform\Get-CopilotsAndComponentsFromAllEnvironments.ps1 | Export-Csv -Path "C:\temp\AllCopilotsAndComponents.csv" -NoTypeInformation
```

### [Export-PowerPlatformFlowAndConnectorInventory.ps1](Power-Platform/Export-PowerPlatformFlowAndConnectorInventory.ps1)

Exports troubleshooting inventory for flows, custom connectors, and the connections referenced by flows, Power Apps, and Copilot Studio agents in one environment. The environment-specific output folder contains `flows.csv`, `custom-connectors.csv`, `connection-references.csv`, and `issues.csv`.

The reports include role assignments for flows, custom connectors, and referenced connections. Connection sharing records include assigned roles plus principal object IDs and types, including user or group assignments returned by Power Platform. Agent references appear with `ResourceType = Agent`, the agent ID/name, and the saved connection-reference binding. Repeated references from components of the same agent are deduplicated. Unbound, missing, or disconnected agent connections are recorded in `issues.csv`. These are saved references, not execution telemetry. Power App and agent sharing assignments are not collected.

Requires `Microsoft.PowerApps.Administration.PowerShell`, `Az.Accounts`, and an authenticated Power Apps administrator session. For environments with Dataverse, authenticate an administrator in the same tenant using `Connect-AzAccount`; agent queries require organization-wide Dataverse read access to agents, components, and connection references. Authentication or Dataverse query failures stop the export before CSV files are written. Agent queries use published/unpublished component states and exclude deleted components. The summary includes `AgentConnectionReferenceCount`; `ConnectionReferenceCount` includes all resource types. `-FlowName` limits only flows; Power App and agent references remain environment-wide.

#### Export-PowerPlatformFlowAndConnectorInventory.ps1 Example

```PowerShell
# Authenticate administrators and export one environment
Add-PowerAppsAccount -Endpoint prod -UseSystemBrowser $true
Connect-AzAccount -Tenant 'customer-tenant-id' -SkipContextPopulation
. .\Power-Platform\Export-PowerPlatformFlowAndConnectorInventory.ps1
Export-PowerPlatformFlowAndConnectorInventory `
    -EnvironmentName "00000000-0000-0000-0000-000000000000" `
    -OutputDirectory "C:\temp"
```

### [Export-PowerPlatformCustomAndHttpConnections.ps1](Power-Platform/Export-PowerPlatformCustomAndHttpConnections.ps1)

Exports **configured custom and HTTP connector connections** across all environments returned for the signed-in administrator. Uses `Get-AdminPowerAppEnvironment`, `Get-AdminPowerAppConnector`, and `Get-AdminPowerAppConnection` for the inventory, plus read-only Power Platform API and Dataverse REST queries to check saved connection references. Produces one CSV row per matching connection, including disconnected/error connections.

Omit `-EnvironmentName` to process all accessible environments, or pass an array of environment IDs to limit the export. Use the exact `EnvironmentName` values returned by `Get-AdminPowerAppEnvironment`, not display names. Unknown or inaccessible IDs stop the export before any connector/connection queries or CSV writes.

Custom connectors are identified from the environment's admin connector inventory. HTTP connections are identified by the `shared_http*` and `shared_webcontents*` connector families, including HTTP with Microsoft Entra ID. Available custom connectors without configured connections are not included.

Admin metadata includes environment ID/name/type; connector and connection IDs; connection display name/status/creation/modification timestamps and creator identity; and available custom-connector display name, description, ALM mode, creator/timestamps, backend service origin, and OAuth identity provider/client ID/resource/scopes. Unavailable metadata remains blank, including custom-connector-only details on HTTP rows. Creator identity is not a current ownership/sharing report.

`DefinitionReferenceStatus` reports `Referenced`, `NoReferenceFound`, or `Unknown` across cloud flows (including disabled flows), apps, and Copilot Studio agent connection-reference metadata. Solution bindings and saved canvas-app connection references are read from Dataverse; unpublished app metadata is also checked when returned by the Power Apps API. `ReferenceCheckNotes` explains incomplete checks or dynamic/unresolved bindings. A connection reference existing in a solution alone does not count as usage: it must be referenced by workload metadata. Flow/app/agent identities are not exported.

**Scope:** references are evidence of saved configuration, not execution or recent activity. `NoReferenceFound` means none were found in the metadata checked, not that deleting the connection is safe. Unreadable workload metadata or unresolved bindings produce `Unknown` unless a definite reference was found elsewhere. Only configured connections are exported: built-in HTTP steps and service-specific HTTP operations (such as SharePoint's HTTP request action) have no distinct connection record and are not included. It is not a DLP or licensing evaluation.

Requires `Microsoft.PowerApps.Administration.PowerShell` and `Az.Accounts` with **PowerShell 5.1 or later**. Authentication uses `Add-PowerAppsAccount -UseSystemBrowser $true` for Power Apps/Power Automate and an existing administrator session established with `Connect-AzAccount` for Dataverse. `Get-AzAccessToken` obtains Dataverse tokens. The Az session must be a user in the same tenant as the Power Apps session; the Dataverse organization ID is verified before querying workload records.

Use an administrator with tenant-wide environment visibility and organization-wide Dataverse read/customization privileges for solution connection references, canvas apps, and agent component dependencies. Power Platform administrator access alone does not guarantee Dataverse data access. Visibility also remains subject to the cmdlets' custom/solution-aware connector limitations. Connection-inventory or authentication errors and tenant/organization mismatches stop the export before writing. Reference-query failures emit warnings and are reflected in the CSV rather than being treated as unused connections. Empty results produce a header-only CSV; no environments also produces a warning.

To reuse a session you authenticated separately with `Add-PowerAppsAccount`, pass `-SkipLogin`. Dataverse queries always use the existing Az administrator context. If it is absent or belongs to a different tenant, the export stops with instructions to run `Connect-AzAccount`. Dataverse tokens are requested only for environments with matching connections and a Dataverse URL.

The Power Apps module can request an additional Microsoft Entra sign-in when accessing another service, such as Power Automate, for the first time in a session. Complete any such prompts to allow the export to continue.

Credentials, tokens, client secrets, and raw connection parameters are not exported. Backend service URLs are reduced to scheme/host/port to exclude credentials, paths, and query strings. Treat the CSV as administrative data.

Microsoft references: [Get-AzAccessToken](https://learn.microsoft.com/powershell/module/az.accounts/get-azaccesstoken), [Dataverse connection references](https://learn.microsoft.com/power-apps/developer/data-platform/reference/entities/connectionreference), [canvas-app metadata](https://learn.microsoft.com/power-apps/developer/data-platform/reference/entities/canvasapp), and [agent component connection-reference relationships](https://learn.microsoft.com/power-apps/developer/data-platform/webapi/reference/botcomponent_connectionreference).

#### Export-PowerPlatformCustomAndHttpConnections.ps1 Example

```PowerShell
# Install once if needed:
# Install-Module Microsoft.PowerApps.Administration.PowerShell -Scope CurrentUser
# Install-Module Az.Accounts -Scope CurrentUser
# Authenticate an administrator in the customer tenant:
Connect-AzAccount -Tenant 'customer-tenant-id' -SkipContextPopulation
. .\Power-Platform\Export-PowerPlatformCustomAndHttpConnections.ps1
Export-PowerPlatformCustomAndHttpConnections -OutputFile 'C:\temp\PowerPlatformConnectors.csv' -Verbose

# Or select specific environments:
Export-PowerPlatformCustomAndHttpConnections `
    -EnvironmentName 'environment-id-1', 'environment-id-2' `
    -OutputFile 'C:\temp\SelectedEnvironments.csv'
```

### [Get-PowerAppsAndConnections.ps1](Power-Platform/Get-PowerAppsAndConnections.ps1)

Retrieves all Power Apps and their connections within the tenant.

#### Get-PowerAppsAndConnections.ps1 Example

```PowerShell
# Run the script to get all Power Apps and their connections
.\Power-Platform\Get-PowerAppsAndConnections.ps1 | Export-Csv -Path "C:\temp\PowerAppsAndConnections.csv" -NoTypeInformation
```

### [Get-PowerPlatformEnvironmentInfo.ps1](Power-Platform/Get-PowerPlatformEnvironmentInfo.ps1)

Retrieves detailed information about all Power Platform environments.

#### Get-PowerPlatformEnvironmentInfo.ps1 Example

```PowerShell
# Run the script to get environment information
.\Power-Platform\Get-PowerPlatformEnvironmentInfo.ps1 | Export-Csv -Path "C:\temp\PowerPlatformEnvironments.csv" -NoTypeInformation
```

### [Get-PowerPlatformUsageReports.ps1](Power-Platform/Get-PowerPlatformUsageReports.ps1)

Generates usage reports for Power Platform services.

#### Get-PowerPlatformUsageReports.ps1 Example

```PowerShell
# Run the script to generate usage reports
.\Power-Platform\Get-PowerPlatformUsageReports.ps1 -ReportType "ActiveUsers" -OutputDirectory "C:\temp\UsageReports"
```

### [Get-PowerPlatTenantSettingsViaAPI.ps1](Power-Platform/Get-PowerPlatTenantSettingsViaAPI.ps1)

Retrieves tenant-level settings for Power Platform via API.

#### Get-PowerPlatTenantSettingsViaAPI.ps1 Example

```PowerShell
# Set your environment parameters
$clientId = "<your client id>"
$clientSecret = "<your client secret>"
$tenantDomain = "<your tenant domain>.onmicrosoft.com"

# Run the script
.\Power-Platform\Get-PowerPlatTenantSettingsViaAPI.ps1 -ClientId $clientId -ClientSecret $clientSecret -TenantDomain $tenantDomain
```

### [Get-CopilotUserConsumption.ps1](Power-Platform/Get-CopilotUserConsumption.ps1)

Exports user-level Copilot Credit consumption from the documented Power Platform Licensing API. Can report all users or users associated with one agent resource ID. Handles continuation-token paging automatically and writes to `C:\temp\CopilotUserConsumption.csv` by default. The API returns Microsoft Entra user IDs rather than display names.

#### Get-CopilotUserConsumption.ps1 Example

```PowerShell
$token = (Get-AzAccessToken -ResourceUrl 'https://api.powerplatform.com').Token

. .\Power-Platform\Get-CopilotUserConsumption.ps1

# Export month-to-date consumption for all users
Get-CopilotUserConsumption -AccessToken $token

# Export users associated with a specific agent
Get-CopilotUserConsumption -AccessToken $token `
    -ResourceId '75c78857-1995-f111-8075-000d3a5b6097' `
    -OutputPath 'C:\temp\CopilotUserConsumption-ByAgent.csv'
```

### [Get-UsersViaAPI.ps1](Power-Platform/Get-UsersViaAPI.ps1)

Retrieves users from a Power Platform environment via API.

#### Get-UsersViaAPI.ps1 Example

```PowerShell
# Set your environment parameters
$clientId = "<your client id>"
$clientSecret = "<your client secret>"
$orgUrl = "<your org>.crm.dynamics.com"
$tenantDomain = "<your tenant domain>.onmicrosoft.com"

# Run the script
.\Power-Platform\Get-UsersViaAPI.ps1 -ClientId $clientId -ClientSecret $clientSecret -OrgUrl $orgUrl -TenantDomain $tenantDomain
```

### [Set-CopilotAgentAccess.ps1](Power-Platform/Set-CopilotAgentAccess.ps1)

Grants, updates, or revokes Chat and Coauthor access to Copilot Studio agents from a CSV file using documented Dataverse sharing APIs. Supports users, Microsoft Entra-backed teams, and organization-wide chat access. Repeated grants are idempotent, `-WhatIf` performs a live read-only validation, and results are written to `C:\temp\CopilotAgentAccessResults.csv` by default.

Microsoft doesn't currently expose a supported public assignment API for the Copilot Studio Analytics Viewer or Evaluation Viewer roles. Rows requesting either role are reported as `Unsupported` without changing access. Coauthors must already have the Environment Maker security role in the target environment.

#### Set-CopilotAgentAccess.ps1 Example

```PowerShell
# Create a working CSV from the template
Copy-Item .\Power-Platform\copilot-agent-access.example.csv C:\temp\CopilotAgentAccess.csv

. .\Power-Platform\Set-CopilotAgentAccess.ps1

# Validate every row without changing access
Set-CopilotAgentAccess -CsvPath C:\temp\CopilotAgentAccess.csv -WhatIf

# Apply the supported access changes using the current Az context
Set-CopilotAgentAccess -CsvPath C:\temp\CopilotAgentAccess.csv
```

CSV columns are `EnvironmentUrl`, `AgentId`, `PrincipalType`, `Principal`, `AccessRole`, and `Action`. Use `User`, `Team`, or `Organization` for `PrincipalType`; `Chat` or `Coauthor` for supported roles; and `Grant` or `Revoke` for the action. A team principal is its Microsoft Entra security group object ID.

### [Set-NewPowerAppOwner.ps1](Power-Platform/Set-NewPowerAppOwner.ps1)

Changes the owner of a Power App in a Power Platform environment. Automatically installs required Power Apps administration modules if not present.

#### Set-NewPowerAppOwner.ps1 Example

```PowerShell
.\Power-Platform\Set-NewPowerAppOwner.ps1 -AppName "cd304785-1a9b-44c3-91a8-c4174b59d835" `
    -EnvironmentName "de6b35af-dd3f-e14d-80ff-7a702c009100" `
    -AppOwner "7eda74de-bd8b-ef11-ac21-000d3a5a9ee8"
```

## SharePoint

### [Inventory-SPFarm.ps1](SharePoint/Inventory-SPFarm.ps1)

Creates an inventory of SharePoint on-premises farm components and configuration.

#### Inventory-SPFarm.ps1 Example

```PowerShell
# Set your SharePoint farm parameters
Inventory-SPFarm `
    -LogFilePrefix "Test_" `
    -DestinationFolder "d:\temp" `
    -InventoryFarmSolutions `
    -InventoryFarmFeatures `
    -InventoryWebTemplates `
    -InventoryTimerJobs `
    -InventoryWebApplications `
    -InventorySiteCollections `
    -InventorySiteCollectionAdmins `
    -InventorySiteCollectionFeatures `
    -InventoryWebPermissions `
    -InventoryWebs `
    -InventorySiteContentTypes `
    -InventoryWebFeatures `
    -InventoryLists `
    -InventoryWebWorkflowAssociations `
    -InventoryListContentTypes `
    -InventoryListWorkflowAssociations `
    -InventoryContentTypeWorkflowAssociations `
    -InventoryContentDatabases `
    -InventoryListFields `
    -InventoryListViews `
    -InventoryWebParts

```

## Snowflake

### [snowflake_oauth_lab_setup.ipynb](Snowflake/snowflake_oauth_lab_setup.ipynb)

A Jupyter Notebook lab for configuring Snowflake OAuth with Azure/Entra ID. It automates most of the setup work, including app registration creation or reuse, app role assignment, token generation, Snowflake SQL generation, and optional direct execution when admin credentials are provided.

#### snowflake_oauth_lab_setup.ipynb Example

Open the notebook in VS Code and run the cells sequentially. Sign in first with `az login`, and optionally populate `.env` with `SNOWFLAKE_ACCOUNT`, `SNOWFLAKE_ADMIN_USER`, and `SNOWFLAKE_ADMIN_PASSWORD` if you want the generated SQL to be applied directly in Snowflake.

## SQL

### [TableSchemaToJSON.sql](SQL/TableSchemaToJSON.sql)

SQL query that converts a table schema to JSON format, useful for documentation and schema analysis. Can be used in agent instructions to tell the agent how the tables are structured.

## SharePoint-Online

### [Grant-SharePointSelectedSitePermission.ps1](SharePoint-Online/Grant-SharePointSelectedSitePermission.ps1)

Grants `Sites.Selected` permission for a specific SharePoint site to an Entra app using Microsoft Graph. The script resolves site ID from URL and creates the site permission grant.

#### Grant-SharePointSelectedSitePermission.ps1 Example

```PowerShell
# Uses .env defaults when available
pwsh -NoProfile -File .\SharePoint-Online\Grant-SharePointSelectedSitePermission.ps1 -ResetAuthContext

# Explicit values
.\SharePoint-Online\Grant-SharePointSelectedSitePermission.ps1 `
    -SiteUrl "https://contoso.sharepoint.com/sites/Leadership" `
    -TargetAppId "00000000-0000-0000-0000-000000000000" `
    -TargetAppDisplayName "SPO Transcript Reader" `
    -Role read
```

### [Get-TeamsChannelRecordingFromSharePointPath.ps1](SharePoint-Online/Get-TeamsChannelRecordingFromSharePointPath.ps1)

Downloads transcript `.vtt` files for a Teams channel recording stored in SharePoint from the recording URL.

Auth modes:

- `Interactive`: delegated sign-in
- `Certificate`: app-only via certificate (supports thumbprint and pfx)
- `ClientSecret`: app-only via client secret
- `Auto`: prefers certificate, then client secret, then interactive

#### Get-TeamsChannelRecordingFromSharePointPath.ps1 Example

```PowerShell
# Certificate-based Sites.Selected app-only auth
.\SharePoint-Online\Get-TeamsChannelRecordingFromSharePointPath.ps1 `
    -RecordingUrl "https://contoso.sharepoint.com/sites/Leadership/Shared%20Documents/General/Recordings/MyMeeting-Meeting Recording.mp4" `
    -AuthMode Certificate `
    -OutputFolder ".\SharePoint-Online\_test-output" `
    -PassThru

# Interactive delegated auth
.\SharePoint-Online\Get-TeamsChannelRecordingFromSharePointPath.ps1 `
    -RecordingUrl "https://contoso.sharepoint.com/sites/Leadership/Shared%20Documents/General/Recordings/MyMeeting-Meeting Recording.mp4" `
    -AuthMode Interactive `
    -OutputFolder ".\SharePoint-Online\_test-output" `
    -PassThru
```

### [Add-OwnersToSharePointSite.ps1](SharePoint-Online/Add-OwnersToSharePointSite.ps1)

Adds users as owners to a SharePoint site using certificate-based authentication.

#### Add-OwnersToSharePointSite.ps1 Example

```PowerShell
# Set your parameters
$siteUrl = "https://contoso.sharepoint.com/sites/yoursite"
$ownerEmails = @("user1@contoso.com", "user2@contoso.com")
$clientId = "your-app-registration-id"
$tenant = "contoso.onmicrosoft.com"
$certificatePath = "C:\path\to\certificate.pfx"

# Run the function
Add-OwnersToSharePointSite -SiteUrl $siteUrl `
    -OwnerEmails $ownerEmails `
    -ClientId $clientId `
    -Tenant $tenant `
    -CertificatePath $certificatePath
```

### [ConvertTo-SharePointDriveId.ps1](SharePoint-Online/ConvertTo-SharePointDriveId.ps1)

Converts SharePoint Site ID, Web ID, and List ID GUIDs into the base64-encoded Drive ID format used by the Microsoft Graph API. Useful for constructing Graph API calls that reference SharePoint document libraries.

#### ConvertTo-SharePointDriveId.ps1 Example

```PowerShell
# Convert GUIDs to a Graph API Drive ID
ConvertTo-SharePointDriveId `
    -siteId "xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx" `
    -webId  "yyyyyyyy-yyyy-yyyy-yyyy-yyyyyyyyyyyy" `
    -listId "zzzzzzzz-zzzz-zzzz-zzzz-zzzzzzzzzzzz"
```

### [Get-SharePointDriveId.ps1](SharePoint-Online/Get-SharePointDriveId.ps1)

Returns the Microsoft Graph Drive ID for one or all document libraries in a SharePoint site. Useful when you need the drive identifier for Graph API calls or automation.

#### Get-SharePointDriveId.ps1 Example

```PowerShell
# Get all document library Drive IDs for a SharePoint site
.\SharePoint-Online\Get-SharePointDriveId.ps1 -SharePointUrl "https://contoso.sharepoint.com/sites/MySite"

# Get the Drive ID for a specific library
.\SharePoint-Online\Get-SharePointDriveId.ps1 -SharePointUrl "https://contoso.sharepoint.com/sites/MySite" `
    -LibraryName "Documents"
```

### [Get-SPOEmbeddedInventory.ps1](SharePoint-Online/Get-SPOEmbeddedInventory.ps1)

Inventories SharePoint Embedded containers across the tenant, including storage, owners, status, and owning application metadata. Supports optional CSV export for reporting.

#### Get-SPOEmbeddedInventory.ps1 Example

```PowerShell
# Review all SharePoint Embedded containers in the tenant
Get-SPOEmbeddedInventory -SPOAdminUrl "https://contoso-admin.sharepoint.com"

# Export the inventory to CSV
Get-SPOEmbeddedInventory -SPOAdminUrl "https://contoso-admin.sharepoint.com" `
    -OutputPath "C:\temp\spe-inventory.csv"
```

### [Get-CopilotAgentReport.ps1](SharePoint-Online/Get-CopilotAgentReport.ps1)

Generates reports on Copilot agent usage and activities in SharePoint Online.

#### Get-CopilotAgentReport.ps1 Example

```PowerShell
$spoAdminUrl="https://<your tenant>-admin.sharepoint.com"

.\SharePoint-Online\Get-CopilotAgentReport.ps1

```

### [Get-GraphDeltaQueryResults.ps1](SharePoint-Online/Get-GraphDeltaQueryResults.ps1)

Retrieves Microsoft Graph delta query results for tracking changes in SharePoint Online.

#### Get-GraphDeltaQueryResults.ps1 Example

```PowerShell
# Run the script to get delta query results
.\SharePoint-Online\Get-GraphDeltaQueryResults.ps1
```

### [Get-SharePointAgentCreationAuditLogItems.ps1](SharePoint-Online/Get-SharePointAgentCreationAuditLogItems.ps1)

Queries Graph for `sharePointFileOperation` records with operation `FileUploaded`,
then returns records whose JSON audit payload matches `.agent`. Dot-source the
script, then call its matching function and capture the returned objects.
Dates default to the last seven days.

#### Get-SharePointAgentCreationAuditLogItems.ps1 Example

```PowerShell
# Set your parameters
$upn = "admin@yourdomain.com"
$startDate = "2025-06-01"
$endDate = "2025-06-24"

# Load the function, then capture its results
. .\SharePoint-Online\Get-SharePointAgentCreationAuditLogItems.ps1
$copilotAgentCreationAuditLogItems = @(Get-SharePointAgentCreationAuditLogItems `
    -StartDate $startDate -EndDate $endDate -UserPrincipalName $upn)
```

### [Get-SharePointAgentInteractionAuditLogItems.ps1](SharePoint-Online/Get-SharePointAgentInteractionAuditLogItems.ps1)

Queries Graph for `sharePointFileOperation` records with operations `FileAccessed`
and `FileAccessedExtended`, then retains records whose JSON audit payload matches
`.agent`. Dot-source the script, then call its matching function and capture the
returned objects. Dates default to the last seven days.

#### Get-SharePointAgentInteractionAuditLogItems.ps1 Example

```PowerShell
# Set your parameters
$upn = "admin@yourdomain.com"
$startDate = "2025-06-01"
$endDate = "2025-06-24"

# Load the function, then capture its results
. .\SharePoint-Online\Get-SharePointAgentInteractionAuditLogItems.ps1
$copilotAgentInteractionAuditLogItems = @(Get-SharePointAgentInteractionAuditLogItems `
    -StartDate $startDate -EndDate $endDate -UserPrincipalName $upn)
```

### [Get-SharePointFileProperties.ps1](SharePoint-Online/Get-SharePointFileProperties.ps1)

Gets metadata properties of a file in a SharePoint document library using PnP PowerShell.

#### Get-SharePointFileProperties.ps1 Example

```PowerShell
# Get file properties
.\SharePoint-Online\Get-SharePointFileProperties.ps1 -SiteUrl "https://contoso.sharepoint.com/sites/team" `
    -LibraryUrl "/sites/team/Shared Documents" `
    -FileName "Document.docx"
```

### [New-DemoProjectHubSites.ps1](SharePoint-Online/New-DemoProjectHubSites.ps1)

Creates a complete demo environment with hub sites, regional sites, and project sites with proper associations.

#### New-DemoProjectHubSites.ps1 Example

```PowerShell
# Run the script to create demo project hub structure
.\SharePoint-Online\New-DemoProjectHubSites.ps1
```

### [New-DemoProjectPlanDocs.ps1](SharePoint-Online/New-DemoProjectPlanDocs.ps1)

Creates demo project plan documents with random team assignments and tasks.

#### New-DemoProjectPlanDocs.ps1 Example

```PowerShell
# Requires ImportExcel and PSWriteWord modules
# Run the script to generate project plan documents
.\SharePoint-Online\New-DemoProjectPlanDocs.ps1
```

### [New-HubSites.ps1](SharePoint-Online/New-HubSites.ps1)

Creates SharePoint Online Hub Sites using PnP.PowerShell, with optional parent hub site association.

#### New-HubSites.ps1 Example

```PowerShell
# Create hub sites
$siteUrls = @("https://contoso.sharepoint.com/sites/Hub1", "https://contoso.sharepoint.com/sites/Hub2")
$parentHubSiteId = "xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx"

# Run the script
.\SharePoint-Online\New-HubSites.ps1 -SiteUrls $siteUrls -ParentHubSiteId $parentHubSiteId
```

### [New-OneDriveSites.ps1](SharePoint-Online/New-OneDriveSites.ps1)

Creates new OneDrive sites for users in SharePoint Online.

#### New-OneDriveSites.ps1 Example

```PowerShell
# Set your parameters
$usernames = @("user1@domain.com", "user2@domain.com", "user3@domain.com")
$batchSize = 200
$tenantName = "yourtenant"

# Run the script function
New-OneDriveSites -usernames $usernames -batchsize $batchSize -tenantname $tenantName
```

### [Set-SPOOrgAssetLibrary.ps1](SharePoint-Online/Set-SPOOrgAssetLibrary.ps1)

Configures SharePoint Online organizational asset libraries for Office templates and images.

#### Set-SPOOrgAssetLibrary.ps1 Example

```PowerShell
# Update the tenant variable with your tenant name
$tenant = "contoso"

# Run the script to configure organizational asset libraries
.\SharePoint-Online\Set-SPOOrgAssetLibrary.ps1
```

### [Upload-Documents.ps1](SharePoint-Online/Upload-Documents.ps1)

Uploads documents to specified SharePoint sites and libraries using an input array.

#### Upload-Documents.ps1 Example

```PowerShell
# Define documents to upload
$documents = @(
    @{
        FilePath = "C:\temp\ProjectA Plan.docx"
        SiteUrl = "https://contoso.sharepoint.com/sites/ProjectA"
        Library = "Shared Documents"
    },
    @{
        FilePath = "C:\temp\ProjectB Plan.docx"
        SiteUrl = "https://contoso.sharepoint.com/sites/ProjectB"
        Library = "Shared Documents"
    }
)

# Run the script
.\SharePoint-Online\Upload-Documents.ps1
```

## Teams

### [Get-AllTeamsMeetingPolicies.ps1](Teams/Get-AllTeamsMeetingPolicies.ps1)

Retrieves all Teams meeting policies and their configuration settings.

#### Get-AllTeamsMeetingPolicies.ps1 Example

```PowerShell
# Run the script to get all Teams meeting policies
.\Teams\Get-AllTeamsMeetingPolicies.ps1
```

### [Get-AllTeamsViaGraph.ps1](Teams/Get-AllTeamsViaGraph.ps1)

Retrieves all Microsoft Teams using Microsoft Graph API.

#### Get-AllTeamsViaGraph.ps1 Example

```PowerShell
# Set your Graph API parameters
$clientId = "your-app-registration-id"
$tenantId = "your-tenant-id"
$cert = Get-ChildItem -Path "Cert:\CurrentUser\My" | Where-Object {$_.Subject -like "*YourCertName*"}

# Run the script
.\Teams\Get-AllTeamsViaGraph.ps1
```

### [Get-ChannelMessages.ps1](Teams/Get-ChannelMessages.ps1)

Retrieves messages from specified Teams channels.

#### Get-ChannelMessages.ps1 Example

```PowerShell
# Run the script
.\Teams\Get-ChannelMessages.ps1
```

### [Get-TeamsAndMembers.ps1](Teams/Get-TeamsAndMembers.ps1)

Gets Teams and their membership information.

#### Get-TeamsAndMembers.ps1 Example

```PowerShell
# Run the script
.\Teams\Get-TeamsAndMembers.ps1
```

### [Get-UserTeams.ps1](Teams/Get-UserTeams.ps1)

Retrieves all Teams that a specific user is a member of.

#### Get-UserTeams.ps1 Example

```PowerShell
# Set the user parameters
$userId = "user@yourdomain.com"
$tenantId = "your-tenant-id"

# Run the script
.\Teams\Get-UserTeams.ps1
```

### [New-Channels.ps1](Teams/New-Channels.ps1)

Creates new channels in a specified Microsoft Team.

#### New-Channels.ps1 Example

```PowerShell
# Set your parameters
$teamId = "<your team id>"
$channelNames = @("General Discussion", "Project Updates", "Resources")

# Run the script
.\Teams\New-Channels.ps1 -TeamId $teamId -ChannelNames $channelNames
```

### [New-Teams.ps1](Teams/New-Teams.ps1)

Creates new Microsoft Teams with specified names and optional owners/members.

#### New-Teams.ps1 Example

```PowerShell
# Set your parameters
$teamNames = @("Project Alpha", "Project Beta", "Project Gamma")
$owner = "admin@yourdomain.com"
$members = @("user1@yourdomain.com", "user2@yourdomain.com")

# Run the script
.\Teams\New-Teams.ps1 -TeamNames $teamNames -Owner $owner -Members $members
```

### [Set-ChannelModerationSettings.ps1](Teams/Set-ChannelModerationSettings.ps1)

Configures moderation settings for Teams channels.

#### Set-ChannelModerationSettings.ps1 Example

```PowerShell
# Set your channel parameters
$clientId="<your client id>"
$teamId = "<your team id>"
$channelId = "<your-channel-id>"
$tenantDomain = "yourdomain.onmicrosoft.com"
$moderationSettings = @{
    "moderationSettings"= @{
        "userNewMessageRestriction"= "moderators"
        "replyRestriction" = "authorAndModerators"
        "allowNewMessageFromBots" = "false"
        "allowNewMessageFromConnectors"= "false"
    }
}

# Run the script
.\Teams\Set-ChannelModerationSettings.ps1
```

### [Set-TeamsAppAvailability.ps1](Teams/Set-TeamsAppAvailability.ps1)

Blocks a Teams app, making it unavailable to all users by modifying the app permission policy.

#### Set-TeamsAppAvailability.ps1 Example

```PowerShell
# Block a Teams app using its App ID
.\Teams\Set-TeamsAppAvailability.ps1 -AppId "12345678-1234-1234-1234-123456789012"

# Block app with a custom policy name
.\Teams\Set-TeamsAppAvailability.ps1 -AppId "12345678-1234-1234-1234-123456789012" `
    -PolicyName "CustomPolicy"
```

## Viva

### [Enable-VivaFeatures.ps1](Viva/Enable-VivaFeatures.ps1)

Enables Microsoft Viva services for a tenant, including Viva Topics, Connections, Learning, and Insights, and configures the SharePoint home site used for Viva Connections.

#### Enable-VivaFeatures.ps1 Example

```PowerShell
# Enable Viva services for the tenant
.\Viva\Enable-VivaFeatures.ps1 -AdminUrl "https://contoso-admin.sharepoint.com" `
    -HomeSiteUrl "https://contoso.sharepoint.com/sites/Home" `
    -UserScope "All"
```

## Salesforce

### [salesforce_synthetic_data_generator.ipynb](Salesforce/salesforce_synthetic_data_generator.ipynb)

A Jupyter Notebook that dynamically generates realistic synthetic Salesforce **Account**, **Opportunity**, and **Case** records for testing, development, and demo purposes, then inserts them directly into Salesforce via the REST API. Records are relationally linked — Opportunities and Cases reference valid Account IDs returned from the Account inserts. Supports both **Username/Password** and **OAuth 2.0 Client Credentials** authentication. Data can also be exported locally as CSV, JSON, or a multi-sheet Excel workbook without inserting into Salesforce.

#### salesforce_synthetic_data_generator.ipynb Example

Open the notebook in VS Code. Ensure your `.env` file contains the Salesforce credentials for your chosen auth method:

**Option A — Username/Password:**
- `SF_AUTH_METHOD=password`
- `SF_USERNAME`, `SF_PASSWORD`, `SF_SECURITY_TOKEN`
- `SF_DOMAIN` — `login` for production, `test` for sandbox

**Option B — Client Credentials (recommended):**
- `SF_AUTH_METHOD=client_credentials`
- `SF_CLIENT_ID`, `SF_CLIENT_SECRET`
- `SF_MY_DOMAIN` — your org's My Domain hostname (Setup → My Domain)

Run cells sequentially. Section 8 inserts records into Salesforce; Section 9 exports data locally without inserting.
