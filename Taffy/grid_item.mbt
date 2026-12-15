/// - **Overlay**: c-procedural — CSS Grid item state (`GridItemState`), track-index resolution, and intrinsic size contribution measurement.

///|
priv struct OptF64(Double)

///|
#inline
fn OptF64::none() -> OptF64 {
  OptF64(0.0 / 0.0)
}

///|
#inline
fn OptF64::some(v : Double) -> OptF64 {
  OptF64(v)
}

///|
#inline
fn OptF64::is_some(self : OptF64) -> Bool {
  !self.0.is_nan()
}

///|
#inline
fn OptF64::get(self : OptF64) -> Double {
  self.0
}

///|
#inline
fn OptF64::unwrap_or(self : OptF64, default : Double) -> Double {
  if self.0.is_nan() {
    default
  } else {
    self.0
  }
}

///|
/// Per-item state for one CSS Grid layout pass (mirroring Taffy 0.16.0 `GridItem`).
#unsafe_cycle_free
priv struct GridItemState {
  node : NodeId
  source_order : UInt32
  mut col_start : Int32
  mut col_end : Int32
  mut row_start : Int32
  mut row_end : Int32
  mut col_idx_start : Int32
  mut col_idx_end : Int32
  mut row_idx_start : Int32
  mut row_idx_end : Int32
  mut crosses_flex_col : Bool
  mut crosses_intrinsic_col : Bool
  mut crosses_flex_row : Bool
  mut crosses_intrinsic_row : Bool
  align_self : AlignItems
  justify_self : AlignItems
  mut baseline : OptF64
  mut baseline_shim : Double
  mut min_content_w : OptF64
  mut min_content_h : OptF64
  mut max_content_w : OptF64
  mut max_content_h : OptF64
  mut minimum_w : OptF64
  mut minimum_h : OptF64
  mut y_position : Double
  mut oof_candidates : Array[OofCandidate]
}

///|
fn GridItemState::span(self : GridItemState, is_inline : Bool) -> Int32 {
  if is_inline {
    self.col_end - self.col_start
  } else {
    self.row_end - self.row_start
  }
}

///|
fn GridItemState::idx_range(
  self : GridItemState,
  is_inline : Bool,
) -> (Int32, Int32) {
  if is_inline {
    (self.col_idx_start + 1, self.col_idx_end)
  } else {
    (self.row_idx_start + 1, self.row_idx_end)
  }
}

///|
fn GridItemState::crosses_flex(self : GridItemState, is_inline : Bool) -> Bool {
  if is_inline {
    self.crosses_flex_col
  } else {
    self.crosses_flex_row
  }
}

///|
fn GridItemState::crosses_intrinsic(
  self : GridItemState,
  is_inline : Bool,
) -> Bool {
  if is_inline {
    self.crosses_intrinsic_col
  } else {
    self.crosses_intrinsic_row
  }
}

///|
fn GridItemState::participates_in_baseline(
  self : GridItemState,
  style : LayoutStyle,
) -> Bool {
  let has_auto_block_margin = style.margin_auto.top || style.margin_auto.bottom
  let cyclic_block = grid_dim_uses_percentage(style.height) &&
    (self.crosses_intrinsic_row || self.crosses_flex_row)
  self.align_self == Baseline && !has_auto_block_margin && !cyclic_block
}

