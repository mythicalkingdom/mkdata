# mkdata: notes

State of 2026-12-25, revised the same day after the owner's answers. The design was written from reading the code of the sibling projects, without compiling or running them. Since M0 there is a skeleton; the only database servers it has contacted are its own throwaway ones.

## Open questions

None at present.

## Answers of the owner

| Question | Answer | What follows |
|---|---|---|
| DBF used by other programs at the same time? | Nothing to guard against. DBF is legacy, a minor feature | off the main path, own file DBF.md; a simple lock is enough if it is ever written |
| Server versions | as assumed (PostgreSQL 13, MariaDB 10.6), PostgreSQL above all | PostgreSQL first in every milestone |
| How are servers reached? | lately over a WireGuard VPN; SSH tunnels, if any, are external | DESIGN section 11 |
| Windows in the first release? | no, but nothing that makes it hard | DESIGN section 15 |
| Old B-Tree Filer files? | only BBS files; not needed | no converter. A database without a server is SQLite |
| Tables without a primary key | read-only is fine | stays so |
| Are foreign keys declared? | "Depending on who designed it - most declare their foreign keys but certainly not all." | declared links first and without asking; suggesting the others is part of step 1 (M4), not an extra |

Later the same day: "Ideally SQL is shown without having to ask for it (although it can be deemphasized by size/color). It is also handy to be able to see a tables full definition (like adminer does) as that sometimes helps you know what columns you need, certainly other times it is done by scrolling right/left through the columns and looking at the data as not all databases are well documented."

And the wish for the interface: the look of mkwrite and mkcalc; approachable, as Alpha Four was and Adminer is; further than those with joins; "MKCalc didn't end up approachable enough with its query builder."

And on what approachable means: "I think part of approachability is visibility in addition to click count. I don't mind technical terms (figuring people will eventually learn them), but presented in an obvious enough way that they can get things done before they have finished learning them."

## Why mkcalc's query builder is hard to approach

From `gui/uQueryDlg.pas`, `gui/uBuildDlg.pas`, `uQueryBuild.pas` and `docs/DATABASE.md`. To be fair: it makes correct SQL from what is chosen, and its job, filling cells, asks for some of this.

| What is wrong | Where | mkdata instead |
|---|---|---|
| **You see nothing until the end.** The builder has no preview: choose tables, columns, totals, filters, press "Use this SQL", then in the other window "Preview", which first insists on a name | `BuildDialog`, `DoPreview` → `Collect` | the rows are there first and change with each choice |
| **It lies behind the SQL.** The way in is a window with an empty box labelled "SQL (write a value from a cell as :name)"; Build is a small button beside it | `QueryDialog` | rows first; the SQL of them stands below, small |
| **Everything at once.** One fixed window of 980 by 670 with some twenty controls, among them "Combine with another" and "keep rows that are the same", before the first table is chosen | `BuildDialog` | each control beside the thing it changes, and room kept for the rows |
| **Related tables are equations:** `orders   (orders.customer_id = customers.id)`. Both directions look the same | `FillOffers` | "customers, ONE for each row", with this row's customer as the example; the equation stands below, small |
| **Rows vanish silently.** A table is added as an inner join; "Keep rows without a match" is off and must be found | `TOffer`, `ChKeep` | lines always stay; "has one" is a visible filter |
| **Rows repeat silently, and totals go wrong.** Adding a "several" table multiplies the lines; two of them multiply each other, and sums with them. Nothing warns | follows from plain joins in `BuildSql` | "several" only as numbers, or by going there |
| **Nothing is ticked at the start.** Every column of every table stands in one long list as `table.column`, also in every filter's drop-down | `FillColumns`, `FillFilters` | all columns shown to begin with; related ones grouped under their name |
| **Totals group without saying so:** "the other columns then make the groups" is only in the manual | `CTotal` | a line is always one record of the table |
| **It switches itself off** after a change by hand | `ByHand`, `ShowBuildState` | the SQL can be seen and copied, not edited |
| **Without declared keys it offers nothing.** "Join by hand" pairs any two columns, does not check types or data, takes one column only, and forgets it with the query | `JoinByHand` | suggested links, checked on the data, remembered |
| Filters know no types; a value is just text, with "value / cell" and "Skip if cell empty" beside it | `TFilterRow` | fields by type, lists of values, buttons for the value one is on |

The lesson in one sentence: it asks for the parts of a query, in the order of SQL, and shows the answer last.

## What is taken from Alpha Four and Adminer

**Alpha Four.** `~/alpha4` holds the installation disks of version 2 (1992). Its help file was read (a copy, unpacked in a temporary folder); this is from that text, not from running it:

* A **set** is one *primary database* with *child* databases linked to it. mkdata's view about one table is the same idea. It is defined once and then used like a table; mkdata's links and named views.
* For each link one says whether it takes **all, the first, the last or the closest** matching record; "all" is called one-to-many and drawn as a double line. mkdata asks nothing: unique indexes tell. "The last" is kept as an idea ("the status of the latest order").
* "When you are viewing or browsing through a set, you can only edit records in the set's primary database." Taken over as it is.
* **Zoom** to a child database shows the linked record and lets it be edited; **Un-zoom** returns to where one was. This is mkdata's going there and back.
* **Lookup windows** offer the allowed values in the middle of typing, and copy related values along. This is choosing a customer from a list.
* View (a form) and Browse (a table) are two modes of one place, and there is **always a default form** that lists all fields. Nothing has to be designed before data can be seen.
* What is not taken: a set has to be set up first, with a linking index and a parameter screen for each link.

What made it easy to approach (choices listed on the screen, menus in plain words, always knowing where one is) is the owner's memory and general knowledge, not something the help file proves.

**Adminer.** From general knowledge; it was not looked at for this, and versions differ:

