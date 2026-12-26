# mkdata

A desktop program for looking at and changing the data in databases that is **easy to approach**: open a table and see its rows; click a value to filter; tick a column of a related table and it is there. What can be done is on the screen, in plain words with the technical term beside them. No SQL to write, no
query to build first. In the spirit of Alpha Four and Adminer, going further with related tables.

Mainly for **PostgreSQL**, then **MariaDB**; also SQLite files. Free Pascal, Lazarus / LCL, with the look of its siblings mkwrite and mkcalc.

**State (2026-12-26): PostgreSQL and MariaDB databases and SQLite files can be opened and browsed (milestones M3 and M5): filter, sort, search, records, table definitions, the SQL always shown. Related information (milestone M4) is mostly there: columns, counts and totals from related tables, suggested and hand-made links, saved views, links of one or several columns, and the other side of a go-between table in one step. Trying it with people is still to do. Records can be edited, added and deleted, with undo, after "Allow changes..." is chosen for a database (M7, M8); that has not been tried with people.** Run `make gui`, then `build/mkdata` (or `build/mkdata file.sqlite`).

## Building

Needs Free Pascal, Lazarus with BGRABitmap and BGRAControls; for the tests also xvfb, python3, and (else skipped) the PostgreSQL and MariaDB server programs. Get the submodules ([mkgui](https://github.com/mythicalkingdom/mkgui), [mkdb](https://github.com/mythicalkingdom/mkdb)) with `git submodule update --init`, then `make gui` or `make test`.

## Steps

| Step | What | State |
|---|---|---|
| 1 | Look: browse, search, filter, sort; columns, counts and totals from related tables; go from record to record; named views; the SQL always shown; table definitions | mostly built |
| 2 | Change: edit, add and delete, in the grid and in a form; choose related records from a list | built; to be tried with people |
| 3 | A parent record and its child rows on one screen, both editable | later; room is left for it |
| 4 | Import and export, "open in mkcalc"; DBF as a small addition | later; room is left for it |
| 5 | Saved forms, reports, labels | an idea |

It is not an SQL workbench: DBeaver and pgAdmin do that already.

## Documents

| File | What is in it |
|---|---|
| [docs/DESIGN.md](docs/DESIGN.md) | how steps 1 and 2 work. Sections 2 to 4 are the heart: approachability with its tests, the screens, related tables |
| [docs/PLAN.md](docs/PLAN.md) | the order of work: milestones with acceptance criteria, moving the shared database code out of mksheet, tests, risks |
| [docs/NOTES.md](docs/NOTES.md) | decisions with their reasons, what is wrong with mkcalc's query builder, what is taken from Alpha Four and Adminer, findings in existing code, what is not verified, open questions |
| [docs/DBF.md](docs/DBF.md) | what is known for adding DBF later |

## Licence

GPL-3.0-or-later, as the other MK programs.
