#!/usr/bin/env python3
"""
BrowserThingz for Linux (Fedora, Ubuntu/Debian, Arch)

  Install private browsers + harden/debloat the rest through enterprise policy files.
  Stdlib only. Run as your normal user (sudo is called when needed; AUR helpers refuse root).

  Interactive : bash <(curl -fsSL https://raw.githubusercontent.com/khan-debug/BrowserThingz/refs/heads/main/setup.sh)
  Unattended  : ./browserthingz.py --install LibreWolf,Tor --debloat Brave,Firefox --password-manager KeePassXC
                ./browserthingz.py --status | --undo | --restore | --dry-run ...

  Names: LibreWolf Helium Tor Mullvad Zen Ungoogled Vivaldi Brave Firefox Chrome Edge KeePassXC
"""
import argparse
import hashlib
import json
import os
import platform
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.request
from pathlib import Path

DRY = False
AUTO = False
ARGS = None
FAMILY = None          # debian | fedora | arch
IS_UBUNTU = False
MACHINE = platform.machine().lower()
X86 = MACHINE in ("x86_64", "amd64")
LOG = Path(tempfile.gettempdir()) / time.strftime("BrowserThingz-%Y%m%d-%H%M%S.log")
BACKUP_DIR = None
BACKED_UP = set()
PM_CHOICE = None
PM_CHOSEN = False

# =====================================================================
#  DATA  (edit here)
# =====================================================================
CWS_URL = "https://clients2.google.com/service/update2/crx"

EXT_CHROMIUM = [
    {"name": "uBlock Origin Lite", "id": "ddkjiahejlhfcafbddmgiahcphecmpfh"},
    {"name": "Privacy Badger",     "id": "pkehgijcmpdhfbdbbnkijodmdjhbjlgp"},
    {"name": "ClearURLs",          "id": "lckanjgmijmafbedllaakclkaicjfmnk"},
]
EXT_GECKO = [
    {"name": "uBlock Origin",  "id": "uBlock0@raymondhill.net",                "slug": "ublock-origin"},
    {"name": "Privacy Badger", "id": "jid1-MnnxcxisBPnSXQ@jetpack",             "slug": "privacy-badger17"},
    {"name": "CanvasBlocker",  "id": "CanvasBlocker@kkapsner.de",               "slug": "canvasblocker"},
    {"name": "ClearURLs",      "id": "{74145f27-f039-47ce-a470-a662b129930a}",  "slug": "clearurls"},
]

# IDs from memory - verify in the browser's extension page after install.
PASSWORD_MANAGERS = {
    "Bitwarden":  {"name": "Bitwarden",   "note": "free, account, open source",
                   "chromium": "nngceckbapebfimnlniiiahkandclblb", "gecko": "{446900e4-71c2-419f-a6a7-df9c091e268b}",
                   "slug": "bitwarden-password-manager", "desktop": None},
    "ProtonPass": {"name": "Proton Pass", "note": "free tier, Proton account",
                   "chromium": "ghmbeldphafepmbegfdlkpapadhbakde", "gecko": "78272b6fa58f4a1abaac99321d503a20@proton.me",
                   "slug": "proton-pass", "desktop": None},
    "1Password":  {"name": "1Password",   "note": "paid, account",
                   "chromium": "aeblfdkhhhdcdjpifhhbdiojplfjncoa", "gecko": "{d634138d-c276-4fc8-924b-40a0ea21d284}",
                   "slug": "1password-x-password-manager", "desktop": None},
    "KeePassXC":  {"name": "KeePassXC",   "note": "NO account, local file (also installs desktop app)",
                   "chromium": "oboonakemofpalcgghocfoadofidjkkk", "gecko": "keepassxc-browser@keepassxc.org",
                   "slug": "keepassxc-browser", "desktop": "KeePassXC"},
}

BRAVE_POLICIES = {
    "BraveRewardsDisabled": True,
    "BraveWalletDisabled": True,
    "BraveVPNDisabled": True,
    "BraveAIChatEnabled": False,
    "BraveNewsDisabled": True,
    "BraveTalkDisabled": True,
    "SyncDisabled": True,
    "TorDisabled": True,
    "PasswordManagerEnabled": False,
    "DnsOverHttpsMode": "automatic",
}

COMMON_CHROMIUM = {
    "MetricsReportingEnabled": False,
    "UrlKeyedAnonymizedDataCollectionEnabled": False,
    "SpellCheckServiceEnabled": False,
    "SearchSuggestEnabled": False,
    "BackgroundModeEnabled": False,
    "PromotionalTabsEnabled": False,
    "BlockThirdPartyCookies": True,
    "DnsOverHttpsMode": "automatic",
    "AutofillCreditCardEnabled": False,
    "AutofillAddressEnabled": False,
    "PasswordManagerEnabled": False,
    # Sync + browser sign-in are intentionally NOT blocked (Edge/Chrome break without sign-in)
}
CHROME_POLICIES = {**COMMON_CHROMIUM,
    "WebRtcIPHandling": "default_public_interface_only",
    "PrivacySandboxPromptEnabled": False,
    "PrivacySandboxAdMeasurementEnabled": False,
    "PrivacySandboxAdTopicsEnabled": False,
    "PrivacySandboxSiteEnabledAdsEnabled": False,
    "GenAiDefaultSettings": 2,
    "ShoppingListEnabled": False,
}
# Edge defaults are suggestions. Replace with your own list.
EDGE_POLICIES = {**COMMON_CHROMIUM,
    "HubsSidebarEnabled": False,
    "EdgeShoppingAssistantEnabled": False,
    "ShowRecommendationsEnabled": False,
    "PersonalizationReportingEnabled": False,
    "DiagnosticData": 0,
    "StartupBoostEnabled": False,
    "EdgeFollowEnabled": False,
    "ShowMicrosoftRewards": False,
    "NewTabPageContentEnabled": False,
    "Microsoft365CopilotChatIconEnabled": False,
}
VIVALDI_POLICIES = {**COMMON_CHROMIUM, "WebRtcIPHandling": "default_public_interface_only"}

