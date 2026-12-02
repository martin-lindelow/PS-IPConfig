# Testar PS-IPConfig.ps1 utan att ändra några riktiga nätverksinställningar (alla Net-cmdlets och Read-Host är mockade).
# Kör: powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Tests\Test-PSIPConfig.ps1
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
Assert "Read-YesNo j" { Run @("x", " j ") { Read-YesNo "?" } }
Assert "DNS-lista" { (Run @("1.1.1.1,8.8.8.8") { Read-IPv4Input "dns" -DefaultValue "8.8.8.8" -AllowList }) -eq "1.1.1.1, 8.8.8.8" }
Assert "DNS-lista med fel" { (Run @("1.1.1.1, nej", "9.9.9.9") { Read-IPv4Input "dns" -AllowList }) -eq "9.9.9.9" }
Assert "Ogiltig mask avvisas" { (Run @("255.0.255.0", "") { Read-IPv4Input "m" -DefaultValue "255.255.255.0" -IsMask }) -eq "255.255.255.0" }

Write-Output "`n[Wizard / config-fil]"
New-NetMock "Ethernet" -Dhcp "Enabled" -IP "10.0.0.50"
New-NetMock "Wi-Fi" -Dhcp "Enabled" -IP "192.168.48.20"
# Ethernet (alias Kontor), Klar, Ja till exempel
Run @("1", "Kontor", "0", "J") { Load-ConfigData } | Out-Null
Assert "Wizard skapade fil" { Test-Path $TestConfig }
Assert "Wizard: 1 kort med alias" { @($Global:ConfigData.NetworkAdapters).Count -eq 1 -and $Global:ConfigData.NetworkAdapters[0].Alias -eq "Kontor" }
Assert "Wizard: 2 favoriter" { @($Global:ConfigData.FavoriteConfigurations).Count -eq 2 }
$Global:ConfigData = $null
Load-ConfigData
Assert "Inläsning efter wizard: kort är array" { @($Global:ConfigData.NetworkAdapters).Count -eq 1 }
Assert "Klar utan valt kort kräver kort" { Run @("0", "2", "", "0", "N") { $c = Get-DefaultConfig; @($c.NetworkAdapters).Count -eq 1 -and $c.NetworkAdapters[0].Name -eq "Wi-Fi" } }

# Äldre config: enskilt objekt istället för array, saknar History
Set-Content $TestConfig -Encoding UTF8 -Value '{ "NetworkAdapters": { "Name": "Ethernet", "Alias": "Kabel" }, "FavoriteConfigurations": { "Name": "Standard DHCP", "Type": "DHCP" } }'
Load-ConfigData
Assert "Äldre config får History" { $Global:ConfigData.PSObject.Properties.Name -contains "History" }
Assert "Enskilt kort-objekt fungerar" { @($Global:ConfigData.NetworkAdapters | Where-Object { $_ }).Count -eq 1 }

Write-Output "`n[Favoriter]"
# Statisk, dubblettnamn, nytt namn med åäö, ogiltig IP, giltig, mask standard, gateway fel subnät, gateway OK, två DNS
Run @("2", "Standard DHCP", "Kontor Övre", "999.1.1.1", "10.0.0.5", "", "192.168.1.1", "10.0.0.5", "10.0.0.1", "1.1.1.1, 8.8.8.8") { Add-Favorite }
$Fav = @($Global:ConfigData.FavoriteConfigurations)[-1]
Assert "Favorit sparad" { $Fav.Name -eq "Kontor Övre" -and $Fav.IPAddress -eq "10.0.0.5" -and $Fav.Gateway -eq "10.0.0.1" -and $Fav.DNSServer -eq "1.1.1.1, 8.8.8.8" }
$Global:ConfigData = $null; Load-ConfigData
Assert "åäö överlever spara/läs" { @($Global:ConfigData.FavoriteConfigurations).Name -contains "Kontor Övre" }
Run @("2", "Utan GW", "172.16.0.9", "255.255.0.0", "", "") { Add-Favorite }
Assert "Favorit utan gateway" { $f = @($Global:ConfigData.FavoriteConfigurations)[-1]; $f.Gateway -eq "" -and $f.SubnetMask -eq "255.255.0.0" -and $f.DNSServer -eq "8.8.8.8" }
Run @("1", "Bara DHCP") { Add-Favorite }
Assert "DHCP-favorit" { @($Global:ConfigData.FavoriteConfigurations)[-1].Type -eq "DHCP" }
# Favoriter nu: Standard DHCP, Kontor Övre, Utan GW, Bara DHCP
Run @("4", "N") { Remove-Favorite }
Assert "Radera avbryts vid N" { @($Global:ConfigData.FavoriteConfigurations).Count -eq 4 }
Run @("4", "J") { Remove-Favorite }
Assert "Radera vid J" { @($Global:ConfigData.FavoriteConfigurations).Count -eq 3 }

