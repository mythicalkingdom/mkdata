unit uViews;
{$mode objfpc}{$H+}
{ What can be done with a view without a window: the view a table opens with, the names of columns, links and
  filters, taking columns in and out, and the links that names can give (DESIGN section 4). }

interface

uses
  Classes, SysUtils, Math, uDataSource;

const
  { an operator in words, with the sign where it is well known }
  OpWords: array[TFilterOp] of string = ('is', 'is not', 'less than (<)', 'at most (<=)', 'more than (>)',
    'at least (>=)', 'between', 'is one of', 'contains', 'does not contain', 'starts with', 'is NULL or empty', 'has a value');
  SummaryWords: array[TSummary] of string = ('', 'how many', 'total', 'average', 'smallest', 'largest');
  SummaryTerms: array[TSummary] of string = ('', 'COUNT', 'SUM', 'AVG', 'MIN', 'MAX');

function CopyView(const v: TView): TView;
function DefaultView(src: TDataSource; const table: string): TView;
function ColRef(const column: string): TColRef;
function PathRef(const path: TLinkPath; const column: string; summary: TSummary = suNone): TColRef;
function AddStep(const path: TLinkPath; const link: TLink; forward: Boolean): TLinkPath;
function SamePath(const a, b: TLinkPath): Boolean;
function SameRef(const a, b: TColRef): Boolean;
function CalcRef(const name, formula: string): TColRef;
function FindColumn(const v: TView; const ref: TColRef): Integer;
{ in if it is out, out if it is in; a related column goes beside the foreign key it comes through }
procedure ToggleColumn(src: TDataSource; var v: TView; const ref: TColRef);

function StepTable(src: TDataSource; const step: TLinkStep): string;       { where the step ends }
function PathTable(src: TDataSource; const table: string; const path: TLinkPath): string;
function StepIsOne(src: TDataSource; const step: TLinkStep): Boolean;
function PathIsOne(src: TDataSource; const path: TLinkPath): Boolean;
function LinkRole(const link: TLink): string;                             { billing_address_id -> billing_address }
function ColTitle(src: TDataSource; const ref: TColRef): string;
function RefKind(src: TDataSource; const table: string; const ref: TColRef): TDbKind;
function RefTextual(src: TDataSource; const table: string; const ref: TColRef): Boolean;
function ShowValue(kind: TDbKind; const v: TDbValue): string;
{ does the column hold dates, with or without the time of day? }
function IsDated(src: TDataSource; const table: string; const ref: TColRef; out timed: Boolean): Boolean;
{ 'ordered by month' }
function GroupTitle(src: TDataSource; const view: TView; i: Integer): string;
function FilterText(src: TDataSource; const table: string; const f: TFilterItem): string;

{ links the database does not declare, judged by the names alone; nothing is checked or used here }
function SuggestLinks(src: TDataSource): TLinks;

{ a table that holds little but two links (order_lines, between orders and products) joins them many to many.
  one and two are its links out }
function IsGoBetween(src: TDataSource; const table: string; out one, two: TLink): Boolean;
{ a path that goes into such a table and straight on out of it }
function ThroughGoBetween(src: TDataSource; const path: TLinkPath; out between: string): Boolean;

{ 'orders.customer_id → customers.id', 'returns (order_id, line) → lines (order_id, line)' }
function LinkSaid(source: TDataSource; const link: TLink): string;
function EndSaid(source: TDataSource; const table: string; const cols: TStringArray): string;

{ a table as the screen names it: without its schema, unless another table has the same name }
function TableLabel(source: TDataSource; const table: string): string;

implementation

uses
  uCalc;

function IsGoBetween(src: TDataSource; const table: string; out one, two: TLink): Boolean;
const
  OwnAtMost = 3;                     { quantity, price, when: more, and it is a thing in its own right }
var
  t: TTableInfo;
  l: TLink;
  i, k, out_, own, keyed: Integer;
  pointedAt, inKey: Boolean;
