# Tests PS-IPConfig.ps1 without changing any real network settings (all Net cmdlets and Read-Host are mocked).
# The tests use the English texts (the default language); the Swedish texts are checked in the [Language] section.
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

Write-Output "`n[Validation]"
Assert "Valid IP" { Test-IPv4Address "192.168.1.10" }
Assert "Invalid IP 256" { -not (Test-IPv4Address "192.168.1.256") }
Assert "Invalid IP too short" { -not (Test-IPv4Address "10.1") }
Assert "Invalid IP text" { -not (Test-IPv4Address "abc") }
Assert "Mask /24" { (Convert-MaskToPrefix "255.255.255.0") -eq 24 }
Assert "Mask /32" { (Convert-MaskToPrefix "255.255.255.255") -eq 32 }
Assert "Mask /17" { (Convert-MaskToPrefix "255.255.128.0") -eq 17 }
Assert "Non-contiguous mask" { $null -eq (Convert-MaskToPrefix "255.0.255.0") }
Assert "Same subnet" { Test-SameSubnet "10.0.0.5" "10.0.0.1" "255.255.255.0" }
Assert "Different subnet" { -not (Test-SameSubnet "10.0.0.5" "10.0.1.1" "255.255.255.0") }
Assert "Remove-ArrayItemAt" { (@(Remove-ArrayItemAt @("a","b","c") 1) -join "") -eq "ac" }
Assert "Remove-ArrayItemAt last item" { @(Remove-ArrayItemAt @("a") 0).Count -eq 0 }

Write-Output "`n[Input]"
$Objs = @([PSCustomObject]@{ A = "one" }, [PSCustomObject]@{ A = "två" })
Assert "Choice after invalid input" { (Run @("x", "5", " 2 ") { Read-UserChoice $Objs -DisplayProperties @("A") }).A -eq "två" }
Assert "Q cancels (lower case)" { (Run @("q") { Read-UserChoice $Objs -DisplayProperties @("A") }) -eq "Q" }
Assert "0 = Done with ShowDone" { (Run @("0") { Read-UserChoice $Objs -DisplayProperties @("A") -ShowDone $true }) -eq "D" }
Assert "0 invalid without ShowDone" { (Run @("0", "1") { Read-UserChoice $Objs -DisplayProperties @("A") }).A -eq "one" }
Assert "Default value on whitespace" { (Run @("   ") { Read-RequiredInput "x" -DefaultValue "def" }) -eq "def" }
Assert "Read-YesNo y" { Run @("x", " y ") { Read-YesNo "?" } }
Assert "Read-YesNo: J does not count as yes" { -not (Run @("j", "n") { Read-YesNo "?" }) }
Assert "DNS list" { (Run @("1.1.1.1,8.8.8.8") { Read-IPv4Input "dns" -DefaultValue "8.8.8.8" -AllowList }) -eq "1.1.1.1, 8.8.8.8" }
Assert "DNS list with error" { (Run @("1.1.1.1, no", "9.9.9.9") { Read-IPv4Input "dns" -AllowList }) -eq "9.9.9.9" }
Assert "Invalid mask is rejected" { (Run @("255.0.255.0", "") { Read-IPv4Input "m" -DefaultValue "255.255.255.0" -IsMask }) -eq "255.255.255.0" }

Write-Output "`n[Wizard / config file]"
New-NetMock "Ethernet" -Dhcp "Enabled" -IP "10.0.0.50"
New-NetMock "Wi-Fi" -Dhcp "Enabled" -IP "192.168.48.20"
# Ethernet (alias Kontor), Done, Yes to the example, Enter after the summary
Run @("1", "Kontor", "0", "Y", "") { Import-ConfigData } | Out-Null
Assert "Wizard created the file" { Test-Path $TestConfig }
Assert "Wizard waits for Enter at the end" { $Global:LastPrompt.Contains($UIText.PressEnter) }
Assert "Wizard: 1 adapter with alias" { @($Global:ConfigData.NetworkAdapters).Count -eq 1 -and $Global:ConfigData.NetworkAdapters[0].Alias -eq "Kontor" }
Assert "Wizard: 2 favorites" { @($Global:ConfigData.FavoriteConfigurations).Count -eq 2 }
$Global:ConfigData = $null
Import-ConfigData
Assert "Loading after wizard: adapters is an array" { @($Global:ConfigData.NetworkAdapters).Count -eq 1 }
Assert "Done without a chosen adapter requires one" { Run @("0", "2", "", "0", "N") { $c = Get-DefaultConfig; @($c.NetworkAdapters).Count -eq 1 -and $c.NetworkAdapters[0].Name -eq "Wi-Fi" } }
# A adds all adapters with the name as alias, then the wizard continues by itself (none left to choose)
Assert "Wizard: A adds all adapters with the name as alias" { Run @("A", "N") { $c = Get-DefaultConfig; (@($c.NetworkAdapters | ForEach-Object { "$($_.Name)=$($_.Alias)" }) -join ",") -eq "Ethernet=Ethernet,Wi-Fi=Wi-Fi" } }
Assert "Wizard: A after one chosen adapter adds the rest" { Run @("1", "Kontor", "A", "N") { $c = Get-DefaultConfig; (@($c.NetworkAdapters | ForEach-Object { "$($_.Name)=$($_.Alias)" }) -join ",") -eq "Ethernet=Kontor,Wi-Fi=Wi-Fi" } }
New-NetMock "USB" -Dhcp "Enabled"
Run @("A") { Add-Adapter }
Assert "Add adapter: A adds the ones not already added" { (@($Global:ConfigData.NetworkAdapters | ForEach-Object { "$($_.Name)=$($_.Alias)" }) -join ",") -eq "Ethernet=Kontor,USB=USB,Wi-Fi=Wi-Fi" }
Run @("1", "Ny") { $Global:ConfigData.NetworkAdapters = @($Global:ConfigData.NetworkAdapters[0]); Add-Adapter }
Assert "Add adapter: one adapter still asks for an alias" { (@($Global:ConfigData.NetworkAdapters).Alias -join ",") -eq "Kontor,Ny" }
$Global:Net.Remove("USB")

# Older config: single object instead of array, no History
Set-Content $TestConfig -Encoding UTF8 -Value '{ "NetworkAdapters": { "Name": "Ethernet", "Alias": "Kabel" }, "FavoriteConfigurations": { "Name": "Standard DHCP", "Type": "DHCP" } }'
Import-ConfigData
Assert "Older config gets History" { $Global:ConfigData.PSObject.Properties.Name -contains "History" }
Assert "Single adapter object works" { @($Global:ConfigData.NetworkAdapters | Where-Object { $_ }).Count -eq 1 }

Write-Output "`n[Favorites]"
# Static, invalid IP, valid, default mask, gateway in wrong subnet, gateway OK, two DNS, duplicate name, new name with non-ASCII characters, no group
Run @("2", "999.1.1.1", "10.0.0.5", "", "192.168.1.1", "10.0.0.5", "10.0.0.1", "1.1.1.1, 8.8.8.8", "", "Standard DHCP", "Kontor Övre", "1") { Add-Favorite }
$Fav = @($Global:ConfigData.FavoriteConfigurations)[-1]
Assert "Favorite saved" { $Fav.Name -eq "Kontor Övre" -and $Fav.IPAddress -eq "10.0.0.5" -and $Fav.Gateway -eq "10.0.0.1" -and $Fav.DNSServer -eq "1.1.1.1, 8.8.8.8" }
$Global:ConfigData = $null; Import-ConfigData
Assert "Non-ASCII characters survive save/load" { @($Global:ConfigData.FavoriteConfigurations).Name -contains "Kontor Övre" }
Run @("2", "172.16.0.9", "255.255.0.0", "", "", "", "Utan GW", "1") { Add-Favorite }
Assert "Favorite without gateway" { $f = @($Global:ConfigData.FavoriteConfigurations)[-1]; $f.Gateway -eq "" -and $f.SubnetMask -eq "255.255.0.0" -and $f.DNSServer -eq "8.8.8.8" }
Run @("1", "", "Bara DHCP", "1") { Add-Favorite }
Assert "DHCP favorite" { @($Global:ConfigData.FavoriteConfigurations)[-1].Type -eq "DHCP" }
# Favorites now: Standard DHCP, Kontor Övre, Utan GW, Bara DHCP
Run @("4", "N") { Remove-Favorite }
Assert "Remove is cancelled on N" { @($Global:ConfigData.FavoriteConfigurations).Count -eq 4 }
Run @("4", "Y") { Remove-Favorite }
Assert "Remove on Y" { @($Global:ConfigData.FavoriteConfigurations).Count -eq 3 }

Write-Output "`n[Apply static IP]"
# Ethernet uses DHCP with an address in ActiveStore, but has a leftover gateway in PersistentStore (real scenario)
New-NetMock "Ethernet" -Dhcp "Enabled" -IP "10.0.0.50"
[void]$Global:Net["Ethernet"].Routes.Add(@{ NextHop = "192.168.1.1"; Store = "PersistentStore" })
$Global:Calls.Clear()
Run @("1", "2", "N", "q") { Start-MainMenu }
$E = $Global:Net["Ethernet"]
Assert "DHCP disabled" { $E.Dhcp -eq "Disabled" }
Assert "Leftover persistent gateway removed" { $Global:Calls -contains "Remove-NetRoute Ethernet 192.168.1.1 PersistentStore" }
Assert "New IP set /24 with gateway" { $Global:Calls -contains "New-NetIPAddress Ethernet 10.0.0.5/24 GW=10.0.0.1" }
Assert "Old DHCP address gone" { -not (@($E.Addresses) | Where-Object { $_.IP -eq "10.0.0.50" }) }
Assert "Two DNS servers set" { ($E.Dns -join "|") -eq "1.1.1.1|8.8.8.8" }
Assert "History has 1 entry" { @($Global:ConfigData.History).Count -eq 1 }

