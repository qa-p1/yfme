#!/usr/bin/env bash
# Makes the .tar.gz, the .deb and the AppImage of a built yfme.
#   packaging/linux/pack.sh <bundle> <version> <where to>
# It needs dpkg-dev, patchelf and curl. The AppImage tool comes from its own releases, always the same one, and is checked.
set -euo pipefail

bundle=$(realpath "$1")
version=$2
mkdir -p "$3"
out=$(realpath "$3")
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
id=io.github.qap1.yfme

[ -x "$bundle/yfme" ] && [ -x "$bundle/bin/yfme" ] || { echo "No yfme in $bundle" >&2; exit 1; }

app=$work/yfme
cp -a "$bundle" "$app"
cp "$root/LICENSE" "$app/"
cp "$root/linux/packaging/yfme.png" "$app/"

# yfme plays videos with the system's mpv, which may not come along: it is under the GPL. Ubuntu 22.04 calls its library libmpv.so.1 and
# everything newer libmpv.so.2, and the parts that yfme uses are the same in both. So the loader is shown the newer one under the older
# name, in the places where systems keep it. A place that is not there is passed over.
n=0
places=
for at in /usr/lib/x86_64-linux-gnu /usr/lib64 /usr/lib /usr/lib/aarch64-linux-gnu; do
  n=$((n + 1))
  mkdir -p "$app/lib/mpv/$n"
  ln -s "$at/libmpv.so.2" "$app/lib/mpv/$n/libmpv.so.1"
  places="$places:\$ORIGIN/mpv/$n"
done
for lib in "$app"/lib/*.so; do
  if patchelf --print-needed "$lib" | grep -qx 'libmpv.so.1'; then patchelf --set-rpath "\$ORIGIN$places" "$lib"; fi
done

# ---- .tar.gz ----

cp "$here/README.txt" "$app/"
tar -C "$work" --owner=0 --group=0 -czf "$out/yfme-linux-x64.tar.gz" yfme
rm "$app/README.txt"

# ---- .deb ----

deb=$work/deb
mkdir -p "$deb/DEBIAN" "$deb/usr/lib" "$deb/usr/bin" "$deb/usr/share/applications" "$deb/usr/share/doc/yfme" \
  "$deb/usr/share/icons/hicolor/512x512/apps"
cp -a "$app" "$deb/usr/lib/yfme"
ln -s ../lib/yfme/bin/yfme "$deb/usr/bin/yfme"
sed 's,^Exec=yfme ,Exec=/usr/lib/yfme/yfme ,' "$root/linux/packaging/$id.desktop" > "$deb/usr/share/applications/$id.desktop"
cp "$root/linux/packaging/yfme.png" "$deb/usr/share/icons/hicolor/512x512/apps/$id.png"
cp "$root/LICENSE" "$deb/usr/share/doc/yfme/copyright"
chmod -R u+rwX,go+rX,go-w "$deb"

# What it needs, read from what was built. Names that changed since are given as both.
mkdir -p "$work/debian"
printf 'Source: yfme\n\nPackage: yfme\nArchitecture: amd64\n' > "$work/debian/control"
mapfile -t built < <(find "$app" -type f \( -name '*.so' -o -name '*.so.*' -o -path "$app/yfme" -o -path "$app/bin/yfme" \) \
  ! -name libpython3.so) # only a sign that points to the real one, in a way that dpkg cannot read
needs=$(cd "$work" && dpkg-shlibdeps --ignore-missing-info -O -l"$app/lib" "${built[@]}" 2> "$work/deps.log" | sed -n 's/^shlibs:Depends=//p') \
  || { cat "$work/deps.log" >&2; exit 1; }
needs=$(sed -E 's/libmpv[12] ?(\([^)]*\))?/libmpv2 | libmpv1/' <<< "$needs")
cat > "$deb/DEBIAN/control" <<CONTROL
Package: yfme
Version: $version
Section: utils
Priority: optional
Architecture: amd64
Installed-Size: $(du -sk "$deb/usr" | cut -f1)
Depends: $needs
Recommends: gnome-keyring | kwalletmanager
Maintainer: qa-p1 <https://github.com/qa-p1/yfme>
Homepage: https://github.com/qa-p1/yfme
Description: One chat with yourself, on every device
 Whatever you drop in yfme is on all your devices: reels, photos, files of any
 size, links, notes and what you copy. It goes straight from one device to the
 other, without an account and without a server.
CONTROL
dpkg-deb --root-owner-group -Zxz --build "$deb" "$out/yfme-linux-amd64.deb" > /dev/null

# ---- AppImage ----

tools=${YFME_TOOLS:-$root/tool/cache}
mkdir -p "$tools"
get() { # file, address, SHA-256
  [ -f "$tools/$1" ] || curl -fsSL --retry 5 -o "$tools/$1" "$2"
  echo "$3  $tools/$1" | sha256sum -c --quiet || { rm -f "$tools/$1"; echo "$1 is not the file that was checked" >&2; exit 1; }
}
get appimagetool https://github.com/AppImage/appimagetool/releases/download/1.9.1/appimagetool-x86_64.AppImage \
  ed4ce84f0d9caff66f50bcca6ff6f35aae54ce8135408b3fa33abfc3cb384eb0
get appimage-runtime https://github.com/AppImage/type2-runtime/releases/download/20251108/runtime-x86_64 \
  2fca8b443c92510f1483a883f60061ad09b46b978b2631c807cd873a47ec260d
chmod +x "$tools/appimagetool"

image=$work/yfme.AppDir
mkdir -p "$image/usr/lib" "$image/usr/share/applications" "$image/usr/share/icons/hicolor/512x512/apps"
cp -a "$app" "$image/usr/lib/yfme"
cp "$here/AppRun" "$image/AppRun"
chmod 755 "$image/AppRun"
cp "$root/linux/packaging/$id.desktop" "$image/"
cp "$root/linux/packaging/$id.desktop" "$image/usr/share/applications/"
cp "$root/linux/packaging/yfme.png" "$image/$id.png"
cp "$root/linux/packaging/yfme.png" "$image/usr/share/icons/hicolor/512x512/apps/$id.png"
ln -s "$id.png" "$image/.DirIcon"
# Machines that build have no FUSE, which an AppImage opens itself with.
APPIMAGE_EXTRACT_AND_RUN=1 ARCH=x86_64 "$tools/appimagetool" --no-appstream --runtime-file "$tools/appimage-runtime" \
  "$image" "$out/yfme-linux-x86_64.AppImage" > "$work/image.log" 2>&1 || { cat "$work/image.log" >&2; exit 1; }
chmod +x "$out/yfme-linux-x86_64.AppImage"

ls -l "$out"
