# Loads all functions from PS-IPConfig.ps1 (without running the main code) plus mocks for
# Read-Host and the network cmdlets. Dot-sourced by the test scripts.
param([string]$ScriptFile, [string]$TestConfigFile)

# --- Mocks ----------------------------------------------------------------
$Global:InputQueue = New-Object System.Collections.Queue
$Global:Calls = New-Object System.Collections.ArrayList
$Global:Prompts = New-Object System.Collections.ArrayList   # Every Read-Host prompt (clear it before a test that checks it)
$Global:Net = @{}   # Alias -> @{ Dhcp; Addresses (list of @{IP;Store}); Routes (list of @{NextHop;Store}); Dns }

function Global:Set-Inputs { param([string[]]$Values) $Global:InputQueue.Clear(); foreach ($v in $Values) { $Global:InputQueue.Enqueue($v) } }
function Global:Read-Host { param([Parameter(Position=0)]$Prompt)
    if ($Global:InputQueue.Count -eq 0) { throw "INPUT QUEUE EMPTY at prompt: $Prompt" }
    $Value = [string]$Global:InputQueue.Dequeue()
    $Global:LastPrompt = "$Prompt"
    [void]$Global:Prompts.Add("$Prompt")
    # "<Enter>" is an intended empty answer (e.g. Enter = refresh in a menu)
    if ($Value -eq "<Enter>") { return "" }
    # An empty answer in a menu is always a mistake in the test (e.g. an Enter that is no longer asked for)
    # (the menu prompt is recognized from the current language's EnterChoice text)
    if ($Value -eq "" -and "$Prompt" -like (($UIText.EnterChoice -replace '\{0\}.*$') + "*")) { throw "EMPTY MENU CHOICE at prompt: $Prompt" }
    return $Value
}
function Global:Clear-Host { [void]$Global:Calls.Add("Clear-Host") }
function Global:Start-Sleep { param($Seconds, $Milliseconds) }
function Global:Out-Host { process {} }

function Global:New-NetMock { param($Alias, $Dhcp = "Enabled", $IP = $null, $Gateway = $null, [string[]]$Stores = @("ActiveStore"), $Prefix = $null, $State = "Connected")
    $a = New-Object System.Collections.ArrayList; $r = New-Object System.Collections.ArrayList
    if ($IP) { foreach ($s in $Stores) { [void]$a.Add(@{ IP = $IP; Store = $s; Prefix = $Prefix }) } }
    if ($Gateway) { foreach ($s in $Stores) { [void]$r.Add(@{ NextHop = $Gateway; Store = $s }) } }
    $Global:Net[$Alias] = @{ Dhcp = $Dhcp; Addresses = $a; Routes = $r; Dns = @(); State = $State; Index = 10 + $Global:Net.Count }
}

