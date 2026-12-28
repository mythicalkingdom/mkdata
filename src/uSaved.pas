unit uSaved;
{$mode objfpc}{$H+}
{ Named views (DESIGN section 4): a view kept by name, everything in it by name too, so that it outlives changes in the
  database.  One JSON file holds those of every database.  Nothing here knows the window or SQL. }

interface

uses
  Classes, SysUtils, fpjson, jsonparser, uDataSource;

function ViewText(const v: TView): string;
function ViewFromText(const text: string; out v: TView): Boolean;
{ take out what the source no longer has; the result says what that was, '' nothing }
function Prune(src: TDataSource; var v: TView): string;

{ the views of one database, in the order they were first saved }
function SavedNames(const fileName, database: string): TStringArray;
function SavedText(const fileName, database, name: string): string;   { '' none }
procedure SaveView(const fileName, database, name, text: string);      { text '' forgets it }

implementation

uses
  uCalc,
  uViews;

function RefJson(const r: TColRef): TJSONObject;
var
  way: TJSONArray;
  s: TLinkStep;
begin
  way := TJSONArray.Create;
  for s in r.Path do way.Add(TJSONObject.Create(['link', s.Link, 'forward', s.Forward]));
  Result := TJSONObject.Create(['path', way, 'column', r.Column, 'summary', Ord(r.Summary)]);
  if r.Formula <> '' then Result.Add('formula', r.Formula);
end;

function RefOf(o: TJSONObject): TColRef;
var
  way: TJSONArray;
  i, n: Integer;
begin
  Result := Default(TColRef);
  way := o.Arrays['path'];
  SetLength(Result.Path, way.Count);
  for i := 0 to way.Count - 1 do
  begin
    Result.Path[i].Link := way.Objects[i].Strings['link'];
    Result.Path[i].Forward := way.Objects[i].Booleans['forward'];
  end;
  Result.Column := o.Strings['column'];
  Result.Formula := o.Get('formula', '');
  n := o.Integers['summary'];
  if (n >= 0) and (n <= Ord(High(TSummary))) then Result.Summary := TSummary(n);
end;

function ViewText(const v: TView): string;
var
  o, one: TJSONObject;
  cols, order, filter, values: TJSONArray;
  i, k: Integer;
begin
  o := TJSONObject.Create;
  try
    o.Add('table', v.Table);
    cols := TJSONArray.Create;
    for i := 0 to High(v.Columns) do cols.Add(RefJson(v.Columns[i]));
    o.Add('columns', cols);
    order := TJSONArray.Create;
    for i := 0 to High(v.Order) do order.Add(TJSONObject.Create(['ref', RefJson(v.Order[i].Ref), 'desc', v.Order[i].Desc]));
    o.Add('order', order);
    filter := TJSONArray.Create;
    for i := 0 to High(v.Filter) do
    begin
      values := TJSONArray.Create;
      for k := 0 to High(v.Filter[i].Values) do
        if v.Filter[i].Values[k].State = dsNull then values.Add(TJSONNull.Create)
        else values.Add(v.Filter[i].Values[k].Text);
      one := TJSONObject.Create(['ref', RefJson(v.Filter[i].Ref), 'op', Ord(v.Filter[i].Op), 'values', values, 'words', v.Filter[i].Words]);
      if v.Filter[i].Part <> dpWhole then one.Add('part', Ord(v.Filter[i].Part));
      filter.Add(one);
    end;
    o.Add('filter', filter);
    o.Add('find', v.AnyText);
    { only when grouped, so that views saved before are written as they were }
    if (Length(v.Group) > 0) or (Length(v.Totals) > 0) then
    begin
      cols := TJSONArray.Create;
      for i := 0 to High(v.Group) do cols.Add(RefJson(v.Group[i]));
      o.Add('group', cols);
      cols := TJSONArray.Create;
      for i := 0 to High(v.Totals) do cols.Add(TJSONObject.Create(['ref', RefJson(v.Totals[i].Ref), 'how', Ord(v.Totals[i].How)]));
      o.Add('totals', cols);
      cols := TJSONArray.Create;
      for i := 0 to High(v.GroupParts) do cols.Add(Ord(v.GroupParts[i]));
      o.Add('parts', cols);
      o.Add('groupsort', v.GroupSort);
      o.Add('groupdesc', v.GroupDesc);
    end;
    Result := o.AsJSON;
  finally
    o.Free;
  end;