///|
fn grid_resolve_item_indexes(
  items : Array[GridItemState],
  col_counts : GridTrackCounts,
  row_counts : GridTrackCounts,
  columns : Array[GridTrack],
  rows : Array[GridTrack],
) -> Unit {
  for item in items {
    item.col_idx_start = col_counts.oz_line_to_vec_index(item.col_start)
    item.col_idx_end = col_counts.oz_line_to_vec_index(item.col_end)
    item.row_idx_start = row_counts.oz_line_to_vec_index(item.row_start)
    item.row_idx_end = row_counts.oz_line_to_vec_index(item.row_end)
    let mut fc = false
    let mut ic = false
    let mut i = item.col_idx_start + 1
    while i < item.col_idx_end && i < columns.length() {
      if columns[i].is_flexible() {
        fc = true
      }
      if columns[i].has_intrinsic_sizing() {
        ic = true
      }
      i = i + 1
    }
    item.crosses_flex_col = fc
    item.crosses_intrinsic_col = ic
    let mut fr = false
    let mut ir = false
    let mut j = item.row_idx_start + 1
    while j < item.row_idx_end && j < rows.length() {
      if rows[j].is_flexible() {
        fr = true
      }
      if rows[j].has_intrinsic_sizing() {
        ir = true
      }
      j = j + 1
    }
    item.crosses_flex_row = fr
    item.crosses_intrinsic_row = ir
  }
}

///|
/// Estimate an item's grid area size `(width?, height?)` from the other axis's tracks.
#inline
fn grid_item_area_estimate(
  item : GridItemState,
  is_inline : Bool,
  other_tracks : Array[GridTrack],
  inner_w : Double?,
  inner_h : Double?,
  use_base_size : Bool,
) -> (Double?, Double?) {
  let other_parent = if is_inline { inner_h } else { inner_w }
  let (os, oe) = item.idx_range(!is_inline)
  let mut sum = 0.0
  let mut all_known = true
  let mut i = os
  while i < oe && i < other_tracks.length() {
    let trk = other_tracks[i]
    let est = if use_base_size {
      Some(trk.base_size)
    } else {
      grid_dim_definite(trk.max_fn, other_parent)
    }
    match est {
      Some(v) => sum = sum + v + trk.content_alignment_adjustment
      None => {
        all_known = false
        break
      }
    }
    i = i + 1
  }
  let other_size : Double? = if all_known { Some(sum) } else { None }
  if is_inline {
    (None, other_size)
  } else {
    (other_size, None)
  }
}

///|
fn grid_item_margins_sum(
  style : LayoutStyle,
  cb_width : Double?,
  calc : ((Int32, Double) -> Double)?,
  baseline_shim : Double,
  is_inline : Bool,
) -> Double {
  let m = resolve_style_margin(style, cb_width, calc)
  if is_inline {
    let ml = if style.margin_auto.left { 0.0 } else { m.left }
    let mr = if style.margin_auto.right { 0.0 } else { m.right }
    ml + mr
  } else {
    let mt = if style.margin_auto.top { 0.0 } else { m.top }
    let mb = if style.margin_auto.bottom { 0.0 } else { m.bottom }
    mt + mb + baseline_shim
  }
}

