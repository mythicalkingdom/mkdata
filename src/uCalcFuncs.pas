unit uCalcFuncs;
{$mode objfpc}{$H+}
{ The functions a formula may use: what each is called here and elsewhere, what it takes and gives, how each database
  is asked for it, and how it is worked out for the made-up shop.  One name means the same in every database. }

interface

uses
  Classes, SysUtils, Math, Types, fpjson, jsonparser, uSqlText, uDataSource;

type
  { Args: one letter for each value, the last one for any further ones:
    t text, n number, i whole number, d date (or a text typed for one), b yes or no, a anything, p a part of a JSON path,
    c one of several values that must be of one sort.
    Gives: t n i d b as above; '=' the sort of the c values; '1' the sort of the first value }
  TCalcFunc = record
    Group, Name, Params, Does: string;
    Also: string;                { other names that mean the same, and are taken }
    Words: string;               { more to find it by }
    Args: string;
    Least, Most: Integer;
    Gives: Char;
  end;

{ the number of a function by its name or another name for it; -1 none }
function FindFunc(const name: string): Integer;
function FuncCount: Integer;
function Func(i: Integer): TCalcFunc;
{ one use of it, where the parameters do not say enough; '' }
function FuncExample(const name: string): string;
{ 'substr(text, start[, length])' }
function FuncSignature(const f: TCalcFunc): string;
{ the functions that go with what is typed into a search box, best first; '' all of them }
function SearchFuncs(const typed: string): TIntegerDynArray;

{ a JSON path as typed ('address.city', 'items[0].price', '$.a') taken apart }
function PathParts(const path: string): TStringArray;

{ sql: how each value is written; kinds: what each is; parts: the JSON path }
function FuncSql(const name: string; dialect: TSqlDialect; const sql: array of string; const kinds: array of TDbKind;
  const parts: TStringArray; gives: TDbKind): string;
function FuncValue(const name: string; const v: array of TDbValue; const kinds: array of TDbKind;
  const parts: TStringArray; gives: TDbKind): TDbValue;

implementation

uses
  uSqlBrowse, uMemSource;

var
  List: array of TCalcFunc;

procedure Add(const group, name, params, does, args: string; least, most: Integer; gives: Char; const also: string = '';
  const words: string = '');
var
  f: TCalcFunc;
begin
  f.Group := group;
  f.Name := name;
  f.Params := params;
  f.Does := does;
  f.Args := args;
  f.Least := least;
  f.Most := most;
  f.Gives := gives;
  f.Also := also;
  f.Words := words;
  Insert(f, List, Length(List));
end;

