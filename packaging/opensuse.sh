#!/bin/bash

RPM_TOPDIR=/tmp/nbfc-waybar.rpm

set -e

cd "$(dirname "$0")"

osr=/etc/os-release; [ -r "$osr" ] || osr=/usr/lib/os-release
[ -r "$osr" ] || { echo "Unsupported OS"; exit 1; }
. "$osr"
case " ${ID:-} ${ID_LIKE:-} " in
  *opensuse*) ;;
  *) echo "Not on opensuse"; exit 1 ;;
esac

zypper -n --gpg-auto-import-keys refresh

zypper -n --gpg-auto-import-keys dup

zypper -n --gpg-auto-import-keys install --no-recommends \
  git \
  gcc \
  meson \
  gtk3-devel \
  rpm-build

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

# fix: rpmlint W: position-independent-executable-suggested -- build PIE.
meson setup build --prefix=/usr -Db_pie=true
meson compile -C build

rm -rf "$RPM_TOPDIR"
mkdir -p "$RPM_TOPDIR"/{BUILD,RPMS,SOURCES,SPECS,SRPMS}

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

OUT_DIR="/root/$(basename "$0" .sh)/packages"
mkdir -p "$OUT_DIR"

rpmbuild --define "_topdir $RPM_TOPDIR" -bb "$RPM_TOPDIR/SPECS/nbfc-waybar.spec"

cp "$RPM_TOPDIR"/RPMS/*/*.rpm "$OUT_DIR"/

zypper -n install --allow-unsigned-rpm "$OUT_DIR"/nbfc-waybar-*.rpm

nbfc-waybar --version
