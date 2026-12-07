#Requires -Version 7.0
<#
.SYNOPSIS
    Runs PSScriptAnalyzer over the repository's PowerShell files and fails if it finds anything.

.DESCRIPTION
    Every .ps1, .psm1 and .psd1 file that git tracks, or would track, is checked twice: first with
    PSScriptAnalyzer/PSScriptAnalyzerSettings.psd1, then with PSScriptAnalyzer/PSScriptAnalyzerFormatting.psd1,
    which checks command-name casing on its own (PSScriptAnalyzer issue 1708). Files are analysed one per call,
    because a single call over many files can hit the same PSScriptAnalyzer 1.25 threading crash. The profiles
    and this approach come from the Cartographer repository.

    Inside GitHub Actions, each finding is also written as an annotation, so it shows on the file and line in
    the pull request.

.PARAMETER Path
    The files to check, relative to the repository root. Leave it out to check every PowerShell file.

.EXAMPLE
    ./PSScriptAnalyzer/Invoke-Lint.ps1

    Checks every PowerShell file in the repository.

.EXAMPLE
    ./PSScriptAnalyzer/Invoke-Lint.ps1 -Path 'Install-Assessment.ps1'

    Checks one file.

.INPUTS
    None.

.OUTPUTS
    A table of the findings. The script exits with code 1 if there are any, and 0 if there are none.

.NOTES
    Requires PowerShell 7 and PSScriptAnalyzer 1.25.0, the version CI pins in .github/workflows/lint.yml.
    To install it: Install-PSResource -Name PSScriptAnalyzer -Version 1.25.0 -Scope CurrentUser
#>
[CmdletBinding()]
param (
    [string[]] $Path
)

Set-StrictMode -Version 'Latest'
$ErrorActionPreference = 'Stop'

<# Findings can differ between analyser versions, so this matches the version CI installs. #>
$pinnedVersion = [version] '1.25.0'
$root = Split-Path -Path $PSScriptRoot -Parent
$profileFolder = Join-Path -Path $root -ChildPath 'PSScriptAnalyzer'
$profiles = @(
    Join-Path -Path $profileFolder -ChildPath 'PSScriptAnalyzerSettings.psd1'
    Join-Path -Path $profileFolder -ChildPath 'PSScriptAnalyzerFormatting.psd1'
)

$installed = @(Get-Module -ListAvailable -Name 'PSScriptAnalyzer' | Where-Object -FilterScript { $_.Version -eq $pinnedVersion })
if ($installed.Count -eq 0) {
    throw "PSScriptAnalyzer $pinnedVersion isn't installed. Run: Install-PSResource -Name PSScriptAnalyzer -Version $pinnedVersion -Scope CurrentUser"
}
Import-Module -Name 'PSScriptAnalyzer' -RequiredVersion $pinnedVersion

if (-not $Path) {
    $patterns = @('*.ps1', '*.psm1', '*.psd1')
    $isRepository = (Get-Command -Name 'git' -ErrorAction SilentlyContinue) -and (Test-Path -LiteralPath (Join-Path -Path $root -ChildPath '.git'))
    if ($isRepository) {
        $tracked = @(& git -C $root ls-files -- @patterns)
        $untracked = @(& git -C $root ls-files --others --exclude-standard -- @patterns)
        $Path = @($tracked + $untracked | Sort-Object -Unique)
    } else {
        <# Outside a git clone, check every PowerShell file under the folder instead, skipping the output folder. #>
        $Path = @(Get-ChildItem -Path $root -Recurse -File -Include $patterns |
                ForEach-Object -Process { [System.IO.Path]::GetRelativePath($root, $_.FullName) } |
                Where-Object -FilterScript { $_ -notmatch '^output[\\/]' })
    }
}
if ($Path.Count -eq 0) {
    throw "No PowerShell files found under $root."
}

$findings = @(foreach ($file in $Path) {
        $fullName = Join-Path -Path $root -ChildPath $file
        foreach ($settings in $profiles) {
            Invoke-ScriptAnalyzer -Path $fullName -Settings $settings -ErrorAction Stop
        }
    })

if ($findings.Count -eq 0) {
    Write-Output -InputObject "PSScriptAnalyzer $pinnedVersion found nothing in $($Path.Count) file(s)."
    exit 0
}

$findings |
    Sort-Object -Property ScriptName, Line, RuleName |
    Format-Table -Property RuleName, Severity, ScriptName, Line, Message -AutoSize -Wrap |
    Out-String -Width 250 |
    Write-Output

if ($env:GITHUB_ACTIONS -eq 'true') {
    foreach ($finding in $findings) {
        $relative = [System.IO.Path]::GetRelativePath($root, $finding.ScriptPath).Replace('\', '/')
        $message = ('{0}: {1}' -f $finding.RuleName, $finding.Message) -replace '\r?\n', ' '
        Write-Output -InputObject ('::error file={0},line={1}::{2}' -f $relative, $finding.Line, $message)
    }
}

Write-Output -InputObject "PSScriptAnalyzer $pinnedVersion found $($findings.Count) problem(s) in $($Path.Count) file(s)."
exit 1
