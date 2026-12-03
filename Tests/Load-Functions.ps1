# Loads all functions from PS-IPConfig.ps1 (without running the main code) plus mocks for
# Read-Host and the network cmdlets. Dot-sourced by the test scripts.
param([string]$ScriptFile, [string]$TestConfigFile)

# --- Mocks ----------------------------------------------------------------
$Global:InputQueue = New-Object System.Collections.Queue
$Global:Calls = New-Object System.Collections.ArrayList
$Global:Net = @{}   # Alias -> @{ Dhcp; Addresses (list of @{IP;Store}); Routes (list of @{NextHop;Store}); Dns }

function Global:Set-Inputs { param([string[]]$Values) $Global:InputQueue.Clear(); foreach ($v in $Values) { $Global:InputQueue.Enqueue($v) } }
function Global:Read-Host { param([Parameter(Position=0)]$Prompt)
    if ($Global:InputQueue.Count -eq 0) { throw "INPUT QUEUE EMPTY at prompt: $Prompt" }
    $Value = [string]$Global:InputQueue.Dequeue()
    $Global:LastPrompt = "$Prompt"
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

function Global:New-NetMock { param($Alias, $Dhcp = "Enabled", $IP = $null, $Gateway = $null, [string[]]$Stores = @("ActiveStore"), $Prefix = $null)
    $a = New-Object System.Collections.ArrayList; $r = New-Object System.Collections.ArrayList
    if ($IP) { foreach ($s in $Stores) { [void]$a.Add(@{ IP = $IP; Store = $s; Prefix = $Prefix }) } }
    if ($Gateway) { foreach ($s in $Stores) { [void]$r.Add(@{ NextHop = $Gateway; Store = $s }) } }
    $Global:Net[$Alias] = @{ Dhcp = $Dhcp; Addresses = $a; Routes = $r; Dns = @() }
}

function Global:Get-NetAdapter { [CmdletBinding()] param()
    foreach ($k in ($Global:Net.Keys | Sort-Object)) { [PSCustomObject]@{ Name = $k; Status = "Up" } }
    [PSCustomObject]@{ Name = "Ghost"; Status = "Not Present" }
}
function Global:Get-NetIPInterface { [CmdletBinding()] param($InterfaceAlias, $AddressFamily)
    if (-not $Global:Net.ContainsKey($InterfaceAlias)) { throw "No interface $InterfaceAlias" }
    [PSCustomObject]@{ InterfaceAlias = $InterfaceAlias; Dhcp = $Global:Net[$InterfaceAlias].Dhcp }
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
    foreach ($Key in $Global:Net.Keys) {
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

# The tests check the English texts (the default language)
$UIText = Import-UIText -BaseDirectory (Join-Path (Split-Path $ScriptFile) "Languages") -Language "en-US"
$ConfigFile = $TestConfigFile
$MaxHistory = 5
$Global:ConfigData = $null
