# mkdata: plan of work

What is built is described in [DESIGN.md](DESIGN.md). Each milestone ends with something that can be tried. Figures are targets, not measurements. PostgreSQL comes first throughout.

## Milestones

### Step 1: looking

**M0. Skeleton.** Repository, Makefile with the targets of mkcalc (`test`, `gui`, `install`, `deb`, `clean`), submodule mkgui, `gui/uVersion.pas`, an empty window, `--selftest [--shot file.png]`, `tools/testdb.sh` and `tools/slowline` (see Tests).
* Done when `make test` passes headless on a fresh clone with submodules, and `tools/testdb.sh` starts and removes a PostgreSQL server.

**M1. The window on made-up data.** `TDataSource`, `TView`, `TMemSource` with a small part of the sample shop in memory, and on it the real screens: start, table, filters, related columns, suggested links, record, a table's definition, going there and back, and the SQL strip. No database.
* The riskiest question is whether the program is easy to approach, so it is asked first, while a change is cheap.
* The script that makes the sample shop is written here; the SQLite file follows in M2.
* Done when A1, A3 to A8, A10, A11 and A13 and V1 to V8 of DESIGN section 2 pass, and **round 1 with people** is done and what stood in the way has been changed.
* A2 (open the last view) and A9 (keep a named view) wait for M4, which brings named views; until then "Save view" is in its place, grey, with the reason (V4). A12 (see the SQL) waits for M3: the source in memory has no SQL, so the strip is in its place, at its real height, and says so. At M1, V1 covers only the tasks that M1 passes.

**M2. mkdb with PostgreSQL and SQLite.** New repository: `uDbTypes`, `uSqlText`, `uDbSession`, `uDbPg`, `uDbLite`. mkcalc and mksheet are not touched.
* Done when: wrong and right password; many statements on one session; every type of DESIGN section 6 comes back with its exact text (`9007199254740993`, `0.10`, NULL and `''` apart); a query is cancelled from another thread within a second
  and the session still works; two threads connect for the first time at the same moment; a write on a read-only session is refused; error class, code and constraint are right; a dead line is noticed within a minute.

**M3. Browsing real tables.** `uDbCatalog`, `uSqlSource`, `uSqlBrowse` for single tables, `uRowCache`, `uDataWorker`, connections and passwords, reconnecting, the SQL strip and the definition from real tables. A usable PostgreSQL and SQLite browser.
* Done when a table of 1,000,000 rows is walked forwards, backwards and by random jumps, in orders with duplicates, NULLs and mixed directions, and every row is seen exactly once; the window never stops for more than 100 ms while a slow query runs, and Esc stops
  it; at 50 ms delay the first rows show within 1 second; the line is cut and restored while browsing, and nothing on the screen is lost; A12 and A13 pass, the SQL in the strip run by `psql` or `sqlite3` gives the same rows, and the definition agrees with what those programs say of the table.

**M4. Related information.** `uLinks`, related columns, numbers, going there and back, suggested links and their check, linking by hand, all links in one list, named views, the SQL of related columns and filters. Declared links first, then suggested ones; both belong to this milestone, as some of the owner's databases do not declare theirs. **Step 1 is complete for PostgreSQL and SQLite.**
* Done when, on made-up tables with awkward cases (lines without a relative, two links to one table, a table that points at itself, compound keys, go-between tables, no declared links, a target that is not unique):
  * for every column that can be added, **the lines and their number are the same before and after**, checked by machine over all of them;
  * two totals from two different relatives equal those counted one by one;
  * sorting and filtering by related columns pages through every line exactly once;
  * a saved view opens again in a new run, also with one of its columns gone;
  * the SQL shown, run by `psql` or `sqlite3`, gives the same rows;
  * in the sample shop with **all its foreign keys taken away**, the links that names can give are suggested again, the false one (`returns.code`) is marked as not fitting the data, and none is used without a click;
  * on the owner's own databases without declared keys, the owner looks through the suggestions; the rules for names are adjusted to what was missed;
  * A1 to A13 and V1 to V8 pass on the sample shop and on PostgreSQL, and **round 2 with people** is done. Then it is used on real data for a while before step 2.

**M5. MariaDB, reading.** `uDbMy` in mkdb, the third dialect. **Step 1 is complete.**
* Done when the source tests of M3 and M4 pass on MariaDB; tables without foreign keys (Aria, MyISAM) get their suggested links.

### Between the steps

**M6. mkcalc moves to mkdb.** See below. It waits for M5, when mkdb has all three databases and has settled.

### Step 2: changing