* choose a table on the left and see its rows; search, sort and limit in a row above; values that are foreign keys are links to the record; the SQL that was run is shown above the result. The search and sort in force stay visible in their fields. All of that is taken.
* A table's definition can be looked at. Taken too (DESIGN section 3).
* It stays with one table at a time: as far as known, no columns of a related table can be added to the list without writing SQL. That is where mkdata goes further.
* As a web page it loads anew at each step and has no undo; a desktop program need not.

## Decisions

| Decision | Why |
|---|---|
| Visibility is tested like click count (V1 to V8) | The owner's point. The design before this had filtering by a value on right-click, a bare "+", and facts in hints: few clicks, but nothing on the screen led to them |
| The line under the grid shows what can be done with the selected value | It makes a right-click menu visible without filling the window: one line, and it changes with the cell |
| Terms are shown together with plain words; no forbidden words, no beginner's mode | The owner's point. Avoiding the terms made labels vague ("one each") and hid the names that other tools and colleagues use |
| Tables and columns keep their database names | Singular and plural made by a program go wrong, and not only in other languages |
| The sample shop is SQLite and ships with the program | No server, no real data, the same for everybody; also for help and self tests |
| A suggested link is never used by itself | A wrong link shows wrong data that looks right |
| A view is about one table; adding a column never changes its lines | The one rule that makes joins safe for people who do not know them. It removes the questions "inner or outer" and "why are there twice as many rows" |
| "Several" relatives appear as numbers, or by going to them | The same; and a grid cannot show a list in a cell well |
| One or several is decided by unique indexes | Guessing here would break the rule |
| The full join of two tables is "one line for each order line": the view turned to the other table | Same power, no new idea |
| Nearly all of related tables is in step 1 | It is only reading, it is what the owner asks for most, and editing has to be designed on top of it |
| Related values are not edited in place | Alpha Four's rule. Changing a customer while looking at an order is a well known way to spoil data |
| The SQL is shown but not editable | Two sources of truth is what makes mkcalc's builder switch itself off |
| No free grouping or union | They break the rule that a line is one record of the table; mkcalc has pivot tables |
| The window is built first, on made-up data (M1) | Approachability is the greatest risk, and cheapest to change early |
| `TMemSource` and SQLite keep the interface honest, not DBF | DBF is minor now. A source without SQL is needed all the same, or SQL leaks into the window; one in memory also makes tests quick |
| Reading sessions are read-only for life; writing has its own session | A page is one round trip instead of three; and looking cannot change anything |
| After a lost `COMMIT`, PostgreSQL is asked by transaction number | A true answer instead of a guess |
| Encryption warning only for public addresses | Inside a VPN it would be noise |
| A new shared repository, **mkdb**, for connections, SQL text and catalogue | One copy for mkcalc and mkdata, as mkrtl is for file access. Not inside mksheet: mkdata would drag in a spreadsheet |
| mkdata builds mkdb first; mkcalc moves over afterwards (M6) | mkcalc still needs testing; do not change its database code while that goes on. The price is two copies for a while |
| The writing code lives in mkdata, not in mkdb | mkcalc then cannot write even by mistake |
| Values are kept as the database's text | `Double` cannot hold `numeric` or large integers; what was not edited must not change |
| Own code on the client libraries, not FPC's SQLdb | The existing units already load the libraries on demand, cancel, and handle encryption. SQLdb brings `TDataSet` buffering and its own type conversions, which are what paging and exact values have to avoid. A judgement; SQLdb was not tried |
| Paging by key, with an offset for jumps; no server cursors | Quick at any depth, no transaction held open |
| Lock, compare in the program, then write | Comparing in SQL is wrong for collations, floats and json; see DESIGN section 13. Costs one more round trip per save |
| Any change by others in the line's own shown columns is a conflict | Safer. If it gets in the way (a "last seen" column), a per-table setting can relax it |
| A record is saved when it is left | What people know from Access and xbrowse. "Collect changes and save all" would hold locks or pile up conflicts |
| New connections are read-only until switched | A browser is mostly used to look |
| One list of connections for mkdata and mkcalc (the owner, 2026-12-26; before: two, with an import) | Add a database once. The list says only where to connect; what may be written is kept by mkdata alone |
| Look and keys of mkgui and the GUI siblings, not of xbrowse | F2 edits a cell in mkcalc; two meanings in one family would be a trap |
| M1 is not held to tasks A2, A9 and A12; A12 passes at M3, A2 and A9 at M4 | Named views come in M4, and the source in memory has no SQL |
| The SQL is always on screen, small and muted, on one line unless made taller; it cannot be closed | The owner's wish, and: "SQL line can be reduced to 1 line if you need the space, it doesn't need the extensive explanation" |
| The Sort line has "+ Sort", and the names of the three lines can be clicked | The owner clicked "Sort (ORDER BY)" and nothing happened; only the column titles sorted, and nothing on the line led there |
| A table's definition is a third face beside table and record, read only | The owner's wish; helps to find columns in databases that are not documented |
| One drawn widget (`TPage`) for everything around the grid; nothing added to mkgui | One thing to test: every item has words and a place, so the self test can find it, see that it is in view and click it. Can move to mkgui if a sibling wants it |
| A click on the words of a removable item opens it (filter: change it; sort: turn it round); only the × takes it away | "the × on it" (A10), and a click on a filter comes to its editor (DESIGN section 3) |
| A click on the `›` of a cell opens what it leads to, a click elsewhere in the cell only selects it | One step (A7) without making every click on a number jump away |
| The line under the grid is taller in a narrow window | With the panel open its buttons did not fit two lines. The height depends on the width only, so the grid does not jump |
| One filter for each column | Enough for step 1's window; a second one on the same column replaces the first. `between` covers ranges |
| "Continue where you were: orders in NAME" stands above the list of databases | A2 asks for the last view in one click; a named view was two, after opening its database. It brings back table, columns, filters and sort, saved or not. Rows reached from one record are not remembered: the record may be gone |
| A1 to A13 are run on the sample shop twice: the made-up data, and the same shop loaded into PostgreSQL | The same numbers hold in both. It found a crumb without its number on a real database. The loaded copy has no trigger, so that one line of A13 is left out there |
| MariaDB: the tree shows the tables of the database connected to, not the server's other databases | A MariaDB database is what PostgreSQL calls a schema; one connection, one database keeps names and links plain. A foreign key into another database is listed but not followed |
| MariaDB: a page sorted by a FLOAT, ENUM, SET, TIMESTAMP, or a text, mediumtext or longtext column is found by `OFFSET`, never from a value | Their values do not compare the way they sort (printed digits, place in the list, the start of the text only, the repeated hour). All TIMESTAMP columns, not only that hour: slower far down, never wrong |
| MariaDB: values are written into the SQL as hex text or checked digits; cancel is `KILL QUERY` from a second connection; keepalives are set on the socket | The library's separate parameters need records that differ between libraries; it has no keepalive settings, and a read time limit cannot tell a slow query from a dead line |
| MariaDB: its reserved words are quoted besides the common ones | A table called `lines` would break |
| No table of actions (`uActions`) yet; V5 holds because the menus have only Quit and Dark | To be made when menus get more |
| `tools/slowline` is in Python, and `tools/testdb.sh` in shell | Test tools only; nothing of them is in the program. Its delay is a round trip, half each way |
| The definition shows each column's value from one row | The other way the owner finds columns is by looking at data sideways; this shows it downwards. A suggestion of the planner, not asked for |

