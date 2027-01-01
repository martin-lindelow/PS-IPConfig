<#
.SYNOPSIS
    Menu-driven script for quickly switching IPv4 settings (DHCP/static IP) on selected network adapters.

.DESCRIPTION
    Saved favorite configurations and network adapters are stored in Config.json next to the script.
    If the file is missing, a wizard creates it. The most recent static IP settings are saved
    automatically in a history and can be reused or saved as favorites.
    The script requires administrator rights and restarts itself as administrator when needed.

.PARAMETER NoClear
    Do not clear the screen between menus. Everything printed stays visible, which helps when troubleshooting.

.PARAMETER Language
    User interface language, e.g. en-US or sv-SE. If not given, "Language" in Config.json is used,
    then the Windows display language. Falls back to en-US if no matching language file exists in the
    Languages folder. Texts missing in a language are shown in English.

.EXAMPLE
    .\PS-IPConfig.ps1
    Starts the menu.

.EXAMPLE
    .\PS-IPConfig.ps1 -NoClear
    Starts the menu without clearing the screen between menus.

.EXAMPLE
    .\PS-IPConfig.ps1 -Language sv-SE
    Starts the menu in Swedish.

.NOTES
    Requires Windows PowerShell 5.1 or PowerShell 7+ on Windows (modules NetAdapter, NetTCPIP, DnsClient and CimCmdlets).
    License: GNU GPL v3, see LICENSE.
.LINK
    https://github.com/martin-lindelow/PS-IPConfig
#>
#Requires -Version 5.1
[CmdletBinding()]
param(
    # Do not clear the screen between menus (useful when troubleshooting)
    [switch]$NoClear,

    # User interface language, e.g. en-US or sv-SE (see .PARAMETER Language)
    [string]$Language
)

# Version of the script. Raise it before a release; the release tag must be v<version> (see RELEASING.md)
$ScriptVersion = "1.2.0"

## Paths
$ScriptPath = $PSScriptRoot
$ConfigFile = Join-Path -Path $ScriptPath -ChildPath "Config.json"
$LanguagePath = Join-Path -Path $ScriptPath -ChildPath "Languages"
$Global:ConfigData = $null

# Maximum number of static IP configurations kept in the history
$MaxHistory = 5

## Global functions

# Reads the user interface texts from Languages\<Language>\PS-IPConfig.psd1
# The English texts are read first, so a text missing in the chosen language is shown in English
# Returns a hashtable with the texts (keys as in the language file)
function Import-UIText {
    param(
        [Parameter(Mandatory=$true)]
        [string]$BaseDirectory,

        [Parameter(Mandatory=$true)]
        [string]$Language
    )

    $Texts = @{}
    foreach ($Culture in @("en-US", $Language) | Select-Object -Unique) {
        Import-LocalizedData -BindingVariable LanguageTexts -BaseDirectory $BaseDirectory -FileName "PS-IPConfig.psd1" -UICulture $Culture -ErrorAction Stop
        foreach ($Key in $LanguageTexts.Keys) { $Texts[$Key] = $LanguageTexts[$Key] }
    }
    return $Texts
}

# Chooses the user interface language: the first candidate that has a folder in the Languages folder.
# A candidate may match another region of the same language (e.g. sv-FI -> sv-SE, en -> en-US).
# Falls back to en-US if no candidate matches
function Resolve-UILanguage {
    param(
        [Parameter(Mandatory=$true)]
        [string]$BaseDirectory,

        # Wanted languages in priority order (empty values are skipped)
        [Parameter(Mandatory=$true)]
        [AllowEmptyString()]
        [AllowNull()]
        [string[]]$Candidates
    )

    $Available = @(Get-ChildItem -Path $BaseDirectory -Directory -ErrorAction SilentlyContinue |
        Where-Object { Test-Path (Join-Path $_.FullName "PS-IPConfig.psd1") } |
        ForEach-Object { $_.Name })

    foreach ($Candidate in $Candidates) {
        if (-not $Candidate) { continue }

        # Exact match (-eq is case-insensitive)
        $Match = @($Available | Where-Object { $_ -eq $Candidate })
        if ($Match.Count -gt 0) { return $Match[0] }

        # Same language, other region
        $Neutral = ($Candidate -split '-')[0]
        $Match = @($Available | Where-Object { ($_ -split '-')[0] -eq $Neutral })
        if ($Match.Count -gt 0) { return $Match[0] }
    }
    return "en-US"
}

# Reads "Language" from Config.json without loading the rest of the configuration
# (the texts are needed before the configuration is loaded). Returns $null if missing or unreadable
function Get-ConfigLanguage {
    if (-not (Test-Path $ConfigFile)) { return $null }
    try {
        return (Get-Content $ConfigFile -Raw -Encoding UTF8 | ConvertFrom-Json -ErrorAction Stop).Language
    }
    catch {
        return $null
    }
}

# Writes the title and description of the current menu
# Clears the screen (unless -NoClear was given when the script started) and shows the current IP of the added adapters at the top
function Write-Title {
    param(
        [Parameter(Mandatory=$true, Position=0)]
        [string]$Title,

        [Parameter(Mandatory=$false, Position=1)]
        [string]$Body,

        [Parameter(Mandatory=$false)]
        [string]$TitleColor="Magenta",

        [Parameter(Mandatory=$false)]
        [string]$BodyColor="Cyan",

        # Do not show the IP status
        [Parameter(Mandatory=$false)]
        [switch]$NoStatus,

        # Adapter highlighted in the IP status
        [Parameter(Mandatory=$false)]
        [string]$HighlightAdapter
    )
    if (-not $NoClear) { Clear-Host }

    # The current IP is shown at the top, above the title
    if (-not $NoStatus) {
        Write-IPStatus -HighlightAdapter $HighlightAdapter
    }

    Write-Host "`n--- $($Title.ToUpper()) ---" -ForegroundColor $TitleColor
    if ($Body){
        Write-Host "$Body`n" -ForegroundColor $BodyColor
    }
}

# Writes the current IP, type and gateway of the added adapters, one line per adapter
function Write-IPStatus {
    param(
        # Adapter to highlight (written in green)
        [Parameter(Mandatory=$false)]
        [string]$HighlightAdapter,

        # Show only the highlighted adapter
        [Parameter(Mandatory=$false)]
        [switch]$OnlyHighlighted,

        [Parameter(Mandatory=$false)]
        [hashtable]$InterfaceInfo
    )

    $Adapters = @(Get-ConfigList Adapters)
    if ($OnlyHighlighted) { $Adapters = @($Adapters | Where-Object { $_.Name -eq $HighlightAdapter }) }
    if ($Adapters.Count -eq 0) { return }

    if (-not $InterfaceInfo) { $InterfaceInfo = Get-NetworkInterfaceInfo }
    $Favorites = @(Get-ConfigList Favorites)

    $AliasWidth = ($Adapters | ForEach-Object { "$($_.Alias)".Length } | Measure-Object -Maximum).Maximum

    # Heading in the same style as the menu titles
    Write-Host "`n--- $($UIText.StatusHeading) ---" -ForegroundColor Magenta

    for ($i = 0; $i -lt $Adapters.Count; $i++) {
        $Adapter = $Adapters[$i]
        $Info = $InterfaceInfo[$Adapter.Name]

        if ($Info) {
            # Last on the line: the name of the favorite with the adapter's static IP, if any
            $GatewayText = if ($Info.Gateway -ne "-") { "GW $($Info.Gateway)" } else { "" }
            $StatusText = "{0,-18} {1,-8} {2,-18} {3}" -f (Format-AddressText $Info), (Format-DHCPText $Info.DHCP), $GatewayText, (Get-ActiveFavoriteText $Info $Favorites)
        } else {
            $StatusText = $UIText.AdapterMissing
        }

        $Color = if ($Adapter.Name -eq $HighlightAdapter) { "Green" } else { "Gray" }
        Write-Host ("{0}  {1}" -f "$($Adapter.Alias)".PadRight($AliasWidth), $StatusText).TrimEnd() -ForegroundColor $Color
    }
}

# Formats an IP address with prefix length, e.g. "192.168.1.10/24"
function Format-AddressText {
    param(
        [Parameter(Mandatory=$true, Position=0)]
        [psobject]$Info
    )

    if ($Info.IPAddress -ne "-" -and $Info.PrefixLength) { return "$($Info.IPAddress)/$($Info.PrefixLength)" }
    return "$($Info.IPAddress)"
}

# Converts DHCP status ($true/$false/$null) to a type ("DHCP"/"Static"/"-")
function Format-DHCPText {
    param(
        [Parameter(Mandatory=$false, Position=0)]
        [object]$DHCP
    )

    if ($DHCP -is [bool]) {
        if ($DHCP) { return "DHCP" }
        return $UIText.TypeStatic
    }
    return "-"
}

# Writes a notice to the user and pauses briefly
function Write-Notice {
    param(
        [Parameter(Mandatory=$true, Position=0)]
        [string]$Notice,

        [Parameter(Mandatory=$false)]
        [string]$ForegroundColor="White",

        [Parameter(Mandatory=$false)]
        [float]$SleepTime=1.5
    )

    Write-Host $Notice -ForegroundColor $ForegroundColor
    # Start-Sleep -Seconds rounds in PS 5.1, hence milliseconds
    Start-Sleep -Milliseconds ([int]($SleepTime * 1000))
}

# Waits for the user to press Enter
function Wait-Enter {
    Read-Host ("`n" + $UIText.PressEnter) | Out-Null
}

# Returns the network adapters present on the system
function Get-SystemAdapters {
    param(
        [Parameter(Mandatory=$false, Position=0)]
        [string[]]$ExcludeNames
    )

    return Get-NetAdapter | Where-Object {$_.Name -notin $ExcludeNames} | Where-Object {$_.Status -ne "Not Present"}
}

