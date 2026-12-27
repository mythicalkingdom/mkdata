# Windows installer

An [Inno Setup](https://jrsoftware.org/isinfo.php) installer for the 64 bit `mkdata.exe` with the database libraries it
needs (PostgreSQL, MariaDB, SQLite; see [THIRD-PARTY.txt](THIRD-PARTY.txt)): a Start menu entry, an optional desktop
shortcut, an optional "Open with" entry for SQLite files, and an uninstaller. It installs for the current user by default
(no administrator needed). Settings and saved passwords are left alone when uninstalling.

On Linux: `make installer` cross-compiles `build/mkdata.exe` and runs Inno Setup under wine, giving
`installer/Output/mkdata-<version>-setup.exe`. It needs:

* fpcupdeluxe's win64 cross compiler and mingw-w64 binutils (see `tools/lazbuild-win64.sh`),
* BGRABitmap and BGRAControls in `~/lazarus-packages`,
* Inno Setup 6 or 7 installed in `~/.wine`,
* curl and unzip. `tools/get-win64-dlls.sh` downloads the libraries once (about 450 MB, kept in `~/.cache/mk-win64-dlls`)
  and checks them against the sums written in it. A new version of a library is a new line there.

The installer is unsigned, so Windows SmartScreen may warn on first run ("More info", "Run anyway").

Tried under Wine and in a Windows 11 virtual machine; see "Windows" in [docs/NOTES.md](../docs/NOTES.md).
