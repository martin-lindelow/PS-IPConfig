<#
.SYNOPSIS
    Menybaserat skript för att snabbt växla IPv4-inställningar (DHCP/statisk IP) på valda nätverkskort.

.DESCRIPTION
    Sparade favoritkonfigurationer och nätverkskort lagras i Config.json bredvid skriptet.
    Saknas filen startar en wizard som skapar den. De senaste statiska IP-inställningarna
    sparas automatiskt i en historik och kan återanvändas eller sparas som favorit.
    Skriptet kräver administratörsbehörighet och startar om sig självt som administratör vid behov.

.PARAMETER NoClear
    Rensa inte skärmen mellan menyerna. Allt som skrivits ut ligger kvar, vilket underlättar felsökning.

.EXAMPLE
    .\PS-IPConfig.ps1
    Startar menyn.

.EXAMPLE
    .\PS-IPConfig.ps1 -NoClear
    Startar menyn utan att rensa skärmen mellan menyerna.

.NOTES
    Kräver Windows PowerShell 5.1 eller PowerShell 7+ på Windows (modulerna NetAdapter, NetTCPIP och DnsClient).
    Licens: GNU GPL v3, se LICENSE.
#>
#Requires -Version 5.1
[CmdletBinding()]
param(
    # Rensa inte skärmen mellan menyerna (bra vid felsökning)
    [switch]$NoClear
)

## Sökvägar
$ScriptPath = $PSScriptRoot
$ConfigFile = Join-Path -Path $ScriptPath -ChildPath "Config.json"
$Global:ConfigData = $null

# Max antal statiska IP-konfigurationer som sparas i historiken
$MaxHistory = 5

## Globala Funktioner

# Funktion för att skriva titel och beskrivning för aktuell menyn
# Rensar skärmen (om inte -NoClear angetts när skriptet startades) och visar aktuell IP för de tillagda korten överst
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

        # Visa inte IP-statusen
        [Parameter(Mandatory=$false)]
        [switch]$NoStatus,

        # Kort som markeras i IP-statusen
        [Parameter(Mandatory=$false)]
        [string]$HighlightAdapter
    )
    if (-not $NoClear) { Clear-Host }

    # Aktuell IP visas överst, ovanför titeln
    if (-not $NoStatus) {
        Write-IPStatus -HighlightAdapter $HighlightAdapter
    }

    Write-Host "`n--- $($Title.ToUpper()) ---" -ForegroundColor $TitleColor
    if ($Body){
        Write-Host "$Body`n" -ForegroundColor $BodyColor
    }
}

# Funktion som skriver aktuell IP, typ och gateway för de tillagda korten, en rad per kort
function Write-IPStatus {
    param(
        # Kort som markeras (skrivs i grönt)
        [Parameter(Mandatory=$false)]
        [string]$HighlightAdapter,

        # Visa bara det markerade kortet
        [Parameter(Mandatory=$false)]
        [switch]$OnlyHighlighted,

        [Parameter(Mandatory=$false)]
        [hashtable]$InterfaceInfo
    )

    $Adapters = @($Global:ConfigData.NetworkAdapters | Where-Object { $null -ne $_ })
    if ($OnlyHighlighted) { $Adapters = @($Adapters | Where-Object { $_.Name -eq $HighlightAdapter }) }
    if ($Adapters.Count -eq 0) { return }

    if (-not $InterfaceInfo) { $InterfaceInfo = Get-NetworkInterfaceInfo }

    $AliasWidth = ($Adapters | ForEach-Object { "$($_.Alias)".Length } | Measure-Object -Maximum).Maximum

    # Rubrik i samma stil som menyernas titlar
    Write-Host "`n--- AKTUELL IP ---" -ForegroundColor Magenta

    for ($i = 0; $i -lt $Adapters.Count; $i++) {
        $Adapter = $Adapters[$i]
        $Info = $InterfaceInfo[$Adapter.Name]

        if ($Info) {
            $GatewayText = if ($Info.Gateway -ne "-") { "GW $($Info.Gateway)" } else { "" }
            $StatusText = "{0,-18} {1,-8} {2}" -f (Format-AddressText $Info), (Format-DHCPText $Info.DHCP), $GatewayText
        } else {
            $StatusText = "(finns inte eller är inaktiverat)"
        }

        $Color = if ($Adapter.Name -eq $HighlightAdapter) { "Green" } else { "Gray" }
        Write-Host ("{0}  {1}" -f "$($Adapter.Alias)".PadRight($AliasWidth), $StatusText).TrimEnd() -ForegroundColor $Color
    }
}

# Funktion som formaterar IP-adress med prefixlängd, t.ex. "192.168.1.10/24"
function Format-AddressText {
    param(
        [Parameter(Mandatory=$true, Position=0)]
        [psobject]$Info
    )

    if ($Info.IPAddress -ne "-" -and $Info.PrefixLength) { return "$($Info.IPAddress)/$($Info.PrefixLength)" }
    return "$($Info.IPAddress)"
}

# Funktion som gör om DHCP-status ("Ja"/"Nej"/"-") till typ ("DHCP"/"Statisk"/"-")
function Format-DHCPText {
    param(
        [Parameter(Mandatory=$false, Position=0)]
        [string]$DHCP
    )

    switch ($DHCP) {
        "Ja" { return "DHCP" }
        "Nej" { return "Statisk" }
        default { return "-" }
    }
}

# Funktion för att skriva en notis till användaren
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
    # Start-Sleep -Seconds avrundar i PS 5.1, därför millisekunder
    Start-Sleep -Milliseconds ([int]($SleepTime * 1000))
}

# Funktion som väntar på att användaren trycker Enter
function Wait-Enter {
    Read-Host "`nTryck [Enter] för att fortsätta" | Out-Null
}

# Funktion för att skapa en lista över systemets nätverkskort.
function Get-SystemAdapters {
    param(
        [Parameter(Mandatory=$false, Position=0)]
        [string[]]$ExcludeNames
    )

    return Get-NetAdapter | Where-Object {$_.Name -notin $ExcludeNames} | Where-Object {$_.Status -ne "Not Present"}
}

