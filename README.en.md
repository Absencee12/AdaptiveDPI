# AdaptiveDPI

[![License](https://img.shields.io/badge/License-Apache%202.0-blue.svg)](LICENSE)
[![Platform](https://img.shields.io/badge/Platform-Windows%2010%2F11-lightgrey.svg)](#requirements)
[![Status](https://img.shields.io/badge/Status-experimental-orange.svg)](#status-and-roadmap)

[Türkçe](README.md) | **English**

**An unofficial [GoodbyeDPI](https://github.com/ValdikSS/GoodbyeDPI) fork that measures the network you are on and tunes itself to it.**

AdaptiveDPI is a layer on top of [GoodbyeDPI-Turkey](https://github.com/cagritaskn/GoodbyeDPI-Turkey). It doesn't ask you to guess which script, mode or DNS server will work. It **measures** them on your network, picks the setting that unblocks sites without breaking anything, and remembers it for next time.

For Android phones: **[AdaptiveDPI Android](https://github.com/Absencee12/AdaptiveDPI-Android/blob/main/README.en.md)**

It is designed especially for **shared networks** such as dorms, campuses, cafés and workplaces. The program's menus and messages are in Turkish.

---

## Why?

GoodbyeDPI is a powerful tool, but the right setting changes from network to network. A wrong setting doesn't just fail to work; it can break other things. In measurements on a real network:

- **A DNS server can break things silently.** A widely used DNS server resolved a game's image server only partially: the site opened, but images didn't load.
- **A mode can open one thing while breaking another.** The often recommended `-9` mode partly unblocked one service and completely broke Discord, which wasn't even blocked.
- **The right setting depends on how far away the server is.** `--set-ttl 5` worked for distant servers, but broke connections to a CDN server inside the network, 5 hops away. On that network only `--set-ttl 3` worked everywhere.
- **The same address goes to different servers at different times.** CDNs return different IPs for the same name depending on which DNS server is asked and when.

You can't find all this by trial and error. AdaptiveDPI does it for you by measuring.

## How it works

When `oto_baslat.cmd` runs:

1. **Pre-check:** Is there internet, or is the network's login page (captive portal) up? Is a conflicting GoodbyeDPI service installed?
2. **Network recognition:** A fingerprint is made from the network name and the gateway's MAC address. If this network was seen before, the saved setting is tried first (a few seconds).
3. **DNS selection:** Candidate servers (OpenDNS, Yandex, on non-standard ports) are asked for every address in [`hedefler.txt`](windows/hedefler.txt). Ports intercepted on the way are dropped; fake, incomplete or private-IP answers are rejected. If the network blocks all of these servers, GoodbyeDPI is tried without DNS redirection, using Windows' own DNS (marked "YEDEK" in the log).
4. **Measurement:** With GoodbyeDPI off, a TLS connection is made to every address at once, over up to 4 IPs from different DNS servers. This shows which addresses are really blocked.
5. **Scoring modes:** Modes are tried in order of risk (first without TTL tricks, then automatic TTL, last fixed TTLs from small to large). Opening a blocked address earns points; breaking an address that was open is heavily penalised. The first mode that opens everything without breaking anything is chosen.
6. **Saving:** The chosen setting is stored for this network; the addresses it opened and the ones still blocked are shown.

### Safe defaults

- **All sites first, falling back to the list:** By default all blocked sites are unblocked. If on some network this breaks normal sites (the `[Kontrol]` sites or addresses that were already open break during measurement), on that network bypassing is applied only to the domains in `hedefler.txt` (`--blacklist`), so the school login page, institutional services and VPNs aren't affected.
  > Menu option **9** can fix the scope to "always all sites" or "list only". Measurement uses only the addresses in `hedefler.txt`; if a site that isn't on the list breaks, choose "list only" with **9**.
- **QUIC blocking (`-q`):** Apps fall back to TCP, which GoodbyeDPI can handle.
- **Fallback:** If no setting works, the previous GoodbyeDPI is restarted unchanged.
- **Readable code:** Everything is written in PowerShell and batch; there are no extra compiled files.

## Requirements

- Windows 10 or 11 (Windows PowerShell 5.1 comes built in)
- Administrator rights (`AdaptiveDPI.cmd` asks for them itself)

The GoodbyeDPI and WinDivert files are included in the package and are byte-for-byte identical to the official [GoodbyeDPI 0.2.3rc3](https://github.com/ValdikSS/GoodbyeDPI/releases/tag/0.2.3rc3) release (checksums are in the `.sha256.txt` file).

## Installation

1. Download `AdaptiveDPI-<version>.zip` from the [latest release](https://github.com/Absencee12/AdaptiveDPI/releases/latest) and extract it to a folder.
2. Double-click `AdaptiveDPI.cmd` (it asks for administrator permission). The AdaptiveDPI window opens.
3. Press **Kur ve başlat** (install and start). AdaptiveDPI is installed to `C:\AdaptiveDPI`, measures your network and picks the best setting (1-2 minutes), and adds a shortcut to the desktop and the Start menu. You can then delete the downloaded folder.

## The app window

There is no black console window; the shortcut opens the app window directly:

- **Big status:** On (green), Off, Tuning or Waiting for internet, with the network you are on and whether a setting is saved for it.
- **One button:** Start / Stop. Left on, it starts by itself at every boot and re-tunes when the network changes; after Stop it stays off until you start it.
- **A site won't open:** type the address and it tells you the block type; if it can be bypassed, one click adds it to the list and re-tunes.
- When a **new version** is out, an "Update" banner appears at the top (downloaded, verified, installed; your settings are kept).
- **Advanced:** re-tune from scratch, scope (which sites), site list, network report, log, update setting, the old menu, and uninstall.
- During long tasks it says in plain words what it is doing; the technical output is under "İşlem ayrıntıları" (details).

The interface is in Turkish.

## Old text menu

**Gelişmiş > Eski menüyü aç** in the window, or `AdaptiveDPI.cmd /konsol` from a command line, does the same things from a numbered menu. New versions also install from this menu: when it opens, it asks if a new version is out (or use **11**).

| Option | What it does |
|---|---|
| **1. Başlat** (Start) | Tries the saved setting for this network if there is one (a few seconds); otherwise finds one by measuring. Runs in window mode: stops when the GoodbyeDPI window closes. Updates the service if there's a permanent install. |
| **2. Baştan ayarla** (Re-tune) | Ignores the saved setting and tries all modes again. Use it when you switch networks or something doesn't open. |
| **3. Kalıcı kur** (Install) | Copies the files to `C:\AdaptiveDPI`, installs a Windows service with the setting measured for this network, and adds a **watcher** task and a Start menu shortcut. At boot the watcher starts the service (see below). |
| **4. Durdur** (Stop) | Stops GoodbyeDPI. The watcher won't start it again (even after a restart) until you choose **1**, **2** or **3**. |
| **5. Kaldır** (Uninstall) | Removes the service, the watcher, the WinDivert driver registration and the shortcut; optionally deletes the install folder. Also removes a `GoodbyeDPI` service installed by upstream. |
| **6. Tanı raporu** (Diagnostics) | Produces a network report without changing anything: which DNS is broken, which port is intercepted, which address is blocked on which IP and why (SNI / IP / fake certificate). Written to `tani_rapor.txt`. |
| **7. Site listesini düzenle** (Edit site list) | Opens `hedefler.txt` in Notepad and checks its format after you save. |
| **8. Günlüğü aç** (Open log) | Opens `oto_baslat.log` in Notepad: which modes were tried, which sites opened or broke. |
| **9. Kapsam** (Scope) | Which sites bypassing applies to: **all sites, falling back to the list** (default), always all sites, or only `hedefler.txt`. |
| **10. Bir site açılmıyor** (A site won't open) | Tests the site you type and says why it doesn't open: DNS block, SNI block (GoodbyeDPI can get around it), IP block or interception (it can't). If it can be bypassed, adds the site to the `[Eklenen]` group in `hedefler.txt` and searches for a mode that opens it too. |
| **11. Güncelleme** (Update) | Checks for a new version and installs it if you want. It's also checked when the menu opens (at most once a day); if there's a new version you're asked whether to update. On yes, the package is downloaded from GitHub, its SHA256 checksums are verified (a corrupted or incomplete download is rejected without touching the install), and only changed files are installed; your site list and network settings are kept. A version you say no to isn't offered again. The check at startup can be turned off with 11. |

> **Watcher (self-maintenance):** A permanent install also adds a scheduled task running as SYSTEM. At boot, on every network connection and every 5 minutes it does the following:
> - **Network change:** If the service is tuned for another network, it re-tunes for this one (a few seconds with a saved setting, otherwise by measuring).
> - **Login page:** If there's no internet while GoodbyeDPI is on (you may not be signed in yet), it stops GoodbyeDPI; once you sign in and internet is back, it re-tunes and starts it. At boot, the service is also started only after the internet test passes.
> - **Health check:** Once an hour, it tries a few addresses that should be open; if it sees a problem twice in a row, it re-tunes (at most once every 6 hours).
>
> What it does is written to `bekci.log`. The menu's status screen shows the watcher's state and known problems (Kaspersky, another DPI tool, files deleted by antivirus).
>
> The service name is deliberately the same as upstream (`GoodbyeDPI`): the two can't be installed at the same time, and GoodbyeDPI-Turkey's [removal guide](REVERT.md) also applies to AdaptiveDPI (the watcher task is removed with menu option **5**).

`oto_baslat.cmd` and `tani.cmd` are there for use without the menu. `oto_baslat.cmd` parameters (from the command line):

| Parameter | Meaning |
|---|---|
| `-Yeniden` | Ignores the saved network profile and tries all modes from scratch |
| `-TumTrafik` | For this run, tries only the all-sites scope (doesn't fall back to the list) |
| `-YalnizListe` | For this run, applies bypassing only to the sites in `hedefler.txt` |
| `-PortalAtla` | Skips the login page (captive portal) check |
| `-DryRun` | Shows the DNS selection and current state without starting anything |
| `-Hizmet` | Installs the chosen setting as a Windows service (from a folder without spaces; menu option **3** does this for `C:\AdaptiveDPI`) |

The detailed log is written to `oto_baslat.log`, network profiles under `C:\ProgramData\AdaptiveDPI\profiller\`.

GoodbyeDPI-Turkey's old `turkey_dnsredir*.cmd` and `service_install_*.cmd` scripts remain in the repo but aren't packaged ([old guide](docs/GoodbyeDPI-Turkey-README.md)).

## Adding your own service

[`windows/hedefler.txt`](windows/hedefler.txt) is a plain text file:

```ini
[Service Name]
example.com            # tested and added to the bypass list
cdn.example-cdn.net    # if the site opens but images/media don't load, add its CDN addresses too
*.example.com          # not tested; example.com and all its subdomains are added to the list
```

The `[Kontrol]` group is special: its sites must not be blocked. If a mode breaks them, that mode is rejected.

The `[Ornek]` group is special too: a few sample blocked sites on different servers (CDNs) with different kinds of blocks (Wattpad, Tor Project, Proton VPN). A mode that also opens these is preferred; if they can't be opened, the setting still counts as valid. Not every site blocked in Turkey is added, on purpose: there are hundreds of thousands, most are DNS or IP blocks (a job for DNS redirection rather than GoodbyeDPI, or not bypassable at all), and once a mode gets around one kind of block it opens every site blocked that way. You can check a site that won't open with menu option **10** and add it (the `[Eklenen]` group is preferred in the same way as `[Ornek]`: if it can't be opened, it doesn't hold back the setting).

You can see which domains a site uses in your browser under **F12 → Network**.

## Networks with a login page (KYK/GSB dorms, cafés, hotels)

> This section is based on public information and community reports; AdaptiveDPI hasn't been tried on a KYK network yet. If you try it, sharing the `tani.cmd` report helps a lot.

- **Login page:** GoodbyeDPI's DNS redirection redirects **all** DNS queries, regardless of the site list. Before you sign in, these queries may not get out and the login page (`wifi.gsb.gov.tr` at KYK/GSB) won't open. With a permanent install the watcher handles this: if there's no internet it stops GoodbyeDPI and restarts it after you sign in (within 5 minutes). **1. Başlat** also stops GoodbyeDPI and tells you to sign in if the internet test fails.
- **DNS blocking:** Some networks intercept all DNS traffic. AdaptiveDPI first tries DNS servers on non-standard ports. If none can be reached, it continues with Windows' DNS and logs which addresses are blocked at the DNS level, checked over HTTPS (DoH). In that case GoodbyeDPI can't get around the DNS block; you need to turn on encrypted DNS (DoH) in Windows **after** signing in.
- **TTL distance:** According to community reports, the DPI device on KYK networks may be further away than on campus networks (TTL 3 may not be enough and 5 may be needed). AdaptiveDPI tries fixed TTLs from 3 to 6 in order; there's also an SNI-splitting mode that sends no fake packets.
- **Discord voice:** In some dorms the UDP ports used by voice channels may be completely blocked. GoodbyeDPI doesn't modify UDP traffic; in that case messaging works but voice won't connect.

## Limitations

- **Tests are at the TLS connection level.** Check the result in the actual app too (Discord, a game client, etc.).
- It has been tried on a limited number of networks so far; there's no guarantee it works on every network.
- Some addresses show a rare delay on their first DNS query; the cause is being investigated.
- macOS support comes from upstream; AdaptiveDPI's auto-tuning layer in this repository is Windows only.

## Status and roadmap

- [x] **Auto-tuning:** block diagnosis, mode scoring, network profiles, blacklist
- [x] **User-friendly interface:** app window without a console (plus the old text menu), install as a service, ready-made package on GitHub
- [x] **Self-maintenance:** watcher (re-tuning on network change, login page protection, hourly health check), detection of known problems (Kaspersky, other DPI tools, deleted files)
- [x] **Site check:** says what kind of block a site has, and adds it to the list and re-tunes (menu **10**)
- [x] **Updates:** verified updates from the menu, automatic releases with GitHub Actions
- [ ] Real measurements on KYK/GSB dorms and other networks with a login page

If a site won't open, or you tried AdaptiveDPI on a new kind of network (especially KYK/GSB dorms), share the `tani.cmd` output with the [network report form](https://github.com/Absencee12/AdaptiveDPI/issues/new?template=ag_raporu.yml); the settings are improved from these measurements. Before sharing, you can hide details such as the network name and the gateway MAC address in the report.

## Acknowledgements and license

AdaptiveDPI builds on these projects:

- **[GoodbyeDPI](https://github.com/ValdikSS/GoodbyeDPI)** by ValdikSS: the DPI circumvention tool itself
- **[GoodbyeDPI-Turkey](https://github.com/cagritaskn/GoodbyeDPI-Turkey)** by Çağrı Taşkın: the Turkey adaptation and scripts (guide: [docs/GoodbyeDPI-Turkey-README.md](docs/GoodbyeDPI-Turkey-README.md))
- **[WinDivert](https://reqrypt.org/windivert.html)** by basil00: the packet capture driver

This project is independent; it has no connection with the developers of the projects above. The code is distributed under the [Apache 2.0](LICENSE) license; the full history of earlier contributions is in the original repositories above.

## Disclaimer

This software is for educational and research purposes. All responsibility arising from its use lies with the user. Before using it on institutional networks such as schools, dorms or workplaces, check that institution's acceptable use rules.

## Publishing a new version (developers)

1. Raise `$Global:GdpiSurum` in `windows/araclar/ortak.ps1` (for example to `0.4.0`), commit and push.
2. Push the tag: `git tag v0.4.0` and `git push origin v0.4.0`.

GitHub Actions (`.github/workflows/release.yml`) checks that the version number matches the tag, downloads the binaries from the official GoodbyeDPI 0.2.3rc3 release and verifies them against a pinned SHA256, runs the unit tests, and publishes `AdaptiveDPI-<version>.zip` and its `.sha256.txt`. Installed copies' menus find the new version and offer the update. The tests (`testler.yml`) also run on every push.
