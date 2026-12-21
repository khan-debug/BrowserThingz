<p align="center">
  <img src="assets/Logo.png" alt="BrowserThingz" width="160">
</p>

<h1 align="center">BrowserThingz</h1>

# BrowserThingz

Install private browsers, harden/debloat the rest, pick a password manager. One menu tool for **Windows** and **Linux** (Fedora, Ubuntu/Debian, Arch).

| | Windows 10/11 | Linux |
|---|---|---|
| Files | `Setup.ps1` | `Setup.sh` + `Browserthingz.py` |
| Needs | PowerShell 5.1+, admin | `python3` (auto-installed), sudo |
| Installs via | winget, else Chocolatey | distro/vendor repo, AUR, Flatpak, GitHub |
| Policies via | registry (`HKLM\SOFTWARE\Policies`) + Firefox `policies.json` | JSON files in `/etc/.../policies/managed/` |

## Quick start

**Windows** (PowerShell, admin is best; otherwise it asks for UAC and reopens elevated):

```powershell
irm https://raw.githubusercontent.com/khan-debug/BrowserThingz/refs/heads/main/Setup.ps1 | iex
```

**Linux** (normal user, not root; sudo is called only when needed):

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/khan-debug/BrowserThingz/refs/heads/main/Setup.sh)
```

## What it does

- **Install** private browsers: LibreWolf, Helium, Tor Browser, Mullvad Browser, Zen, Ungoogled Chromium
- **Install** others: Vivaldi, Brave, Firefox, Chrome, KeePassXC (Edge too on Linux; it ships with Windows)
- **Harden / debloat** Brave, Edge, Chrome, Vivaldi, Firefox, Zen via enterprise policies
- **Password manager** of your choice replaces the built-in one
- **Backup** to your Downloads folder before every change, plus **Restore** and **Undo**
- **Status** screen, log file, unattended mode

## Menu (same on both)

```
1) Install browsers        pick by number: 1,3  or  1-3  or  a (all)
2) Harden / debloat        same selection style
3) Status                  installed? hardened?
4) Undo                    remove policies set by this tool
5) Restore from backup     pick a backup folder from Downloads
0) Exit
```

## Harden flow (per browser, same rules on both OSes)

1. **Wipe browsing data every time you close it?** Asked for Brave, Vivaldi, Firefox, Zen. Default No = you stay signed in to websites. Yes = cookies, history and cache are cleared on every close. Edge and Chrome are never asked and never wiped, because they break without staying signed in.
2. **Install uBlock + privacy extensions?** Default Yes. Not asked for **Brave** and **Vivaldi** (native blockers). Helium, LibreWolf and Mullvad already ship uBlock Origin and are not hardened by this tool.
3. **Password manager.** The built-in one is **always off** in every browser. You pick a replacement once per run: Bitwarden, Proton Pass, 1Password, KeePassXC (no account, local file, installs the desktop app), or None. Its extension is force-installed in every browser you harden.

Sync and browser sign-in are **not** blocked in Edge, Chrome and Vivaldi. Brave Sync (your list) and Firefox Accounts stay off.

| Browser | Policy | Extras |
|---|---|---|
| Brave | your Brave list | no extensions (Shields) |
| Edge | default list (editable) | uBlock Origin Lite, Privacy Badger, ClearURLs |
| Chrome | policies, WebRTC IP leak policy, Privacy Sandbox off | same extensions |
| Vivaldi | policies, WebRTC policy | turn on its tracker blocker yourself |
| Firefox / Zen | your Firefox list (`policies.json`) | uBlock Origin, Privacy Badger, CanvasBlocker, ClearURLs, fingerprinting protection |

**Clean start page (Edge, Chrome, Vivaldi):** new tab and home page are set to a blank page (`about:blank`): no shortcuts, widgets, AI cards, news or wallpaper. Edge also gets its Copilot/sidebar/shopping/rewards/text-prediction policies turned off. Brave and Firefox/Zen are unchanged (Firefox/Zen already use a blank new tab).

**Extensions in Edge/Chrome:** force-install can silently fail on a PC that isn't domain-joined. Edge needs its own store URL and IDs (Edge Add-ons, from memory, unverified). After applying, the tool prints each extension's name and store link, and on Windows offers to open the pages. Install any that didn't appear in `edge://extensions` / `chrome://extensions` by hand.

Vivaldi: policies can't enable its blocker. Settings > Privacy > Tracker and Ad Blocking > Block Trackers and Ads.
Chrome can't be made truly private. This only reduces tracking via policies and extensions.

## Windows details

