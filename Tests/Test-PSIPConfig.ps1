# Tests PS-IPConfig.ps1 without changing any real network settings (all Net cmdlets and Read-Host are mocked).
# Run: powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Tests\Test-PSIPConfig.ps1
param([string]$ScriptFile = (Join-Path $PSScriptRoot "..\PS-IPConfig.ps1"))
$ErrorActionPreference = "Stop"
$TestDir = Join-Path $env:TEMP ("psipconfig-test-" + [guid]::NewGuid())
New-Item -ItemType Directory $TestDir | Out-Null
$TestConfig = Join-Path $TestDir "Config.json"

. (Join-Path $PSScriptRoot "Load-Functions.ps1") -ScriptFile $ScriptFile -TestConfigFile $TestConfig

$Script:Pass = 0; $Script:Fail = 0
function Assert { param([string]$Name, [scriptblock]$Condition)
    try { $ok = & $Condition } catch { $ok = $false; $err = $_.Exception.Message }
    if ($ok) { $Script:Pass++; Write-Output "  PASS  $Name" }
    else { $Script:Fail++; Write-Output "  FAIL  $Name $err" }
}
function Run { param([string[]]$Inputs, [scriptblock]$Block)
    Set-Inputs $Inputs
    $r = & $Block 6>$null
    if ($Global:InputQueue.Count -gt 0) { throw "Unused inputs: $($Global:InputQueue.ToArray() -join ',')" }
    return $r
}

Write-Output "PowerShell $($PSVersionTable.PSVersion)"

Write-Output "`n[Validering]"
Assert "Giltig IP" { Test-IPv4Address "192.168.1.10" }
Assert "Ogiltig IP 256" { -not (Test-IPv4Address "192.168.1.256") }
Assert "Ogiltig IP kort" { -not (Test-IPv4Address "10.1") }
Assert "Ogiltig IP text" { -not (Test-IPv4Address "abc") }
Assert "Mask /24" { (Convert-MaskToPrefix "255.255.255.0") -eq 24 }
Assert "Mask /32" { (Convert-MaskToPrefix "255.255.255.255") -eq 32 }
Assert "Mask /17" { (Convert-MaskToPrefix "255.255.128.0") -eq 17 }
Assert "Icke sammanhängande mask" { $null -eq (Convert-MaskToPrefix "255.0.255.0") }
Assert "Samma subnät" { Test-SameSubnet "10.0.0.5" "10.0.0.1" "255.255.255.0" }
Assert "Olika subnät" { -not (Test-SameSubnet "10.0.0.5" "10.0.1.1" "255.255.255.0") }
Assert "Remove-ArrayItemAt" { (@(Remove-ArrayItemAt @("a","b","c") 1) -join "") -eq "ac" }
Assert "Remove-ArrayItemAt sista" { @(Remove-ArrayItemAt @("a") 0).Count -eq 0 }

Write-Output "`n[Inmatning]"
$Objs = @([PSCustomObject]@{ A = "ett" }, [PSCustomObject]@{ A = "två" })
Assert "Val med felaktig inmatning först" { (Run @("x", "5", " 2 ") { Read-UserChoice $Objs -DisplayProperties @("A") }).A -eq "två" }
Assert "Q avbryter (gemener)" { (Run @("q") { Read-UserChoice $Objs -DisplayProperties @("A") }) -eq "Q" }
Assert "0 = Klar när ShowDone" { (Run @("0") { Read-UserChoice $Objs -DisplayProperties @("A") -ShowDone $true }) -eq "D" }
Assert "0 ogiltigt utan ShowDone" { (Run @("0", "1") { Read-UserChoice $Objs -DisplayProperties @("A") }).A -eq "ett" }
Assert "Standardvärde vid blanksteg" { (Run @("   ") { Read-RequiredInput "x" -DefaultValue "def" }) -eq "def" }
Assert "Read-YesNo y" { Run @("x", " y ") { Read-YesNo "?" } }
Assert "Read-YesNo: J räknas inte som ja" { -not (Run @("j", "n") { Read-YesNo "?" }) }
Assert "DNS-lista" { (Run @("1.1.1.1,8.8.8.8") { Read-IPv4Input "dns" -DefaultValue "8.8.8.8" -AllowList }) -eq "1.1.1.1, 8.8.8.8" }
Assert "DNS-lista med fel" { (Run @("1.1.1.1, nej", "9.9.9.9") { Read-IPv4Input "dns" -AllowList }) -eq "9.9.9.9" }
Assert "Ogiltig mask avvisas" { (Run @("255.0.255.0", "") { Read-IPv4Input "m" -DefaultValue "255.255.255.0" -IsMask }) -eq "255.255.255.0" }

Write-Output "`n[Wizard / config-fil]"
New-NetMock "Ethernet" -Dhcp "Enabled" -IP "10.0.0.50"
New-NetMock "Wi-Fi" -Dhcp "Enabled" -IP "192.168.48.20"
# Ethernet (alias Kontor), Done, Yes to the example
Run @("1", "Kontor", "0", "Y") { Import-ConfigData } | Out-Null
Assert "Wizard skapade fil" { Test-Path $TestConfig }
Assert "Wizard: 1 kort med alias" { @($Global:ConfigData.NetworkAdapters).Count -eq 1 -and $Global:ConfigData.NetworkAdapters[0].Alias -eq "Kontor" }
Assert "Wizard: 2 favoriter" { @($Global:ConfigData.FavoriteConfigurations).Count -eq 2 }
$Global:ConfigData = $null
Import-ConfigData
Assert "Inläsning efter wizard: kort är array" { @($Global:ConfigData.NetworkAdapters).Count -eq 1 }
Assert "Klar utan valt kort kräver kort" { Run @("0", "2", "", "0", "N") { $c = Get-DefaultConfig; @($c.NetworkAdapters).Count -eq 1 -and $c.NetworkAdapters[0].Name -eq "Wi-Fi" } }