# Funktion som hämtar IPv4-adress och DHCP-status för alla nätverkskort som är aktiverade (även frånkopplade)
# Returnerar en hashtabell: kortets namn -> objekt med IPAddress, PrefixLength, Gateway och DHCP ("Ja"/"Nej"/"-")
# .NET används i stället för Get-NetIPAddress/Get-NetIPInterface eftersom det tar ca 20 ms, jämfört med
# 1-2 sekunder första gången (modulerna NetAdapter/NetTCPIP behöver inte laddas för att visa menyn)
function Get-NetworkInterfaceInfo {
    $Result = @{}

    foreach ($Interface in [System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()) {
        $CurrentIP = "-"
        $PrefixLength = $null
        $Gateway = "-"
        $DHCPStatus = "-"

        try {
            $Properties = $Interface.GetIPProperties()
            $IPv4Family = [System.Net.Sockets.AddressFamily]::InterNetwork

            # Första IPv4-adressen (kortet kan sakna adress)
            $IPv4Addresses = @($Properties.UnicastAddresses | Where-Object { $_.Address.AddressFamily -eq $IPv4Family })
            if ($IPv4Addresses.Count -gt 0) {
                $CurrentIP = $IPv4Addresses[0].Address.ToString()
                if ($IPv4Addresses[0].IPv4Mask) {
                    $PrefixLength = Convert-MaskToPrefix $IPv4Addresses[0].IPv4Mask.ToString()
                }
            }

            # Första IPv4-gatewayen
            $Gateways = @($Properties.GatewayAddresses | Where-Object { $_.Address.AddressFamily -eq $IPv4Family -and $_.Address.ToString() -ne "0.0.0.0" })
            if ($Gateways.Count -gt 0) {
                $Gateway = $Gateways[0].Address.ToString()
            }

            # DHCP-status ligger på interfacet, inte på adressen (fungerar även utan lease)
            # GetIPv4Properties ger fel eller $null om IPv4 är avstängt på kortet
            $IPv4Properties = $Properties.GetIPv4Properties()
            if ($IPv4Properties) {
                $DHCPStatus = if ($IPv4Properties.IsDhcpEnabled) { "Ja" } else { "Nej" }
            }
        }
        catch {
            # Kortet visas med "-" om informationen inte kan läsas
        }

        $Result[$Interface.Name] = [PSCustomObject]@{
            IPAddress = $CurrentIP
            PrefixLength = $PrefixLength
            Gateway = $Gateway
            DHCP = $DHCPStatus
        }
    }

    return $Result
}

# Funktion som tar en lista av nätverkskortsnamn och hämtar ip-adresser
function Format-IPList {
    param(
        [Parameter(Mandatory=$true, Position=0)]
        [string[]]$AdapterNames,

        # Redan inläst information från Get-NetworkInterfaceInfo (läses in om den saknas)
        [Parameter(Mandatory=$false)]
        [hashtable]$InterfaceInfo
    )

    if (-not $InterfaceInfo) { $InterfaceInfo = Get-NetworkInterfaceInfo }

    foreach ($Adapter in $AdapterNames) {
        # Inaktiverade kort finns inte i listan och visas med "-"
        $Info = $InterfaceInfo[$Adapter]

        # (Egenskaperna är svenska eftersom de visas som kolumnrubriker i menyn)
        [PSCustomObject]@{
            Nätverkskort = $Adapter
            "Aktuell IP" = if ($Info) { Format-AddressText $Info } else { "-" }
            Gateway = if ($Info) { $Info.Gateway } else { "-" }
            DHCP = if ($Info) { $Info.DHCP } else { "-" }
        }
    }
}

# Funktion för att kontrollera att en sträng är en giltig IPv4-adress
function Test-IPv4Address {
    param(
        [Parameter(Mandatory=$true, Position=0)]
        [string]$Address
    )

    $Parsed = $null
    return (($Address -match '^\d{1,3}(\.\d{1,3}){3}$') -and [IPAddress]::TryParse($Address, [ref]$Parsed))
}

# Funktion som räknar om en subnätmask till prefixlängd (255.255.255.0 -> 24). Ger $null vid ogiltig mask
function Convert-MaskToPrefix {
    param(
        [Parameter(Mandatory=$true, Position=0)]
        [string]$SubnetMask
    )

    if (-not (Test-IPv4Address $SubnetMask)) { return $null }

    # Gör om varje byte till bitar och sätt ihop till en sträng med 32 tecken
    $Bytes = ([IPAddress]$SubnetMask).GetAddressBytes()
    $Bits = ($Bytes | ForEach-Object { [Convert]::ToString($_, 2).PadLeft(8, '0') }) -join ''

    # En giltig mask är sammanhängande ettor följt av nollor
    if ($Bits -notmatch '^1{1,32}0*$') { return $null }

    return ($Bits -replace '0', '').Length
}

# Funktion för att kontrollera att en sträng är en giltig subnätmask
function Test-SubnetMask {
    param(
        [Parameter(Mandatory=$true, Position=0)]
        [string]$SubnetMask
    )

    return ($null -ne (Convert-MaskToPrefix $SubnetMask))
}

# Funktion som kontrollerar att två adresser ligger i samma subnät (t.ex. IP-adress och gateway)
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

# Funktion för att ta bort ett element från en array via index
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

# Funktion för att läsa användar input
function Read-RequiredInput {
    param(
        [Parameter(Mandatory=$true, Position=0)]
        [string]$Prompt,

        [Parameter(Mandatory=$false)]
        [string]$DefaultValue = ""
    )

    # Read-Host tar bara en positionell parameter, därför byggs hela texten först
    $FullPrompt = $Prompt
    if ($DefaultValue) { $FullPrompt = "$Prompt (Standardvärde: '$DefaultValue')" }

    do {
        $UserInput = Read-Host $FullPrompt

        # Ska standardvärde användas
        if ([string]::IsNullOrWhiteSpace($UserInput) -and $DefaultValue) { $UserInput = $DefaultValue }

        # Data inmatad?
        if (-not [string]::IsNullOrWhiteSpace($UserInput)) {
            return $UserInput.Trim()
        }

        # Ingen data inmatad
        Write-Notice -Notice "Ingen data inmatad. Försök igen." -ForegroundColor Red
    } while ($true)
}

# Funktion för att läsa en IP-adress eller subnätmask med validering
function Read-IPv4Input {
    param(
        [Parameter(Mandatory=$true, Position=0)]
        [string]$Prompt,

        [Parameter(Mandatory=$false)]
        [string]$DefaultValue = "",

        # Ska inmatningen vara en subnätmask?
        [Parameter(Mandatory=$false)]
        [switch]$IsMask,

        # Får fältet lämnas tomt?
        [Parameter(Mandatory=$false)]
        [switch]$Optional,

        # Får flera adresser anges, separerade med kommatecken? (t.ex. DNS-servrar)
        [Parameter(Mandatory=$false)]
        [switch]$AllowList,

        # Får användaren avbryta med Q? Då returneras en tom sträng
        [Parameter(Mandatory=$false)]
        [switch]$AllowCancel
    )

    $FullPrompt = $Prompt
    if ($AllowList) { $FullPrompt += ", flera separeras med kommatecken" }
    if ($DefaultValue) { $FullPrompt += " (Standardvärde: '$DefaultValue')" }
    elseif ($Optional) { $FullPrompt += " (lämna tomt för att hoppa över)" }
    if ($AllowCancel) { $FullPrompt += " (Q för att avbryta)" }

    while ($true) {
        $UserInput = (Read-Host $FullPrompt).Trim()

        if ($AllowCancel -and $UserInput -eq "Q") { return "" }
        if (-not $UserInput -and $DefaultValue) { $UserInput = $DefaultValue }
        if (-not $UserInput -and $Optional) { return "" }

        if ($AllowList) {
            # Kontrollera varje adress för sig och spara dem i ett enhetligt format
            $Addresses = @($UserInput -split '\s*,\s*' | Where-Object { $_ })
            $Invalid = @($Addresses | Where-Object { -not (Test-IPv4Address $_) })
            if ($Addresses.Count -gt 0 -and $Invalid.Count -eq 0) { return ($Addresses -join ", ") }
        }
        else {
            if ($IsMask) { $IsValid = Test-SubnetMask $UserInput } else { $IsValid = Test-IPv4Address $UserInput }
            if ($IsValid) { return $UserInput }
        }

        Write-Notice "Ogiltigt format. Försök igen." -ForegroundColor Red
    }
}

# Funktion för Ja/Nej-fråga. Returnerar $true för J och $false för N
function Read-YesNo {
    param(
        [Parameter(Mandatory=$true, Position=0)]
        [string]$Prompt
    )

    while ($true) {
        $Answer = (Read-Host "$Prompt (J/N)").Trim()
        if ($Answer -eq "J") { return $true }
        if ($Answer -eq "N") { return $false }
        Write-Notice "Ogiltigt val. Ange J eller N." -ForegroundColor Red
    }
}

# Funktion för användarval. Q/q avbryter val
# Returnerar valt objekt, "D" om "Klar" valdes, bokstaven för ett extra alternativ (t.ex. "M") eller "Q" om användaren avbröt
function Read-UserChoice {
    [CmdletBinding()]
    param(
        # Array med strängar eller objekt (får vara tom, då kan bara extra alternativ och Q väljas)
        [Parameter(Mandatory=$true, Position=0)]
        [AllowEmptyCollection()]
        [object[]]$Choices,

        # Rubrik för menyn
        [Parameter(Mandatory=$false)]
        [string]$Title = "Gör ett val:",

        # Vilka kolumner/vilken data som ska visas vid objekt i Choices
        [Parameter(Mandatory=$false)]
        [string[]]$DisplayProperties = @(),

        # Ska "Klar" visas
        [Parameter(Mandatory=$false)]
        [bool]$ShowDone = $false,

        # Ska "Titlar" visas
        [Parameter(Mandatory=$false)]
        [bool]$ShowTitles = $false,

        # Text för Q-alternativet
        [Parameter(Mandatory=$false)]
        [string]$QuitText = "Avsluta",

        # Extra alternativ som väljs med en bokstav, t.ex. [ordered]@{ M = "Hantera..." }
        [Parameter(Mandatory=$false)]
        [System.Collections.IDictionary]$ExtraOptions = @{},

        # Egenskap i Choices-objekten som, om den är sann, gör att raden skrivs i $HighlightColor
        [Parameter(Mandatory=$false)]
        [string]$HighlightProperty,

        [Parameter(Mandatory=$false)]
        [string]$HighlightColor = "Green"
    )

    # Initiera variablerna
    $MenuList = @()
    $MaxChoice = $Choices.Count

    # Bestäm kolumner (alltid samma för alla rader, även om första objektet saknar en egenskap)
    if ($DisplayProperties.Count -gt 0) {
        $DisplayHeaders = @("#") + $DisplayProperties
    } else {
        $DisplayHeaders = @("#", "Alternativ")
    }

    # Förbered objekten för Format-Table
    for ($i = 0; $i -lt $Choices.Count; $i++) {
        $Index = $i + 1
        $CurrentObject = $Choices[$i]

        # Basobjekt för tabellen
        $ItemHashTable = [ordered]@{
            "#" = $Index
            "OriginalObject" = $CurrentObject
        }

        if ($DisplayProperties.Count -gt 0) {
            # Lägg till de specificerade egenskaperna (saknas en egenskap blir cellen tom)
            foreach ($PropName in $DisplayProperties) {
                $ItemHashTable[$PropName] = "$($CurrentObject.$PropName)"
            }
        } else {
            # Ingen kolumn specificerad, visa objektet som text i en kolumn
            $ItemHashTable["Alternativ"] = "$CurrentObject"
        }

        $MenuList += [PSCustomObject]$ItemHashTable
    }

    # Ska "Klar" visas?
    if ($ShowDone) {
        # Skapa en rad med nummer 0, tomma celler och texten "Klar" i första kolumnen
        $ReadyObject = [ordered]@{ "#" = 0 }
        foreach ($Header in $DisplayHeaders[1..($DisplayHeaders.Count - 1)]) {
            $ReadyObject[$Header] = ""
        }
        $ReadyObject[$DisplayHeaders[1]] = "Klar"
        $ReadyObject["OriginalObject"] = "Klar"

        $OptionList = @([PSCustomObject]$ReadyObject) + $MenuList
    } else {
        # Lägg inte till "Klar"
        $OptionList = $MenuList
    }

    # Räkna ut aktuella bredden på terminalen
    $ConsoleWidth = $Host.UI.RawUI.BufferSize.Width - 2
    if ($ConsoleWidth -le 0) { $ConsoleWidth = 80 } # Sätt 80 ifall värdet blir fel

    Write-Host "`n$Title" -ForegroundColor Yellow
    Write-Host "------------------------------------"

    if (@($OptionList).Count -gt 0) {
        # Generera tabellen och ta bort alla tomma rader
        $TableString = $OptionList | Format-Table -Property $DisplayHeaders -AutoSize | Out-String -Width $ConsoleWidth
        $TableLines = @($TableString -split "\r?\n" | Where-Object { $_.Trim() -ne "" })

        # Första två raderna är rubrik och linje, övriga är en rad per alternativ i samma ordning som $OptionList
        # (Format-Table kortar av för långa rader i stället för att bryta dem, så ordningen håller)
        if ($ShowTitles) {
            Write-Host $TableLines[0]
            Write-Host $TableLines[1]
        }
        for ($Line = 2; $Line -lt $TableLines.Count; $Line++) {
            $RowObject = @($OptionList)[$Line - 2].OriginalObject
            if ($HighlightProperty -and $RowObject -isnot [string] -and $RowObject.$HighlightProperty) {
                Write-Host $TableLines[$Line] -ForegroundColor $HighlightColor
            } else {
                Write-Host $TableLines[$Line]
            }
        }
    } else {
        Write-Host " (inga)"
    }

    # Extra alternativ (bokstäver) och Q
    foreach ($Key in $ExtraOptions.Keys) {
        Write-Host "$Key. $($ExtraOptions[$Key])"
    }
    Write-Host "Q. $QuitText"
    Write-Host "------------------------------------"

    # Bygg texten med giltiga val, t.ex. "1-3, M eller Q"
    $MinChoice = if ($ShowDone) { 0 } else { 1 }
    $ValidTexts = @()
    if ($MaxChoice -ge $MinChoice) { $ValidTexts += "$MinChoice-$MaxChoice" }
    $ValidTexts += @($ExtraOptions.Keys)
    $ChoiceText = if ($ValidTexts.Count -gt 0) { ($ValidTexts -join ", ") + " eller Q" } else { "Q" }

    # Användarval
    while ($true) {
        $Choice = (Read-Host "Ange ditt val ($ChoiceText)").Trim()

        # Q valt
        if ($Choice -eq 'Q') {
            return "Q"
        }

        # Extra alternativ valt (skiftlägesokänsligt), returnera bokstaven så som den är definierad
        foreach ($Key in $ExtraOptions.Keys) {
            if ($Choice -eq $Key) { return [string]$Key }
        }

        # TryParse så att text inte orsakar ett fel
        $Number = 0
        if ([int]::TryParse($Choice, [ref]$Number)) {

            # Klar valt
            if ($Number -eq 0 -and $ShowDone) {
                return "D"
            }

            # Ett specifikt val, returnerar det valda originalobjektet
            if ($Number -ge 1 -and $Number -le $MaxChoice) {
                return $MenuList[$Number - 1].OriginalObject
            }
        }

        Write-Host "Ogiltigt val. Försök igen." -ForegroundColor Red
    }
}

# Funktion som visar systemets nätverkskort (som inte redan är valda) och låter användaren välja ett + ange alias
# Returnerar objekt med Name och Alias, "D" (Klar), "Q" (Avbryt) eller $null om inga kort finns kvar att välja
function Select-NewAdapter {
    param(
        # Nätverkskort som redan är valda
        [Parameter(Mandatory=$false)]
        [string[]]$ExcludeNames,

        [Parameter(Mandatory=$false)]
        [bool]$ShowDone = $false,

        [Parameter(Mandatory=$false)]
        [string]$Title = "Välj ett nätverkskort att lägga till",

        [Parameter(Mandatory=$false)]
        [string]$QuitText = "Avsluta"
    )

    # De kort som finns på systemet men ännu inte valts
    $AvailableNames = Get-SystemAdapters -ExcludeNames $ExcludeNames | Select-Object -ExpandProperty Name
    if (-not $AvailableNames) { return $null }

    # Skapa lista med aktuell IP-Adress
    Write-Host "Läser in IP-adresser..."
    $AdapterList = Format-IPList $AvailableNames

    $Choice = Read-UserChoice $AdapterList -Title $Title -DisplayProperties @("Nätverkskort", "Aktuell IP", "DHCP") -ShowDone $ShowDone -ShowTitles $true -QuitText $QuitText

    # "Q" eller "D" returneras som text
    if ($Choice -is [string]) { return $Choice }

    # Skapa alias för det valda nätverkskortet
    $AdapterName = $Choice."Nätverkskort"
    $AdapterAlias = Read-RequiredInput "Ange ett alias för '$AdapterName'." -DefaultValue $AdapterName

    return [PSCustomObject]@{
        Name = $AdapterName
        Alias = $AdapterAlias
    }
}

# Funktion som gör om favoriter till objekt för menyn. Index pekar tillbaka på favoritens plats i listan
function Get-FavoriteDisplayList {
    param(
        [Parameter(Mandatory=$true, Position=0)]
        [AllowEmptyCollection()]
        [object[]]$Favorites
    )

    for ($i = 0; $i -lt $Favorites.Count; $i++) {
        $Favorite = $Favorites[$i]
        Get-ConfigDisplayItem $Favorite -Name $Favorite.Name -Index $i -Source "Favorite"
    }
}

# Funktion som gör om en favorit eller historikpost till en rad i menyn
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
        $TypeText = "Statisk"
        $IPText = "-"
        if ($Config.IPAddress) {
            # Visa masken som prefixlängd, t.ex. 192.168.1.10/24
            $Prefix = if ($Config.SubnetMask) { Convert-MaskToPrefix $Config.SubnetMask } else { $null }
            $IPText = if ($Prefix) { "$($Config.IPAddress)/$Prefix" } else { $Config.IPAddress }
        }
        $GatewayText = if ($Config.Gateway) { $Config.Gateway } else { "-" }
        $DNSText = if ($Config.DNSServer) { $Config.DNSServer } else { "-" }
    }

    # (Egenskaperna är svenska eftersom de visas som kolumnrubriker i menyn)
    [PSCustomObject]@{
        Namn = $Name
        Typ = $TypeText
        "IP-adress" = $IPText
        Gateway = $GatewayText
        DNS = $DNSText
        Index = $Index
        Source = $Source
    }
}

