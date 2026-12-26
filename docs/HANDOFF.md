# Handoff, 2026-12-26

## Where things stand

* **M0, M2 and M3 are done. M1 is built** but round 1 with people ([ROUND1.md](ROUND1.md)) has not been held.
* **M3:** PostgreSQL databases and SQLite files are browsed, read-only.
* **M4 is mostly built** on real databases: columns, counts and totals from related tables; going there and back; suggested links checked against the data; linking by hand; the page of all links; "only rows with / without"; named views; the SQL of it all.
* `make test` runs everything on throwaway servers. `tests/related_test.pas` holds most of M4's conditions from [PLAN.md](PLAN.md): the same lines whatever is added, totals equal to those counted apart, paging by related columns, the shown SQL, the sample shop with its foreign keys taken away.
* The database library is the submodule `mkdb`. To work on it in `../mkdb`, use `MKDB=../mkdb`; `gui/mkdata.lpi` (opening in the Lazarus IDE) points at the submodule. After pushing mkdb, move the submodule and commit it here.
* mkdata is local only.
* The owner asked for Claude Opus to write the design plan, and it did.

## Next

Left of M4:

* Links of several columns (declared ones too: they are only sentences in the definition).
* Go-between tables shown as one step ("Products (through lines)").
* The sample shop's awkward cases are only partly in the tests: a link to a target that is not unique is refused, compound keys are not handled.
* The owner looks through the suggestions on their own databases without declared keys; the rules for names are then adjusted.
* A1 to A13 and V1 to V8 as one run on PostgreSQL (the tasks are checked on the sample shop, the features on PostgreSQL), and round 2 with people.

Also left out: dragging columns, remembered column widths, tabs; see [NOTES.md](NOTES.md). Then M5, MariaDB.

## To check before building on the sibling projects

* mkdata starts from the mksheet inside `~/mkcalc`, not `~/mksheet`, which is far behind. For mkgui, `~/mkgui` is the newer one.

## Found along the way, outside mkdata

Not acted on; details in [NOTES.md](NOTES.md).

* mkdbf does no locking, so two programs adding records (xbrowse included) can overwrite each other's.
* `mkcalc/docs/DATABASE.md` says query values are sent apart from the SQL; for MariaDB they are written into it (safely).
* `mksheet/tools/check-consumers.sh` appears to pass mkcalc the wrong path (seen by reading only).

## Background: why mkdata

The suite so far: MKBible, MKWrite, MKPresent, MKCalc (still needs much testing) and MKEdit (with markdown preview). Other candidates discussed for the next program, not chosen: MKPDF (reader with light editing), MKDraw (diagrams), MKMail, MKNotes. It was also suggested that MKCalc be tested by comparing its results with LibreOffice's on the same files.
