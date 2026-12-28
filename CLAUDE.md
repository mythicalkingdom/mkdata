# mkdata

A desktop database browser and editor, mainly for PostgreSQL, then MariaDB, also SQLite. Free Pascal, Lazarus / LCL, with the look of mkwrite and mkcalc.

**State (2026-12-28): M1 done. M2 done (mkdb). M3 done (browsing PostgreSQL and SQLite, read-only). M4 mostly done. M5 done (MariaDB, reading). M6 done (mkcalc uses mkdb). M7 done (writing and undo). M8 built (editing in the window, off until allowed for a database). M9 done (version 0.1.0: help, man page, menu entry, .deb). Version 0.1.5 released: tabs, "Group by", export to CSV/TSV, and a Windows installer. Version 0.1.6 released: calculated columns with functions, and a quieter window (drop-downs for columns, filter and sort). Version 0.1.7 released: filter and sort laid out as columns is. What is left: docs/HANDOFF.md.** Read [docs/HANDOFF.md](docs/HANDOFF.md) first.

`make test` runs everything; `make gui` builds `build/mkdata`.

## Documents

- [README.md](README.md): overview and steps
- [docs/HANDOFF.md](docs/HANDOFF.md): where things stand and what to do next
- [docs/DESIGN.md](docs/DESIGN.md): steps 1 and 2 (sections 2 to 4 are the core)
- [docs/PLAN.md](docs/PLAN.md): milestones M0 to M9, tests, risks
- [docs/NOTES.md](docs/NOTES.md): decisions and reasons, the owner's answers, findings in sibling code, what is not verified
- [docs/DBF.md](docs/DBF.md): DBF, a minor later feature

## Rules for the work

- Approachability is the first goal: what can be done is **visible** on screen, not only few clicks away. Technical terms are fine when shown with plain words, so that a task can be done before the term is learned.
- A view is about one table; adding a column never changes which lines there are or how many.
- mkcalc stays read-only. Its database code is on mkdb (M6); the writing code stays out of mkdb.
- Never test against the owner's own database servers; use throwaway ones (PLAN, Tests). No real data, names, hosts or passwords in the repository.
- Linux first; do nothing that makes Windows hard later.
- The GUI is Lazarus / LCL with mkgui, so the Python tkinter look in the global instructions does not apply.
- Record new decisions in docs/NOTES.md and keep the "State" line above and in README.md current.
