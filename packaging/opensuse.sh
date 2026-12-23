#!/bin/sh

set -e

PROJECT=waybar-nbfc
FAMILY=opensuse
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
    *opensuse*) ;;
    *) die "not an opensuse-family system; use --no-os-check" ;;
  esac
fi

BUILD_DIR="${TMPDIR:-/tmp}/${PROJECT}.${FAMILY}.build"
rm -rf "$BUILD_DIR"
mkdir -p "$BUILD_DIR"

SRC="$BUILD_DIR/src"
RPM_TOPDIR="$BUILD_DIR/nbfc-waybar.rpm"



zypper -n --gpg-auto-import-keys refresh

zypper -n --gpg-auto-import-keys dup

zypper -n --gpg-auto-import-keys install --no-recommends \
  git \
  gcc \
  meson \
  gtk3-devel \
  rpm-build

# Source tree: --source copies it into the build directory (the original is
# never modified); without --source the project is cloned from GitHub.
if [ -n "$SOURCE" ]; then
  [ -d "$SOURCE" ] || die "not a directory: $SOURCE"
  cp -a "$SOURCE" "$SRC"
else
  git clone "$REPO" "$SRC"
fi

cd "$SRC"

VERSION=$(./get_version.sh)

# fix: rpmlint W: position-independent-executable-suggested -- build PIE.
meson setup build --prefix=/usr -Db_pie=true
meson compile -C build

rm -rf "$RPM_TOPDIR"
mkdir -p "$RPM_TOPDIR/BUILD" "$RPM_TOPDIR/RPMS" "$RPM_TOPDIR/SOURCES" "$RPM_TOPDIR/SPECS" "$RPM_TOPDIR/SRPMS"

BUILDDIR="$PWD/build"

cat > "$RPM_TOPDIR/SPECS/nbfc-waybar.spec" <<'EOF'
Name:           nbfc-waybar
Version:        @VERSION@
Release:        1
Summary:        Waybar Custom Module for NBFC-Linux
AutoReqProv:    yes
License:        GPL-3.0-or-later
URL:            https://github.com/nbfc-linux/waybar-nbfc
Packager:       Benjamin Abendroth <braph93@gmx.de>
Requires:       waybar

%description
Waybar Custom Module for NBFC-Linux

%prep

%build

%install
DESTDIR=%{buildroot} meson install -C @BUILDDIR@
# fix: rpmlint W: unstripped-binary-or-object -- strip ELF binaries post-install.
find %{buildroot} -type f -exec strip --strip-unneeded {} + 2>/dev/null || true


%files
%{_bindir}/nbfc-waybar
%{_datadir}/nbfc-waybar/tray.ico

%clean
EOF

sed -i \
  -e "s|@VERSION@|$VERSION|g" \
  -e "s|@BUILDDIR@|$BUILDDIR|g" \
  "$RPM_TOPDIR/SPECS/nbfc-waybar.spec"

cat >> "$RPM_TOPDIR/SPECS/nbfc-waybar.spec" <<EOF
%changelog
* $(LC_ALL=C date '+%a %b %d %Y') Benjamin Abendroth <braph93@gmx.de> - $VERSION-1
- Update to $VERSION
EOF

mkdir -p "$PACKAGE_DIR"
rm -f "$PACKAGE_DIR"/nbfc-waybar-*.rpm

rpmbuild --define "_topdir $RPM_TOPDIR" -bb "$RPM_TOPDIR/SPECS/nbfc-waybar.spec"

cp "$RPM_TOPDIR"/RPMS/*/nbfc-waybar-$VERSION-1.*.rpm "$PACKAGE_DIR"/

if [ -n "$INSTALL" ]; then
  zypper -n install --allow-unsigned-rpm "$PACKAGE_DIR"/nbfc-waybar-*.rpm
fi
if [ -n "$TEST" ]; then
  nbfc-waybar --version
fi