# Apply the same again: the gateway now exists in both stores and must be cleared
$Global:Calls.Clear()
Run @("1", "2", "N", "q") { Start-MainMenu }
Assert "Repeated static succeeds" { $Global:Calls -contains "New-NetIPAddress Ethernet 10.0.0.5/24 GW=10.0.0.1" }
Assert "No duplicate in the history" { @($Global:ConfigData.History).Count -eq 1 }
Assert "History entry that is a favorite shows the favorite's name" { $h = @(Get-HistoryDisplayList @($Global:ConfigData.History) @($Global:ConfigData.FavoriteConfigurations)); $h.Count -eq 1 -and $h[0].Favorite -eq "Kontor Övre" -and $h[0].LastUsed }

Write-Output "`n[IP status and active configuration]"
$Info = (Get-NetworkInterfaceInfo)["Ethernet"]
$Favs = @($Global:ConfigData.FavoriteConfigurations)
Assert "Static favorite with the same IP is active" { Test-ConfigActive $Favs[1] $Info }
Assert "DHCP favorite is not active on a static adapter" { -not (Test-ConfigActive $Favs[0] $Info) }
Assert "Other static IP is not active" { -not (Test-ConfigActive $Favs[2] $Info) }
Assert "Missing adapter is never active" { -not (Test-ConfigActive $Favs[1] $null) }
$StatusText = (Write-IPStatus -HighlightAdapter "Ethernet" 6>&1 | Out-String)
Assert "Heading above status row with IP/prefix, type and gateway" { $StatusText -match "--- CURRENT IP ---\s+Kabel\s+10\.0\.0\.5/24\s+Static\s+GW 10\.0\.0\.1" }
$StatusText = (Write-IPStatus -HighlightAdapter "Ethernet" -OnlyHighlighted 6>&1 | Out-String)
Assert "OnlyHighlighted shows heading and one adapter" { @($StatusText -split "\r?\n" | Where-Object { $_.Trim() }).Count -eq 2 }
Assert "Favorite row shows prefix and DNS" { $d = @(Get-FavoriteDisplayList $Favs)[1]; $d.Address -eq "10.0.0.5/24" -and $d.DNS -eq "1.1.1.1, 8.8.8.8" }
Assert "Format-DHCPText" { (Format-DHCPText $true) -eq "DHCP" -and (Format-DHCPText $false) -eq "Static" -and (Format-DHCPText $null) -eq "-" }
Assert "Get-ColumnLabel" { (Get-ColumnLabel "Address") -eq "IP address" -and (Get-ColumnLabel "DNS") -eq "DNS" }

Write-Output "`n[Row colors and status above the title]"
$Choices = @([PSCustomObject]@{ A = "one"; RowColor = "" }, [PSCustomObject]@{ A = "two"; RowColor = "Green" }, [PSCustomObject]@{ A = "three"; RowColor = "Red" })
Set-Inputs @("1")
$Records = @(Read-UserChoice $Choices -DisplayProperties @("A") -ColorProperty "RowColor" 6>&1 | Where-Object { $_ -is [System.Management.Automation.InformationRecord] })
Assert "Active row is written in green" { @($Records | Where-Object { "$($_.MessageData)" -match "two" })[0].MessageData.ForegroundColor -eq "Green" }
Assert "Conflict row is written in red" { @($Records | Where-Object { "$($_.MessageData)" -match "three" })[0].MessageData.ForegroundColor -eq "Red" }
Assert "Other rows have the default color" { $c = @($Records | Where-Object { "$($_.MessageData)" -match "one" })[0].MessageData.ForegroundColor; $c -ne "Green" -and $c -ne "Red" }
$Lines = @(Write-Title "Test title" 6>&1 | ForEach-Object { "$($_.MessageData)" })
$StatusLine = [array]::FindIndex([string[]]$Lines, [Predicate[string]]{ $args[0] -match "CURRENT IP" })
$TitleLine = [array]::FindIndex([string[]]$Lines, [Predicate[string]]{ $args[0] -match "TEST TITLE" })
Assert "Current IP is shown above the title" { $StatusLine -ge 0 -and $StatusLine -lt $TitleLine }

Write-Output "`n[Manual IP]"
$Global:Calls.Clear()
# Adapter 1, N, IP, default mask, gateway in wrong subnet, correct gateway, default DNS, no test ping, quit (no favorite question, no Enter after applying)
Run @("1", "n", "10.0.0.99", "", "10.0.9.1", "10.0.0.1", "", "N", "q") { Start-MainMenu }
Assert "Manual IP set" { $Global:Calls -contains "New-NetIPAddress Ethernet 10.0.0.99/24 GW=10.0.0.1" }
Assert "Manual IP saved in the history" { $Global:ConfigData.History[0].IPAddress -eq "10.0.0.99" }
Assert "Manual IP does not become a favorite" { @($Global:ConfigData.FavoriteConfigurations).Count -eq 3 }
$Global:Calls.Clear()
Run @("1", "n", "q", "q") { Start-MainMenu }
Assert "Q at IP address cancels without changes" { -not ($Global:Calls | Where-Object { $_ -like "New-*" -or $_ -like "Set-*" }) }
Run @("2", "q") { Add-Favorite }
Assert "Q cancels new static favorite" { @($Global:ConfigData.FavoriteConfigurations).Count -eq 3 }

Write-Output "`n[-NoClear]"
$Global:Calls.Clear(); $NoClear = $true
Write-Title "Test" 6>$null
Assert "-NoClear: the screen is not cleared" { $Global:Calls -notcontains "Clear-Host" }
$NoClear = $false
Write-Title "Test" 6>$null
Assert "Without -NoClear the screen is cleared" { $Global:Calls -contains "Clear-Host" }

Write-Output "`n[History]"
$Global:ConfigData.History = @([PSCustomObject]@{ Type = "Static"; IPAddress = "10.0.0.77"; SubnetMask = "255.255.255.0"; Gateway = "10.0.0.1"; DNSServer = "9.9.9.9"; Adapter = "Ethernet"; Timestamp = "2026-01-01 10:00" }) + @($Global:ConfigData.History)
# The menu: 3 favorites + 1 history entry (the other one is already a favorite) => choice 4
# Adapter 1, H, first entry (10.0.0.77), no test ping, save as favorite, do not edit, taken name, new name, no group, quit
Run @("1", "h", "1", "N", "Y", "N", "", "Kontor Övre", "Från historik", "1", "q") { Start-MainMenu }
Assert "IP from history set" { $Global:Calls -contains "New-NetIPAddress Ethernet 10.0.0.77/24 GW=10.0.0.1" }
Assert "History saved as favorite" { $f = @($Global:ConfigData.FavoriteConfigurations)[-1]; $f.Name -eq "Från historik" -and $f.IPAddress -eq "10.0.0.77" }
$Global:Calls.Clear()
Run @("1", "h", "q", "q", "q") { Start-MainMenu }
Assert "Q in the history goes back to the favorite list" { -not ($Global:Calls | Where-Object { $_ -like "New-*" }) }
# The history is now: 10.0.0.77 (favorite), 10.0.0.99 (manual), 10.0.0.5 (favorite Kontor Övre). No favorite question for favorites
Run @("1", "h", "3", "N", "q") { Start-MainMenu }
Assert "History entry that already is a favorite: no favorite question" { $Global:Calls -contains "New-NetIPAddress Ethernet 10.0.0.5/24 GW=10.0.0.1" }
Assert "Applied history entry moves first" { $Global:ConfigData.History[0].IPAddress -eq "10.0.0.5" }
Assert "History max 5" {
    for ($i = 1; $i -le 7; $i++) { Add-HistoryEntry ([PSCustomObject]@{ Type = "Static"; IPAddress = "10.9.0.$i"; SubnetMask = "255.255.255.0"; Gateway = ""; DNSServer = "" }) 6>$null }
    @($Global:ConfigData.History).Count -eq 5 -and $Global:ConfigData.History[0].IPAddress -eq "10.9.0.7"
}
# The history is now 10.9.0.7, .6, .5, .4, .3 (most recent first)
Run @("2", "q") { Remove-HistoryEntry }
Assert "Remove a single entry from the list" { $h = @($Global:ConfigData.History); $h.Count -eq 4 -and $h.IPAddress -notcontains "10.9.0.6" }
Run @("1", "N", "", "Från listan", "1") { Add-FavoriteFromHistory }
Assert "Save favorite from the history" { $f = @($Global:ConfigData.FavoriteConfigurations)[-1]; $f.Name -eq "Från listan" -and $f.IPAddress -eq "10.9.0.7" -and $f.Type -eq "Static" }
Run @("1") { Add-FavoriteFromHistory }
Assert "Entry that already is a favorite is not saved again" { @($Global:ConfigData.FavoriteConfigurations | Where-Object { $_.IPAddress -eq "10.9.0.7" }).Count -eq 1 }
Run @("a", "N", "q") { Remove-HistoryEntry }
Assert "A + No removes nothing" { @($Global:ConfigData.History).Count -eq 4 }
Run @("a", "Y") { Remove-HistoryEntry }
Assert "A + Yes removes the whole history" { @($Global:ConfigData.History).Count -eq 0 }
Run @() { Remove-HistoryEntry }
Run @() { Add-FavoriteFromHistory }
Assert "Empty history: message without a question" { $true }
# Edit before saving: IP kept (Enter), new mask, gateway and DNS removed with "-"
Add-HistoryEntry ([PSCustomObject]@{ Type = "Static"; IPAddress = "10.9.0.80"; SubnetMask = "255.255.255.0"; Gateway = "10.9.0.1"; DNSServer = "1.1.1.1"; Timestamp = "2026-12-02 10:00" }) 6>$null
$FavCount = @($Global:ConfigData.FavoriteConfigurations).Count
Run @("1", "Y", "", "255.255.0.0", "-", "-", "", "Redigerad", "1") { Add-FavoriteFromHistory }
Assert "Edited favorite saved with changed values" { $f = @($Global:ConfigData.FavoriteConfigurations)[-1]; $f.Name -eq "Redigerad" -and $f.IPAddress -eq "10.9.0.80" -and $f.SubnetMask -eq "255.255.0.0" -and $f.Gateway -eq "" -and $f.DNSServer -eq "" }
Assert "The history entry is unchanged" { $h = $Global:ConfigData.History[0]; $h.SubnetMask -eq "255.255.255.0" -and $h.Gateway -eq "10.9.0.1" }
Run @("1", "Y", "10.9.0.81", "", "", "8.8.8.8, 9.9.9.9", "", "Redigerad 2", "1") { Add-FavoriteFromHistory }
Assert "New IP, gateway and mask kept with Enter, new DNS" { $f = @($Global:ConfigData.FavoriteConfigurations)[-1]; $f.IPAddress -eq "10.9.0.81" -and $f.SubnetMask -eq "255.255.255.0" -and $f.Gateway -eq "10.9.0.1" -and $f.DNSServer -eq "8.8.8.8, 9.9.9.9" }
Run @("1", "Y", "q") { Add-FavoriteFromHistory }
Assert "Q while editing: no favorite saved" { @($Global:ConfigData.FavoriteConfigurations).Count -eq $FavCount + 2 }
# Restore favorites and history so the following tests are not affected
$Global:ConfigData.FavoriteConfigurations = @(@($Global:ConfigData.FavoriteConfigurations)[0..($FavCount - 1)])
$Global:ConfigData.History = @()