WIPE_TYPES = ["browsing_history", "download_history", "cookies_and_other_site_data",
              "cached_images_and_files", "autofill", "site_settings"]

FIREFOX_POLICIES = json.loads(r'''
{
  "AIControls": { "Default": { "Locked": true, "Value": "blocked" } },
  "AutofillAddressEnabled": false,
  "AutofillCreditCardEnabled": false,
  "DNSOverHTTPS": { "Enabled": true, "Fallback": false, "Locked": true, "ProviderURL": "https://dns.quad9.net/dns-query" },
  "DisableFeedbackCommands": true,
  "DisableFirefoxAccounts": true,
  "DisableFirefoxStudies": true,
  "DisableFormHistory": true,
  "DisableProfileImport": true,
  "DisableRemoteImprovements": true,
  "DisableSetDesktopBackground": true,
  "DisableTelemetry": true,
  "EnableTrackingProtection": {
    "BaselineExceptions": false, "Category": "strict", "ConvenienceExceptions": false,
    "Cryptomining": true, "EmailTracking": true, "Fingerprinting": true, "Locked": true,
    "SuspectedFingerprinting": true, "Value": true
  },
  "FirefoxHome": {
    "Highlights": false, "Locked": true, "Pocket": false, "Search": false, "Snippets": false,
    "SponsoredPocket": false, "SponsoredStories": false, "SponsoredTopSites": false,
    "Stories": false, "TopSites": false, "Weather": false, "Widgets": { "Enabled": false }
  },
  "FirefoxSuggest": { "ImproveSuggest": false, "Locked": true, "SponsoredSuggestions": false, "WebSuggestions": false },
  "Homepage": { "Locked": true, "StartPage": "none" },
  "HttpsOnlyMode": "force_enabled",
  "NetworkPrediction": false,
  "NewTabPage": false,
  "OfferToSaveLogins": false,
  "OverrideFirstRunPage": "",
  "OverridePostUpdatePage": "",
  "PasswordManagerEnabled": false,
  "SanitizeOnShutdown": {
    "Cache": true, "Cookies": true, "Downloads": true, "FormData": true, "History": true,
    "Locked": true, "OfflineApps": true, "Sessions": true, "SiteSettings": true
  },
  "SearchEngines": {
    "Default": "DuckDuckGo", "PreventInstalls": true,
    "Remove": ["Bing", "Google", "Perplexity", "Reddit", "Wikipedia (en)", "YouTube", "eBay"]
  },
  "SearchSuggestEnabled": false,
  "UserMessaging": {
    "ExtensionRecommendations": false, "FeatureRecommendations": false, "FirefoxLabs": false,
    "Locked": true, "MoreFromMozilla": false, "SkipOnboarding": true,
    "UrlbarInterventions": false, "WhatsNew": false
  }
}
''')

# ---- installable apps ----
# bins: commands/paths that prove it's installed natively; flatpak: Flathub ID (only used as fallback)
APPS = {
    "LibreWolf": {"name": "LibreWolf",          "group": "Private", "bins": ["librewolf"],                              "flatpak": "io.gitlab.librewolf-community"},
    "Helium":    {"name": "Helium",             "group": "Private", "bins": ["helium", "helium-browser", "/opt/helium/helium.AppImage"], "flatpak": None},
    "Tor":       {"name": "Tor Browser",        "group": "Private", "bins": ["torbrowser-launcher"],                    "flatpak": "org.torproject.torbrowser-launcher"},
    "Mullvad":   {"name": "Mullvad Browser",    "group": "Private", "bins": ["mullvad-browser"],                        "flatpak": "net.mullvad.MullvadBrowser"},
    "Zen":       {"name": "Zen Browser",        "group": "Private", "bins": ["zen", "/opt/zen/zen"],                    "flatpak": "app.zen_browser.zen"},
    "Ungoogled": {"name": "Ungoogled Chromium", "group": "Private", "bins": ["ungoogled-chromium"],                     "flatpak": "io.github.ungoogled_software.ungoogled_chromium"},
    "Vivaldi":   {"name": "Vivaldi",            "group": "Other",   "bins": ["vivaldi", "vivaldi-stable"],              "flatpak": "com.vivaldi.Vivaldi"},
    "Brave":     {"name": "Brave",              "group": "Other",   "bins": ["brave-browser", "brave"],                 "flatpak": "com.brave.Browser"},
    "Firefox":   {"name": "Firefox",            "group": "Other",   "bins": ["firefox", "firefox-esr"],                 "flatpak": "org.mozilla.firefox"},
    "Chrome":    {"name": "Google Chrome",      "group": "Other",   "bins": ["google-chrome-stable", "google-chrome"],  "flatpak": "com.google.Chrome"},
    "Edge":      {"name": "Microsoft Edge",     "group": "Other",   "bins": ["microsoft-edge-stable", "microsoft-edge"], "flatpak": None},
    "KeePassXC": {"name": "KeePassXC",          "group": "Tool",    "bins": ["keepassxc"],                              "flatpak": "org.keepassxc.KeePassXC"},
}