procedure Fill;
begin
  Add('Text', 'upper', 'text', 'in capitals', 't', 1, 1, 't', 'ucase toupper', 'uppercase case');
  Add('Text', 'lower', 'text', 'in small letters', 't', 1, 1, 't', 'lcase tolower', 'lowercase case');
  Add('Text', 'trim', 'text', 'without spaces at either end', 't', 1, 1, 't', 'strip', 'whitespace');
  Add('Text', 'ltrim', 'text', 'without spaces at the start', 't', 1, 1, 't', 'lstrip trimstart trimleft');
  Add('Text', 'rtrim', 'text', 'without spaces at the end', 't', 1, 1, 't', 'rstrip trimend trimright');
  Add('Text', 'length', 'text', 'how many characters', 't', 1, 1, 'i', 'len strlen char_length', 'size count');
  Add('Text', 'substr', 'text, start[, length]', 'part of a text; the first character is 1', 'tii', 2, 3, 't',
    'substring mid', 'slice extract copy');
  Add('Text', 'left', 'text, n', 'the first n characters', 'ti', 2, 2, 't', '', 'start prefix slice');
  Add('Text', 'right', 'text, n', 'the last n characters', 'ti', 2, 2, 't', '', 'end suffix slice');
  Add('Text', 'replace', 'text, find, with', 'every "find" changed to "with"', 'ttt', 3, 3, 't', 'str_replace',
    'substitute translate');
  Add('Text', 'position', 'text, find', 'where "find" first is, from 1; 0 not there', 'tt', 2, 2, 'i', 'strpos instr',
    'indexof index find search charindex locate');
  Add('Text', 'contains', 'text, find', 'is "find" in it?', 'tt', 2, 2, 'b', 'includes', 'like has in match');
  Add('Text', 'starts_with', 'text, start', 'does it begin with that?', 'tt', 2, 2, 'b', 'startswith', 'prefix like');
  Add('Text', 'ends_with', 'text, end', 'does it end with that?', 'tt', 2, 2, 'b', 'endswith', 'suffix like');
  Add('Text', 'split_part', 'text, separator, n', 'the n-th piece between the separators (not in SQLite)', 'tti', 3, 3, 't',
    '', 'split explode substring_index token field');
  Add('Text', 'lpad', 'text, length, fill', 'made that long, filled at the start', 'tit', 3, 3, 't', 'padstart padleft',
    'pad zfill zero format');
  Add('Text', 'rpad', 'text, length, fill', 'made that long, filled at the end', 'tit', 3, 3, 't', 'padend padright', 'pad');
  Add('Text', 'repeat', 'text, n', 'the text n times over', 'ti', 2, 2, 't', 'replicate', 'times str_repeat');
  Add('Text', 'concat', 'a, b, ...', 'joined as text; NULL counts as nothing (|| gives NULL)', 'a', 2, 20, 't', '',
    'join combine append plus');
  Add('Numbers', 'round', 'number[, places]', 'rounded', 'ni', 1, 2, 'n', '', 'decimal places');
  Add('Numbers', 'floor', 'number', 'the whole number at or below', 'n', 1, 1, 'i', '', 'round down truncate int');
  Add('Numbers', 'ceil', 'number', 'the whole number at or above', 'n', 1, 1, 'i', 'ceiling', 'round up');
  Add('Numbers', 'abs', 'number', 'without its sign', 'n', 1, 1, '1', 'fabs', 'absolute positive');
  Add('Numbers', 'sign', 'number', '-1, 0 or 1', 'n', 1, 1, 'i', 'sgn', 'negative positive');
  Add('Numbers', 'mod', 'a, b', 'what is left over after dividing (also a % b)', 'nn', 2, 2, 'n', 'fmod', 'modulo remainder');
  Add('Numbers', 'power', 'a, b', 'a to the power b', 'nn', 2, 2, 'n', 'pow', 'exponent square **');
  Add('Numbers', 'sqrt', 'number', 'square root', 'n', 1, 1, 'n', '', 'root');
  Add('Numbers', 'greatest', 'a, b, ...', 'the largest of them', 'c', 2, 20, '=', '', 'max maximum larger');
  Add('Numbers', 'least', 'a, b, ...', 'the smallest of them', 'c', 2, 20, '=', '', 'min minimum smaller');
  Add('Change the sort', 'number', 'text', 'read as a number; NULL if it is not one', 'a', 1, 1, 'n',
    'to_number tonumber parsefloat val', 'cast convert int integer float atoi numeric');
  Add('Change the sort', 'text', 'value', 'written as a text', 'a', 1, 1, 't', 'str tostring to_char', 'cast convert string');
  Add('Change the sort', 'date', 'value', 'the day alone, without the time', 'a', 1, 1, 'd', 'to_date', 'cast convert truncate');
  Add('Choices and NULL', 'if', 'condition, then, else', 'one value or the other', 'bcc', 3, 3, '=', 'iif',
    'case when ternary switch choose decode');
  Add('Choices and NULL', 'coalesce', 'a, b, ...', 'the first that is not NULL', 'c', 2, 20, '=', 'ifnull nvl',
    'isnull default empty fallback ??');
  Add('Choices and NULL', 'nullif', 'a, b', 'NULL when a equals b, else a', 'cc', 2, 2, '=', '', 'blank empty');
  Add('Dates', 'today', '', 'the date today', '', 0, 0, 'd', 'current_date curdate', 'now getdate');
  Add('Dates', 'year', 'date', 'the year of it', 'd', 1, 1, 'i', 'getfullyear', 'datepart extract');
  Add('Dates', 'month', 'date', 'the month, 1 to 12', 'd', 1, 1, 'i', 'getmonth', 'datepart extract');
  Add('Dates', 'day', 'date', 'the day of the month', 'd', 1, 1, 'i', 'dayofmonth getdate', 'datepart extract');
  Add('Dates', 'weekday', 'date', 'the day of the week: Monday 1 to Sunday 7', 'd', 1, 1, 'i', 'isodow', 'dayofweek dow getday');
  Add('Dates', 'hour', 'date and time', 'the hour, 0 to 23', 'd', 1, 1, 'i', '', 'time datepart');
  Add('Dates', 'minute', 'date and time', 'the minute', 'd', 1, 1, 'i', '', 'time datepart');
  Add('Dates', 'days_between', 'from, to', 'days from one date to the other (also to - from)', 'dd', 2, 2, 'i', '',
    'datediff date difference age');
  Add('Dates', 'add_days', 'date, days', 'the date so many days later (also date + days)', 'di', 2, 2, 'd', '',
    'dateadd date_add interval later');
  Add('JSON', 'json', 'value, path', 'the value at a path, such as ''address.city'' or ''items[0].price''', 'ap', 2, 20, 't',
    'json_extract json_value json_query jsonb_extract_path_text json_extract_path_text', 'get key field property ->> ->');
  Add('JSON', 'json_length', 'value[, path]', 'how many items the array holds', 'ap', 1, 20, 'i',
    'json_array_length jsonb_array_length', 'size count');
  Add('JSON', 'json_has', 'value, path', 'is there anything at the path?', 'ap', 2, 20, 'b', 'json_exists',
    'jsonb_exists contains key ?');
  Add('JSON', 'json_type', 'value[, path]', 'object, array, string, number, boolean or null', 'ap', 1, 20, 't',
    'jsonb_typeof json_typeof', 'typeof kind');