Write-Output "`n[Apply DHCP]"
$Global:Calls.Clear()
Run @("1", "1", "N", "q") { Start-MainMenu }
Assert "DHCP enabled" { $Global:Net["Ethernet"].Dhcp -eq "Enabled" }
Assert "Static address and gateway cleared" { $Global:Net["Ethernet"].Addresses.Count -eq 0 -and $Global:Net["Ethernet"].Routes.Count -eq 0 }
Assert "DNS reset" { $Global:Calls -contains "DNS Ethernet reset" }
$Global:Calls.Clear()
Run @("1", "1", "N", "q") { Start-MainMenu }
Assert "DHCP on a DHCP adapter clears nothing" { -not ($Global:Calls | Where-Object { $_ -like "Remove-*" }) }
# On error the script waits for Enter ("" before q), otherwise not
Run @("1", "1", "", "q") { function Set-DHCP { throw "Test error" }; Start-MainMenu }
Assert "Error while applying waits for Enter" { $true }

Write-Output "`n[Start page and the M menu]"
$Global:Calls.Clear()
Run @("x", "m", "q", "Q") { Start-MainMenu }
Assert "M (lower case) opens the manage menu and Q goes back" { $true }
Run @("M", "1", "1", "Trådlöst", "q", "q") { Start-MainMenu }
Assert "Add adapter via M" { @($Global:ConfigData.NetworkAdapters).Alias -contains "Trådlöst" }
Run @("m", "1", "q", "q") { Start-MainMenu }
Assert "All adapters already added is handled" { $true }
Run @("m", "2", "1", "q", "q") { Start-MainMenu }
Assert "Remove adapter via M" { $a = @($Global:ConfigData.NetworkAdapters); $a.Count -eq 1 -and $a[0].Name -eq "Wi-Fi" }
Run @("m", "3", "1", "", "Labb DHCP", "1", "q", "q") { Start-MainMenu }
Assert "Add favorite via M" { @($Global:ConfigData.FavoriteConfigurations).Name -contains "Labb DHCP" }
Run @("m", "5", "6", "Y", "q", "q") { Start-MainMenu }
Assert "Remove favorite via M" { @($Global:ConfigData.FavoriteConfigurations).Name -notcontains "Labb DHCP" }
Add-HistoryEntry ([PSCustomObject]@{ Type = "Static"; IPAddress = "10.8.0.1"; SubnetMask = "255.255.255.0"; Gateway = ""; DNSServer = "" }) 6>$null
Run @("m", "6", "a", "Y", "q", "q") { Start-MainMenu }
Assert "Remove the whole history via M" { @($Global:ConfigData.History).Count -eq 0 }
Assert "No adapters makes choice 0 invalid, only M/Q" { (Run @("1", "m") { Read-UserChoice @() -ExtraOptions ([ordered]@{ M = "Manage" }) }) -eq "M" }
# Configured adapter missing on the system: it is in the list, choosing it gives a message and the start page again
$Global:Net.Remove("Wi-Fi")
$Global:Calls.Clear()
Run @("1", "q") { Start-MainMenu }
Assert "Missing adapter: message, back to the start page" { @($Global:Calls | Where-Object { $_ -eq "Clear-Host" }).Count -eq 2 }
# No favorites: message and back to the start page
New-NetMock "Wi-Fi"
$SavedFavs = $Global:ConfigData.FavoriteConfigurations
$Global:ConfigData.FavoriteConfigurations = @()
Run @("1", "h", "q", "q") { Start-MainMenu }
Assert "H is not available when the history is empty" { -not ($Global:Calls | Where-Object { $_ -like "Set-*" -or $_ -like "New-*" }) }
Run @("1", "q", "q") { Start-MainMenu }
Assert "No favorites: empty list, Q goes back" { -not ($Global:Calls | Where-Object { $_ -like "Set-*" -or $_ -like "New-*" }) }
Run @("1", "n", "172.20.0.5", "", "", "", "N", "q") { Start-MainMenu }
Assert "Manual IP without favorites: set and in the history" { @($Global:ConfigData.FavoriteConfigurations).Count -eq 0 -and $Global:ConfigData.History[0].IPAddress -eq "172.20.0.5" -and $Global:Calls -contains "New-NetIPAddress Wi-Fi 172.20.0.5/24 GW=" }
$Global:ConfigData.FavoriteConfigurations = $SavedFavs
$Global:ConfigData.NetworkAdapters = @()
Run @("q") { Start-MainMenu }
Assert "No adapters at all: the start page is still shown" { $true }

Write-Output "`n[Reading IP via .NET from the real adapters (read-only)]"
$Real = Get-RealNetworkInterfaceInfo
Assert "Returns a hashtable with adapters" { $Real -is [hashtable] -and $Real.Count -gt 0 }
Assert "Every adapter has IPAddress, Gateway and DHCP" { @($Real.Values | Where-Object { -not $_.IPAddress -or -not $_.Gateway -or ($null -ne $_.DHCP -and $_.DHCP -isnot [bool]) }).Count -eq 0 }
# Compare with the real cmdlets (child process, since they are mocked here)
$Exe = (Get-Process -Id $PID).Path
$CimText = & $Exe -NoProfile -Command {
    foreach ($a in Get-NetAdapter | Where-Object { $_.Status -notin "Not Present", "Disabled" }) {
        $ip = @(Get-NetIPAddress -AddressFamily IPv4 -InterfaceAlias $a.Name -ErrorAction SilentlyContinue)
        $if = Get-NetIPInterface -AddressFamily IPv4 -InterfaceAlias $a.Name -ErrorAction SilentlyContinue
        $gw = @(Get-NetRoute -AddressFamily IPv4 -InterfaceAlias $a.Name -DestinationPrefix "0.0.0.0/0" -ErrorAction SilentlyContinue)
        $d = if (-not $if) { "-" } elseif ("$($if.Dhcp)" -eq "Enabled") { "DHCP" } else { "Static" }
        "$($a.Name)|$(if ($ip.Count) { $ip[0].IPAddress } else { '-' })|$d|$(if ($ip.Count) { $ip[0].PrefixLength } else { '' })|$(if ($gw.Count) { $gw[0].NextHop } else { '-' })"
    }
}
# With several IPv4 addresses (e.g. a half-applied static IP next to 169.254.x.x) the order can differ between
# .NET and the cmdlets: then it is enough that the address is among the adapter's addresses
$Diff = @($CimText | Where-Object { $p = $_ -split '\|'; $r = $Real[$p[0]]; $Several = @($r.Addresses).Count -gt 1
    -not $r -or ($(if ($Several) { @($r.Addresses) -notcontains $p[1] } else { $r.IPAddress -ne $p[1] -or "$($r.PrefixLength)" -ne $p[3] })) -or (Format-DHCPText $r.DHCP) -ne $p[2] -or $r.Gateway -ne $p[4] })
Assert "Same IP, prefix, gateway and DHCP as the cmdlets ($(@($CimText).Count) adapters)" { @($CimText).Count -gt 0 -and $Diff.Count -eq 0 }
if ($Diff.Count) { $Diff | ForEach-Object { $r = $Real[($_ -split '\|')[0]]; Write-Output "        differs: CIM $_ / .NET: $($r.IPAddress)|$(Format-DHCPText $r.DHCP)|$($r.PrefixLength)|$($r.Gateway)" } }
$Sw = [Diagnostics.Stopwatch]::StartNew(); $null = Get-RealNetworkInterfaceInfo
Assert "Reading takes less than 500 ms ($($Sw.ElapsedMilliseconds) ms)" { $Sw.ElapsedMilliseconds -lt 500 }

