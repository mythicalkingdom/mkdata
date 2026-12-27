#!/bin/sh
# Cross-compile mkdata.exe (64 bit Windows) on Linux.
#   tools/cross-win64.sh            -> build/mkdata.exe
#   tools/cross-win64.sh installer  that, and installer/Output/mkdata-<version>-setup.exe (Inno Setup under wine)
# Uses tools/lazbuild-win64.sh (the fpcupdeluxe cross compiler) and tools/get-win64-dlls.sh.
# MKGUI and MKDB name the widget and database sources (default: the submodules).
set -e
cd "$(dirname "$0")/.."
MKGUI=$(cd "${MKGUI:-mkgui}" && pwd)
MKDB=$(cd "${MKDB:-mkdb}" && pwd)
mkdir -p build/gui-units
LOG=$(mktemp)
tools/lazbuild-win64.sh --opt="-Fu$MKGUI/src -Fi$MKGUI/src -Fu$PWD/src -Fi$PWD/src -Fu$MKDB/src" gui/mkdata.lpi > "$LOG" 2>&1 \
  || { grep -i "error\|fatal" "$LOG" | tail; echo "build failed, full log: $LOG"; exit 1; }
rm -f "$LOG"
x86_64-w64-mingw32-strip --strip-unneeded build/mkdata.exe
echo "build/mkdata.exe  ($(du -h build/mkdata.exe | cut -f1))"
if [ "$1" = installer ]; then
  tools/get-win64-dlls.sh
  VERSION=$(sed -n "s/^ *VERSION = '\(.*\)';/\1/p" gui/uVersion.pas | head -1)
  ISCC=$(ls -d "$HOME"/.wine/drive_c/Program\ Files/Inno\ Setup*/ISCC.exe 2>/dev/null | tail -1)
  [ -n "$ISCC" ] || { echo "Inno Setup not found under wine ($HOME/.wine)"; exit 1; }
  LOG=$(mktemp)
  (cd installer && wine "$ISCC" /DMyVersion="$VERSION" mkdata.iss > "$LOG" 2>&1) || { tail -20 "$LOG"; exit 1; }
  rm -f "$LOG"
  echo "installer/Output/mkdata-$VERSION-setup.exe  ($(du -h installer/Output/mkdata-$VERSION-setup.exe | cut -f1))"
fi
