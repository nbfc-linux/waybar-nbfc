#!/bin/sh

set -e

PROJECT=waybar-nbfc
FAMILY=alpine
REPO=https://github.com/nbfc-linux/waybar-nbfc

die() {
  echo "$0: $1" >&2
  exit 1
}

usage() {
  cat <<EOF
Usage: $0 [OPTION]...

Builds the $PROJECT package for the $FAMILY family.

Options:
  --source <DIR>       Build the source tree in <DIR> instead of cloning
                       $REPO. The tree is copied into the build directory;
                       the original is never modified.
  --package-dir <DIR>  Copy the built package to <DIR>
                       (default: current working directory).
  --no-os-check        Build even when the OS is not of the $FAMILY family.
  --install            Install the built package after building.
  --test               Test the installed package (requires --install).
  --help               Show this help and exit.
EOF
}

SOURCE=
PACKAGE_DIR=$(pwd)
OS_CHECK=yes
INSTALL=
TEST=

while [ $# -gt 0 ]; do
  case "$1" in
    --help)
      usage
      exit 0
      ;;
    --source=*)
      SOURCE=${1#--source=}
      ;;
    --source)
      [ $# -ge 2 ] || die "--source needs a value"
      SOURCE=$2
      shift
      ;;
    --package-dir=*)
      PACKAGE_DIR=${1#--package-dir=}
      ;;
    --package-dir)
      [ $# -ge 2 ] || die "--package-dir needs a value"
      PACKAGE_DIR=$2
      shift
      ;;
    --no-os-check)
      OS_CHECK=no
      ;;
    --install)
      INSTALL=yes
      ;;
    --test)
      TEST=yes
      ;;
    *)
      die "unknown option: $1 (see --help)"
      ;;
  esac
  shift
done

if [ -n "$TEST" ] && [ -z "$INSTALL" ]; then
  die "--test requires --install"
fi

# A relative --package-dir must resolve against the caller's cwd; the script
# cd's into the build directory before delivering, so normalize here.
case "$PACKAGE_DIR" in
  /*) ;;
  *) PACKAGE_DIR="$(pwd)/$PACKAGE_DIR" ;;
esac

if [ "$(id -u)" -ne 0 ]; then
  die "must run as root"
fi

if [ "$OS_CHECK" = yes ]; then
  osr=/etc/os-release
  [ -r "$osr" ] || osr=/usr/lib/os-release
  [ -r "$osr" ] || die "cannot read os-release; use --no-os-check"
  . "$osr"
  case " ${ID:-} ${ID_LIKE:-} " in
    *alpine*) ;;
    *) die "not an alpine-family system; use --no-os-check" ;;
  esac
fi

BUILD_DIR="${TMPDIR:-/tmp}/${PROJECT}.${FAMILY}.build"
rm -rf "$BUILD_DIR"
mkdir -p "$BUILD_DIR"

SRC="$BUILD_DIR/src"



# Waybar module (GTK3 for the popup window). gtk+3.0-dev provides the
# pkg-config metadata and headers. The waybar package itself is only needed
# at runtime (waybar loads the module), not for building.
DEPENDS="gtk+3.0 glib waybar"
MAKEDEPS="meson pkgconf gtk+3.0-dev"
apk add abuild build-base git $MAKEDEPS $DEPENDS

# Source tree: --source copies it into the build directory (the original is
# never modified); without --source the project is cloned from GitHub.
if [ -n "$SOURCE" ]; then
  [ -d "$SOURCE" ] || die "not a directory: $SOURCE"
  cp -a "$SOURCE" "$SRC"
else
  git clone "$REPO" "$SRC"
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
rm -rf "$BUILD_DIR/apkbuild"
mkdir -p "$BUILD_DIR/apkbuild/work/waybar-nbfc-$VERSION"
cp -a "$SRC/." "$BUILD_DIR/apkbuild/work/waybar-nbfc-$VERSION/"
# Drop leftover out-of-tree build directories from the source tree: a stale
# meson build dir would be unpacked into the APKBUILD build and its recorded
# install paths (pointing at the old source root) would break package().
find "$BUILD_DIR/apkbuild/work/waybar-nbfc-$VERSION" -type d -name build -exec rm -rf {} \; 2>/dev/null
tar -C "$BUILD_DIR/apkbuild/work" -czf "$BUILD_DIR/apkbuild/waybar-nbfc-$VERSION.tar.gz" "waybar-nbfc-$VERSION"
SHA512=$(sha512sum "$BUILD_DIR/apkbuild/waybar-nbfc-$VERSION.tar.gz" | cut -d' ' -f1)
cd "$BUILD_DIR/apkbuild"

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
mkdir -p "$PACKAGE_DIR"
rm -f "$PACKAGE_DIR"/waybar-nbfc-*.apk
find /root/.local/share/abuild -name "waybar-nbfc-$VERSION-r0.apk" -exec cp -a {} "$PACKAGE_DIR"/ \;

# Prove the package is installable: apk installs a local .apk file with
# --allow-untrusted (the signing key is not in the target's trust store).
if [ -n "$INSTALL" ]; then
  apk add --allow-untrusted "$PACKAGE_DIR"/waybar-nbfc-*.apk
fi
if [ -n "$TEST" ]; then
  nbfc-waybar --version
  echo "waybar-nbfc: installed OK"
fi
