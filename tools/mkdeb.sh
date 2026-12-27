#!/bin/sh
# Build a Debian package of the GUI program:  tools/mkdeb.sh  (or make deb)
#   build/mkdata_<version>_<arch>.deb   Run make first (it needs Lazarus, BGRABitmap and BGRAControls).
set -e
cd "$(dirname "$0")/.."
[ -x build/mkdata ] || { echo "build first: make"; exit 1; }
VERSION=$(sed -n "s/^ *VERSION = '\(.*\)';/\1/p" gui/uVersion.pas | head -1)
ARCH=$(dpkg --print-architecture)
STAGE=build/deb-stage
OUT=build/mkdata_${VERSION}_${ARCH}.deb
[ -d "$STAGE" ] && rm -r "$STAGE"
make install DESTDIR="$STAGE" PREFIX=/usr > /dev/null
# no debug symbols
strip --strip-unneeded "$STAGE/usr/bin/mkdata"
cat > "$STAGE/usr/share/doc/mkdata/copyright" <<EOT
Format: https://www.debian.org/doc/packaging-manuals/copyright-format/1.0/
Upstream-Name: mkdata
Source: https://github.com/mythicalkingdom/mkdata

Files: *
Copyright: 2026 The mkdata authors
License: GPL-3
 This program is free software: you can redistribute it and/or modify it under the terms of the GNU General
 Public License version 3 as published by the Free Software Foundation.
 .
 On Debian systems the full text of the GNU General Public License version 3 is in
 /usr/share/common-licenses/GPL-3.
EOT
rm -f "$STAGE/usr/share/doc/mkdata/LICENSE"
MAINT="${DEBFULLNAME:-mkdata} <${DEBEMAIL:-noreply@users.noreply.github.com}>"
cat > "$STAGE/usr/share/doc/mkdata/changelog" <<EOT
mkdata ($VERSION) unstable; urgency=low

  * Release $VERSION.

 -- $MAINT  $(date -R)
EOT
gzip -9n "$STAGE/usr/share/doc/mkdata/changelog"
SIZE=$(du -sk "$STAGE" | cut -f1)
mkdir -p "$STAGE/DEBIAN"
cat > "$STAGE/DEBIAN/control" <<EOT
Package: mkdata
Version: $VERSION
Section: database
Priority: optional
Architecture: $ARCH
Depends: libc6, libgtk2.0-0t64 | libgtk2.0-0
Recommends: libsqlite3-0, libpq5, libmariadb3, libsecret-1-0
Suggests: fonts-lato, fonts-noto-core, fonts-dejavu-core
Installed-Size: $SIZE
Maintainer: $MAINT
Homepage: https://github.com/mythicalkingdom/mkdata
Description: Database browser and editor
 mkdata is a desktop program for looking at and changing the data in
 PostgreSQL, MariaDB and SQLite databases. Tables are filtered, sorted and
 joined with their related tables by clicking, and records are edited,
 added and deleted with undo. A sample shop of invented data is built in.
EOT
find "$STAGE" -type d -exec chmod 755 {} +
find "$STAGE/usr/share" -type f -exec chmod 644 {} +
fakeroot dpkg-deb --build --root-owner-group "$STAGE" "$OUT" > /dev/null
rm -r "$STAGE"
# keep the packages of the last 3 versions here (of this architecture), remove older ones
ls build/mkdata_*_"$ARCH".deb | sort -V | head -n -3 | while read -r old; do
  [ "$old" = "$OUT" ] || { rm -f -- "$old"; echo "removed $old"; }
done
echo "$OUT"
dpkg-deb --info "$OUT" | grep -E "Package|Version|Architecture|Depends|Installed"
