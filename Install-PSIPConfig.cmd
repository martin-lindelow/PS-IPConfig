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
#   (with the PS-IPConfig icon, run as administrator, larger bold font)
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

# The languages in the Windows language settings (e.g. Swedish when Windows itself is in English).
# The region format is not used: it does not affect the script's language
function Get-OtherWindowsLanguages {
    try { return @(Get-WinUserLanguageList -ErrorAction Stop | ForEach-Object { $_.LanguageTag } | Where-Object { $_ }) } catch { return @() }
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

# Console window settings stored in a shortcut (ConsoleDataBlock in the .lnk format, the same settings as
# the window's Properties dialog). Used by the classic console window, which Windows uses for scripts started
# as administrator. Colors: the Windows default color scheme (Campbell)
function New-ConsoleDataBlock {
    param(
        [string]$FontName = "Consolas",
        [int]$FontSize = 20,
        [switch]$Bold,
        [int]$Columns = 110,
        [int]$Rows = 30,
        [int]$BufferRows = 9001
    )

    $Stream = New-Object IO.MemoryStream
    $Writer = New-Object IO.BinaryWriter $Stream
    $Writer.Write([uint32]0xCC)                     # Block size (204 bytes)
    $Writer.Write([uint32]2684354562)               # Signature 0xA0000002: console properties (0xA0000002 would be a negative Int32)
    $Writer.Write([uint16]0x07)                     # Text: gray on black
    $Writer.Write([uint16]0xF5)                     # Popups: purple on white
    $Writer.Write([int16]$Columns); $Writer.Write([int16]$BufferRows)   # Screen buffer size
    $Writer.Write([int16]$Columns); $Writer.Write([int16]$Rows)         # Window size
    $Writer.Write([int16]0); $Writer.Write([int16]0)                    # Window position (not used, see AutoPosition)
    $Writer.Write([uint32]0); $Writer.Write([uint32]0)                  # Unused
    $Writer.Write([uint32]($FontSize -shl 16))      # Font height in pixels (width 0 = automatic)
    $Writer.Write([uint32]0x36)                     # Font family: modern TrueType
    $Writer.Write([uint32]$(if ($Bold) { 700 } else { 400 }))
    $Name = [Text.Encoding]::Unicode.GetBytes($FontName)
    $Writer.Write($Name); $Writer.Write((New-Object byte[] (64 - $Name.Length)))
    $Writer.Write([uint32]25)                       # Cursor size (%)
    $Writer.Write([uint32]0)                        # Full screen
    $Writer.Write([uint32]1)                        # QuickEdit (select with the mouse)
    $Writer.Write([uint32]1)                        # Insert mode
    $Writer.Write([uint32]1)                        # AutoPosition: Windows places the window
    $Writer.Write([uint32]50); $Writer.Write([uint32]4); $Writer.Write([uint32]0)   # Command history
    foreach ($Color in 0x0C0C0C, 0xDA3700, 0x0EA113, 0xDD963A, 0x1F0FC5, 0x981788, 0x009CC1, 0xCCCCCC,
                       0x767676, 0xFF783B, 0x0CC616, 0xD6D661, 0x5648E7, 0x9E00B4, 0xA5F1F9, 0xF2F2F2) {
        $Writer.Write([uint32]$Color)               # Color table (0x00BBGGRR)
    }
    $Writer.Flush()
    return ,$Stream.ToArray()
}

# Creates (or replaces) a shortcut that starts the script with Windows PowerShell as administrator,
# with the PS-IPConfig icon (if given) and a larger bold font
function New-PSIPConfigShortcut {
    param(
        [Parameter(Mandatory=$true)][string]$Path,
        [Parameter(Mandatory=$true)][string]$ScriptFile,
        [string]$Language,
        [string]$IconFile
    )

    $Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$ScriptFile`""
    if ($Language) { $Arguments += " -Language $Language" }

    # Start from an empty shortcut, so the console settings below are not added twice
    if (Test-Path $Path) { Remove-Item $Path -Force }
    $Shell = New-Object -ComObject WScript.Shell
    try {
        $Shortcut = $Shell.CreateShortcut($Path)
        $Shortcut.TargetPath = Join-Path $env:SystemRoot "System32\WindowsPowerShell\v1.0\powershell.exe"
        $Shortcut.Arguments = $Arguments
        $Shortcut.WorkingDirectory = Split-Path -Parent $ScriptFile
        $Shortcut.Description = "Switch IPv4 settings (DHCP/static IP)"
        if ($IconFile -and (Test-Path $IconFile)) { $Shortcut.IconLocation = "$IconFile,0" }
        $Shortcut.Save()
    }
    finally {
        [void][Runtime.InteropServices.Marshal]::ReleaseComObject($Shell)
    }

    $Bytes = [IO.File]::ReadAllBytes($Path)
    # Set "Run as administrator" (bit 0x20 at byte 0x15), so the script does not have to restart itself
    $Bytes[0x15] = $Bytes[0x15] -bor 0x20
    # Add the console settings last among the extra data blocks, before the terminating 4 zero bytes
    if ([BitConverter]::ToUInt32($Bytes, $Bytes.Length - 4) -ne 0) { throw "Unexpected shortcut format: $Path" }
    $Block = New-ConsoleDataBlock -Bold
    $Result = New-Object byte[] ($Bytes.Length + $Block.Length)
    [Array]::Copy($Bytes, 0, $Result, 0, $Bytes.Length - 4)
    [Array]::Copy($Block, 0, $Result, $Bytes.Length - 4, $Block.Length)
    [IO.File]::WriteAllBytes($Path, $Result)
}

function Install-PSIPConfig {
    param(
        [Parameter(Mandatory=$true)][string]$InstallDir,
        [string]$Repository = "martin-lindelow/PS-IPConfig",
        # The languages (except English) are downloaded from this branch
        [string]$LanguageBranch = "main",
        [string]$StartMenuDir = [Environment]::GetFolderPath("Programs"),
        [string]$DesktopDir = [Environment]::GetFolderPath("Desktop"),
        # The Windows display language (the script itself chooses language from it)
        [string]$WindowsLanguage = $PSUICulture,
        # The languages in the Windows language settings
        [AllowEmptyCollection()][string[]]$OtherWindowsLanguages = (Get-OtherWindowsLanguages)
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

    # The user's languages in Windows (the display language, then the language settings),
    # and the available languages they match. The first one that is not available gets a message
    $Preferred = @(@($WindowsLanguage) + $OtherWindowsLanguages | Where-Object { $_ } | Select-Object -Unique)
    $PreferredMatches = @(foreach ($Language in $Preferred) { Find-Language $Available $Language })
    $Missing = @($Preferred | Where-Object { -not (Find-Language $Available $_) })
    if ($Missing.Count -gt 0) {
        Write-Host ""
        Write-Host ("Your Windows language {0} ({1}) is not available yet." -f (Get-LanguageName $Missing[0]), $Missing[0]) -ForegroundColor Yellow
        Write-Host "Read how to add a language: https://github.com/$Repository#adding-a-language"
        Write-Host "Translations are very welcome as pull requests!"
    }

    # Suggest the user's Windows languages and the languages already installed
    $Default = @(@($PreferredMatches) + $InstalledLanguages | Where-Object { $Choices -contains $_ } | Select-Object -Unique)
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
    # The icon is optional: without it the shortcut gets the PowerShell icon
    $IconName = "PS-IPConfig.ico"
    $IconUrl = "$RawUrl/$Tag/$IconName"

    $Staging = Join-Path ([IO.Path]::GetTempPath()) ("PS-IPConfig-install-" + [guid]::NewGuid())
    try {
        Write-Host ""
        foreach ($File in $Files.Keys) {
            Write-Host "Downloading $File"
            Save-RemoteFile -Url $Files[$File] -Path (Join-Path $Staging $File)
        }
        Write-Host "Downloading $IconName"
        try {
            Save-RemoteFile -Url $IconUrl -Path (Join-Path $Staging $IconName)
            $Files[$IconName] = $IconUrl
        }
        catch {
            Write-Host "The icon could not be downloaded, the shortcut gets the PowerShell icon." -ForegroundColor Yellow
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
    $ShortcutSettings = @{ ScriptFile = $ScriptFile; Language = $ShortcutLanguage; IconFile = (Join-Path $InstallDir $IconName) }
    New-PSIPConfigShortcut -Path (Join-Path $InstallDir $ShortcutName) @ShortcutSettings
    Write-Host "Shortcut created in $InstallDir"
    foreach ($Place in @(@{ Dir = $StartMenuDir; Name = "the Start menu" }, @{ Dir = $DesktopDir; Name = "the desktop" })) {
        if (-not $Place.Dir) { continue }
        $Path = Join-Path $Place.Dir $ShortcutName
        if (Test-Path $Path) {
            New-PSIPConfigShortcut -Path $Path @ShortcutSettings
            Write-Host "Shortcut updated in $($Place.Name)"
        }
        elseif (Read-InstallerYesNo "Create a shortcut in $($Place.Name)?") {
            New-PSIPConfigShortcut -Path $Path @ShortcutSettings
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