end;

function ViewFromText(const text: string; out v: TView): Boolean;
var
  d: TJSONData;
  o, one: TJSONObject;
  a, values: TJSONArray;
  i, k, n: Integer;
begin
  v := Default(TView);
  Result := False;
  d := nil;
  try
    try
      d := GetJSON(text);
      o := d as TJSONObject;
      v.Table := o.Strings['table'];
      a := o.Arrays['columns'];
      SetLength(v.Columns, a.Count);
      for i := 0 to a.Count - 1 do v.Columns[i] := RefOf(a.Objects[i]);
      a := o.Arrays['order'];
      SetLength(v.Order, a.Count);
      for i := 0 to a.Count - 1 do
      begin
        v.Order[i].Ref := RefOf(a.Objects[i].Objects['ref']);
        v.Order[i].Desc := a.Objects[i].Booleans['desc'];
      end;
      a := o.Arrays['filter'];
      SetLength(v.Filter, a.Count);
      for i := 0 to a.Count - 1 do
      begin
        one := a.Objects[i];
        v.Filter[i].Ref := RefOf(one.Objects['ref']);
        n := one.Integers['op'];
        if (n < 0) or (n > Ord(High(TFilterOp))) then exit;
        v.Filter[i].Op := TFilterOp(n);
        v.Filter[i].Words := one.Strings['words'];
        n := one.Get('part', 0);
        if (n >= 0) and (n <= Ord(High(TDatePart))) then v.Filter[i].Part := TDatePart(n);
        values := one.Arrays['values'];
        SetLength(v.Filter[i].Values, values.Count);
        for k := 0 to values.Count - 1 do
          if values[k].JSONType = jtNull then v.Filter[i].Values[k] := DbNull else v.Filter[i].Values[k] := DbValue(values.Strings[k]);
      end;
      v.AnyText := o.Strings['find'];
      if o.Find('group') <> nil then
      begin
        a := o.Arrays['group'];
        SetLength(v.Group, a.Count);
        for i := 0 to a.Count - 1 do v.Group[i] := RefOf(a.Objects[i]);
        SetLength(v.GroupParts, Length(v.Group));
        if o.Find('parts') <> nil then
        begin
          a := o.Arrays['parts'];
          for i := 0 to High(v.GroupParts) do
            if i < a.Count then
            begin
              n := a.Integers[i];
              if (n >= 0) and (n <= Ord(High(TDatePart))) then v.GroupParts[i] := TDatePart(n);
            end;
        end;
        a := o.Arrays['totals'];
        SetLength(v.Totals, a.Count);
        for i := 0 to a.Count - 1 do
        begin
          v.Totals[i].Ref := RefOf(a.Objects[i].Objects['ref']);
          n := a.Objects[i].Integers['how'];
          if (n < Ord(suSum)) or (n > Ord(suLargest)) then exit;
          v.Totals[i].How := TSummary(n);
        end;
        v.GroupSort := o.Integers['groupsort'];
        v.GroupDesc := o.Booleans['groupdesc'];
        if (v.GroupSort < 0) or (v.GroupSort > Length(v.Group) + 1 + Length(v.Totals)) then v.GroupSort := 0;
      end;
      Result := True;
    except
      on Exception do Result := False;           { a file damaged by hand }
    end;
  finally
    d.Free;
  end;
end;

function Prune(src: TDataSource; var v: TView): string;
var
  gone: string;

  function There(const r: TColRef): Boolean;
  var
    table, what, why: string;
    s: TLinkStep;
    l: TLink;
    calc: TCalc;
  begin
    if r.Formula <> '' then
    begin
      calc := CompileCalc(src, v.Table, r.Formula, why);
      Result := calc <> nil;
      calc.Free;
      if not Result and (Pos(r.Column, gone) = 0) then
      begin
        if gone <> '' then gone := gone + ', ';
        gone := gone + r.Column;
      end;
      exit;
    end;
    table := v.Table;
    Result := True;
    for s in r.Path do
    begin
      if not src.FindLink(s.Link, l) then
      begin
        Result := False;
        break;
      end;
      if s.Forward then table := l.ToTable else table := l.FromTable;
    end;
    if Result and (r.Summary <> suCount) then Result := src.HasTable(table) and (src.ColumnIndex(table, r.Column) >= 0);
    if not Result then
    begin
      if r.Column <> '' then what := r.Column else what := 'a count';
      if Pos(what, gone) = 0 then
      begin
        if gone <> '' then gone := gone + ', ';
        gone := gone + what;
      end;
    end;
  end;