Write-Output "`n[IP conflict with another adapter]"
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
Assert "Conflict found on another adapter" { (Get-IPConflictAdapter "10.1.1.20" $Info "Ethernet") -eq "Wi-Fi" }
Assert "The adapter's own address is no conflict" { $null -eq (Get-IPConflictAdapter "10.1.1.20" $Info "Wi-Fi") }
Assert "Free address gives no conflict" { $null -eq (Get-IPConflictAdapter "10.1.1.30" $Info "Ethernet") }
Assert "Red for IP on another adapter" { (Get-ConfigRowColor $Favs[1] $Info "Ethernet") -eq "Red" }
Assert "Green for the adapter's current (DHCP)" { (Get-ConfigRowColor $Favs[0] $Info "Ethernet") -eq "Green" }
Assert "Green for the adapter's own static" { (Get-ConfigRowColor $Favs[1] $Info "Wi-Fi") -eq "Green" }
Assert "No color for a free address" { (Get-ConfigRowColor $Favs[2] $Info "Ethernet") -eq "" }
Assert "Alias shown for the adapter in the warning" { (Get-AdapterDisplayName "Wi-Fi") -eq "Trådlöst (Wi-Fi)" }
$Global:Calls.Clear()
# Kabel, favorite Krock, warning: No -> back to the favorite list, Q, Q
Run @("1", "2", "N", "q", "q") { Start-MainMenu }
Assert "No on conflict: nothing changes" { -not ($Global:Calls | Where-Object { $_ -like "New-*" -or $_ -like "Set-*" }) }
Run @("1", "n", "10.1.1.20", "", "", "", "N", "q", "q") { Start-MainMenu }
Assert "Conflict is also checked for manual IP" { -not ($Global:Calls | Where-Object { $_ -like "New-*" -or $_ -like "Set-*" }) }
Run @("1", "2", "Y", "N", "q") { Start-MainMenu }
Assert "Yes on conflict: applied anyway" { $Global:Calls -contains "New-NetIPAddress Ethernet 10.1.1.20/24 GW=" }
$Global:Calls.Clear()
Run @("1", "3", "N", "q") { Start-MainMenu }
Assert "Free address: no warning" { $Global:Calls -contains "New-NetIPAddress Ethernet 10.1.1.30/24 GW=" }
$Kabel = @($Global:ConfigData.NetworkAdapters | Where-Object { $_.Name -eq "Ethernet" })[0]
$Global:Calls.Clear()
Assert "Select-AdapterConfig: Q gives null" { $null -eq (Run @("q") { Select-AdapterConfig $Kabel }) }
Assert "Select-AdapterConfig: favorite chosen without changing anything" {
    $s = Run @("1") { Select-AdapterConfig $Kabel }
    $s.Config.Type -eq "DHCP" -and $s.Name -eq $Favs[0].Name -and -not $s.OfferSave -and -not ($Global:Calls | Where-Object { $_ -like "New-*" -or $_ -like "Set-*" })
}
Assert "Confirm-NoIPConflict: DHCP asks nothing" { Run @() { Confirm-NoIPConflict $Favs[0] $Kabel } }

Write-Output "`n[Favorite groups]"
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
Assert "Top level: favorites without a group first, then the groups" { ($Top.Name -join "|") -eq "DHCP|Ledig|Kontor Stockholm >|Kontor Göteborg >" }
Assert "Group names compared without case and spaces, count in singular/plural" { $Top[2].Address -eq "2 favorites" -and $Top[3].Address -eq "1 favorite" }
Assert "Group with the adapter's current setting is green" { $Top[2].RowColor -eq "Green" -and $Top[3].RowColor -eq "" }
$Sub = @(Get-FavoriteMenuList $Favs -Group "Kontor Stockholm" -InterfaceInfo $Info -AdapterName "Ethernet")
Assert "The submenu shows the group's favorites" { ($Sub.Name -join "|") -eq "Sthlm 1|Sthlm 2" -and $Sub[1].RowColor -eq "Green" }
Assert "Index points to the right favorite" { $Favs[$Sub[1].Index].Name -eq "Sthlm 2" }
$Global:Calls.Clear()
# Kabel, group Göteborg (row 4), favorite 1, quit
Run @("1", "4", "1", "N", "q") { Start-MainMenu }
Assert "Favorite in a group is applied" { $Global:Calls -contains "New-NetIPAddress Ethernet 10.3.0.10/24 GW=" }
$Global:Calls.Clear()
# Group Stockholm, Q back to the top level, Q to the start page, Q quit
Run @("1", "3", "q", "q", "q") { Start-MainMenu }
Assert "Q in a group goes back to the top level" { -not ($Global:Calls | Where-Object { $_ -like "New-*" -or $_ -like "Set-*" }) }
# N in a group: manual IP. Q at the IP address goes back to the start page
Run @("1", "3", "n", "q", "q") { Start-MainMenu }
Assert "N in a group, Q at the IP address: nothing changes" { -not ($Global:Calls | Where-Object { $_ -like "New-*" -or $_ -like "Set-*" }) }
# IP, default mask, no gateway, default DNS, no test ping, quit
Run @("1", "3", "n", "10.2.0.50", "", "", "", "N", "q") { Start-MainMenu }
Assert "N in a group: manual IP is set" { $Global:Calls -contains "New-NetIPAddress Ethernet 10.2.0.50/24 GW=" }
$Global:Calls.Clear()
Save-ConfigData
$Global:ConfigData = $null; Import-ConfigData
Assert "Group is saved to and read from Config.json" { @($Global:ConfigData.FavoriteConfigurations)[2].Group -eq "Kontor Göteborg" }
# Delete: flat list in config order, row 4 = Sthlm 2
Run @("4", "Y") { Remove-Favorite }
Assert "Remove favorite in a group" { @($Global:ConfigData.FavoriteConfigurations).Name -notcontains "Sthlm 2" -and @($Global:ConfigData.FavoriteConfigurations).Count -eq 4 }
Assert "Favorite without a group is saved without a Group field" { @($Global:ConfigData.FavoriteConfigurations)[0].PSObject.Properties.Name -notcontains "Group" }
# The group list: 1 No group, 2 Kontor Stockholm, 3 Kontor Göteborg
Run @("1", "", "Gbg DHCP", "3") { Add-Favorite }
$f = @($Global:ConfigData.FavoriteConfigurations)[-1]
Assert "New favorite in an existing group" { $f.Name -eq "Gbg DHCP" -and $f.Group -eq "Kontor Göteborg" -and $f.Type -eq "DHCP" }
Assert "Group is saved right after Name" { ($f.PSObject.Properties.Name -join ",") -eq "Name,Group,Type" }
$Global:Calls.Clear()
Assert "The confirmation is shown with a pause, saving is silent" { $Out = (Run @("1", "", "Quiet test", "1") { Add-Favorite 6>&1 } | Out-String); $Out -match "Quiet test.*was added" -and $Out -notmatch "saved to" }
Run @("2", "10.4.0.10", "", "", "", "", "Malmö 1", "n", "Kontor Malmö") { Add-Favorite }
Assert "New favorite in a new group" { $f = @($Global:ConfigData.FavoriteConfigurations)[-1]; $f.Group -eq "Kontor Malmö" -and $f.IPAddress -eq "10.4.0.10" }
Run @("1", "", "Sthlm DHCP", "n", "kontor stockholm") { Add-Favorite }
Assert "New group with an existing name uses the existing spelling" { @($Global:ConfigData.FavoriteConfigurations)[-1].Group -eq "Kontor Stockholm" }
$Count = @($Global:ConfigData.FavoriteConfigurations).Count
Run @("1", "", "Cancel group", "q") { Add-Favorite }
Assert "Q at group cancels the new favorite" { @($Global:ConfigData.FavoriteConfigurations).Count -eq $Count }
Run @("1", "", "Enter group", "<Enter>") { Add-Favorite }
Assert "Enter at group = No group" { $f = @($Global:ConfigData.FavoriteConfigurations)[-1]; $f.Name -eq "Enter group" -and $f.PSObject.Properties.Name -notcontains "Group" }
Assert "The group prompt shows the default value" { $Global:LastPrompt -like "*(Default: '1')" }
Assert "No ping address: no PingAddress field" { @($Global:ConfigData.FavoriteConfigurations)[-1].PSObject.Properties.Name -notcontains "PingAddress" }
# Static with a ping address (an invalid one first), no group
Run @("2", "10.4.0.20", "", "", "", "abc", "10.4.0.99", "Med pingadress", "<Enter>") { Add-Favorite }
Assert "Ping address is saved last in the favorite" { $f = @($Global:ConfigData.FavoriteConfigurations)[-1]; $f.PingAddress -eq "10.4.0.99" -and ($f.PSObject.Properties.Name -join ",") -eq "Name,Type,IPAddress,SubnetMask,Gateway,DNSServer,PingAddress" }
Run @("1", "10.4.0.98", "DHCP med ping", "<Enter>") { Add-Favorite }
Assert "DHCP favorite can have a ping address" { $f = @($Global:ConfigData.FavoriteConfigurations)[-1]; ($f.PSObject.Properties.Name -join ",") -eq "Name,Type,PingAddress" -and $f.PingAddress -eq "10.4.0.98" }
$Global:ConfigData.History = @([PSCustomObject]@{ Type = "Static"; IPAddress = "10.3.0.77"; SubnetMask = "255.255.255.0"; Gateway = ""; DNSServer = ""; Timestamp = "2026-12-02 10:00" })
# The group list: 1 No group, 2 Kontor Stockholm, 3 Kontor Göteborg, 4 Kontor Malmö
Run @("1", "N", "", "Gbg historik", "3") { Add-FavoriteFromHistory }
Assert "Favorite from history in a group" { $f = @($Global:ConfigData.FavoriteConfigurations)[-1]; $f.Name -eq "Gbg historik" -and $f.Group -eq "Kontor Göteborg" -and $f.IPAddress -eq "10.3.0.77" }
$Global:ConfigData.History = @()