# Disabled adapters (Disabled = $true in $Global:Net) have the status Disabled and no IP interface, like in Windows
function Global:Get-NetAdapter { [CmdletBinding()] param($Name)
    $All = @(foreach ($k in ($Global:Net.Keys | Sort-Object)) { [PSCustomObject]@{ Name = $k; Status = $(if ($Global:Net[$k].Disabled) { "Disabled" } else { "Up" }) } }) +
        [PSCustomObject]@{ Name = "Ghost"; Status = "Not Present" }
    if ($Name) { $All = @($All | Where-Object { $_.Name -eq $Name }); if (-not $All) { Write-Error "No MSFT_NetAdapter objects found with property 'Name' equal to '$Name'" }; return $All }
    $All
}
function Global:Disable-NetAdapter { [CmdletBinding(SupportsShouldProcess)] param($Name)
    [void]$Global:Calls.Add("Disable-NetAdapter $Name"); $Global:Net[$Name].Disabled = $true
}
function Global:Enable-NetAdapter { [CmdletBinding(SupportsShouldProcess)] param($Name)
    [void]$Global:Calls.Add("Enable-NetAdapter $Name"); $Global:Net[$Name].Disabled = $false
}
function Global:Restart-NetAdapter { [CmdletBinding(SupportsShouldProcess)] param($Name)
    [void]$Global:Calls.Add("Restart-NetAdapter $Name"); $Global:Net[$Name].Disabled = $false
}
function Global:Get-NetIPInterface { [CmdletBinding()] param($InterfaceAlias, $AddressFamily)
    if (-not $Global:Net.ContainsKey($InterfaceAlias) -or $Global:Net[$InterfaceAlias].Disabled) { throw "No interface $InterfaceAlias" }
    $n = $Global:Net[$InterfaceAlias]
    $State = if ($n.State) { $n.State } else { "Connected" }
    [PSCustomObject]@{ InterfaceAlias = $InterfaceAlias; InterfaceIndex = $n.Index; Dhcp = $n.Dhcp; ConnectionState = $State }
}
function Global:Set-NetIPInterface { [CmdletBinding()] param($InterfaceAlias, $AddressFamily, $Dhcp)
    [void]$Global:Calls.Add("Set-NetIPInterface $InterfaceAlias Dhcp=$Dhcp")
    $Global:Net[$InterfaceAlias].Dhcp = $Dhcp
}
function Global:Get-NetIPAddress { [CmdletBinding()] param($InterfaceAlias, $AddressFamily, $PolicyStore = "ActiveStore")
    if (-not $Global:Net.ContainsKey($InterfaceAlias)) { Write-Error "No interface"; return }
    foreach ($x in @($Global:Net[$InterfaceAlias].Addresses | Where-Object { $_.Store -eq $PolicyStore })) {
        [PSCustomObject]@{ InterfaceAlias = $InterfaceAlias; IPAddress = $x.IP; Store = $x.Store }
    }
}
function Global:Remove-NetIPAddress { [CmdletBinding(SupportsShouldProcess)] param([Parameter(ValueFromPipeline)]$InputObject)
    process {
        [void]$Global:Calls.Add("Remove-NetIPAddress $($InputObject.InterfaceAlias) $($InputObject.IPAddress) $($InputObject.Store)")
        $list = $Global:Net[$InputObject.InterfaceAlias].Addresses
        $hit = @($list | Where-Object { $_.IP -eq $InputObject.IPAddress -and $_.Store -eq $InputObject.Store })
        foreach ($h in $hit) { $list.Remove($h) }
    }
}
function Global:Get-NetRoute { [CmdletBinding()] param($InterfaceAlias, $AddressFamily, $DestinationPrefix, $PolicyStore = "ActiveStore")
    foreach ($x in @($Global:Net[$InterfaceAlias].Routes | Where-Object { $_.Store -eq $PolicyStore })) {
        [PSCustomObject]@{ InterfaceAlias = $InterfaceAlias; NextHop = $x.NextHop; Store = $x.Store }
    }
}
function Global:Remove-NetRoute { [CmdletBinding(SupportsShouldProcess)] param([Parameter(ValueFromPipeline)]$InputObject)
    process {
        [void]$Global:Calls.Add("Remove-NetRoute $($InputObject.InterfaceAlias) $($InputObject.NextHop) $($InputObject.Store)")
        $list = $Global:Net[$InputObject.InterfaceAlias].Routes
        $hit = @($list | Where-Object { $_.NextHop -eq $InputObject.NextHop -and $_.Store -eq $InputObject.Store })
        foreach ($h in $hit) { $list.Remove($h) }
    }
}
function Global:New-NetIPAddress { [CmdletBinding()] param($InterfaceAlias, $IPAddress, $PrefixLength, $AddressFamily, $DefaultGateway)
    $n = $Global:Net[$InterfaceAlias]
    # Same behavior as Windows: a remaining gateway (in any store) gives an error
    if ($DefaultGateway -and $n.Routes.Count -gt 0) { throw "Instance DefaultGateway already exists" }
    [void]$Global:Calls.Add("New-NetIPAddress $InterfaceAlias $IPAddress/$PrefixLength GW=$DefaultGateway")
    foreach ($s in "ActiveStore", "PersistentStore") {
        [void]$n.Addresses.Add(@{ IP = $IPAddress; Store = $s; Prefix = $PrefixLength })
        if ($DefaultGateway) { [void]$n.Routes.Add(@{ NextHop = $DefaultGateway; Store = $s }) }
    }
}
function Global:Set-DnsClientServerAddress { [CmdletBinding()] param($InterfaceAlias, [string[]]$ServerAddresses, [switch]$ResetServerAddresses)
    if ($ResetServerAddresses) { $Global:Net[$InterfaceAlias].Dns = @(); [void]$Global:Calls.Add("DNS $InterfaceAlias reset") }
    else { $Global:Net[$InterfaceAlias].Dns = $ServerAddresses; [void]$Global:Calls.Add("DNS $InterfaceAlias $($ServerAddresses -join '|')") }
}
# Network tools: no real DNS cache or lookups. Resolve-DnsName answers from $Global:DnsRecords (name -> records),
# other names give an error like Windows. Get-CimInstance/Invoke-CimMethod are only used by Invoke-RealDhcpLease
$Global:DnsRecords = @{}
function Global:Clear-DnsClientCache { [CmdletBinding()] param() [void]$Global:Calls.Add("Clear-DnsClientCache") }
function Global:Resolve-DnsName { [CmdletBinding()] param($Name)
    [void]$Global:Calls.Add("Resolve-DnsName $Name")
    if (-not $Global:DnsRecords.ContainsKey($Name)) { throw "$Name : DNS name does not exist" }
    $Global:DnsRecords[$Name]
}
function Global:Get-CimInstance { [CmdletBinding()] param($ClassName, $Filter)
    [void]$Global:Calls.Add("Get-CimInstance $ClassName $Filter")
    if ($Filter -match '= 99$') { return $null }
    [PSCustomObject]@{ ClassName = $ClassName }
}
function Global:Invoke-CimMethod { [CmdletBinding()] param($InputObject, $MethodName)
    [void]$Global:Calls.Add("Invoke-CimMethod $MethodName"); [PSCustomObject]@{ ReturnValue = [uint32]82 }
}

