yfme: one chat with yourself, on every device

Start it:             ./yfme
The command line:     bin/yfme, for example: bin/yfme send holiday.jpg

It can stay in any folder. The first start makes it open links that begin with yfme:

It uses libraries that most desktops have. If it does not start, a terminal says which one is missing:
  Debian, Ubuntu, Mint   take the .deb instead, it brings them along
  Fedora                 sudo dnf install mpv-libs webkit2gtk4.1 libayatana-appindicator-gtk3
  Arch                   sudo pacman -S mpv webkit2gtk-4.1 libayatana-appindicator

Your chat is in ~/.local/share/yfme, or in $XDG_DATA_HOME/yfme. Removing this folder leaves it alone.

https://github.com/qa-p1/yfme