# Older config: single object instead of array, no History
Set-Content $TestConfig -Encoding UTF8 -Value '{ "NetworkAdapters": { "Name": "Ethernet", "Alias": "Kabel" }, "FavoriteConfigurations": { "Name": "Standard DHCP", "Type": "DHCP" } }'
Import-ConfigData
Assert "Äldre config får History" { $Global:ConfigData.PSObject.Properties.Name -contains "History" }
Assert "Enskilt kort-objekt fungerar" { @($Global:ConfigData.NetworkAdapters | Where-Object { $_ }).Count -eq 1 }

Write-Output "`n[Favoriter]"
# Static, invalid IP, valid, default mask, gateway in wrong subnet, gateway OK, two DNS, duplicate name, new name with non-ASCII characters, no group
Run @("2", "999.1.1.1", "10.0.0.5", "", "192.168.1.1", "10.0.0.5", "10.0.0.1", "1.1.1.1, 8.8.8.8", "Standard DHCP", "Kontor Övre", "1") { Add-Favorite }
$Fav = @($Global:ConfigData.FavoriteConfigurations)[-1]
Assert "Favorit sparad" { $Fav.Name -eq "Kontor Övre" -and $Fav.IPAddress -eq "10.0.0.5" -and $Fav.Gateway -eq "10.0.0.1" -and $Fav.DNSServer -eq "1.1.1.1, 8.8.8.8" }
$Global:ConfigData = $null; Import-ConfigData
Assert "åäö överlever spara/läs" { @($Global:ConfigData.FavoriteConfigurations).Name -contains "Kontor Övre" }
Run @("2", "172.16.0.9", "255.255.0.0", "", "", "Utan GW", "1") { Add-Favorite }
Assert "Favorit utan gateway" { $f = @($Global:ConfigData.FavoriteConfigurations)[-1]; $f.Gateway -eq "" -and $f.SubnetMask -eq "255.255.0.0" -and $f.DNSServer -eq "8.8.8.8" }
Run @("1", "Bara DHCP", "1") { Add-Favorite }
Assert "DHCP-favorit" { @($Global:ConfigData.FavoriteConfigurations)[-1].Type -eq "DHCP" }
# Favorites now: Standard DHCP, Kontor Övre, Utan GW, Bara DHCP
Run @("4", "N") { Remove-Favorite }
Assert "Radera avbryts vid N" { @($Global:ConfigData.FavoriteConfigurations).Count -eq 4 }
Run @("4", "Y") { Remove-Favorite }
Assert "Radera vid J" { @($Global:ConfigData.FavoriteConfigurations).Count -eq 3 }

Write-Output "`n[Tillämpa statisk IP]"
# Ethernet uses DHCP with an address in ActiveStore, but has a leftover gateway in PersistentStore (real scenario)
New-NetMock "Ethernet" -Dhcp "Enabled" -IP "10.0.0.50"
[void]$Global:Net["Ethernet"].Routes.Add(@{ NextHop = "192.168.1.1"; Store = "PersistentStore" })
$Global:Calls.Clear()
Run @("1", "2", "q") { Start-MainMenu }
$E = $Global:Net["Ethernet"]
Assert "DHCP avstängt" { $E.Dhcp -eq "Disabled" }
Assert "Kvarglömd persistent gateway borttagen" { $Global:Calls -contains "Remove-NetRoute Ethernet 192.168.1.1 PersistentStore" }
Assert "Ny IP satt /24 med gateway" { $Global:Calls -contains "New-NetIPAddress Ethernet 10.0.0.5/24 GW=10.0.0.1" }
Assert "Gammal DHCP-adress borta" { -not (@($E.Addresses) | Where-Object { $_.IP -eq "10.0.0.50" }) }
Assert "Två DNS satta" { ($E.Dns -join "|") -eq "1.1.1.1|8.8.8.8" }
Assert "Historik har 1 post" { @($Global:ConfigData.History).Count -eq 1 }

# Apply the same again: the gateway now exists in both stores and must be cleared
$Global:Calls.Clear()
Run @("1", "2", "q") { Start-MainMenu }
Assert "Upprepad statisk lyckas" { $Global:Calls -contains "New-NetIPAddress Ethernet 10.0.0.5/24 GW=10.0.0.1" }
Assert "Ingen dubblett i historiken" { @($Global:ConfigData.History).Count -eq 1 }
Assert "Historikpost som är favorit visar favoritens namn" { $h = @(Get-HistoryDisplayList @($Global:ConfigData.History) @($Global:ConfigData.FavoriteConfigurations)); $h.Count -eq 1 -and $h[0].Favorite -eq "Kontor Övre" -and $h[0].LastUsed }