Write-Output "`n[Refresh and favorite name in the status]"
$Global:Net = @{}
New-NetMock "Ethernet" -Dhcp "Disabled" -IP "10.5.0.10" -Prefix 24
$Global:ConfigData.NetworkAdapters = @([PSCustomObject]@{ Name = "Ethernet"; Alias = "Kabel" })
$Global:ConfigData.FavoriteConfigurations = @(
    [PSCustomObject]@{ Name = "Kontor"; Type = "Static"; IPAddress = "10.5.0.10"; SubnetMask = "255.255.255.0"; Gateway = ""; DNSServer = "" },
    [PSCustomObject]@{ Name = "Fel mask"; Type = "Static"; IPAddress = "10.5.0.10"; SubnetMask = "255.255.0.0"; Gateway = ""; DNSServer = "" },
    [PSCustomObject]@{ Name = "DHCP"; Type = "DHCP" },
    [PSCustomObject]@{ Name = "Kontor 2"; Group = "G"; Type = "Static"; IPAddress = "10.5.0.10"; SubnetMask = "255.255.255.0"; Gateway = ""; DNSServer = "" },
    [PSCustomObject]@{ Name = "Labb"; Group = "G"; Type = "Static"; IPAddress = "10.6.0.10"; SubnetMask = "255.255.255.0"; Gateway = ""; DNSServer = "" })
$Favs = @($Global:ConfigData.FavoriteConfigurations)
$Info = (Get-NetworkInterfaceInfo)["Ethernet"]
Assert "Same IP but another subnet mask is not active" { (Test-ConfigActive $Favs[0] $Info) -and -not (Test-ConfigActive $Favs[1] $Info) }
Assert "Unknown prefix length: only the IP address is compared" { Test-ConfigActive $Favs[1] ([PSCustomObject]@{ IPAddress = "10.5.0.10"; PrefixLength = $null; DHCP = $false }) }
Assert "Favorite name: first match and the number of others" { (Get-ActiveFavoriteText $Info $Favs) -eq "Kontor (+1)" }
Assert "Favorite name: one match" { (Get-ActiveFavoriteText $Info @($Favs[0], $Favs[1], $Favs[4])) -eq "Kontor" }
Assert "Favorite name: none for DHCP, a missing adapter or no match" { (Get-ActiveFavoriteText ([PSCustomObject]@{ IPAddress = "10.5.0.10"; PrefixLength = 24; DHCP = $true }) $Favs) -eq "" -and (Get-ActiveFavoriteText $null $Favs) -eq "" -and (Get-ActiveFavoriteText $Info @($Favs[4])) -eq "" }
$StatusText = (Write-IPStatus 6>&1 | Out-String)
Assert "The status shows the favorite name last on the line" { $StatusText -match "Kabel\s+10\.5\.0\.10/24\s+Static\s+Kontor \(\+1\)" }
$Global:ConfigData.FavoriteConfigurations = @($Favs[4])
$StatusText = (Write-IPStatus 6>&1 | Out-String)
Assert "No matching favorite: the line ends after the type" { $StatusText -match "(?m)Kabel\s+10\.5\.0\.10/24\s+Static\r?$" }
$Global:ConfigData.FavoriteConfigurations = $Favs
$Global:Calls.Clear()
# Start page: Enter, R, then Q: the page is drawn three times
Run @("<Enter>", "r", "q") { Start-MainMenu }
Assert "The start page prompt shows R as the default value" { $Global:LastPrompt -like "*(Default: 'R')" }
Assert "Start page: Enter and R draw the page again" { @($Global:Calls | Where-Object { $_ -eq "Clear-Host" }).Count -eq 3 -and -not ($Global:Calls | Where-Object { $_ -like "New-*" -or $_ -like "Set-*" }) }
$Global:Calls.Clear()
# Kabel, group G (row 4), R stays in the group, row 2 in the group = Labb (at the top level row 2 is Fel mask), quit
Run @("1", "4", "r", "2", "N", "q") { Start-MainMenu }
Assert "Favorite list: R stays in the group" { $Global:Calls -contains "New-NetIPAddress Ethernet 10.6.0.10/24 GW=" -and @($Global:Calls | Where-Object { $_ -eq "Clear-Host" }).Count -ge 5 }
# Top level: Enter = N (manual IP), Q at the IP address goes back to the start page
$Global:Calls.Clear(); $Global:Prompts.Clear()
Run @("1", "<Enter>", "q", "q") { Start-MainMenu }
Assert "Favorite list: Enter = N (manual IP)" { $Global:Prompts[1] -like "*(Default: 'N')" -and $Global:Prompts[2] -like "*$($UIText.EnterIPAddress)*" -and -not ($Global:Calls | Where-Object { $_ -like "New-*" -or $_ -like "Set-*" }) }
$Global:Prompts.Clear()
Run @("1", "4", "q", "q", "q") { Start-MainMenu }
Assert "Group: N is available and is the default" { $Global:Prompts[2] -like "*N, R or Q) (Default: 'N')" }
Assert "Enter is still invalid in menus without refresh" { (Run @("<Enter>", "1") { Read-UserChoice $Objs -DisplayProperties @("A") }).A -eq "one" }
$Global:ConfigData.History = @()

Write-Output "`n[Test ping after a change]"
Assert "Read-YesNo: Enter gives the default answer" { (Run @("") { Read-YesNo "?" -Default "Y" }) -and -not (Run @("") { Read-YesNo "?" -Default "N" }) }
Assert "Read-YesNo: the default is shown in the prompt" { $Global:LastPrompt -eq "? (Y/N) (Default: 'N')" }
Assert "Read-YesNo: Enter without a default is invalid" { -not (Run @("", "n") { Read-YesNo "?" }) }
$Global:Net = @{}
New-NetMock "Ethernet" -Dhcp "Enabled" -IP "10.7.0.200" -Prefix 24
New-NetMock "Wi-Fi" -Dhcp "Enabled" -IP "192.168.48.20" -Gateway "192.168.48.1"
$Kabel = [PSCustomObject]@{ Name = "Ethernet"; Alias = "Kabel" }
$WiFi = [PSCustomObject]@{ Name = "Wi-Fi"; Alias = "Trådlöst" }
$Global:ConfigData.NetworkAdapters = @($Kabel)
$Global:ConfigData.FavoriteConfigurations = @(
    [PSCustomObject]@{ Name = "Med ping"; Type = "Static"; IPAddress = "10.7.0.10"; SubnetMask = "255.255.255.0"; Gateway = "10.7.0.1"; DNSServer = ""; PingAddress = "10.7.0.50" },
    [PSCustomObject]@{ Name = "Bara GW"; Type = "Static"; IPAddress = "10.7.0.11"; SubnetMask = "255.255.255.0"; Gateway = "10.7.0.1"; DNSServer = "" },
    [PSCustomObject]@{ Name = "Utan GW"; Type = "Static"; IPAddress = "10.7.0.12"; SubnetMask = "255.255.255.0"; Gateway = ""; DNSServer = "" },
    [PSCustomObject]@{ Name = "DHCP"; Type = "DHCP" },
    [PSCustomObject]@{ Name = "Värdnamn"; Type = "Static"; IPAddress = "10.7.0.13"; SubnetMask = "255.255.255.0"; Gateway = "10.7.0.1"; DNSServer = ""; PingAddress = "plc.local" })
$Global:ConfigData.History = @()
$Favs = @($Global:ConfigData.FavoriteConfigurations)
# Kabel, Med ping, Enter = Y, Enter = PingAddress, Enter after the result, quit
$Global:Calls.Clear(); $Global:Prompts.Clear(); $Global:PingReplies = @{ "10.7.0.50" = @(1) }
Run @("1", "1", "", "", "", "q") { Start-MainMenu }
Assert "PingAddress: the question defaults to Y" { @($Global:Prompts | Where-Object { $_ -like "*test ping? (Y/N) (Default: 'Y')" }).Count -eq 1 }
Assert "PingAddress is suggested before the gateway" { @($Global:Prompts | Where-Object { $_ -like "*address to ping (Default: '10.7.0.50')" }).Count -eq 1 }
Assert "4 pings to the address, then Enter" { @($Global:Calls | Where-Object { $_ -eq "Ping 10.7.0.50" }).Count -eq 4 -and @($Global:Prompts | Where-Object { $_.Contains($UIText.PressEnter) }).Count -eq 1 }
# Bara GW: the gateway is suggested
$Global:Calls.Clear(); $Global:Prompts.Clear(); $Global:PingReplies = @{}
Run @("1", "2", "", "", "", "q") { Start-MainMenu }
Assert "Without PingAddress the gateway is suggested" { @($Global:Calls | Where-Object { $_ -eq "Ping 10.7.0.1" }).Count -eq 4 }
# Utan GW: nothing to suggest, Enter = N, no Enter afterwards
$Global:Calls.Clear(); $Global:Prompts.Clear()
Run @("1", "3", "", "q") { Start-MainMenu }
Assert "Nothing to suggest: the question defaults to N and nothing is pinged" { @($Global:Prompts | Where-Object { $_ -like "*(Y/N) (Default: 'N')" }).Count -eq 1 -and -not ($Global:Calls | Where-Object { $_ -like "Ping *" }) }
$Global:Calls.Clear()
Assert "Nothing to suggest: Y and an empty address pings nothing" { -not (Run @("Y", "") { Invoke-TestPing $Kabel $Favs[2] }) -and -not ($Global:Calls | Where-Object { $_ -like "Ping *" }) }
Assert "Another address can be entered" { (Run @("", "10.7.0.99") { Invoke-TestPing $Kabel $Favs[1] }) -and @($Global:Calls | Where-Object { $_ -eq "Ping 10.7.0.99" }).Count -eq 4 }
Assert "N skips the ping" { -not (Run @("n") { Invoke-TestPing $Kabel $Favs[0] }) }
$Global:PingReplies = @{ "10.7.0.1" = @($null, $null, 3) }
Set-Inputs @("", "")
$PingText = (Invoke-TestPing $Kabel $Favs[1] 6>&1 | Out-String)
Assert "Replies after a slow start count as OK" { $PingText -match "No reply" -and $PingText -match "Reply from 10\.7\.0\.1: 3 ms" -and $PingText -match "Ping OK: 2 of 4 replies" }
$Global:PingReplies = @{}
Set-Inputs @("", "")
$PingText = (Invoke-TestPing $Kabel $Favs[1] -Count 2 6>&1 | Out-String)
Assert "No reply at all is reported" { $PingText -match "No reply from 10\.7\.0\.1" }
$Global:Calls.Clear()
Assert "DHCP: the adapter's current gateway is suggested" { (Run @("", "") { Invoke-TestPing $WiFi $Favs[3] }) -and $Global:Calls -contains "Ping 192.168.48.1" }
$Global:Calls.Clear()
Assert "A PingAddress that is not an IPv4 address is skipped" { (Run @("", "") { Invoke-TestPing $Kabel $Favs[4] }) -and $Global:Calls -contains "Ping 10.7.0.1" }
$Global:Calls.Clear(); $Global:Prompts.Clear()
Run @("1", "4", "", "q") { function Set-DHCP { throw "Test error" }; Start-MainMenu }
Assert "No test ping after an error" { -not ($Global:Prompts | Where-Object { $_ -like "*test ping*" }) -and -not ($Global:Calls | Where-Object { $_ -like "Ping *" }) }
$Global:PingReplies = @{}