# Funktion som kontrollerar om en favorit/historikpost motsvarar kortets nuvarande inställning
# DHCP: kortet har DHCP påslaget. Statisk: kortet har statisk IP med samma adress
function Test-ConfigActive {
    param(
        [Parameter(Mandatory=$true, Position=0)]
        [psobject]$Config,

        # Kortets information från Get-NetworkInterfaceInfo ($null om kortet saknas)
        [Parameter(Mandatory=$false, Position=1)]
        [psobject]$Info
    )

    if (-not $Info) { return $false }
    if ($Config.Type -eq "DHCP") { return ($Info.DHCP -eq "Ja") }
    return ($Info.DHCP -eq "Nej" -and $Info.IPAddress -eq $Config.IPAddress)
}

## Funktioner för Konfigurationshantering
# Funktion för att ladda data från config
function Load-ConfigData {
    # Kontrollera om config filen finns
    # Om config filen inte finns starta wizard
    if (-not (Test-Path $ConfigFile)) {
        Write-Notice "Konfigurationsfilen '$ConfigFile' hittades inte. Startar wizard..." -ForegroundColor Yellow
        $Global:ConfigData = Get-DefaultConfig
        Save-ConfigData $Global:ConfigData
        return
    }

    # Försök läsa in config filen (UTF8 krävs för å, ä och ö i PS 5.1)
    try {
        $Global:ConfigData = Get-Content $ConfigFile -Raw -Encoding UTF8 | ConvertFrom-Json -ErrorAction Stop
        if ($null -eq $Global:ConfigData) { throw "Filen är tom." }
    }
    catch {
        Write-Host "`nFel vid inläsning av konfigurationen '$ConfigFile'." -ForegroundColor Red
        Write-Host "Fel: $($_.Exception.Message)" -ForegroundColor Red
        Write-Host "Rätta filen, eller ta bort den för att starta wizarden igen." -ForegroundColor Yellow
        Wait-Enter
        exit 1
    }

    # Se till att alla egenskaper finns (filen kan vara äldre eller handredigerad)
    foreach ($Property in @("NetworkAdapters", "FavoriteConfigurations", "History")) {
        if ($Global:ConfigData.PSObject.Properties.Name -notcontains $Property) {
            $Global:ConfigData | Add-Member -NotePropertyName $Property -NotePropertyValue @()
        }
    }
}

