unit uPage;
{$mode objfpc}{$H+}
{ One drawn surface of words that can be clicked: lines of text, buttons, ticks, list rows and removable items, in the look
  of mkgui.  Everything outside the grid is one of these, so that the self test can find each thing by its words, see
  whether it is in view, and click it as a user would. }

interface

uses
  Classes, SysUtils, Graphics, Controls, Math, Types, BGRABitmap, BGRABitmapTypes, BGRAVirtualScreen, uTheme, uDataSource;

type
  TItemKind = (ikText, ikButton, ikChip, ikCheck, ikRow, ikLink);
  TItemStyle = set of (isMuted, isSmall, isHeading, isAccent, isMono, isOn, isBox, isOpen, isShut, isActive, isAlert, isCaution);   { isOpen, isShut: a heading that folds; isActive: a button whose setting
    is in use; isAlert: a warning that must not be missed; isCaution: a button that says something is held back }

  TPageItem = record
    Kind: TItemKind;
    Text: string;
    R: TRect;                   { in the page's content; scrolling moves what is drawn, not this }
    Cmd, N: Integer;            { what a click asks for; 0 nothing }
    Cmd2: Integer;              { a removable item: a click on its words, not on the × }
    S, S2: string;
    Ref: TColRef;
    WhyNot: string;             { not possible now: grey, and a click says why }
    Style: TItemStyle;
    DragCmd: Integer;           { it can be dragged among its like (N is its place); what a drop asks for; 0 not }
    DropAt: Integer;            { in what a drop asks for: the new place }
  end;

  TPage = class;
  TItemEvent = procedure(Page: TPage; const Item: TPageItem) of object;

  TPage = class(TBGRAVirtualScreen)
  private
    FItems: array of TPageItem;
    FCount, FScroll, FHover, FContent: Integer;
    FOnItem, FOnContext, FOnHover: TItemEvent;
    FMouse: TPoint;                     { where the mouse is, for the thing being dragged }
    procedure Hovered;
    function Stacked: Boolean;          { the draggable ones stand one under another }
    procedure DoRedraw(Sender: TObject; B: TBGRABitmap);
    procedure DrawDrag(B: TBGRABitmap);
    function ItemAt(X, Y: Integer): Integer;
    function FontSize(const style: TItemStyle): Integer;
    function GetItem(i: Integer): TPageItem;
  private
    FPress, FSlot: Integer;             { the draggable item held down (-1 none); where it would land }
    FPressText: string;
    FPressAt: TPoint;
    FDragging: Boolean;
    function SlotAt(X, Y: Integer): Integer;
    function Held: Boolean;
  protected
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseLeave; override;
    function DoMouseWheel(Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint): Boolean; override;
  public
    OnPanel: Boolean;                    { the darker ground of mkgui's bars }
    Framed: Boolean;                     { dropped down over other things: a line around it }
    Arrow: Boolean;                      { nothing but a small arrow pointing down: where a dragged heading would go }
    X, Y: Integer;                       { where the next item goes }
    Left_: Integer;                      { where a new line starts }
    constructor Create(AOwner: TComponent); override;
    procedure Clear;
    function Measure(const s: string; const style: TItemStyle = []): Integer;
    function WidthOf(kind: TItemKind; const s: string; const style: TItemStyle = []): Integer;
    { adds at (X, Y) and moves X past it; the result is the item's number }
    function Add(kind: TItemKind; const s: string; cmd: Integer = 0; style: TItemStyle = []): Integer;
    procedure Arg(i, n: Integer; const s: string = ''; const s2: string = '');
    procedure ArgRef(i: Integer; const ref: TColRef);
    procedure Words(i, cmd2: Integer);
    procedure ClickWords(i: Integer);             { left of the × of a removable item }
    procedure Refuse(i: Integer; const why: string);
    procedure Mark(i: Integer);                  { shown as chosen }
    { call straight after Add: the item gets a grip and can be dragged among the others that have one }
    procedure Draggable(i, cmd: Integer);
    function GripWidth: Integer;
    { through the mouse: from its middle to the middle of item onto, left or right of that middle }
    procedure DragItem(i, onto: Integer; after: Boolean);
    procedure NewLine(h: Integer = 24);          { 96 dpi pixels }
    procedure Gap(w: Integer = 8);
    procedure Done;                              { draw what was added }
    property Count: Integer read FCount;
    property Items[i: Integer]: TPageItem read GetItem;
    property ContentHeight: Integer read FContent;
    property Scroll: Integer read FScroll;
    property OnItem: TItemEvent read FOnItem write FOnItem;
    property OnContext: TItemEvent read FOnContext write FOnContext;   { a right click on an item }
    property OnHover: TItemEvent read FOnHover write FOnHover;         { the mouse has come onto an item, or left (Cmd 0) }
    { the first item with this text, from number from; -1 none }
    function Find(const s: string; from: Integer = 0): Integer;
    function InView(i: Integer): Boolean;       { the whole of it is inside the control }
    procedure ScrollTo(i: Integer);
    procedure ClickItem(i: Integer);             { through the mouse, at its middle }
    procedure RightClick(i: Integer);
    function AllText: string;
  end;

implementation

var
  Scratch: TBGRABitmap;

constructor TPage.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FHover := -1;
  FPress := -1;
  OnRedraw := @DoRedraw;
end;

procedure TPage.Clear;
begin
  FCount := 0;
  FHover := -1;
  FContent := 0;
  Left_ := S_(12);
  X := Left_;
  Y := S_(4);
end;

function TPage.FontSize(const style: TItemStyle): Integer;
begin
  if isSmall in style then Result := S_(13) else Result := S_(15);
end;

function TPage.GetItem(i: Integer): TPageItem;
begin
  Result := FItems[i];
end;

function TPage.Measure(const s: string; const style: TItemStyle): Integer;
begin
  if isMono in style then Scratch.FontName := 'DejaVu Sans Mono' else Scratch.FontName := Theme.SansName;
  Scratch.FontQuality := fqFineAntialiasing;
  Scratch.FontHeight := FontSize(style);
  if isAlert in style then Scratch.FontStyle := [fsBold] else Scratch.FontStyle := [];
  Result := Scratch.TextSize(s).cx;
end;

function TPage.WidthOf(kind: TItemKind; const s: string; const style: TItemStyle): Integer;
begin
  Result := Measure(s, style);
  case kind of
    ikButton: Inc(Result, S_(20));
    ikChip: Inc(Result, S_(32));           { room for the × }
    ikCheck: Inc(Result, S_(24));
  else
    if isBox in style then Inc(Result, S_(20));
  end;
end;

function TPage.Add(kind: TItemKind; const s: string; cmd: Integer; style: TItemStyle): Integer;
var
  it: TPageItem;
  w, h: Integer;
begin
  it := Default(TPageItem);
  it.Kind := kind;
  it.Text := s;
  it.Cmd := cmd;
  it.Style := style;
  if isSmall in style then h := S_(18) else h := S_(22);
  w := WidthOf(kind, s, style);
  if kind = ikRow then w := Max(w, Width - X - S_(6));
  it.R := Bounds(X, Y, w, h);
  if isSmall in style then OffsetRect(it.R, 0, S_(2));    { level with the larger words beside it }
  Inc(X, w);
  if FCount = Length(FItems) then SetLength(FItems, FCount * 2 + 32);
  FItems[FCount] := it;
  Result := FCount;
  Inc(FCount);
  FContent := Max(FContent, it.R.Bottom + S_(4));
end;

procedure TPage.Arg(i, n: Integer; const s: string; const s2: string);
begin
  FItems[i].N := n;
  FItems[i].S := s;
  FItems[i].S2 := s2;
end;

procedure TPage.ArgRef(i: Integer; const ref: TColRef);
begin
  FItems[i].Ref := ref;
end;

procedure TPage.Words(i, cmd2: Integer);
begin
  FItems[i].Cmd2 := cmd2;
end;

procedure TPage.ClickWords(i: Integer);
begin
  MouseUp(mbLeft, [], FItems[i].R.Left + S_(12), (FItems[i].R.Top + FItems[i].R.Bottom) div 2 - FScroll);
end;

procedure TPage.Refuse(i: Integer; const why: string);
begin
  FItems[i].WhyNot := why;
end;

procedure TPage.Mark(i: Integer);
begin
  Include(FItems[i].Style, isOn);
end;

function TPage.GripWidth: Integer;
begin
  Result := S_(10);
end;

procedure TPage.Draggable(i, cmd: Integer);
begin
  FItems[i].DragCmd := cmd;
  Inc(FItems[i].R.Right, GripWidth);
  Inc(X, GripWidth);
end;

{ the page may have been built anew while the button was down }
function TPage.Held: Boolean;
begin
  Result := (FPress >= 0) and (FPress < FCount) and (FItems[FPress].DragCmd <> 0) and (FItems[FPress].Text = FPressText);
end;

{ how many of the draggable ones come before the pointer, reading line by line }
function TPage.SlotAt(X, Y: Integer): Integer;
var
  i: Integer;
  r: TRect;
begin
  Result := 0;
  for i := 0 to FCount - 1 do
    if FItems[i].DragCmd <> 0 then
    begin
      r := FItems[i].R;
      OffsetRect(r, 0, -FScroll);
      if Stacked then
      begin
        if Y > (r.Top + r.Bottom) div 2 then Inc(Result);
      end
      else if (Y >= r.Bottom) or ((Y >= r.Top) and (X > (r.Left + r.Right) div 2)) then Inc(Result);
    end;
end;

procedure TPage.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  i: Integer;
begin
  inherited MouseDown(Button, Shift, X, Y);
  FPress := -1;
  FDragging := False;
  if Button <> mbLeft then exit;
  i := ItemAt(X, Y);
  if (i < 0) or (FItems[i].DragCmd = 0) then exit;
  FPress := i;
  FPressText := FItems[i].Text;
  FPressAt := Point(X, Y);
end;

procedure TPage.DragItem(i, onto: Integer; after: Boolean);
var
  from, to_: TPoint;
  r: TRect;
begin
  r := FItems[i].R;
  from := Point((r.Left + r.Right) div 2, (r.Top + r.Bottom) div 2 - FScroll);
  r := FItems[onto].R;
  to_ := Point((r.Left + r.Right) div 2 - S_(6), (r.Top + r.Bottom) div 2 - FScroll);
  if Stacked then
  begin
    Dec(to_.Y, S_(4));
    if after then Inc(to_.Y, S_(8));
  end
  else if after then Inc(to_.X, S_(12));
  MouseDown(mbLeft, [ssLeft], from.X, from.Y);
  MouseMove([ssLeft], to_.X, to_.Y);
  MouseUp(mbLeft, [], to_.X, to_.Y);
end;

procedure TPage.NewLine(h: Integer);
begin
  X := Left_;
  Inc(Y, S_(h));
end;

procedure TPage.Gap(w: Integer);
begin
  Inc(X, S_(w));
end;

procedure TPage.Done;
begin
  FScroll := EnsureRange(FScroll, 0, Max(0, FContent - Height));
  DiscardBitmap;
end;

{ the thing in hand, going with the mouse, and a small arrow into the gap it would go to }
procedure TPage.DrawDrag(B: TBGRABitmap);
var
  i, n, px, py, w, h, last: Integer;
  r, prev: TRect;
  down: Boolean;
  it: TPageItem;
begin
  down := Stacked;
  n := 0;
  last := -1;
  px := 0;
  py := 0;
  prev := Rect(0, 0, 0, 0);
  for i := 0 to FCount - 1 do
    if FItems[i].DragCmd <> 0 then
    begin
      r := FItems[i].R;
      OffsetRect(r, 0, -FScroll);
      if n = FSlot then
      begin
        if down then
        begin
          if last < 0 then py := r.Top - S_(1) else py := (prev.Bottom + r.Top) div 2;
          px := r.Left;
        end
        else
        begin
          px := r.Left - S_(3);
          py := r.Top;
        end;
        last := -2;
        break;
      end;
      Inc(n);
      prev := r;
      last := i;
    end;
  if last <> -2 then
    if down then
    begin
      px := prev.Left;
      py := prev.Bottom + S_(1);
    end
    else
    begin
      px := prev.Right + S_(3);
      py := prev.Top;
    end;
  if down then
    B.FillPolyAntialias([PointF(px - S_(9), py - S_(5)), PointF(px - S_(1), py), PointF(px - S_(9), py + S_(5))], Pix(Theme.Accent))
  else
    B.FillPolyAntialias([PointF(px - S_(5), py - S_(7)), PointF(px + S_(5), py - S_(7)), PointF(px, py + S_(1))], Pix(Theme.Accent));
  it := FItems[FPress];
  w := it.R.Width;
  h := it.R.Height;
  px := FMouse.X - w div 3;
  py := FMouse.Y - h div 2;
  B.FillRoundRectAntialias(px + S_(3), py + S_(4), px + w + S_(3), py + h + S_(4), S_(10), S_(10), PixA(Theme.Shadow, 90));
  B.FillRoundRectAntialias(px, py, px + w, py + h, S_(10), S_(10), Pix(Theme.AccentSoft));
  B.RoundRectAntialias(px + 0.5, py + 0.5, px + w - 0.5, py + h - 0.5, S_(10), S_(10), Pix(Theme.Accent), 1);
  B.FontName := Theme.SansName;
  B.FontHeight := FontSize(it.Style);
  B.TextOut(px + S_(9) + GripWidth, py + (h - B.TextSize('Ag').cy) div 2, it.Text, Pix(Theme.Text));
end;

function TPage.Stacked: Boolean;
var
  i, line: Integer;
begin
  line := MaxInt;
  Result := True;
  for i := 0 to FCount - 1 do
    if FItems[i].DragCmd <> 0 then
    begin
      if FItems[i].R.Top = line then exit(False);
      line := FItems[i].R.Top;
    end;
end;

procedure TPage.Hovered;
var
  none: TPageItem;
begin
  if not Assigned(FOnHover) then exit;
  if (FHover >= 0) and (FHover < FCount) then FOnHover(Self, FItems[FHover])
  else
  begin
    none := Default(TPageItem);
    FOnHover(Self, none);
  end;
end;

procedure TPage.DoRedraw(Sender: TObject; B: TBGRABitmap);
var
  i, ty, cx, cy, bar: Integer;
  it: TPageItem;
  r: TRect;
  col: TColor;
begin
  if OnPanel then B.Fill(Pix(Theme.Panel)) else B.Fill(Pix(Theme.Bg));
  B.FontQuality := fqFineAntialiasing;
  B.FontStyle := [];
  if Arrow then
  begin
    B.FillPolyAntialias([PointF(0, 0), PointF(Width, 0), PointF(Width / 2, Height)], Pix(Theme.Accent));
    exit;
  end;
  for i := 0 to FCount - 1 do
  begin
    it := FItems[i];
    r := it.R;
    OffsetRect(r, 0, -FScroll);
    if (r.Bottom < 0) or (r.Top > Height) then continue;
    if (it.Kind = ikRow) and (isOn in it.Style) then B.FillRoundRectAntialias(r.Left, r.Top, r.Right, r.Bottom, S_(6), S_(6), Pix(Theme.AccentSoft))
    else if it.Kind in [ikButton, ikChip] then
    begin
      if isOn in it.Style then col := Theme.AccentSoft
      else if i = FHover then col := Theme.Hover
      else if OnPanel then col := Theme.Bg
      else col := Theme.Panel;
      if isActive in it.Style then col := Theme.Accent;
      if isCaution in it.Style then
        if Dark then col := RGBToColor($6B, $4A, $0A) else col := RGBToColor($FF, $D9, $7A);
      B.FillRoundRectAntialias(r.Left, r.Top, r.Right, r.Bottom, S_(10), S_(10), Pix(col));
    end
    else if (i = FHover) and (it.Cmd <> 0) then B.FillRoundRectAntialias(r.Left, r.Top, r.Right, r.Bottom, S_(6), S_(6), Pix(Theme.Hover));
    if isBox in it.Style then B.RectangleAntialias(r.Left + 0.5, r.Top + 0.5, r.Right - 0.5, r.Bottom - 0.5, Pix(Theme.Line), 1);
    if isMono in it.Style then B.FontName := 'DejaVu Sans Mono' else B.FontName := Theme.SansName;
    B.FontHeight := FontSize(it.Style);
    if isAlert in it.Style then
    begin
      { a band right across, in warning colours }
      if Dark then col := RGBToColor($5A, $22, $24) else col := RGBToColor($FD, $DF, $DA);
      B.FillRect(0, r.Top - S_(3), Width, r.Bottom + S_(3), Pix(col), dmSet);
      if Dark then col := RGBToColor($FF, $8A, $80) else col := RGBToColor($B4, $14, $14);
      B.FillRect(0, r.Top - S_(3), S_(5), r.Bottom + S_(3), Pix(col), dmSet);
      B.FontStyle := [fsBold];
    end
    else B.FontStyle := [];
    if isHeading in it.Style then col := Theme.Accent
    else if (it.WhyNot <> '') or (isMuted in it.Style) then col := Theme.Muted
    else if (isAccent in it.Style) or (it.Kind = ikLink) then col := Theme.Accent
    else col := Theme.Text;
    if isActive in it.Style then col := Theme.Bg;
    if isCaution in it.Style then
      if Dark then col := RGBToColor($FF, $E2, $A0) else col := RGBToColor($5C, $3D, $00);
    if isAlert in it.Style then
      if Dark then col := RGBToColor($FF, $B4, $AB) else col := RGBToColor($9B, $10, $10);
    { what is being dragged has left its place: only a shadow of it stays }
    if FDragging and Held and (i = FPress) then col := Theme.Line;
    ty := r.Top + (r.Height - B.TextSize('Ag').cy) div 2;
    cx := r.Left;
    if (it.Kind in [ikButton, ikRow]) or (isBox in it.Style) then Inc(cx, S_(10));
    if it.Kind = ikChip then Inc(cx, S_(9));
    if [isOpen, isShut] * it.Style <> [] then
    begin
      { pointing down: what is under it shows; to the right: it is shut }
      cy := r.Top + r.Height div 2;
      if isOpen in it.Style then B.FillPolyAntialias([PointF(cx, cy - S_(2)), PointF(cx + S_(8), cy - S_(2)), PointF(cx + S_(4), cy + S_(3))], Pix(col))
      else B.FillPolyAntialias([PointF(cx + S_(1), cy - S_(4)), PointF(cx + S_(6), cy), PointF(cx + S_(1), cy + S_(4))], Pix(col));
      Inc(cx, S_(13));
    end;
    if it.DragCmd <> 0 then
    begin
      for cy := -1 to 1 do
      begin
        B.FillEllipseAntialias(cx + S_(1), r.Top + r.Height / 2 + cy * S_(4), S_(1), S_(1), Pix(Theme.Muted));
        B.FillEllipseAntialias(cx + S_(5), r.Top + r.Height / 2 + cy * S_(4), S_(1), S_(1), Pix(Theme.Muted));
      end;
      Inc(cx, GripWidth);
    end;
    if it.Kind = ikCheck then
    begin
      cy := r.Top + (r.Height - S_(14)) div 2;
      if isOn in it.Style then
      begin
        B.FillRoundRectAntialias(cx, cy, cx + S_(14), cy + S_(14), S_(4), S_(4), Pix(Theme.Accent));
        B.DrawPolyLineAntialias([PointF(cx + S_(3), cy + S_(7)), PointF(cx + S_(6), cy + S_(10)), PointF(cx + S_(11), cy + S_(4))], Pix(Theme.Bg), S_(2));
      end
      else
        B.RoundRectAntialias(cx + 0.5, cy + 0.5, cx + S_(14) - 0.5, cy + S_(14) - 0.5, S_(4), S_(4), Pix(Theme.Muted), 1);
      Inc(cx, S_(20));
    end;
    B.TextOut(cx, ty, it.Text, Pix(col));
    if it.Kind = ikChip then B.TextOut(r.Right - S_(17), ty, '×', Pix(Theme.Muted));
  end;
  B.FontStyle := [];
  if FDragging and Held then DrawDrag(B);
  if FContent > Height then
  begin
    bar := Max(S_(24), Height * Height div FContent);
    cy := (Height - bar) * FScroll div (FContent - Height);
    B.FillRoundRectAntialias(Width - S_(5), cy, Width - S_(1), cy + bar, S_(2), S_(2), PixA(Theme.Muted, 120));
  end;
  if Framed then B.Rectangle(0, 0, Width, Height, Pix(Theme.Line), dmSet);
end;

function TPage.ItemAt(X, Y: Integer): Integer;
var
  i: Integer;
begin
  for i := FCount - 1 downto 0 do
    if PtInRect(FItems[i].R, Point(X, Y + FScroll)) then exit(i);
  Result := -1;
end;

procedure TPage.MouseMove(Shift: TShiftState; X, Y: Integer);
var
  i: Integer;
begin
  inherited MouseMove(Shift, X, Y);
  if (ssLeft in Shift) and Held then
  begin
    if not FDragging and (Abs(X - FPressAt.X) + Abs(Y - FPressAt.Y) > S_(5)) then FDragging := True;
    if FDragging then
    begin
      Cursor := crDrag;
      FSlot := SlotAt(X, Y);
      FMouse := Point(X, Y);
      DiscardBitmap;
      exit;
    end;
  end;
  i := ItemAt(X, Y);
  if (i >= 0) and (FItems[i].Cmd = 0) and (FItems[i].WhyNot = '') then i := -1;
  if i >= 0 then Cursor := crHandPoint else Cursor := crDefault;
  if i <> FHover then
  begin
    FHover := i;
    DiscardBitmap;
    Hovered;
  end;
end;

procedure TPage.MouseLeave;
begin
  inherited MouseLeave;
  if FHover >= 0 then
  begin
    FHover := -1;
    DiscardBitmap;
  end;
  Hovered;
end;

procedure TPage.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  i, slot: Integer;
  it: TPageItem;
  was: Boolean;
begin
  inherited MouseUp(Button, Shift, X, Y);
  if (Button = mbRight) and Assigned(FOnContext) then
  begin
    i := ItemAt(X, Y);
    if i >= 0 then
    begin
      it := FItems[i];
      FOnContext(Self, it);
    end;
  end;
  if Button <> mbLeft then exit;
  was := FDragging;
  FDragging := False;
  if was then
  begin
    DiscardBitmap;
    { let go outside the page: nothing moves }
    if Held and (X >= 0) and (Y >= 0) and (X < Width) and (Y < Height) then
    begin
      it := FItems[FPress];
      slot := SlotAt(X, Y);
      if slot > it.N then Dec(slot);
      it.Cmd := it.DragCmd;
      it.DropAt := slot;
      FPress := -1;
      if (slot <> it.N) and Assigned(FOnItem) then FOnItem(Self, it);
    end;
    FPress := -1;
    exit;                                      { a drag is never a click }
  end;
  FPress := -1;
  i := ItemAt(X, Y);
  if (i < 0) or ((FItems[i].Cmd = 0) and (FItems[i].WhyNot = '')) then exit;
  it := FItems[i];               { a copy: the handler builds the page anew }
  if (it.Kind = ikChip) and (it.Cmd2 <> 0) and (X < it.R.Right - S_(24)) then it.Cmd := it.Cmd2;
  if Assigned(FOnItem) then FOnItem(Self, it);
end;

function TPage.DoMouseWheel(Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint): Boolean;
begin
  FScroll := EnsureRange(FScroll - WheelDelta div 3, 0, Max(0, FContent - Height));
  DiscardBitmap;
  Result := True;
end;

function TPage.Find(const s: string; from: Integer): Integer;
var
  i: Integer;
begin
  for i := from to FCount - 1 do
    if FItems[i].Text = s then exit(i);
  Result := -1;
end;

function TPage.InView(i: Integer): Boolean;
begin
  Result := (FItems[i].R.Left >= 0) and (FItems[i].R.Right <= Width)
    and (FItems[i].R.Top - FScroll >= 0) and (FItems[i].R.Bottom - FScroll <= Height);
end;

procedure TPage.ScrollTo(i: Integer);
begin
  if not InView(i) then
  begin
    FScroll := EnsureRange(FItems[i].R.Top - Height div 2, 0, Max(0, FContent - Height));
    DiscardBitmap;
  end;
end;

procedure TPage.ClickItem(i: Integer);
var
  px, py: Integer;
begin
  px := (FItems[i].R.Left + Min(FItems[i].R.Right, Width)) div 2;
  if FItems[i].Kind = ikChip then px := FItems[i].R.Right - S_(10);      { its × }
  py := (FItems[i].R.Top + FItems[i].R.Bottom) div 2 - FScroll;
  MouseUp(mbLeft, [], px, py);
end;

procedure TPage.RightClick(i: Integer);
begin
  MouseUp(mbRight, [], FItems[i].R.Left + S_(12), (FItems[i].R.Top + FItems[i].R.Bottom) div 2 - FScroll);
end;

function TPage.AllText: string;
var
  i: Integer;
begin
  Result := '';
  for i := 0 to FCount - 1 do Result := Result + FItems[i].Text + #10;
end;

initialization
  Scratch := TBGRABitmap.Create(1, 1);
finalization
  Scratch.Free;
end.