Agreed with the owner from the start: the steps; not an SQL workbench; mkcalc stays read-only.

## SQLite, not mkbtf

Settled by the owner: SQLite is the choice for a database without a server, and mkbtf is not needed here. mkdata uses SQLite for its own file (`mkdata.sqlite`: views, links, remembered columns) and as a source. What mkbtf has and SQLite does not (reading files of TurboPower's
B-Tree Filer, locks on single records, the approximate place of a key) matters to old programs only, not to mkdata.

## What the existing code does

### mksheet and mkcalc: databases

* **Which checkout:** `~/mkcalc/mksheet` (19731b8) is 137 commits ahead of `~/mksheet` (40ab1a1), and `uQueryBuild` and `uStyles` differ. Start from mkcalc's. For mkgui it is the other way round: `~/mkgui` (05563d0) is ahead of the one in mkcalc (682f219).
* Every query **connects, runs one statement and disconnects**. The whole result is built in memory. Nothing keeps a connection.
* The limit of 5,000 rows is mkcalc's default (`DefaultRowLimit`), not a limit of the engine: the functions take a limit, and the catalogue uses 100,000.
* Everything runs on the window's thread; `cancel` is a function asked now and then. Cancelling works for all three.
* `LoadLib` in `uQueryPg` and `uQueryMy` is not safe with threads: `Lib` is set before the functions are looked up. Harmless in mkcalc, not in mkdata.
* PostgreSQL parameters are really sent apart. **For MariaDB they are not**: values are written into the SQL as hexadecimal text, or as numbers. That is safe, but it is not what `docs/DATABASE.md` says ("sent apart from the SQL").
  Its comment gives the reason: the records for real parameters differ between the MariaDB and MySQL libraries.
* `uCatalog` lists tables, columns, type names and foreign keys. Missing for mkdata: primary keys, NOT NULL, defaults, automatic numbers, generated columns, enum labels, indexes, and whether something is a table or a view.
* Ties to the spreadsheet: `uQuery` uses `uSheet`, `uWorkbook`, `uStyles`, `uCellHelper`; values are `THelperValue` with a `Double`. `uQueryPg` and `uQueryMy` use `uFormula` and `uSheet` only to write a number.
* `uQueryBuild` writes literals into the SQL for values typed in the builder (`Quoted`). Right for SQL that people see and edit; mkdata uses parameters instead.
* `uDbConn` also holds mkcalc's list of trusted queries; that part stays there. `uKeyring` has mkcalc's schema name built in, and does nothing outside Linux.
* The server tests take `host|database|user|password` from `MKSHEET_PGTEST` and `MKSHEET_MYTEST`, and are skipped without.
* `mksheet/tools/check-consumers.sh` calls mkcalc with `MKSHEET=.../src`, but mkcalc's Makefile expects the folder above `src`. By reading, this cannot work for mkcalc; to be tried before M6. `mkgui/tools/check-consumers.sh` does not build mkcalc.

### mkdbf (for DBF, later)

* `AbsIdxObj` is what it is said to be, and the pattern for `TDataSource`: virtual methods that by default say "not supported", descendants, and a factory (`MKIdxOpn`).
* **No locking anywhere.** Files are opened "deny none". `RLOCK()` and `FLOCK()` in `xb` just answer true. mkrtl has the byte range locks to build on (`MKLockRegion`).
* `AppendRecord` raises the record count in memory; the header is written by `Done`. A crash loses the count, and two programs overwrite each other's new records. The "last update" date in the header is set only when a table is made.
* Keeping indexes right is not part of the units: `MKDBF` does not touch them. The interpreter does it (`ComputeKeys`, `UpdateIndexes` in `xbcmds.inc`), without looking at `IdxError`.
* `SeekRecord` computes the file position in a `LongInt`: 2 GB at most. File names are kept in `String[128]`.
* `MKExpr` is not re-entrant, by its own comment. `FileMode` is set before each open. Hence one thread for all DBF work.
* Unique and descending tags: read, but not changed (1050) in CDX, NTX and NSX. MDX refuses unique tags but does not report descending ones, and `MKIdxNdx` does not look at a unique flag at all, so in these two an insert would go through. MDX number keys are only partly understood. FOR conditions: the caller has to evaluate them.
* `GetFieldText` gives 0 for a blank number, F for a blank logical, and the block number for a memo. Text is raw bytes; no code pages. mksheet's `uCharsets` has code page 437 only.
* Character fields are at most 255 bytes, so the longer ones of Clipper and FoxPro are not read right.