# Funktion för att spara data till config fil
function Save-ConfigData {
    param(
        [Parameter(Mandatory=$true, Position=0)]
        [psobject]$Data,

        # Visa ingen bekräftelse (används vid automatisk sparning av historik)
        [Parameter(Mandatory=$false)]
        [switch]$Silent
    )
    try {
        $Data | ConvertTo-Json -Depth 5 | Set-Content $ConfigFile -Encoding UTF8 -Force
        if (-not $Silent) {
            Write-Notice -Notice "`nKonfigurationen sparades till '$ConfigFile'." -ForegroundColor Green
        }
    }
    catch {
        Write-Notice -Notice "`nEtt fel uppstod vid sparande av konfigurationen: $($_.Exception.Message)" -ForegroundColor Red
    }
}

## Funktioner för IP-historik

# Funktion som jämför två statiska konfigurationer (IP, mask, gateway och DNS)
function Test-SameStaticConfig {
    param(
        [Parameter(Mandatory=$true, Position=0)]
        [psobject]$ConfigA,

        [Parameter(Mandatory=$true, Position=1)]
        [psobject]$ConfigB
    )

    foreach ($Prop in @("IPAddress", "SubnetMask", "Gateway", "DNSServer")) {
        # Sträng-interpolering gör att $null och "" räknas som lika
        if ("$($ConfigA.$Prop)" -ne "$($ConfigB.$Prop)") { return $false }
    }
    return $true
}

# Funktion som sätter historiken i configobjektet (egenskapen saknas i äldre config-filer)
function Set-ConfigHistory {
    param(
        [Parameter(Mandatory=$true, Position=0)]
        [AllowEmptyCollection()]
        [object[]]$History
    )

    if ($Global:ConfigData.PSObject.Properties.Name -contains "History") {
        $Global:ConfigData.History = $History
    } else {
        $Global:ConfigData | Add-Member -NotePropertyName History -NotePropertyValue $History
    }
}

# Funktion som lägger till en post först i historiken och sparar. Samma konfiguration sparas aldrig två gånger
function Add-HistoryEntry {
    param(
        [Parameter(Mandatory=$true, Position=0)]
        [psobject]$Entry
    )

    $History = @($Global:ConfigData.History | Where-Object { $null -ne $_ })

    # Ta bort tidigare identiska poster, den nya läggs först
    $History = @($History | Where-Object { -not (Test-SameStaticConfig $_ $Entry) })
    $NewHistory = @($Entry) + $History

    # Behåll bara de senaste posterna
    if ($NewHistory.Count -gt $MaxHistory) {
        $NewHistory = $NewHistory[0..($MaxHistory - 1)]
    }

    Set-ConfigHistory $NewHistory
    Save-ConfigData $Global:ConfigData -Silent
}