# --- Load the script's functions -----------------------------------------
$Tokens = $null; $Errors = $null
$Ast = [System.Management.Automation.Language.Parser]::ParseFile($ScriptFile, [ref]$Tokens, [ref]$Errors)
if ($Errors.Count) { throw "Parse errors: $($Errors -join '; ')" }
foreach ($Func in $Ast.FindAll({ $args[0] -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $false)) {
    . ([scriptblock]::Create($Func.Extent.Text))
}
# Get-NetworkInterfaceInfo uses .NET directly and cannot be mocked via cmdlets. Keep the real one
# (tested separately) and replace it with a version that reads the mock state
${function:Get-RealNetworkInterfaceInfo} = ${function:Get-NetworkInterfaceInfo}
function Get-NetworkInterfaceInfo {
    $Result = @{}
    # .NET only sees enabled adapters
    foreach ($Key in @($Global:Net.Keys | Where-Object { -not $Global:Net[$_].Disabled })) {
        $Active = @($Global:Net[$Key].Addresses | Where-Object { $_.Store -eq "ActiveStore" })
        $Routes = @($Global:Net[$Key].Routes | Where-Object { $_.Store -eq "ActiveStore" })
        $Result[$Key] = [PSCustomObject]@{
            IPAddress = if ($Active.Count) { $Active[0].IP } else { "-" }
            Addresses = @($Active | ForEach-Object { $_.IP })
            PrefixLength = if ($Active.Count) { $Active[0].Prefix } else { $null }
            Gateway = if ($Routes.Count) { $Routes[0].NextHop } else { "-" }
            DHCP = ($Global:Net[$Key].Dhcp -eq "Enabled")
        }
    }
    return $Result
}

# netsh (used for unplugged adapters, replaces the real one): logged in Calls and applied to the mock state like Windows does
function Invoke-Netsh { param([Parameter(Position=0)][string[]]$Arguments)
    [void]$Global:Calls.Add("netsh " + ($Arguments -join " "))
    $Values = @{}; foreach ($a in $Arguments) { if ($a -match '^(\w+)=(.*)$') { $Values[$Matches[1]] = $Matches[2] } }
    $Alias = @($Global:Net.Keys | Where-Object { "$($Global:Net[$_].Index)" -eq $Values["name"] })[0]
    if (-not $Alias) { throw "netsh: no interface $($Values['name'])" }
    $n = $Global:Net[$Alias]
    if ($Values["source"] -eq "dhcp") { $n.Dhcp = "Enabled"; return }
    $n.Dhcp = "Disabled"
    foreach ($s in "ActiveStore", "PersistentStore") {
        [void]$n.Addresses.Add(@{ IP = $Values["address"]; Store = $s; Prefix = (Convert-MaskToPrefix $Values["mask"]) })
        if ($Values["gateway"] -ne "none") { [void]$n.Routes.Add(@{ NextHop = $Values["gateway"]; Store = $s }) }
    }
}

# No real pings: the addresses in $Global:PingReplies answer (address -> list of replies in ms, $null = no reply,
# one per attempt; the last one is repeated). Every ping is logged in Calls
$Global:PingReplies = @{}
${function:Send-RealPing} = ${function:Send-Ping}
function Send-Ping { param([Parameter(Position=0)][string]$Address, [int]$TimeoutMs = 1000)
    [void]$Global:Calls.Add("Ping $Address")
    $List = @($Global:PingReplies[$Address])
    if ($List.Count -eq 0) { return $null }
    $Time = $List[0]
    if ($List.Count -gt 1) { $Global:PingReplies[$Address] = $List[1..($List.Count - 1)] }
    return $Time
}
# DHCP release/renew (replaces the real one, which uses CIM): logged in Calls and applied to the mock state.
# Release removes the address and gateway. Renew returns $Global:DhcpRenewCode and on success (0) gives the
# adapter $Global:DhcpNewIP and $Global:DhcpNewGateway
$Global:DhcpRenewCode = 0; $Global:DhcpNewIP = "192.168.48.99"; $Global:DhcpNewGateway = "192.168.48.1"
${function:Invoke-RealDhcpLease} = ${function:Invoke-DhcpLease}
function Invoke-DhcpLease { param([Parameter(Position=0)][int]$InterfaceIndex, [Parameter(Position=1)][string]$Action)
    [void]$Global:Calls.Add("DHCP $Action $InterfaceIndex")
    $Alias = @($Global:Net.Keys | Where-Object { $Global:Net[$_].Index -eq $InterfaceIndex })[0]
    $n = $Global:Net[$Alias]
    if ($Action -eq "Release") { $n.Addresses.Clear(); $n.Routes.Clear(); return 0 }
    if ($Global:DhcpRenewCode -eq 0) {
        [void]$n.Addresses.Add(@{ IP = $Global:DhcpNewIP; Store = "ActiveStore"; Prefix = 24 })
        [void]$n.Routes.Add(@{ NextHop = $Global:DhcpNewGateway; Store = "ActiveStore" })
    }
    return $Global:DhcpRenewCode
}

# The tests check the English texts (the default language)
$UIText = Import-UIText -BaseDirectory (Join-Path (Split-Path $ScriptFile) "Languages") -Language "en-US"
$ConfigFile = $TestConfigFile
$MaxHistory = 5
$Global:ConfigData = $null
