#!/bin/sh

set -e

PROJECT=waybar-nbfc
FAMILY=arch-linux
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
    *arch*) ;;
    *) die "not an arch-family system; use --no-os-check" ;;
  esac
fi

BUILD_DIR="${TMPDIR:-/tmp}/${PROJECT}.${FAMILY}.build"
rm -rf "$BUILD_DIR"
mkdir -p "$BUILD_DIR"

SRC="$BUILD_DIR/src"



# makepkg refuses root; nobody's cwd must be accessible, so build in /tmp, not /root.
cd /tmp

pacman -Sy

pacman -S --noconfirm --needed \
  git \
  base-devel \
  meson \
  gtk3

# waybar is the package's runtime dependency (PKGBUILD depends=, not
# makedepends=): install it so the --install step can satisfy the package's
# depends= field, like the other families resolve their Depends from the
# distro repos. It is only needed for the INSTALL step, so it is
# INSTALL-gated. (gtk3 stays ungated: meson needs gtk+-3.0 to build.)
if [ -n "$INSTALL" ]; then
  pacman -S --noconfirm --needed waybar
fi

# Source tree: --source copies it into the build directory (the original is
# never modified); without --source the project is cloned from GitHub.
if [ -n "$SOURCE" ]; then
  [ -d "$SOURCE" ] || die "not a directory: $SOURCE"
  cp -a "$SOURCE" "${SRC}"
  # makepkg runs as nobody and fetches the PKGBUILD's git+ source itself, so
  # hand it the local tree via git+file:// and let nobody own it. Note that
  # git only sees the tree's committed HEAD, not uncommitted changes.
  chown -R nobody "${SRC}"
  sed -i "s|git+\${url}\.git|git+file://${SRC}|" "${SRC}/pkgbuilds/nbfc-waybar-git/PKGBUILD"
else
  rm -rf "${SRC}"
  git clone "$REPO" "${SRC}"
  chown -R nobody "${SRC}"
fi

cd "$SRC/pkgbuilds/nbfc-waybar-git"

runuser -u nobody -- makepkg -d

PKG=$(ls | grep pkg.tar.zst | grep -v debug)

mkdir -p "$PACKAGE_DIR"
rm -f "$PACKAGE_DIR"/nbfc-waybar-git-*.pkg.tar.zst

cp "$PKG" "$PACKAGE_DIR"

if [ -n "$INSTALL" ]; then
  pacman -U --noconfirm "$PACKAGE_DIR/$PKG"
fi
if [ -n "$TEST" ]; then
  nbfc-waybar --version
fi
