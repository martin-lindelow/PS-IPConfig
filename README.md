# PS-IPConfig

PowerShell-skript för snabb IPv4-konfigurering i Windows. Med en enkel meny växlar du ett nätverkskort mellan DHCP och sparade statiska IP-inställningar, utan att klicka dig igenom Kontrollpanelen.

Skriptet passar dig som ofta byter nät, till exempel när du kopplar upp dig mot PLC:er, switchar eller labbnät och växlar tillbaka till kontorsnätet.

## Funktioner

- **Favoriter**: spara DHCP- och statiska konfigurationer (IP, subnätmask, gateway, en eller flera DNS-servrar) med eget namn.
- **Grupper**: samla favoriter i egna undermenyer, t.ex. en per kontor eller kund.
- **Valda nätverkskort med alias**: bara de kort du valt visas, med aktuell IP-adress, typ (DHCP eller statisk) och gateway.
- **Manuell IP**: ange en IP-adress direkt utan att först skapa en favorit.
- **Historik**: de 5 senast tillämpade statiska inställningarna (även manuellt inmatade) sparas automatiskt och kan väljas igen eller sparas som favorit.
- **Aktuell IP alltid synlig**: överst på varje skärm. Den aktiva konfigurationen markeras i grönt, och adresser som redan används av ett annat kort i rött.
- **Wizard**: saknas konfigurationsfilen guidas du genom att skapa den vid första start.
- **Validering**: IP-adresser, subnätmasker och gateway (måste ligga i samma subnät som IP-adressen) kontrolleras innan något sparas.
- **Startar om som administratör**: körs skriptet utan adminrättigheter startar det om sig självt via UAC.

## Krav

- Windows 10/11 (eller Windows Server) med modulerna `NetAdapter`, `NetTCPIP` och `DnsClient` (ingår i Windows).
- Windows PowerShell 5.1 eller PowerShell 7+.
- Administratörsbehörighet (krävs för att ändra IP-inställningar).

## Installation

1. Ladda ner eller klona repot till en valfri mapp, t.ex. `C:\Script\PS-IPConfig`.
2. Om filen laddats ner från internet kan Windows blockera den. Avblockera den med:

   ```powershell
   Unblock-File .\PS-IPConfig.ps1
   ```

## Användning

Högerklicka på `PS-IPConfig.ps1` och välj **Kör med PowerShell**, eller starta från en PowerShell-prompt:

```powershell
powershell.exe -ExecutionPolicy Bypass -File .\PS-IPConfig.ps1
```

Tips: skapa en genväg med målet ovan (inklusive full sökväg) för att starta skriptet med ett dubbelklick.

### Parametrar

| Parameter | Beskrivning |
|-----------|-------------|
| `-NoClear` | Rensar inte skärmen mellan menyerna. Allt som skrivits ut ligger kvar, vilket underlättar felsökning. Följer med när skriptet startar om sig som administratör. |

```powershell
powershell.exe -ExecutionPolicy Bypass -File .\PS-IPConfig.ps1 -NoClear
```

### Första start

Finns ingen `Config.json` bredvid skriptet startar en wizard:

1. Välj ett eller flera nätverkskort i listan och ge dem ett alias (t.ex. *Kontor* eller *PLC-nät*). Välj `0` när du är klar.
2. Välj om exempelkonfigurationen *EXEMPEL - Statisk* ska läggas till. *Standard DHCP* läggs alltid till.

### Aktuell IP överst

Överst på alla skärmar, under rubriken *Aktuell IP*, visas de tillagda korten med aktuell IP-adress, typ (DHCP eller statisk) och gateway, så att du alltid ser läget. Kortet du arbetar med är markerat i grönt. Kort som saknas eller är inaktiverade visas som *(finns inte eller är inaktiverat)*.

```
--- AKTUELL IP ---
Kontor  192.168.1.100/24   Statisk  GW 192.168.1.1
Wi-Fi   192.168.48.20/22   DHCP     GW 192.168.48.1
```

