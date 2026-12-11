#Requires -Version 5.1
<#
.SYNOPSIS
    Sets up one certificate-only service principal that can run both the Microsoft Zero Trust Assessment (ZTA)
    and Azure Resource Inventory (ARI).

.DESCRIPTION
    Run this script on the Windows machine, and as the Windows account, that will run the assessments.
    You can start it from Windows PowerShell 5.1, which is built into Windows. It will:

      0. Check for PowerShell 7.7.1 or later. If it isn't installed, offer to install it, then
         carry on in PowerShell 7 with the same settings.
      1. Install ZeroTrustAssessment and AzureResourceInventory for the current user, and save the exact
         dependency versions ZTA pins into ZTA's own module folder. It also installs the Visual C++
         Redistributable that ZTA's database needs, if it's missing.
      2. Ask a few questions (tenant, Azure scope, SharePoint, owners). Press Enter to accept the defaults.
      3. Sign you in as an administrator and show you exactly what it will set up before changing anything.
      4. Create a self-signed certificate in your user certificate store. The private key is not exportable.
      5. Create a single-tenant app registration and service principal with certificate authentication only.
      6. Grant the API permissions, Entra roles and Azure roles that ZTA and ARI need.
      7. Check the result, test a sign-in with the certificate, and write two ready-to-run scripts:
         Start-ZTA.ps1 and Start-ARI.ps1.

    It is safe to run again. A second run fixes anything missing and only adds what is needed. When the
    certificate has less than 30 days left, a run creates a new one and keeps the old one until it expires.

    No client secrets are created, and any secrets found on the app are removed.

    Run it with -Remove when you're finished, to delete the service principal, its roles and its certificate.

.PARAMETER TenantId
    Your Entra tenant ID (a GUID). If you leave it out, the script asks for it.

.PARAMETER AzureScope
    Where the Azure read-only roles are assigned. The default, 'all', covers every subscription: the roles go on
    the tenant root management group, so subscriptions created later are covered too. If you can't assign roles
    there, they go on each subscription you can see instead. 'root' asks for the tenant root management group
    only. You can also give subscription IDs or full management group IDs. If you leave it out, the script asks.

.PARAMETER IncludeSharePoint
    Also set up the ZTA SharePoint checks. This grants Sites.FullControl.All and makes the private key exportable,
    because ZTA needs both for SharePoint. Leave it off unless you need those checks.

.PARAMETER Owner
    User principal names of the people who should own the app. ZTA flags privileged apps with fewer than two
    owners. When you give owners, anyone else is removed as an owner.

.PARAMETER DisplayName
    Name of the app registration. Default: Assessment Service Principal.

.PARAMETER CertificateValidityMonths
    How long a new certificate is valid for, from 1 to 12 months. Default: 6.

.PARAMETER OutputPath
    Folder for connection-info.json, Start-ZTA.ps1 and Start-ARI.ps1. Default: an 'output' folder next to this script.

.PARAMETER SkipModuleInstall
    Don't install or check modules, ZTA's pinned dependencies or the Visual C++ Redistributable.

.PARAMETER UseDeviceCode
    Sign in with a device code instead of a browser window.

.PARAMETER Force
    Don't ask any questions and don't ask for confirmation. Needs -TenantId.

.PARAMETER Remove
    Remove everything this script set up and installed, instead of setting it up. In the tenant: the app's Azure
    and Entra role assignments, and the app registration with its service principal. On this machine: the app's
    certificates with their private keys, any saved Azure sign-ins for the app, the generated connection-info.json
    and Start scripts, and everything listed in install-record.json, which setup writes as it installs: module
    versions, ZTA's module folder, the Visual C++ Redistributable and PowerShell 7, each only if setup installed
    it. Reports are never touched. The script shows what it found and asks before it deletes anything.
    Run it from Windows PowerShell (powershell.exe) so PowerShell 7 can be removed too. From PowerShell 7,
    everything else is removed and the script says how to finish.

.EXAMPLE
    .\Install-Assessment.ps1

    The easiest way to run it. The script asks for the tenant ID, whether to include SharePoint, the Azure
    scope and the owners, then shows the plan and waits for you to confirm. Press Enter at any question to
    accept the default.

.EXAMPLE
    .\Install-Assessment.ps1 -TenantId 00000000-0000-0000-0000-000000000000 -AzureScope all -Owner alice@contoso.com, bob@contoso.com

    Gives the answers up front, so the script only asks about SharePoint and then shows the plan for you to confirm.

      -TenantId     The tenant to set up. Replace the zeros with your own tenant ID.
      -AzureScope   'all' covers every subscription. The Azure read-only roles go on the tenant root management
                    group, or on each subscription you can see if you can't assign roles there.
      -Owner        The two admin accounts that will own the app. Separate them with a comma. Any other
                    owners are removed.

    SharePoint is left out because -IncludeSharePoint isn't given.

.EXAMPLE
    .\Install-Assessment.ps1 -TenantId 00000000-0000-0000-0000-000000000000 -AzureScope 11111111-1111-1111-1111-111111111111, 22222222-2222-2222-2222-222222222222

    Limits the Azure roles to two subscriptions instead of the whole tenant. Use this if you can't assign roles
    at the tenant root, or only want those subscriptions assessed.

.EXAMPLE
    .\Install-Assessment.ps1 -Remove

    Removes the service principal, its roles, its certificate and everything setup installed when the engagement
    is over. Run it from Windows PowerShell. It asks for the tenant ID, shows everything it will delete, and waits
    for you to confirm. Reports are left in place.

.INPUTS
    None. The script doesn't take pipeline input.

.OUTPUTS
    None to the pipeline. Progress goes to the information stream and problems to the warning stream.
    The script writes these files to -OutputPath:
      connection-info.json   Tenant ID, client ID, object IDs and the certificate thumbprint. No secrets.
      Start-ZTA.ps1          Signs in as the app and runs the Zero Trust Assessment.
      Start-ARI.ps1          Signs in as the app and runs Azure Resource Inventory.
      install-record.json    What setup installed on this machine, so -Remove can uninstall exactly that.
    Each time the Start scripts run, they save the report to a new dated folder under -OutputPath\Reports, and
    an AES-256 encrypted zip of that folder next to it. They show the zip's password once and don't save it.
    It exits with code 1 if a step fails, and 10 if -Remove stopped without removing anything.

.NOTES
    Version     1.1.0
    Author      Toby G
    Project     https://github.com/noodlemctwoodle/assessment-launcher

    Release notes
      1.0.0  First release. Sets up one certificate-only service principal for ZTA and ARI, installs the
             modules and the versions ZTA pins, writes Start-ZTA.ps1 and Start-ARI.ps1, and removes
             everything it created and installed with -Remove.

    The script reads its version from the Version line above, shows it when it starts, and saves it in
    connection-info.json, install-record.json and the Start scripts.

    Requirements
      - Windows with Windows PowerShell 5.1 or later to start the script. The script installs PowerShell 7.7.1
        or later if it's missing, which needs administrator approval on this machine.
      - An Entra account with Privileged Role Administrator or Global Administrator.
      - An Azure account with Owner, User Access Administrator or Role Based Access Control Administrator at
        the chosen scope.

    Where the permissions come from
      The ZeroTrustAssessment and AzureResourceInventory documentation (November 2026). The Graph permission
      list is read from the installed ZeroTrustAssessment module when possible, so it follows ZTA updates.

    Security
      The certificate's private key stays in the current Windows user's store and can't be exported unless
      SharePoint is included. Anyone who can sign in as that Windows account can use the app, so treat the
      account and the machine as privileged.

.LINK
    https://github.com/noodlemctwoodle/assessment-launcher

.LINK
    https://github.com/microsoft/zerotrustassessment

.LINK
    https://github.com/microsoft/ARI
#>
[CmdletBinding()]
param(
    [ValidatePattern('^[0-9a-fA-F]{8}-([0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}$')]
    [string] $TenantId,

    [string[]] $AzureScope,

    [switch] $IncludeSharePoint,

    [string[]] $Owner,

    [ValidateLength(3, 90)]
    [ValidatePattern('^[A-Za-z0-9 ._-]+$')]
    [string] $DisplayName = 'Assessment Service Principal',

    [ValidateRange(1, 12)]
    [int] $CertificateValidityMonths = 6,

    [string] $OutputPath,

    [switch] $SkipModuleInstall,

    [switch] $UseDeviceCode,

    [switch] $Force,

    [switch] $Remove,

    <# Internal: marks the PowerShell 7 process that does the tenant part of -Remove. Not for use by hand. #>
    [Parameter(DontShow)]
    [switch] $Child
)

<#
    Strict mode catches typos in variable names, and 'Stop' turns every error into one the catch block
    at the bottom can report. Progress bars are hidden because module installs make them very noisy.
#>
Set-StrictMode -Version 3.0
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

<#
    The default output folder is set here rather than in the param block, because Windows PowerShell 5.1 leaves
    $PSScriptRoot empty while it works out parameter defaults.
#>
if (-not $OutputPath) { $OutputPath = Join-Path -Path $PSScriptRoot -ChildPath 'output' }

<# The version is read from the Version line in the help's NOTES, so it's only ever set in one place. #>
$script:ScriptVersion = 'unknown'
$versionLine = Select-String -LiteralPath $PSCommandPath -Pattern '^\s+Version\s+(\d+(\.\d+){1,3})\s*$' -List -ErrorAction SilentlyContinue
if ($versionLine) { $script:ScriptVersion = $versionLine.Matches[0].Groups[1].Value }
<# Show progress messages unless the caller chose otherwise with -InformationAction. #>
if (-not $PSBoundParameters.ContainsKey('InformationAction')) { $InformationPreference = 'Continue' }

#region Settings ------------------------------------------------------------------------------------------------

<# Tag written to the app so the script never touches an app it didn't create. #>
$script:Marker = 'AssessmentSetup'

<#
    The two tools, installed for the current user. ARI brings its own Az dependencies. The Graph and Az modules
    this script uses come from ZTA's pinned set in ZTA's own module folder, so no newer copy is installed that
    could clash with them.
#>
$script:RequiredModules = @(
    'ZeroTrustAssessment'
    'AzureResourceInventory'
)

<#
    ZTA's own module folder. ZTA puts it first in the module search path whenever it loads, so the versions saved
    here are the ones ZTA and its background tasks use. Windows PowerShell sessions started by ZTA search it too.
#>
$script:ZtModuleCache = if ($env:APPDATA) { Join-Path -Path $env:APPDATA -ChildPath 'ZeroTrustAssessment\Modules' } else { $null }

<# Used only if the installed ZeroTrustAssessment module can't be queried. Matches Get-ZtGraphScope (Nov 2026). #>
$script:FallbackGraphPermissions = @(
    'Application.Read.All', 'AttackSimulation.Read.All', 'AuditLog.Read.All', 'CopilotPackages.Read.All',
    'CrossTenantInformation.ReadBasic.All', 'CustomSecAttributeAssignment.Read.All', 'DeviceManagementApps.Read.All',
    'DeviceManagementConfiguration.Read.All', 'DeviceManagementManagedDevices.Read.All', 'DeviceManagementRBAC.Read.All',
    'DeviceManagementServiceConfig.Read.All', 'Directory.Read.All', 'DirectoryRecommendations.Read.All',
    'EntitlementManagement.Read.All', 'IdentityRiskEvent.Read.All', 'IdentityRiskyServicePrincipal.Read.All',
    'IdentityRiskyUser.Read.All', 'LifecycleWorkflows-Workflow.Read.All', 'NetworkAccess.Read.All', 'Policy.Read.All',
    'Policy.Read.ConditionalAccess', 'Policy.Read.PermissionGrant', 'PrivilegedAccess.Read.AzureAD',
    'PrivilegedAssignmentSchedule.Read.AzureADGroup', 'PrivilegedEligibilitySchedule.Read.AzureADGroup',
    'Reports.Read.All', 'RoleManagement.Read.All', 'SecurityAlert.Read.All', 'SecurityEvents.Read.All',
    'SecurityIdentitiesHealth.Read.All', 'SecurityIdentitiesSensors.Read.All', 'SecurityIncident.Read.All',
    'ThreatHunting.Read.All', 'UserAuthenticationMethod.Read.All'
)

<#
    Application permissions outside Microsoft Graph. The ResourceAppId values are Microsoft's fixed first-party
    app IDs and are the same in every tenant. The permission IDs are looked up by name at run time.
#>
$script:OtherApiPermissions = @(
    @{ Service = 'ExchangeOnline'; ResourceAppId = '00000002-0000-0ff1-ce00-000000000000'; Name = 'Office 365 Exchange Online'; Permissions = @('Exchange.ManageAsApp') }
    @{ Service = 'SecurityCompliance'; ResourceAppId = '00000007-0000-0ff1-ce00-000000000000'; Name = 'Microsoft Exchange Online Protection'; Permissions = @('Exchange.ManageAsApp') }
    @{ Service = 'AipService'; ResourceAppId = '00000012-0000-0000-c000-000000000000'; Name = 'Azure Rights Management Services'; Permissions = @('Application.Read.All') }
    @{ Service = 'SharePointOnline'; ResourceAppId = '00000003-0000-0ff1-ce00-000000000000'; Name = 'Office 365 SharePoint Online'; Permissions = @('Sites.FullControl.All') }
)

<#
    Entra roles for Exchange Online and Security & Compliance PowerShell, which take their permissions from the
    directory roles in the app's token. Both are read-only. The template IDs are checked by name before use.
#>
$script:DirectoryRoles = @(
    @{ Name = 'Global Reader'; TemplateId = 'f2ef992c-3afb-46b9-b7cf-a126ee74c451' }
    @{ Name = 'Security Reader'; TemplateId = '5d6b6bb7-de71-4623-b4af-96380a352509' }
)

<# Azure RBAC roles, all read-only. The role definition IDs are checked by name before use. #>
$script:AzureRoles = @(
    @{ Name = 'Reader'; Id = 'acdd72a7-3385-48ef-bd42-f606fba81ae7' }   <# ZTA and ARI #>
    @{ Name = 'Security Reader'; Id = '39bc4728-0917-49c7-9d2c-d95423bc2eb4' }   <# ARI -SecurityCenter #>
    @{ Name = 'Cost Management Reader'; Id = '72fafb9e-0641-4937-9268-a91bfd8191a3' }   <# ARI cost data #>
)

<#
    Delegated scopes for the admin running this script: create the app, grant its permissions, assign its Entra
    roles, and look up owner accounts. The token stays in this PowerShell process only.
#>
$script:AdminGraphScopes = @(
    'Application.ReadWrite.All'
    'AppRoleAssignment.ReadWrite.All'
    'RoleManagement.ReadWrite.Directory'
    'User.Read.All'
)

<#
    PowerShell 7.7.1 or later is the minimum for setup, ZTA, ARI and the encrypted report zips. The script starts
    on any PowerShell from 5.1 and moves itself to 7.7.1 or later before doing any work.
#>
$script:MinimumPowerShell = [version] '7.7.1'

<# Exchange Online app-only sign-in doesn't support CNG keys, so the key must come from this CSP provider. #>
$script:CspProvider = 'Microsoft Enhanced RSA and AES Cryptographic Provider'

#endregion

#region Output and prompts --------------------------------------------------------------------------------------

function Write-Line {
    <#
    .SYNOPSIS
        Writes one line of progress text to the information stream.
    .DESCRIPTION
        All console output goes through this function so it lands on the information stream (6), not the host.
        Callers can then silence or capture it with -InformationAction or 6>. Colour comes from $PSStyle, so it
        follows the session's colour settings, for example the NO_COLOR environment variable.
    .PARAMETER Text
        The text to write. Leave it out to write a blank line.
    .PARAMETER Colour
        A $PSStyle.Foreground colour name, for example Cyan, Green or Red. Leave it out for the default colour.
    #>
    param([string] $Text = '', [string] $Colour = '')
    <# $PSStyle only exists in PowerShell 7.2 and later. Under Windows PowerShell the text is written without colour. #>
    $message = $Text
    if ($Colour -and (Test-Path -Path 'Variable:PSStyle')) { $message = '{0}{1}{2}' -f $PSStyle.Foreground.$Colour, $Text, $PSStyle.Reset }
    Write-Information -MessageData $message
}

function Write-Step {
    <#
    .SYNOPSIS
        Writes a section heading, for example "==> Signing in", with a blank line above it.
    .PARAMETER Text
        The heading text.
    #>
    param([string] $Text)
    Write-Line
    Write-Line -Text "==> $Text" -Colour 'Cyan'
}

function Write-Ok {
    <#
    .SYNOPSIS
        Writes an indented "[OK]" line in green for a step that worked.
    .PARAMETER Text
        What worked.
    #>
    param([string] $Text)
    Write-Line -Text "    [OK]   $Text" -Colour 'Green'
}

function Write-Info {
    <#
    .SYNOPSIS
        Writes an indented line of plain information.
    .PARAMETER Text
        The information to show.
    #>
    param([string] $Text)
    Write-Line -Text "    $Text"
}

function Write-Question {
    <#
    .SYNOPSIS
        Starts a question with a blank line, a highlighted title and the lines that explain it.
    .PARAMETER Title
        A short name for the setting, for example "Azure scope".
    .PARAMETER Line
        The lines that explain the choice, one per item.
    #>
    param([string] $Title, [string[]] $Line = @())
    Write-Line
    Write-Line -Text "    $Title" -Colour 'White'
    foreach ($item in $Line) { Write-Info -Text $item }
}

function Read-YesNo {
    <#
    .SYNOPSIS
        Asks a yes or no question and keeps asking until it gets a valid answer.
    .PARAMETER Question
        The question to show, without the (y/n) hint.
    .PARAMETER Default
        The answer used when the person just presses Enter.
    .OUTPUTS
        System.Boolean. $true for yes, $false for no.
    #>
    param([string] $Question, [bool] $Default)
    $hint = if ($Default) { '(y/n) [Enter = yes]' } else { '(y/n) [Enter = no]' }
    while ($true) {
        $answer = Read-Host -Prompt "    $Question $hint"
        if ([string]::IsNullOrWhiteSpace($answer)) { return $Default }
        switch -Regex ($answer.Trim()) {
            '^(y|yes)$' { return $true }
            '^(n|no)$' { return $false }
        }
        Write-Warning 'Please answer y or n.'
    }
}

function Read-TenantId {
    <#
    .SYNOPSIS
        Asks for the Entra tenant ID and keeps asking until it gets a GUID.
    .OUTPUTS
        System.String. The tenant ID in lower case.
    #>
    Write-Question -Title 'Tenant' -Line 'Your tenant ID is on the Overview page of the Microsoft Entra admin center.'
    while ($true) {
        $answer = (Read-Host -Prompt '    Tenant ID (required)').Trim()
        if ($answer -match '^[0-9a-fA-F]{8}-([0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}$') { return $answer.ToLowerInvariant() }
        Write-Warning 'That is not a tenant ID. It looks like 00000000-0000-0000-0000-000000000000.'
    }
}

