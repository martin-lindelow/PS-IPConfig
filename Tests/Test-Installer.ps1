# Tests Install-PSIPConfig.cmd without network access: GitHub (Invoke-RestMethod, Invoke-WebRequest) and Read-Host are mocked,
# and the "downloaded" files are copied from this repository. Everything is installed in a temporary folder.
# Run: powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Tests\Test-Installer.ps1
param([string]$InstallerFile = (Join-Path $PSScriptRoot "..\Install-PSIPConfig.cmd"))
$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path (Resolve-Path $InstallerFile)
$TestDir = Join-Path $env:TEMP ("psipconfig-installer-test-" + [guid]::NewGuid())
New-Item -ItemType Directory $TestDir | Out-Null

# --- Mocks ----------------------------------------------------------------
$Global:InputQueue = New-Object System.Collections.Queue
$Global:Downloads = New-Object System.Collections.ArrayList
$Global:RemoteLanguages = @("de-DE", "en-US", "sv-SE")
$Global:NoRelease = $false; $Global:FailLanguageList = $false; $Global:FailDownload = ""

function Global:Read-Host { param([Parameter(Position=0)]$Prompt)
    if ($Global:InputQueue.Count -eq 0) { throw "INPUT QUEUE EMPTY at prompt: $Prompt" }
    return [string]$Global:InputQueue.Dequeue()
}
function Global:Invoke-RestMethod { param($Uri, [switch]$UseBasicParsing)
    if ($Uri -like "*/releases/latest") {
        if ($Global:NoRelease) { throw "404 (Not Found)" }
        return [PSCustomObject]@{ tag_name = "v9.9.9" }
    }
    if ($Uri -like "*/contents/Languages?ref=*") {
        if ($Global:FailLanguageList) { throw "403 (rate limit exceeded)" }
        return @($Global:RemoteLanguages | ForEach-Object { [PSCustomObject]@{ name = $_; type = "dir" } }) + [PSCustomObject]@{ name = "README.md"; type = "file" }
    }
    throw "Unexpected URL: $Uri"
}
# Copies the file from the repository; languages that do not exist here get a small test file
function Global:Invoke-WebRequest { param($Uri, $OutFile, [switch]$UseBasicParsing)
    [void]$Global:Downloads.Add($Uri)
    if ($Global:FailDownload -and $Uri -like $Global:FailDownload) { throw "Download failed: $Uri" }
    if ($Uri -notmatch '^https://raw\.githubusercontent\.com/martin-lindelow/PS-IPConfig/[^/]+/(.+)$') { throw "Unexpected URL: $Uri" }
    $Local = Join-Path $RepoRoot ($Matches[1] -replace '/', '\')
    if (Test-Path $Local) { Copy-Item $Local $OutFile }
    else { [IO.File]::WriteAllText($OutFile, "@{ Quit = 'Beenden' }", (New-Object Text.UTF8Encoding $true)) }
}

# --- Load the installer's functions (the main part only runs when started from the batch part) --------
$Tokens = $null; $Errors = $null
$Ast = [System.Management.Automation.Language.Parser]::ParseFile((Resolve-Path $InstallerFile).Path, [ref]$Tokens, [ref]$Errors)
if ($Errors.Count) { throw "Parse errors: $($Errors -join '; ')" }
foreach ($Func in $Ast.FindAll({ $args[0] -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $false)) {
    . ([scriptblock]::Create($Func.Extent.Text))
}

$Script:Pass = 0; $Script:Fail = 0
function Assert { param([string]$Name, [scriptblock]$Condition)
    try { $ok = & $Condition } catch { $ok = $false; $err = $_.Exception.Message }
    if ($ok) { $Script:Pass++; Write-Output "  PASS  $Name" }
    else { $Script:Fail++; Write-Output "  FAIL  $Name $err" }
}
# Runs the installer with the given answers. Returns everything written to the screen
function Install { param([string[]]$Inputs, [string]$Dir, [string]$WindowsLanguage = "sv-SE", [string[]]$OtherLanguages = @())
    $Global:InputQueue.Clear(); foreach ($v in $Inputs) { $Global:InputQueue.Enqueue($v) }
    $Global:Downloads.Clear()
    $Out = (Install-PSIPConfig -InstallDir $Dir -StartMenuDir $StartMenu -DesktopDir $Desktop -WindowsLanguage $WindowsLanguage -OtherWindowsLanguages $OtherLanguages 6>&1 | Out-String)
    if ($Global:InputQueue.Count -gt 0) { throw "Unused inputs: $($Global:InputQueue.ToArray() -join ',')" }
    return $Out
}
function Get-Shortcut { param([string]$Path)
    $Shell = New-Object -ComObject WScript.Shell
    $s = $Shell.CreateShortcut($Path)
    $Bytes = [IO.File]::ReadAllBytes($Path)
    # Console settings: every ConsoleDataBlock (signature 0xA0000002 after the block size 0xCC)
    $Blocks = @(for ($i = 0; $i -le $Bytes.Length - 204; $i++) {
        if ([BitConverter]::ToUInt32($Bytes, $i) -eq 0xCC -and [BitConverter]::ToUInt32($Bytes, $i + 4) -eq 2684354562) {
            [PSCustomObject]@{
                Columns = [BitConverter]::ToInt16($Bytes, $i + 16); Rows = [BitConverter]::ToInt16($Bytes, $i + 18)
                FontSize = [BitConverter]::ToUInt32($Bytes, $i + 32) -shr 16
                FontWeight = [BitConverter]::ToUInt32($Bytes, $i + 40)
                FontName = [Text.Encoding]::Unicode.GetString($Bytes, $i + 44, 64).TrimEnd([char]0)
                Background = [BitConverter]::ToUInt32($Bytes, $i + 140)
            }
        }
    })
    [PSCustomObject]@{
        Target = $s.TargetPath; Arguments = $s.Arguments; Icon = $s.IconLocation
        RunAsAdmin = (($Bytes[0x15] -band 0x20) -ne 0)
        Console = $Blocks
        EndsWithTerminator = ([BitConverter]::ToUInt32($Bytes, $Bytes.Length - 4) -eq 0)
    }
}
$StartMenu = Join-Path $TestDir "StartMenu"; $Desktop = Join-Path $TestDir "Desktop"
New-Item -ItemType Directory $StartMenu, $Desktop | Out-Null

Write-Output "PowerShell $($PSVersionTable.PSVersion)"

Write-Output "`n[Installer file]"
$Bytes = [IO.File]::ReadAllBytes((Resolve-Path $InstallerFile).Path)
$Text = [IO.File]::ReadAllText((Resolve-Path $InstallerFile).Path)
Assert "Only ASCII characters (cmd.exe reads the file)" { @($Bytes | Where-Object { $_ -gt 127 }).Count -eq 0 }
Assert "Starts with the batch/PowerShell header" { $Text.StartsWith("<# :") }
Assert "CRLF line endings" { $Text -match "`r`n" -and $Text -notmatch "(?<!`r)`n" }
Assert "Find-Language: exact, other region, none" { (Find-Language @("en-US", "sv-SE") "sv-SE") -eq "sv-SE" -and (Find-Language @("en-US", "sv-SE") "sv-FI") -eq "sv-SE" -and $null -eq (Find-Language @("en-US", "sv-SE") "fi-FI") }

Write-Output "`n[New installation]"
$Dir = Join-Path $TestDir "App"; New-Item -ItemType Directory $Dir | Out-Null
# Install here, languages = suggested (sv-SE), language to use = suggested, Start menu yes, desktop no
$Out = Install @("Y", "", "", "Y", "N") $Dir
Assert "Script, README, LICENSE and example config installed" { @("PS-IPConfig.ps1", "README.md", "LICENSE", "Config.example.json" | Where-Object { -not (Test-Path (Join-Path $Dir $_)) }).Count -eq 0 }
Assert "English and the Windows language installed, not the others" { (Test-Path "$Dir\Languages\en-US\PS-IPConfig.psd1") -and (Test-Path "$Dir\Languages\sv-SE\PS-IPConfig.psd1") -and -not (Test-Path "$Dir\Languages\de-DE") }
Assert "Script and English from the release" { $Global:Downloads -contains "https://raw.githubusercontent.com/martin-lindelow/PS-IPConfig/v9.9.9/PS-IPConfig.ps1" -and $Global:Downloads -contains "https://raw.githubusercontent.com/martin-lindelow/PS-IPConfig/v9.9.9/Languages/en-US/PS-IPConfig.psd1" }
Assert "Other languages from main" { $Global:Downloads -contains "https://raw.githubusercontent.com/martin-lindelow/PS-IPConfig/main/Languages/sv-SE/PS-IPConfig.psd1" }
Assert "Installed files are identical to the repository" { (Get-FileHash "$Dir\PS-IPConfig.ps1").Hash -eq (Get-FileHash "$RepoRoot\PS-IPConfig.ps1").Hash }
$Link = Get-Shortcut "$Dir\PS-IPConfig.lnk"
Assert "Shortcut in the folder starts the script with powershell.exe" { $Link.Target -like "*\WindowsPowerShell\v1.0\powershell.exe" -and $Link.Arguments -eq "-NoProfile -ExecutionPolicy Bypass -File `"$Dir\PS-IPConfig.ps1`"" }
Assert "Shortcut runs as administrator" { $Link.RunAsAdmin }
Assert "Icon installed and used by the shortcut" { (Test-Path "$Dir\PS-IPConfig.ico") -and $Link.Icon -eq "$Dir\PS-IPConfig.ico,0" }
Assert "Console settings: Consolas 20 bold, 110x30, black background" { $c = $Link.Console; $c.Count -eq 1 -and $c[0].FontName -eq "Consolas" -and $c[0].FontSize -eq 20 -and $c[0].FontWeight -eq 700 -and $c[0].Columns -eq 110 -and $c[0].Rows -eq 30 -and $c[0].Background -eq 0x0C0C0C }
Assert "The shortcut still ends with the terminating block" { $Link.EndsWithTerminator }
Assert "Shortcut in the Start menu, not on the desktop" { (Test-Path "$StartMenu\PS-IPConfig.lnk") -and -not (Test-Path "$Desktop\PS-IPConfig.lnk") }
Assert "No -Language when the language is the automatic one" { (Get-Shortcut "$StartMenu\PS-IPConfig.lnk").Arguments -notmatch "-Language" }
Assert "Shows the installed version" { $Out -match "PS-IPConfig 9\.9\.9 is installed" }

Write-Output "`n[Update]"
$ConfigText = '{ "NetworkAdapters": [], "FavoriteConfigurations": [], "History": [] }'
Set-Content "$Dir\Config.json" $ConfigText
# Update, languages = suggested (the installed sv-SE), language 1 = en-US, the Start menu shortcut is updated without a question, desktop no
$Out = Install @("Y", "", "1", "N") $Dir
Assert "The installed version is shown" { $Out -match "PS-IPConfig \d+\.\d+\.\d+ is installed in" }
Assert "Config.json is not changed" { (Get-Content "$Dir\Config.json" -Raw).Trim() -eq $ConfigText }
Assert "Installed languages are suggested again" { $Global:Downloads -contains "https://raw.githubusercontent.com/martin-lindelow/PS-IPConfig/main/Languages/sv-SE/PS-IPConfig.psd1" }
Assert "Updated shortcut has the console settings only once" { (Get-Shortcut "$Dir\PS-IPConfig.lnk").Console.Count -eq 1 -and (Get-Shortcut "$StartMenu\PS-IPConfig.lnk").Console.Count -eq 1 }
Assert "Another language than the automatic one gives -Language" { (Get-Shortcut "$Dir\PS-IPConfig.lnk").Arguments -match "-Language en-US$" -and (Get-Shortcut "$StartMenu\PS-IPConfig.lnk").Arguments -match "-Language en-US$" }
# Language from Config.json counts as the automatic one
Set-Content "$Dir\Config.json" '{ "Language": "en-US" }'
Install @("Y", "", "1", "N") $Dir | Out-Null
Assert "Language in Config.json is the automatic one" { (Get-Shortcut "$Dir\PS-IPConfig.lnk").Arguments -notmatch "-Language" }
Install @("N") $Dir | Out-Null
Assert "N to updating downloads nothing" { $Global:Downloads.Count -eq 0 }

Write-Output "`n[Choosing languages]"
$Dir2 = Join-Path $TestDir "App2"; New-Item -ItemType Directory $Dir2 | Out-Null
# Invalid choice, then 1,2 (de-DE, sv-SE), language 2 = de-DE, (the Start menu shortcut exists and is updated), desktop no
$Out = Install @("Y", "5", "1, 2", "2", "N") $Dir2
Assert "Chosen languages installed" { (Test-Path "$Dir2\Languages\de-DE\PS-IPConfig.psd1") -and (Test-Path "$Dir2\Languages\sv-SE\PS-IPConfig.psd1") }
Assert "Chosen language in the shortcut" { (Get-Shortcut "$Dir2\PS-IPConfig.lnk").Arguments -match "-Language de-DE$" }
$Dir3 = Join-Path $TestDir "App3"; New-Item -ItemType Directory $Dir3 | Out-Null
# 0 = only English: no question about which language to use
Install @("Y", "0", "N") $Dir3 | Out-Null
Assert "0 installs only English" { @(Get-ChildItem "$Dir3\Languages" -Directory).Name -join "," -eq "en-US" }

Write-Output "`n[Windows language not available]"
$Dir4 = Join-Path $TestDir "App4"; New-Item -ItemType Directory $Dir4 | Out-Null
$Out = Install @("Y", "", "N") $Dir4 -WindowsLanguage "fi-FI"
Assert "Message about the missing language with a link and PR request" { $Out -match "Finnish \(Finland\) \(fi-FI\) is not available yet" -and $Out -match "#adding-a-language" -and $Out -match "pull requests" }
Assert "Nothing suggested: only English" { @(Get-ChildItem "$Dir4\Languages" -Directory).Name -join "," -eq "en-US" }
$Out = Install @("Y", "", "", "N") (New-Item -ItemType Directory (Join-Path $TestDir "App5")).FullName -WindowsLanguage "sv-FI"
Assert "Other region of an available language: no message" { $Out -notmatch "is not available" }
$Dir7 = Join-Path $TestDir "App7"; New-Item -ItemType Directory $Dir7 | Out-Null
# Windows in English with Swedish in the language settings: Swedish is suggested to install, English to use (Enter, Enter)
$Out = Install @("Y", "", "", "N") $Dir7 -WindowsLanguage "en-US" -OtherLanguages @("sv-SE", "en-US")
Assert "English Windows, Swedish in the language settings: Swedish installed" { (Test-Path "$Dir7\Languages\sv-SE\PS-IPConfig.psd1") -and -not (Test-Path "$Dir7\Languages\de-DE") -and $Out -notmatch "is not available" }
Assert "English Windows: the display language is suggested for the shortcut" { (Get-Shortcut "$Dir7\PS-IPConfig.lnk").Arguments -notmatch "-Language" }
$Dir8 = Join-Path $TestDir "App8"; New-Item -ItemType Directory $Dir8 | Out-Null
$Out = Install @("Y", "", "N") $Dir8 -WindowsLanguage "en-US" -OtherLanguages @("fi-FI")
Assert "English Windows, Finnish in the language settings: message about Finnish" { $Out -match "Finnish \(Finland\) \(fi-FI\) is not available yet" }
Assert "Get-OtherWindowsLanguages returns the language settings" { ((Get-OtherWindowsLanguages) -join ",") -eq (@(Get-WinUserLanguageList | ForEach-Object { $_.LanguageTag }) -join ",") }

Write-Output "`n[Errors]"
$Global:NoRelease = $true
Assert "No release: error message" { try { Install @("Y") $Dir4 | Out-Null; $false } catch { "$_" -match "Could not find a release" } }
$Global:NoRelease = $false
$Global:FailLanguageList = $true
$Out = Install @("Y", "N") $Dir4
Assert "Language list unavailable: only English, with a warning" { $Out -match "Only English is installed" -and $Global:Downloads -contains "https://raw.githubusercontent.com/martin-lindelow/PS-IPConfig/v9.9.9/Languages/en-US/PS-IPConfig.psd1" }
$Global:FailLanguageList = $false
Set-Content "$Dir2\PS-IPConfig.ps1" '$ScriptVersion = "0.0.1"'
$Global:FailDownload = "*/sv-SE/*"
Assert "Failed download: error" { try { Install @("Y", "") $Dir2 | Out-Null; $false } catch { "$_" -match "Download failed" } }
Assert "Failed download: the installed files are not changed" { (Get-Content "$Dir2\PS-IPConfig.ps1" -Raw).Trim() -eq '$ScriptVersion = "0.0.1"' }
Assert "Failed download: no temporary folder left" { @(Get-ChildItem ([IO.Path]::GetTempPath()) -Directory -Filter "PS-IPConfig-install-*").Count -eq 0 }
$Global:FailDownload = "*/PS-IPConfig.ico"
$Dir6 = Join-Path $TestDir "App6"; New-Item -ItemType Directory $Dir6 | Out-Null
$Out = Install @("Y", "0", "N") $Dir6
Assert "Icon missing: installed anyway, with the PowerShell icon" { $Out -match "icon could not be downloaded" -and (Test-Path "$Dir6\PS-IPConfig.ps1") -and (Get-Shortcut "$Dir6\PS-IPConfig.lnk").Icon -notmatch "PS-IPConfig\.ico" }
$Global:FailDownload = ""

Write-Output "`n[Icon file]"
$IconBytes = [IO.File]::ReadAllBytes((Join-Path $RepoRoot "PS-IPConfig.ico"))
$IconSizes = @(for ($i = 0; $i -lt [BitConverter]::ToUInt16($IconBytes, 4); $i++) { $w = $IconBytes[6 + 16 * $i]; if ($w -eq 0) { 256 } else { $w } })
Assert "PS-IPConfig.ico has sizes from 16 to 256 px" { [BitConverter]::ToUInt16($IconBytes, 2) -eq 1 -and $IconSizes -contains 16 -and $IconSizes -contains 32 -and $IconSizes -contains 256 }
Add-Type -AssemblyName System.Drawing
Assert "Windows can read the icon" { $Icon = New-Object Drawing.Icon (Join-Path $RepoRoot "PS-IPConfig.ico"), 32, 32; $Icon.Width -eq 32 }

Remove-Item $TestDir -Recurse -Force
Write-Output "`nResult: $Script:Pass passed, $Script:Fail failed"
if ($Script:Fail) { exit 1 }