Write-Output "`n[IP-status och aktiv konfiguration]"
$Info = (Get-NetworkInterfaceInfo)["Ethernet"]
$Favs = @($Global:ConfigData.FavoriteConfigurations)
Assert "Statisk favorit med samma IP är aktiv" { Test-ConfigActive $Favs[1] $Info }
Assert "DHCP-favorit är inte aktiv på statiskt kort" { -not (Test-ConfigActive $Favs[0] $Info) }
Assert "Annan statisk IP är inte aktiv" { -not (Test-ConfigActive $Favs[2] $Info) }
Assert "Saknat kort är aldrig aktivt" { -not (Test-ConfigActive $Favs[1] $null) }
$StatusText = (Write-IPStatus -HighlightAdapter "Ethernet" 6>&1 | Out-String)
Assert "Rubrik ovanför statusrad med IP/prefix, typ och gateway" { $StatusText -match "--- AKTUELL IP ---\s+Kabel\s+10\.0\.0\.5/24\s+Statisk\s+GW 10\.0\.0\.1" }
$StatusText = (Write-IPStatus -HighlightAdapter "Ethernet" -OnlyHighlighted 6>&1 | Out-String)
Assert "OnlyHighlighted visar rubrik och ett kort" { @($StatusText -split "\r?\n" | Where-Object { $_.Trim() }).Count -eq 2 }
Assert "Favoritrad visar prefix och DNS" { $d = @(Get-FavoriteDisplayList $Favs)[1]; $d.Address -eq "10.0.0.5/24" -and $d.DNS -eq "1.1.1.1, 8.8.8.8" }
Assert "Format-DHCPText" { (Format-DHCPText $true) -eq "DHCP" -and (Format-DHCPText $false) -eq "Statisk" -and (Format-DHCPText $null) -eq "-" }

Write-Output "`n[Färgmarkering och status över titeln]"
$Choices = @([PSCustomObject]@{ A = "ett"; RowColor = "" }, [PSCustomObject]@{ A = "två"; RowColor = "Green" }, [PSCustomObject]@{ A = "tre"; RowColor = "Red" })
Set-Inputs @("1")
$Records = @(Read-UserChoice $Choices -DisplayProperties @("A") -ColorProperty "RowColor" 6>&1 | Where-Object { $_ -is [System.Management.Automation.InformationRecord] })
Assert "Aktiv rad skrivs i grönt" { @($Records | Where-Object { "$($_.MessageData)" -match "två" })[0].MessageData.ForegroundColor -eq "Green" }
Assert "Konfliktrad skrivs i rött" { @($Records | Where-Object { "$($_.MessageData)" -match "tre" })[0].MessageData.ForegroundColor -eq "Red" }
Assert "Övriga rader har standardfärg" { $c = @($Records | Where-Object { "$($_.MessageData)" -match "ett" })[0].MessageData.ForegroundColor; $c -ne "Green" -and $c -ne "Red" }
$Lines = @(Write-Title "Testtitel" 6>&1 | ForEach-Object { "$($_.MessageData)" })
$StatusLine = [array]::FindIndex([string[]]$Lines, [Predicate[string]]{ $args[0] -match "AKTUELL IP" })
$TitleLine = [array]::FindIndex([string[]]$Lines, [Predicate[string]]{ $args[0] -match "TESTTITEL" })
Assert "Aktuell IP visas ovanför titeln" { $StatusLine -ge 0 -and $StatusLine -lt $TitleLine }

Write-Output "`n[Manuell IP]"
$Global:Calls.Clear()
# Adapter 1, N, IP, default mask, gateway in wrong subnet, correct gateway, default DNS, quit (no favorite question, no Enter after applying)
Run @("1", "n", "10.0.0.99", "", "10.0.9.1", "10.0.0.1", "", "q") { Start-MainMenu }
Assert "Manuell IP satt" { $Global:Calls -contains "New-NetIPAddress Ethernet 10.0.0.99/24 GW=10.0.0.1" }
Assert "Manuell IP sparad i historiken" { $Global:ConfigData.History[0].IPAddress -eq "10.0.0.99" }
Assert "Manuell IP blir inte favorit" { @($Global:ConfigData.FavoriteConfigurations).Count -eq 3 }
$Global:Calls.Clear()
Run @("1", "n", "q", "q") { Start-MainMenu }
Assert "Q vid IP-adress avbryter utan ändring" { -not ($Global:Calls | Where-Object { $_ -like "New-*" -or $_ -like "Set-*" }) }
Run @("2", "q") { Add-Favorite }
Assert "Q avbryter ny statisk favorit" { @($Global:ConfigData.FavoriteConfigurations).Name -notcontains "Avbruten" }

Write-Output "`n[-NoClear]"
$Global:Calls.Clear(); $NoClear = $true
Write-Title "Test" 6>$null
Assert "-NoClear: skärmen rensas inte" { $Global:Calls -notcontains "Clear-Host" }
$NoClear = $false
Write-Title "Test" 6>$null
Assert "Utan -NoClear rensas skärmen" { $Global:Calls -contains "Clear-Host" }