function Read-AzureScope {
    <#
    .SYNOPSIS
        Asks where the Azure read-only roles should be assigned.
    .DESCRIPTION
        Pressing Enter returns 'all', meaning every subscription. Otherwise the answer is split on commas so the
        person can type several subscription IDs. Resolve-AzureScope checks the values afterwards.
    .OUTPUTS
        System.String[]. 'all', subscription IDs or management group IDs, exactly as typed.
    #>
    Write-Question -Title 'Azure scope' -Line @(
        'Where the app gets read-only Azure access (Reader, Security Reader, Cost Management Reader).'
        'Press Enter for all subscriptions, or type subscription IDs separated by commas.'
    )
    $answer = Read-Host -Prompt '    Azure scope [Enter = all subscriptions]'
    if ([string]::IsNullOrWhiteSpace($answer)) { return @('all') }
    return @($answer -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
}

function Read-Owner {
    <#
    .SYNOPSIS
        Asks for the user principal names of the app's owners.
    .DESCRIPTION
        Pressing Enter returns an empty list, which means "leave the owners as they are".
    .OUTPUTS
        System.String[]. The UPNs typed, or an empty array.
    #>
    Write-Question -Title 'App owners' -Line @(
        'Owners can manage the app, including its certificates, so keep this to trusted admins.'
        'ZTA flags privileged apps with fewer than two owners. Owners you list replace any existing owners.'
        'Press Enter to leave the owners as they are, or type UPNs separated by commas.'
    )
    $answer = Read-Host -Prompt '    Owner UPNs [Enter = keep current owners]'
    if ([string]::IsNullOrWhiteSpace($answer)) { return @() }
    return @($answer -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
}

function Resolve-AzureScope {
    <#
    .SYNOPSIS
        Turns the scopes the person gave into full Azure resource IDs and rejects anything else.
    .DESCRIPTION
        Accepts 'all', 'root', a bare subscription ID, a full /subscriptions/<id> path, or a full management group
        path. 'all' is passed through unchanged, because working out what it means needs an Azure sign-in; see
        Expand-AllSubscriptionScope.
        Anything else stops the script, so a typo can't end up as a role assignment somewhere unexpected.
    .PARAMETER Scope
        The scopes to check.
    .PARAMETER TenantId
        The tenant ID. The tenant root management group always has the same ID as the tenant.
    .OUTPUTS
        System.String. One full scope path per input value.
    #>
    param([string[]] $Scope, [string] $TenantId)
    foreach ($item in $Scope) {
        switch -Regex ($item) {
            '^all$' { 'all'; break }
            '^root$' { "/providers/Microsoft.Management/managementGroups/$TenantId"; break }
            '^[0-9a-fA-F]{8}-([0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}$' { "/subscriptions/$($item.ToLowerInvariant())"; break }
            '^/subscriptions/[0-9a-fA-F-]{36}$' { $item; break }
            '^/providers/Microsoft\.Management/managementGroups/[A-Za-z0-9._()-]{1,90}$' { $item; break }
            default { throw "'$item' isn't a valid Azure scope. Use 'all', 'root', a subscription ID or a management group ID." }
        }
    }
}

#endregion

#region PowerShell 7 bootstrap -----------------------------------------------------------------------------------
<# Everything in this region must work in Windows PowerShell 5.1, because that's where it runs. #>

function Get-PowerShell7Path {
    <#
    .SYNOPSIS
        Finds an installed PowerShell 7 that is new enough.
    .DESCRIPTION
        Looks for pwsh.exe on the PATH and in the default install folder, and asks each one for its version.
        Preview builds are judged by their version number without the preview suffix.
    .PARAMETER Minimum
        The lowest version that will do.
    .OUTPUTS
        System.String. The full path to pwsh.exe, or $null if no suitable version is installed.
    #>
    param([version] $Minimum)
    $candidates = @()
    $onPath = Get-Command -Name 'pwsh.exe' -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($onPath) { $candidates += $onPath.Path }
    <# A fresh install isn't on this window's PATH yet, so always check the default folder too. #>
    $candidates += Join-Path -Path $env:ProgramFiles -ChildPath 'PowerShell\7\pwsh.exe'
    foreach ($path in ($candidates | Select-Object -Unique)) {
        if (-not (Test-Path -LiteralPath $path)) { continue }
        $versionText = & $path -NoProfile -NonInteractive -Command '$PSVersionTable.PSVersion.ToString()' 2>$null
        $version = $null
        if ([version]::TryParse((("$versionText" -split '-')[0]).Trim(), [ref] $version) -and $version -ge $Minimum) {
            return $path
        }
    }
    return $null
}

function Invoke-MicrosoftInstaller {
    <#
    .SYNOPSIS
        Downloads a Microsoft installer, checks its signature, and runs it with administrator approval.
    .DESCRIPTION
        The file is only run if it carries a valid Authenticode signature from Microsoft Corporation. MSI files
        run through msiexec, anything else runs directly. Windows shows its approval prompt, because these
        installers install for all users. The download is deleted afterwards, whether or not it worked.
        This works in Windows PowerShell 5.1 as well as PowerShell 7.
    .PARAMETER Uri
        Where to download the installer from.
    .PARAMETER FileName
        The file name to save it as in the temp folder. The extension decides how it runs.
    .PARAMETER ArgumentList
        Arguments for a silent install. For an MSI, these come after '/i <file>'.
    .PARAMETER SuccessCode
        Exit codes that mean it worked. 3010 means it worked and Windows wants a restart at some point.
    .PARAMETER Description
        What is being installed, for the progress messages.
    #>
    param(
        [string] $Uri,
        [string] $FileName,
        [string[]] $ArgumentList,
        [int[]] $SuccessCode = @(0, 3010),
        [string] $Description
    )
    <# Windows PowerShell 5.1 doesn't use TLS 1.2 by default, which these download sites require. #>
    [System.Net.ServicePointManager]::SecurityProtocol = [System.Net.ServicePointManager]::SecurityProtocol -bor [System.Net.SecurityProtocolType]::Tls12
    $installer = Join-Path -Path $env:TEMP -ChildPath $FileName
    Write-Info "Downloading $Description..."
    Invoke-WebRequest -Uri $Uri -OutFile $installer -UseBasicParsing
    try {
        $signature = Get-AuthenticodeSignature -FilePath $installer
        if ($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Subject -notmatch '^CN=Microsoft Corporation,') {
            throw "The $Description download isn't validly signed by Microsoft (status: $($signature.Status)). It was not run."
        }
        Write-Info "Installing $Description. Windows will ask you to approve it."
        if ([System.IO.Path]::GetExtension($installer) -eq '.msi') {
            $process = Start-Process -FilePath 'msiexec.exe' -ArgumentList (@('/i', "`"$installer`"") + $ArgumentList) -Verb RunAs -Wait -PassThru
        } else {
            $process = Start-Process -FilePath $installer -ArgumentList $ArgumentList -Verb RunAs -Wait -PassThru
        }
        if ($SuccessCode -notcontains $process.ExitCode) { throw "The $Description installer failed with exit code $($process.ExitCode)." }
    } finally {
        Remove-Item -LiteralPath $installer -Force -ErrorAction SilentlyContinue
    }
}

function Install-PowerShell7 {
    <#
    .SYNOPSIS
        Installs or upgrades PowerShell 7 for all users on this machine.
    .DESCRIPTION
        Uses winget when it's available, because winget checks the package for us. Otherwise it downloads the
        official MSI from the PowerShell GitHub releases and only runs it if it carries a valid Microsoft
        signature. The MSI is installed with Microsoft Update turned on, so PowerShell 7 keeps itself patched.
        Either way Windows asks for administrator approval, because PowerShell 7 installs for all users.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param()
    if (-not $PSCmdlet.ShouldProcess('This computer', 'Install PowerShell 7')) { return }

    $winget = Get-Command -Name 'winget.exe' -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($winget) {
        Write-Info 'Installing PowerShell 7 with winget. Windows may ask you to approve it.'
        & $winget.Path install --id Microsoft.PowerShell --exact --source winget --silent --accept-package-agreements --accept-source-agreements | Out-Host
        if ($LASTEXITCODE -eq 0) { return }
        Write-Warning "winget couldn't install PowerShell 7 (exit code $LASTEXITCODE). Trying Microsoft's installer instead."
    }

    <# Windows PowerShell 5.1 doesn't use TLS 1.2 by default, which GitHub requires. #>
    [System.Net.ServicePointManager]::SecurityProtocol = [System.Net.ServicePointManager]::SecurityProtocol -bor [System.Net.SecurityProtocolType]::Tls12
    $release = Invoke-RestMethod -Uri 'https://api.github.com/repos/PowerShell/PowerShell/releases/latest' -Headers @{ 'User-Agent' = 'Install-Assessment' } -UseBasicParsing
    $architecture = if ($env:PROCESSOR_ARCHITECTURE -eq 'ARM64') { 'arm64' } else { 'x64' }
    $asset = @($release.assets | Where-Object { $_.name -match "^PowerShell-[\d.]+-win-$architecture\.msi$" }) | Select-Object -First 1
    if (-not $asset) { throw "Couldn't find the PowerShell 7 installer for $architecture. Install it from https://aka.ms/powershell, then run this script again." }
    <# Microsoft Update keeps PowerShell 7 patched after this. #>
    Invoke-MicrosoftInstaller -Uri $asset.browser_download_url -FileName $asset.name -Description 'PowerShell 7' `
        -ArgumentList @('/quiet', '/norestart', 'ADD_PATH=1', 'USE_MU=1', 'ENABLE_MU=1')
}

function Invoke-InPowerShell7 {
    <#
    .SYNOPSIS
        Runs this script again in PowerShell 7 with the same parameters, and waits for it to finish.
    .DESCRIPTION
        The parameters are rebuilt as a PowerShell command and passed with -EncodedCommand, so arrays such as
        -Owner and -AzureScope arrive intact and quotes in values can't break the command. The new process uses
        the same execution policy as this one, so it isn't any more permissive than what the person chose.
        It runs in the same window with Start-Process -NoNewWindow, so the questions and sign-in prompts appear
        here as normal. Calling pwsh.exe directly from inside a function would capture its output instead.
    .PARAMETER PowerShellPath
        Full path to pwsh.exe.
    .PARAMETER ScriptPath
        Full path to this script.
    .PARAMETER BoundParameter
        The parameters this script was started with ($PSBoundParameters).
    .PARAMETER ExtraArgument
        More arguments to add, written exactly as they should appear, for example '-Child'.
    .OUTPUTS
        System.Int32. The exit code from the PowerShell 7 run.
    #>
    param([string] $PowerShellPath, [string] $ScriptPath, [System.Collections.IDictionary] $BoundParameter, [string[]] $ExtraArgument)
    $quote = { param($Value) "'" + ("$Value" -replace "'", "''") + "'" }
    $parts = foreach ($entry in $BoundParameter.GetEnumerator()) {
        $value = $entry.Value
        if ($value -is [System.Management.Automation.SwitchParameter]) {
            '-{0}:${1}' -f $entry.Key, $value.IsPresent.ToString().ToLowerInvariant()
        } elseif ($value -is [array]) {
            '-{0} {1}' -f $entry.Key, (($value | ForEach-Object { & $quote $_ }) -join ',')
        } else {
            '-{0} {1}' -f $entry.Key, (& $quote $value)
        }
    }
    $parts = @($parts) + @($ExtraArgument | Where-Object { $_ })
    $command = '& {0} {1}; exit $LASTEXITCODE' -f (& $quote $ScriptPath), ($parts -join ' ')
    $encoded = [Convert]::ToBase64String([System.Text.Encoding]::Unicode.GetBytes($command))
    $arguments = '-NoProfile -ExecutionPolicy {0} -EncodedCommand {1}' -f (Get-ExecutionPolicy), $encoded
    $process = Start-Process -FilePath $PowerShellPath -ArgumentList $arguments -NoNewWindow -Wait -PassThru
    return $process.ExitCode
}

#endregion

#region Prerequisites and modules -------------------------------------------------------------------------------

function Assert-Prerequisite {
    <#
    .SYNOPSIS
        Stops the script if this machine can't run it, and warns about things worth knowing.
    .DESCRIPTION
        The script needs Windows because the certificate goes into the Windows certificate store, and Exchange
        Online, SharePoint and AIP sign-in all read it from there. It also reminds the person that the
        certificate belongs to the Windows account running the script, so the assessments must run as that account.
    #>
    if (-not $IsWindows) {
        throw 'This script must run on Windows. The certificate goes into the Windows certificate store.'
    }
    if ($PSVersionTable.PSVersion -lt $script:MinimumPowerShell) {
        throw "This part of the script needs PowerShell $($script:MinimumPowerShell) or later. You are on $($PSVersionTable.PSVersion)."
    }
    $account = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name
    Write-Info "The certificate will belong to the Windows account $account."
    Write-Info 'Run ZTA and ARI as this same account, on this machine.'
}

function Install-GalleryModule {
    <#
    .SYNOPSIS
        Installs one module from the PowerShell Gallery for the current user, retrying if the download fails.
    .DESCRIPTION
        Gallery downloads sometimes fail for a moment, for example while a large package is fetched. The install
        is tried up to three times, waiting 10, then 20 seconds between tries. If it still fails, the error names
        the module and version and gives the command to run by hand to see the full error.
    .PARAMETER Name
        The module name.
    .PARAMETER Version
        An exact version to install. Leave it out for the latest version.
    .PARAMETER Path
        Save the module into this folder with Save-PSResource, instead of installing it for PowerShell 7 with
        Install-PSResource. Used for ZTA's module folder.
    .PARAMETER Reinstall
        Install over a copy that PSResourceGet already lists. Without it, Install-PSResource skips a module it
        thinks is installed, even when PowerShell can't load that copy. Only the module itself is installed
        again: -Reinstall would otherwise reinstall every dependency too, and that fails when a dependency's
        files are in use, for example Az.Accounts loaded in another PowerShell window or held by OneDrive.
    #>
    param([string] $Name, [string] $Version, [string] $Path, [switch] $Reinstall)
    $install = @{
        Name            = $Name
        Repository      = 'PSGallery'
        TrustRepository = $true
        AcceptLicense   = $true
        Quiet           = $true
        ErrorAction     = 'Stop'
    }
    if ($Version) { $install.Version = $Version }
    if ($Path) {
        $install.Path = $Path
        <# IncludeXml writes the same install record that Install-Module would, so other tools see it as installed. #>
        $install.IncludeXml = $true
    } else {
        $install.Scope = 'CurrentUser'
        if ($Reinstall) {
            $install.Reinstall = $true
            $install.SkipDependencyCheck = $true
        }
    }
    $label = if ($Version) { "$Name $Version" } else { $Name }
    for ($attempt = 1; $attempt -le 3; $attempt++) {
        try {
            if ($Path) { Save-PSResource @install } else { Install-PSResource @install }
            return
        } catch {
            if ($attempt -eq 3) {
                if ($_.Exception.Message -match 'Cannot remove package path (.+?)\. The previous package contents have been restored') {
                    throw ("Couldn't replace {0}, because Windows wouldn't let its files be deleted. Close any other PowerShell or VS Code windows, wait until OneDrive shows the folder as up to date, then run this script again." -f $Matches[1])
                }
                $manual = "pwsh -NoProfile -Command `"Install-PSResource -Name $Name$(if ($Version) { " -Version $Version" }) -Repository PSGallery -Scope CurrentUser -TrustRepository -Verbose`""
                throw ("Couldn't download {0} from the PowerShell Gallery after 3 tries: {1} To see the full error, run: {2}" -f $label, $_.Exception.Message, $manual)
            }
            Write-Warning "Downloading $label failed (try $attempt of 3): $($_.Exception.Message) Trying again in $(10 * $attempt) seconds."
            Start-Sleep -Seconds (10 * $attempt)
        }
    }
}

function Add-ModuleSearchPath {
    <#
    .SYNOPSIS
        Adds a folder to the end of this session's module search path, unless it's already there.
    .DESCRIPTION
        The folder goes last, so it can't override a module version that PowerShell already finds elsewhere.
        Child processes started from this session inherit the change. Nothing is saved for later sessions.
    .PARAMETER Path
        A folder that holds module folders, such as ...\Documents\PowerShell\Modules.
    .OUTPUTS
        System.Boolean. $true if the folder was added, $false if it was already there or doesn't exist.
    #>
    [OutputType([bool])]
    param([string] $Path)
    if (-not $Path -or -not (Test-Path -LiteralPath $Path -PathType Container)) { return $false }
    $separators = [char[]] @('\', '/')
    $full = [System.IO.Path]::GetFullPath($Path).TrimEnd($separators)
    $paths = @($env:PSModulePath -split [System.IO.Path]::PathSeparator | Where-Object { $_ })
    foreach ($entry in $paths) {
        if ($entry.TrimEnd($separators).Equals($full, [System.StringComparison]::OrdinalIgnoreCase)) { return $false }
    }
    $env:PSModulePath = (@($paths) + $full) -join [System.IO.Path]::PathSeparator
    return $true
}

function Get-CloudOnlyFile {
    <#
    .SYNOPSIS
        Lists the files under the given folders that aren't fully on this PC yet.
    .DESCRIPTION
        OneDrive and other cloud sync apps mark such a file with FILE_ATTRIBUTE_RECALL_ON_DATA_ACCESS (0x400000).
        Reading the attributes doesn't download anything.
    .PARAMETER Path
        The folders to search. Folders that don't exist are skipped.
    .OUTPUTS
        System.IO.FileInfo
    #>
    param([string[]] $Path)
    $recallOnDataAccess = 0x400000
    $existing = @($Path | Where-Object { $_ -and (Test-Path -LiteralPath $_ -PathType Container) })
    if ($existing.Count -eq 0) { return }
    Get-ChildItem -LiteralPath $existing -Recurse -File -Force -ErrorAction SilentlyContinue |
        Where-Object { ([int64] $_.Attributes -band $recallOnDataAccess) -ne 0 }
}

function Set-ModuleFolderOnDevice {
    <#
    .SYNOPSIS
        If PowerShell 7's user module folder is in OneDrive, sets it to "Always keep on this device".
    .DESCRIPTION
        When OneDrive backs up the Documents folder with Files On-Demand on, module files can be online-only.
        PowerShell then has to download each file as it reads it, and Windows shows an "Automatic file
        downloads" notification. If that download is cancelled, or PowerShell is blocked in Settings > Privacy &
        security > Automatic file downloads, the read fails. Get-Module then can't see a module that
        Install-PSResource says is installed. ZTA alone is about 140 MB in more than 900 files, and importing it
        reads every one of its tests.
        Pinning the folder (attrib +P -U) makes OneDrive download the files itself and stops it freeing them up
        later. Modules installed into the folder afterwards are kept on the device too. The script then waits
        for the given modules' files to arrive, so setup doesn't download them one read at a time. Other cloud
        sync folders aren't checked.
    .PARAMETER ModuleName
        The modules to wait for.
    .PARAMETER TimeoutMinutes
        How long to wait for OneDrive before carrying on anyway.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param([string[]] $ModuleName, [int] $TimeoutMinutes = 15)
    $root = Join-Path -Path ([Environment]::GetFolderPath('MyDocuments')) -ChildPath 'PowerShell\Modules'
    $oneDrive = @($env:OneDrive, $env:OneDriveConsumer, $env:OneDriveCommercial | Where-Object { $_ } | ForEach-Object {
            $_.TrimEnd('\', '/') + [System.IO.Path]::DirectorySeparatorChar
        })
    $inOneDrive = @($oneDrive | Where-Object { $root.StartsWith($_, [System.StringComparison]::OrdinalIgnoreCase) })
    if ($inOneDrive.Count -eq 0) { return }
    if (-not $PSCmdlet.ShouldProcess($root, 'Always keep on this device')) { return }

    Write-Info "PowerShell 7's module folder is in OneDrive: $root"
    Write-Info 'Setting it to "Always keep on this device", so PowerShell never has to download module files as it reads them.'
    $null = New-Item -Path $root -ItemType Directory -Force
    $output = @(& attrib.exe -U +P $root 2>&1)
    $failed = $LASTEXITCODE -ne 0
    if (-not $failed -and (Get-ChildItem -LiteralPath $root -Force -ErrorAction SilentlyContinue | Select-Object -First 1)) {
        $output += @(& attrib.exe -U +P (Join-Path -Path $root -ChildPath '*') /S /D 2>&1)
        $failed = $LASTEXITCODE -ne 0
    }
    if ($failed) {
        Write-Warning ("Couldn't set {0} to stay on this device (attrib said: {1}). In File Explorer, right-click the folder and choose 'Always keep on this device', then run this script again." -f $root, (($output | Select-Object -First 3) -join ' '))
        return
    }

    $folders = @($ModuleName | ForEach-Object { Join-Path -Path $root -ChildPath $_ })
    $deadline = (Get-Date).AddMinutes($TimeoutMinutes)
    $lastCount = -1
    while ($true) {
        $count = @(Get-CloudOnlyFile -Path $folders).Count
        if ($count -eq 0) {
            Write-Ok 'The module files are on this PC.'
            return
        }
        if ((Get-Date) -ge $deadline) {
            Write-Warning "OneDrive still has $count module files to download after $TimeoutMinutes minutes. Setup carries on, and Windows may ask whether PowerShell can download them."
            return
        }
        if ($count -ne $lastCount) {
            Write-Info "Waiting for OneDrive to download $count module files..."
            $lastCount = $count
        }
        Start-Sleep -Seconds 10
    }
}

function Find-InstalledModule {
    <#
    .SYNOPSIS
        Finds the newest copy of a module that PowerShell can load, including one outside the module path.
    .DESCRIPTION
        Get-Module -ListAvailable only searches the folders in $env:PSModulePath. Install-PSResource checks its own
        CurrentUser folder instead. If the module is in that folder but the folder isn't on the module path (for
        example because PSModulePath is set in the user's environment variables or in powershell.config.json),
        Install-PSResource reports it as already installed and does nothing, and Get-Module still can't find it.
        So when Get-Module comes back empty, PSResourceGet is asked where the module is, and that folder is added
        to this session's module path. The folder is also kept in $script:AddedModulePaths, so the Start scripts
        add it too.
    .PARAMETER Name
        The module name.
    .OUTPUTS
        System.Management.Automation.PSModuleInfo, or nothing if PowerShell can't find or read the module.
    #>
    param([string] $Name)
    $found = Get-Module -Name $Name -ListAvailable | Sort-Object -Property Version -Descending | Select-Object -First 1
    if ($found) { return $found }
    foreach ($resource in @(Get-InstalledPSResource -Name $Name -ErrorAction SilentlyContinue)) {
        <# InstalledLocation is either ...\Modules\<Name>\<Version> or ...\Modules, depending on the PSResourceGet version. #>
        $folder = $resource.InstalledLocation
        while ($folder -and (Split-Path -Path $folder -Leaf) -ne $Name) { $folder = Split-Path -Path $folder -Parent }
        $root = if ($folder) { Split-Path -Path $folder -Parent } else { $resource.InstalledLocation }
        if (Add-ModuleSearchPath -Path $root) {
            $script:AddedModulePaths = @(@($script:AddedModulePaths) + $root)
            Write-Warning "$Name is installed in $root, which isn't on PowerShell's module path. Setup and the Start scripts add that folder for their own session."
        }
    }
    Get-Module -Name $Name -ListAvailable | Sort-Object -Property Version -Descending | Select-Object -First 1
}

function Install-RequiredModule {
    <#
    .SYNOPSIS
        Installs any missing PowerShell modules from the PowerShell Gallery for the current user.
    .DESCRIPTION
        Modules that are already installed are left alone. The script doesn't update them, because ZTA manages
        its own pinned dependency versions and an unplanned update could break it.
        A module that PSResourceGet lists but PowerShell can't load (left behind by an install that was cut
        short, for example) is installed again over the top, because Install-PSResource would otherwise skip it.
        Installing for the current user means no administrator rights are needed on the machine.
    .PARAMETER Name
        The module names to check and install.
    #>
    param([string[]] $Name)
    if (-not (Get-Command -Name Install-PSResource -ErrorAction SilentlyContinue)) {
        throw 'Install-PSResource is missing. Update PowerShell 7 from https://aka.ms/powershell.'
    }
    foreach ($module in $Name) {
        $found = Find-InstalledModule -Name $module
        if ($found) {
            Write-Ok "$module $($found.Version) is already installed."
            continue
        }
        $listed = @(Get-InstalledPSResource -Name $module -ErrorAction SilentlyContinue)
        if ($listed.Count -gt 0) {
            Write-Warning "$module is listed as installed in $($listed[0].InstalledLocation), but PowerShell can't load it. Installing it again."
        } else {
            Write-Info "Installing $module from the PowerShell Gallery (this can take a few minutes)..."
        }
        Install-GalleryModule -Name $module -Reinstall:($listed.Count -gt 0)
        $found = Find-InstalledModule -Name $module
        if (-not $found) {
            $listed = @(Get-InstalledPSResource -Name $module -ErrorAction SilentlyContinue)
            if ($listed.Count -gt 0) {
                throw "PowerShell can't load $module from $($listed[0].InstalledLocation), even after installing it again. Delete that folder, then run this script again."
            }
            throw "Install-PSResource finished without an error, but neither PowerShell nor PSResourceGet can find $module. Run 'Install-PSResource -Name $module -Repository PSGallery -Scope CurrentUser -Verbose' to see what it does."
        }
        Write-Ok "Installed $module $($found.Version)."
    }
}

function Get-ZtPinnedModule {
    <#
    .SYNOPSIS
        Lists the exact module versions that the installed ZeroTrustAssessment module pins.
    .DESCRIPTION
        Reads RequiredModules and the two dependency lists in PrivateData from the module's manifest, so the
        versions always match the ZTA version that will run. If the manifest can't be read, the versions for
        ZTA 3.1.0 are used instead.
    .OUTPUTS
        System.Collections.Hashtable per module, with Name and Version.
    #>
    $fallback = @(
        @{ Name = 'PSFramework'; Version = '1.14.457' }
        @{ Name = 'Microsoft.Graph.Authentication'; Version = '2.40.0' }
        @{ Name = 'Microsoft.Graph.Beta.Teams'; Version = '2.40.0' }
        @{ Name = 'Az.Accounts'; Version = '5.5.3' }
        @{ Name = 'ExchangeOnlineManagement'; Version = '3.10.1' }
        @{ Name = 'Microsoft.Online.SharePoint.PowerShell'; Version = '16.0.27612.12000' }
        @{ Name = 'AipService'; Version = '3.1.0.0' }
    )
    $zta = Get-Module -Name ZeroTrustAssessment -ListAvailable | Sort-Object -Property Version -Descending | Select-Object -First 1
    try {
        if ($null -eq $zta) { throw 'ZeroTrustAssessment is not installed.' }
        $manifest = Import-PowerShellDataFile -Path $zta.Path
        $specs = @($manifest.RequiredModules)
        if ($manifest.PrivateData) {
            $specs += @($manifest.PrivateData.XPlatPowerShellRequiredModules)
            <# SharePoint Online and AIP run in a Windows PowerShell 5.1 session, so they're only used on Windows. #>
            $specs += @($manifest.PrivateData.WindowsPowerShellRequiredModules)
        }
        $list = @(foreach ($spec in $specs) {
                if ($spec -is [hashtable] -and $spec.ModuleName -and $spec.RequiredVersion) {
                    @{ Name = $spec.ModuleName; Version = $spec.RequiredVersion }
                }
            })
        if ($list.Count -gt 0) {
            Write-Ok "ZeroTrustAssessment $($zta.Version) pins $($list.Count) module versions."
            return $list
        }
    } catch {
        Write-Verbose "Couldn't read the ZeroTrustAssessment manifest: $($_.Exception.Message)"
    }
    Write-Warning "Couldn't read the pinned versions from the ZeroTrustAssessment module. Using the versions for ZTA 3.1.0."
    return $fallback
}

function Get-ManifestModuleVersion {
    <#
    .SYNOPSIS
        Reads ModuleVersion from a module manifest without running it.
    .DESCRIPTION
        Some manifests, such as ExchangeOnlineManagement's, choose values with if statements. Import-PowerShellDataFile
        refuses those with a terminating error, so this reads the manifest's syntax tree instead and only looks at
        the ModuleVersion entry.
    .PARAMETER Path
        Full path to the .psd1 file.
    .OUTPUTS
        System.Version, or $null if the manifest has no ModuleVersion that can be read.
    #>
    [OutputType([version])]
    param([string] $Path)
    $tokens = $null
    $parseErrors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($Path, [ref] $tokens, [ref] $parseErrors)
    $table = $ast.Find({ param($Node) $Node -is [System.Management.Automation.Language.HashtableAst] }, $false)
    if ($null -eq $table) { return $null }
    foreach ($pair in $table.KeyValuePairs) {
        $key = $pair.Item1
        if ($key -isnot [System.Management.Automation.Language.StringConstantExpressionAst] -or $key.Value -ne 'ModuleVersion') { continue }
        $text = $pair.Item2.Find({ param($Node) $Node -is [System.Management.Automation.Language.StringConstantExpressionAst] }, $true)
        $version = $null
        if ($text -and [version]::TryParse($text.Value, [ref] $version)) { return $version }
    }
    return $null
}

function Install-AssessmentDependency {
    <#
    .SYNOPSIS
        Installs an up-to-date PSResourceGet and saves the exact module versions ZTA pins into ZTA's module folder.
    .DESCRIPTION
        ZTA keeps its pinned dependencies in its own folder (%APPDATA%\ZeroTrustAssessment\Modules) and puts that
        folder first in the module search path when it loads. That matters because ZTA runs its exports in
        background runspaces that load Microsoft.Graph.Authentication automatically: if a newer version were found
        first, it would clash with the pinned one already loaded and every export would fail. ZTA's own background
        Windows PowerShell session, used for SharePoint Online and AIP, searches that folder too.
        ZTA only fills the folder itself when the pinned versions aren't installed anywhere else, so the script
        saves them there directly. Versions already in the folder are left alone.
        PSResourceGet is updated first when it's older than 1.1.0, because older versions can't work around a
        private feed that asks for credentials. The new version is used from the next PowerShell session.
    #>
    param()
    $resourceGet = Get-Module -Name Microsoft.PowerShell.PSResourceGet -ListAvailable | Sort-Object -Property Version -Descending | Select-Object -First 1
    if ($null -eq $resourceGet -or $resourceGet.Version -lt [version] '1.1.0') {
        Write-Info 'Updating PSResourceGet...'
        Install-GalleryModule -Name Microsoft.PowerShell.PSResourceGet
        Write-Ok 'Updated PSResourceGet. The new version is used from the next PowerShell session.'
    } else {
        Write-Ok "PSResourceGet $($resourceGet.Version) is new enough."
    }

    $null = New-Item -Path $script:ZtModuleCache -ItemType Directory -Force
    foreach ($module in (Get-ZtPinnedModule)) {
        <# Get-Module doesn't search ZTA's folder outside ZTA, so read the module manifests there directly. #>
        $moduleFolder = Join-Path -Path $script:ZtModuleCache -ChildPath $module.Name
        $installed = @(Get-ChildItem -Path $moduleFolder -Filter "$($module.Name).psd1" -Recurse -Depth 1 -File -ErrorAction SilentlyContinue |
                Where-Object { (Get-ManifestModuleVersion -Path $_.FullName) -eq [version] $module.Version })
        if ($installed.Count -gt 0) {
            Write-Ok "$($module.Name) $($module.Version) is in ZTA's module folder."
            continue
        }
        Write-Info "Saving $($module.Name) $($module.Version) to ZTA's module folder..."
        Install-GalleryModule -Name $module.Name -Version $module.Version -Path $script:ZtModuleCache
        Write-Ok "Saved $($module.Name) $($module.Version)."
    }
}

function Add-ZtModuleCacheToPath {
    <#
    .SYNOPSIS
        Puts ZTA's module folder first in this session's module search path, as ZTA itself does.
    .DESCRIPTION
        The script signs in with Microsoft.Graph.Authentication and Az.Accounts. Putting ZTA's folder first means
        it uses the same pinned versions ZTA will use. The sign-in test runs in a child process, which inherits the
        same path.
    #>
    param()
    if (-not (Test-Path -Path $script:ZtModuleCache -PathType Container)) { return }
    $paths = @($env:PSModulePath -split [System.IO.Path]::PathSeparator | Where-Object { $_ })
    if ($paths -notcontains $script:ZtModuleCache) {
        $env:PSModulePath = (@($script:ZtModuleCache) + $paths) -join [System.IO.Path]::PathSeparator
    }
}

function Install-VisualCppRuntime {
    <#
    .SYNOPSIS
        Installs the Visual C++ Redistributable if it's missing.
    .DESCRIPTION
        ZTA stores its export in a DuckDB database, and DuckDB needs the Visual C++ 2015 to 2022 runtime. Without
        it, ZTA fails with a DuckDBConnectionStringBuilder error. The runtime records itself in the registry, so
        that's checked first. If it's missing, winget installs it, or Microsoft's signed installer if winget
        isn't available. Either way Windows asks for administrator approval.
    .OUTPUTS
        System.Boolean. True only if this run installed it, so it can be listed in the install record.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([bool])]
    param()
    $architecture = if ($env:PROCESSOR_ARCHITECTURE -eq 'ARM64') { 'arm64' } else { 'x64' }
    $keys = @(
        "HKLM:\SOFTWARE\Microsoft\VisualStudio\14.0\VC\Runtimes\$architecture"
        "HKLM:\SOFTWARE\WOW6432Node\Microsoft\VisualStudio\14.0\VC\Runtimes\$architecture"
    )
    $isInstalled = {
        foreach ($key in $keys) {
            $value = Get-ItemProperty -Path $key -Name 'Installed' -ErrorAction SilentlyContinue
            if ($value -and $value.Installed -eq 1) { return $true }
        }
        return $false
    }
    if (& $isInstalled) {
        Write-Ok "The Visual C++ Redistributable ($architecture) is installed."
        return $false
    }
    if (-not $PSCmdlet.ShouldProcess('This computer', 'Install the Visual C++ Redistributable')) { return $false }

    $winget = Get-Command -Name 'winget.exe' -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($winget) {
        Write-Info 'Installing the Visual C++ Redistributable with winget. Windows may ask you to approve it.'
        & $winget.Path install --id "Microsoft.VCRedist.2015+.$architecture" --exact --source winget --silent --accept-package-agreements --accept-source-agreements | Out-Host
    }
    if (-not (& $isInstalled)) {
        <# 1638 means a newer version is already installed, which is fine. #>
        Invoke-MicrosoftInstaller -Uri "https://aka.ms/vs/17/release/vc_redist.$architecture.exe" -FileName "vc_redist.$architecture.exe" `
            -Description 'the Visual C++ Redistributable' -ArgumentList @('/install', '/quiet', '/norestart') -SuccessCode @(0, 1638, 3010)
    }
    if (-not (& $isInstalled)) { throw 'The Visual C++ Redistributable still isn''t installed. Install it from https://aka.ms/vs/17/release/vc_redist.x64.exe, then run this script again.' }
    Write-Ok "Installed the Visual C++ Redistributable ($architecture)."
    return $true
}

function Get-ZtGraphPermission {
    <#
    .SYNOPSIS
        Gets the list of Microsoft Graph permissions that ZTA needs.
    .DESCRIPTION
        Reads the list from the Get-ZtGraphScope function in the installed ZeroTrustAssessment module, so it always
        matches the version that will run. The module is never loaded to do this. Loading it runs ZTA's dependency
        download and loads hundreds of test files, which is slow and can wait on a private PowerShell feed with no
        visible prompt. Instead, the function's source file is parsed with the PowerShell parser and the permission
        names are taken from its $scopes list. Nothing in the file is run.
        If that fails, the built-in list in $script:FallbackGraphPermissions is used instead.
    .OUTPUTS
        System.String[]. Graph permission names, for example Directory.Read.All.
    #>
    $module = Get-Module -Name ZeroTrustAssessment -ListAvailable | Sort-Object -Property Version -Descending | Select-Object -First 1
    try {
        if ($null -eq $module) { throw 'ZeroTrustAssessment is not installed.' }
        $files = @(Get-ChildItem -Path $module.ModuleBase -Recurse -File -Include '*.ps1', '*.psm1' |
                Where-Object { Select-String -LiteralPath $_.FullName -Pattern 'function\s+Get-ZtGraphScope\b' -Quiet })
        foreach ($file in $files) {
            $tokens = $null
            $parseErrors = $null
            $ast = [System.Management.Automation.Language.Parser]::ParseFile($file.FullName, [ref] $tokens, [ref] $parseErrors)
            $function = $ast.Find({
                    param($node)
                    $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Get-ZtGraphScope'
                }, $true)
            if ($null -eq $function) { continue }
            <# Find the assignment to $scopes and collect the string values in it. #>
            $assignment = $function.Body.Find({
                    param($node)
                    $node -is [System.Management.Automation.Language.AssignmentStatementAst] -and
                    $node.Left -is [System.Management.Automation.Language.VariableExpressionAst] -and
                    $node.Left.VariablePath.UserPath -eq 'scopes'
                }, $true)
            if ($null -eq $assignment) { continue }
            $strings = $assignment.Right.FindAll({
                    param($node)
                    $node -is [System.Management.Automation.Language.StringConstantExpressionAst]
                }, $true)
            $list = @($strings | ForEach-Object { $_.Value } | Where-Object { $_ -match '^[A-Za-z][A-Za-z0-9.-]+$' } | Sort-Object -Unique)
            if ($list.Count -gt 0) {
                Write-Ok "Read $($list.Count) Graph permissions from ZeroTrustAssessment $($module.Version)."
                return $list
            }
        }
    } catch {
        Write-Verbose "Couldn't read Get-ZtGraphScope: $($_.Exception.Message)"
    }
    Write-Warning "Couldn't read the list from the ZeroTrustAssessment module. Using the built-in list of $($script:FallbackGraphPermissions.Count)."
    return $script:FallbackGraphPermissions
}

#endregion

#region Sign-in and API helpers ---------------------------------------------------------------------------------

function Connect-AdminSession {
    <#
    .SYNOPSIS
        Signs the administrator in to Microsoft Graph and Azure.
    .DESCRIPTION
        Both sign-ins are scoped to this PowerShell process only (ContextScope Process and
        Disable-AzContextAutosave), so no admin tokens are saved to disk. The function checks that the person
        signed in to the right tenant and consented to every Graph scope before anything else runs.
    .PARAMETER TenantId
        The tenant to sign in to.
    .PARAMETER DeviceCode
        Use the device code flow instead of a browser window.
    #>
    param([string] $TenantId, [bool] $DeviceCode)

    Import-Module -Name Microsoft.Graph.Authentication -ErrorAction Stop
    $graphParams = @{
        TenantId     = $TenantId
        Scopes       = $script:AdminGraphScopes
        ContextScope = 'Process'
        NoWelcome    = $true
        ErrorAction  = 'Stop'
    }
    if ($DeviceCode) { $graphParams.UseDeviceCode = $true }
    Write-Info 'Sign in to Microsoft Graph with an admin account (Privileged Role Administrator or Global Administrator).'
    Connect-MgGraph @graphParams

    $context = Get-MgContext
    if ($context.TenantId -ne $TenantId) { throw "You signed in to tenant $($context.TenantId), not $TenantId." }
    $missing = @($script:AdminGraphScopes | Where-Object { $context.Scopes -notcontains $_ })
    if ($missing.Count -gt 0) { throw "Your sign-in is missing these permissions: $($missing -join ', '). Use an account that can consent to them." }
    Write-Ok "Signed in to Microsoft Graph as $($context.Account)."

    Import-Module -Name Az.Accounts -ErrorAction Stop
    $null = Disable-AzContextAutosave -Scope Process
    try { $null = Update-AzConfig -LoginExperienceV2 Off -Scope Process } catch { Write-Verbose 'Update-AzConfig not available.' }
    $azParams = @{ Tenant = $TenantId; ErrorAction = 'Stop'; WarningAction = 'SilentlyContinue' }
    if ($DeviceCode) { $azParams.UseDeviceAuthentication = $true }
    Write-Info 'Sign in to Azure (an account that can assign roles at the Azure scope you chose).'
    $null = Connect-AzAccount @azParams
    Write-Ok "Signed in to Azure as $((Get-AzContext).Account.Id)."
}

function Disconnect-AdminSession {
    <#
    .SYNOPSIS
        Signs out of Microsoft Graph and Azure, if signed in.
    .DESCRIPTION
        Runs from the finally block, so the admin sessions end even when the script stops with an error. It only
        looks at modules this process already loaded, so it never loads one just to check.
    #>
    if (Get-Module -Name Microsoft.Graph.Authentication) {
        if (Get-MgContext) { $null = Disconnect-MgGraph -ErrorAction SilentlyContinue }
    }
    if (Get-Module -Name Az.Accounts) {
        if (Get-AzContext -ErrorAction SilentlyContinue) { $null = Disconnect-AzAccount -Scope Process -ErrorAction SilentlyContinue }
    }
}

function Invoke-Graph {
    <#
    .SYNOPSIS
        Calls Microsoft Graph and handles JSON, paging and retries.
    .DESCRIPTION
        A thin wrapper around Invoke-MgGraphRequest. It always asks for hashtable output, which works well with
        strict mode because a missing property returns $null instead of throwing.
    .PARAMETER Method
        The HTTP method.
    .PARAMETER Uri
        A relative Graph URI, for example 'v1.0/applications'. Relative URIs use the signed-in cloud's endpoint.
    .PARAMETER Body
        An object to send as the JSON request body.
    .PARAMETER All
        Follow @odata.nextLink and return every item from every page.
    .PARAMETER Retry
        How many times to retry after a failure, waiting a little longer each time. Use it straight after creating
        an object, because Entra can take a few seconds to make a new object available everywhere.
    .OUTPUTS
        System.Collections.Hashtable for a single request. With -All, each item is written to the pipeline, so
        wrap the call in @( ) to get an array, including an empty one.
    #>
    param(
        [Parameter(Mandatory)][ValidateSet('GET', 'POST', 'PATCH', 'DELETE')][string] $Method,
        [Parameter(Mandatory)][string] $Uri,
        [object] $Body,
        [switch] $All,
        [int] $Retry = 0
    )
    $request = @{ Method = $Method; Uri = $Uri; OutputType = 'HashTable'; ErrorAction = 'Stop' }
    if ($null -ne $Body) {
        $request.Body = ConvertTo-Json -InputObject $Body -Depth 20 -Compress
        $request.ContentType = 'application/json'
    }
    $attempt = 0
    while ($true) {
        try {
            if (-not $All) { return Invoke-MgGraphRequest @request }
            <# Graph returns large lists in pages. Keep following nextLink until there are no more. #>
            $items = [System.Collections.Generic.List[object]]::new()
            $next = $Uri
            while ($next) {
                $request.Uri = $next
                $page = Invoke-MgGraphRequest @request
                foreach ($item in @($page['value'])) { if ($null -ne $item) { $items.Add($item) } }
                $next = $page['@odata.nextLink']
            }
            <#
                Return the items one by one. Every caller wraps the call in @( ), which turns them back into a
                flat array, including an empty one when Graph found nothing.
            #>
            return $items.ToArray()
        } catch {
            $attempt++
            if ($attempt -gt $Retry) { throw }
            Write-Verbose "Graph $Method $Uri failed, retrying ($attempt of $Retry): $($_.Exception.Message)"
            Start-Sleep -Seconds (5 * $attempt)
        }
    }
}

function Invoke-Arm {
    <#
    .SYNOPSIS
        Calls the Azure Resource Manager REST API and throws on errors.
    .DESCRIPTION
        Invoke-AzRestMethod doesn't throw on HTTP errors by itself, so this wrapper checks the status code and
        turns any error into an exception with Azure's own error code and message.
    .PARAMETER Method
        The HTTP method.
    .PARAMETER Path
        The resource path, including the query string and api-version.
    .PARAMETER Body
        An object to send as the JSON request body.
    .PARAMETER AllowedErrorCode
        Azure error codes to treat as success, for example RoleAssignmentExists.
    .OUTPUTS
        System.Collections.Hashtable with StatusCode, Content (the parsed JSON) and ErrorCode.
    #>
    param(
        [Parameter(Mandatory)][ValidateSet('GET', 'PUT', 'DELETE')][string] $Method,
        [Parameter(Mandatory)][string] $Path,
        [object] $Body,
        [string[]] $AllowedErrorCode = @()
    )
    $request = @{ Method = $Method; Path = $Path; ErrorAction = 'Stop' }
    if ($null -ne $Body) { $request.Payload = ConvertTo-Json -InputObject $Body -Depth 10 -Compress }
    $response = Invoke-AzRestMethod @request
    $content = if ($response.Content) { $response.Content | ConvertFrom-Json -AsHashtable } else { @{} }
    if ($response.StatusCode -ge 400) {
        $code = ''; $message = $response.Content
        if ($content -is [hashtable] -and $content.ContainsKey('error')) { $code = $content.error.code; $message = $content.error.message }
        if ($AllowedErrorCode -contains $code) { return @{ StatusCode = $response.StatusCode; Content = $content; ErrorCode = $code } }
        throw "Azure request failed ($($response.StatusCode) $code): $message"
    }
    return @{ StatusCode = $response.StatusCode; Content = $content; ErrorCode = '' }
}

function ConvertTo-ODataFilter {
    <#
    .SYNOPSIS
        URL-encodes an OData $filter expression so it can go in a query string.
    .PARAMETER Expression
        The filter, for example "appId eq '00000003-0000-0000-c000-000000000000'".
    .OUTPUTS
        System.String. The encoded filter.
    #>
    param([string] $Expression)
    [uri]::EscapeDataString($Expression)
}

#endregion

#region Certificate ---------------------------------------------------------------------------------------------

function Get-CertificateKeyInfo {
    <#
    .SYNOPSIS
        Reports what kind of private key a certificate has.
    .DESCRIPTION
        Exchange Online app-only sign-in only accepts keys from a legacy CSP provider, not CNG keys, so the script
        needs to know which kind it has. It also checks whether the key can be exported, because that decides
        whether the certificate could be copied off this machine.
    .PARAMETER Certificate
        The certificate to inspect.
    .OUTPUTS
        System.Collections.Hashtable with HasPrivateKey, IsCsp, Exportable and KeySize.
    #>
    param([System.Security.Cryptography.X509Certificates.X509Certificate2] $Certificate)
    if (-not $Certificate.HasPrivateKey) { return @{ HasPrivateKey = $false; IsCsp = $false; Exportable = $false; KeySize = 0 } }
    $rsa = [System.Security.Cryptography.X509Certificates.RSACertificateExtensions]::GetRSAPrivateKey($Certificate)
    if ($null -eq $rsa) { return @{ HasPrivateKey = $false; IsCsp = $false; Exportable = $false; KeySize = 0 } }
    try {
        if ($rsa -is [System.Security.Cryptography.RSACryptoServiceProvider]) {
            return @{ HasPrivateKey = $true; IsCsp = $true; Exportable = $rsa.CspKeyContainerInfo.Exportable; KeySize = $rsa.KeySize }
        }
        $exportable = $false
        $isCsp = $false
        if ($rsa -is [System.Security.Cryptography.RSACng]) {
            $policy = $rsa.Key.ExportPolicy
            $exportable = ($policy -band [System.Security.Cryptography.CngExportPolicies]::AllowExport) -ne 0 -or
            ($policy -band [System.Security.Cryptography.CngExportPolicies]::AllowPlaintextExport) -ne 0
            <# A CSP key opened through CNG still reports its CSP provider name. #>
            $isCsp = $rsa.Key.Provider.Provider -eq $script:CspProvider
        }
        return @{ HasPrivateKey = $true; IsCsp = $isCsp; Exportable = $exportable; KeySize = $rsa.KeySize }
    } finally { $rsa.Dispose() }
}

function Find-ReusableCertificate {
    <#
    .SYNOPSIS
        Finds a certificate in the user's store that the script can keep using.
    .DESCRIPTION
        A certificate is reused only if it is already registered on the app, has the expected subject, has more
        than 30 days left, has a CSP private key of at least 2048 bits, and has the key export setting the current
        run needs. If nothing qualifies, the script creates a new certificate, which is how renewal works.
    .PARAMETER Subject
        The certificate subject to look for, for example 'CN=Assessment Service Principal'.
    .PARAMETER RegisteredThumbprint
        Thumbprints of the certificates currently on the app.
    .PARAMETER NeedExportable
        $true when SharePoint is included, because ZTA has to export the key for SharePoint.
    .OUTPUTS
        System.Security.Cryptography.X509Certificates.X509Certificate2, or $null if none qualifies.
    #>
    param([string] $Subject, [string[]] $RegisteredThumbprint, [bool] $NeedExportable)
    if (-not $RegisteredThumbprint) { return $null }
    $candidates = Get-ChildItem -Path 'Cert:\CurrentUser\My' | Where-Object {
        $_.Subject -eq $Subject -and
        $_.NotAfter -gt (Get-Date).AddDays(30) -and
        $RegisteredThumbprint -contains $_.Thumbprint
    } | Sort-Object -Property NotAfter -Descending
    foreach ($candidate in $candidates) {
        $key = Get-CertificateKeyInfo -Certificate $candidate
        if ($key.HasPrivateKey -and $key.IsCsp -and $key.KeySize -ge 2048 -and $key.Exportable -eq $NeedExportable) { return $candidate }
    }
    return $null
}

function New-AssessmentCertificate {
    <#
    .SYNOPSIS
        Creates a self-signed certificate for the app in the current user's certificate store.
    .DESCRIPTION
        The key is RSA 3072 from the Microsoft Enhanced RSA and AES Cryptographic Provider, which is a CSP provider.
        Exchange Online needs a CSP key, and this provider also supports SHA-256 signing. By default the key can't
        be exported, so the certificate can't be copied to another machine. The certificate is only for client
        authentication and is valid for a limited number of months.
    .PARAMETER Subject
        The certificate subject, for example 'CN=Assessment Service Principal'.
    .PARAMETER ValidityMonths
        How many months the certificate is valid for.
    .PARAMETER Exportable
        Make the private key exportable. Only needed for the ZTA SharePoint checks.
    .OUTPUTS
        System.Security.Cryptography.X509Certificates.X509Certificate2
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param([string] $Subject, [int] $ValidityMonths, [bool] $Exportable)
    if (-not $PSCmdlet.ShouldProcess('Cert:\CurrentUser\My', "Create certificate $Subject")) { return $null }
    $params = @{
        Subject           = $Subject
        CertStoreLocation = 'Cert:\CurrentUser\My'
        Type              = 'Custom'
        KeyAlgorithm      = 'RSA'
        KeyLength         = 3072
        HashAlgorithm     = 'SHA256'
        Provider          = $script:CspProvider
        KeySpec           = 'KeyExchange'
        KeyUsage          = 'DigitalSignature'
        KeyExportPolicy   = if ($Exportable) { 'Exportable' } else { 'NonExportable' }
        TextExtension     = @('2.5.29.37={text}1.3.6.1.5.5.7.3.2')   <# Enhanced key usage: client authentication #>
        NotBefore         = (Get-Date).AddMinutes(-10)
        NotAfter          = (Get-Date).AddMonths($ValidityMonths)
    }
    $created = New-SelfSignedCertificate @params
    <# Read it back from the store so we have a native certificate object. #>
    $certificate = Get-Item -Path ('Cert:\CurrentUser\My\{0}' -f $created.Thumbprint)
    $key = Get-CertificateKeyInfo -Certificate $certificate
    if (-not $key.HasPrivateKey) { throw 'The new certificate has no usable private key.' }
    if (-not $key.IsCsp) { Write-Warning "Couldn't confirm the key uses $($script:CspProvider). Exchange Online needs a CSP key." }
    if ($key.Exportable -ne $Exportable) { throw 'The new certificate has the wrong key export setting.' }
    return $certificate
}

#endregion

#region App registration and service principal -----------------------------------------------------------------

function Resolve-ApiPermission {
    <#
    .SYNOPSIS
        Looks up the app role ID for every permission the app needs.
    .DESCRIPTION
        Permission IDs aren't hard coded. Each permission is looked up by name on its API's service principal in
        the tenant, and only enabled application permissions are accepted. If an API's service principal doesn't
        exist in the tenant yet, which can happen with Azure Rights Management Services, it is added so the
        permission can be granted. Names that can't be found are returned separately so the plan can show them.
    .PARAMETER Api
        The APIs and permission names to look up. Each entry has Service, ResourceAppId, Name and Permissions.
    .OUTPUTS
        PSCustomObject with Resolved (one object per permission, with ResourceId and AppRoleId) and Missing
        (the names that couldn't be found).
    #>
    param([hashtable[]] $Api)
    $resolved = [System.Collections.Generic.List[object]]::new()
    $missing = [System.Collections.Generic.List[string]]::new()
    foreach ($entry in $Api) {
        $filter = ConvertTo-ODataFilter "appId eq '$($entry.ResourceAppId)'"
        $resource = @(Invoke-Graph -Method GET -Uri ('v1.0/servicePrincipals?$filter={0}&$select=id,appId,displayName,appRoles' -f $filter) -All) | Select-Object -First 1
        if ($null -eq $resource) {
            Write-Info "$($entry.Name) isn't in your tenant yet. Adding it so permissions can be granted."
            $resource = Invoke-Graph -Method POST -Uri 'v1.0/servicePrincipals' -Body @{ appId = $entry.ResourceAppId }
        }
        foreach ($permission in $entry.Permissions) {
            $role = @($resource.appRoles | Where-Object {
                    $_.value -eq $permission -and $_.isEnabled -and (@($_.allowedMemberTypes) -contains 'Application')
                }) | Select-Object -First 1
            if ($null -eq $role) { $missing.Add("$($entry.Name): $permission"); continue }
            $resolved.Add([pscustomobject]@{
                    Service       = $entry.Service
                    ResourceName  = $entry.Name
                    ResourceAppId = $entry.ResourceAppId
                    ResourceId    = $resource.id
                    Permission    = $permission
                    AppRoleId     = $role.id
                })
        }
    }
    return [pscustomobject]@{ Resolved = $resolved.ToArray(); Missing = $missing.ToArray() }
}

function Find-AssessmentApplication {
    <#
    .SYNOPSIS
        Finds the app registration from an earlier run of this script.
    .DESCRIPTION
        Looks the app up by display name. If an app with that name exists but doesn't carry this script's tag, the
        script stops rather than take over an app someone else created.
    .PARAMETER DisplayName
        The app registration name.
    .OUTPUTS
        System.Collections.Hashtable for the app, or $null if there isn't one yet.
    #>
    param([string] $DisplayName)
    <# OData escapes a single quote by doubling it. #>
    $filter = ConvertTo-ODataFilter "displayName eq '$($DisplayName.Replace("'", "''"))'"
    $found = @(Invoke-Graph -Method GET -Uri ('v1.0/applications?$filter={0}&$select=id,appId,displayName,tags,passwordCredentials' -f $filter) -All)
    if ($found.Count -gt 1) { throw "There are $($found.Count) apps called '$DisplayName'. Use -DisplayName to pick a unique name." }
    if ($found.Count -eq 0) { return $null }
    if (@($found[0]['tags']) -notcontains $script:Marker) {
        throw "An app called '$DisplayName' already exists but this script didn't create it. Use -DisplayName to pick another name."
    }
    return $found[0]
}

function Get-AppCertificate {
    <#
    .SYNOPSIS
        Lists the certificates on the app registration with their thumbprints.
    .DESCRIPTION
        Graph only returns the certificate data (the key property) when a single app is requested with
        $select=keyCredentials. The thumbprint is the SHA-1 hash of that data, which is how Windows works it out
        too, so it can be compared directly with certificates in the local store.
    .PARAMETER ApplicationObjectId
        The app registration's object ID (not the client ID).
    .OUTPUTS
        PSCustomObject per certificate with KeyId, Thumbprint, DisplayName, Type, Usage, Key, Start and End.
    #>
    param([string] $ApplicationObjectId)
    $app = Invoke-Graph -Method GET -Uri ('v1.0/applications/{0}?$select=keyCredentials' -f $ApplicationObjectId)
    foreach ($credential in @($app.keyCredentials)) {
        if ($null -eq $credential) { continue }
        $thumbprint = $null
        if ($credential.key) {
            $thumbprint = [Convert]::ToHexString([System.Security.Cryptography.SHA1]::HashData([Convert]::FromBase64String($credential.key)))
        }
        [pscustomobject]@{
            KeyId       = $credential.keyId
            Thumbprint  = $thumbprint
            DisplayName = $credential.displayName
            Type        = $credential.type
            Usage       = $credential.usage
            Key         = $credential.key
            Start       = ([datetime] $credential.startDateTime).ToUniversalTime()
            End         = ([datetime] $credential.endDateTime).ToUniversalTime()
        }
    }
}

function Set-AssessmentApplication {
    <#
    .SYNOPSIS
        Creates the app registration and service principal, or brings existing ones back in line.
    .DESCRIPTION
        The same hardened settings are applied on every run, so anything changed by hand gets put back:
          - single tenant only
          - no redirect URIs and no public client flows, because the app never signs users in
          - the service principal credential lock, so nobody can add credentials to the service principal
          - the requested permissions listed on the app, so the portal shows them as configured
        Any client secrets on the app are removed, because this identity only uses certificates.
    .PARAMETER DisplayName
        The app registration name.
    .PARAMETER Existing
        The app found by Find-AssessmentApplication, or $null to create a new one.
    .PARAMETER Permission
        The resolved permissions from Resolve-ApiPermission.
    .OUTPUTS
        PSCustomObject with ObjectId, AppId (the client ID) and ServicePrincipalId.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param([string] $DisplayName, [object] $Existing, [object[]] $Permission)
    if (-not $PSCmdlet.ShouldProcess($DisplayName, 'Create or update the app registration and service principal')) { return $null }

    <#
        requiredResourceAccess only lists the permissions on the app's API permissions page. The actual grant
        (admin consent) happens later, in Grant-ApiPermission.
    #>
    $requiredResourceAccess = @($Permission | Group-Object -Property ResourceAppId | ForEach-Object {
            @{ resourceAppId = $_.Name; resourceAccess = @($_.Group | ForEach-Object { @{ id = $_.AppRoleId; type = 'Role' } }) }
        })

    <# Hardened settings, applied on every run so drift gets corrected. #>
    $settings = @{
        signInAudience                    = 'AzureADMyOrg'
        isFallbackPublicClient            = $false
        notes                             = 'App-only identity for Zero Trust Assessment and Azure Resource Inventory. Certificate authentication only. Do not add client secrets.'
        tags                              = @($script:Marker)
        web                               = @{ redirectUris = @(); implicitGrantSettings = @{ enableAccessTokenIssuance = $false; enableIdTokenIssuance = $false } }
        publicClient                      = @{ redirectUris = @() }
        spa                               = @{ redirectUris = @() }
        requiredResourceAccess            = $requiredResourceAccess
        <#
            Stops anyone adding credentials directly to the service principal, which is a common way to
            hijack a privileged app without touching the app registration.
        #>
        servicePrincipalLockConfiguration = @{ isEnabled = $true; allProperties = $true }
    }

    if ($Existing) {
        $app = $Existing
        $null = Invoke-Graph -Method PATCH -Uri "v1.0/applications/$($app.id)" -Body $settings
        Write-Ok "Updated the app registration (client ID $($app.appId))."
    } else {
        $body = $settings.Clone()
        $body.displayName = $DisplayName
        $app = Invoke-Graph -Method POST -Uri 'v1.0/applications' -Body $body
        Write-Ok "Created the app registration (client ID $($app.appId))."
    }

    <# This identity is certificate only, so any client secret is removed. #>
    foreach ($secret in @($app.passwordCredentials)) {
        if ($null -eq $secret) { continue }
        $null = Invoke-Graph -Method POST -Uri "v1.0/applications/$($app.id)/removePassword" -Body @{ keyId = $secret.keyId }
        Write-Warning "Removed client secret '$($secret.displayName)'. This app uses certificates only."
    }

    <# A brand new app can take a few seconds to show up, hence the retries. #>
    $filter = ConvertTo-ODataFilter "appId eq '$($app.appId)'"
    $sp = @(Invoke-Graph -Method GET -Uri ('v1.0/servicePrincipals?$filter={0}&$select=id,appId' -f $filter) -All -Retry 4) | Select-Object -First 1
    <#
        appRoleAssignmentRequired stops users being able to sign in to the app. HideApp keeps it out of users'
        My Apps portal, and the integrated-app tag keeps it listed under Enterprise applications for admins.
    #>
    $spSettings = @{ appRoleAssignmentRequired = $true; tags = @('WindowsAzureActiveDirectoryIntegratedApp', 'HideApp', $script:Marker) }
    if ($null -eq $sp) {
        $body = $spSettings.Clone()
        $body.appId = $app.appId
        $sp = Invoke-Graph -Method POST -Uri 'v1.0/servicePrincipals' -Body $body -Retry 4
        Write-Ok 'Created the service principal.'
    } else {
        $null = Invoke-Graph -Method PATCH -Uri "v1.0/servicePrincipals/$($sp.id)" -Body $spSettings
        Write-Ok 'Service principal already exists.'
    }

    return [pscustomobject]@{ ObjectId = $app.id; AppId = $app.appId; ServicePrincipalId = $sp.id }
}

function Add-CertificateToApplication {
    <#
    .SYNOPSIS
        Registers the certificate's public key on the app, and removes expired certificates.
    .DESCRIPTION
        Only the public key is uploaded. The private key never leaves this machine.
        Updating keyCredentials replaces the whole list, so the other certificates that are still valid are sent
        back with it. That keeps the old certificate working during a renewal, and expired ones fall away.
    .PARAMETER ApplicationObjectId
        The app registration's object ID.
    .PARAMETER Certificate
        The certificate to register.
    #>
    param([string] $ApplicationObjectId, [System.Security.Cryptography.X509Certificates.X509Certificate2] $Certificate)
    $existing = @(Get-AppCertificate -ApplicationObjectId $ApplicationObjectId)
    $now = (Get-Date).ToUniversalTime()
    $alreadyThere = @($existing | ForEach-Object { $_.Thumbprint }) -contains $Certificate.Thumbprint
    $expired = @($existing | Where-Object { $_.End -le $now })
    if ($alreadyThere -and $expired.Count -eq 0) {
        Write-Ok "Certificate $($Certificate.Thumbprint) is already on the app."
        return
    }
    <# Updating keyCredentials replaces the whole list, so every certificate that should stay is sent back. #>
    $keep = @($existing | Where-Object { $_.End -gt $now -and $_.Key } | ForEach-Object {
            @{
                keyId         = $_.KeyId
                type          = $_.Type
                usage         = $_.Usage
                key           = $_.Key
                displayName   = $_.DisplayName
                startDateTime = $_.Start.ToString('o')
                endDateTime   = $_.End.ToString('o')
            }
        })
    $dropped = $existing.Count - $keep.Count
    if ($alreadyThere) {
        <# Only clean-up is needed: rewrite the list without the expired certificates. #>
        $null = Invoke-Graph -Method PATCH -Uri "v1.0/applications/$ApplicationObjectId" -Body @{ keyCredentials = $keep }
        Write-Ok "Certificate $($Certificate.Thumbprint) is already on the app. Removed $dropped expired certificate(s)."
        return
    }
    $new = @{
        type          = 'AsymmetricX509Cert'
        usage         = 'Verify'
        key           = [Convert]::ToBase64String($Certificate.RawData)   <# public key only #>
        displayName   = 'Assessment {0}' -f (Get-Date -Format 'yyyy-MM-dd')
        startDateTime = $Certificate.NotBefore.ToUniversalTime().ToString('o')
        endDateTime   = $Certificate.NotAfter.ToUniversalTime().ToString('o')
    }
    $null = Invoke-Graph -Method PATCH -Uri "v1.0/applications/$ApplicationObjectId" -Body @{ keyCredentials = @($keep + $new) }
    Write-Ok "Added certificate $($Certificate.Thumbprint) (valid until $($Certificate.NotAfter.ToString('d MMM yyyy')))."
    if ($keep.Count -gt 0) { Write-Info "Kept $($keep.Count) other valid certificate(s) so nothing breaks during the changeover." }
    if ($dropped -gt 0) { Write-Info "Removed $dropped expired certificate(s)." }
}

#endregion

#region Permissions and roles -----------------------------------------------------------------------------------

function Grant-ApiPermission {
    <#
    .SYNOPSIS
        Grants the application permissions to the service principal, which is the same as admin consent.
    .DESCRIPTION
        For application permissions, admin consent is an app role assignment on the service principal. The
        function adds any that are missing. If the service principal has permissions this script didn't grant, it
        warns about them but leaves them in place, so nothing is removed without a person deciding to.
    .PARAMETER ServicePrincipalId
        The service principal's object ID.
    .PARAMETER Permission
        The resolved permissions from Resolve-ApiPermission.
    #>
    param([string] $ServicePrincipalId, [object[]] $Permission)
    $current = @(Invoke-Graph -Method GET -Uri "v1.0/servicePrincipals/$ServicePrincipalId/appRoleAssignments" -All)
    $added = 0
    foreach ($item in $Permission) {
        $exists = @($current | Where-Object { $_.resourceId -eq $item.ResourceId -and $_.appRoleId -eq $item.AppRoleId }).Count -gt 0
        if ($exists) { continue }
        $body = @{ principalId = $ServicePrincipalId; resourceId = $item.ResourceId; appRoleId = $item.AppRoleId }
        $null = Invoke-Graph -Method POST -Uri "v1.0/servicePrincipals/$ServicePrincipalId/appRoleAssignments" -Body $body -Retry 4
        $added++
    }
    Write-Ok "$($Permission.Count) application permissions granted with admin consent ($added new)."

    <# Report, but don't remove, anything extra. Removing permissions should be a person's decision. #>
    $planned = @($Permission | ForEach-Object { "$($_.ResourceId)|$($_.AppRoleId)" })
    foreach ($assignment in $current) {
        if ($planned -notcontains "$($assignment.resourceId)|$($assignment.appRoleId)") {
            Write-Warning "The app also has a permission this script didn't grant ($($assignment.resourceDisplayName), role ID $($assignment.appRoleId)). Remove it if it isn't needed."
        }
    }
}

function Grant-DirectoryRole {
    <#
    .SYNOPSIS
        Assigns the Entra roles that Exchange Online and Security & Compliance PowerShell need.
    .DESCRIPTION
        Each role is checked by name before it's assigned, so a wrong template ID stops the script instead of
        granting the wrong role. The assignments are permanent and tenant wide, because unattended runs can't
        activate a role through PIM. Any other Entra roles the service principal holds are reported.
    .PARAMETER ServicePrincipalId
        The service principal's object ID.
    .PARAMETER Role
        The roles to assign. Each entry has Name and TemplateId.
    #>
    param([string] $ServicePrincipalId, [hashtable[]] $Role)
    $filter = ConvertTo-ODataFilter "principalId eq '$ServicePrincipalId'"
    $current = @(Invoke-Graph -Method GET -Uri ('v1.0/roleManagement/directory/roleAssignments?$filter={0}' -f $filter) -All)
    foreach ($item in $Role) {
        $definition = Invoke-Graph -Method GET -Uri "v1.0/roleManagement/directory/roleDefinitions/$($item.TemplateId)"
        if ($definition.displayName -ne $item.Name -or -not $definition.isBuiltIn) {
            throw "Entra role $($item.TemplateId) is '$($definition.displayName)', not '$($item.Name)'. Stopping to be safe."
        }
        $exists = @($current | Where-Object { $_.roleDefinitionId -eq $item.TemplateId -and $_.directoryScopeId -eq '/' }).Count -gt 0
        if ($exists) { Write-Ok "$($item.Name) is already assigned."; continue }
        <# directoryScopeId '/' means tenant wide, which Exchange Online needs for these roles. #>
        $body = @{ principalId = $ServicePrincipalId; roleDefinitionId = $item.TemplateId; directoryScopeId = '/' }
        $null = Invoke-Graph -Method POST -Uri 'v1.0/roleManagement/directory/roleAssignments' -Body $body -Retry 4
        Write-Ok "Assigned $($item.Name)."
    }
    $planned = @($Role | ForEach-Object { $_.TemplateId })
    foreach ($assignment in $current) {
        if ($planned -notcontains $assignment.roleDefinitionId) {
            Write-Warning "The service principal also holds another Entra role (definition ID $($assignment.roleDefinitionId)). Remove it if it isn't needed."
        }
    }
}

function Test-RoleAssignmentPermission {
    <#
    .SYNOPSIS
        Checks whether the signed-in Azure admin can create role assignments at a scope.
    .DESCRIPTION
        Asks Azure for the admin's effective permissions at the scope and looks for
        Microsoft.Authorization/roleAssignments/write, allowing for wildcards and for actions the admin's roles
        exclude. A scope the admin can't read counts as no permission.
    .PARAMETER Scope
        The full scope path to check.
    .OUTPUTS
        System.Boolean. $true if the admin can assign roles there.
    #>
    param([string] $Scope)
    $action = 'Microsoft.Authorization/roleAssignments/write'
    try {
        $response = Invoke-Arm -Method GET -Path ('{0}/providers/Microsoft.Authorization/permissions?api-version=2022-04-01' -f $Scope)
    } catch {
        Write-Verbose "Couldn't read permissions at ${Scope}: $($_.Exception.Message)"
        return $false
    }
    foreach ($permission in @($response.Content['value'])) {
        if ($null -eq $permission) { continue }
        $allowed = @($permission.actions | Where-Object { $action -like $_ }).Count -gt 0
        $excluded = @($permission.notActions | Where-Object { $action -like $_ }).Count -gt 0
        if ($allowed -and -not $excluded) { return $true }
    }
    return $false
}

function Expand-AllSubscriptionScope {
    <#
    .SYNOPSIS
        Turns the 'all' scope into the actual places the Azure roles will be assigned.
    .DESCRIPTION
        'all' means every subscription. The best place for that is the tenant root management group, because a
        role assigned there also covers subscriptions created later. Many admins can't assign roles there without
        elevated access, so if the check fails the roles go on each enabled subscription the admin can see
        instead, with a warning that new subscriptions won't be covered until the script runs again.
        Other scopes are returned unchanged.
    .PARAMETER Scope
        The scopes from Resolve-AzureScope, possibly including 'all'.
    .PARAMETER TenantId
        The tenant ID, which is also the tenant root management group's ID.
    .OUTPUTS
        System.String. One full scope path per place the roles will be assigned.
    #>
    param([string[]] $Scope, [string] $TenantId)
    foreach ($item in $Scope) {
        if ($item -ne 'all') { $item; continue }
        $root = "/providers/Microsoft.Management/managementGroups/$TenantId"
        if (Test-RoleAssignmentPermission -Scope $root) {
            Write-Ok 'You can assign roles at the tenant root management group, so every subscription is covered, including new ones.'
            $root
            continue
        }
        $subscriptions = @(Get-AzSubscription -TenantId $TenantId -WarningAction SilentlyContinue | Where-Object { $_.State -eq 'Enabled' })
        if ($subscriptions.Count -eq 0) { throw 'Your Azure account can''t see any enabled subscriptions in this tenant.' }
        Write-Warning ("You can't assign roles at the tenant root management group, so the roles will go on each of the " +
            "$($subscriptions.Count) subscriptions you can see. Subscriptions created later aren't covered until you run this script again.")
        foreach ($subscription in $subscriptions) { "/subscriptions/$($subscription.Id)" }
    }
}

function Grant-AzureRole {
    <#
    .SYNOPSIS
        Assigns the Azure read-only roles at each scope.
    .DESCRIPTION
        Each role definition is checked by name at the scope before it's assigned. Assignments are created with
        principalType set to ServicePrincipal, which stops Azure from failing while it waits for a brand new
        service principal to replicate. If the admin isn't allowed to assign roles at a scope, the error says
        which roles they need.
    .PARAMETER ServicePrincipalId
        The service principal's object ID.
    .PARAMETER Scope
        Full scope paths from Resolve-AzureScope.
    .PARAMETER Role
        The roles to assign. Each entry has Name and Id (the role definition ID).
    #>
    param([string] $ServicePrincipalId, [string[]] $Scope, [hashtable[]] $Role)
    foreach ($scopeItem in $Scope) {
        Write-Info "Scope: $scopeItem"
        try {
            $filter = ConvertTo-ODataFilter "principalId eq '$ServicePrincipalId'"
            $list = Invoke-Arm -Method GET -Path ('{0}/providers/Microsoft.Authorization/roleAssignments?$filter={1}&api-version=2022-04-01' -f $scopeItem, $filter)
            $current = @($list.Content['value'])
            foreach ($item in $Role) {
                $definition = (Invoke-Arm -Method GET -Path ('{0}/providers/Microsoft.Authorization/roleDefinitions/{1}?api-version=2022-04-01' -f $scopeItem, $item.Id)).Content
                if ($definition.properties.roleName -ne $item.Name) {
                    throw "Azure role $($item.Id) is '$($definition.properties.roleName)', not '$($item.Name)'. Stopping to be safe."
                }
                <#
                    Only an assignment at exactly this scope counts. One inherited from higher up could be
                    removed by someone else later.
                #>
                $exists = @($current | Where-Object {
                        $null -ne $_ -and $_.properties.scope -eq $scopeItem -and $_.properties.roleDefinitionId -like "*/$($item.Id)"
                    }).Count -gt 0
                if ($exists) { Write-Ok "$($item.Name) is already assigned."; continue }
                $body = @{
                    properties = @{
                        roleDefinitionId = '{0}/providers/Microsoft.Authorization/roleDefinitions/{1}' -f $scopeItem, $item.Id
                        principalId      = $ServicePrincipalId
                        principalType    = 'ServicePrincipal'
                        description      = 'Assessment service principal, read only'
                    }
                }
                <# Every role assignment needs a new GUID as its name. #>
                $path = '{0}/providers/Microsoft.Authorization/roleAssignments/{1}?api-version=2022-04-01' -f $scopeItem, [guid]::NewGuid()
                $null = Invoke-Arm -Method PUT -Path $path -Body $body -AllowedErrorCode 'RoleAssignmentExists'
                Write-Ok "Assigned $($item.Name)."
            }
        } catch {
            throw ("Couldn't assign Azure roles at {0}. You need Owner, User Access Administrator or Role Based Access Control Administrator there. " +
                "For the tenant root group, a Global Administrator may first need to turn on 'Access management for Azure resources'. Details: {1}") -f $scopeItem, $_.Exception.Message
        }
    }
}

function Set-ApplicationOwner {
    <#
    .SYNOPSIS
        Sets the owners of the app registration and the service principal.
    .DESCRIPTION
        Owners can add credentials to the app, which gives them everything the app can do, so ownership is kept to
        named people. When owners are given, they replace everyone else on both the app registration and the
        service principal. When none are given, owners are left as they are. Disabled accounts are refused, and
        accounts synced from on-premises AD get a warning.
    .PARAMETER ApplicationObjectId
        The app registration's object ID.
    .PARAMETER ServicePrincipalId
        The service principal's object ID.
    .PARAMETER Owner
        User principal names of the owners. An empty list leaves the owners unchanged.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param([string] $ApplicationObjectId, [string] $ServicePrincipalId, [string[]] $Owner)
    if (-not $PSCmdlet.ShouldProcess($ApplicationObjectId, 'Set app owners')) { return }
    $objects = @(
        @{ Type = 'applications'; Id = $ApplicationObjectId; Label = 'app registration' }
        @{ Type = 'servicePrincipals'; Id = $ServicePrincipalId; Label = 'service principal' }
    )

    if (-not $Owner -or $Owner.Count -eq 0) {
        $current = @(Invoke-Graph -Method GET -Uri ('v1.0/applications/{0}/owners?$select=id' -f $ApplicationObjectId) -All)
        Write-Info "Owners left as they are ($($current.Count) on the app registration)."
        if ($current.Count -lt 2) { Write-Warning 'ZTA flags privileged apps with fewer than two owners. Rerun with -Owner to set them.' }
        return
    }

    $desired = foreach ($upn in $Owner) {
        $user = Invoke-Graph -Method GET -Uri ('v1.0/users/{0}?$select=id,userPrincipalName,accountEnabled,onPremisesSyncEnabled' -f [uri]::EscapeDataString($upn))
        if (-not $user.accountEnabled) { throw "$upn is disabled. Pick an active account." }
        if ($user.onPremisesSyncEnabled) { Write-Warning "$upn is synced from on-premises AD. Cloud-only admin accounts are safer owners for a privileged app." }
        $user
    }
    $desiredIds = @($desired | ForEach-Object { $_.id })

    <# Add the missing owners first, then remove the others, so the object is never left without an owner. #>
    foreach ($object in $objects) {
        $current = @(Invoke-Graph -Method GET -Uri ('v1.0/{0}/{1}/owners?$select=id' -f $object.Type, $object.Id) -All)
        $currentIds = @($current | ForEach-Object { $_.id })
        foreach ($user in $desired) {
            if ($currentIds -contains $user.id) { continue }
            $ref = @{ '@odata.id' = "https://graph.microsoft.com/v1.0/directoryObjects/$($user.id)" }
            $null = Invoke-Graph -Method POST -Uri ('v1.0/{0}/{1}/owners/$ref' -f $object.Type, $object.Id) -Body $ref
        }
        foreach ($id in $currentIds) {
            if ($desiredIds -contains $id) { continue }
            $null = Invoke-Graph -Method DELETE -Uri ('v1.0/{0}/{1}/owners/{2}/$ref' -f $object.Type, $object.Id, $id)
        }
        Write-Ok "Owners of the $($object.Label): $(@($desired | ForEach-Object { $_.userPrincipalName }) -join ', ')."
    }
    if ($desired.Count -lt 2) { Write-Warning 'ZTA flags privileged apps with fewer than two owners.' }
}

#endregion

#region Install record ------------------------------------------------------------------------------------------
<#
    Everything in this region must also work in Windows PowerShell 5.1, because -Remove deletes modules and
    uninstalls PowerShell 7 from a Windows PowerShell process that has never loaded them.
#>

function Get-UserModuleRoot {
    <#
    .SYNOPSIS
        Lists the module folders this script may install into or delete from.
    .DESCRIPTION
        The current user's PowerShell 7 and Windows PowerShell module folders, and ZTA's own module folder. The
        Documents folder is looked up properly, so a Documents folder moved to OneDrive is found too.
    .OUTPUTS
        System.String. Full folder paths, which may not exist yet.
    #>
    $documents = [Environment]::GetFolderPath('MyDocuments')
    Join-Path -Path $documents -ChildPath 'PowerShell\Modules'
    Join-Path -Path $documents -ChildPath 'WindowsPowerShell\Modules'
    if ($script:ZtModuleCache) { $script:ZtModuleCache }
}

function Test-RemovablePath {
    <#
    .SYNOPSIS
        Checks that a path from the install record is inside one of the module folders from Get-UserModuleRoot.
    .DESCRIPTION
        The install record is a plain file, so a path in it is only trusted if it points inside a module folder.
        That way an edited or damaged record can't make -Remove delete anything else.
    .PARAMETER Path
        The path to check.
    .OUTPUTS
        System.Boolean
    #>
    param([string] $Path)
    if (-not $Path) { return $false }
    $full = [System.IO.Path]::GetFullPath($Path).TrimEnd('\')
    <# ZTA's module folder may be removed as a whole. The PowerShell module folders themselves never are. #>
    if ($script:ZtModuleCache -and $full.Equals([System.IO.Path]::GetFullPath($script:ZtModuleCache).TrimEnd('\'), [System.StringComparison]::OrdinalIgnoreCase)) {
        return $true
    }
    foreach ($root in (Get-UserModuleRoot)) {
        $rootFull = [System.IO.Path]::GetFullPath($root).TrimEnd('\')
        if ($full.StartsWith($rootFull + '\', [System.StringComparison]::OrdinalIgnoreCase)) { return $true }
    }
    return $false
}

function Get-ModuleVersionFolder {
    <#
    .SYNOPSIS
        Lists every installed module version folder (Modules\<Name>\<Version>) in the module folders.
    .DESCRIPTION
        Setup takes this list before and after it installs anything. The difference is exactly what setup added,
        including modules that came in as dependencies, and nothing that was already there.
    .OUTPUTS
        System.String. Full folder paths.
    #>
    foreach ($root in (Get-UserModuleRoot)) {
        if (-not (Test-Path -LiteralPath $root -PathType Container)) { continue }
        foreach ($moduleFolder in (Get-ChildItem -LiteralPath $root -Directory -ErrorAction SilentlyContinue)) {
            foreach ($versionFolder in (Get-ChildItem -LiteralPath $moduleFolder.FullName -Directory -ErrorAction SilentlyContinue)) {
                $versionFolder.FullName
            }
        }
    }
}

function Read-InstallRecord {
    <#
    .SYNOPSIS
        Reads install-record.json from the output folder.
    .PARAMETER Path
        The output folder.
    .OUTPUTS
        PSCustomObject with PowerShell7, VisualCpp and Folders, or $null if there is no record.
    #>
    param([string] $Path)
    $file = Join-Path -Path $Path -ChildPath 'install-record.json'
    if (-not (Test-Path -LiteralPath $file)) { return $null }
    $data = Get-Content -LiteralPath $file -Raw | ConvertFrom-Json
    [pscustomobject]@{
        PowerShell7 = [bool] $data.PowerShell7
        VisualCpp   = [bool] $data.VisualCpp
        Folders     = @($data.Folders | Where-Object { $_ })
    }
}

function Save-InstallRecord {
    <#
    .SYNOPSIS
        Adds items to install-record.json, the list of what setup installed on this machine.
    .DESCRIPTION
        Items are only ever added, so a rerun of setup that installs nothing new keeps the record of the first
        run. -Remove reads the record to uninstall exactly what setup installed and nothing that was already there.
    .PARAMETER Path
        The output folder.
    .PARAMETER PowerShell7
        Setup installed PowerShell 7.
    .PARAMETER VisualCpp
        Setup installed the Visual C++ Redistributable.
    .PARAMETER Folder
        Module version folders, or whole module folders, that setup created.
    #>
    param([string] $Path, [switch] $PowerShell7, [switch] $VisualCpp, [string[]] $Folder)
    $current = Read-InstallRecord -Path $Path
    $folders = [System.Collections.Generic.List[string]]::new()
    foreach ($item in @(if ($current) { $current.Folders }) + @($Folder)) {
        if ($item -and -not $folders.Contains($item)) { $folders.Add($item) }
    }
    $record = [ordered]@{
        Note          = 'Written by Install-Assessment.ps1. Lists only what setup installed, so -Remove can uninstall exactly that.'
        ScriptVersion = $script:ScriptVersion
        PowerShell7   = [bool] ($PowerShell7 -or ($current -and $current.PowerShell7))
        VisualCpp     = [bool] ($VisualCpp -or ($current -and $current.VisualCpp))
        Folders       = $folders.ToArray()
    }
    $null = New-Item -Path $Path -ItemType Directory -Force
    $record | ConvertTo-Json -Depth 3 | Set-Content -LiteralPath (Join-Path -Path $Path -ChildPath 'install-record.json') -Encoding UTF8
}

function Get-UninstallEntry {
    <#
    .SYNOPSIS
        Finds a program's entry in the Windows list of installed programs.
    .PARAMETER Pattern
        A regular expression the program's display name must match.
    .OUTPUTS
        The registry entries that match, with DisplayName, UninstallString, QuietUninstallString and PSChildName.
    #>
    param([string] $Pattern)
    $keys = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
    )
    foreach ($key in $keys) {
        Get-ItemProperty -Path $key -ErrorAction SilentlyContinue |
            Where-Object { $_.PSObject.Properties['DisplayName'] -and $_.DisplayName -match $Pattern }
    }
}

function Get-PowerShell7UninstallEntry {
    <#
    .SYNOPSIS
        Finds the installed PowerShell 7 in the list of installed programs.
    .OUTPUTS
        The registry entry, or $null.
    #>
    @(Get-UninstallEntry -Pattern '^PowerShell 7(\.\d+)*(-x64|-arm64|-x86)?$') | Select-Object -First 1
}

function Get-VisualCppUninstallEntry {
    <#
    .SYNOPSIS
        Finds the installed Visual C++ 2015 and later Redistributable for this machine's architecture.
    .OUTPUTS
        The registry entry, or $null.
    #>
    $architecture = if ($env:PROCESSOR_ARCHITECTURE -eq 'ARM64') { 'arm64' } else { 'x64' }
    @(Get-UninstallEntry -Pattern ('^Microsoft Visual C\+\+ 2015-20\d\d Redistributable \({0}\)' -f $architecture)) | Select-Object -First 1
}

function Get-AssessmentInstallPlan {
    <#
    .SYNOPSIS
        Works out what -Remove should uninstall from this machine.
    .DESCRIPTION
        With an install record, that's exactly what the record lists and still exists. Without one, setup ran with
        an older version of this script that didn't keep a record, so only the two tools, ZTA's module folder and
        the two Windows PowerShell modules older versions saved are offered. Anything else is left, because the
        script can't tell whether it installed it.
    .PARAMETER OutputPath
        The output folder holding install-record.json.
    .OUTPUTS
        PSCustomObject with FromRecord, Folders, PowerShell7 and VisualCpp.
    #>
    param([string] $OutputPath)
    $record = Read-InstallRecord -Path $OutputPath
    if ($record) {
        $folders = @($record.Folders)
    } else {
        $documents = [Environment]::GetFolderPath('MyDocuments')
        $folders = @(
            Join-Path -Path $documents -ChildPath 'PowerShell\Modules\ZeroTrustAssessment'
            Join-Path -Path $documents -ChildPath 'PowerShell\Modules\AzureResourceInventory'
            Join-Path -Path $documents -ChildPath 'WindowsPowerShell\Modules\Microsoft.Online.SharePoint.PowerShell\16.0.27612.12000'
            Join-Path -Path $documents -ChildPath 'WindowsPowerShell\Modules\AipService\3.1.0.0'
            $script:ZtModuleCache
        )
    }
    [pscustomobject]@{
        FromRecord  = [bool] $record
        Folders     = @($folders | Where-Object { (Test-RemovablePath -Path $_) -and (Test-Path -LiteralPath $_) })
        PowerShell7 = [bool] ($record -and $record.PowerShell7 -and (Get-PowerShell7UninstallEntry))
        VisualCpp   = [bool] ($record -and $record.VisualCpp -and (Get-VisualCppUninstallEntry))
    }
}

function Write-AssessmentInstallPlan {
    <#
    .SYNOPSIS
        Shows the machine part of the removal plan.
    .PARAMETER Plan
        The plan from Get-AssessmentInstallPlan.
    #>
    param([object] $Plan)
    if ($Plan.Folders.Count -eq 0) { Write-Info 'Modules:           none to remove' } elseif ($Plan.Folders.Count -gt 8) { Write-Info "Modules:           $($Plan.Folders.Count) module folders that setup installed" } else { foreach ($folder in $Plan.Folders) { Write-Info "Modules:           $folder" } }
    if ($Plan.VisualCpp) { Write-Info 'Programs:          the Visual C++ Redistributable, which setup installed' }
    if ($Plan.PowerShell7) { Write-Info 'Programs:          PowerShell 7, which setup installed' }
    if (-not $Plan.FromRecord) {
        Write-Info "There's no install record, because setup ran with an older version of this script. Only the modules"
        Write-Info 'listed above are removed. Other modules, PowerShell 7 and the Visual C++ Redistributable are left,'
        Write-Info "because the script can't tell whether it installed them."
    }
}

function Invoke-ElevatedUninstall {
    <#
    .SYNOPSIS
        Runs a program's uninstaller silently, with administrator approval.
    .PARAMETER Entry
        The program's entry from Get-UninstallEntry.
    .PARAMETER Description
        The program's name, for the messages.
    .OUTPUTS
        System.Boolean. True if it was uninstalled.
    #>
    param([object] $Entry, [string] $Description)
    $uninstallString = if ($Entry.PSObject.Properties['UninstallString']) { "$($Entry.UninstallString)" } else { '' }
    if ($Entry.PSChildName -match '^\{[0-9A-Fa-f-]{36}\}$' -and $uninstallString -match 'msiexec') {
        $file = 'msiexec.exe'
        $arguments = "/x $($Entry.PSChildName) /qn /norestart"
    } else {
        $commandLine = if ($Entry.PSObject.Properties['QuietUninstallString'] -and $Entry.QuietUninstallString) { $Entry.QuietUninstallString } else { "$uninstallString /quiet /norestart" }
        if ($commandLine -match '^\s*"([^"]+)"\s*(.*)$') { $file = $Matches[1]; $arguments = $Matches[2] } elseif ($commandLine -match '^\s*(\S+)\s*(.*)$') { $file = $Matches[1]; $arguments = $Matches[2] } else { Write-Warning "Couldn't read the uninstall command for $Description."; return $false }
    }
    Write-Info "Uninstalling $Description. Windows will ask you to approve it."
    $process = Start-Process -FilePath $file -ArgumentList $arguments -Verb RunAs -Wait -PassThru
    <# 3010 means it worked and Windows wants a restart at some point. 1605 means it was already gone. #>
    if (@(0, 1605, 3010) -contains $process.ExitCode) {
        Write-Ok "Uninstalled $Description."
        return $true
    }
    Write-Warning "Uninstalling $Description failed with exit code $($process.ExitCode)."
    return $false
}

function Remove-AssessmentInstall {
    <#
    .SYNOPSIS
        Uninstalls what setup installed on this machine.
    .DESCRIPTION
        Runs after the PowerShell 7 process that did the tenant part has exited, so no module files are in use.
        Module folders are deleted, then an emptied module name folder goes too. The Visual C++ Redistributable
        and PowerShell 7 are uninstalled with their own uninstallers. PowerShell 7 can only be removed from Windows
        PowerShell with no PowerShell 7 window open, so otherwise the script says how to finish. The install
        record is deleted once nothing is left, and kept otherwise so a second -Remove can finish the job.
    .PARAMETER Plan
        The plan from Get-AssessmentInstallPlan.
    .PARAMETER OutputPath
        The output folder holding install-record.json.
    .PARAMETER ScriptPath
        This script's path, for the message about finishing later.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param([object] $Plan, [string] $OutputPath, [string] $ScriptPath)
    if (-not $PSCmdlet.ShouldProcess('This computer', 'Remove what setup installed')) { return }
    $pending = $false
    foreach ($folder in $Plan.Folders) {
        try {
            Remove-Item -LiteralPath $folder -Recurse -Force -ErrorAction Stop
            Write-Ok "Deleted $folder."
            $parent = Split-Path -Path $folder -Parent
            if ((Test-RemovablePath -Path $parent) -and (Test-Path -LiteralPath $parent) -and -not (Get-ChildItem -LiteralPath $parent -Force)) {
                Remove-Item -LiteralPath $parent -Force -ErrorAction SilentlyContinue
            }
        } catch {
            Write-Warning "Couldn't delete $folder, probably because a PowerShell window is using it: $($_.Exception.Message)"
            $pending = $true
        }
    }
    if ($Plan.VisualCpp) {
        if (-not (Invoke-ElevatedUninstall -Entry (Get-VisualCppUninstallEntry) -Description 'the Visual C++ Redistributable')) { $pending = $true }
    }
    if ($Plan.PowerShell7) {
        $running = @(Get-Process -Name 'pwsh' -ErrorAction SilentlyContinue)
        if ($PSVersionTable.PSEdition -eq 'Core' -or $running.Count -gt 0) {
            Write-Warning 'PowerShell 7 was installed by setup, but it can''t be removed while a PowerShell 7 window is open.'
            Write-Info 'Close every PowerShell 7 window, open Windows PowerShell and run:'
            Write-Line -Text ("      powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File '{0}' -Remove" -f $ScriptPath) -Colour 'White'
            $pending = $true
        } elseif (-not (Invoke-ElevatedUninstall -Entry (Get-PowerShell7UninstallEntry) -Description 'PowerShell 7')) { $pending = $true }
    }
    if ($pending) {
        Write-Warning 'Some items are still installed. Close other PowerShell windows and run -Remove again to finish.'
        return
    }
    Remove-Item -LiteralPath (Join-Path -Path $OutputPath -ChildPath 'install-record.json') -Force -ErrorAction SilentlyContinue
    Write-Ok 'Everything setup installed on this machine is removed. Reports were left in place.'
}

function Invoke-RemovalController {
    <#
    .SYNOPSIS
        Runs -Remove in two stages: the tenant in a PowerShell 7 child process, then this machine.
    .DESCRIPTION
        The tenant part signs in with Graph and Azure modules from ZTA's module folder, and Windows won't delete
        module files that a process has loaded. So the tenant part runs in its own PowerShell 7 process, which shows
        the whole plan, including this machine's part, and asks for confirmation. When it exits, this process,
        which never loaded those modules, deletes the modules and uninstalls the programs. Works in Windows
        PowerShell 5.1 and PowerShell 7.
    .PARAMETER BoundParameter
        The parameters this script was started with ($PSBoundParameters).
    .PARAMETER OutputPath
        The output folder.
    .PARAMETER Force
        Don't ask for confirmation.
    .OUTPUTS
        System.Int32. The exit code for the script.
    #>
    param([System.Collections.IDictionary] $BoundParameter, [string] $OutputPath, [bool] $Force)
    $pwshPath = if ($PSVersionTable.PSEdition -eq 'Core' -and $PSVersionTable.PSVersion -ge $script:MinimumPowerShell) {
        (Get-Process -Id $PID).Path
    } else {
        Get-PowerShell7Path -Minimum $script:MinimumPowerShell
    }

    if ($pwshPath) {
        $code = Invoke-InPowerShell7 -PowerShellPath $pwshPath -ScriptPath $PSCommandPath -BoundParameter $BoundParameter -ExtraArgument '-Child'
        <# 10 means the person said no, or there was nothing to remove. #>
        if ($code -eq 10) { return 0 }
        if ($code -ne 0) { return $code }
        $plan = Get-AssessmentInstallPlan -OutputPath $OutputPath
    } else {
        Write-Warning "PowerShell $($script:MinimumPowerShell) isn't installed, so the tenant can't be cleaned up from here. Only this machine is checked."
        $plan = Get-AssessmentInstallPlan -OutputPath $OutputPath
        if ($plan.Folders.Count -eq 0 -and -not $plan.VisualCpp -and -not $plan.PowerShell7) {
            Write-Info 'Nothing to remove on this machine.'
            return 0
        }
        Write-Step 'Plan'
        Write-AssessmentInstallPlan -Plan $plan
        if (-not $Force -and -not (Read-YesNo -Question 'Remove all of this?' -Default $false)) {
            Write-Info 'Stopped. Nothing was removed.'
            return 0
        }
    }

    if ($plan.Folders.Count -gt 0 -or $plan.VisualCpp -or $plan.PowerShell7) {
        Write-Step 'Removing what setup installed on this machine'
        Remove-AssessmentInstall -Plan $plan -OutputPath $OutputPath -ScriptPath $PSCommandPath
    }
    return 0
}

#endregion

#region Removal --------------------------------------------------------------------------------------------------

function Get-AssessmentDirectoryRoleAssignment {
    <#
    .SYNOPSIS
        Lists the Entra role assignments held by the service principal.
    .PARAMETER ServicePrincipalId
        The service principal's object ID.
    .OUTPUTS
        PSCustomObject per assignment, with Id and Role.
    #>
    param([string] $ServicePrincipalId)
    $filter = ConvertTo-ODataFilter "principalId eq '$ServicePrincipalId'"
    foreach ($assignment in @(Invoke-Graph -Method GET -Uri ('v1.0/roleManagement/directory/roleAssignments?$filter={0}' -f $filter) -All)) {
        $known = @($script:DirectoryRoles | Where-Object { $_.TemplateId -eq $assignment.roleDefinitionId }) | Select-Object -First 1
        [pscustomobject]@{
            Id   = $assignment.id
            Role = if ($known) { $known.Name } else { "role $($assignment.roleDefinitionId)" }
        }
    }
}

function Get-AssessmentAzureRoleAssignment {
    <#
    .SYNOPSIS
        Finds the Azure role assignments held by the service principal.
    .DESCRIPTION
        Deleting a service principal doesn't delete its Azure role assignments; they stay behind as "Identity not
        found". So they're found and removed first. The search covers the scopes saved in connection-info.json, the
        tenant root management group and every subscription the admin can see. Each search also returns
        assignments above and below that scope, and duplicates are dropped. Scopes the admin can't read are skipped.
    .PARAMETER ServicePrincipalId
        The service principal's object ID.
    .PARAMETER TenantId
        The tenant ID, which is also the tenant root management group's ID.
    .PARAMETER KnownScope
        Scopes from connection-info.json, if it exists.
    .OUTPUTS
        PSCustomObject per assignment, with Id, Scope and Role.
    #>
    param([string] $ServicePrincipalId, [string] $TenantId, [string[]] $KnownScope)
    $scopes = [System.Collections.Generic.List[string]]::new()
    foreach ($scope in @($KnownScope) + @("/providers/Microsoft.Management/managementGroups/$TenantId")) {
        if ($scope -and -not $scopes.Contains($scope)) { $scopes.Add($scope) }
    }
    foreach ($subscription in @(Get-AzSubscription -TenantId $TenantId -WarningAction SilentlyContinue -ErrorAction SilentlyContinue)) {
        $path = "/subscriptions/$($subscription.Id)"
        if (-not $scopes.Contains($path)) { $scopes.Add($path) }
    }

    $found = [ordered]@{}
    $filter = ConvertTo-ODataFilter "principalId eq '$ServicePrincipalId'"
    foreach ($scope in $scopes) {
        try {
            $list = Invoke-Arm -Method GET -Path ('{0}/providers/Microsoft.Authorization/roleAssignments?$filter={1}&api-version=2022-04-01' -f $scope, $filter)
        } catch {
            Write-Verbose "Couldn't list role assignments at ${scope}: $($_.Exception.Message)"
            continue
        }
        foreach ($assignment in @($list.Content['value'])) {
            if ($null -eq $assignment -or $assignment.properties.principalId -ne $ServicePrincipalId) { continue }
            if ($found.Contains($assignment.id)) { continue }
            $roleId = ($assignment.properties.roleDefinitionId -split '/')[-1]
            $known = @($script:AzureRoles | Where-Object { $_.Id -eq $roleId }) | Select-Object -First 1
            $found[$assignment.id] = [pscustomobject]@{
                Id    = $assignment.id
                Scope = $assignment.properties.scope
                Role  = if ($known) { $known.Name } else { "role $roleId" }
            }
        }
    }
    return $found.Values
}

function Find-AssessmentLocalCertificate {
    <#
    .SYNOPSIS
        Finds this script's certificates in the current user's certificate store.
    .DESCRIPTION
        Matches certificates whose subject is the one the script uses, plus any certificate registered on the app,
        so a certificate that was renamed or imported is still found.
    .PARAMETER Subject
        The certificate subject the script uses, for example 'CN=Assessment Service Principal'.
    .PARAMETER Thumbprint
        Thumbprints of the certificates registered on the app.
    .OUTPUTS
        System.Security.Cryptography.X509Certificates.X509Certificate2
    #>
    param([string] $Subject, [string[]] $Thumbprint)
    Get-ChildItem -Path 'Cert:\CurrentUser\My' | Where-Object { $_.Subject -eq $Subject -or (@($Thumbprint) -contains $_.Thumbprint) }
}

function Remove-AssessmentAzureRole {
    <#
    .SYNOPSIS
        Deletes the service principal's Azure role assignments.
    .PARAMETER Assignment
        The assignments from Get-AssessmentAzureRoleAssignment.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param([object[]] $Assignment)
    foreach ($item in $Assignment) {
        if (-not $PSCmdlet.ShouldProcess($item.Scope, "Remove Azure role $($item.Role)")) { continue }
        $null = Invoke-Arm -Method DELETE -Path ('{0}?api-version=2022-04-01' -f $item.Id) -AllowedErrorCode 'RoleAssignmentNotFound'
        Write-Ok "Removed Azure $($item.Role) at $($item.Scope)."
    }
}

function Remove-AssessmentDirectoryRole {
    <#
    .SYNOPSIS
        Deletes the service principal's Entra role assignments.
    .PARAMETER Assignment
        The assignments from Get-AssessmentDirectoryRoleAssignment.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param([object[]] $Assignment)
    foreach ($item in $Assignment) {
        if (-not $PSCmdlet.ShouldProcess($item.Role, 'Remove Entra role assignment')) { continue }
        $null = Invoke-Graph -Method DELETE -Uri "v1.0/roleManagement/directory/roleAssignments/$($item.Id)"
        Write-Ok "Removed Entra role $($item.Role)."
    }
}

function Remove-AssessmentApplication {
    <#
    .SYNOPSIS
        Deletes the app registration, which also deletes its service principal and API permission grants.
    .DESCRIPTION
        Entra keeps a deleted app registration in Deleted applications for 30 days, where an admin can restore it
        or delete it permanently.
    .PARAMETER ApplicationObjectId
        The app registration's object ID.
    .PARAMETER DisplayName
        The app registration name, for the messages.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param([string] $ApplicationObjectId, [string] $DisplayName)
    if (-not $PSCmdlet.ShouldProcess($DisplayName, 'Delete the app registration and its service principal')) { return }
    $null = Invoke-Graph -Method DELETE -Uri "v1.0/applications/$ApplicationObjectId"
    Write-Ok "Deleted '$DisplayName' and its service principal. Entra keeps it in Deleted applications for 30 days."
}

function Remove-AssessmentCertificate {
    <#
    .SYNOPSIS
        Deletes certificates from the current user's store, together with their private keys.
    .PARAMETER Certificate
        The certificates from Find-AssessmentLocalCertificate.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param([System.Security.Cryptography.X509Certificates.X509Certificate2[]] $Certificate)
    foreach ($certificate in $Certificate) {
        $path = 'Cert:\CurrentUser\My\{0}' -f $certificate.Thumbprint
        if (-not $PSCmdlet.ShouldProcess($certificate.Thumbprint, 'Delete the certificate and its private key')) { continue }
        try {
            Remove-Item -Path $path -DeleteKey -ErrorAction Stop
            Write-Ok "Deleted certificate $($certificate.Thumbprint) and its private key."
        } catch {
            <# Fall back to removing the certificate alone if the key can't be deleted with it. #>
            Remove-Item -Path $path -ErrorAction Stop
            Write-Warning "Deleted certificate $($certificate.Thumbprint), but couldn't delete its private key: $($_.Exception.Message)"
        }
    }
}

function Remove-AssessmentOutput {
    <#
    .SYNOPSIS
        Deletes connection-info.json and the Start scripts. The Reports folder is left alone.
    .PARAMETER Path
        The output folder.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param([string] $Path)
    foreach ($name in 'connection-info.json', 'Start-ZTA.ps1', 'Start-ARI.ps1') {
        $file = Join-Path -Path $Path -ChildPath $name
        if (-not (Test-Path -LiteralPath $file)) { continue }
        if (-not $PSCmdlet.ShouldProcess($file, 'Delete')) { continue }
        Remove-Item -LiteralPath $file -Force -ErrorAction Stop
        Write-Ok "Deleted $file."
    }
}

function Invoke-AssessmentRemoval {
    <#
    .SYNOPSIS
        Removes everything this script set up, after showing the plan and getting confirmation.
    .DESCRIPTION
        Order matters: Azure role assignments go first, because they outlive a deleted service principal. Then
        the Entra role assignments, the app registration (which takes the service principal and its permission
        grants with it), the local certificates, any Azure sign-ins for the app saved on this machine, and the
        generated files. Reports are kept, because deleting tenant data should follow the retention agreed with the
        tenant owner. The plan also lists what setup installed on this machine; that part is removed afterwards by
        the process that started this one, once this one has exited and let go of the module files.
    .PARAMETER TenantId
        The tenant ID. Asked for if it's empty.
    .PARAMETER DisplayName
        The app registration name.
    .PARAMETER OutputPath
        The folder holding connection-info.json and the Start scripts.
    .PARAMETER Force
        Don't ask for confirmation.
    .PARAMETER DeviceCode
        Sign in with a device code.
    .OUTPUTS
        System.Boolean. True if the person confirmed, so the machine part should go ahead.
    #>
    [OutputType([bool])]
    param([string] $TenantId, [string] $DisplayName, [string] $OutputPath, [bool] $Force, [bool] $DeviceCode)

    Write-Step 'Settings'
    if (-not $TenantId) {
        if ($Force) { throw '-TenantId is required with -Force.' }
        $TenantId = Read-TenantId
    }
    $TenantId = $TenantId.ToLowerInvariant()
    $knownScopes = @()
    $info = $null
    $infoPath = Join-Path -Path $OutputPath -ChildPath 'connection-info.json'
    if (Test-Path -LiteralPath $infoPath) {
        $info = Get-Content -LiteralPath $infoPath -Raw | ConvertFrom-Json -AsHashtable
        if ($info['TenantId'] -eq $TenantId) { $knownScopes = @($info['AzureScopes']) } else {
            Write-Warning "connection-info.json is for tenant $($info['TenantId']), so it isn't used."
            $info = $null
        }
    }

    Add-ZtModuleCacheToPath

    <#
        Look for Azure sign-ins for the app that were saved to this Windows profile, for example by an older Start
        script or a run that was stopped. This is done before the admin signs in, while the saved sign-ins are still
        what Az.Accounts loaded from disk.
    #>
    $savedSignIns = @()
    $knownClientId = if ($info) { [string] $info['ClientId'] } else { '' }
    if ($knownClientId) {
        Import-Module -Name Az.Accounts -ErrorAction SilentlyContinue
        $savedSignIns = @(Get-AzContext -ListAvailable -ErrorAction SilentlyContinue | Where-Object { $_.Account -and $_.Account.Id -eq $knownClientId })
    }

    Write-Step 'Signing in'
    Connect-AdminSession -TenantId $TenantId -DeviceCode $DeviceCode

    Write-Step 'Finding what this script set up'
    $app = Find-AssessmentApplication -DisplayName $DisplayName
    $directoryRoles = @()
    $azureRoles = @()
    $thumbprints = @()
    if ($app) {
        $thumbprints = @(Get-AppCertificate -ApplicationObjectId $app.id | ForEach-Object { $_.Thumbprint } | Where-Object { $_ })
        $filter = ConvertTo-ODataFilter "appId eq '$($app.appId)'"
        $sp = @(Invoke-Graph -Method GET -Uri ('v1.0/servicePrincipals?$filter={0}&$select=id' -f $filter) -All) | Select-Object -First 1
        if ($sp) {
            $directoryRoles = @(Get-AssessmentDirectoryRoleAssignment -ServicePrincipalId $sp.id)
            $azureRoles = @(Get-AssessmentAzureRoleAssignment -ServicePrincipalId $sp.id -TenantId $TenantId -KnownScope $knownScopes)
        }
    }
    $certificates = @(Find-AssessmentLocalCertificate -Subject "CN=$DisplayName" -Thumbprint $thumbprints)
    $files = @('connection-info.json', 'Start-ZTA.ps1', 'Start-ARI.ps1' | Where-Object { Test-Path -LiteralPath (Join-Path -Path $OutputPath -ChildPath $_) })
    $machine = Get-AssessmentInstallPlan -OutputPath $OutputPath
    $machineItems = $machine.Folders.Count -gt 0 -or $machine.VisualCpp -or $machine.PowerShell7

    Write-Step 'Plan'
    Write-Info ('App registration:  {0}' -f $(if ($app) { "$DisplayName (client ID $($app.appId)), with its service principal" } else { 'not found in this tenant' }))
    Write-Info ('Entra roles:       {0}' -f $(if ($directoryRoles.Count) { ($directoryRoles | ForEach-Object { $_.Role }) -join ', ' } else { 'none' }))
    if ($azureRoles.Count -eq 0) { Write-Info 'Azure roles:       none found' } elseif ($azureRoles.Count -gt 6) { Write-Info "Azure roles:       $($azureRoles.Count) role assignments" } else { foreach ($item in $azureRoles) { Write-Info ('Azure roles:       {0} at {1}' -f $item.Role, $item.Scope) } }
    Write-Info ('Certificates:      {0}' -f $(if ($certificates.Count) { ($certificates | ForEach-Object { $_.Thumbprint }) -join ', ' } else { 'none on this machine' }))
    if ($savedSignIns.Count) { Write-Info ('Saved sign-ins:    {0} Azure sign-in(s) for the app on this machine' -f $savedSignIns.Count) }
    Write-Info ('Files:             {0}' -f $(if ($files.Count) { ($files | ForEach-Object { Join-Path -Path $OutputPath -ChildPath $_ }) -join ', ' } else { 'none' }))
    Write-AssessmentInstallPlan -Plan $machine
    Write-Info 'Reports are kept. Delete them yourself when the agreed retention period ends.'
    if ($app) { Write-Info "Azure role assignments on subscriptions you can't see aren't found. Check them in the Azure portal." }

    if (-not $app -and $certificates.Count -eq 0 -and $files.Count -eq 0 -and $savedSignIns.Count -eq 0 -and -not $machineItems) {
        Write-Info 'Nothing to remove.'
        return $false
    }
    if (-not $Force -and -not (Read-YesNo -Question 'Delete all of this?' -Default $false)) {
        Write-Info 'Stopped. Nothing was deleted.'
        return $false
    }

    Write-Step 'Removing'
    Remove-AssessmentAzureRole -Assignment $azureRoles
    Remove-AssessmentDirectoryRole -Assignment $directoryRoles
    if ($app) { Remove-AssessmentApplication -ApplicationObjectId $app.id -DisplayName $DisplayName }
    Remove-AssessmentCertificate -Certificate $certificates
    foreach ($context in $savedSignIns) {
        Remove-AzContext -InputObject $context -Scope CurrentUser -Force -ErrorAction SilentlyContinue
        Write-Ok 'Removed a saved Azure sign-in for the app.'
    }
    Remove-AssessmentOutput -Path $OutputPath

    Write-Line
    Write-Line -Text 'Removed from the tenant. Removing what setup installed on this machine next...' -Colour 'Green'
    return $true
}

#endregion

#region Checks and output ---------------------------------------------------------------------------------------

function Test-Setup {
    <#
    .SYNOPSIS
        Reads the whole setup back from Entra and Azure and reports anything that isn't right.
    .DESCRIPTION
        Checks the hardened app settings, that there are no secrets, that the certificate is registered, that
        every permission and role is in place, and that the local private key is the right kind. It reads
        everything fresh rather than trusting what the earlier steps reported.
    .PARAMETER App
        The object returned by Set-AssessmentApplication.
    .PARAMETER Certificate
        The certificate the app should be using.
    .PARAMETER Permission
        The resolved permissions that should be granted.
    .PARAMETER AzureScope
        The Azure scopes where the roles should be assigned.
    .OUTPUTS
        System.Int32. The number of problems found. 0 means everything checked out.
    #>
    param([object] $App, [System.Security.Cryptography.X509Certificates.X509Certificate2] $Certificate, [object[]] $Permission, [string[]] $AzureScope)
    $problems = 0

    $appNow = Invoke-Graph -Method GET -Uri ('v1.0/applications/{0}?$select=signInAudience,passwordCredentials,servicePrincipalLockConfiguration' -f $App.ObjectId)
    if ($appNow.signInAudience -eq 'AzureADMyOrg') { Write-Ok 'Single tenant only.' } else { Write-Warning "Sign-in audience is $($appNow.signInAudience)."; $problems++ }
    if (@($appNow.passwordCredentials | Where-Object { $_ }).Count -eq 0) { Write-Ok 'No client secrets.' } else { Write-Warning 'The app has client secrets.'; $problems++ }
    if ($appNow.servicePrincipalLockConfiguration -and $appNow.servicePrincipalLockConfiguration.isEnabled) { Write-Ok 'Service principal credential lock is on.' } else { Write-Warning 'Service principal credential lock is off.'; $problems++ }

    $sp = Invoke-Graph -Method GET -Uri ('v1.0/servicePrincipals/{0}?$select=passwordCredentials,keyCredentials' -f $App.ServicePrincipalId)
    if (@($sp.passwordCredentials | Where-Object { $_ }).Count -eq 0 -and @($sp.keyCredentials | Where-Object { $_ }).Count -eq 0) {
        Write-Ok 'No credentials on the service principal itself.'
    } else { Write-Warning 'The service principal has its own credentials. Remove them in Enterprise applications.'; $problems++ }

    $onApp = @(Get-AppCertificate -ApplicationObjectId $App.ObjectId | Where-Object { $_.Thumbprint -eq $Certificate.Thumbprint })
    $daysLeft = [int][math]::Floor(($Certificate.NotAfter - (Get-Date)).TotalDays)
    if ($onApp.Count -eq 1) { Write-Ok "Certificate is on the app and valid for $daysLeft more days." } else { Write-Warning 'Certificate is not on the app.'; $problems++ }

    $assigned = @(Invoke-Graph -Method GET -Uri "v1.0/servicePrincipals/$($App.ServicePrincipalId)/appRoleAssignments" -All)
    $missing = @($Permission | Where-Object { $p = $_; -not @($assigned | Where-Object { $_.resourceId -eq $p.ResourceId -and $_.appRoleId -eq $p.AppRoleId }).Count })
    if ($missing.Count -eq 0) { Write-Ok "All $($Permission.Count) application permissions are granted." } else { Write-Warning "Missing: $(@($missing | ForEach-Object { $_.Permission }) -join ', ')"; $problems++ }

    $filter = ConvertTo-ODataFilter "principalId eq '$($App.ServicePrincipalId)'"
    $roles = @(Invoke-Graph -Method GET -Uri ('v1.0/roleManagement/directory/roleAssignments?$filter={0}' -f $filter) -All)
    foreach ($role in $script:DirectoryRoles) {
        if (@($roles | Where-Object { $_.roleDefinitionId -eq $role.TemplateId }).Count) { Write-Ok "Entra role $($role.Name) is assigned." } else { Write-Warning "Entra role $($role.Name) is missing."; $problems++ }
    }

    foreach ($scopeItem in $AzureScope) {
        $azFilter = ConvertTo-ODataFilter "principalId eq '$($App.ServicePrincipalId)'"
        $list = @((Invoke-Arm -Method GET -Path ('{0}/providers/Microsoft.Authorization/roleAssignments?$filter={1}&api-version=2022-04-01' -f $scopeItem, $azFilter)).Content['value'])
        foreach ($role in $script:AzureRoles) {
            $found = @($list | Where-Object { $null -ne $_ -and $_.properties.roleDefinitionId -like "*/$($role.Id)" }).Count
            if ($found) { Write-Ok "Azure $($role.Name) is assigned at $scopeItem." } else { Write-Warning "Azure $($role.Name) is missing at $scopeItem."; $problems++ }
        }
    }

    $key = Get-CertificateKeyInfo -Certificate $Certificate
    if ($key.IsCsp) { Write-Ok 'Private key uses a CSP provider, as Exchange Online needs.' } else { Write-Warning 'Private key is not CSP. Exchange Online will reject it.'; $problems++ }
    if ($key.Exportable) { Write-Warning 'Private key is exportable (needed for SharePoint). Protect this Windows account.' } else { Write-Ok 'Private key cannot be exported from this machine.' }

    return $problems
}

function Test-AppSignIn {
    <#
    .SYNOPSIS
        Proves the certificate works by signing in as the app.
    .DESCRIPTION
        The sign-in runs in a separate PowerShell process, so it can't accidentally reuse the admin's session.
        It passes when the app gets a Graph token carrying at least one permission. A new certificate or new
        permissions can take a minute or two to start working, so it tries up to six times, 20 seconds apart.
    .PARAMETER TenantId
        The tenant ID.
    .PARAMETER ClientId
        The app's client ID.
    .PARAMETER Thumbprint
        The certificate thumbprint.
    .OUTPUTS
        System.Boolean. $true if the sign-in worked.
    #>
    param([string] $TenantId, [string] $ClientId, [string] $Thumbprint)
    $pwsh = Join-Path -Path $PSHOME -ChildPath 'pwsh.exe'
    <# The command prints the number of Graph permissions in the app's token, and nothing else. #>
    $command = "Import-Module Microsoft.Graph.Authentication; Connect-MgGraph -TenantId '$TenantId' -ClientId '$ClientId' -CertificateThumbprint '$Thumbprint' -ContextScope Process -NoWelcome -ErrorAction Stop; (Get-MgContext).Scopes.Count"
    for ($attempt = 1; $attempt -le 6; $attempt++) {
        $output = & $pwsh -NoProfile -NonInteractive -Command $command 2>$null
        $count = @($output | Where-Object { "$_" -match '^\d+$' }) | Select-Object -Last 1
        if ($LASTEXITCODE -eq 0 -and $count -and [int] $count -gt 0) {
            Write-Ok "Signed in as the app with the certificate. The token carries $count Graph permissions."
            return $true
        }
        Write-Info "Waiting for Entra to pick up the new certificate (attempt $attempt of 6)..."
        Start-Sleep -Seconds 20
    }
    Write-Warning "Couldn't sign in as the app yet. New certificates can take a few minutes. Try Start-ZTA.ps1 shortly."
    return $false
}

function Save-Output {
    <#
    .SYNOPSIS
        Writes connection-info.json, Start-ZTA.ps1 and Start-ARI.ps1.
    .DESCRIPTION
        The files hold IDs and the certificate thumbprint, which aren't secrets. The thumbprint only identifies the
        certificate; without the private key, which stays in this Windows account's store, it can't be used to sign in.
        Start-ARI.ps1 signs in with the certificate first, because ARI only accepts a certificate file and password
        itself. ARI then reuses that sign-in.
        Both Start scripts write each run to a new dated folder under Reports, pass any extra options on to the
        tool, and sign out when the run ends. After a run that worked, they pack the folder into an AES-256 zip
        with a new random password, which they show once.
    .PARAMETER Path
        The folder to write to. It is created if it doesn't exist.
    .PARAMETER Info
        The connection details to save.
    #>
    param([string] $Path, [hashtable] $Info)
    $null = New-Item -Path $Path -ItemType Directory -Force

    $Info | ConvertTo-Json -Depth 5 | Set-Content -Path (Join-Path -Path $Path -ChildPath 'connection-info.json') -Encoding utf8

    <#
        Each Start script is written below as ordinary PowerShell inside a script block, so it reads and
        highlights like the rest of this file. ConvertFrom-ScriptTemplate turns it into text, removes the
        indentation and fills in the __NAME__ placeholders. The script blocks themselves never run here.
    #>
    $values = @{
        DISPLAY_NAME    = $Info.DisplayName
        SCRIPT_VERSION  = $Info.ScriptVersion
        CREATED_UTC     = $Info.CreatedUtc
        WINDOWS_ACCOUNT = $Info.WindowsAccount
        CLIENT_ID       = $Info.ClientId
        TENANT_ID       = $Info.TenantId
        THUMBPRINT      = $Info.CertificateThumbprint
        SERVICES        = ($Info.ZtaServices | ForEach-Object { "'$_'" }) -join ', '
        MODULE_PATHS    = (@($script:AddedModulePaths) | ForEach-Object { "'" + ($_ -replace "'", "''") + "'" }) -join ', '
    }

    $zta = {
        <#
            Runs the Zero Trust Assessment as the '__DISPLAY_NAME__' service principal.
            Created by Install-Assessment.ps1 __SCRIPT_VERSION__ on __CREATED_UTC__. Contains no secrets.
            Run it in a new PowerShell 7 window, as __WINDOWS_ACCOUNT__.

            Each run writes to a new dated folder under Reports, because Invoke-ZtAssessment clears a folder that
            isn't empty, then packs it into an encrypted zip, shows the zip's password once and offers to delete
            the unencrypted folder.
            Add any Invoke-ZtAssessment options after the script name, for example:
                & '.\Start-ZTA.ps1' -Days 7 -DisableTelemetry
        #>
        $ErrorActionPreference = 'Stop'
        $reportPath = Join-Path -Path $PSScriptRoot -ChildPath ('Reports\ZTA-{0}' -f (Get-Date -Format 'yyyy-MM-dd-HHmmss'))
        $null = New-Item -Path $reportPath -ItemType Directory -Force
        <# Module folders that setup found outside PowerShell's module path. The list is usually empty. #>
        foreach ($folder in @(__MODULE_PATHS__)) {
            if (($env:PSModulePath -split [System.IO.Path]::PathSeparator) -notcontains $folder) {
                $env:PSModulePath += [System.IO.Path]::PathSeparator + $folder
            }
        }
        Import-Module ZeroTrustAssessment
        <# Keep the Azure sign-in in this window only, so no Azure token is saved to disk. #>
        $null = Disable-AzContextAutosave -Scope Process
        try {
            Connect-ZtAssessment -ClientId '__CLIENT_ID__' -TenantId '__TENANT_ID__' -Certificate '__THUMBPRINT__' -Service __SERVICES__
            Invoke-ZtAssessment -Path $reportPath @args
        } finally {
            <# Sign out and clear the cached session state as soon as the run ends. #>
            Disconnect-ZtAssessment -IncludeCleanup
        }

        <#
            Packs the run's folder into an AES-256 encrypted zip next to it, under a new random password. The
            password is shown once and not saved. The folder stays unless the person chooses to delete it below.
        #>
        $zipPath = $reportPath + '.zip'
        $zipReady = $false
        if (-not (Get-ChildItem -LiteralPath $reportPath -Recurse -File | Select-Object -First 1)) {
            Write-Warning "The run didn't write any files to $reportPath, so there's nothing to zip."
            return
        }
        try {
            <# 24 characters from 56 that are easy to tell apart, so about 139 bits, in groups of four. #>
            $alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnpqrstuvwxyz23456789'
            $password = (1..6 | ForEach-Object {
                    -join (1..4 | ForEach-Object { $alphabet[[System.Security.Cryptography.RandomNumberGenerator]::GetInt32($alphabet.Length)] })
                }) -join '-'
            <# PowerShell 7.7.1 encrypts zips itself, so no module is needed. The top folder keeps the run's name. #>
            $zipOptions = [System.IO.Compression.ZipFileCreationOptions]::new()
            $zipOptions.Password = $password.ToCharArray()
            $zipOptions.EncryptionMethod = [System.IO.Compression.ZipEncryptionMethod]::Aes256
            $zipOptions.IncludeBaseDirectory = $true
            [System.IO.Compression.ZipFile]::CreateFromDirectory($reportPath, $zipPath, $zipOptions)
            <#
                The open command is the same as the README's, with this zip's path filled in. It extracts into an
                'extracted' folder beside 'output', as the README does.
            #>
            $extractPath = Join-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -ChildPath 'extracted'
            $message = @(
                ''
                "Encrypted copy of the report: $zipPath"
                "Password: $password"
                'Send the password by a different route from the zip, for example by phone. This script doesn''t save it.'
                ''
                'To open the zip in PowerShell 7.7.1 or later, paste these lines. They ask for the password without showing it:'
                ('    $zip = ''{0}''' -f ($zipPath -replace "'", "''"))
                '    $options = [System.IO.Compression.ZipExtractionOptions]::new()'
                '    $options.Password = (Read-Host -Prompt ''Zip password'' -MaskInput).ToCharArray()'
                ('    [System.IO.Compression.ZipFile]::ExtractToDirectory($zip, ''{0}'', $options)' -f ($extractPath -replace "'", "''"))
                'Windows File Explorer can''t open it. To use Windows tar or 7-Zip instead, see "Encrypted copy of each run" in the README.'
                ''
            )
            Write-Information -MessageData ($message -join [Environment]::NewLine) -InformationAction Continue
            $zipReady = $true
        } catch {
            Remove-Item -LiteralPath $zipPath -Force -ErrorAction SilentlyContinue
            Write-Warning "Couldn't create the encrypted zip: $($_.Exception.Message) The report is still in $reportPath."
        }
        if (-not $zipReady) { return }

        <#
            Offers to delete the unencrypted folder so only the zip is left. Before asking, the zip is opened with
            the password into a temporary folder and every file is compared with the original by hash, so the
            folder is never offered for deletion unless the zip holds an exact copy. The answer defaults to no,
            and a run with no one to answer, such as a scheduled task, keeps the folder.
        #>
        $checkPath = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath ([guid]::NewGuid().ToString('N'))
        $zipMatches = $false
        try {
            $extractOptions = [System.IO.Compression.ZipExtractionOptions]::new()
            $extractOptions.Password = $password.ToCharArray()
            [System.IO.Compression.ZipFile]::ExtractToDirectory($zipPath, $checkPath, $extractOptions)
            $listFiles = {
                param($Root)
                Get-ChildItem -LiteralPath $Root -Recurse -File | ForEach-Object {
                    '{0}|{1}' -f $_.FullName.Substring($Root.Length), (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash
                }
            }
            $original = @(& $listFiles $reportPath)
            $copy = @(& $listFiles (Join-Path -Path $checkPath -ChildPath (Split-Path -Path $reportPath -Leaf)))
            $zipMatches = $original.Count -gt 0 -and -not (Compare-Object -ReferenceObject $original -DifferenceObject $copy)
        } catch {
            Write-Warning "Couldn't check the zip: $($_.Exception.Message)"
        } finally {
            Remove-Item -LiteralPath $checkPath -Recurse -Force -ErrorAction SilentlyContinue
        }
        if (-not $zipMatches) {
            Write-Warning "The zip couldn't be checked against $reportPath, so the folder is kept."
            return
        }
        if ([Console]::IsInputRedirected -or -not [Environment]::UserInteractive) {
            Write-Information -MessageData "Kept the unencrypted folder $reportPath." -InformationAction Continue
            return
        }
        Write-Information -MessageData 'The zip has been checked: it holds an exact copy of every file in the report folder.' -InformationAction Continue
        $answer = Read-Host -Prompt "Delete the unencrypted folder $reportPath and keep only the zip? (y/n) [Enter = no]"
        if ("$answer".Trim() -notmatch '^(y|yes)$') {
            Write-Information -MessageData "Kept the unencrypted folder $reportPath." -InformationAction Continue
            return
        }
        try {
            Remove-Item -LiteralPath $reportPath -Recurse -Force
            Write-Information -MessageData "Deleted $reportPath. Only the encrypted zip is left." -InformationAction Continue
        } catch {
            Write-Warning "Couldn't delete all of $reportPath, for example because a file is open: $($_.Exception.Message) Close it and delete the folder yourself."
        }
    }

    $ari = {
        <#
            Runs Azure Resource Inventory as the '__DISPLAY_NAME__' service principal.
            Created by Install-Assessment.ps1 __SCRIPT_VERSION__ on __CREATED_UTC__. Contains no secrets.
            Run it in a new PowerShell 7 window (not the one used for ZTA), as __WINDOWS_ACCOUNT__.

            Each run writes to a new dated folder under Reports, then packs it into an encrypted zip, shows the
            zip's password once and offers to delete the unencrypted folder. Add any Invoke-ARI options after the
            script name, for example:
                & '.\Start-ARI.ps1' -IncludeTags
        #>
        $ErrorActionPreference = 'Stop'
        $reportPath = Join-Path -Path $PSScriptRoot -ChildPath ('Reports\ARI-{0}' -f (Get-Date -Format 'yyyy-MM-dd-HHmmss'))
        $null = New-Item -Path $reportPath -ItemType Directory -Force
        <# Module folders that setup found outside PowerShell's module path. The list is usually empty. #>
        foreach ($folder in @(__MODULE_PATHS__)) {
            if (($env:PSModulePath -split [System.IO.Path]::PathSeparator) -notcontains $folder) {
                $env:PSModulePath += [System.IO.Path]::PathSeparator + $folder
            }
        }
        Import-Module Az.Accounts
        <# Keep the sign-in in this window only, so no Azure token is saved to disk. #>
        $null = Disable-AzContextAutosave -Scope Process
        try {
            $null = Connect-AzAccount -ServicePrincipal -Tenant '__TENANT_ID__' -ApplicationId '__CLIENT_ID__' -CertificateThumbprint '__THUMBPRINT__'
            Import-Module AzureResourceInventory
            <#
                ARI reuses the sign-in above, so no secret or certificate file is needed.
                -ErrorAction Continue keeps this script's 'Stop' setting out of ARI. Run with pwsh -File, this
                script runs at the session's top level, so ARI would otherwise see 'Stop' too and end at errors it
                only means as warnings, such as Excel not being installed for its optional chart styling. That
                left the run without its zip. Errors ARI treats as fatal still stop the script.
            #>
            Invoke-ARI -TenantID '__TENANT_ID__' -SecurityCenter -ReportDir $reportPath -ErrorAction Continue @args
        } finally {
            $null = Disconnect-AzAccount -Scope Process -ErrorAction SilentlyContinue
        }

        <#
            Packs the run's folder into an AES-256 encrypted zip next to it, under a new random password. The
            password is shown once and not saved. The folder stays unless the person chooses to delete it below.
        #>
        $zipPath = $reportPath + '.zip'
        $zipReady = $false
        if (-not (Get-ChildItem -LiteralPath $reportPath -Recurse -File | Select-Object -First 1)) {
            Write-Warning "The run didn't write any files to $reportPath, so there's nothing to zip."
            return
        }
        try {
            <# 24 characters from 56 that are easy to tell apart, so about 139 bits, in groups of four. #>
            $alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnpqrstuvwxyz23456789'
            $password = (1..6 | ForEach-Object {
                    -join (1..4 | ForEach-Object { $alphabet[[System.Security.Cryptography.RandomNumberGenerator]::GetInt32($alphabet.Length)] })
                }) -join '-'
            <# PowerShell 7.7.1 encrypts zips itself, so no module is needed. The top folder keeps the run's name. #>
            $zipOptions = [System.IO.Compression.ZipFileCreationOptions]::new()
            $zipOptions.Password = $password.ToCharArray()
            $zipOptions.EncryptionMethod = [System.IO.Compression.ZipEncryptionMethod]::Aes256
            $zipOptions.IncludeBaseDirectory = $true
            [System.IO.Compression.ZipFile]::CreateFromDirectory($reportPath, $zipPath, $zipOptions)
            <#
                The open command is the same as the README's, with this zip's path filled in. It extracts into an
                'extracted' folder beside 'output', as the README does.
            #>
            $extractPath = Join-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -ChildPath 'extracted'
            $message = @(
                ''
                "Encrypted copy of the report: $zipPath"
                "Password: $password"
                'Send the password by a different route from the zip, for example by phone. This script doesn''t save it.'
                ''
                'To open the zip in PowerShell 7.7.1 or later, paste these lines. They ask for the password without showing it:'
                ('    $zip = ''{0}''' -f ($zipPath -replace "'", "''"))
                '    $options = [System.IO.Compression.ZipExtractionOptions]::new()'
                '    $options.Password = (Read-Host -Prompt ''Zip password'' -MaskInput).ToCharArray()'
                ('    [System.IO.Compression.ZipFile]::ExtractToDirectory($zip, ''{0}'', $options)' -f ($extractPath -replace "'", "''"))
                'Windows File Explorer can''t open it. To use Windows tar or 7-Zip instead, see "Encrypted copy of each run" in the README.'
                ''
            )
            Write-Information -MessageData ($message -join [Environment]::NewLine) -InformationAction Continue
            $zipReady = $true
        } catch {
            Remove-Item -LiteralPath $zipPath -Force -ErrorAction SilentlyContinue
            Write-Warning "Couldn't create the encrypted zip: $($_.Exception.Message) The report is still in $reportPath."
        }
        if (-not $zipReady) { return }

        <#
            Offers to delete the unencrypted folder so only the zip is left. Before asking, the zip is opened with
            the password into a temporary folder and every file is compared with the original by hash, so the
            folder is never offered for deletion unless the zip holds an exact copy. The answer defaults to no,
            and a run with no one to answer, such as a scheduled task, keeps the folder.
        #>
        $checkPath = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath ([guid]::NewGuid().ToString('N'))
        $zipMatches = $false
        try {
            $extractOptions = [System.IO.Compression.ZipExtractionOptions]::new()
            $extractOptions.Password = $password.ToCharArray()
            [System.IO.Compression.ZipFile]::ExtractToDirectory($zipPath, $checkPath, $extractOptions)
            $listFiles = {
                param($Root)
                Get-ChildItem -LiteralPath $Root -Recurse -File | ForEach-Object {
                    '{0}|{1}' -f $_.FullName.Substring($Root.Length), (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash
                }
            }
            $original = @(& $listFiles $reportPath)
            $copy = @(& $listFiles (Join-Path -Path $checkPath -ChildPath (Split-Path -Path $reportPath -Leaf)))
            $zipMatches = $original.Count -gt 0 -and -not (Compare-Object -ReferenceObject $original -DifferenceObject $copy)
        } catch {
            Write-Warning "Couldn't check the zip: $($_.Exception.Message)"
        } finally {
            Remove-Item -LiteralPath $checkPath -Recurse -Force -ErrorAction SilentlyContinue
        }
        if (-not $zipMatches) {
            Write-Warning "The zip couldn't be checked against $reportPath, so the folder is kept."
            return
        }
        if ([Console]::IsInputRedirected -or -not [Environment]::UserInteractive) {
            Write-Information -MessageData "Kept the unencrypted folder $reportPath." -InformationAction Continue
            return
        }
        Write-Information -MessageData 'The zip has been checked: it holds an exact copy of every file in the report folder.' -InformationAction Continue
        $answer = Read-Host -Prompt "Delete the unencrypted folder $reportPath and keep only the zip? (y/n) [Enter = no]"
        if ("$answer".Trim() -notmatch '^(y|yes)$') {
            Write-Information -MessageData "Kept the unencrypted folder $reportPath." -InformationAction Continue
            return
        }
        try {
            Remove-Item -LiteralPath $reportPath -Recurse -Force
            Write-Information -MessageData "Deleted $reportPath. Only the encrypted zip is left." -InformationAction Continue
        } catch {
            Write-Warning "Couldn't delete all of $reportPath, for example because a file is open: $($_.Exception.Message) Close it and delete the folder yourself."
        }
    }

    $startZta = ConvertFrom-ScriptTemplate -Template $zta -RequiresVersion '7.7.1' -Value $values
    $startAri = ConvertFrom-ScriptTemplate -Template $ari -RequiresVersion '7.7.1' -Value $values
    Set-Content -Path (Join-Path -Path $Path -ChildPath 'Start-ZTA.ps1') -Value $startZta -Encoding utf8
    Set-Content -Path (Join-Path -Path $Path -ChildPath 'Start-ARI.ps1') -Value $startAri -Encoding utf8
}

function ConvertFrom-ScriptTemplate {
    <#
    .SYNOPSIS
        Turns a script block into the text of a standalone script.
    .DESCRIPTION
        Takes the script block's source text, drops the blank lines at each end, removes the indentation the
        lines share, adds a #Requires line and replaces each __NAME__ placeholder with its value. The values are
        IDs, a thumbprint, names, dates and quoted folder paths, none of which can contain a placeholder of their own.
    .PARAMETER Template
        The script block holding the script's code.
    .PARAMETER RequiresVersion
        The PowerShell version for the #Requires line.
    .PARAMETER Value
        The placeholder values, keyed by NAME without the underscores.
    .OUTPUTS
        System.String
    #>
    [OutputType([string])]
    param([scriptblock] $Template, [string] $RequiresVersion, [hashtable] $Value)
    $lines = [System.Collections.Generic.List[string]]::new()
    $lines.AddRange([string[]] ($Template.ToString() -split '\r?\n'))
    while ($lines.Count -gt 0 -and -not $lines[0].Trim()) { $lines.RemoveAt(0) }
    while ($lines.Count -gt 0 -and -not $lines[$lines.Count - 1].Trim()) { $lines.RemoveAt($lines.Count - 1) }
    $indent = ($lines | Where-Object { $_.Trim() } | ForEach-Object { $_.Length - $_.TrimStart().Length } | Measure-Object -Minimum).Minimum
    $body = foreach ($line in $lines) {
        if ($line.Length -ge $indent) { $line.Substring($indent) } else { $line.TrimStart() }
    }
    $text = (@("#Requires -Version $RequiresVersion") + @($body)) -join [Environment]::NewLine
    foreach ($key in $Value.Keys) { $text = $text.Replace("__$($key)__", [string] $Value[$key]) }
    return $text + [Environment]::NewLine
}

#endregion

#region Main ----------------------------------------------------------------------------------------------------

<#
    The steps run in this order on purpose:
      0. If this isn't PowerShell 7.7.1 or later, find or install it and run the rest of the script there.
      1. Check the machine and install modules.
      2. Collect the settings, asking only for what wasn't passed as a parameter.
      3. Sign in and read the tenant, without changing anything, to build the plan.
      4. Show the plan and wait for confirmation.
      5. Make the changes. Each step checks what's already there, so a rerun only fills the gaps.
      6. Read everything back, test a sign-in as the app, and save the Start scripts.
#>
$script:ExitCode = 0
<# Module folders that Find-InstalledModule added to the module path. Save-Output writes them into the Start scripts. #>
$script:AddedModulePaths = @()
try {
    Write-Line
    Write-Line -Text "Zero Trust Assessment and Azure Resource Inventory: service principal setup, version $($script:ScriptVersion)" -Colour 'White'
    Write-Line -Text 'Nothing in your tenant changes until you confirm the plan.' -Colour 'BrightBlack'

    <#
        -Remove runs in two stages so that module files are free to delete: see Invoke-RemovalController. The
        PowerShell 7 child it starts comes back in with -Child and does the tenant part below.
    #>
    if ($Remove -and -not $Child) {
        if ($env:OS -ne 'Windows_NT') { throw 'This script must run on Windows.' }
        $code = @(Invoke-RemovalController -BoundParameter $PSBoundParameters -OutputPath $OutputPath -Force ([bool] $Force))[-1]
        exit $code
    }

    <#
        ZTA and ARI need PowerShell 7. If this is Windows PowerShell or an older PowerShell 7, find or install a
        new enough version, run the rest of the script there, and pass its exit code back.
    #>
    if ($env:OS -eq 'Windows_NT' -and $PSVersionTable.PSVersion -lt $script:MinimumPowerShell) {
        Write-Step "Moving to PowerShell $($script:MinimumPowerShell) or later"
        Write-Info "This window is PowerShell $($PSVersionTable.PSVersion). ZTA and ARI need PowerShell $($script:MinimumPowerShell) or later."
        $pwshPath = Get-PowerShell7Path -Minimum $script:MinimumPowerShell
        if (-not $pwshPath) {
            if (-not $Force -and -not (Read-YesNo -Question 'Install PowerShell 7 now?' -Default $true)) {
                Write-Info 'Stopped. Install PowerShell 7 from https://aka.ms/powershell, then run this script again.'
                exit 1
            }
            <# An older PowerShell 7 that gets upgraded was here first, so it isn't recorded for -Remove. #>
            $hadPowerShell7 = [bool] (Get-PowerShell7Path -Minimum '7.0')
            Install-PowerShell7
            $pwshPath = Get-PowerShell7Path -Minimum $script:MinimumPowerShell
            if (-not $pwshPath) { throw 'PowerShell 7 still isn''t available after installing. Restart Windows and run this script again.' }
            <# Record it, so -Remove uninstalls it. PowerShell 7 that was already here is never recorded. #>
            if (-not $hadPowerShell7) { Save-InstallRecord -Path $OutputPath -PowerShell7 }
        }
        Write-Ok "Found PowerShell 7 at $pwshPath. Carrying on there."
        exit (Invoke-InPowerShell7 -PowerShellPath $pwshPath -ScriptPath $PSCommandPath -BoundParameter $PSBoundParameters)
    }

    Write-Step 'Checking this machine'
    Assert-Prerequisite

    if ($Remove) {
        <# Exit code 10 tells the controller not to touch this machine. Disconnect-AdminSession still runs. #>
        $result = @(Invoke-AssessmentRemoval -TenantId $TenantId -DisplayName $DisplayName -OutputPath $OutputPath -Force ([bool] $Force) -DeviceCode ([bool] $UseDeviceCode))
        if ($result.Count -eq 0 -or $result[-1] -ne $true) { $script:ExitCode = 10 }
        return
    }

    <# Setup reads the ZTA module even with -SkipModuleInstall, so this runs either way. #>
    Set-ModuleFolderOnDevice -ModuleName $script:RequiredModules

    if (-not $SkipModuleInstall) {
        <#
            List the module folders before and after installing, so the install record holds only what this run
            added, including dependencies, and nothing that was already on the machine.
        #>
        $cacheExisted = $script:ZtModuleCache -and (Test-Path -LiteralPath $script:ZtModuleCache)
        $foldersBefore = @(Get-ModuleVersionFolder)
        $moduleFoldersBefore = @($foldersBefore | ForEach-Object { Split-Path -Path $_ -Parent } | Select-Object -Unique)

        Write-Step 'Installing PowerShell modules'
        Install-RequiredModule -Name $script:RequiredModules

        Write-Step 'Installing the module versions ZTA pins'
        Install-AssessmentDependency

        Write-Step 'Checking the Visual C++ Redistributable'
        $installedVisualCpp = Install-VisualCppRuntime

        <#
            A module that wasn't installed at all before is recorded as its whole module folder, not just this
            version. ARI updates itself at the start of each run, so later versions land in the same folder and
            -Remove takes them too. For a module that was already installed, only the new version is recorded.
        #>
        $added = @(Get-ModuleVersionFolder | Where-Object { $foldersBefore -notcontains $_ } | ForEach-Object {
                $moduleFolder = Split-Path -Path $_ -Parent
                if ($moduleFoldersBefore -contains $moduleFolder) { $_ } else { $moduleFolder }
            } | Select-Object -Unique)
        if (-not $cacheExisted -and $script:ZtModuleCache) {
            <# Setup created ZTA's module folder, so the whole folder is recorded instead of each version in it. #>
            $cachePrefix = $script:ZtModuleCache.TrimEnd('\') + '\'
            $added = @($added | Where-Object { -not $_.StartsWith($cachePrefix, [System.StringComparison]::OrdinalIgnoreCase) }) + @($script:ZtModuleCache)
        }
        Save-InstallRecord -Path $OutputPath -Folder $added -VisualCpp:([bool] $installedVisualCpp)
        Write-Ok 'Recorded what setup installed in install-record.json, so -Remove can uninstall it later.'
    }
    Add-ZtModuleCacheToPath

    Write-Step 'Settings'
    if (-not $Force) { Write-Info 'Press Enter at any question to use the default shown in [Enter = ...].' }
    if (-not $TenantId) {
        if ($Force) { throw '-TenantId is required with -Force.' }
        $TenantId = Read-TenantId
    }
    $TenantId = $TenantId.ToLowerInvariant()

    <# Only ask questions for settings that weren't passed in. -Force means never ask. #>
    $includeSpo = [bool] $IncludeSharePoint
    if (-not $PSBoundParameters.ContainsKey('IncludeSharePoint') -and -not $Force) {
        Write-Question -Title 'SharePoint checks' -Line @(
            'ZTA''s SharePoint checks need Sites.FullControl.All (full control of every site) and an exportable key.'
            'Leave them out unless you need them.'
        )
        $includeSpo = Read-YesNo -Question 'Include the SharePoint checks?' -Default $false
    }

    if (-not $AzureScope) { $AzureScope = if ($Force) { @('all') } else { Read-AzureScope } }
    $azureScopes = @(Resolve-AzureScope -Scope $AzureScope -TenantId $TenantId)

    if (-not $PSBoundParameters.ContainsKey('Owner') -and -not $Force) { $Owner = Read-Owner }

    $ztaServices = @('Graph', 'Azure', 'ExchangeOnline', 'SecurityCompliance', 'AipService')
    if ($includeSpo) { $ztaServices += 'SharePointOnline' }
    $subject = "CN=$DisplayName"

    Write-Step 'Working out the Graph permissions ZTA needs'
    $graphPermissions = @(Get-ZtGraphPermission)
    $apis = @(@{ Service = 'Graph'; ResourceAppId = '00000003-0000-0000-c000-000000000000'; Name = 'Microsoft Graph'; Permissions = $graphPermissions })
    $apis += @($script:OtherApiPermissions | Where-Object { $ztaServices -contains $_.Service })

    Write-Step 'Signing in'
    Connect-AdminSession -TenantId $TenantId -DeviceCode ([bool] $UseDeviceCode)

    <#
        Everything up to the confirmation only reads from the tenant. The one exception is Resolve-ApiPermission
        adding a Microsoft API's service principal if the tenant doesn't have it yet, which changes no access.
    #>
    Write-Step 'Checking your tenant'
    $plan = Resolve-ApiPermission -Api $apis
    foreach ($item in $plan.Missing) { Write-Warning "Not available in your tenant, skipped: $item" }
    $azureScopes = @(Expand-AllSubscriptionScope -Scope $azureScopes -TenantId $TenantId | Select-Object -Unique)
    $existingApp = Find-AssessmentApplication -DisplayName $DisplayName
    $registered = if ($existingApp) { @(Get-AppCertificate -ApplicationObjectId $existingApp.id | ForEach-Object { $_.Thumbprint }) } else { @() }
    <# Reuse the current certificate if it has more than 30 days left. Otherwise a new one is made below. #>
    $certificate = Find-ReusableCertificate -Subject $subject -RegisteredThumbprint $registered -NeedExportable $includeSpo

    Write-Step 'Plan'
    Write-Info ('App registration:  {0} ({1})' -f $DisplayName, $(if ($existingApp) { 'update existing' } else { 'create new' }))
    Write-Info ('Certificate:       {0}' -f $(if ($certificate) { "reuse $($certificate.Thumbprint), valid until $($certificate.NotAfter.ToString('d MMM yyyy'))" } else { "new, valid $CertificateValidityMonths months, key " + $(if ($includeSpo) { 'exportable' } else { 'not exportable' }) }))
    $plan.Resolved | Group-Object -Property ResourceName | ForEach-Object {
        $names = @($_.Group | ForEach-Object { $_.Permission })
        $shown = if ($names.Count -gt 3) { "$($names.Count) permissions" } else { $names -join ', ' }
        Write-Info ('API permissions:   {0}: {1}' -f $_.Name, $shown)
    }
    Write-Info ('Entra roles:       {0}' -f (($script:DirectoryRoles | ForEach-Object { $_.Name }) -join ', '))
    Write-Info ('Azure roles:       {0}' -f (($script:AzureRoles | ForEach-Object { $_.Name }) -join ', '))
    if ($azureScopes.Count -gt 5) {
        Write-Info "                   on $($azureScopes.Count) subscriptions"
    } else {
        foreach ($scopeItem in $azureScopes) { Write-Info "                   at $scopeItem" }
    }
    Write-Info ('Owners:            {0}' -f $(if ($Owner) { $Owner -join ', ' } else { 'leave as they are' }))
    if ($includeSpo) { Write-Warning 'SharePoint is included: Sites.FullControl.All is a broad permission and the key will be exportable.' }

    if (-not $Force) {
        if (-not (Read-YesNo -Question 'Go ahead?' -Default $true)) {
            Write-Info 'Stopped. Nothing was changed.'
            return
        }
    }

    <# From here on the script makes changes. #>
    Write-Step 'Certificate'
    if ($certificate) {
        Write-Ok "Reusing certificate $($certificate.Thumbprint)."
    } else {
        $certificate = New-AssessmentCertificate -Subject $subject -ValidityMonths $CertificateValidityMonths -Exportable $includeSpo
        Write-Ok "Created certificate $($certificate.Thumbprint) in your user certificate store."
    }

    Write-Step 'App registration and service principal'
    $app = Set-AssessmentApplication -DisplayName $DisplayName -Existing $existingApp -Permission $plan.Resolved
    Add-CertificateToApplication -ApplicationObjectId $app.ObjectId -Certificate $certificate

    Write-Step 'API permissions'
    Grant-ApiPermission -ServicePrincipalId $app.ServicePrincipalId -Permission $plan.Resolved

    Write-Step 'Entra roles'
    Grant-DirectoryRole -ServicePrincipalId $app.ServicePrincipalId -Role $script:DirectoryRoles

    Write-Step 'Azure roles'
    Grant-AzureRole -ServicePrincipalId $app.ServicePrincipalId -Scope $azureScopes -Role $script:AzureRoles

    Write-Step 'Owners'
    Set-ApplicationOwner -ApplicationObjectId $app.ObjectId -ServicePrincipalId $app.ServicePrincipalId -Owner $Owner

    Write-Step 'Checking the result'
    $problems = Test-Setup -App $app -Certificate $certificate -Permission $plan.Resolved -AzureScope $azureScopes
    $signedIn = Test-AppSignIn -TenantId $TenantId -ClientId $app.AppId -Thumbprint $certificate.Thumbprint

    Write-Step 'Saving'
    $info = @{
        DisplayName           = $DisplayName
        TenantId              = $TenantId
        ClientId              = $app.AppId
        ApplicationObjectId   = $app.ObjectId
        ServicePrincipalId    = $app.ServicePrincipalId
        CertificateThumbprint = $certificate.Thumbprint
        CertificateSubject    = $certificate.Subject
        CertificateExpiresUtc = $certificate.NotAfter.ToUniversalTime().ToString('o')
        WindowsAccount        = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name
        ZtaServices           = $ztaServices
        AzureScopes           = $azureScopes
        CreatedUtc            = (Get-Date).ToUniversalTime().ToString('yyyy-MM-dd HH:mm') + ' UTC'
        ScriptVersion         = $script:ScriptVersion
    }
    Save-Output -Path $OutputPath -Info $info
    Write-Ok "Saved connection-info.json, Start-ZTA.ps1 and Start-ARI.ps1 to $OutputPath"

    Write-Line
    if ($problems -eq 0 -and $signedIn) {
        Write-Line -Text 'All done.' -Colour 'Green'
    } else {
        Write-Line -Text "Finished with $problems problem(s). Read the warnings above, fix them, then run this script again." -Colour 'Yellow'
    }
    <#
        The same commands as the README. -Command "& '...'" runs each Start script in its own scope, so its 'Stop'
        error setting stays inside the script. With -File, the script runs at the session's top level and the
        setting reaches the modules too, which made ARI end at warnings and skip the zip.
    #>
    $runCommand = { param($Name) "      pwsh -NoProfile -ExecutionPolicy RemoteSigned -Command `"& '{0}'`"" -f ((Join-Path -Path $OutputPath -ChildPath $Name) -replace "'", "''") }
    Write-Line
    Write-Line -Text '  To run the Zero Trust Assessment, paste this into PowerShell. It opens its own clean session:'
    Write-Line -Text (& $runCommand -Name 'Start-ZTA.ps1') -Colour 'White'
    Write-Line -Text '  To run Azure Resource Inventory:'
    Write-Line -Text (& $runCommand -Name 'Start-ARI.ps1') -Colour 'White'
    Write-Line
    Write-Line -Text "  Each run saves its report to a new dated folder in $(Join-Path -Path $OutputPath -ChildPath 'Reports')."
    Write-Line -Text '  It also saves an encrypted zip of that folder and shows the password once, so copy it when the run ends.'
    Write-Line -Text "  The certificate expires on $($certificate.NotAfter.ToString('d MMMM yyyy')). Run this script again in the last 30 days to renew it."
    Write-Line
} catch {
    <# Show a short message for the person running the script. The full error record is in -Verbose output. #>
    Write-Line
    Write-Line -Text "Setup stopped: $($_.Exception.Message)" -Colour 'Red'
    Write-Line -Text 'You can fix the problem and run the script again. It picks up where it left off.' -Colour 'Red'
    Write-Verbose ($_ | Out-String)
    exit 1
} finally {
    <# Always sign out, even after an error, so no admin session is left open. #>
    Disconnect-AdminSession
}

<#
    Report the result explicitly. Child processes started earlier may have left a non-zero $LASTEXITCODE behind.
    It's 0, or 10 when -Remove stopped without removing anything.
#>
exit $script:ExitCode

#endregion
