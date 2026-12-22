<div align="center">

# 🌙 WakeGuardPC

**A tiny, dependency‑free Windows tool that keeps your PC & screen awake — then restores your original power plan exactly.**

🇮🇷 **فارسی بخوانید →** [README-fa.md](README-fa.md)

![version](https://img.shields.io/badge/version-1.2.7-6d5bd0?style=for-the-badge)
![platform](https://img.shields.io/badge/OS-Windows_10%2F11-0078d4?style=for-the-badge)
![powershell](https://img.shields.io/badge/PowerShell-5.1-5391FE?style=for-the-badge)
![ui](https://img.shields.io/badge/UI-WPF_Graphics-22c55e?style=for-the-badge)
![i18n](https://img.shields.io/badge/i18n-FA%20%2B%20EN-f59e0b?style=for-the-badge)
![license](https://img.shields.io/badge/license-MIT-green?style=for-the-badge)

</div>

<p align="center">
  <img src="assets/screenshots/screenshot-en.png" width="46%" alt="English (left-to-right) UI" />
  <img src="assets/screenshots/screenshot-fa.png" width="46%" alt="Persian (right-to-left) UI" />
</p>

---

## ✨ Features

- 🖥️ **Graphical WPF window** — no console, no clutter.
- 🌐 **Bilingual** — Persian (right‑to‑left) and English (left‑to‑right), switch live from the window.
- 🎨 **Attractive dark UI** — gradient, rounded cards, animated toggle.
- 🔄 **Safe & reversible** — copies your current plan, sets timeouts to “Never”, and restores the original exactly.
- 🧩 **Two modes** — `Full` (system + monitor always on) or `System only` (monitor can sleep after N minutes).
- ⚡ **Instant apply** — changing the mode updates the active plan immediately.
- 🛡️ **No guessing** — if the original monitor timeout can't be read, it stops with a clear error instead of applying a made‑up value.
- 🔒 **Single‑instance lock** + atomic state writes.
- 🪄 **Self‑healing shortcut** — regenerate the desktop shortcut any time.
- 🈳 **Easy to translate** — plain key/value JSON files; add a language by copying one file.

## 🧰 Requirements

- Windows 10 / 11 with **PowerShell 5.1+** (built‑in).
- **.NET WPF** (included with Windows — no install needed).
- **Administrator** rights are required only to change the power plan. The app auto‑requests UAC elevation.

## 🚀 Quick start

> In Windows 11, double‑clicking a `.ps1` opens Notepad instead of running it — use the `.bat` wrappers for one‑click launch.

1. Open the `src` folder.
2. Double‑click **`Create-Shortcut.bat`** → a **No Sleep** icon appears on your Desktop.
3. Double‑click the **No Sleep** icon → the graphical window opens.
4. Flip the switch. Choose a mode. Switch language from the dropdown. Done.

To restore your original power plan, flip the switch off (or run `Keep-Awake.ps1 -Action Restore`).

## 🧭 Usage

### GUI
Run `src\Keep-Awake.ps1` (or the desktop shortcut). The window shows:
- **Status card** — active/inactive, since when, which mode.
- **Toggle** — turn keep‑awake on/off.
- **Awake type** — `Full` or `System only` + monitor‑off minutes.
- **Language dropdown** — pick any language present in `lang/`.

### Command line
```powershell
.\src\Keep-Awake.ps1 -Action Start      # enable with default settings
.\src\Keep-Awake.ps1 -Action Restore    # return to the original plan
.\src\Keep-Awake.ps1 -Action Toggle     # on/off
.\src\Keep-Awake.ps1 -Action Status     # short status + version
.\src\Keep-Awake.ps1 -Action Start -Mode SystemOnly -MonitorMinutes 10
```

### Self‑healing shortcut
```powershell
.\src\Ensure-Shortcut.ps1            # recreate the shortcut if missing
.\src\Ensure-Shortcut.ps1 -Force     # always rebuild it
```

## 📁 Project structure

```
.
├─ src/
│  ├─ Keep-Awake.ps1        # core logic + WPF GUI + i18n
│  ├─ Create-Shortcut.ps1   # build desktop shortcut + multi-size icon
│  ├─ Create-Shortcut.bat   # double-click wrapper
│  ├─ Ensure-Shortcut.ps1   # self-healing shortcut
│  └─ Ensure-Shortcut.bat
├─ assets/
│  ├─ no-sleep.ico          # multi-size icon (16/32/48/64/256)
│  └─ screenshots/          # en/fa UI screenshots
├─ data/                    # runtime files (ignored); .gitkeep keeps the folder
├─ lang/                    # en.json, fa.json  (add more here)
└─ backups/                 # local backups (ignored)
```

## 🈳 Adding a language

Language files are plain `"key": "value"` JSON in `lang/`.

1. Copy `lang/en.json` → `lang/de.json`.
2. Translate the values (keep key names unchanged).
3. In `_meta` set:
   - `language`: display name shown in the dropdown (e.g. `Deutsch`)
   - `code`: same as the file name (`de`)
   - `flow`: `RightToLeft` for Persian/Arabic, otherwise `LeftToRight`
4. Restart the app — the new language appears in the dropdown automatically.

Missing keys fall back to English.

## ⚙️ How it works

- Reads the active power scheme GUID (`powercfg /getactivescheme`).
- Duplicates it into a temporary plan **“No Sleep (Temp)”** and activates it.
- Sets standby/hibernate (and, in `Full`, monitor) timeouts to `0` = Never.
- In `System only`, a time of `0` means “keep the monitor's original timeout” (the temp plan is a copy of your original, so it is preserved).
- Stores the original + temp GUIDs (and the original monitor timeout) in `data/power-state.json`.
- On Restore: re‑activates the original plan, deletes the temp plan, and clears the state file.
- If the original monitor timeout cannot be read, it **stops with an error** rather than guessing.

## 🩺 Troubleshooting

| Problem | Fix |
| --- | --- |
| Icon looks wrong / old | Run `ie4uinit.exe -show` or sign out/in (icon cache). |
| Shortcut points to old path | Run `Ensure-Shortcut.ps1 -Force`. |
| Nothing happens on double‑click of `.ps1` | Use the `.bat` file, or right‑click → *Run with PowerShell*. |
| UAC prompt | Required — changing the power plan needs admin rights. |

## 🔖 Versioning

This project follows [Semantic Versioning](https://semver.org/). Current: **1.2.7**.

<details>
<summary>Changelog</summary>

- **1.2.7** — removed the silent 10‑minute fallback: if the original monitor timeout can't be read, the app now stops with a clear error (no temp plan or state is left behind); AC and DC timeouts are handled independently; user config is saved only after a change succeeds; simplified the in‑window "0" hint.
- **1.2.6** — System-only with time = 0 restores the monitor's original timeout; original AC/DC timeout read and stored on start; `Restore` reports a real failure (`Ok=false`) when temp-plan cleanup fails; state file deleted only after cleanup fully succeeds; error messages highlighted in red; added the "0" hint.
- **1.2.5** — message area no longer stays in the previous language after switching; show version in the window and `-Action Status`.
- **1.2.0** — bilingual i18n (`lang/*.json`) with a live language switcher and RTL/LTR flow.
- **1.1.0** — folder restructure (`src/assets/data/lang/backups`); multi‑size icon.
- **1.0.0** — WPF graphical UI replacing the console menu; instant mode apply; fixed close‑button placement.

</details>

## 📄 License

MIT — free to use and modify.
