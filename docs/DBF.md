# DBF in mkdata: set aside for later

DBF is legacy and of lesser importance (owner, 2026-12-25). It is a small addition for after step 2, in the order: reading, then import into a server (step 4), then perhaps writing. Until then mkdata does not depend on mkdbf. `xbrowse` remains the
program for DBF files.

These notes keep what was learnt from mkdbf's code, so that it need not be found out again. What they ask of the design today is only what DESIGN section 15 says. What mkdbf can and cannot do is in NOTES.

DBF is file access, not SQL: `TDbfSource` works with record numbers.

**Reading.** Natural order without a filter: the record number is the place, so any jump is immediate. With a filter, or with deleted records hidden, one pass on the worker builds a list of record numbers (4 bytes each), and the
grid fills while it runs. With an index as the order, the list is built by walking the tag. Sorting on a field without an index sorts in memory. Reading creates no index files.

* Deleted records are hidden at first; View > Deleted Records shows them struck out.
* Values are taken from the field's bytes, not from `GetFieldText`, which turns a blank number into 0 and a blank logical into false. Blank is shown as blank.
* **Character sets:** mkdbf gives raw bytes. The language byte in the header (byte 29) decides, otherwise code page 437 or 1252 as the user
  chooses per folder. Conversion for 437, 850, 852, 1250 to 1252; more when needed.
* **Limits to check on opening, with a clear message:** paths longer than 120 bytes (the units keep names in `String[128]`) and files of 2 GB or more (positions are 32 bit).

**Which records.** A DBF has no primary key, so the rule "no key, no editing" cannot apply. The record number is the identity, and the whole record as it was read is the check. After another
program's `PACK` the numbers mean other records; the comparison catches that.

**Writing.** mkdbf has no locking: record and header writes trust the state from when the file was opened, and the count in the header is written on
closing. Two programs adding records would overwrite each other's. Therefore, for writing:

1. Opening for writing takes a lock on the table (`MKLockRegion` in mkrtl), held until it is closed. If it is taken, the table opens read-only.
2. Before each save: compare size and time of the file with those of our last write. Changed: read the header again, or close and reopen, then compare the record.
3. Write the memo (into new blocks), then the record, then the index keys; flush. After an append the record count in the header is written at once.
4. The lock is only known to programs that ask for it; xb and xbrowse do not. The owner has no other program that uses the files at the same time, so this is enough.

**Indexes.** The rule: a table whose indexes cannot be kept right is not written.

* `ComputeKeys` / `UpdateIndexes` in mkdbf's `xbcmds.inc` show how it is done, but they are private to the interpreter and do not look at errors. `uDbfWrite` has its own version that checks every
  `IdxError` and every expression.
* The production index (CDX, MDX, NSX with the table's name) opens with the table. NDX and NTX files say nothing about their table: those in the folder whose key expression fits the table's fields are listed, and the user says once which belong.
* mkdbf cannot keep unique or descending tags up to date (CDX, NTX and NSX refuse), nor key expressions with functions `MKExpr` does not know, nor MDX `N` keys. With any such index the table is read-only, and the status bar names the tag.
  Two cases mkdbf does not report by itself: the unique flag of an NDX file and descending MDX tags. `uDbfWrite` has to look for these.
* Before the first edit, each index is checked: as many keys as records it should hold, each key equal to its record's, in rising order. This also catches the two cases above. If the check fails, mkdata offers to rebuild the index where mkdbf can build it, else the table stays read-only.
* If an index write fails after the record was written, the record stands, the table goes read-only, and a rebuild is offered.
* Before the first edit of a session the table, its memo file and its indexes are copied to a backup folder (setting; on for tables up to 200 MB).

Automatic numbers are given by `AppendRecord`. A character the table's code page does not have is refused, not replaced.

## Tests, when it comes

* Reading leaves the table and its indexes byte for byte unchanged. Blank, deleted, memo and code page cases.
* Writing: after 1,000 random changes the edited index equals a newly built one key by key; mkdbf's `mdxcheck.py` and `ndxcheck.py` accept the files; a program killed during an append leaves a table that opens with the right count.
* Real samples only from mkdbf's `private-samples`, on a copy, never in this repository.