begin
  one := Default(TLink);
  two := Default(TLink);
  Result := False;
  out_ := 0;
  pointedAt := False;
  for l in src.Links do
  begin
    if l.ToTable = table then pointedAt := True;
    if (l.FromTable <> table) or not l.ToUnique then continue;
    Inc(out_);
    if out_ = 1 then one := l else if out_ = 2 then two := l;
  end;
  if out_ <> 2 then exit;
  for i := 0 to High(one.FromCols) do
    if InCols(two.FromCols, one.FromCols[i]) then exit;
  t := src.Info(table);
  if t.Kind <> tkTable then exit;
  { a key that is exactly the two links says it outright }
  keyed := 0;
  for k := 0 to High(t.Key) do
    if InCols(one.FromCols, t.Columns[t.Key[k]].Name) or InCols(two.FromCols, t.Columns[t.Key[k]].Name) then Inc(keyed);
  if (keyed = Length(t.Key)) and (keyed = Length(one.FromCols) + Length(two.FromCols)) then exit(True);
  if pointedAt then exit;
  own := 0;
  for i := 0 to High(t.Columns) do
  begin
    inKey := False;
    for k := 0 to High(t.Key) do inKey := inKey or (t.Key[k] = i);
    if not inKey and not InCols(one.FromCols, t.Columns[i].Name) and not InCols(two.FromCols, t.Columns[i].Name) then Inc(own);
  end;
  Result := own <= OwnAtMost;
end;

function ThroughGoBetween(src: TDataSource; const path: TLinkPath; out between: string): Boolean;
var
  a, b, one, two: TLink;
begin
  between := '';
  Result := (Length(path) = 2) and not path[0].Forward and path[1].Forward and src.FindLink(path[0].Link, a) and
    src.FindLink(path[1].Link, b) and (a.FromTable = b.FromTable) and (path[0].Link <> path[1].Link) and
    IsGoBetween(src, a.FromTable, one, two);
  if Result then between := a.FromTable;
end;

function EndSaid(source: TDataSource; const table: string; const cols: TStringArray): string;
begin
  if Length(cols) = 1 then Result := TableLabel(source, table) + '.' + cols[0]
  else Result := TableLabel(source, table) + ' (' + StringReplace(ColList(cols), ',', ', ', [rfReplaceAll]) + ')';
end;

function LinkSaid(source: TDataSource; const link: TLink): string;
begin
  Result := EndSaid(source, link.FromTable, link.FromCols) + ' → ' + EndSaid(source, link.ToTable, link.ToCols);
end;

function CopyView(const v: TView): TView;
begin
  Result := v;
  SetLength(Result.Columns, Length(Result.Columns));      { each gets arrays of its own }
  SetLength(Result.Order, Length(Result.Order));
  SetLength(Result.Filter, Length(Result.Filter));
  SetLength(Result.Group, Length(Result.Group));
  SetLength(Result.GroupParts, Length(Result.GroupParts));
  SetLength(Result.Totals, Length(Result.Totals));
end;

function ColRef(const column: string): TColRef;
begin
  Result := Default(TColRef);
  Result.Column := column;
end;

function PathRef(const path: TLinkPath; const column: string; summary: TSummary): TColRef;
begin
  Result := Default(TColRef);
  Result.Path := path;
  Result.Column := column;
  Result.Summary := summary;
end;

function AddStep(const path: TLinkPath; const link: TLink; forward: Boolean): TLinkPath;
var
  i: Integer;
begin
  SetLength(Result, Length(path) + 1);
  for i := 0 to High(path) do Result[i] := path[i];
  Result[High(Result)].Link := LinkKey(link);
  Result[High(Result)].Forward := forward;
end;

function SamePath(const a, b: TLinkPath): Boolean;
var
  i: Integer;
begin
  Result := Length(a) = Length(b);
  if Result then
    for i := 0 to High(a) do
      if (a[i].Link <> b[i].Link) or (a[i].Forward <> b[i].Forward) then exit(False);
end;