# ---- browsers that can be hardened (native installs only: Flatpak sandboxes can't read host policy dirs) ----
HARDEN = {
    "Brave":   {"name": "Brave",   "kind": "chromium", "app": "Brave",   "dir": "/etc/brave/policies/managed",       "policies": BRAVE_POLICIES,   "ask_wipe": True,  "priv_ext": False, "hint": "built-in Shields, no extensions needed"},
    "Edge":    {"name": "Edge",    "kind": "chromium", "app": "Edge",    "dir": "/etc/opt/edge/policies/managed",    "policies": EDGE_POLICIES,    "ask_wipe": False, "priv_ext": True,  "hint": "not private, but de-bloated"},
    "Chrome":  {"name": "Chrome",  "kind": "chromium", "app": "Chrome",  "dir": "/etc/opt/chrome/policies/managed",  "policies": CHROME_POLICIES,  "ask_wipe": False, "priv_ext": True,  "hint": "limited: policies + uBlock etc."},
    "Vivaldi": {"name": "Vivaldi", "kind": "chromium", "app": "Vivaldi", "dir": "/etc/vivaldi/policies/managed",     "policies": VIVALDI_POLICIES, "ask_wipe": True,  "priv_ext": False, "hint": "native blocker; policies + password manager"},
    "Firefox": {"name": "Firefox", "kind": "gecko",    "app": "Firefox", "files": ["/etc/firefox/policies/policies.json"], "ask_wipe": True, "priv_ext": True, "hint": "policies.json + extensions"},
    "Zen":     {"name": "Zen",     "kind": "gecko",    "app": "Zen",
               "dirs": ["/opt/zen", "/opt/zen-browser-bin", "/opt/zen-browser", "/usr/lib/zen", "/usr/lib/zen-browser"],
               "ask_wipe": True, "priv_ext": True, "hint": "same policies as Firefox"},
}


# =====================================================================
#  UI HELPERS
# =====================================================================
COLORS = {"red": "31", "green": "32", "yellow": "33", "cyan": "36", "dim": "90"}


def out(msg="", color=None):
    with open(LOG, "a", encoding="utf-8") as f:
        f.write(msg + "\n")
    if color and sys.stdout.isatty():
        print(f"\033[{COLORS[color]}m{msg}\033[0m")
    else:
        print(msg)


def read_line(prompt):
    if sys.stdin.isatty():
        try:
            return input(prompt)
        except EOFError:
            return ""
    try:
        with open("/dev/tty", "r+") as tty:
            tty.write(prompt)
            tty.flush()
            return tty.readline().rstrip("\n")
    except OSError:
        return ""


def ask_yes(question, default_yes, auto_value):
    if AUTO:
        return auto_value
    hint = "[Y/n]" if default_yes else "[y/N]"
    a = read_line(f"  {question} {hint} ").strip().lower()
    if a == "":
        return default_yes
    return a in ("y", "yes")


def pause():
    read_line("\nEnter to continue")


def clear():
    if sys.stdout.isatty():
        os.system("clear")


def parse_selection(text, count):
    t = text.strip().lower()
    if t in ("a", "all"):
        return list(range(1, count + 1))
    picks = []
    for tok in t.replace(",", " ").split():
        if "-" in tok:
            a, _, b = tok.partition("-")
            if a.isdigit() and b.isdigit():
                picks += list(range(int(a), int(b) + 1))
        elif tok.isdigit():
            picks.append(int(tok))
    seen, res = set(), []
    for p in picks:
        if 1 <= p <= count and p not in seen:
            seen.add(p)
            res.append(p)
    return res


def resolve_names(names, table):
    flat = []
    for n in names:
        flat += [x for x in n.split(",") if x]
    if any(x.lower() == "all" for x in flat):
        return list(table.keys())
    res = []
    for n in flat:
        hit = next((k for k in table if k.lower() == n.lower()), None)
        if hit:
            res.append(hit)
        else:
            out(f"Unknown name: {n}  (valid: {', '.join(table)})", "red")
    return res


# =====================================================================
#  SYSTEM HELPERS
# =====================================================================
def detect_distro():
    global FAMILY, IS_UBUNTU
    info = {}
    try:
        for line in Path("/etc/os-release").read_text().splitlines():
            k, _, v = line.partition("=")
            info[k] = v.strip().strip('"')
    except OSError:
        pass
    ids = [info.get("ID", "")] + info.get("ID_LIKE", "").split()
    IS_UBUNTU = "ubuntu" in ids
    if "arch" in ids:
        FAMILY = "arch"
    elif "debian" in ids or "ubuntu" in ids:
        FAMILY = "debian"
    elif "fedora" in ids or "rhel" in ids or "centos" in ids:
        FAMILY = "fedora"
    else:
        FAMILY = None
    return info.get("PRETTY_NAME", "unknown")


def run(cmd, root=False, check=True, data=None):
    if root and os.geteuid() != 0:
        cmd = ["sudo"] + cmd
    out("$ " + " ".join(cmd), "dim")
    if DRY:
        return True
    try:
        r = subprocess.run(cmd, input=data, text=True)
    except FileNotFoundError:
        out(f"  command not found: {cmd[0]}", "red")
        return False
    if r.returncode != 0 and check:
        out(f"  failed (exit {r.returncode})", "yellow")
    return r.returncode == 0


def download(url, dest):
    out(f"  download {url}", "dim")
    if DRY:
        return True
    try:
        req = urllib.request.Request(url, headers={"User-Agent": "BrowserThingz"})
        with urllib.request.urlopen(req, timeout=60) as r, open(dest, "wb") as f:
            shutil.copyfileobj(r, f)
        return True
    except Exception as e:  # noqa: BLE001
        out(f"  download failed: {e}", "red")
        return False


def json_get(url):
    req = urllib.request.Request(url, headers={"User-Agent": "BrowserThingz", "Accept": "application/vnd.github+json"})
    with urllib.request.urlopen(req, timeout=60) as r:
        return json.load(r)


def tmpfile(suffix=""):
    fd, p = tempfile.mkstemp(suffix=suffix)
    os.close(fd)
    return p