# Reads IPv4 address and DHCP status for all enabled network adapters (also disconnected ones)
# Returns a hashtable: adapter name -> object with IPAddress (first), Addresses (all IPv4), PrefixLength,
# Gateway and DHCP ($true/$false, $null if unknown)
# .NET is used instead of Get-NetIPAddress/Get-NetIPInterface because it takes about 20 ms, compared to
# 1-2 seconds the first time (the NetAdapter/NetTCPIP modules do not need to load to show the menu)
function Get-NetworkInterfaceInfo {
    $Result = @{}

    foreach ($Interface in [System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()) {
        $CurrentIP = "-"
        $AllAddresses = @()
        $PrefixLength = $null
        $Gateway = "-"
        $DHCPStatus = $null

        try {
            $Properties = $Interface.GetIPProperties()
            $IPv4Family = [System.Net.Sockets.AddressFamily]::InterNetwork

            # First IPv4 address (the adapter may have none)
            $IPv4Addresses = @($Properties.UnicastAddresses | Where-Object { $_.Address.AddressFamily -eq $IPv4Family })
            $AllAddresses = @($IPv4Addresses | ForEach-Object { $_.Address.ToString() })
            if ($IPv4Addresses.Count -gt 0) {
                $CurrentIP = $IPv4Addresses[0].Address.ToString()
                if ($IPv4Addresses[0].IPv4Mask) {
                    $PrefixLength = Convert-MaskToPrefix $IPv4Addresses[0].IPv4Mask.ToString()
                }
            }

            # First IPv4 gateway
            $Gateways = @($Properties.GatewayAddresses | Where-Object { $_.Address.AddressFamily -eq $IPv4Family -and $_.Address.ToString() -ne "0.0.0.0" })
            if ($Gateways.Count -gt 0) {
                $Gateway = $Gateways[0].Address.ToString()
            }

            # DHCP status belongs to the interface, not the address (works without a lease too)
            # GetIPv4Properties fails or returns $null if IPv4 is disabled on the adapter
            $IPv4Properties = $Properties.GetIPv4Properties()
            if ($IPv4Properties) {
                $DHCPStatus = [bool]$IPv4Properties.IsDhcpEnabled
            }
        }
        catch {
            # The adapter is shown with "-" if the information cannot be read
        }

        $Result[$Interface.Name] = [PSCustomObject]@{
            IPAddress = $CurrentIP
            Addresses = $AllAddresses
            PrefixLength = $PrefixLength
            Gateway = $Gateway
            DHCP = $DHCPStatus
        }
    }

    return $Result
}

# Takes a list of adapter names and returns their current IP information
function Format-IPList {
    param(
        [Parameter(Mandatory=$true, Position=0)]
        [string[]]$AdapterNames,

        # Information already read by Get-NetworkInterfaceInfo (read if missing)
        [Parameter(Mandatory=$false)]
        [hashtable]$InterfaceInfo
    )

    if (-not $InterfaceInfo) { $InterfaceInfo = Get-NetworkInterfaceInfo }

    foreach ($Adapter in $AdapterNames) {
        # Disabled adapters are not in the list and are shown with "-"
        $Info = $InterfaceInfo[$Adapter]

        # (The column headers in the menu come from Get-ColumnLabel)
        [PSCustomObject]@{
            Adapter = $Adapter
            CurrentIP = if ($Info) { Format-AddressText $Info } else { "-" }
            Type = if ($Info) { Format-DHCPText $Info.DHCP } else { "-" }
            Gateway = if ($Info) { $Info.Gateway } else { "-" }
        }
    }
}

# Checks that a string is a valid IPv4 address
function Test-IPv4Address {
    param(
        [Parameter(Mandatory=$true, Position=0)]
        [string]$Address
    )

    $Parsed = $null
    return (($Address -match '^\d{1,3}(\.\d{1,3}){3}$') -and [IPAddress]::TryParse($Address, [ref]$Parsed))
}

# Converts a subnet mask to a prefix length (255.255.255.0 -> 24). Returns $null for an invalid mask
function Convert-MaskToPrefix {
    param(
        [Parameter(Mandatory=$true, Position=0)]
        [string]$SubnetMask
    )

    if (-not (Test-IPv4Address $SubnetMask)) { return $null }

    # Convert each byte to bits and join them into a 32-character string
    $Bytes = ([IPAddress]$SubnetMask).GetAddressBytes()
    $Bits = ($Bytes | ForEach-Object { [Convert]::ToString($_, 2).PadLeft(8, '0') }) -join ''

    # A valid mask is contiguous ones followed by zeros
    if ($Bits -notmatch '^1{1,32}0*$') { return $null }

    return ($Bits -replace '0', '').Length
}

# Checks that two addresses are in the same subnet (e.g. IP address and gateway)
function Test-SameSubnet {
    param(
        [Parameter(Mandatory=$true, Position=0)]
        [string]$AddressA,

        [Parameter(Mandatory=$true, Position=1)]
        [string]$AddressB,

        [Parameter(Mandatory=$true, Position=2)]
        [string]$SubnetMask
    )

    $BytesA = ([IPAddress]$AddressA).GetAddressBytes()
    $BytesB = ([IPAddress]$AddressB).GetAddressBytes()
    $MaskBytes = ([IPAddress]$SubnetMask).GetAddressBytes()

    for ($i = 0; $i -lt 4; $i++) {
        if (($BytesA[$i] -band $MaskBytes[$i]) -ne ($BytesB[$i] -band $MaskBytes[$i])) { return $false }
    }
    return $true
}

# Removes an element from an array by index
function Remove-ArrayItemAt {
    param(
        [Parameter(Mandatory=$true, Position=0)]
        [object[]]$Array,

        [Parameter(Mandatory=$true, Position=1)]
        [int]$Index
    )

    $Result = @()
    for ($i = 0; $i -lt $Array.Count; $i++) {
        if ($i -ne $Index) {
            $Result += $Array[$i]
        }
    }
    return $Result
}

# Reads a required input value
function Read-RequiredInput {
    param(
        [Parameter(Mandatory=$true, Position=0)]
        [string]$Prompt,

        [Parameter(Mandatory=$false)]
        [string]$DefaultValue = ""
    )

    # Read-Host takes only one positional parameter, so the full prompt is built first
    $FullPrompt = $Prompt
    if ($DefaultValue) { $FullPrompt = "$Prompt " + ($UIText.DefaultValueHint -f $DefaultValue) }

    do {
        $UserInput = Read-Host $FullPrompt

        # Use the default value?
        if ([string]::IsNullOrWhiteSpace($UserInput) -and $DefaultValue) { $UserInput = $DefaultValue }

        # Was anything entered?
        if (-not [string]::IsNullOrWhiteSpace($UserInput)) {
            return $UserInput.Trim()
        }

        # Nothing entered
        Write-Notice -Notice $UIText.NothingEntered -ForegroundColor Red
    } while ($true)
}

# Reads an IP address or subnet mask with validation
function Read-IPv4Input {
    param(
        [Parameter(Mandatory=$true, Position=0)]
        [string]$Prompt,

        [Parameter(Mandatory=$false)]
        [string]$DefaultValue = "",

        # Is the input a subnet mask?
        [Parameter(Mandatory=$false)]
        [switch]$IsMask,

        # May the field be left empty?
        [Parameter(Mandatory=$false)]
        [switch]$Optional,

        # May several addresses be entered, separated by commas? (e.g. DNS servers)
        [Parameter(Mandatory=$false)]
        [switch]$AllowList,

        # May the user cancel with Q? An empty string is returned then
        [Parameter(Mandatory=$false)]
        [switch]$AllowCancel,

        # May the field be cleared with "-"? (used when there is a default value the user may want to remove)
        [Parameter(Mandatory=$false)]
        [switch]$AllowClear
    )

    $FullPrompt = $Prompt
    if ($AllowList) { $FullPrompt += $UIText.ListHint }
    if ($DefaultValue) { $FullPrompt += " " + ($UIText.DefaultValueHint -f $DefaultValue) }
    elseif ($Optional) { $FullPrompt += " " + $UIText.OptionalHint }
    if ($AllowClear) { $FullPrompt += " " + $UIText.ClearHint }
    if ($AllowCancel) { $FullPrompt += " " + $UIText.CancelHint }

    while ($true) {
        $UserInput = (Read-Host $FullPrompt).Trim()

        if ($AllowCancel -and $UserInput -eq "Q") { return "" }
        if ($AllowClear -and $UserInput -eq "-") { return "" }
        if (-not $UserInput -and $DefaultValue) { $UserInput = $DefaultValue }
        if (-not $UserInput -and $Optional) { return "" }

        if ($AllowList) {
            # Validate each address separately and store them in a consistent format
            $Addresses = @($UserInput -split '\s*,\s*' | Where-Object { $_ })
            $Invalid = @($Addresses | Where-Object { -not (Test-IPv4Address $_) })
            if ($Addresses.Count -gt 0 -and $Invalid.Count -eq 0) { return ($Addresses -join ", ") }
        }
        else {
            if ($IsMask) { $IsValid = $null -ne (Convert-MaskToPrefix $UserInput) } else { $IsValid = Test-IPv4Address $UserInput }
            if ($IsValid) { return $UserInput }
        }

        Write-Notice $UIText.InvalidFormat -ForegroundColor Red
    }
}

# Yes/no question. Always answered with Y or N (regardless of language). Returns $true for Y and $false for N
function Read-YesNo {
    param(
        [Parameter(Mandatory=$true, Position=0)]
        [string]$Prompt,

        # Answer used when the user only presses Enter (shown in the prompt). Empty = an answer is required
        [Parameter(Mandatory=$false)]
        [ValidateSet("", "Y", "N")]
        [string]$Default = ""
    )

    $FullPrompt = "$Prompt (Y/N)"
    if ($Default) { $FullPrompt += " " + ($UIText.DefaultValueHint -f $Default) }

    while ($true) {
        $Answer = (Read-Host $FullPrompt).Trim()
        if ($Answer -eq "" -and $Default) { $Answer = $Default }
        if ($Answer -eq "Y") { return $true }
        if ($Answer -eq "N") { return $false }
        Write-Notice $UIText.InvalidYesNo -ForegroundColor Red
    }
}

# Returns the header shown for a column in the menus (property names are in English)
function Get-ColumnLabel {
    param(
        [Parameter(Mandatory=$true, Position=0)]
        [string]$Property
    )

    $Label = $UIText["Column$Property"]
    if ($Label) { return $Label }
    return $Property
}

# Formats a count with the singular or plural text from the language file, e.g. "1 entry" or "3 entries"
# $Noun is the start of the text keys: "Favorite" uses FavoriteCountOne and FavoriteCountMany
function Format-Count {
    param(
        [Parameter(Mandatory=$true, Position=0)]
        [int]$Count,

        [Parameter(Mandatory=$true, Position=1)]
        [ValidateSet("Favorite", "History")]
        [string]$Noun
    )

    if ($Count -eq 1) { return $UIText["$($Noun)CountOne"] }
    return ($UIText["$($Noun)CountMany"] -f $Count)
}

# Lets the user choose from a menu. Q/q cancels
# Returns the chosen object, "D" if "Done" was chosen, the letter of an extra option (e.g. "M") or "Q" if the user cancelled
function Read-UserChoice {
    [CmdletBinding()]
    param(
        # Array of strings or objects (may be empty, then only extra options and Q can be chosen)
        [Parameter(Mandatory=$true, Position=0)]
        [AllowEmptyCollection()]
        [object[]]$Choices,

        # Menu heading
        [Parameter(Mandatory=$false)]
        [string]$Title = $UIText.DefaultMenuTitle,

        # Which columns/data to show when Choices contains objects
        [Parameter(Mandatory=$false)]
        [string[]]$DisplayProperties = @(),

        # Show "Done"
        [Parameter(Mandatory=$false)]
        [bool]$ShowDone = $false,

        # Show column headers
        [Parameter(Mandatory=$false)]
        [bool]$ShowTitles = $false,

        # Text for the Q option
        [Parameter(Mandatory=$false)]
        [string]$QuitText = $UIText.Quit,

        # Extra options chosen with a letter, e.g. [ordered]@{ M = "Manage..." }
        [Parameter(Mandatory=$false)]
        [System.Collections.IDictionary]$ExtraOptions = @{},

        # Property of the Choices objects holding the row color (e.g. "Green"), empty = default color
        [Parameter(Mandatory=$false)]
        [string]$ColorProperty,

        # Choice used when the user only presses Enter, as if it had been typed (e.g. "R" = refresh, "1" = the first row).
        # Shown in the prompt as the default value. Empty = an empty input is invalid
        [Parameter(Mandatory=$false)]
        [string]$EmptyChoice,

        # Do not write "(none)" when Choices is empty (for menus that only have letter options)
        [Parameter(Mandatory=$false)]
        [switch]$NoEmptyText
    )

    # Initialize variables
    $MenuList = @()
    $MaxChoice = $Choices.Count

    # Determine columns (always the same for all rows, even if the first object lacks a property)
    if ($DisplayProperties.Count -gt 0) {
        $DisplayHeaders = @("#") + @($DisplayProperties | ForEach-Object { Get-ColumnLabel $_ })
    } else {
        $DisplayHeaders = @("#", (Get-ColumnLabel "Option"))
    }

    # Prepare the objects for Format-Table
    for ($i = 0; $i -lt $Choices.Count; $i++) {
        $Index = $i + 1
        $CurrentObject = $Choices[$i]

        # Base object for the table
        $ItemHashTable = [ordered]@{
            "#" = $Index
            "OriginalObject" = $CurrentObject
        }

        if ($DisplayProperties.Count -gt 0) {
            # Add the specified properties (a missing property gives an empty cell)
            foreach ($PropName in $DisplayProperties) {
                $ItemHashTable[(Get-ColumnLabel $PropName)] = "$($CurrentObject.$PropName)"
            }
        } else {
            # No column specified, show the object as text in one column
            $ItemHashTable[(Get-ColumnLabel "Option")] = "$CurrentObject"
        }

        $MenuList += [PSCustomObject]$ItemHashTable
    }

    # Show "Done"?
    if ($ShowDone) {
        # Create a row with number 0, empty cells and the text "Done" in the first column
        $ReadyObject = [ordered]@{ "#" = 0 }
        foreach ($Header in $DisplayHeaders[1..($DisplayHeaders.Count - 1)]) {
            $ReadyObject[$Header] = ""
        }
        $ReadyObject[$DisplayHeaders[1]] = $UIText.Done
        $ReadyObject["OriginalObject"] = $UIText.Done

        $OptionList = @([PSCustomObject]$ReadyObject) + $MenuList
    } else {
        # Do not add "Done"
        $OptionList = $MenuList
    }

    # Calculate the current console width
    $ConsoleWidth = $Host.UI.RawUI.BufferSize.Width - 2
    if ($ConsoleWidth -le 0) { $ConsoleWidth = 80 } # Use 80 if the value is wrong

    Write-Host "`n$Title" -ForegroundColor Yellow
    Write-Host "------------------------------------"

    if (@($OptionList).Count -gt 0) {
        # Generate the table and remove all empty lines
        $TableString = $OptionList | Format-Table -Property $DisplayHeaders -AutoSize | Out-String -Width $ConsoleWidth
        $TableLines = @($TableString -split "\r?\n" | Where-Object { $_.Trim() -ne "" })

        # The first two lines are header and separator, the rest is one line per option in the same order as $OptionList
        # (Format-Table truncates long lines instead of wrapping them, so the order holds)
        if ($ShowTitles) {
            Write-Host $TableLines[0]
            Write-Host $TableLines[1]
        }
        for ($Line = 2; $Line -lt $TableLines.Count; $Line++) {
            $RowObject = @($OptionList)[$Line - 2].OriginalObject
            if ($ColorProperty -and $RowObject -isnot [string] -and $RowObject.$ColorProperty) {
                Write-Host $TableLines[$Line] -ForegroundColor $RowObject.$ColorProperty
            } else {
                Write-Host $TableLines[$Line]
            }
        }
    } elseif (-not $NoEmptyText) {
        Write-Host " $($UIText.NoItems)"
    }

    # Extra options (letters) and Q
    foreach ($Key in $ExtraOptions.Keys) {
        Write-Host "$Key. $($ExtraOptions[$Key])"
    }
    Write-Host "Q. $QuitText"
    Write-Host "------------------------------------"

    # Build the text with valid choices, e.g. "1-3, M eller Q"
    $MinChoice = if ($ShowDone) { 0 } else { 1 }
    $ValidTexts = @()
    if ($MaxChoice -ge $MinChoice) { $ValidTexts += "$MinChoice-$MaxChoice" }
    $ValidTexts += @($ExtraOptions.Keys)
    $ChoiceText = if ($ValidTexts.Count -gt 0) { $UIText.ChoiceOrQ -f ($ValidTexts -join ", ") } else { "Q" }
    $ChoicePrompt = $UIText.EnterChoice -f $ChoiceText
    if ($EmptyChoice) { $ChoicePrompt += " " + ($UIText.DefaultValueHint -f $EmptyChoice) }

    # User choice
    while ($true) {
        $Choice = (Read-Host $ChoicePrompt).Trim()

        # Only Enter: the default choice
        if ($Choice -eq "" -and $EmptyChoice) { $Choice = $EmptyChoice }

        # Q chosen
        if ($Choice -eq 'Q') {
            return "Q"
        }

        # Extra option chosen (case-insensitive), return the letter as defined
        foreach ($Key in $ExtraOptions.Keys) {
            if ($Choice -eq $Key) { return [string]$Key }
        }

        # TryParse so that text does not cause an error
        $Number = 0
        if ([int]::TryParse($Choice, [ref]$Number)) {

            # Done chosen
            if ($Number -eq 0 -and $ShowDone) {
                return "D"
            }

            # A specific choice, return the original object
            if ($Number -ge 1 -and $Number -le $MaxChoice) {
                return $MenuList[$Number - 1].OriginalObject
            }
        }

        Write-Host $UIText.InvalidChoice -ForegroundColor Red
    }
}

# Shows the system's network adapters (not already selected) and lets the user pick one and enter an alias
# Returns an object with Name and Alias, "D" (Done), "Q" (Cancel) or $null if no adapters are left to choose
function Select-NewAdapter {
    param(
        # Adapters already selected
        [Parameter(Mandatory=$false)]
        [string[]]$ExcludeNames,

        [Parameter(Mandatory=$false)]
        [bool]$ShowDone = $false,

        [Parameter(Mandatory=$false)]
        [string]$Title = $UIText.ChooseNewAdapter,

        [Parameter(Mandatory=$false)]
        [string]$QuitText = $UIText.Quit
    )

    # Adapters on the system that have not been selected yet
    $AvailableNames = Get-SystemAdapters -ExcludeNames $ExcludeNames | Select-Object -ExpandProperty Name
    if (-not $AvailableNames) { return $null }

    # Build the list with current IP address
    Write-Host $UIText.ReadingIP
    $AdapterList = Format-IPList $AvailableNames

    $ExtraOptions = [ordered]@{ A = $UIText.AddAllAdapters }
    $Choice = Read-UserChoice $AdapterList -Title $Title -DisplayProperties @("Adapter", "CurrentIP", "Type", "Gateway") -ShowDone $ShowDone -ShowTitles $true -QuitText $QuitText -ExtraOptions $ExtraOptions

    # A: all the listed adapters at once, with the adapter name as alias
    if ($Choice -is [string] -and $Choice -eq "A") {
        return @($AvailableNames | ForEach-Object { [PSCustomObject]@{ Name = $_; Alias = $_ } })
    }

    # "Q" or "D" is returned as text
    if ($Choice -is [string]) { return $Choice }

    # Ask for an alias for the chosen adapter
    $AdapterName = $Choice.Adapter
    $AdapterAlias = Read-RequiredInput ($UIText.EnterAlias -f $AdapterName) -DefaultValue $AdapterName

    return [PSCustomObject]@{
        Name = $AdapterName
        Alias = $AdapterAlias
    }
}

# Converts favorites to menu objects. Index points back to the favorite's position in the list
function Get-FavoriteDisplayList {
    param(
        [Parameter(Mandatory=$true, Position=0)]
        [AllowEmptyCollection()]
        [object[]]$Favorites
    )

    for ($i = 0; $i -lt $Favorites.Count; $i++) {
        $Favorite = $Favorites[$i]
        $Item = Get-ConfigDisplayItem $Favorite -Name $Favorite.Name -Index $i -Source "Favorite"
        $Item | Add-Member -NotePropertyName Group -NotePropertyValue (Get-FavoriteGroup $Favorite)
        $Item
    }
}

# Returns the favorite's group (the "Group" property in Config.json), or "" if it has none
function Get-FavoriteGroup {
    param(
        [Parameter(Mandatory=$true, Position=0)]
        [psobject]$Favorite
    )

    return "$($Favorite.Group)".Trim()
}

# Returns the names of the favorite groups in the order they first appear in the list
function Get-FavoriteGroupNames {
    param(
        [Parameter(Mandatory=$true, Position=0)]
        [AllowEmptyCollection()]
        [object[]]$Favorites
    )

    $Names = @()
    foreach ($Favorite in $Favorites) {
        $Group = Get-FavoriteGroup $Favorite
        # -notcontains is case-insensitive, so "office" and "Office" become the same group
        if ($Group -and $Names -notcontains $Group) { $Names += $Group }
    }
    return $Names
}

# Builds the favorite list for an adapter, with colors (see Get-ConfigRowColor). Without -AdapterName there are no colors
# Without -Group: favorites without a group, followed by one row per group (Source = "Group")
# With -Group: the favorites in that group
function Get-FavoriteMenuList {
    param(
        [Parameter(Mandatory=$true, Position=0)]
        [AllowEmptyCollection()]
        [object[]]$Favorites,

        [Parameter(Mandatory=$false)]
        [string]$Group = "",

        [Parameter(Mandatory=$false)]
        [hashtable]$InterfaceInfo,

        [Parameter(Mandatory=$false)]
        [string]$AdapterName
    )

    $AllItems = @(Get-FavoriteDisplayList $Favorites)
    foreach ($Item in $AllItems) {
        $RowColor = if ($AdapterName) { Get-ConfigRowColor $Favorites[$Item.Index] $InterfaceInfo $AdapterName } else { "" }
        $Item | Add-Member -NotePropertyName RowColor -NotePropertyValue $RowColor
    }

    # The favorites on this level (-eq is case-insensitive)
    $AllItems | Where-Object { $_.Group -eq $Group }

    # At the top level: one row per group, green if the adapter's current setting is in the group
    if (-not $Group) {
        foreach ($GroupName in (Get-FavoriteGroupNames $Favorites)) {
            $GroupItems = @($AllItems | Where-Object { $_.Group -eq $GroupName })
            $Count = $GroupItems.Count
            [PSCustomObject]@{
                Name = "$GroupName >"
                Type = $UIText.TypeGroup
                Address = Format-Count $Count "Favorite"
                Gateway = ""
                DNS = ""
                Source = "Group"
                Group = $GroupName
                RowColor = if (@($GroupItems | Where-Object { $_.RowColor -eq "Green" }).Count -gt 0) { "Green" } else { "" }
            }
        }
    }
}

# Converts a favorite or history entry to a menu row
function Get-ConfigDisplayItem {
    param(
        [Parameter(Mandatory=$true, Position=0)]
        [psobject]$Config,

        [Parameter(Mandatory=$true)]
        [string]$Name,

        [Parameter(Mandatory=$true)]
        [int]$Index,

        [Parameter(Mandatory=$true)]
        [string]$Source
    )

    if ($Config.Type -eq "DHCP") {
        $TypeText = "DHCP"
        $IPText = "-"
        $GatewayText = "-"
        $DNSText = "-"
    } else {
        $TypeText = $UIText.TypeStatic
        $IPText = "-"
        if ($Config.IPAddress) {
            # Show the mask as a prefix length, e.g. 192.168.1.10/24
            $Prefix = if ($Config.SubnetMask) { Convert-MaskToPrefix $Config.SubnetMask } else { $null }
            $IPText = if ($Prefix) { "$($Config.IPAddress)/$Prefix" } else { $Config.IPAddress }
        }
        $GatewayText = if ($Config.Gateway) { $Config.Gateway } else { "-" }
        $DNSText = if ($Config.DNSServer) { $Config.DNSServer } else { "-" }
    }

    # (The column headers in the menu come from Get-ColumnLabel)
    [PSCustomObject]@{
        Name = $Name
        Type = $TypeText
        Address = $IPText
        Gateway = $GatewayText
        DNS = $DNSText
        Index = $Index
        Source = $Source
    }
}

# Checks whether a favorite/history entry matches the adapter's current setting
# DHCP: the adapter has DHCP enabled. Static: the adapter has a static IP with the same address and subnet mask
function Test-ConfigActive {
    param(
        [Parameter(Mandatory=$true, Position=0)]
        [psobject]$Config,

        # The adapter's information from Get-NetworkInterfaceInfo ($null if the adapter is missing)
        [Parameter(Mandatory=$false, Position=1)]
        [psobject]$Info
    )

    if (-not $Info) { return $false }
    if ($Config.Type -eq "DHCP") { return ($Info.DHCP -eq $true) }
    if ($Info.DHCP -ne $false -or $Info.IPAddress -ne $Config.IPAddress) { return $false }

    # The same subnet mask too (when the adapter's prefix length is known)
    if ($Info.PrefixLength -and $Config.SubnetMask) {
        return ((Convert-MaskToPrefix $Config.SubnetMask) -eq $Info.PrefixLength)
    }
    return $true
}

# Name of the static favorite that matches the adapter's current setting (see Test-ConfigActive), e.g. "Office".
# With several matching favorites: "Office (+1)". Empty for DHCP, a missing adapter or when no favorite matches
function Get-ActiveFavoriteText {
    param(
        [Parameter(Mandatory=$false, Position=0)]
        [psobject]$Info,

        [Parameter(Mandatory=$true, Position=1)]
        [AllowEmptyCollection()]
        [object[]]$Favorites
    )

    if (-not $Info -or $Info.DHCP -ne $false) { return "" }
    $Names = @($Favorites | Where-Object { $_.Type -eq "Static" -and (Test-ConfigActive $_ $Info) } | ForEach-Object { $_.Name })
    if ($Names.Count -eq 0) { return "" }
    if ($Names.Count -eq 1) { return $Names[0] }
    return "{0} (+{1})" -f $Names[0], ($Names.Count - 1)
}

# Checks whether an IP address is already used by an adapter other than $AdapterName
# Returns the other adapter's name, or $null if the address is free
function Get-IPConflictAdapter {
    param(
        [Parameter(Mandatory=$false, Position=0)]
        [string]$IPAddress,

        # Information from Get-NetworkInterfaceInfo
        [Parameter(Mandatory=$true, Position=1)]
        [hashtable]$InterfaceInfo,

        # The adapter being configured (not counted as a conflict)
        [Parameter(Mandatory=$true, Position=2)]
        [string]$AdapterName
    )

    if (-not $IPAddress) { return $null }

    foreach ($Name in $InterfaceInfo.Keys) {
        if ($Name -eq $AdapterName) { continue }
        if ($IPAddress -in @($InterfaceInfo[$Name].Addresses)) { return $Name }
    }
    return $null
}

# Returns the adapter name with alias if the adapter is in the configuration, e.g. "Office (Ethernet)"
function Get-AdapterDisplayName {
    param(
        [Parameter(Mandatory=$true, Position=0)]
        [string]$AdapterName
    )

    $Configured = @(Get-ConfigList Adapters | Where-Object { $_.Name -eq $AdapterName })
    if ($Configured.Count -gt 0 -and $Configured[0].Alias -ne $AdapterName) { return "$($Configured[0].Alias) ($AdapterName)" }
    return $AdapterName
}

# Returns the color of a favorite/history entry in the list for an adapter:
# Red = the IP address is already used by another adapter, Green = the adapter's current setting, "" = no color
function Get-ConfigRowColor {
    param(
        [Parameter(Mandatory=$true, Position=0)]
        [psobject]$Config,

        [Parameter(Mandatory=$true, Position=1)]
        [hashtable]$InterfaceInfo,

        [Parameter(Mandatory=$true, Position=2)]
        [string]$AdapterName
    )

    if ($Config.Type -eq "Static" -and (Get-IPConflictAdapter $Config.IPAddress $InterfaceInfo $AdapterName)) { return "Red" }
    if (Test-ConfigActive $Config $InterfaceInfo[$AdapterName]) { return "Green" }
    return ""
}

## Configuration handling

# Returns one of the lists in the configuration (adapters, favorites or history) without empty entries
# Use as @(Get-ConfigList Favorites) so the result is always an array
function Get-ConfigList {
    param(
        [Parameter(Mandatory=$true, Position=0)]
        [ValidateSet("Adapters", "Favorites", "History")]
        [string]$Name
    )

    $Property = switch ($Name) {
        "Adapters" { "NetworkAdapters" }
        "Favorites" { "FavoriteConfigurations" }
        "History" { "History" }
    }
    $Global:ConfigData.$Property | Where-Object { $null -ne $_ }
}

# Loads the configuration from Config.json
function Import-ConfigData {
    # Check whether the config file exists
    # Start the wizard if it does not
    if (-not (Test-Path $ConfigFile)) {
        Write-Notice ($UIText.WizardStarting -f $ConfigFile) -ForegroundColor Yellow
        $Global:ConfigData = Get-DefaultConfig
        Save-ConfigData
        # Wait for Enter so the summary can be read before the start page is shown
        Write-Host ("`n" + ($UIText.ConfigSaved -f $ConfigFile)) -ForegroundColor Green
        Wait-Enter
        return
    }

    # Try to read the config file (UTF8 is required for non-ASCII characters in PS 5.1)
    try {
        $Global:ConfigData = Get-Content $ConfigFile -Raw -Encoding UTF8 | ConvertFrom-Json -ErrorAction Stop
        if ($null -eq $Global:ConfigData) { throw $UIText.ConfigFileEmpty }
    }
    catch {
        Write-Host ("`n" + ($UIText.ConfigLoadError -f $ConfigFile)) -ForegroundColor Red
        Write-Host ($UIText.ErrorDetail -f $_.Exception.Message) -ForegroundColor Red
        Write-Host $UIText.ConfigLoadHint -ForegroundColor Yellow
        Wait-Enter
        exit 1
    }

    # Make sure all properties exist (the file may be older or edited by hand)
    foreach ($Property in @("NetworkAdapters", "FavoriteConfigurations", "History")) {
        if ($Global:ConfigData.PSObject.Properties.Name -notcontains $Property) {
            $Global:ConfigData | Add-Member -NotePropertyName $Property -NotePropertyValue @()
        }
    }
}

# Saves the configuration to Config.json. Shows nothing unless an error occurs
# (the action that changed the configuration shows what was changed)
function Save-ConfigData {
    try {
        $Global:ConfigData | ConvertTo-Json -Depth 5 | Set-Content $ConfigFile -Encoding UTF8 -Force
    }
    catch {
        Write-Notice -Notice ("`n" + ($UIText.ConfigSaveError -f $ConfigFile, $_.Exception.Message)) -ForegroundColor Red -SleepTime 4
    }
}

## IP history

# Compares two static configurations (IP, mask, gateway and DNS)
function Test-SameStaticConfig {
    param(
        [Parameter(Mandatory=$true, Position=0)]
        [psobject]$ConfigA,

        [Parameter(Mandatory=$true, Position=1)]
        [psobject]$ConfigB
    )

    foreach ($Prop in @("IPAddress", "SubnetMask", "Gateway", "DNSServer")) {
        # String interpolation makes $null and "" count as equal
        if ("$($ConfigA.$Prop)" -ne "$($ConfigB.$Prop)") { return $false }
    }
    return $true
}

# Adds an entry first in the history and saves. The same configuration is never stored twice
function Add-HistoryEntry {
    param(
        [Parameter(Mandatory=$true, Position=0)]
        [psobject]$Entry
    )

    $History = @(Get-ConfigList History)

    # Remove earlier identical entries, the new one goes first
    $History = @($History | Where-Object { -not (Test-SameStaticConfig $_ $Entry) })
    $NewHistory = @($Entry) + $History

    # Keep only the most recent entries
    if ($NewHistory.Count -gt $MaxHistory) {
        $NewHistory = $NewHistory[0..($MaxHistory - 1)]
    }

    $Global:ConfigData.History = $NewHistory
    Save-ConfigData
}

# Converts the history to objects for the history menu (most recent first)
# Index points back to the entry's position in the history. The Favorite column shows the name if the entry is already a favorite
function Get-HistoryDisplayList {
    param(
        [Parameter(Mandatory=$true, Position=0)]
        [AllowEmptyCollection()]
        [object[]]$History,

        [Parameter(Mandatory=$true, Position=1)]
        [AllowEmptyCollection()]
        [object[]]$Favorites
    )

    for ($i = 0; $i -lt $History.Count; $i++) {
        $Entry = $History[$i]

        # Is the same configuration already a favorite?
        $FavoriteName = ""
        foreach ($Favorite in $Favorites) {
            if ($Favorite.Type -eq "Static" -and (Test-SameStaticConfig $Favorite $Entry)) { $FavoriteName = $Favorite.Name; break }
        }

        $Item = Get-ConfigDisplayItem $Entry -Name ($UIText.HistoryEntryName -f $Entry.Timestamp) -Index $i -Source "History"
        $Item | Add-Member -NotePropertyName LastUsed -NotePropertyValue $Entry.Timestamp
        $Item | Add-Member -NotePropertyName Favorite -NotePropertyValue $FavoriteName
        $Item
    }
}

# Reads a name for a new favorite (must not already exist)
function Read-FavoriteName {
    $ExistingNames = @(Get-ConfigList Favorites | ForEach-Object { $_.Name })

    do {
        $Name = Read-RequiredInput $UIText.EnterFavoriteName
        $NameTaken = $Name -in $ExistingNames
        if ($NameTaken) {
            Write-Notice ($UIText.FavoriteNameTaken -f $Name) -ForegroundColor Red
        }
    } while ($NameTaken)

    return $Name
}

# Lets the user choose a group for a new favorite: no group, an existing one or a new one (N)
# Returns the group name, "" for no group or $null if the user cancels (Q)
function Read-FavoriteGroup {
    $Favorites = @(Get-ConfigList Favorites)
    $Groups = @(Get-FavoriteGroupNames $Favorites)

    $Options = @([PSCustomObject]@{ Group = $UIText.NoGroup; Value = "" })
    foreach ($Group in $Groups) { $Options += [PSCustomObject]@{ Group = $Group; Value = $Group } }

    # Only Enter = 1 (no group)
    $ExtraOptions = [ordered]@{ N = $UIText.NewGroup }
    $Choice = Read-UserChoice $Options -Title $UIText.ChooseGroup -DisplayProperties @("Group") -ExtraOptions $ExtraOptions -QuitText $UIText.Cancel -EmptyChoice "1"

    # A letter is returned as text, otherwise the chosen object
    if ($Choice -isnot [string]) { return $Choice.Value }
    if ($Choice -eq "Q") { return $null }

    $NewGroup = Read-RequiredInput $UIText.EnterGroupName
    # If the group already exists (case-insensitive), the existing spelling is used
    $Existing = @($Groups | Where-Object { $_ -eq $NewGroup })
    if ($Existing.Count -gt 0) { return $Existing[0] }
    return $NewGroup
}

# Asks for ping address, name and group and saves a new favorite
# $Config is a DHCP configuration (Type) or a static one (Type, IPAddress, SubnetMask, Gateway, DNSServer)
function Save-NewFavorite {
    param(
        [Parameter(Mandatory=$true, Position=0)]
        [psobject]$Config
    )

    # Address suggested for the test ping after the favorite is applied (empty = the gateway is suggested)
    $PingAddress = Read-IPv4Input $UIText.EnterFavoritePingAddress -Optional

    $Name = Read-FavoriteName
    $Group = Read-FavoriteGroup
    if ($null -eq $Group) {
        Write-Notice $UIText.FavoriteNotSaved -ForegroundColor Yellow
        return
    }

    # Group is only added if the favorite has a group, right after Name in Config.json
    $NewFavorite = [ordered]@{ Name = $Name }
    if ($Group) { $NewFavorite.Group = $Group }
    $NewFavorite.Type = $Config.Type
    if ($Config.Type -eq "Static") {
        foreach ($Property in @("IPAddress", "SubnetMask", "Gateway", "DNSServer")) {
            $NewFavorite[$Property] = "$($Config.$Property)"
        }
    }
    # PingAddress is only added if one was entered
    if ($PingAddress) { $NewFavorite.PingAddress = $PingAddress }

    $Global:ConfigData.FavoriteConfigurations = @(Get-ConfigList Favorites) + [PSCustomObject]$NewFavorite
    Save-ConfigData

    $Message = if ($Group) { $UIText.FavoriteAddedToGroup -f $Name, $Group } else { $UIText.FavoriteAdded -f $Name }
    Write-Notice ("`n" + $Message) -ForegroundColor Green
}

# Shows the history as a list and lets the user choose an entry
# With -AdapterName the rows are colored as in the favorite list (green = adapter's current, red = IP used by another adapter)
# Returns the chosen entry (display object with Index and Favorite), a letter from ExtraOptions or "Q"
function Read-HistoryChoice {
    param(
        [Parameter(Mandatory=$true, Position=0)]
        [AllowEmptyCollection()]
        [object[]]$History,

        [Parameter(Mandatory=$true, Position=1)]
        [AllowEmptyCollection()]
        [object[]]$Favorites,

        [Parameter(Mandatory=$true)]
        [string]$Title,

        [Parameter(Mandatory=$false)]
        [hashtable]$InterfaceInfo,

        [Parameter(Mandatory=$false)]
        [string]$AdapterName,

        [Parameter(Mandatory=$false)]
        [System.Collections.IDictionary]$ExtraOptions = @{}
    )

    $HistoryList = @(Get-HistoryDisplayList $History $Favorites)

    if ($AdapterName) {
        if (-not $InterfaceInfo) { $InterfaceInfo = Get-NetworkInterfaceInfo }
        foreach ($Item in $HistoryList) {
            $Item | Add-Member -NotePropertyName RowColor -NotePropertyValue (Get-ConfigRowColor $History[$Item.Index] $InterfaceInfo $AdapterName)
        }
    }

    return Read-UserChoice $HistoryList -Title $Title -DisplayProperties @("LastUsed", "Address", "Gateway", "DNS", "Favorite") -ShowTitles $true -ColorProperty "RowColor" -ExtraOptions $ExtraOptions -QuitText $UIText.Back
}

# Saves a history entry as a new favorite. The settings can be edited first, then the name is asked for
function Save-HistoryAsFavorite {
    param(
        [Parameter(Mandatory=$true, Position=0)]
        [psobject]$Entry
    )

    # Show what will be saved and offer to edit it first (Enter keeps each value)
    $GatewayText = if ($Entry.Gateway) { $Entry.Gateway } else { "-" }
    $DNSText = if ($Entry.DNSServer) { $Entry.DNSServer } else { "-" }
    Write-Host ("`n" + ($UIText.EntrySummary -f $Entry.IPAddress, $Entry.SubnetMask, $GatewayText, $DNSText)) -ForegroundColor Cyan

    if (Read-YesNo $UIText.EditBeforeSave) {
        Write-Host $UIText.EnterKeepsValue -ForegroundColor DarkGray
        $Edited = Read-StaticConfig -Defaults $Entry
        if (-not $Edited) {
            Write-Notice $UIText.FavoriteNotSaved -ForegroundColor Yellow
            return
        }
        $Entry = $Edited
    }

    Save-NewFavorite $Entry
}

# Manage menu: choose a history entry and save it as a favorite
function Add-FavoriteFromHistory {
    Write-Title $UIText.SaveFromHistoryTitle

    $History = @(Get-ConfigList History)
    $Favorites = @(Get-ConfigList Favorites)

    if ($History.Count -eq 0) {
        Write-Notice $UIText.HistoryEmpty -ForegroundColor Yellow
        return
    }

    $Choice = Read-HistoryChoice $History $Favorites -Title $UIText.ChooseEntryToSave

    # "Q" is returned as text
    if ($Choice -is [string]) { return }

    if ($Choice.Favorite) {
        Write-Notice ($UIText.AlreadyFavorite -f $Choice.Favorite) -ForegroundColor Yellow
        return
    }

    Save-HistoryAsFavorite $History[$Choice.Index]
}

# Manage menu: delete single history entries, or the whole history with A
function Remove-HistoryEntry {
    do {
        Write-Title $UIText.RemoveHistoryTitle

        $History = @(Get-ConfigList History)
        $Favorites = @(Get-ConfigList Favorites)

        if ($History.Count -eq 0) {
            Write-Notice $UIText.HistoryEmpty -ForegroundColor Yellow
            return
        }

        $ExtraOptions = [ordered]@{ A = $UIText.RemoveAllHistory }
        $Choice = Read-HistoryChoice $History $Favorites -Title $UIText.ChooseEntryToRemove -ExtraOptions $ExtraOptions

        if ($Choice -is [string]) {
            if ($Choice -eq "A" -and (Read-YesNo ($UIText.ConfirmRemoveAllHistory -f (Format-Count $History.Count "History")))) {
                $Global:ConfigData.History = @()
                Save-ConfigData
                Write-Notice $UIText.HistoryCleared -ForegroundColor Green
                return
            }
            # Q (or No to deleting everything)
            if ($Choice -eq "Q") { return }
        }
        else {
            # A single entry: deleted directly (favorites are not affected), the list is shown again
            $Removed = $History[$Choice.Index]
            $Global:ConfigData.History = @(Remove-ArrayItemAt $History $Choice.Index)
            Save-ConfigData
            Write-Notice ($UIText.HistoryEntryRemoved -f $Removed.IPAddress, $Removed.Timestamp) -ForegroundColor Green
        }
    } while ($true)
}

# Creates a new config file ---WIZARD---
function Get-DefaultConfig {
    $Title = $UIText.WizardTitle
    $Body = $UIText.WizardBody

    $SelectedAdapters = @()
    $FavoriteConfigs = @()

    # Check that the system has network adapters
    if (-not (Get-SystemAdapters)) {
        Write-Notice -Notice $UIText.NoSystemAdapters -ForegroundColor Red
        exit 1
    }

    do {
        # Write title
        Write-Title $Title $Body

        $Result = Select-NewAdapter -ExcludeNames $SelectedAdapters.Name -ShowDone $true

        # No adapters left to choose
        if ($null -eq $Result) {
            Write-Notice $UIText.AllAdaptersSelected -ForegroundColor Green
            break
        }

        # "Q" or "D" is returned as text
        if ($Result -is [string]) {
            if ($Result -eq "Q") {
                # The user chose Q, cancel the whole configuration
                Write-Notice $UIText.WizardCancelled -ForegroundColor Red
                exit 1
            }

            # The user chose "Done", at least one adapter is required
            if ($SelectedAdapters.Count -eq 0) {
                Write-Notice $UIText.SelectAtLeastOne -ForegroundColor Red
                continue
            }
            break
        }

        # Add to the list (A gives all the remaining adapters at once)
        foreach ($Adapter in @($Result)) {
            $SelectedAdapters += $Adapter
            Write-Host ($UIText.WizardAdapterAdded -f $Adapter.Name, $Adapter.Alias) -ForegroundColor Green
        }
        Start-Sleep -Milliseconds 1500

    } while ($true)

    # Add DHCP
    $FavoriteConfigs += [PSCustomObject]@{
        Name = "Standard DHCP"
        Type = "DHCP"
    }

    # Add the EXAMPLE configuration?
    if (Read-YesNo ($UIText.AddExampleQuestion -f $UIText.ExampleFavoriteName)) {
        $FavoriteConfigs += [PSCustomObject]@{
            Name = $UIText.ExampleFavoriteName
            Type = "Static"
            IPAddress = "192.168.1.100"
            SubnetMask = "255.255.255.0"
            Gateway = "192.168.1.1"
            DNSServer = "8.8.8.8"
        }
        Write-Host $UIText.ExampleAdded -ForegroundColor Green
    } else {
        Write-Host $UIText.ExampleSkipped -ForegroundColor Yellow
    }

    Write-Host $UIText.WizardDone -ForegroundColor Green

    # Create the complete configuration object
    return [PSCustomObject]@{
        NetworkAdapters = $SelectedAdapters
        FavoriteConfigurations = $FavoriteConfigs
        History = @()
    }
}

## Configuration editing

function Add-Adapter {
    Write-Title $UIText.AddAdapterTitle $UIText.AddAdapterBody

    # Read the current adapters (filters out $null in case the property is missing in the file)
    $CurrentAdapters = @(Get-ConfigList Adapters)

    $NewAdapter = Select-NewAdapter -ExcludeNames $CurrentAdapters.Name -QuitText $UIText.Back

    if ($null -eq $NewAdapter) {
        Write-Notice $UIText.AllAdaptersAdded -ForegroundColor Yellow
        return
    }

    # "Q" is returned as text
    if ($NewAdapter -is [string]) { return }

    # One adapter, or all of them with A
    $NewAdapters = @($NewAdapter)
    $Global:ConfigData.NetworkAdapters = $CurrentAdapters + $NewAdapters
    Save-ConfigData
    foreach ($Adapter in $NewAdapters) {
        Write-Host ($UIText.AdapterAdded -f $Adapter.Name, $Adapter.Alias) -ForegroundColor Green
    }
    Start-Sleep -Milliseconds 1500
}

function Remove-Adapter {
    Write-Title $UIText.RemoveAdapterTitle

    $CurrentAdapters = @(Get-ConfigList Adapters)

    if ($CurrentAdapters.Count -eq 0) {
        Write-Notice $UIText.NoAdaptersToRemove -ForegroundColor Red
        return
    }

    # (The column headers in the menu come from Get-ColumnLabel)
    $AdapterList = for ($i = 0; $i -lt $CurrentAdapters.Count; $i++) {
        [PSCustomObject]@{
            Alias = $CurrentAdapters[$i].Alias
            Adapter = $CurrentAdapters[$i].Name
            Index = $i
        }
    }

    $RemoveChoice = Read-UserChoice @($AdapterList) -Title $UIText.ChooseAdapterToRemove -DisplayProperties @("Alias", "Adapter") -ShowTitles $true -QuitText $UIText.Back

    # "Q" is returned as text
    if ($RemoveChoice -is [string]) { return }

    # The adapter is only removed from the list, its settings are not changed
    $RemovedName = $CurrentAdapters[$RemoveChoice.Index].Name
    $Global:ConfigData.NetworkAdapters = @(Remove-ArrayItemAt $CurrentAdapters $RemoveChoice.Index)
    Save-ConfigData
    Write-Notice ($UIText.AdapterRemoved -f $RemovedName) -ForegroundColor Green
}

function Add-Favorite {
    Write-Title $UIText.AddFavoriteTitle

    $TypeOptions = @(
        [PSCustomObject]@{ Option = $UIText.TypeOptionDhcp; Type = "DHCP" }
        [PSCustomObject]@{ Option = $UIText.TypeOptionStatic; Type = "Static" }
    )
    $TypeChoice = Read-UserChoice $TypeOptions -Title $UIText.ChooseConfigType -DisplayProperties @("Option") -QuitText $UIText.Back

    # "Q" is returned as text
    if ($TypeChoice -is [string]) { return }

    # Static: the IP settings first (Q at the IP address cancels), then name and group
    if ($TypeChoice.Type -eq "Static") {
        $Config = Read-StaticConfig
        if (-not $Config) {
            Write-Notice $UIText.FavoriteNotAdded -ForegroundColor Yellow
            return
        }
    } else {
        $Config = [PSCustomObject]@{ Type = "DHCP" }
    }

    Save-NewFavorite $Config
}

# Reads a static IP configuration (IP, mask, gateway and DNS) with validation
# Used for new favorites, manual input and for editing a history entry (-Defaults).
# Returns $null if the user cancels with Q
function Read-StaticConfig {
    param(
        # Existing configuration whose values are used as defaults (Enter keeps the value)
        [Parameter(Mandatory=$false)]
        [psobject]$Defaults
    )

    $DefaultMask = if ($Defaults.SubnetMask) { $Defaults.SubnetMask } else { "255.255.255.0" }
    $DefaultDNS = if ($Defaults) { "$($Defaults.DNSServer)" } else { "8.8.8.8" }

    $IPAddress = Read-IPv4Input $UIText.EnterIPAddress -DefaultValue "$($Defaults.IPAddress)" -AllowCancel
    if (-not $IPAddress) { return $null }

    $SubnetMask = Read-IPv4Input $UIText.EnterSubnetMask -DefaultValue $DefaultMask -IsMask

    # The gateway must be in the same subnet as the IP address, otherwise Windows refuses to set it
    do {
        if ($Defaults.Gateway) {
            $Gateway = Read-IPv4Input $UIText.EnterGateway -DefaultValue $Defaults.Gateway -AllowClear
        } else {
            $Gateway = Read-IPv4Input $UIText.EnterGateway -Optional
        }
        $GatewayOK = (-not $Gateway) -or
            (($Gateway -ne $IPAddress) -and (Test-SameSubnet $IPAddress $Gateway $SubnetMask))
        if (-not $GatewayOK) {
            Write-Notice $UIText.GatewayInvalid -ForegroundColor Red
        }
    } while (-not $GatewayOK)

    # DNS: "-" gives no DNS server (DNS is reset when the setting is applied)
    if ($DefaultDNS) {
        $DNSServer = Read-IPv4Input $UIText.EnterDNS -DefaultValue $DefaultDNS -AllowList -AllowClear
    } else {
        $DNSServer = Read-IPv4Input $UIText.EnterDNS -AllowList -Optional
    }

    return [PSCustomObject]@{
        Type = "Static"
        IPAddress = $IPAddress
        SubnetMask = $SubnetMask
        Gateway = $Gateway
        DNSServer = $DNSServer
    }
}

function Remove-Favorite {
    Write-Title $UIText.RemoveFavoriteTitle

    $Favorites = @(Get-ConfigList Favorites)

    if ($Favorites.Count -eq 0) {
        Write-Notice $UIText.NoFavoritesToRemove -ForegroundColor Red
        return
    }

    # All favorites in one list. The Group column is only shown if some favorite has a group
    $FavoriteList = @(Get-FavoriteDisplayList $Favorites)
    $Columns = @("Name", "Type", "Address", "Gateway", "DNS")
    if (@(Get-FavoriteGroupNames $Favorites).Count -gt 0) { $Columns = @("Group") + $Columns }
    $RemoveChoice = Read-UserChoice $FavoriteList -Title $UIText.ChooseFavoriteToRemove -DisplayProperties $Columns -ShowTitles $true -QuitText $UIText.Back

    # "Q" is returned as text
    if ($RemoveChoice -is [string]) { return }

    $RemovedName = $Favorites[$RemoveChoice.Index].Name

    if (-not (Read-YesNo ($UIText.ConfirmRemoveFavorite -f $RemovedName))) { return }

    # Update the configuration with the new list
    $Global:ConfigData.FavoriteConfigurations = @(Remove-ArrayItemAt $Favorites $RemoveChoice.Index)

    Save-ConfigData
    Write-Notice ($UIText.FavoriteRemoved -f $RemovedName) -ForegroundColor Green
}

# Manage menu (opened with M from the start page)
function Show-ManageMenu {
    $ConfigOptions = @(
        [PSCustomObject]@{ Option = $UIText.MenuAddAdapter; Action = "AddAdapter" }
        [PSCustomObject]@{ Option = $UIText.MenuRemoveAdapter; Action = "RemoveAdapter" }
        [PSCustomObject]@{ Option = $UIText.MenuAddFavorite; Action = "AddFavorite" }
        [PSCustomObject]@{ Option = $UIText.MenuAddFavoriteFromHistory; Action = "AddFavoriteFromHistory" }
        [PSCustomObject]@{ Option = $UIText.MenuRemoveFavorite; Action = "RemoveFavorite" }
        [PSCustomObject]@{ Option = $UIText.MenuRemoveHistory; Action = "RemoveHistory" }
    )

    do {
        Write-Title $UIText.ManageTitle

        # Short overview (the adapters with current IP are already shown by Write-Title)
        $AdapterCount = @(Get-ConfigList Adapters).Count
        $FavoriteCount = @(Get-ConfigList Favorites).Count
        $HistoryCount = @(Get-ConfigList History).Count

        Write-Host ("`n" + ($UIText.ManageSummary -f $AdapterCount, $FavoriteCount, (Format-Count $HistoryCount "History"))) -ForegroundColor Cyan

        $ConfigChoice = Read-UserChoice $ConfigOptions -Title $UIText.ChooseAction -DisplayProperties @("Option") -QuitText $UIText.Back

        # "Q" is returned as text
        if ($ConfigChoice -is [string]) { return }

        switch ($ConfigChoice.Action) {
            "AddAdapter" { Add-Adapter }
            "RemoveAdapter" { Remove-Adapter }
            "AddFavorite" { Add-Favorite }
            "AddFavoriteFromHistory" { Add-FavoriteFromHistory }
            "RemoveFavorite" { Remove-Favorite }
            "RemoveHistory" { Remove-HistoryEntry }
        }
    } while ($true)
}

## IP configuration

# Start page: lists the configured adapters with current IP. M opens the manage menu, P a test ping, T the network tools, Q quits
# Returns the chosen adapter (object with Name and Alias), "M", "P", "T", "R" or "Q"
function Select-ConfiguredAdapter {
    param(
        [Parameter(Mandatory=$false)]
        [string]$Title = $UIText.MainTitle
    )

    # The current IP of all adapters is shown at the top by Write-Title (missing or disabled adapters are marked there)
    Write-Title $Title -TitleColor "Cyan"

    # All added adapters can be chosen, also disabled ones (they can be enabled with E). Whether an adapter
    # is enabled is only checked when it is chosen (see Get-AdapterState)
    $ConfiguredAdapters = @(Get-ConfigList Adapters)

    # (The column headers in the menu come from Get-ColumnLabel)
    $AdapterList = for ($i = 0; $i -lt $ConfiguredAdapters.Count; $i++) {
        [PSCustomObject]@{
            Alias = $ConfiguredAdapters[$i].Alias
            Adapter = $ConfiguredAdapters[$i].Name
            Index = $i
        }
    }

    if ($ConfiguredAdapters.Count -eq 0) {
        Write-Host $UIText.NoAdaptersAdded -ForegroundColor Yellow
    }

    # P tests with a ping, T opens the network tools, R (or only Enter) draws the page again with the current IP
    $ExtraOptions = [ordered]@{ M = $UIText.ManageOption; P = $UIText.PingOption; T = $UIText.ToolsOption; R = $UIText.RefreshOption }
    $AdapterChoice = Read-UserChoice @($AdapterList) -Title $UIText.ChooseAdapter -DisplayProperties @("Alias") -ShowTitles $true -ExtraOptions $ExtraOptions -QuitText $UIText.Quit -EmptyChoice "R"

    # "M", "P", "T", "R" or "Q" is returned as text
    if ($AdapterChoice -is [string]) { return $AdapterChoice }

    return $ConfiguredAdapters[$AdapterChoice.Index]
}

# Returns "Enabled", "Disabled" or "Missing" for an adapter. .NET (fast) only sees enabled adapters,
# so Get-NetAdapter is only asked when .NET does not find the adapter
function Get-AdapterState {
    param(
        [Parameter(Mandatory=$true, Position=0)]
        [string]$AdapterName
    )

    if ((Get-NetworkInterfaceInfo).ContainsKey($AdapterName)) { return "Enabled" }

    $NetAdapter = Get-NetAdapter -Name $AdapterName -ErrorAction SilentlyContinue
    if (-not $NetAdapter -or "$($NetAdapter.Status)" -eq "Not Present") { return "Missing" }
    if ("$($NetAdapter.Status)" -eq "Disabled") { return "Disabled" }
    return "Enabled"
}

# Disables (D), enables or restarts (E) an adapter. Restart-NetAdapter disables and enables in one step, so the
# adapter is not left disabled if something goes wrong in between. After enabling, a test ping is offered
function Invoke-AdapterPower {
    param(
        [Parameter(Mandatory=$true, Position=0)]
        [psobject]$Adapter,

        [Parameter(Mandatory=$true, Position=1)]
        [ValidateSet("Disable", "Enable", "Restart")]
        [string]$Action
    )

    $Texts = @{
        Disable = @($UIText.Disabling, $UIText.AdapterDisabled)
        Enable  = @($UIText.Enabling, $UIText.AdapterEnabled)
        Restart = @($UIText.Restarting, $UIText.AdapterRestarted)
    }
    Write-Host ("`n" + ($Texts[$Action][0] -f $Adapter.Alias)) -ForegroundColor Yellow

    try {
        switch ($Action) {
            "Disable" { Disable-NetAdapter -Name $Adapter.Name -Confirm:$false -ErrorAction Stop }
            "Enable"  { Enable-NetAdapter -Name $Adapter.Name -Confirm:$false -ErrorAction Stop }
            "Restart" { Restart-NetAdapter -Name $Adapter.Name -Confirm:$false -ErrorAction Stop }
        }
    }
    catch {
        Write-Host ("`n" + $UIText.AdapterPowerError) -ForegroundColor Red
        Write-Host $_.Exception.Message -ForegroundColor Red
        Wait-Enter
        return
    }

    $DoneText = $Texts[$Action][1] -f $Adapter.Alias
    if ($Action -eq "Disable") {
        Write-Notice ("`n" + $DoneText) -ForegroundColor Green -SleepTime 2
        return
    }

    # Enabled again: it takes a few seconds before the adapter has a connection and an address
    Write-Host ("`n" + $DoneText) -ForegroundColor Green
    Write-Host $UIText.AdapterLinkWait -ForegroundColor DarkGray

    # Test ping: the PingAddress of a favorite that is active on the adapter, otherwise its gateway
    $Info = (Get-NetworkInterfaceInfo)[$Adapter.Name]
    $Active = @(Get-ConfigList Favorites | Where-Object { $_.PingAddress -and (Test-ConfigActive $_ $Info) }) | Select-Object -First 1
    if (Invoke-TestPing $Adapter $Active) {
        Wait-Enter
    } else {
        Start-Sleep -Milliseconds 1500
    }
}

# Lets the user choose what to set on an adapter: a favorite (also in a group),
# manual IP (N) or a history entry (H). D disables the adapter and E restarts it.
# A disabled adapter can only be enabled (E), a missing one only gives a message
# Returns an object with Config, Name and OfferSave (history entry that is not yet a favorite),
# or $null if the user goes back to the start page
function Select-AdapterConfig {
    param(
        # The adapter chosen on the start page (object with Name and Alias)
        [Parameter(Mandatory=$true, Position=0)]
        [psobject]$Adapter
    )

    $Favorites = @(Get-ConfigList Favorites)
    $History = @(Get-ConfigList History)

    # Separate screen for the adapter, with its current IP highlighted in the status
    $AdapterText = $Adapter.Alias
    if ($Adapter.Alias -ne $Adapter.Name) { $AdapterText += " ($($Adapter.Name))" }
    $Title = $UIText.ConfigureTitle -f $AdapterText

    $State = Get-AdapterState $Adapter.Name
    if ($State -eq "Missing") {
        Write-Notice ("`n" + ($UIText.AdapterNotFound -f $Adapter.Name)) -ForegroundColor Red -SleepTime 2
        return $null
    }
    if ($State -eq "Disabled") {
        # No IP settings can be made on a disabled adapter: it can only be enabled
        Write-Title $Title -TitleColor "Cyan" -HighlightAdapter $Adapter.Name
        Write-Host ("`n" + ($UIText.AdapterIsDisabled -f $Adapter.Alias)) -ForegroundColor Yellow
        $Choice = Read-UserChoice @() -Title $UIText.ChooseAction -ExtraOptions ([ordered]@{ E = $UIText.EnableAdapterOption }) -QuitText $UIText.Back -NoEmptyText
        if ($Choice -eq "E") { Invoke-AdapterPower $Adapter "Enable" }
        return $null
    }

    # The loop makes Q in a group or in the history, and No at an IP conflict, return to the list
    # Current favorite group ("" = top level)
    $CurrentGroup = ""
    do {
        $Selection = $null
        $ScreenTitle = if ($CurrentGroup) { "$Title > $CurrentGroup" } else { $Title }
        Write-Title $ScreenTitle -TitleColor "Cyan" -HighlightAdapter $Adapter.Name
        $InterfaceInfo = Get-NetworkInterfaceInfo

        # The favorites (and the groups at the top level):
        # green = the adapter's current setting, red = the IP address is used by another adapter
        $ChoiceList = @(Get-FavoriteMenuList $Favorites -Group $CurrentGroup -InterfaceInfo $InterfaceInfo -AdapterName $Adapter.Name)

        # N and R everywhere (N also in a group, if the address turns out not to be saved there).
        # H, D and E only at the top level, H only when there is history. Only Enter = N
        $ExtraOptions = [ordered]@{ N = $UIText.EnterManualIP }
        if (-not $CurrentGroup) {
            if ($History.Count -gt 0) { $ExtraOptions["H"] = $UIText.ChooseFromHistory -f (Format-Count $History.Count "History") }
            $ExtraOptions["D"] = $UIText.DisableAdapterOption
            $ExtraOptions["E"] = $UIText.RestartAdapterOption
        }
        $ExtraOptions["R"] = $UIText.RefreshOption

        $ChoiceTitle = if ($CurrentGroup) { $UIText.ChooseFavoriteInGroup -f $CurrentGroup } else { $UIText.ChooseFavorite }
        $Choice = Read-UserChoice $ChoiceList -Title $ChoiceTitle -DisplayProperties @("Name", "Type", "Address", "Gateway", "DNS") -ShowTitles $true -ColorProperty "RowColor" -ExtraOptions $ExtraOptions -QuitText $UIText.Back -EmptyChoice "N"

        if ($Choice -eq "R") {
            # Draw the list again (same group) with the current IP
            continue
        }
        if ($Choice -isnot [string]) {
            if ($Choice.Source -eq "Group") {
                # A group was chosen: show its favorites
                $CurrentGroup = $Choice.Group
                continue
            }
            $Selection = [PSCustomObject]@{ Config = $Favorites[$Choice.Index]; Name = $Choice.Name; OfferSave = $false }
        }
        elseif ($Choice -eq "N") {
            # Manual input (also from a group): saved in the history once applied. Q at the IP address returns to the start page
            Write-Host ("`n" + ($UIText.EnterSettingsFor -f $Adapter.Alias)) -ForegroundColor Cyan
            $Config = Read-StaticConfig
            if (-not $Config) { return $null }
            $Selection = [PSCustomObject]@{ Config = $Config; Name = ($UIText.ManualIPName -f $Config.IPAddress); OfferSave = $false }
        }
        elseif ($CurrentGroup) {
            # Q in a group: back to the top level
            $CurrentGroup = ""
            continue
        }
        elseif ($Choice -eq "D" -or $Choice -eq "E") {
            # Disable or restart, then back to the start page
            $Action = if ($Choice -eq "D") { "Disable" } else { "Restart" }
            Invoke-AdapterPower $Adapter $Action
            return $null
        }
        elseif ($Choice -eq "H") {
            Write-Title ($UIText.HistoryTitle -f $Adapter.Alias) -TitleColor "Cyan" -HighlightAdapter $Adapter.Name
            $HistoryChoice = Read-HistoryChoice $History $Favorites -Title $UIText.ChoosePreviousSetting -InterfaceInfo $InterfaceInfo -AdapterName $Adapter.Name

            # Q: back to the favorite list
            if ($HistoryChoice -is [string]) { continue }

            # The save-as-favorite question is only needed if the entry is not already a favorite
            $Selection = [PSCustomObject]@{ Config = $History[$HistoryChoice.Index]; Name = $HistoryChoice.Name; OfferSave = (-not $HistoryChoice.Favorite) }
        }
        else {
            # Q: back to the start page
            return $null
        }

        # No at an IP conflict: back to the list
        if (-not (Confirm-NoIPConflict $Selection.Config $Adapter)) { $Selection = $null }
    } while (-not $Selection)

    return $Selection
}

# Warns if a static IP address is already used by another adapter and asks whether to use it anyway
# Returns $true if the configuration can be applied
function Confirm-NoIPConflict {
    param(
        [Parameter(Mandatory=$true, Position=0)]
        [psobject]$Config,

        [Parameter(Mandatory=$true, Position=1)]
        [psobject]$Adapter
    )

    if ($Config.Type -ne "Static") { return $true }

    # Read again, since the input may have taken a while
    $ConflictName = Get-IPConflictAdapter $Config.IPAddress (Get-NetworkInterfaceInfo) $Adapter.Name
    if (-not $ConflictName) { return $true }

    Write-Host ("`n" + ($UIText.IPInUse -f $Config.IPAddress, (Get-AdapterDisplayName $ConflictName))) -ForegroundColor Red
    return (Read-YesNo ($UIText.UseAnyway -f $Adapter.Alias))
}

# Sends one ping. Returns the round-trip time in ms, or $null if there was no reply
# (.NET Ping works the same in Windows PowerShell 5.1 and PowerShell 7, Test-Connection does not)
function Send-Ping {
    param(
        [Parameter(Mandatory=$true, Position=0)]
        [string]$Address,

        [Parameter(Mandatory=$false)]
        [int]$TimeoutMs = 1000
    )

    $Pinger = New-Object System.Net.NetworkInformation.Ping
    try {
        $Reply = $Pinger.Send($Address, $TimeoutMs)
        if ($Reply.Status -eq [System.Net.NetworkInformation.IPStatus]::Success) { return [int]$Reply.RoundtripTime }
    }
    catch {
        # E.g. no network at all: counts as no reply
    }
    finally {
        $Pinger.Dispose()
    }
    return $null
}

# Returns the address to suggest for a test ping, "" if there is none. The first valid IPv4 address of:
# PingAddress in $Config, the gateway in $Config, the gateway the adapter has right now
# (DHCP: may be missing if the address has not arrived yet)
function Get-PingSuggestion {
    param(
        [Parameter(Mandatory=$false, Position=0)]
        [psobject]$Adapter,

        [Parameter(Mandatory=$false, Position=1)]
        [psobject]$Config
    )

    $Info = if ($Adapter) { (Get-NetworkInterfaceInfo)[$Adapter.Name] } else { $null }
    $Candidates = @("$($Config.PingAddress)", "$($Config.Gateway)", "$(if ($Info) { $Info.Gateway })")
    $Suggested = @($Candidates | ForEach-Object { $_.Trim() } | Where-Object { $_ -and (Test-IPv4Address $_) }) | Select-Object -First 1
    if ($Suggested) { return $Suggested }
    return ""
}

# Pings an address a few times, about once per second, and shows each reply and the result
function Invoke-Ping {
    param(
        [Parameter(Mandatory=$true, Position=0)]
        [string]$Address,

        [Parameter(Mandatory=$false)]
        [int]$Count = 4
    )

    Write-Host ("`n" + ($UIText.Pinging -f $Address)) -ForegroundColor Yellow
    $Replies = 0
    for ($i = 1; $i -le $Count; $i++) {
        $Timer = [System.Diagnostics.Stopwatch]::StartNew()
        $Time = Send-Ping $Address
        if ($null -ne $Time) {
            $Replies++
            Write-Host ($UIText.PingReply -f $Address, $Time)
        } else {
            Write-Host $UIText.PingNoReply -ForegroundColor DarkGray
        }
        # About one attempt per second, also when the answer comes at once (e.g. while a new static IP is not ready yet)
        $Wait = 1000 - $Timer.ElapsedMilliseconds
        if ($i -lt $Count -and $Wait -gt 0) { Start-Sleep -Milliseconds $Wait }
    }

    if ($Replies -gt 0) {
        Write-Host ($UIText.PingResultOk -f $Replies, $Count) -ForegroundColor Green
    } else {
        Write-Host ($UIText.PingResultFailed -f $Address) -ForegroundColor Red
    }
}

# After a change: asks whether to test the new setting with a ping and to which address, then pings it.
# With a suggested address (see Get-PingSuggestion) the answer defaults to Y, without one to N,
# and an empty address skips the ping. Returns $true if a ping was sent
function Invoke-TestPing {
    param(
        [Parameter(Mandatory=$true, Position=0)]
        [psobject]$Adapter,

        # The applied configuration ($null after enabling an adapter: then the gateway is suggested)
        [Parameter(Mandatory=$false, Position=1)]
        [psobject]$Config,

        [Parameter(Mandatory=$false)]
        [int]$Count = 4
    )

    $Suggested = Get-PingSuggestion $Adapter $Config
    $Default = if ($Suggested) { "Y" } else { "N" }
    if (-not (Read-YesNo ("`n" + $UIText.TestPingQuestion) -Default $Default)) { return $false }
    $Address = Read-IPv4Input $UIText.EnterPingAddress -DefaultValue $Suggested -Optional
    if (-not $Address) { return $false }

    Invoke-Ping $Address -Count $Count
    return $true
}

# The address a test ping from an adapter suggests: the PingAddress of a favorite that is active on the adapter,
# otherwise the adapter's gateway. "" if there is none
function Get-AdapterPingSuggestion {
    param(
        [Parameter(Mandatory=$true, Position=0)]
        [psobject]$Adapter,

        [Parameter(Mandatory=$true, Position=1)]
        [hashtable]$InterfaceInfo,

        [Parameter(Mandatory=$true, Position=2)]
        [AllowEmptyCollection()]
        [object[]]$Favorites
    )

    $Info = $InterfaceInfo[$Adapter.Name]
    $Active = @($Favorites | Where-Object { $_.PingAddress -and (Test-ConfigActive $_ $Info) }) | Select-Object -First 1
    return (Get-PingSuggestion $Adapter $Active)
}

# The favorite list for F in the ping menu: the same list as when changing IP (with groups), plus the address
# that is pinged. Returns the chosen favorite, or $null if the user goes back
function Select-PingFavorite {
    param(
        [Parameter(Mandatory=$true, Position=0)]
        [AllowEmptyCollection()]
        [object[]]$Favorites
    )

    # Current favorite group ("" = top level)
    $CurrentGroup = ""
    do {
        $ScreenTitle = if ($CurrentGroup) { "$($UIText.PingTitle) > $CurrentGroup" } else { $UIText.PingTitle }
        Write-Title $ScreenTitle -TitleColor "Cyan"

        $ChoiceList = @(Get-FavoriteMenuList $Favorites -Group $CurrentGroup)
        foreach ($Item in $ChoiceList) {
            $PingText = ""
            if ($Item.Source -ne "Group") {
                $PingText = Get-PingSuggestion $null $Favorites[$Item.Index]
                if (-not $PingText) { $PingText = "-" }
            }
            $Item | Add-Member -NotePropertyName Ping -NotePropertyValue $PingText
        }

        $ChoiceTitle = if ($CurrentGroup) { $UIText.ChooseFavoriteInGroup -f $CurrentGroup } else { $UIText.ChooseFavorite }
        $Choice = Read-UserChoice $ChoiceList -Title $ChoiceTitle -DisplayProperties @("Name", "Type", "Address", "Gateway", "Ping") -ShowTitles $true -QuitText $UIText.Back

        if ($Choice -isnot [string]) {
            if ($Choice.Source -eq "Group") {
                # A group was chosen: show its favorites
                $CurrentGroup = $Choice.Group
                continue
            }
            return $Favorites[$Choice.Index]
        }
        if ($CurrentGroup) {
            # Q in a group: back to the top level
            $CurrentGroup = ""
            continue
        }
        # Q: back to the ping menu
        return $null
    } while ($true)
}

# P on the start page: test ping without changing anything. The menu is shown again after each ping, Q goes back.
# Number: an adapter, pings its suggested address (see Get-AdapterPingSuggestion)
# N: an address of your choice. F: a favorite (its PingAddress, otherwise its gateway)
# If there is nothing to ping, the address is asked for
function Start-PingTest {
    do {
        Write-Title $UIText.PingTitle -TitleColor "Cyan"

        $InterfaceInfo = Get-NetworkInterfaceInfo
        $Favorites = @(Get-ConfigList Favorites)
        $Adapters = @(Get-ConfigList Adapters | Where-Object { $InterfaceInfo.ContainsKey($_.Name) })
        $AdapterList = @(foreach ($Adapter in $Adapters) {
            $Suggested = Get-AdapterPingSuggestion $Adapter $InterfaceInfo $Favorites
            [PSCustomObject]@{
                Alias = $Adapter.Alias
                Ping = if ($Suggested) { $Suggested } else { "-" }
                Address = $Suggested
            }
        })

        $ExtraOptions = [ordered]@{ N = $UIText.PingManualOption }
        if ($Favorites.Count -gt 0) { $ExtraOptions["F"] = $UIText.PingFavoriteOption }
        # Only Enter: N (enter an address)
        $Choice = Read-UserChoice $AdapterList -Title $UIText.ChoosePingAdapter -DisplayProperties @("Alias", "Ping") -ShowTitles $true -ExtraOptions $ExtraOptions -QuitText $UIText.Back -EmptyChoice "N"

        $Address = ""
        if ($Choice -isnot [string]) {
            $Address = $Choice.Address
        }
        elseif ($Choice -eq "F") {
            $Favorite = Select-PingFavorite $Favorites
            # Q: back to the ping menu
            if (-not $Favorite) { continue }

            # A screen of its own with the favorite's settings, so it is clear what the address should look like
            # (e.g. the first part of the IP address). Enter pings the suggested address
            Write-Title "$($UIText.PingTitle) > $($Favorite.Name)" -TitleColor "Cyan"
            if ($Favorite.Type -eq "Static") {
                $GatewayText = if ($Favorite.Gateway) { $Favorite.Gateway } else { "-" }
                $DNSText = if ($Favorite.DNSServer) { $Favorite.DNSServer } else { "-" }
                Write-Host ($UIText.EntrySummary -f $Favorite.IPAddress, $Favorite.SubnetMask, $GatewayText, $DNSText) -ForegroundColor Cyan
            } else {
                Write-Host $UIText.TypeOptionDhcp -ForegroundColor Cyan
            }
            $Address = Read-IPv4Input ("`n" + $UIText.EnterPingAddress) -DefaultValue (Get-PingSuggestion $null $Favorite) -Optional -AllowCancel
            if (-not $Address) { continue }
        }
        elseif ($Choice -eq "Q") {
            return
        }

        # N, or nothing to ping: ask for the address (Q or an empty address goes back to the ping menu)
        if (-not $Address) {
            $Address = Read-IPv4Input ("`n" + $UIText.EnterPingAddress) -Optional -AllowCancel
            if (-not $Address) { continue }
        }

        # After the ping: back to the start page
        Invoke-Ping $Address
        Wait-Enter
        return
    } while ($true)
}

## Network tools

# Releases or renews the DHCP lease of an adapter, the same as ipconfig /release and /renew. Win32_NetworkAdapterConfiguration
# is used because it returns a result code (ipconfig always exits with 0, also when it fails).
# Returns the code: 0 = OK, 1 = OK but a restart is needed, other = error (e.g. 82 = the lease could not be renewed)
function Invoke-DhcpLease {
    param(
        [Parameter(Mandatory=$true, Position=0)]
        [int]$InterfaceIndex,

        [Parameter(Mandatory=$true, Position=1)]
        [ValidateSet("Release", "Renew")]
        [string]$Action
    )

    $AdapterConfig = Get-CimInstance -ClassName Win32_NetworkAdapterConfiguration -Filter "InterfaceIndex = $InterfaceIndex" -ErrorAction Stop
    if (-not $AdapterConfig) { throw "Win32_NetworkAdapterConfiguration: InterfaceIndex $InterfaceIndex" }
    $Result = Invoke-CimMethod -InputObject $AdapterConfig -MethodName "$($Action)DHCPLease" -ErrorAction Stop
    return [int]$Result.ReturnValue
}

# 1 in the network tools: clears the DNS client cache (like ipconfig /flushdns)
function Clear-DnsCache {
    try {
        Clear-DnsClientCache -ErrorAction Stop
    }
    catch {
        Write-Host $UIText.ToolError -ForegroundColor Red
        Write-Host $_.Exception.Message -ForegroundColor Red
        Wait-Enter
        return
    }
    Write-Notice ("`n" + $UIText.DnsCacheCleared) -ForegroundColor Green -SleepTime 2
}

# 2 in the network tools: releases and renews the DHCP address of an adapter (like ipconfig /release and /renew),
# then offers a test ping. Only enabled adapters that use DHCP can be chosen.
# Returns $true when something was done, $false if the user goes back
function Start-DhcpRenew {
    Write-Title "$($UIText.ToolsTitle) > $($UIText.ToolRenewDhcp)" -TitleColor "Cyan"

    $InterfaceInfo = Get-NetworkInterfaceInfo
    $Adapters = @(Get-ConfigList Adapters | Where-Object { $InterfaceInfo.ContainsKey($_.Name) -and $InterfaceInfo[$_.Name].DHCP })
    if ($Adapters.Count -eq 0) {
        Write-Notice ("`n" + $UIText.NoDhcpAdapters) -ForegroundColor Yellow -SleepTime 2
        return $false
    }

    $AdapterList = @(for ($i = 0; $i -lt $Adapters.Count; $i++) {
        [PSCustomObject]@{
            Alias = $Adapters[$i].Alias
            CurrentIP = $InterfaceInfo[$Adapters[$i].Name].IPAddress
            Index = $i
        }
    })
    $Choice = Read-UserChoice $AdapterList -Title $UIText.ChooseDhcpAdapter -DisplayProperties @("Alias", "CurrentIP") -ShowTitles $true -QuitText $UIText.Back
    if ($Choice -is [string]) { return $false }
    $Adapter = $Adapters[$Choice.Index]
    $AliasText = Get-AdapterDisplayName $Adapter.Name

    try {
        $IPInterface = Get-NetIPInterface -InterfaceAlias $Adapter.Name -AddressFamily IPv4 -ErrorAction Stop
        Write-Host ("`n" + ($UIText.ReleasingDhcp -f $AliasText)) -ForegroundColor Yellow
        # A failed release (e.g. no lease yet, only a 169.254 address) does not matter: the renew decides
        [void](Invoke-DhcpLease $IPInterface.InterfaceIndex Release)
        Write-Host ($UIText.RenewingDhcp -f $AliasText) -ForegroundColor Yellow
        $Code = Invoke-DhcpLease $IPInterface.InterfaceIndex Renew
    }
    catch {
        Write-Host $UIText.ToolError -ForegroundColor Red
        Write-Host $_.Exception.Message -ForegroundColor Red
        Wait-Enter
        return $true
    }

    if ($Code -gt 1) {
        Write-Host ($UIText.DhcpRenewFailed -f $AliasText, $Code) -ForegroundColor Red
        Wait-Enter
        return $true
    }

    $Info = (Get-NetworkInterfaceInfo)[$Adapter.Name]
    $IPText = if ($Info) { $Info.IPAddress } else { "-" }
    Write-Host ($UIText.DhcpRenewed -f $AliasText, $IPText) -ForegroundColor Green
    # The gateway from the DHCP server is suggested
    [void](Invoke-TestPing $Adapter)
    Wait-Enter
    return $true
}

# 3 in the network tools: looks up a name (or the name of an IP address) with Resolve-DnsName and shows the answer.
# Returns $true when a lookup was made, $false if the user goes back (Q or only Enter)
function Start-DnsLookup {
    Write-Title "$($UIText.ToolsTitle) > $($UIText.ToolDnsLookup)" -TitleColor "Cyan"

    $Name = (Read-Host ("`n" + $UIText.EnterLookupName + " " + $UIText.CancelHint)).Trim()
    if (-not $Name -or $Name -eq "Q") { return $false }

    Write-Host ("`n" + ($UIText.LookingUp -f $Name)) -ForegroundColor Yellow
    try {
        # Without -Type both A and AAAA are asked for; an IP address gives its name (PTR)
        $Records = @(Resolve-DnsName -Name $Name -ErrorAction Stop | Where-Object { $_.Section -notin @("Authority", "Additional") })
    }
    catch {
        Write-Host ($UIText.LookupFailed -f $_.Exception.Message) -ForegroundColor Red
        Wait-Enter
        return $true
    }

    # One line per record, e.g. "A      github.com -> 140.82.121.3" (CNAME and PTR show the name they point to)
    $Lines = @(foreach ($Record in $Records) {
        $Value = if ($Record.IPAddress) { $Record.IPAddress } elseif ($Record.NameHost) { $Record.NameHost } else { $null }
        if ($Value) { "{0,-6} {1} -> {2}" -f $Record.Type, $Record.Name, $Value }
    })
    if ($Lines.Count -eq 0) {
        Write-Host ($UIText.LookupNoRecords -f $Name) -ForegroundColor Red
    } else {
        foreach ($Line in $Lines) { Write-Host $Line -ForegroundColor Green }
    }
    Wait-Enter
    return $true
}

# T on the start page: network tools. After a tool has done something the start page is shown again
# (with the current IP), Q in a tool goes back to this menu
function Start-NetworkTools {
    $ToolOptions = @(
        [PSCustomObject]@{ Option = $UIText.ToolClearDns; Action = "ClearDns" }
        [PSCustomObject]@{ Option = $UIText.ToolRenewDhcp; Action = "RenewDhcp" }
        [PSCustomObject]@{ Option = $UIText.ToolDnsLookup; Action = "DnsLookup" }
    )

    do {
        Write-Title $UIText.ToolsTitle -TitleColor "Cyan"
        $ToolChoice = Read-UserChoice $ToolOptions -Title $UIText.ChooseTool -DisplayProperties @("Option") -QuitText $UIText.Back

        # "Q" is returned as text
        if ($ToolChoice -is [string]) { return }

        switch ($ToolChoice.Action) {
            "ClearDns" { Clear-DnsCache; return }
            "RenewDhcp" { if (Start-DhcpRenew) { return } }
            "DnsLookup" { if (Start-DnsLookup) { return } }
        }
    } while ($true)
}

## Apply a configuration

# Applies a chosen configuration (from Select-AdapterConfig) to an adapter, saves static IP in the
# history and shows the result. On error the script waits for Enter, otherwise it pauses briefly
function Invoke-AdapterConfig {
    param(
        [Parameter(Mandatory=$true, Position=0)]
        [psobject]$Adapter,

        [Parameter(Mandatory=$true, Position=1)]
        [psobject]$Selection
    )

    $Config = $Selection.Config
    Write-Host ("`n" + ($UIText.Applying -f $Selection.Name, $Adapter.Alias)) -ForegroundColor Yellow

    # Adapters are configured by their technical name, not the alias
    $Failed = $false
    $ResultText = ""
    try {
        if ($Config.Type -eq "DHCP") {
            Set-DHCP -AdapterName $Adapter.Name
            $ResultText = $UIText.AppliedDhcp
        }
        elseif ($Config.Type -eq "Static") {
            # Splatting avoids line continuation with backticks
            $StaticParams = @{
                AdapterName = $Adapter.Name
                IPAddress = $Config.IPAddress
                SubnetMask = $Config.SubnetMask
                Gateway = $Config.Gateway
                DNSServer = $Config.DNSServer
            }
            Set-StaticIP @StaticParams
            $ResultText = $UIText.AppliedStatic

            # Save what was just set in the history (an identical saved entry is moved first)
            Add-HistoryEntry ([PSCustomObject]@{
                Type = "Static"
                IPAddress = $Config.IPAddress
                SubnetMask = $Config.SubnetMask
                Gateway = $Config.Gateway
                DNSServer = $Config.DNSServer
                Adapter = $Adapter.Name
                Timestamp = (Get-Date).ToString("yyyy-MM-dd HH:mm")
            })
        }
        else {
            Write-Host ("`n" + ($UIText.UnknownConfigType -f $Config.Type)) -ForegroundColor Red
            $Failed = $true
        }
    }
    catch {
        Write-Host ("`n" + $UIText.ApplyError) -ForegroundColor Red
        Write-Host $_.Exception.Message -ForegroundColor Red
        $Failed = $true
    }

    # Show the adapter's setting after the change (also on error, to show the current state)
    Write-IPStatus -HighlightAdapter $Adapter.Name -OnlyHighlighted
    if ($Config.Type -eq "DHCP") {
        Write-Host $UIText.DhcpWait -ForegroundColor DarkGray
    }

    # Offer a test ping of the new setting
    $Pinged = $false
    if (-not $Failed) {
        $Pinged = Invoke-TestPing $Adapter $Config
    }

    # Offer to save an IP from the history as a favorite so it is kept permanently
    # (a manually entered IP ends up in the history and can be saved from there later)
    if (-not $Failed -and $Selection.OfferSave) {
        if (Read-YesNo ("`n" + $UIText.SaveAsFavoriteQuestion)) {
            Save-HistoryAsFavorite $Config
        }
    }

    # On error the script waits for Enter so the error can be read, and after a ping so the result can be read.
    # Otherwise a short pause before the start page is shown (where the adapter's new IP is visible under the current IP)
    if ($Failed) {
        Wait-Enter
    } elseif ($Pinged) {
        Write-Host "`n$ResultText" -ForegroundColor Green
        Wait-Enter
    } else {
        Write-Notice "`n$ResultText" -ForegroundColor Green -SleepTime 2
    }
}
# Runs netsh.exe and throws its output as the error if it fails (the output is in the Windows language)
function Invoke-Netsh {
    param(
        [Parameter(Mandatory=$true, Position=0)]
        [string[]]$Arguments
    )

    $Output = & netsh.exe @Arguments 2>&1
    if ($LASTEXITCODE -ne 0) {
        throw ("netsh: " + (($Output | Out-String).Trim()))
    }
}

# Removes IPv4 addresses and the default gateway from an adapter
function Clear-IPv4Config {
    param(
        [Parameter(Mandatory=$true)]
        [string]$AdapterName
    )

    # Static settings exist both in ActiveStore (applies now) and PersistentStore (applies after restart).
    # Get-Net* reads only ActiveStore by default, so both stores are cleared explicitly.
    # Otherwise an old gateway remains and New-NetIPAddress -DefaultGateway can fail.
    foreach ($Store in @("ActiveStore", "PersistentStore")) {
        # Remove the existing default route
        Get-NetRoute -InterfaceAlias $AdapterName -AddressFamily IPv4 -DestinationPrefix "0.0.0.0/0" -PolicyStore $Store -ErrorAction SilentlyContinue |
            Remove-NetRoute -Confirm:$false -ErrorAction SilentlyContinue

        # Remove existing IPv4 addresses
        Get-NetIPAddress -InterfaceAlias $AdapterName -AddressFamily IPv4 -PolicyStore $Store -ErrorAction SilentlyContinue |
            Remove-NetIPAddress -Confirm:$false -ErrorAction SilentlyContinue
    }
}

function Set-StaticIP {
    param(
        [Parameter(Mandatory=$true)]
        [string]$AdapterName,

        [Parameter(Mandatory=$true)]
        [string]$IPAddress,

        [Parameter(Mandatory=$true)]
        [string]$SubnetMask,

        [Parameter(Mandatory=$false)]
        [string]$Gateway,

        [Parameter(Mandatory=$false)]
        [string]$DNSServer
    )

    Write-Host "`n--- $($UIText.SettingStaticIP) ---" -ForegroundColor Cyan

    # Convert the subnet mask to a prefix length (e.g. 255.255.255.0 -> 24)
    $PrefixLength = Convert-MaskToPrefix $SubnetMask
    if ($null -eq $PrefixLength) {
        throw ($UIText.InvalidSubnetMask -f $SubnetMask)
    }

    $IPInterface = Get-NetIPInterface -InterfaceAlias $AdapterName -AddressFamily IPv4 -ErrorAction Stop

    if ("$($IPInterface.ConnectionState)" -eq "Disconnected") {
        # An unplugged adapter: Set-NetIPInterface does not turn off DHCP in the saved setting (PersistentStore), so
        # New-NetIPAddress fails with "Inconsistent parameters PolicyStore PersistentStore and Dhcp Enabled".
        # netsh saves DHCP off, the address and the gateway in one step, also when the adapter is unplugged
        Clear-IPv4Config -AdapterName $AdapterName
        $GatewayArgument = if ($Gateway) { "gateway=$Gateway" } else { "gateway=none" }
        # The interface index avoids quoting problems with spaces in the adapter name
        Invoke-Netsh @("interface", "ipv4", "set", "address", "name=$($IPInterface.InterfaceIndex)", "source=static", "address=$IPAddress", "mask=$SubnetMask", $GatewayArgument)
    }
    else {
        # DHCP must be disabled before a static address can be set
        Set-NetIPInterface -InterfaceAlias $AdapterName -AddressFamily IPv4 -Dhcp Disabled -ErrorAction Stop

        # Remove any existing IP addresses and gateway
        Clear-IPv4Config -AdapterName $AdapterName

        # Add the new static IP address (and gateway if one is given)
        $IPParams = @{
            InterfaceAlias = $AdapterName
            IPAddress = $IPAddress
            PrefixLength = $PrefixLength
            AddressFamily = "IPv4"
            ErrorAction = "Stop"
        }
        if ($Gateway) { $IPParams["DefaultGateway"] = $Gateway }

        New-NetIPAddress @IPParams | Out-Null
    }
    Write-Host ($UIText.SetIP -f "$IPAddress/$PrefixLength") -ForegroundColor Green
    if ($Gateway) {
        Write-Host ($UIText.SetGateway -f $Gateway) -ForegroundColor Green
    } else {
        Write-Host $UIText.NoGateway -ForegroundColor Yellow
    }

    # Set DNS server
    # Several DNS servers are given comma-separated (e.g. "8.8.8.8, 1.1.1.1")
    $DNSList = @($DNSServer -split '\s*,\s*' | Where-Object { $_ })
    if ($DNSList.Count -gt 0) {
        Set-DnsClientServerAddress -InterfaceAlias $AdapterName -ServerAddresses $DNSList -ErrorAction Stop
        Write-Host ($UIText.SetDNS -f ($DNSList -join ", ")) -ForegroundColor Green
    } else {
        Set-DnsClientServerAddress -InterfaceAlias $AdapterName -ResetServerAddresses -ErrorAction Stop
        Write-Host $UIText.NoDNS -ForegroundColor Yellow
    }
}

function Set-DHCP {
    param(
        [Parameter(Mandatory=$true)]
        [string]$AdapterName
    )

    Write-Host "`n--- $($UIText.SettingDhcp) ---" -ForegroundColor Cyan

    $IPInterface = Get-NetIPInterface -InterfaceAlias $AdapterName -AddressFamily IPv4 -ErrorAction Stop

    if ("$($IPInterface.ConnectionState)" -eq "Disconnected") {
        # An unplugged adapter: Set-NetIPInterface does not change the saved setting (see Set-StaticIP), netsh does.
        # There is no address from a DHCP server to keep, so the static settings are always cleared
        Clear-IPv4Config -AdapterName $AdapterName
        Invoke-Netsh @("interface", "ipv4", "set", "address", "name=$($IPInterface.InterfaceIndex)", "source=dhcp")
    }
    # A static address and gateway remain unless removed, but if the adapter already
    # uses DHCP nothing should be cleared (that would remove the address it received)
    elseif ($IPInterface.Dhcp -ne "Enabled") {
        Clear-IPv4Config -AdapterName $AdapterName
        Set-NetIPInterface -InterfaceAlias $AdapterName -AddressFamily IPv4 -Dhcp Enabled -ErrorAction Stop
    }

    # Set DNS to be obtained automatically
    Set-DnsClientServerAddress -InterfaceAlias $AdapterName -ResetServerAddresses -ErrorAction Stop

    Write-Host ($UIText.DhcpSet -f $AdapterName) -ForegroundColor Green
}

# Main loop: the start page with the adapter list. Choose adapter -> choose configuration, M -> manage menu, P -> test ping, T -> network tools,
# R or only Enter -> the page is drawn again with the current IP, Q -> quit
function Start-MainMenu {
    do {
        $Choice = Select-ConfiguredAdapter

        if ($Choice -is [string]) {
            if ($Choice -eq "Q") { return }
            if ($Choice -eq "M") { Show-ManageMenu }
            if ($Choice -eq "P") { Start-PingTest }
            if ($Choice -eq "T") { Start-NetworkTools }
        }
        else {
            $Selection = Select-AdapterConfig $Choice
            if ($Selection) { Invoke-AdapterConfig $Choice $Selection }
        }
    } while ($true)
}

## Main

# User interface language and texts (see the language folders, e.g. Languages\en-US\PS-IPConfig.psd1)
# The English texts are always needed (they are also used for texts missing in other languages)
if (-not (Test-Path (Join-Path $LanguagePath "en-US\PS-IPConfig.psd1"))) {
    Write-Host "The language files are missing ($LanguagePath\en-US\PS-IPConfig.psd1)." -ForegroundColor Red
    Write-Host "Run Install-PSIPConfig.cmd again, or download the Languages folder from https://github.com/martin-lindelow/PS-IPConfig" -ForegroundColor Red
    Read-Host "Press [Enter] to quit" | Out-Null
    exit 1
}
$UILanguage = Resolve-UILanguage -BaseDirectory $LanguagePath -Candidates @($Language, (Get-ConfigLanguage), $PSUICulture)
$UIText = Import-UIText -BaseDirectory $LanguagePath -Language $UILanguage
if ($Language -and ($Language -split '-')[0] -ne ($UILanguage -split '-')[0]) {
    Write-Warning ($UIText.LanguageNotFound -f $Language, $UILanguage)
}

# Check that the script runs as administrator
if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Host $UIText.NotAdmin -ForegroundColor Red
    # Restart with the same PowerShell version (powershell.exe or pwsh.exe) the script was started with.
    # -ExecutionPolicy Bypass only applies to the new process and is needed if the policy blocks unsigned scripts
    $PowerShellExe = (Get-Process -Id $PID).Path
    $Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`""
    if ($NoClear) { $Arguments += " -NoClear" }
    if ($Language) { $Arguments += " -Language `"$Language`"" }
    try {
        Start-Process $PowerShellExe -Verb RunAs -ArgumentList $Arguments -ErrorAction Stop
    }
    catch {
        # E.g. if the user answers No in the UAC dialog
        Write-Host ($UIText.AdminRestartFailed -f $_.Exception.Message) -ForegroundColor Red
        Wait-Enter
    }
    exit
}

# Window title (may be unavailable in some hosts, e.g. remoting)
try { $Host.UI.RawUI.WindowTitle = $UIText.WindowTitle -f $ScriptVersion } catch { }

# Load the configuration (starts the wizard if it does not exist)
Import-ConfigData

# Show the start page until the user chooses Q
Start-MainMenu
exit