# P on the start page: ping without changing anything
$Global:Net = @{}
New-NetMock "Ethernet" -Dhcp "Disabled" -IP "10.7.0.10" -Prefix 24 -Gateway "10.7.0.1"
New-NetMock "Wi-Fi" -Dhcp "Enabled" -IP "192.168.48.20" -Gateway "192.168.48.1"
Assert "Get-PingSuggestion: nothing without adapter and config" { (Get-PingSuggestion $null $null) -eq "" }
# The ping menu: one row per adapter with the address it pings (Med ping is active on Kabel, so its PingAddress)
$Global:ConfigData.NetworkAdapters = @($Kabel)
Assert "Adapter ping address: the active favorite's PingAddress" { (Get-AdapterPingSuggestion $Kabel (Get-NetworkInterfaceInfo) $Favs) -eq "10.7.0.50" }
Assert "Adapter ping address: the gateway when no active favorite has one" { (Get-AdapterPingSuggestion $Kabel (Get-NetworkInterfaceInfo) @($Favs[1])) -eq "10.7.0.1" }
# P, Kabel, Enter after the result, Q back to the start page, Q quit
$Global:Calls.Clear(); $Global:Prompts.Clear()
Run @("p", "1", "", "q") { Start-MainMenu }
Assert "P: an adapter row pings directly, nothing is changed" { @($Global:Calls | Where-Object { $_ -eq "Ping 10.7.0.50" }).Count -eq 4 -and -not ($Global:Calls | Where-Object { $_ -like "New-*" -or $_ -like "Set-*" -or $_ -like "Remove-*" }) }
Assert "P: no questions before the ping, Enter after the result" { -not ($Global:Prompts | Where-Object { $_ -like "*(Y/N)*" -or $_ -like "*address to ping*" }) -and @($Global:Prompts | Where-Object { $_.Contains($UIText.PressEnter) }).Count -eq 1 }
Assert "P is shown on the start page, N and F in the ping menu" { $Global:Prompts[0] -like "*M, P, T, R or Q*" -and $Global:Prompts[1] -like "*1-1, N, F or Q*" }
Assert "After the ping the start page is shown again" { $Global:Prompts.Count -eq 4 -and $Global:Prompts[3] -like "*M, P, T, R or Q*" }
# Two adapters: Trådlöst (DHCP) pings its current gateway
$Global:ConfigData.NetworkAdapters = @($Kabel, $WiFi)
$Global:Calls.Clear()
Run @("p", "2", "", "q") { Start-MainMenu }
Assert "P: the second adapter pings its gateway" { @($Global:Calls | Where-Object { $_ -eq "Ping 192.168.48.1" }).Count -eq 4 }
# N: an address of your own, then N with Q at the address goes back to the ping menu
$Global:Calls.Clear()
Run @("p", "n", "q", "n", "10.7.0.77", "", "q") { Start-MainMenu }
Assert "P, N: pings the entered address, Q goes back" { @($Global:Calls | Where-Object { $_ -like "Ping *" }).Count -eq 4 -and $Global:Calls -contains "Ping 10.7.0.77" }
$Global:Calls.Clear(); $Global:Prompts.Clear()
Run @("p", "<Enter>", "10.7.0.78", "", "q") { Start-MainMenu }
Assert "Ping menu: Enter = N (enter an address)" { $Global:Prompts[1] -like "*(Default: 'N')" -and @($Global:Calls | Where-Object { $_ -eq "Ping 10.7.0.78" }).Count -eq 4 }
# F: the favorite list. Bara GW (row 2) suggests its gateway, Med ping (row 1) its PingAddress (Enter pings it)
$Global:Calls.Clear()
Run @("p", "f", "2", "", "", "p", "f", "1", "", "", "q") { Start-MainMenu }
Assert "P, F: a favorite pings its gateway or PingAddress" { @($Global:Calls | Where-Object { $_ -eq "Ping 10.7.0.1" }).Count -eq 4 -and @($Global:Calls | Where-Object { $_ -eq "Ping 10.7.0.50" }).Count -eq 4 }
$Global:Calls.Clear(); $Global:Prompts.Clear()
Set-Inputs @("f", "2", "q", "q")
$PingScreen = (Start-PingTest 6>&1 | Out-String)
Assert "P, F: the favorite's name, IP and mask are shown above the address question" { $PingScreen -match "TEST PING > BARA GW ---\s+IP: 10\.7\.0\.11  Mask: 255\.255\.255\.0" -and @($Global:Prompts | Where-Object { $_ -like "*address to ping (Default: '10.7.0.1') (Q to cancel)" }).Count -eq 1 }
Assert "P, F: Q at the address goes back without a ping" { -not ($Global:Calls | Where-Object { $_ -like "Ping *" }) }
# F: Utan GW (row 3) has nothing to ping, so the address is asked for
$Global:Calls.Clear(); $Global:Prompts.Clear()
Run @("p", "f", "3", "10.7.0.88", "", "q") { Start-MainMenu }
Assert "P, F: a favorite with nothing to ping asks for the address" { $Global:Calls -contains "Ping 10.7.0.88" -and @($Global:Prompts | Where-Object { $_ -like "*address to ping (leave empty to skip)*" }).Count -eq 1 }
$Global:Calls.Clear()
Run @("p", "f", "q", "q", "q") { Start-MainMenu }
Assert "P, F: Q goes back to the ping menu" { -not ($Global:Calls | Where-Object { $_ -like "Ping *" }) }
# F with a group: the group is row 6. Q in the group goes back to the top level
$Global:ConfigData.FavoriteConfigurations = @($Favs) + [PSCustomObject]@{ Name = "I gruppen"; Group = "G"; Type = "Static"; IPAddress = "10.7.0.60"; SubnetMask = "255.255.255.0"; Gateway = ""; DNSServer = ""; PingAddress = "10.7.0.66" }
$Global:Calls.Clear()
Run @("p", "f", "6", "q", "6", "1", "", "", "q") { Start-MainMenu }
Assert "P, F: favorites in a group can be pinged" { @($Global:Calls | Where-Object { $_ -eq "Ping 10.7.0.66" }).Count -eq 4 }
$Global:ConfigData.FavoriteConfigurations = $Favs
# No gateway and no active favorite with a PingAddress: the address is asked for, empty goes back
New-NetMock "Ethernet" -Dhcp "Disabled" -IP "10.7.0.12" -Prefix 24
$Global:Calls.Clear()
Run @("p", "1", "", "q", "q") { Start-MainMenu }
Assert "P: an adapter without anything to ping asks, empty goes back" { -not ($Global:Calls | Where-Object { $_ -like "Ping *" }) }
Assert "P without favorites: no F" { $Global:ConfigData.FavoriteConfigurations = @(); $Global:Prompts.Clear(); Run @("q") { Start-PingTest }; $Global:ConfigData.FavoriteConfigurations = $Favs; $Global:Prompts[0] -like "*1-2, N or Q*" }
# The real ping, only to this computer
Assert "Real ping: 127.0.0.1 replies, an invalid address gives no reply" { $null -ne (Send-RealPing "127.0.0.1") -and $null -eq (Send-RealPing "256.1.1.1") }