# Funktion som gör om historiken till objekt för historikmenyn (senaste först)
# Index pekar tillbaka på postens plats i historiken. Kolumnen Favorit visar namnet om posten redan är sparad som favorit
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

        # Finns samma konfiguration redan som favorit?
        $FavoriteName = ""
        foreach ($Favorite in $Favorites) {
            if ($Favorite.Type -eq "Static" -and (Test-SameStaticConfig $Favorite $Entry)) { $FavoriteName = $Favorite.Name; break }
        }

        $Item = Get-ConfigDisplayItem $Entry -Name "Historik $($Entry.Timestamp)" -Index $i -Source "History"
        $Item | Add-Member -NotePropertyName "Senast använd" -NotePropertyValue $Entry.Timestamp
        $Item | Add-Member -NotePropertyName "Favorit" -NotePropertyValue $FavoriteName
        $Item
    }
}

# Funktion som läser ett namn för en ny favorit (får inte finnas sedan tidigare)
function Read-FavoriteName {
    $ExistingNames = @($Global:ConfigData.FavoriteConfigurations | Where-Object { $null -ne $_ } | ForEach-Object { $_.Name })

    do {
        $Name = Read-RequiredInput "Ange namn för favoriten (t.ex. Kontor Statisk)"
        $NameTaken = $Name -in $ExistingNames
        if ($NameTaken) {
            Write-Notice "Det finns redan en favorit med namnet '$Name'." -ForegroundColor Red
        }
    } while ($NameTaken)

    return $Name
}

# Funktion för att rensa historiken
function Clear-IPHistory {
    Write-Title "Rensa IP-historik"

    $History = @($Global:ConfigData.History | Where-Object { $null -ne $_ })

    if ($History.Count -eq 0) {
        Write-Notice "Historiken är redan tom." -ForegroundColor Yellow
        return
    }

    if (-not (Read-YesNo "Vill du rensa historiken ($($History.Count) poster)?")) { return }

    Set-ConfigHistory @()
    Write-Host "Historiken rensades." -ForegroundColor Green
    Save-ConfigData $Global:ConfigData
}

# Skapa en ny config file ---WIZARD---
function Get-DefaultConfig {
    $Title = "SKAPA KONFIGURATION"
    $Body = "Scriptet hittade ingen konfigurationsfil. Följ instruktionerna för att skapa en ny fil"

    $SelectedAdapters = @()
    $FavoriteConfigs = @()

    # Kontrollera att det finns nätverkskort på systemet
    if (-not (Get-SystemAdapters)) {
        Write-Notice -Notice "Inga nätverkskort hittades på systemet." -ForegroundColor Red
        exit 1
    }

    do {
        # Skriv title
        Write-Title $Title $Body

        $Result = Select-NewAdapter -ExcludeNames $SelectedAdapters.Name -ShowDone $true

        # Inga kort kvar att välja
        if ($null -eq $Result) {
            Write-Notice "Alla nätverkskort på systemet är redan valda." -ForegroundColor Green
            break
        }

        # "Q" eller "D" returneras som text
        if ($Result -is [string]) {
            if ($Result -eq "Q") {
                # Användaren valde Q, avbryt hela konfigurationen
                Write-Notice "Konfiguration avbruten." -ForegroundColor Red
                exit 1
            }

            # Användaren valde "KLAR", minst ett kort krävs
            if ($SelectedAdapters.Count -eq 0) {
                Write-Notice "Välj minst ett nätverkskort." -ForegroundColor Red
                continue
            }
            break
        }

        # Lägg till i listan
        $SelectedAdapters += $Result
        Write-Notice "Nätverkskortet '$($Result.Name)' med alias '$($Result.Alias)' lades till i listan." -ForegroundColor Green

    } while ($true)

    # Lägg till DHCP
    $FavoriteConfigs += [PSCustomObject]@{
        Name = "Standard DHCP"
        Type = "DHCP"
    }

    # Ska EXEMPEL-konfigurationen läggas till
    if (Read-YesNo "Vill du lägga till 'EXEMPEL - Statisk' konfigurationen?") {
        $FavoriteConfigs += [PSCustomObject]@{
            Name = "EXEMPEL - Statisk"
            Type = "Static"
            IPAddress = "192.168.1.100"
            SubnetMask = "255.255.255.0"
            Gateway = "192.168.1.1"
            DNSServer = "8.8.8.8"
        }
        Write-Host "Statisk EXEMPEL-konfiguration lades till." -ForegroundColor Green
    } else {
        Write-Host "Statisk EXEMPEL-konfiguration hoppades över." -ForegroundColor Yellow
    }

    Write-Notice "Du kan lägga till och radera kort och favoriter senare genom att välja M i menyn." -ForegroundColor Green

    # Skapa det kompletta konfigurationsobjektet
    return [PSCustomObject]@{
        NetworkAdapters = $SelectedAdapters
        FavoriteConfigurations = $FavoriteConfigs
        History = @()
    }
}

## Funktioner för Konfigurationsredigering

function Add-Adapter {
    Write-Title "Lägg till nätverkskort" "Välj vilka nätverkskort som ska visas i listan på startsidan."

    # Läs in aktuella kort (filtrera bort $null ifall egenskapen saknas i filen)
    $CurrentAdapters = @($Global:ConfigData.NetworkAdapters | Where-Object { $null -ne $_ })

    $NewAdapter = Select-NewAdapter -ExcludeNames $CurrentAdapters.Name -QuitText "Tillbaka"

    if ($null -eq $NewAdapter) {
        Write-Notice "Alla nätverkskort på systemet är redan tillagda." -ForegroundColor Yellow
        return
    }

    # "Q" returneras som text
    if ($NewAdapter -is [string]) { return }

    $Global:ConfigData.NetworkAdapters = $CurrentAdapters + $NewAdapter
    Write-Host "Kortet '$($NewAdapter.Name)' lades till med alias '$($NewAdapter.Alias)'." -ForegroundColor Green
    Save-ConfigData $Global:ConfigData
}

function Remove-Adapter {
    Write-Title "Radera nätverkskort"

    $CurrentAdapters = @($Global:ConfigData.NetworkAdapters | Where-Object { $null -ne $_ })

    if ($CurrentAdapters.Count -eq 0) {
        Write-Notice "Inga kort är konfigurerade att radera." -ForegroundColor Red
        return
    }

    # (Egenskaperna är svenska eftersom de visas som kolumnrubriker i menyn)
    $AdapterList = for ($i = 0; $i -lt $CurrentAdapters.Count; $i++) {
        [PSCustomObject]@{
            Alias = $CurrentAdapters[$i].Alias
            Nätverkskort = $CurrentAdapters[$i].Name
            Index = $i
        }
    }

    $RemoveChoice = Read-UserChoice @($AdapterList) -Title "Välj kort att radera" -DisplayProperties @("Alias", "Nätverkskort") -ShowTitles $true -QuitText "Tillbaka"

    # "Q" returneras som text
    if ($RemoveChoice -is [string]) { return }

    # Kortet tas bara bort ur listan, inställningarna på kortet ändras inte
    $RemovedName = $CurrentAdapters[$RemoveChoice.Index].Name
    $Global:ConfigData.NetworkAdapters = @(Remove-ArrayItemAt $CurrentAdapters $RemoveChoice.Index)
    Write-Host "Kortet '$RemovedName' raderades från listan." -ForegroundColor Green
    Save-ConfigData $Global:ConfigData
}

