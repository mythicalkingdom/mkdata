# Handoff, 2026-12-26

## Where things stand

* **M0, M2 and M3 are done. M1 is built** but round 1 with people ([ROUND1.md](ROUND1.md)) has not been held.
* **M3:** PostgreSQL databases and SQLite files are browsed, read-only. `make test` runs the window on both, on throwaway servers, and the 1,000,000-row source test.
* The database library is the submodule `mkdb`. To work on it in `../mkdb`, use `MKDB=../mkdb`; `gui/mkdata.lpi` (opening in the Lazarus IDE) points at the submodule. After pushing mkdb, move the submodule and commit it here.
* mkdata is local only.
* The owner asked for Claude Opus to write the design plan, and it did.

## Next

Round 1 ([ROUND1.md](ROUND1.md)). Then M4, related information; see [PLAN.md](PLAN.md). `TSqlSource.Related` is False and `Links` empty until then. What was left out is listed in [NOTES.md](NOTES.md).

## To check before building on the sibling projects

* mkdata starts from the mksheet inside `~/mkcalc`, not `~/mksheet`, which is far behind. For mkgui, `~/mkgui` is the newer one.

## Found along the way, outside mkdata

Not acted on; details in [NOTES.md](NOTES.md).

* mkdbf does no locking, so two programs adding records (xbrowse included) can overwrite each other's.
* `mkcalc/docs/DATABASE.md` says query values are sent apart from the SQL; for MariaDB they are written into it (safely).
* `mksheet/tools/check-consumers.sh` appears to pass mkcalc the wrong path (seen by reading only).

## Background: why mkdata

The suite so far: MKBible, MKWrite, MKPresent, MKCalc (still needs much testing) and MKEdit (with markdown preview). Other candidates discussed for the next program, not chosen: MKPDF (reader with light editing), MKDraw (diagrams), MKMail, MKNotes. It was also suggested that MKCalc be tested by comparing its results with LibreOffice's on the same files.
