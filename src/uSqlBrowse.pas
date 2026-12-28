unit uSqlBrowse;
{$mode objfpc}{$H+}
{ The SQL of a view of one table (DESIGN sections 8 and 9): where, order, "the rows after this one", a page, a count,
  the values of a column, and the statement shown under the rows.  Text only: nothing here talks to a database. }

interface

uses
  Classes, SysUtils, uDbTypes, uSqlText, uDataSource, uViews, uCalc;

type
  TBrowseColumn = record
    Name: string;
    Kind: uDataSource.TDbKind;
    NotNull, Binary: Boolean;
    OffsetOnly: Boolean;               { sorted by it, a page is found by counting, not from a value (MariaDB) }
    Raw: Boolean;                      { written unquoted (SQLite's rowid) }
    Ref: TColRef;                      { a related column: what it is.  Empty path: the table's own }
    Expr: string;                      { in the statement that is shown: how the column is written; '' by its name }
    Alias: string;                     { and the name a related one is given there }
  end;

  { what is needed to write SQL about a table }
  TBrowse = record
    Dialect: TSqlDialect;
    Table: string;                     { as it is written in SQL }
    Columns: array of TBrowseColumn;   { the table's, then SQLite's rowid when it serves as the key }
    Shown: Integer;                    { how many of them are the table's own }
    Key: array of Integer;             { empty: rows cannot be told apart }
    Always: string;                    { a condition that is part of the table as looked at; '' none }
  end;

  TSortColumn = record
    Column: Integer;
    Desc: Boolean;
  end;
  TSort = array of TSortColumn;

  { values either go apart as parameters, or, for the statement that is shown, into the text }
  TBinder = class
  public
    Literal: Boolean;
    Dialect: TSqlDialect;
    Params: uDbTypes.TDbValues;
    function Put(const v: uDbTypes.TDbValue): string;
  end;

function ColumnOf(const b: TBrowse; const name: string): Integer;
{ a column of the table, or a related one that the statement has been shaped to hold; -1 }
function RefColumn(const b: TBrowse; const ref: TColRef): Integer;
{ what was chosen to sort by, then the key, so that every row has one place }
function SortOf(const b: TBrowse; const view: TView): TSort;
{ without the filter at skip; '' when nothing filters }
function WhereSql(const b: TBrowse; const view: TView; binder: TBinder; skip: Integer = -1): string;
function OrderSql(const b: TBrowse; const sort: TSort; reversed: Boolean): string;
{ rows that come after the row whose sort values are anchor (before it, when reversed) }
function AfterSql(const b: TBrowse; const sort: TSort; const anchor: uDbTypes.TDbValues; reversed: Boolean; binder: TBinder): string;
{ anchor: nil for none.  reversed: from the far end, the rows come in reverse order }
function PageSql(const b: TBrowse; const view: TView; const anchor: uDbTypes.TDbValues; reversed: Boolean; offset, limit: Int64;
  binder: TBinder): string;
function CountSql(const b: TBrowse; const view: TView; binder: TBinder): string;
function ValuesSql(const b: TBrowse; const view: TView; column, limit: Integer; binder: TBinder): string;
{ the view's rows grouped by the columns keys, with view.Totals over the columns totals }
function GroupSql(const b: TBrowse; const view: TView; const keys, totals: array of Integer; limit: Integer; binder: TBinder): string;
{ the year, month or day of a date, as text: '2026-03' }
function PartSql(dialect: TSqlDialect; part: TDatePart; const what: string): string;
{ every row of the view with the columns cols, in order, to be written to a file }
function ExportSql(const b: TBrowse; const view: TView; const cols: array of Integer; binder: TBinder): string;
{ an average with two places }
function AverageSql(dialect: TSqlDialect; const what: string): string;
{ all rows of the view as shown, to be read, or run elsewhere }
function ShownSql(const b: TBrowse; const view: TView): string;

{ a calculated column; cols: how each column it reads is written }
function CalcSql(c: TCalc; dialect: TSqlDialect; const cols: TStringArray): string;

{ a text as it is written into SQL that is shown }
function QuotedText(dialect: TSqlDialect; const s: string): string;

implementation

uses
  uCalcFuncs;

function QuotedText(dialect: TSqlDialect; const s: string): string;
begin
  Result := s;
  if dialect = sdMysql then Result := StringReplace(Result, '\', '\\', [rfReplaceAll]);
  Result := '''' + StringReplace(Result, '''', '''''', [rfReplaceAll]) + '''';
end;

function CalcSql(c: TCalc; dialect: TSqlDialect; const cols: TStringArray): string;

  function One(i: Integer): string;
  begin
    Result := CalcSql(c.Args[i], dialect, cols);
  end;

  { as a text: PostgreSQL wants an enum, a uuid or a number made one first }
  function Txt(i: Integer): string;
  begin
    Result := One(i);
    if dialect = sdPostgres then Result := 'cast(' + Result + ' as text)';
  end;

var
  i: Integer;
  sql: array of string;
  kinds: array of TDbKind;
  a, b: string;
begin
  Result := '';
  case c.Op of
    coColumn: Result := cols[c.Index];
    coNumber: Result := c.Text;
    coText: Result := QuotedText(dialect, c.Text);
    coYesNo:
      if dialect <> sdPostgres then Result := c.Text
      else if c.Text = '1' then Result := 'true'
      else Result := 'false';
    coMinus: Result := '(-' + One(0) + ')';
    coNot: Result := '(not ' + One(0) + ')';
    coIsNull: Result := '(' + One(0) + ' ' + c.Name + ' null)';
    coOperator:
      if c.Name = '||' then
        if dialect = sdMysql then Result := 'concat(' + One(0) + ', ' + One(1) + ')'
        else Result := '(' + Txt(0) + ' || ' + Txt(1) + ')'
      else if c.Name = '/' then
        { never whole-number division, and by nothing gives NULL, not an error }
        case dialect of
          sdPostgres: Result := 'round(cast(' + One(0) + ' as numeric) / nullif(cast(' + One(1) + ' as numeric), 0), 4)';
          sdSqlite: Result := 'round(cast(' + One(0) + ' as real) / nullif(' + One(1) + ', 0), 4)';
        else
          Result := 'round(' + One(0) + ' / nullif(' + One(1) + ', 0), 4)';
        end
      else
      begin
        a := One(0);
        b := One(1);
        { two texts compared: as texts.  A text typed beside a date is left for the database to take as a date }
        if (dialect = sdPostgres) and (c.Args[0].Kind = dkText) and (c.Args[1].Kind = dkText) then
        begin
          a := Txt(0);
          b := Txt(1);
        end;
        Result := '(' + a + ' ' + c.Name + ' ' + b + ')';
        { SQLite works in binary fractions: 0.1 + 0.2 would not show as 0.3 }
        if (dialect = sdSqlite) and (c.Kind = dkDecimal) then Result := 'round(' + Result + ', 10)';
      end;
    coFunction:
      begin
        sql := nil;
        kinds := nil;
        SetLength(sql, Length(c.Args));
        SetLength(kinds, Length(c.Args));
        for i := 0 to High(c.Args) do
        begin
          sql[i] := One(i);
          kinds[i] := c.Args[i].Kind;
        end;
        Result := FuncSql(c.Name, dialect, sql, kinds, c.Parts, c.Kind);
      end;
  end;
end;

function TBinder.Put(const v: uDbTypes.TDbValue): string;
var
  d: Double;
  code, i: Integer;
begin
  if not Literal then
  begin
    Insert(v, Params, Length(Params));
    if Dialect = sdPostgres then Result := '$' + IntToStr(Length(Params)) else Result := '?' + IntToStr(Length(Params));
    exit;
  end;
  if v.State = uDbTypes.dsNull then exit('null');
  case v.Kind of
    uDbTypes.dkInteger, uDbTypes.dkDecimal, uDbTypes.dkFloat:
      begin
        Val(v.Text, d, code);
        if code = 0 then Result := v.Text else Result := QuotedText(Dialect, v.Text);
      end;
    uDbTypes.dkBool:
      if Dialect = sdPostgres then
      begin
        if (v.Text = '1') or (v.Text = 't') then Result := 'true' else Result := 'false';
      end
      else Result := v.Text;
    uDbTypes.dkBinary:
      begin
        Result := '';
        for i := 1 to Length(v.Text) do Result := Result + IntToHex(Ord(v.Text[i]), 2);
        if Dialect = sdPostgres then Result := '''\x' + Result + '''' else Result := 'x''' + Result + '''';
      end;
  else
    Result := QuotedText(Dialect, v.Text);
  end;
end;

function ColumnOf(const b: TBrowse; const name: string): Integer;
var
  i: Integer;
begin
  for i := 0 to b.Shown - 1 do
    if b.Columns[i].Name = name then exit(i);
  Result := -1;
end;

function RefColumn(const b: TBrowse; const ref: TColRef): Integer;
var
  i: Integer;
begin
  if (Length(ref.Path) = 0) and (ref.Formula = '') then exit(ColumnOf(b, ref.Column));
  for i := b.Shown to High(b.Columns) do
    if ((Length(b.Columns[i].Ref.Path) > 0) or (b.Columns[i].Ref.Formula <> '')) and SameRef(b.Columns[i].Ref, ref) then exit(i);
  Result := -1;
end;

function Name_(const b: TBrowse; c: Integer): string;
begin
  { SQLite's rowid is not quoted: in quotes an unknown name would become a text }
  if b.Columns[c].Expr <> '' then Result := b.Columns[c].Expr
  else if b.Columns[c].Raw then Result := b.Columns[c].Name else Result := SqlName(b.Dialect, b.Columns[c].Name);
end;

{ a value of the view, as the database's kind for the column }
function Param(const b: TBrowse; c: Integer; const v: uDataSource.TDbValue): uDbTypes.TDbValue;
var
  k: uDbTypes.TDbKind;
begin
  case b.Columns[c].Kind of
    uDataSource.dkInteger: k := uDbTypes.dkInteger;
    uDataSource.dkDecimal: k := uDbTypes.dkDecimal;
    uDataSource.dkBool: k := uDbTypes.dkBool;
    uDataSource.dkDate: k := uDbTypes.dkDate;
  else
    k := uDbTypes.dkText;
  end;
  { SQLite takes a number sent as text for a number only beside a column with a declared type: not beside a total, or a
    computed column of a view }
  if (b.Dialect = sdSqlite) and (k = uDbTypes.dkDecimal) then k := uDbTypes.dkFloat;
  Result := DbText(v.Text, k);
end;

function SortOf(const b: TBrowse; const view: TView): TSort;
var
  i, c: Integer;

  procedure Add(column: Integer; desc: Boolean);
  var
    j: Integer;
  begin
    for j := 0 to High(Result) do
      if Result[j].Column = column then exit;
    SetLength(Result, Length(Result) + 1);
    Result[High(Result)].Column := column;
    Result[High(Result)].Desc := desc;
  end;

begin
  Result := nil;
  for i := 0 to High(view.Order) do
  begin
    c := RefColumn(b, view.Order[i].Ref);
    if c >= 0 then Add(c, view.Order[i].Desc);
  end;
  for c in b.Key do Add(c, False);
end;

{ the column's text, for looking into it whatever its type }
function AsText(const b: TBrowse; c: Integer): string;
begin
  Result := Name_(b, c);
  if (b.Dialect = sdPostgres) then Result := Result + '::text';
end;

function Contains(const b: TBrowse; c: Integer; const what: uDbTypes.TDbValue; binder: TBinder): string;
var
  t: uDbTypes.TDbValue;
begin
  t := what;
  t.Kind := uDbTypes.dkText;
  if b.Dialect = sdPostgres then Result := 'strpos(lower(' + AsText(b, c) + '), lower(' + binder.Put(t) + '))'
  else Result := 'instr(lower(' + AsText(b, c) + '), lower(' + binder.Put(t) + '))';
end;

function Condition(const b: TBrowse; const f: TFilterItem; c: Integer; binder: TBinder): string;
const
  Signs: array[foIs..foAtLeast] of string = ('=', '<>', '<', '<=', '>', '>=');
var
  name, list, first, after: string;
  i: Integer;
  nulls: Boolean;

  function V(k: Integer): string;
  begin
    Result := binder.Put(Param(b, c, f.Values[k]));
  end;

begin
  name := Name_(b, c);
  if (f.Part <> dpWhole) and (Length(f.Values) = 1) then
  begin
    { as a range: it can use an index, and takes in the last day to its last minute }
    if f.Values[0].State = uDataSource.dsNull then exit(name + ' is null');
    if not PartRange(f.Part, f.Values[0].Text, first, after) then exit('1 = 0');
    Result := '(' + name + ' >= ' + binder.Put(Param(b, c, DbValue(first)));
    exit(Result + ' and ' + name + ' < ' + binder.Put(Param(b, c, DbValue(after))) + ')');
  end;
  case f.Op of
    foEmpty:
      if b.Columns[c].Kind = uDataSource.dkText then Result := '(' + name + ' is null or ' + AsText(b, c) + ' = '''')'
      else Result := name + ' is null';
    foNotEmpty:
      if b.Columns[c].Kind = uDataSource.dkText then Result := '(' + name + ' is not null and ' + AsText(b, c) + ' <> '''')'
      else Result := name + ' is not null';
    foIs, foLess, foAtMost, foMore, foAtLeast:
      Result := name + ' ' + Signs[f.Op] + ' ' + V(0);
    foIsNot:                                        { NULL is "not it" too: people mean that }
      if b.Columns[c].NotNull then Result := name + ' <> ' + V(0)
      else Result := '(' + name + ' <> ' + V(0) + ' or ' + name + ' is null)';
    foBetween:
      begin
        Result := name + ' >= ' + V(0);
        Result := '(' + Result + ' and ' + name + ' <= ' + V(1) + ')';
      end;
    foOneOf:
      begin
        list := '';
        nulls := False;
        for i := 0 to High(f.Values) do
          if f.Values[i].State = uDataSource.dsNull then nulls := True
          else
          begin
            if list <> '' then list := list + ', ';
            list := list + V(i);
          end;
        if list = '' then Result := name + ' is null'
        else if nulls then Result := '(' + name + ' in (' + list + ') or ' + name + ' is null)'
        else Result := name + ' in (' + list + ')';
      end;
    foContains: Result := Contains(b, c, DbText(f.Values[0].Text), binder) + ' > 0';
    foNotContains: Result := Contains(b, c, DbText(f.Values[0].Text), binder) + ' = 0';
  else
    Result := Contains(b, c, DbText(f.Values[0].Text), binder) + ' = 1';      { starts with }
  end;
end;

procedure And_(var all: string; const one: string);
begin
  if one = '' then exit;
  if all <> '' then all := all + ' and ';
  all := all + one;
end;

function WhereSql(const b: TBrowse; const view: TView; binder: TBinder; skip: Integer): string;
var
  i, c: Integer;
  ref: TColRef;
  any: string;
begin
  Result := b.Always;
  for i := 0 to High(view.Filter) do
  begin
    if i = skip then continue;
    c := RefColumn(b, view.Filter[i].Ref);
    if c >= 0 then And_(Result, Condition(b, view.Filter[i], c, binder));
  end;
  if view.AnyText <> '' then
  begin
    any := '';
    for ref in view.Columns do
    begin
      c := RefColumn(b, ref);
      if (c < 0) or (b.Columns[c].Kind <> uDataSource.dkText) or b.Columns[c].Binary then continue;
      if any <> '' then any := any + ' or ';
      any := any + Contains(b, c, DbText(view.AnyText), binder) + ' > 0';
    end;
    if any = '' then And_(Result, '1 = 0') else And_(Result, '(' + any + ')');
  end;
end;

function OrderSql(const b: TBrowse; const sort: TSort; reversed: Boolean): string;
var
  s: TSortColumn;
begin
  Result := '';
  for s in sort do
  begin
    if Result <> '' then Result := Result + ', ';
    if b.Columns[s.Column].Alias <> '' then Result := Result + SqlName(b.Dialect, b.Columns[s.Column].Alias)
    else Result := Result + Name_(b, s.Column);
    if s.Desc <> reversed then Result := Result + ' desc';
  end;
end;

function AfterSql(const b: TBrowse; const sort: TSort; const anchor: uDbTypes.TDbValues; reversed: Boolean; binder: TBinder): string;
var
  i, j: Integer;
  term, one, any, bound: string;
  desc, nullsLast, nullable: Boolean;
begin
  any := '';
  bound := '';
  for i := 0 to High(sort) do
  begin
    desc := sort[i].Desc <> reversed;
    { PostgreSQL counts NULL as larger than everything, SQLite as smaller; downwards turns it round }
    nullsLast := (b.Dialect = sdPostgres) <> desc;
    nullable := not b.Columns[sort[i].Column].NotNull;
    { nothing comes after NULL here }
    if (anchor[i].State = uDbTypes.dsNull) and nullsLast then continue;
    term := '';
    for j := 0 to i - 1 do
      if anchor[j].State = uDbTypes.dsNull then And_(term, Name_(b, sort[j].Column) + ' is null')
      else And_(term, Name_(b, sort[j].Column) + ' = ' + binder.Put(anchor[j]));
    if anchor[i].State = uDbTypes.dsNull then one := Name_(b, sort[i].Column) + ' is not null'
    else
    begin
      if desc then one := ' < ' else one := ' > ';
      one := Name_(b, sort[i].Column) + one + binder.Put(anchor[i]);
      if nullable and nullsLast then one := '(' + one + ' or ' + Name_(b, sort[i].Column) + ' is null)';
    end;
    And_(term, one);
    if any <> '' then any := any + ' or ';
    any := any + '(' + term + ')';
  end;
  if any = '' then exit('1 = 0');
  { said once more for the first column, so that an index can start there }
  if (Length(sort) > 1) and b.Columns[sort[0].Column].NotNull and (anchor[0].State <> uDbTypes.dsNull) then
  begin
    if sort[0].Desc <> reversed then bound := ' <= ' else bound := ' >= ';
    bound := Name_(b, sort[0].Column) + bound + binder.Put(anchor[0]) + ' and ';
  end;
  Result := bound + '(' + any + ')';
end;

function SelectList(const b: TBrowse; const sort: TSort): string;
var
  i, j: Integer;
  one: string;
  needed: Boolean;
begin
  Result := '';
  for i := 0 to High(b.Columns) do
  begin
    one := Name_(b, i);
    if b.Columns[i].Binary then
    begin
      { only the size of bytes is fetched, unless the rows are told apart or ordered by them }
      needed := False;
      for j := 0 to High(sort) do
        if sort[j].Column = i then needed := True;
      if not needed then
        if b.Dialect = sdPostgres then one := 'octet_length(' + one + ')' else one := 'length(' + one + ')';
    end;
    if Result <> '' then Result := Result + ', ';
    Result := Result + one;
  end;
end;

function PageSql(const b: TBrowse; const view: TView; const anchor: uDbTypes.TDbValues; reversed: Boolean; offset, limit: Int64;
  binder: TBinder): string;
var
  sort: TSort;
  w, order: string;
begin
  sort := SortOf(b, view);
  Result := 'select ' + SelectList(b, sort) + ' from ' + b.Table;
  w := WhereSql(b, view, binder);
  if anchor <> nil then And_(w, AfterSql(b, sort, anchor, reversed, binder));
  if w <> '' then Result := Result + ' where ' + w;
  order := OrderSql(b, sort, reversed);
  if order <> '' then Result := Result + ' order by ' + order;
  Result := Result + ' limit ' + IntToStr(limit);
  if offset > 0 then Result := Result + ' offset ' + IntToStr(offset);
end;

function ExportSql(const b: TBrowse; const view: TView; const cols: array of Integer; binder: TBinder): string;
var
  i: Integer;
  list, w, order: string;
begin
  list := '';
  for i := 0 to High(cols) do
  begin
    if list <> '' then list := list + ', ';
    list := list + Name_(b, cols[i]);
  end;
  Result := 'select ' + list + ' from ' + b.Table;
  w := WhereSql(b, view, binder);
  if w <> '' then Result := Result + ' where ' + w;
  order := OrderSql(b, SortOf(b, view), False);
  if order <> '' then Result := Result + ' order by ' + order;
end;

function CountSql(const b: TBrowse; const view: TView; binder: TBinder): string;
var
  w: string;
begin
  Result := 'select count(*) from ' + b.Table;
  w := WhereSql(b, view, binder);
  if w <> '' then Result := Result + ' where ' + w;
end;

function ValuesSql(const b: TBrowse; const view: TView; column, limit: Integer; binder: TBinder): string;
var
  w, name: string;
  i, skip: Integer;
begin
  skip := -1;
  for i := 0 to High(view.Filter) do
    if (view.Filter[i].Part = dpWhole) and (RefColumn(b, view.Filter[i].Ref) = column) then skip := i;
  name := Name_(b, column);
  Result := 'select ' + name + ', count(*) from ' + b.Table;
  w := WhereSql(b, view, binder, skip);
  if w <> '' then Result := Result + ' where ' + w;
  { NULL first where there is a choice, so that the limit does not cut it off }
  Result := Result + ' group by ' + name + ' order by ' + name + ' is null desc, ' + name + ' limit ' + IntToStr(limit);
end;

function PartSql(dialect: TSqlDialect; part: TDatePart; const what: string): string;
const
  Pg: array[TDatePart] of string = ('', 'YYYY', 'YYYY-MM', 'YYYY-MM-DD');
  Other: array[TDatePart] of string = ('', '%Y', '%Y-%m', '%Y-%m-%d');
begin
  if part = dpWhole then exit(what);
  case dialect of
    sdPostgres: Result := 'to_char(' + what + ', ''' + Pg[part] + ''')';
    sdMysql: Result := 'date_format(' + what + ', ''' + Other[part] + ''')';
  else
    Result := 'strftime(''' + Other[part] + ''', ' + what + ')';
  end;
end;

function AverageSql(dialect: TSqlDialect; const what: string): string;
begin
  { PostgreSQL rounds a numeric to places, but not a real or double }
  if dialect = sdPostgres then Result := 'round(cast(avg(' + what + ') as numeric), 2)'
  else Result := 'round(avg(' + what + '), 2)';
end;

function GroupSql(const b: TBrowse; const view: TView; const keys, totals: array of Integer; limit: Integer; binder: TBinder): string;
const
  PartWords: array[TDatePart] of string = ('', 'year', 'month', 'day');
var
  list, group, order, name, one, w: string;
  i: Integer;

  { a key in "group by" and "order by": by its place when it is a statement of its own }
  function Key(i: Integer): string;
  begin
    Result := Name_(b, keys[i]);
    if (Result <> '') and (Result[1] = '(') then Result := IntToStr(i + 1)
    else Result := PartSql(b.Dialect, GroupPart(view, i), Result);
  end;

begin
  list := '';
  group := '';
  for i := 0 to High(keys) do
  begin
    name := PartSql(b.Dialect, GroupPart(view, i), Name_(b, keys[i]));
    if GroupPart(view, i) <> dpWhole then
    begin
      if b.Columns[keys[i]].Alias <> '' then one := b.Columns[keys[i]].Alias else one := b.Columns[keys[i]].Name;
      name := name + ' as ' + SqlName(b.Dialect, one + ' ' + PartWords[GroupPart(view, i)]);
    end
    else if b.Columns[keys[i]].Alias <> '' then name := name + ' as ' + SqlName(b.Dialect, b.Columns[keys[i]].Alias);
    list := list + name + ', ';
    if i > 0 then group := group + ', ';
    group := group + Key(i);
  end;
  list := list + 'count(*) as count';
  for i := 0 to High(totals) do
  begin
    name := Name_(b, totals[i]);
    case view.Totals[i].How of
      suSum: one := 'sum(' + name + ')';
      suAverage: one := AverageSql(b.Dialect, name);
      suSmallest: one := 'min(' + name + ')';
    else
      one := 'max(' + name + ')';
    end;
    if b.Columns[totals[i]].Alias <> '' then name := b.Columns[totals[i]].Alias else name := b.Columns[totals[i]].Name;
    list := list + ', ' + one + ' as ' + SqlName(b.Dialect, SummaryWords[view.Totals[i].How] + ' of ' + name);
  end;
  order := '';
  if view.GroupSort > 0 then
  begin
    order := IntToStr(view.GroupSort);
    if view.GroupDesc then order := order + ' desc';
    order := order + ', ';
  end;
  { then by the groups' values, NULL last }
  for i := 0 to High(keys) do
  begin
    if i > 0 then order := order + ', ';
    if Key(i) <> IntToStr(i + 1) then order := order + Key(i) + ' is null, ';
    order := order + Key(i);
    if view.GroupDesc and (view.GroupSort = 0) then order := order + ' desc';
  end;
  Result := 'select ' + list + #10'from ' + b.Table;
  w := WhereSql(b, view, binder);
  if w <> '' then Result := Result + #10'where ' + w;
  Result := Result + #10'group by ' + group + #10'order by ' + order;
  if limit > 0 then Result := Result + #10'limit ' + IntToStr(limit);
end;

function ShownSql(const b: TBrowse; const view: TView): string;
var
  binder: TBinder;
  ref: TColRef;
  list, w, order: string;
  c, own: Integer;
begin
  binder := TBinder.Create;
  try
    binder.Literal := True;
    binder.Dialect := b.Dialect;
    list := '';
    own := 0;
    for ref in view.Columns do
    begin
      c := RefColumn(b, ref);
      if c < 0 then continue;
      if c = own then Inc(own) else own := -1000;
      if list <> '' then list := list + ', ';
      list := list + Name_(b, c);
      if b.Columns[c].Alias <> '' then list := list + ' as ' + SqlName(b.Dialect, b.Columns[c].Alias);
    end;
    { a star only when the statement holds nothing but the table's own columns }
    if ((own = b.Shown) and ((Length(b.Columns) = b.Shown) or b.Columns[High(b.Columns)].Raw) and (b.Columns[0].Expr = ''))
      or (list = '') then list := '*';
    Result := 'select ' + list + #10'from ' + b.Table;
    w := WhereSql(b, view, binder);
    if w <> '' then Result := Result + #10'where ' + w;
    order := OrderSql(b, SortOf(b, view), False);
    if order <> '' then Result := Result + #10'order by ' + order;
    Result := Result + ';';
  finally
    binder.Free;
  end;
end;

end.
