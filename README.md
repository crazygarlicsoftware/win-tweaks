# win-tweaks

**Make a fresh Windows 11 PC yours: no ads, no nags, no Copilot. One double-click.**

![Windows 11](https://img.shields.io/badge/Windows-11-0078D4)
![Nothing to install](https://img.shields.io/badge/install-nothing-brightgreen)
![License: MIT](https://img.shields.io/badge/license-MIT-blue)

## Why this exists

A brand-new Windows 11 PC isn't really clean. Out of the box it:

- shows ads and "suggestions" in Start, Settings, File Explorer, search and the
  lock screen
- keeps asking you to "finish setting up" with OneDrive, Microsoft 365 and more
- puts Copilot and other AI features in the taskbar, the right-click menu, Edge,
  Paint and Notepad
- comes with apps most people never open: News, Xbox, Solitaire, Clipchamp,
  Teams and others
- starts OneDrive every time you sign in

Turning all of that off by hand means visiting dozens of settings pages, and
some of it has no setting at all, only hidden registry and policy switches.
**win-tweaks does it all in one double-click.**

## What you can count on

- **Nothing to install.** It uses the PowerShell that already comes with Windows.
- **Nothing hidden.** Plain, readable scripts. No `.exe`, and nothing is
  downloaded while it runs. You can read every line before you run it.
- **Your files are safe.** It never deletes your files, and it skips OneDrive
  removal if your folders are stored there.
- **Windows keeps working.** Microsoft Store, Edge, Defender, Search and Windows
  Update all stay.
- **Reversible.** Everything it changes can be undone (see
  [Undoing changes](#undoing-changes)).

## Quick start

> **Needs:** Windows 11 and an administrator account.

1. Click **Code > Download ZIP** at the top of this page.
2. Right-click the ZIP and choose **Extract All**. Don't run it from inside the
   ZIP, because the launcher needs the other files next to it.
3. Double-click **`Run win-tweaks.bat`**.
4. If Windows says "Windows protected your PC", click **More info > Run
   anyway**. At the admin prompt, click **Yes**.
5. When it says **All done**, press any key and restart the PC.

Big Windows feature updates can bring some apps or settings back. Running it
again is safe.

## The tools

| Double-click | What it does |
| --- | --- |
| `Run win-tweaks.bat` | Turns off setup nags and ads, removes Copilot, AI features and optional Microsoft apps |
| `Harden-Firewall.cmd` | Blocks incoming connections except the services you choose |

## What `Run win-tweaks.bat` changes

It runs two scripts, one after the other.

### 1. `disable_setup_prompts.ps1`

Turns off the prompts and suggestions Windows shows after sign-in:

- "You're almost done setting up your PC" and "Let's finish setting up your device"
- The Windows welcome experience after updates
- Tips, suggestions and "Get even more out of Windows" in Start and Settings
- Lock screen Spotlight ads
- Suggested and silently installed apps in Start
- Promotions in Start's "Recommended" list, and account nags in Start
  ("Back up your PC", Microsoft 365 offers)
- Suggested content on the Settings home page
- OneDrive and Microsoft 365 ads in File Explorer
- Bing web results and search highlights in Start search. This also hides
  recent searches in the File Explorer search box.
- Personalized ads (advertising ID and "tailored experiences")
- The privacy setup page during first sign-in (machine-wide)

It also deletes the Microsoft Edge desktop shortcut. Edge itself stays installed.

### 2. `remove_microsoft_bloat.ps1`

Removes optional Microsoft consumer software and turns off related background
and AI features:

- **Copilot**: uninstalls the app, disables it by policy, hides the taskbar
  button, removes "Ask Copilot" from the right-click menu, and hides Copilot in
  Edge (toolbar button and sidebar)
- **Windows AI features**: Recall and Click to Do (on Copilot+ PCs), and the AI
  tools in Paint (Cocreator, Generative Fill, Image Creator) and Notepad
- **OneDrive**: uninstalls the app, removes its startup entry and scheduled tasks,
  and blocks it by policy
- **Store apps**: Clipchamp, News, Weather, Bing Search, Tips, Xbox apps, Get
  Help, Microsoft 365 (Office) hub, Solitaire, Outlook (new), Power Automate,
  Microsoft To Do, Microsoft Family, Dev Home, Feedback Hub, Phone Link, Media
  Player, Quick Assist, Teams and Widgets. They are removed for all users, and
  new accounts won't get them either.
- **Widgets and Game Bar capture**: turned off

It keeps core Windows parts: drivers, Microsoft Store, Edge and WebView2,
Defender, Search, Windows Update, Terminal and PowerShell.

Afterwards Edge shows "Your browser is managed by your organization". That is
expected: it's how Edge reports the Copilot settings this script turns off.

**OneDrive files are never deleted.** If your Desktop, Documents or Pictures
folder is stored in OneDrive, the script skips OneDrive removal and prints a
warning. Move those files out of OneDrive first, or run the script yourself with
`-ForceOneDriveRemoval` (see below).

## `Harden-Firewall.cmd`

A separate tool with its own menu. It turns on Windows Firewall and blocks every
incoming connection except the services you open:

1. **Set up RDP / SSH / Tailscale**: open Remote Desktop, SSH or Tailscale, each
   only from the addresses you allow (for example `192.168.1.0/24`, or `any`)
2. **Open a port for another service**
3. **Close a service**
4. **Show current rules**

Outgoing connections are not affected. DHCP replies (UDP 68 and 546) always stay
open so the PC keeps its network address. Every rule it makes starts with
`Hardening - ` and can be seen in Windows Defender Firewall (`wf.msc`).

**If you are connected by Remote Desktop**, make sure your own address is
allowed, or you will be cut off. The tool warns you before applying.

## Running the scripts yourself

From PowerShell opened with **Run as administrator**, in the unzipped folder:

```powershell
Set-ExecutionPolicy -Scope Process Bypass
.\disable_setup_prompts.ps1
.\remove_microsoft_bloat.ps1
# or, to remove OneDrive even when folders are stored in it:
.\remove_microsoft_bloat.ps1 -ForceOneDriveRemoval
```

`remove_microsoft_bloat.ps1` exits with code `1` if any step failed, and prints a
warning for each failure.

## Undoing changes

- Removed apps can be reinstalled from the Microsoft Store. OneDrive can be
  reinstalled from Microsoft's website after deleting the policy value
  `HKLM\SOFTWARE\Policies\Microsoft\Windows\OneDrive\DisableFileSyncNGSC`.
- The registry values the scripts set are printed as they run (`SET ...`).
  Change them back or delete them to restore the default behavior.
- To remove every firewall rule `Harden-Firewall.cmd` made, run this in an
  admin PowerShell:

  ```powershell
  Remove-NetFirewallRule -Group Hardening
  ```

## License

[MIT](LICENSE)