- Picks **winget** first, then **Chocolatey**. If neither exists it offers to install Chocolatey.
- Helium: package manager first, else the GitHub release (SHA256 checked when GitHub publishes one).
- Policy locations: Brave `HKLM\SOFTWARE\Policies\BraveSoftware\Brave`, Edge `...\Microsoft\Edge`, Chrome `...\Google\Chrome`, Vivaldi `...\Vivaldi`, Firefox/Zen `<install>\distribution\policies.json`.
- Backups: `Downloads\BrowserThingz-Backup\<yyyyMMdd-HHmmss>\` (registry `.reg` exports and a copy of `policies.json`).
- Undo removes the **whole** vendor policy key. If your PC has other policies there (work/Intune), restore from backup instead.
- Unattended:

```powershell
.\Setup.ps1 -Install LibreWolf,Tor,Zen -Debloat Brave,Firefox -WipeOnClose
.\Setup.ps1 -Debloat all -NoExtensions -PasswordManager KeePassXC
.\Setup.ps1 -Status        # or -Undo
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/khan-debug/BrowserThingz/refs/heads/main/Setup.ps1))) -Install all
```

- Log: `%TEMP%\BrowserThingz-*.log`

## Linux details

Installs try, in order: **vendor repo / distro package -> AUR (Arch) -> Flatpak -> GitHub download**.

| Browser | Ubuntu/Debian | Fedora | Arch |
|---|---|---|---|
| Brave | Brave apt repo | Brave dnf repo | AUR `brave-bin`, else Flatpak |
| Chrome | Google `.deb` | Google `.rpm` | AUR `google-chrome`, else Flatpak |
| Edge | Microsoft apt repo | Microsoft dnf repo | AUR `microsoft-edge-stable-bin` |
| Vivaldi | Vivaldi apt repo | Vivaldi dnf repo | `pacman vivaldi`, else Flatpak |
| Firefox | Mozilla apt repo on Ubuntu (not the snap), `firefox-esr` on Debian | `dnf firefox` | `pacman firefox` |
| LibreWolf | `extrepo`, else Flatpak | LibreWolf repo, else Flatpak | AUR `librewolf-bin`, else Flatpak |
| Tor Browser | `torbrowser-launcher`, else Flatpak | same | same |
| Mullvad | Mullvad repo, else Flatpak | same | AUR, else Flatpak |
| Zen | tarball to `/opt/zen` | same | same |
| Ungoogled Chromium | Flatpak | Flatpak | AUR, else Flatpak |
| Helium | AppImage from GitHub (needs FUSE 2) | same | AUR, else AppImage |
| KeePassXC | distro package, else Flatpak | same | same |

Chrome and Edge are x86_64 only on Linux.

Policy files:

| Browser | File |
|---|---|
| Brave | `/etc/brave/policies/managed/browserthingz.json` |
| Chrome | `/etc/opt/chrome/policies/managed/browserthingz.json` |
| Edge | `/etc/opt/edge/policies/managed/browserthingz.json` |
| Vivaldi | `/etc/vivaldi/policies/managed/browserthingz.json` |
| Firefox | `/etc/firefox/policies/policies.json` |
| Zen | `/opt/zen/distribution/policies.json` |

- **Flatpak browsers can't be hardened.** The sandbox can't read host `/etc`. Install the native package; the menu warns you.
- Backups: `~/Downloads/BrowserThingz-Backup/<timestamp>/`. Undo deletes only the files this tool wrote.
- Unattended:

```bash
curl -fsSL https://raw.githubusercontent.com/khan-debug/BrowserThingz/refs/heads/main/Setup.sh | bash -s -- \
  --install LibreWolf,Tor --debloat Brave,Firefox --wipe-on-close --password-manager KeePassXC
./Browserthingz.py --status      # or --undo, --restore, --dry-run
```

- Flags: `--install`, `--debloat`, `--wipe-on-close`, `--no-extensions`, `--password-manager`, `--undo`, `--restore`, `--status`, `--dry-run` (prints commands, changes nothing)
- Log: `/tmp/BrowserThingz-*.log`

## Names and options

Names: `LibreWolf Helium Tor Mullvad Zen Ungoogled Vivaldi Brave Firefox Chrome KeePassXC` (Debloat also `Edge`, Linux install also `Edge`), or `all`.
Password manager: `Bitwarden` (default) `ProtonPass` `1Password` `KeePassXC` `None`.

## Verify after install

Browsers show "managed by your organization" while policies are active. That is normal. Restart the browser, then check:
`brave://policy`, `chrome://policy`, `edge://policy`, `vivaldi://policy`, `about:policies`, and the extensions page.

## Caveats

- Several package names, repo URLs, Flatpak IDs, extension IDs and some Edge/Chrome policy names are from memory and unverified. Helium's winget ID and silent flag are guesses.
- The Edge policy list is a default I picked. Replace it with yours.
- Tested only by syntax check and Linux `--dry-run` on a Debian-family container. Windows and the Fedora/Arch paths are untested.
- Pin a commit hash in the URLs instead of `main` for a fixed version.