Write-Output "`n[Historik]"
$Global:ConfigData.History = @([PSCustomObject]@{ Type = "Static"; IPAddress = "10.0.0.77"; SubnetMask = "255.255.255.0"; Gateway = "10.0.0.1"; DNSServer = "9.9.9.9"; Adapter = "Ethernet"; Timestamp = "2026-01-01 10:00" }) + @($Global:ConfigData.History)
# The menu: 3 favorites + 1 history entry (the other one is already a favorite) => choice 4
# Adapter 1, H, first entry (10.0.0.77), save as favorite, do not edit, taken name, new name, no group, quit
Run @("1", "h", "1", "Y", "N", "Kontor Övre", "Från historik", "1", "q") { Start-MainMenu }
Assert "IP från historik satt" { $Global:Calls -contains "New-NetIPAddress Ethernet 10.0.0.77/24 GW=10.0.0.1" }
Assert "Historik sparad som favorit" { $f = @($Global:ConfigData.FavoriteConfigurations)[-1]; $f.Name -eq "Från historik" -and $f.IPAddress -eq "10.0.0.77" }
$Global:Calls.Clear()
Run @("1", "h", "q", "q", "q") { Start-MainMenu }
Assert "Q i historiken går tillbaka till favoritlistan" { -not ($Global:Calls | Where-Object { $_ -like "New-*" }) }
# The history is now: 10.0.0.77 (favorite), 10.0.0.99 (manual), 10.0.0.5 (favorite Kontor Övre). No favorite question for favorites
Run @("1", "h", "3", "q") { Start-MainMenu }
Assert "Historikpost som redan är favorit: ingen favoritfråga" { $Global:Calls -contains "New-NetIPAddress Ethernet 10.0.0.5/24 GW=10.0.0.1" }
Assert "Tillämpad historikpost flyttas först" { $Global:ConfigData.History[0].IPAddress -eq "10.0.0.5" }
Assert "Historiken max 5" {
    for ($i = 1; $i -le 7; $i++) { Add-HistoryEntry ([PSCustomObject]@{ Type = "Static"; IPAddress = "10.9.0.$i"; SubnetMask = "255.255.255.0"; Gateway = ""; DNSServer = "" }) 6>$null }
    @($Global:ConfigData.History).Count -eq 5 -and $Global:ConfigData.History[0].IPAddress -eq "10.9.0.7"
}
# The history is now 10.9.0.7, .6, .5, .4, .3 (most recent first)
Run @("2", "q") { Remove-HistoryEntry }
Assert "Radera enskild post ur listan" { $h = @($Global:ConfigData.History); $h.Count -eq 4 -and $h.IPAddress -notcontains "10.9.0.6" }
Run @("1", "N", "Från listan", "1") { Add-FavoriteFromHistory }
Assert "Spara favorit från historiken" { $f = @($Global:ConfigData.FavoriteConfigurations)[-1]; $f.Name -eq "Från listan" -and $f.IPAddress -eq "10.9.0.7" -and $f.Type -eq "Static" }
Run @("1") { Add-FavoriteFromHistory }
Assert "Post som redan är favorit sparas inte igen" { @($Global:ConfigData.FavoriteConfigurations | Where-Object { $_.IPAddress -eq "10.9.0.7" }).Count -eq 1 }
Run @("a", "N", "q") { Remove-HistoryEntry }
Assert "A + Nej raderar inget" { @($Global:ConfigData.History).Count -eq 4 }
Run @("a", "Y") { Remove-HistoryEntry }
Assert "A + Ja raderar hela historiken" { @($Global:ConfigData.History).Count -eq 0 }
Run @() { Remove-HistoryEntry }
Run @() { Add-FavoriteFromHistory }
Assert "Tom historik: meddelande utan fråga" { $true }
# Edit before saving: IP kept (Enter), new mask, gateway and DNS removed with "-"
Add-HistoryEntry ([PSCustomObject]@{ Type = "Static"; IPAddress = "10.9.0.80"; SubnetMask = "255.255.255.0"; Gateway = "10.9.0.1"; DNSServer = "1.1.1.1"; Timestamp = "2026-12-02 10:00" }) 6>$null
$FavCount = @($Global:ConfigData.FavoriteConfigurations).Count
Run @("1", "Y", "", "255.255.0.0", "-", "-", "Redigerad", "1") { Add-FavoriteFromHistory }
Assert "Redigerad favorit sparad med ändrade värden" { $f = @($Global:ConfigData.FavoriteConfigurations)[-1]; $f.Name -eq "Redigerad" -and $f.IPAddress -eq "10.9.0.80" -and $f.SubnetMask -eq "255.255.0.0" -and $f.Gateway -eq "" -and $f.DNSServer -eq "" }
Assert "Historikposten är oförändrad" { $h = $Global:ConfigData.History[0]; $h.SubnetMask -eq "255.255.255.0" -and $h.Gateway -eq "10.9.0.1" }
Run @("1", "Y", "10.9.0.81", "", "", "8.8.8.8, 9.9.9.9", "Redigerad 2", "1") { Add-FavoriteFromHistory }
Assert "Ny IP, gateway och mask behålls med Enter, ny DNS" { $f = @($Global:ConfigData.FavoriteConfigurations)[-1]; $f.IPAddress -eq "10.9.0.81" -and $f.SubnetMask -eq "255.255.255.0" -and $f.Gateway -eq "10.9.0.1" -and $f.DNSServer -eq "8.8.8.8, 9.9.9.9" }
Run @("1", "Y", "q") { Add-FavoriteFromHistory }
Assert "Q vid redigering: ingen favorit sparas" { @($Global:ConfigData.FavoriteConfigurations).Count -eq $FavCount + 2 }
# Restore favorites and history so the following tests are not affected
$Global:ConfigData.FavoriteConfigurations = @(@($Global:ConfigData.FavoriteConfigurations)[0..($FavCount - 1)])
$Global:ConfigData.History = @()

Write-Output "`n[Tillämpa DHCP]"
$Global:Calls.Clear()
Run @("1", "1", "q") { Start-MainMenu }
Assert "DHCP påslaget" { $Global:Net["Ethernet"].Dhcp -eq "Enabled" }
Assert "Statisk adress och gateway rensade" { $Global:Net["Ethernet"].Addresses.Count -eq 0 -and $Global:Net["Ethernet"].Routes.Count -eq 0 }
Assert "DNS återställd" { $Global:Calls -contains "DNS Ethernet reset" }
$Global:Calls.Clear()
Run @("1", "1", "q") { Start-MainMenu }
Assert "DHCP på DHCP-kort rensar inget" { -not ($Global:Calls | Where-Object { $_ -like "Remove-*" }) }
# On error the script waits for Enter ("" before q), otherwise not
Run @("1", "1", "", "q") { function Set-DHCP { throw "Testfel" }; Start-MainMenu }
Assert "Fel vid tillämpning väntar på Enter" { $true }