Write-Output "`n[Tillämpa statisk IP]"
# Ethernet är DHCP med adress i ActiveStore, men har en kvarglömd gateway i PersistentStore (verkligt scenario)
New-NetMock "Ethernet" -Dhcp "Enabled" -IP "10.0.0.50"
[void]$Global:Net["Ethernet"].Routes.Add(@{ NextHop = "192.168.1.1"; Store = "PersistentStore" })
$Global:Calls.Clear()
Run @("1", "2", "", "q") { Start-MainMenu }
$E = $Global:Net["Ethernet"]
Assert "DHCP avstängt" { $E.Dhcp -eq "Disabled" }
Assert "Kvarglömd persistent gateway borttagen" { $Global:Calls -contains "Remove-NetRoute Ethernet 192.168.1.1 PersistentStore" }
Assert "Ny IP satt /24 med gateway" { $Global:Calls -contains "New-NetIPAddress Ethernet 10.0.0.5/24 GW=10.0.0.1" }
Assert "Gammal DHCP-adress borta" { -not (@($E.Addresses) | Where-Object { $_.IP -eq "10.0.0.50" }) }
Assert "Två DNS satta" { ($E.Dns -join "|") -eq "1.1.1.1|8.8.8.8" }
Assert "Historik har 1 post" { @($Global:ConfigData.History).Count -eq 1 }

# Tillämpa samma igen: gateway finns nu i båda lagren och måste rensas
$Global:Calls.Clear()
Run @("1", "2", "", "q") { Start-MainMenu }
Assert "Upprepad statisk lyckas" { $Global:Calls -contains "New-NetIPAddress Ethernet 10.0.0.5/24 GW=10.0.0.1" }
Assert "Ingen dubblett i historiken" { @($Global:ConfigData.History).Count -eq 1 }
Assert "Historikpost som är favorit visar favoritens namn" { $h = @(Get-HistoryDisplayList @($Global:ConfigData.History) @($Global:ConfigData.FavoriteConfigurations)); $h.Count -eq 1 -and $h[0].Favorit -eq "Kontor Övre" -and $h[0]."Senast använd" }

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
Assert "Favoritrad visar prefix och DNS" { $d = @(Get-FavoriteDisplayList $Favs)[1]; $d."IP-adress" -eq "10.0.0.5/24" -and $d.DNS -eq "1.1.1.1, 8.8.8.8" }
Assert "Format-DHCPText" { (Format-DHCPText "Ja") -eq "DHCP" -and (Format-DHCPText "Nej") -eq "Statisk" -and (Format-DHCPText "-") -eq "-" }

Write-Output "`n[Färgmarkering och status över titeln]"
$Choices = @([PSCustomObject]@{ A = "ett"; IsActive = $false }, [PSCustomObject]@{ A = "två"; IsActive = $true })
Set-Inputs @("1")
$Records = @(Read-UserChoice $Choices -DisplayProperties @("A") -HighlightProperty "IsActive" 6>&1 | Where-Object { $_ -is [System.Management.Automation.InformationRecord] })
Assert "Aktiv rad skrivs i grönt" { @($Records | Where-Object { "$($_.MessageData)" -match "två" })[0].MessageData.ForegroundColor -eq "Green" }
Assert "Övriga rader har standardfärg" { @($Records | Where-Object { "$($_.MessageData)" -match "ett" })[0].MessageData.ForegroundColor -ne "Green" }
$Lines = @(Write-Title "Testtitel" 6>&1 | ForEach-Object { "$($_.MessageData)" })
$StatusLine = [array]::FindIndex([string[]]$Lines, [Predicate[string]]{ $args[0] -match "AKTUELL IP" })
$TitleLine = [array]::FindIndex([string[]]$Lines, [Predicate[string]]{ $args[0] -match "TESTTITEL" })
Assert "Aktuell IP visas ovanför titeln" { $StatusLine -ge 0 -and $StatusLine -lt $TitleLine }

