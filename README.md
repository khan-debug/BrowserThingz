# BrowserThingz

PowerShell menu tool for Windows:
- Install private browsers: **LibreWolf**, **Helium**, **Tor Browser** (plus Brave)
- Debloat **Brave**, **Firefox** (and **Edge**, list pending) using enterprise policies
- Optional per-browser "keep my sign-ins / data" mode
- Undo all debloat policies

## Run (one line)

Open PowerShell (right-click > Run as administrator is best) and paste:

```powershell
irm https://raw.githubusercontent.com/khan-debug/BrowserThingz/refs/heads/main/Setup.ps1 | iex
```

If you are not admin, the script asks for UAC and reopens itself elevated. The new window stays open (`-NoExit`) so you can read any output or errors.

## Run (local file)

```powershell
powershell -ExecutionPolicy Bypass -File .\Setup.ps1
```

## Menu

| Option | Action |
|---|---|
| 1 | Install LibreWolf (winget) |
| 2 | Install Helium (winget, falls back to GitHub release) |
| 3 | Install Tor Browser (winget) |
| 4 | Install all three |
| 5 | Install Brave |
| 6 | Debloat Brave |
| 7 | Debloat Edge (empty list for now) |
| 8 | Debloat Firefox |
| 9 | Debloat all |
| 10 | Undo all debloat policies |
| 0 | Exit |

Comma-separated choices work, e.g. `1,3,6`.

## Keep-data prompt

Every debloat asks: `Keep sign-ins / saved logins / sync? [y/N]`

- **N** (default): full lockdown.
- **Y**: drops the policies that block logins/sync for that browser:
  - Brave: `SyncDisabled`
  - Firefox: `SanitizeOnShutdown`, `PasswordManagerEnabled`, `OfferToSaveLogins`, `DisableFirefoxAccounts`, `DisableFormHistory`
  - Edge: `SyncDisabled`

Edit `$KeepDataKeys` in the script to change this.

## What gets changed

- **Brave / Edge:** registry policies under `HKLM:\SOFTWARE\Policies\BraveSoftware\Brave` and `HKLM:\SOFTWARE\Policies\Microsoft\Edge`. Browser shows "managed by your organization". Normal.
- **Firefox:** `distribution\policies.json` in the Firefox install folder. Check `about:policies` to confirm.
- Undo (option 10) removes all of the above.

## Requirements

- Windows 10/11, PowerShell 5.1+
- winget (App Installer from Microsoft Store) for installs
- Admin rights

## Notes

- Helium winget ID and silent flag are unverified. If Helium install fails, install manually from its releases page.
- Firefox policy `SanitizeOnShutdown` wipes history, cookies and sessions on every close unless you answer Y to keep-data.
- Pin to a commit hash in the URL instead of `main` if you want a fixed version.
