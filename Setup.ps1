#Requires -Version 5.1
<#
  BrowserThingz  -  install private browsers + harden/debloat the rest.

  Interactive:   irm https://raw.githubusercontent.com/khan-debug/BrowserThingz/refs/heads/main/Setup.ps1 | iex
  Local file:    powershell -ExecutionPolicy Bypass -File .\Setup.ps1
  Unattended:    & ([scriptblock]::Create((irm <raw url>))) -Install LibreWolf,Tor -Debloat Brave,Firefox -WipeOnClose
                 .\Setup.ps1 -Install all -Debloat all -NoExtensions
                 .\Setup.ps1 -Status      /      .\Setup.ps1 -Undo
                 .\Setup.ps1 -Debloat all -PasswordManager KeePassXC     (Bitwarden | ProtonPass | 1Password | KeePassXC | None)

  Names: LibreWolf Helium Tor Mullvad Zen Ungoogled Vivaldi Brave Firefox Chrome   (Debloat also: Edge)
#>
param(
    [string[]]$Install,
    [string[]]$Debloat,
    [switch]$WipeOnClose,    # unattended: wipe browsing data on every close (Brave, Vivaldi, Firefox, Zen). Default = stay signed in
    [switch]$NoExtensions,   # unattended: skip privacy extensions
    [switch]$Undo,
    [switch]$Status,
    [string]$PasswordManager = "Bitwarden"   # unattended: Bitwarden | ProtonPass | 1Password | KeePassXC | None
)

$ScriptUrl = "https://raw.githubusercontent.com/khan-debug/BrowserThingz/refs/heads/main/Setup.ps1"