Write-Output "`n[Startsida och M-menyn]"
$Global:Calls.Clear()
Run @("x", "m", "q", "Q") { Start-MainMenu }
Assert "M (gemener) öppnar hanteringsmenyn och Q går tillbaka" { $true }
Run @("M", "1", "1", "Trådlöst", "q", "q") { Start-MainMenu }
Assert "Lägg till kort via M" { @($Global:ConfigData.NetworkAdapters).Alias -contains "Trådlöst" }
Run @("m", "1", "q", "q") { Start-MainMenu }
Assert "Alla kort redan tillagda hanteras" { $true }
Run @("m", "2", "1", "q", "q") { Start-MainMenu }
Assert "Radera kort via M" { $a = @($Global:ConfigData.NetworkAdapters); $a.Count -eq 1 -and $a[0].Name -eq "Wi-Fi" }
Run @("m", "3", "1", "Labb DHCP", "1", "q", "q") { Start-MainMenu }
Assert "Lägg till favorit via M" { @($Global:ConfigData.FavoriteConfigurations).Name -contains "Labb DHCP" }
Run @("m", "5", "6", "Y", "q", "q") { Start-MainMenu }
Assert "Radera favorit via M" { @($Global:ConfigData.FavoriteConfigurations).Name -notcontains "Labb DHCP" }
Add-HistoryEntry ([PSCustomObject]@{ Type = "Static"; IPAddress = "10.8.0.1"; SubnetMask = "255.255.255.0"; Gateway = ""; DNSServer = "" }) 6>$null
Run @("m", "6", "a", "Y", "q", "q") { Start-MainMenu }
Assert "Radera hela historiken via M" { @($Global:ConfigData.History).Count -eq 0 }
Assert "Inga kort ger val 0 = ogiltigt, bara M/Q" { (Run @("1", "m") { Read-UserChoice @() -ExtraOptions ([ordered]@{ M = "Hantera" }) }) -eq "M" }
# Configured adapter missing on the system: the list is empty but M/Q work
$Global:Net.Remove("Wi-Fi")
Run @("1", "q") { Start-MainMenu }
Assert "Saknat kort: tom lista, Q avslutar" { $true }
# No favorites: message and back to the start page
New-NetMock "Wi-Fi"
$SavedFavs = $Global:ConfigData.FavoriteConfigurations
$Global:ConfigData.FavoriteConfigurations = @()
Run @("1", "h", "q", "q") { Start-MainMenu }
Assert "H finns inte när historiken är tom" { -not ($Global:Calls | Where-Object { $_ -like "Set-*" -or $_ -like "New-*" }) }
Run @("1", "q", "q") { Start-MainMenu }
Assert "Inga favoriter: tom lista, Q tillbaka" { -not ($Global:Calls | Where-Object { $_ -like "Set-*" -or $_ -like "New-*" }) }
Run @("1", "n", "172.20.0.5", "", "", "", "q") { Start-MainMenu }
Assert "Manuell IP utan favoriter: satt och i historiken" { @($Global:ConfigData.FavoriteConfigurations).Count -eq 0 -and $Global:ConfigData.History[0].IPAddress -eq "172.20.0.5" -and $Global:Calls -contains "New-NetIPAddress Wi-Fi 172.20.0.5/24 GW=" }
$Global:ConfigData.FavoriteConfigurations = $SavedFavs
$Global:ConfigData.NetworkAdapters = @()
Run @("q") { Start-MainMenu }
Assert "Inga kort alls: startsidan visas ändå" { $true }
Write-Output "`n[IP-inläsning via .NET mot riktiga kort (läser bara)]"
$Real = Get-RealNetworkInterfaceInfo
Assert "Returnerar hashtabell med kort" { $Real -is [hashtable] -and $Real.Count -gt 0 }
Assert "Varje kort har IPAddress, Gateway och DHCP" { @($Real.Values | Where-Object { -not $_.IPAddress -or -not $_.Gateway -or ($null -ne $_.DHCP -and $_.DHCP -isnot [bool]) }).Count -eq 0 }
# Compare with the real cmdlets (child process, since they are mocked here)
$Exe = (Get-Process -Id $PID).Path
$CimText = & $Exe -NoProfile -Command {
    foreach ($a in Get-NetAdapter | Where-Object { $_.Status -notin "Not Present", "Disabled" }) {
        $ip = @(Get-NetIPAddress -AddressFamily IPv4 -InterfaceAlias $a.Name -ErrorAction SilentlyContinue)
        $if = Get-NetIPInterface -AddressFamily IPv4 -InterfaceAlias $a.Name -ErrorAction SilentlyContinue
        $gw = @(Get-NetRoute -AddressFamily IPv4 -InterfaceAlias $a.Name -DestinationPrefix "0.0.0.0/0" -ErrorAction SilentlyContinue)
        $d = if (-not $if) { "-" } elseif ("$($if.Dhcp)" -eq "Enabled") { "DHCP" } else { "Statisk" }
        "$($a.Name)|$(if ($ip.Count) { $ip[0].IPAddress } else { '-' })|$d|$(if ($ip.Count) { $ip[0].PrefixLength } else { '' })|$(if ($gw.Count) { $gw[0].NextHop } else { '-' })"
    }
}
$Diff = @($CimText | Where-Object { $p = $_ -split '\|'; $r = $Real[$p[0]]; -not $r -or $r.IPAddress -ne $p[1] -or (Format-DHCPText $r.DHCP) -ne $p[2] -or "$($r.PrefixLength)" -ne $p[3] -or $r.Gateway -ne $p[4] })
Assert "Samma IP, prefix, gateway och DHCP som cmdletarna ($(@($CimText).Count) kort)" { @($CimText).Count -gt 0 -and $Diff.Count -eq 0 }
if ($Diff.Count) { $Diff | ForEach-Object { $r = $Real[($_ -split '\|')[0]]; Write-Output "        skiljer: CIM $_ / .NET: $($r.IPAddress)|$(Format-DHCPText $r.DHCP)|$($r.PrefixLength)|$($r.Gateway)" } }
$Sw = [Diagnostics.Stopwatch]::StartNew(); $null = Get-RealNetworkInterfaceInfo
Assert "Inläsning under 500 ms ($($Sw.ElapsedMilliseconds) ms)" { $Sw.ElapsedMilliseconds -lt 500 }

