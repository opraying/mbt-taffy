/// - **Overlay**: builder-values — Core layout arena types (`NodeId`, `RunMode`, `AvailableSpace`, `SizeSpace`, `LayoutInput`, `LayoutOutput`, `LayoutBox`, `ClipRect`, `LayoutCache`, `LeafContext`).

///|
/// Stable index into [`LayoutTree`]’s slab (taffy `NodeId` / host-layout `LayoutId`).
#derive(Eq, Compare, Hash, Debug)
pub(all) struct NodeId {
  index : Int32
}

///|
/// `NodeId::from_index` layout helper.
pub fn NodeId::from_index(index : Int32) -> NodeId {
  { index, }
}

///|
/// `NodeId::key` layout helper.
pub fn NodeId::key(self : NodeId) -> Int32 {
  self.index
}

///|
/// How many distinct leaf `(LayoutInput, LayoutOutput)` pairs a node keeps
/// for [`LayoutTree::measures_as_before`].
pub const MEASURED : Int32 = 8

///|
#derive(Eq, Debug)
pub(all) enum RunMode {
  PerformLayout
  ComputeSize
  PerformHiddenLayout
}

///|
#derive(Eq, Debug)
pub(all) enum AvailableSpace {
  Definite(Double)
  MinContent
  MaxContent
}

///|
#derive(Eq, Debug)
pub(all) struct SizeSpace {
  width : AvailableSpace
  height : AvailableSpace
}

///|
/// `SizeSpace::definite` layout helper.
pub fn SizeSpace::definite(width~ : Double, height~ : Double) -> SizeSpace {
  { width: Definite(width), height: Definite(height), }
}

///|
/// Parent-relative unrounded box (taffy `Layout` subset).

///|
/// Local overflow clip rect in border-box coordinates (lite).
#derive(Eq, Debug)
pub(all) struct ClipRect {
  x : Double
  y : Double
  w : Double
  h : Double
}

///|
#derive(Eq, Debug)
pub(all) struct LayoutBox {
  order : UInt32
  /// CSS z-index lite (stacking). Default 0.
  z_index : Int32
  x : Double
  y : Double
  width : Double
  height : Double
  /// Local clip rect (border-box origin) when overflow clips; None = visible.
  clip : ClipRect?
}

///|
/// `LayoutBox::new` layout helper.
pub fn LayoutBox::new() -> LayoutBox {
  {
    order: 0U,
    z_index: 0,
    x: 0.0,
    y: 0.0,
    width: 0.0,
    height: 0.0,
    clip: None,
  }
}

///|
/// `LayoutBox::with_order` layout helper.
pub fn LayoutBox::with_order(order : UInt32) -> LayoutBox {
  { order, z_index: 0, x: 0.0, y: 0.0, width: 0.0, height: 0.0, clip: None, }
}

///|
/// Inputs to a layout/measure pass (taffy `LayoutInput` stub — identity fields only).
#derive(Eq, Debug)
pub(all) struct LayoutInput {
  run_mode : RunMode
  available : SizeSpace
  /// Parent-resolved outer size (taffy `known_dimensions`); `None` = unknown.
  known_width : Double?
  known_height : Double?
}

///|
/// `LayoutInput::perform_layout` layout helper.
pub fn LayoutInput::perform_layout(available : SizeSpace) -> LayoutInput {
  { run_mode: PerformLayout, available, known_width: None, known_height: None, }
}

///|
/// `LayoutInput::compute_size` layout helper.
pub fn LayoutInput::compute_size(available : SizeSpace) -> LayoutInput {
  { run_mode: ComputeSize, available, known_width: None, known_height: None, }
}

///|
/// `LayoutInput::perform_layout_known` layout helper.
pub fn LayoutInput::perform_layout_known(
  available : SizeSpace,
  known_width : Double?,
  known_height : Double?,
) -> LayoutInput {
  { run_mode: PerformLayout, available, known_width, known_height, }
}

///|
/// `LayoutInput::hidden` layout helper.
pub fn LayoutInput::hidden() -> LayoutInput {
  {
    run_mode: PerformHiddenLayout,
    available: SizeSpace::definite(width=0.0, height=0.0),
    known_width: None,
    known_height: None,
  }
}

///|
/// Result of a layout/measure pass (taffy `LayoutOutput` stub).
#derive(Eq, Debug)
pub(all) struct LayoutOutput {
  width : Double
  height : Double
  first_baseline : Double?
  /// Absolute/fixed candidates bubbling to a containing block (taffy lite).
  oof_candidates : Array[OofCandidate]
}

///|
/// `LayoutOutput::zero` layout helper.
pub fn LayoutOutput::zero() -> LayoutOutput {
  { width: 0.0, height: 0.0, first_baseline: None, oof_candidates: [], }
}

///|
/// `LayoutOutput::hidden` layout helper.
pub fn LayoutOutput::hidden() -> LayoutOutput {
  LayoutOutput::zero()
}

///|
/// `LayoutOutput::new` layout helper.
pub fn LayoutOutput::new(width~ : Double, height~ : Double) -> LayoutOutput {
  { width, height, first_baseline: None, oof_candidates: [], }
}

