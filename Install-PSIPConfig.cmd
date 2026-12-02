<# : Batch part: runs the PowerShell part below. Double-click this file to install or update PS-IPConfig
@echo off
set "PSIPCONFIG_INSTALLER=%~f0"
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "Invoke-Expression ([IO.File]::ReadAllText($env:PSIPCONFIG_INSTALLER))"
echo.
pause
exit /b
#>

# PS-IPConfig installer
#
# Installs or updates PS-IPConfig in the folder where this file is:
# - PS-IPConfig.ps1 and the English texts from the latest release on GitHub
# - the other languages you choose, from the main branch (new translations are available without a new release)
# - a shortcut in the folder, and if you want in the Start menu and on the desktop
# Config.json (your adapters, favorites and history) is never changed.
#
# Keep this file ASCII only and with CRLF line endings: cmd.exe reads the first lines.

# Reads $ScriptVersion from an installed PS-IPConfig.ps1. Returns $null if not installed
function Get-InstalledVersion {
    param([Parameter(Mandatory=$true)][string]$ScriptFile)

    if (-not (Test-Path $ScriptFile)) { return $null }
    if ((Get-Content $ScriptFile -Raw) -match '(?m)^\$ScriptVersion = "([^"]+)"') { return $Matches[1] }
    return "unknown"
}

# Returns the tag of the latest release, e.g. v1.0.0
function Get-LatestReleaseTag {
    param([Parameter(Mandatory=$true)][string]$Repository)

    try {
        $Release = Invoke-RestMethod -Uri "https://api.github.com/repos/$Repository/releases/latest" -UseBasicParsing
    }
    catch {
        throw "Could not find a release of PS-IPConfig on GitHub ($($_.Exception.Message))"
    }
    return $Release.tag_name
}

# Returns the language codes in the Languages folder on GitHub, e.g. en-US, sv-SE
function Get-AvailableLanguages {
    param(
        [Parameter(Mandatory=$true)][string]$Repository,
        [Parameter(Mandatory=$true)][string]$Branch
    )

    $Items = Invoke-RestMethod -Uri "https://api.github.com/repos/$Repository/contents/Languages?ref=$Branch" -UseBasicParsing
    return @($Items | Where-Object { $_.type -eq "dir" } | ForEach-Object { $_.name } | Sort-Object)
}

# English name of a language code, e.g. sv-SE -> Swedish (Sweden)
function Get-LanguageName {
    param([Parameter(Mandatory=$true)][string]$Code)

    try { return [Globalization.CultureInfo]::GetCultureInfo($Code).EnglishName } catch { return $Code }
}

# Finds a language the same way as the script: exact match first, then another region of the same language
function Find-Language {
    param(
        [AllowEmptyCollection()][string[]]$Available,
        [AllowEmptyString()][AllowNull()][string]$Wanted
    )

    if (-not $Wanted) { return $null }
    $Match = @($Available | Where-Object { $_ -eq $Wanted })
    if ($Match.Count -gt 0) { return $Match[0] }
    $Neutral = ($Wanted -split '-')[0]
    $Match = @($Available | Where-Object { ($_ -split '-')[0] -eq $Neutral })
    if ($Match.Count -gt 0) { return $Match[0] }
    return $null
}

# Reads an answer. Stops the installation if there is no more input (e.g. input redirected from a file)
function Read-Answer {
    param([Parameter(Mandatory=$true)][string]$Prompt)

    $Answer = Read-Host $Prompt
    if ($null -eq $Answer) { throw "No input." }
    return $Answer.Trim()
}

function Read-InstallerYesNo {
    param([Parameter(Mandatory=$true)][string]$Question)

    while ($true) {
        $Answer = (Read-Answer "$Question (Y/N)").ToUpper()
        if ($Answer -eq "Y") { return $true }
        if ($Answer -eq "N") { return $false }
        Write-Host "Enter Y or N." -ForegroundColor Yellow
    }
}