def write_root(path, content, mode="644"):
    out(f"  write {path}", "dim")
    if DRY:
        return True
    tmp = tmpfile()
    Path(tmp).write_text(content)
    ok = run(["install", "-D", "-m", mode, tmp, str(path)], root=True)
    os.unlink(tmp)
    return ok


def install_file_root(src, dest, mode="644"):
    return run(["install", "-D", "-m", mode, src, dest], root=True)


def which_any(items):
    for b in items:
        if b.startswith("/"):
            if os.path.exists(b):
                return True
        elif shutil.which(b):
            return True
    return False


_flatpak_cache = None


def flatpak_ids():
    global _flatpak_cache
    if _flatpak_cache is None:
        _flatpak_cache = set()
        if shutil.which("flatpak"):
            try:
                r = subprocess.run(["flatpak", "list", "--app", "--columns=application"], capture_output=True, text=True)
                _flatpak_cache = set(r.stdout.split())
            except OSError:
                pass
    return _flatpak_cache


def installed_native(key):
    return which_any(APPS[key]["bins"])


def installed_any(key):
    a = APPS[key]
    return installed_native(key) or bool(a["flatpak"] and a["flatpak"] in flatpak_ids())


def aur_helper():
    if os.geteuid() == 0:
        return None
    return shutil.which("yay") or shutil.which("paru")


def pm_install(pkgs):
    if FAMILY == "debian":
        return run(["apt-get", "install", "-y"] + pkgs, root=True)
    if FAMILY == "fedora":
        return run(["dnf", "install", "-y"] + pkgs, root=True)
    if FAMILY == "arch":
        return run(["pacman", "-S", "--noconfirm", "--needed"] + pkgs, root=True)
    out("Unsupported distro.", "red")
    return False


def aur_install(pkg):
    h = aur_helper()
    if not h:
        out(f"  no AUR helper (yay/paru) or running as root - skipping AUR package {pkg}", "yellow")
        return False
    return run([h, "-S", "--noconfirm", "--needed", pkg])


def flatpak_install(fid):
    if not fid:
        return False
    if not shutil.which("flatpak"):
        if not pm_install(["flatpak"]):
            return False
    run(["flatpak", "remote-add", "--user", "--if-not-exists", "flathub", "https://dl.flathub.org/repo/flathub.flatpakrepo"])
    ok = run(["flatpak", "install", "--user", "-y", "flathub", fid])
    if ok:
        out("  NOTE: Flatpak installs can't be hardened by this tool (sandbox can't read host policy folders).", "yellow")
    return ok


def apt_repo(name, key_url, key_file, line):
    tmp = tmpfile()
    if not download(key_url, tmp):
        return False
    ok = install_file_root(tmp, key_file) if not DRY else True
    if not ok:
        return False
    if not write_root(f"/etc/apt/sources.list.d/{name}.list", line + "\n"):
        return False
    return run(["apt-get", "update"], root=True)


def rpm_repo_url(name, url):
    tmp = tmpfile()
    if not download(url, tmp):
        return False
    return DRY or install_file_root(tmp, f"/etc/yum.repos.d/{name}.repo")


def rpm_repo_text(name, text):
    return write_root(f"/etc/yum.repos.d/{name}.repo", text)


def first_ok(*steps):
    for s in steps:
        if s():
            return True
    return False


def arch_name():
    return "x86_64" if X86 else "aarch64"


def write_desktop(name, exec_line, filename):
    content = ("[Desktop Entry]\nType=Application\nName=%s\nExec=%s\nTerminal=false\n"
               "Categories=Network;WebBrowser;\nStartupNotify=true\n" % (name, exec_line))
    write_root(f"/usr/share/applications/{filename}.desktop", content)


# =====================================================================
#  INSTALL RECIPES
# =====================================================================
def inst_brave():
    if FAMILY == "debian":
        k = "/usr/share/keyrings/brave-browser-archive-keyring.gpg"
        return apt_repo("brave-browser-release", "https://brave-browser-apt-release.s3.brave.com/brave-browser-archive-keyring.gpg", k,
                        f"deb [signed-by={k}] https://brave-browser-apt-release.s3.brave.com/ stable main") and pm_install(["brave-browser"])
    if FAMILY == "fedora":
        return (rpm_repo_url("brave-browser", "https://brave-browser-rpm-release.s3.brave.com/brave-browser.repo")
                and run(["rpm", "--import", "https://brave-browser-rpm-release.s3.brave.com/brave-core.asc"], root=True)
                and pm_install(["brave-browser"]))
    return first_ok(lambda: aur_install("brave-bin"), lambda: flatpak_install(APPS["Brave"]["flatpak"]))


def inst_chrome():
    if not X86 and FAMILY != "arch":
        out("  Google ships Chrome for x86_64 only on Linux.", "red")
        return False
    if FAMILY == "debian":
        tmp = tmpfile(".deb")
        return download("https://dl.google.com/linux/direct/google-chrome-stable_current_amd64.deb", tmp) and run(["apt-get", "install", "-y", tmp], root=True)
    if FAMILY == "fedora":
        tmp = tmpfile(".rpm")
        return download("https://dl.google.com/linux/direct/google-chrome-stable_current_x86_64.rpm", tmp) and run(["dnf", "install", "-y", tmp], root=True)
    return first_ok(lambda: aur_install("google-chrome"), lambda: flatpak_install(APPS["Chrome"]["flatpak"]))


