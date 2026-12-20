# dotfiles

Omarchy-Setup, verwaltet mit [chezmoi](https://www.chezmoi.io/). **Das Repo ist
öffentlich:** alles mit IPs, Hostnamen, MACs, E-Mail oder Zugangsdaten liegt
verschlüsselt (age) drin.

Grundsatz: im Repo liegt nur, was **wir** geändert oder selbst gebaut haben. Was
Omarchy mitbringt, bleibt bei Omarchy (keine Kopien von Stock-Dateien). Geklonte
Omarchy-Plugins liegen nur als Patch in `clones/`.

## Neuer Rechner

1. Omarchy normal installieren. Gleicher Benutzername `rwietl`. Kanal wie hier: `dev`
   (Omarchy-Menü → Update → Channel).
2. WLAN verbinden, dann (chezmoi ist bei Omarchy nicht dabei; age braucht es
   nicht, chezmoi entschlüsselt mit dem eingebauten age):

   ```bash
   sudo pacman -S --needed chezmoi
   chezmoi init --apply https://github.com/rewisch/dotfiles.git
   ```

   Fragt nach:
   - der Passphrase für `key.txt.age` (age-Schlüssel → `~/.config/chezmoi/key.txt`),
   - dem Monitor-Scale des Rechners (z. B. `1`, `1.25`, `1.6`),
   - der Text- und Terminal-Schriftgrösse (Standard 12 px / 9 pt),
   - dem sudo-Passwort (Pakete, Systemdateien), evtl. mehrmals.

3. Neu anmelden (memlock, Umgebungsvariablen, Shell-Plugins), danach
   `omarchy restart shell` falls die Leiste noch nicht stimmt.
4. Remote danach auf SSH umstellen:
   `chezmoi git -- remote set-url origin git@github.com:rewisch/dotfiles.git`

Nur anschauen, nichts anwenden: `chezmoi init <url>`, dann `chezmoi status` /
`chezmoi diff`.

### Was beim `apply` passiert (Reihenfolge)

| Skript | Was |
|---|---|
| `before_decrypt-private-key` | age-Schlüssel entschlüsseln (Passphrase) |
| `before_install-packages` | fehlende Pakete aus `packages/*.txt` per `yay --needed` |
| *(Dateien)* | Configs, Skripte, Plugins, Hooks, Secrets |
| `after_enable-homeca-check`, `after_install-homeca-root` | Zertifikats-Erinnerung, eigene Root-CA in Browser + System |
| `after_install-system` | `/etc`-Teil, siehe unten (sudo) |
| `after_omarchy-clones` | `omarchy plugin clone` → `omarchy-clone-sync init` → `clones/*.patch` anwenden |
| `after_omarchy-extras` | Community-Themes, HA-Plugin, rustup/mise/qmk, Wakeword-venv, `rice-ensure` |
| `once_after_set-theme` | einmalig Theme `zelda-ocarina-of-time` setzen |

### Hardware-Erkennung

Beim `chezmoi init` erkannt (`.chezmoi.toml.tmpl`, mit `chezmoi init` neu
erkennen lassen), Werte in `chezmoi data`:

- `tuxedo` (DMI-Hersteller): TCC-Power-Panel (`rwietl.power`, `tcc-profile`,
  `tcc-profile-watch`), clevo-Blacklist, power-profiles-daemon maskiert,
  `packages/tuxedo.txt`, `lesson-tracker` (Service + Panel `rwietl.lessons`).
  Sonst `omarchy.power`.
- `npu` (AMD XDNA, Modul `amdxdna`): npu-dictate (SUPER+D), „Hey Jarvis“,
  memlock-Drop-ins, `packages/npu.txt`.
- `monitorScale` (Frage): `hypr/monitors.lua` und `WINIT_X11_SCALE_FACTOR`.
  Der Dell S3425DW (34" Ultrawide) bekommt unabhängig davon immer 120 Hz und
  Scale 1.6 (Eintrag per `desc:` in `hypr/monitors.lua`).
- `textSize` (Frage, px, Standard 12): Schriftgrösse der Omarchy-Shell
  (`omarchy/shell.toml` `[font] base-size`).
- `terminalFontSize` (Frage, pt, Standard 9): foot-Schriftgrösse (`foot.ini`
  und Hook `font-set.d/foot-font-size`).
  Fehlen beide in `chezmoi data` (älteres `chezmoi.toml`), gelten 16 / 13.

## Aufbau

| Pfad im Repo | Inhalt |
|---|---|
| `dot_*`, `private_*` | Home-Dateien (Hyprland-Overrides, Shell, foot, tmux, herdr, yazi, nvim-Extras, eigene Plugins, Hooks, Skripte, systemd-User-Units) |
| `create_*` | nur beim ersten Mal geschrieben, weil Omarchy/Apps sie danach selbst ändern: `shell.json`, Menü-Erweiterung, `rice.json`, HA-Verbindung |
| `system/` | Dateien für `/etc` und `/usr/local` (LAN-DNS, VPN-LAN-Bypass, NAS-fstab, udev, modprobe) |
| `packages/` | Paketlisten zusätzlich zu Omarchy |
| `clones/` | unsere Änderungen an geklonten Omarchy-Plugins (bar, lock, power) als Patch |

Laufende Änderungen von hier übernehmen: `chezmoi re-add` (normale Dateien),
Templates/`create_`-Dateien von Hand im Repo nachziehen. Clone-Patch neu
erzeugen: `diff -ruN ~/.local/state/omarchy-clone-sync/rwietl.bar/base ~/.config/omarchy/plugins/rwietl.bar`
(Pfade auf `a/`/`b/` kürzen).

## Regel: Secrets und persönliche Configs gehören hierher

Alles, was auf einem neuen Rechner wieder da sein muss und nicht aus einem Git-Repo
kommt (API-Keys, Credentials, Auth-Files, SSH/GPG), wird hier abgelegt, **immer
verschlüsselt**:

```bash
chezmoi add --encrypt ~/.secrets/<name>
cd ~/.local/share/chezmoi && git add -A && git commit -m "..." && git push
```

- Secrets liegen unter `~/.secrets/` (Ordner 700, Dateien 600).
- Im Repo müssen sie `encrypted_private_*.age` heissen. Nie `executable_`, sonst
  landen sie mit 755 auf der Platte.
- Kontrolle vor dem Push: jede `.age`-Datei beginnt mit `age-encryption.org/v1`
  oder `-----BEGIN AGE ENCRYPTED FILE-----`.
- Der age-Schlüssel ist post-quantum (ML-KEM-768 + X25519, Empfänger `age1pq1…`,
  seit 2026-12-13). Das eingebaute age von chezmoi kann damit nur entschlüsseln,
  nicht verschlüsseln: `chezmoi add --encrypt` braucht das Paket `age` ≥ 1.3
  (steht in `packages/common.txt`). Neuer Schlüssel: alle `.age`-Dateien neu
  verschlüsseln, `recipient` in `.chezmoi.toml.tmpl` ändern, `key.txt.age` mit
  `age -p -a` neu erzeugen.
- Keys nie im Chat oder in der Shell-History eingeben, sondern so in die Datei schreiben:
  `read -rsp "Key: " k && printf '%s' "$k" > ~/.secrets/<name> && chmod 600 ~/.secrets/<name> && unset k`

### Aktuelle Secrets / verschlüsselte Dateien

| Datei | Wofür |
|---|---|
| `~/.secrets/nas.smbcred` | SMB-Login für den NAS-Mount (fstab-Zeile: `system/net/fstab-nas.age`) |
| `~/.secrets/anthropic-audible.key` | Claude-API-Key für `~/src/audible` (`ANTHROPIC_API_KEY_AUDIBLE`, in `.bashrc`) |
| `~/.secrets/immich_db_password` | Postgres-Passwort von Immich auf dem NAS (`~/src/immich/nas/env-erzeugen.sh` → `.env`) |
| `~/.secrets/radicale_password` | Passwort für Radicale (Kontakte, CardDAV) auf dem NAS, Benutzer `reto`; bcrypt-Hash in `/volume1/docker/radicale/config/users` |
| `~/.secrets/kex-vnc` | VNC-Passwort für Kali NetHunter KeX auf dem Galaxy S10 (Viewer-Datei: `vncpasswd -f < ~/.secrets/kex-vnc > ~/.secrets/kex-vnc.passwd`) |
| `~/.secrets/opnsense-api.key` | API-Key (`key=`/`secret=`) für den Firewall-API-User; deaktivieren in der Firewall-GUI unter Benutzer → API-Keys |
| `~/.secrets/telegram-bot-token`, `telegram-chat-id` | Telegram-Bot (BotFather) + Chat-ID für Benachrichtigungen von `whendone` (`~/src/whendone`); Token in BotFather mit `/revoke` sperren |
| `~/.secrets/strom-ch-user`, `strom-ch-password` | VSE-Mitglieder-Login für strom.ch, genutzt von `~/src/strom-sync` (monatlicher Download-Center-Spiegel nach `~/Documents/strom`) |
| `~/.secrets/homeca/ca.key`, `ca.srl` | Root-CA-Schlüssel + Seriennummer (`homeca`-Tool). Anleitung inkl. Erneuerung: `~/.local/share/homeca/RENEWAL.md` (verschlüsselt); Erinnerung per `homeca-check.timer` |
| `~/.ssh/id_ed25519`, `known_hosts` | SSH-Key (auf allen Rechnern derselbe) |
| `~/.ssh/authorized_keys` | enthält den gemeinsamen Public Key → alle chezmoi-Rechner kommen per SSH aufeinander. Server-Seite (nicht in chezmoi, pro Rechner einmal): `sudo systemctl enable --now sshd`, `sudo ufw allow from 192.168.10.0/24 to any port 22 proto tcp comment 'SSH LAN'`, `/etc/ssh/sshd_config.d/50-hardening.conf` mit `PasswordAuthentication no`, `KbdInteractiveAuthentication no`, `PermitRootLogin no` |
| `~/.config/git/config` | Git-Identität (E-Mail) |
| `~/.config/omarchy/homeassistant/*` | HA-Panel: URL + Token, Dashboard |
| `~/.config/calibre/global.py.json` | Calibre-Einstellungen, v. a. `library_path` → `/mnt/nas/Cloud-Reto/60_Medien/Calibre-Bibliothek` (NAS-Mount braucht `nobrl`, siehe `system/net/fstab-nas.age`). Calibre überschreibt die Datei laufend: bei Bedarf `chezmoi re-add` |
| `~/.local/bin/buds-toggle`, `send-to-omarchy-dev` | enthalten MAC bzw. LAN-IP |
| `system/net/90-lan-home-dns.conf.age` | Router als DNS für `home.arpa` |
| `system/print/brother.conf.age` | Drucker/Scanner (Queue-Name, Hostname); eingerichtet von `run_onchange_after_install-system` (CUPS IPP Everywhere, Duplex, sane-airscan) |
| `~/.audible/*` | audible-cli Profile `reto` und `livia` |
| `~/.claude/CLAUDE.md` | globale Anweisungen für Claude Code (nicht geheim, aber persönlich) |

`ANTHROPIC_API_KEY` nie global exportieren: Claude Code würde sonst über den
API-Key statt über das Abo abrechnen. Darum der eigene Variablenname pro Projekt.

## Ausserhalb von chezmoi (von Hand auf neuem Rechner)

- Anmelden: `gh auth login`, 1Password, Proton VPN, `sudo tailscale up`, Claude Code.
- WLAN-Profile (NetworkManager) werden nicht mitgenommen. Am Heim-WLAN die Route
  setzen, damit das ganze /16 über den Router geht:
  `nmcli connection modify <Heim-WLAN> +ipv4.routes "192.168.0.0/16 <Router-IP>"`.
- Projekte in `~/src` klonen; die `*craft`-Apps, Airfold, zaptop, latinreader
  kommen aus deren eigenen Deploy-Skripten (nicht aus chezmoi).
- Audible-Pipeline: `~/src/audible` (rewisch/Audible) und `~/src/audible-cli`
  (rewisch/audible-cli); in `~/src/audible`: `python3 -m venv .venv` und
  `.venv/bin/pip install requests beautifulsoup4 anthropic openai markdown cryptography ../audible-cli/`.
- VS Code Debug-Layout: `vscode-vs-debug-layout` bei geschlossenem VS Code.
- NPU-Rechner: Modell holen mit `flm pull qwen3.5:4b`.
- Fingerabdruck: Omarchy fragt selbst nach (Hook).
