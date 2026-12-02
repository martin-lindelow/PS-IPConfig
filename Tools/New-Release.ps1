# Creates a release of PS-IPConfig (see RELEASING.md):
# checks the branch and version, runs the tests, then creates the tag v<version> and pushes it.
# GitHub Actions (.github/workflows/release.yml) then creates the release with Install-PSIPConfig.cmd.
# Run from your own terminal (pushing needs your GitHub login): .\Tools\New-Release.ps1
[CmdletBinding()]
param()
$ErrorActionPreference = "Stop"
Set-Location (Split-Path $PSScriptRoot)

function Stop-Release {
    param([Parameter(Mandatory=$true)][string]$Message)
    Write-Host $Message -ForegroundColor Red
    exit 1
}

$RepositoryUrl = (git remote get-url origin) -replace '\.git$'

# 1. The release is made from main, which must be clean and the same as on GitHub
$Branch = git rev-parse --abbrev-ref HEAD
if ($Branch -ne "main") { Stop-Release "Releases are made from main (current branch: $Branch). Run: git switch main; git pull" }
if (git status --porcelain) { Stop-Release "There are uncommitted changes. Commit or stash them first." }
Write-Host "Fetching from GitHub..."
git fetch --quiet --tags origin
if ($LASTEXITCODE) { Stop-Release "git fetch failed." }
if ((git rev-parse HEAD) -ne (git rev-parse origin/main)) { Stop-Release "main is not the same as origin/main. Run git pull first." }

# 2. The version in the script must be new and higher than the latest release
$ScriptText = Get-Content -Path PS-IPConfig.ps1 -Raw
if ($ScriptText -notmatch '(?m)^\$ScriptVersion = "(\d+\.\d+\.\d+)"') { Stop-Release 'No $ScriptVersion = "x.y.z" found in PS-IPConfig.ps1.' }
$Version = $Matches[1]
$Tag = "v$Version"
$Previous = @(git tag --list "v*" --sort=-v:refname)[0]
if (git tag --list $Tag) { Stop-Release "The tag $Tag already exists. Raise `$ScriptVersion in PS-IPConfig.ps1 first (on dev, merged via a pull request)." }
if ($Previous -and [version]$Version -le [version]($Previous -replace '^v')) { Stop-Release "The version $Version is not higher than the latest release $Previous." }

# 3. The tests, in Windows PowerShell and (if installed) PowerShell 7
$Shells = @("powershell.exe")
if (Get-Command pwsh.exe -ErrorAction SilentlyContinue) { $Shells += "pwsh.exe" }
foreach ($Shell in $Shells) {
    foreach ($Test in "Tests\Test-PSIPConfig.ps1", "Tests\Test-Installer.ps1") {
        Write-Host "Running $Test with $Shell..."
        & $Shell -NoProfile -ExecutionPolicy Bypass -File $Test | Where-Object { $_ -match "^\s+FAIL|^Result" } | ForEach-Object { Write-Host "  $_" }
        if ($LASTEXITCODE) { Stop-Release "The tests failed. Run $Test to see all the results." }
    }
}

# 4. Create and push the tag
Write-Host ""
Write-Host "Version:        $Version" -ForegroundColor Cyan
Write-Host "Latest release: $(if ($Previous) { $Previous } else { '(none)' })"
Write-Host "Commit:         $(git log -1 --format='%h %s')"
do { $Answer = (Read-Host "Create and push the tag $Tag? (Y/N)").Trim().ToUpper() } while ($Answer -notin "Y", "N")
if ($Answer -ne "Y") { Stop-Release "No release created." }

git tag -a $Tag -m "PS-IPConfig $Version"
if ($LASTEXITCODE) { Stop-Release "Could not create the tag $Tag." }
git push origin $Tag
if ($LASTEXITCODE) { Stop-Release "The push failed. The tag exists locally: push it with 'git push origin $Tag', or remove it with 'git tag -d $Tag'." }

Write-Host ""
Write-Host "The tag $Tag is pushed. GitHub Actions now creates the release:" -ForegroundColor Green
Write-Host "  $RepositoryUrl/actions"
Write-Host "  $RepositoryUrl/releases/tag/$Tag"
