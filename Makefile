# mkdata - a database browser and editor in Free Pascal / Lazarus with the widgets of mkgui
#   make test    unit tests, the test tools' own tests and the window's checks (headless, needs xvfb-run)
#   make gui     build the program (build/mkdata) with lazbuild
#   make install   into PREFIX (/usr/local; DESTDIR for packaging) with menu entry and icon
#   make deb       Debian package build/mkdata_<version>_<arch>.deb
#   make win       the Windows program build/mkdata.exe, cross compiled (tools/cross-win64.sh)
#   make installer that, and installer/Output/mkdata-<version>-setup.exe (Inno Setup under wine)
#   make clean
# mkgui (widgets) is a git submodule (MKGUI=../mkgui for a sibling checkout).
MKGUI ?= mkgui
# mkdb (databases) is a git submodule too (MKDB=../mkdb for a sibling checkout)
MKDB ?= mkdb
.DEFAULT_GOAL := test

gui:
	mkdir -p build
	lazbuild --ws=gtk2 --opt="-Fu$(abspath $(MKGUI))/src -Fi$(abspath $(MKGUI))/src -Fu$(abspath src) -Fi$(abspath src) -Fu$(abspath $(MKDB))/src" gui/mkdata.lpi

test: gui
	@set -e; for t in $(wildcard tests/*_test.pas); do n=$$(basename $$t .pas); mkdir -p build/tests; \
	  fpc -v0 -l- -gl -O2 -FEbuild/tests -FUbuild/tests -Fusrc -Fisrc -Fu$(MKDB)/src $$t; tools/testdb.sh run build/tests/$$n; done
	python3 -I tests/slowline_test.py
	tests/testdb_test.sh
	tools/testdb.sh run xvfb-run -a -s "-screen 0 1400x900x24" ./build/mkdata --selftest

clean:          # the packages stay (tools/mkdeb.sh keeps the last 3)
	if [ -d build ]; then find build -mindepth 1 -maxdepth 1 ! -name '*.deb' -exec rm -rf {} +; fi

PREFIX ?= /usr/local
DESTDIR ?=
install: gui
	install -d $(DESTDIR)$(PREFIX)/bin $(DESTDIR)$(PREFIX)/share/doc/mkdata $(DESTDIR)$(PREFIX)/share/applications $(DESTDIR)$(PREFIX)/share/icons/hicolor/scalable/apps $(DESTDIR)$(PREFIX)/share/man/man1
	install -m 755 build/mkdata $(DESTDIR)$(PREFIX)/bin/mkdata
	install -m 644 tools/mkdata.desktop $(DESTDIR)$(PREFIX)/share/applications/mkdata.desktop
	install -m 644 icons/mkdata.svg $(DESTDIR)$(PREFIX)/share/icons/hicolor/scalable/apps/mkdata.svg
	install -m 644 README.md LICENSE $(DESTDIR)$(PREFIX)/share/doc/mkdata/
	gzip -9nc docs/mkdata.1 > $(DESTDIR)$(PREFIX)/share/man/man1/mkdata.1.gz
	chmod 644 $(DESTDIR)$(PREFIX)/share/man/man1/mkdata.1.gz

uninstall:
	rm -f $(PREFIX)/share/man/man1/mkdata.1.gz
	rm -f $(PREFIX)/bin/mkdata $(PREFIX)/share/applications/mkdata.desktop $(PREFIX)/share/icons/hicolor/scalable/apps/mkdata.svg
	rm -rf $(PREFIX)/share/doc/mkdata

deb: gui
	tools/mkdeb.sh

win:
	MKGUI=$(MKGUI) MKDB=$(MKDB) tools/cross-win64.sh

installer:
	MKGUI=$(MKGUI) MKDB=$(MKDB) tools/cross-win64.sh installer

.PHONY: gui test clean install uninstall deb win installer
