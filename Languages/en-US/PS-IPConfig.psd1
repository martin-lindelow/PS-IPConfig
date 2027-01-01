# English user interface texts for PS-IPConfig.ps1 (also used when no other language matches)
# {0}, {1} ... are replaced with values (PowerShell -f operator)
@{
    # Current IP at the top of every screen
    StatusHeading           = 'CURRENT IP'
    AdapterMissing          = '(missing or disabled)'
    TypeStatic              = 'Static'
    TypeGroup               = 'Group'

    # Column headers in the menus
    ColumnName              = 'Name'
    ColumnType              = 'Type'
    ColumnAddress           = 'IP address'
    ColumnCurrentIP         = 'Current IP'
    ColumnGroup             = 'Group'
    ColumnLastUsed          = 'Last used'
    ColumnFavorite          = 'Favorite'
    ColumnAdapter           = 'Network adapter'
    ColumnOption            = 'Option'
    ColumnPing              = 'Ping address'

    # Input and menus
    PressEnter              = 'Press [Enter] to continue'
    DefaultValueHint        = "(Default: '{0}')"
    ListHint                = ', separate multiple with commas'
    OptionalHint            = '(leave empty to skip)'
    ClearHint               = "('-' = none)"
    CancelHint              = '(Q to cancel)'
    NothingEntered          = 'Nothing entered. Please try again.'
    InvalidFormat           = 'Invalid format. Please try again.'
    InvalidYesNo            = 'Invalid choice. Enter Y or N.'
    DefaultMenuTitle        = 'Make a choice:'
    Quit                    = 'Quit'
    Back                    = 'Back'
    Cancel                  = 'Cancel'
    Done                    = 'Done'
    NoItems                 = '(none)'
    ChoiceOrQ               = '{0} or Q'
    EnterChoice             = 'Enter your choice ({0})'
    InvalidChoice           = 'Invalid choice. Please try again.'

    # Start page
    MainTitle               = 'IP configuration menu'
    ChooseAdapter           = 'Choose network adapter to configure'
    ManageOption            = 'Manage network adapters, favorites and IP history'
    PingOption              = 'Test ping (changes nothing)'
    ToolsOption             = 'Network tools (DNS cache, DHCP, DNS lookup)'
    NoAdaptersAdded         = 'No network adapters added. Choose M to add one.'
    RefreshOption           = 'Refresh the current IP'

    # Choose configuration for an adapter
    ConfigureTitle          = 'Configure {0}'
    ChooseFavorite          = 'Choose favorite'
    ChooseFavoriteInGroup   = 'Choose favorite in {0}'
    FavoriteCountOne        = '1 favorite'
    FavoriteCountMany       = '{0} favorites'
    HistoryCountOne         = '1 entry'
    HistoryCountMany        = '{0} entries'
    EnterManualIP           = 'Enter IP address manually'
    ChooseFromHistory       = 'Choose from IP history ({0})'
    EnterSettingsFor        = "Enter settings for '{0}'."
    ManualIPName            = 'Manual IP {0}'
    HistoryTitle            = 'IP history for {0}'
    ChoosePreviousSetting   = 'Choose previous IP setting'
    HistoryEntryName        = 'History {0}'
    IPInUse                 = "The IP address {0} is already used by the adapter '{1}'."
    UseAnyway               = "Do you want to use it on '{0}' anyway?"
    # Disable, enable and restart an adapter (D/E in the favorite list)
    DisableAdapterOption    = 'Disable the adapter'
    RestartAdapterOption    = 'Restart the adapter (disable and enable)'
    EnableAdapterOption     = 'Enable the adapter'
    AdapterIsDisabled       = "The adapter '{0}' is disabled."
    AdapterNotFound         = "The adapter '{0}' was not found on the computer."
    Disabling               = 'Disabling {0}...'
    Enabling                = 'Enabling {0}...'
    Restarting              = 'Restarting {0}...'
    AdapterDisabled         = "The adapter '{0}' was disabled."
    AdapterEnabled          = "The adapter '{0}' was enabled."
    AdapterRestarted        = "The adapter '{0}' was restarted."
    AdapterLinkWait         = 'It may take a few seconds before the adapter has a connection and an address.'
    AdapterPowerError       = 'An error occurred:'

    # Applying a configuration
    Applying                = 'Applying: {0} on {1}...'
    AppliedDhcp             = 'The settings have been applied. The IP address is obtained via DHCP.'
    AppliedStatic           = 'The settings have been applied. The adapter now has a static IP.'
    UnknownConfigType       = "Unknown configuration type: '{0}'."
    ApplyError              = 'An error occurred while applying the settings:'
    DhcpWait                = 'It may take a few seconds before the adapter gets an address from the DHCP server.'
    SaveAsFavoriteQuestion  = 'Do you want to save the setting as a favorite?'
    SettingStaticIP         = 'Setting static IP'
    InvalidSubnetMask       = "Invalid subnet mask: '{0}'"
    SetIP                   = 'IP set: {0}'
    SetGateway              = 'Gateway set: {0}'
    NoGateway               = 'No gateway given.'
    SetDNS                  = 'DNS set: {0}'
    NoDNS                   = 'No DNS given, DNS reset.'
    SettingDhcp             = 'Setting DHCP'
    DhcpSet                 = "Network adapter '{0}' now uses DHCP (automatic IP)."

    # Test ping (after a change, or P on the start page)
    TestPingQuestion        = 'Do you want to run a test ping?'
    PingTitle               = 'Test ping'
    ChoosePingAdapter       = 'Choose network adapter to test'
    PingManualOption        = 'Enter an address to ping'
    PingFavoriteOption      = 'Choose from favorites'
    EnterPingAddress        = 'Enter the address to ping'
    Pinging                 = 'Pinging {0}...'
    PingReply               = 'Reply from {0}: {1} ms'
    PingNoReply             = 'No reply'
    PingResultOk            = 'Ping OK: {0} of {1} replies.'
    PingResultFailed        = 'No reply from {0}.'

    # Network tools (T on the start page)
    ToolsTitle              = 'Network tools'
    ChooseTool              = 'Choose tool'
    ToolClearDns            = 'Clear the DNS cache'
    ToolRenewDhcp           = 'Renew the DHCP address'
    ToolDnsLookup           = 'DNS lookup'
    ToolError               = 'An error occurred:'
    DnsCacheCleared         = 'The DNS cache was cleared.'
    ChooseDhcpAdapter       = 'Choose network adapter to renew'
    NoDhcpAdapters          = 'No enabled network adapter uses DHCP.'
    ReleasingDhcp           = 'Releasing the DHCP address on {0}...'
    RenewingDhcp            = 'Requesting a new DHCP address on {0} (this may take a while)...'
    DhcpRenewed             = "New address on '{0}': {1}"
    DhcpRenewFailed         = "No DHCP address could be obtained on '{0}' (error code {1})."
    EnterLookupName         = 'Enter a name or IP address to look up'
    LookingUp               = 'Looking up {0}...'
    LookupFailed            = 'The lookup failed: {0}'
    LookupNoRecords         = 'No addresses found for {0}.'

    # Static IP input
    EnterIPAddress          = 'Enter IP address'
    EnterSubnetMask         = 'Enter subnet mask'
    EnterGateway            = 'Enter default gateway'
    EnterDNS                = 'Enter DNS server'
    GatewayInvalid          = 'The gateway must be in the same subnet as the IP address and must not be the same address.'

    # Favorites
    EnterFavoritePingAddress = 'Enter an address for the test ping, otherwise the gateway is suggested'
    EnterFavoriteName       = 'Enter a name for the favorite (e.g. Office static)'
    FavoriteNameTaken       = "A favorite named '{0}' already exists."
    ChooseGroup             = 'Choose group for the favorite'
    NoGroup                 = 'No group'
    NewGroup                = 'New group'
    EnterGroupName          = 'Enter a name for the new group'
    FavoriteAdded           = "The favorite '{0}' was added."
    FavoriteAddedToGroup    = "The favorite '{0}' was added to the group '{1}'."
    FavoriteNotSaved        = 'The favorite was not saved.'
    FavoriteNotAdded        = 'The favorite was not added.'
    EntrySummary            = 'IP: {0}  Mask: {1}  Gateway: {2}  DNS: {3}'
    EditBeforeSave          = 'Do you want to edit the settings before saving?'
    EnterKeepsValue         = 'Press Enter to keep a value.'
    AlreadyFavorite         = "The setting already exists as the favorite '{0}'."

    # Manage menu
    ManageTitle             = 'Manage network adapters and favorites'
    ManageSummary           = 'Network adapters: {0}   Favorites: {1}   IP history: {2}'
    ChooseAction            = 'Choose action'
    MenuAddAdapter          = 'Add network adapter'
    MenuRemoveAdapter       = 'Remove network adapter'
    MenuAddFavorite         = 'Add favorite'
    MenuAddFavoriteFromHistory = 'Save favorite from IP history'
    MenuRemoveFavorite      = 'Remove favorite'
    MenuRemoveHistory       = 'Remove from IP history'

    # Adapters
    AddAdapterTitle         = 'Add network adapter'
    AddAdapterBody          = 'Choose which network adapters to show in the list on the start page.'
    ChooseNewAdapter        = 'Choose a network adapter to add'
    AddAllAdapters          = 'Add all (the adapter name as alias)'
    ReadingIP               = 'Reading IP addresses...'
    EnterAlias              = "Enter an alias for '{0}'."
    AllAdaptersAdded        = 'All network adapters on the system have already been added.'
    AdapterAdded            = "The adapter '{0}' was added with the alias '{1}'."
    RemoveAdapterTitle      = 'Remove network adapter'
    NoAdaptersToRemove      = 'No adapters are configured to remove.'
    ChooseAdapterToRemove   = 'Choose adapter to remove'
    AdapterRemoved          = "The adapter '{0}' was removed from the list."

    # Add and remove favorites
    AddFavoriteTitle        = 'Add new favorite'
    ChooseConfigType        = 'Choose configuration type'
    TypeOptionDhcp          = 'DHCP (automatic IP)'
    TypeOptionStatic        = 'Static IP'
    RemoveFavoriteTitle     = 'Remove favorite'
    NoFavoritesToRemove     = 'There are no favorites to remove.'
    ChooseFavoriteToRemove  = 'Choose favorite to remove'
    ConfirmRemoveFavorite   = "Do you want to remove the favorite '{0}'?"
    FavoriteRemoved         = "The favorite '{0}' was removed."

    # History
    SaveFromHistoryTitle    = 'Save favorite from IP history'
    ChooseEntryToSave       = 'Choose entry to save as favorite'
    HistoryEmpty            = 'The history is empty.'
    RemoveHistoryTitle      = 'Remove from IP history'
    RemoveAllHistory        = 'Remove the whole history'
    ChooseEntryToRemove     = 'Choose entry to remove'
    ConfirmRemoveAllHistory = 'Do you want to remove the whole history ({0})?'
    HistoryCleared          = 'The history was cleared.'
    HistoryEntryRemoved     = 'The entry {0} ({1}) was removed from the history.'

    # Configuration file
    WizardStarting          = "The configuration file '{0}' was not found. Starting wizard..."
    ConfigSaved             = "The configuration was saved to '{0}'."
    ConfigFileEmpty         = 'The file is empty.'
    ConfigLoadError         = "Error loading the configuration '{0}'."
    ErrorDetail             = 'Error: {0}'
    ConfigLoadHint          = 'Fix the file, or delete it to start the wizard again.'
    ConfigSaveError         = "An error occurred while saving the configuration '{0}': {1}"

    # Wizard
    WizardTitle             = 'Create configuration'
    WizardBody              = 'No configuration file was found. Follow the instructions to create a new one'
    NoSystemAdapters        = 'No network adapters were found on the system.'
    AllAdaptersSelected     = 'All network adapters on the system are already selected.'
    WizardCancelled         = 'Configuration cancelled.'
    SelectAtLeastOne        = 'Choose at least one network adapter.'
    WizardAdapterAdded      = "The network adapter '{0}' with the alias '{1}' was added to the list."
    ExampleFavoriteName     = 'EXAMPLE - Static'
    AddExampleQuestion      = "Do you want to add the '{0}' configuration?"
    ExampleAdded            = 'Static EXAMPLE configuration added.'
    ExampleSkipped          = 'Static EXAMPLE configuration skipped.'
    WizardDone              = 'You can add and remove adapters and favorites later by choosing M in the menu.'

    # Start as administrator
    NotAdmin                = 'This script must be run as administrator! Restarting...'
    AdminRestartFailed      = 'Could not start as administrator: {0}'
    WindowTitle             = 'PS-IPConfig {0} (Administrator)'

    # Language
    LanguageNotFound        = "The language '{0}' is not available, using {1}."
}