function Add-Favorite {
    Write-Title "Lägg till ny favorit"

    $TypeOptions = @(
        [PSCustomObject]@{ Alternativ = "DHCP (automatisk IP)"; Type = "DHCP" }
        [PSCustomObject]@{ Alternativ = "Statisk IP"; Type = "Static" }
    )
    $TypeChoice = Read-UserChoice $TypeOptions -Title "Välj konfigurationstyp" -DisplayProperties @("Alternativ") -QuitText "Tillbaka"

    # "Q" returneras som text
    if ($TypeChoice -is [string]) { return }

    # Läs in befintliga favoriter
    $Favorites = @($Global:ConfigData.FavoriteConfigurations | Where-Object { $null -ne $_ })

    # Namnet får inte finnas sedan tidigare
    $Name = Read-FavoriteName

    $NewConfig = [ordered]@{
        Name = $Name
        Type = $TypeChoice.Type
    }

    if ($TypeChoice.Type -eq "Static") {
        $StaticConfig = Read-StaticConfig
        if (-not $StaticConfig) {
            Write-Notice "Favoriten lades inte till." -ForegroundColor Yellow
            return
        }
        $NewConfig.IPAddress = $StaticConfig.IPAddress
        $NewConfig.SubnetMask = $StaticConfig.SubnetMask
        $NewConfig.Gateway = $StaticConfig.Gateway
        $NewConfig.DNSServer = $StaticConfig.DNSServer
    }

    # Lägg till i konfigurationen och spara
    $Global:ConfigData.FavoriteConfigurations = $Favorites + [PSCustomObject]$NewConfig
    Write-Host "`nFavoriten '$Name' lades till." -ForegroundColor Green
    Save-ConfigData $Global:ConfigData
}

# Funktion som läser in en statisk IP-konfiguration (IP, mask, gateway och DNS) med validering
# Används både för nya favoriter och för manuell inmatning. Returnerar $null om användaren avbryter med Q
function Read-StaticConfig {
    $IPAddress = Read-IPv4Input "Ange IP-adress" -AllowCancel
    if (-not $IPAddress) { return $null }

    $SubnetMask = Read-IPv4Input "Ange subnätmask" -DefaultValue "255.255.255.0" -IsMask

    # Gatewayen måste ligga i samma subnät som IP-adressen, annars vägrar Windows att sätta den
    do {
        $Gateway = Read-IPv4Input "Ange standard gateway" -Optional
        $GatewayOK = (-not $Gateway) -or
            (($Gateway -ne $IPAddress) -and (Test-SameSubnet $IPAddress $Gateway $SubnetMask))
        if (-not $GatewayOK) {
            Write-Notice "Gatewayen måste ligga i samma subnät som IP-adressen och får inte vara samma adress." -ForegroundColor Red
        }
    } while (-not $GatewayOK)

    $DNSServer = Read-IPv4Input "Ange DNS-server" -DefaultValue "8.8.8.8" -AllowList

    return [PSCustomObject]@{
        Type = "Static"
        IPAddress = $IPAddress
        SubnetMask = $SubnetMask
        Gateway = $Gateway
        DNSServer = $DNSServer
    }
}

function Remove-Favorite {
    Write-Title "Radera favorit"

    $Favorites = @($Global:ConfigData.FavoriteConfigurations | Where-Object { $null -ne $_ })

    if ($Favorites.Count -eq 0) {
        Write-Notice "Inga favoriter finns att radera." -ForegroundColor Red
        return
    }

    $FavoriteList = Get-FavoriteDisplayList $Favorites
    $RemoveChoice = Read-UserChoice $FavoriteList -Title "Välj favorit att radera" -DisplayProperties @("Namn", "Typ", "IP-adress", "Gateway", "DNS") -ShowTitles $true -QuitText "Tillbaka"

    # "Q" returneras som text
    if ($RemoveChoice -is [string]) { return }

    $RemovedName = $Favorites[$RemoveChoice.Index].Name

    if (-not (Read-YesNo "Vill du radera favoriten '$RemovedName'?")) { return }

    # Uppdatera konfigurationen med den nya listan
    $Global:ConfigData.FavoriteConfigurations = @(Remove-ArrayItemAt $Favorites $RemoveChoice.Index)

    Write-Host "Favoriten '$RemovedName' raderades." -ForegroundColor Green
    Save-ConfigData $Global:ConfigData
}

# Hanteringsmenyn (nås med M från startsidan)
function Manage-Configuration {
    $ConfigOptions = @(
        [PSCustomObject]@{ Alternativ = "Lägg till nätverkskort"; Action = "AddAdapter" }
        [PSCustomObject]@{ Alternativ = "Radera nätverkskort"; Action = "RemoveAdapter" }
        [PSCustomObject]@{ Alternativ = "Lägg till favorit"; Action = "AddFavorite" }
        [PSCustomObject]@{ Alternativ = "Radera favorit"; Action = "RemoveFavorite" }
        [PSCustomObject]@{ Alternativ = "Rensa IP-historik"; Action = "ClearHistory" }
    )

    do {
        Write-Title "Hantera nätverkskort och favoriter"

        # Kort översikt (korten med aktuell IP visas redan av Write-Title)
        $AdapterCount = @($Global:ConfigData.NetworkAdapters | Where-Object { $null -ne $_ }).Count
        $FavoriteCount = @($Global:ConfigData.FavoriteConfigurations | Where-Object { $null -ne $_ }).Count
        $HistoryCount = @($Global:ConfigData.History | Where-Object { $null -ne $_ }).Count

        Write-Host "`nNätverkskort: $AdapterCount   Favoriter: $FavoriteCount   IP-historik: $HistoryCount poster" -ForegroundColor Cyan

        $ConfigChoice = Read-UserChoice $ConfigOptions -Title "Välj åtgärd" -DisplayProperties @("Alternativ") -QuitText "Tillbaka"

        # "Q" returneras som text
        if ($ConfigChoice -is [string]) { return }

        switch ($ConfigChoice.Action) {
            "AddAdapter" { Add-Adapter }
            "RemoveAdapter" { Remove-Adapter }
            "AddFavorite" { Add-Favorite }
            "RemoveFavorite" { Remove-Favorite }
            "ClearHistory" { Clear-IPHistory }
        }
    } while ($true)
}

## Funktioner för IP-Konfiguration

