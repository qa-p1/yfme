# A Home device

A Home device is a computer that stays on, keeps a full copy of the chat and hands it to your other devices. Any
computer with yfme can be one: open **Devices** and press **Make this computer one too**. A machine without a screen
runs the program `yfme` alone. It is in the release as `yfme-cli-linux-x64.tar.gz` and `yfme-cli-linux-arm64.tar.gz`, and comes with
the app on every computer.

## Start it

```sh
yfme home --name "Home server" --limit 500GB
```

It prints a QR code and six digits. Scan the code with yfme on your phone, or choose the machine under **Found nearby**
and type the digits. From then on it keeps everything. Stop it with Ctrl C. Started again, it goes on where it was.

- `--dir <folder>` puts the chat and its files on another disk. Without it they are in `~/.local/share/yfme`, on Windows in
  `%APPDATA%\yfme`, on macOS in `~/Library/Application Support/yfme`.
- `--limit` is how much of the disk it may use. When it is reached, new files stay on your other devices, and they say so.

Nothing has to be opened in your router. Devices find each other on the local network, and away from home through the iroh project's public
relays, which cannot read anything, or through a relay of your own.

## With the machine: Linux

`~/.config/systemd/user/yfme.service`:

```ini
[Unit]
Description=yfme Home device
After=network-online.target

[Service]
ExecStart=%h/.local/bin/yfme home
Restart=on-failure

[Install]
WantedBy=default.target
```

```sh
systemctl --user enable --now yfme
loginctl enable-linger    # it runs also when nobody is logged in
journalctl --user -u yfme # the code is here the first time
```

## With the machine: macOS

`~/Library/LaunchAgents/io.github.qap1.yfme.home.plist`:

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>io.github.qap1.yfme.home</string>
  <key>ProgramArguments</key><array><string>/usr/local/bin/yfme</string><string>home</string></array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>StandardOutPath</key><string>/tmp/yfme-home.log</string>
</dict></plist>
```

```sh
launchctl load ~/Library/LaunchAgents/io.github.qap1.yfme.home.plist
```

## With the machine: Windows

In a terminal, once:

```bat
schtasks /Create /TN "yfme home" /SC ONLOGON /TR "\"%LOCALAPPDATA%\Programs\yfme\yfme.exe\" home"
```

## A relay of your own

A relay is only needed when two of your devices are in networks that do not let them reach each other straight. The iroh project's public ones are
used by default. To use your own, put `iroh-relay` on a machine that the internet can reach, with a domain name:

```sh
cargo install iroh-relay --features server
```

`relay.toml`:

```toml
[tls]
cert_mode = "LetsEncrypt"
hostname = "relay.example.org"
contact = "you@example.org"
prod_tls = true
```

```sh
iroh-relay --config-path relay.toml
```

It needs the ports 80 and 443 (TCP) and 7842 (UDP). Then in yfme: **Devices, Away from home, Your own relay**, and type
`https://relay.example.org`, on each device. With an own relay yfme asks nothing of the public ones.