**M7. Writing, without a window.** `uSqlWrite`, `uDataUndo`; PostgreSQL first, then SQLite, then MariaDB (InnoDB and Aria).
* Done when: update, insert, delete, change of a key; a conflict is noticed when only letter case, a trailing space or a decimal changed; every constraint class gives its message; a trigger's change is shown; undo and redo, and the cases where undo must refuse; a
  statement that would match 0 or 2 rows is rolled back; the line is cut before, during and after `COMMIT`, a hundred times at random moments, and what mkdata says about the save is true each time (on MariaDB "I do not know" is allowed where DESIGN section 11 says so).

**M8. Editing in the window.** Grid and form, choosing a relative, new record, delete, NULL, long text, conflict window, undo. **Step 2 is complete.**
* Done when the self test edits through the keyboard; a failed save keeps the edit and the cursor; an unsaved edit survives a lost connection; two running programs that edit the same record show the conflict; V1 to V8 pass for the editing tools too, and **round 3 with people** is done.

**M9. Release.** Help, man page, menu entry, `.deb` with the sample shop, README. Linux only.

### After that

In the order the owner wants then: step 3; step 4 with export first; DBF reading and import ([DBF.md](DBF.md)); Windows.

## Moving the shared database code (M6)

Today `uQuery`, `uQueryPg`, `uQueryMy`, `uQuerySqlite` and `uCatalog` live in mksheet and mix three things: talking to a database, SQL text, and spreadsheet cells. mkspread uses mksheet too but none of these units. The steps, each leaving everything passing:

1. **Before.** On mkcalc's mksheet (the newer one, see NOTES): run `make test` in mksheet and in mkcalc, with `MKSHEET_PGTEST` and `MKSHEET_MYTEST` set to the throwaway servers. Keep the output as the baseline.
2. Any database fix made in mksheet since M2 is brought into mkdb.
3. mksheet gets mkdb as a submodule (`MKDB ?= mkdb`, sibling override). Its Makefile and mkcalc's get one more unit path.
4. **The old units become thin.** `RunPostgres`, `RunMysql`, `RunSqlite`, `PrepareSql`, `CatalogSql`, `SqlName` and the rest keep their names, parameters and results. Inside, they open a read-only mkdb session, run one statement, turn
   `TDbValue` into `THelperValue` (with today's rules: 15 digits, dates as day numbers, "(binary, n bytes)"), and close. So **the existing tests stay as they are**: `query_test`, `querypg_test`, `querymy_test`, `catalog_test`, `querybuild_test`, and mkcalc's self test. They are the
   proof; a test that has to be edited is a sign that behaviour changed.
5. One unit at a time, SQLite first (its tests need no server), a commit for each.
6. mkcalc's `uDbConn` and `uKeyring` then use mkdb's, with mkcalc's own keyring schema name, or every saved password would be asked for again.
7. New test in mksheet: `insert`, `update`, `delete`, `drop`, `INTO OUTFILE` and a writing `WITH` are refused on all three.

What stays in mksheet: parameters from cells, filling a block, range names, `uQueryBuild`, the limit of 5,000 rows, and MariaDB's check of the first word, which guards SQL that people type. mkcalc stays read-only: it opens read-only sessions, and the writing code is not in mkdb. Going back is easy until step 6: the submodule pointer of mkcalc.

mkcalc's query builder is not changed by this. Later, a view made in mkdata could be handed to mkcalc as SQL, which may be the better answer to its builder (step 4).

## Tests

* **Unit tests** in `tests/*_test.pas`, plain fpc, each a program that counts its checks, as in mksheet.
* **One set of source tests for every source** (`tests/source_test.pas`), as mkdbf's `testabs.pas` does for the index formats: the same made-up tables, the same questions, the same answers. It runs on PostgreSQL, SQLite, MariaDB, **and on `TMemSource`**.
* **What keeps the interface honest**, now that DBF is not early: `TMemSource` has no SQL, names its rows by number, and lies in memory, so nothing about SQL can leak into the interface or the window unnoticed. SQLite is the second check: other types, other locks, no server. `TMemSource` can also be told to be slow, to fail, and to change under the
  user, which makes the window's self tests quick and repeatable.
* **Throwaway servers.** `tools/testdb.sh` makes a PostgreSQL cluster (`initdb`) and a MariaDB data folder (`mariadb-install-db`) in a temporary folder, reachable only on this machine, and removes them at the end. Both are installed here (17.12 and 11.8.9). The user's own servers are never used by tests. Without the programs these tests are
  skipped and say so. PostgreSQL 13 and MariaDB 10.6 in containers, by hand.
* **A slow and broken line.** `tools/slowline`, a small relay between the program and the test server that delays every packet, falls silent without closing (as a lost VPN does), or cuts the line at a chosen moment. It needs no rights on the system, unlike changing the network. The system still answers TCP keepalives for a silent relay, so the keepalive settings of DESIGN section 11 cannot be tested with it (NOTES, Not verified).
* **Counting round trips:** the relay counts them, and a test compares with the table in DESIGN section 11, so that chattiness does not creep in.
* **SQL text tests** need no server: paging, filter and link SQL for each dialect is compared with what is expected.
* **Hostile names and values:** tables and columns named `select`, `a"b`, `` a`b ``, `x; drop table y`, with spaces and umlauts; values with quotes, backslashes, `%`, `:name`, and all bytes in binary columns.
* **Two at once:** conflicts, locks and deadlocks with two sessions in one test program.
* **The window:** `mkdata --selftest --shot` under `xvfb-run`: steps (A), visibility (V), pictures in light and dark, at 1200 × 800 and 1000 × 700.
* **People:** see below.
* Test data is invented. No real names, hosts or passwords in the repository.

## Trying it with people

The testers are the owner, family and friends; perhaps some people at the small company the owner consults for, if they find it interesting. The plan holds without the last group.

**What they get:** the sample shop, never real business data, and nothing to set up. The company's people use the sample too; the company's own data is only for the owner's own trial. The first release is for Linux, and many of them will have another system, so sessions are at the owner's computer or over a shared screen. The picture round needs no program at all.

**A picture round, by mail or on paper, 5 minutes.** A picture of one window, and: What are you looking at? Is anything left out of this list? Can you change something here, and why not? Where would you click to see only the unpaid ones? To see the customer's phone number? This tests visibility directly (V3), can be done with anybody, and can begin with drawings before M1.

**Tasks, 15 minutes.** On paper, in everyday words that do not use the words on the buttons. The owner watches, does not help, and writes down the first click, where the person stopped, and what they expected.

| Round | When | Who | Tasks |
|---|---|---|---|
| 1 | M1 | owner, one or two others | find the shop's orders; see only those not paid; see each one's customer's phone number beside it; look at everything one customer has ordered and come back; see everything again |
| 2 | M4 | owner on the sample and on real databases; two or three others, at least one who has not seen it | for each customer, how many orders; which customer has the most; put the payments beside the orders (a suggested link); keep this list for tomorrow and find it again; say why one table cannot be changed |
| 3 | M8 | owner, two or three, at least one new | correct a phone number seen from an order; give an order another customer; add an order; take back a mistake |

**Good enough:** each task is done without help by all but one person, and nobody reads a wrong result as right. The second counts more: a slow start is a flaw, a misread total is a fault. Every stop leads to a change or a written reason. With so few people the numbers prove little; what they stumble over is what matters.

At the end one question, only to learn from: "What do you think *many-to-one* means here?" Nobody has to know. If tasks were done and the guess is about right, the wording teaches as it should.

Notes hold no names. Whoever has seen the program is no longer new to it, so not everybody is asked in round 1. The owner knows databases and the design, and so is the judge of real use, not of first sight.

## Risks

| Risk | What is done about it |
|---|---|
| It works but is not easy to approach, as happened with mkcalc's builder | the window comes first (M1), on made-up data; steps and visibility are tested by machine, and people try it at M1, M4 and M8; result live, no builder window |
| Showing everything makes a crowded window | V8 keeps room for the rows; rare things stay in menus; round 1 looks for it |
| Few testers, and most know the owner | pictures can go to anybody; what stops people counts, not scores |
| A related column changes the lines or gives a wrong total | the rule of DESIGN section 4, unique indexes decide, a test over every link |
| Counts and totals are slow (no index on the child's column, large tables) | after the page and on another connection; one statement a page; cancel; the panel names the missing index |
| Suggested links are wrong | marked as not declared, checked on the data first, used only after a click, never written to the database |
| The VPN drops in the middle of something | DESIGN section 11; the relay tests |
| Writing to real data with a fault in it | read-only by default; one record, whole key, exactly one row; M7 is tested without a window first |
| mkcalc breaks in the move, while it still needs testing itself | M6 comes late, adapters keep the interface, tests unchanged |
| mksheet and mkdb drift apart between M2 and M6 | database fixes in mksheet in that time are listed in NOTES and carried over |
| Connection poolers (pgbouncer) change sessions between transactions | session settings are sent after connecting; tried by hand once before release; otherwise a direct connection is asked for |
| Growing into an SQL workbench or a report designer | the non-goals in DESIGN section 1 |