Write-Output "`n[Manuell IP]"
$Global:Calls.Clear()
# Kort 1, N, IP, mask standard, gateway i fel subnät, rätt gateway, DNS standard, Enter, avsluta (ingen favoritfråga)
Run @("1", "n", "10.0.0.99", "", "10.0.9.1", "10.0.0.1", "", "", "q") { Start-MainMenu }
Assert "Manuell IP satt" { $Global:Calls -contains "New-NetIPAddress Ethernet 10.0.0.99/24 GW=10.0.0.1" }
Assert "Manuell IP sparad i historiken" { $Global:ConfigData.History[0].IPAddress -eq "10.0.0.99" }
Assert "Manuell IP blir inte favorit" { @($Global:ConfigData.FavoriteConfigurations).Count -eq 3 }
$Global:Calls.Clear()
Run @("1", "n", "q", "q") { Start-MainMenu }
Assert "Q vid IP-adress avbryter utan ändring" { -not ($Global:Calls | Where-Object { $_ -like "New-*" -or $_ -like "Set-*" }) }
Run @("2", "Avbruten", "q") { Add-Favorite }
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
# Menyn: 3 favoriter + 1 historikpost (den andra är redan favorit) => val 4
# Kort 1, H, första posten (10.0.0.77), spara som favorit, upptaget namn, nytt namn, Enter, avsluta
Run @("1", "h", "1", "J", "Kontor Övre", "Från historik", "", "q") { Start-MainMenu }
Assert "IP från historik satt" { $Global:Calls -contains "New-NetIPAddress Ethernet 10.0.0.77/24 GW=10.0.0.1" }
Assert "Historik sparad som favorit" { $f = @($Global:ConfigData.FavoriteConfigurations)[-1]; $f.Name -eq "Från historik" -and $f.IPAddress -eq "10.0.0.77" }
$Global:Calls.Clear()
Run @("1", "h", "q", "q", "q") { Start-MainMenu }
Assert "Q i historiken går tillbaka till favoritlistan" { -not ($Global:Calls | Where-Object { $_ -like "New-*" }) }
# Historiken är nu: 10.0.0.77 (favorit), 10.0.0.99 (manuell), 10.0.0.5 (favorit Kontor Övre). Ingen favoritfråga för favoriter
Run @("1", "h", "3", "", "q") { Start-MainMenu }
Assert "Historikpost som redan är favorit: ingen favoritfråga" { $Global:Calls -contains "New-NetIPAddress Ethernet 10.0.0.5/24 GW=10.0.0.1" }
Assert "Tillämpad historikpost flyttas först" { $Global:ConfigData.History[0].IPAddress -eq "10.0.0.5" }
Assert "Historiken max 5" {
    for ($i = 1; $i -le 7; $i++) { Add-HistoryEntry ([PSCustomObject]@{ Type = "Static"; IPAddress = "10.9.0.$i"; SubnetMask = "255.255.255.0"; Gateway = ""; DNSServer = "" }) 6>$null }
    @($Global:ConfigData.History).Count -eq 5 -and $Global:ConfigData.History[0].IPAddress -eq "10.9.0.7"
}
Run @("J") { Clear-IPHistory }
Assert "Historik rensad" { @($Global:ConfigData.History).Count -eq 0 }
Run @() { Clear-IPHistory }
Assert "Tom historik rensas utan fråga" { $true }