def inst_edge():
    key = "https://packages.microsoft.com/keys/microsoft.asc"
    if FAMILY == "debian":
        k = "/usr/share/keyrings/microsoft-edge.asc"
        return apt_repo("microsoft-edge", key, k,
                        f"deb [arch=amd64 signed-by={k}] https://packages.microsoft.com/repos/edge stable main") and pm_install(["microsoft-edge-stable"])
    if FAMILY == "fedora":
        text = ("[microsoft-edge]\nname=Microsoft Edge\nbaseurl=https://packages.microsoft.com/yumrepos/edge\n"
                "enabled=1\ngpgcheck=1\ngpgkey=https://packages.microsoft.com/keys/microsoft.asc\n")
        return rpm_repo_text("microsoft-edge", text) and run(["rpm", "--import", key], root=True) and pm_install(["microsoft-edge-stable"])
    return aur_install("microsoft-edge-stable-bin")


def inst_vivaldi():
    key = "https://repo.vivaldi.com/archive/linux_signing_key.pub"
    if FAMILY == "debian":
        k = "/usr/share/keyrings/vivaldi.asc"
        return apt_repo("vivaldi", key, k, f"deb [signed-by={k}] https://repo.vivaldi.com/archive/deb/ stable main") and pm_install(["vivaldi-stable"])
    if FAMILY == "fedora":
        text = ("[vivaldi]\nname=vivaldi\nbaseurl=https://repo.vivaldi.com/archive/rpm/$basearch\n"
                "enabled=1\ngpgcheck=1\ngpgkey=https://repo.vivaldi.com/archive/linux_signing_key.pub\n")
        return rpm_repo_text("vivaldi", text) and run(["rpm", "--import", key], root=True) and pm_install(["vivaldi-stable"])
    return first_ok(lambda: pm_install(["vivaldi"]), lambda: flatpak_install(APPS["Vivaldi"]["flatpak"]))


def inst_firefox():
    if FAMILY == "debian":
        if IS_UBUNTU:
            # Ubuntu's apt 'firefox' is a snap shim. Use Mozilla's own apt repo instead.
            k = "/etc/apt/keyrings/packages.mozilla.org.asc"
            ok = apt_repo("mozilla", "https://packages.mozilla.org/apt/repo-signing-key.gpg", k,
                          f"deb [signed-by={k}] https://packages.mozilla.org/apt mozilla main")
            ok = ok and write_root("/etc/apt/preferences.d/mozilla", "Package: *\nPin: origin packages.mozilla.org\nPin-Priority: 1000\n")
            return ok and run(["apt-get", "update"], root=True) and pm_install(["firefox"])
        return first_ok(lambda: pm_install(["firefox-esr"]), lambda: pm_install(["firefox"]))
    return pm_install(["firefox"])


def inst_librewolf():
    if FAMILY == "debian":
        return first_ok(
            lambda: pm_install(["extrepo"]) and run(["extrepo", "enable", "librewolf"], root=True)
                    and run(["apt-get", "update"], root=True) and pm_install(["librewolf"]),
            lambda: flatpak_install(APPS["LibreWolf"]["flatpak"]))
    if FAMILY == "fedora":
        return first_ok(
            lambda: rpm_repo_url("librewolf", "https://repo.librewolf.net/librewolf.repo") and pm_install(["librewolf"]),
            lambda: flatpak_install(APPS["LibreWolf"]["flatpak"]))
    return first_ok(lambda: aur_install("librewolf-bin"), lambda: flatpak_install(APPS["LibreWolf"]["flatpak"]))


def inst_tor():
    return first_ok(lambda: pm_install(["torbrowser-launcher"]), lambda: flatpak_install(APPS["Tor"]["flatpak"]))


def inst_mullvad():
    if FAMILY == "debian":
        k = "/usr/share/keyrings/mullvad-keyring.asc"
        return first_ok(
            lambda: apt_repo("mullvad", "https://repository.mullvad.net/deb/mullvad-keyring.asc", k,
                             f"deb [signed-by={k} arch=amd64] https://repository.mullvad.net/deb/stable stable main") and pm_install(["mullvad-browser"]),
            lambda: flatpak_install(APPS["Mullvad"]["flatpak"]))
    if FAMILY == "fedora":
        return first_ok(
            lambda: rpm_repo_url("mullvad", "https://repository.mullvad.net/rpm/stable/mullvad.repo") and pm_install(["mullvad-browser"]),
            lambda: flatpak_install(APPS["Mullvad"]["flatpak"]))
    return first_ok(lambda: aur_install("mullvad-browser-bin"), lambda: flatpak_install(APPS["Mullvad"]["flatpak"]))


def inst_ungoogled():
    if FAMILY == "arch" and aur_install("ungoogled-chromium-bin"):
        return True
    return flatpak_install(APPS["Ungoogled"]["flatpak"])


def inst_zen():
    # Tarball into /opt/zen on every distro: that keeps distribution/policies.json reachable for hardening.
    url = f"https://github.com/zen-browser/desktop/releases/latest/download/zen.linux-{arch_name()}.tar.xz"
    tmp = tmpfile(".tar.xz")
    if not download(url, tmp):
        return False
    if DRY:
        out("  (dry run) would extract to /opt/zen, link /usr/local/bin/zen, add desktop entry", "dim")
        return True
    work = tempfile.mkdtemp()
    if not run(["tar", "-xJf", tmp, "-C", work]):
        return False
    src = Path(work) / "zen"
    if not src.exists():
        kids = list(Path(work).iterdir())
        if len(kids) != 1:
            out("  unexpected archive layout", "red")
            return False
        src = kids[0]
    run(["rm", "-rf", "/opt/zen"], root=True)
    if not run(["mv", str(src), "/opt/zen"], root=True):
        return False
    run(["ln", "-sf", "/opt/zen/zen", "/usr/local/bin/zen"], root=True)
    write_desktop("Zen Browser", "/opt/zen/zen %u", "zen-browser")
    return True