### xbrowse, the model for the features

| xbrowse | mkdata |
|---|---|
| table chooser; grid and form; go to record; find, next; filters, narrowed step by step; order; memo view | step 1 |
| fields from another table; the records that point at this one | step 1, and further: several steps, numbers, links the database declares |
| change, add, delete; memo editing; undo and redo (500 steps) | step 2 |
| save as table, CSV, text | step 4 |
| report and label forms, printing | step 5 |
| change or delete every shown record; make an index; change the structure; new table | not planned yet |

xbrowse asks three questions for a related table: which table, "Which field of X points to it?", "It matches which field of Y?", then "Show which field?". Those are good plain words and mkdata's "Link another table..." keeps them. What mkdata adds: with declared keys none of
them has to be asked.

xbrowse's undo does not look for changes by other users (its TODO says so). mkdata's does.

### mkgui

* `TFlatGrid` with a `TGridModel` fits as it is: only the cells in view are asked for, `OnTitleClick`, `gsRows`, `CellIsFigure`, per-cell colours. Its README names database tables as a use.
* The number of rows is an `Integer`; larger counts are cut to that.
* The cell editor is one line. Long text needs the window of its own.
* There is no event before the selection moves (DESIGN section 13 works round it).
* The flat look is mkgui's: `uTheme` holds the two palettes and the scale, `StyleBtn` the rounded buttons, `ThemeDialog` the dialogs. mkwrite and mkcalc build their windows in the same way (menu bar, tool row, tabs, content, status strip), and mkdata copies that.
* Missing for mkdata: a list with ticks and rows that open, and a ▾ in column titles. mkcalc's database windows use the LCL's `TTreeView`, `TCheckListBox`, `TListBox` and `TStringGrid`, which do not follow the look.

### Licences

mkcalc, mksheet, mkgui, mkdbf, mkbtf and mkrtl all carry GPL version 3, "or later" in the files and READMEs looked at. `MKDBF.pas` still has the 1993 note that asks for the author's permission; mkdbf's README says it is kept for history and the GPL applies. Nothing stands in the way.

## Not verified

To be tried when the milestone needs it:

* That a dead line is noticed within a minute (M2): `tools/slowline` can fall silent, but the system goes on answering TCP keepalives for it. Testing those settings needs packets really dropped (a network namespace with a filter, or root); not tried.
* `pg_current_xact_id_if_assigned` and `pg_xact_status` as used for lost commits: known from PostgreSQL's documentation (13 and later), not tried, nor whether an ordinary user may always call them (M7).
* The keepalive settings and `tcp_user_timeout`: the installed libpq (17.12) knows the names; how quickly a silent WireGuard line is really noticed has to be measured (M3).
* That `KILL QUERY`, `PQcancel` and `sqlite3_interrupt` behave as planned with sessions that stay open (M2, M5).
* That the MariaDB library needs nothing special when used from several threads (`mysql_thread_init`) (M5).
* That the screens meet V1 to V8: the drawings were checked against them by reading, no more. The rows' share of the height is a sum of planned heights (M1).
* How well guessing links and "the name" of a record works on real tables (M4). Counts over an unindexed column were measured to 200,000 rows, not to millions.
* `CLIENT_FOUND_ROWS`, `INSERT ... RETURNING` with triggers, and strict mode on MariaDB 10.6 (M7). The error numbers in DESIGN come from general knowledge of the databases and are checked by the M7 tests.
* How quick `OFFSET` jumps are on really large tables (M3), and the grid with tens of millions of rows; its demo uses a million.
* SQLite files in WAL mode in a folder that cannot be written (M3).
* What is said about Adminer.
* For DBF, later: the language byte in the header; which code page unit; whether dBase and FoxPro accept index files after our edits.

## Measured and left out at M1

* The rows' share of the window's height (V8), with two filters and the SQL strip: 68 % at 1200 × 800, 56 % at 1000 × 700. V8 asks 65 % at the larger size only.
* The window is checked in light at both sizes; dark only for its colours and by one picture.
* In DESIGN and not built: dragging a column to another place, dragging the SQL strip's edge, tabs for several open tables, remembered columns and widths, the values list's "too many rows" after 2 seconds (M3).
* Accepted links are kept in `mkdata.ini` and named views in `views.json`; `uStore` with `mkdata.sqlite` was not needed for them.

## Found at M2

* A dead line, every packet dropped both ways, is noticed after 30 s (`mkdb/tests/deadline.sh`, in a network of its own, so the keepalive settings are now tried; PostgreSQL 17, loopback). Not tried over a real VPN.
* PostgreSQL answers `COMMIT` of a failed transaction with success and rolls back. `TDbSession.Commit` raises instead.
* A wrong password gives no SQLSTATE at connecting. It is classed as *denied* by its English words; a server set to another language gives *other*, with the right message.
* An SQLite REAL is written with 15 digits, or up to 17 where the number needs them.
* An SQLite session that only reads is opened read-only; `SelectOnly` also refuses `ATTACH` and `PRAGMA` (added at M6, for statements somebody else wrote).
* Added to the session of DESIGN section 5: `Exec`, `Dialect`, `Connected`, `ReadOnly`. `Cancel` of a PostgreSQL statement does not reach one that has not started.
* The table descriptions (`TDbColumn`) come with `uDbCatalog` at M3. Not tried: PostgreSQL 13, `libpq` missing, Windows.

## Decided and left out at M3

