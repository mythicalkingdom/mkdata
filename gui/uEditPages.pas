unit uEditPages;
{$mode objfpc}{$H+}
{ The panes of changing: a value being typed or chosen, the change someone else made, and the questions before deleting
  or allowing changes. }

interface

uses
  Classes, SysUtils, StrUtils, Math, Types, uPage, uTheme, uDataSource, uViews, uState, uScreens, uEdit;

{ field: where a one-line field is wanted; memo: where a taller one is; empty: none }
procedure BuildEditPane(p: TPage; st: TAppState; out field, memo: TRect);
{ the form of a record that does not exist yet }
procedure BuildNewRecord(p: TPage; st: TAppState);

{ the link a column starts, when a value for it is chosen from the other table's records }
function ChoiceLink(st: TAppState; column: Integer; out link: TLink): Boolean;
{ text too long, or of several lines, for a field of one }
function IsLong(const v: TDbValue): Boolean;
{ "101 Birch Ltd" for a record of the chooser }
function ChoiceName(st: TAppState; const table: string; row: Integer): string;
{ the same for a record that is to be deleted }
function ShotName(st: TAppState; shot: TRecordShot): string;

const
  ChoicesShown = 12;

implementation

function IsLong(const v: TDbValue): Boolean;
begin
  Result := (v.State = dsFull) and ((Length(v.Text) > 120) or (Pos(#10, v.Text) > 0));
end;

function ChoiceLink(st: TAppState; column: Integer; out link: TLink): Boolean;
var
  t: TTableInfo;
begin
  t := st.Source.Info(st.View.Table);
  Result := st.LinkAt(ColRef(t.Columns[column].Name), link) and link.ToUnique;
end;

function ChoiceName(st: TAppState; const table: string; row: Integer): string;
var
  t: TTableInfo;
  v: TDbValue;
  i: Integer;
begin
  t := st.Source.Info(table);
  Result := '';
  for i := 0 to High(t.Key) do
  begin
    v := st.Chooser.ValueOf(row, ColRef(t.Columns[t.Key[i]].Name));
    if i > 0 then Result := Result + '/';
    Result := Result + v.Text;
  end;
  if t.NameColumn >= 0 then
  begin
    v := st.Chooser.ValueOf(row, ColRef(t.Columns[t.NameColumn].Name));
    if v.State = dsFull then Result := Result + '  ' + v.Text;
  end;
end;

function ShotName(st: TAppState; shot: TRecordShot): string;
var
  t: TTableInfo;
  i: Integer;
begin
  t := st.Source.Info(shot.Table);
  Result := '';
  for i := 0 to High(t.Key) do
  begin
    if i > 0 then Result := Result + '/';
    Result := Result + shot.Values[t.Key[i]].Text;
  end;
  if (t.NameColumn >= 0) and (shot.Values[t.NameColumn].State = dsFull) then
    Result := Result + ' ' + shot.Values[t.NameColumn].Text;
end;

procedure FieldPane(p: TPage; st: TAppState; var field, memo: TRect);
var
  t: TTableInfo;
  c: TDbColumn;
  l: TLink;
  i, k, n, at: Integer;
  now: TDbValue;
  isNew: Boolean;
  s: string;
begin
  t := st.Source.Info(st.View.Table);
  c := t.Columns[st.PaneColumn];
  isNew := (st.Edit <> nil) and st.Edit.IsNew;
  if st.Edit <> nil then now := st.Edit.Value(st.PaneColumn)
  else now := st.Rows.ValueOf(st.Row, ColRef(c.Name));
  p.Add(ikText, c.Name, 0, [isHeading]);
  p.Gap(12);
  p.Add(ikText, c.TypeName, 0, [isMuted, isSmall]);
  p.NewLine(28);
  if ChoiceLink(st, st.PaneColumn, l) then
  begin
    p.Add(ikText, 'find in ' + TableLabel(st.Source, l.ToTable), 0, [isMuted]);
    p.X := S_(180);
    field := Bounds(p.X, p.Y - S_(2), S_(240), S_(26));
    p.NewLine(32);
    if st.Chooser <> nil then
    begin
      n := st.Chooser.Count;
      if st.Chooser.Loading then p.Add(ikText, 'Loading…', 0, [isMuted])
      else if n = 0 then p.Add(ikText, 'nothing found', 0, [isMuted]);
      for i := 0 to Min(n, ChoicesShown) - 1 do
      begin
        if st.Chooser.Value(i, 0).State = dsPending then
        begin
          p.Add(ikText, '…', 0);
          break;
        end;
        s := Cut(ChoiceName(st, l.ToTable, i), 40);
        if p.X + p.WidthOf(ikButton, s) > p.Width - S_(12) then p.NewLine(28);
        k := p.Add(ikButton, s, cmChoose);
        p.Arg(k, i);
        p.Gap(6);
      end;
      if n > ChoicesShown then
      begin
        p.NewLine(28);
        p.Add(ikText, 'and ' + IntToStr(n - ChoicesShown) + ' more: type to find one', 0, [isMuted, isSmall]);
      end;
      p.NewLine(30);
    end;
  end
  else if IsLong(now) or st.ManyLines then
  begin
    memo := Bounds(S_(12), p.Y, Max(S_(200), p.Width - S_(24)), S_(110));
    p.Y := memo.Bottom + S_(6);
    p.X := p.Left_;
  end
  else
  begin
    field := Bounds(S_(12), p.Y - S_(2), S_(360), S_(26));
    if c.Kind = dkBool then
    begin
      p.X := field.Right + S_(10);
      p.Add(ikText, 'yes or no', 0, [isMuted, isSmall]);
    end
    else if c.Kind = dkDate then
    begin
      p.X := field.Right + S_(10);
      p.Add(ikText, 'as 2026-12-31', 0, [isMuted, isSmall]);
    end
    else if c.Kind = dkText then
    begin
      p.X := field.Right + S_(10);
      p.Add(ikButton, 'Several lines…', cmSeveralLines, [isSmall]);
    end;
    p.NewLine(34);
  end;
  p.X := p.Left_;
  if not ChoiceLink(st, st.PaneColumn, l) then
  begin
    p.Add(ikButton, 'OK', cmFieldOk, [isOn]);
    p.Gap;
  end;
  k := p.Add(ikButton, 'NULL (no value)', cmFieldNull);
  if c.NotNull then p.Refuse(k, 'NULL: ' + c.Name + ' cannot be left empty');
  p.Gap;
  if isNew and st.Edit.Changed(st.PaneColumn, now) then
  begin
    p.Add(ikButton, 'Leave to the database', cmFieldDefault);
    p.Gap;
  end;
  p.Add(ikButton, 'Cancel', cmPaneClose);
  p.NewLine(30);
  if st.Why <> '' then p.Add(ikText, st.Why, 0, [isAccent]);
  at := 0;
end;

procedure ConflictPane(p: TPage; st: TAppState);
var
  t: TTableInfo;
  i, x1, x2, x3, w: Integer;
  was, theirs, mine: TDbValue;
  wrote: Boolean;

  function Show_(i: Integer; const v: TDbValue): string;
  begin
    Result := Cut(ShowValue(t.Columns[i].Kind, v), Max(10, w div S_(9)));
  end;

begin
  t := st.Source.Info(st.Edit.Table);
  if st.Theirs = nil then
  begin
    p.Add(ikText, 'This record is not there any more: someone has deleted it.', 0, [isAccent]);
    p.NewLine(30);
    p.Add(ikButton, 'Add it again as new', cmAddAgain);
    p.Gap;
    p.Add(ikButton, 'Give up my changes', cmTakeTheirs);
    p.Done;
    exit;
  end;
  p.Add(ikText, 'Someone else has changed this record since you saw it.', 0, [isAccent]);
  p.NewLine(28);
  x1 := S_(160);
  w := Max(S_(100), (p.Width - x1 - S_(20)) div 3);
  x2 := x1 + w;
  x3 := x2 + w;
  p.X := x1;
  p.Add(ikText, 'as it was', 0, [isMuted, isSmall]);
  p.X := x2;
  p.Add(ikText, 'theirs', 0, [isMuted, isSmall]);
  p.X := x3;
  p.Add(ikText, 'yours', 0, [isMuted, isSmall]);
  p.NewLine(22);
  for i := 0 to High(t.Columns) do
  begin
    was := st.Edit.Shot.Values[i];
    theirs := st.Theirs.Values[i];
    wrote := st.Edit.Changed(i, mine);
    if not wrote and SameDbValue(was, theirs) then continue;
    p.X := p.Left_;
    p.Add(ikText, t.Columns[i].Name, 0);
    p.X := x1;
    p.Add(ikText, Show_(i, was), 0, [isMuted]);
    p.X := x2;
    p.Add(ikText, Show_(i, theirs), 0);
    p.X := x3;
    if wrote then p.Add(ikText, Show_(i, mine), 0) else p.Add(ikText, '(unchanged)', 0, [isMuted, isSmall]);
    p.NewLine(22);
  end;
  p.Gap(4);
  p.X := p.Left_;
  p.Add(ikButton, 'Take theirs', cmTakeTheirs);
  p.Gap;
  p.Add(ikButton, 'Save mine anyway', cmSaveMine);
  p.Gap;
  p.Add(ikButton, 'Back to editing', cmBackEdit);
end;

{ what becomes of the records that point at these, in a sentence }
function Consequence(st: TAppState; const all: TReferrers; const r: TReferrer; n: Integer): string;
var
  other: TReferrer;
  l: TLink;
  links, i: Integer;
  what, it: string;
  one, deeper: Boolean;
begin
  links := 0;
  for other in all do
    if other.Table = r.Table then Inc(links);
  what := TableLabel(st.Source, r.Table);
  { two ways from one table: say which }
  if links > 1 then what := what + ' (by ' + r.Columns + ')';
  if r.Count < 0 then
  begin
    if r.Fate = rfDeleted then exit('Records of ' + what + ' that point here will be deleted too; they could not be counted.');
    exit('Records of ' + what + ' may point here; they could not be counted.');
  end;
  one := r.Count = 1;
  if one then i := 1 else i := 2;
  if n = 1 then it := 'it' else it := 'them';
  if one then Result := '1 record of ' + what else Result := FormatFloat('#,##0', r.Count) + ' records of ' + what;
  case r.Fate of
    rfDeleted:
      begin
        Result := Result + ' will be deleted too';
        deeper := False;
        for l in st.Source.Links do
          if (l.ToTable = r.Table) and (l.Fate = rfDeleted) then deeper := True;
        if deeper then Result := Result + ', and what depends on ' + IfThen(one, 'it', 'those');
      end;
    rfEmptied: Result := Result + ' will have ' + r.Columns + ' emptied';
    rfRefused: Result := Result + IfThen(one, ' points', ' point') + ' here: the database will not delete ' + it + ' while ' +
      IfThen(one, 'it does', 'they do');
  else
    Result := Result + IfThen(one, ' points', ' point') + ' here by ' + r.Columns + ' and will be left pointing at nothing';
  end;
  Result := Result + '.';
end;

procedure DeletePane(p: TPage; st: TAppState);
var
  i, n, k: Integer;
  names: string;
  all: TReferrers;
  r: TReferrer;
  table: string;
  pending, any, gone: Boolean;
begin
  n := Length(st.Doomed);
  if n = 0 then exit;
  table := st.Doomed[0].Table;
  names := '';
  for i := 0 to Min(n, 5) - 1 do
  begin
    if i > 0 then names := names + ', ';
    names := names + Cut(ShotName(st, st.Doomed[i]), 30);
  end;
  if n > 5 then names := names + ', …';
  if n = 1 then p.Add(ikText, 'Delete this record of ' + TableLabel(st.Source, table) + '?', 0, [isHeading])
  else p.Add(ikText, 'Delete ' + IntToStr(n) + ' records of ' + TableLabel(st.Source, table) + '?', 0, [isHeading]);
  p.NewLine(28);
  p.Add(ikText, names, 0);
  p.NewLine(24);
  all := st.Source.Referrers(st.Doomed, pending);
  any := False;
  gone := False;
  if pending then
  begin
    p.Add(ikText, 'Counting the records that point here…', 0, [isMuted]);
    p.NewLine(24);
  end
  else
  begin
    for r in all do
    begin
      if r.Count = 0 then continue;
      any := True;
      gone := gone or (r.Fate in [rfDeleted, rfEmptied]);
      p.X := p.Left_;
      p.Add(ikText, Consequence(st, all, r, n), 0, [isAccent]);
      p.NewLine(22);
    end;
    if gone then
    begin
      p.X := p.Left_;
      p.Add(ikText, 'That cannot be undone.', 0, [isAccent]);
      p.NewLine(22);
    end;
    if not any and (Length(all) > 0) then
    begin
      p.Add(ikText, 'No other records point here.', 0, [isMuted]);
      p.NewLine(24);
    end;
  end;
  p.Gap(4);
  p.X := p.Left_;
  if n = 1 then k := p.Add(ikButton, 'Delete it', cmDelYes) else k := p.Add(ikButton, 'Delete them', cmDelYes);
  { not before it is known what goes with it }
  if pending then p.Refuse(k, 'Delete: still counting');
  p.Gap(16);
  p.Add(ikButton, 'Keep', cmPaneClose, [isOn]);
end;

procedure AllowPane(p: TPage; st: TAppState);
begin
  p.Add(ikText, 'Allow changes to ' + st.Source.Title + '?', 0, [isHeading]);
  p.NewLine(28);
  p.Add(ikText, 'Records can then be edited, added and deleted. A change is saved when you leave its row.', 0);
  p.NewLine(22);
  p.Add(ikText, 'The choice is remembered for this database, here only.', 0, [isMuted]);
  p.NewLine(30);
  p.Add(ikButton, 'Allow changes', cmAllowYes);
  p.Gap(16);
  p.Add(ikButton, 'Look only', cmPaneClose, [isOn]);
end;

procedure BuildEditPane(p: TPage; st: TAppState; out field, memo: TRect);
begin
  field := Rect(0, 0, 0, 0);
  memo := Rect(0, 0, 0, 0);
  p.Clear;
  case st.Pane of
    pnField: FieldPane(p, st, field, memo);
    pnConflict: if st.Edit <> nil then ConflictPane(p, st);
    pnDelete: DeletePane(p, st);
    pnAllow: AllowPane(p, st);
  end;
  p.Done;
end;

procedure BuildNewRecord(p: TPage; st: TAppState);
var
  t: TTableInfo;
  c: TDbColumn;
  i, k, valueX: Integer;
  v: TDbValue;
  s: string;
begin
  p.Clear;
  t := st.Source.Info(st.Edit.Table);
  valueX := S_(150);
  p.Y := S_(8);
  p.Add(ikText, 'NEW RECORD', 0, [isHeading, isSmall]);
  p.Gap(16);
  p.Add(ikText, 'click a value to set it', 0, [isMuted, isSmall]);
  p.NewLine(28);
  if st.Why <> '' then
  begin
    p.Add(ikText, st.Why, 0, [isAccent]);
    if (st.Detail <> '') and (st.Why <> st.Detail) then
    begin
      p.Gap(12);
      p.Add(ikButton, 'Details', cmDetails, [isSmall]);
    end;
    p.NewLine(24);
  end;
  for i := 0 to High(t.Columns) do
  begin
    c := t.Columns[i];
    p.X := p.Left_;
    p.Add(ikText, c.Name, 0, [isMuted]);
    p.X := valueX;
    if st.Source.WhyColumnNotWritable(st.Edit.Table, i) <> '' then p.Add(ikText, 'automatic', 0, [isMuted])
    else
    begin
      if not st.Edit.Changed(i, v) then
      begin
        if c.AutoNumber then s := 'automatic'
        else if c.DefaultText <> '' then s := 'default: ' + Cut(c.DefaultText, 24)
        else if c.NotNull then s := 'needs a value'
        else s := 'empty';
        k := p.Add(ikButton, s, cmEditField, [isMuted]);
      end
      else
      begin
        if v.State = dsNull then s := 'NULL' else s := ShowValue(c.Kind, v);
        if s = '' then s := '(empty text)';
        k := p.Add(ikButton, Cut(s, 40), cmEditField);
      end;
      p.Arg(k, i);
    end;
    p.NewLine(28);
  end;
  p.Done;
end;

end.