def inst_helium():
    if FAMILY == "arch" and aur_install("helium-browser-bin"):
        return True
    out("  Fetching Helium AppImage from GitHub releases...", "cyan")
    try:
        rel = json_get("https://api.github.com/repos/imputnet/helium-linux/releases/latest")
    except Exception as e:  # noqa: BLE001
        out(f"  GitHub lookup failed: {e}", "red")
        return False
    want = "x86_64" if X86 else "arm64"
    asset = next((a for a in rel.get("assets", [])
                  if a["name"].lower().endswith(".appimage") and (want in a["name"].lower() or ("aarch64" in a["name"].lower() and not X86))), None)
    if not asset:
        out("  No matching AppImage asset. Check the releases page manually.", "red")
        return False
    tmp = tmpfile(".AppImage")
    if not download(asset["browser_download_url"], tmp):
        return False
    digest = asset.get("digest") or ""
    if digest.startswith("sha256:") and not DRY:
        actual = hashlib.sha256(Path(tmp).read_bytes()).hexdigest()
        if actual.lower() != digest.split(":", 1)[1].lower():
            os.unlink(tmp)
            out("  SHA256 MISMATCH - download deleted, install aborted.", "red")
            return False
        out("  SHA256 verified.", "green")
    else:
        out("  No published checksum - hash check skipped.", "yellow")
    # AppImages need FUSE 2 to run
    fuse = {"debian": ["libfuse2t64"], "fedora": ["fuse-libs"], "arch": ["fuse2"]}.get(FAMILY, [])
    if fuse and not pm_install(fuse) and FAMILY == "debian":
        pm_install(["libfuse2"])
    install_file_root(tmp, "/opt/helium/helium.AppImage", "755")
    run(["ln", "-sf", "/opt/helium/helium.AppImage", "/usr/local/bin/helium"], root=True)
    write_desktop("Helium", "/opt/helium/helium.AppImage %U", "helium")
    return True


def inst_keepassxc():
    return first_ok(lambda: pm_install(["keepassxc"]), lambda: flatpak_install(APPS["KeePassXC"]["flatpak"]))


RECIPES = {
    "LibreWolf": inst_librewolf, "Helium": inst_helium, "Tor": inst_tor, "Mullvad": inst_mullvad,
    "Zen": inst_zen, "Ungoogled": inst_ungoogled, "Vivaldi": inst_vivaldi, "Brave": inst_brave,
    "Firefox": inst_firefox, "Chrome": inst_chrome, "Edge": inst_edge, "KeePassXC": inst_keepassxc,
}


def install_app(key):
    a = APPS[key]
    if installed_any(key):
        out(f"{a['name']} already installed - skipping.", "dim")
        return
    out(f"\nInstalling {a['name']} ...", "cyan")
    if FAMILY is None:
        out("Unsupported distro (need Fedora, Ubuntu/Debian or Arch family).", "red")
        return
    if FAMILY == "debian" and not DRY:
        run(["apt-get", "update"], root=True, check=False)
    ok = RECIPES[key]()
    out(f"{a['name']}: {'done' if ok else 'FAILED - see messages above'}", "green" if ok else "red")


# =====================================================================
#  BACKUPS  (~/Downloads/BrowserThingz-Backup/<timestamp>)
# =====================================================================
def downloads_dir():
    try:
        r = subprocess.run(["xdg-user-dir", "DOWNLOAD"], capture_output=True, text=True)
        p = r.stdout.strip()
        if p and p != str(Path.home()):
            return Path(p)
    except OSError:
        pass
    return Path.home() / "Downloads"


def backup_root():
    return downloads_dir() / "BrowserThingz-Backup"


def new_backup_session():
    global BACKUP_DIR
    if BACKUP_DIR is None:
        BACKUP_DIR = backup_root() / time.strftime("%Y%m%d-%H%M%S")
        if not DRY:
            BACKUP_DIR.mkdir(parents=True, exist_ok=True)
        out(f"  backup folder: {BACKUP_DIR}", "dim")


def backup_file(name, path):
    if name in BACKED_UP:
        return
    new_backup_session()
    path = Path(path)
    existed = path.exists()
    if not DRY:
        if existed:
            try:
                shutil.copy(path, BACKUP_DIR / f"{name}.bak")
            except PermissionError:
                run(["cp", str(path), str(BACKUP_DIR / f"{name}.bak")], root=True)
        meta = {"file": str(path), "existed": existed, "backup": f"{name}.bak"}
        (BACKUP_DIR / f"{name}.meta.json").write_text(json.dumps(meta, indent=2))
    BACKED_UP.add(name)


def restore_backup():
    root = backup_root()
    sets = sorted([d for d in root.iterdir() if d.is_dir()], reverse=True) if root.exists() else []
    if not sets:
        out(f"No backups found in {root}", "yellow")
        return
    out(f"\nBackups in {root}")
    for i, d in enumerate(sets, 1):
        names = ", ".join(p.name.replace(".meta.json", "") for p in sorted(d.glob("*.meta.json")))
        out(f"  {i}) {d.name}   [{names}]")
    pick = "1" if AUTO else read_line("Restore which? (Enter = 1, b = back) ").strip()
    if pick == "b":
        return
    pick = pick or "1"
    if not pick.isdigit() or not (1 <= int(pick) <= len(sets)):
        out("Invalid.", "red")
        return
    d = sets[int(pick) - 1]
    for mf in sorted(d.glob("*.meta.json")):
        m = json.loads(mf.read_text())
        if m["existed"]:
            run(["install", "-D", "-m", "644", str(d / m["backup"]), m["file"]], root=True)
            out(f"  restored {m['file']}")
        elif Path(m["file"]).exists():
            run(["rm", "-f", m["file"]], root=True)
            out(f"  removed {m['file']} (did not exist before)")
    out("Restore done. Restart the browsers.", "green")