///|
/// Measure an item's intrinsic contribution along `is_inline` under `avail_axis`
/// (`MinContent` or `MaxContent`), returning border-box + margins.
fn grid_item_measure_contribution(
  tree : LayoutTree,
  item : GridItemState,
  is_inline : Bool,
  avail_axis : AvailableSpace,
  other_tracks : Array[GridTrack],
  inner_w : Double?,
  inner_h : Double?,
  use_base_size : Bool,
  measure : (LayoutInput, NodeId, LeafContext?, LayoutStyle) -> LayoutOutput,
) -> Double {
  let style = tree.style(item.node)
  let (area_w, area_h) = grid_item_area_estimate(
    item, is_inline, other_tracks, inner_w, inner_h, use_base_size,
  )
  let (pb_w, pb_h) = resolve_padding_border_axes(
    style,
    area_w,
    tree.calc_resolver,
  )
  let (adj_w, adj_h) = resolve_box_sizing_adjustment(
    style,
    area_w,
    tree.calc_resolver,
  )
  fn add_opt(v : Double?, d : Double) -> Double? {
    match v {
      // `x + 0.0` only differs from `x` for `-0.0`; reuse the box otherwise.
      Some(x) => if d == 0.0 && x != 0.0 { v } else { Some(x + d) }
      None => None
    }
  }
  let sw0 = flex_resolve_dimension(style.width, area_w)
  let sh0 = flex_resolve_dimension(style.height, area_h)
  let (sw1, sh1) = size_apply_aspect_ratio(
    match sw0 {
      Some(_) => sw0
      None => style.intrinsic_width
    },
    match sh0 {
      Some(_) => sh0
      None => style.intrinsic_height
    },
    style.aspect_ratio,
  )
  let sw = if sw0 is Some(_) ||
    (style.intrinsic_width is None && sw1 is Some(_)) {
    add_opt(sw1, adj_w)
  } else {
    sw1
  }
  let sh = if sh0 is Some(_) ||
    (style.intrinsic_height is None && sh1 is Some(_)) {
    add_opt(sh1, adj_h)
  } else {
    sh1
  }
  let min_w = add_opt(flex_resolve_dimension(style.min_width, area_w), adj_w)
  let min_h = add_opt(flex_resolve_dimension(style.min_height, area_h), adj_h)
  let max_w = add_opt(flex_resolve_dimension(style.max_width, area_w), adj_w)
  let max_h = add_opt(flex_resolve_dimension(style.max_height, area_h), adj_h)
  let known_w = flex_clamp_size(sw, min_w, max_w)
  let known_h = flex_clamp_size(sh, min_h, max_h)
  let other_margin_sum = grid_item_margins_sum(
    style,
    area_w,
    tree.calc_resolver,
    item.baseline_shim,
    !is_inline,
  )
  let is_replaced = style.item_is_replaced ||
    style.intrinsic_width is Some(_) ||
    style.intrinsic_height is Some(_)
  let justify_stretch = match item.justify_self {
    Stretch => true
    Normal => !style.width.is_sizing_keyword() && !is_replaced
    _ => false
  }
  let known_w : Double? = match known_w {
    Some(_) => known_w
    None =>
      if !is_inline &&
        justify_stretch &&
        !style.margin_auto.left &&
        !style.margin_auto.right &&
        style.aspect_ratio is None {
        match area_w {
          Some(aw) => {
            let rem = aw - other_margin_sum
            let raw = if rem > 0.0 { rem } else { 0.0 }
            let clamped = flex_clamp_f64(raw, min_w, max_w)
            Some(if clamped < pb_w { pb_w } else { clamped })
          }
          None => None
        }
      } else {
        None
      }
  }
  let avail_other : AvailableSpace = match
    (if is_inline { area_h } else { area_w }) {
    Some(v) => {
      let rem = v - other_margin_sum
      Definite(if rem > 0.0 { rem } else { 0.0 })
    }
    None => MaxContent
  }
  // Check sizing keyword on the queried axis (min-content / max-content / fit-content).
  let queried_dim = if is_inline { style.width } else { style.height }
  let eff_avail_axis = match queried_dim {
    MinContent => AvailableSpace::MinContent
    MaxContent => AvailableSpace::MaxContent
    FitContent(px) => Definite(px)
    FitContentPercent(p) =>
      match (if is_inline { inner_w } else { inner_h }) {
        Some(b) => Definite(b * p)
        None => avail_axis
      }
    _ => avail_axis
  }
  let known_axis = if is_inline { known_w } else { known_h }
  let pb_axis = if is_inline { pb_w } else { pb_h }
  let min_axis = if is_inline { min_w } else { min_h }
  let max_axis = if is_inline { max_w } else { max_h }
  let border_box = match known_axis {
    Some(v) => if v < pb_axis { pb_axis } else { v }
    None => {
      let aw_fast = if is_inline {
        avail_to_compact(eff_avail_axis)
      } else {
        avail_to_compact(avail_other)
      }
      let ah_fast = if is_inline {
        avail_to_compact(avail_other)
      } else {
        avail_to_compact(eff_avail_axis)
      }
      let req_axis : RequestedAxis = if is_inline {
        Horizontal
      } else {
        Vertical
      }
      let out = tree.measure_child_size_fast(
        item.node,
        InherentSize,
        req_axis,
        OptF64::from_opt(known_w),
        OptF64::from_opt(known_h),
        OptF64::from_opt(area_w),
        OptF64::from_opt(area_h),
        aw_fast,
        ah_fast,
        false,
        false,
        measure,
      )
      let raw = if is_inline { out.width } else { out.height }
      let clamped = flex_clamp_f64(raw, min_axis, max_axis)
      if clamped < pb_axis {
        pb_axis
      } else {
        clamped
      }
    }
  }
  border_box +
  grid_item_margins_sum(
    style,
    area_w,
    tree.calc_resolver,
    item.baseline_shim,
    is_inline,
  )
}

