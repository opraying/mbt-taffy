/// - **Overlay**: builder-values — Full CSS `LayoutStyle` descriptor (Flex, Grid, Block, Table, Out-of-Flow, Sticky, WritingMode, Overflow).

///|
/// Taffy/`LayoutTree` display mode. `DisplayNone` maps to taffy `Display::None`
/// (MoonBit reserves bare `None` for options).
#derive(Eq, Debug)
pub(all) enum LayoutDisplay {
  DisplayNone
  Flex
  Block
  Grid
  FlowRoot
  /// CSS `display: table` (auto table layout lite).
  Table
  /// CSS `display: table-row`.
  TableRow
  /// CSS `display: table-cell`.
  TableCell
  /// CSS `display: table-caption`.
  TableCaption
  /// CSS `display: table-header-group` (thead).
  TableHeaderGroup
  /// CSS `display: table-row-group` (tbody).
  TableRowGroup
  /// CSS `display: table-footer-group` (tfoot).
  TableFooterGroup
  /// CSS `display: table-column` (col). No principal box; width seeds tracks.
  TableColumn
  /// CSS `display: table-column-group` (colgroup).
  TableColumnGroup
}

///|
/// Length used by layout style size / flex-basis / grid track fields
/// (taffy `Dimension` subset + `fr`).
#derive(Eq, Debug)
pub(all) enum Dimension {
  Auto
  Length(Double)
  Percent(Double)
  /// CSS `fr` flexible length (grid track sizing). Treat as Auto outside grid.
  Fr(Double)
}

///|
/// `Dimension::auto` layout helper.
pub fn Dimension::auto() -> Dimension {
  Auto
}

///|
/// `Dimension::length` layout helper.
pub fn Dimension::length(v : Double) -> Dimension {
  Length(v)
}

///|
/// `Dimension::percent` layout helper.
pub fn Dimension::percent(v : Double) -> Dimension {
  Percent(v)
}

///|
/// `Dimension::fr` layout helper.
pub fn Dimension::fr(v : Double) -> Dimension {
  Fr(v)
}

///|
/// Fixed points length (taffy `CompactLength::LENGTH_TAG`), for boundary checks.
pub fn Dimension::is_fixed_length(self : Dimension) -> Bool {
  match self {
    Length(_) => true
    Auto | Percent(_) | Fr(_) => false
  }
}

///|
#derive(Eq, Debug)
pub(all) enum AlignItems {
  Stretch
  FlexStart
  FlexEnd
  Center
  Baseline
  Normal
}

///|
/// `AlignItems::is_baseline` layout helper.
pub fn AlignItems::is_baseline(self : AlignItems) -> Bool {
  match self {
    Baseline => true
    _ => false
  }
}

///|
/// Writing direction for style equality with `unstyled_layout` (direction ignored).
#derive(Eq, Debug)
pub(all) enum WritingDirection {
  Ltr
  Rtl
}

///|
/// `WritingDirection::is_rtl` layout helper.
pub fn WritingDirection::is_rtl(self : WritingDirection) -> Bool {
  match self {
    Rtl => true
    Ltr => false
  }
}

///|
/// CSS writing-mode lite. Vertical modes stubbed (no axis swap yet).
#derive(Eq, Debug)
pub(all) enum WritingMode {
  HorizontalTb
  VerticalRl
  VerticalLr
}

///|
/// `WritingMode::is_horizontal` layout helper.
pub fn WritingMode::is_horizontal(self : WritingMode) -> Bool {
  match self {
    HorizontalTb => true
    VerticalRl | VerticalLr => false
  }
}

///|
/// CSS flex-wrap (taffy FlexWrap subset).
#derive(Eq, Debug)
pub(all) enum FlexWrap {
  NoWrap
  Wrap
  WrapReverse
}

///|
/// `FlexWrap::is_wrap` layout helper.
pub fn FlexWrap::is_wrap(self : FlexWrap) -> Bool {
  match self {
    NoWrap => false
    Wrap | WrapReverse => true
  }
}