var
  i: Integer;
begin
  gone := '';
  for i := High(v.Columns) downto 0 do
    if not There(v.Columns[i]) then Delete(v.Columns, i, 1);
  for i := High(v.Order) downto 0 do
    if not There(v.Order[i].Ref) then Delete(v.Order, i, 1);
  for i := High(v.Filter) downto 0 do
    if not There(v.Filter[i].Ref) then Delete(v.Filter, i, 1);
  for i := High(v.Group) downto 0 do
    if not There(v.Group[i]) then
    begin
      Delete(v.Group, i, 1);
      Delete(v.GroupParts, i, 1);
      v.GroupSort := 0;
    end;
  for i := High(v.Totals) downto 0 do
    if not There(v.Totals[i].Ref) then
    begin
      Delete(v.Totals, i, 1);
      v.GroupSort := 0;
    end;
  Result := gone;
end;

{ ---- the file: { database: [ {name, view}, ... ] } ---- }

function Load(const fileName: string): TJSONObject;
var
  s: TStringList;
  d: TJSONData;
begin
  Result := nil;
  if FileExists(fileName) then
  begin
    s := TStringList.Create;
    try
      try
        s.LoadFromFile(fileName);
        d := GetJSON(s.Text);
        if d is TJSONObject then Result := TJSONObject(d) else d.Free;
      except
        on Exception do
          { kept aside rather than written over }
          RenameFile(fileName, fileName + '.unreadable');
      end;
    finally
      s.Free;
    end;
  end;
  if Result = nil then Result := TJSONObject.Create;
end;

function ListOf(o: TJSONObject; const database: string): TJSONArray;
var
  i: Integer;
begin
  i := o.IndexOfName(database);
  if (i >= 0) and (o.Items[i] is TJSONArray) then exit(TJSONArray(o.Items[i]));
  Result := TJSONArray.Create;
  o.Elements[database] := Result;
end;

function SavedNames(const fileName, database: string): TStringArray;
var
  o: TJSONObject;
  a: TJSONArray;
  i: Integer;
begin
  Result := nil;
  o := Load(fileName);
  try
    a := ListOf(o, database);
    SetLength(Result, a.Count);
    for i := 0 to a.Count - 1 do Result[i] := a.Objects[i].Get('name', '');
  finally
    o.Free;
  end;
end;

function SavedText(const fileName, database, name: string): string;
var
  o: TJSONObject;
  a: TJSONArray;
  i: Integer;
begin
  Result := '';
  o := Load(fileName);
  try
    a := ListOf(o, database);
    for i := 0 to a.Count - 1 do
      if a.Objects[i].Get('name', '') = name then exit(a.Objects[i].Get('view', ''));
  finally
    o.Free;
  end;
end;

procedure SaveView(const fileName, database, name, text: string);
var
  o: TJSONObject;
  a: TJSONArray;
  i, at: Integer;
  s: TStringList;
begin
  o := Load(fileName);
  s := TStringList.Create;
  try
    a := ListOf(o, database);
    at := -1;
    for i := 0 to a.Count - 1 do
      if a.Objects[i].Get('name', '') = name then at := i;
    if text = '' then
    begin
      if at >= 0 then a.Delete(at);
    end
    else if at >= 0 then a.Objects[at].Strings['view'] := text
    else a.Add(TJSONObject.Create(['name', name, 'view', text]));
    s.Text := o.FormatJSON;
    ForceDirectories(ExtractFilePath(fileName));
    { written beside and moved over, so that a failed write leaves the old one }
    s.SaveToFile(fileName + '.new');
    if not RenameFile(fileName + '.new', fileName) then
    begin
      DeleteFile(fileName);                    { Windows does not rename over a file }
      RenameFile(fileName + '.new', fileName);
    end;
  finally
    s.Free;
    o.Free;
  end;
end;

end.