function SameRef(const a, b: TColRef): Boolean;
begin
  Result := (a.Column = b.Column) and (a.Summary = b.Summary) and (a.Formula = b.Formula) and SamePath(a.Path, b.Path);
end;

function CalcRef(const name, formula: string): TColRef;
begin
  Result := Default(TColRef);
  Result.Column := name;
  Result.Formula := formula;
end;

function FindColumn(const v: TView; const ref: TColRef): Integer;
var
  i: Integer;
begin
  for i := 0 to High(v.Columns) do
    if SameRef(v.Columns[i], ref) then exit(i);
  Result := -1;
end;

procedure ToggleColumn(src: TDataSource; var v: TView; const ref: TColRef);
var
  i, at, j, n: Integer;
  link: TLink;
begin
  i := FindColumn(v, ref);
  if i >= 0 then
  begin
    Delete(v.Columns, i, 1);
    exit;
  end;
  at := Length(v.Columns);
  if (Length(ref.Path) > 0) and ref.Path[0].Forward and src.FindLink(ref.Path[0].Link, link) then
  begin
    j := -1;
    for n := 0 to High(link.FromCols) do j := Max(j, FindColumn(v, ColRef(link.FromCols[n])));
    if j >= 0 then
    begin
      at := j + 1;       { after the others that already came the same way }
      while (at < Length(v.Columns)) and (Length(v.Columns[at].Path) > 0) and
        (v.Columns[at].Path[0].Link = ref.Path[0].Link) and v.Columns[at].Path[0].Forward do Inc(at);
    end;
  end;
  Insert(ref, v.Columns, at);
end;

