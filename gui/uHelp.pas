unit uHelp;
{$mode objfpc}{$H+}
{ Help > How to use mkdata (F1): the tasks in plain words and the keys, on one sheet that can stay open beside the
  window.  Help > About. }

interface

uses
  Classes, SysUtils, Math, Forms, Controls, Graphics, LCLType, uTheme, uPage, uAboutDlg, uVersion, uKeyring;

type
  THelpForm = class(TForm)
  private
    FPage: TPage;
    procedure Keys(Sender: TObject; var Key: Word; Shift: TShiftState);
  public
    constructor CreateHelp(AOwner: TComponent);
    property Page: TPage read FPage;
  end;

procedure ShowAbout(AOwner: TComponent);

implementation

const
  SheetW = 1000;
  SheetH = 620;

type
  TLines = array of string;

const
  Looking: array[0..19] of string = (
    'Click a table on the left to see its rows.',
    'Click a value, then "Only rows with …" below the rows.',
    'Click a column title to sort by it; again for the other',
    '  way round; a third time to take it off.',
    '"+ Columns, related tables" puts a customer''s name beside',
    '  each order, or counts each customer''s orders.',
    'A value with › leads to another record: click the ›.',
    '"Record" shows one record; "Definition" how a table is made.',
    '"Save view" keeps what you see, under a name.',
    'The line marked SQL is what was asked of the database.',
    'A change of mind: "‹ Back" returns to where you were.',
    '"+ New tab", or a right click on a table, opens a second',
    '  table or database beside this one.  Drag a tab to move it.',
    '"Group" gives one line for each value of a column,',
    '  with counts and totals; click a line for its rows.',
    '"Export..." (Ctrl+E) writes every row shown, or the groups,',
    '  to a CSV or TSV file for a spreadsheet.',
    '"+ Calculated" adds a column worked out by a formula, such',
    '  as total - sum(payments.amount) or upper(name).',
    '  F4 there lists and searches all the functions.');
  Databases: array[0..4] of string = (
    '"+ Add a database" for PostgreSQL or MariaDB,',
    '  "Open an SQLite file..." for a file.',
    'A password can be kept in ' + KeyringName + '.',
    'The list of databases is shared with mkcalc.',
    'Nothing you do to the sample shop is kept.');
  Changing: array[0..13] of string = (
    'A database of yours is only looked at, until you click',
    '  "Allow changes…". The sample shop can be changed at once.',
    'Type into a cell, or press F2. A value that points to',
    '  another table is chosen from a list.',
    'A record is saved when you leave its row, or with "Save',
    '  record". Until then it is marked ' + {$IFDEF WINDOWS}'*'{$ELSE}'✎'{$ENDIF} + '; Esc gives it up.',
    '"New record", "Delete record". Deleting asks first and',
    '  says what else points at the record.',
    '"Undo" writes the old values back. A delete that took',
    '  other records with it cannot be undone.',
    'If someone else changed the record meanwhile, you see',
    '  both versions and choose.',
    'A table without a primary key, and a view, cannot be',
    '  changed: the bottom line says why.');
  KeyList: array[0..11, 0..1] of string = (
    ('Enter', 'open what a value points to'),
    ('Alt+Left', 'back'),
    ('F8', 'table or record'),
    ('F5', 'refresh'),
    ('Ctrl+F', 'find in the table'),
    ('F2', 'change the cell'),
    ('Ctrl+0', 'NULL (no value)'),
    ('Ctrl+S', 'save the record now'),
    ('Ctrl+N', 'new record'),
    ('Ctrl+Delete', 'delete records'),
    ('Ctrl+Z, Ctrl+Y', 'undo, redo'),
    ('Esc', 'give up a change, close, or stop waiting'));

constructor THelpForm.CreateHelp(AOwner: TComponent);
var
  y, bottom: Integer;
  i: Integer;

  procedure Heading(x: Integer; const s: string);
  begin
    FPage.X := x;
    FPage.Y := y;
    FPage.Add(ikText, s, 0, [isHeading]);
    Inc(y, S_(28));
  end;

  procedure Text_(x: Integer; const s: string);
  var
    k: Integer;
  begin
    { a line that carries on is set in a little }
    k := 0;
    while (k < Length(s)) and (s[k + 1] = ' ') do Inc(k);
    FPage.X := x + k * S_(6);
    FPage.Y := y;
    FPage.Add(ikText, Copy(s, k + 1, MaxInt), 0);
    Inc(y, S_(22));
  end;

begin
  inherited CreateNew(AOwner);
  Scaled := False;
  Caption := 'How to use mkdata';
  Position := poOwnerFormCenter;
  ClientWidth := S_(SheetW);
  ClientHeight := S_(SheetH);
  Color := Theme.Bg;
  KeyPreview := True;
  OnKeyDown := @Keys;
  FPage := TPage.Create(Self);
  FPage.Parent := Self;
  FPage.Align := alClient;
  FPage.Clear;

  y := S_(20);
  Heading(S_(24), 'LOOKING');
  for i := 0 to High(Looking) do Text_(S_(24), Looking[i]);
  Inc(y, S_(16));
  Heading(S_(24), 'YOUR DATABASES');
  for i := 0 to High(Databases) do Text_(S_(24), Databases[i]);
  bottom := y;

  y := S_(20);
  Heading(S_(520), 'CHANGING');
  for i := 0 to High(Changing) do Text_(S_(520), Changing[i]);
  y := Max(bottom, y) + S_(16);

  Heading(S_(24), 'KEYS');
  bottom := y;
  for i := 0 to High(KeyList) do
  begin
    FPage.X := S_(24 + 496 * (i div 6));
    FPage.Y := bottom + (i mod 6) * S_(22);
    FPage.Add(ikText, KeyList[i, 0], 0, [isMuted]);
    FPage.X := S_(24 + 496 * (i div 6) + 130);
    FPage.Add(ikText, KeyList[i, 1], 0);
  end;
  FPage.Done;
  ClientHeight := Max(S_(SheetH), bottom + 6 * S_(22) + S_(20));
end;

procedure THelpForm.Keys(Sender: TObject; var Key: Word; Shift: TShiftState);
begin
  if (Key = VK_ESCAPE) or (Key = VK_F1) then
  begin
    Key := 0;
    Close;
  end;
end;

procedure ShowAbout(AOwner: TComponent);
begin
  AboutDialog(AOwner, VERSION, 'mkdata', 'https://github.com/mythicalkingdom/mkdata', 'A database browser and editor for ' +
    'PostgreSQL, MariaDB and SQLite. What can be done is on the screen. Drawn with BGRABitmap and BGRAControls on Lazarus.');
end;

end.