Write-Output "`n[IP-konflikt med annat kort]"
$Global:Net = @{}
New-NetMock "Ethernet" -Dhcp "Enabled" -IP "10.1.1.50"
New-NetMock "Wi-Fi" -Dhcp "Disabled" -IP "10.1.1.20"
$Global:ConfigData.NetworkAdapters = @([PSCustomObject]@{ Name = "Ethernet"; Alias = "Kabel" }, [PSCustomObject]@{ Name = "Wi-Fi"; Alias = "Trådlöst" })
$Global:ConfigData.FavoriteConfigurations = @(
    [PSCustomObject]@{ Name = "DHCP"; Type = "DHCP" },
    [PSCustomObject]@{ Name = "Krock"; Type = "Static"; IPAddress = "10.1.1.20"; SubnetMask = "255.255.255.0"; Gateway = ""; DNSServer = "" },
    [PSCustomObject]@{ Name = "Ledig"; Type = "Static"; IPAddress = "10.1.1.30"; SubnetMask = "255.255.255.0"; Gateway = ""; DNSServer = "" })
$Global:ConfigData.History = @()
$Favs = @($Global:ConfigData.FavoriteConfigurations)
$Info = Get-NetworkInterfaceInfo
Assert "Konflikt hittas på annat kort" { (Get-IPConflictAdapter "10.1.1.20" $Info "Ethernet") -eq "Wi-Fi" }
Assert "Kortets egen adress är ingen konflikt" { $null -eq (Get-IPConflictAdapter "10.1.1.20" $Info "Wi-Fi") }
Assert "Ledig adress ger ingen konflikt" { $null -eq (Get-IPConflictAdapter "10.1.1.30" $Info "Ethernet") }
Assert "Röd för IP på annat kort" { (Get-ConfigRowColor $Favs[1] $Info "Ethernet") -eq "Red" }
Assert "Grön för kortets nuvarande (DHCP)" { (Get-ConfigRowColor $Favs[0] $Info "Ethernet") -eq "Green" }
Assert "Grön för kortets egen statiska" { (Get-ConfigRowColor $Favs[1] $Info "Wi-Fi") -eq "Green" }
Assert "Ingen färg för ledig" { (Get-ConfigRowColor $Favs[2] $Info "Ethernet") -eq "" }
Assert "Alias visas för kortet i varningen" { (Get-AdapterDisplayName "Wi-Fi") -eq "Trådlöst (Wi-Fi)" }
$Global:Calls.Clear()
# Kabel, favorite Krock, warning: No -> back to the favorite list, Q, Q
Run @("1", "2", "N", "q", "q") { Start-MainMenu }
Assert "Nej vid konflikt: inget ändras" { -not ($Global:Calls | Where-Object { $_ -like "New-*" -or $_ -like "Set-*" }) }
Run @("1", "n", "10.1.1.20", "", "", "", "N", "q", "q") { Start-MainMenu }
Assert "Konflikt kontrolleras även vid manuell IP" { -not ($Global:Calls | Where-Object { $_ -like "New-*" -or $_ -like "Set-*" }) }
Run @("1", "2", "Y", "q") { Start-MainMenu }
Assert "Ja vid konflikt: tillämpas ändå" { $Global:Calls -contains "New-NetIPAddress Ethernet 10.1.1.20/24 GW=" }
$Global:Calls.Clear()
Run @("1", "3", "q") { Start-MainMenu }
Assert "Ledig adress: ingen varning" { $Global:Calls -contains "New-NetIPAddress Ethernet 10.1.1.30/24 GW=" }
$Kabel = @($Global:ConfigData.NetworkAdapters | Where-Object { $_.Name -eq "Ethernet" })[0]
$Global:Calls.Clear()
Assert "Select-AdapterConfig: Q ger null" { $null -eq (Run @("q") { Select-AdapterConfig $Kabel }) }
Assert "Select-AdapterConfig: favorit väljs utan att något ändras" {
    $s = Run @("1") { Select-AdapterConfig $Kabel }
    $s.Config.Type -eq "DHCP" -and $s.Name -eq $Favs[0].Name -and -not $s.OfferSave -and -not ($Global:Calls | Where-Object { $_ -like "New-*" -or $_ -like "Set-*" })
}
Assert "Confirm-NoIPConflict: DHCP frågar inget" { Run @() { Confirm-NoIPConflict $Favs[0] $Kabel } }

