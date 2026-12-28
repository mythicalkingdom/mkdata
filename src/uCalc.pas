unit uCalc;
{$mode objfpc}{$H+}
{ The formula of a calculated column: read, checked and turned into a tree.  mkdata reads it itself and writes the SQL
  for each database (uSqlBrowse) or works it out (uMemSource); what was typed never reaches a database as it is.

    total - sum(payments.amount)        upper(name)        customer.name || ', ' || customer.city
    if(paid, 'yes', 'no')               data->>'city'      date_due - today()

  A name is a column of the table; with dots, a column of a record reached by a link.  Where several records are
  reached, sum, avg, min, max or count says how they become one. }

interface

uses
  Classes, SysUtils, uDataSource;

type
  TCalcOp = (coColumn, coNumber, coText, coYesNo, coMinus, coNot, coIsNull, coOperator, coFunction);

  TCalc = class
  public
    Op: TCalcOp;
    Name: string;                { the operator or the function }
    Text: string;                { a number or a text as typed; yes or no: '1', '0' }
    Parts: TStringArray;         { a JSON function: the path, taken apart }
    Ref: TColRef;                { coColumn }
    Index: Integer;              { coColumn: which of the columns the formula reads }
    Kind: TDbKind;               { what comes out }
    Args: array of TCalc;
    destructor Destroy; override;
  end;

  ECalc = class(Exception);

{ nil when it cannot be read; why then says so in plain words }
function CompileCalc(src: TDataSource; const table, formula: string; out why: string): TCalc;
{ the columns it reads; Index of each coColumn points here }
procedure CalcColumns(c: TCalc; var refs: TColRefs);
{ how a name is written in a formula: bare when it can be, else in [brackets] }
function CalcName(const name: string): string;
{ the name of the way from a table to the records of one link step, as a formula writes it }
function CalcStepName(src: TDataSource; const step: TLinkStep): string;
{ where the cursor is, for help while typing.  cursor: how many bytes are before it.
  inside: the number of the function (uCalcFuncs) whose brackets it is in, -1 none; from: where the word that ends at
  the cursor starts (from 1); word: that word, '' none }
procedure CalcAt(const formula: string; cursor: Integer; out inside, from: Integer; out word: string);
{ every step that leads away from a table }
function CalcSteps(src: TDataSource; const table: string): TLinkPath;

implementation

uses
  Types, Math, uViews, uCalcFuncs;

destructor TCalc.Destroy;
var
  a: TCalc;
begin
  for a in Args do a.Free;
  inherited Destroy;
end;