### Startsidan

Skriptet startar direkt i listan över dina nätverkskort:

```
--- AKTUELL IP ---
Kontor  192.168.1.100/24   Statisk  GW 192.168.1.1
Wi-Fi   192.168.48.20/22   DHCP     GW 192.168.48.1

--- IP-KONFIGURATIONSMENY ---

Välj nätverkskort att konfigurera
------------------------------------
# Alias
- -----
1 Kontor
2 Wi-Fi
M. Hantera nätverkskort, favoriter och IP-historik
Q. Avsluta
------------------------------------
```

- **Siffra**: välj kort (se nästa avsnitt).
- **M**: öppnar hanteringsmenyn.
- **Q**: avslutar skriptet.

### Välj konfiguration

När du valt ett kort visas favoriterna. Raderna är färgmarkerade:

- **Grön**: kortets nuvarande inställning.
- **Röd**: IP-adressen används redan av ett annat kort. Väljer du den får du en varning som visar vilket kort det är, och du kan välja att avbryta. Samma kontroll görs för manuellt inmatade adresser.

```
Välj favorit
------------------------------------
# Namn                   Typ     IP-adress        Gateway     DNS
- ----                   ---     ---------        -------     ---
1 Standard DHCP          DHCP    -                -           -
2 EXEMPEL - Statisk      Statisk 192.168.1.100/24 192.168.1.1 8.8.8.8, 1.1.1.1
3 EXEMPEL - Utan gateway Statisk 192.168.0.10/24  -           -
4 Kontor Stockholm >     Grupp   2 favoriter
N. Ange IP-adress manuellt
H. Välj från IP-historik (2 poster)
Q. Tillbaka
------------------------------------
```

- **Siffra**: tillämpar favoriten direkt. Kortets nya IP visas en kort stund, sedan går skriptet tillbaka till startsidan. Blir det fel väntar skriptet på Enter så att du hinner läsa felet.
- **Grupp** (rad som slutar med `>`): öppnar gruppens favoriter, se *Grupper* nedan.
- **N**: ange IP-adress, subnätmask, gateway och DNS för hand (`Q` vid IP-adressen avbryter). Inställningen sparas i historiken.
- **H**: öppnar IP-historiken (visas bara när historiken har poster, se nedan).
- **Q**: tillbaka till startsidan.

### Grupper

Favoriter som har fältet `Group` i `Config.json` visas inte direkt i listan, utan samlas under en grupprad (`Kontor Stockholm >`). Favoriter utan grupp visas först, sedan grupperna i den ordning de först förekommer i filen. Grupperaden är grön om kortets nuvarande inställning finns i gruppen.

```
--- KONFIGURERA KONTOR (ETHERNET) > KONTOR STOCKHOLM ---

Välj favorit i Kontor Stockholm
------------------------------------
# Namn               Typ     IP-adress     Gateway   DNS
- ----               ---     ---------     -------   ---
1 Stockholm PLC      Statisk 10.10.1.50/24 -         -
2 Stockholm Switchar Statisk 10.10.2.50/24 10.10.2.1 8.8.8.8
Q. Tillbaka
------------------------------------
```

- **Siffra**: tillämpar favoriten.
- **Q**: tillbaka till favoritlistan.

`N` och `H` finns bara i favoritlistans översta nivå.

Gruppen väljs när du skapar en favorit, både via *Lägg till favorit* och när du sparar från historiken. Efter namnet visas:

```
Välj grupp för favoriten
------------------------------------
1 Ingen grupp
2 Kontor Stockholm
N. Ny grupp
Q. Avbryt
------------------------------------
```

- **Siffra**: ingen grupp, eller en befintlig grupp.
- **N**: ange namnet på en ny grupp. Finns gruppen redan (oavsett stora/små bokstäver) används den befintliga.
- **Q**: avbryter, favoriten sparas inte.