# Startsidan: listar de konfigurerade korten med aktuell IP. M öppnar hanteringsmenyn, Q avslutar
# Returnerar det valda kortet (objekt med Name och Alias), "M" eller "Q"
function Select-ConfiguredAdapter {
    param(
        [Parameter(Mandatory=$false)]
        [string]$Title = "IP-konfiguration"
    )

    # Aktuell IP för alla kort visas överst av Write-Title (kort som saknas eller är inaktiverade markeras där)
    Write-Title $Title -TitleColor "Cyan"

    $ConfiguredAdapters = @($Global:ConfigData.NetworkAdapters | Where-Object { $null -ne $_ })

    # Hitta vilka konfigurerade kort som finns och är aktiverade (snabbt, se Get-NetworkInterfaceInfo)
    $InterfaceInfo = Get-NetworkInterfaceInfo
    $AvailableAdapters = @($ConfiguredAdapters | Where-Object { $InterfaceInfo.ContainsKey($_.Name) })

    # (Egenskaperna är svenska eftersom de visas som kolumnrubriker i menyn)
    $AdapterList = for ($i = 0; $i -lt $AvailableAdapters.Count; $i++) {
        [PSCustomObject]@{
            Alias = $AvailableAdapters[$i].Alias
            Nätverkskort = $AvailableAdapters[$i].Name
            Index = $i
        }
    }

    if ($ConfiguredAdapters.Count -eq 0) {
        Write-Host "Inga nätverkskort är tillagda. Välj M för att lägga till." -ForegroundColor Yellow
    }

    $ExtraOptions = [ordered]@{ M = "Hantera nätverkskort, favoriter och IP-historik" }
    $AdapterChoice = Read-UserChoice @($AdapterList) -Title "Välj nätverkskort att konfigurera" -DisplayProperties @("Alias", "Nätverkskort") -ShowTitles $true -ExtraOptions $ExtraOptions -QuitText "Avsluta"

    # "M" eller "Q" returneras som text
    if ($AdapterChoice -is [string]) { return $AdapterChoice }

    return $AvailableAdapters[$AdapterChoice.Index]
}

# Funktion som låter användaren välja favorit/historik för ett kort och tillämpar den
function Apply-Configuration {
    param(
        # Kortet som valts på startsidan (objekt med Name och Alias)
        [Parameter(Mandatory=$true, Position=0)]
        [psobject]$SelectedAdapter
    )

    $Favorites = @($Global:ConfigData.FavoriteConfigurations | Where-Object { $null -ne $_ })
    $History = @($Global:ConfigData.History | Where-Object { $null -ne $_ })

    # Egen skärm för kortet, med kortets aktuella IP markerad i statusen
    $Title = "Konfigurera $($SelectedAdapter.Alias)"
    if ($SelectedAdapter.Alias -ne $SelectedAdapter.Name) { $Title += " ($($SelectedAdapter.Name))" }

    # 2. Välj konfiguration. Loopen gör att Q i historikmenyn går tillbaka till favoritlistan
    $FromHistory = $false
    $SaveableHistory = $false
    $SelectedConfig = $null
    do {
        Write-Title $Title -TitleColor "Cyan" -HighlightAdapter $SelectedAdapter.Name
        $CurrentInfo = (Get-NetworkInterfaceInfo)[$SelectedAdapter.Name]

        # Favoriterna, med den som kortet har just nu i grönt
        $ChoiceList = @(Get-FavoriteDisplayList $Favorites)
        foreach ($Item in $ChoiceList) {
            $Item | Add-Member -NotePropertyName IsActive -NotePropertyValue (Test-ConfigActive $Favorites[$Item.Index] $CurrentInfo)
        }

        # H visas bara när det finns historik
        $ExtraOptions = [ordered]@{ N = "Ange IP-adress manuellt" }
        if ($History.Count -gt 0) { $ExtraOptions["H"] = "Välj från IP-historik ($($History.Count) poster)" }

        $ChoiceTitle = "Välj favorit (grön rad = kortets nuvarande inställning)"
        $ConfigChoice = Read-UserChoice $ChoiceList -Title $ChoiceTitle -DisplayProperties @("Namn", "Typ", "IP-adress", "Gateway", "DNS") -ShowTitles $true -HighlightProperty "IsActive" -ExtraOptions $ExtraOptions -QuitText "Tillbaka"

        if ($ConfigChoice -is [string]) {
            switch ($ConfigChoice) {
                # Manuell inmatning: sparas i historiken när den tillämpats
                "N" {
                    Write-Host "`nAnge inställningar för '$($SelectedAdapter.Alias)'." -ForegroundColor Cyan
                    $SelectedConfig = Read-StaticConfig
                    if (-not $SelectedConfig) { return }
                    $ConfigName = "Manuell IP $($SelectedConfig.IPAddress)"
                }

                # Historikmenyn
                "H" {
                    Write-Title "IP-historik för $($SelectedAdapter.Alias)" -TitleColor "Cyan" -HighlightAdapter $SelectedAdapter.Name

                    $HistoryList = @(Get-HistoryDisplayList $History $Favorites)
                    foreach ($Item in $HistoryList) {
                        $Item | Add-Member -NotePropertyName IsActive -NotePropertyValue (Test-ConfigActive $History[$Item.Index] $CurrentInfo)
                    }

                    $HistoryTitle = "Välj tidigare IP-inställning (grön rad = kortets nuvarande inställning)"
                    $HistoryChoice = Read-UserChoice $HistoryList -Title $HistoryTitle -DisplayProperties @("Senast använd", "IP-adress", "Gateway", "DNS", "Favorit") -ShowTitles $true -HighlightProperty "IsActive" -QuitText "Tillbaka"

                    # Q: tillbaka till favoritlistan
                    if ($HistoryChoice -isnot [string]) {
                        $SelectedConfig = $History[$HistoryChoice.Index]
                        $ConfigName = $HistoryChoice.Namn
                        $FromHistory = $true
                        # Frågan om att spara som favorit behövs bara om posten inte redan är en favorit
                        $SaveableHistory = (-not $HistoryChoice.Favorit)
                    }
                }

                # Q: tillbaka till startsidan
                default { return }
            }
        }
        else {
            $SelectedConfig = $Favorites[$ConfigChoice.Index]
            $ConfigName = $ConfigChoice.Namn
        }
    } while (-not $SelectedConfig)

    # 3. Tillämpa konfiguration (använder det tekniska namnet, inte aliaset)
    Write-Host "`nTillämpar: $ConfigName på $($SelectedAdapter.Alias)..." -ForegroundColor Yellow

    $Applied = $false
    try {
        if ($SelectedConfig.Type -eq "DHCP") {
            Set-DHCP -AdapterName $SelectedAdapter.Name
            Write-Host "`nInställningarna har tillämpats. IP-adress erhålls via DHCP." -ForegroundColor Green
        }
        elseif ($SelectedConfig.Type -eq "Static") {
            # Splatting används för att slippa radfortsättning med backtick
            $StaticParams = @{
                AdapterName = $SelectedAdapter.Name
                IPAddress = $SelectedConfig.IPAddress
                SubnetMask = $SelectedConfig.SubnetMask
                Gateway = $SelectedConfig.Gateway
                DNSServer = $SelectedConfig.DNSServer
            }
            Set-StaticIP @StaticParams
            $Applied = $true

            Write-Host "`nInställningarna har tillämpats. Kortet har nu statisk IP." -ForegroundColor Green

            # Spara det som just satts i historiken (en redan sparad identisk post flyttas först)
            Add-HistoryEntry ([PSCustomObject]@{
                Type = "Static"
                IPAddress = $SelectedConfig.IPAddress
                SubnetMask = $SelectedConfig.SubnetMask
                Gateway = $SelectedConfig.Gateway
                DNSServer = $SelectedConfig.DNSServer
                Adapter = $SelectedAdapter.Name
                Timestamp = (Get-Date).ToString("yyyy-MM-dd HH:mm")
            })
        }
        else {
            Write-Host "`nOkänd konfigurationstyp: '$($SelectedConfig.Type)'." -ForegroundColor Red
        }
    }
    catch {
        Write-Host "`nEtt fel inträffade vid tillämpning av inställningarna:" -ForegroundColor Red
        Write-Host $_.Exception.Message -ForegroundColor Red
    }

    # Visa kortets inställning efter ändringen (även vid fel, så att man ser läget)
    Write-IPStatus -HighlightAdapter $SelectedAdapter.Name -OnlyHighlighted
    if ($SelectedConfig.Type -eq "DHCP") {
        Write-Host "Det kan ta några sekunder innan kortet får en adress från DHCP-servern." -ForegroundColor DarkGray
    }

    # Erbjud att spara en IP från historiken som favorit så att den finns kvar permanent
    # (en manuellt inmatad IP hamnar i historiken och kan sparas därifrån senare)
    if ($Applied -and $FromHistory -and $SaveableHistory) {
        if (Read-YesNo "`nVill du spara inställningen som favorit?") {
            $NewFavorite = [PSCustomObject]@{
                Name = Read-FavoriteName
                Type = "Static"
                IPAddress = $SelectedConfig.IPAddress
                SubnetMask = $SelectedConfig.SubnetMask
                Gateway = $SelectedConfig.Gateway
                DNSServer = $SelectedConfig.DNSServer
            }
            $Global:ConfigData.FavoriteConfigurations = $Favorites + $NewFavorite
            Save-ConfigData $Global:ConfigData
        }
    }

    # Pausa så att resultatet hinner läsas innan menyn ritas om
    Wait-Enter
}

