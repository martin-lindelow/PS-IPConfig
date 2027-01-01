# PS-IPConfig

[![Latest release](https://img.shields.io/github/v/release/martin-lindelow/PS-IPConfig)](https://github.com/martin-lindelow/PS-IPConfig/releases/latest)
[![Downloads](https://img.shields.io/github/downloads/martin-lindelow/PS-IPConfig/total)](https://github.com/martin-lindelow/PS-IPConfig/releases)
[![License: GPL v3](https://img.shields.io/badge/License-GPLv3-blue.svg)](LICENSE)
![PowerShell 5.1 | 7+](https://img.shields.io/badge/PowerShell-5.1%20%7C%207%2B-5391FE?logo=powershell&logoColor=white)
![Windows 10 | 11](https://img.shields.io/badge/Windows-10%20%7C%2011-0078D6)

PowerShell script for quick IPv4 configuration on Windows. A simple menu switches a network adapter between DHCP and saved static IP settings, without clicking through the Control Panel.

The script is made for anyone who changes networks often, for example when connecting to PLCs, switches or lab networks and then switching back to the office network.

## Features

- **Favorites**: save DHCP and static configurations (IP, subnet mask, gateway, one or more DNS servers) under your own name.
- **Groups**: collect favorites in submenus, e.g. one per office or customer.
- **Selected adapters with aliases**: only the adapters you choose are shown, with current IP address, type (DHCP or static) and gateway. Adapters can be disabled, enabled and restarted from the script.
- **Manual IP**: enter an IP address directly without creating a favorite first.
- **History**: the 5 most recently applied static settings (manual ones too) are saved automatically and can be reused or saved as favorites.
- **Current IP always visible**: at the top of every screen. The active configuration is highlighted in green, and addresses already used by another adapter in red.
- **Wizard**: if the configuration file is missing, a wizard guides you through creating it on first start.
- **Test ping**: after a change, or at any time with **P**, test the connection with a ping to the gateway or an address of your choice.
- **Network tools**: clear the DNS cache, renew an adapter's DHCP address and look up names with **T**.
- **Validation**: IP addresses, subnet masks and gateway (must be in the same subnet as the IP address) are checked before anything is saved.
- **Restarts as administrator**: when started without admin rights, the script restarts itself through UAC.
- **Languages**: English and Swedish, more can be added. The language follows Windows by default and can be chosen in the installer, with `-Language` or in `Config.json`.
- **Installer**: one file that downloads the script and the languages you choose, and creates shortcuts.

## Requirements

- Windows 10/11 (or Windows Server) with the `NetAdapter`, `NetTCPIP` and `DnsClient` modules (included in Windows).
- Windows PowerShell 5.1 or PowerShell 7+.
- Administrator rights (required to change IP settings).

## Installation

1. Download the installer **[Install-PSIPConfig.cmd](https://github.com/martin-lindelow/PS-IPConfig/releases/latest/download/Install-PSIPConfig.cmd)** from the latest release.
2. Move it to the folder where you want PS-IPConfig, e.g. `C:\Tools\PS-IPConfig`.
3. Double-click it. If Windows shows *Windows protected your PC*, choose **More info** and **Run anyway**.

The installer:

- downloads the latest version of the script, with English;
- lists the other available languages and suggests your Windows display language. If your language is missing, it shows how you can add it (see *Adding a language*);
- asks which language to use, if you installed more than one;
- creates a **PS-IPConfig** shortcut in the folder, and if you want in the Start menu and on the desktop. The shortcut has its own icon, starts the script as administrator and opens the window with a larger bold font (Consolas 20). To change the font or window size, right-click the window's title bar and choose **Properties**. The change is saved in the shortcut, until the installer is run again.

No administrator rights are needed to install, unless the folder requires it (e.g. `C:\Program Files`).

**Update or add languages**: run `Install-PSIPConfig.cmd` again. `Config.json` (your adapters, favorites and history) is never changed. Existing shortcuts in the Start menu and on the desktop are updated.

**Uninstall**: delete the folder and the shortcuts.

### Manual installation

Download or clone the repository. The script needs the `Languages` folder next to it (at least `Languages\en-US`). If the files were downloaded from the internet, Windows may block them. Unblock them with:

```powershell
Get-ChildItem -Recurse | Unblock-File
```

## Usage

Start the script with the **PS-IPConfig** shortcut, or from a PowerShell prompt:

```powershell
powershell.exe -ExecutionPolicy Bypass -File .\PS-IPConfig.ps1
```

The script needs administrator rights. If it is started without them, it restarts itself through UAC.

### Parameters

| Parameter | Description |
|-----------|-------------|
| `-NoClear` | Does not clear the screen between menus. Everything printed stays visible, which helps when troubleshooting. Kept when the script restarts as administrator. |
| `-Language` | User interface language, e.g. `en-US` or `sv-SE`. See *Language* below. Kept when the script restarts as administrator. |

```powershell
powershell.exe -ExecutionPolicy Bypass -File .\PS-IPConfig.ps1 -NoClear
```

### Language

The user interface is available in English (`en-US`) and Swedish (`sv-SE`). The language files are in the `Languages` folder, one folder per language. The language is chosen in this order:

1. The `-Language` parameter (the installer adds it to the shortcut if you choose another language than your Windows display language).
2. `"Language"` in `Config.json`, e.g. `"Language": "sv-SE"`.
3. The Windows display language.

A language matches other regions of the same language too (e.g. `sv-FI` uses `sv-SE`). If no language matches, English is used. Texts that are missing in a language are shown in English.

```powershell
powershell.exe -ExecutionPolicy Bypass -File .\PS-IPConfig.ps1 -Language sv-SE
```

Menu letters (`Q`, `M`, `N`, `H`, `A`) and yes/no answers (`Y`/`N`) are the same in all languages.

### Adding a language

Translations are very welcome as pull requests!

1. Copy `Languages\en-US\PS-IPConfig.psd1` to a folder named after the language, e.g. `Languages\de-DE\PS-IPConfig.psd1`. Use the code that Windows uses for the language (`Get-Culture` or `$PSUICulture` shows it).
2. Translate the texts between the quotes. Keep `{0}`, `{1}` ... as they are, they are replaced with values. Do not change the names to the left of `=`.
3. Save the file as UTF-8 with BOM.
4. Try it with `-Language de-DE`, and run the tests (see *Tests*). They check that all language files have the same texts and placeholders.
5. Open a pull request. When it is merged into `main`, the installer offers the language right away, no new release needed.

### First start

If there is no `Config.json` next to the script, a wizard starts:

1. Choose one or more network adapters in the list and give each an alias (e.g. *Office* or *PLC network*). Choose `0` when you are done, or **A** to add all the remaining adapters with the adapter name as alias.
2. Choose whether to add the example configuration *EXAMPLE - Static*. *Standard DHCP* is always added.
3. A summary is shown. Press Enter to go to the start page.

### Current IP at the top

At the top of every screen, under the heading *Current IP*, the added adapters are listed with current IP address, type (DHCP or static) and gateway, so you always see the current state. If an adapter has a static IP that matches a favorite (same IP address and subnet mask), the favorite's name is shown last on the line. If several favorites match, the first one is shown with the number of others, e.g. *Office (+1)*. The adapter you are working with is highlighted in green. Adapters that are missing or disabled are shown as *(missing or disabled)*.

The current IP is read when a menu is shown. If it changes while a menu is waiting, e.g. when an adapter gets an address from the DHCP server a few seconds after you chose DHCP, choose **R** on the start page or in the favorite list to update it (on the start page, just Enter does the same).

```
--- CURRENT IP ---
Office  192.168.1.100/24   Static   GW 192.168.1.1     EXAMPLE - Static
Wi-Fi   192.168.48.20/22   DHCP     GW 192.168.48.1
```

### Start page

The script starts directly in the list of your network adapters:

```
--- CURRENT IP ---
Office  192.168.1.100/24   Static   GW 192.168.1.1     EXAMPLE - Static
Wi-Fi   192.168.48.20/22   DHCP     GW 192.168.48.1

--- IP CONFIGURATION MENU ---

Choose network adapter to configure
------------------------------------
# Alias
- -----
1 Office
2 Wi-Fi
M. Manage network adapters, favorites and IP history
P. Test ping (changes nothing)
T. Network tools (DNS cache, DHCP, DNS lookup)
R. Refresh the current IP
Q. Quit
------------------------------------
```

- **Number**: choose an adapter (see the next section). Disabled adapters can also be chosen, to enable them (see *Disable, enable and restart an adapter*).
- **M**: opens the manage menu.
- **P**: a ping menu that tests the connection without changing anything (see *Ping without changing anything* below).
- **T**: network tools: clear the DNS cache, renew the DHCP address and DNS lookup (see *Network tools* below).
- **R** or only Enter: shows the page again with the current IP.
- **Q**: quits the script.

### Choose configuration

When you have chosen an adapter, the favorites are shown. The rows are color-coded:

- **Green**: the adapter's current setting (for static IP: the same IP address and subnet mask).
- **Red**: the IP address is already used by another adapter. If you choose it, a warning shows which adapter it is, and you can cancel. The same check is made for manually entered addresses.

```
Choose favorite
------------------------------------
# Name                   Type    IP address       Gateway     DNS
- ----                   ----    ----------       -------     ---
1 Standard DHCP          DHCP    -                -           -
2 EXAMPLE - Static       Static  192.168.1.100/24 192.168.1.1 8.8.8.8, 1.1.1.1
3 EXAMPLE - No gateway   Static  192.168.0.10/24  -           -
4 Stockholm office >     Group   2 favorites
N. Enter IP address manually
H. Choose from IP history (2 entries)
D. Disable the adapter
E. Restart the adapter (disable and enable)
R. Refresh the current IP
Q. Back
------------------------------------
```

- **Number**: applies the favorite directly. The adapter's new IP is shown and you are asked about a test ping (see *Test ping* below), then the script returns to the start page. If something goes wrong, the script waits for Enter so you can read the error.
- **Group** (row ending with `>`): opens the group's favorites, see *Groups* below.
- **N** or only Enter: enter IP address, subnet mask, gateway and DNS by hand (`Q` at the IP address cancels). The setting is saved in the history.
- **H**: opens the IP history (only shown when the history has entries, see below).
- **D** / **E**: disables or restarts the adapter (see *Disable, enable and restart an adapter* below).
- **R**: shows the list again with the current IP.
- **Q**: back to the start page.

### Disable, enable and restart an adapter (D/E)

In the favorite list of an adapter:

- **D**: disables the adapter right away (no question). The adapter is still shown on the start page, as *(missing or disabled)* in the status.
- **E**: restarts the adapter, i.e. disables and enables it again in one step (`Restart-NetAdapter`). Useful when an adapter has got stuck, e.g. without an address from the DHCP server.

If you choose a disabled adapter on the start page, only **E. Enable the adapter** is available, since no IP settings can be made on a disabled adapter:

```
--- CONFIGURE OFFICE (ETHERNET) ---

The adapter 'Office' is disabled.

Choose action
------------------------------------
E. Enable the adapter
Q. Back
------------------------------------
```

After enabling or restarting, it takes a few seconds before the adapter has a connection and an address. You are asked about a test ping (see *Test ping* below), then the script returns to the start page. An adapter that is no longer on the computer gives a message and you return to the start page.

Note that disabling the adapter you are connected through (e.g. via Remote Desktop or VPN) breaks the connection. **E** enables the adapter again by itself.

Favorites with the `Group` field in `Config.json` are not shown directly in the list, but collected under a group row (`Stockholm office >`). Favorites without a group are listed first, then the groups in the order they first appear in the file. A group row is green if the adapter's current setting is in that group.

```
--- CONFIGURE OFFICE (ETHERNET) > STOCKHOLM OFFICE ---

Choose favorite in Stockholm office
------------------------------------
# Name               Type    IP address    Gateway   DNS
- ----               ----    ----------    -------   ---
1 Stockholm PLC      Static  10.10.1.50/24 -         -
2 Stockholm switches Static  10.10.2.50/24 10.10.2.1 8.8.8.8
N. Enter IP address manually
R. Refresh the current IP
Q. Back
------------------------------------
```

- **Number**: applies the favorite.
- **N** or only Enter: enter the IP address manually, e.g. if the address you were looking for is not saved in the group.
- **R**: shows the group again with the current IP.
- **Q**: back to the favorite list.

`H`, `D` and `E` are only available at the top level of the favorite list.

The group is chosen when you create a favorite, both with *Add favorite* and when saving from the history. After the name, this is shown:

```
Choose group for the favorite
------------------------------------
1 No group
2 Stockholm office
N. New group
Q. Cancel
------------------------------------
```

- **Number**: no group, or an existing group. Just Enter chooses *No group*.
- **N**: enter the name of a new group. If the group already exists (regardless of upper/lower case), the existing one is used.
- **Q**: cancels, the favorite is not saved.

The group can also be set or changed by hand with the `Group` field in `Config.json` (see *Configuration file*). A group exists as long as at least one favorite belongs to it. Group names are compared without regard to upper/lower case.

### IP history (H)

The history contains the most recently applied static settings, most recent first, manual ones too. The *Favorite* column shows whether the setting already exists as a favorite. The rows are colored the same way as the favorite list:

```
Choose previous IP setting
------------------------------------
# Last used        IP address       Gateway     DNS              Favorite
- ---------        ----------       -------     ---              --------
1 2026-12-02 14:10 10.10.0.5/24     -           8.8.8.8
2 2026-12-01 09:30 192.168.1.100/24 192.168.1.1 8.8.8.8, 1.1.1.1 EXAMPLE - Static
Q. Back
------------------------------------
```

- **Number**: applies the setting. If it is not already a favorite, you are asked whether to save it as one (see *Save as favorite* below).
- **Q**: back to the favorite list.

### Manage menu (M)

| Option | Description |
|--------|-------------|
| 1. Add network adapter | Choose an adapter on the computer and give it an alias. The adapter is then shown on the start page. **A** adds all adapters not yet added, with the adapter name as alias. |
| 2. Remove network adapter | Removes the adapter from the list. The adapter's IP settings are not changed. |
| 3. Add favorite | New DHCP or static configuration. For static, you enter the IP settings first. Then an optional address for the test ping, the name and the group. |
| 4. Save favorite from IP history | Choose a history entry, edit it if you like, give it a name and choose a group (see *Save as favorite* below). Entries that are already favorites are not saved again. |
| 5. Remove favorite | Removes a saved favorite (after confirmation). All favorites are shown in one list, with a *Group* column if groups are used. |
| 6. Remove from IP history | Shows the history. Choose an entry to remove it, or `A` to remove the whole history (after confirmation). |
| Q. Back | Back to the start page. |

In all menus you enter the number or letter of your choice (upper or lower case) and `Q` to go back. Yes/no questions are answered with `Y` or `N`.

### Save as favorite

When a history entry is saved as a favorite, with `H` or from the manage menu, its settings are shown first and you are asked whether to edit them:

```
IP: 10.10.0.5  Mask: 255.255.255.0  Gateway: 10.10.0.1  DNS: 8.8.8.8
Do you want to edit the settings before saving? (Y/N): Y
Press Enter to keep a value.
Enter IP address (Default: '10.10.0.5') (Q to cancel): 10.10.0.6
Enter subnet mask (Default: '255.255.255.0'):
Enter default gateway (Default: '10.10.0.1') ('-' = none): -
Enter DNS server, separate multiple with commas (Default: '8.8.8.8') ('-' = none):
Enter an address for the test ping, otherwise the gateway is suggested (leave empty to skip): 10.10.0.20
Enter a name for the favorite (e.g. Office static): PLC lab
```

Then the group is chosen (see *Groups*).

- **Enter** keeps the value.
- **`-`** removes the gateway or DNS.
- **`Q`** at the IP address cancels without saving anything.

The history entry itself is not changed.

### What happens when a configuration is applied?

- **Static IP**: DHCP is disabled, existing IPv4 addresses and the default gateway are removed (both current and saved/persistent settings), and the new address, gateway and DNS servers are set. The setting is saved in the history.
- **DHCP**: if the adapter has a static IP, it is removed and DHCP is enabled. DNS is set to be obtained automatically. If the adapter already uses DHCP, the address is not touched.
- **Unplugged adapter** (no cable or no network): Windows does not save a static address made with `New-NetIPAddress` on an unplugged adapter, so the address, mask, gateway and DHCP setting are set with `netsh` instead. The result is the same, and the setting applies when the cable is connected.

Only IPv4 is affected. IPv6 is not changed.

### Test ping

When a configuration has been applied, you are asked whether to test it with a ping:

```
Do you want to run a test ping? (Y/N) (Default: 'Y'):
Enter the address to ping (Default: '10.10.1.1'):

Pinging 10.10.1.1...
No reply
Reply from 10.10.1.1: 2 ms
Reply from 10.10.1.1: 1 ms
Reply from 10.10.1.1: 1 ms
Ping OK: 3 of 4 replies.
```

- **Suggested address**: the favorite's `PingAddress`, otherwise the gateway. `PingAddress` is asked for when you create a favorite (leave it empty to use the gateway), or can be set in `Config.json`. With DHCP, the gateway the adapter has right now.
- **Default answer**: `Y` if there is an address to suggest, otherwise `N`. Just Enter gives the default.
- **Address**: Enter uses the suggested address, or type another one. If nothing is suggested, an empty address skips the ping.
- **Result**: 4 pings, about one per second. A new static IP can take a second or two before it works, so a few missing replies at the start are normal. The result stays on the screen until you press Enter.

No ping is offered if applying the configuration failed.

### Ping without changing anything (P)

**P** on the start page opens a ping menu. Nothing is changed on the adapters:

```
Choose network adapter to test
------------------------------------
# Alias  Ping address
- -----  ------------
1 Office 10.10.1.1
2 Wi-Fi  192.168.48.1
N. Enter an address to ping
F. Choose from favorites
Q. Back
------------------------------------
```

- **Number**: pings the address in the *Ping address* column: the `PingAddress` of a favorite that is active on the adapter, otherwise the adapter's gateway.
- **N** or only Enter: enter the address to ping.
- **F**: the same favorite list as when changing IP (with groups), with a *Ping address* column. Only shown when there are favorites. When you choose a favorite, its IP address and subnet mask are shown on a screen of their own, so you can see what the address should look like, and you are asked for the address to ping. Enter pings the favorite's `PingAddress`, otherwise its gateway:

  ```
  --- TEST PING > STOCKHOLM PLC ---
  IP: 10.10.1.50  Mask: 255.255.255.0  Gateway: -  DNS: -

  Enter the address to ping (Default: '10.10.1.1') (Q to cancel):
  ```
- **Q**: back to the start page.

The result is the same as above. After Enter you are back on the start page. If there is nothing to ping (*Ping address* is `-`), the address is asked for; `Q` or an empty address goes back to the ping menu.

### Network tools (T)

**T** on the start page opens the network tools:

```
Choose tool
------------------------------------
1 Clear the DNS cache
2 Renew the DHCP address
3 DNS lookup
Q. Back
------------------------------------
```

- **1 Clear the DNS cache**: the same as `ipconfig /flushdns`. Useful when a name still points to an old address.
- **2 Renew the DHCP address**: the same as `ipconfig /release` and `ipconfig /renew`, for one adapter. Only enabled adapters that use DHCP are listed. The address is released and a new one is requested, which can take a while if no DHCP server answers. The new address is shown and you are asked about a test ping to the gateway (see *Test ping* above).
- **3 DNS lookup**: enter a name (e.g. `plc01.example.local`) to see its IPv4 and IPv6 addresses, or an IP address to see its name. `Q` or only Enter goes back.

  ```
  Looking up www.example.com...
  CNAME  www.example.com -> edge.example.net
  A      edge.example.net -> 93.184.216.34
  ```
- **Q**: back to the start page.

After a tool has done something, you are back on the start page with the current IP. If something goes wrong, the error is shown and the script waits for Enter.

The settings are stored in `Config.json` in the same folder as the script (UTF-8). The file can be edited by hand, but the easiest way is to use the manage menu (`M`).

`Config.json` is personal and ignored by git (see `.gitignore`). To skip the wizard, copy [Config.example.json](Config.example.json) to `Config.json` and adjust it. Make sure the adapters' `Name` matches `Get-NetAdapter`. Example:

```json
{
    "NetworkAdapters": [
        { "Name": "Ethernet", "Alias": "Office" }
    ],
    "FavoriteConfigurations": [
        { "Name": "Standard DHCP", "Type": "DHCP" },
        {
            "Name": "PLC network",
            "Type": "Static",
            "IPAddress": "192.168.0.10",
            "SubnetMask": "255.255.255.0",
            "Gateway": "",
            "DNSServer": "8.8.8.8, 1.1.1.1"
        },
        {
            "Name": "Stockholm PLC",
            "Group": "Stockholm office",
            "Type": "Static",
            "IPAddress": "10.10.1.50",
            "SubnetMask": "255.255.255.0",
            "Gateway": "",
            "DNSServer": "",
            "PingAddress": "10.10.1.1"
        }
    ],
    "History": []
}
```

| Field | Description |
|-------|-------------|
| `Language` | Optional. User interface language, e.g. `sv-SE` (see *Language*). |
| `NetworkAdapters[].Name` | The adapter's name in Windows (as in `Get-NetAdapter`). |
| `NetworkAdapters[].Alias` | The name shown in the menu. |
| `FavoriteConfigurations[].Type` | `DHCP` or `Static`. |
| `FavoriteConfigurations[].Group` | Optional. Favorites with the same group name are shown in their own submenu. Omit or leave empty to show the favorite directly in the list. |
| `IPAddress`, `SubnetMask` | Required for `Static`. The mask is given in dotted format, e.g. `255.255.255.0`. |
| `Gateway` | Optional. Leave empty (`""`) if the network has no gateway. |
| `DNSServer` | One or more addresses separated by commas. Empty resets DNS. |
| `PingAddress` | Optional. IPv4 address suggested for the test ping after the favorite is applied, e.g. a PLC. Asked for when the favorite is created. Without it the gateway is suggested. |
| `History` | Managed automatically by the script (max 5 entries). |

To start over, delete `Config.json` and the wizard starts on the next run.

## Troubleshooting

| Problem | Solution |
|---------|----------|
| *"Windows protected your PC"* when starting the installer | Windows warns about files downloaded from the internet. Choose **More info** and **Run anyway**. |
| *"Could not find a release of PS-IPConfig on GitHub"* | The installer could not reach GitHub. Check the internet connection (and proxy), and try again. |
| *"...cannot be loaded because running scripts is disabled on this system"* | Start with `-ExecutionPolicy Bypass` (see Usage) or run `Unblock-File` on the script. |
| *"The language files are missing"* | The `Languages` folder is missing next to the script. Run the installer again. |
| An adapter is shown as *(missing or disabled)* | The adapter is disabled, renamed or removed (e.g. an unplugged USB adapter). Choose it on the start page and **E** to enable it. If it is not found on the computer, remove it and add it again with `M`. |
| *"Inconsistent parameters PolicyStore PersistentStore and Dhcp Enabled"* | Happened in version 1.2.0 and earlier when a static IP was set on an unplugged adapter. Fixed: unplugged adapters are now set with `netsh`. Choose the setting again; the leftover address from the failed attempt is removed. |
| Renewing the DHCP address gives *error code 82* | No DHCP server answered. Check the cable and that the network has a DHCP server. The adapter may have a 169.254.x.x address until it gets one. |
| *"Error loading the configuration"* | `Config.json` contains invalid JSON. Fix the file or delete it to run the wizard again. |
| Non-ASCII characters (e.g. å, ä, ö) are shown incorrectly | Save the script and `Config.json` as UTF-8 with BOM if you edit them in another editor. |

## Tests

`Tests\Test-PSIPConfig.ps1` tests menus, validation, configuration handling and applying DHCP/static IP. All network cmdlets and all input are mocked, so no real settings are changed and administrator rights are not needed.

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Tests\Test-PSIPConfig.ps1
```

```powershell
pwsh.exe -NoProfile -File .\Tests\Test-PSIPConfig.ps1
```

`Tests\Test-Installer.ps1` tests `Install-PSIPConfig.cmd` in a temporary folder. GitHub is mocked, so nothing is downloaded.

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Tests\Test-Installer.ps1
```

## Releases

New versions are published as GitHub releases. The routine is described in [RELEASING.md](RELEASING.md).

## License

GNU General Public License v3.0, see [LICENSE](LICENSE).