# ---------- admin check (relaunch elevated; uses 'return', NOT 'exit', so the calling shell is never closed) ----------
$id = [Security.Principal.WindowsIdentity]::GetCurrent()
if (-not ([Security.Principal.WindowsPrincipal]$id).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Host "Need admin. Relaunching elevated..." -ForegroundColor Yellow
    $fwd = @()
    if ($Install)      { $fwd += "-Install " + ($Install -join ',') }
    if ($Debloat)      { $fwd += "-Debloat " + ($Debloat -join ',') }
    if ($WipeOnClose)  { $fwd += "-WipeOnClose" }
    if ($NoExtensions) { $fwd += "-NoExtensions" }
    if ($Undo)         { $fwd += "-Undo" }
    if ($Status)       { $fwd += "-Status" }
    if ($PSBoundParameters.ContainsKey('PasswordManager')) { $fwd += "-PasswordManager $PasswordManager" }
    $fwdStr = $fwd -join ' '
    if ($PSCommandPath) {
        $a = "-NoExit -NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" $fwdStr"
    } else {
        $a = "-NoExit -NoProfile -ExecutionPolicy Bypass -Command `"[Net.ServicePointManager]::SecurityProtocol='Tls12'; & ([scriptblock]::Create((irm '$ScriptUrl'))) $fwdStr`""
    }
    Start-Process powershell -Verb RunAs -ArgumentList $a
    return
}

[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$script:Auto    = [bool]($Install -or $Debloat -or $Undo -or $Status)
$script:LogFile = Join-Path $env:TEMP ("BrowserThingz-{0:yyyyMMdd-HHmmss}.log" -f (Get-Date))
try { Start-Transcript -Path $script:LogFile -Force | Out-Null } catch { }
$script:BackupDir = $null
$script:BackedUp  = @{}
$script:AppNames  = @()

# =====================================================================
#  DATA  (edit here)
# =====================================================================

# ---- apps that can be installed (winget id / choco id; $null = not available there) ----
$Apps = [ordered]@{
    LibreWolf = @{ Name = "LibreWolf";         Group = "Private";  Winget = "LibreWolf.LibreWolf";        Choco = "librewolf";          Pattern = "LibreWolf*";            Paths = @("$env:ProgramFiles\LibreWolf\librewolf.exe") }
    Helium    = @{ Name = "Helium";            Group = "Private";  Winget = "ImputNet.Helium";            Choco = $null;                Pattern = "Helium*";               Paths = @() }   # winget ID unverified; GitHub fallback exists
    Tor       = @{ Name = "Tor Browser";       Group = "Private";  Winget = "TorProject.TorBrowser";      Choco = "tor-browser";        Pattern = "Tor Browser*";          Paths = @("$env:USERPROFILE\Desktop\Tor Browser\Browser\firefox.exe") }
    Mullvad   = @{ Name = "Mullvad Browser";   Group = "Private";  Winget = "MullvadVPN.MullvadBrowser"; Choco = "mullvad-browser";    Pattern = "Mullvad Browser*";      Paths = @() }
    Zen       = @{ Name = "Zen Browser";       Group = "Private";  Winget = "Zen-Team.Zen-Browser";       Choco = "zen-browser";        Pattern = "Zen Browser*";          Paths = @("$env:ProgramFiles\Zen Browser\zen.exe") }
    Ungoogled = @{ Name = "Ungoogled Chromium"; Group = "Private"; Winget = "eloston.ungoogled-chromium"; Choco = "ungoogled-chromium"; Pattern = "*Ungoogled*Chromium*";  Paths = @() }
    Vivaldi   = @{ Name = "Vivaldi";           Group = "Other";    Winget = "VivaldiTechnologies.Vivaldi"; Choco = "vivaldi";           Pattern = "Vivaldi*";              Paths = @("$env:ProgramFiles\Vivaldi\Application\vivaldi.exe", "$env:LOCALAPPDATA\Vivaldi\Application\vivaldi.exe") }
    Brave     = @{ Name = "Brave";             Group = "Other";    Winget = "Brave.Brave";                Choco = "brave";              Pattern = "Brave*";                Paths = @("$env:ProgramFiles\BraveSoftware\Brave-Browser\Application\brave.exe") }
    Firefox   = @{ Name = "Firefox";           Group = "Other";    Winget = "Mozilla.Firefox";            Choco = "firefox";            Pattern = "Mozilla Firefox*";      Paths = @("$env:ProgramFiles\Mozilla Firefox\firefox.exe") }
    Chrome    = @{ Name = "Google Chrome";     Group = "Other";    Winget = "Google.Chrome";              Choco = "googlechrome";       Pattern = "Google Chrome*";        Paths = @("$env:ProgramFiles\Google\Chrome\Application\chrome.exe", "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe") }
    KeePassXC = @{ Name = "KeePassXC";         Group = "Tool";     Winget = "KeePassXCTeam.KeePassXC"; Choco = "keepassxc";          Pattern = "KeePassXC*";            Paths = @("$env:ProgramFiles\KeePassXC\KeePassXC.exe") }
}

# ---- privacy extensions ----
$CwsUpdateUrl = "https://clients2.google.com/service/update2/crx"
$ExtChromium = @(
    @{ Name = "uBlock Origin Lite"; Id = "ddkjiahejlhfcafbddmgiahcphecmpfh" },
    @{ Name = "Privacy Badger";     Id = "pkehgijcmpdhfbdbbnkijodmdjhbjlgp" },
    @{ Name = "ClearURLs";          Id = "lckanjgmijmafbedllaakclkaicjfmnk" }
)
# Edge uses its OWN store/update URL. IDs below are from memory (Edge Add-ons) - $null = no known ID, manual install only.
$EdgeUpdateUrl = "https://edge.microsoft.com/extensionwebstorebase/v1/crx"
$ExtEdge = @(
    @{ Name = "uBlock Origin";  Id = "odfafepnkmbhccpbejgmiehpchacaeak" },
    @{ Name = "Privacy Badger"; Id = "mkejgcgkdlddbggjhfpoebkbbaabhaee" },
    @{ Name = "ClearURLs";      Id = $null }
)
$ExtGecko = @(
    @{ Name = "uBlock Origin"; Id = "uBlock0@raymondhill.net";                   Slug = "ublock-origin" },
    @{ Name = "Privacy Badger"; Id = "jid1-MnnxcxisBPnSXQ@jetpack";               Slug = "privacy-badger17" },
    @{ Name = "CanvasBlocker"; Id = "CanvasBlocker@kkapsner.de";                 Slug = "canvasblocker" },
    @{ Name = "ClearURLs";     Id = "{74145f27-f039-47ce-a470-a662b129930a}";    Slug = "clearurls" }
)

# ---- password managers (offered when a browser's built-in one is turned off) ----
# IDs are from memory - verify in the browser's extension page after install.
$PasswordManagers = [ordered]@{
    "Bitwarden"  = @{ Name = "Bitwarden";   Note = "free, account, open source";                     Chromium = "nngceckbapebfimnlniiiahkandclblb"; Edge = "jbkfoedolllekgbhcbcoahefnbanhhlh"; Gecko = "{446900e4-71c2-419f-a6a7-df9c091e268b}";          Slug = "bitwarden-password-manager";    Desktop = $null }
    "ProtonPass" = @{ Name = "Proton Pass"; Note = "free tier, Proton account";                      Chromium = "ghmbeldphafepmbegfdlkpapadhbakde"; Edge = $null; Gecko = "78272b6fa58f4a1abaac99321d503a20@proton.me";       Slug = "proton-pass";                   Desktop = $null }
    "1Password"  = @{ Name = "1Password";   Note = "paid, account";                                  Chromium = "aeblfdkhhhdcdjpifhhbdiojplfjncoa"; Edge = "dppgmdbiimibapkepcbdbmkaabgiofem"; Gecko = "{d634138d-c276-4fc8-924b-40a0ea21d284}";          Slug = "1password-x-password-manager";  Desktop = $null }
    "KeePassXC"  = @{ Name = "KeePassXC";   Note = "NO account, local file (also installs desktop app)"; Chromium = "oboonakemofpalcgghocfoadofidjkkk"; Edge = "pdffhmdngciaglkoonimfcmckehcexjp"; Gecko = "keepassxc-browser@keepassxc.org";       Slug = "keepassxc-browser";             Desktop = "KeePassXC" }
}
$script:PM       = $null
$script:PMChosen = $false

# ---- Chromium registry policies ----
$BravePolicies = [ordered]@{
    BraveRewardsDisabled = $true
    BraveWalletDisabled  = $true
    BraveVPNDisabled     = $true
    BraveAIChatEnabled   = $false
    BraveNewsDisabled    = $true
    BraveTalkDisabled    = $true
    SyncDisabled         = $true
    TorDisabled          = $true
    PasswordManagerEnabled = $false
    DnsOverHttpsMode     = "automatic"
}

$CommonChromium = [ordered]@{
    MetricsReportingEnabled                  = $false
    UrlKeyedAnonymizedDataCollectionEnabled  = $false
    SpellCheckServiceEnabled                 = $false
    SearchSuggestEnabled                     = $false
    BackgroundModeEnabled                    = $false
    PromotionalTabsEnabled                   = $false
    BlockThirdPartyCookies                   = $true
    DnsOverHttpsMode                         = "automatic"
    AutofillCreditCardEnabled                = $false
    AutofillAddressEnabled                   = $false
    PasswordManagerEnabled                   = $false
    # Clean start page: blank new tab and home page = no shortcuts, widgets, AI cards or wallpaper
    NewTabPageLocation                       = "about:blank"
    HomepageLocation                         = "about:blank"
    HomepageIsNewTabPage                     = $false
    ShowHomeButton                           = $false
    # Sync + browser sign-in are intentionally NOT blocked (Edge/Chrome break without sign-in)
}

function Merge-Policies($Base, $Extra) {
    $r = [ordered]@{}
    foreach ($k in $Base.Keys)  { $r[$k] = $Base[$k] }
    foreach ($k in $Extra.Keys) { $r[$k] = $Extra[$k] }
    return $r
}

$ChromePolicies = Merge-Policies $CommonChromium ([ordered]@{
    WebRtcIPHandling                      = "default_public_interface_only"
    PrivacySandboxPromptEnabled           = $false
    PrivacySandboxAdMeasurementEnabled    = $false
    PrivacySandboxAdTopicsEnabled         = $false
    PrivacySandboxSiteEnabledAdsEnabled   = $false
    GenAiDefaultSettings                  = 2
    ShoppingListEnabled                   = $false
})

# Edge defaults below are my suggestions. Replace with your own list when you have it.
$EdgePolicies = Merge-Policies $CommonChromium ([ordered]@{
    HubsSidebarEnabled                    = $false
    EdgeShoppingAssistantEnabled          = $false
    ShowRecommendationsEnabled            = $false
    PersonalizationReportingEnabled       = $false
    DiagnosticData                        = 0
    StartupBoostEnabled                   = $false
    EdgeFollowEnabled                     = $false
    ShowMicrosoftRewards                  = $false
    NewTabPageContentEnabled              = $false
    Microsoft365CopilotChatIconEnabled    = $false
    EdgeEntraCopilotPageContext           = $false
    CopilotPageContext                    = $false
    ComposeInlineEnabled                  = $false
    TextPredictionEnabled                 = $false
    EdgeWorkspacesEnabled                 = $false
    ShowAcrobatSubscriptionButton         = $false
    EdgeAssetDeliveryServiceEnabled       = $false
    NewTabPageQuickLinksEnabled           = $false
    NewTabPageHideDefaultTopSites         = $true
    NewTabPageAllowedBackgroundTypes      = 1
    GenAILocalFoundationalModelSettings   = 1
})

$VivaldiPolicies = Merge-Policies $CommonChromium ([ordered]@{
    WebRtcIPHandling                      = "default_public_interface_only"
})

# Wipe-on-close for Chromium browsers that ask (Brave, Vivaldi). Edge/Chrome are never wiped.
$ChromiumWipeTypes = @('browsing_history', 'download_history', 'cookies_and_other_site_data', 'cached_images_and_files', 'autofill', 'site_settings')
$ChromiumKeepKeys = @()

# ---- Firefox-family policies (Firefox + Zen): raw JSON -> distribution\policies.json ----
$FirefoxPoliciesJson = @'
{
  "AIControls": { "Default": { "Locked": true, "Value": "blocked" } },
  "AutofillAddressEnabled": false,
  "AutofillCreditCardEnabled": false,
  "DNSOverHTTPS": {
    "Enabled": true,
    "Fallback": false,
    "Locked": true,
    "ProviderURL": "https://dns.quad9.net/dns-query"
  },
  "DisableFeedbackCommands": true,
  "DisableFirefoxAccounts": true,
  "DisableFirefoxStudies": true,
  "DisableFormHistory": true,
  "DisableProfileImport": true,
  "DisableRemoteImprovements": true,
  "DisableSetDesktopBackground": true,
  "DisableTelemetry": true,
  "EnableTrackingProtection": {
    "BaselineExceptions": false,
    "Category": "strict",
    "ConvenienceExceptions": false,
    "Cryptomining": true,
    "EmailTracking": true,
    "Fingerprinting": true,
    "Locked": true,
    "SuspectedFingerprinting": true,
    "Value": true
  },
  "FirefoxHome": {
    "Highlights": false,
    "Locked": true,
    "Pocket": false,
    "Search": false,
    "Snippets": false,
    "SponsoredPocket": false,
    "SponsoredStories": false,
    "SponsoredTopSites": false,
    "Stories": false,
    "TopSites": false,
    "Weather": false,
    "Widgets": { "Enabled": false }
  },
  "FirefoxSuggest": {
    "ImproveSuggest": false,
    "Locked": true,
    "SponsoredSuggestions": false,
    "WebSuggestions": false
  },
  "Homepage": { "Locked": true, "StartPage": "none" },
  "HttpsOnlyMode": "force_enabled",
  "NetworkPrediction": false,
  "NewTabPage": false,
  "OfferToSaveLogins": false,
  "OverrideFirstRunPage": "",
  "OverridePostUpdatePage": "",
  "PasswordManagerEnabled": false,
  "SanitizeOnShutdown": {
    "Cache": true,
    "Cookies": true,
    "Downloads": true,
    "FormData": true,
    "History": true,
    "Locked": true,
    "OfflineApps": true,
    "Sessions": true,
    "SiteSettings": true
  },
  "SearchEngines": {
    "Default": "DuckDuckGo",
    "PreventInstalls": true,
    "Remove": ["Bing", "Google", "Perplexity", "Reddit", "Wikipedia (en)", "YouTube", "eBay"]
  },
  "SearchSuggestEnabled": false,
  "UserMessaging": {
    "ExtensionRecommendations": false,
    "FeatureRecommendations": false,
    "FirefoxLabs": false,
    "Locked": true,
    "MoreFromMozilla": false,
    "SkipOnboarding": true,
    "UrlbarInterventions": false,
    "WhatsNew": false
  }
}
'@
# Dropped when the user does NOT want wipe-on-close. Password manager, Firefox accounts/sync and form history stay OFF.
$GeckoKeepKeys = @('SanitizeOnShutdown')

# ---- browsers that can be hardened ----
$Harden = [ordered]@{
    Brave   = @{ Name = "Brave";   Kind = "Chromium"; App = "Brave";   Path = "HKLM:\SOFTWARE\Policies\BraveSoftware\Brave"; Policies = $BravePolicies;   KeepKeys = @(); AskWipe = $true; PrivacyExt = $false; Hint = "built-in Shields, no extensions needed" }
    Edge    = @{ Name = "Edge";    Kind = "Chromium"; App = $null;     Path = "HKLM:\SOFTWARE\Policies\Microsoft\Edge";      Policies = $EdgePolicies;    KeepKeys = $ChromiumKeepKeys; AskWipe = $false; PrivacyExt = $true;  Hint = "not private, but de-bloated" }
    Chrome  = @{ Name = "Chrome";  Kind = "Chromium"; App = "Chrome";  Path = "HKLM:\SOFTWARE\Policies\Google\Chrome";       Policies = $ChromePolicies;  KeepKeys = $ChromiumKeepKeys; AskWipe = $false; PrivacyExt = $true;  Hint = "limited: policies + uBlock etc." }
    Vivaldi = @{ Name = "Vivaldi"; Kind = "Chromium"; App = "Vivaldi"; Path = "HKLM:\SOFTWARE\Policies\Vivaldi";              Policies = $VivaldiPolicies; KeepKeys = $ChromiumKeepKeys; AskWipe = $true; PrivacyExt = $false; Hint = "native blocker; policies + password manager" }
    Firefox = @{ Name = "Firefox"; Kind = "Gecko";    App = "Firefox"; Dirs = @("$env:ProgramFiles\Mozilla Firefox", "${env:ProgramFiles(x86)}\Mozilla Firefox"); AskWipe = $true; PrivacyExt = $true; Hint = "policies.json + extensions" }
    Zen     = @{ Name = "Zen";     Kind = "Gecko";    App = "Zen";     Dirs = @("$env:ProgramFiles\Zen Browser", "${env:ProgramFiles(x86)}\Zen Browser");           AskWipe = $true; PrivacyExt = $true; Hint = "same policies as Firefox" }
}

# =====================================================================
#  HELPERS
# =====================================================================
function Ask-Yes([string]$Question, [bool]$DefaultYes, [bool]$AutoValue) {
    if ($script:Auto) { return $AutoValue }
    $hint = if ($DefaultYes) { "[Y/n]" } else { "[y/N]" }
    $a = (Read-Host "  $Question $hint").Trim()
    if ($a -eq "") { return $DefaultYes }
    return ($a -match '^(y|yes)$')
}

function Parse-Selection([string]$Text, [int]$Count) {
    $t = $Text.Trim().ToLower()
    if ($t -in @('a', 'all')) { return @(1..$Count) }
    $out = @()
    foreach ($tok in ($t -split '[,\s]+' | Where-Object { $_ })) {
        if ($tok -match '^(\d+)-(\d+)$') { $s = [int]$Matches[1]; $e = [int]$Matches[2]; $out += $s..$e }
        elseif ($tok -match '^\d+$')     { $out += [int]$tok }
    }
    return @($out | Where-Object { $_ -ge 1 -and $_ -le $Count } | Select-Object -Unique)
}

function Resolve-Names($Names, $Table) {
    if ($Names | Where-Object { $_ -eq 'all' }) { return @($Table.Keys) }
    $r = @()
    foreach ($n in $Names) {
        $hit = $Table.Keys | Where-Object { $_ -ieq $n } | Select-Object -First 1
        if ($hit) { $r += $hit } else { Write-Host "Unknown name: $n  (valid: $($Table.Keys -join ', '))" -ForegroundColor Red }
    }
    return $r
}

# ---------- package managers ----------
function Test-Winget { [bool](Get-Command winget -ErrorAction SilentlyContinue) }
function Test-Choco {
    if (Get-Command choco -ErrorAction SilentlyContinue) { return $true }
    return (Test-Path "$env:ProgramData\chocolatey\bin\choco.exe")
}
function Show-PackageManagers {
    $w = if (Test-Winget) { "found" } else { "missing" }
    $c = if (Test-Choco)  { "found" } else { "missing" }
    Write-Host "Package managers: winget=$w, chocolatey=$c" -ForegroundColor DarkGray
}
function Install-ChocoBootstrap {
    Write-Host "Installing Chocolatey..." -ForegroundColor Cyan
    Set-ExecutionPolicy Bypass -Scope Process -Force
    Invoke-Expression ((New-Object Net.WebClient).DownloadString('https://community.chocolatey.org/install.ps1'))
    $env:Path += ";$env:ProgramData\chocolatey\bin"
}

# winget first, then Chocolatey. If neither exists, offers to install Chocolatey.
function Install-Browser([string]$Key) {
    $p = $Apps[$Key]
    if (-not (Test-Winget) -and -not (Test-Choco)) {
        Write-Host "Neither winget nor Chocolatey found." -ForegroundColor Yellow
        if (Ask-Yes "Install Chocolatey now?" $false $false) { Install-ChocoBootstrap }
        else { Write-Host "  Skipped $($p.Name)." -ForegroundColor Red; return $false }
    }
    if ((Test-Winget) -and $p.Winget) {
        Write-Host "Installing $($p.Name) via winget ..." -ForegroundColor Cyan
        winget install --id $p.Winget -e --silent --accept-package-agreements --accept-source-agreements | Out-Host
        if ($LASTEXITCODE -eq 0) { return $true }
        Write-Host "  winget failed for $($p.Name)." -ForegroundColor Yellow
    }
    if ((Test-Choco) -and $p.Choco) {
        Write-Host "Installing $($p.Name) via Chocolatey ..." -ForegroundColor Cyan
        choco install $p.Choco -y --no-progress | Out-Host
        if ($LASTEXITCODE -eq 0) { return $true }
        Write-Host "  Chocolatey failed for $($p.Name)." -ForegroundColor Yellow
    }
    Write-Host "  Could not install $($p.Name) with available package managers." -ForegroundColor Red
    return $false
}

function Install-Helium {
    if (Install-Browser "Helium") { return }
    Write-Host "Fetching Helium from GitHub releases..." -ForegroundColor Cyan
    try {
        $rel   = Invoke-RestMethod "https://api.github.com/repos/imputnet/helium-windows/releases/latest" -Headers @{ "User-Agent" = "BrowserThingz" }
        $arch  = if ($env:PROCESSOR_ARCHITECTURE -eq "ARM64") { "arm64" } else { "x64" }
        $asset = $rel.assets | Where-Object { $_.name -match "installer" -and $_.name -match $arch -and $_.name -match "\.exe$" } | Select-Object -First 1
        if (-not $asset) { Write-Host "No installer asset found. Check the releases page manually." -ForegroundColor Red; return }
        $out = Join-Path $env:TEMP $asset.name
        Invoke-WebRequest $asset.browser_download_url -OutFile $out
        if ($asset.digest -match '^sha256:(.+)$') {
            $expected = $Matches[1]
            $actual   = (Get-FileHash $out -Algorithm SHA256).Hash
            if ($actual -ne $expected) {
                Remove-Item $out -Force -ErrorAction SilentlyContinue
                Write-Host "SHA256 MISMATCH - download deleted, install aborted." -ForegroundColor Red
                return
            }
            Write-Host "  SHA256 verified." -ForegroundColor Green
        } else {
            Write-Host "  No published checksum for this asset - hash check skipped." -ForegroundColor Yellow
        }
        Start-Process $out -ArgumentList "/S" -Wait   # silent flag may vary; drop it if installer shows UI
        Remove-Item $out -Force -ErrorAction SilentlyContinue
        Write-Host "Helium done." -ForegroundColor Green
    } catch { Write-Host "Helium failed: $($_.Exception.Message)" -ForegroundColor Red }
}

# ---------- detection ----------
function Refresh-Apps {
    $keys = @('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
              'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
              'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*')
    $script:AppNames = @(Get-ItemProperty $keys -ErrorAction SilentlyContinue | Where-Object { $_.DisplayName } | ForEach-Object { $_.DisplayName })
}
function Test-AppInstalled($def) {
    foreach ($p in $def.Paths) { if ($p -and (Test-Path $p)) { return $true } }
    if ($def.Pattern) { foreach ($n in $script:AppNames) { if ($n -like $def.Pattern) { return $true } } }
    return $false
}
function Test-HardenTargetInstalled($h) {
    if (-not $h.App) { return $true }   # Edge ships with Windows
    return (Test-AppInstalled $Apps[$h.App])
}
function Find-GeckoDir($h) {
    return ($h.Dirs | Where-Object { Test-Path $_ } | Select-Object -First 1)
}

function Install-App([string]$Key) {
    $a = $Apps[$Key]
    if (Test-AppInstalled $a) { Write-Host "$($a.Name) already installed - skipping." -ForegroundColor DarkGray; return }
    if ($Key -eq 'Helium') { Install-Helium } else { Install-Browser $Key | Out-Null }
}

# ---------- registry helpers ----------
function Set-RegPolicies([string]$Path, [System.Collections.IDictionary]$Policies) {
    if ($Policies.Count -eq 0) { Write-Host "Policy list empty - nothing to apply." -ForegroundColor Yellow; return }
    if (-not (Test-Path $Path)) { New-Item -Path $Path -Force | Out-Null }
    foreach ($k in $Policies.Keys) {
        $v = $Policies[$k]
        if     ($v -is [bool]) { New-ItemProperty -Path $Path -Name $k -Value ([int]$v) -PropertyType DWord  -Force | Out-Null }
        elseif ($v -is [int])  { New-ItemProperty -Path $Path -Name $k -Value $v        -PropertyType DWord  -Force | Out-Null }
        else                   { New-ItemProperty -Path $Path -Name $k -Value "$v"      -PropertyType String -Force | Out-Null }
        Write-Host "  set $k = $v"
    }
}
function Remove-RegValues([string]$Path, [string[]]$Names) {
    if (-not (Test-Path $Path)) { return }
    foreach ($n in $Names) {
        if (Get-ItemProperty -Path $Path -Name $n -ErrorAction SilentlyContinue) {
            Remove-ItemProperty -Path $Path -Name $n -Force
            Write-Host "  kept data: dropped $n"
        }
    }
}
function Remove-RegPolicies([string]$Path) {
    if (Test-Path $Path) { Remove-Item $Path -Recurse -Force; Write-Host "  removed $Path" }
    else { Write-Host "  nothing to remove at $Path" }
}
function Set-ExtensionForcelist([string]$Path, $List, [string]$Url) {
    $sub = Join-Path $Path "ExtensionInstallForcelist"
    if (Test-Path $sub) { Remove-Item $sub -Recurse -Force }
    if (-not $List -or @($List).Count -eq 0) { return }
    New-Item -Path $sub -Force | Out-Null
    $i = 1
    foreach ($e in $List) {
        New-ItemProperty -Path $sub -Name "$i" -Value ("{0};{1}" -f $e.Id, $Url) -PropertyType String -Force | Out-Null
        Write-Host "  extension: $($e.Name)"
        $i++
    }
}

# ---------- backups (Downloads\BrowserThingz-Backup\<timestamp>) ----------
function Get-DownloadsDir {
    try {
        $p = (New-Object -ComObject Shell.Application).NameSpace('shell:Downloads').Self.Path
        if ($p) { return $p }
    } catch { }
    return (Join-Path $env:USERPROFILE "Downloads")
}
function Get-BackupRoot { return (Join-Path (Get-DownloadsDir) "BrowserThingz-Backup") }
function New-BackupSession {
    if (-not $script:BackupDir) {
        $script:BackupDir = Join-Path (Get-BackupRoot) ("{0:yyyyMMdd-HHmmss}" -f (Get-Date))
        New-Item -ItemType Directory -Path $script:BackupDir -Force | Out-Null
        Write-Host "  backup folder: $script:BackupDir" -ForegroundColor DarkGray
    }
}
function Write-Meta([string]$Name, $Meta) {
    ($Meta | ConvertTo-Json) | Set-Content (Join-Path $script:BackupDir "$Name.meta.json") -Encoding UTF8
}
function Backup-RegKey([string]$Name, [string]$Path) {
    if ($script:BackedUp[$Name]) { return }   # keep the ORIGINAL state; only back up once per session
    New-BackupSession
    $native  = $Path -replace '^HKLM:\\', 'HKLM\'
    $existed = Test-Path $Path
    if ($existed) { reg export $native (Join-Path $script:BackupDir "$Name.reg") /y | Out-Null }
    Write-Meta $Name @{ type = "reg"; key = $native; existed = $existed; backup = "$Name.reg" }
    $script:BackedUp[$Name] = $true
}
function Backup-File([string]$Name, [string]$File) {
    if ($script:BackedUp[$Name]) { return }
    New-BackupSession
    $existed = Test-Path $File
    if ($existed) { Copy-Item $File (Join-Path $script:BackupDir "$Name-policies.json") -Force }
    Write-Meta $Name @{ type = "file"; file = $File; existed = $existed; backup = "$Name-policies.json" }
    $script:BackedUp[$Name] = $true
}
function Restore-Backup {
    $root = Get-BackupRoot
    $sets = @(Get-ChildItem $root -Directory -ErrorAction SilentlyContinue | Sort-Object Name -Descending)
    if ($sets.Count -eq 0) { Write-Host "No backups found in $root" -ForegroundColor Yellow; return }
    Write-Host "`nBackups in $root"
    for ($i = 0; $i -lt $sets.Count; $i++) {
        $names = (Get-ChildItem $sets[$i].FullName -Filter *.meta.json | ForEach-Object { $_.Name -replace '\.meta\.json$', '' }) -join ', '
        Write-Host ("  {0}) {1}   [{2}]" -f ($i + 1), $sets[$i].Name, $names)
    }
    $pick = if ($script:Auto) { "1" } else { (Read-Host "Restore which? (Enter = 1, b = back)").Trim() }
    if ($pick -eq 'b') { return }
    if ($pick -eq '') { $pick = "1" }
    if ($pick -notmatch '^\d+$' -or [int]$pick -lt 1 -or [int]$pick -gt $sets.Count) { Write-Host "Invalid." -ForegroundColor Red; return }
    $dir = $sets[[int]$pick - 1].FullName
    foreach ($mf in Get-ChildItem $dir -Filter *.meta.json) {
        $m = Get-Content $mf.FullName -Raw | ConvertFrom-Json
        if ($m.type -eq 'reg') {
            reg delete $m.key /f 2>$null | Out-Null
            if ($m.existed) { reg import (Join-Path $dir $m.backup) 2>$null | Out-Null; Write-Host "  restored $($m.key)" }
            else { Write-Host "  cleared $($m.key) (did not exist before)" }
        } else {
            if ($m.existed) {
                New-Item -ItemType Directory -Path (Split-Path $m.file) -Force | Out-Null
                Copy-Item (Join-Path $dir $m.backup) $m.file -Force
                Write-Host "  restored $($m.file)"
            } elseif (Test-Path $m.file) {
                Remove-Item $m.file -Force
                Write-Host "  removed $($m.file) (did not exist before)"
            }
        }
    }
    Write-Host "Restore done. Restart the browsers." -ForegroundColor Green
}

# =====================================================================
#  HARDEN / DEBLOAT
# =====================================================================
function Show-ManualExtensions($h, $want) {
    if (-not $want -or @($want).Count -eq 0) { return }
    $isEdge = ($h.Name -eq 'Edge')
    $page = if ($isEdge) { "edge://extensions" } else { "chrome://extensions" }
    Write-Host "  Extensions can't always be force-installed on a PC that isn't domain-joined." -ForegroundColor Yellow
    Write-Host "  After restarting $($h.Name), check $page. Anything missing, install by hand:" -ForegroundColor Yellow
    $urls = @()
    foreach ($e in $want) {
        if ($isEdge) { $url = "https://microsoftedge.microsoft.com/addons/search/" + [uri]::EscapeDataString($e.Name) }
        else         { $url = "https://chromewebstore.google.com/detail/$($e.Id)" }
        Write-Host ("    {0,-22} {1}" -f $e.Name, $url)
        $urls += $url
    }
    if (-not $script:Auto -and (Ask-Yes "Open these pages now?" $false $false)) {
        foreach ($u in $urls) {
            # explorer.exe opens them un-elevated (this window is admin; an elevated browser is a bad idea)
            if ($isEdge) { Start-Process explorer.exe "microsoft-edge:$u" } else { Start-Process explorer.exe $u }
            Start-Sleep -Milliseconds 700
        }
    }
}

function Get-PasswordManagerChoice {
    if ($script:PMChosen) { return $script:PM }
    $script:PMChosen = $true
    $keys = @($PasswordManagers.Keys)
    $pick = $null
    if ($script:Auto) {
        if ($PasswordManager -ieq 'None') { $pick = $null }
        else {
            $pick = $keys | Where-Object { $_ -ieq $PasswordManager } | Select-Object -First 1
            if (-not $pick) { Write-Host "Unknown password manager '$PasswordManager' - using Bitwarden." -ForegroundColor Yellow; $pick = "Bitwarden" }
        }
    } else {
        Write-Host "`n  The browser's built-in password manager is being turned off. Pick a replacement:" -ForegroundColor Yellow
        for ($i = 0; $i -lt $keys.Count; $i++) {
            $m = $PasswordManagers[$keys[$i]]
            Write-Host ("    {0}) {1,-12} {2}" -f ($i + 1), $m.Name, $m.Note)
        }
        Write-Host ("    {0}) None" -f ($keys.Count + 1))
        $a = (Read-Host "  Pick [1]").Trim()
        if ($a -eq "") { $a = "1" }
        if ($a -match '^\d+$' -and [int]$a -ge 1 -and [int]$a -le $keys.Count) { $pick = $keys[[int]$a - 1] }
    }
    $script:PM = $pick
    if ($pick) {
        $d = $PasswordManagers[$pick].Desktop
        if ($d -and -not (Test-AppInstalled $Apps[$d])) { Install-App $d }
    }
    return $script:PM
}

function Apply-Chromium($h, [bool]$wipe, [bool]$privExt, $pm) {
    Backup-RegKey $h.Name $h.Path
    Set-RegPolicies $h.Path $h.Policies
    # wipe-on-close list (only when the user asked for it)
    $wsub = Join-Path $h.Path "ClearBrowsingDataOnExitList"
    if (Test-Path $wsub) { Remove-Item $wsub -Recurse -Force }
    if ($wipe) {
        New-Item -Path $wsub -Force | Out-Null
        $i = 1
        foreach ($t in $ChromiumWipeTypes) { New-ItemProperty -Path $wsub -Name "$i" -Value $t -PropertyType String -Force | Out-Null; $i++ }
        Write-Host "  wipe on close: $($ChromiumWipeTypes -join ', ')"
    }
    $isEdge = ($h.Name -eq 'Edge')
    $want = @()
    if ($privExt) { $want += $(if ($isEdge) { $ExtEdge } else { $ExtChromium }) }
    if ($pm)      { $want += @{ Name = $pm.Name; Id = $(if ($isEdge) { $pm.Edge } else { $pm.Chromium }) } }
    $list = @($want | Where-Object { $_.Id })
    Set-ExtensionForcelist $h.Path $list $(if ($isEdge) { $EdgeUpdateUrl } else { $CwsUpdateUrl })
    Show-ManualExtensions $h $want
}

function Apply-Gecko($h, [bool]$wipe, [bool]$privExt, $pm) {
    $dir = Find-GeckoDir $h
    if (-not $dir) { Write-Host "$($h.Name) install folder not found." -ForegroundColor Red; return }
    $dist = Join-Path $dir "distribution"
    $file = Join-Path $dist "policies.json"
    Backup-File $h.Name $file
    New-Item -ItemType Directory -Path $dist -Force | Out-Null
    $obj = $FirefoxPoliciesJson | ConvertFrom-Json
    if (-not $wipe) {
        foreach ($k in $GeckoKeepKeys) {
            if ($obj.PSObject.Properties[$k]) { $obj.PSObject.Properties.Remove($k); Write-Host "  no wipe on close: dropped $k" }
        }
    }
    $es = @{}
    if ($privExt) {
        foreach ($e in $ExtGecko) {
            $es[$e.Id] = @{ installation_mode = "force_installed"; install_url = "https://addons.mozilla.org/firefox/downloads/latest/$($e.Slug)/latest.xpi" }
            Write-Host "  extension: $($e.Name)"
        }
    }
    if ($pm) {
        $es[$pm.Gecko] = @{ installation_mode = "force_installed"; install_url = "https://addons.mozilla.org/firefox/downloads/latest/$($pm.Slug)/latest.xpi" }
        Write-Host "  extension: $($pm.Name)"
    }
    if ($es.Count -gt 0) { $obj | Add-Member -NotePropertyName ExtensionSettings -NotePropertyValue $es -Force }
    # softer anti-fingerprinting (full resistFingerprinting breaks too many sites / forces UTC)
    $prefs = @{ "privacy.fingerprintingProtection" = @{ Value = $true; Status = "default" } }
    $obj | Add-Member -NotePropertyName Preferences -NotePropertyValue $prefs -Force
    $json = @{ policies = $obj } | ConvertTo-Json -Depth 20
    [IO.File]::WriteAllText($file, $json, (New-Object Text.UTF8Encoding($false)))   # UTF-8 WITHOUT BOM
    Write-Host "  wrote $file"
}

function Invoke-Harden([string]$Key) {
    $h = $Harden[$Key]
    Write-Host "`n--- $($h.Name) ---" -ForegroundColor Cyan
    if (-not (Test-HardenTargetInstalled $h)) {
        Write-Host "$($h.Name) is not installed - skipping. (Install it from the Install menu first.)" -ForegroundColor Yellow
        return
    }
    # Wipe-on-close is optional (not asked for Edge/Chrome, which break without staying signed in).
    # Passwords NEVER stay in the browser either way (built-in password manager is always off).
    $wipe = $false
    if ($h.AskWipe) { $wipe = Ask-Yes "Wipe browsing data (cookies, history, cache) every time you close $($h.Name)?  No = stay signed in to websites." $false ([bool]$WipeOnClose) }
    $privExt = $false
    if ($h.PrivacyExt) { $privExt = Ask-Yes "Install uBlock + privacy extensions (uBlock, Privacy Badger, ClearURLs...)?" $true (-not $NoExtensions) }
    else { Write-Host "  $($h.Name) has a native blocker - uBlock not added." -ForegroundColor DarkGray }
    # built-in password manager is ALWAYS turned off -> always offer a replacement (asked once per run)
    $pm = $null
    $name = Get-PasswordManagerChoice
    if ($name) { $pm = $PasswordManagers[$name] }
    if ($h.Kind -eq 'Chromium') { Apply-Chromium $h $wipe $privExt $pm } else { Apply-Gecko $h $wipe $privExt $pm }
    switch ($Key) {
        'Vivaldi' { Write-Host "  NOTE: turn on tracker blocking in Vivaldi: Settings > Privacy > Tracker and Ad Blocking > Block Trackers and Ads. Policies can't force it." -ForegroundColor Yellow }
        'Chrome'  { Write-Host "  NOTE: Chrome is limited to policies + extensions. Check chrome://policy and chrome://extensions after restart." -ForegroundColor Yellow }
        'Edge'    { Write-Host "  NOTE: check edge://policy. Blank new tab/home page is set; Edge Add-ons IDs are unverified." -ForegroundColor Yellow }
    }
}

function Undo-Debloat {
    Write-Host "Removing policies set by this tool (backup saved first)..." -ForegroundColor Cyan
    foreach ($k in $Harden.Keys) {
        $h = $Harden[$k]
        if ($h.Kind -eq 'Chromium') {
            Backup-RegKey $h.Name $h.Path
            Write-Host "$($h.Name):"; Remove-RegPolicies $h.Path
        } else {
            $d = Find-GeckoDir $h
            if ($d) {
                $f = Join-Path $d "distribution\policies.json"
                Backup-File $h.Name $f
                if (Test-Path $f) { Remove-Item $f -Force; Write-Host "$($h.Name): removed $f" }
            }
        }
    }
}

function Show-Status {
    Refresh-Apps
    Write-Host "`n== Status ==" -ForegroundColor Green
    Show-PackageManagers
    foreach ($k in $Harden.Keys) {
        $h = $Harden[$k]
        $inst = Test-HardenTargetInstalled $h
        $pol = "no"
        if ($h.Kind -eq 'Chromium') {
            if (Test-Path $h.Path) {
                $n = (Get-Item $h.Path).ValueCount
                $pol = "$n policies"
                if (Test-Path (Join-Path $h.Path "ExtensionInstallForcelist")) { $pol += " + extensions" }
            }
        } else {
            $d = Find-GeckoDir $h
            if ($d -and (Test-Path (Join-Path $d "distribution\policies.json"))) { $pol = "policies.json present" }
        }
        Write-Host ("  {0,-20} installed: {1,-4} hardened: {2}" -f $h.Name, $(if ($inst) { "yes" } else { "no" }), $pol)
    }
    foreach ($k in $Apps.Keys) {
        if ($Harden.Contains($k)) { continue }
        Write-Host ("  {0,-20} installed: {1,-4} (private by default)" -f $Apps[$k].Name, $(if (Test-AppInstalled $Apps[$k]) { "yes" } else { "no" }))
    }
}

# =====================================================================
#  MENUS
# =====================================================================
function Menu-Install {
    while ($true) {
        Refresh-Apps
        Clear-Host
        Write-Host "=== Install browsers ===" -ForegroundColor Green
        Show-PackageManagers
        $keys = @($Apps.Keys)
        for ($i = 0; $i -lt $keys.Count; $i++) {
            $a = $Apps[$keys[$i]]
            $mark = if (Test-AppInstalled $a) { "[installed]" } else { "" }
            Write-Host ("  {0,2}) {1,-20} {2,-8} {3}" -f ($i + 1), $a.Name, $a.Group, $mark)
        }
        Write-Host "   a) all     b) back"
        $s = (Read-Host "Pick (e.g. 1,3 or 1-3)").Trim()
        if ($s -in @('', 'b', '0')) { return }
        $idx = Parse-Selection $s $keys.Count
        if ($idx.Count -eq 0) { Write-Host "Invalid choice." -ForegroundColor Red; Start-Sleep 1; continue }
        foreach ($n in $idx) { Install-App $keys[$n - 1] }
        Read-Host "`nEnter to continue" | Out-Null
    }
}

function Menu-Harden {
    while ($true) {
        Refresh-Apps
        Clear-Host
        Write-Host "=== Harden / debloat ===" -ForegroundColor Green
        $keys = @($Harden.Keys)
        for ($i = 0; $i -lt $keys.Count; $i++) {
            $h = $Harden[$keys[$i]]
            $mark = if (Test-HardenTargetInstalled $h) { "" } else { "[not installed]" }
            Write-Host ("  {0,2}) {1,-10} {2,-52} {3}" -f ($i + 1), $h.Name, $h.Hint, $mark)
        }
        Write-Host "   a) all     b) back"
        Write-Host "  (a backup is saved to your Downloads folder before every change)" -ForegroundColor DarkGray
        $s = (Read-Host "Pick (e.g. 1,3 or 1-3)").Trim()
        if ($s -in @('', 'b', '0')) { return }
        $idx = Parse-Selection $s $keys.Count
        if ($idx.Count -eq 0) { Write-Host "Invalid choice." -ForegroundColor Red; Start-Sleep 1; continue }
        foreach ($n in $idx) { Invoke-Harden $keys[$n - 1] }
        Read-Host "`nEnter to continue" | Out-Null
    }
}

function Menu-Main {
    while ($true) {
        Clear-Host
        Write-Host "=== BrowserThingz ===" -ForegroundColor Green
        Show-PackageManagers
        Write-Host ""
        Write-Host "  1) Install browsers"
        Write-Host "  2) Harden / debloat browsers"
        Write-Host "  3) Status"
        Write-Host "  4) Undo (remove policies set by this tool)"
        Write-Host "  5) Restore from backup"
        Write-Host "  0) Exit"
        $c = (Read-Host "`nChoice").Trim()
        switch ($c) {
            "1" { Menu-Install }
            "2" { Menu-Harden }
            "3" { Show-Status;      Read-Host "`nEnter to continue" | Out-Null }
            "4" { Undo-Debloat;     Read-Host "`nEnter to continue" | Out-Null }
            "5" { Restore-Backup;   Read-Host "`nEnter to continue" | Out-Null }
            "0" { return }
            default { Write-Host "Invalid choice." -ForegroundColor Red; Start-Sleep 1 }
        }
    }
}

# =====================================================================
#  ENTRY
# =====================================================================
Refresh-Apps
if ($script:Auto) {
    if ($Status)  { Show-Status }
    if ($Install) { foreach ($n in (Resolve-Names $Install $Apps))   { Install-App $n } }
    if ($Debloat) { foreach ($n in (Resolve-Names $Debloat $Harden)) { Invoke-Harden $n } }
    if ($Undo)    { Undo-Debloat }
} else {
    Menu-Main
}
Write-Host "`nLog: $script:LogFile" -ForegroundColor DarkGray
if ($script:BackupDir) { Write-Host "Backup: $script:BackupDir" -ForegroundColor DarkGray }
try { Stop-Transcript | Out-Null } catch { }
