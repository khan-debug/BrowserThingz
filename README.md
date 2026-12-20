# BrowserThingz

PowerShell menu tool for Windows 10/11.

- **Install** private browsers: LibreWolf, Helium, Tor Browser, Mullvad Browser, Zen, Ungoogled Chromium
- **Install** others: Vivaldi, Brave, Firefox, Chrome (+ KeePassXC)
- **Harden / debloat** Brave, Edge, Chrome, Vivaldi, Firefox, Zen via enterprise policies
- Picks **winget or Chocolatey** automatically (offers to install Chocolatey if neither exists)
- Offers a **password manager** (Bitwarden, Proton Pass, 1Password, or KeePassXC with no account) to replace the built-in one
- **Backup** to your Downloads folder before every change, **Restore** and **Undo**
- **Status** screen, log file, unattended mode

## Run

Paste in PowerShell (admin is best; otherwise it asks for UAC and reopens elevated):

```powershell
irm https://raw.githubusercontent.com/khan-debug/BrowserThingz/refs/heads/main/Setup.ps1 | iex
```

Local file:

```powershell
powershell -ExecutionPolicy Bypass -File .\Setup.ps1
```

## Menu

```
1) Install browsers        pick by number: 1,3  or  1-3  or  a (all)
2) Harden / debloat        same selection style
3) Status                  installed? policies active?
4) Undo                    remove policies set by this tool
5) Restore from backup     pick a backup folder from Downloads
0) Exit
```

## Harden flow (per browser)

1. **Wipe browsing data every time you close it?** (Brave, Vivaldi, Firefox, Zen; default No). No = you stay signed in to websites. Yes = cookies, history and cache are cleared on every close, in any of these browsers. Edge and Chrome are never asked and never wiped, because they break without staying signed in.
2. **Install uBlock + privacy extensions?** (default Yes). Not asked for **Brave** and **Vivaldi** (native blockers). Helium, LibreWolf and Mullvad ship uBlock Origin already and aren't hardened by this tool.
3. The browser's built-in password manager is **always off** (also in Brave, Edge, Chrome, Vivaldi). Browser sync and sign-in are **not** blocked in Edge, Chrome and Vivaldi (Edge/Chrome break without sign-in). Brave Sync (your list) and Firefox Accounts stay off. You pick a replacement once per run:
   Bitwarden, Proton Pass, 1Password, KeePassXC (no account, local file, installs the desktop app), or None.
   The browser extension is force-installed in every browser you harden, whatever you answered above.

What each family gets:

| Browser | Method | Extras |
|---|---|---|
| Brave | registry policies (your list) | no extensions (Shields) |
| Edge | registry policies (default list, editable) | uBlock Origin Lite, Privacy Badger, ClearURLs |
| Chrome | registry policies, WebRTC IP leak policy, Privacy Sandbox off | same extensions |
| Vivaldi | registry policies, WebRTC policy | turn on its tracker blocker manually (see below) |
| Firefox / Zen | `distribution\policies.json` (your list) | uBlock Origin, Privacy Badger, CanvasBlocker, ClearURLs, fingerprinting protection pref |

Vivaldi: policies can't enable its tracker blocker. Settings > Privacy > Tracker and Ad Blocking > Block Trackers and Ads.

Chrome can't be made truly private. This only reduces tracking via policies and extensions.

## Backups

Before the first change in a run, the current state is saved to:

```
Downloads\BrowserThingz-Backup\<yyyyMMdd-HHmmss>\
```

Menu option 5 restores it (including "this key did not exist before" -> removes it).
Note: Undo removes the **whole** vendor policy key (for example `HKLM\SOFTWARE\Policies\Google\Chrome`). If your PC has other policies there (work/Intune), restore from backup.

## Unattended

```powershell
# local
.\Setup.ps1 -Install LibreWolf,Tor,Zen -Debloat Brave,Firefox -WipeOnClose
.\Setup.ps1 -Debloat all -NoExtensions -PasswordManager KeePassXC
.\Setup.ps1 -Status
.\Setup.ps1 -Undo

# remote
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/khan-debug/BrowserThingz/refs/heads/main/Setup.ps1))) -Install all
```

Names: `LibreWolf Helium Tor Mullvad Zen Ungoogled Vivaldi Brave Firefox Chrome KeePassXC` (Debloat also `Edge`).
`-PasswordManager`: `Bitwarden` (default) `ProtonPass` `1Password` `KeePassXC` `None`.

## Notes

- Unverified from memory: Helium winget ID and silent flag, Zen/Mullvad/Ungoogled package IDs, extension IDs, and some Edge/Chrome policy names. Check `chrome://policy`, `edge://policy`, `about:policies`, `chrome://extensions` after a restart.
- Helium GitHub fallback verifies the SHA256 digest when GitHub publishes one.
- A log is written to `%TEMP%\BrowserThingz-*.log`.
- Browsers show "managed by your organization" while policies are active. That is normal.
- Pin a commit hash in the URL instead of `main` for a fixed version.