Write-Output "`n[Disable and enable adapters]"
$Global:Net = @{}
New-NetMock "Ethernet" -Dhcp "Disabled" -IP "10.7.0.10" -Prefix 24 -Gateway "10.7.0.1"
$Global:ConfigData.NetworkAdapters = @($Kabel, [PSCustomObject]@{ Name = "Borta"; Alias = "Borta" })
$Global:ConfigData.FavoriteConfigurations = $Favs
$Global:ConfigData.History = @()
Assert "Adapter state: enabled, missing" { (Get-AdapterState "Ethernet") -eq "Enabled" -and (Get-AdapterState "Borta") -eq "Missing" -and (Get-AdapterState "Ghost") -eq "Missing" }
$Global:Calls.Clear(); $Global:Prompts.Clear()
Run @("1", "q", "q") { Start-MainMenu }
Assert "The favorite list has D and E" { $Global:Prompts[1] -like "*N, D, E, R or Q*" }
# D: disabled at once (no Y/N), back to the start page
$Global:Calls.Clear(); $Global:Prompts.Clear()
Run @("1", "d", "q") { Start-MainMenu }
Assert "D disables the adapter without a question" { $Global:Calls -contains "Disable-NetAdapter Ethernet" -and $Global:Net["Ethernet"].Disabled -and $Global:Prompts.Count -eq 3 }
Assert "Adapter state: disabled" { (Get-AdapterState "Ethernet") -eq "Disabled" }
# A disabled adapter is still on the start page, but only E can be chosen
$Global:Calls.Clear(); $Global:Prompts.Clear()
Run @("1", "q", "q") { Start-MainMenu }
Assert "Disabled adapter: only E or Q" { $Global:Prompts[1] -like "*(E or Q)" -and -not ($Global:Calls | Where-Object { $_ -like "*NetAdapter*" }) }
# E: enabled, test ping question (no ping), back to the start page
$Global:Calls.Clear()
Run @("1", "e", "n", "q") { Start-MainMenu }
Assert "E on a disabled adapter enables it" { $Global:Calls -contains "Enable-NetAdapter Ethernet" -and -not $Global:Net["Ethernet"].Disabled }
# E on an enabled adapter restarts it, the test ping suggests the active favorite's PingAddress, Enter after the result
$Global:Calls.Clear(); $Global:Prompts.Clear(); $Global:PingReplies = @{ "10.7.0.50" = @(1) }
Run @("1", "e", "", "", "", "q") { Start-MainMenu }
Assert "E on an enabled adapter restarts it and offers a test ping" { $Global:Calls -contains "Restart-NetAdapter Ethernet" -and -not ($Global:Calls | Where-Object { $_ -like "Disable-*" -or $_ -like "Enable-*" }) -and @($Global:Calls | Where-Object { $_ -eq "Ping 10.7.0.50" }).Count -eq 4 }
$Global:PingReplies = @{}
# The missing adapter (row 2): a message, nothing else
$Global:Calls.Clear()
Run @("2", "q") { Start-MainMenu }
Assert "Missing adapter: no D/E or IP change" { -not ($Global:Calls | Where-Object { $_ -like "*NetAdapter*" -or $_ -like "New-*" -or $_ -like "Set-*" }) }
# Error: shown and waits for Enter
Run @("1", "d", "", "q") { function Disable-NetAdapter { throw "Access denied" }; Start-MainMenu }
Assert "Error when disabling waits for Enter" { -not $Global:Net["Ethernet"].Disabled }
$Global:ConfigData.NetworkAdapters = @($Kabel)

Write-Output "`n[Unplugged adapter]"
# Real case: unplugged, DHCP on, and a leftover manual address from a failed New-NetIPAddress
$Global:Net = @{}
New-NetMock "Ethernet" -Dhcp "Enabled" -IP "192.168.0.100" -Prefix 24 -State "Disconnected"
$Global:Calls.Clear()
Set-StaticIP -AdapterName "Ethernet" -IPAddress "10.7.0.11" -SubnetMask "255.255.255.0" -Gateway "10.7.0.1" -DNSServer "" 6>$null
Assert "Unplugged: static IP is set with netsh (by interface index)" { $Global:Calls -contains "netsh interface ipv4 set address name=10 source=static address=10.7.0.11 mask=255.255.255.0 gateway=10.7.0.1" }
Assert "Unplugged: not with Set-NetIPInterface/New-NetIPAddress" { -not ($Global:Calls | Where-Object { $_ -like "Set-NetIPInterface*" -or $_ -like "New-NetIPAddress*" }) }
Assert "Unplugged: the leftover address is removed first" { $Global:Calls -contains "Remove-NetIPAddress Ethernet 192.168.0.100 ActiveStore" -and ($Global:Calls.IndexOf("Remove-NetIPAddress Ethernet 192.168.0.100 ActiveStore") -lt [array]::FindIndex([string[]]$Global:Calls.ToArray(), [Predicate[string]]{ $args[0] -like "netsh*" })) }
Assert "Unplugged: DHCP off, the new address and DNS reset" { $n = $Global:Net["Ethernet"]; $n.Dhcp -eq "Disabled" -and (@($n.Addresses | Where-Object { $_.Store -eq "ActiveStore" }).IP -join ",") -eq "10.7.0.11" -and $Global:Calls -contains "DNS Ethernet reset" }
$Global:Calls.Clear()
Set-StaticIP -AdapterName "Ethernet" -IPAddress "10.7.0.12" -SubnetMask "255.255.0.0" -Gateway "" -DNSServer "8.8.8.8" 6>$null
Assert "Unplugged without gateway: gateway=none" { $Global:Calls -contains "netsh interface ipv4 set address name=10 source=static address=10.7.0.12 mask=255.255.0.0 gateway=none" -and $Global:Calls -contains "DNS Ethernet 8.8.8.8" }
$Global:Calls.Clear()
Set-DHCP -AdapterName "Ethernet" 6>$null
Assert "Unplugged: DHCP is set with netsh and the static address is removed" { $Global:Calls -contains "netsh interface ipv4 set address name=10 source=dhcp" -and $Global:Net["Ethernet"].Dhcp -eq "Enabled" -and $Global:Net["Ethernet"].Addresses.Count -eq 0 -and -not ($Global:Calls | Where-Object { $_ -like "Set-NetIPInterface*" }) }
$Global:Net["Ethernet"].State = "Connected"
$Global:Calls.Clear()
Set-StaticIP -AdapterName "Ethernet" -IPAddress "10.7.0.13" -SubnetMask "255.255.255.0" -Gateway "" -DNSServer "" 6>$null
Assert "Connected: the cmdlets are used as before" { $Global:Calls -contains "New-NetIPAddress Ethernet 10.7.0.13/24 GW=" -and -not ($Global:Calls | Where-Object { $_ -like "netsh*" }) }

Write-Output "`n[Network tools]"
$Global:Net = @{}
New-NetMock "Ethernet" -Dhcp "Disabled" -IP "10.7.0.10" -Prefix 24 -Gateway "10.7.0.1"
New-NetMock "Wi-Fi" -Dhcp "Enabled" -IP "192.168.48.20" -Prefix 24 -Gateway "192.168.48.1"
$Global:ConfigData.NetworkAdapters = @($Kabel, $WiFi)
$Global:ConfigData.FavoriteConfigurations = $Favs
# T, 1 = clear the DNS cache, then the start page again
$Global:Calls.Clear(); $Global:Prompts.Clear()
Run @("t", "1", "q") { Start-MainMenu }
Assert "T, 1 clears the DNS cache and goes back to the start page" { $Global:Calls -contains "Clear-DnsClientCache" -and $Global:Prompts[1] -like "*1-3 or Q*" -and $Global:Prompts.Count -eq 3 -and $Global:Prompts[2] -like "*M, P, T, R or Q*" }
Run @("t", "1", "", "q") { function Clear-DnsClientCache { throw "Access denied" }; Start-MainMenu }
Assert "An error when clearing the DNS cache waits for Enter" { $Global:LastPrompt -like "*M, P, T, R or Q*" }
$Global:Calls.Clear()
Run @("t", "q", "q") { Start-MainMenu }
Assert "Q in the network tools goes back without doing anything" { -not ($Global:Calls | Where-Object { $_ -ne "Clear-Host" }) }
# 2 = renew DHCP: only Trådlöst uses DHCP. Release, renew, the new address, a test ping to the new gateway, Enter
$Global:Calls.Clear(); $Global:Prompts.Clear(); $Global:PingReplies = @{ "192.168.48.1" = @(2) }
Set-Inputs @("2", "1", "", "", "")
$ToolText = (Start-NetworkTools 6>&1 | Out-String)
Assert "Renew DHCP: only adapters that use DHCP can be chosen" { $Global:Prompts[1] -like "*1-1 or Q*" -and $ToolText -match "(?m)^1 Trådlöst\s+192\.168\.48\.20" -and $ToolText -notmatch "(?m)^\d Kabel" }
Assert "Renew DHCP: release first, then renew" { $Global:Calls.IndexOf("DHCP Release 11") -ge 0 -and $Global:Calls.IndexOf("DHCP Release 11") -lt $Global:Calls.IndexOf("DHCP Renew 11") }
Assert "Renew DHCP: the new address is shown" { $ToolText -match "New address on 'Trådlöst \(Wi-Fi\)': 192\.168\.48\.99" -and $Global:Net["Wi-Fi"].Addresses[0].IP -eq "192.168.48.99" }
Assert "Renew DHCP: test ping to the gateway, then Enter" { @($Global:Calls | Where-Object { $_ -eq "Ping 192.168.48.1" }).Count -eq 4 -and $Global:LastPrompt.Contains($UIText.PressEnter) -and $Global:InputQueue.Count -eq 0 }
$Global:PingReplies = @{}
$Global:DhcpRenewCode = 82; $Global:Calls.Clear(); $Global:Prompts.Clear()
Set-Inputs @("2", "1", "")
$ToolText = (Start-NetworkTools 6>&1 | Out-String)
Assert "Renew DHCP: an error code is shown, no test ping" { $ToolText -match "error code 82" -and -not ($Global:Prompts | Where-Object { $_ -like "*(Y/N)*" }) -and $Global:InputQueue.Count -eq 0 }
$Global:DhcpRenewCode = 0
Set-Inputs @("2", "1", "")
$ToolText = (& { function Invoke-DhcpLease { throw "RPC server unavailable" }; Start-NetworkTools } 6>&1 | Out-String)
Assert "Renew DHCP: an exception is shown and waits for Enter" { $ToolText -match "An error occurred:\s+RPC server unavailable" -and $Global:InputQueue.Count -eq 0 }
$Global:Calls.Clear()
Run @("2", "q", "q") { Start-NetworkTools }
Assert "Renew DHCP: Q goes back to the network tools" { -not ($Global:Calls | Where-Object { $_ -like "DHCP *" }) }
$Global:ConfigData.NetworkAdapters = @($Kabel)
Set-Inputs @("2", "q")
$ToolText = (Start-NetworkTools 6>&1 | Out-String)
Assert "Renew DHCP: no adapter with DHCP gives a message" { $ToolText -match "No enabled network adapter uses DHCP" -and $Global:InputQueue.Count -eq 0 }
$Global:ConfigData.NetworkAdapters = @($Kabel, $WiFi)
# The real Invoke-DhcpLease (with Get-CimInstance/Invoke-CimMethod mocked)
$Global:Calls.Clear()
Assert "Invoke-DhcpLease calls RenewDHCPLease for the interface index and returns the code" { (Invoke-RealDhcpLease 11 Renew) -eq 82 -and $Global:Calls -contains "Get-CimInstance Win32_NetworkAdapterConfiguration InterfaceIndex = 11" -and $Global:Calls -contains "Invoke-CimMethod RenewDHCPLease" }
Assert "Invoke-DhcpLease throws when the adapter is not found" { try { Invoke-RealDhcpLease 99 Release; $false } catch { $true } }
# 3 = DNS lookup
$Global:DnsRecords = @{
    "plc.local" = @([PSCustomObject]@{ Name = "plc.local"; Type = "A"; Section = "Answer"; IPAddress = "10.7.0.5" })
    "www.example.com" = @(
        [PSCustomObject]@{ Name = "www.example.com"; Type = "CNAME"; Section = "Answer"; NameHost = "edge.example.net" }
        [PSCustomObject]@{ Name = "edge.example.net"; Type = "A"; Section = "Answer"; IPAddress = "93.184.216.34" }
        [PSCustomObject]@{ Name = "example.net"; Type = "NS"; Section = "Authority"; NameHost = "ns.example.net" })
    "10.7.0.5" = @([PSCustomObject]@{ Name = "5.0.7.10.in-addr.arpa"; Type = "PTR"; Section = "Answer"; NameHost = "plc.local" })
    "empty.local" = @([PSCustomObject]@{ Name = "local"; Type = "SOA"; Section = "Authority"; NameHost = "" })
}
Set-Inputs @("t", "3", "plc.local", "", "q")
$ToolText = (Start-MainMenu 6>&1 | Out-String)
Assert "DNS lookup: the address is shown, Enter goes back to the start page" { $ToolText -match "A      plc\.local -> 10\.7\.0\.5" -and $Global:InputQueue.Count -eq 0 }
Set-Inputs @("3", " www.example.com ", "", "3", "10.7.0.5", "", "3", "nothing.local", "", "3", "empty.local", "")
$ToolText = (& { Start-NetworkTools; Start-NetworkTools; Start-NetworkTools; Start-NetworkTools } 6>&1 | Out-String)
Assert "DNS lookup: CNAME and A, no records from other sections" { $ToolText -match "CNAME  www\.example\.com -> edge\.example\.net" -and $ToolText -match "A      edge\.example\.net -> 93\.184\.216\.34" -and $ToolText -notmatch "ns\.example\.net" }
Assert "DNS lookup: an IP address gives its name (PTR)" { $ToolText -match "PTR    5\.0\.7\.10\.in-addr\.arpa -> plc\.local" }
Assert "DNS lookup: an unknown name gives the error" { $ToolText -match "The lookup failed: nothing\.local : DNS name does not exist" }
Assert "DNS lookup: no addresses gives a message" { $ToolText -match "No addresses found for empty\.local" -and $Global:InputQueue.Count -eq 0 }
$Global:Calls.Clear()
Run @("3", "q", "3", "<Enter>", "q") { Start-NetworkTools }
Assert "DNS lookup: Q or only Enter goes back to the network tools" { -not ($Global:Calls | Where-Object { $_ -like "Resolve-DnsName*" }) }
$Global:ConfigData.NetworkAdapters = @($Kabel)
Write-Output "`n[Counts in singular/plural]"
Assert "Format-Count favorites" { (Format-Count 1 "Favorite") -eq "1 favorite" -and (Format-Count 3 "Favorite") -eq "3 favorites" }
Assert "Format-Count history" { (Format-Count 1 "History") -eq "1 entry" -and (Format-Count 3 "History") -eq "3 entries" -and (Format-Count 0 "History") -eq "0 entries" }