Gruppen kan också sättas eller ändras för hand med fältet `Group` i `Config.json` (se *Konfigurationsfilen*). En grupp finns så länge minst en favorit tillhör den. Gruppnamn jämförs utan hänsyn till stora/små bokstäver.

### IP-historik (H)

Historiken innehåller de senast tillämpade statiska inställningarna, senaste först, även manuellt inmatade. Kolumnen *Favorit* visar om inställningen redan finns som favorit. Raderna färgas på samma sätt som favoritlistan:

```
Välj tidigare IP-inställning
------------------------------------
# Senast använd    IP-adress        Gateway     DNS              Favorit
- -------------    ---------        -------     ---              -------
1 2026-12-02 14:10 10.10.0.5/24     -           8.8.8.8
2 2026-12-01 09:30 192.168.1.100/24 192.168.1.1 8.8.8.8, 1.1.1.1 EXEMPEL - Statisk
Q. Tillbaka
------------------------------------
```

- **Siffra**: tillämpar inställningen. Är den inte redan en favorit får du frågan om du vill spara den som favorit (se *Spara som favorit* nedan).
- **Q**: tillbaka till favoritlistan.

### Hanteringsmenyn (M)

| Val | Beskrivning |
|-----|-------------|
| 1. Lägg till nätverkskort | Välj ett kort på datorn och ge det ett alias. Kortet visas sedan på startsidan. |
| 2. Radera nätverkskort | Tar bort kortet från listan. Kortets IP-inställningar ändras inte. |
| 3. Lägg till favorit | Ny DHCP- eller statisk konfiguration. För statisk anger du först IP-inställningarna, sedan namn och grupp. |
| 4. Spara favorit från IP-historik | Välj en post i historiken, ändra den om du vill, ge den ett namn och välj grupp (se *Spara som favorit* nedan). Poster som redan är favoriter sparas inte igen. |
| 5. Radera favorit | Tar bort en sparad favorit (efter bekräftelse). Alla favoriter visas i en lista, med kolumnen *Grupp* om grupper används. |
| 6. Radera från IP-historik | Visar historiken. Välj en post för att radera den, eller `A` för att radera hela historiken (efter bekräftelse). |
| Q. Tillbaka | Tillbaka till startsidan. |

I alla menyer anger du siffran eller bokstaven för ditt val (stora eller små bokstäver) och `Q` för att gå tillbaka.

### Spara som favorit

När en post från historiken sparas som favorit, via `H` eller via hanteringsmenyn, visas dess inställningar först, och du får frågan om du vill ändra dem:

```
IP: 10.10.0.5  Mask: 255.255.255.0  Gateway: 10.10.0.1  DNS: 8.8.8.8
Vill du ändra inställningarna innan de sparas? (J/N): J
Tryck Enter för att behålla ett värde.
Ange IP-adress (Standardvärde: '10.10.0.5') (Q för att avbryta): 10.10.0.6
Ange subnätmask (Standardvärde: '255.255.255.0'):
Ange standard gateway (Standardvärde: '10.10.0.1') ('-' = ingen): -
Ange DNS-server, flera separeras med kommatecken (Standardvärde: '8.8.8.8') ('-' = ingen):
Ange namn för favoriten (t.ex. Kontor Statisk): PLC-labb
```

Därefter väljs grupp (se *Grupper*).

- **Enter** behåller värdet.
- **`-`** tar bort gateway eller DNS.
- **`Q`** vid IP-adressen avbryter utan att något sparas.

Historikposten själv ändras inte.

### Vad händer när en konfiguration tillämpas?

- **Statisk IP**: DHCP stängs av, befintliga IPv4-adresser och default gateway tas bort (både aktuella och sparade/persistenta inställningar), och den nya adressen, gatewayen och DNS-servrarna sätts. Inställningen sparas i historiken.
- **DHCP**: om kortet har statisk IP tas den bort och DHCP slås på. DNS ställs in på att hämtas automatiskt. Har kortet redan DHCP rörs adressen inte.

