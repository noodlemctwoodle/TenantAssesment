# Assessment Launcher: install and run guide

Assessment Launcher sets up one certificate-only sign-in for the Microsoft Zero Trust Assessment (ZTA) and Azure Resource Inventory (ARI), runs them, and saves each run's report in an encrypted zip.

## Contents

- [Overview](#overview)
- [Before you start](#before-you-start)
- [Step 1: Prepare the machine](#step-1-prepare-the-machine)
- [Step 2: Set up the service principal](#step-2-set-up-the-service-principal)
- [Step 3: Run the assessment and the inventory](#step-3-run-the-assessment-and-the-inventory)
- [Step 4: Review the results](#step-4-review-the-results)
- [Step 5: Clean up](#step-5-clean-up)
- [Data security](#data-security)
- [Troubleshooting](#troubleshooting)
- [Advanced (optional): install, connect and run by hand](#advanced-optional-install-connect-and-run-by-hand)
  - [Prepare the machine by hand](#prepare-the-machine-by-hand)
  - [Install the modules by hand](#install-the-modules-by-hand)
  - [Connect to the tenant](#connect-to-the-tenant)
  - [Run the assessment and the inventory](#run-the-assessment-and-the-inventory)
- [Permissions reference](#permissions-reference)
- [Microsoft Learn references](#microsoft-learn-references)

## Overview

The Zero Trust Assessment is a PowerShell module that reads a Microsoft 365 and Azure tenant's configuration. It scores the configuration against Microsoft's Zero Trust recommendations across seven pillars: Identity, Devices, Network, Data, Infrastructure, SecOps and AI. Everything it does is read-only, and the output is an HTML report plus a local export of the tenant data it collected.

Azure Resource Inventory (ARI) is a PowerShell module that lists every Azure resource the account can read, across subscriptions, in an Excel workbook. It also draws the network topology as a draw.io diagram, and can add Security Center findings, Azure Advisor recommendations and costs. ARI is read-only too.

This guide covers ZTA v3.1.0 and ARI v3.6.16 on Windows.

- **Run time:** from under an hour to several hours, depending on tenant size and throttling. It collects up to 30 days of sign-in logs by default. ARI takes from a couple of minutes for a small environment to 30 minutes or more for a large one.
- **Two ways to sign in:** interactive, where a named admin signs in (best for a one-off assessment), or app-only with a certificate (best for repeat runs). The setup script in Step 2 sets up app-only sign-in for both tools. Interactive sign-in is in the Advanced section.
- **Support:** both are community projects maintained by Microsoft employees. Neither is an official Microsoft product, and neither has a Microsoft support agreement.

The output contains sensitive tenant data, including users, sign-in logs, admin role assignments and security configuration, and ARI's workbook maps the whole Azure estate. Read [Data security](#data-security) before you run it.

## Before you start

Get these sorted before the day of the run. Most delays come from roles and consent, not from the install.

- [ ] **Approval to collect the data.** The tenant owner has agreed to the assessment and the inventory, where the output will be stored, who can see it, and when it will be deleted. See [Data security](#data-security).
- [ ] **A way for both tools to sign in.** Pick one:
  - **A service principal (recommended).** One certificate-only identity runs both tools, and the [setup script in Step 2](#step-2-set-up-the-service-principal) creates it. Running the script once needs an Entra admin with Privileged Role Administrator or Global Administrator, and an Azure admin with Owner, User Access Administrator or Role Based Access Control Administrator at the subscriptions or management group in scope. See [App-only (certificate) permissions](#app-only-certificate-permissions).
  - **A named run account (interactive).** Global Reader must be active, because ZTA refuses to run without an active Global Reader or Global Administrator role; if the role is PIM-eligible, activate it before you connect. The account also needs Security Reader, Attribute Assignment Reader, and SharePoint Administrator; see [Roles for the interactive account](#roles-for-the-interactive-account). On the first run, an admin must grant Graph consent: Cloud Application Administrator, Application Administrator, Privileged Role Administrator or Global Administrator.
- [ ] **Azure roles on every subscription you want covered**, for the service principal or the run account: Reader for both tools, plus Security Reader for ARI's Security Center data and Cost Management Reader for its cost data. The setup script assigns all three to the service principal.
- [ ] **Subscription tags** for the ZTA Infrastructure pillar: tag name `ZeroTrustAssessment`, value `Infrastructure`.
- [ ] **A clean machine**, ideally a dedicated Windows VM, with an encrypted disk and enough free space for the export, which grows with tenant size and sign-in volume. The setup script needs Windows.
- [ ] **The tenant ID**, a GUID, so you sign in to the right tenant. Interactive ZTA sign-in also accepts the tenant's verified domain.

## Step 1: Prepare the machine

Use a Windows machine, ideally a dedicated VM. ZTA and ARI need PowerShell 7.7.1 or later and the Visual C++ Redistributable, but you don't need to install them yourself: the setup script in Step 2 installs whichever is missing and records it, so Step 5 can remove it again. Anything that was already installed is left alone.

If OneDrive backs up your Documents folder, PowerShell 7's module folder (`Documents\PowerShell\Modules`) is in OneDrive too, and with Files On-Demand its files can be online-only. PowerShell then has to download each file as it reads it, and ZTA alone is about 140 MB in more than 900 files. The setup script sets that folder to "Always keep on this device" and waits up to 15 minutes for OneDrive to download the ZTA and ARI files before it carries on.

To see whether PowerShell 7 is already installed, open a new terminal and run this. If it reports a version older than 7.7.1, or says pwsh isn't recognised, the script will install it:

```powershell
pwsh -NoProfile -Command '$PSVersionTable.PSVersion'
```

Next, run the [setup script in Step 2](#step-2-set-up-the-service-principal). To sign in as a named admin, use the [Advanced section](#advanced-optional-install-connect-and-run-by-hand) near the end instead.

## Step 2: Set up the service principal

`Install-Assessment.ps1` does the setup for you. It installs the modules with their pinned dependencies, creates one certificate-only service principal that runs both this assessment and Azure Resource Inventory (ARI), and writes a script to run each tool. To sign in as a named admin instead, use the [Advanced section](#advanced-optional-install-connect-and-run-by-hand) near the end.

The script shows you the plan before it changes anything in the tenant. At the end it checks the result and tests a sign-in with the certificate. It's safe to run again, because a rerun only adds what's missing.

**You need:**

- An Entra account with Privileged Role Administrator or Global Administrator.
- An Azure account with Owner, User Access Administrator or Role Based Access Control Administrator at the scope you choose. By default the script covers all subscriptions by assigning the roles at the tenant root management group, which also covers subscriptions created later. If you can't assign roles there, it uses each subscription you can see instead. To get tenant root access, a Global Administrator can turn on *Access management for Azure resources* in Entra.
- To run it as the Windows account that will run the assessments, because the certificate belongs to that account.
- Administrator approval on the machine if PowerShell 7.7.1 or the Visual C++ Redistributable is missing.

**Step by step.** Paste each block into the same Windows PowerShell window, in order.

1. Allow scripts in this window. Windows blocks scripts by default, which shows up as `running scripts is disabled on this system`. This setting lasts until you close the window, needs no administrator rights and doesn't change the machine.

```powershell
Set-ExecutionPolicy -Scope Process -ExecutionPolicy RemoteSigned -Force
```

2. Check the execution policy. `Process` should show `RemoteSigned`. If `MachinePolicy` or `UserPolicy` shows anything other than `Undefined`, Group Policy controls scripts on this machine: see [Troubleshooting](#troubleshooting).

```powershell
Get-ExecutionPolicy -List
```

3. Copy the script into `C:\AssessmentLauncher` and unblock it. Paste the block, and when it asks, paste the full path of the `Install-Assessment.ps1` you saved. To get the path, right-click the file in File Explorer and choose **Copy as path** (on Windows 10, hold Shift while you right-click). Keep `C:\AssessmentLauncher` on a local disk, not a shared, network or synced folder, because the script saves its output and reports next to itself.

If you already set up from `C:\TenantAssessment` (the folder name this guide used before), keep using that folder: copy the new script there instead, and use it in place of `C:\AssessmentLauncher` in the commands below. Its `output` folder, reports and `install-record.json` stay where they are, and `-Remove` must be run from that folder.

```powershell
& {
    $ErrorActionPreference = 'Stop'
    $source = (Read-Host -Prompt 'Full path to Install-Assessment.ps1').Trim().Trim('"')
    New-Item -Path C:\AssessmentLauncher -ItemType Directory -Force | Out-Null
    Copy-Item -LiteralPath $source -Destination C:\AssessmentLauncher\Install-Assessment.ps1 -Force
    Unblock-File -Path C:\AssessmentLauncher\Install-Assessment.ps1
    Get-Item -Path C:\AssessmentLauncher\Install-Assessment.ps1
}
```

4. Run the setup. If PowerShell 7.7.1 or the Visual C++ Redistributable is missing, the script installs it first, and Windows asks you to approve. It then carries on in its own clean PowerShell 7 session with the same execution policy.

```powershell
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File C:\AssessmentLauncher\Install-Assessment.ps1
```

It asks for the tenant ID, whether to include SharePoint (default no), the Azure scope (press Enter to cover all subscriptions) and the app's owners (optional: press Enter to leave them as they are; ZTA flags privileged apps with fewer than two owners). You sign in twice, once for Microsoft Graph and once for Azure. Check the plan, then type `y`.

To skip the tenant ID question, replace the zeros with your tenant ID and paste this instead. The script still asks the other questions, and pressing Enter accepts each default.

```powershell
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -Command "& 'C:\AssessmentLauncher\Install-Assessment.ps1' -TenantId '00000000-0000-0000-0000-000000000000'"
```

**What the script sets up:**

| Item | What the script sets up |
| --- | --- |
| Modules | ZeroTrustAssessment, AzureResourceInventory, the exact dependency versions ZTA pins and PSResourceGet 1.1.0 or later if it's older, for the current user. It also installs PowerShell 7.7.1 and the Visual C++ Redistributable if they're missing. |
| Certificate | Self-signed, RSA 3072, SHA-256, valid for 6 months, in the current Windows user's certificate store. The private key can't be exported unless you include SharePoint. |
| App registration | `Assessment Service Principal`: single tenant, no client secrets, no redirect URIs, service principal credential lock on |
| API permissions | The Application permissions in [App-only (certificate) permissions](#app-only-certificate-permissions), with admin consent. The Graph list comes from `Get-ZtGraphScope`. |
| Entra roles | Global Reader, Security Reader |
| Azure roles | Reader, Security Reader and Cost Management Reader at the scope you choose. The last two are for ARI. |
| SharePoint | Optional. Adds `Sites.FullControl.All` and makes the private key exportable. |

## Step 3: Run the assessment and the inventory

Run each tool when you're ready, from a new PowerShell window, as the same Windows account that ran the setup. Each command starts its own clean session, signs in with the certificate, and signs out and clears its cached state when it finishes, even after an error.

1. Run the Zero Trust Assessment. Each run saves its report to a new dated folder in `C:\AssessmentLauncher\output\Reports`, which you should treat as Highly Confidential. When the run finishes, the script also saves an encrypted zip of that folder and shows the zip's password once (see [Encrypted copy of each run](#encrypted-copy-of-each-run)).

```powershell
pwsh -NoProfile -ExecutionPolicy RemoteSigned -Command "& 'C:\AssessmentLauncher\output\Start-ZTA.ps1' -Days 7 -DisableTelemetry"
```

`-Days 7` and `-DisableTelemetry` are optional. Anything after the script name goes to `Invoke-ZtAssessment`, so the options in the Advanced section's run steps work here too.

2. Run Azure Resource Inventory the same way. It saves its workbook and diagram to a new dated folder in the same Reports folder, plus an encrypted zip of that folder with its own password.

```powershell
pwsh -NoProfile -ExecutionPolicy RemoteSigned -Command "& 'C:\AssessmentLauncher\output\Start-ARI.ps1'"
```

When both have finished, review the results as described in Step 4.

### Renew the certificate

The certificate lasts 6 months. In its last 30 days, repeat steps 1 and 4 of Step 2 in a new window. The script adds a new certificate alongside the old one and updates the Start scripts, so nothing breaks during the changeover.

## Step 4: Review the results

### Zero Trust Assessment output

The report opens in your browser when the run finishes. Each run of `Start-ZTA.ps1` writes to a new dated folder, `C:\AssessmentLauncher\output\Reports\ZTA-<date and time>`. If you ran ZTA by hand, it's the `-Path` folder you chose. Inside that folder:

| File or folder | What it is | Sensitivity |
| --- | --- | --- |
| `ZeroTrustAssessmentReport.html` | The main report | High: tenant configuration and findings |
| `ZeroTrustAssessmentReport-classic.html` | The older report layout | High |
| `zt-export/` | Raw exported tenant data, including users, sign-ins, devices, apps, service principals and role assignments | Very high: contains personal data |
| `zt-export/db/zt.db` | DuckDB database built from the export | Very high |
| `zt-export/ZeroTrustAssessmentReport.json` | Results as JSON | High |
| `zt-export/ZeroTrustWorkshop.json` | File for importing into the [Zero Trust Workshop](https://aka.ms/ztworkshop) | High |
| `zt-export/logs/<run>/` | Per-run progress logs, plus per-test logs that can include query text | Medium to high |
| `log/` | Support package, only when `-ExportLog` is used | High |

When you read the report:

- **Check the skipped and errored tests, not just pass and fail.** A skip means part of the tenant wasn't assessed, usually because of a missing role, licence, service connection, or a check that can't run with app-only sign-in. It isn't a pass.
- **An empty Infrastructure pillar** means no subscriptions carry the tag, or the account can't read them. It doesn't mean they passed.

To regenerate the report without collecting the data again, connect by hand (see Advanced) and run Invoke-ZtAssessment with `-Resume` against that run's folder. The Start scripts always start a new folder.

### Azure Resource Inventory output

Each run of `Start-ARI.ps1` writes to a new dated folder, `C:\AssessmentLauncher\output\Reports\ARI-<date and time>`. If you ran ARI by hand, it's the `-ReportDir` folder, or `C:\AzureResourceInventory` if you didn't set one. Inside that folder:

| File or folder | What it is | Sensitivity |
| --- | --- | --- |
| `AzureResourceInventory_Report_<date>.xlsx` | The inventory workbook, with a sheet per resource type | High: every resource ARI can read, with names, configuration, network layout and IP addresses |
| `AzureResourceInventory_Diagram_<date>.xml` | The network topology diagram. Open it at [draw.io](https://draw.io). | High |
| `DiagramCache/`, `ReportCache/` | Working files ARI builds the report from | High |

When you read the workbook, a missing resource usually means the account can't read it, it's outside the subscriptions or management group you scoped, or it's too new for Azure Resource Graph to show yet.

### Encrypted copy of each run

When a run works, `Start-ZTA.ps1` and `Start-ARI.ps1` pack its folder into a zip with the same name next to it, `Reports\ZTA-<date and time>.zip` or `Reports\ARI-<date and time>.zip`. At the end of the run they print the zip's path, a new password for it, and the command to open it with that path filled in.

- The zip is encrypted with AES-256. The password is 24 random characters in six groups of four, about 139 bits, and the hyphens between the groups are part of it. Each run gets its own password.
- The script shows the password once and doesn't save it. Copy it before you close the window, and send it by a different route from the zip, for example by phone. Never put it in the same email or chat.
- The zip holds the whole folder, including ZTA's `zt-export` data or ARI's caches. Its file names can be listed without the password, because zip encryption covers only the contents of each file.
- Windows File Explorer can't open AES-encrypted zip files. Open the zip from a terminal as shown below, or with 7-Zip. Once extracted, the files open as normal.
- After showing the password, the script asks whether to delete the unencrypted folder and keep only the zip. Press Enter or answer `n` to keep the folder, so you can still read the report on this machine; answer `y` to delete it. Before asking, the script opens the zip with the password and checks that it holds an exact copy of every file. If that check fails, or the script runs with no one to answer, the folder is kept. To delete a kept folder later, see [Retention and deletion](#retention-and-deletion).
- If you delete the folder, the zip and its password are the only copy of the report. Keep the password until the zip has been opened where it's needed.

The Start scripts encrypt the zip with PowerShell 7.7.1 itself, so no extra module is needed. If the zip step fails, for example because a file is still open, the warning says why, and the results are still in the folder.

To open the zip in PowerShell 7.7.1 or later, paste the lines the Start script printed, or these, which first ask for the zip's full path. To get the path, right-click the zip in File Explorer and choose **Copy as path**. The password is asked for without showing it, and each zip's report goes into its own folder under `C:\AssessmentLauncher\extracted`:

```powershell
$zip = (Read-Host -Prompt 'Full path to the zip').Trim().Trim('"')
$options = [System.IO.Compression.ZipExtractionOptions]::new()
$options.Password = (Read-Host -Prompt 'Zip password' -MaskInput).ToCharArray()
[System.IO.Compression.ZipFile]::ExtractToDirectory($zip, 'C:\AssessmentLauncher\extracted', $options)
```

Or, on a PC without PowerShell 7.7.1, with the `tar` command built into Windows, from Windows PowerShell or PowerShell 7. It asks for the same two things. The password isn't shown or saved in your command history, but it's on tar's command line while tar runs:

```powershell
$zip = (Read-Host -Prompt 'Full path to the zip').Trim().Trim('"')
$password = [System.Net.NetworkCredential]::new('', (Read-Host -Prompt 'Zip password' -AsSecureString)).Password
New-Item -Path 'C:\AssessmentLauncher\extracted' -ItemType Directory -Force | Out-Null
tar -xf $zip --passphrase $password -C 'C:\AssessmentLauncher\extracted'
Remove-Variable -Name password
```

With a wrong password, the PowerShell 7.7.1 lines stop with "The password did not match", and tar shows "Incorrect passphrase" for each file. Either can leave empty files behind, so delete what they extracted before you try again. 7-Zip also opens the zip: right-click it and choose **7-Zip** > **Extract to**.

To make the zip by hand, in PowerShell 7.7.1 or later. It asks for the report folder's full path and a password:

```powershell
$folder = (Read-Host -Prompt 'Full path to the report folder').Trim().Trim('"').TrimEnd('\')
$options = [System.IO.Compression.ZipFileCreationOptions]::new()
$options.Password = (Read-Host -Prompt 'Password for the zip' -MaskInput).ToCharArray()
$options.EncryptionMethod = [System.IO.Compression.ZipEncryptionMethod]::Aes256
$options.IncludeBaseDirectory = $true
[System.IO.Compression.ZipFile]::CreateFromDirectory($folder, "$folder.zip", $options)
```

## Step 5: Clean up

Once the engagement is over, remove everything the setup script created and installed. Close every PowerShell 7 window, open **Windows PowerShell** and paste:

```powershell
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File C:\AssessmentLauncher\Install-Assessment.ps1 -Remove
```

It asks for the tenant ID and shows everything it found before it removes anything:

- **In the tenant:** the service principal's Azure and Entra role assignments, and the app registration with its service principal.
- **On this machine:** the certificate and its private key, any saved Azure sign-ins for the app, `connection-info.json` and the Start scripts, and everything setup installed: the modules and module versions it added, ZTA's module folder if setup created it, and the Visual C++ Redistributable and PowerShell 7 if setup installed them.

Nothing is removed until you type `y`, and Windows asks you to approve each program it uninstalls. Setup lists what it installs in `install-record.json`, so anything that was already on the machine is left alone. The Reports folder is never touched.

If a PowerShell 7 window is still open, the script removes everything else and tells you how to finish. If setup ran with an older version of the script there's no install record, so only ZTA, ARI, ZTA's module folder and the two Windows PowerShell modules that older versions saved are offered.

Then:

1. Delete the Reports folder (`C:\AssessmentLauncher\output\Reports`), the `C:\AssessmentLauncher\extracted` folder if you opened any zips, and any support packages when the agreed retention period ends (see [Data security](#data-security)).
2. Delete the PSFramework logs from the run, in `%APPDATA%\PowerShell\PSFramework\Logs`. Other tools that use PSFramework may log there too, so remove only the files from your run.
3. Remove any extra roles you granted for the assessment, and deactivate any PIM roles you activated.
4. If you used a dedicated VM, delete it.

If you set up by hand from the Advanced section instead, disconnect with `Disconnect-ZtAssessment -IncludeCleanup` and uninstall the modules with the command below. Then remove the app registration you created: its admin consent, its Exchange, Purview and Azure role assignments and its certificate. Don't revoke consent for the shared Microsoft Graph Command Line Tools app without checking who else relies on it.

```powershell
pwsh -NoProfile -Command "Uninstall-PSResource -Name ZeroTrustAssessment -Version '*'"
pwsh -NoProfile -Command "Uninstall-PSResource -Name AzureResourceInventory -Version '*'"
```

Then delete ZTA's module folder:

```powershell
Remove-Item -Path "$env:APPDATA\ZeroTrustAssessment\Modules" -Recurse -Force
```

## Data security

Treat everything both tools produce as **Highly Confidential**. The export is a copy of the tenant's identity data, and the report is a ranked list of its weaknesses. In the wrong hands, together they work as a map for attacking the tenant.

ARI's workbook and diagram add a map of the whole Azure estate: every resource the account can read, how the networks connect, and where the public IP addresses are.

### What the export contains

- **Personal data:** user accounts, up to 30 days of sign-in logs (with IP addresses, locations, devices and apps), and each user's MFA and authentication method registrations.
- **Privileged access:** directory role assignments, PIM eligibility and activation, and app and service principal permissions.
- **Security configuration:** Conditional Access, Intune, Defender, Exchange protection, Purview, and Azure and Sentinel settings, plus which of them fail.
- **Tenant identifiers:** tenant ID, domains, and subscription and resource IDs.
- **Azure inventory (ARI):** every resource the account can read, with its configuration, network layout and IP addresses, plus tags, Security Center findings and costs if you ask for them. ARI doesn't collect passwords, connection strings or keys.

This data also ends up outside the report folder, not just in the `-Path` folder:

- **PSFramework logs** can hold error details and query text. Find them with `Get-PSFConfigValue -FullName PSFramework.Logging.FileSystem.LogPath`; on Windows they're under `%APPDATA%\PowerShell\PSFramework\Logs`.
- **Azure sign-in tokens** are saved under `%USERPROFILE%\.Azure` by default until you disconnect. Both tools use them. The Start scripts and the ARI app-only block keep them in memory for their session only. Graph tokens are kept only in memory for the session.
- **Telemetry** sends the tenant ID unless you use `-DisableTelemetry`. Assessment results aren't included.
- ARI keeps `DiagramCache` and `ReportCache` folders inside its report folder.

### Before the run

- Agree in writing with the tenant owner what will be collected, where it will be kept, who can see it, and when it will be deleted. For a customer tenant, check with your data protection lead whether a DPIA or a data processing agreement is needed under UK GDPR.
- Run it on a dedicated machine or VM with full-disk encryption (BitLocker), not a shared or personal device.
- Write the output to a local folder that **doesn't sync to the cloud**. Desktop and Documents often sync to OneDrive, so use something like `C:\AssessmentLauncher` instead. Keep it out of Dropbox and Google Drive folders too.
- Collect only what you need: use the least-privileged roles (Global Reader, not Global Administrator), use `-Days` to shorten the sign-in lookback, use `-Pillar` if you only need some areas, use ARI's -SubscriptionID or -ManagementGroup to limit the inventory, and add `-DisableTelemetry`.

### During and straight after the run

- Lock the machine whenever you step away. The session holds live access tokens to the tenant.
- You don't need to sign out yourself: when a run ends, even after an error, Start-ZTA.ps1 and Start-ARI.ps1 disconnect from every service, clear ZTA's cached state and keep no Azure sign-in on disk. If you ran a tool by hand from the Advanced section, close that PowerShell window when it finishes.

* Deactivate any PIM roles you activated for the run.

### Storing and sharing

- Store the output in one controlled location only, such as a restricted SharePoint site or an encrypted archive, with access limited to named people. Apply a Highly Confidential sensitivity label if you use Purview.
- Share only the ZTA HTML report and the ARI workbook, and only through that location. Don't send it by email, Teams chat or USB stick.
- The encrypted zip from each run holds the whole run folder, raw export included, so it's for moving or archiving the output, not for sharing the report. Keep its password apart from it: never in the same folder, email or chat.
- Never attach reports, exports, logs or support packages to public GitHub issues, and never upload them to AI tools or services that aren't approved for this data. If you have to share a diagnostic snippet, redact tenant IDs, names, UPNs and IP addresses first.

### Retention and deletion

- Delete the `zt-export` folder once the report has been delivered and accepted. Only keep it if you plan to rerun the report with `-Resume`, and set a deletion date for it.
- Keep the report only for as long as you agreed with the tenant owner.
- Delete the run's PSFramework logs, and any support packages you created.
- On SSDs, overwriting a file doesn't reliably remove the data. Rely on full-disk encryption and deletion, or delete the whole VM when you're done.
- If you used an app registration for one engagement, remove its consent, role assignments and certificate afterwards (see [Step 5: Clean up](#step-5-clean-up)).
- Delete ARI's `DiagramCache` and `ReportCache` folders once the workbook has been delivered, and keep the workbook and diagram only for as long as you agreed.

## Troubleshooting

| Symptom | Cause | Fix |
| --- | --- | --- |
| `Service "Graph" / "Azure" / "ExchangeOnline" is not available due to missing required modules` | The pinned dependency versions weren't installed | Install the exact versions (see Advanced), then start a fresh `pwsh -NoProfile` session |
| `Find-PSResource ... Error retrieving credentials from Credential Provider` from `Get-ZtAssessmentResults.ps1` | The module checks PSGallery for a newer version, but a private feed you have registered (such as an Azure Artifacts feed) wants authentication | See below. This error doesn't affect the assessment data. |
| `A parameter cannot be found that matches parameter name 'CredentialProvider'` | PSResourceGet is older than 1.1.0 | Update PSResourceGet (see Advanced), then start a fresh session |
| `Could not load file or assembly Microsoft.Graph.Authentication` | Another Graph version was loaded into the session first | Start a new `pwsh -NoProfile` session and import ZeroTrustAssessment before anything else |
| Graph connection rejected: missing permissions, or no Global Reader | Consent not granted, or role not active | Activate the role in PIM, then `Connect-ZtAssessment -Force`. Compare with `Get-ZtGraphScope`. |
| `DuckDBConnectionStringBuilder threw an exception` | Visual C++ Redistributable missing | Run the setup script again, which installs it, then retry in a fresh session |
| ExchangeOnlineManagement 3.10.1 won't import | PowerShell older than 7.7.1 | Run the setup script from Windows PowerShell, which installs PowerShell 7.7.1 |
| Infrastructure pillar is empty | No tagged subscriptions, or no Azure Reader on them | Add the tag and the Reader role |
| `Setup stopped: Installing ZeroTrustAssessment failed.` (setup script 1.0.0) | The module was already installed, so `Install-PSResource` skipped it, but PowerShell couldn't load it. Usually Documents is in OneDrive and the module's files are online-only, so reading them needs a download that was cancelled or blocked. It also happens when the module's folder isn't on `$env:PSModulePath` (for example because `PSModulePath` is set in your user environment variables or in `powershell.config.json`), or when an earlier install was cut short | Use setup script 1.0.1 or later. It keeps the module folder on this device when it's in OneDrive, adds the module's folder to the module path for setup and the Start scripts, and installs a damaged copy again. To check by hand, compare `Get-InstalledPSResource -Name ZeroTrustAssessment` with `Get-Module -Name ZeroTrustAssessment -ListAvailable` |
| Windows shows "Automatic file downloads: PowerShell is downloading from" your OneDrive account while setup or ZTA runs | Documents is in OneDrive and the module files are online-only, so PowerShell downloads each one as it reads it | Let it finish. To stop it happening, right-click `Documents\PowerShell\Modules` in File Explorer and choose "Always keep on this device" (setup 1.0.1 does this for you). If you blocked PowerShell from the notification, allow it again in Settings > Privacy & security > Automatic file downloads |
| `Cannot remove package path ...\Az.Accounts\5.5.5. The previous package contents have been restored.` | Windows wouldn't let PSResourceGet delete the old copy, because another PowerShell or VS Code window has the module loaded, or OneDrive is still downloading or syncing its files | Close other PowerShell and VS Code windows, wait until OneDrive shows the folder as up to date, then run setup again |
| `Install-Assessment.ps1 cannot be loaded because running scripts is disabled on this system` | Windows PowerShell blocks all scripts by default (the Restricted execution policy) | In the same window, run `Set-ExecutionPolicy -Scope Process -ExecutionPolicy RemoteSigned -Force`, then run the script again |
| `Install-Assessment.ps1 is not digitally signed` | The file is marked as downloaded from the internet, or it's on a shared or network drive | Run `Unblock-File -Path .\Install-Assessment.ps1`. If it still fails, copy the script to a local folder such as `C:\AssessmentLauncher` |
| `The setting is overridden by a policy defined at a more specific scope` | Group Policy sets the execution policy on this machine, and it always wins | Ask your IT team to allow the script, or to sign it with a code-signing certificate the machine trusts |
| `Start-ZTA.ps1` or `Start-ARI.ps1` stops with a `#requires` error for version 7.7.1 | It was started from Windows PowerShell 5.1 or an older PowerShell 7 | Run the setup script again, which installs PowerShell 7.7.1, then use the pwsh command in Step 3 |
| `Import-Module AzureResourceInventory` says the module isn't found | ARI isn't installed for this user | Install it (see Advanced), then start a fresh `pwsh -NoProfile` session |
| ARI says the tenant or subscription isn't found | A typo in the ID, or the account can't see that tenant or subscription | In the same session, check the IDs with `Get-AzTenant` and `Get-AzSubscription` |
| ARI runs slowly or runs out of memory | A large environment | Add `-SkipDiagram` or `-SkipAdvisory`, or inventory fewer subscriptions at a time with `-SubscriptionID` |
| ARI fails while it draws the network diagram | The account can't read some network resources, or the diagram step hit an error | Run again with `-SkipDiagram`, or with `-Debug` to see where it stops |
| `Failure from remote command: Import-Module -Name 'AIPService'` (or `'Microsoft.Online.SharePoint.PowerShell'`): no valid module file was found | The module was installed for PowerShell 7 only. ZTA loads it in a Windows PowerShell 5.1 session, which can't see PowerShell 7's module folders | Run the pinned-versions block in the Advanced section, or run the setup script again. Both save the two modules into ZTA's module folder |
| `The 'Invoke-MgGraphRequest' command was found in the module 'Microsoft.Graph.Authentication', but the module could not be loaded` on every export | A newer Microsoft.Graph.Authentication is installed, and ZTA's background exports loaded it instead of the pinned 2.40.0 that the main session already holds | Save the pinned versions into ZTA's module folder (the block in the Advanced section, or the setup script), then run the assessment again in a new session |

**Private feed breaking the version check.** If you need to keep the feed registered (for example `azure-powershell`), make sure PSResourceGet is 1.1.0 or later, then turn off the credential provider for that feed:

```powershell
Get-PSResourceRepository | Format-Table Name, Uri, Priority
Set-PSResourceRepository -Name azure-powershell -CredentialProvider None
Find-PSResource -Name ZeroTrustAssessment -Repository PSGallery
```

If the feed genuinely needs a sign-in, install the Azure Artifacts credential provider instead (`iex "& { $(irm https://aka.ms/install-artifacts-credprovider.ps1) }"`), then sign in once with `Find-PSResource` before you run the assessment.

**Where to look for detail:** `<report folder>\zt-export\logs\<run>\` holds `1-export_progress.log`, `2-database_progress.log` and `3-test_progress.log`, plus a log for each collector and test. If a run fails, capture a support package in the **same** session before you close it: `New-PSFSupportPackage -Path C:\AssessmentLauncher\support -Force`. Treat it as sensitive.

For ARI, run `Invoke-ARI` again with `-Debug` to see what it's collecting and where it stops.

---

## Advanced (optional): install, connect and run by hand

> **Skip this whole section if you used the setup script.** Steps 2 and 3 have already done everything in it, and Step 5 removes it again. Use it only to sign in as a named admin instead of the service principal, or to check or repair what the script installed.

### Prepare the machine by hand

First install PowerShell 7.7.1 or later and the Visual C++ Redistributable, in an elevated terminal:

```powershell
winget install --id Microsoft.PowerShell --source winget
winget install --id Microsoft.VCRedist.2015+.x64 --source winget
```

The Visual C++ Redistributable is needed for the DuckDB database that the module uses.

Work in a clean session from here on. A command that starts with `pwsh -NoProfile` runs in its own clean session; for the other commands, start one first with `pwsh -NoProfile`. A clean session stops your profile loading other versions of the Graph, Az or Exchange modules first, which would stop the pinned versions loading.

### Install the modules by hand

Bring PSResourceGet up to date first. Pointing it at PSGallery explicitly avoids problems with any private feeds you have registered (see [Troubleshooting](#troubleshooting)).

```powershell
pwsh -NoProfile -Command "Install-PSResource -Name Microsoft.PowerShell.PSResourceGet -Repository PSGallery -Scope CurrentUser -TrustRepository"
```

Then install both modules. Each command runs in its own new session, so it uses the updated PSResourceGet. ARI brings its own dependencies, such as ImportExcel and the Az modules.

```powershell
pwsh -NoProfile -Command "Install-PSResource -Name ZeroTrustAssessment -Repository PSGallery -Scope CurrentUser -TrustRepository"
pwsh -NoProfile -Command "Install-PSResource -Name AzureResourceInventory -Repository PSGallery -Scope CurrentUser -TrustRepository"
```

The module is supposed to fetch its own pinned dependencies into a cache (`%APPDATA%\ZeroTrustAssessment\Modules`). If connecting then reports that Graph, Azure or Exchange is "not available due to missing required modules", install the exact versions yourself:

Start a clean PowerShell 7 session first, then paste the next block into it:

```powershell
pwsh -NoProfile
```

```powershell
$cache = Join-Path -Path $env:APPDATA -ChildPath 'ZeroTrustAssessment\Modules'
New-Item -Path $cache -ItemType Directory -Force | Out-Null
$deps = @{
    'PSFramework'                            = '1.14.457'
    'Microsoft.Graph.Authentication'         = '2.40.0'
    'Microsoft.Graph.Beta.Teams'             = '2.40.0'
    'Az.Accounts'                            = '5.5.3'
    'ExchangeOnlineManagement'               = '3.10.1'
    'Microsoft.Online.SharePoint.PowerShell' = '16.0.27612.12000'
    'AipService'                             = '3.1.0.0'
}
foreach ($name in $deps.Keys) {
    Save-PSResource -Name $name -Version $deps[$name] -Repository PSGallery -Path $cache -TrustRepository -IncludeXml
}
```

The block saves the exact versions into ZTA's own module folder, the same place ZTA uses itself. ZTA puts that folder first in PowerShell's module path, so its background exports load these versions even when newer ones are installed. It also saves `Microsoft.Online.SharePoint.PowerShell` and `AipService`, which ZTA loads in a Windows PowerShell 5.1 session that also searches this folder.

Check what's in ZTA's module folder, in the same session:

```powershell
Get-ChildItem -Path $cache -Directory | ForEach-Object {
    [pscustomobject]@{ Name = $_.Name; Version = (Get-ChildItem -Path $_.FullName -Directory).Name -join ', ' }
} | Format-Table Name, Version
```

To update the module later, run `Update-PSResource -Name ZeroTrustAssessment -Repository PSGallery`, then start a fresh session. A new version can need new Graph scopes, so expect a consent prompt.

ARI checks the PowerShell Gallery and updates itself at the start of every run. Add `-NoAutoUpdate` to `Invoke-ARI` to keep the installed version.

### Connect to the tenant

Connect and run in the same session. `Invoke-ZtAssessment` assesses whichever tenant you're connected to, and has no tenant parameter of its own.

This is for ZTA only. ARI signs in by itself when it runs, so it's covered in the next section.

**Interactive sign-in** (activate your PIM roles first):

```powershell
pwsh -NoProfile
```

Then, in that session, connect. It asks for the tenant's verified domain or tenant ID:

```powershell
Import-Module ZeroTrustAssessment
Connect-ZtAssessment -Tenant (Read-Host -Prompt 'Tenant domain or ID')
```

Use the tenant's verified domain or GUID, so you can't land in the wrong tenant. Expect a separate sign-in prompt for each service. On the first run, Graph shows the consent screen listed in [Microsoft Graph delegated scopes](#microsoft-graph-delegated-scopes); an admin needs to approve it for the organisation.

The connection messages tell you which services connected:

| Service | Connects with | Notes |
| --- | --- | --- |
| Graph | `Connect-MgGraph` | Always connected first. The run stops if a scope or the Global Reader role is missing. |
| Azure | `Connect-AzAccount` | Needed by the Infrastructure, Network, SecOps and some Identity checks. |
| ExchangeOnline | `Connect-ExchangeOnline` |  |
| SecurityCompliance | `Connect-IPPSSession` | Purview checks. Doesn't support device code sign-in. |
| SharePointOnline | `Connect-SPOService` |  |
| AipService | `Connect-AipService` |  |

Useful options:

- `-Service Graph,Azure` connects to only the services you list. Skipped services mean skipped checks.
- `-UseDeviceCode` helps if the browser prompt doesn't appear, but Security & Compliance won't connect that way.
- `-Force` reconnects after you change roles or activate PIM.

**App-only sign-in** (unattended runs):

1. Register an app in the tenant. Note its client ID and the tenant GUID.
2. Grant it the permissions in [App-only (certificate) permissions](#app-only-certificate-permissions), and assign the Exchange, Purview and Azure roles to its service principal.
3. Upload the certificate's public key to the app registration. Install the certificate and private key in the current user's certificate store on the run machine. For SharePoint, the private key must be exportable.
4. Start a clean session with pwsh -NoProfile, then connect. It asks for the client ID, tenant ID and certificate thumbprint:

```powershell
Import-Module ZeroTrustAssessment
Connect-ZtAssessment -ClientId (Read-Host -Prompt 'Client ID') -TenantId (Read-Host -Prompt 'Tenant ID') -Certificate (Read-Host -Prompt 'Certificate thumbprint') -Service All
```

### Run the assessment and the inventory

#### Run the Zero Trust Assessment

Point the run at a new, empty folder inside your protected storage location (see [Data security](#data-security)). The commands below create a new dated folder under `C:\AssessmentLauncher\output\Reports` for every run, the same Reports folder the Start scripts use.

```powershell
Invoke-ZtAssessment -Path "C:\AssessmentLauncher\output\Reports\ZTA-$(Get-Date -Format 'yyyy-MM-dd-HHmmss')"
```

If the folder isn't empty, the module offers to delete its contents. In CI it deletes them without asking. Never point `-Path` at a folder that holds anything else.

While it runs, a progress dashboard opens in your browser. Leave the PowerShell window open until it finishes.

| Parameter | Use it to |
| --- | --- |
| `-Pillar` | Run one pillar: `Identity`, `Devices`, `Network`, `Data`, `Infrastructure`, `SecOps` or `AI`. The default is `All`. |
| `-Resume` | Re-run the analysis and report from an existing export without collecting the data again. Use the same `-Path`, and the same pillar (or a subset of an `All` run). |
| `-Tests 21770,21771` | Run specific test IDs only. |
| `-Days 7` | Shorten the sign-in log lookback from the default of 30 days (1 to 30). This collects less personal data and makes the run faster. |
| `-DisableTelemetry` | Stop the module sending its telemetry event, which carries your tenant ID. |
| `-NoBrowser` | Don't open the dashboard or the report. Useful on a server. |
| `-ExportLog` | Save a diagnostic support package to `<Path>/log` at the end of the run. |
| `-Timeout`, `-TestTimeout` | Change the overall time limit (24 hours by default) or the per-test limit (60 minutes by default). |

A typical run with less data collected and no telemetry:

```powershell
Invoke-ZtAssessment -Path "C:\AssessmentLauncher\output\Reports\ZTA-$(Get-Date -Format 'yyyy-MM-dd-HHmmss')" -Days 7 -DisableTelemetry
```

#### Run Azure Resource Inventory

ARI signs in by itself and inventories every subscription the account can read. Run it in its own clean session, not the one you used for ZTA, because the two tools load different versions of some modules. Each command below saves to a new dated folder under `C:\AssessmentLauncher\output\Reports`.

**Interactive sign-in.** Each command asks for the tenant ID, then opens the Azure sign-in.

```powershell
pwsh -NoProfile -Command "Invoke-ARI -TenantID (Read-Host -Prompt 'Tenant ID') -ReportDir ('C:\AssessmentLauncher\output\Reports\ARI-{0}' -f (Get-Date -Format 'yyyy-MM-dd-HHmmss')) -SecurityCenter"
```

**App-only sign-in (Windows).** If you used the setup script, run `Start-ARI.ps1` as in Step 3. To do the same by hand, start a clean session first:

```powershell
pwsh -NoProfile
```

Then paste this block into it. It asks for the tenant ID, client ID and certificate thumbprint. ARI's own app-only option only takes a certificate file and its password, so the block signs in with the certificate in the user's store first, and ARI reuses that sign-in.

```powershell
& {
    $ErrorActionPreference = 'Stop'
    $tenantId = Read-Host -Prompt 'Tenant ID'
    $clientId = Read-Host -Prompt 'Client ID'
    $thumbprint = Read-Host -Prompt 'Certificate thumbprint'
    $null = Disable-AzContextAutosave -Scope Process
    $null = Connect-AzAccount -ServicePrincipal -Tenant $tenantId -ApplicationId $clientId -CertificateThumbprint $thumbprint
    try {
        Invoke-ARI -TenantID $tenantId -ReportDir ('C:\AssessmentLauncher\output\Reports\ARI-{0}' -f (Get-Date -Format 'yyyy-MM-dd-HHmmss')) -SecurityCenter
    }
    finally {
        $null = Disconnect-AzAccount -Scope Process
    }
}
```

Add any of these options to `Invoke-ARI`, or after the script name when you run `Start-ARI.ps1`:

| Parameter | Use it to |
| --- | --- |
| `-SubscriptionID` | Inventory only the subscriptions you list. |
| `-ManagementGroup` | Inventory every subscription in a management group. |
| `-SecurityCenter` | Add Security Center findings. Needs Security Reader. |
| `-IncludeCosts` | Add cost details for the subscriptions. Needs Cost Management Reader. |
| `-IncludeTags` | Add resource tags to the workbook. |
| `-SkipAdvisory`, `-SkipPolicy` | Skip collecting Azure Advisor recommendations or Azure Policy. |
| `-SkipDiagram` | Don't draw the network diagram. Helps if diagram generation fails or the run is slow. |
| `-Lite` | Build a lighter workbook without charts. |
| `-NoAutoUpdate` | Don't update ARI from the PowerShell Gallery at the start of the run. |

---

## Permissions reference

The tables below list the permissions ZTA v3.1.0 and ARI need. Send them to the tenant's admins ahead of the run so they can grant the access.

### Microsoft Graph delegated scopes

The consent screen lists the 34 assessment scopes below, plus the standard sign-in scopes at the end. All of them are read-only. To confirm the list for your installed version, run `Get-ZtGraphScope`.

| Area | Consent screen label | Graph scope |
| --- | --- | --- |
| Apps | Read applications | `Application.Read.All` |
| Defender for Office | Read attack simulation data of an organization | `AttackSimulation.Read.All` |
| Audit | Read audit log data | `AuditLog.Read.All` |
| Copilot | Read all packages information | `CopilotPackages.Read.All` |
| Directory | Read cross-tenant basic information | `CrossTenantInformation.ReadBasic.All` |
| Directory | Read custom security attribute assignments | `CustomSecAttributeAssignment.Read.All` |
| Intune | Read Microsoft Intune apps | `DeviceManagementApps.Read.All` |
| Intune | Read Microsoft Intune Device Configuration and Policies | `DeviceManagementConfiguration.Read.All` |
| Intune | Read devices Microsoft Intune devices | `DeviceManagementManagedDevices.Read.All` |
| Intune | Read Microsoft Intune RBAC settings | `DeviceManagementRBAC.Read.All` |
| Intune | Read Microsoft Intune configuration | `DeviceManagementServiceConfig.Read.All` |
| Directory | Read directory data | `Directory.Read.All` |
| Directory | Read Azure AD recommendations | `DirectoryRecommendations.Read.All` |
| Identity governance | Read all entitlement management resources | `EntitlementManagement.Read.All` |
| Identity Protection | Read identity risk event information | `IdentityRiskEvent.Read.All` |
| Identity Protection | Read all identity risky service principal information | `IdentityRiskyServicePrincipal.Read.All` |
| Identity Protection | Read identity risky user information | `IdentityRiskyUser.Read.All` |
| Identity governance | Read all workflows in Lifecycle workflows | `LifecycleWorkflows-Workflow.Read.All` |
| Global Secure Access | Read all network access information | `NetworkAccess.Read.All` |
| Policy | Read your organization's policies | `Policy.Read.All` |
| Policy | Read your organization's conditional access policies | `Policy.Read.ConditionalAccess` |
| Policy | Read consent and permission grant policies | `Policy.Read.PermissionGrant` |
| PIM | Read privileged access to Azure AD | `PrivilegedAccess.Read.AzureAD` |
| PIM | Read assignment schedules for access to Azure AD groups | `PrivilegedAssignmentSchedule.Read.AzureADGroup` |
| PIM | Read eligibility schedules for access to Azure AD groups | `PrivilegedEligibilitySchedule.Read.AzureADGroup` |
| Reports | Read all usage reports | `Reports.Read.All` |
| Roles | Read role management data for all RBAC providers | `RoleManagement.Read.All` |
| Security | Read all alerts | `SecurityAlert.Read.All` |
| Security | Read your organization's security events | `SecurityEvents.Read.All` |
| Defender for Identity | Read identity security health issues | `SecurityIdentitiesHealth.Read.All` |
| Defender for Identity | Read identity security sensors | `SecurityIdentitiesSensors.Read.All` |
| Security | Read security incidents | `SecurityIncident.Read.All` |
| Defender XDR | Run hunting queries and read saved hunting queries | `ThreatHunting.Read.All` |
| Authentication | Read all users' authentication methods | `UserAuthenticationMethod.Read.All` |
| Sign-in (OIDC) | View your basic profile | `profile` / `openid` |
| Sign-in (OIDC) | Maintain access to data you have given it access to | `offline_access` |

### Roles for the interactive account

The account that runs the assessment needs Global Reader as its baseline, with the roles below layered on top for each service. Any role that is PIM-eligible must be active during the run.

| Service | Role needed | Notes |
| --- | --- | --- |
| Graph consent (first run only) | Cloud Application Administrator or Application Administrator | Privileged Role Administrator or Global Administrator can consent for any API. Only needed once, and the consenting admin can be a different person. |
| Microsoft Graph | Global Reader | Global Administrator also works, but Global Reader is the preferred option. |
| Custom security attributes | Attribute Assignment Reader | Attribute Assignment Administrator also works. |
| Azure | Reader | On every subscription you want covered, not just the tagged ones. The tag only limits the Infrastructure pillar. The Sentinel, Network and Identity checks list every subscription the account can read through Resource Graph. |
| Exchange Online and Defender for Office policies | Global Reader + Security Reader |  |
| Purview | Global Reader | The account must also have Sensitivity Label Reader and View-Only DLP Compliance Management in effect. |
| Defender XDR advanced hunting | `ThreatHunting.Read.All` + Defender roles | The account needs effective Defender RBAC roles and data scope covering the devices it queries. |
| SharePoint Online | SharePoint Administrator |  |
| Azure Information Protection | Azure Information Protection Administrator | Compliance Administrator, Compliance Data Administrator, Global Administrator or delegated AIP admin access also work. |

### App-only (certificate) permissions

For an unattended run, register an app and grant it the permissions below. Admin consent for these needs Privileged Role Administrator or Global Administrator, or a suitable custom role.

| Resource API | Permission | Plus |
| --- | --- | --- |
| Microsoft Graph | The 34 scopes above, granted as **Application** permissions | Admin consent |
| Azure | Reader (or equivalent) | Assigned to the service principal on each in-scope subscription |
| Office 365 Exchange Online | `Exchange.ManageAsApp` | A supported Exchange role assigned to the service principal |
| Microsoft Exchange Online Protection (Security & Compliance) | `Exchange.ManageAsApp` | A supported Purview role assigned to the service principal |
| SharePoint | `Sites.FullControl.All` | Admin consent. The certificate needs an exportable private key. |
| Azure Rights Management Services | `Application.Read.All` | Admin consent. |

The connect command for app-only sign-in is in [Connect to the tenant](#connect-to-the-tenant).

### Azure Resource Inventory

ARI only reads Azure Resource Manager and Azure Resource Graph, so it needs no Microsoft Graph permissions or Entra roles. Assign these Azure roles to the run account or the service principal on every subscription or management group you want inventoried. The setup script assigns all three.

| Role | Needed for |
| --- | --- |
| Reader | The inventory itself. Resource Graph only returns resources the account can read. |
| Security Reader | Security Center findings with `-SecurityCenter` |
| Cost Management Reader | Cost details with `-IncludeCosts` |

## Microsoft Learn references

Every tool, cmdlet, role and service this guide uses, with the Microsoft Learn article that documents it.

| Used in | Topic | Microsoft Learn article |
| --- | --- | --- |
| Overview | What the assessment is and does | [What is the Zero Trust Assessment?](https://learn.microsoft.com/security/zero-trust/assessment/overview) |
| Overview | Prerequisites, install, connect and run | [Get started with the Zero Trust Assessment](https://learn.microsoft.com/security/zero-trust/assessment/get-started) |
| Step 1 | PowerShell 7 on Windows (winget) | [Install PowerShell 7 on Windows](https://learn.microsoft.com/powershell/scripting/install/install-powershell-on-windows) |
| Step 1 | Visual C++ Redistributable (DuckDB dependency) | [Visual C++ Redistributable latest supported downloads](https://learn.microsoft.com/cpp/windows/latest-supported-vc-redist) |
| Advanced: install | `Install-PSResource` | [Install-PSResource](https://learn.microsoft.com/powershell/module/microsoft.powershell.psresourceget/install-psresource) |
| Advanced: install | Pinned dependency versions and cache | [Bundled PowerShell modules](https://learn.microsoft.com/security/zero-trust/assessment/get-started#install-the-powershell-modules) |
| Advanced: connect | `Connect-ZtAssessment` and service selection | [Connect to assessment services](https://learn.microsoft.com/security/zero-trust/assessment/connect-services) |
| Advanced: connect | Microsoft Graph (`Connect-MgGraph`) | [Connect-MgGraph](https://learn.microsoft.com/powershell/module/microsoft.graph.authentication/connect-mggraph) |
| Advanced: connect | Azure (`Connect-AzAccount`) | [Connect-AzAccount](https://learn.microsoft.com/powershell/module/az.accounts/connect-azaccount) |
| Advanced: connect | ExchangeOnlineManagement module | [About the Exchange Online PowerShell module](https://learn.microsoft.com/powershell/exchange/exchange-online-powershell-v2) |
| Advanced: connect | Exchange Online (`Connect-ExchangeOnline`) | [Connect to Exchange Online PowerShell](https://learn.microsoft.com/powershell/exchange/connect-to-exchange-online-powershell) |
| Advanced: connect | Security & Compliance (`Connect-IPPSSession`) | [Connect to Security & Compliance PowerShell](https://learn.microsoft.com/powershell/exchange/connect-to-scc-powershell) |
| Advanced: connect | SharePoint Online (`Connect-SPOService`) | [Connect-SPOService](https://learn.microsoft.com/powershell/module/microsoft.online.sharepoint.powershell/connect-sposervice) |
| Advanced: connect | Azure Information Protection (`Connect-AipService`) | [Connect-AipService](https://learn.microsoft.com/powershell/module/aipservice/connect-aipservice) |
| Advanced: connect | App-only sign-in for Exchange and Purview | [App-only authentication in Exchange Online PowerShell and Security & Compliance PowerShell](https://learn.microsoft.com/powershell/exchange/app-only-auth-powershell-v2) |
| Step 2 | Execution policies and the Process scope | [about\_Execution\_Policies](https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_execution_policies) |
| Step 2 | `Set-ExecutionPolicy` | [Set-ExecutionPolicy](https://learn.microsoft.com/powershell/module/microsoft.powershell.security/set-executionpolicy) |
| Step 2 | `Unblock-File` | [Unblock-File](https://learn.microsoft.com/powershell/module/microsoft.powershell.utility/unblock-file) |
| Step 2 | Service principal credential lock | [How to configure app instance property lock for your applications](https://learn.microsoft.com/entra/identity-platform/howto-configure-app-instance-property-locks) |
| Advanced: run | `Invoke-ZtAssessment`, `-Pillar`, `-Resume`, Infrastructure tag | [Run and resume assessments](https://learn.microsoft.com/security/zero-trust/assessment/run-assessment) |
| Advanced: run | Azure Resource Graph, which ARI queries | [Overview of Azure Resource Graph](https://learn.microsoft.com/azure/governance/resource-graph/overview) |
| Advanced: run | Tuning concurrency, caches and timeouts | [Configure and tune the Zero Trust Assessment](https://learn.microsoft.com/security/zero-trust/assessment/configure-assessment) |
| Step 4 | Reading the report and Workshop import | [Review Zero Trust Assessment results](https://learn.microsoft.com/security/zero-trust/assessment/review-results) |
| Data security | Protecting assessment data and telemetry | [Protect assessment data](https://learn.microsoft.com/security/zero-trust/assessment/get-started#protect-assessment-data) |
| Data security | Full-disk encryption on Windows | [BitLocker overview](https://learn.microsoft.com/windows/security/operating-system-security/data-protection/bitlocker/) |
| Data security | Highly Confidential label on stored output | [Learn about sensitivity labels](https://learn.microsoft.com/purview/sensitivity-labels) |
| Troubleshooting | Symptoms, logs and support packages | [Troubleshoot the Zero Trust Assessment](https://learn.microsoft.com/security/zero-trust/assessment/troubleshooting) |
| Troubleshooting | Private feed and the credential provider | [Use the Azure Artifacts Credential Provider with Azure Artifacts feeds](https://learn.microsoft.com/powershell/gallery/powershellget/how-to/use-credential-provider-with-azure-artifacts) |
| Troubleshooting | `Set-PSResourceRepository -CredentialProvider` | [Set-PSResourceRepository](https://learn.microsoft.com/powershell/module/microsoft.powershell.psresourceget/set-psresourcerepository) |
| Clean up | Removing the module, output and app registrations | [Remove the Zero Trust Assessment](https://learn.microsoft.com/security/zero-trust/assessment/uninstall) |
| Permissions | Full access tables for the assessment | [Review permissions and roles](https://learn.microsoft.com/security/zero-trust/assessment/permissions) |
| Permissions | Graph scopes on the consent screen | [Microsoft Graph permissions reference](https://learn.microsoft.com/graph/permissions-reference) |
| Permissions | Who can grant Graph consent | [Grant tenant-wide admin consent to an application](https://learn.microsoft.com/entra/identity/enterprise-apps/grant-admin-consent) |
| Permissions | Global Reader and other Entra roles | [Microsoft Entra built-in roles](https://learn.microsoft.com/entra/identity/role-based-access-control/permissions-reference#global-reader) |
| Permissions | Activating eligible roles before connecting | [Activate a Microsoft Entra role in PIM](https://learn.microsoft.com/entra/id-governance/privileged-identity-management/pim-how-to-activate-role) |
| Permissions | Attribute Assignment Reader | [Manage access to custom security attributes](https://learn.microsoft.com/entra/fundamentals/custom-security-attributes-manage) |
| Permissions | Azure Reader on subscriptions | [Assign Azure roles using the Azure portal](https://learn.microsoft.com/azure/role-based-access-control/role-assignments-portal) |
| Permissions | Tagging subscriptions for the Infrastructure pillar | [Use tags to organize your Azure resources](https://learn.microsoft.com/azure/azure-resource-manager/management/tag-resources) |
| Permissions | Exchange and Defender for Office cmdlet access | [Find the permissions required to run any Exchange cmdlet](https://learn.microsoft.com/powershell/exchange/find-exchange-cmdlet-permissions) |
| Permissions | Defender for Office 365 and Purview role groups | [Roles and role groups in Defender for Office 365 and Microsoft Purview](https://learn.microsoft.com/defender-office-365/scc-permissions) |
| Permissions | Purview roles (labels, DLP) | [Permissions in the Microsoft Purview portal](https://learn.microsoft.com/purview/purview-permissions) |
| Permissions | Defender XDR advanced hunting access | [Advanced hunting: get access](https://learn.microsoft.com/defender-xdr/advanced-hunting-overview#get-access) |
| Permissions | Reader, Security Reader and Cost Management Reader for ARI | [Azure built-in roles](https://learn.microsoft.com/azure/role-based-access-control/built-in-roles) |

The source code is on GitHub: [microsoft/zerotrustassessment](https://github.com/microsoft/zerotrustassessment) and [microsoft/ARI](https://github.com/microsoft/ARI). ARI's own documentation, including its full parameter list, is in its repository's [docs folder](https://github.com/microsoft/ARI/tree/main/docs).