# Lets the user choose languages to install (besides English). Enter = the suggested ones
function Read-LanguageSelection {
    param(
        [AllowEmptyCollection()][string[]]$Choices,
        [AllowEmptyCollection()][string[]]$Default
    )

    if ($Choices.Count -eq 0) { return @() }

    Write-Host ""
    Write-Host "Available languages (English is always installed):"
    for ($i = 0; $i -lt $Choices.Count; $i++) {
        Write-Host ("  {0}. {1}  {2}" -f ($i + 1), $Choices[$i], (Get-LanguageName $Choices[$i]))
    }
    $DefaultText = if ($Default.Count -gt 0) { $Default -join ", " } else { "none" }

    while ($true) {
        $Answer = Read-Answer "Languages to install, numbers separated by commas (Enter = $DefaultText, 0 = none)"
        if (-not $Answer) { return @($Default) }
        if ($Answer -eq "0") { return @() }

        $Selected = @()
        $Valid = $true
        foreach ($Part in @($Answer -split '[,\s]+' | Where-Object { $_ })) {
            $Number = 0
            if ([int]::TryParse($Part, [ref]$Number) -and $Number -ge 1 -and $Number -le $Choices.Count) {
                $Selected += $Choices[$Number - 1]
            }
            else {
                $Valid = $false
            }
        }
        if ($Valid) { return @($Selected | Select-Object -Unique) }
        Write-Host "Invalid choice. Enter numbers from the list." -ForegroundColor Yellow
    }
}

# Lets the user choose which of the installed languages to use. Enter = the suggested one
function Read-UILanguageChoice {
    param(
        [Parameter(Mandatory=$true)][string[]]$Installed,
        [Parameter(Mandatory=$true)][string]$Suggested
    )

    if ($Installed.Count -le 1) { return $Installed[0] }

    Write-Host ""
    Write-Host "Installed languages:"
    for ($i = 0; $i -lt $Installed.Count; $i++) {
        Write-Host ("  {0}. {1}  {2}" -f ($i + 1), $Installed[$i], (Get-LanguageName $Installed[$i]))
    }
    while ($true) {
        $Answer = Read-Answer "Language to use (Enter = $Suggested)"
        if (-not $Answer) { return $Suggested }
        $Number = 0
        if ([int]::TryParse($Answer, [ref]$Number) -and $Number -ge 1 -and $Number -le $Installed.Count) { return $Installed[$Number - 1] }
        Write-Host "Invalid choice. Enter a number from the list." -ForegroundColor Yellow
    }
}

# Downloads a file. Creates the folder if needed
function Save-RemoteFile {
    param(
        [Parameter(Mandatory=$true)][string]$Url,
        [Parameter(Mandatory=$true)][string]$Path
    )

    $Folder = Split-Path -Parent $Path
    if (-not (Test-Path $Folder)) { New-Item -ItemType Directory -Path $Folder -Force | Out-Null }
    Invoke-WebRequest -Uri $Url -OutFile $Path -UseBasicParsing
}