///|
/// `LayoutOutput::with_baseline` layout helper.
pub fn LayoutOutput::with_baseline(
  width~ : Double,
  height~ : Double,
  baseline : Double?,
) -> LayoutOutput {
  { width, height, first_baseline: baseline, oof_candidates: [], }
}

///|
/// `LayoutOutput::with_first_baseline` layout helper.
pub fn LayoutOutput::with_first_baseline(
  self : LayoutOutput,
  first_baseline : Double?,
) -> LayoutOutput {
  { ..self, first_baseline, }
}

///|
/// `LayoutOutput::with_oof` layout helper.
pub fn LayoutOutput::with_oof(
  self : LayoutOutput,
  oof_candidates : ArrayView[OofCandidate],
) -> LayoutOutput {
  {
    width: self.width,
    height: self.height,
    first_baseline: self.first_baseline,
    oof_candidates: oof_candidates.to_owned(),
  }
}

///|
/// Per-node layout cache (taffy `Cache` stand-in: list of input→output).
pub(all) struct LayoutCache {
  mut entries : Array[(LayoutInput, LayoutOutput)]
}

///|
/// `LayoutCache::new` layout helper.
pub fn LayoutCache::new() -> LayoutCache {
  { entries: [], }
}

///|
/// `LayoutCache::is_empty` layout helper.
pub fn LayoutCache::is_empty(self : LayoutCache) -> Bool {
  self.entries.length() == 0
}

///|
/// `LayoutCache::clear` layout helper.
pub fn LayoutCache::clear(self : LayoutCache) -> Unit {
  self.entries.clear()
}

///|
/// `LayoutCache::get` layout helper.
pub fn LayoutCache::get(
  self : LayoutCache,
  input : LayoutInput,
) -> LayoutOutput? {
  for pair in self.entries {
    let (asked, output) = pair
    if asked == input {
      return Some(output)
    }
  }
  None
}

///|
/// `LayoutCache::store` layout helper.
pub fn LayoutCache::store(
  self : LayoutCache,
  input : LayoutInput,
  output : LayoutOutput,
) -> Unit {
  let mut i = 0
  while i < self.entries.length() {
    let (asked, _) = self.entries[i]
    if asked == input {
      self.entries[i] = (input, output)
      return
    }
    i = i + 1
  }
  self.entries.push((input, output))
}

///|
/// Resolved border for table collapse paint (width + style + color).
#derive(Eq, Debug)
pub(all) struct TableBorderPaint {
  width : Double
  style : BorderStyle
  color : UInt32
}

///|
/// `TableBorderPaint::zero` layout helper.
pub fn TableBorderPaint::zero() -> TableBorderPaint {
  { width: 0.0, style: BorderNone, color: DEFAULT_BORDER_COLOR, }
}

///|
/// `TableBorderPaint::from_style` layout helper.
pub fn TableBorderPaint::from_style(
  width : Double,
  style : BorderStyle,
  color : UInt32,
) -> TableBorderPaint {
  { width, style, color, }
}

///|
/// Per-cell table paint hints stamped by `compute_table_layout`.
#derive(Eq, Debug)
pub(all) struct TableCellPaintInfo {
  /// Separate+empty-cells:Hide on an empty cell → suppress bg/border paint.
  suppress_chrome : Bool
  border_top : TableBorderPaint
  border_right : TableBorderPaint
  border_bottom : TableBorderPaint
  border_left : TableBorderPaint
}

///|
/// `TableCellPaintInfo::default` layout helper.
pub fn TableCellPaintInfo::default() -> TableCellPaintInfo {
  {
    suppress_chrome: false,
    border_top: TableBorderPaint::zero(),
    border_right: TableBorderPaint::zero(),
    border_bottom: TableBorderPaint::zero(),
    border_left: TableBorderPaint::zero(),
  }
}

///|
/// Grid / table metadata (taffy `DetailedLayoutInfo`).
#derive(Eq, Debug)
pub(all) enum DetailedLayoutInfo {
  DetailedNone
  TableCellPaint(TableCellPaintInfo)
  // TODO(taffy): DetailedGrid(DetailedGridInfo) when grid compute lands.
}

///|
/// Leaf measure context stored on a node (stands in for Rust `LayoutTree<C>`).
#derive(Eq, Debug)
pub(all) struct LeafContext {
  text : String
}

///|
/// `LeafContext::new` layout helper.
pub fn LeafContext::new(text~ : String) -> LeafContext {
  { text, }
}

///|
/// Format `NodeId` using its debug representation.
pub impl Show for NodeId with fn output(self, logger) {
  logger.write_string(@debug.to_string(self))
}

///|
/// Format `LayoutBox` using its debug representation.
pub impl Show for LayoutBox with fn output(self, logger) {
  logger.write_string(@debug.to_string(self))
}

///|
/// Format `ClipRect` using its debug representation.
pub impl Show for ClipRect with fn output(self, logger) {
  logger.write_string(@debug.to_string(self))
}

///|
/// Format `LayoutOutput` using its debug representation.
pub impl Show for LayoutOutput with fn output(self, logger) {
  logger.write_string(@debug.to_string(self))
}