///|
fn grid_item_min_content_contrib(
  tree : LayoutTree,
  item : GridItemState,
  is_inline : Bool,
  other_tracks : Array[GridTrack],
  inner_w : Double?,
  inner_h : Double?,
  use_base_size : Bool,
  measure : (LayoutInput, NodeId, LeafContext?, LayoutStyle) -> LayoutOutput,
) -> Double {
  let cached = if is_inline { item.min_content_w } else { item.min_content_h }
  if cached.is_some() {
    return cached.get()
  }
  let v = grid_item_measure_contribution(
    tree,
    item,
    is_inline,
    MinContent,
    other_tracks,
    inner_w,
    inner_h,
    use_base_size,
    measure,
  )
  if is_inline {
    item.min_content_w = OptF64::some(v)
  } else {
    item.min_content_h = OptF64::some(v)
  }
  v
}

///|
fn grid_item_max_content_contrib(
  tree : LayoutTree,
  item : GridItemState,
  is_inline : Bool,
  other_tracks : Array[GridTrack],
  inner_w : Double?,
  inner_h : Double?,
  use_base_size : Bool,
  measure : (LayoutInput, NodeId, LeafContext?, LayoutStyle) -> LayoutOutput,
) -> Double {
  let cached = if is_inline { item.max_content_w } else { item.max_content_h }
  if cached.is_some() {
    return cached.get()
  }
  let v = grid_item_measure_contribution(
    tree,
    item,
    is_inline,
    MaxContent,
    other_tracks,
    inner_w,
    inner_h,
    use_base_size,
    measure,
  )
  if is_inline {
    item.max_content_w = OptF64::some(v)
  } else {
    item.max_content_h = OptF64::some(v)
  }
  v
}

///|
/// Whether the automatic minimum size is content-based (upstream
/// `use_content_based_minimum`): the item spans an auto-min track and either
/// spans a single track or no flexible track.
fn grid_item_use_content_based_minimum(
  item : GridItemState,
  is_inline : Bool,
  axis_tracks : Array[GridTrack],
  axis_parent : Double?,
) -> Bool {
  let (s_idx, e_idx) = item.idx_range(is_inline)
  let mut spanned_count = 0
  let mut spans_auto_min = false
  let mut spans_flex = false
  let mut i = s_idx
  while i < e_idx && i < axis_tracks.length() {
    let trk = axis_tracks[i]
    if trk.kind is Track {
      spanned_count = spanned_count + 1
      if grid_dim_behaves_as_auto(trk.min_fn, axis_parent) {
        spans_auto_min = true
      }
      if trk.is_flexible() {
        spans_flex = true
      }
    }
    i = i + 1
  }
  spans_auto_min && (spanned_count == 1 || !spans_flex)
}

