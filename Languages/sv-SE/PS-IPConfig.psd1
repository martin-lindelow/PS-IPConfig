# Swedish user interface texts for PS-IPConfig.ps1
# {0}, {1} ... are replaced with values (PowerShell -f operator)
@{
    # Current IP at the top of every screen
    StatusHeading           = 'AKTUELL IP'
    AdapterMissing          = '(finns inte eller är inaktiverat)'
    TypeStatic              = 'Statisk'
    TypeGroup               = 'Grupp'

    # Column headers in the menus
    ColumnName              = 'Namn'
    ColumnType              = 'Typ'
    ColumnAddress           = 'IP-adress'
    ColumnCurrentIP         = 'Aktuell IP'
    ColumnGroup             = 'Grupp'
    ColumnLastUsed          = 'Senast använd'
    ColumnFavorite          = 'Favorit'
    ColumnAdapter           = 'Nätverkskort'
    ColumnOption            = 'Alternativ'
    ColumnPing              = 'Ping-adress'

    # Input and menus
    PressEnter              = 'Tryck [Enter] för att fortsätta'
    DefaultValueHint        = "(Standardvärde: '{0}')"
    ListHint                = ', flera separeras med kommatecken'
    OptionalHint            = '(lämna tomt för att hoppa över)'
    ClearHint               = "('-' = ingen)"
    CancelHint              = '(Q för att avbryta)'
    NothingEntered          = 'Ingen data inmatad. Försök igen.'
    InvalidFormat           = 'Ogiltigt format. Försök igen.'
    InvalidYesNo            = 'Ogiltigt val. Ange Y eller N.'
    DefaultMenuTitle        = 'Gör ett val:'
    Quit                    = 'Avsluta'
    Back                    = 'Tillbaka'
    Cancel                  = 'Avbryt'
    Done                    = 'Klar'
    NoItems                 = '(inga)'
    ChoiceOrQ               = '{0} eller Q'
    EnterChoice             = 'Ange ditt val ({0})'
    InvalidChoice           = 'Ogiltigt val. Försök igen.'

    # Start page
    MainTitle               = 'IP-konfigurationsmeny'
    ChooseAdapter           = 'Välj nätverkskort att konfigurera'
    ManageOption            = 'Hantera nätverkskort, favoriter och IP-historik'
    PingOption              = 'Test-ping (ändrar ingenting)'
    ToolsOption             = 'Nätverksverktyg (DNS-cache, DHCP, DNS-uppslag)'
    NoAdaptersAdded         = 'Inga nätverkskort är tillagda. Välj M för att lägga till.'
    RefreshOption           = 'Uppdatera aktuell IP'

    # Choose configuration for an adapter
    ConfigureTitle          = 'Konfigurera {0}'
    ChooseFavorite          = 'Välj favorit'
    ChooseFavoriteInGroup   = 'Välj favorit i {0}'
    FavoriteCountOne        = '1 favorit'
    FavoriteCountMany       = '{0} favoriter'
    HistoryCountOne         = '1 post'
    HistoryCountMany        = '{0} poster'
    EnterManualIP           = 'Ange IP-adress manuellt'
    ChooseFromHistory       = 'Välj från IP-historik ({0})'
    EnterSettingsFor        = "Ange inställningar för '{0}'."
    ManualIPName            = 'Manuell IP {0}'
    HistoryTitle            = 'IP-historik för {0}'
    ChoosePreviousSetting   = 'Välj tidigare IP-inställning'
    HistoryEntryName        = 'Historik {0}'
    IPInUse                 = "IP-adressen {0} används redan av kortet '{1}'."
    UseAnyway               = "Vill du ändå använda den på '{0}'?"
    # Disable, enable and restart an adapter (D/E in the favorite list)
    DisableAdapterOption    = 'Avaktivera nätverkskortet'
    RestartAdapterOption    = 'Starta om nätverkskortet (avaktivera och aktivera)'
    EnableAdapterOption     = 'Aktivera nätverkskortet'
    AdapterIsDisabled       = "Nätverkskortet '{0}' är avaktiverat."
    AdapterNotFound         = "Nätverkskortet '{0}' finns inte på datorn."
    Disabling               = 'Avaktiverar {0}...'
    Enabling                = 'Aktiverar {0}...'
    Restarting              = 'Startar om {0}...'
    AdapterDisabled         = "Nätverkskortet '{0}' avaktiverades."
    AdapterEnabled          = "Nätverkskortet '{0}' aktiverades."
    AdapterRestarted        = "Nätverkskortet '{0}' startades om."
    AdapterLinkWait         = 'Det kan ta några sekunder innan kortet har anslutning och en adress.'
    AdapterPowerError       = 'Ett fel inträffade:'

    # Applying a configuration
    Applying                = 'Tillämpar: {0} på {1}...'
    AppliedDhcp             = 'Inställningarna har tillämpats. IP-adress erhålls via DHCP.'
    AppliedStatic           = 'Inställningarna har tillämpats. Kortet har nu statisk IP.'
    UnknownConfigType       = "Okänd konfigurationstyp: '{0}'."
    ApplyError              = 'Ett fel inträffade vid tillämpning av inställningarna:'
    DhcpWait                = 'Det kan ta några sekunder innan kortet får en adress från DHCP-servern.'
    SaveAsFavoriteQuestion  = 'Vill du spara inställningen som favorit?'
    SettingStaticIP         = 'Ställer in statisk IP'
    InvalidSubnetMask       = "Ogiltig subnätmask: '{0}'"
    SetIP                   = 'Satt IP: {0}'
    SetGateway              = 'Satt Gateway: {0}'
    NoGateway               = 'Ingen Gateway angiven.'
    SetDNS                  = 'Satt DNS: {0}'
    NoDNS                   = 'Ingen DNS angiven, DNS återställd.'
    SettingDhcp             = 'Ställer in DHCP'
    DhcpSet                 = "Nätverkskort '{0}' är nu inställt på DHCP (Automatisk IP)."

    # Test ping (after a change, or P on the start page)
    TestPingQuestion        = 'Vill du göra en test-ping?'
    PingTitle               = 'Test-ping'
    ChoosePingAdapter       = 'Välj nätverkskort att testa'
    PingManualOption        = 'Ange en adress att pinga'
    PingFavoriteOption      = 'Välj bland favoriter'
    EnterPingAddress        = 'Ange adressen att pinga'
    Pinging                 = 'Pingar {0}...'
    PingReply               = 'Svar från {0}: {1} ms'
    PingNoReply             = 'Inget svar'
    PingResultOk            = 'Ping OK: {0} av {1} svar.'
    PingResultFailed        = 'Inget svar från {0}.'

    # Network tools (T on the start page)
    ToolsTitle              = 'Nätverksverktyg'
    ChooseTool              = 'Välj verktyg'
    ToolClearDns            = 'Töm DNS-cachen'
    ToolRenewDhcp           = 'Förnya DHCP-adressen'
    ToolDnsLookup           = 'DNS-uppslag'
    ToolError               = 'Ett fel inträffade:'
    DnsCacheCleared         = 'DNS-cachen har tömts.'
    ChooseDhcpAdapter       = 'Välj nätverkskort att förnya'
    NoDhcpAdapters          = 'Inget aktiverat nätverkskort använder DHCP.'
    ReleasingDhcp           = 'Släpper DHCP-adressen på {0}...'
    RenewingDhcp            = 'Begär en ny DHCP-adress på {0} (det kan ta en stund)...'
    DhcpRenewed             = "Ny adress på '{0}': {1}"
    DhcpRenewFailed         = "Ingen DHCP-adress kunde hämtas på '{0}' (felkod {1})."
    EnterLookupName         = 'Ange ett namn eller en IP-adress att slå upp'
    LookingUp               = 'Slår upp {0}...'
    LookupFailed            = 'Uppslaget misslyckades: {0}'
    LookupNoRecords         = 'Inga adresser hittades för {0}.'

    # Static IP input
    EnterIPAddress          = 'Ange IP-adress'
    EnterSubnetMask         = 'Ange subnätmask'
    EnterGateway            = 'Ange standard gateway'
    EnterDNS                = 'Ange DNS-server'
    GatewayInvalid          = 'Gatewayen måste ligga i samma subnät som IP-adressen och får inte vara samma adress.'

    # Favorites
    EnterFavoritePingAddress = 'Ange en adress för test-ping, annars föreslås gatewayen'
    EnterFavoriteName       = 'Ange namn för favoriten (t.ex. Kontor Statisk)'
    FavoriteNameTaken       = "Det finns redan en favorit med namnet '{0}'."
    ChooseGroup             = 'Välj grupp för favoriten'
    NoGroup                 = 'Ingen grupp'
    NewGroup                = 'Ny grupp'
    EnterGroupName          = 'Ange namn för den nya gruppen'
    FavoriteAdded           = "Favoriten '{0}' lades till."
    FavoriteAddedToGroup    = "Favoriten '{0}' lades till i gruppen '{1}'."
    FavoriteNotSaved        = 'Favoriten sparades inte.'
    FavoriteNotAdded        = 'Favoriten lades inte till.'
    EntrySummary            = 'IP: {0}  Mask: {1}  Gateway: {2}  DNS: {3}'
    EditBeforeSave          = 'Vill du ändra inställningarna innan de sparas?'
    EnterKeepsValue         = 'Tryck Enter för att behålla ett värde.'
    AlreadyFavorite         = "Inställningen finns redan som favoriten '{0}'."

    # Manage menu
    ManageTitle             = 'Hantera nätverkskort och favoriter'
    ManageSummary           = 'Nätverkskort: {0}   Favoriter: {1}   IP-historik: {2}'
    ChooseAction            = 'Välj åtgärd'
    MenuAddAdapter          = 'Lägg till nätverkskort'
    MenuRemoveAdapter       = 'Radera nätverkskort'
    MenuAddFavorite         = 'Lägg till favorit'
    MenuAddFavoriteFromHistory = 'Spara favorit från IP-historik'
    MenuRemoveFavorite      = 'Radera favorit'
    MenuRemoveHistory       = 'Radera från IP-historik'

    # Adapters
    AddAdapterTitle         = 'Lägg till nätverkskort'
    AddAdapterBody          = 'Välj vilka nätverkskort som ska visas i listan på startsidan.'
    ChooseNewAdapter        = 'Välj ett nätverkskort att lägga till'
    AddAllAdapters          = 'Lägg till alla (kortets namn som alias)'
    ReadingIP               = 'Läser in IP-adresser...'
    EnterAlias              = "Ange ett alias för '{0}'."
    AllAdaptersAdded        = 'Alla nätverkskort på systemet är redan tillagda.'
    AdapterAdded            = "Kortet '{0}' lades till med alias '{1}'."
    RemoveAdapterTitle      = 'Radera nätverkskort'
    NoAdaptersToRemove      = 'Inga kort är konfigurerade att radera.'
    ChooseAdapterToRemove   = 'Välj kort att radera'
    AdapterRemoved          = "Kortet '{0}' raderades från listan."

    # Add and remove favorites
    AddFavoriteTitle        = 'Lägg till ny favorit'
    ChooseConfigType        = 'Välj konfigurationstyp'
    TypeOptionDhcp          = 'DHCP (automatisk IP)'
    TypeOptionStatic        = 'Statisk IP'
    RemoveFavoriteTitle     = 'Radera favorit'
    NoFavoritesToRemove     = 'Inga favoriter finns att radera.'
    ChooseFavoriteToRemove  = 'Välj favorit att radera'
    ConfirmRemoveFavorite   = "Vill du radera favoriten '{0}'?"
    FavoriteRemoved         = "Favoriten '{0}' raderades."

    # History
    SaveFromHistoryTitle    = 'Spara favorit från IP-historik'
    ChooseEntryToSave       = 'Välj post att spara som favorit'
    HistoryEmpty            = 'Historiken är tom.'
    RemoveHistoryTitle      = 'Radera från IP-historik'
    RemoveAllHistory        = 'Radera hela historiken'
    ChooseEntryToRemove     = 'Välj post att radera'
    ConfirmRemoveAllHistory = 'Vill du radera hela historiken ({0})?'
    HistoryCleared          = 'Historiken rensades.'
    HistoryEntryRemoved     = 'Posten {0} ({1}) raderades från historiken.'

    # Configuration file
    WizardStarting          = "Konfigurationsfilen '{0}' hittades inte. Startar wizard..."
    ConfigSaved             = "Konfigurationen sparades till '{0}'."
    ConfigFileEmpty         = 'Filen är tom.'
    ConfigLoadError         = "Fel vid inläsning av konfigurationen '{0}'."
    ErrorDetail             = 'Fel: {0}'
    ConfigLoadHint          = 'Rätta filen, eller ta bort den för att starta wizarden igen.'
    ConfigSaveError         = "Ett fel uppstod vid sparande av konfigurationen '{0}': {1}"

    # Wizard
    WizardTitle             = 'Skapa konfiguration'
    WizardBody              = 'Scriptet hittade ingen konfigurationsfil. Följ instruktionerna för att skapa en ny fil'
    NoSystemAdapters        = 'Inga nätverkskort hittades på systemet.'
    AllAdaptersSelected     = 'Alla nätverkskort på systemet är redan valda.'
    WizardCancelled         = 'Konfiguration avbruten.'
    SelectAtLeastOne        = 'Välj minst ett nätverkskort.'
    WizardAdapterAdded      = "Nätverkskortet '{0}' med alias '{1}' lades till i listan."
    ExampleFavoriteName     = 'EXEMPEL - Statisk'
    AddExampleQuestion      = "Vill du lägga till '{0}' konfigurationen?"
    ExampleAdded            = 'Statisk EXEMPEL-konfiguration lades till.'
    ExampleSkipped          = 'Statisk EXEMPEL-konfiguration hoppades över.'
    WizardDone              = 'Du kan lägga till och radera kort och favoriter senare genom att välja M i menyn.'

    # Start as administrator
    NotAdmin                = 'Detta skript måste köras som administratör! Startar om...'
    AdminRestartFailed      = 'Kunde inte starta som administratör: {0}'
    WindowTitle             = 'PS-IPConfig {0} (Administratör)'

    # Language
    LanguageNotFound        = "Språket '{0}' finns inte, använder {1}."
}
