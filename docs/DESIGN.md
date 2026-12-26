# mkdata: design of steps 1 and 2

Revised 2026-12-25 after the owner's answers: PostgreSQL first, often over a VPN; the SQL always on screen; a table's definition one click away; easy to approach, which includes seeing what can be done; related tables done well; DBF later.
The reasons behind the choices, and what was found in the existing code, are in [NOTES.md](NOTES.md). The order of work is in
[PLAN.md](PLAN.md). DBF has its own short file, [DBF.md](DBF.md). Pascal below is the intended shape, not finished code.

Contents: [1 Scope](#1-scope) · [2 Easy to approach](#2-easy-to-approach) · [3 The screens](#3-the-screens) · [4 Related information](#4-related-information) ·
[5 Architecture](#5-architecture) · [6 Values and types](#6-values-and-types) · [7 The data source](#7-the-data-source) · [8 Paging and order](#8-paging-and-order) ·
[9 Search and filter](#9-search-and-filter) · [10 Threads and cancel](#10-threads-and-cancel) · [11 Slow and broken connections](#11-slow-and-broken-connections) ·
[12 Connections and passwords](#12-connections-and-passwords) · [13 Writing (step 2)](#13-writing-step-2) · [14 Safety](#14-safety) · [15 Later](#15-later)

## 1 Scope

**Databases, in this order:** PostgreSQL (13 or later; the one that matters most), MariaDB (10.6 or later), SQLite (files, and the test bed). DBF is a small later addition.

**Step 1, looking.** Connect; list tables and views; a table in a grid of any length; one record in a form; sort, filter, search; **columns from related tables, counts and totals of related
records, going from a record to its relatives and back**; named views that can be opened again; **the SQL of what is shown, always on screen**; **a table's full definition**. Nothing can be written.

**Step 2, changing.** Edit values in the grid and the form, choose a related record from a list, add and delete records, edit long text, undo. One record is saved at a time.

**Step 3, later.** A parent record with its child rows on the same screen, both editable. **Step 4, later.** Import and export.

**Not in steps 1 and 2:** typing SQL; creating or changing tables and indexes; free grouping ("sales per month and region", a pivot is mkcalc's work); combining unlike lists (union);
changing every shown record at once; import, export, printing; users and rights; editing database views; Windows (but see section 15).

## 2 Easy to approach

This is a goal like correctness, with tests. It has three parts: **few steps, everything visible, and words that can be used before they are learnt**. The models are Alpha Four and Adminer; what is taken from each, and why mkcalc's query builder missed it, is in NOTES.

### Principles

1. **Start from data, not from a question.** The first thing seen after choosing a table is its rows. There is never an empty window waiting for a query.
2. **What can be done is on the screen, with its name.** A menu, right-click, hint or key may repeat it, never be the only way to it.
3. **What is in force is on the screen**, in words, with the means to undo it beside it: filter, sort, columns from other tables, read-only.
4. **What cannot be done says why**, where one tried it, and what would help.
5. **Every choice shows its result at once.** No "run", no "preview", no OK button between a choice and the rows. If a choice is slow, the old rows stay until the new ones come.
6. **Say it and name it.** The plain words and the technical term stand together, with an example from the user's own rows. One can act on the words; the term is learnt by meeting it.
7. **Nothing can be spoiled by trying.** Back undoes every step of looking; connections start read-only.
8. **A choice never quietly changes what the rows are.** Adding a column never adds, repeats or drops rows (section 4).

Seldom used things may live in menus only: settings, light and dark, import of connections, renaming a link. None of the tasks below may need one.

### Words and terms together

There is no list of forbidden words and no beginner's mode. Names are those of the database (`customers`, `customer_id`), so what is on the screen matches what a colleague or the documentation calls it.

| On the screen | The term learnt | The example beside it |
|---|---|---|
| Filter (WHERE) | WHERE | paid = no |
| Sort (ORDER BY) | ORDER BY | ordered, newest first |
| foreign key: points to customers.id | foreign key | 102 is Birch Ltd |
| primary key | primary key | on the column's title in the record: "tells the rows apart" |
| ONE for each row · many-to-one | many-to-one | order 5012 → 102 Birch Ltd |
| SEVERAL for each row · one-to-many | one-to-many | order 5012 ← 3 rows |
| how many (COUNT), total (SUM) | aggregate functions | 3 |
| rows without one stay, with NULL | LEFT JOIN | in the SQL strip, beside the line that does it |
| NULL (no value) | NULL | in the record and the filter; just `NULL` in the grid |

* The words say what to do or what will happen; the term never stands alone at a place where a decision is made.
* Both stay for good. Text that vanishes after the first time helps nobody who comes back after a month.
* Help > Terms lists them all with the sample shop as the example. Nobody has to open it.

### Tests: steps, and what shows the way

Counted from the program's start, with a connection set up. A click is a click or a key; typing one value counts as one.

| | Task | At most | What is seen, and why one would click it |
|---|---|---|---|
| A1 | see the rows of a table | 2 | the databases as buttons, "Click a database to see its tables"; then the list of tables, and beside it "Choose a table to see its rows" |
| A2 | open the view used last time | 1 | "Continue where you were", by name |
| | *from a table on the screen:* | | |
| A3 | only rows with the value I am looking at | 2 | click the value; under the grid stands "[Only rows with 102]" |
| A4 | only rows that contain a text | 2 | the box "find in orders" |
| A5 | add the customer's phone to the orders | 3 | "[+ Columns, related tables]"; `customers`, "ONE for each row", with the name of this row's customer; `phone` with a box to tick |
| A6 | add the number of orders to the customers | 3 | the same button; `orders`, "SEVERAL for each row"; "how many (COUNT)" |
| A7 | from that number to those orders, and back | 1 and 1 | "12 ›" in the cell, and "[Open the 12 rows ›]" under the grid; then "‹ Back" |
| A8 | add something three tables away (the region's manager, on an order) | 5 | each related table shows the next: "▸ regions, through customers.region_id" |
| A9 | keep this as a named view | 2 | "Save view", a field for the name |
| A10 | take away a filter, a sort or a related table | 1 | the × on it |
| A11 | use a link the database does not declare | 3 | in the same panel "SUGGESTED", with how well it fits, "[Use this link]"; then its columns |
| A12 | see the SQL | 0 | it stands under the rows, small |
| A13 | see the definition of a table | 1 | "Definition", beside "Table" and "Record" |

A1 to A13 are counted by the self test, which works the real controls.

### Tests: visibility

"Visible" means: inside the window, not covered, not cut off, without hovering, right-clicking, opening a menu or scrolling. Checked at 1200 × 800 and 1000 × 700, light and dark.

| | Must hold | How it is tested |
|---|---|---|
| V1 | Before each step of A1 to A13, the thing to click is visible. (In a long list of tables or columns, scrolling or the find box is allowed) | the self test asks before every click, and fails otherwise |
| V2 | It carries words, not only a picture. Alone may stand: `×` on a named thing, `▾` in a named column, `›` in a cell; for `▾` and `›` the same is in words under the grid or in the panel | the self test: every tool has a text |
| V3 | One picture of the window answers: which database and table, what each row is, which filters, which sort, which columns come from elsewhere, can it be changed, and if not, why | the self test compares these lines with the view's real state; people are asked the questions with only the picture in front of them |
| V4 | An action that is not possible now stays in its place, grey, and its reason is visible at once or after one click on it | every action has a `WhyNot`; the test puts the window in each such state and looks for the text |
| V5 | Nothing is only in a menu, right-click, hint or key, apart from the short list of rare things | all actions are in one table (`uActions`); the test compares it with what is visible |
| V6 | A term at a place of decision has its plain words beside it | the table of terms names each place; pictures are looked over at each milestone |
| V7 | What does not fit says so: "+3 more" for filters, "▸ 9 more" for columns, a mark at the grid's edge when columns lie beyond | self test with 12 filters and 60 columns |
| V8 | The rows keep at least 65 % of the window's height at 1200 × 800 with the panel shut and two filters; the SQL strip does not count as rows | measured by the self test. Visibility must not end in twenty controls at once, which was mkcalc's trouble |

And: no modal window while looking at data, except the password and an error that stops everything; first rows on the screen within 1 second on a line with 50 ms delay (section 11).

**People decide.** Clicks and visible buttons can be counted and the program still be puzzling. PLAN, "Trying it with people", has three rounds.

### The sample shop

mkdata comes with a small invented shop as an SQLite file. It needs no server, holds nobody's real data, and is what testers, the help and the self tests use. "Open the sample shop" on the start screen makes a copy in the user's data folder; Help > Start the Sample Afresh makes a new one. So in step 2 everything can be tried on it, deleting too; the copy allows changes from the start.

| In it | For |
|---|---|
| customers, orders, order_lines, products, regions, employees, all with declared foreign keys | the ordinary case |
| orders with a billing and a shipping address; employees with a manager | two links to one table; a table that points at itself |
| orders without a customer; customers without orders | that rows stay |
| payments.order_no, products.supplier_code: **not declared**, guessable by name | suggested links; two payments point at no order |
| deliveries.ref: **not declared**, a name that tells nothing | linking by hand |
| returns.code, named like suppliers.code but holding something else | a suggestion that the data contradicts |
| a table without a primary key, and a database view | read-only with a reason |

About 2,000 customers and 20,000 orders, made by a script from a fixed seed, so that every copy is the same and tests can know the answers.

## 3 The screens

The pictures show places and words, not exact sizes. `[ ]` is a button or a field.

### The look

The same as mkwrite and mkcalc, made the same way: mkgui's `TFlatMenuBar` (28 px), a tool row of `TFlatTool` on `Theme.Panel`, `TFlatTabs`, `TFlatGrid`, `TFlatStatus` (26 px), dialogs through `ThemeDialog`, `FlatField`, `FlatButton`. Warm
off-white, soft lines, one blue accent, rounded buttons, light and dark, Lato or the best font there is, all sizes through `S_`. No colours or fonts of its own. The LCL's plain lists and trees that mkcalc's
database windows use are avoided: they stand out.

One difference: mkcalc's tool rows are mostly pictures with hints. mkdata's tools have words, as there are few of them.

Everything around the grid (buttons, grey ones, ticks, rows that open, removable items such as "paid = no ×") is drawn by one widget of mkdata's own, `TPage` (`gui/uPage.pas`). The column titles with their ▾ are a frozen first row of `TFlatGrid`. So M1 needed nothing new in mkgui.

### Start

```
┌──────────────────────────────────────────────────────────────────────────────────────┐
│  File  Edit  View  Record  Help                                                      │
├──────────────────────────────────────────────────────────────────────────────────────┤
│                                                                                      │
│   YOUR DATABASES                          CONTINUE WHERE YOU WERE                    │
│   [ Shop              LIVE ]              [ Orders to ship    saved view · Shop  ]   │
│     PostgreSQL · 10.0.0.5                 [ customers         table · Shop       ]   │
│   [ Library                ]              [ loans             table · Library    ]   │
│     SQLite file · library.db                                                         │
│                                                                                      │
│   [ + Add a database ]  [ Open an SQLite file... ]                                   │
│                                                                                      │
│   NEW HERE?                                                                          │
│   [ Open the sample shop ]  invented data; nothing you do there can harm anything    │
│                                                                                      │
├──────────────────────────────────────────────────────────────────────────────────────┤
│  Click a database to see its tables                                                  │
└──────────────────────────────────────────────────────────────────────────────────────┘
```

"Add a database" asks for kind, server, database, user and password, tries them, and says what is wrong in words ("The server answers, but there is no database called shpo"). Below these stands "More: encryption (TLS), colour and label".
The name is filled in from the database. With no connection yet, this form and the sample shop are the start screen.

### A table

```
┌─────────────────────────────────────────────────────────────────────────────────────────────┐
│  File  Edit  View  Record  Help                                                             │
├─────────────────────────────────────────────────────────────────────────────────────────────┤
│  ‹ Back    [Table]  Record  Definition    Save view    Refresh     [ find in orders      ]  │
├─────────────────────────────────────────────────────────────────────────────────────────────┤
│  Shop  LIVE     │ Columns  orders: 5 of 9   customers: name ×   [+ Columns, related tables] │
│  [find table ]  │ Filter (WHERE)  paid = no ×   ordered this month ×   [+ Filter]           │
│  SAVED VIEWS    │ Sort (ORDER BY)  ordered, newest first ×                                  │
│   Orders to ship│----------------------------------------------------------------------     │
│  TABLES         │  id ▾   ordered ▾↓   customer_id ▾   customer › name ▾   total ▾  paid ▾  │
│   customers     │  5012   2026-12-22     102 ›         Birch Ltd           118.50   no      │
│  ▌orders        │  5009   2026-12-21     101 ›         Ames & Sons          40.00   no      │
│   order_lines   │  4998   2026-12-19    NULL           NULL                910.00   no      │
│   products      │                                                                           │
│  VIEWS          │----------------------------------------------------------------------     │
│   stock_value   │ customer_id = 102   foreign key: points to customers.id                   │
│                 │ [Only rows with 102]  [Not 102]  [Open customers 102: Birch Ltd ›]        │
│                 │----------------------------------------------------------------------     │
│                 │ SQL  select o.id, o.ordered, o.customer_id, c.name, o.total, o.paid       │
│                 │      from orders o left join customers c on c.id = o.customer_id          │
│                 │      where not o.paid and ...  order by o.ordered desc, o.id desc  [More] │
├─────────────────────────────────────────────────────────────────────────────────────────────┤
│  Row 1 of 37 in orders (6,210 without the filter)   READ-ONLY · this version only looks     │
└─────────────────────────────────────────────────────────────────────────────────────────────┘
```

* **Above the rows: what is shown.** Three lines, columns, filter, sort, each with what is in force and the button for more ("+ Columns, related tables", "+ Filter", "+ Sort"); the name at the start of a line does the same as its button. "+ Sort" adds a column to sort within the ones there. Nothing in force reads "Filter (WHERE): none, all rows shown   [+ Filter]". Filter and sort share a line when there is room.
* **Under the rows: what can be done with the value one is on.** The first cell is selected on opening, so this is never empty and shows from the start that values can be clicked. It holds what a right-click would. On an ordinary value: "[Only rows with ...] [Not ...] [Copy]"; on a long text also "[Show all]"; on a count "[Open the 12 rows ›]".
* **Below that: the SQL of what is shown**, without asking for it. Small and in the muted colour, so that it does not compete with the rows. See "The SQL behind it".
* **At the bottom: where one is, and whether it can be changed**, always with the reason.
* A foreign key shows its number with ›. The name behind it is offered as an ordinary column of the related table. When a table is opened for the first time, that one column is added for up to three foreign keys, and stands in the Columns line like any other, with its ×. So the first thing seen of a related table is already an example of it. Which column is "the name" is
  guessed (name, title, label, description, code, else the first text column) and can be changed in the panel.
* A column from elsewhere is titled with its way, `customer › name`, and has a slightly different ground.
* The list of tables is grouped by schema: the usual one under TABLES and VIEWS, each other under its name, with plain table names. Elsewhere a table shows its schema only when another has the same name; the SQL always does.
* A title sorts when clicked, **added after the sorts already there**: upwards, then downwards, then out again, leaving the others. ↓ shows it, numbered when there are several, and the Sort line says it; "Clear sort" there takes all away. With several, each has a grip and is dragged along that line to change which sorts first. ▾ opens sort, filter by this column, hide. Drag to move.
* No value shows as a faint `NULL`, an empty text as nothing.
* Schemas are headings in the list; the usual one is just "Tables". Tabs appear above when more than one table is open.

### One record

```
┌───────────────────────────────────────────────────────────────────────────────────────────┐
│  ‹ Back    Table  [Record]  Definition    Save view    Refresh        ‹ Previous   Next › │
│  customers › 102 Birch Ltd                                      row 2 of 2,516            │
│  Filter (WHERE)  none, all rows shown   [+ Filter]                                        │
├───────────────────────────────────────────────────────────────────────────────────────────┤
│                                                                                           │
│  id          102   primary key: tells the rows apart                                      │
│  name        Birch Ltd                 RELATED TABLES                                     │
│  region_id   3 north  [Open ›]         orders      SEVERAL (one-to-many)   12  [Open ›]   │
│  phone       NULL (no value)           invoices    SEVERAL (one-to-many)    9  [Open ›]   │
│  since       2019-04-02                contacts    SEVERAL (one-to-many)    2  [Open ›]   │
│  notes       Prefers deliveries        employees   ONE (many-to-one)      Lee  [Open ›]   │
│              before noon. ...                                                             │
│              [Show all]                SUGGESTED, not declared in the database            │
│                                        payments, by payments.cust_no   [Look at this link]│
│                                                                                           │
└───────────────────────────────────────────────────────────────────────────────────────────┘
```

One column of labels and fields (two on a wide window), long text in a taller box, related tables with their numbers at the side. The numbers arrive after the record; it never waits for them. In step 3 a related table opens in place.
The filter in force stays visible here too, as Previous and Next follow it.

### Filtering

"[+ Filter]" asks for the column (a list, with the usual find box); ▾ > Filter and a click on an existing filter come straight to this, which opens under the filter line and pushes the rows down:

```
┌────────────────────────────────────────────────────────────────────────────────────────────┐
│  Filter (WHERE)   region › name = north ×    [+ Filter]           988 of 2,516 rows        │
├────────────────────────────────────────────────────────────────────────────────────────────┤
│  region › name   [ is one of              ⌄ ]        also: is not, contains, starts with,  │
│                                                      more than, between, is NULL ...       │
│  [type to find a value     ]                                                               │
│   ☑ north      988       ☐ west       310                                                  │
│   ☐ south    1,204       ☐ NULL        14   no value filled in                             │
│                                                                           [Close]          │
└────────────────────────────────────────────────────────────────────────────────────────────┘
```

The rows follow each tick. The operators are words, with the sign where it is well known: "more than (>)", "is NULL (no value)". The list of values shows at most 50, with their numbers; when it takes over 2 seconds the field for typing stands alone and says "too many rows to list the values".
A date column offers today, this week, this month, this year, before and after. All filters must hold; between two of them stands "and".

### Adding related columns

"[+ Columns, related tables]" opens a panel at the right. The grid stays beside it and **changes with each tick**; the example rows in the panel follow the row one is on.

```
┌────────────────────────────────────────────────────────────────┐
│  COLUMNS AND RELATED TABLES                                 ×  │
│  [ find a column in any table                             ]    │
├────────────────────────────────────────────────────────────────┤
│  orders   this table                                           │
│    ☑ ordered   ☑ total   ☐ note   ▸ 6 more                     │
│                                                                │
│  customers   ONE for each row                      many-to-one │
│    order 5012 → 102 Birch Ltd                                  │
│    foreign key orders.customer_id → customers.id               │
│    ☑ name   ☐ phone   ▸ 9 more                                 │
│    ▸ regions, through customers.region_id                      │
│                                                                │
│  order_lines   SEVERAL for each row                one-to-many │
│    order 5012 ← 3 rows, so shown as one number:                │
│    ☐ how many (COUNT)     ☐ total of quantity (SUM)            │
│    ▸ average, smallest, largest      [Open the 3 rows ›]       │
│                                                                │
│  SUGGESTED   not declared in the database; judged by name      │
│    payments, by payments.order_no = orders.id                  │
│    998 of 1,000 payments tried have such an order              │
│    [Use this link]   [Not related]                             │
├────────────────────────────────────────────────────────────────┤
│  [Link another table...]   [All links of this database...]     │
└────────────────────────────────────────────────────────────────┘
```

* Related tables stand open when there are four or fewer, else shut with their first line only ("customers   ONE for each row   ▸").
* "Find a column" searches everything within two steps, so "phone" finds it under `customers` without knowing where it is.
* Suggested links always have their own heading, also beside declared ones. A database that declares none says so at the top: "This database declares no foreign keys. mkdata suggests links from names and checks them against the data."
* No related tables at all: "No links from or to `log` are declared, and none could be guessed. [Link another table...]"

### When something is not possible

| | Seen |
|---|---|
| step 1 | READ-ONLY · this version only looks |
| the connection is set so | READ-ONLY · this connection is set to look only  [Allow changes...] |
| no primary key | READ-ONLY · no primary key: nothing tells two equal rows apart |
| the user's rights | READ-ONLY · the user shop_reader may not change this table |
| a database view | READ-ONLY · a view, made from other tables |
| a value of a related table (step 2) | under the grid: "This phone belongs to customers 102, which has 12 orders. [Open it to change it ›]" |
| a total of a table without numbers | "no number columns, so no total" in place of the box |
| a slow count | "counting ... order_lines.order_id has no index, this can take long  [Stop]" |
| no connection | the strip of section 11 |

A grey button, when clicked, puts its reason under the grid ("Previous: this is the first row").

### The SQL behind it

It is always there, under the rows, without being asked for (owner, 2026-12-25). It is kept out of the way by its looks: a smaller size, the muted colour, the panel ground, and one line. What does not fit ends in "[More]", which makes the strip taller, to this; its top edge can also be dragged. The height is remembered. It cannot be closed.

```
┌──────────────────────────────────────────────────────────────────────────────────────────┐
│  SQL FOR WHAT YOU SEE                                                  [Copy]   ×        │
├──────────────────────────────────────────────────────────────────────────────────────────┤
│  select o.id, o.ordered, o.customer_id, c.name, ...     Columns                          │
│  from orders o                                                                           │
│  left join customers c on c.id = o.customer_id          customers: one for each row;     │
│                                                         rows without one stay, with NULL │
│  where not o.paid and ...                               Filter                           │
│  order by o.ordered desc, o.id desc                     Sort (id settles ties)           │
└──────────────────────────────────────────────────────────────────────────────────────────┘
```

The right side ties each line to what is on the screen; it is there when the strip is made taller. Clicking a filter or a related table above marks its line here. So whoever is curious learns SQL from their own data, and whoever is not can pass over it. In the record it shows the statement for the record. "[Copy]" is in the strip at either height.

### The definition of a table

"Definition", beside "Table" and "Record", shows what the database knows about the table, as Adminer does. Many databases are not documented, so this is often how one finds which column is needed, without scrolling sideways through the data.

```
┌───────────────────────────────────────────────────────────────────────────────────────────┐
│  ‹ Back    Table  Record  [Definition]    Save view    Refresh     [ find a column      ] │
│  customers   table   about 2,516 rows                                                     │
├───────────────────────────────────────────────────────────────────────────────────────────┤
│  COLUMNS                                                                                  │
│  name        type          NULL        default    comment          in row 2 (102)         │
│  id          integer       not NULL    automatic  primary key      102                    │
│  name        varchar(80)   not NULL                                Birch Ltd              │
│  region_id   integer       may be NULL            → regions.id     3                      │
│  phone       varchar(30)   may be NULL            office number    NULL                   │
│  since       date          may be NULL                             2019-04-02             │
│                                                                                           │
│  KEYS AND INDEXES                                                                         │
│  primary key (id)      unique (name)      index (region_id)                               │
│  POINTS TO (foreign keys)          region_id → regions.id                                 │
│  POINTED TO BY                     orders.customer_id    invoices.customer_id             │
│  CHECKS AND TRIGGERS               none                                                   │
└───────────────────────────────────────────────────────────────────────────────────────────┘
```

* The columns are listed downwards with their types, so that they are all seen at once and can be searched. "in row ..." gives each column's value in the row one came from, or the first: a look at the data without scrolling sideways.
* A table named under "points to" or "pointed to by" is a link to its definition; Back returns.
* For a database view, the SQL that makes it is shown too.
* It only shows. Changing tables is not in mkdata (section 1).
* What it needs beyond browsing (comments, checks, triggers, the text of a view) is read when the definition is first opened.

### Step 2 on the same screens

New record, Delete, Undo and, while a record has unsaved changes, "Save record" and "Give up changes" are tools with words. The status line then reads "Changes allowed · saved when you leave the row".

### Keys

They repeat what is on the screen. Menus show them.

| Key | Does | Key | Does |
|---|---|---|---|
| Alt+Left, Backspace outside a field | back | F2 | edit the cell (step 2) |
| Enter on a foreign key or a count | open it | Ctrl+N | new record (step 2) |
| F8 | table or record | Ctrl+Delete | delete records (step 2) |
| F5 | refresh | Ctrl+S | save the record now (step 2) |
| Ctrl+F | the find box | Ctrl+Z, Ctrl+Y | undo, redo (step 2) |
| F3 | next hit | Esc | give up an edit; stop a slow request |
| Ctrl+G | go to a row | Ctrl+0 | NULL (step 2) |

They follow mkcalc, not xbrowse (F2 edits a cell there).

What is remembered: settings in `mkdata.ini` through mkgui's `GetSetting`; per table the columns, widths and order, and all named views, in the SQLite file `~/.config/mkdata/mkdata.sqlite`. Filters
are kept in named views only, so that a table never opens with a forgotten one.

## 4 Related information

This is what the program should do better than the others.

### The idea: you stand in a table and look around

A view always has **one table it is about**: "one line for each order". Everything else is hung onto those lines. That gives the rule that makes it safe:

> **Adding a column never changes which lines there are, nor how many.**

Two kinds of relatives follow from it:

| From the line, there is | Shown as | Example, on orders |
|---|---|---|
| **one** (or none) | its columns, as if they were here | the customer's phone; that customer's region's name |
| **several** | a number that sums them up: how many, total, average, smallest, largest | how many lines; total of quantity; latest payment date |

* An order without a customer stays, with NULL (a `LEFT JOIN`). To drop such lines is a **filter** ("customers: has one / has none"), visible above the grid, never a side effect.
* Several relatives never repeat the line. So the total of payments and the total of lines can stand side by side and both are right. (Joined the simple way, they multiply each other.)
* **To see the several themselves**: click the number. Or **"[One row for each order_lines row]"** beside it in the panel: a new view about *lines*, with the order's columns brought along. That is the full join of the two
  tables, said the other way round, and it is again a view with one table it is about.

### Going there and back

› on a linked cell opens that one record; › on a number opens those rows, with the way there shown above: `customers › 102 Birch Ltd › orders (12)`. Back returns to the same row, columns and scroll place. This is
Alpha Four's Zoom and Un-zoom, and xbrowse's drill-down.

### Links

```pascal
type
  TLinkOrigin = (loDeclared, loUser, loSuggested, loRejected);   { rejected: "Not related", not suggested again }
  TLink = record
    FromTable, ToTable: TTableRef;           { orders, customers }
    FromCols, ToCols: array of string;       { customer_id, id; more than one for a compound key }
    ToUnique: Boolean;                       { a unique index covers ToCols: at most one on that side }
    FromUnique: Boolean;                     { then both ways lead to one }
    FromIndexed: Boolean;                    { counting is quick }
    NameTo, NameFrom: string;                { "customer" seen from orders, "orders" seen from customers }
    Origin: TLinkOrigin;
  end;
```

**Whether a link leads to one or to several is read from the unique indexes, never guessed.** A link to columns that are not unique is "several" both ways. This is what the rule above rests on.

**Names.** A heading in the panel is the table's own name. In column titles, and wherever a table is linked twice, the link is named from its column: `customer_id` gives `customer`, `billing_address_id` gives `billing_address`. So **two links to one table** read "addresses, as billing_address" and "addresses, as shipping_address", and from the
address "orders, by billing_address_id" and "orders, by shipping_address_id". A table that points at itself: "employees, as manager", and the other way "employees, by manager_id". A name can be changed; it is remembered. The columns that make the link always stand below the name.

**Several steps.** First any number of "one" steps: order › customer › region › name. Then any number of "several" steps, ending in a number: region › customers › orders › how many. That cannot count an order twice, because each order has one customer and each customer
one region. A link that is "several" both ways could, so it is only offered as the last step. The panel opens step by step, and does not offer the way straight back.

**Many to many.** A table that holds little but two links (`order_id, product_id`) is a go-between: the panel shows "Products (through lines)" next to "Lines". How many (each product counted once), and going there, work in step 1.

### Links the database does not declare

Most of the owner's databases declare their foreign keys, "but certainly not all". So declared links come first and are used without asking, and **suggesting the missing ones is part of step 1, not an extra**: M4 is not finished without it. A database may also declare some and not others, so suggestions are looked for in every database.

1. **By name.** A column named as a table, or as a table plus `id`, `no`, `nr`, `num`, `code` or `key` (singular or plural, any case, with or without `_`), or named just like another table's unique column (`supplier_code`), with a type that fits, and not already part of a declared link. This needs only the catalogue, so it is ready when the panel opens, in both directions.
2. **By the data.** Up to 1,000 different values are looked up in the other table, in the background and for 2 seconds at most, and the result stands beside the suggestion before anyone decides: "998 of 1,000 payments tried have such an order". The best stand first. Under half is shown last, as "the names fit, the data does not". Not tried in time: "not checked".
3. **The user decides**: "[Use this link]" or "[Not related]". Both are remembered for that database, on this computer. Nothing is written into the database. A suggestion is never used by itself, because a wrong link shows wrong data that looks right.
4. **"Link another table..."** does it by hand: which table, which column here, which there, with example values of both and the same check. Several columns are possible. Types that do not fit are greyed with the reason.
5. **"All links of this database..."** lists declared, own, suggested and rejected links, with a tick for each. For a database that declares nothing this is the quick way: look through once, tick, done. It is an ordinary tab, and is offered when such a database is opened first.

A used link behaves as a declared one, with one difference: nothing guarantees that the other row exists. A number without its row shows `117 (not in orders)`, so that it is not taken for NULL.

### Named views

```pascal
type
  TSummary = (suNone, suCount, suSum, suAverage, suSmallest, suLargest);
  TViewColumn = record
    Path: array of TLinkStep;            { the way there; empty: a column of the table itself }
    Column: string;                      { '' with suCount }
    Summary: TSummary;                   { suNone unless the way ends in "several" }
    Only: TDataFilter;                   { which of the several count: "orders, paid is no" }
    Caption: string;
    Width: Integer;
    Hidden: Boolean;
  end;
  TView = record
    Name: string;
    Table: TTableRef;                    { what a line is about }
    Columns: array of TViewColumn;
    Order: array of TOrderItem;          { by any of the columns }
    Filter: TDataFilter;                 { on any of the columns, or "has one / has none" for a link }
    Fixed: TDataFilter;                  { set by the program: the parent when going there, and in step 3 }
  end;
```

Everything is kept by name, so a view outlives changes in the database. If something it names is gone, the view opens without it and says which columns are missing. Views belong to a connection and stand at the top of its list;
"Save view" again keeps changes, "Save as" makes another. A changed view shows a dot; nothing asks on closing. They are mkdata's own, not `CREATE VIEW`.

### How the SQL is made

The strip in section 3 shows the statement for what is on the screen, with the values in place. It cannot be edited: there is one source of truth, the view, and no point at which the friendly side switches itself off.

In `uSqlBrowse`:

```sql
-- the page: "one" relatives only.  Each is matched on unique columns, so the lines stay as they are
select o.id, o.ordered, o.customer_id, c.name, c.phone, r.name
from orders o
left join customers c on c.id = o.customer_id
left join regions r on r.id = c.region_id
where not o.paid
order by o.ordered desc, o.id desc limit 200;

-- then, on the second connection, numbers for just these 200 lines
select order_id, count(*), sum(quantity) from order_lines
where order_id in ($1, ..., $200) group by order_id;
```

* The page never waits for the numbers; they fill in, `…` until then. One grouped statement a page for each link, not 200 small ones, which also bears a missing index better. (PostgreSQL does not make an index for a foreign key by itself.)
* Lines with no relatives show 0 for "how many" and NULL for the others.
* **Sorting or filtering by a number** needs it for every line: then the grouped statement is joined into the page. It can be slow on large tables; it is cancelled as anything else, and the panel says when an index is missing.
* Counting the lines leaves out all related tables that no filter uses: by the rule, they cannot change the count.
* The same shape works in all three databases; no `LATERAL`, no window functions.

### Editing with related columns (step 2)

Alpha Four's rule is kept, as its help puts it: in a set "you can only edit records in the set's primary database".

* **A line's own columns** can be edited, whatever else is shown.
* **To give the order another customer**, edit the linked cell: a small list opens, searched by number or name; picking one stores its number. The customer's phone beside it follows at once. "NULL (no customer)" clears it, when that is allowed.
* **The customer's columns cannot be typed into there.** They have a grey ground, and as soon as one is selected the line under the grid says "This phone belongs to customers 102, which has 12 orders. [Open it to change it ›]". Changing a customer
  while thinking of an order is a mistake that programs which write through joins invite.
* **Numbers** (how many, totals) cannot be edited.
* The check for changes by others covers the line's own columns. Related columns are read again after the save.
* A new line in a view with "one" relatives: choose the customer, the rest fills in.
* If saving takes the line out of the view's own conditions (paid: yes, in "Orders to ship"), it stays visible until the next refresh, marked, so that it does not vanish under the hands.

### Which step

| | Step 1 | Step 2 | Step 3 |
|---|---|---|---|
| Columns from "one" relatives, any number of steps | ● | | |
| How many, total, average, smallest, largest, with a condition | ● | | |
| Go there and back; one line for each ... | ● | | |
| Suggested links, linking by hand | ● | | |
| Has one / has none; sort and filter by related columns and numbers | ● | | |
| Named views; show the SQL | ● | | |
| Choosing a relative from a list | | ● | |
| A record and its several relatives together on the screen, editable | | | ● |
| "The status of the latest order"; a list in one cell ("bolts, nuts, +3") | | | an idea |

## 5 Architecture

```
 mkdata/gui      windows, grid model, form            Lazarus / LCL, mkgui
 ─────────────────────────────────────────────────────────────────────────
 mkdata/src      worker threads, row cache, undo      no LCL
                 TDataSource ─┬─ TSqlSource           browse SQL, links, write layer
                              ├─ TMemSource           tests only: no SQL, no server
                              └─ (TDbfSource)         later
 ─────────────────────────────────────────────────────────────────────────
 mkdb (new)      TDbSession ─┬─ PostgreSQL            shared with mksheet / mkcalc
                             ├─ MariaDB
                             └─ SQLite
```

The program talks only to `TDataSource`, as programs using mkdbf talk only to `AbsIdxObj`. A difference between databases is
handled in a descendant or in a capability flag, never by `if postgres` in the window.

### Units

`mkdb`, a new repository (GPL-3.0-or-later, no LCL, no spreadsheet types), used as a git submodule like mkrtl:

| Unit | What | Comes from |
|---|---|---|
| uDbTypes | `TDbValue`, kinds, column and table descriptions, `EDbError` | new |
| uSqlText | dialects, `PrepareSql`, `SqlName`, `TableRef`, reserved words | uQuery, uCatalog (moved) |
| uDbSession | `TDbSession`, the abstract connection | new |
| uDbPg, uDbMy, uDbLite | the three libraries loaded on demand; connect, run, cancel | uQueryPg, uQueryMy, uQuerySqlite (reworked) |
| uDbCatalog | tables, columns, keys, indexes, foreign keys, generated columns, enum labels, comments, checks, triggers, the text of views | uCatalog (extended) |
| uDbConnList | the list of connections in an ini file, and the account name a password belongs to | uDbConn, without mkcalc's trusted queries |
| uKeyring | passwords in the desktop's keyring | uKeyring, with the schema name as a setting |

`mkdata/src`, no LCL. There since M1: `uDataSource` (interface, and what a view is), `uMemSource`, `uViews` (the view a table opens with, names, suggested links by name), `uState` (what is on the screen, going there and back). To come: `uDataOpen` (factory, as `MKIdxOpn`), `uSqlSource`, `uSqlBrowse` (makes the SQL of a view), `uLinks` (own links, kept), `uSqlWrite`, `uDataFilter`, `uRowCache`, `uDataWorker`, `uDataUndo`, `uDataText`, `uStore` (`mkdata.sqlite`: views, links, remembered columns).

`mkdata/gui`. There since M1: `mkdata.lpr`, `uDataMain` (the window), `uPage`, `uScreens` (start, tables, tools, the lines above and below), `uFaces` (column panel, record, definition), `uRowModel` (`TGridModel` over the rows), `uSelfTest`, `uVersion`. To come: `uLinksPane`, `uValueDlg` (binary), `uConnDlg`, `uConflictDlg`.

`uSqlWrite` lives in mkdata and not in mkdb, so mkcalc cannot link it by accident. Submodules of mkdata: mkdb and mkgui, each with a make variable for a sibling checkout (`MKDB=../mkdb`), as in mkcalc.

### The shared session

```pascal
type
  TDbRowEvent = procedure(const row: TDbRow; var stop: Boolean) of object;

  { one connection, used by one thread at a time; only Cancel may be called from another }
  TDbSession = class
  public
    procedure Connect(const conn: TDbConn; const password: string; readOnly: Boolean); virtual; abstract;
    procedure Disconnect; virtual; abstract;
    { one statement; its parameters apart from it.  each = nil: no rows are expected.  The result is the number of rows matched }
    function Run(const sql: string; const params: TDbValues; each: TDbRowEvent; out cols: TDbResultColumns): Int64; virtual; abstract;
    procedure BeginRead; virtual; abstract;       { a read-only transaction }
    procedure BeginWrite; virtual; abstract;      { refused on a read-only session, before anything is sent }
    procedure Commit; virtual; abstract;
    procedure Rollback; virtual; abstract;
    function LastInsertId: string; virtual;
    function ServerVersion: Integer; virtual; abstract;
    procedure Cancel; virtual; abstract;          { thread-safe }
  end;
```

New compared with mkcalc's code: the connection **stays open** (today every query connects, runs one statement and disconnects),
rows are handed over **one by one** (today the whole result is built first), values keep their **exact text** (today numbers become
`Double`), and errors carry the server's **error code** and the constraint's name.

## 6 Values and types

A value is kept as the text the server gave, never as a floating point number, so that what was not edited can never change.

```pascal
type
  TDbKind = (dkText, dkInteger, dkDecimal, dkFloat, dkBool, dkDate, dkTime, dkTimestamp, dkTimestampTz,
    dkInterval, dkUuid, dkJson, dkEnum, dkSet, dkBits, dkBinary, dkOther);
  TDbState = (dsNull, dsFull, dsPreview, dsBad);  { dsPreview: only the start is here; dsBad: not valid text in its encoding }

  TDbValue = record
    State: TDbState;
    Kind: TDbKind;              { the column's; in SQLite the value's own }
    Text: RawByteString;        { UTF-8, in the database's own notation; the bytes themselves for dkBinary }
    FullSize: Int64;            { bytes of the whole value when State = dsPreview }
  end;
  TDbValues = array of TDbValue;
  TDbRow = TDbValues;

  TDbColumn = record
    Name, TypeName: string;     { TypeName as the database writes it: numeric(12,2), enum('a','b') }
    Kind: TDbKind;
    Size, Decimals: Integer;    { -1 unknown }
    Unsigned, NotNull, HasDefault, AutoNumber, Generated, Large: Boolean;
    DefaultText, Comment: string;
    Choices: array of string;   { labels of an enum or set }
    KeyPart: Integer;           { place in the primary key from 1; 0 not in it }
    PagesByValue: Boolean;      { its text compares exactly: usable in a keyset condition, section 8 }
    WhyReadOnly: string;        { '' can be edited }
  end;
```

| Kind | PostgreSQL | MariaDB | SQLite |
|---|---|---|---|
| integer | smallint, integer, bigint | all sizes; `BIGINT UNSIGNED` is larger than Int64, so it stays text | stored class INTEGER |
| decimal | numeric | decimal | only as text or REAL: SQLite has no exact decimals |
| float | real, double | float, double | REAL |
| boolean | boolean | `TINYINT(1)`, `BIT(1)` by convention | declared BOOLEAN, holding 0 or 1 |
| date, time | date, time | date, time (may exceed 24 h) | text or number, shown as stored |
| timestamp | timestamp | datetime | as stored |
| with time zone | timestamptz | timestamp (kept as UTC, shown in the session's zone) | no |
| enum, set | enum types (labels from `pg_enum`) | `ENUM`, `SET` (from the column type) | no |
| long text | text, varchar | text types | TEXT |
| binary | bytea | blob, binary (character set 63) | BLOB |
| other | json, uuid, arrays, ranges, inet, xml ... as the server's text | json (is `LONGTEXT`), uuid, inet | no |

Rules:

* **NULL** shows as a faint `NULL`, an empty text as nothing. Typing nothing into a text column stores `''`; into a number, date or
  other column it stores NULL. Ctrl+0 stores NULL anywhere it is allowed.
* **Numbers** are checked as digits and sent as digits. Too many decimals for the column is an error message, not a rounding. `NaN` and
  `Infinity` (PostgreSQL) are shown and accepted where the type has them. Figures are right-aligned and shown as `####` rather than cut off (`CellIsFigure`).
* **Dates** are shown and typed as `YYYY-MM-DD`; other clear forms may be accepted later. MariaDB's `0000-00-00`, PostgreSQL's `infinity` and years before 1 are
  shown as they are and left alone unless edited.
* **Time zones**: the session's zone is used, as `psql` and `mariadb` do; the zone is named under the grid when such a value is selected, and in the record.
* **SQLite** holds any type in any column. The value's own class decides how it looks, and an edited value is written with
  the class the declared type asks for. A REAL is the one value not taken as SQLite's text, which has only 15 digits: it is read as a `Double`, written out with 17 digits where it needs them, and bound as a `Double`.
* **Large columns** (text without a limit, json, blobs) are fetched as a preview: the first 1,000 characters (64 bytes for binary) and the
  size. The rest comes when the value is opened. A preview is never written back.
* **Text that is not valid** in its encoding is shown with replacement marks and that cell cannot be edited.

## 7 The data source

`TView` and `TLink` are in section 4.

```pascal
type
  TSourceCap = (scWrite, scTransactions, scSchemas, scExactPosition, scDeletedMark);
  TSourceCaps = set of TSourceCap;

  TTableInfo = record
    Ref: TTableRef;                     { schema and name }
    Kind: (tkTable, tkView, tkForeign, tkFile);
    Columns: array of TDbColumn;
    Key: array of Integer;              { columns of the primary key; empty: none }
    Indexes: array of TIndexInfo;       { what is unique, and what can be sorted quickly }
    Links: array of TLink;              { both ways; section 4 }
    NameColumn: Integer;                { "the name" of a record; -1 none }
    Estimate: Int64;                    { rows, roughly; -1 unknown }
    Comment: string;
    WhyReadOnly: string;                { shown in the status bar; '' can be written }
  end;

  { which record: the key values as they were read, or a record number where a source has those }
  TRowId = record
    Key: TDbValues;
    RecNo: LongInt;
  end;

  TRowPage = record
    First: Int64;                       { place of the first row in the view, from 0 }
    PlaceExact: Boolean;                { False: First is a guess (section 8) }
    Rows: array of TDbRow;
    Ids: array of TRowId;
    AtStart, AtEnd: Boolean;
  end;

  TDataSource = class
  public
    procedure Open(const conn: TDbConn; const password: string); virtual; abstract;
    procedure Close; virtual; abstract;
    function Caps: TSourceCaps; virtual;
    function Tables: TTableRefs; virtual; abstract;
    function Describe(const t: TTableRef): TTableInfo; virtual; abstract;
    { what only the definition shows: checks, triggers, a view's text.  Comments of columns are in TDbColumn }
    function Details(const t: TTableRef): TTableDetails; virtual;
    { nothing stays open on the server between calls: a rowset is only a table and a view of it }
    function Rows(const t: TTableInfo; const v: TView): TRowset; virtual; abstract;
    { nil when the table cannot be written; t.WhyReadOnly says why.  The default: nil }
    function Writer(const t: TTableInfo): TRowWriter; virtual;
    procedure Cancel; virtual; abstract;                { from any thread }
  end;

  TRowset = class
  public
    { count rows from place first; near is a known row to start from, or none }
    function Fetch(first: Int64; count: Integer; const near: TPlacedRow): TRowPage; virtual; abstract;
    function FetchLast(count: Integer): TRowPage; virtual; abstract;
    { numbers and names of relatives for rows already shown; asked on the second connection }
    function FetchExtras(const ids: array of TRowId; const columns: array of Integer): TExtras; virtual; abstract;
    { the most common values of a column, for its filter menu }
    function Values(column, limit: Integer): TValueCounts; virtual; abstract;
    { the rows around one record, for refresh, find, and after a save }
    function FetchAround(const id: TRowId; count: Integer): TRowPage; virtual; abstract;
    function Count(maxMs: Integer; out exact: Boolean): Int64; virtual; abstract;
    function FindNext(const what: TDataFilter; const from: TRowId; backwards: Boolean; out found: TRowId): Boolean; virtual; abstract;
    function ReadValue(const id: TRowId; column: Integer): TDbValue; virtual; abstract;      { a large one, whole }
    procedure ReadAll(each: TDbRowEvent); virtual; abstract;     { one pass over everything; step 4's export }
  end;

  TRowWriter = class
  public
    function Update(const old: TLoadedRow; const changes: TChanges; force: Boolean): TWriteResult; virtual; abstract;
    function Insert(const values: TChanges): TWriteResult; virtual; abstract;
    function Delete(const old: TLoadedRow; force: Boolean): TWriteResult; virtual; abstract;
  end;
```

Inside a source, errors are raised as `EDbError`. The worker catches them and hands them to the window as a record, so no exception crosses a thread.

Keys come from the catalogue: `pg_index` (`indisprimary`), `information_schema`, `pragma table_xinfo`. The present SQLite catalogue query uses
`pragma_table_info`, which leaves out generated columns; `table_xinfo` shows them.

## 8 Paging and order

There are never more rows in memory than the cache holds, and no server cursor or transaction stays open while the user looks at the
screen (long transactions keep PostgreSQL from cleaning up). Each page is one statement on a read-only session.

**The order always ends with the primary key** of the table the view is about, also when it is sorted by a related column, so that every row has one definite place. With no sort chosen it is the primary key alone.

**Keyset first, offset from there.** The next page starts from the last row known, not from the top:

```sql
select <columns> from t
where (filter) and (region > $1 or (region = $1 and id > $2))
order by region, id limit 200
```

Going up is the same with the order turned round. When the user drags the scroll bar far away, the source starts from the nearest known row (or the start or the end) and adds
an `OFFSET` for the distance; that page then becomes a new known row. So paging stays quick at any depth and a jump costs what the distance costs. A jump can be cancelled.

* NULL is handled in the condition by hand: PostgreSQL sorts NULL as larger than everything, MariaDB and SQLite as smaller. `NULLS FIRST / LAST` is not
  added, because it can keep an index from being used.
* The written-out form above is used rather than `(region, id) > ($1, $2)`: it can handle mixed directions and NULL.
  `region >= $1 and (...)` is put in front for the index when `region` cannot be NULL.
* A sort column whose text does not compare exactly (`PagesByValue` false: MariaDB `FLOAT`, and `TIMESTAMP` in the hour the clocks go back) is paged with `OFFSET` only,
  still in an order that ends with the key. PostgreSQL sessions set `extra_float_digits = 3` so that floats do come back exactly.

**Tables without a primary key, and views:** no page could continue another safely. They are read with one statement, streamed into memory up to 100,000 rows or 64 MB, with a note
in the status bar ("first 100,000 rows; no primary key"). Sort and filter still happen on the server. SQLite tables have a hidden `rowid` that serves for paging.

**How many rows?** The grid needs a number for its scroll bar. At once: the estimate (`pg_class.reltuples`, `information_schema.tables.table_rows`),
shown as "about". With a filter there is no estimate to show. Then `count(*)` runs on the second connection with a limit of 10 seconds. If it does not finish, the estimate stays and "Count" in the status bar runs it without a limit. Reaching the real
end corrects the number. Row numbers are shown only where they are exact.

**The cache** (`uRowCache`): pages of 200 rows, 100 pages, least recently used dropped; the page ahead is fetched in the direction of
travel. A row that is not there yet shows as `…` and the grid is redrawn when it arrives. `TFlatGrid` asks only for the cells in view, so nothing in mkgui has to change for this.

**Changes by others:** rows may appear or vanish between pages; positions can then be off by a few until F5. No row is skipped because of it when paging by key.

## 9 Search and filter

How it looks is in section 3. Four ways lead to the same list of filters: the line under the grid, the ▾ of a column, "[+ Filter]", and the find box ("this text anywhere", over the text columns that are shown, on Enter and not on every key).

```pascal
type
  TFilterOp = (foIs, foIsNot, foLess, foAtMost, foMore, foAtLeast, foBetween, foOneOf,
    foContains, foNotContains, foStarts, foEmpty, foNotEmpty, foThere, foNotThere);
  TFilterItem = record
    Column: Integer;              { of the view (own, related, or a number; it may be hidden), or a link for foThere }
    Op: TFilterOp;
    Values: array of TDbValue;    { already checked against the column's kind }
  end;
  { all items of a group hold; any of the groups does }
  TDataFilter = record
    Groups: array of array of TFilterItem;
    AnyText: string;              { quick search }
  end;
```

The names of the operators are those of mkcalc's query builder (`uQueryBuild.OpNames`), so the two programs read alike; NULL is named beside "is empty".

* Values always go as parameters. A date that is not a date is refused at the field, before anything is sent.
* `contains` and `starts with` ignore case and give `%` and `_` no meaning, done the way `uQueryBuild` does:
  `strpos(lower(col::text), lower($1)) > 0`, `instr(lower(col), lower(...))`. SQLite's `lower` knows only A to Z; the help says so.
* `is` uses the database's own `=`, so whether case matters follows the column's collation, and an index can be used.
* `is not` includes NULL rows, which plain SQL would drop: people mean that.
* `is empty` means NULL or `''`.
* `has one` and `has none` ask for a related row: `exists (select 1 ...)`. Conditions on numbers ("Orders: how many, more than 5") see section 4.
* All filters must hold. "Is one of" covers the commonest *or*. Groups with a free *or* are in the record but not in the first window.
* F3 goes to the next row with the searched text without hiding others. The place of that row is then not known; row numbers appear when they are.

## 10 Threads and cancel

mkcalc runs its queries on the window's thread and shows a waiting window after 0.7 s. A browser cannot do that.

* Each open database has two reading workers, each a thread with its own session, read-only for its whole life: **page** (rows) and **side** (counts, the catalogue, numbers and names of relatives, large values). A
  slow count never holds up scrolling. If the server refuses a second session, everything runs on one.
* A third session, for **writing**, is opened at the first edit and only when the connection allows changes. That keeps reading simple and quick (no transaction round each page) and makes "looking cannot change anything" true by construction.
* The window posts a request; the worker puts the answer into a locked list and calls a wake-up hook, which the program sets to `Application.QueueAsyncCall`. The core stays free of LCL and
  the tests can drain the list themselves.
* Every request carries the number of the view it was made for. When sort, filter or table have changed, answers to old
  requests are dropped, and fetches still waiting for old pages are removed from the queue.
* **Cancel** (Esc, or the button that appears after 0.5 s): PostgreSQL `PQcancel`; MariaDB `KILL QUERY` over another connection; SQLite `sqlite3_interrupt`.
  The first two exist in mkcalc's units.
* The client libraries are loaded **once, under a lock**. The present `LoadLib` routines set the library handle before the functions are looked up, so a second thread could
  call through an empty pointer.
* A lost connection: section 11.

## 11 Slow and broken connections

The usual server is a PostgreSQL behind a WireGuard VPN: perhaps 20 to 80 ms away, and able to fall silent without a word. WireGuard has no "disconnected": when the tunnel is gone, packets vanish, and TCP alone would wait for many minutes.

### Few round trips

| Doing | Round trips, one after the other |
|---|---|
| Connecting | what libpq needs, then one `set_config` statement for all session settings |
| The list of tables | 1, only names and kinds. The list from last time is shown at once and corrected when the new one arrives |
| Opening a table | 1 for its columns, keys and links (remembered while connected), 1 for the first page |
| The next page, a sort, a filter | 1: reading sessions are read-only as a whole, so a page needs no `BEGIN` and `COMMIT` |
| Numbers and names beside a page | 1 each, on the other connection, after the page is on the screen |
| Saving a record | 5: begin, lock and read, update, read back, commit. At 50 ms a quarter of a second, in the background |

At 50 ms that puts the first rows on the screen about 0.2 s after clicking a table, plus the server's own time. Previews of large values (section 6) and fetching ahead keep the amount small. libpq's pipeline mode (from version 14) could save two trips a save; not in the first version.

### Noticing a dead line

* `connect_timeout=10`, `keepalives_idle=30`, `keepalives_interval=10`, `keepalives_count=3`, `tcp_user_timeout=30000`: a dead line is noticed in about half a minute to a minute instead of a quarter of an hour. MariaDB: the library's own connect, read and write
  timeouts; the one for reading has to be long, as it cannot tell a slow query from a dead line.
* The writing session sets `idle_in_transaction_session_timeout` to 30 seconds, so that a save cut off half way does not hold a lock on the server.
* After 3 seconds without an answer the status bar says so, with "[Stop]" (or Esc). `PQcancel` makes a connection of its own, which can hang on a dead line too, so it runs on a helper thread and the window does not wait for it.
* After the computer wakes from sleep, or after 5 idle minutes, a small question is asked first, with 5 seconds to answer, before a session is trusted again. A short drop that WireGuard survives is not noticed at all, which is as it should be.

### When it is gone

A strip above the grid, no dialog: **"No connection to Shop. Trying again (4). What you see is from 14:32."**

* Everything on the screen stays and can be scrolled as far as it is loaded, copied, and read.
* It tries again after 1, 2, 5, 10, then every 30 seconds, and at once with "Try now". Reading requests are repeated by themselves. The password is remembered for the session.
* **An edit that is not saved stays in its record, untouched.** It lives in the program, not in the connection. Saving is possible once the line is back, and goes through the normal check, so a change made by others meanwhile is noticed.
  It is not written to disk: closing the program with an unsaved edit asks first.
* A save that failed **before** `COMMIT` was sent did not happen. The edit is kept and mkdata says so. It is not sent again by itself.

### When the answer to COMMIT is lost

The save may or may not have happened. PostgreSQL can be asked: the read-back also fetches `pg_current_xact_id_if_assigned()`, and on a new connection `pg_xact_status(id)` answers *committed*, *aborted* or *in progress* (then it is asked again). So mkdata can say "It was saved" or "It was not saved; your
change is still here" and be right, also for new records with an unknown key. Until then the record is marked "not certain" and cannot be edited.

MariaDB has no such question. There the record is read again by its key and compared with what was sent: equal to mine: saved; equal to before: not saved; anything else: the conflict window. For a new record without a known key it says that it does not know.

### Encryption

sslmode `prefer` as in mkcalc, with require, verified and off to choose. Inside WireGuard the line is encrypted already, so a warning on every such connection would only teach people to ignore it. mkdata cannot see a VPN; it goes by the address: private addresses and the local socket show "no TLS" only in the connection's details; a public address without
encryption shows a warning. Tunnels (WireGuard, SSH) are the user's business; mkdata connects to an address and port.

## 12 Connections and passwords

`~/.config/mk/connections.ini`, one list for mkdata and mkcalc (name, kind, host, port, database, user, sslmode, whether to keep the password). What may be written and how the window warns of it are not in that list but in mkdata's own settings:

| Key | Meaning |
|---|---|
| `write` | `no` (the default for a new connection) or `yes` |
| `colour`, `label` | a coloured strip over the window, such as red and "LIVE" |

An SQLite file can also be opened directly, from the menu or the command line. mkcalc stays read-only: it cannot see what mkdata may write. Renaming or forgetting a connection is asked about, because workbooks find theirs by name.

Passwords: asked for when the server wants one; kept in the keyring (libsecret) or only until the program ends; `~/.pgpass` works. They belong to user, host, port and database, under one keyring schema name
for both programs. Never in an ini file, a log, an error message or a title. 

The session is set up with fixed settings: UTF-8, ISO dates, `application_name` mkdata; on MariaDB `utf8mb4`, no `LOCAL INFILE`,
one statement at a time, and on writable sessions strict mode, so that a value that does not fit is refused and not cut short.

## 13 Writing (step 2)

### When a record is saved

Edits collect in the current record, marked with ✎. They are saved together when the user leaves the record, presses Ctrl+S, or closes the table: one record, one transaction, as Access does.
If it fails, the cursor returns to the record, the edits are kept, and the message names the column. `TFlatGrid` has no "may I leave this row" event; `OnSelect` comes afterwards, so
the pane keeps the edited record itself and selects it again on failure.

The save runs on the worker; until it answers the record is shown as "saving" and cannot be edited.

### Which records can be changed

A table can be written when the connection allows it, the user has the right (`has_table_privilege`, or the server's refusal), it is an ordinary table, and it has a **primary key**.
Otherwise it is read-only and the status bar gives the reason. Generated columns and `GENERATED ALWAYS` identity columns are read-only one by one. So are all related columns; section 4 says how they are changed.
In SQLite a key can hold NULL (an old quirk); such a row is read-only.

### Has someone else changed it?

Lock, look, compare, write. The record is read again under a lock, and its text is compared with what was shown, here in the program:

```sql
begin read write;
select <the same columns, written the same way as for browsing> from t where id = $1 for update;
-- compared byte for byte with what the user saw; a difference: roll back, show the conflict
update t set name = $1 where id = $2;                        -- only the changed columns; exactly 1 row
select <the same columns> from t where id = $1;              -- what triggers and defaults made of it (by the new key, if it changed),
                                                             -- and in PostgreSQL the transaction's number (section 11)
commit;
```

Comparing in SQL (`where name = <old value>`) was rejected: a MariaDB collation calls `Smith` and `SMITH` equal, a `FLOAT` does not equal its own printed text, and PostgreSQL's `json` cannot be compared
at all. This way also gives the conflict window both versions, and works alike in all the databases.

* All columns that were shown count, not only the edited ones: the user decided on what was on the screen. For large columns the
  preview and size are compared, and the whole value when that column was edited.
* The conflict window shows, per column: as it was, theirs, yours. Choices: **take theirs**, **save mine anyway** (writes only my changed columns, checked against the version now shown), **back to editing**.
* A record that is gone says so, and offers to add it again as new.
* Waiting for another's lock ends after 5 seconds: `lock_timeout`; `innodb_lock_wait_timeout`; SQLite `busy_timeout`.
* SQLite has no `FOR UPDATE`: `BEGIN IMMEDIATE` locks the file for the moment of the save.
* MariaDB tables without transactions (MyISAM, Aria, MEMORY): the same steps, but there is a moment between look and write, and a failure cannot be rolled back. The status bar says "no transactions".

### Differences between the databases

| | PostgreSQL | MariaDB | SQLite |
|---|---|---|---|
| Parameters | sent apart (`PQsendQueryParams`), taking the column's type (no cast, which would cut a long text) | written into the SQL in forms that can only be a value (below) | bound |
| Rows matched | command tag | connect with `CLIENT_FOUND_ROWS`; without it an update to the same values counts 0 | `sqlite3_changes` |
| The new record's key | `INSERT ... RETURNING` | `INSERT ... RETURNING` from 10.5; before, `mysql_insert_id` or the typed key | `last_insert_rowid`, or the typed key |
| Automatic number | identity, `serial` (a default) | `AUTO_INCREMENT` | `INTEGER PRIMARY KEY` |
| Failed statement | the transaction is dead: roll back | the statement only: roll back all the same | roll back all the same |
| Foreign keys | always checked, some only at `COMMIT` | InnoDB only | **off unless switched on**: `PRAGMA foreign_keys = ON` on every writable connection |
| Values too long | refused | refused in strict mode, which mkdata sets | never refused; mkdata warns by the declared length |

**MariaDB values:** mkcalc's method is kept (`MysqlSql`): the client library is asked for no prepared statements, and each value is written so that it cannot be anything
else. Text is `_utf8mb4 X'…'`. For writing and keys it needs one refinement: a whole number or decimal is written as its own checked digits, not as text, because MariaDB compares a text with a
`BIGINT` as floating point and large keys would be confused. Binary is `X'…'` without a character set.

**Names** come only from the catalogue, never from typing, and go through `SqlName`. PostgreSQL type names for casts come from `format_type`, which quotes them itself.

### Adding

A new row at the end of the grid, or an empty form. Every column is in one of three states: *not touched* (left out of the `INSERT`, so the
database's default applies; shown grey as "default" or "automatic"), *NULL*, or *a value*. After the insert the record is read back by its key. If the key cannot be known (an old MariaDB
and a default such as `uuid()`), the record is saved, and the user is told to refresh.

### Deleting

Always confirmed, with the number and something recognisable: "Delete 3 records of customers? (102 Birch Ltd, 105 Cole, …)". Enter does not confirm.
When foreign keys point at the table with `CASCADE` or `SET NULL`, the message names those tables ("Their 12 orders will be deleted too"). At most 1,000 at once, in one
transaction, each checked as above. All or none.

### Undo, honestly

Once a record is saved on a server it is saved, and others may have seen it. Undo is therefore **a new change that puts the old values back**, not a journey back in time.

| Undo of | Does | Cannot bring back |
|---|---|---|
| a change | writes the old values of the changed columns, if the record is still as I left it; else the conflict window | what triggers did elsewhere; "last changed" columns; digits of a MariaDB `FLOAT` beyond the six it prints |
| an added record | deletes it, on the same condition | the number it used |
| a deleted record | inserts it with its old values and key (`OVERRIDING SYSTEM VALUE` in PostgreSQL) | records deleted along with it; triggers' work |

* A deletion that took other records with it (`CASCADE`, `SET NULL`) cannot be undone. The confirmation says so beforehand.
* Large values are read whole before a change or deletion, so that they can be put back, up to 16 MB a record; above that the confirmation says there will be no undo.
* 500 steps, per connection, in memory only. Gone when the connection closes.

### When it goes wrong

`EDbError` holds a class (`ecUnique, ecForeignKey, ecNotNull, ecCheck, ecTooLong, ecBadValue, ecDenied, ecLocked, ecDeadlock, ecCancelled, ecLost, ecOther`), the server's code, constraint, column, and the server's own words.

| Class | PostgreSQL | MariaDB | SQLite (extended) |
|---|---|---|---|
| unique | 23505 | 1062 | 2067, 1555 |
| foreign key | 23503 | 1451, 1452 | 787 |
| not null | 23502 | 1048, 1364 | 1299 |
| check | 23514 | 4025 | 275 |
| too long, out of range | 22001, 22003 | 1406, 1264 | none |
| locked, deadlock | 55P03, 40P01 | 1205, 1213 | busy (5) |

The message is one plain sentence ("Another record already has this email") with the server's text under Details. Nothing is retried by itself.

**Connection lost, also during `COMMIT`:** section 11.

Cancel works until `COMMIT` is sent, not after.

## 14 Safety

* A new connection is **read-only** until "allow changes" is ticked for it. Read-only is enforced by the database: `default_transaction_read_only=on`, `SET SESSION TRANSACTION READ ONLY`,
  `SQLITE_OPEN_READONLY`; and by `BeginWrite`, which refuses.
* On a writable connection too, looking runs on read-only sessions. Only `uSqlWrite` uses the writing one.
* The best protection is still a database user without the right to write; the help says so.
* Every `UPDATE` and `DELETE` names one record by its whole key and must match exactly one row, or the transaction is rolled back.
* No data values, no SQL with values and no passwords in log files. A trace for hunting bugs is switched on by hand and leaves values out.
* What a database holds is data: it is never run, never used as a format, and names and messages from a server are shown as plain text. Values copied to the clipboard are
  copied as text; guarding against formulas belongs to the program they are pasted into and to step 4's CSV.

## 15 Later

**Step 3, parent and children on one screen.** The record already lists its related tables with their numbers; there a related table opens in place, as a grid with `TView.Fixed` set to the parent. `uTablePane` is a panel, not a window, so one can stand under another. A new child row
starts with the fixed values. The pane saves its record before the current record moves, so a parent is always saved before its child. Request numbers (section 10) already drop the children of a parent that was left.

**Step 4, import and export.** `TRowset.ReadAll` streams the view on the screen, related columns included, in exact values: export of a joined list costs nothing extra. `TDbColumn` has the sizes, decimals, defaults and keys that making a table elsewhere
needs. A bulk loader (`COPY`, multi-row `INSERT`) will be its own class. "Open in mkcalc" may hand over a file, or the connection's name and the SQL, which the view can already give.

**DBF** ([DBF.md](DBF.md)). A small addition when somebody wants it, reading before writing, most likely as part of step 4. What the interface keeps open for it: rows are named by `TRowId`, which may be a record number; sources state
their abilities; nothing in the window knows SQL. A made-up source without SQL in the tests keeps this true (PLAN, Tests).

**Windows.** Not in the first release; nothing may stand in its way. So: no Unix calls outside mkdb's few `{$IFDEF}` places and mkrtl; library names for each system are in one place; settings through `GetAppConfigDir`; the keyring behind an interface with room for the Credential Manager;
no shell commands. The units are compiled for win64 at each milestone where the cross compiler is there, as mkedit and mkpresent do.

Not to be built early: a form designer, scripting, a plug-in system, an SQL editor.