///|
/// CSS align-content (taffy AlignContentKeyword subset; Normal → Stretch at resolve).
#derive(Eq, Debug)
pub(all) enum AlignContent {
  Stretch
  FlexStart
  FlexEnd
  Center
  SpaceBetween
  SpaceAround
  SpaceEvenly
  Start
  End
}

///|
/// Layout engine style for [`LayoutTree`] nodes.
///
/// Subset of taffy 0.15 `Style` plus host-layout RN defaults. Visual props stay in
/// `style`. The thin façade still uses [`FlexStyle`]; convert with
/// [`LayoutStyle::from_flex`].

///|
/// CSS `float` (taffy style/float.rs). Lite: Left/Right only.
/// Named `CssFloat` — MoonBit reserves `Float`.
#derive(Eq, Debug)
pub(all) enum CssFloat {
  FloatNone
  FloatLeft
  FloatRight
}

///|
/// CSS `clear`.
#derive(Eq, Debug)
pub(all) enum Clear {
  ClearNone
  ClearLeft
  ClearRight
  ClearBoth
}

///|
/// CSS overflow lite (clipping). `Scroll` treated like Hidden for clip rects.
#derive(Eq, Debug)
pub(all) enum LayoutOverflow {
  Visible
  Hidden
  Clip
  Scroll
}

///|

///|
/// Which margin sides are `auto` (point values in `margin` ignored when true).
#derive(Eq, Debug)
pub(all) struct MarginAutos {
  left : Bool
  right : Bool
  top : Bool
  bottom : Bool
}

///|
/// `MarginAutos::none` layout helper.
pub fn MarginAutos::none() -> MarginAutos {
  { left: false, right: false, top: false, bottom: false, }
}

///|

///|
/// CSS `border-collapse` for tables (lite).
#derive(Eq, Debug)
pub(all) enum BorderCollapse {
  Separate
  Collapse
}

///|
/// CSS caption-side (tables). Default Top.
#derive(Eq, Debug)
pub(all) enum CaptionSide {
  Top
  Bottom
}

///|
/// CSS vertical-align for table cells (lite). Default Baseline≈Top stub.
#derive(Eq, Debug)
pub(all) enum VerticalAlign {
  Top
  Middle
  Bottom
  Baseline
}

///|
/// CSS table-layout. Default Auto.
#derive(Eq, Debug)
pub(all) enum TableLayout {
  TableAuto
  TableFixed
}

///|
/// CSS empty-cells (tables, separate borders). Default Show.
#derive(Eq, Debug)
pub(all) enum EmptyCells {
  Show
  Hide
}

///|
/// CSS visibility. Default Visible.
/// `Collapse` on table-row / table-column frees used track size but keeps
/// ghost sizing for the other axis (lite).
#derive(Eq, Debug)
pub(all) enum Visibility {
  Visible
  Hidden
  Collapse
}

///|
/// CSS border-style (table collapse conflict lite). Default Solid.
#derive(Eq, Debug)
pub(all) enum BorderStyle {
  BorderNone
  BorderHidden
  Dotted
  Dashed
  Solid
  Double
  Groove
  Ridge
  Inset
  Outset
}

///|
/// CSS `grid-auto-flow`: primary placement axis + optional `dense` packing.
#derive(Eq, Debug)
pub(all) enum GridAutoFlow {
  Row
  Column
  RowDense
  ColumnDense
}

///|
/// `GridAutoFlow::is_column` layout helper.
pub fn GridAutoFlow::is_column(self : GridAutoFlow) -> Bool {
  match self {
    Column | ColumnDense => true
    Row | RowDense => false
  }
}

///|
/// `GridAutoFlow::is_dense` layout helper.
pub fn GridAutoFlow::is_dense(self : GridAutoFlow) -> Bool {
  match self {
    RowDense | ColumnDense => true
    Row | Column => false
  }
}