# Funktion som tar bort IPv4-adresser och default gateway från ett nätverkskort
function Clear-IPv4Config {
    param(
        [Parameter(Mandatory=$true)]
        [string]$AdapterName
    )

    # Statiska inställningar finns både i ActiveStore (gäller nu) och PersistentStore (gäller efter omstart).
    # Get-Net* läser bara ActiveStore som standard, därför rensas båda lagren uttryckligen.
    # Annars ligger en gammal gateway kvar och New-NetIPAddress -DefaultGateway kan misslyckas.
    foreach ($Store in @("ActiveStore", "PersistentStore")) {
        # Ta bort befintlig default route
        Get-NetRoute -InterfaceAlias $AdapterName -AddressFamily IPv4 -DestinationPrefix "0.0.0.0/0" -PolicyStore $Store -ErrorAction SilentlyContinue |
            Remove-NetRoute -Confirm:$false -ErrorAction SilentlyContinue

        # Ta bort befintliga IPv4-adresser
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

    Write-Host "`n--- Ställer in statisk IP ---" -ForegroundColor Cyan

    # Räkna om subnätmasken till prefixlängd (t.ex. 255.255.255.0 -> 24)
    $PrefixLength = Convert-MaskToPrefix $SubnetMask
    if ($null -eq $PrefixLength) {
        throw "Ogiltig subnätmask: '$SubnetMask'"
    }

    # DHCP måste stängas av innan en statisk adress kan sättas
    Set-NetIPInterface -InterfaceAlias $AdapterName -AddressFamily IPv4 -Dhcp Disabled -ErrorAction Stop

    # Ta bort eventuella befintliga IP-adresser och gateway
    Clear-IPv4Config -AdapterName $AdapterName

    # Lägg till ny statisk IP-adress (och gateway om en är angiven)
    $IPParams = @{
        InterfaceAlias = $AdapterName
        IPAddress = $IPAddress
        PrefixLength = $PrefixLength
        AddressFamily = "IPv4"
        ErrorAction = "Stop"
    }
    if ($Gateway) { $IPParams["DefaultGateway"] = $Gateway }

    New-NetIPAddress @IPParams | Out-Null
    Write-Host "Satt IP: $IPAddress/$PrefixLength" -ForegroundColor Green
    if ($Gateway) {
        Write-Host "Satt Gateway: $Gateway" -ForegroundColor Green
    } else {
        Write-Host "Ingen Gateway angiven." -ForegroundColor Yellow
    }

    # Sätt DNS-server
    # Flera DNS-servrar anges kommaseparerade (t.ex. "8.8.8.8, 1.1.1.1")
    $DNSList = @($DNSServer -split '\s*,\s*' | Where-Object { $_ })
    if ($DNSList.Count -gt 0) {
        Set-DnsClientServerAddress -InterfaceAlias $AdapterName -ServerAddresses $DNSList -ErrorAction Stop
        Write-Host "Satt DNS: $($DNSList -join ', ')" -ForegroundColor Green
    } else {
        Set-DnsClientServerAddress -InterfaceAlias $AdapterName -ResetServerAddresses -ErrorAction Stop
        Write-Host "Ingen DNS angiven, DNS återställd." -ForegroundColor Yellow
    }
}

function Set-DHCP {
    param(
        [Parameter(Mandatory=$true)]
        [string]$AdapterName
    )

    Write-Host "`n--- Ställer in DHCP ---" -ForegroundColor Cyan

    $IPInterface = Get-NetIPInterface -InterfaceAlias $AdapterName -AddressFamily IPv4 -ErrorAction Stop

    # Statisk adress och gateway ligger kvar om de inte tas bort, men om kortet redan
    # använder DHCP ska inget rensas (då försvinner den adress kortet fått)
    if ($IPInterface.Dhcp -ne "Enabled") {
        Clear-IPv4Config -AdapterName $AdapterName
        Set-NetIPInterface -InterfaceAlias $AdapterName -AddressFamily IPv4 -Dhcp Enabled -ErrorAction Stop
    }

    # Ställ in DNS till att ta emot adresser automatiskt
    Set-DnsClientServerAddress -InterfaceAlias $AdapterName -ResetServerAddresses -ErrorAction Stop

    Write-Host "Nätverkskort '$AdapterName' är nu inställt på DHCP (Automatisk IP)." -ForegroundColor Green
}

# Huvudloop: startsidan med kortlistan. Välj kort -> välj konfiguration, M -> hanteringsmenyn, Q -> avsluta
function Start-MainMenu {
    do {
        $Choice = Select-ConfiguredAdapter -Title "IP-konfigurationsmeny"

        if ($Choice -is [string]) {
            if ($Choice -eq "Q") { return }
            if ($Choice -eq "M") { Manage-Configuration }
        }
        else {
            Apply-Configuration $Choice
        }
    } while ($true)
}

## Huvudkörning

# Kontrollera att skriptet körs som administratör
if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Host "Detta skript måste köras som administratör! Startar om..." -ForegroundColor Red
    # Starta om med samma PowerShell-version (powershell.exe eller pwsh.exe) som skriptet kördes med.
    # -ExecutionPolicy Bypass gäller bara den nya processen och behövs om policyn blockerar osignerade skript
    $PowerShellExe = (Get-Process -Id $PID).Path
    $Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`""
    if ($NoClear) { $Arguments += " -NoClear" }
    try {
        Start-Process $PowerShellExe -Verb RunAs -ArgumentList $Arguments -ErrorAction Stop
    }
    catch {
        # T.ex. om användaren svarar Nej i UAC-dialogen
        Write-Host "Kunde inte starta som administratör: $($_.Exception.Message)" -ForegroundColor Red
        Wait-Enter
    }
    exit
}

# Fönstertitel (kan saknas i vissa värdar, t.ex. vid fjärrkörning)
try { $Host.UI.RawUI.WindowTitle = "PS-IPConfig (Administratör)" } catch { }

# Ladda konfigurationen (Starta Wizard om den inte finns)
Load-ConfigData

# Visa startsidan tills användaren väljer Q
Start-MainMenu
exit