# =====================================================================
#  HARDEN / DEBLOAT
# =====================================================================
def build_chromium_policy(h, wipe, priv_ext, pm):
    pol = dict(h["policies"])
    if wipe:
        pol["ClearBrowsingDataOnExitList"] = list(WIPE_TYPES)
    forcelist = []
    if priv_ext:
        forcelist += [f"{e['id']};{CWS_URL}" for e in EXT_CHROMIUM]
    if pm:
        forcelist.append(f"{pm['chromium']};{CWS_URL}")
    if forcelist:
        pol["ExtensionInstallForcelist"] = forcelist
    return pol


def build_gecko_policy(wipe, priv_ext, pm):
    pol = json.loads(json.dumps(FIREFOX_POLICIES))   # deep copy
    if not wipe:
        pol.pop("SanitizeOnShutdown", None)
    es = {}
    if priv_ext:
        for e in EXT_GECKO:
            es[e["id"]] = {"installation_mode": "force_installed",
                           "install_url": f"https://addons.mozilla.org/firefox/downloads/latest/{e['slug']}/latest.xpi"}
    if pm:
        es[pm["gecko"]] = {"installation_mode": "force_installed",
                           "install_url": f"https://addons.mozilla.org/firefox/downloads/latest/{pm['slug']}/latest.xpi"}
    if es:
        pol["ExtensionSettings"] = es
    pol["Preferences"] = {"privacy.fingerprintingProtection": {"Value": True, "Status": "default"}}
    return {"policies": pol}


def gecko_policy_file(h):
    if "files" in h:
        return Path(h["files"][0])
    for d in h["dirs"]:
        if Path(d).is_dir() and (Path(d) / h["name"].lower()).exists():
            return Path(d) / "distribution" / "policies.json"
    return None


def policy_file(h):
    if h["kind"] == "chromium":
        return Path(h["dir"]) / "browserthingz.json"
    return gecko_policy_file(h)


def get_password_manager_choice():
    global PM_CHOICE, PM_CHOSEN
    if PM_CHOSEN:
        return PM_CHOICE
    PM_CHOSEN = True
    keys = list(PASSWORD_MANAGERS)
    pick = None
    if AUTO:
        want = ARGS.password_manager
        if want.lower() == "none":
            pick = None
        else:
            pick = next((k for k in keys if k.lower() == want.lower()), None)
            if not pick:
                out(f"Unknown password manager '{want}' - using Bitwarden.", "yellow")
                pick = "Bitwarden"
    else:
        out("\n  The browser's built-in password manager is being turned off. Pick a replacement:", "yellow")
        for i, k in enumerate(keys, 1):
            m = PASSWORD_MANAGERS[k]
            out(f"    {i}) {m['name']:<12} {m['note']}")
        out(f"    {len(keys) + 1}) None")
        a = read_line("  Pick [1] ").strip() or "1"
        if a.isdigit() and 1 <= int(a) <= len(keys):
            pick = keys[int(a) - 1]
    PM_CHOICE = pick
    if pick:
        d = PASSWORD_MANAGERS[pick]["desktop"]
        if d and not installed_any(d):
            install_app(d)
        if pick == "KeePassXC":
            out("  NOTE: in KeePassXC enable Settings > Browser Integration for each browser.", "yellow")
    return PM_CHOICE


def harden(key):
    h = HARDEN[key]
    out(f"\n--- {h['name']} ---", "cyan")
    app = h["app"]
    if not installed_native(app):
        if installed_any(app):
            out(f"{h['name']} is only installed as a Flatpak - policies can't reach it. Install the native package first.", "yellow")
        else:
            out(f"{h['name']} is not installed - skipping. (Install it from the Install menu first.)", "yellow")
        return
    wipe = False
    if h["ask_wipe"]:
        wipe = ask_yes(f"Wipe browsing data (cookies, history, cache) every time you close {h['name']}?  No = stay signed in to websites.",
                       False, ARGS.wipe_on_close)
    priv_ext = False
    if h["priv_ext"]:
        priv_ext = ask_yes("Install uBlock + privacy extensions (uBlock, Privacy Badger, ClearURLs...)?", True, not ARGS.no_extensions)
    else:
        out(f"  {h['name']} has a native blocker - uBlock not added.", "dim")
    name = get_password_manager_choice()
    pm = PASSWORD_MANAGERS[name] if name else None

    if h["kind"] == "chromium":
        pol = build_chromium_policy(h, wipe, priv_ext, pm)
        path = policy_file(h)
    else:
        pol = build_gecko_policy(wipe, priv_ext, pm)
        path = policy_file(h)
        if path is None:
            out(f"{h['name']} install folder not found.", "red")
            return
    backup_file(h["name"], path)
    if write_root(str(path), json.dumps(pol, indent=2) + "\n"):
        out(f"  wrote {path}  ({len(pol.get('policies', pol))} policies)")
    notes = {
        "Vivaldi": "NOTE: turn on tracker blocking in Vivaldi: Settings > Privacy > Tracker and Ad Blocking > Block Trackers and Ads. Policies can't force it.",
        "Chrome": "NOTE: Chrome is limited to policies + extensions. Check chrome://policy and chrome://extensions after restart.",
        "Edge": "NOTE: check edge://policy. If extensions don't auto-install, add them once from the store.",
    }
    if key in notes:
        out("  " + notes[key], "yellow")


def undo():
    out("Removing policies set by this tool (backup saved first)...", "cyan")
    for key, h in HARDEN.items():
        path = policy_file(h)
        if path is None:
            continue
        if Path(path).exists():
            backup_file(h["name"], path)
            run(["rm", "-f", str(path)], root=True)
            out(f"{h['name']}: removed {path}")