Write-Output "`n[Language]"
$Root = Join-Path (Split-Path $ScriptFile) "Languages"
$Sv = Import-PowerShellDataFile (Join-Path $Root "sv-SE\PS-IPConfig.psd1")
$En = Import-PowerShellDataFile (Join-Path $Root "en-US\PS-IPConfig.psd1")
Assert "The language files have the same keys" { @($Sv.Keys | Where-Object { -not $En.ContainsKey($_) }).Count -eq 0 -and @($En.Keys | Where-Object { -not $Sv.ContainsKey($_) }).Count -eq 0 }
Assert "The language files have the same placeholders" {
    @($Sv.Keys | Where-Object { (([regex]::Matches($Sv[$_], '\{\d+\}') | ForEach-Object Value | Sort-Object -Unique) -join "") -ne (([regex]::Matches($En[$_], '\{\d+\}') | ForEach-Object Value | Sort-Object -Unique) -join "") }).Count -eq 0
}
$ScriptText = [IO.File]::ReadAllText($ScriptFile)
Assert "All texts used by the script exist in the language file" { @([regex]::Matches($ScriptText, '\$UIText\.(\w+)') | ForEach-Object { $_.Groups[1].Value } | Where-Object { -not $En.ContainsKey($_) }).Count -eq 0 }
Assert "Language: exact match" { (Resolve-UILanguage -BaseDirectory $Root -Candidates @("sv-SE")) -eq "sv-SE" }
Assert "Language: empty candidates are skipped" { (Resolve-UILanguage -BaseDirectory $Root -Candidates @("", $null, "sv-SE")) -eq "sv-SE" }
Assert "Language: another region of the same language" { (Resolve-UILanguage -BaseDirectory $Root -Candidates @("sv-FI")) -eq "sv-SE" -and (Resolve-UILanguage -BaseDirectory $Root -Candidates @("en")) -eq "en-US" }
Assert "Language: case does not matter" { (Resolve-UILanguage -BaseDirectory $Root -Candidates @("SV-se")) -eq "sv-SE" }
Assert "Language: unknown language moves on to the next candidate" { (Resolve-UILanguage -BaseDirectory $Root -Candidates @("de-DE", "sv-SE")) -eq "sv-SE" }
Assert "Language: nothing matches gives en-US" { (Resolve-UILanguage -BaseDirectory $Root -Candidates @("de-DE", "fr-FR")) -eq "en-US" }
$Global:ConfigData | Add-Member -NotePropertyName Language -NotePropertyValue "sv-SE" -Force
Save-ConfigData
Assert "Language is read from Config.json" { (Get-ConfigLanguage) -eq "sv-SE" }
$Global:ConfigData.PSObject.Properties.Remove("Language")
Save-ConfigData
Assert "Without Language in Config.json gives null" { $null -eq (Get-ConfigLanguage) }
$UIText = Import-UIText -BaseDirectory $Root -Language "sv-SE"
$SwedishText = (Write-Title "Test" 6>&1 | Out-String)
Assert "Swedish texts are shown" { $SwedishText -match "--- AKTUELL IP ---" -and (Format-DHCPText $false) -eq "Statisk" -and (Get-ColumnLabel "Address") -eq "IP-adress" }
Assert "Swedish: counts in singular/plural" { (Format-Count 1 "Favorite") -eq "1 favorit" -and (Format-Count 2 "Favorite") -eq "2 favoriter" -and (Format-Count 1 "History") -eq "1 post" -and (Format-Count 2 "History") -eq "2 poster" }
Assert "Swedish: Y/N still applies" { Run @("y") { Read-YesNo "?" } }
Assert "Swedish: empty menu choice is still caught by the test mock" { try { Run @("") { Read-UserChoice $Objs -DisplayProperties @("A") }; $false } catch { "$_" -match "EMPTY MENU CHOICE" } }
# A language file with only some of the texts (e.g. a new translation, or languages from main with an older script)
$PartialRoot = Join-Path $TestDir "Languages"
New-Item -ItemType Directory (Join-Path $PartialRoot "en-US"), (Join-Path $PartialRoot "de-DE") | Out-Null
Copy-Item (Join-Path $Root "en-US\PS-IPConfig.psd1") (Join-Path $PartialRoot "en-US")
[IO.File]::WriteAllText((Join-Path $PartialRoot "de-DE\PS-IPConfig.psd1"), "@{ Quit = 'Beenden' }", (New-Object Text.UTF8Encoding $true))
$Partial = Import-UIText -BaseDirectory $PartialRoot -Language "de-DE"
Assert "Missing texts in a language are shown in English" { $Partial.Quit -eq "Beenden" -and $Partial.Back -eq "Back" -and $Partial.Count -eq $En.Count }
Assert "Language: missing Languages folder gives en-US" { (Resolve-UILanguage -BaseDirectory (Join-Path $TestDir "NoSuchFolder") -Candidates @("sv-SE")) -eq "en-US" }
$UIText = Import-UIText -BaseDirectory $Root -Language "en-US"

Write-Output "`n[Version]"
Assert "ScriptVersion is a version number (x.y.z)" { $ScriptText -match '(?m)^\$ScriptVersion = "(\d+\.\d+\.\d+)"' }
Assert "The window title shows the version" { ($UIText.WindowTitle -f "1.2.3") -match "1\.2\.3" -and ($Sv.WindowTitle -f "1.2.3") -match "1\.2\.3" }

Write-Output "`n[Corrupt config file (child process)]"
$Bad = Join-Path $TestDir "Bad.json"; Set-Content $Bad -Value "{ not json"
$Exe = (Get-Process -Id $PID).Path
$Child = "& { . '$PSScriptRoot\Load-Functions.ps1' -ScriptFile '$ScriptFile' -TestConfigFile '$Bad'; Set-Inputs @(''); Import-ConfigData 6>`$null; 'AFTER' }"
$Out = & $Exe -NoProfile -Command $Child
Assert "Corrupt file exits with code 1" { $LASTEXITCODE -eq 1 -and ($Out -notcontains "AFTER") }

Remove-Item $TestDir -Recurse -Force
Write-Output "`nResult: $Script:Pass passed, $Script:Fail failed"
if ($Script:Fail) { exit 1 }