end;

function FuncCount: Integer;
begin
  Result := Length(List);
end;

function Func(i: Integer): TCalcFunc;
begin
  Result := List[i];
end;

function Among(const word_, words: string): Boolean;
begin
  Result := Pos(' ' + word_ + ' ', ' ' + words + ' ') > 0;
end;

function FindFunc(const name: string): Integer;
var
  i: Integer;
  n: string;
begin
  n := LowerCase(name);
  for i := 0 to High(List) do
    if List[i].Name = n then exit(i);
  for i := 0 to High(List) do
    if Among(n, List[i].Also) then exit(i);
  Result := -1;
end;

function FuncSignature(const f: TCalcFunc): string;
begin
  Result := f.Name + '(' + f.Params + ')';
end;

function FuncExample(const name: string): string;
begin
  case name of
    'substr': Result := 'substr(code, 1, 3)';
    'position': Result := 'substr(email, position(email, ''@'') + 1)';
    'replace': Result := 'replace(phone, '' '', '''')';
    'split_part': Result := 'split_part(name, '' '', 1)';
    'lpad': Result := 'lpad(text(id), 6, ''0'')';
    'concat': Result := 'concat(first, '' '', last)';
    'number': Result := 'number(data->>''price'') * 2';
    'if': Result := 'if(total > 100, ''large'', ''small'')';
    'coalesce': Result := 'coalesce(nickname, name, ''?'')';
    'nullif': Result := 'total / nullif(items, 0)';
    'days_between': Result := 'days_between(ordered, today())';
    'add_days': Result := 'add_days(ordered, 30)';
    'mod': Result := 'mod(id, 10)';
    'json': Result := 'json(data, ''address.city'')  or  data->''address''->>''city''';
    'json_length': Result := 'json_length(data, ''items'')';
    'json_has': Result := 'if(json_has(data, ''email''), ''yes'', ''no'')';
  else
    Result := '';
  end;
end;

function SearchFuncs(const typed: string): TIntegerDynArray;
var
  t: string;
  i, rank: Integer;

  function Starts(const words: string): Boolean;
  begin
    Result := Pos(' ' + t, ' ' + words) > 0;
  end;

begin
  Result := nil;
  t := LowerCase(Trim(typed));
  { by name, then by another name, then by anything said about it }
  for rank := 0 to 3 do
    for i := 0 to High(List) do
    begin
      if t = '' then
      begin
        if rank = 0 then Insert(i, Result, Length(Result));
        continue;
      end;
      if Pos(t, List[i].Name) = 1 then
      begin
        if rank = 0 then Insert(i, Result, Length(Result));
      end
      else if Starts(List[i].Also) then
      begin
        if rank = 1 then Insert(i, Result, Length(Result));
      end
      else if Starts(List[i].Words) then
      begin
        if rank = 2 then Insert(i, Result, Length(Result));
      end
      else if (Pos(t, LowerCase(List[i].Name + ' ' + List[i].Does + ' ' + List[i].Group)) > 0) and (rank = 3) then
        Insert(i, Result, Length(Result));
    end;
end;

function PathParts(const path: string): TStringArray;
var
  s, part: string;
  i: Integer;

  procedure Take;
  begin
    if part <> '' then Insert(part, Result, Length(Result));
    part := '';
  end;

begin
  Result := nil;
  s := path;
  if (s <> '') and (s[1] = '$') then Delete(s, 1, 1);
  part := '';
  i := 1;
  while i <= Length(s) do
  begin
    case s[i] of
      '.', '[', ']': Take;
      '"':
        begin
          Inc(i);
          while (i <= Length(s)) and (s[i] <> '"') do
          begin
            part := part + s[i];
            Inc(i);
          end;
        end;
    else
      part := part + s[i];
    end;
    Inc(i);
  end;
  Take;
end;

{ ---- the SQL ---- }

function FuncSql(const name: string; dialect: TSqlDialect; const sql: array of string; const kinds: array of TDbKind;
  const parts: TStringArray; gives: TDbKind): string;