Write-Output "`n[Tillämpa DHCP]"
$Global:Calls.Clear()
Run @("1", "1", "", "q") { Start-MainMenu }
Assert "DHCP påslaget" { $Global:Net["Ethernet"].Dhcp -eq "Enabled" }
Assert "Statisk adress och gateway rensade" { $Global:Net["Ethernet"].Addresses.Count -eq 0 -and $Global:Net["Ethernet"].Routes.Count -eq 0 }
Assert "DNS återställd" { $Global:Calls -contains "DNS Ethernet reset" }
$Global:Calls.Clear()
Run @("1", "1", "", "q") { Start-MainMenu }
Assert "DHCP på DHCP-kort rensar inget" { -not ($Global:Calls | Where-Object { $_ -like "Remove-*" }) }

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
Run @("m", "3", "1", "Labb DHCP", "q", "q") { Start-MainMenu }
Assert "Lägg till favorit via M" { @($Global:ConfigData.FavoriteConfigurations).Name -contains "Labb DHCP" }
Run @("m", "4", "5", "J", "q", "q") { Start-MainMenu }
Assert "Radera favorit via M" { @($Global:ConfigData.FavoriteConfigurations).Name -notcontains "Labb DHCP" }
Add-HistoryEntry ([PSCustomObject]@{ Type = "Static"; IPAddress = "10.8.0.1"; SubnetMask = "255.255.255.0"; Gateway = ""; DNSServer = "" }) 6>$null
Run @("m", "5", "J", "q", "q") { Start-MainMenu }
Assert "Rensa historik via M" { @($Global:ConfigData.History).Count -eq 0 }
Assert "Inga kort ger val 0 = ogiltigt, bara M/Q" { (Run @("1", "m") { Read-UserChoice @() -ExtraOptions ([ordered]@{ M = "Hantera" }) }) -eq "M" }
# Konfigurerat kort som saknas på systemet: listan blir tom men M/Q fungerar
$Global:Net.Remove("Wi-Fi")
Run @("1", "q") { Start-MainMenu }
Assert "Saknat kort: tom lista, Q avslutar" { $true }
# Inga favoriter: meddelande och tillbaka till startsidan
New-NetMock "Wi-Fi"
$SavedFavs = $Global:ConfigData.FavoriteConfigurations
$Global:ConfigData.FavoriteConfigurations = @()
Run @("1", "h", "q", "q") { Start-MainMenu }
Assert "H finns inte när historiken är tom" { -not ($Global:Calls | Where-Object { $_ -like "Set-*" -or $_ -like "New-*" }) }
Run @("1", "q", "q") { Start-MainMenu }
Assert "Inga favoriter: tom lista, Q tillbaka" { -not ($Global:Calls | Where-Object { $_ -like "Set-*" -or $_ -like "New-*" }) }
Run @("1", "n", "172.20.0.5", "", "", "", "", "q") { Start-MainMenu }
Assert "Manuell IP utan favoriter: satt och i historiken" { @($Global:ConfigData.FavoriteConfigurations).Count -eq 0 -and $Global:ConfigData.History[0].IPAddress -eq "172.20.0.5" -and $Global:Calls -contains "New-NetIPAddress Wi-Fi 172.20.0.5/24 GW=" }
$Global:ConfigData.FavoriteConfigurations = $SavedFavs
$Global:ConfigData.NetworkAdapters = @()
Run @("q") { Start-MainMenu }
Assert "Inga kort alls: startsidan visas ändå" { $true }
Write-Output "`n[IP-inläsning via .NET mot riktiga kort (läser bara)]"
$Real = Get-RealNetworkInterfaceInfo
Assert "Returnerar hashtabell med kort" { $Real -is [hashtable] -and $Real.Count -gt 0 }
Assert "Varje kort har IPAddress, Gateway och DHCP" { @($Real.Values | Where-Object { -not $_.IPAddress -or -not $_.Gateway -or $_.DHCP -notin "Ja", "Nej", "-" }).Count -eq 0 }
# Jämför med de riktiga cmdletarna (barnprocess, eftersom de är mockade här)
$Exe = (Get-Process -Id $PID).Path
$CimText = & $Exe -NoProfile -Command {
    foreach ($a in Get-NetAdapter | Where-Object { $_.Status -notin "Not Present", "Disabled" }) {
        $ip = @(Get-NetIPAddress -AddressFamily IPv4 -InterfaceAlias $a.Name -ErrorAction SilentlyContinue)
        $if = Get-NetIPInterface -AddressFamily IPv4 -InterfaceAlias $a.Name -ErrorAction SilentlyContinue
        $gw = @(Get-NetRoute -AddressFamily IPv4 -InterfaceAlias $a.Name -DestinationPrefix "0.0.0.0/0" -ErrorAction SilentlyContinue)
        $d = if (-not $if) { "-" } elseif ("$($if.Dhcp)" -eq "Enabled") { "Ja" } else { "Nej" }
        "$($a.Name)|$(if ($ip.Count) { $ip[0].IPAddress } else { '-' })|$d|$(if ($ip.Count) { $ip[0].PrefixLength } else { '' })|$(if ($gw.Count) { $gw[0].NextHop } else { '-' })"
    }
}
$Diff = @($CimText | Where-Object { $p = $_ -split '\|'; $r = $Real[$p[0]]; -not $r -or $r.IPAddress -ne $p[1] -or $r.DHCP -ne $p[2] -or "$($r.PrefixLength)" -ne $p[3] -or $r.Gateway -ne $p[4] })
Assert "Samma IP, prefix, gateway och DHCP som cmdletarna ($(@($CimText).Count) kort)" { @($CimText).Count -gt 0 -and $Diff.Count -eq 0 }
if ($Diff.Count) { $Diff | ForEach-Object { $r = $Real[($_ -split '\|')[0]]; Write-Output "        skiljer: CIM $_ / .NET: $($r.IPAddress)|$($r.DHCP)|$($r.PrefixLength)|$($r.Gateway)" } }
$Sw = [Diagnostics.Stopwatch]::StartNew(); $null = Get-RealNetworkInterfaceInfo
Assert "Inläsning under 500 ms ($($Sw.ElapsedMilliseconds) ms)" { $Sw.ElapsedMilliseconds -lt 500 }

Write-Output "`n[Trasig config-fil (barnprocess)]"
$Bad = Join-Path $TestDir "Bad.json"; Set-Content $Bad -Value "{ inte json"
$Exe = (Get-Process -Id $PID).Path
$Child = "& { . '$PSScriptRoot\Load-Functions.ps1' -ScriptFile '$ScriptFile' -TestConfigFile '$Bad'; Set-Inputs @(''); Load-ConfigData 6>`$null; 'EFTER' }"
$Out = & $Exe -NoProfile -Command $Child
Assert "Trasig fil avslutar med kod 1" { $LASTEXITCODE -eq 1 -and ($Out -notcontains "EFTER") }

Remove-Item $TestDir -Recurse -Force
Write-Output "`nResultat: $Script:Pass godkända, $Script:Fail misslyckade"
if ($Script:Fail) { exit 1 }
