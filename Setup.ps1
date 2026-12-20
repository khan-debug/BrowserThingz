#Requires -Version 5.1
<#
  BrowserToolkit.ps1
  Menu: install private browsers + debloat Brave / Edge / Firefox via policies.
  Run:  powershell -ExecutionPolicy Bypass -File .\BrowserToolkit.ps1
#>

# ---------- admin check ----------
$id = [Security.Principal.WindowsIdentity]::GetCurrent()
if (-not ([Security.Principal.WindowsPrincipal]$id).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Host "Need admin. Relaunching elevated..." -ForegroundColor Yellow
    # CHANGE THIS to your raw GitHub URL (used when script is run remotely via irm | iex)
    $ScriptUrl = "https://raw.githubusercontent.com/khan-debug/BrowserThingz/refs/heads/main/Setup.ps1"
    if ($PSCommandPath) {
        $args2 = "-NoExit -NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`""
    } else {
        $args2 = "-NoExit -NoProfile -ExecutionPolicy Bypass -Command `"irm '$ScriptUrl' | iex`""
    }
    Start-Process powershell -Verb RunAs -ArgumentList $args2
    exit
}

[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

# =====================================================================
#  POLICY DEFINITIONS  (add / edit here)
# =====================================================================
# Registry-policy browsers: Brave, Edge. Values: bool -> DWORD 0/1, int -> DWORD, string -> REG_SZ

$BravePolicies = [ordered]@{
    BraveRewardsDisabled = $true
    BraveWalletDisabled  = $true
    BraveVPNDisabled     = $true
    BraveAIChatEnabled   = $false
    BraveNewsDisabled    = $true
    BraveTalkDisabled    = $true
    SyncDisabled         = $true
    TorDisabled          = $true
    DnsOverHttpsMode     = "automatic"
}

# TODO: waiting for your Edge list
$EdgePolicies = [ordered]@{
}

# Firefox: raw JSON, goes into distribution\policies.json (not registry)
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

# =====================================================================
#  HELPERS
# =====================================================================
# "Keep my data" mode: policies that block sign-ins / saved logins / sync / wipe-on-close.
# If user answers Y, these keys are DROPPED from that browser's policy set (and removed if a previous run set them).
$KeepDataKeys = @{
    Brave   = @('SyncDisabled')
    Edge    = @('SyncDisabled')   # add more Edge keys here once the Edge list exists
    Firefox = @('SanitizeOnShutdown', 'PasswordManagerEnabled', 'OfferToSaveLogins',
                'DisableFirefoxAccounts', 'DisableFormHistory')
}

function Ask-KeepData([string]$Name) {
    Write-Host ""
    Write-Host "[$Name] Keep sign-ins / saved logins / sync (e.g. Google sign-in)?" -ForegroundColor Yellow
    $a = Read-Host "  Y = keep my data, N = full privacy lockdown [y/N]"
    return ($a -match '^(y|yes)$')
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

function Test-Winget { [bool](Get-Command winget -ErrorAction SilentlyContinue) }

function Install-Winget([string]$Id, [string]$Name) {
    if (-not (Test-Winget)) { Write-Host "winget not found. Install 'App Installer' from Microsoft Store." -ForegroundColor Red; return $false }
    Write-Host "Installing $Name ..." -ForegroundColor Cyan
    winget install --id $Id -e --silent --accept-package-agreements --accept-source-agreements
    return ($LASTEXITCODE -eq 0)
}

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

function Remove-RegPolicies([string]$Path) {
    if (Test-Path $Path) { Remove-Item $Path -Recurse -Force; Write-Host "  removed $Path" }
    else { Write-Host "  nothing to remove." }
}

# =====================================================================
#  INSTALLERS
# =====================================================================
function Install-LibreWolf { Install-Winget "LibreWolf.LibreWolf" "LibreWolf" | Out-Null }
function Install-Tor       { Install-Winget "TorProject.TorBrowser" "Tor Browser" | Out-Null }

function Install-Helium {
    # Try winget first, fall back to GitHub release (imputnet/helium-windows)
    if (Test-Winget) {
        winget install --id ImputNet.Helium -e --silent --accept-package-agreements --accept-source-agreements 2>$null
        if ($LASTEXITCODE -eq 0) { return }
    }
    Write-Host "Fetching Helium from GitHub releases..." -ForegroundColor Cyan
    try {
        $rel   = Invoke-RestMethod "https://api.github.com/repos/imputnet/helium-windows/releases/latest" -Headers @{ "User-Agent" = "BrowserToolkit" }
        $arch  = if ($env:PROCESSOR_ARCHITECTURE -eq "ARM64") { "arm64" } else { "x64" }
        $asset = $rel.assets | Where-Object { $_.name -match "installer" -and $_.name -match $arch -and $_.name -match "\.exe$" } | Select-Object -First 1
        if (-not $asset) { Write-Host "No installer asset found. Check the releases page manually." -ForegroundColor Red; return }
        $out = Join-Path $env:TEMP $asset.name
        Invoke-WebRequest $asset.browser_download_url -OutFile $out
        Start-Process $out -ArgumentList "/S" -Wait   # silent flag may vary; drop it if installer shows UI
        Remove-Item $out -Force -ErrorAction SilentlyContinue
        Write-Host "Helium done." -ForegroundColor Green
    } catch { Write-Host "Helium failed: $($_.Exception.Message)" -ForegroundColor Red }
}

function Install-Brave { Install-Winget "Brave.Brave" "Brave" | Out-Null }

# =====================================================================
#  DEBLOAT
# =====================================================================
$BravePath = "HKLM:\SOFTWARE\Policies\BraveSoftware\Brave"
$EdgePath  = "HKLM:\SOFTWARE\Policies\Microsoft\Edge"

function Debloat-Brave {
    $keep = Ask-KeepData "Brave"
    Write-Host "Applying Brave policies..." -ForegroundColor Cyan
    Set-RegPolicies $BravePath $BravePolicies
    if ($keep) { Remove-RegValues $BravePath $KeepDataKeys.Brave }
}

function Debloat-Edge {
    if ($EdgePolicies.Count -eq 0) { Write-Host "Edge policy list empty - nothing to apply." -ForegroundColor Yellow; return }
    $keep = Ask-KeepData "Edge"
    Write-Host "Applying Edge policies..." -ForegroundColor Cyan
    Set-RegPolicies $EdgePath $EdgePolicies
    if ($keep) { Remove-RegValues $EdgePath $KeepDataKeys.Edge }
}

function Debloat-Firefox {
    $dir = @("$env:ProgramFiles\Mozilla Firefox", "${env:ProgramFiles(x86)}\Mozilla Firefox") | Where-Object { Test-Path $_ } | Select-Object -First 1
    if (-not $dir) { Write-Host "Firefox not installed." -ForegroundColor Red; return }
    $dist = Join-Path $dir "distribution"
    New-Item -ItemType Directory -Path $dist -Force | Out-Null
    $obj = $FirefoxPoliciesJson | ConvertFrom-Json
    if (Ask-KeepData "Firefox") {
        foreach ($k in $KeepDataKeys.Firefox) {
            if ($obj.PSObject.Properties[$k]) { $obj.PSObject.Properties.Remove($k); Write-Host "  kept data: dropped $k" }
        }
    }
    @{ policies = $obj } | ConvertTo-Json -Depth 20 | Set-Content (Join-Path $dist "policies.json") -Encoding UTF8
    Write-Host "  wrote $dist\policies.json"
}

function Undo-Debloat {
    Write-Host "Removing Brave policies..."; Remove-RegPolicies $BravePath
    Write-Host "Removing Edge policies...";  Remove-RegPolicies $EdgePath
    foreach ($d in @("$env:ProgramFiles\Mozilla Firefox", "${env:ProgramFiles(x86)}\Mozilla Firefox")) {
        $f = Join-Path $d "distribution\policies.json"
        if (Test-Path $f) { Remove-Item $f -Force; Write-Host "  removed $f" }
    }
}

# =====================================================================
#  MENU
# =====================================================================
function Show-Menu {
    Clear-Host
    Write-Host "=== Browser Toolkit ===" -ForegroundColor Green
    Write-Host " INSTALL (private)"
    Write-Host "  1) LibreWolf"
    Write-Host "  2) Helium"
    Write-Host "  3) Tor Browser"
    Write-Host "  4) All three"
    Write-Host " INSTALL (other)"
    Write-Host "  5) Brave"
    Write-Host " DEBLOAT"
    Write-Host "  6) Brave"
    Write-Host "  7) Edge"
    Write-Host "  8) Firefox"
    Write-Host "  9) All debloat"
    Write-Host " 10) Undo all debloat policies"
    Write-Host "  0) Exit"
}

do {
    Show-Menu
    $c = Read-Host "Choice (comma-separated ok, e.g. 1,3,6)"
    foreach ($x in ($c -split "," | ForEach-Object { $_.Trim() })) {
        switch ($x) {
            "1"  { Install-LibreWolf }
            "2"  { Install-Helium }
            "3"  { Install-Tor }
            "4"  { Install-LibreWolf; Install-Helium; Install-Tor }
            "5"  { Install-Brave }
            "6"  { Debloat-Brave }
            "7"  { Debloat-Edge }
            "8"  { Debloat-Firefox }
            "9"  { Debloat-Brave; Debloat-Edge; Debloat-Firefox }
            "10" { Undo-Debloat }
            "0"  { break }
            default { Write-Host "Invalid: $x" -ForegroundColor Red }
        }
    }
    if ($c -ne "0") { Read-Host "`nEnter to continue" | Out-Null }
} while ($c -ne "0")
