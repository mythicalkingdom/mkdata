unit uFaces;
{$mode objfpc}{$H+}
{ The panel of columns and related tables, one record, and a table's definition. }

interface

uses
  Classes, SysUtils, Math, uPage, uTheme, uDataSource, uViews, uState, uScreens, uRowModel, uEdit;

procedure BuildPanelHead(p: TPage; const title: string);
procedure BuildPanel(p: TPage; st: TAppState; const find: string);
procedure BuildShown(p: TPage; st: TAppState; const find: string);
procedure BuildLinksPage(p: TPage; st: TAppState);
procedure BuildRecord(p: TPage; st: TAppState);
procedure BuildDefinition(p: TPage; st: TAppState; const find: string);
function NodeKey(const path: TLinkPath): string;

implementation

type
  TBranch = record
    Link: TLink;
    Forward: Boolean;
    Table: string;       { at the far end }
    One: Boolean;
    Through: Boolean;    { across a go-between: Link leads into it, Via on out of it }
    Via: TLink;
  end;
  TBranches = array of TBranch;

function NodeKey(const path: TLinkPath): string;
var
  s: TLinkStep;
begin
  Result := '';
  for s in path do
  begin
    Result := Result + s.Link;
    if s.Forward then Result := Result + '+' else Result := Result + '-';
  end;
end;

{ the way from the table to a branch: one step, or two across a go-between }
function BranchPath(const path: TLinkPath; const b: TBranch): TLinkPath;
begin
  Result := AddStep(path, b.Link, b.Forward);
  if b.Through then Result := AddStep(Result, b.Via, True);
end;

function BranchKey(const path: TLinkPath; const b: TBranch): string;
begin
  Result := NodeKey(path);
  if b.Through then Result := 'through/' + Result;       { not the same node as the two steps opened by hand }
end;

{ the links that lead on from a table, without the way straight back }
function Branches(st: TAppState; const table: string; const path: TLinkPath): TBranches;
var
  l: TLink;

  procedure Put(forward: Boolean; const target: string; one: Boolean);
  var
    b: TBranch;
  begin
    if (Length(path) > 0) and (path[High(path)].Link = LinkKey(l)) and (path[High(path)].Forward <> forward) then exit;
    { after "several" only "several": anything else could count a row twice }
    if one and not PathIsOne(st.Source, path) then exit;
    b := Default(TBranch);
    b.Link := l;
    b.Forward := forward;
    b.Table := target;
    b.One := one;
    Insert(b, Result, Length(Result));
  end;

  { what is on the other side of a go-between that points here, next to the go-between itself }
  procedure Across;
  var
    one, two, on_: TLink;
    b: TBranch;
  begin
    if (Length(path) > 0) or l.FromUnique or not IsGoBetween(st.Source, l.FromTable, one, two) then exit;
    if LinkKey(one) = LinkKey(l) then on_ := two
    else if LinkKey(two) = LinkKey(l) then on_ := one
    else exit;
    b := Default(TBranch);
    b.Link := l;
    b.Through := True;
    b.Via := on_;
    b.Table := on_.ToTable;
    Insert(b, Result, Length(Result));
  end;

begin
  Result := nil;
  for l in st.Source.Links do
  begin
    if l.FromTable = table then Put(True, l.ToTable, l.ToUnique);
    if l.ToTable = table then
    begin
      Put(False, l.FromTable, l.FromUnique);
      Across;
    end;
  end;
end;

function BranchTitle(st: TAppState; const all: TBranches; i: Integer; const from: string): string;
var
  b: TBranch;
  j, same: Integer;
  role: string;
begin
  b := all[i];
  Result := TableLabel(st.Source, b.Table);
  if b.Through then
  begin
    Result := Result + ' (through ' + TableLabel(st.Source, b.Link.FromTable) + ')';
    { two ways through the same table: which of its links leads here }
    same := 0;
    for j := 0 to High(all) do
      if all[j].Through and (all[j].Table = b.Table) and (all[j].Link.FromTable = b.Link.FromTable) then Inc(same);
    if same > 1 then Result := Result + ', by ' + StringReplace(ColList(b.Link.FromCols), ',', ', ', [rfReplaceAll]);
    exit;
  end;
  same := 0;
  for j := 0 to High(all) do
    if all[j].Table = b.Table then Inc(same);
  if b.Forward then
  begin
    role := LinkRole(b.Link);
    if (role <> b.Table) and (role <> Result) and (role <> One(Result)) or (b.Table = from) then Result := Result + ', as ' + role;
  end
  else if (same > 1) or (b.Table = from) then Result := Result + ', by ' + StringReplace(ColList(b.Link.FromCols), ',', ', ', [rfReplaceAll]);
end;

{ the name of the record at the end of a path of "one" steps, seen from the row one is on }
function ExampleOf(st: TAppState; const path: TLinkPath; const table: string): string;
var
  t: TTableInfo;
  v: TDbValue;
  l: TLink;
  key, name: string;
  pending: Boolean;
  values: TDbValueList;
  hidden: Boolean;
  k: Integer;
begin
  t := st.Source.Info(table);
  Result := '';
  { the key's columns that are not shown would have to be waited for: the record is looked up instead }
  hidden := Length(t.Key) = 0;
  for k := 0 to High(t.Key) do
    hidden := hidden or (FindColumn(st.View, PathRef(path, t.Columns[t.Key[k]].Name)) < 0);
  if st.Source.Deferred and hidden then
  begin
    if (Length(path) <> 1) or not path[0].Forward or not st.Source.FindLink(path[0].Link, l) then exit('…');
    if st.LinkValues(l, st.Row, values) then
    begin
      if st.Source.LookUp(l, values, key, name, pending) then exit(Cut(name, 30));
    end
    else
      for v in values do
        if v.State = dsNull then exit('none (NULL)');
    exit('…');
  end;
  if Length(t.Key) > 0 then
  begin
    for k := 0 to High(t.Key) do
    begin
      v := st.Rows.ValueOf(st.Row, PathRef(path, t.Columns[t.Key[k]].Name));
      if v.State = dsNull then exit('none (NULL)');
      if k > 0 then Result := Result + '/';
      Result := Result + v.Text;
    end;
  end;
  if t.NameColumn >= 0 then
  begin
    v := st.Rows.ValueOf(st.Row, PathRef(path, t.Columns[t.NameColumn].Name));
    if v.State <> dsNull then Result := Result + ' ' + Cut(v.Text, 24);
  end;
end;

{ a column that can be added, one to a line; one that is shown already is listed on the left instead }
function Tick(p: TPage; st: TAppState; const text: string; const ref: TColRef): Boolean;
var
  i: Integer;
begin
  Result := FindColumn(st.View, ref) < 0;
  if not Result then exit;
  if p.X > p.Left_ then p.NewLine(23);
  i := p.Add(ikRow, '+ ' + text, cmToggleRef);
  p.ArgRef(i, ref);
  p.X := p.Items[i].R.Right;
end;

{ the columns of a table: its name first, its key last; the first few, and the rest behind "▸ n more" }
procedure ColumnTicks(p: TPage; st: TAppState; const table: string; const path: TLinkPath; few: Integer);
var
  t: TTableInfo;
  order: array of Integer;
  i, k, shown: Integer;
  key: string;
  all: Boolean;

  procedure Put(c: Integer);
  begin
    Insert(c, order, Length(order));
  end;

begin
  t := st.Source.Info(table);
  order := nil;
  if Length(path) = 0 then
    for i := 0 to High(t.Columns) do Put(i)           { the view's own table: as it is }
  else
  begin
    if t.NameColumn >= 0 then Put(t.NameColumn);
    for i := 0 to High(t.Columns) do
      if (i <> t.NameColumn) and ((Length(t.Key) = 0) or (i <> t.Key[0])) then Put(i);
    if (Length(t.Key) > 0) and (t.Key[0] <> t.NameColumn) then Put(t.Key[0]);
  end;
  key := table + '/' + NodeKey(path);
  all := st.AllColumns.IndexOf(key) >= 0;
  shown := 0;
  for k := 0 to High(order) do
    if all or (Length(path) = 0) or (k < few) then
    begin
      Tick(p, st, t.Columns[order[k]].Name, PathRef(path, t.Columns[order[k]].Name));
      Inc(shown);
    end;
  if shown < Length(order) then
  begin
    if p.X > p.Left_ then p.NewLine(23);
    i := p.Add(ikLink, '▸ ' + IntToStr(Length(order) - shown) + ' more', cmMoreColumns);
    p.Arg(i, 0, key);
  end;
  p.NewLine(24);
end;

{ a line of small grey words, broken where the panel ends }
procedure Muted(p: TPage; const s: string);
var
  word, line: string;
begin
  line := '';
  for word in s.Split(' ') do
    if (line <> '') and (p.X + p.Measure(line + ' ' + word, [isSmall]) > p.Width - S_(10)) then
    begin
      p.Add(ikText, line, 0, [isMuted, isSmall]);
      p.NewLine(18);
      line := '  ' + word;
    end
    else if line = '' then line := word
    else line := line + ' ' + word;
  p.Add(ikText, line, 0, [isMuted, isSmall]);
  p.NewLine(18);
end;

procedure Node(p: TPage; st: TAppState; const from: string; const path: TLinkPath; const all: TBranches; i: Integer; topCount: Integer); forward;

procedure Inside(p: TPage; st: TAppState; const from: string; const path: TLinkPath; const b: TBranch);
var
  t: TTableInfo;
  c: TDbColumn;
  i, n, j: Integer;
  sub: TBranches;
  s: TSummary;
  key, sum, words: string;
  plain: Boolean;

  { a number that means something summed: not a key, not a pointer }
  function Addable(const col: TDbColumn; index: Integer): Boolean;
  var
    l: TLink;
    k: Integer;
  begin
    Result := col.Kind in [dkInteger, dkDecimal];
    for k in t.Key do
      if k = index then exit(False);        { a line's number, say, means nothing summed }
    for l in st.Source.Links do
      if (l.FromTable = b.Table) and InCols(l.FromCols, col.Name) then Result := False;
  end;

  procedure Only;
  var
    ref: TColRef;
    i, at, n: Integer;
    text: string;
    on_: Boolean;
  begin
    if not b.One then ref := PathRef(path, '', suCount)
    else if b.Forward then ref := PathRef(path, b.Link.ToCols[0])
    else ref := PathRef(path, b.Link.FromCols[0]);
    at := st.FilterOn(ref);
    p.NewLine(4);
    p.Add(ikText, 'Only rows', 0, [isMuted, isSmall]);
    p.Gap(6);
    for n := 0 to 1 do
    begin
      if b.One then
      begin
        if n = 0 then text := 'with one' else text := 'without';
        on_ := (at >= 0) and (st.View.Filter[at].Op = foNotEmpty) and (n = 0);
        if n = 1 then on_ := (at >= 0) and (st.View.Filter[at].Op = foEmpty);
      end
      else
      begin
        if n = 0 then text := 'with some' else text := 'with none';
        on_ := (at >= 0) and (Length(st.View.Filter[at].Values) = 1) and (st.View.Filter[at].Values[0].Text = '0') and
          (((n = 0) and (st.View.Filter[at].Op = foMore)) or ((n = 1) and (st.View.Filter[at].Op = foIs)));
      end;
      if on_ then i := p.Add(ikButton, text, cmOnlyWith, [isSmall, isOn]) else i := p.Add(ikButton, text, cmOnlyWith, [isSmall]);
      p.Arg(i, n);
      p.ArgRef(i, ref);
      p.Gap(4);
    end;
    p.NewLine(24);
  end;

begin
  t := st.Source.Info(b.Table);
  if b.Through then
  begin
    n := 0;
    if st.Rows.Count > 0 then
    begin
      n := st.Rows.RelatedCount(st.Row, path);
      if n < 0 then Muted(p, 'counting the rows for this line…')
      else
      begin
        if n = 1 then words := '1 ' + One(TableLabel(st.Source, b.Table))
        else words := Thousands(n) + ' ' + TableLabel(st.Source, b.Table);
        Muted(p, One(TableLabel(st.Source, st.View.Table)) + ' ' + st.Rows.RowKey(st.Row) + ' ↔ ' + words + ', each counted once');
      end;
    end;
    Muted(p, TableLabel(st.Source, b.Link.FromTable) + ' says which belong together');
    Tick(p, st, 'how many (COUNT)', PathRef(path, '', suCount));
    p.NewLine(24);
    if n > 0 then
    begin
      i := p.Add(ikButton, 'Open the ' + Rows_(n) + ' ›', cmOpenRows, [isSmall]);
      p.ArgRef(i, PathRef(path, ''));
      p.NewLine(22);
    end;
    Only;
    exit;
  end;
  if b.One then
  begin
    if st.Rows.Count > 0 then Muted(p, One(TableLabel(st.Source, st.View.Table)) + ' ' + st.Rows.RowKey(st.Row) + ' → ' + ExampleOf(st, path, b.Table));
    if b.Link.Origin = loDeclared then words := 'foreign key ' else words := 'your link: ';
    Muted(p, words + LinkSaid(st.Source, b.Link));
    ColumnTicks(p, st, b.Table, path, 4);
  end
  else
  begin
    if st.Rows.Count > 0 then
    begin
      n := st.Rows.RelatedCount(st.Row, path);
      if n < 0 then Muted(p, 'counting the rows for this line…')
      else Muted(p, One(TableLabel(st.Source, st.View.Table)) + ' ' + st.Rows.RowKey(st.Row) + ' ← ' + Rows_(n) + ', so shown as one number:');
    end
    else n := 0;
    Tick(p, st, 'how many (COUNT)', PathRef(path, '', suCount));
    sum := '';
    for j := 0 to High(t.Columns) do
      if (sum = '') and Addable(t.Columns[j], j) then sum := t.Columns[j].Name;
    if sum <> '' then Tick(p, st, 'total of ' + sum + ' (SUM)', PathRef(path, sum, suSum))
    else
    begin
      p.NewLine(20);
      p.Add(ikText, 'no number columns, so no total', 0, [isMuted, isSmall]);
    end;
    p.NewLine(24);
    key := 'sums/' + NodeKey(path);
    if st.Expanded.IndexOf(key) < 0 then
    begin
      i := p.Add(ikLink, '▸ average, smallest, largest', cmNode);
      p.Arg(i, 0, key);
      p.NewLine(23);
    end
    else
      for j := 0 to High(t.Columns) do
      begin
        c := t.Columns[j];
        plain := Addable(c, j);
        if not (plain or (c.Kind = dkDate)) then continue;
        Muted(p, c.Name);
        for s := suSum to suLargest do
          if plain or (s in [suSmallest, suLargest]) then Tick(p, st, SummaryWords[s], PathRef(path, c.Name, s));
        p.NewLine(23);
      end;
    if n > 0 then
    begin
      i := p.Add(ikButton, 'Open the ' + Rows_(n) + ' ›', cmOpenRows, [isSmall]);
      p.ArgRef(i, PathRef(path, ''));
      p.NewLine(22);
    end;
    if Length(path) = 1 then
    begin
      i := p.Add(ikButton, 'One row for each ' + TableLabel(st.Source, b.Table) + ' row', cmOneRow, [isSmall]);
      p.ArgRef(i, PathRef(path, ''));
      p.NewLine(24);
    end;
  end;
  { "has one / has none": which lines are shown, as a filter that is said above the grid }
  Only;
  { a link that was guessed can be wrong: there is always a way back }
  if b.Link.Origin <> loDeclared then
  begin
    if not b.One then
      Muted(p, 'your link: ' + LinkSaid(st.Source, b.Link));
    i := p.Add(ikButton, 'Stop using this link', cmDropLink, [isSmall]);
    p.Arg(i, 0, LinkKey(b.Link));
    p.NewLine(24);
  end;
  if Length(path) < 3 then
  begin
    sub := Branches(st, b.Table, path);
    for i := 0 to High(sub) do
      Node(p, st, b.Table, BranchPath(path, sub[i]), sub, i, 0);
  end;
end;

{ topCount: how many related tables the view's own table has; 0: a step further on }
procedure Node(p: TPage; st: TAppState; const from: string; const path: TLinkPath; const all: TBranches; i: Integer; topCount: Integer);
var
  b: TBranch;
  open: Boolean;
  key, head, mark, words: string;
  k, indent: Integer;
begin
  b := all[i];
  key := BranchKey(path, b);
  open := (st.Expanded.IndexOf(key) >= 0) or (topCount in [1..4]) and (st.Shut.IndexOf(key) < 0);
  if open then mark := '▾ ' else mark := '▸ ';
  head := BranchTitle(st, all, i, from);
  if b.One then words := 'ONE for each row' else words := 'SEVERAL for each row';
  if topCount > 0 then
  begin
    p.NewLine(4);
    k := p.Add(ikLink, mark + head, cmNode);
    p.Arg(k, Ord(open), key);
    p.Gap;
    if p.X + p.Measure(words, [isSmall]) > p.Width - S_(8) then
    begin
      p.NewLine(20);
      p.Gap(14);
    end;
    p.Add(ikText, words, 0, [isSmall]);
    p.NewLine(20);
    if b.Through then Muted(p, 'many-to-many') else if b.One then Muted(p, 'many-to-one') else Muted(p, 'one-to-many');
  end
  else
  begin
    words := 'through ' + EndSaid(st.Source, b.Link.FromTable, b.Link.FromCols);
    if p.X + p.WidthOf(ikLink, mark + head + ', ' + words, [isSmall]) <= p.Width - S_(8) then
    begin
      k := p.Add(ikLink, mark + head + ', ' + words, cmNode, [isSmall]);
      p.Arg(k, Ord(open), key);
    end
    else
    begin
      k := p.Add(ikLink, mark + head, cmNode, [isSmall]);
      p.Arg(k, Ord(open), key);
      p.NewLine(18);
      p.Add(ikText, '    ' + words, 0, [isSmall, isMuted]);
    end;
    p.NewLine(20);
  end;
  if open then
  begin
    indent := p.Left_;
    p.Left_ := p.Left_ + S_(14);
    p.X := p.Left_;
    Inside(p, st, from, path, b);
    p.Left_ := indent;
    p.X := indent;
  end;
end;

procedure Found(p: TPage; st: TAppState; const find: string);
var
  root: string;
  any: Boolean;

  procedure Look(const table: string; const path: TLinkPath; depth: Integer);
  var
    t: TTableInfo;
    c: TDbColumn;
    b: TBranch;
    way: string;
  begin
    t := st.Source.Info(table);
    for c in t.Columns do
      if Pos(LowerCase(find), LowerCase(c.Name)) > 0 then
      begin
        any := True;
        Tick(p, st, c.Name, PathRef(path, c.Name));
        if Length(path) = 0 then way := 'this table' else way := table + ', ' + ColTitle(st.Source, PathRef(path, c.Name));
        p.NewLine(20);
        Muted(p, '      ' + way);
      end;
    if depth < 2 then
      for b in Branches(st, table, path) do
        if b.One then Look(b.Table, AddStep(path, b.Link, b.Forward), depth + 1);
  end;

begin
  root := st.View.Table;
  any := False;
  Look(root, nil, 0);
  if not any then Muted(p, 'No column with "' + find + '" within two steps.');
end;

function NoneDeclared(st: TAppState): Boolean;
var
  l: TLink;
begin
  for l in st.Source.Links do
    if l.Origin = loDeclared then exit(False);
  Result := True;
end;

function ColumnNames(st: TAppState; const table: string): TStringArray;
var
  t: TTableInfo;
  i: Integer;
begin
  t := st.Source.Info(table);
  Result := nil;
  SetLength(Result, Length(t.Columns));
  for i := 0 to High(t.Columns) do Result[i] := t.Columns[i].Name;
end;

{ the left-hand list: what is shown, in order.  Dragged into another order, or taken away with its ×.  While something
  is looked for only those that match are listed, and they are not dragged: the places between them would not be true }
procedure BuildShown(p: TPage; st: TAppState; const find: string);
var
  i, k: Integer;
  title: string;
begin
  p.Clear;
  p.OnPanel := True;
  p.Left_ := S_(10);
  p.X := p.Left_;
  p.Add(ikText, 'SHOWN, drag to reorder', 0, [isHeading, isSmall]);
  p.NewLine(22);
  if Length(st.View.Columns) > 1 then
  begin
    p.Add(ikButton, 'Keep only the first', cmHideAll, [isSmall]);
    p.NewLine(24);
  end;
  for i := 0 to High(st.View.Columns) do
  begin
    title := ColTitle(st.Source, st.View.Columns[i]);
    if (find <> '') and (Pos(LowerCase(find), LowerCase(title)) = 0) then continue;
    k := p.Add(ikChip, title, cmToggleRef);
    p.Arg(k, i);
    p.ArgRef(k, st.View.Columns[i]);
    if st.View.Columns[i].Formula <> '' then p.Words(k, cmCalc) else p.Words(k, cmNoop);
    if (Length(st.View.Columns) > 1) and (find = '') then p.Draggable(k, cmMoveCol);
    p.NewLine(27);
  end;
  p.NewLine(4);
  k := p.Add(ikButton, '+ Calculated', cmCalc);
  p.ArgRef(k, ColRef(''));
  p.Done;
end;

procedure BuildPanel(p: TPage; st: TAppState; const find: string);
var
  root: string;
  all: TBranches;
  i, k, j, found_, tried, n, direct: Integer;
  order: array of Integer;
  share: array of Double;
  l: TLink;
  s: string;
  path: TLinkPath;
begin
  p.Clear;
  p.OnPanel := True;
  p.Left_ := S_(10);
  p.X := p.Left_;
  root := st.View.Table;
  if find <> '' then
  begin
    Found(p, st, find);
    p.Done;
    exit;
  end;
  if st.Source.Related and NoneDeclared(st) then
  begin
    Muted(p, 'This database declares no foreign keys. mkdata suggests links from names and checks them against the data.');
    p.NewLine(8);
  end;
  p.Add(ikText, 'ADD', 0, [isHeading, isSmall]);
  p.NewLine(22);
  p.Add(ikText, TableLabel(st.Source, root), 0);
  p.Gap;
  p.Add(ikText, 'this table', 0, [isMuted, isSmall]);
  p.NewLine(24);
  n := 0;
  for s in ColumnNames(st, root) do
    if FindColumn(st.View, ColRef(s)) < 0 then Inc(n);
  if n = 0 then Muted(p, 'all its columns are shown')
  else
  begin
    if n > 1 then
    begin
      p.Add(ikButton, 'Add all ' + IntToStr(n), cmShowAllCols, [isSmall]);
      p.NewLine(24);
    end;
    ColumnTicks(p, st, root, nil, 6);
  end;
  all := Branches(st, root, nil);
  { the ways across go-betweens do not make the panel so full that everything is shut }
  direct := 0;
  for i := 0 to High(all) do
    if not all[i].Through then Inc(direct);
  for i := 0 to High(all) do
    Node(p, st, root, BranchPath(nil, all[i]), all, i, direct);

  { suggested links, best first }
  order := nil;
  share := nil;
  SetLength(share, Length(st.Suggested));
  for i := 0 to High(st.Suggested) do
  begin
    l := st.Suggested[i];
    if (l.FromTable <> root) and (l.ToTable <> root) then continue;
    st.Source.CheckLink(l, 1000, found_, tried);
    { not known yet keeps its place in the middle }
    if tried > 0 then share[i] := found_ / tried else if tried < 0 then share[i] := 0.5 else share[i] := -1;
    j := 0;
    while (j < Length(order)) and (share[order[j]] >= share[i]) do Inc(j);
    Insert(i, order, j);
  end;
  if Length(order) > 0 then
  begin
    p.NewLine(12);
    p.Add(ikText, 'SUGGESTED', 0, [isHeading, isSmall]);
    p.NewLine(20);
    Muted(p, 'not declared in the database; judged by name');
    for n := 0 to High(order) do
    begin
      i := order[n];
      l := st.Suggested[i];
      if l.FromTable = root then s := l.ToTable else s := l.FromTable;
      p.Add(ikText, TableLabel(st.Source, s) + ',', 0, [isSmall]);
      p.NewLine(18);
      Muted(p, 'by ' + EndSaid(st.Source, l.FromTable, l.FromCols) + ' = ' + EndSaid(st.Source, l.ToTable, l.ToCols));
      st.Source.CheckLink(l, 1000, found_, tried);
      if tried < 0 then s := 'checking against the data…'
      else if tried = 0 then s := 'not checked against the data'
      else
      begin
        s := Thousands(found_) + ' of ' + Thousands(tried) + ' ' + TableLabel(st.Source, l.FromTable) + ' tried have such ' +
          One(TableLabel(st.Source, l.ToTable)) + ' row';
        if found_ * 2 < tried then
        begin
          Muted(p, 'the names fit, the data does not:');
        end;
      end;
      Muted(p, s);
      k := p.Add(ikButton, 'Use this link', cmUseLink, [isSmall]);
      p.Arg(k, i);
      p.Gap;
      k := p.Add(ikButton, 'Not related', cmRefuseLink, [isSmall]);
      p.Arg(k, i);
      p.NewLine(30);
    end;
  end;
  if not st.Source.Related then
  begin
    p.NewLine(12);
    Muted(p, 'Columns from related tables come');
    Muted(p, 'in a later version. The Definition');
    Muted(p, 'shows the foreign keys.');
    p.Done;
    exit;
  end;
  if (Length(all) = 0) and (Length(order) = 0) then
  begin
    Muted(p, 'No links from or to ' + root + ' are declared,');
    Muted(p, 'and none could be guessed.');
  end;
  p.NewLine(16);
  p.Add(ikButton, 'Link another table...', cmLinkByHand, [isSmall]);
  p.Gap;
  p.Add(ikButton, 'All links...', cmLinks, [isSmall]);
  p.NewLine(26);
  if st.Why <> '' then p.Add(ikText, st.Why, 0, [isAccent, isSmall]);
  path := nil;
  p.Done;
end;

procedure Heading(p: TPage; const s: string);
begin
  p.Add(ikText, s, 0, [isHeading]);
  p.NewLine(28);
end;

{ every link of the database, and the making of one by hand }
procedure BuildLinksPage(p: TPage; st: TAppState);
var
  l: TLink;
  t, o: TTableInfo;
  c, here: TDbColumn;
  name, key, s: string;
  i, k, j, found_, tried: Integer;
  pending, any: Boolean;
  order: array of Integer;
  share: array of Double;

  function Said(const l: TLink): string;
  begin
    Result := LinkSaid(st.Source, l);
  end;

  procedure Line(const text: string; style: TItemStyle = []);
  begin
    p.Add(ikText, text, 0, style);
    p.NewLine(22);
  end;

  procedure Pick(const text: string; cmd: Integer; const value: string; chosen: Boolean; const no: string);
  var
    j: Integer;
  begin
    if p.X + p.WidthOf(ikButton, text, [isSmall]) > p.Width - S_(16) then p.NewLine(26);
    if chosen then j := p.Add(ikButton, text, cmd, [isSmall, isOn]) else j := p.Add(ikButton, text, cmd, [isSmall]);
    p.Arg(j, 0, value);
    if no <> '' then p.Refuse(j, text + ': ' + no);
    p.Gap(3);
  end;

  { how the data agrees with a link }
  function Fit(const l: TLink): string;
  var
    found_, tried_: Integer;
  begin
    st.Source.CheckLink(l, 1000, found_, tried_);
    if tried_ < 0 then Result := 'checking against the data…'
    else if tried_ = 0 then Result := 'not checked against the data'
    else if found_ = tried_ then Result := 'all of ' + Thousands(tried_) + ' values tried are there'
    else Result := Thousands(found_) + ' of ' + Thousands(tried_) + ' values tried are there';
  end;

  function Numeric(k: TDbKind): Boolean;
  begin
    Result := k in [dkInteger, dkDecimal];
  end;

  { which column here matches the column 'target' of the other table's key }
  procedure Also(const target: string; kind: TDbKind; const t: TTableInfo; const chosen: string);
  var
    c: TDbColumn;
    j: Integer;
    no: string;
  begin
    Line('And which column of ' + TableLabel(st.Source, st.Hand.FromTable) + ' holds ' +
      EndSaid(st.Source, st.Hand.ToTable, [target]) + '?');
    for c in t.Columns do
    begin
      if not ((c.Kind = kind) or (Numeric(c.Kind) and Numeric(kind))) then no := 'it holds another kind of value'
      else if InCols(st.Hand.FromCols, c.Name) and (c.Name <> chosen) then no := 'it is used for another column already'
      else no := '';
      if p.X + p.WidthOf(ikButton, c.Name, [isSmall]) > p.Width - S_(16) then p.NewLine(26);
      if c.Name = chosen then j := p.Add(ikButton, c.Name, cmHandAlso, [isSmall, isOn]) else j := p.Add(ikButton, c.Name, cmHandAlso, [isSmall]);
      p.Arg(j, 0, target, c.Name);
      if no <> '' then p.Refuse(j, c.Name + ': ' + no);
      p.Gap(3);
    end;
    p.NewLine(30);
  end;

  procedure Show(const table, column: string);
  var
    s: string;
    pending: Boolean;
  begin
    s := st.Source.Examples(table, column, pending);
    if pending then s := '…';
    Line('for example  ' + TableLabel(st.Source, table) + '.' + column + ' holds  ' + Cut(s, 80), [isMuted]);
  end;

  procedure ByHand;
  var
    i, k, at, f: Integer;
    t, o: TTableInfo;
    c, here: TDbColumn;
    name, from, chosen, s: string;
    l: TLink;
    key: Boolean;
  begin
    Heading(p, 'LINK BY HAND');
    t := st.Source.Info(st.Hand.FromTable);
    from := '';
    if Length(st.Hand.FromCols) > 0 then from := st.Hand.FromCols[0];
    Line('1. Which column of ' + TableLabel(st.Source, st.Hand.FromTable) + ' holds the number (or code)?');
    for c in t.Columns do
    begin
      s := '';
      for l in st.Source.Links do
        if (l.FromTable = st.Hand.FromTable) and (Length(l.FromCols) = 1) and (l.FromCols[0] = c.Name) then s := 'it has a link already';
      Pick(c.Name, cmHandColumn, c.Name, from = c.Name, s);
    end;
    p.NewLine(30);
    f := st.Source.ColumnIndex(st.Hand.FromTable, from);
    if f < 0 then exit;
    here := t.Columns[f];
    Line('2. A row of which table does it mean?');
    for name in st.Source.Tables do
      if st.Source.Info(name).Kind = tkTable then
        Pick(TableLabel(st.Source, name), cmHandTable, name, st.Hand.ToTable = name, '');
    p.NewLine(30);
    chosen := '';
    if Length(st.Hand.ToCols) > 0 then chosen := st.Hand.ToCols[0];
    if st.Hand.ToTable <> '' then
    begin
      o := st.Source.Info(st.Hand.ToTable);
      Line('3. Which column there holds the same?');
      for i := 0 to High(o.Columns) do
      begin
        c := o.Columns[i];
        key := False;
        for k := 0 to High(o.Key) do key := key or (o.Key[k] = i);
        if not ((c.Kind = here.Kind) or (Numeric(c.Kind) and Numeric(here.Kind))) then s := 'it holds another kind of value than ' + here.Name
        else if not (c.Unique or key) then s := 'the same value can be there twice'
        else if (st.Hand.ToTable = st.Hand.FromTable) and (c.Name = from) then s := 'it is the same column'
        else s := '';
        Pick(c.Name, cmHandTarget, c.Name, chosen = c.Name, s);
      end;
      p.NewLine(30);
    end;
    Show(st.Hand.FromTable, from);
    if chosen = '' then exit;
    Show(st.Hand.ToTable, chosen);
    p.NewLine(6);
    { one of a key of several is not enough to tell a row: the others are asked for }
    at := st.Source.ColumnIndex(st.Hand.ToTable, chosen);
    if (at >= 0) and not o.Columns[at].Unique and (Length(o.Key) > 1) then
    begin
      Line(chosen + ' alone can mean several rows of ' + TableLabel(st.Source, st.Hand.ToTable) + ': its key has ' +
        IntToStr(Length(o.Key)) + ' columns.');
      for k := 0 to High(o.Key) do
      begin
        c := o.Columns[o.Key[k]];
        if c.Name = chosen then continue;
        s := '';
        for i := 0 to High(st.Hand.ToCols) do
          if st.Hand.ToCols[i] = c.Name then s := st.Hand.FromCols[i];
        Also(c.Name, c.Kind, t, s);
      end;
    end;
    if st.HandReady then
    begin
      Line(Said(st.Hand) + ':  ' + Fit(st.Hand));
      p.Add(ikButton, 'Use this link', cmHandUse, [isOn]);
      p.NewLine(30);
      Line('kept on this computer; nothing is written into the database', [isMuted, isSmall]);
    end;
    p.NewLine(20);
  end;

begin
  p.Clear;
  p.Left_ := S_(12);
  p.X := p.Left_;
  p.Y := S_(8);
  if st.Hand.FromTable <> '' then ByHand;
  Heading(p, 'IN USE');
  any := False;
  for l in st.Source.Links do
  begin
    any := True;
    p.Add(ikText, Said(l), 0);
    p.Gap(16);
    case l.Origin of
      loDeclared: p.Add(ikText, 'declared in the database (foreign key)', 0, [isMuted, isSmall]);
      loUser: p.Add(ikText, 'your own', 0, [isMuted, isSmall]);
      loSuggested: p.Add(ikText, 'suggested by mkdata, accepted by you', 0, [isMuted, isSmall]);
    end;
    if l.Origin <> loDeclared then
    begin
      p.Gap(12);
      k := p.Add(ikButton, 'Stop using', cmDropLink, [isSmall]);
      p.Arg(k, 0, LinkKey(l));
    end;
    p.NewLine(26);
  end;
  if not any then Line('none yet', [isMuted]);
  p.NewLine(12);

  if Length(st.Suggested) > 0 then
  begin
    Heading(p, 'SUGGESTED: not used until you say so');
    { those the data agrees with first }
    order := nil;
    SetLength(order, Length(st.Suggested));
    share := nil;
    SetLength(share, Length(st.Suggested));
    for i := 0 to High(st.Suggested) do
    begin
      st.Source.CheckLink(st.Suggested[i], 1000, found_, tried);
      if tried > 0 then share[i] := found_ / tried else if tried < 0 then share[i] := 0.5 else share[i] := -1;
      j := i;
      while (j > 0) and (share[order[j - 1]] < share[i]) do
      begin
        order[j] := order[j - 1];
        Dec(j);
      end;
      order[j] := i;
    end;
    for i in order do
    begin
      l := st.Suggested[i];
      p.Add(ikText, Said(l), 0);
      p.Gap(16);
      p.Add(ikText, Fit(l), 0, [isMuted, isSmall]);
      p.Gap(12);
      k := p.Add(ikButton, 'Use', cmUseLink, [isSmall]);
      p.Arg(k, i);
      p.Gap(4);
      k := p.Add(ikButton, 'Not related', cmRefuseLink, [isSmall]);
      p.Arg(k, i);
      p.NewLine(26);
    end;
    p.NewLine(12);
  end;

  if Length(st.Refusals) > 0 then
  begin
    Heading(p, 'NOT RELATED, you said');
    for key in st.Refusals do
      if st.LinkFromKey(key, l) then
      begin
        p.Add(ikText, Said(l), 0, [isMuted]);
        p.Gap(16);
        k := p.Add(ikButton, 'Suggest again', cmOfferAgain, [isSmall]);
        p.Arg(k, 0, key);
        p.NewLine(26);
      end;
    p.NewLine(12);
  end;

  p.Done;
end;

{ above the list: it does not scroll; the find field lies on it }
procedure BuildPanelHead(p: TPage; const title: string);
begin
  p.Clear;
  p.OnPanel := True;
  p.Left_ := S_(10);
  p.X := p.Left_;
  p.Y := S_(8);
  p.Add(ikText, title, 0, [isHeading, isSmall]);
  p.X := p.Width - S_(36);
  p.Add(ikButton, '×', cmPanelClose);
  p.Done;
end;

procedure BuildRecord(p: TPage; st: TAppState);
var
  t: TTableInfo;
  c: TDbColumn;
  i, k, bottom, right, valueX, n: Integer;
  v: TDbValue;
  l: TLink;
  key, name, s: string;
  b: TBranches;
  path: TLinkPath;
  wide, changed: Boolean;
begin
  p.Clear;
  if not st.HasTable or (st.Rows.Count = 0) then
  begin
    p.Done;
    exit;
  end;
  t := st.Source.Info(st.View.Table);
  wide := p.Width >= S_(760);
  if wide then right := p.Width * 55 div 100 else right := S_(12);
  valueX := S_(150);
  p.Y := S_(8);
  p.X := p.Width - S_(190);
  i := p.Add(ikButton, '‹ Previous', cmPrev);
  if st.Row = 0 then p.Refuse(i, 'Previous: this is the first row');
  p.Gap;
  i := p.Add(ikButton, 'Next ›', cmNext);
  if st.Row >= st.Rows.Count - 1 then p.Refuse(i, 'Next: this is the last row');
  p.NewLine(30);
  if st.Why <> '' then
  begin
    p.Add(ikText, st.Why, 0, [isAlert]);
    p.NewLine(24);
  end;
  bottom := p.Y;
  for i := 0 to High(t.Columns) do
  begin
    c := t.Columns[i];
    p.X := p.Left_;
    p.Add(ikText, c.Name, 0, [isMuted]);
    p.X := valueX;
    v := st.Rows.ValueOf(st.Row, ColRef(c.Name));
    changed := (st.Edit <> nil) and st.Edit.IsKey(st.Rows.RowKey(st.Row)) and st.Edit.Changed(i, v);
    if (st.Source.WhyNotWritable(st.View.Table) = '') and (st.Source.WhyColumnNotWritable(st.View.Table, i) = '')
      and (v.State <> dsPending) and (Copy(v.Text, 1, 9) <> '(binary, ') then
    begin
      if v.State = dsNull then s := 'NULL (no value)' else s := ShowValue(c.Kind, v);
      if s = '' then s := '(empty text)';
      if changed then s := EditMark + s;
      k := p.Add(ikButton, Cut(s, 34), cmEditField);
      p.Arg(k, i);
      if (v.State = dsFull) and (Length(v.Text) > 34) then
      begin
        p.Gap;
        k := p.Add(ikButton, 'Show all', cmShowAll, [isSmall]);
        p.Arg(k, 0, v.Text);
      end;
    end
    else if v.State = dsNull then p.Add(ikText, 'NULL (no value)', 0, [isMuted])
    else
    begin
      s := ShowValue(c.Kind, v);
      p.Add(ikText, Cut(s, 34), 0);
      if Length(s) > 34 then
      begin
        p.Gap;
        k := p.Add(ikButton, 'Show all', cmShowAll, [isSmall]);
        p.Arg(k, 0, v.Text);
      end;
    end;
    if (Length(t.Key) > 0) and (t.Key[0] = i) then
    begin
      p.Gap(12);
      p.Add(ikText, 'primary key: tells the rows apart', 0, [isMuted, isSmall]);
    end
    else if st.LinkAt(ColRef(c.Name), l) and (v.State <> dsNull) then
      if st.FindTarget(l, st.Row, key, name) then
      begin
        Delete(name, 1, Length(key) + 1);
        p.Gap;
        p.Add(ikText, Cut(name, 18), 0);
        p.Gap;
        k := p.Add(ikButton, 'Open ›', cmOpenLink, [isSmall]);
        p.Arg(k, 0, LinkKey(l));
      end
      else
      begin
        p.Gap;
        { a database keeps its declared keys: what is not here yet is on its way }
        if st.LookPending then p.Add(ikText, '…', 0, [isMuted])
        else p.Add(ikText, '(not in ' + l.ToTable + ')', 0, [isMuted]);
      end;
    p.NewLine(26);
  end;
  { the calculated columns of the view, after the table's own }
  for i := 0 to High(st.View.Columns) do
  begin
    if st.View.Columns[i].Formula = '' then continue;
    p.X := p.Left_;
    p.Add(ikText, Cut(st.View.Columns[i].Column, 18), 0, [isMuted]);
    p.X := valueX;
    v := st.Rows.ValueOf(st.Row, st.View.Columns[i]);
    if v.State = dsNull then p.Add(ikText, 'NULL (no value)', 0, [isMuted])
    else if v.State = dsPending then p.Add(ikText, '…', 0, [isMuted])
    else p.Add(ikText, Cut(ShowValue(RefKind(st.Source, st.View.Table, st.View.Columns[i]), v), 34), 0);
    p.Gap(12);
    p.Add(ikText, 'calculated', 0, [isMuted, isSmall]);
    p.NewLine(26);
  end;
  n := p.Y;

  p.Left_ := right;
  if wide then p.Y := bottom else p.Y := n + S_(10);
  p.X := right;
  b := Branches(st, st.View.Table, nil);
  if Length(b) > 0 then
  begin
    p.Add(ikText, 'RELATED TABLES', 0, [isHeading, isSmall]);
    p.NewLine(24);
    for i := 0 to High(b) do
    begin
      path := BranchPath(nil, b[i]);
      p.Add(ikText, BranchTitle(st, b, i, st.View.Table), 0);
      p.X := right + S_(170);
      if b[i].One then
      begin
        p.Add(ikText, 'ONE', 0, [isSmall, isMuted]);
        p.X := right + S_(240);
        if b[i].Forward and st.FindTarget(b[i].Link, st.Row, key, name) then
        begin
          Delete(name, 1, Length(key) + 1);
          p.Add(ikText, Cut(name, 14), 0);
          p.Gap;
          k := p.Add(ikButton, 'Open ›', cmOpenRows, [isSmall]);
          p.ArgRef(k, PathRef(path, ''));
        end
        else if st.Source.Deferred and st.LookPending then
          p.Add(ikText, '…', 0, [isMuted, isSmall])
        else p.Add(ikText, 'none', 0, [isMuted, isSmall]);
      end
      else
      begin
        p.Add(ikText, 'SEVERAL', 0, [isSmall, isMuted]);
        p.X := right + S_(240);
        n := st.Rows.RelatedCount(st.Row, path);
        if n < 0 then p.Add(ikText, '…', 0) else p.Add(ikText, IntToStr(n), 0);
        if n > 0 then
        begin
          p.Gap;
          k := p.Add(ikButton, 'Open ›', cmOpenRows, [isSmall]);
          p.ArgRef(k, PathRef(path, ''));
        end;
      end;
      p.NewLine(26);
    end;
  end;
  k := 0;
  for i := 0 to High(st.Suggested) do
  begin
    l := st.Suggested[i];
    if (l.FromTable <> st.View.Table) and (l.ToTable <> st.View.Table) then continue;
    if k = 0 then
    begin
      p.NewLine(10);
      p.Add(ikText, 'SUGGESTED, not declared in the database', 0, [isHeading, isSmall]);
      p.NewLine(24);
    end;
    Inc(k);
    if l.FromTable = st.View.Table then s := l.ToTable else s := l.FromTable;
    p.Add(ikText, TableLabel(st.Source, s) + ', by ' + EndSaid(st.Source, l.FromTable, l.FromCols), 0);
    p.Gap(12);
    n := p.Add(ikButton, 'Look at this link', cmLookLink, [isSmall]);
    p.Arg(n, i);
    p.NewLine(26);
  end;
  p.Done;
end;

procedure BuildDefinition(p: TPage; st: TAppState; const find: string);
const
  Heads: array[0..5] of string = ('name', 'type', 'NULL', 'default', 'comment', 'in row');
  Share: array[0..5] of Integer = (0, 19, 34, 48, 59, 82);     { percent of the width }
var
  t: TTableInfo;
  d: TTableDetails;
  c: TDbColumn;
  i, k, col: Integer;
  cell: array[0..5] of string;
  l: TLink;
  s, inRow: string;

  function At(n: Integer): Integer;
  begin
    Result := S_(12) + (p.Width - S_(20)) * Share[n] div 100;
  end;

  procedure Head(const text: string);
  begin
    p.NewLine(10);
    p.Add(ikText, text, 0, [isHeading, isSmall]);
    p.NewLine(22);
  end;

  { "table.column" that opens that table's definition }
  procedure Other(const table, text: string);
  var
    j: Integer;
  begin
    if p.X + p.WidthOf(ikLink, text) > p.Width - S_(10) then p.NewLine(22);
    j := p.Add(ikLink, text, cmDefTable);
    p.Arg(j, 0, table);
    p.Gap(20);
  end;

begin
  p.Clear;
  t := st.Source.Info(st.View.Table);
  d := st.Source.Details(st.View.Table);
  Head('COLUMNS');
  for i := 0 to 5 do
  begin
    p.X := At(i);
    s := Heads[i];
    if (i = 5) and (st.Rows.Count > 0) then s := 'in row ' + st.Rows.RowKey(st.Row);
    p.Add(ikText, s, 0, [isMuted, isSmall]);
  end;
  p.NewLine(20);
  for col := 0 to High(t.Columns) do
  begin
    c := t.Columns[col];
    if (find <> '') and (Pos(LowerCase(find), LowerCase(c.Name + ' ' + c.Comment)) = 0) then continue;
    inRow := '';
    if st.Rows.Count > 0 then inRow := ShowValue(c.Kind, st.Rows.ValueOf(st.Row, ColRef(c.Name)));
    cell[0] := c.Name;
    cell[1] := c.TypeName;
    if c.NotNull then cell[2] := 'not NULL' else cell[2] := 'may be NULL';
    if c.AutoNumber then cell[3] := 'automatic' else cell[3] := c.DefaultText;
    s := c.Comment;
    for k := 0 to High(t.Key) do
      if t.Key[k] = col then s := Trim('primary key  ' + s);
    for l in st.Source.Links do
      if (l.Origin = loDeclared) and (l.FromTable = t.Name) and InCols(l.FromCols, c.Name) then
        s := Trim('→ ' + EndSaid(st.Source, l.ToTable, l.ToCols) + '  ' + s);
    cell[4] := s;
    cell[5] := inRow;
    for i := 0 to 5 do
    begin
      p.X := At(i);
      if i < 5 then k := At(i + 1) - p.X else k := p.Width - p.X;
      s := cell[i];
      while (Length(UTF8Decode(s)) > 4) and (p.Measure(s) > k - S_(8)) do s := Cut(s, Length(UTF8Decode(s)) - 1);
      p.Add(ikText, s, 0);
    end;
    p.NewLine(23);
  end;

  Head('KEYS AND INDEXES');
  s := '';
  for k := 0 to High(t.Key) do
  begin
    if k > 0 then s := s + ', ';
    s := s + t.Columns[t.Key[k]].Name;
  end;
  if s <> '' then s := 'primary key (' + s + ')';
  if Length(d.Indexes) = 0 then              { else each is written out below }
  begin
    for c in t.Columns do
      if c.Unique then s := s + '      unique (' + c.Name + ')';
    for i := 0 to High(t.Indexed) do s := s + '      index (' + t.Indexed[i] + ')';
  end;
  if (s = '') and (Length(d.Indexes) = 0) then s := 'none';
  if s <> '' then
  begin
    p.Add(ikText, Trim(s), 0);
    p.NewLine(22);
  end;
  for s in d.Indexes do
  begin
    p.Add(ikText, s, 0);
    p.NewLine(22);
  end;
  Head('POINTS TO (foreign keys)');
  k := 0;
  for l in st.Source.Links do
    if (l.FromTable = t.Name) and (l.Origin = loDeclared) then
    begin
      Other(l.ToTable, StringReplace(ColList(l.FromCols), ',', ', ', [rfReplaceAll]) + ' → ' + EndSaid(st.Source, l.ToTable, l.ToCols));
      Inc(k);
    end;
  for s in d.ForeignKeys do
  begin
    p.Add(ikText, s, 0);
    p.NewLine(22);
    Inc(k);
  end;
  if k = 0 then p.Add(ikText, 'none', 0);
  { a sentence has ended its line already; links share one }
  if (k = 0) or (Length(d.ForeignKeys) = 0) then p.NewLine(22);
  Head('POINTED TO BY');
  k := 0;
  for l in st.Source.Links do
    if (l.ToTable = t.Name) and (l.Origin = loDeclared) then
    begin
      Other(l.FromTable, EndSaid(st.Source, l.FromTable, l.FromCols));
      Inc(k);
    end;
  for s in d.ReferencedBy do
  begin
    Other(s.Split(#9)[0], TableLabel(st.Source, s.Split(#9)[0]) + ': ' + s.Split(#9)[1]);
    Inc(k);
  end;
  if k = 0 then p.Add(ikText, 'none', 0);
  p.NewLine(22);
  Head('CHECKS AND TRIGGERS');
  for s in d.Checks do
  begin
    p.Add(ikText, 'check (' + s + ')', 0);
    p.NewLine(22);
  end;
  for s in d.Triggers do
  begin
    p.Add(ikText, 'trigger ' + s, 0);
    p.NewLine(22);
  end;
  if (Length(d.Checks) = 0) and (Length(d.Triggers) = 0) then p.Add(ikText, 'none', 0);
  if d.ViewText <> '' then
  begin
    Head('THE SQL THAT MAKES THIS VIEW');
    s := d.ViewText;
    while s <> '' do
    begin
      i := Length(s);
      while (i > 10) and (p.Measure(Copy(s, 1, i), [isMono, isSmall]) > p.Width - S_(30)) do Dec(i);
      if i < Length(s) then
      begin
        k := i;
        while (k > 10) and (s[k] <> ' ') do Dec(k);
        i := k;
      end;
      p.Add(ikText, Copy(s, 1, i), 0, [isMono, isSmall]);
      Delete(s, 1, i);
      p.NewLine(18);
    end;
  end;
  p.Done;
end;

end.
