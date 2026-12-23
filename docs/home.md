# A Home device

A Home device is a computer that stays on, keeps a full copy of the chat and hands it to your other devices.

**A computer with yfme on it:** open **Devices** and switch on **Make this computer one**. In **Settings**, switch on **Start with the computer**. That
is all; the rest of this page is not needed.

**A machine without a screen** runs the program `yfme` alone. For Linux it is in the release as `yfme-cli-linux-x64.tar.gz` (Intel and AMD) and
`yfme-cli-linux-arm64.tar.gz` (ARM, like a Raspberry Pi with a 64-bit system). It needs a Linux as new as Debian 12 or Ubuntu 22.04.

```sh
tar xzf yfme-cli-linux-x64.tar.gz
install -D yfme/yfme ~/.local/bin/yfme
```

The app brings the same program along on every computer:

| | Where it is |
|---|---|
| Linux, the .deb | `yfme` in any terminal |
| Linux, the AppImage | the AppImage itself, like `./yfme-linux-x86_64.AppImage home` |
| Linux, the .tar.gz | `bin/yfme` in its folder |
| Windows | `yfme` in a new terminal, or `%LOCALAPPDATA%\Programs\yfme\bin\yfme.exe` |
| macOS | `/Applications/yfme.app/Contents/Resources/bin/yfme` |

One folder with a chat belongs to one yfme at a time. While the app runs, `yfme home` says that yfme is there already.

## Start it

```sh
yfme home --name "Home server" --limit 500GB
```

It prints a QR code, six digits and a link. Scan the code with yfme on your phone, or choose the machine under **Found nearby**
and type the digits. From then on it keeps everything. Stop it with Ctrl C. Started again, it goes on where it was.

- `--dir <folder>` puts the chat and its files on another disk. Say it each time. Without it they are in `~/.local/share/yfme`, on Windows in
  `%APPDATA%\yfme`, on macOS in `~/Library/Application Support/yfme`.
- `--limit` is how much of the disk yfme may use. It stays until you give another, here or on your phone under Devices. When it is reached, new
  files stay on your other devices and open from there.

Nothing has to be opened in your router. Devices find each other on the local network, and away from home through the iroh project's public
relays, which cannot read anything, or through a relay of your own.

## With the machine: Linux

`~/.config/systemd/user/yfme.service`:

```ini
[Unit]
Description=yfme Home device

[Service]
ExecStart=%h/.local/bin/yfme home
Restart=on-failure

[Install]
WantedBy=default.target
```

```sh
systemctl --user enable --now yfme
loginctl enable-linger    # it runs also when nobody is logged in
journalctl --user -u yfme # the digits and the link are here, until a device is paired
```

## With the machine: macOS

Only for a Mac where the app does not run. `~/Library/LaunchAgents/io.github.qap1.yfme.home.plist`:

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>io.github.qap1.yfme.home</string>
  <key>ProgramArguments</key><array>
    <string>/Applications/yfme.app/Contents/Resources/bin/yfme</string><string>home</string>
  </array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>StandardOutPath</key><string>/tmp/yfme-home.log</string>
</dict></plist>
```

```sh
launchctl load ~/Library/LaunchAgents/io.github.qap1.yfme.home.plist
cat /tmp/yfme-home.log # the digits and the link
```

## With the machine: Windows

Only for a computer where the app does not run. In the Command Prompt, once:

```bat
reg add HKCU\Software\Microsoft\Windows\CurrentVersion\Run /v "yfme home" /d "\"%LOCALAPPDATA%\Programs\yfme\bin\yfme.exe\" home"
```

It starts when you log in, in a window that stays open. To end that:

```bat
reg delete HKCU\Software\Microsoft\Windows\CurrentVersion\Run /v "yfme home"
```

## A relay of your own

A relay is only needed when two of your devices are in networks that do not let them reach each other straight. The iroh project's public ones are
used by default. To use your own, put `iroh-relay` on a machine that the internet can reach, with a domain name:

```sh
cargo install iroh-relay --features server
```

`relay.toml`:

```toml
enable_quic_addr_discovery = true

[tls]
cert_mode = "LetsEncrypt"
hostname = "relay.example.org"
contact = "you@example.org"
prod_tls = true
```

```sh
iroh-relay --config-path relay.toml
```

It needs the ports 80 and 443 (TCP) and 7842 (UDP). Then in yfme: **Devices, Away from home, Your own relay**, type
`https://relay.example.org` and press **Use this relay**, on each device. On a machine without a screen: `yfme home --relay https://relay.example.org`,
once. `--relay public` goes back to the public ones. With an own relay yfme asks nothing of the public ones.