///|
/// `GridAutoFlow::parse` layout helper.
pub fn GridAutoFlow::parse(raw : String) -> GridAutoFlow? {
  let s = raw.trim().to_lower().to_owned()
  if s == "row" {
    Some(Row)
  } else if s == "column" || s == "col" {
    Some(Column)
  } else if s == "dense" || s == "row dense" || s == "row-dense" {
    Some(RowDense)
  } else if s == "column dense" ||
    s == "col dense" ||
    s == "col-dense" ||
    s == "column-dense" {
    Some(ColumnDense)
  } else {
    None
  }
}

///|
/// CSS Grid line placement (`grid-column-start` / `grid-column-end` / etc.).
#derive(Eq, Debug)
pub(all) enum GridLine {
  GridLineAuto
  /// 1-based line index; negative values count from the end of the explicit grid (`-1` = last line).
  GridLineIndex(Int32)
  /// `span N` (`N >= 1`).
  GridLineSpan(Int32)
  /// Named grid line `<ident>` with 1-based occurrence (`1` default, `-1` last).
  GridLineNamed(String, Int32)
}

///|
/// `GridLine::auto` layout helper.
pub fn GridLine::auto() -> GridLine {
  GridLineAuto
}

///|
/// `GridLine::line` layout helper.
pub fn GridLine::line(index : Int32) -> GridLine {
  if index == 0 {
    GridLineAuto
  } else {
    GridLineIndex(index)
  }
}

///|
/// `GridLine::span` layout helper.
pub fn GridLine::span(count : Int32) -> GridLine {
  GridLineSpan(if count < 1 { 1 } else { count })
}

///|
/// `GridLine::named` layout helper.
pub fn GridLine::named(name : String, occurrence~ : Int32 = 1) -> GridLine {
  GridLineNamed(name, if occurrence == 0 { 1 } else { occurrence })
}

///|
/// Rectangular named grid area from `grid-template-areas` (0-based track bounds `[start, end)`).
#derive(Eq, Debug)
pub(all) struct GridTemplateArea {
  name : String
  row_start : Int32
  row_end : Int32
  column_start : Int32
  column_end : Int32
}

///|
/// `GridTemplateArea::new` layout helper.
pub fn GridTemplateArea::new(
  name~ : String,
  row_start~ : Int32,
  row_end~ : Int32,
  column_start~ : Int32,
  column_end~ : Int32,
) -> GridTemplateArea {
  { name, row_start, row_end, column_start, column_end, }
}