Write-Output "`n[Favoritgrupper]"
$Global:Net = @{}
New-NetMock "Ethernet" -Dhcp "Disabled" -IP "10.2.0.11"
$Global:ConfigData.NetworkAdapters = @([PSCustomObject]@{ Name = "Ethernet"; Alias = "Kabel" })
$Global:ConfigData.FavoriteConfigurations = @(
    [PSCustomObject]@{ Name = "DHCP"; Type = "DHCP" },
    [PSCustomObject]@{ Name = "Sthlm 1"; Group = "Kontor Stockholm"; Type = "Static"; IPAddress = "10.2.0.10"; SubnetMask = "255.255.255.0"; Gateway = ""; DNSServer = "" },
    [PSCustomObject]@{ Name = "Gbg 1"; Group = "Kontor Göteborg"; Type = "Static"; IPAddress = "10.3.0.10"; SubnetMask = "255.255.255.0"; Gateway = ""; DNSServer = "" },
    [PSCustomObject]@{ Name = "Sthlm 2"; Group = " kontor stockholm "; Type = "Static"; IPAddress = "10.2.0.11"; SubnetMask = "255.255.255.0"; Gateway = ""; DNSServer = "" },
    [PSCustomObject]@{ Name = "Ledig"; Type = "Static"; IPAddress = "10.9.9.9"; SubnetMask = "255.255.255.0"; Gateway = ""; DNSServer = "" })