* The whole catalogue is read once, at connecting. Refresh (F5) asks for rows and values again, not for the catalogue: a changed table needs the database opened again.
* Rows come in pages of 200, at most 100 kept, asked for by a worker thread; a second thread does counts and value lists. The cache is part of `uSqlSource`; there is no `uRowCache` or `uDataOpen`.
* Paging goes by key (after the last row shown), with `offset` for jumps. A SQLite table without a primary key goes by `rowid`. A view, or a PostgreSQL table without a key, is read in one go, up to 100,000 rows. The 64 MB limit of DESIGN is not built.
* Counts stop after 10 s and the number is then said as "about".
* After others add or delete rows, positions may be off until Refresh.
* Binary values are shown as their length; there are no previews of very large values.
* Until M4: no related columns, numbers, going there and back, or suggested links on a real database. The definition shows foreign keys both ways, as sentences.
* A connection is read-only. The password is kept in the keyring only if asked, never in `connections.ini`. A keyring that refuses to store says nothing; the password is asked again next time.
* Checked: first rows after about 120 ms at 50 ms delay; the window stood still 15 ms at most during a slow query; the strip's SQL gives the same rows in `psql` and `sqlite3`. All on loopback with PostgreSQL 17. Not tried: a real VPN, the real keyring from mkdata's dialog, Windows.

## Sorting by clicking (2026-12-26)

* The owner found that clicking a title threw away a sort of several columns. Now a title, the ▾ menu and "+ Sort" all add to the sort; "Clear sort" (shown for two or more) or each × takes away. To sort by another column instead, clear first.
* Not Ctrl+click or Shift+click for adding: nothing on the screen would show it.
* The order of precedence is changed by dragging the sorts on the Sort line, shown by a grip of dots when there are two or more. No keyboard way yet.

## M4, first part: declared links on real databases (2026-12-26)

* A view with related columns is read as a sub-select: the table, "one" relatives left joined on unique columns, each number of "several" a sub-select of its own. Where, order, paging and counting then work on it as on a table. The statement in the strip is written as plain joins.
* This differs from DESIGN, which has the numbers fetched in a second statement so that the page never waits for them. Without an index on the foreign key a page of 200 may be slow on large tables. To be measured, and changed if it is.
* Links come from foreign keys of one column to a unique one, read from the text of the catalogue. Compound keys stay sentences in the definition.
* Where mkdata would wait for an answer (the record a key leads to, how many rows a record has) it asks a worker and shows "…". On a database, › on a key shows the rows with that value, and the filter line says so.
* Averages are rounded to two places.
* SQLite compares a number sent as text as text beside a column without a declared type (a total, a computed column of a view): decimals are now bound as numbers.
* Suggested links are offered on databases too: by name (the schema is no part of it), then up to 1,000 different values are looked up, given up after 2 s. "Use this link" and "Not related" are kept per database in `mkdata.ini`. A used link has "Stop using this link" beside it: a wrong one shows wrong data, so there is a way back.
* On a database a number without its row is not marked "(not in …)" in the grid: it would be a question for every cell.
* Named views are kept in `views.json` beside `connections.ini`, one list for each database, not in `mkdata.sqlite` as DESIGN has it: the file can be read and copied. "Save view" asks for the name each time, filled in; the same name keeps the changes. A dot marks a changed view. Rows reached from one record cannot be saved.
* "Link another table..." and "All links..." open one page: the link being made on top (column here, table, column there; what cannot match is greyed with the reason; examples of both and the check), then links in use, suggestions best first, and the ones said "Not related", which can be suggested again. DESIGN has a separate window and an ordinary tab; one page serves both.
* Counts and totals from related rows are a sub-select for each line when the linking column is indexed. When it is not (PostgreSQL does not index a foreign key by itself) the related table is grouped once and joined: with 200,000 unindexed rows, 1.5 s for a page became 0.05 s, and sorting by the count went from over a minute to 0.05 s. Still not measured: millions of rows.
* A database that declares no foreign keys is said to declare none, at the top of the panel. "All links..." is a button there, not a tab offered at the first opening.
* Links of several columns (2026-12-26). All pairs are matched together; a NULL in any of them means there is no related row. Declared ones are read from the foreign keys of both databases. By hand: when the column chosen there is only a part of that table's primary key, the other parts are asked for; a unique index of several columns that is not the primary key cannot be chosen. By name: suggested when a table has all the columns of another table's primary key, same names and kinds (keys with `id` or `name` in them are left alone). A record with a key of several columns is named "3/2 bolts".
* By hand a single column only onto a column that is unique. A kept hand link has `*` before its key in the settings.
* Go-between tables (2026-12-26). The other side is offered in one step, "products (through order_items)": how many (each once), open them, only rows with some or none; no totals there, those stay with the lines. A table is a go-between when it has exactly two links out and either its primary key is those links, or nothing points at it and it has at most 3 other columns besides its key. That is a judgement: a table with two links and few columns that nothing points at is taken for one even if it is a thing in its own right, which only adds an entry. A count along a way that can reach a row twice counts different rows.
* Not yet: remembered column widths.

## Database fixes in mksheet since mkdb began

(There were none; the list ends with M6.)

## Schemas that open and shut (2026-12-26)

* Each named schema's heading in the list of tables has a triangle; a click shuts or opens it. All are open at first. The usual schema's TABLES and VIEWS do not fold.
* A shut heading says how many tables and views are in it, and is marked when the table being looked at is one of them.
* A search in "find table" looks in shut schemas too.
* Which are shut is kept in the settings file for each database.

## M6: mkcalc on mkdb (2026-12-26)