///|
#derive(Eq, Debug)
pub(all) struct LayoutStyle {
  display : LayoutDisplay
  /// Main-axis direction (flex-direction). host-layout unstyled default: [`Column`].
  flex_direction : FlexDirection
  flex_wrap : FlexWrap
  writing_direction : WritingDirection
  /// CSS writing-mode (vertical stub).
  writing_mode : WritingMode
  flex_grow : Double
  /// host-layout / RN default **0**, not CSS/taffy **1**.
  flex_shrink : Double
  flex_basis : Dimension
  width : Dimension
  height : Dimension
  min_width : Dimension
  min_height : Dimension
  max_width : Dimension
  max_height : Dimension
  padding : Edges
  margin : Edges
  gap : Double
  row_gap : Double
  column_gap : Double
  justify_content : AlignContent
  align_items : AlignItems
  align_content : AlignContent
  /// `None` = `align-self: auto`.
  align_self : AlignItems?
  /// CSS float (lite).
  css_float : CssFloat
  clear : Clear
  /// Explicit grid column tracks (Length / Percent / Fr / Auto / minmax).
  grid_template_columns : Array[GridTrackSize]
  /// Explicit grid row tracks (Length / Percent / Fr / Auto / minmax).
  grid_template_rows : Array[GridTrackSize]
  /// Named grid areas (`grid-template-areas`).
  grid_template_areas : Array[GridTemplateArea]
  /// Explicit column grid line names (`0..=col_n`).
  grid_template_column_names : Array[Array[String]]
  /// Explicit row grid line names (`0..=row_n`).
  grid_template_row_names : Array[Array[String]]
  /// Grid auto-placement flow (`row` / `column` / `row dense` / `column dense`).
  grid_auto_flow : GridAutoFlow
  /// Item column start/end placement.
  grid_column_start : GridLine
  grid_column_end : GridLine
  /// Item row start/end placement.
  grid_row_start : GridLine
  grid_row_end : GridLine
  /// Named grid area target (`grid-area: <ident>`).
  grid_area : String?
  /// CSS position (scaffold).
  position : Position
  /// CSS inset (top/right/bottom/left).
  inset : InsetEdges
  /// CSS z-index (stacking lite). Default 0.
  z_index : Int32
  /// CSS opacity (1.0 = opaque). Values < 1 establish a stacking context.
  opacity : Double
  /// Lite stand-in for non-none transform (full matrix later).
  has_transform : Bool
  /// Lite stand-in for non-none filter (creates Fixed CB like transform).
  has_filter : Bool
  /// CSS overflow-x / overflow-y (clipping lite).
  overflow_x : LayoutOverflow
  overflow_y : LayoutOverflow
  /// CSS aspect-ratio (width/height). None = auto.
  aspect_ratio : Double?
  /// Replaced-element natural width (img/video lite). None = unknown.
  intrinsic_width : Double?
  /// Replaced-element natural height. None = unknown.
  intrinsic_height : Double?
  /// CSS margin:auto flags (horizontal centering / flex main distribute).
  margin_auto : MarginAutos
  /// CSS scroll-padding (scroller optimal viewing / sticky inset).
  scroll_padding : Edges
  /// CSS scroll-margin (sticky/snap target margin lite).
  scroll_margin : Edges
  /// CSS border-collapse (tables). Default Separate.
  border_collapse : BorderCollapse
  /// CSS border widths (table/cell collapse sizing lite).
  border : Edges
  /// HTML colspan on table cells (lite). Default 1.
  colspan : Int32
  /// HTML rowspan on table cells (lite). Default 1.
  rowspan : Int32
  /// CSS caption-side (tables). Default Top.
  caption_side : CaptionSide
  /// CSS vertical-align (table cells lite). Default Baseline.
  vertical_align : VerticalAlign
  /// CSS table-layout. Default Auto.
  table_layout : TableLayout
  /// CSS empty-cells (separate borders). Default Show.
  empty_cells : EmptyCells
  /// CSS visibility. Default Visible.
  visibility : Visibility
  /// CSS border-style (uniform; table collapse conflict lite). Default Solid.
  border_style : BorderStyle
  /// CSS border-color (uniform; table collapse conflict lite). Default black.
  border_color : UInt32
}

///|
/// React Native unstyled layout defaults (`core-style::unstyled_layout`),
/// direction left as Ltr; callers that compare ignore writing direction.
pub fn LayoutStyle::unstyled_layout() -> LayoutStyle {
  {
    display: Flex,
    flex_direction: Column,
    flex_wrap: NoWrap,
    writing_direction: Ltr,
    writing_mode: HorizontalTb,
    flex_grow: 0.0,
    flex_shrink: 0.0,
    flex_basis: Auto,
    width: Auto,
    height: Auto,
    min_width: Length(0.0),
    min_height: Length(0.0),
    max_width: Auto,
    max_height: Auto,
    padding: Edges::zero(),
    margin: Edges::zero(),
    gap: 0.0,
    row_gap: 0.0,
    column_gap: 0.0,
    justify_content: FlexStart,
    align_items: Stretch,
    align_content: Stretch,
    align_self: None,
    css_float: FloatNone,
    clear: ClearNone,
    grid_template_columns: [],
    grid_template_rows: [],
    grid_template_areas: [],
    grid_template_column_names: [],
    grid_template_row_names: [],
    grid_auto_flow: Row,
    grid_column_start: GridLineAuto,
    grid_column_end: GridLineAuto,
    grid_row_start: GridLineAuto,
    grid_row_end: GridLineAuto,
    grid_area: None,
    position: Relative,
    inset: InsetEdges::auto(),
    z_index: 0,
    opacity: 1.0,
    has_transform: false,
    has_filter: false,
    overflow_x: Visible,
    overflow_y: Visible,
    aspect_ratio: None,
    intrinsic_width: None,
    intrinsic_height: None,
    margin_auto: MarginAutos::none(),
    scroll_padding: Edges::zero(),
    scroll_margin: Edges::zero(),
    border_collapse: Separate,
    border: Edges::zero(),
    colspan: 1,
    rowspan: 1,
    caption_side: Top,
    vertical_align: Baseline,
    table_layout: TableAuto,
    empty_cells: Show,
    visibility: Visible,
    border_style: Solid,
    border_color: DEFAULT_BORDER_COLOR,
  }
}