$Global:ConfigData.History = @()
$Favs = @($Global:ConfigData.FavoriteConfigurations)
$Info = Get-NetworkInterfaceInfo
$Top = @(Get-FavoriteMenuList $Favs -InterfaceInfo $Info -AdapterName "Ethernet")
Assert "Översta nivån: favoriter utan grupp först, sedan grupperna" { ($Top.Name -join "|") -eq "DHCP|Ledig|Kontor Stockholm >|Kontor Göteborg >" }
Assert "Gruppnamn jämförs utan skiftläge och mellanslag" { $Top[2].Address -eq "2 favoriter" -and $Top[3].Address -eq "1 favorit" }
Assert "Grupp med kortets nuvarande inställning är grön" { $Top[2].RowColor -eq "Green" -and $Top[3].RowColor -eq "" }
$Sub = @(Get-FavoriteMenuList $Favs -Group "Kontor Stockholm" -InterfaceInfo $Info -AdapterName "Ethernet")
Assert "Undermenyn visar gruppens favoriter" { ($Sub.Name -join "|") -eq "Sthlm 1|Sthlm 2" -and $Sub[1].RowColor -eq "Green" }
Assert "Index pekar på rätt favorit" { $Favs[$Sub[1].Index].Name -eq "Sthlm 2" }
$Global:Calls.Clear()
# Kabel, group Göteborg (row 4), favorite 1, quit
Run @("1", "4", "1", "q") { Start-MainMenu }
Assert "Favorit i grupp tillämpas" { $Global:Calls -contains "New-NetIPAddress Ethernet 10.3.0.10/24 GW=" }
$Global:Calls.Clear()
# Group Stockholm, N is not available in the group, Q back to the top level, Q to the start page, Q quit
Run @("1", "3", "n", "q", "q", "q") { Start-MainMenu }
Assert "Q i grupp går tillbaka, N finns bara på översta nivån" { -not ($Global:Calls | Where-Object { $_ -like "New-*" -or $_ -like "Set-*" }) }
Save-ConfigData
$Global:ConfigData = $null; Import-ConfigData
Assert "Group sparas och läses från Config.json" { @($Global:ConfigData.FavoriteConfigurations)[2].Group -eq "Kontor Göteborg" }
# Delete: flat list in config order, row 4 = Sthlm 2
Run @("4", "Y") { Remove-Favorite }
Assert "Radera favorit i grupp" { @($Global:ConfigData.FavoriteConfigurations).Name -notcontains "Sthlm 2" -and @($Global:ConfigData.FavoriteConfigurations).Count -eq 4 }
Assert "Favorit utan grupp sparas utan Group-fält" { @($Global:ConfigData.FavoriteConfigurations)[0].PSObject.Properties.Name -notcontains "Group" }
# The group list: 1 No group, 2 Kontor Stockholm, 3 Kontor Göteborg
Run @("1", "Gbg DHCP", "3") { Add-Favorite }
$f = @($Global:ConfigData.FavoriteConfigurations)[-1]
Assert "Ny favorit i befintlig grupp" { $f.Name -eq "Gbg DHCP" -and $f.Group -eq "Kontor Göteborg" -and $f.Type -eq "DHCP" }
Assert "Group sparas direkt efter Name" { ($f.PSObject.Properties.Name -join ",") -eq "Name,Group,Type" }
$Global:Calls.Clear()
Assert "Bekräftelsen visas med paus, sparandet är tyst" { $Out = (Run @("1", "Tyst test", "1") { Add-Favorite 6>&1 } | Out-String); $Out -match "Tyst test.*lades till" -and $Out -notmatch "sparades till" }
Run @("2", "10.4.0.10", "", "", "", "Malmö 1", "n", "Kontor Malmö") { Add-Favorite }
Assert "Ny favorit i ny grupp" { $f = @($Global:ConfigData.FavoriteConfigurations)[-1]; $f.Group -eq "Kontor Malmö" -and $f.IPAddress -eq "10.4.0.10" }
Run @("1", "Sthlm DHCP", "n", "kontor stockholm") { Add-Favorite }
Assert "Ny grupp med befintligt namn använder befintlig stavning" { @($Global:ConfigData.FavoriteConfigurations)[-1].Group -eq "Kontor Stockholm" }
$Count = @($Global:ConfigData.FavoriteConfigurations).Count
Run @("1", "Avbryt grupp", "q") { Add-Favorite }
Assert "Q vid grupp avbryter ny favorit" { @($Global:ConfigData.FavoriteConfigurations).Count -eq $Count }
$Global:ConfigData.History = @([PSCustomObject]@{ Type = "Static"; IPAddress = "10.3.0.77"; SubnetMask = "255.255.255.0"; Gateway = ""; DNSServer = ""; Timestamp = "2026-12-02 10:00" })
# The group list: 1 No group, 2 Kontor Stockholm, 3 Kontor Göteborg, 4 Kontor Malmö
Run @("1", "N", "Gbg historik", "3") { Add-FavoriteFromHistory }
Assert "Favorit från historik i grupp" { $f = @($Global:ConfigData.FavoriteConfigurations)[-1]; $f.Name -eq "Gbg historik" -and $f.Group -eq "Kontor Göteborg" -and $f.IPAddress -eq "10.3.0.77" }
$Global:ConfigData.History = @()
Write-Output "`n[Språk]"
$Root = Split-Path $ScriptFile
$Sv = Import-PowerShellDataFile (Join-Path $Root "sv-SE\PS-IPConfig.psd1")
$En = Import-PowerShellDataFile (Join-Path $Root "en-US\PS-IPConfig.psd1")
Assert "Språkfilerna har samma nycklar" { @($Sv.Keys | Where-Object { -not $En.ContainsKey($_) }).Count -eq 0 -and @($En.Keys | Where-Object { -not $Sv.ContainsKey($_) }).Count -eq 0 }
Assert "Språkfilerna har samma platshållare" {
    @($Sv.Keys | Where-Object { (([regex]::Matches($Sv[$_], '\{\d+\}') | ForEach-Object Value | Sort-Object -Unique) -join "") -ne (([regex]::Matches($En[$_], '\{\d+\}') | ForEach-Object Value | Sort-Object -Unique) -join "") }).Count -eq 0
}
$ScriptText = [IO.File]::ReadAllText($ScriptFile)
Assert "Alla texter som skriptet använder finns i språkfilen" { @([regex]::Matches($ScriptText, '\$UIText\.(\w+)') | ForEach-Object { $_.Groups[1].Value } | Where-Object { -not $En.ContainsKey($_) }).Count -eq 0 }
Assert "Språk: exakt träff" { (Resolve-UILanguage -BaseDirectory $Root -Candidates @("sv-SE")) -eq "sv-SE" }
Assert "Språk: tomma kandidater hoppas över" { (Resolve-UILanguage -BaseDirectory $Root -Candidates @("", $null, "sv-SE")) -eq "sv-SE" }
Assert "Språk: annan region av samma språk" { (Resolve-UILanguage -BaseDirectory $Root -Candidates @("sv-FI")) -eq "sv-SE" -and (Resolve-UILanguage -BaseDirectory $Root -Candidates @("en")) -eq "en-US" }
Assert "Språk: skiftläge spelar ingen roll" { (Resolve-UILanguage -BaseDirectory $Root -Candidates @("SV-se")) -eq "sv-SE" }
Assert "Språk: okänt språk går vidare till nästa kandidat" { (Resolve-UILanguage -BaseDirectory $Root -Candidates @("de-DE", "sv-SE")) -eq "sv-SE" }
Assert "Språk: inget passar ger en-US" { (Resolve-UILanguage -BaseDirectory $Root -Candidates @("de-DE", "fr-FR")) -eq "en-US" }
$Global:ConfigData | Add-Member -NotePropertyName Language -NotePropertyValue "sv-SE" -Force
Save-ConfigData
Assert "Language läses från Config.json" { (Get-ConfigLanguage) -eq "sv-SE" }
$Global:ConfigData.PSObject.Properties.Remove("Language")
Save-ConfigData
Assert "Utan Language i Config.json ges null" { $null -eq (Get-ConfigLanguage) }
$UIText = Import-UIText -BaseDirectory $Root -Language "en-US"
$EnglishText = (Write-Title "Test" 6>&1 | Out-String)
Assert "Engelska texter visas" { $EnglishText -match "--- CURRENT IP ---" -and (Format-DHCPText $false) -eq "Static" -and (Get-ColumnLabel "Address") -eq "IP address" }
Assert "Engelska: Y/N gäller fortfarande" { Run @("y") { Read-YesNo "?" } }
$UIText = Import-UIText -BaseDirectory $Root -Language "sv-SE"
Write-Output "`n[Trasig config-fil (barnprocess)]"
$Bad = Join-Path $TestDir "Bad.json"; Set-Content $Bad -Value "{ inte json"
$Exe = (Get-Process -Id $PID).Path
$Child = "& { . '$PSScriptRoot\Load-Functions.ps1' -ScriptFile '$ScriptFile' -TestConfigFile '$Bad'; Set-Inputs @(''); Import-ConfigData 6>`$null; 'EFTER' }"
$Out = & $Exe -NoProfile -Command $Child
Assert "Trasig fil avslutar med kod 1" { $LASTEXITCODE -eq 1 -and ($Out -notcontains "EFTER") }

Remove-Item $TestDir -Recurse -Force
Write-Output "`nResultat: $Script:Pass godkända, $Script:Fail misslyckade"
if ($Script:Fail) { exit 1 }
