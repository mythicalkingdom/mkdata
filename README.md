# mkdata

A desktop program for looking at and changing the data in databases that is **easy to approach**: open a table and see its rows; click a value to filter; tick a column of a related table and it is there. What can be done is on the screen, in plain words with the technical term beside them. No SQL to write, no
query to build first. In the spirit of Alpha Four and Adminer, going further with related tables.

Mainly for **PostgreSQL**, then **MariaDB**; also SQLite files. Free Pascal, Lazarus / LCL, with the look of its siblings mkwrite and mkcalc.

**Version 0.1.7 (2026-12-28), for Linux and Windows.** PostgreSQL and MariaDB databases and SQLite files can be opened, browsed and changed: filter, sort, search, records, table definitions, related information, saved views, the SQL always shown; editing, adding and deleting with undo, once changes have been allowed for a database.

## Installing

On Debian 13 or a system like it, download the package from [Releases](https://github.com/mythicalkingdom/mkdata/releases) (or build it, below) and install it:

```sh
sudo apt install ./mkdata_0.1.7_amd64.deb
```

That puts mkdata in the menu under Office. The client libraries of the databases you use (`libpq5`, `libmariadb3`, `libsqlite3-0`) and `libsecret-1-0` for keeping passwords are recommended by the package, so `apt` brings them.

On **Windows** (64 bit), download `mkdata-0.1.7-setup.exe` from Releases and run it. It brings the database libraries and installs for the current user. It is not signed, so SmartScreen may warn: "More info", "Run anyway". It has been tried on Windows 11 ([installer/README.md](installer/README.md)).

## First steps

Start mkdata and click **Open the sample shop**: invented data, built in, nothing can be harmed. Click a table, right click a value, try "Only rows with ...". **Columns** puts a customer's name beside each order, and **Filter** and **Sort** drop down their choices. **Group** counts and totals the rows by the values of a column. **Export...** writes what is shown to a CSV or TSV file. **+ Calculated**, under Columns, adds a column worked out by a formula, with a searchable list of functions (text, numbers, dates, choices, JSON). **+ New tab**, beside the menu, or a right click on a table, shows a second table or database alongside. **F1** shows the rest.

Your own database is added with **+ Add a database** (PostgreSQL, MariaDB) or **Open an SQLite file...**, or by `mkdata file.sqlite`. It is only looked at, and says **Read only**, until you click that and allow changes.

## Building

Needs Free Pascal and Lazarus with BGRABitmap and BGRAControls. Clone with `git clone --recurse-submodules https://github.com/mythicalkingdom/mkdata`; the submodules are [mkgui](https://github.com/mythicalkingdom/mkgui) and [mkdb](https://github.com/mythicalkingdom/mkdb).

```sh
make gui      # build/mkdata
make deb      # build/mkdata_<version>_<arch>.deb
make installer  # the Windows installer, cross compiled: installer/README.md
make test     # everything; also needs xvfb, python3, and (else skipped) the PostgreSQL and MariaDB server programs
```

## Steps

| Step | What | State |
|---|---|---|
| 1 | Look: browse, search, filter, sort; columns, counts and totals from related tables; go from record to record; named views; the SQL always shown; table definitions | built |
| 2 | Change: edit, add and delete, in the grid and in a form; choose related records from a list | built |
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
| [docs/HANDOFF.md](docs/HANDOFF.md) | where things stand and what comes next |

## Licence

GPL-3.0-or-later, as the other MK programs.