///|
/// Default new-node style: same as unstyled RN flex column.
pub fn LayoutStyle::default() -> LayoutStyle {
  LayoutStyle::unstyled_layout()
}

///|
/// Bridge from the MVP flex façade style into a flex `LayoutStyle`.
pub fn LayoutStyle::from_flex(flex : FlexStyle) -> LayoutStyle {
  fn dim(v : Double?) -> Dimension {
    match v {
      Some(x) => Length(x)
      None => Auto
    }
  }

  let justify : AlignContent = match flex.justify_content {
    Start => FlexStart
    Center => Center
    End => FlexEnd
    SpaceBetween => SpaceBetween
  }
  let align : AlignItems = match flex.align_items {
    Start => FlexStart
    Center => Center
    End => FlexEnd
    Stretch => Stretch
  }
  {
    display: Flex,
    flex_direction: flex.direction,
    flex_wrap: NoWrap,
    writing_direction: Ltr,
    writing_mode: HorizontalTb,
    flex_grow: flex.flex_grow,
    flex_shrink: flex.flex_shrink,
    flex_basis: Auto,
    width: dim(flex.width),
    height: dim(flex.height),
    min_width: dim(flex.min_width),
    min_height: dim(flex.min_height),
    max_width: dim(flex.max_width),
    max_height: dim(flex.max_height),
    padding: flex.padding,
    margin: flex.margin,
    gap: flex.gap,
    row_gap: flex.gap,
    column_gap: flex.gap,
    justify_content: justify,
    align_items: align,
    align_content: Stretch,
    align_self: None,
    css_float: FloatNone,
    clear: ClearNone,
    grid_template_columns: [],
    grid_template_rows: [],
    grid_template_areas: [],
    grid_template_column_names: [],
    grid_template_row_names: [],
    grid_auto_flow: Row,
    grid_column_start: GridLineAuto,
    grid_column_end: GridLineAuto,
    grid_row_start: GridLineAuto,
    grid_row_end: GridLineAuto,
    grid_area: None,
    position: Relative,
    inset: InsetEdges::auto(),
    z_index: 0,
    opacity: 1.0,
    has_transform: false,
    has_filter: false,
    overflow_x: Visible,
    overflow_y: Visible,
    aspect_ratio: None,
    intrinsic_width: None,
    intrinsic_height: None,
    margin_auto: MarginAutos::none(),
    scroll_padding: Edges::zero(),
    scroll_margin: Edges::zero(),
    border_collapse: Separate,
    border: Edges::zero(),
    colspan: 1,
    rowspan: 1,
    caption_side: Top,
    vertical_align: Baseline,
    table_layout: TableAuto,
    empty_cells: Show,
    visibility: Visible,
    border_style: Solid,
    border_color: DEFAULT_BORDER_COLOR,
  }
}