///|
/// CSS Grid §6.6 Automatic Minimum Size & minimum contribution of a grid item.
fn grid_item_minimum_contrib(
  tree : LayoutTree,
  item : GridItemState,
  is_inline : Bool,
  axis_tracks : Array[GridTrack],
  other_tracks : Array[GridTrack],
  inner_w : Double?,
  inner_h : Double?,
  use_base_size : Bool,
  measure : (LayoutInput, NodeId, LeafContext?, LayoutStyle) -> LayoutOutput,
) -> Double {
  let cached = if is_inline { item.minimum_w } else { item.minimum_h }
  if cached.is_some() {
    return cached.get()
  }
  let style = tree.style(item.node)
  let (area_w, area_h) = grid_item_area_estimate(
    item, is_inline, other_tracks, inner_w, inner_h, use_base_size,
  )
  let (pb_w, pb_h) = resolve_padding_border_axes(
    style,
    area_w,
    tree.calc_resolver,
  )
  let (adj_w, adj_h) = resolve_box_sizing_adjustment(
    style,
    area_w,
    tree.calc_resolver,
  )
  let pb_axis = if is_inline { pb_w } else { pb_h }
  let adj_axis = if is_inline { adj_w } else { adj_h }
  let area_axis = if is_inline { area_w } else { area_h }
  let min_dim = if is_inline { style.min_width } else { style.min_height }
  let size_dim = if is_inline { style.width } else { style.height }
  let max_dim = if is_inline { style.max_width } else { style.max_height }
  let ov_axis = if is_inline { style.overflow_x } else { style.overflow_y }
  let margin_sum = grid_item_margins_sum(
    style,
    area_w,
    tree.calc_resolver,
    item.baseline_shim,
    is_inline,
  )
  // Queried-axis grid-area estimate (upstream `grid_area_size`): spanned axis
  // tracks (and internal gutters) estimated by definite max sizing function
  // in pass 1, or by base size on re-runs. A percentage minimum size against
  // an indefinite grid area resolves against zero (cyclic percentage).
  let axis_parent = if is_inline { inner_w } else { inner_h }
  let axis_estimate : Double? = {
    let (s_idx, e_idx) = item.idx_range(is_inline)
    let mut sum = 0.0
    let mut all_known = e_idx > s_idx
    let mut i = s_idx
    while i < e_idx && i < axis_tracks.length() {
      let trk = axis_tracks[i]
      let est = if use_base_size {
        Some(trk.base_size)
      } else {
        grid_dim_definite(trk.max_fn, axis_parent)
      }
      match est {
        Some(v) => sum = sum + v
        None => {
          all_known = false
          break
        }
      }
      i = i + 1
    }
    if all_known {
      Some(sum)
    } else {
      None
    }
  }
  let area_axis_eff = match area_axis {
    Some(v) => Some(v)
    None => axis_estimate
  }
  // Explicit definite min-size wins directly (plus box-sizing adjustment, floored by pb).
  let resolved_min = match flex_resolve_dimension(min_dim, area_axis_eff) {
    Some(v) => Some(v + adj_axis)
    None =>
      match min_dim {
        Percent(_) | Calc(_) => Some(adj_axis)
        _ => None
      }
  }
  let resolved_size = match flex_resolve_dimension(size_dim, area_axis_eff) {
    Some(v) => Some(v + adj_axis)
    None => None
  }
  let resolved_max = match flex_resolve_dimension(max_dim, area_axis_eff) {
    Some(v) => Some(v + adj_axis)
    None => None
  }
  let size_is_definite = match size_dim {
    Length(_) => true
    Percent(_) | Calc(_) => area_axis_eff is Some(_)
    _ => false
  }
  // A sizing-keyword preferred size (other than `stretch`) does not behave
  // as auto: its minimum contribution is its min-content contribution,
  // without the fixed-track clamp below (upstream `minimum_contribution`).
  let is_sizing_kw = match size_dim {
    MinContent
    | MaxContent
    | FitContent(_)
    | FitContentPercent(_)
    | FitContentKeyword => true
    _ => false
  }
  let contrib = if size_is_definite {
    let base = match resolved_size {
      Some(v) => v
      None => 0.0
    }
    let clamped = flex_clamp_f64(base, resolved_min, resolved_max)
    (if clamped < pb_axis { pb_axis } else { clamped }) + margin_sum
  } else if is_sizing_kw {
    grid_item_min_content_contrib(
      tree, item, is_inline, other_tracks, inner_w, inner_h, use_base_size, measure,
    )
  } else {
    match resolved_min {
      Some(mn) => (if mn < pb_axis { pb_axis } else { mn }) + margin_sum
      None =>
        // Auto minimum size: scroll containers have automatic minimum size 0 (floored by pb).
        if ov_axis.is_scroll_container() {
          pb_axis + margin_sum
        } else if !grid_item_use_content_based_minimum(
            item, is_inline, axis_tracks, axis_parent,
          ) {
          // Automatic minimum is zero unless the item spans an auto-min
          // track and (spans a single track or no flexible track).
          pb_axis + margin_sum
        } else {
          // Non-scroll container: min-content contribution clamped by spanned fixed max & item max-size.
          let mc = grid_item_min_content_contrib(
            tree, item, is_inline, other_tracks, inner_w, inner_h, use_base_size,
            measure,
          )
          let mut out = mc
          match resolved_max {
            Some(hi) => {
              let hi_m = hi + margin_sum
              if out > hi_m {
                out = hi_m
              }
            }
            None => ()
          }
          // Content-based minimum is clamped by the sum of fixed max track
          // sizing functions spanned (upstream `spanned_fixed_track_limit`):
          // `min(mc, max(limit, padding_border))` on the inner size, i.e.
          // `max(limit, pb + margins)` once margins/shim are added back.
          let floor_v = pb_axis + margin_sum
          let axis_inner = if is_inline { inner_w } else { inner_h }
          match
            grid_spanned_fixed_track_limit(
              item, is_inline, axis_tracks, axis_inner,
            ) {
            Some(limit) => {
              let clamped_limit = if limit < floor_v { floor_v } else { limit }
              if out > clamped_limit {
                out = clamped_limit
              }
            }
            None => ()
          }
          if out < floor_v {
            out = floor_v
          }
          out
        }
    }
  }
  if is_inline {
    item.minimum_w = OptF64::some(contrib)
  } else {
    item.minimum_h = OptF64::some(contrib)
  }
  contrib
}

