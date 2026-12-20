#!/bin/bash

DEST_DIR=/tmp/nbfc-waybar.build

set -e
export DEBIAN_FRONTEND=noninteractive

cd "$(dirname "$0")"

osr=/etc/os-release; [ -r "$osr" ] || osr=/usr/lib/os-release
[ -r "$osr" ] || { echo "Unsupported OS"; exit 1; }
. "$osr"
case " ${ID:-} ${ID_LIKE:-} " in
  *debian*|*ubuntu*) ;;  # Mint 21: ID_LIKE=ubuntu without debian
  *) echo "Not on debian"; exit 1 ;;
esac

apt update

apt install -y --no-install-recommends \
  ca-certificates \
  dpkg-dev \
  git \
  gcc \
  meson \
  libgtk-3-dev

# With an argument, build that source tree instead of cloning from GitHub.
if [ $# -ge 1 ]; then
  [ -d "$1" ] || { echo "Not a directory: $1"; exit 1; }
  SRC="$1"
else
  rm -rf waybar-nbfc
  git clone https://github.com/nbfc-linux/waybar-nbfc
  SRC=waybar-nbfc
fi

cd "$SRC"

VERSION=$(./get_version.sh)

rm -rf "$DEST_DIR"
mkdir -p "$DEST_DIR/DEBIAN"

meson setup build --prefix=/usr
meson compile -C build
DESTDIR="$DEST_DIR" meson install -C build
# fix: lintian E: unstripped-binary-or-object -- meson's default debug
# buildtype leaves ELF binaries unstripped; strip after install.
find "$DEST_DIR" -type f -exec strip --strip-unneeded {} + 2>/dev/null || true

ARCH=$(dpkg --print-architecture)

# fix: lintian E: extended-description-is-empty -- add a proper extended
# description paragraph (indented continuation lines).
cat > "$DEST_DIR/DEBIAN/control" <<'EOF'
Package: nbfc-waybar
Version: @VERSION@
Architecture: @ARCH@
Maintainer: Benjamin Abendroth <braph93@gmx.de>
Installed-Size: @INSTALLED_SIZE@
Depends: libc6, libgtk-3-0 | libgtk-3-0t64, waybar
Section: utils
Priority: optional
Homepage: https://github.com/nbfc-linux/waybar-nbfc
Description: Waybar Custom Module for NBFC-Linux
 This package provides a waybar custom module that displays the current
 notebook fan speeds and lets the user control them, using the nbfc-linux
 daemon as the backend that actually controls the fans.
EOF

# fpm parity: Installed-Size as int(bytes/1024); dpkg-deb does not set it.
INSTALLED_SIZE=$(find "$DEST_DIR" -type f -not -path "$DEST_DIR/DEBIAN/*" -printf '%s\n' | awk '{s+=$1} END {printf "%d\n", s/1024}')

sed -i \
  -e "s|@VERSION@|$VERSION|g" \
  -e "s|@ARCH@|$ARCH|g" \
  -e "s|@INSTALLED_SIZE@|$INSTALLED_SIZE|g" \
  "$DEST_DIR/DEBIAN/control"

mkdir -p "$DEST_DIR/usr/share/doc/nbfc-waybar"
# fix: lintian W: copyright-without-copyright-notice -- add the year.
cat > "$DEST_DIR/usr/share/doc/nbfc-waybar/copyright" <<'EOF'
Format: https://www.debian.org/doc/packaging-manuals/copyright-format/1.0/
Upstream-Name: nbfc-waybar
Source: https://github.com/nbfc-linux/waybar-nbfc

Files: *
Copyright: 2026 Benjamin Abendroth
License: GPL-3+
EOF

BUILD_DATE=$(date +%F)
# fix: lintian W: syntax-error-in-debian-changelog -- the changelog trailer
# line must start with exactly one leading space, not two.
cat > "$DEST_DIR/usr/share/doc/nbfc-waybar/changelog" <<EOF
nbfc-waybar ($VERSION) stable; urgency=medium

  * Package built on $BUILD_DATE.

 -- Benjamin Abendroth <braph93@gmx.de>  $(date -R)
EOF
gzip -9 -n -f "$DEST_DIR/usr/share/doc/nbfc-waybar/changelog"

# md5sums sorted bytewise (LC_ALL=C) like fpm/Ruby.
(cd "$DEST_DIR" && find . -type f -not -path './DEBIAN/*' -printf '%P\n' | LC_ALL=C sort | while IFS= read -r f; do md5sum "$f"; done) > "$DEST_DIR/DEBIAN/md5sums"

OUT_DIR="/root/$(basename "$0" .sh)/packages"
mkdir -p "$OUT_DIR"

PKG="$OUT_DIR/nbfc-waybar_${VERSION}_${ARCH}.deb"

dpkg-deb --build --root-owner-group "$DEST_DIR" "$PKG"

apt install -y "$PKG"

nbfc-waybar --version