///|
fn LayoutStyle::clone_with(
  _self : LayoutStyle,
  display : LayoutDisplay,
  flex_direction : FlexDirection,
  flex_wrap : FlexWrap,
  writing_direction : WritingDirection,
  writing_mode : WritingMode,
  flex_grow : Double,
  flex_shrink : Double,
  flex_basis : Dimension,
  width : Dimension,
  height : Dimension,
  min_width : Dimension,
  min_height : Dimension,
  max_width : Dimension,
  max_height : Dimension,
  padding : Edges,
  margin : Edges,
  gap : Double,
  align_items : AlignItems,
  align_content : AlignContent,
  align_self : AlignItems?,
  css_float : CssFloat,
  clear : Clear,
  grid_template_columns : Array[GridTrackSize],
  grid_template_rows : Array[GridTrackSize],
  position : Position,
  inset : InsetEdges,
  z_index : Int32,
  opacity : Double,
  has_transform : Bool,
  has_filter : Bool,
  overflow_x : LayoutOverflow,
  overflow_y : LayoutOverflow,
  aspect_ratio : Double?,
  intrinsic_width : Double?,
  intrinsic_height : Double?,
  margin_auto : MarginAutos,
  scroll_padding : Edges,
  scroll_margin : Edges,
  border_collapse : BorderCollapse,
  border : Edges,
) -> LayoutStyle {
  {
    display,
    flex_direction,
    flex_wrap,
    writing_direction,
    writing_mode,
    flex_grow,
    flex_shrink,
    flex_basis,
    width,
    height,
    min_width,
    min_height,
    max_width,
    max_height,
    padding,
    margin,
    gap,
    row_gap: _self.row_gap,
    column_gap: _self.column_gap,
    justify_content: _self.justify_content,
    align_items,
    align_content,
    align_self,
    css_float,
    clear,
    grid_template_columns,
    grid_template_rows,
    grid_template_areas: _self.grid_template_areas,
    grid_template_column_names: _self.grid_template_column_names,
    grid_template_row_names: _self.grid_template_row_names,
    grid_auto_flow: _self.grid_auto_flow,
    grid_column_start: _self.grid_column_start,
    grid_column_end: _self.grid_column_end,
    grid_row_start: _self.grid_row_start,
    grid_row_end: _self.grid_row_end,
    grid_area: _self.grid_area,
    position,
    inset,
    z_index,
    opacity,
    has_transform,
    has_filter,
    overflow_x,
    overflow_y,
    aspect_ratio,
    intrinsic_width,
    intrinsic_height,
    margin_auto,
    scroll_padding,
    scroll_margin,
    border_collapse,
    border,
    colspan: _self.colspan,
    rowspan: _self.rowspan,
    caption_side: _self.caption_side,
    vertical_align: _self.vertical_align,
    table_layout: _self.table_layout,
    empty_cells: _self.empty_cells,
    visibility: _self.visibility,
    border_style: _self.border_style,
    border_color: _self.border_color,
  }
}

///|
/// `LayoutStyle::with_gap` layout helper.
pub fn LayoutStyle::with_gap(self : LayoutStyle, gap : Double) -> LayoutStyle {
  { ..self, gap, row_gap: gap, column_gap: gap, }
}

///|
/// `LayoutStyle::with_row_gap` layout helper.
pub fn LayoutStyle::with_row_gap(
  self : LayoutStyle,
  row_gap : Double,
) -> LayoutStyle {
  if row_gap == 0.0 && self.gap != 0.0 {
    { ..self, gap: 0.0, row_gap, }
  } else {
    { ..self, row_gap, }
  }
}

///|
/// `LayoutStyle::with_column_gap` layout helper.
pub fn LayoutStyle::with_column_gap(
  self : LayoutStyle,
  column_gap : Double,
) -> LayoutStyle {
  if column_gap == 0.0 && self.gap != 0.0 {
    { ..self, gap: 0.0, column_gap, }
  } else {
    { ..self, column_gap, }
  }
}

///|
/// Convenience style with fixed `width` and `height` in points.
pub fn LayoutStyle::fixed(width : Double, height : Double) -> LayoutStyle {
  { ..LayoutStyle::default(), width: Length(width), height: Length(height), }
}

///|
/// Convenience style for a horizontal flex container (`display: Flex`, `flex_direction: Row`).
pub fn LayoutStyle::flex_row() -> LayoutStyle {
  { ..LayoutStyle::default(), display: Flex, flex_direction: Row, }
}

///|
/// Convenience style for a vertical flex container (`display: Flex`, `flex_direction: Column`).
pub fn LayoutStyle::flex_column() -> LayoutStyle {
  { ..LayoutStyle::default(), display: Flex, flex_direction: Column, }
}