# Creates (or updates) a shortcut that starts the script with Windows PowerShell as administrator
function New-PSIPConfigShortcut {
    param(
        [Parameter(Mandatory=$true)][string]$Path,
        [Parameter(Mandatory=$true)][string]$ScriptFile,
        [string]$Language
    )

    $Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$ScriptFile`""
    if ($Language) { $Arguments += " -Language $Language" }

    $Shell = New-Object -ComObject WScript.Shell
    try {
        $Shortcut = $Shell.CreateShortcut($Path)
        $Shortcut.TargetPath = Join-Path $env:SystemRoot "System32\WindowsPowerShell\v1.0\powershell.exe"
        $Shortcut.Arguments = $Arguments
        $Shortcut.WorkingDirectory = Split-Path -Parent $ScriptFile
        $Shortcut.Description = "Switch IPv4 settings (DHCP/static IP)"
        $Shortcut.Save()
    }
    finally {
        [void][Runtime.InteropServices.Marshal]::ReleaseComObject($Shell)
    }

    # Set "Run as administrator" in the shortcut (bit 0x20 at byte 0x15), so the script does not have to restart itself
    $Bytes = [IO.File]::ReadAllBytes($Path)
    $Bytes[0x15] = $Bytes[0x15] -bor 0x20
    [IO.File]::WriteAllBytes($Path, $Bytes)
}

function Install-PSIPConfig {
    param(
        [Parameter(Mandatory=$true)][string]$InstallDir,
        [string]$Repository = "martin-lindelow/PS-IPConfig",
        # The languages (except English) are downloaded from this branch
        [string]$LanguageBranch = "main",
        [string]$StartMenuDir = [Environment]::GetFolderPath("Programs"),
        [string]$DesktopDir = [Environment]::GetFolderPath("Desktop"),
        [string]$WindowsLanguage = $PSUICulture
    )

    $ErrorActionPreference = "Stop"
    $ProgressPreference = "SilentlyContinue"   # Makes Invoke-WebRequest much faster in Windows PowerShell
    # GitHub requires TLS 1.2, which Windows PowerShell 5.1 does not always use by default
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

    $RawUrl = "https://raw.githubusercontent.com/$Repository"
    $ScriptFile = Join-Path $InstallDir "PS-IPConfig.ps1"
    $LanguageDir = Join-Path $InstallDir "Languages"
    $ShortcutName = "PS-IPConfig.lnk"

    Write-Host "PS-IPConfig installer" -ForegroundColor Cyan
    Write-Host ""
    $InstalledVersion = Get-InstalledVersion $ScriptFile
    if ($InstalledVersion) {
        Write-Host "PS-IPConfig $InstalledVersion is installed in $InstallDir"
        if (-not (Read-InstallerYesNo "Update it?")) { return }
    }
    else {
        Write-Host "PS-IPConfig will be installed in $InstallDir"
        Write-Host "(To install somewhere else, move Install-PSIPConfig.cmd to that folder and run it there.)"
        if (-not (Read-InstallerYesNo "Install here?")) { return }
    }

    Write-Host ""
    Write-Host "Looking for the latest version..."
    $Tag = Get-LatestReleaseTag $Repository
    Write-Host "Latest version: $($Tag -replace '^v')"

    # Languages on GitHub. If the list cannot be read, only English is installed
    try {
        $Available = @(Get-AvailableLanguages -Repository $Repository -Branch $LanguageBranch)
    }
    catch {
        Write-Host "Could not read the list of languages ($($_.Exception.Message)). Only English is installed." -ForegroundColor Yellow
        $Available = @("en-US")
    }
    $Choices = @($Available | Where-Object { $_ -ne "en-US" })
    $InstalledLanguages = @(Get-ChildItem -Path $LanguageDir -Directory -ErrorAction SilentlyContinue |
        Where-Object { Test-Path (Join-Path $_.FullName "PS-IPConfig.psd1") } | ForEach-Object { $_.Name })

    # The Windows display language
    $WindowsMatch = Find-Language $Available $WindowsLanguage
    if (-not $WindowsMatch) {
        Write-Host ""
        Write-Host ("Your Windows display language, {0} ({1}), is not available yet. PS-IPConfig will use English." -f (Get-LanguageName $WindowsLanguage), $WindowsLanguage) -ForegroundColor Yellow
        Write-Host "Read how to add a language: https://github.com/$Repository#adding-a-language"
        Write-Host "Translations are very welcome as pull requests!"
    }

    # Suggest the languages already installed, otherwise the Windows display language
    $Default = @($Choices | Where-Object { $InstalledLanguages -contains $_ })
    if ($Default.Count -eq 0 -and $WindowsMatch -and $WindowsMatch -ne "en-US") { $Default = @($WindowsMatch) }
    $Selected = @(Read-LanguageSelection -Choices $Choices -Default $Default)

    # Download to a temporary folder first, so that a failed download does not leave a half-updated installation
    $Files = [ordered]@{
        "PS-IPConfig.ps1"                    = "$RawUrl/$Tag/PS-IPConfig.ps1"
        "README.md"                          = "$RawUrl/$Tag/README.md"
        "LICENSE"                            = "$RawUrl/$Tag/LICENSE"
        "Config.example.json"                = "$RawUrl/$Tag/Config.example.json"
        # English from the release: it always has all the texts the script uses
        "Languages\en-US\PS-IPConfig.psd1"   = "$RawUrl/$Tag/Languages/en-US/PS-IPConfig.psd1"
    }
    foreach ($Language in $Selected) {
        $Files["Languages\$Language\PS-IPConfig.psd1"] = "$RawUrl/$LanguageBranch/Languages/$Language/PS-IPConfig.psd1"
    }

    $Staging = Join-Path ([IO.Path]::GetTempPath()) ("PS-IPConfig-install-" + [guid]::NewGuid())
    try {
        Write-Host ""
        foreach ($File in $Files.Keys) {
            Write-Host "Downloading $File"
            Save-RemoteFile -Url $Files[$File] -Path (Join-Path $Staging $File)
        }
        foreach ($File in $Files.Keys) {
            $Target = Join-Path $InstallDir $File
            $Folder = Split-Path -Parent $Target
            if (-not (Test-Path $Folder)) { New-Item -ItemType Directory -Path $Folder -Force | Out-Null }
            Copy-Item -Path (Join-Path $Staging $File) -Destination $Target -Force
            Unblock-File -Path $Target
        }
    }
    finally {
        Remove-Item -Path $Staging -Recurse -Force -ErrorAction SilentlyContinue
    }

    # Which language the script would choose by itself: Language in Config.json, then the Windows display language.
    # The shortcut gets -Language only if another language is chosen
    $AllInstalled = @(@("en-US") + $Selected + $InstalledLanguages | Select-Object -Unique)
    $ConfigLanguage = $null
    $ConfigFile = Join-Path $InstallDir "Config.json"
    if (Test-Path $ConfigFile) {
        try { $ConfigLanguage = (Get-Content $ConfigFile -Raw | ConvertFrom-Json).Language } catch { }
    }
    $Automatic = Find-Language $AllInstalled $ConfigLanguage
    if (-not $Automatic) { $Automatic = Find-Language $AllInstalled $WindowsLanguage }
    if (-not $Automatic) { $Automatic = "en-US" }
    $UILanguage = Read-UILanguageChoice -Installed $AllInstalled -Suggested $Automatic
    $ShortcutLanguage = if ($UILanguage -ne $Automatic) { $UILanguage } else { $null }

    # Shortcuts: always in the folder. Existing ones in the Start menu and on the desktop are updated, otherwise the user is asked
    Write-Host ""
    New-PSIPConfigShortcut -Path (Join-Path $InstallDir $ShortcutName) -ScriptFile $ScriptFile -Language $ShortcutLanguage
    Write-Host "Shortcut created in $InstallDir"
    foreach ($Place in @(@{ Dir = $StartMenuDir; Name = "the Start menu" }, @{ Dir = $DesktopDir; Name = "the desktop" })) {
        if (-not $Place.Dir) { continue }
        $Path = Join-Path $Place.Dir $ShortcutName
        if (Test-Path $Path) {
            New-PSIPConfigShortcut -Path $Path -ScriptFile $ScriptFile -Language $ShortcutLanguage
            Write-Host "Shortcut updated in $($Place.Name)"
        }
        elseif (Read-InstallerYesNo "Create a shortcut in $($Place.Name)?") {
            New-PSIPConfigShortcut -Path $Path -ScriptFile $ScriptFile -Language $ShortcutLanguage
        }
    }

    Write-Host ""
    Write-Host "PS-IPConfig $($Tag -replace '^v') is installed. Start it with the PS-IPConfig shortcut." -ForegroundColor Green
    Write-Host "Run Install-PSIPConfig.cmd again to update or to add languages."
}

# Started from the batch part above (not when the functions are loaded by the tests)
if ($env:PSIPCONFIG_INSTALLER) {
    try {
        Install-PSIPConfig -InstallDir (Split-Path -Parent $env:PSIPCONFIG_INSTALLER)
    }
    catch {
        Write-Host ""
        Write-Host "The installation failed: $($_.Exception.Message)" -ForegroundColor Red
        if ($_.Exception -is [UnauthorizedAccessException]) {
            Write-Host "The folder needs administrator rights. Right-click Install-PSIPConfig.cmd and choose Run as administrator." -ForegroundColor Red
        }
        exit 1
    }
}
