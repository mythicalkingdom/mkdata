# Handoff, 2026-12-25

## Where things stand

* **M0 is done**: the repository, `Makefile`, mkgui as a submodule, an empty window with `--selftest [--shot file.png]`, `tools/testdb.sh` and `tools/slowline`. `make test` passed on a fresh local clone with submodules. No remote is set up; nothing has been pushed.
* The design of steps 1 and 2 was written from reading the sibling projects' code, and revised after the owner's feedback. Latest: the SQL is always on screen, and a table's definition is a third face beside table and record (DESIGN section 3).
* The owner asked for Claude Opus to write the design plan, and it did.

## Next

M1, the window on made-up data; see [PLAN.md](PLAN.md). The mockups (DESIGN sections 2 to 4) are worth the owner's look before the window is built.

## To check before building on the sibling projects

* M1 needs additions to mkgui (DESIGN section 3, "The look"). `~/mkgui` was clean and level with its remote when M0 was made, the menu fix included.
* mkdata starts from the mksheet inside `~/mkcalc`, not `~/mksheet`, which is far behind. For mkgui, `~/mkgui` is the newer one.

## Found along the way, outside mkdata

Not acted on; details in [NOTES.md](NOTES.md).

* mkdbf does no locking, so two programs adding records (xbrowse included) can overwrite each other's.
* `mkcalc/docs/DATABASE.md` says query values are sent apart from the SQL; for MariaDB they are written into it (safely).
* `mksheet/tools/check-consumers.sh` appears to pass mkcalc the wrong path (seen by reading only).

## Background: why mkdata

The suite so far: MKBible, MKWrite, MKPresent, MKCalc (still needs much testing) and MKEdit (with markdown preview). Other candidates discussed for the next program, not chosen: MKPDF (reader with light editing), MKDraw (diagrams), MKMail, MKNotes. It was also suggested that MKCalc be tested by comparing its results with LibreOffice's on the same files.