Inställningen gäller bara IPv4. IPv6 påverkas inte.

## Konfigurationsfilen

Inställningarna sparas i `Config.json` i samma mapp som skriptet (UTF-8). Filen kan redigeras för hand, men det enklaste är att använda hanteringsmenyn (`M`).

`Config.json` är personlig och ignoreras av git (se `.gitignore`). Vill du hoppa över wizarden kan du i stället kopiera [Config.example.json](Config.example.json) till `Config.json` och anpassa den. Kontrollera att `Name` för korten stämmer med `Get-NetAdapter`. Exempel:

```json
{
    "NetworkAdapters": [
        { "Name": "Ethernet", "Alias": "Kontor" }
    ],
    "FavoriteConfigurations": [
        { "Name": "Standard DHCP", "Type": "DHCP" },
        {
            "Name": "PLC-nät",
            "Type": "Static",
            "IPAddress": "192.168.0.10",
            "SubnetMask": "255.255.255.0",
            "Gateway": "",
            "DNSServer": "8.8.8.8, 1.1.1.1"
        },
        {
            "Name": "Stockholm PLC",
            "Group": "Kontor Stockholm",
            "Type": "Static",
            "IPAddress": "10.10.1.50",
            "SubnetMask": "255.255.255.0",
            "Gateway": "",
            "DNSServer": ""
        }
    ],
    "History": []
}
```

| Fält | Beskrivning |
|------|-------------|
| `NetworkAdapters[].Name` | Kortets namn i Windows (som i `Get-NetAdapter`). |
| `NetworkAdapters[].Alias` | Namnet som visas i menyn. |
| `FavoriteConfigurations[].Type` | `DHCP` eller `Static`. |
| `FavoriteConfigurations[].Group` | Valfri. Favoriter med samma gruppnamn visas i en egen undermeny. Utelämna eller lämna tom för att visa favoriten direkt i listan. |
| `IPAddress`, `SubnetMask` | Krävs för `Static`. Masken anges i punktformat, t.ex. `255.255.255.0`. |
| `Gateway` | Valfri. Lämna tom (`""`) om nätet saknar gateway. |
| `DNSServer` | En eller flera adresser separerade med kommatecken. Tom återställer DNS. |
| `History` | Hanteras automatiskt av skriptet (max 5 poster). |

Vill du börja om, ta bort `Config.json` så startar wizarden vid nästa körning.

## Felsökning

| Problem | Lösning |
|---------|---------|
| *"...cannot be loaded because running scripts is disabled on this system"* | Starta med `-ExecutionPolicy Bypass` (se Användning) eller kör `Unblock-File` på skriptet. |
| Ett kort visas som *(finns inte eller är inaktiverat)* och går inte att välja | Kortet är inaktiverat, har bytt namn, tagits bort eller är inte inkopplat (t.ex. en USB-adapter). Aktivera det, eller radera det och lägg till det igen via `M`. |
| *"Fel vid inläsning av konfigurationen"* | `Config.json` innehåller ogiltig JSON. Rätta filen eller ta bort den för att köra wizarden igen. |
| Tecken som å, ä och ö visas fel | Spara skriptet och `Config.json` som UTF-8 med BOM om du redigerar dem i en annan editor. |

## Tester

`Tests\Test-PSIPConfig.ps1` testar menyer, validering, config-hantering och tillämpning av DHCP/statisk IP. Alla nätverkscmdlets och all inmatning är mockade, så inga riktiga inställningar ändras och administratörsbehörighet behövs inte.

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Tests\Test-PSIPConfig.ps1
```

```powershell
pwsh.exe -NoProfile -File .\Tests\Test-PSIPConfig.ps1
```

## Licens

GNU General Public License v3.0, se [LICENSE](LICENSE).
