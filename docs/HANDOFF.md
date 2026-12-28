# Handoff, 2026-12-26

## Where things stand

* **M0 to M3 are done.**
* **M3:** PostgreSQL databases and SQLite files are browsed, read-only.
* **M5:** MariaDB too (`uDbMy` in mkdb). The source tests of M3 and M4 and the window tasks pass on MariaDB 11.8. Not tried: MySQL itself, TLS, the 50 ms slow line, a real server over a VPN.
* **M4 is mostly built** on real databases: columns, counts and totals from related tables; going there and back; suggested links checked against the data; linking by hand; links of several columns; go-between tables in one step; the page of all links; "only rows with / without"; named views; the SQL of it all.
* `make test` runs everything on throwaway servers. `tests/related_test.pas` holds most of M4's conditions from [PLAN.md](PLAN.md): the same lines whatever is added, totals equal to those counted apart, paging by related columns, the shown SQL, the sample shop with its foreign keys taken away.
* The database library is the submodule `mkdb`. To work on it in `../mkdb`, use `MKDB=../mkdb`; `gui/mkdata.lpi` (opening in the Lazarus IDE) points at the submodule. After pushing mkdb, move the submodule and commit it here.
* mkdata is public: https://github.com/mythicalkingdom/mkdata. A release is a tag `v<version>` with the `.deb` attached.
* The owner asked for Claude Opus to write the design plan, and it did.

**M7 is done** (2026-12-26): `src/uSqlWrite.pas` and `src/uDataUndo.pas`, tested by `tests/sqlwrite_test.pas` on all three databases and on Aria.

**M8 is built** (2026-12-26): editing in the window; see NOTES "M8" for what it does and what is short of DESIGN.

## Next

The owner tries changing data (sample shop first, then throwaway data after "Allow changes...").

**M9 is done** (2026-12-26): version 0.1.0, `make deb`. Help, man page, menu entry, README. Still open from the plan: the owner's own trial on real databases. Then "After that" in [PLAN.md](PLAN.md): the owner chooses the order.

Left of M4:

* The sample shop's awkward cases are only partly in the tests: a link to a target that is not unique is refused.
* The owner looks through the suggestions on their own databases without declared keys; the rules for names are then adjusted.

A1 to A13 and V1 to V8 now run on the made-up data and on the same shop in PostgreSQL and in MariaDB (2026-12-26). What the machine does not settle: V5 holds only because there is no `uActions` table yet to compare the menus with; V6's pictures are looked over by eye.

Also left out: dragging columns, remembered column widths; see [NOTES.md](NOTES.md). 

**M6 is done** (2026-12-26): mkcalc and mksheet use mkdb; see NOTES. To look at once by hand in mkcalc: a query on a real database, and stopping a long one.

mkdata and mkcalc now share one list of connections (NOTES). To look at once on the owner's machine: the first start of either brings the old lists in; open each database once and see that no password is asked for again.

**0.1.2 is released** (2026-12-27): tabs, a Windows installer, and in 0.1.2 the fix for opening a database from the list. To try on Windows: an SQLite file, PostgreSQL and MariaDB databases, TLS if used, and "keep the password".

**Next, to discuss first (the owner, 2026-12-27):** how much is shown on screen. Too many buttons make things hard to find; a function stays visible, but its variations (such as "only rows with / without") may be grouped behind a dropdown.

**Calculated columns are built** (2026-12-27), committed and pushed, not released (NOTES, "Calculated columns").

**0.1.5 is released** (2026-12-27): exported text is always quoted.

**0.1.4 is released** (2026-12-27): export to CSV or TSV (NOTES, "Export").

**0.1.3 is released** (2026-12-27): "Group by" (dates by year, month or day) and a time limit on the lists of values (NOTES, "Group by").

## To check before building on the sibling projects

* mkdata starts from the mksheet inside `~/mkcalc`, not `~/mksheet`, which is far behind. For mkgui, `~/mkgui` is the newer one.

## Found along the way, outside mkdata

Not acted on; details in [NOTES.md](NOTES.md).

* mkdbf does no locking, so two programs adding records (xbrowse included) can overwrite each other's.
* `mkcalc/docs/DATABASE.md` says query values are sent apart from the SQL; for MariaDB they are written into it (safely).
* `mksheet/tools/check-consumers.sh` appears to pass mkcalc the wrong path (seen by reading only).

## Background: why mkdata

The suite so far: MKBible, MKWrite, MKPresent, MKCalc (still needs much testing) and MKEdit (with markdown preview). Other candidates discussed for the next program, not chosen: MKPDF (reader with light editing), MKDraw (diagrams), MKMail, MKNotes. It was also suggested that MKCalc be tested by comparing its results with LibreOffice's on the same files.