* mksheet has mkdb as its submodule. `uQuerySqlite`, `uQueryPg` and `uQueryMy` keep their interfaces and run on mkdb sessions; the shared part is `uQueryDb`. `PrepareSql` and `SqlName` are mkdb's. `uCatalog`'s statements and `uQueryBuild` stayed as they were.
* mkcalc's keyring unit is mkdb's, under mkcalc's schema name. A password saved by the old unit is found by the new one (tried with gnome-keyring in a session of its own).
* mkcalc's `uDbConn` keeps its own record and its list of agreed queries; the list of connections underneath is mkdb's (below).
* Added to mkdb for it: `OnWait` (stop a statement from the thread that runs it), SQLite's `SelectOnly`, PostgreSQL's whole error report (`EDbError.Full`).
* Changed in mkdb, so for mkdata too: PostgreSQL's day-month order is the server's again (it was forced to year-month-day, which would have read a typed date otherwise); MariaDB's certificate check is left to the library when no SSL mode is asked for.
* Checked by: the existing tests unchanged (mksheet's; mkcalc's self test, 634 checks and one new), a new `queryrefuse_test`, and the same queries run through the old units and the new ones with the output compared.
* What differs for mkcalc's user: MariaDB's own reserved words are quoted by the query builder; a spatial value shows as "(binary, n bytes)", not as stray characters; a file that is no database is refused even for `select 1`; a PostgreSQL parameter with a zero byte is refused, not cut; a PostgreSQL server set to show intervals otherwise is overridden; the server's list of sessions says "mksheet".
* Not tried: MySQL itself, TLS, Windows, the Debian package, stopping a query by hand in mkcalc's window.

## One list of connections (2026-12-26)

* `<settings>/mk/connections.ini`, in `uDbConnList`. The first program that finds none brings mkcalc's and mkdata's old lists into it; the old files stay. mkcalc's names win, because workbooks refer to them; a different connection of mkdata's with the same name gets a number.
* The list says where to connect and nothing else. **The writable mark of step 2 stays in mkdata's own settings**, so that mkcalc can neither see nor use it.
* Read afresh before each change; keys and kinds a program does not know are kept; written beside the file and moved over it.
* One keyring schema, `org.mythicalkingdom.mk.Database`; a password saved under either program's old name is found and taken over, and forgetting removes all copies. A MariaDB account begins with `mysql:`, as mkcalc's did, since an empty port means another one there.
* A program told to keep its settings elsewhere (the self tests) has a list of its own there.
* Names are unique whatever their letters' case. mkdata asks before renaming or forgetting, naming mkcalc.
* mkcalc's dialog gained the `verify-ca` setting, which it would otherwise have replaced by none on OK. mkdb now enforces `verify-ca` on MariaDB, and checks the certificate as for `verify-full`; before, it enforced nothing there.
* Not tried: two programs saving at the same instant (no lock: the later one wins), Windows.
* An old installed copy of either program keeps using its old file and does not see the shared one.

## M7: writing, without a window (2026-12-26)

`uSqlWrite` (one table, its own writing session) and `uDataUndo`. Synchronous: M8 runs them on a worker and fits them behind `TDataSource`, which has no writer yet; `TMemSource` cannot write yet either.

Differences from DESIGN, and things found:

* **No cast on parameters.** `$1::varchar(40)` cuts a longer text without a word. Without a cast PostgreSQL takes the column's type and refuses it.
* **mkdata checks numbers itself**: PostgreSQL and MariaDB round places the column does not hold, and MariaDB a fraction put into a whole-number column.
* **Aria and MyISAM have no transactions.** A save cut off is judged by the changed columns only; a new record whose number never came back stays "not certain" until given up (`GiveUp`); several deletions are all checked before the first, but can still stop half way.
* **They do not enforce foreign keys** either.
* A connection that died while nothing was said is opened anew before anything is changed.
* A deletion records which tables lost or had emptied records with it, and then has no undo; one level is looked at, which is enough to say that it did.
* MariaDB writing sessions set `NO_AUTO_VALUE_ON_ZERO`.
* mkdb's catalogue now says which columns are `GENERATED ALWAYS` identities.

For M8:

* The writer is created only when the connection allows changes; it refuses otherwise. The setting itself is still to be made.
* A record is compared as the writer reads it: every column, whole. The window has to keep the record that way (it browses sizes of binary columns: state `dsPreview` with the size compares), with the value's own kind in SQLite.
* After `wrUncertain` call `Settle` until it answers, and add to the undo list only then.

The test cuts the line 100 times at random moments during an update, and 80 times during adding and deleting, on PostgreSQL, MariaDB and Aria: what was reported was true each time. Not tried: a line gone silent rather than cut, the 50 ms slow line, records near the 16 MB undo limit, a user without the right to write.


## M8: changing data in the window (2026-12-26)

The writer of M7 sits behind `TDataSource` (`StartChange`, `StartAdd`, `StartDelete`, `StartUndo`, `TakeReport`); a database is written by a thread of its own (`uWriteWorker`), the sample shop in memory.
The record with unsaved changes (`uEdit`) belongs to the program, not to the connection, so it stays when the line goes or a save is refused.

Decided:

* **A database is looked at only, until "Allow changes..." is chosen** for it; the choice is kept in mkdata's own settings, not in the list shared with mkcalc. The sample shop can be changed from the start.
* Saved on leaving the row, by Ctrl+S, and before anything that changes what is looked at (which then happens). A refused save keeps the change and puts the cursor back.
* **Ctrl+N is "new record"** (DESIGN); "Add a database" moved to Ctrl+Shift+N.
* An empty field stores an empty text in a text column and NULL elsewhere; Ctrl+0 is NULL anywhere it is allowed.
* A foreign key is chosen from a list with a find field, not typed, where the link leads to a unique target.
* A long text, or one asked for with "Several lines...", gets a taller box. A PostgreSQL `text` column alone does not: many hold names and phone numbers.
* After a save the rows are read again only if a changed column leads to a related column in the view; otherwise the row is patched in place. The cursor stays where the person is.
* A new record that the database does not number needs its number typed; the form says "needs a value".

Short of DESIGN:

* The delete question counts, for each link to the table (declared or accepted), the records that point at those chosen, and says whether the database will delete them, empty the column, refuse,
  or leave them pointing at nothing. Only the first level is counted; a cascade going further is said in words. Delete waits for the counts. Links from tables not in the catalogue are not seen.