var
  pg, lite, my: Boolean;

  function Q(const s: string): string;
  begin
    Result := QuotedText(dialect, s);
  end;

  { a value as a text: PostgreSQL wants an enum, a uuid or a number made one first }
  function T(i: Integer): string;
  begin
    if pg then Result := 'cast(' + sql[i] + ' as text)' else Result := sql[i];
  end;

  { a whole number }
  function W(i: Integer): string;
  begin
    if pg then Result := 'cast(' + sql[i] + ' as integer)' else Result := sql[i];
  end;

  function Num(const s: string): string;
  begin
    if pg then Result := 'cast(' + s + ' as numeric)' else Result := s;
  end;

  function All_(asText: Boolean): string;
  var
    i: Integer;
  begin
    Result := '';
    for i := 0 to High(sql) do
    begin
      if i > 0 then Result := Result + ', ';
      if asText then Result := Result + T(i) else Result := Result + sql[i];
    end;
  end;

  { SQLite has no repeat(): a byte for each time, and every "00" of them made the text }
  function Times(const what, n: string): string;
  begin
    Result := 'replace(hex(zeroblob(' + n + ')), ''00'', ' + what + ')';
  end;

  function Part(const field, strf, mine: string): string;
  begin
    if pg then Result := 'cast(extract(' + field + ' from cast(' + sql[0] + ' as timestamp)) as integer)'
    else if lite then Result := 'cast(strftime(''' + strf + ''', ' + sql[0] + ') as integer)'
    else Result := mine + '(' + sql[0] + ')';
  end;

  function Json: string;
  var
    path, base, v: string;
    i: Integer;
    digits: Boolean;
    p: string;
  begin
    if pg then
    begin
      base := 'cast(' + sql[0] + ' as jsonb)';
      if Length(parts) = 0 then v := base
      else
      begin
        path := '';
        for i := 0 to High(parts) do
        begin
          if i > 0 then path := path + ', ';
          path := path + Q(parts[i]);
        end;
        path := 'array[' + path + ']';
        v := '(' + base + ' #> ' + path + ')';
      end;
      if name = 'json' then
      begin
        if Length(parts) = 0 then Result := '(' + base + ' #>> array[]::text[])'
        else Result := '(' + base + ' #>> ' + path + ')';
      end
      else if name = 'json_has' then Result := '(case when ' + sql[0] + ' is not null then ' + v + ' is not null end)'
      else if name = 'json_type' then Result := 'jsonb_typeof(' + v + ')'
      else Result := '(case when jsonb_typeof(' + v + ') = ''array'' then jsonb_array_length(' + v + ') end)';
      exit;
    end;
    path := '$';
    for p in parts do
    begin
      digits := p <> '';
      for i := 1 to Length(p) do digits := digits and (p[i] in ['0'..'9']);
      if digits then path := path + '[' + p + ']'
      else path := path + '."' + StringReplace(p, '"', '', [rfReplaceAll]) + '"';
    end;
    path := Q(path);
    if my then
    begin
      v := 'json_extract(' + sql[0] + ', ' + path + ')';
      if name = 'json' then Result := '(case when json_type(' + v + ') = ''NULL'' then null else json_unquote(' + v + ') end)'
      else if name = 'json_has' then Result := 'json_contains_path(' + sql[0] + ', ''one'', ' + path + ')'
      else if name = 'json_type' then Result := '(case json_type(' + v + ') when ''OBJECT'' then ''object'' when ''ARRAY'' then ''array'' ' +
        'when ''STRING'' then ''string'' when ''BOOLEAN'' then ''boolean'' when ''NULL'' then ''null'' when ''INTEGER'' then ''number'' ' +
        'when ''DOUBLE'' then ''number'' when ''DECIMAL'' then ''number'' end)'
      else Result := '(case when json_type(' + v + ') = ''ARRAY'' then json_length(' + v + ') end)';
      exit;
    end;
    { SQLite stops the whole statement at a text that is not JSON: such a one gives NULL }
    v := sql[0] + ', ' + path;
    if name = 'json' then Result := 'case json_type(' + v + ') when ''true'' then ''true'' when ''false'' then ''false'' else cast(json_extract(' +
      v + ') as text) end'
    else if name = 'json_has' then Result := 'json_type(' + v + ') is not null'
    else if name = 'json_type' then Result := 'case json_type(' + v + ') when ''text'' then ''string'' when ''integer'' then ''number'' ' +
      'when ''real'' then ''number'' when ''true'' then ''boolean'' when ''false'' then ''boolean'' else json_type(' + v + ') end'
    else Result := 'case when json_type(' + v + ') = ''array'' then json_array_length(' + v + ') end';
    Result := '(case when json_valid(' + sql[0] + ') then ' + Result + ' end)';
  end;

var
  i: Integer;
  nulls, list, fill: string;
begin
  pg := dialect = sdPostgres;
  lite := dialect = sdSqlite;
  my := dialect = sdMysql;
  if (name = 'upper') or (name = 'lower') or (name = 'trim') or (name = 'ltrim') or (name = 'rtrim') then
    Result := name + '(' + T(0) + ')'
  else if name = 'length' then
    if my then Result := 'char_length(' + sql[0] + ')' else Result := 'length(' + T(0) + ')'
  else if name = 'substr' then
  begin
    Result := 'substr(' + T(0) + ', ' + W(1);
    if Length(sql) > 2 then Result := Result + ', ' + W(2);
    Result := Result + ')';
  end
  else if name = 'left' then
    if lite then Result := 'substr(' + sql[0] + ', 1, max(' + sql[1] + ', 0))' else Result := 'left(' + T(0) + ', ' + W(1) + ')'
  else if name = 'right' then
    if lite then Result := '(case when ' + sql[1] + ' > 0 then substr(' + sql[0] + ', -(' + sql[1] + ')) when ' + sql[0] +
      ' is not null then '''' end)'
    else Result := 'right(' + T(0) + ', ' + W(1) + ')'
  else if (name = 'replace') then Result := 'replace(' + All_(True) + ')'
  else if (name = 'position') or (name = 'contains') then
  begin
    if pg then Result := 'strpos(' + T(0) + ', ' + T(1) + ')' else Result := 'instr(' + sql[0] + ', ' + sql[1] + ')';
    if name = 'contains' then Result := '(' + Result + ' > 0)';
  end
  else if name = 'starts_with' then
    if my then Result := '(left(' + sql[0] + ', char_length(' + sql[1] + ')) = ' + sql[1] + ')'
    else Result := '(substr(' + T(0) + ', 1, length(' + T(1) + ')) = ' + T(1) + ')'
  else if name = 'ends_with' then
    if my then Result := '(right(' + sql[0] + ', char_length(' + sql[1] + ')) = ' + sql[1] + ')'
    else if pg then Result := '(right(' + T(0) + ', length(' + T(1) + ')) = ' + T(1) + ')'
    else Result := '(substr(' + sql[0] + ', length(' + sql[0] + ') - length(' + sql[1] + ') + 1) = ' + sql[1] + ')'
  else if name = 'split_part' then
  begin
    if pg then Result := 'split_part(' + T(0) + ', ' + T(1) + ', ' + W(2) + ')'
    else
      { the first n pieces, then the last of those; nothing when there are not that many }
      Result := '(case when ' + sql[0] + ' is null or ' + sql[1] + ' is null or ' + sql[2] + ' is null then null ' +
        'when (char_length(' + sql[0] + ') - char_length(replace(' + sql[0] + ', ' + sql[1] + ', ''''))) / ' +
        'nullif(char_length(' + sql[1] + '), 0) >= ' + sql[2] + ' - 1 then substring_index(substring_index(' + sql[0] + ', ' +
        sql[1] + ', ' + sql[2] + '), ' + sql[1] + ', -1) else '''' end)';
  end
  else if (name = 'lpad') or (name = 'rpad') then
    if not lite then Result := name + '(' + T(0) + ', ' + W(1) + ', ' + T(2) + ')'
    else
    begin
      fill := Times(sql[2], 'max(' + sql[1] + ', 0)');
      if name = 'rpad' then Result := 'substr(' + sql[0] + ' || ' + fill + ', 1, ' + sql[1] + ')'
      else Result := '(case when length(' + sql[0] + ') >= ' + sql[1] + ' then substr(' + sql[0] + ', 1, ' + sql[1] + ') else substr(' +
        fill + ', 1, ' + sql[1] + ' - length(' + sql[0] + ')) || ' + sql[0] + ' end)';
    end
  else if name = 'repeat' then
    if lite then Result := '(case when ' + sql[0] + ' is not null then ' + Times(sql[0], 'max(' + sql[1] + ', 0)') + ' end)'
    else Result := 'repeat(' + T(0) + ', ' + W(1) + ')'
  else if name = 'concat' then
  begin
    list := '';
    for i := 0 to High(sql) do
    begin
      if i > 0 then
        if my then list := list + ', ' else list := list + ' || ';
      if (kinds[i] = dkDate) and my then list := list + 'coalesce(cast(' + sql[i] + ' as char), '''')'
      else list := list + 'coalesce(' + T(i) + ', '''')';
    end;
    if my then Result := 'concat(' + list + ')' else Result := '(' + list + ')';
  end
  else if name = 'round' then
  begin
    if Length(sql) > 1 then list := sql[1] else list := '0';
    Result := 'round(' + Num(sql[0]) + ', ' + list + ')';
  end
  else if (name = 'floor') or (name = 'ceil') then
    if lite then Result := 'cast(' + name + '(' + sql[0] + ') as integer)' else Result := name + '(' + sql[0] + ')'
  else if (name = 'abs') or (name = 'sign') then Result := name + '(' + sql[0] + ')'
  else if name = 'mod' then
    if pg then Result := 'mod(' + Num(sql[0]) + ', nullif(' + Num(sql[1]) + ', 0))'
    else if my then Result := 'mod(' + sql[0] + ', nullif(' + sql[1] + ', 0))'
    { SQLite's % is for whole numbers only }
    else Result := 'round(' + sql[0] + ' - cast(cast(' + sql[0] + ' as real) / nullif(' + sql[1] + ', 0) as integer) * ' + sql[1] + ', 10)'
  else if name = 'power' then
    if pg then Result := 'round(cast(power(cast(' + sql[0] + ' as double precision), cast(' + sql[1] + ' as double precision)) as numeric), 6)'
    else Result := 'round(power(' + sql[0] + ', ' + sql[1] + '), 6)'
  else if name = 'sqrt' then
    Result := '(case when ' + sql[0] + ' >= 0 then round(' + Num('sqrt(' + sql[0] + ')') + ', 6) end)'
  else if (name = 'greatest') or (name = 'least') then
  begin
    list := All_(gives = dkText);
    if lite then
    begin
      if name = 'greatest' then Result := 'max(' + list + ')' else Result := 'min(' + list + ')';
    end
    else if pg then
    begin
      { PostgreSQL passes NULL by; the others give NULL }
      nulls := '';
      for i := 0 to High(sql) do
      begin
        if i > 0 then nulls := nulls + ' or ';
        nulls := nulls + sql[i] + ' is null';
      end;
      Result := '(case when ' + nulls + ' then null else ' + name + '(' + list + ') end)';
    end
    else Result := name + '(' + list + ')';
  end
  else if name = 'number' then
  begin
    if kinds[0] in [dkInteger, dkDecimal] then Result := sql[0]
    else if pg then Result := '(case when ' + T(0) + ' ~ ''^ *-?[0-9]+([.][0-9]+)? *$'' then cast(trim(' + T(0) + ') as numeric) end)'
    else if my then Result := '(case when ' + sql[0] + ' regexp ''^ *-?[0-9]+([.][0-9]+)? *$'' then cast(trim(' + sql[0] +
      ') as decimal(30,10)) end)'
    else
    begin
      list := 'trim(' + sql[0] + ')';
      Result := '(case when ' + list + ' glob ''*[0-9]'' and ' + list + ' not glob ''*[^0-9.-]*'' and ' + list +
        ' not glob ''*.*.*'' and ' + list + ' not glob ''?*-*'' then cast(' + list + ' as real) end)';
    end;
  end
  else if name = 'text' then
    if my then Result := 'cast(' + sql[0] + ' as char)' else Result := 'cast(' + sql[0] + ' as text)'
  else if name = 'date' then
    if pg then Result := 'cast(' + sql[0] + ' as date)' else Result := 'date(' + sql[0] + ')'
  else if name = 'if' then
  begin
    if gives = dkText then Result := '(case when ' + sql[0] + ' then ' + T(1) + ' else ' + T(2) + ' end)'
    else Result := '(case when ' + sql[0] + ' then ' + sql[1] + ' else ' + sql[2] + ' end)';
  end
  else if (name = 'coalesce') or (name = 'nullif') then Result := name + '(' + All_(gives = dkText) + ')'
  else if name = 'today' then
    if pg then Result := 'current_date' else if my then Result := 'curdate()' else Result := 'date(''now'', ''localtime'')'
  else if name = 'year' then Result := Part('year', '%Y', 'year')
  else if name = 'month' then Result := Part('month', '%m', 'month')
  else if name = 'day' then Result := Part('day', '%d', 'dayofmonth')
  else if name = 'hour' then Result := Part('hour', '%H', 'hour')
  else if name = 'minute' then Result := Part('minute', '%M', 'minute')
  else if name = 'weekday' then
    if pg then Result := 'cast(extract(isodow from cast(' + sql[0] + ' as timestamp)) as integer)'
    else if my then Result := '(weekday(' + sql[0] + ') + 1)'
    else Result := '((cast(strftime(''%w'', ' + sql[0] + ') as integer) + 6) % 7 + 1)'
  else if name = 'days_between' then
    if pg then Result := '(cast(' + sql[1] + ' as date) - cast(' + sql[0] + ' as date))'
    else if my then Result := 'datediff(' + sql[1] + ', ' + sql[0] + ')'
    else Result := 'cast(julianday(date(' + sql[1] + ')) - julianday(date(' + sql[0] + ')) as integer)'
  else if name = 'add_days' then
    if pg then Result := '(cast(' + sql[0] + ' as date) + ' + W(1) + ')'
    else if my then Result := 'date(date_add(' + sql[0] + ', interval ' + sql[1] + ' day))'
    else Result := 'date(' + sql[0] + ', (' + sql[1] + ') || '' days'')'
  else Result := Json;
end;

{ ---- worked out here, for the made-up shop ---- }

function FuncValue(const name: string; const v: array of TDbValue; const kinds: array of TDbKind;
  const parts: TStringArray; gives: TDbKind): TDbValue;
var
  fs: TFormatSettings;

  function S(i: Integer): UnicodeString;
  begin
    Result := UTF8Decode(v[i].Text);
  end;

  function N(i: Integer): Double;
  begin
    Result := StrToFloatDef(v[i].Text, 0, fs);
  end;

  function W(i: Integer): Integer;
  begin
    Result := Round(N(i));
  end;

  function Txt(const s_: UnicodeString): TDbValue;
  begin
    Result := DbValue(UTF8Encode(s_));
  end;

  function Int_(x: Int64): TDbValue;
  begin
    Result := DbValue(IntToStr(x));
  end;

  function Said(x: Double): TDbValue;
  begin
    Result := DbValue(FormatFloat('0.######', x, fs));
  end;

  function YesNo(b: Boolean): TDbValue;
  begin
    if b then Result := DbValue('1') else Result := DbValue('0');
  end;

  function AsDate(i: Integer; out d: TDateTime): Boolean;
  var
    t: string;
    y, m, dd, h, mi: Integer;
  begin
    t := v[i].Text;
    y := StrToIntDef(Copy(t, 1, 4), 0);
    m := StrToIntDef(Copy(t, 6, 2), 0);
    dd := StrToIntDef(Copy(t, 9, 2), 0);
    Result := TryEncodeDate(y, m, dd, d);
    h := StrToIntDef(Copy(t, 12, 2), 0);
    mi := StrToIntDef(Copy(t, 15, 2), 0);
    if Result then d := d + EncodeTime(EnsureRange(h, 0, 23), EnsureRange(mi, 0, 59), 0, 0);
  end;

  function Day_(d: TDateTime): TDbValue;
  begin
    Result := DbValue(FormatDateTime('yyyy"-"mm"-"dd', d));
  end;

  function Pad(left: Boolean): TDbValue;
  var
    s_, fill, more: UnicodeString;
    want: Integer;
  begin
    s_ := S(0);
    want := Max(W(1), 0);
    fill := S(2);
    if Length(s_) >= want then exit(Txt(Copy(s_, 1, want)));
    if fill = '' then exit(Txt(s_));
    more := '';
    while Length(more) < want - Length(s_) do more := more + fill;
    SetLength(more, want - Length(s_));
    if left then Result := Txt(more + s_) else Result := Txt(s_ + more);
  end;

  function Json: TDbValue;
  var
    data, at: TJSONData;
    p: string;
    k: Integer;
  begin
    Result := DbNull;
    data := nil;
    try
      try
        data := GetJSON(v[0].Text);
      except
        on Exception do exit;
      end;
      at := data;
      for p in parts do
      begin
        if at is TJSONObject then at := TJSONObject(at).Find(p)
        else if at is TJSONArray then
        begin
          k := StrToIntDef(p, -1);
          if (k >= 0) and (k < at.Count) then at := TJSONArray(at).Items[k] else at := nil;
        end
        else at := nil;
        if at = nil then break;
      end;
      if name = 'json_has' then exit(YesNo(at <> nil));
      if at = nil then exit;
      if name = 'json_type' then
        case at.JSONType of
          jtObject: Result := DbValue('object');
          jtArray: Result := DbValue('array');
          jtString: Result := DbValue('string');
          jtNumber: Result := DbValue('number');
          jtBoolean: Result := DbValue('boolean');
        else
          Result := DbValue('null');
        end
      else if name = 'json_length' then
      begin
        if at is TJSONArray then Result := Int_(at.Count);
      end
      else
        case at.JSONType of
          jtNull: ;
          jtString: Result := DbValue(at.AsString);
          jtObject, jtArray: Result := DbValue(at.AsJSON);
        else
          Result := DbValue(at.AsJSON);
        end;
    finally
      data.Free;
    end;
  end;

var
  i, k, from, count: Integer;
  s_: UnicodeString;
  pieces: array of UnicodeString;
  d, e: TDateTime;
  x, y: Double;
  t: string;
begin
  fs := DefaultFormatSettings;
  fs.DecimalSeparator := '.';
  Result := DbNull;
  { these take NULL in; every other gives NULL for NULL }
  if name = 'coalesce' then
  begin
    for i := 0 to High(v) do
      if v[i].State <> dsNull then exit(v[i]);
    exit;
  end;
  if name = 'concat' then
  begin
    t := '';
    for i := 0 to High(v) do
      if v[i].State <> dsNull then t := t + v[i].Text;
    exit(DbValue(t));
  end;
  if name = 'if' then
  begin
    if (v[0].State <> dsNull) and (v[0].Text = '1') then exit(v[1]) else exit(v[2]);
  end;
  if name = 'today' then exit(Day_(Date));
  if name = 'nullif' then
  begin
    if (v[0].State <> dsNull) and (v[1].State <> dsNull) and (CompareValues(v[0], v[1], gives) = 0) then exit;
    exit(v[0]);
  end;
  for i := 0 to High(v) do
    if v[i].State = dsNull then exit;

  if name = 'upper' then Result := Txt(UnicodeUpperCase(S(0)))
  else if name = 'lower' then Result := Txt(UnicodeLowerCase(S(0)))
  else if (name = 'trim') or (name = 'ltrim') or (name = 'rtrim') then
  begin
    s_ := S(0);
    if name <> 'rtrim' then
      while (s_ <> '') and (s_[1] = ' ') do Delete(s_, 1, 1);
    if name <> 'ltrim' then
      while (s_ <> '') and (s_[Length(s_)] = ' ') do SetLength(s_, Length(s_) - 1);
    Result := Txt(s_);
  end
  else if name = 'length' then Result := Int_(Length(S(0)))
  else if name = 'substr' then
  begin
    from := W(1);
    if Length(v) > 2 then count := W(2) else count := MaxInt div 2;
    k := from + count;
    if from < 1 then from := 1;
    Result := Txt(Copy(S(0), from, Max(0, k - from)));
  end
  else if name = 'left' then Result := Txt(Copy(S(0), 1, Max(W(1), 0)))
  else if name = 'right' then
  begin
    k := EnsureRange(W(1), 0, Length(S(0)));
    Result := Txt(Copy(S(0), Length(S(0)) - k + 1, k));
  end
  else if name = 'replace' then Result := Txt(UnicodeStringReplace(S(0), S(1), S(2), [rfReplaceAll]))
  else if name = 'position' then Result := Int_(Pos(S(1), S(0)))
  else if name = 'contains' then Result := YesNo((S(1) = '') or (Pos(S(1), S(0)) > 0))
  else if name = 'starts_with' then Result := YesNo(Copy(S(0), 1, Length(S(1))) = S(1))
  else if name = 'ends_with' then Result := YesNo((Length(S(1)) <= Length(S(0))) and
    (Copy(S(0), Length(S(0)) - Length(S(1)) + 1, Length(S(1))) = S(1)))
  else if name = 'split_part' then
  begin
    s_ := S(0);
    pieces := nil;
    if S(1) <> '' then
      while Pos(S(1), s_) > 0 do
      begin
        Insert(Copy(s_, 1, Pos(S(1), s_) - 1), pieces, Length(pieces));
        Delete(s_, 1, Pos(S(1), s_) + Length(S(1)) - 1);
      end;
    Insert(s_, pieces, Length(pieces));
    if (W(2) >= 1) and (W(2) <= Length(pieces)) then Result := Txt(pieces[W(2) - 1]) else Result := Txt('');
  end
  else if name = 'lpad' then Result := Pad(True)
  else if name = 'rpad' then Result := Pad(False)
  else if name = 'repeat' then
  begin
    s_ := '';
    for i := 1 to Min(W(1), 10000) do s_ := s_ + S(0);
    Result := Txt(s_);
  end
  else if name = 'round' then
  begin
    if Length(v) > 1 then k := W(1) else k := 0;
    if k = 0 then Result := DbValue(FormatFloat('0', N(0), fs))
    else Result := DbValue(FormatFloat('0.' + StringOfChar('0', k), N(0), fs));
  end
  else if name = 'floor' then Result := Int_(Floor64(N(0)))
  else if name = 'ceil' then Result := Int_(Ceil64(N(0)))
  else if name = 'abs' then Result := Said(Abs(N(0)))
  else if name = 'sign' then Result := Int_(Sign(N(0)))
  else if name = 'mod' then
  begin
    y := N(1);
    if y <> 0 then Result := Said(N(0) - Int(N(0) / y) * y);
  end
  else if name = 'power' then Result := Said(Power(N(0), N(1)))
  else if name = 'sqrt' then
  begin
    if N(0) >= 0 then Result := Said(Sqrt(N(0)));
  end
  else if (name = 'greatest') or (name = 'least') then
  begin
    Result := v[0];
    for i := 1 to High(v) do
      if (CompareValues(v[i], Result, gives) > 0) = (name = 'greatest') then Result := v[i];
  end
  else if name = 'number' then
  begin
    t := Trim(v[0].Text);
    if TryStrToFloat(t, x, fs) then Result := DbValue(t);
  end
  else if name = 'text' then Result := v[0]
  else if (name = 'json') or (name = 'json_length') or (name = 'json_has') or (name = 'json_type') then Result := Json
  else if AsDate(0, d) then
  begin
    if name = 'date' then Result := Day_(d)
    else if name = 'year' then Result := Int_(StrToInt(FormatDateTime('yyyy', d)))
    else if name = 'month' then Result := Int_(StrToInt(FormatDateTime('m', d)))
    else if name = 'day' then Result := Int_(StrToInt(FormatDateTime('d', d)))
    else if name = 'hour' then Result := Int_(StrToInt(FormatDateTime('h', d)))
    else if name = 'minute' then Result := Int_(StrToInt(FormatDateTime('n', d)))
    else if name = 'weekday' then Result := Int_((DayOfWeek(d) + 5) mod 7 + 1)
    else if name = 'add_days' then Result := Day_(d + W(1))
    else if (name = 'days_between') and AsDate(1, e) then Result := Int_(Trunc(e) - Trunc(d));
  end;
end;

initialization
  Fill;
end.