function IsNameStart(c: Char): Boolean;
begin
  Result := (c in ['a'..'z', 'A'..'Z', '_']) or (c >= #128);
end;

function CalcName(const name: string): string;
var
  i: Integer;
  bare: Boolean;
begin
  bare := (name <> '') and IsNameStart(name[1]);
  for i := 2 to Length(name) do bare := bare and (IsNameStart(name[i]) or (name[i] in ['0'..'9']));
  if bare then Result := name else Result := '[' + name + ']';
end;

function CalcStepName(src: TDataSource; const step: TLinkStep): string;
var
  path: TLinkPath;
  title: string;
  i: Integer;
begin
  path := nil;
  SetLength(path, 1);
  path[0] := step;
  title := ColTitle(src, PathRef(path, '?'));
  i := Pos(' › ?', title);
  if i > 0 then Result := Copy(title, 1, i - 1) else Result := title;
end;

function CalcSteps(src: TDataSource; const table: string): TLinkPath;
var
  l: TLink;

  procedure Add(forward: Boolean);
  begin
    SetLength(Result, Length(Result) + 1);
    Result[High(Result)].Link := LinkKey(l);
    Result[High(Result)].Forward := forward;
  end;

begin
  Result := nil;
  for l in src.Links do
  begin
    if l.FromTable = table then Add(True);
    if l.ToTable = table then Add(False);
  end;
end;

procedure CalcAt(const formula: string; cursor: Integer; out inside, from: Integer; out word: string);
var
  i, j: Integer;
  open_: array of Integer;          { for each bracket not yet closed, the function it belongs to; -1 none }
  quote: Char;
  name: string;
begin
  if cursor > Length(formula) then cursor := Length(formula);
  if cursor < 0 then cursor := 0;
  open_ := nil;
  quote := #0;
  name := '';
  word := '';
  from := cursor + 1;
  for i := 1 to cursor do
  begin
    if quote <> #0 then
    begin
      if formula[i] = quote then quote := #0;
      continue;
    end;
    case formula[i] of
      '''', '"', '`': quote := formula[i];
      '[': quote := ']';
      '(':
        begin
          j := -1;
          if name <> '' then j := FindFunc(name);
          Insert(j, open_, Length(open_));
          name := '';
        end;
      ')': if Length(open_) > 0 then SetLength(open_, Length(open_) - 1);
    end;
    if IsNameStart(formula[i]) or ((name <> '') and (formula[i] in ['0'..'9'])) then name := name + formula[i]
    else if formula[i] <> ' ' then name := '';
  end;
  inside := -1;
  for i := High(open_) downto 0 do
    if open_[i] >= 0 then
    begin
      inside := open_[i];
      break;
    end;
  if quote <> #0 then exit;
  i := cursor;
  while (i > 0) and (IsNameStart(formula[i]) or (formula[i] in ['0'..'9'])) do Dec(i);
  { a word after a dot is a column of a linked record }
  if (i < cursor) and IsNameStart(formula[i + 1]) and not ((i > 0) and (formula[i] = '.')) then
  begin
    from := i + 1;
    word := Copy(formula, from, cursor - i);
  end;
end;

type
  TTokenKind = (tkEnd, tkNumber, tkString, tkName, tkSign);

  TParser = class
    Src: TDataSource;
    Table, S: string;
    P, Depth: Integer;
    Kind: TTokenKind;
    Tok: string;
    Quoted: Boolean;             { the name was in brackets or quotes: never a function }
    procedure Next;
    function Is_(const sign: string): Boolean;
    procedure Expect(const sign: string);
    function Node(op: TCalcOp; const name: string; kind_: TDbKind; const args: array of TCalc): TCalc;
    function Word_(const w: string): Boolean;
    function Either: TCalc;
    function Both: TCalc;
    function Negated: TCalc;
    function Comparison: TCalc;
    function Postfixed: TCalc;
    function Joined: TCalc;
    function Added: TCalc;
    function Multiplied: TCalc;
    function Signed_: TCalc;
    function Primary: TCalc;
    function Column(const func: string): TCalc;
    function Call(const func: string): TCalc;
    function Function_(index: Integer; var args: array of TCalc; count: Integer; literal: Boolean): TCalc;
  end;

procedure Fail(const why: string);
begin
  raise ECalc.Create(why);
end;

function KindWords(k: TDbKind): string;
begin
  case k of
    dkInteger, dkDecimal: Result := 'a number';
    dkText: Result := 'a text';
    dkBool: Result := 'yes or no';
  else
    Result := 'a date';
  end;
end;

procedure TParser.Next;
var
  from: Integer;
  close_: Char;
begin
  while (P <= Length(S)) and (S[P] <= ' ') do Inc(P);
  Tok := '';
  Quoted := False;
  if P > Length(S) then
  begin
    Kind := tkEnd;
    exit;
  end;
  from := P;
  if S[P] in ['0'..'9'] then
  begin
    while (P <= Length(S)) and (S[P] in ['0'..'9']) do Inc(P);
    if (P < Length(S)) and (S[P] = '.') and (S[P + 1] in ['0'..'9']) then
    begin
      Inc(P);
      while (P <= Length(S)) and (S[P] in ['0'..'9']) do Inc(P);
    end;
    Kind := tkNumber;
    Tok := Copy(S, from, P - from);
    if (P <= Length(S)) and IsNameStart(S[P]) then Fail('A space or a sign is missing after ' + Tok);
  end
  else if IsNameStart(S[P]) then
  begin
    while (P <= Length(S)) and (IsNameStart(S[P]) or (S[P] in ['0'..'9'])) do Inc(P);
    Kind := tkName;
    Tok := Copy(S, from, P - from);
  end
  else if S[P] = '''' then
  begin
    Inc(P);
    repeat
      if P > Length(S) then Fail('A text is not closed: it wants another ''');
      if S[P] = '''' then
      begin
        Inc(P);
        if (P > Length(S)) or (S[P] <> '''') then break;      { two together stand for one }
      end;
      Tok := Tok + S[P];
      Inc(P);
    until False;
    Kind := tkString;
  end
  else if S[P] in ['[', '"', '`'] then
  begin
    if S[P] = '[' then close_ := ']' else close_ := S[P];
    Inc(P);
    while (P <= Length(S)) and (S[P] <> close_) do Inc(P);
    if P > Length(S) then Fail('A name is not closed: it wants ' + close_);
    Tok := Copy(S, from + 1, P - from - 1);
    Inc(P);
    Kind := tkName;
    Quoted := True;
  end
  else
  begin
    Kind := tkSign;
    Tok := Copy(S, P, 2);
    if Copy(S, P, 3) = '->>' then Tok := '->>'
    else if (Tok <> '||') and (Tok <> '<=') and (Tok <> '>=') and (Tok <> '<>') and (Tok <> '!=') and (Tok <> '->') and
      (Tok <> '==') then Tok := S[P];
    Inc(P, Length(Tok));
    if Pos(' ' + Tok + ' ', ' + - * / % ( ) , . = == < > || <= >= <> != -> ->> ') = 0 then Fail('"' + Tok + '" means nothing here');
  end;
end;

function TParser.Is_(const sign: string): Boolean;
begin
  Result := (Kind = tkSign) and (Tok = sign);
end;

procedure TParser.Expect(const sign: string);
begin
  if not Is_(sign) then Fail('A ' + sign + ' is missing');
  Next;
end;

function TParser.Node(op: TCalcOp; const name: string; kind_: TDbKind; const args: array of TCalc): TCalc;
var
  i: Integer;
begin
  Result := TCalc.Create;
  Result.Op := op;
  Result.Name := name;
  Result.Kind := kind_;
  SetLength(Result.Args, Length(args));
  for i := 0 to High(args) do Result.Args[i] := args[i];
end;

{ a failure part way leaves what was built: each level frees what it holds }

function TParser.Word_(const w: string): Boolean;
begin
  Result := (Kind = tkName) and not Quoted and SameText(Tok, w);
end;

procedure WantYesNo(const word_: string; c: TCalc);
begin
  if c.Kind <> dkBool then Fail('"' + word_ + '" joins conditions: ' + KindWords(c.Kind) + ' is not one');
end;

function TParser.Either: TCalc;
var
  a, b: TCalc;
begin
  a := Both();
  b := nil;
  try
    while Word_('or') do
    begin
      Next;
      b := Both();
      WantYesNo('or', a);
      WantYesNo('or', b);
      a := Node(coOperator, 'or', dkBool, [a, b]);
      b := nil;
    end;
    Result := a;
  except
    a.Free;
    b.Free;
    raise;
  end;
end;

function TParser.Both: TCalc;
var
  a, b: TCalc;
begin
  a := Negated();
  b := nil;
  try
    while Word_('and') do
    begin
      Next;
      b := Negated();
      WantYesNo('and', a);
      WantYesNo('and', b);
      a := Node(coOperator, 'and', dkBool, [a, b]);
      b := nil;
    end;
    Result := a;
  except
    a.Free;
    b.Free;
    raise;
  end;
end;

function TParser.Negated: TCalc;
var
  a: TCalc;
begin
  if not Word_('not') then exit(Comparison());
  Inc(Depth);
  if Depth > 40 then Fail('The formula is too deeply nested');
  Next;
  a := Negated();
  Dec(Depth);
  if a.Kind <> dkBool then
  begin
    a.Free;
    Fail('"not" works on a condition');
  end;
  Result := Node(coNot, 'not', dkBool, [a]);
end;

function TParser.Comparison: TCalc;
var
  op: string;
  a, b: TCalc;
  ok: Boolean;
begin
  Result := Joined;
  if Word_('is') then
  begin
    a := Result;
    try
      Next;
      op := 'is';
      if Word_('not') then
      begin
        op := 'is not';
        Next;
      end;
      if not Word_('null') then Fail('After "is" comes "null" or "not null"');
      Next;
      Result := Node(coIsNull, op, dkBool, [a]);
    except
      a.Free;
      raise;
    end;
    exit;
  end;
  if not (Is_('=') or Is_('==') or Is_('<>') or Is_('!=') or Is_('<') or Is_('<=') or Is_('>') or Is_('>=')) then exit;
  a := Result;
  b := nil;
  try
    op := Tok;
    if op = '!=' then op := '<>';
    if op = '==' then op := '=';
    Next;
    b := Joined;
    ok := ((a.Kind in [dkInteger, dkDecimal]) and (b.Kind in [dkInteger, dkDecimal])) or (a.Kind = b.Kind) or
      { a date beside a date typed as a text }
      ((a.Kind = dkDate) and (b.Op = coText)) or ((b.Kind = dkDate) and (a.Op = coText));
    if not ok then Fail(KindWords(a.Kind) + ' cannot be compared with ' + KindWords(b.Kind));
    Result := Node(coOperator, op, dkBool, [a, b]);
  except
    a.Free;
    b.Free;
    raise;
  end;
end;

function TParser.Joined: TCalc;
var
  a, b: TCalc;
begin
  Result := Added;
  b := nil;
  a := Result;
  try
    while Is_('||') do
    begin
      Next;
      b := Added;
      if (a.Kind = dkBool) or (b.Kind = dkBool) then Fail('Yes or no cannot be joined to a text');
      a := Node(coOperator, '||', dkText, [a, b]);
      b := nil;
    end;
    Result := a;
  except
    a.Free;
    b.Free;
    raise;
  end;
end;

procedure WantNumbers(const sign: string; a, b: TCalc);
var
  k: TDbKind;
begin
  k := a.Kind;
  if k in [dkInteger, dkDecimal] then k := b.Kind;
  if k = dkText then
    if sign = '+' then Fail('+ adds numbers; to join texts use ||')
    else Fail(sign + ' works on numbers, not on a text');
  if k = dkDate then Fail('With a date: take another date from it, or add a whole number of days');
  if k = dkBool then Fail(sign + ' works on numbers, not on yes or no');
end;

function Wider(a, b: TDbKind): TDbKind;
begin
  if (a = dkInteger) and (b = dkInteger) then Result := dkInteger else Result := dkDecimal;
end;

function TParser.Added: TCalc;
var
  a, b: TCalc;
  op: string;
begin
  a := Multiplied;
  b := nil;
  try
    while Is_('+') or Is_('-') do
    begin
      op := Tok;
      Next;
      b := Multiplied;
      { dates: one from another is days, and days can be added to one }
      if (op = '-') and (a.Kind = dkDate) and (b.Kind = dkDate) then
        a := Node(coFunction, 'days_between', dkInteger, [b, a])
      else if (a.Kind = dkDate) and (b.Kind = dkInteger) then
      begin
        if op = '-' then b := Node(coMinus, '-', dkInteger, [b]);
        a := Node(coFunction, 'add_days', dkDate, [a, b]);
      end
      else
      begin
        WantNumbers(op, a, b);
        a := Node(coOperator, op, Wider(a.Kind, b.Kind), [a, b]);
      end;
      b := nil;
    end;
    Result := a;
  except
    a.Free;
    b.Free;
    raise;
  end;
end;

function TParser.Multiplied: TCalc;
var
  a, b: TCalc;
  op: string;
begin
  a := Signed_;
  b := nil;
  try
    while Is_('*') or Is_('/') or Is_('%') do
    begin
      op := Tok;
      Next;
      b := Signed_;
      WantNumbers(op, a, b);
      if op = '%' then a := Node(coFunction, 'mod', Wider(a.Kind, b.Kind), [a, b])
      else if op = '/' then a := Node(coOperator, op, dkDecimal, [a, b])
      else a := Node(coOperator, op, Wider(a.Kind, b.Kind), [a, b]);
      b := nil;
    end;
    Result := a;
  except
    a.Free;
    b.Free;
    raise;
  end;
end;

function TParser.Signed_: TCalc;
var
  a: TCalc;
begin
  Inc(Depth);
  if Depth > 40 then Fail('The formula is too deeply nested');
  if Is_('-') then
  begin
    Next;
    a := Signed_();
    if not (a.Kind in [dkInteger, dkDecimal]) then
    begin
      a.Free;
      Fail('- works on numbers');
    end;
    Result := Node(coMinus, '-', a.Kind, [a]);
  end
  else Result := Postfixed();
  Dec(Depth);
end;

function TParser.Primary: TCalc;
var
  name: string;
  from: Integer;
  wasQuoted: Boolean;
begin
  case Kind of
    tkNumber:
      begin
        if Pos('.', Tok) > 0 then Result := Node(coNumber, '', dkDecimal, []) else Result := Node(coNumber, '', dkInteger, []);
        Result.Text := Tok;
        Next;
      end;
    tkString:
      begin
        Result := Node(coText, '', dkText, []);
        Result.Text := Tok;
        Next;
      end;
    tkName:
      begin
        name := Tok;
        wasQuoted := Quoted;
        from := P;
        Next;
        if not wasQuoted and (SameText(name, 'true') or SameText(name, 'false')) and not Is_('.') then
        begin
          Result := Node(coYesNo, '', dkBool, []);
          Result.Text := IntToStr(Ord(SameText(name, 'true')));
        end
        else if not wasQuoted and SameText(name, 'null') and not Is_('.') then
          Fail('NULL cannot be typed; ask with "is null", or replace it with coalesce()')
        else if Is_('(') and not wasQuoted then
        begin
          Next;
          Result := Call(LowerCase(name));
        end
        else
        begin
          { back to the name, to read it as a column }
          P := from;
          Tok := name;
          Kind := tkName;
          Result := Column('');
        end;
      end;
  else
    if not Is_('(') then
      if Kind = tkEnd then Fail('The formula is not finished') else Fail('"' + Tok + '" is not expected here');
    Next;
    Result := Either();
    try
      Expect(')');
    except
      Result.Free;
      raise;
    end;
  end;
end;

{ the number of a function; fails when there is none }
function Named_(const name: string): Integer;
var
  near: TIntegerDynArray;
  said: string;
  i: Integer;
begin
  Result := FindFunc(name);
  if Result >= 0 then exit;
  near := SearchFuncs(name);
  said := '';
  for i := 0 to Min(2, High(near)) do
  begin
    if said <> '' then said := said + ' or ';
    said := said + FuncSignature(Func(near[i]));
  end;
  if said = '' then Fail('There is no function ' + name + '(); "All functions" lists what there is')
  else Fail('There is no function ' + name + '(); did you mean ' + said + '?');
end;

{ data->'a'->>'b', as PostgreSQL writes it: the same as json(data, 'a', 'b') }
function TParser.Postfixed: TCalc;
var
  a, part: TCalc;
begin
  Result := Primary;
  if not (Is_('->') or Is_('->>')) then exit;
  a := Result;
  part := nil;
  try
    if a.Kind <> dkText then Fail('-> reads a JSON column');
    while Is_('->') or Is_('->>') do
    begin
      Next;
      if not (Kind in [tkString, tkNumber]) then Fail('After -> comes a name in quotes, or a number');
      if (a.Op <> coFunction) or (a.Name <> 'json') then a := Node(coFunction, 'json', dkText, [a]);
      Insert(Tok, a.Parts, Length(a.Parts));
      Next;
    end;
    Result := a;
  except
    a.Free;
    part.Free;
    raise;
  end;
end;

{ the name now in hand and those after its dots.  func: the summary it stands in; '' none }
function TParser.Column(const func: string): TCalc;
var
  names: array of string;
  path: TLinkPath;
  here, what: string;
  i, c, found, n, last: Integer;
  steps: TLinkPath;
  step: TLinkStep;
  many: Boolean;
  summary: TSummary;
  kind_: TDbKind;
begin
  names := nil;
  repeat
    if Kind <> tkName then Fail('A column name is wanted');
    Insert(Tok, names, Length(names));
    Next;
    if not Is_('.') then break;
    Next;
  until False;

  path := nil;
  many := False;
  here := Table;
  { count(payments) names the records; every other use names a column last }
  if func = 'count' then last := High(names) else last := High(names) - 1;
  for i := 0 to last do
  begin
    steps := CalcSteps(Src, here);
    found := 0;
    for step in steps do
      if SameText(CalcStepName(Src, step), names[i]) then
      begin
        if found = 0 then
        begin
          SetLength(path, Length(path) + 1);
          path[High(path)] := step;
        end;
        Inc(found);
      end;
    { a count may also be of a column: count(payments.amount) is not offered, so say what is }
    if found = 0 then Fail('There is no link called ' + names[i] + ' from ' + TableLabel(Src, here));
    if found > 1 then Fail('More than one link is called ' + names[i] + '; it cannot be told which is meant');
    if not StepIsOne(Src, path[High(path)]) then many := True;
    here := StepTable(Src, path[High(path)]);
  end;

  if func = 'count' then
  begin
    if not many then Fail('count() counts linked records: name a link that leads to several');
    Result := Node(coColumn, '', dkInteger, []);
    Result.Ref := PathRef(path, '', suCount);
    exit;
  end;

  what := names[High(names)];
  c := -1;
  n := Src.ColumnIndex(here, what);
  if n >= 0 then c := n
  else
    for i := 0 to High(Src.Info(here).Columns) do
      if SameText(Src.Info(here).Columns[i].Name, what) then c := i;
  if c < 0 then
  begin
    if (func = '') and (Length(names) = 1) then
      for step in CalcSteps(Src, here) do
        if SameText(CalcStepName(Src, step), what) then
          Fail(what + ' is a link: say which column, as in ' + CalcName(what) + '.name');
    Fail('There is no column called ' + what + ' in ' + TableLabel(Src, here));
  end;
  kind_ := Src.Info(here).Columns[c].Kind;
  { a date with a time is a date too, for working out with }
  if (kind_ = dkText) and ((Pos('timestamp', LowerCase(Src.Info(here).Columns[c].TypeName)) = 1) or
    (Pos('datetime', LowerCase(Src.Info(here).Columns[c].TypeName)) = 1)) then kind_ := dkDate;
  what := Src.Info(here).Columns[c].Name;

  summary := suNone;
  if func = 'sum' then summary := suSum
  else if (func = 'avg') or (func = 'average') then summary := suAverage
  else if func = 'min' then summary := suSmallest
  else if func = 'max' then summary := suLargest;
  if many and (summary = suNone) then
    Fail('Several records can be linked: use sum, avg, min, max or count, as in sum(' + CalcName(names[0]) + '.' +
      CalcName(what) + ')');
  if (summary <> suNone) and not many then Fail(func + '() works over linked records that can be several');
  if (summary in [suSum, suAverage]) and not (kind_ in [dkInteger, dkDecimal]) then Fail(func + '() wants a number');
  if summary in [suSum, suAverage] then kind_ := dkDecimal;
  Result := Node(coColumn, '', kind_, []);
  Result.Ref := PathRef(path, what, summary);
end;

function TParser.Call(const func: string): TCalc;
var
  args: array of TCalc;
  a: TCalc;
  index, count: Integer;
  summary: Boolean;
begin
  { min(payments.amount) sums up linked records; min of several values is least() }
  summary := (func = 'sum') or (func = 'avg') or (func = 'average') or (func = 'count') or (func = 'min') or (func = 'max');
  if summary then
  begin
    Result := Column(func);
    try
      if Is_(',') then
        if func = 'max' then Fail('max() is over linked records; the largest of several values is greatest()')
        else if func = 'min' then Fail('min() is over linked records; the smallest of several values is least()');
      Expect(')');
    except
      Result.Free;
      raise;
    end;
    exit;
  end;
  index := Named_(func);
  args := nil;
  try
    if not Is_(')') then
      repeat
        a := Either();
        Insert(a, args, Length(args));
        if not Is_(',') then break;
        Next;
      until False;
    Expect(')');
    count := Length(args);
    Result := Function_(index, args, count, False);
  except
    for a in args do a.Free;
    raise;
  end;
end;

{ the values checked against what the function takes; they become the node's }
function TParser.Function_(index: Integer; var args: array of TCalc; count: Integer; literal: Boolean): TCalc;
var
  f: TCalcFunc;
  i, kept: Integer;
  k: Char;
  common, gives: TDbKind;
  have: Boolean;
  parts: TStringArray;
  piece, why, other: string;

  procedure Wants(const what: string);
  begin
    Fail(f.Name + '(' + f.Params + '): ' + what);
  end;

begin
  f := Func(index);
  if (count < f.Least) or (count > f.Most) then
    Fail(FuncSignature(f) + ' takes ' + IntToStr(f.Least) + Copy(' to ' + IntToStr(f.Most), 1, 20 * Ord(f.Most > f.Least)) +
      ' value' + Copy('s', 1, Ord((f.Least <> 1) or (f.Most <> 1))));
  why := Src.CalcLacks(f.Name);
  if why <> '' then Fail(why);
  common := dkText;
  have := False;
  parts := nil;
  kept := count;
  for i := 0 to count - 1 do
  begin
    if i < Length(f.Args) then k := f.Args[i + 1] else k := f.Args[Length(f.Args)];
    case k of
      't': if args[i].Kind <> dkText then Wants('a text is wanted, not ' + KindWords(args[i].Kind) + '; text() makes one');
      'n', 'i':
        begin
          if not (args[i].Kind in [dkInteger, dkDecimal]) then
            Wants('a number is wanted, not ' + KindWords(args[i].Kind) + Copy('; number() reads one', 1, 40 * Ord(args[i].Kind = dkText)));
          if (k = 'i') and (args[i].Kind <> dkInteger) and (args[i].Op = coNumber) then Wants('a whole number is wanted');
          if (f.Name = 'round') and (i = 1) and not ((args[i].Op = coNumber) and (StrToIntDef(args[i].Text, 99) <= 10)) then
            Wants('the places are a number from 0 to 10');
        end;
      'd': if not ((args[i].Kind = dkDate) or (args[i].Op = coText)) then
          Wants('a date is wanted, not ' + KindWords(args[i].Kind));
      'b': if args[i].Kind <> dkBool then Wants('the first value is a condition, such as total > 100');
      'p':
        begin
          if not (args[i].Op in [coText, coNumber]) then Wants('the path is typed, in quotes, such as ''address.city''');
          { one text with dots is a path; several values are its parts as they stand }
          if (count = 2) and (args[i].Op = coText) and not literal then parts := PathParts(args[i].Text)
          else Insert(args[i].Text, parts, Length(parts));
          Dec(kept);
        end;
      'c':
        if not have then
        begin
          common := args[i].Kind;
          have := True;
        end
        else if (common in [dkInteger, dkDecimal]) and (args[i].Kind in [dkInteger, dkDecimal]) then
          common := Wider(common, args[i].Kind)
        else if (common = dkDate) and (args[i].Op = coText) then
        else if (common = dkText) and (args[i].Kind = dkDate) and (i > 0) and (args[i - 1].Op = coText) then common := dkDate
        else if args[i].Kind <> common then
        begin
          other := KindWords(args[i].Kind);
          Wants('the values must be of one sort: ' + KindWords(common) + ', not ' + other);
        end;
    end;
  end;
  { a JSON column is a text to the program }
  if (Length(f.Args) > 0) and (f.Args[Length(f.Args)] = 'p') and (count > 0) and (args[0].Kind <> dkText) then
    Wants('the first value is a JSON column, or a text');
  case f.Gives of
    't': gives := dkText;
    'n': gives := dkDecimal;
    'i': gives := dkInteger;
    'd': gives := dkDate;
    'b': gives := dkBool;
    '1': gives := args[0].Kind;
  else
    gives := common;
  end;
  piece := f.Name;
  Result := Node(coFunction, piece, gives, []);
  Result.Parts := parts;
  SetLength(Result.Args, kept);
  for i := 0 to kept - 1 do Result.Args[i] := args[i];
  { the parts of a path are not needed as values any more }
  for i := kept to count - 1 do args[i].Free;
end;

function CompileCalc(src: TDataSource; const table, formula: string; out why: string): TCalc;
var
  p: TParser;
  refs: TColRefs;
begin
  Result := nil;
  why := '';
  if Trim(formula) = '' then
  begin
    why := 'Type a formula';
    exit;
  end;
  if Length(formula) > 1000 then
  begin
    why := 'The formula is too long';
    exit;
  end;
  p := TParser.Create;
  try
    p.Src := src;
    p.Table := table;
    p.S := formula;
    p.P := 1;
    try
      p.Next;
      Result := p.Either();
      if p.Kind <> tkEnd then
      begin
        why := '"' + p.Tok + '" is not expected here';
        FreeAndNil(Result);
        exit;
      end;
      refs := nil;
      CalcColumns(Result, refs);
    except
      on e: ECalc do
      begin
        why := e.Message;
        FreeAndNil(Result);
      end;
    end;
  finally
    p.Free;
  end;
end;

procedure CalcColumns(c: TCalc; var refs: TColRefs);
var
  a: TCalc;
  i: Integer;
begin
  if c.Op = coColumn then
  begin
    c.Index := -1;
    for i := 0 to High(refs) do
      if SameRef(refs[i], c.Ref) then c.Index := i;
    if c.Index < 0 then
    begin
      c.Index := Length(refs);
      Insert(c.Ref, refs, Length(refs));
    end;
  end;
  for a in c.Args do CalcColumns(a, refs);
end;

end.
