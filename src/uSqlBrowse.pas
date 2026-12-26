unit uSqlBrowse;
{$mode objfpc}{$H+}
{ The SQL of a view of one table (DESIGN sections 8 and 9): where, order, "the rows after this one", a page, a count,
  the values of a column, and the statement shown under the rows.  Text only: nothing here talks to a database. }

interface

uses
  Classes, SysUtils, uDbTypes, uSqlText, uDataSource, uViews;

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
{ all rows of the view as shown, to be read, or run elsewhere }
function ShownSql(const b: TBrowse; const view: TView): string;

{ a text as it is written into SQL that is shown }
function QuotedText(dialect: TSqlDialect; const s: string): string;

implementation

function QuotedText(dialect: TSqlDialect; const s: string): string;
begin
  Result := s;
  if dialect = sdMysql then Result := StringReplace(Result, '\', '\\', [rfReplaceAll]);
  Result := '''' + StringReplace(Result, '''', '''''', [rfReplaceAll]) + '''';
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
  if Length(ref.Path) = 0 then exit(ColumnOf(b, ref.Column));
  for i := b.Shown to High(b.Columns) do
    if (Length(b.Columns[i].Ref.Path) > 0) and SameRef(b.Columns[i].Ref, ref) then exit(i);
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
  name, list: string;
  i: Integer;
  nulls: Boolean;

  function V(k: Integer): string;
  begin
    Result := binder.Put(Param(b, c, f.Values[k]));
  end;

begin
  name := Name_(b, c);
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
    if RefColumn(b, view.Filter[i].Ref) = column then skip := i;
  name := Name_(b, column);
  Result := 'select ' + name + ', count(*) from ' + b.Table;
  w := WhereSql(b, view, binder, skip);
  if w <> '' then Result := Result + ' where ' + w;
  { NULL first where there is a choice, so that the limit does not cut it off }
  Result := Result + ' group by ' + name + ' order by ' + name + ' is null desc, ' + name + ' limit ' + IntToStr(limit);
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