///|
/// Strict definite value (`Length`/`Percent`/`Calc` only, upstream
/// `definite_value`): `fit-content` does not clamp the content-based minimum.
fn grid_dim_strict_definite(dim : Dimension, basis : Double?) -> Double? {
  match dim {
    Length(v) => Some(if v < 0.0 { 0.0 } else { v })
    Percent(p) =>
      match basis {
        Some(b) => Some(if p * b < 0.0 { 0.0 } else { p * b })
        None => None
      }
    Calc(id) =>
      match (basis, active_calc_resolver.val) {
        (Some(b), Some(f)) => {
          let v = f(id, b)
          Some(if v < 0.0 { 0.0 } else { v })
        }
        (Some(_), None) => Some(0.0)
        (None, _) => None
      }
    _ => None
  }
}

///|
/// Sum of strict-definite max track sizing functions across an item's spanned
/// range (if ALL spanned tracks have one), for the minimum-contribution clamp.
fn grid_spanned_fixed_track_limit(
  item : GridItemState,
  is_inline : Bool,
  axis_tracks : Array[GridTrack],
  axis_inner : Double?,
) -> Double? {
  let (s, e) = item.idx_range(is_inline)
  let mut sum = 0.0
  let mut i = s
  while i < e && i < axis_tracks.length() {
    match grid_dim_strict_definite(axis_tracks[i].max_fn, axis_inner) {
      Some(lim) => sum = sum + lim
      None => return None
    }
    i = i + 1
  }
  Some(sum)
}

///|
/// Sum of fixed max track sizing functions across an item's spanned range (if ALL spanned tracks have one).
fn grid_spanned_track_limit(
  item : GridItemState,
  is_inline : Bool,
  axis_tracks : Array[GridTrack],
  axis_inner : Double?,
) -> Double? {
  let (s, e) = item.idx_range(is_inline)
  let mut sum = 0.0
  let mut i = s
  while i < e && i < axis_tracks.length() {
    match grid_dim_definite_limit(axis_tracks[i].max_fn, axis_inner) {
      Some(lim) => sum = sum + lim
      None => return None
    }
    i = i + 1
  }
  Some(sum)
}