* No "no transactions" note for Aria and MyISAM; no `has_table_privilege` check (the server's refusal is shown); no warning beforehand that a record over 16 MB has no undo (it is said after).
* Bytes (binary columns) cannot be changed. There is no new row at the end of the grid; a new record has its form.
* The connection's colour strip is not built.

Tested by the window's self test through keys and clicks, on the sample shop, PostgreSQL and MariaDB at both window sizes. "Someone else" there is a second database connection, not a second running mkdata,
and "the line is lost" is the server ending the connections, not a silent line (M7's tests cut lines during writes). Closing the window with an unsaved change asks first; that question is not tested by machine.

## M9: release 0.1.0 (2026-12-26)

* Help is one sheet in the program (`gui/uHelp.pas`): a button on the first screen, the Help menu, F1. It stays open beside the window. About is mkgui's.
* Man page `docs/mkdata.1`; menu entry opens SQLite files too.
* The sample shop is compiled into the program, so the package needs no data files.
* Public at https://github.com/mythicalkingdom/mkdata since 2026-12-26, GPL-3.0-or-later; releases carry the `.deb`.
* "Linux only": built and tried on Debian 13 (amd64). Other distributions are not tried.
* 0.1.1 (2026-12-27): tabs; releases also carry the Windows `setup.exe`.
* 0.1.2 (2026-12-27): in 0.1.0 and 0.1.1 a database clicked in the list could open with its host, database and user lost (PostgreSQL then said the login name's role does not exist) or stop with an access violation: `StartOpen` held a reference into the list, which closing the database before read anew. The self test had listed saved databases and never opened one by clicking; it does now.

## Windows (2026-12-26)

An installer is built on Linux (`make installer`, [installer/README.md](../installer/README.md)).

Tried on **Windows 11** (a virtual machine, 2026-12-26): silent install for one user, the window's self test (without its database part), no console window, and the database tests of `tests/` and mkdb against throwaway PostgreSQL, MariaDB and SQLite with the installed libraries (all but `sqlwrite_test`'s three comparisons with command line clients).

The program is a windowed one (no console opens beside it); Free Pascal would show what it writes in a message box, so `mkdata.lpr` reopens the output. The window opens no larger than the screen.

Decided:

* The program looks for its libraries beside itself; the installer brings them, taken from their makers' downloads with checksums (`tools/get-win64-dlls.sh`): SQLite from sqlite.org, `libpq` from EDB, MariaDB's from the MariaDB server zip.
  The `sqlite3.dll` files that came with two Python installs under Wine crashed; the official one works.
* Passwords go to the Windows Credential Manager (`uKeyring`), per user, on this machine only.
* The mark for "not saved" is `*`, not ✎, which Wine's fonts do not have.
* Installed for the current user by default. Unsigned, so SmartScreen warns.

Found and fixed in mkdb (Linux was not affected):

* C's `unsigned long` is 32 bits on 64 bit Windows: the MariaDB declarations took 64, and opening crashed.
* Free Pascal there writes a Double with 15 digits at most, so SQLite decimals lost their last digits; the C library writes and reads them now.
* Two first PostgreSQL connections made at the same moment ended the program from inside `libpq`: until one has connected, they now go one at a time. Not known whether real Windows does this too.

Short of Linux:

* A silently dead MariaDB connection is not noticed quickly (the socket settings are Linux only).
* The window's self test skips its database part (it compares with `psql`, `sqlite3` and the python tools); the database tests of `tests/` were run against throwaway servers from Wine instead. `sqlwrite_test`'s three comparisons with the command line clients cannot run there.

Not tried: TLS, MariaDB's newer login plugins, Credential Manager's own window, a high-DPI screen, installing for all users, upgrading over an installed version.

## Tabs (2026-12-26)

A tab holds a database, a table of it, and everything chosen about how it is shown. Asked for by the owner: two tables, or two databases, at a time; and a right click on a table to open it in a new tab.

Decided:

* The tabs stand beside the menu, so the rows lose no height. "+ New tab" is there whenever a database is open: the right click is a second way, not the only one.
* A new tab is the start screen, which offers the databases open in other tabs again with one click.
* Each tab has its own connection. The password that opened a database is kept in memory for this, and nowhere else.
* A record with changes is saved when its tab is left, as when its row is left. If it cannot be saved, the tab stays.
* Coming back to a tab: its rows are read again if anything was saved since; the choices about links, saved views and whether changes are allowed are taken as they are kept now.
* Each tab of the made-up sample shop is a copy of its own: a change in one is not seen in another.
* A tab is dragged to another place (asked for 2026-12-27), with the grip dots and drop mark of the sort list. They show from two tabs on. Let go off the tab bar and nothing moves.

Not done: tabs are not remembered over a restart ("Continue where you were" opens the one last looked at); a tab that is not shown does not notice a lost connection until it is shown.

## Group by, and the list of values (0.1.3, 2026-12-27)

Asked for by the owner.

* **A view of its own**, "Group", beside Table, Record and Definition. The table keeps its rule, one line per record; grouping is never a side effect of adding a column.
* Up to three columns: the table's own, and related ones that are shown in it. Beside the number of rows: total, average, smallest, largest of a column. A heading sorts. A click on a line shows its rows in the table, as filters; Back returns.
* Filters and the find box apply before grouping. The SQL line shows the statement. At most 1,000 groups are shown, and it is said.
* The grouping is part of the view: it is kept in saved views, tabs and "Back".
* **Dates** are grouped by month to begin with; year, day, or the value as it is are one click away. A column holds dates when its type begins with `date`, `timestamp` or `datetime` (inside mkdata a timestamp is otherwise a text). The groups are made with `to_char` / `date_format` / `strftime`; a click on one filters by a **range**, from its first day up to the first day after it, which can use an index and takes in the last day to its last minute. That filter stands beside one already on the column, not in its place. For `timestamp with time zone` the month is the one in the session's zone, as the rows show it.
* Not done: by week or quarter, and conditions on the groups (HAVING).
* **The list to tick** for a filter already appeared by itself for a column with 50 or fewer values. Telling whether there are few means reading the rows, and a limit does not shorten that without an index, so it is now given up after 3 seconds and the value is typed instead. A kind that cannot be grouped (PostgreSQL's `json`) used to be asked for again and again; now it is asked once.
* Fixed on the way: the average of a `real` or `double precision` column failed on PostgreSQL.


## Export to CSV or TSV (0.1.4, 2026-12-27)

* What is exported is what is shown: every row that matches (not only those loaded), the shown columns, related ones too, in the order of the screen; in Group, the groups. Not from Definition or the record's links.
* The button is at the right of the SQL line: the statement and the file say the same thing. Also File menu and Ctrl+E. The toolbar had no room (a second line of it cost the rows their 65 %).
* UTF-8 (with a byte-order mark on Windows, for Excel), the system's line endings. Text and titles are always quoted (the owner, 0.1.5), so an importer can tell text from numbers. Text means text, enum, set, json, uuid and types mkdb does not know, by the column's type; dates and times are not. Anything else is quoted only if it must be. NULL is nothing, an empty text `""`. TSV is quoted the same way.
* Yes and no are written `true` and `false`; bytes as `\x` and hexadecimal; everything else in the database's own notation.
* The rows are streamed on a connection of their own, so browsing goes on. The file is written as `name.part` and renamed when whole: stopping (Esc) or failing leaves an older file as it was. Closing the tab stops it.
* **Formulas are not guarded against.** A text beginning with `=`, `+`, `-` or `@` may be run as a formula by a spreadsheet program. Marking such values would change data (telephone numbers begin with `+`). Decided by the owner (2026-12-27): values are kept as they are; reading one as text is for the importing side.
* FPC 3.2.2 crashes (internal error 2011010304) on `Insert` into a dynamic array of a record's field from a nested procedure here; `SetLength` is used instead.

## Calculated columns (2026-12-27)

* A formula is typed, with buttons for the columns and functions; mkdata reads it itself (`uCalc`) and writes SQL for each database, or works it out for the made-up shop. What was typed never reaches a database as it stands, a formula means the same in all of them, and a mistake is said in plain words while typing.
* A calculated column belongs to the view (`TColRef.Formula`), not to the database. In the SQL it is one more column of the statement, so filters, sorting, groups, totals and export need nothing of their own.
* Linked records: `customer.name` one way; `sum / avg / min / max / count` where several are linked. Only a column inside them: `sum(order_lines.quantity * price)` is not read.
* Chosen here: `/` never divides whole numbers, gives four places, and NULL by zero; SQLite's sums are rounded to ten places (binary fractions); `concat()` takes NULL for nothing, `||` gives NULL; `+` does not join texts.
* Not yet: aggregates of expressions (`sum(lines.quantity * price)`). `upper`/`lower` on SQLite change only unaccented letters.
* A page of rows sorted by a calculated column is found by counting (as for MariaDB's odd types), since a worked-out number sent back might not come out equal.
* In `{$mode objfpc}` a function's own name without `()` is its result, not a call: a recursive call needs the parentheses.

### Functions (2026-12-27)

* The owner: users are fairly technical but not everyday SQL users, and people who use several languages forget what SQL calls a thing. Also asked: JSON values from PostgreSQL.
* One catalog (`uCalcFuncs`) holds each function's name, parameters, words to find it by, SQL for each database and working-out for the made-up shop. `tests/calccases.inc` is run against the shop and all three databases, so they are held to the same results.
* Names from elsewhere are taken as they are only where meaning and order are the same (`len`, `substring`, `ifnull`, `iif`). `datediff`, `date_add`, `int`, `indexof` are only found by search: their order, rounding or starting number differ between languages.
* `json()` gives text (objects and arrays as JSON); `number()` makes a number of it, NULL if it is not one. `->` and `->>` are read as `json()`. A SQLite text that is not JSON gives NULL; PostgreSQL and MariaDB say what is wrong.
* `split_part` is the one function SQLite lacks. `add_days` and date `+`, `-` give a date without the time.
* The text in the formula box is written back only when the tab changes: writing it on every redraw let a late key event undo typing (found by typing with xdotool; the self test sets the text whole and did not see it).

## Less on screen (0.1.6, 2026-12-28)

* The owner: "everything visible" was overstated; too much on screen makes things hard to find. A function stays visible, its variations sit behind it.
* Columns, Filter and Sort are one button each, with a drop-down that stays open until a press elsewhere or Esc. Columns has two lists, shown (dragged to reorder) and to add (one to a line): ticks would not do for tables of several dozen columns.
* A filter or sort in use lights its button and counts; what it is, is in the drop-down and in the tip over the button. No lines are spent on it.
* The line and buttons under the rows are gone: right click on a cell (only, not, copy, change, NULL, open), the tip over a cell (type, whole value, where a link leads), Edit menu. A line appears there only for a warning or an unsaved value, and a warning is bold on a red band.
* A double click opens the record (it used to edit). Changing: type, F2, the right click menu, or in the record.
* "Allow changes…" is an amber "Read only" button, also where nothing can be written at all; its tip says why.
* Save record and Give up changes stand beside Export, only while something waits. New and delete are in the Record menu; Refresh and Look only in View.
* Taking a filter away is two steps now (was one, A10), and "only rows with this value" two (right click, choose).
* The tip is drawn by mkdata (the system's hint cut long lines off). The drop-downs are controls over the grid, shut by an input handler of the application.
* Windows gives the keys to the first box ("find table") when the control that had them is hidden, and also when nothing has them: in the record view Ctrl+Delete and Ctrl+Z then did nothing. Whatever is about to be hidden hands the focus to the grid or the toolbar first (`LetGo`). Linux does not show this; the self test found it on Windows.
* Filter and Sort are laid out as Columns is (2026-12-28, the owner): title and ×, what is in effect on the left, one to a line, a divider, what to add on the right. Their Close buttons are gone.
