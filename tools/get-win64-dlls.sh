#!/bin/sh
# The database libraries the Windows program needs, from their makers' own downloads, checked against the sums
# written here, into build/win64-dlls.  The downloads (about 450 MB) are kept in $CACHE for the next time.
#   tools/get-win64-dlls.sh
set -e
cd "$(dirname "$0")/.."
CACHE=${CACHE:-$HOME/.cache/mk-win64-dlls}
OUT=build/win64-dlls

SQLITE=3550000;  SQLITE_SUM=7a33322371a02704554eace07eeb93d05f424533bd58ca4208c982d944e5e046
PG=17.9-1;       PG_SUM=e4b31879202d87894375eee6cfc88adf5afbb030687a3674361d78e427357f24
MARIADB=11.8.6;  MARIADB_SUM=98cb8429841fc558fbc48e8c979c3b66c88ac506d7505a589e8ac74a039b0b21

fetch() {   # file url sha256
  [ -f "$CACHE/$1" ] || { echo "downloading $2"; curl -sS -f -L -o "$CACHE/$1.part" "$2"; mv "$CACHE/$1.part" "$CACHE/$1"; }
  echo "$3  $CACHE/$1" | sha256sum -c --quiet || { echo "wrong checksum: remove $CACHE/$1 and try again" >&2; exit 1; }
}
mkdir -p "$CACHE"
fetch sqlite-$SQLITE.zip https://sqlite.org/2026/sqlite-dll-win-x64-$SQLITE.zip $SQLITE_SUM
fetch postgresql-$PG.zip https://get.enterprisedb.com/postgresql/postgresql-$PG-windows-x64-binaries.zip $PG_SUM
fetch mariadb-$MARIADB.zip https://archive.mariadb.org/mariadb-$MARIADB/winx64-packages/mariadb-$MARIADB-winx64.zip $MARIADB_SUM

rm -rf "$OUT"
mkdir -p "$OUT/plugin" "$OUT/licences"
unzip -q -j "$CACHE/sqlite-$SQLITE.zip" sqlite3.dll -d "$OUT"
# libpq and what it loads, and Microsoft's C runtime, which a fresh Windows lacks
for f in libpq libssl-3-x64 libcrypto-3-x64 libintl-9 libiconv-2 libwinpthread-1; do
  unzip -q -j "$CACHE/postgresql-$PG.zip" "pgsql/bin/$f.dll" -d "$OUT"
done
unzip -q -j "$CACHE/postgresql-$PG.zip" "pgsql/pgAdmin 4/python/vcruntime140.dll" -d "$OUT"
unzip -q -j "$CACHE/mariadb-$MARIADB.zip" "mariadb-$MARIADB-winx64/lib/libmariadb.dll" -d "$OUT"
# the ways of logging in that libmariadb does not have built in
for f in auth_gssapi_client caching_sha2_password client_ed25519 dialog mysql_clear_password parsec sha256_password; do
  unzip -q -j "$CACHE/mariadb-$MARIADB.zip" "mariadb-$MARIADB-winx64/lib/plugin/$f.dll" -d "$OUT/plugin"
done
cp installer/THIRD-PARTY.txt "$OUT/licences/"
cp /usr/share/common-licenses/LGPL-2.1 "$OUT/licences/LGPL-2.1.txt"
cp /usr/share/common-licenses/Apache-2.0 "$OUT/licences/Apache-2.0.txt"
echo "$OUT  ($(du -sh "$OUT" | cut -f1))"
