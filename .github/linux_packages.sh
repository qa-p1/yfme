#!/usr/bin/env bash
# What building yfme on Ubuntu needs.
set -euo pipefail
# A mirror that hangs must not hold a build for an hour.
again() { for _ in 1 2 3; do sudo timeout -k 10 300 "$@" && return; sleep 5; done; return 1; }
again apt-get update -q
again apt-get install -y -q libgtk-3-dev ninja-build clang cmake pkg-config liblzma-dev libmpv-dev libsecret-1-dev \
  libayatana-appindicator3-dev libwebkit2gtk-4.1-dev libunwind-dev libgstreamer1.0-dev libgstreamer-plugins-base1.0-dev \
  libxdo-dev libxcb1-dev libxrandr-dev libxkbcommon-dev libdbus-1-dev libpipewire-0.3-dev libegl-dev libgbm-dev libasound2-dev xvfb