def show_status():
    out("\n== Status ==", "green")
    out(f"Distro family: {FAMILY or 'unsupported'}   flatpak={'yes' if shutil.which('flatpak') else 'no'}   AUR helper={aur_helper() or 'none'}", "dim")
    for key, h in HARDEN.items():
        a = APPS[h["app"]]
        inst = "yes" if installed_native(h["app"]) else ("flatpak" if installed_any(h["app"]) else "no")
        p = policy_file(h)
        pol = "yes" if p and Path(p).exists() else "no"
        out(f"  {a['name']:<20} installed: {inst:<8} hardened: {pol}")
    for key, a in APPS.items():
        if key in HARDEN:
            continue
        inst = "yes" if installed_native(key) else ("flatpak" if installed_any(key) else "no")
        out(f"  {a['name']:<20} installed: {inst:<8} ({a['group'].lower()})")


# =====================================================================
#  MENUS
# =====================================================================
def menu_install():
    keys = list(APPS)
    while True:
        clear()
        out("=== Install browsers ===", "green")
        for i, k in enumerate(keys, 1):
            a = APPS[k]
            mark = "[installed]" if installed_any(k) else ""
            out(f"  {i:>2}) {a['name']:<20} {a['group']:<8} {mark}")
        out("   a) all     b) back")
        s = read_line("Pick (e.g. 1,3 or 1-3) ").strip()
        if s in ("", "b", "0"):
            return
        idx = parse_selection(s, len(keys))
        if not idx:
            out("Invalid choice.", "red")
            time.sleep(1)
            continue
        global _flatpak_cache
        for n in idx:
            install_app(keys[n - 1])
        _flatpak_cache = None
        pause()


def menu_harden():
    keys = list(HARDEN)
    while True:
        clear()
        out("=== Harden / debloat ===", "green")
        for i, k in enumerate(keys, 1):
            h = HARDEN[k]
            mark = "" if installed_native(h["app"]) else "[not installed]"
            out(f"  {i:>2}) {h['name']:<10} {h['hint']:<52} {mark}")
        out("   a) all     b) back")
        out("  (a backup is saved to your Downloads folder before every change)", "dim")
        s = read_line("Pick (e.g. 1,3 or 1-3) ").strip()
        if s in ("", "b", "0"):
            return
        idx = parse_selection(s, len(keys))
        if not idx:
            out("Invalid choice.", "red")
            time.sleep(1)
            continue
        for n in idx:
            harden(keys[n - 1])
        pause()


def menu_main():
    while True:
        clear()
        out("=== BrowserThingz (Linux) ===", "green")
        out(f"{platform.platform()}  |  family: {FAMILY or 'unsupported'}", "dim")
        out("")
        out("  1) Install browsers")
        out("  2) Harden / debloat browsers")
        out("  3) Status")
        out("  4) Undo (remove policies set by this tool)")
        out("  5) Restore from backup")
        out("  0) Exit")
        c = read_line("\nChoice ").strip()
        if c == "1":
            menu_install()
        elif c == "2":
            menu_harden()
        elif c == "3":
            show_status()
            pause()
        elif c == "4":
            undo()
            pause()
        elif c == "5":
            restore_backup()
            pause()
        elif c in ("0", "q", ""):
            return
        else:
            out("Invalid choice.", "red")
            time.sleep(1)


# =====================================================================
#  ENTRY
# =====================================================================
def main():
    global DRY, AUTO, ARGS
    p = argparse.ArgumentParser(description="BrowserThingz for Linux")
    p.add_argument("--install", nargs="+", metavar="NAME", help="names or 'all'")
    p.add_argument("--debloat", nargs="+", metavar="NAME", help="names or 'all'")
    p.add_argument("--wipe-on-close", action="store_true", help="unattended: wipe browsing data on every close (Brave, Vivaldi, Firefox, Zen)")
    p.add_argument("--no-extensions", action="store_true", help="unattended: skip privacy extensions")
    p.add_argument("--password-manager", default="Bitwarden", help="Bitwarden | ProtonPass | 1Password | KeePassXC | None")
    p.add_argument("--undo", action="store_true")
    p.add_argument("--restore", action="store_true", help="restore the most recent backup")
    p.add_argument("--status", action="store_true")
    p.add_argument("--dry-run", action="store_true", help="print commands, change nothing")
    ARGS = p.parse_args()
    DRY = ARGS.dry_run
    AUTO = bool(ARGS.install or ARGS.debloat or ARGS.undo or ARGS.restore or ARGS.status)

    if platform.system() != "Linux":
        print("This is the Linux version. On Windows use Setup.ps1.")
        return 1
    pretty = detect_distro()
    if os.geteuid() == 0:
        out("Running as root: AUR helpers are skipped. Prefer running as your normal user.", "yellow")
    if not AUTO:
        out(f"Detected: {pretty}", "dim")
    if DRY:
        out("DRY RUN - nothing will be changed.", "yellow")
    if shutil.which("sudo") is None and os.geteuid() != 0:
        out("sudo not found. Install sudo or run as root.", "red")
        return 1

    if AUTO:
        if ARGS.status:
            show_status()
        if ARGS.install:
            for k in resolve_names(ARGS.install, APPS):
                install_app(k)
        if ARGS.debloat:
            for k in resolve_names(ARGS.debloat, HARDEN):
                harden(k)
        if ARGS.undo:
            undo()
        if ARGS.restore:
            restore_backup()
    else:
        menu_main()
    out(f"\nLog: {LOG}", "dim")
    if BACKUP_DIR:
        out(f"Backup: {BACKUP_DIR}", "dim")
    return 0


if __name__ == "__main__":
    sys.exit(main())
