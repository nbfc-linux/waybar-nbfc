#!/bin/sh

set -e

cd "$(dirname "$0")"

osr=/etc/os-release; [ -r "$osr" ] || osr=/usr/lib/os-release
[ -r "$osr" ] || { echo "Unsupported OS"; exit 1; }
. "$osr"
case " ${ID:-} ${ID_LIKE:-} " in
  *alpine*) ;;
  *) echo "Not on alpine"; exit 1 ;;
esac

# Waybar module (GTK3 for the popup window). gtk+3.0-dev provides the
# pkg-config metadata and headers. The waybar package itself is only needed
# at runtime (waybar loads the module), not for building.
DEPENDS="gtk+3.0 glib waybar"
MAKEDEPS="meson pkgconf gtk+3.0-dev"
apk add abuild build-base git $MAKEDEPS $DEPENDS

# With an argument, build that source tree instead of cloning from GitHub.
if [ $# -ge 1 ]; then
  [ -d "$1" ] || { echo "Not a directory: $1"; exit 1; }
  SRC="$1"
else
  rm -rf waybar-nbfc
  git clone https://github.com/nbfc-linux/waybar-nbfc
  SRC=waybar-nbfc
fi

# busybox sed's BRE only captures correctly when the capture group is
# followed by .* in the pattern (a pattern ending in a literal quote
# captures to end of line, trailing comma included). The first "version:"
# line of meson.build is the project version; the meson_version line
# below it also matches the pattern but head -1 picks the first one.
VERSION=$(sed -n "s/.*version: *'\([^']*\).*/\1/p" "$SRC/meson.build" | head -1)

# abuild builds in place: APKBUILD, source tarball and the generated src/pkg
# trees all live in the working directory. Stage the source tree as a tarball
# named like an upstream release, so the APKBUILD's source/sha512sums
# machinery works unchanged.
rm -rf apkbuild
mkdir -p "apkbuild/work/waybar-nbfc-$VERSION"
cp -a "$SRC/." "apkbuild/work/waybar-nbfc-$VERSION/"
# Drop leftover out-of-tree build directories from the source tree: a stale
# meson build dir would be unpacked into the APKBUILD build and its recorded
# install paths (pointing at the old source root) would break package().
find "apkbuild/work/waybar-nbfc-$VERSION" -type d -name build -exec rm -rf {} \; 2>/dev/null
tar -C apkbuild/work -czf "apkbuild/waybar-nbfc-$VERSION.tar.gz" "waybar-nbfc-$VERSION"
SHA512=$(sha512sum "apkbuild/waybar-nbfc-$VERSION.tar.gz" | cut -d' ' -f1)
cd apkbuild

# The APKBUILD, written inplace: version, arch, deps and checksum are
# substituted below, everything else is fixed.
cat > APKBUILD <<'EOF'
pkgname=waybar-nbfc
pkgver=@VERSION@
pkgrel=0
pkgdesc="Waybar module for nbfc-linux fan control"
maintainer="Benjamin Abendroth <braph93@gmx.de>"
url="https://github.com/nbfc-linux/waybar-nbfc"
arch="@ARCH@"
license="GPL-3.0-or-later"
depends="@DEPENDS@"
makedepends="@MAKEDEPS@"
options="!check"
source="$pkgname-$pkgver.tar.gz"
sha512sums="@SHA512@  $pkgname-$pkgver.tar.gz"

prepare() {
  cd "$builddir"
  # Nothing to generate: meson handles everything.
  true
}

build() {
  cd "$builddir"
  # Meson's defaults with prefix=/usr are FHS correct: bindir=bin,
  # libdir=lib, sysconfdir=/etc (absolute).
  meson setup build --prefix=/usr
  meson compile -C build
}

package() {
  cd "$builddir"
  # meson install honours the DESTDIR environment variable.
  DESTDIR="$pkgdir" meson install -C build
}
EOF
sed -i -e "s|@VERSION@|$VERSION|g" -e "s|@ARCH@|$(uname -m)|g" \
  -e "s|@DEPENDS@|$DEPENDS|g" -e "s|@MAKEDEPS@|$MAKEDEPS|g" \
  -e "s|@SHA512@|$SHA512|g" APKBUILD

# abuild refuses to run as root without -F; the build happens inside a
# throwaway podman container, so that is fine here. The generated signing key
# must be trusted system-wide, or abuild's own repository index step fails
# with "UNTRUSTED signature".
abuild-keygen -a -n
cp /root/.config/abuild/*.rsa.pub /etc/apk/keys/
abuild -F

# Move the built package where build.py picks it up. abuild writes it under
# REPODEST (/root/.local/share/abuild/<repo>/<arch>/ by default).
mkdir -p /root/alpine/packages
rm -f /root/alpine/packages/*.apk
find /root/.local/share/abuild -name "waybar-nbfc-$VERSION-r0.apk" -exec cp -a {} /root/alpine/packages/ \;

# Prove the package is installable: apk installs a local .apk file with
# --allow-untrusted (the signing key is not in the target's trust store).
apk add --allow-untrusted /root/alpine/packages/waybar-nbfc-*.apk
nbfc-waybar --version
echo "waybar-nbfc: installed OK"