{ is this the one of a link's columns that stands furthest along in the table: what comes by the link goes after it }
function LastOf(const t: TTableInfo; const cols: TStringArray; const column: string): Boolean;
var
  i: Integer;
begin
  for i := High(t.Columns) downto 0 do
    if InCols(cols, t.Columns[i].Name) then exit(t.Columns[i].Name = column);
  Result := False;
end;

function DefaultView(src: TDataSource; const table: string): TView;
var
  t, other: TTableInfo;
  c: TDbColumn;
  l: TLink;
  added: Integer;
  links: TLinks;
begin
  Result := Default(TView);
  Result.Table := table;
  t := src.Info(table);
  links := src.Links;
  added := 0;
  for c in t.Columns do
  begin
    Insert(ColRef(c.Name), Result.Columns, Length(Result.Columns));
    for l in links do
      if (added < 3) and (l.Origin = loDeclared) and (l.FromTable = table) and LastOf(t, l.FromCols, c.Name) and l.ToUnique then
      begin
        other := src.Info(l.ToTable);
        if other.NameColumn < 0 then continue;
        Insert(PathRef(AddStep(nil, l, True), other.Columns[other.NameColumn].Name), Result.Columns, Length(Result.Columns));
        Inc(added);
      end;
  end;
end;

function StepTable(src: TDataSource; const step: TLinkStep): string;
var
  l: TLink;
begin
  Result := '';
  if src.FindLink(step.Link, l) then
    if step.Forward then Result := l.ToTable else Result := l.FromTable;
end;

function PathTable(src: TDataSource; const table: string; const path: TLinkPath): string;
begin
  if Length(path) = 0 then Result := table else Result := StepTable(src, path[High(path)]);
end;

function StepIsOne(src: TDataSource; const step: TLinkStep): Boolean;
var
  l: TLink;
begin
  Result := src.FindLink(step.Link, l) and ((step.Forward and l.ToUnique) or ((not step.Forward) and l.FromUnique));
end;

function PathIsOne(src: TDataSource; const path: TLinkPath): Boolean;
var
  s: TLinkStep;
begin
  for s in path do
    if not StepIsOne(src, s) then exit(False);
  Result := True;
end;

function LinkRole(const link: TLink): string;
const
  Ends: array[0..5] of string = ('id', 'no', 'nr', 'num', 'code', 'key');
var
  e: string;
  n: Integer;
begin
  if Length(link.FromCols) > 1 then exit(link.ToTable);
  Result := link.FromCols[0];
  for e in Ends do
  begin
    n := Length(Result) - Length(e) - 1;
    if (n > 0) and SameText(Copy(Result, n + 1, MaxInt), '_' + e) then exit(Copy(Result, 1, n));
  end;
  { a column named like the key it points to says nothing: the table does }
  Result := link.ToTable;
end;

function ColTitle(src: TDataSource; const ref: TColRef): string;
var
  s: TLinkStep;
  l: TLink;
  way, between: string;
  direct: Boolean;
  x, one, two: TLink;
begin
  if ref.Formula <> '' then exit(ref.Column);
  { a count through a go-between is a count of what is on the other side: "products: how many" }
  if (ref.Summary = suCount) and ThroughGoBetween(src, ref.Path, between) and src.FindLink(ref.Path[0].Link, l) and
    src.FindLink(ref.Path[1].Link, x) then
  begin
    { unless that table is also linked directly, and the two numbers would have one name }
    direct := False;
    way := x.ToTable;
    for x in src.Links do
      direct := direct or ((x.FromTable = way) and (x.ToTable = l.ToTable)) or ((x.ToTable = way) and (x.FromTable = l.ToTable)) or
        { or a second go-between reaches it }
        ((x.ToTable = l.ToTable) and (x.FromTable <> between) and IsGoBetween(src, x.FromTable, one, two) and
        ((one.ToTable = way) or (two.ToTable = way)));
    if direct then exit(TableLabel(src, way) + ' through ' + TableLabel(src, between) + ': how many');
    exit(TableLabel(src, way) + ': how many');
  end;
  way := '';
  for s in ref.Path do
  begin
    if not src.FindLink(s.Link, l) then continue;
    if way <> '' then way := way + ' › ';
    if not s.Forward then way := way + TableLabel(src, l.FromTable)
    else if LinkRole(l) = l.ToTable then way := way + TableLabel(src, l.ToTable)
    else way := way + LinkRole(l);
  end;
  if ref.Summary = suCount then Result := way + ': how many'
  else if ref.Summary <> suNone then Result := way + ': ' + SummaryWords[ref.Summary] + ' of ' + ref.Column
  else if way = '' then Result := ref.Column
  else Result := way + ' › ' + ref.Column;
end;

function RefKind(src: TDataSource; const table: string; const ref: TColRef): TDbKind;
var
  t, why: string;
  c: Integer;
  calc: TCalc;
begin
  if ref.Formula <> '' then
  begin
    Result := dkText;
    calc := CompileCalc(src, table, ref.Formula, why);
    if calc <> nil then Result := calc.Kind;
    calc.Free;
    exit;
  end;
  if ref.Summary = suCount then exit(dkInteger);
  if ref.Summary in [suSum, suAverage] then exit(dkDecimal);
  t := PathTable(src, table, ref.Path);
  c := src.ColumnIndex(t, ref.Column);
  if c < 0 then Result := dkText else Result := src.Info(t).Columns[c].Kind;
end;

function RefTextual(src: TDataSource; const table: string; const ref: TColRef): Boolean;
var
  t: string;
  c: Integer;
begin
  if ref.Formula <> '' then exit(RefKind(src, table, ref) = dkText);
  if ref.Summary in [suCount, suSum, suAverage] then exit(False);
  t := PathTable(src, table, ref.Path);
  c := src.ColumnIndex(t, ref.Column);
  Result := (c < 0) or src.Info(t).Columns[c].Textual;
end;

function IsDated(src: TDataSource; const table: string; const ref: TColRef; out timed: Boolean): Boolean;
var
  t, what: string;
  c: Integer;
begin
  timed := False;
  if ref.Formula <> '' then exit(False);
  if ref.Summary in [suCount, suSum, suAverage] then exit(False);
  t := PathTable(src, table, ref.Path);
  c := src.ColumnIndex(t, ref.Column);
  if c < 0 then exit(False);
  what := LowerCase(src.Info(t).Columns[c].TypeName);
  timed := (Pos('timestamp', what) = 1) or (Pos('datetime', what) = 1);
  Result := timed or (Pos('date', what) = 1);
end;

function GroupTitle(src: TDataSource; const view: TView; i: Integer): string;
begin
  Result := ColTitle(src, view.Group[i]);
  case GroupPart(view, i) of
    dpYear: Result := Result + ' by year';
    dpMonth: Result := Result + ' by month';
    dpDay: Result := Result + ' by day';
  end;
end;

function ShowValue(kind: TDbKind; const v: TDbValue): string;
begin
  if v.State = dsPending then Result := '…'
  else if v.State = dsNull then Result := 'NULL'
  else if kind = dkBool then
  begin
    if (v.Text = '1') or SameText(v.Text, 't') or SameText(v.Text, 'true') then Result := 'yes' else Result := 'no';
  end
  else Result := v.Text;
end;

function FilterText(src: TDataSource; const table: string; const f: TFilterItem): string;
var
  kind: TDbKind;
  name, list: string;
  i: Integer;
begin
  name := ColTitle(src, f.Ref);
  kind := RefKind(src, table, f.Ref);
  if f.Words <> '' then exit(name + ' ' + f.Words);
  if (f.Part <> dpWhole) and (Length(f.Values) = 1) then
  begin
    if f.Values[0].State = dsNull then exit(name + ' is NULL or empty');
    exit(name + ' in ' + f.Values[0].Text);
  end;
  { "has one / has none", said as that }
  if (f.Ref.Summary = suCount) and (Length(f.Values) = 1) and (f.Values[0].Text = '0') and (f.Op in [foMore, foIs]) and
    (Copy(name, Length(name) - 7, 8) = 'how many') then
    if f.Op = foMore then exit(Copy(name, 1, Length(name) - 8) + 'at least one')
    else exit(Copy(name, 1, Length(name) - 8) + 'none');
  case f.Op of
    foEmpty: exit(name + ' is NULL or empty');
    foNotEmpty: exit(name + ' has a value');
    foBetween: exit(name + ' between ' + ShowValue(kind, f.Values[0]) + ' and ' + ShowValue(kind, f.Values[1]));
  end;
  list := '';
  for i := 0 to High(f.Values) do
  begin
    if i > 0 then list := list + ', ';
    if i = 3 then
    begin
      list := list + '+' + IntToStr(Length(f.Values) - 3) + ' more';
      break;
    end;
    list := list + ShowValue(kind, f.Values[i]);
  end;
  case f.Op of
    foIs: Result := name + ' = ' + list;
    foIsNot: Result := name + ' is not ' + list;
    foLess: Result := name + ' < ' + list;
    foAtMost: Result := name + ' <= ' + list;
    foMore: Result := name + ' > ' + list;
    foAtLeast: Result := name + ' >= ' + list;
    foOneOf:
      if Length(f.Values) = 1 then Result := name + ' = ' + list else Result := name + ' is one of ' + list;
  else
    Result := name + ' ' + OpWords[f.Op] + ' "' + list + '"';
  end;
end;

function SuggestLinks(src: TDataSource): TLinks;
const
  Ends: array[0..5] of string = ('id', 'no', 'nr', 'num', 'code', 'key');

  { is stem the table's name, singular or plural? }
  function Names(const stem, table: string): Boolean;
  var
    s, t: string;
    i: Integer;
  begin
    s := LowerCase(stem);
    t := LowerCase(table);
    i := Pos('.', t);
    if i > 0 then Delete(t, 1, i);                        { the schema is no part of the name }
    Result := (s = t) or (s + 's' = t) or (s + 'es' = t) or (s = t + 's')
      or ((s <> '') and (s[Length(s)] = 'y') and (Copy(s, 1, Length(s) - 1) + 'ies' = t));
  end;

  function Declared(const table, column: string): Boolean;
  var
    l: TLink;
  begin
    for l in src.Links do
      if (l.Origin = loDeclared) and (l.FromTable = table) and InCols(l.FromCols, column) then exit(True);
    Result := False;
  end;

  procedure Offer(const ft, fc, tt, tc: string);
  var
    l, x: TLink;
  begin
    for x in Result do
      if (x.FromTable = ft) and (ColList(x.FromCols) = fc) and (x.ToTable = tt) then exit;
    l := Default(TLink);
    l.FromTable := ft;
    l.FromCols := fc.Split(',');
    l.ToTable := tt;
    l.ToCols := tc.Split(',');
    l.ToUnique := True;
    l.Origin := loSuggested;
    Insert(l, Result, Length(Result));
  end;

var
  tn, other, e, stem, low, here, there: string;
  t, o: TTableInfo;
  c, d: TDbColumn;
  j, n, code: Integer;
  unique: Boolean;
begin
  Result := nil;
  for tn in src.Tables do
  begin
    t := src.Info(tn);
    if t.Kind <> tkTable then continue;
    for j := 0 to High(t.Columns) do
    begin
      c := t.Columns[j];
      low := LowerCase(c.Name);
      if Declared(tn, c.Name) or ((Length(t.Key) = 1) and (t.Key[0] = j)) or (low = 'id') or (low = 'name') then continue;
      { a table's name, or the name with id, no, nr, num, code or key }
      for other in src.Tables do
      begin
        o := src.Info(other);
        if (o.Kind <> tkTable) or (Length(o.Key) <> 1) then continue;
        stem := '';
        if Names(low, other) then stem := low;
        for e in Ends do
        begin
          n := Length(low) - Length(e);
          if (stem = '') and (n > 0) and (Copy(low, n + 1, MaxInt) = e) then
          begin
            stem := Copy(low, 1, n);
            if stem[Length(stem)] = '_' then SetLength(stem, Length(stem) - 1);
            if not Names(stem, other) then stem := '';
          end;
        end;
        if stem = '' then continue;
        code := src.ColumnIndex(other, 'code');
        if (Copy(low, Length(low) - 3, 4) = 'code') and (code >= 0) and o.Columns[code].Unique then
        begin
          if o.Columns[code].Kind = c.Kind then Offer(tn, c.Name, other, 'code');
        end
        else if o.Columns[o.Key[0]].Kind = c.Kind then
          Offer(tn, c.Name, other, o.Columns[o.Key[0]].Name);
      end;
      { named just like another table's unique column }
      for other in src.Tables do
      begin
        if other = tn then continue;
        o := src.Info(other);
        for d in o.Columns do
        begin
          unique := d.Unique and (o.Kind = tkTable);
          if unique and SameText(d.Name, c.Name) and (d.Kind = c.Kind) then Offer(tn, c.Name, other, d.Name);
        end;
      end;
    end;
    { all the columns of another table's key of several, by the same names }
    for other in src.Tables do
    begin
      if other = tn then continue;
      o := src.Info(other);
      if (o.Kind <> tkTable) or (Length(o.Key) < 2) then continue;
      here := '';
      there := '';
      for code := 0 to High(o.Key) do
      begin
        d := o.Columns[o.Key[code]];
        j := src.ColumnIndex(tn, d.Name);
        { 'id' and 'name' are in many tables without meaning the same }
        if SameText(d.Name, 'id') or SameText(d.Name, 'name') or (j < 0) or (t.Columns[j].Kind <> d.Kind) or
          Declared(tn, t.Columns[j].Name) then break;
        if code > 0 then
        begin
          here := here + ',';
          there := there + ',';
        end;
        here := here + t.Columns[j].Name;
        there := there + d.Name;
        if code = High(o.Key) then Offer(tn, here, other, there);
      end;
    end;
  end;
end;

function TableLabel(source: TDataSource; const table: string): string;
var
  info, other: TTableInfo;
  name: string;
begin
  Result := table;
  info := source.Info(table);
  if info.Schema = '' then exit;
  for name in source.Tables do
    if name <> table then
    begin
      other := source.Info(name);
      if (other.Bare = info.Bare) or (name = info.Bare) then exit;
    end;
  Result := info.Bare;
end;

end.
