# Handoff, 2026-12-25

## Where things stand

* **M0 is done.** **M1 is built**: start, table, filters, related columns, suggested links, record, definition, going there and back, on `TMemSource`. A1, A3 to A8, A10, A11, A13 and the V rules are checked by `mkdata --selftest`; `--shot` writes pictures.
* **M1 is not finished**: round 1 with people ([ROUND1.md](ROUND1.md)) has not been held, and what stands in their way is still to be changed.
* The repository is local only; nothing has been pushed.
* The owner asked for Claude Opus to write the design plan, and it did.

## Next

Round 1. Then M2, mkdb with PostgreSQL and SQLite (a new repository); see [PLAN.md](PLAN.md). What M1 left out is listed in [NOTES.md](NOTES.md).

## To check before building on the sibling projects

* mkdata starts from the mksheet inside `~/mkcalc`, not `~/mksheet`, which is far behind. For mkgui, `~/mkgui` is the newer one.

## Found along the way, outside mkdata

Not acted on; details in [NOTES.md](NOTES.md).

* mkdbf does no locking, so two programs adding records (xbrowse included) can overwrite each other's.
* `mkcalc/docs/DATABASE.md` says query values are sent apart from the SQL; for MariaDB they are written into it (safely).
* `mksheet/tools/check-consumers.sh` appears to pass mkcalc the wrong path (seen by reading only).

## Background: why mkdata

The suite so far: MKBible, MKWrite, MKPresent, MKCalc (still needs much testing) and MKEdit (with markdown preview). Other candidates discussed for the next program, not chosen: MKPDF (reader with light editing), MKDraw (diagrams), MKMail, MKNotes. It was also suggested that MKCalc be tested by comparing its results with LibreOffice's on the same files.
