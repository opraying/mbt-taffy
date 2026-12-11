/// - **Overlay**: c-procedural — Full CSS Grid container layout (`compute_grid_layout`, `compute_grid_layout_with_measure`), 2-pass track sizing, OOF collection, and scrollable overflow.

///|
/// Convert an OriginZero line to a track-vector index for absolutely
/// positioned items (upstream `try_into_track_vec_index`): lines outside the
/// final implicit grid are treated as `auto` (`None`).
fn grid_abs_line_to_vec_index(oz : Int32, counts : GridTrackCounts) -> Int32? {
  if oz < -counts.negative_implicit ||
    oz > counts.explicit + counts.positive_implicit {
    None
  } else {
    Some(2 * (oz + counts.negative_implicit))
  }
}

///|
/// Resolve an `OzAxisPair` for an absolutely positioned item (upstream
/// `resolve_absolutely_positioned_grid_tracks`): definite lines resolve
/// (equal lines become span 1, swapped lines sort), spans resolve against a
/// definite other edge, `auto` stays unresolved (`None`).
fn grid_abs_resolve_axis(
  pair : OzAxisPair,
  counts : GridTrackCounts,
) -> (Int32?, Int32?) {
  let (s_oz, e_oz) : (Int32?, Int32?) = match (pair.start, pair.end) {
    (OzLine(a), OzLine(b)) =>
      if a == b {
        (Some(a), Some(a + 1))
      } else if a < b {
        (Some(a), Some(b))
      } else {
        (Some(b), Some(a))
      }
    (OzLine(a), OzSpan(sp)) => (Some(a), Some(a + sp))
    (OzLine(a), OzAuto) => (Some(a), None)
    (OzSpan(sp), OzLine(b)) => (Some(b - sp), Some(b))
    (OzAuto, OzLine(b)) => (None, Some(b))
    _ => (None, None)
  }
  let s_vec = match s_oz {
    Some(v) => grid_abs_line_to_vec_index(v, counts)
    None => None
  }
  let e_vec = match e_oz {
    Some(v) => grid_abs_line_to_vec_index(v, counts)
    None => None
  }
  (s_vec, e_vec)
}

///|
/// Vec indices of the `Track` entries in an interleaved track array.
fn grid_track_entries(tracks : Array[GridTrack]) -> Array[Int32] {
  let entries : Array[Int32] = []
  for i in 0..<tracks.length() {
    if tracks[i].kind is Track {
      entries.push(i)
    }
  }
  entries
}

///|
/// Collapsed run `[start, end)` (track numbers) containing `tno`, if that
/// track is collapsed (upstream `absolute_track_edge` gutter-overlap rule).
fn grid_collapsed_run(
  tracks : Array[GridTrack],
  tno : Int32,
) -> (Int32, Int32)? {
  let entries = grid_track_entries(tracks)
  if tno < 0 || tno >= entries.length() {
    return None
  }
  if !tracks[entries[tno]].is_collapsed {
    return None
  }
  let mut rs = tno
  while rs > 0 && tracks[entries[rs - 1]].is_collapsed {
    rs = rs - 1
  }
  let mut re = tno + 1
  while re < entries.length() && tracks[entries[re]].is_collapsed {
    re = re + 1
  }
  Some((rs, re))
}

///|
/// Physical offset of a grid line used as a start edge (upstream
/// `line_as_start_edge`): the start of the track that follows the line.
/// A line inside a collapsed auto-fit run resolves to the start of the
/// first non-collapsed track after the run (collapsed gutters overlap,
/// so the shared gutter is excluded).
fn grid_line_as_start_edge(tracks : Array[GridTrack], index : Int32) -> Double {
  if index + 1 < tracks.length() && tracks[index + 1].kind is Track {
    let entries = grid_track_entries(tracks)
    let mut tno = -1
    for k in 0..<entries.length() {
      if entries[k] == index + 1 {
        tno = k
        break
      }
    }
    if tno >= 0 {
      match grid_collapsed_run(tracks, tno) {
        Some((_, re)) =>
          if re < entries.length() {
            return tracks[entries[re]].offset
          }
        None => ()
      }
    }
  }
  if index + 1 < tracks.length() {
    tracks[index + 1].offset
  } else {
    tracks[index].offset
  }
}

///|
/// Physical offset of a grid line used as an end edge (upstream
/// `line_as_end_edge`): the end of the track that precedes the line.
fn grid_line_as_end_edge(tracks : Array[GridTrack], index : Int32) -> Double {
  if index > 0 && index - 1 < tracks.length() && tracks[index - 1].kind is Track {
    let entries = grid_track_entries(tracks)
    let mut tno = -1
    for k in 0..<entries.length() {
      if entries[k] == index - 1 {
        tno = k
        break
      }
    }
    if tno >= 0 {
      match grid_collapsed_run(tracks, tno) {
        Some((rs, _)) =>
          if rs > 0 {
            let e = entries[rs - 1]
            return tracks[e].offset + tracks[e].base_size
          }
        None => ()
      }
    }
  }
  if index == 0 {
    if tracks.length() > 1 {
      tracks[1].offset
    } else {
      tracks[0].offset
    }
  } else {
    tracks[index].offset
  }
}

///|
/// RTL inline-start edge: physical right edge of the track that follows the
/// line (upstream `rtl_line_as_start_edge`).
fn grid_rtl_line_as_start_edge(
  tracks : Array[GridTrack],
  index : Int32,
) -> Double {
  if index + 1 < tracks.length() && tracks[index + 1].kind is Track {
    let entries = grid_track_entries(tracks)
    let mut tno = -1
    for k in 0..<entries.length() {
      if entries[k] == index + 1 {
        tno = k
        break
      }
    }
    if tno >= 0 {
      match grid_collapsed_run(tracks, tno) {
        Some((_, re)) =>
          if re < entries.length() && entries[re] > 0 {
            return tracks[entries[re] - 1].offset
          }
        None => ()
      }
    }
  }
  if tracks.length() > index + 1 {
    tracks[index].offset
  } else if index == 0 {
    tracks[0].offset
  } else {
    tracks[index - 1].offset
  }
}

///|
/// RTL inline-end edge: physical left edge of the track that precedes the
/// line (upstream `rtl_line_as_end_edge`).
fn grid_rtl_line_as_end_edge(
  tracks : Array[GridTrack],
  index : Int32,
) -> Double {
  if index > 0 && index - 1 < tracks.length() && tracks[index - 1].kind is Track {
    let entries = grid_track_entries(tracks)
    let mut tno = -1
    for k in 0..<entries.length() {
      if entries[k] == index - 1 {
        tno = k
        break
      }
    }
    if tno >= 0 {
      match grid_collapsed_run(tracks, tno) {
        Some((rs, _)) => if rs > 0 { return tracks[entries[rs - 1]].offset }
        None => ()
      }
    }
  }
  if index == 0 {
    tracks[0].offset
  } else {
    tracks[index - 1].offset
  }
}

///|
/// Re-resolve the static-position area of a hoisted absolutely positioned
/// descendant (one whose containing block is this grid container but which
/// is not a direct child) from its own `grid-column`/`grid-row` placement
/// (upstream `resolve_static_position_grid_area` applied to bubbled
/// candidates). Candidates without any definite grid line, and candidates
/// whose containing block is not this grid, pass through unchanged.
fn grid_adjust_hoisted_oof(
  tree : LayoutTree,
  container_style : LayoutStyle,
  cand : OofCandidate,
  columns : Array[GridTrack],
  rows : Array[GridTrack],
  final_col_counts : GridTrackCounts,
  final_row_counts : GridTrackCounts,
  explicit_cols : Int32,
  explicit_rows : Int32,
  is_rtl : Bool,
  width : Double,
  height : Double,
  bdr : Edges,
  gx : Double,
  gy : Double,
) -> OofCandidate {
  if !(cand.position == Absolute && container_style.position != Static) {
    return cand
  }
  let cs = tree.style(cand.node)
  let col_pair = grid_resolve_child_oz_axis(
    cs, container_style, explicit_cols, true,
  )
  let row_pair = grid_resolve_child_oz_axis(
    cs, container_style, explicit_rows, false,
  )
  let (cs_vec, ce_vec) = grid_abs_resolve_axis(col_pair, final_col_counts)
  let (rs_vec, re_vec) = grid_abs_resolve_axis(row_pair, final_row_counts)
  if cs_vec is None && ce_vec is None && rs_vec is None && re_vec is None {
    return cand
  }
  let area_left = if is_rtl {
    match ce_vec {
      Some(i) => grid_rtl_line_as_end_edge(columns, i)
      None => bdr.left + gx
    }
  } else {
    match cs_vec {
      Some(i) => grid_line_as_start_edge(columns, i)
      None => bdr.left
    }
  }
  let area_right = if is_rtl {
    match cs_vec {
      Some(i) => grid_rtl_line_as_start_edge(columns, i)
      None => width - bdr.right
    }
  } else {
    match ce_vec {
      Some(i) => grid_line_as_end_edge(columns, i)
      None => width - bdr.right - gx
    }
  }
  let area_top = match rs_vec {
    Some(i) => grid_line_as_start_edge(rows, i)
    None => bdr.top
  }
  let area_bottom = match re_vec {
    Some(i) => grid_line_as_end_edge(rows, i)
    None => height - bdr.bottom - gy
  }
  {
    ..cand,
    static_x_pos: {
      ..cand.static_x_pos,
      area_start: area_left,
      area_end: area_right,
    },
    static_y_pos: {
      ..cand.static_y_pos,
      area_start: area_top,
      area_end: area_bottom,
    },
  }
}

///|
/// Full CSS Grid Level 1 layout engine with custom leaf `measure` callback
/// (Taffy 0.16.0 `compute/grid/mod.rs` parity).
pub fn compute_grid_layout_with_measure(
  tree : LayoutTree,
  node : NodeId,
  inputs : LayoutInput,
  measure : (LayoutInput, NodeId, LeafContext?, LayoutStyle) -> LayoutOutput,
) -> LayoutOutput {
  let prev_calc = active_calc_resolver.val
  active_calc_resolver.val = tree.calc_resolver
  defer {
    active_calc_resolver.val = prev_calc
  }
  let style = tree.style(node)
  let is_rtl = style.writing_direction.is_rtl()
  let parent_w = match inputs.parent_width {
    Some(_) => inputs.parent_width
    None => grid_available_definite(inputs.available.width)
  }
  let parent_h = match inputs.parent_height {
    Some(_) => inputs.parent_height
    None => grid_available_definite(inputs.available.height)
  }
  let (pb_w, pb_h) = resolve_padding_border_axes(
    style,
    parent_w,
    tree.calc_resolver,
  )
  let (cbi_l, cbi_r, cbi_t, cbi_b) = resolve_content_box_inset(
    style,
    parent_w,
    tree.calc_resolver,
  )
  let cbi_w = cbi_l + cbi_r
  let cbi_h = cbi_t + cbi_b
  let (adj_w, adj_h) = resolve_box_sizing_adjustment(
    style,
    parent_w,
    tree.calc_resolver,
  )
  fn add_opt(v : Double?, d : Double) -> Double? {
    match v {
      // `x + 0.0` only differs from `x` for `-0.0`; reuse the box otherwise.
      Some(x) => if d == 0.0 && x != 0.0 { v } else { Some(x + d) }
      None => None
    }
  }
  fn sub_opt(v : Double?, d : Double) -> Double? {
    match v {
      Some(x) => Some(if x > d { x - d } else { 0.0 })
      None => None
    }
  }
  fn max_opt(v : Double?, floor_v : Double) -> Double? {
    match v {
      Some(x) => Some(if x < floor_v { floor_v } else { x })
      None => None
    }
  }
  let (min_w_ar, min_h_ar) = size_apply_aspect_ratio(
    flex_resolve_dimension(style.min_width, parent_w),
    flex_resolve_dimension(style.min_height, parent_h),
    style.aspect_ratio,
  )
  let (max_w_ar, max_h_ar) = size_apply_aspect_ratio(
    flex_resolve_dimension(style.max_width, parent_w),
    flex_resolve_dimension(style.max_height, parent_h),
    style.aspect_ratio,
  )
  let min_w = add_opt(min_w_ar, adj_w)
  let min_h = add_opt(min_h_ar, adj_h)
  let max_w = add_opt(max_w_ar, adj_w)
  let max_h = add_opt(max_h_ar, adj_h)
  let (pref_w, pref_h) = if inputs.sizing_mode == InherentSize {
    let (pw0, ph0) = size_apply_aspect_ratio(
      flex_resolve_dimension(style.width, parent_w),
      flex_resolve_dimension(style.height, parent_h),
      style.aspect_ratio,
    )
    (add_opt(pw0, adj_w), add_opt(ph0, adj_h))
  } else {
    (None, None)
  }
  let outer_w = max_opt(
    flex_clamp_size(
      match inputs.known_width {
        Some(_) => inputs.known_width
        None => pref_w
      },
      min_w,
      max_w,
    ),
    pb_w,
  )
  let outer_h = max_opt(
    flex_clamp_size(
      match inputs.known_height {
        Some(_) => inputs.known_height
        None => pref_h
      },
      min_h,
      max_h,
    ),
    pb_h,
  )
  // Short-circuit ComputeSize when outer size is already fully known.
  if inputs.run_mode == ComputeSize {
    match (outer_w, outer_h) {
      (Some(width), Some(height)) => return LayoutOutput::new(width~, height~)
      (Some(width), None) if inputs.axis == Horizontal =>
        return LayoutOutput::new(width~, height=0.0)
      _ => ()
    }
  }
  let inner_min_w = sub_opt(min_w, cbi_w)
  let inner_min_h = sub_opt(min_h, cbi_h)
  let inner_max_w = sub_opt(max_w, cbi_w)
  let inner_max_h = sub_opt(max_h, cbi_h)
  let mut inner_w = sub_opt(outer_w, cbi_w)
  let mut inner_h = sub_opt(outer_h, cbi_h)
  let col_gap = resolve_style_column_gap(style, inner_w, tree.calc_resolver)
  let row_gap = resolve_style_row_gap(style, inner_h, tree.calc_resolver)
  let avail_grid_w : AvailableSpace = match outer_w {
    Some(w) => Definite(if w > cbi_w { w - cbi_w } else { 0.0 })
    None =>
      match inputs.available.width {
        Definite(v) => {
          let c = flex_clamp_size(Some(v), min_w, max_w).unwrap()
          let f = if c < pb_w { pb_w } else { c }
          Definite(if f > cbi_w { f - cbi_w } else { 0.0 })
        }
        other => other
      }
  }
  let avail_grid_h : AvailableSpace = match outer_h {
    Some(h) => Definite(if h > cbi_h { h - cbi_h } else { 0.0 })
    None =>
      match inputs.available.height {
        Definite(v) => {
          let c = flex_clamp_size(Some(v), min_h, max_h).unwrap()
          let f = if c < pb_h { pb_h } else { c }
          Definite(if f > cbi_h { f - cbi_h } else { 0.0 })
        }
        other => other
      }
  }
  // 2. Resolve explicit grid sizes (including `repeat(auto-fill)` / `repeat(auto-fit)`).
  let af_w_outer = match outer_w {
    Some(_) => outer_w
    None =>
      match max_w {
        Some(_) => max_w
        None => min_w
      }
  }
  let af_h_outer = match outer_h {
    Some(_) => outer_h
    None =>
      match max_h {
        Some(_) => max_h
        None => min_h
      }
  }
  let af_w = sub_opt(
    max_opt(flex_clamp_size(af_w_outer, min_w, max_w), pb_w),
    cbi_w,
  )
  let af_h = sub_opt(
    max_opt(flex_clamp_size(af_h_outer, min_h, max_h), pb_h),
    cbi_h,
  )
  let (col_auto_reps, tpl_cols) = grid_compute_explicit_size(
    style.grid_template_columns,
    af_w,
    outer_w is Some(_) || max_w is Some(_),
    col_gap,
  )
  let (row_auto_reps, tpl_rows) = grid_compute_explicit_size(
    style.grid_template_rows,
    af_h,
    outer_h is Some(_) || max_h is Some(_),
    row_gap,
  )
  let mut explicit_cols = tpl_cols
  let mut explicit_rows = tpl_rows
  for a in style.grid_template_areas {
    if a.column_end > explicit_cols {
      explicit_cols = a.column_end
    }
    if a.row_end > explicit_rows {
      explicit_rows = a.row_end
    }
  }
  if explicit_cols > MAX_GRID_TRACKS {
    explicit_cols = MAX_GRID_TRACKS
  }
  if explicit_rows > MAX_GRID_TRACKS {
    explicit_rows = MAX_GRID_TRACKS
  }
  // 3. Collect in-flow grid items and resolve their OriginZero placements.
  let child_n = tree.child_count(node)
  // Pre-sized to the child count (upper bound of in-flow items).
  let items : Array[GridItemState] = Array(capacity=child_n)
  let oz_placements : Array[(OzAxisPair, OzAxisPair)] = Array(capacity=child_n)
  let mut order_i : UInt32 = 0U
  for ci in 0..<child_n {
    let child = tree.get_child_id(node, ci)
    let cs = tree.style(child)
    if cs.display == DisplayNone {
      if inputs.run_mode == PerformLayout {
        let _ = compute_hidden_layout(tree, child, measure)
      }
      continue
    }
    if grid_child_skips_auto_place(cs) {
      continue
    }
    let cp = grid_resolve_child_oz_axis(cs, style, explicit_cols, true)
    let rp = grid_resolve_child_oz_axis(cs, style, explicit_rows, false)
    oz_placements.push((cp, rp))
    items.push({
      node: child,
      source_order: order_i,
      col_start: 0,
      col_end: 1,
      row_start: 0,
      row_end: 1,
      col_idx_start: 0,
      col_idx_end: 0,
      row_idx_start: 0,
      row_idx_end: 0,
      crosses_flex_col: false,
      crosses_intrinsic_col: false,
      crosses_flex_row: false,
      crosses_intrinsic_row: false,
      align_self: match cs.align_self {
        Some(a) => a
        None => style.align_items
      },
      justify_self: match cs.justify_self {
        Some(j) => j
        None => style.justify_items
      },
      baseline: None,
      baseline_shim: 0.0,
      min_content_w: None,
      min_content_h: None,
      max_content_w: None,
      max_content_h: None,
      minimum_w: None,
      minimum_h: None,
      y_position: 0.0,
      oof_candidates: empty_oof_candidates,
    })
    order_i = order_i + 1U
  }
  // 4. Grid Item Placement (OriginZero + CellOccupancyMatrix).
  let (placed_rects, final_col_counts, final_row_counts, occ_mat) = grid_place_items_oz(
    explicit_cols,
    explicit_rows,
    oz_placements,
    style.grid_auto_flow,
  )
  for i in 0..<items.length() {
    let (cs, ce, rs, re) = placed_rects[i]
    let it = items[i]
    it.col_start = cs
    it.col_end = ce
    it.row_start = rs
    it.row_end = re
  }
  // 5. Initialize Tracks (explicit + implicit + auto-fit collapse).
  let columns = grid_initialize_tracks(
    final_col_counts,
    style.grid_template_columns,
    style.grid_auto_columns,
    match style.column_gap_dim {
      Some(d) => d
      None => Length(col_gap)
    },
    col_auto_reps,
    fn(ci) { occ_mat.column_is_occupied(ci) },
  )
  let rows = grid_initialize_tracks(
    final_row_counts,
    style.grid_template_rows,
    style.grid_auto_rows,
    match style.row_gap_dim {
      Some(d) => d
      None => Length(row_gap)
    },
    row_auto_reps,
    fn(ri) { occ_mat.row_is_occupied(ri) },
  )
  grid_resolve_item_indexes(
    items, final_col_counts, final_row_counts, columns, rows,
  )
  let mut has_baseline_item = false
  for item in items {
    if item.participates_in_baseline(tree.style(item.node)) {
      has_baseline_item = true
      break
    }
  }
  // 6. Track Sizing (Inline -> Block).
  let justify_content = style.justify_content
  let align_content = style.align_content
  grid_track_sizing_algorithm(
    tree, true, inner_min_w, inner_max_w, justify_content, avail_grid_w, inner_w,
    inner_h, columns, rows, items, false, has_baseline_item, measure,
  )
  let mut col_sum = 0.0
  for trk in columns {
    col_sum = col_sum + trk.base_size
  }
  if inner_w is None {
    inner_w = Some(col_sum)
  }
  if inputs.run_mode == ComputeSize && inputs.axis == Horizontal {
    let w = flex_clamp_size(Some(col_sum + cbi_w), min_w, max_w).unwrap()
    return LayoutOutput::new(width=if w < pb_w { pb_w } else { w }, height=0.0)
  }
  grid_track_sizing_algorithm(
    tree, false, inner_min_h, inner_max_h, align_content, avail_grid_h, inner_w,
    inner_h, rows, columns, items, true, false, measure,
  )
  let mut row_sum = 0.0
  for trk in rows {
    row_sum = row_sum + trk.base_size
  }
  let mut width = match outer_w {
    Some(v) => v
    None => {
      let c = flex_clamp_size(Some(col_sum + cbi_w), min_w, max_w).unwrap()
      if c < pb_w {
        pb_w
      } else {
        c
      }
    }
  }
  let mut height = match outer_h {
    Some(v) => v
    None => {
      let c = flex_clamp_size(Some(row_sum + cbi_h), min_h, max_h).unwrap()
      if c < pb_h {
        pb_h
      } else {
        c
      }
    }
  }
  if inputs.run_mode == ComputeSize {
    return LayoutOutput::new(width~, height~)
  }
  let mut content_w = if width > cbi_w { width - cbi_w } else { 0.0 }
  let mut content_h = if height > cbi_h { height - cbi_h } else { 0.0 }
  inner_w = Some(content_w)
  inner_h = Some(content_h)
  // Re-run pass when container was initially indefinite and tracks use percentages
  // (CSS Grid §11.1: resolve percentage tracks against pass-1 container size without changing container size).
  let mut has_pct_col = false
  for t in columns {
    if t.uses_percentage() {
      has_pct_col = true
      break
    }
  }
  let mut has_pct_row = false
  for t in rows {
    if t.uses_percentage() {
      has_pct_row = true
      break
    }
  }
  // Flexible tracks in an indefinite axis are re-resolved against the
  // pass-1 container size as definite space (Chrome/taffy two-pass
  // behaviour): e.g. a lone `0.5fr` row whose content is 100px tall gives
  // a 50px-tall container in pass 1, and the definite re-run then sizes
  // the track to `0.5 * 50 = 25px` (`find_size_of_fr` clamps the flex
  // factor sum at 1), leaving the remaining free space undistributed.
  let mut has_flex_col = false
  for t in columns {
    if t.kind is Track && t.is_flexible() {
      has_flex_col = true
      break
    }
  }
  let mut has_flex_row = false
  for t in rows {
    if t.kind is Track && t.is_flexible() {
      has_flex_row = true
      break
    }
  }
  let flex_col_rerun = outer_w is None &&
    has_flex_col &&
    !(avail_grid_w == MinContent)
  let flex_row_rerun = outer_h is None &&
    has_flex_row &&
    !(avail_grid_h == MinContent)
  // A growing flex item in a flex container whose main size was indefinite
  // on entry (but clamped definite, e.g. by `min-height`) is laid out with
  // no known main size: the container's definite inner main size arrives
  // only as `parent_*`. When this grid is such an item, re-resolve its
  // main-axis flexible/percentage tracks against that definite size
  // (the flex parent assigns the final main size regardless of the
  // pass-1 track sum, which acts only as the intrinsic estimate).
  let flex_basis_w : Double? = if outer_w is None &&
    style.flex_grow > 0.0 &&
    !(avail_grid_w == MinContent) {
    match tree.parent(node) {
      Some(par) => {
        let ps = tree.style(par)
        if ps.display == Flex && ps.flex_direction.is_row() {
          match parent_w {
            Some(pw) => {
              let m = resolve_style_margin(style, Some(pw), tree.calc_resolver)
              let mv = (if style.margin_auto.left { 0.0 } else { m.left }) +
                (if style.margin_auto.right { 0.0 } else { m.right })
              let v = pw - mv - cbi_w
              Some(if v > 0.0 { v } else { 0.0 })
            }
            None => None
          }
        } else {
          None
        }
      }
      None => None
    }
  } else {
    None
  }
  let flex_basis_h : Double? = if outer_h is None &&
    style.flex_grow > 0.0 &&
    !(avail_grid_h == MinContent) {
    match tree.parent(node) {
      Some(par) => {
        let ps = tree.style(par)
        if ps.display == Flex && !ps.flex_direction.is_row() {
          match parent_h {
            Some(ph) => {
              let m = resolve_style_margin(style, parent_w, tree.calc_resolver)
              let mv = (if style.margin_auto.top { 0.0 } else { m.top }) +
                (if style.margin_auto.bottom { 0.0 } else { m.bottom })
              let v = ph - mv - cbi_h
              Some(if v > 0.0 { v } else { 0.0 })
            }
            None => None
          }
        } else {
          None
        }
      }
      None => None
    }
  } else {
    None
  }
  let rerun_avail_w : AvailableSpace = match flex_basis_w {
    Some(v) => Definite(v)
    None => if flex_col_rerun { Definite(content_w) } else { avail_grid_w }
  }
  let rerun_avail_h : AvailableSpace = match flex_basis_h {
    Some(v) => Definite(v)
    None => if flex_row_rerun { Definite(content_h) } else { avail_grid_h }
  }
  let rerun_inner_w : Double? = match flex_basis_w {
    Some(v) => Some(v)
    None => inner_w
  }
  let rerun_inner_h : Double? = match flex_basis_h {
    Some(v) => Some(v)
    None => inner_h
  }
  // Upstream re-run logic: percentage-track re-runs (above) plus intrinsic
  // re-runs when an item's min-content contribution in the other axis changes
  // after the first two passes sized both axes (e.g. percentage-height items
  // contributing to an auto column via aspect-ratio transfer).
  let mut rerun_col = outer_w is None && (has_pct_col || flex_col_rerun)
  let mut intrinsic_col_changed = false
  if !rerun_col {
    for it in items {
      if !it.crosses_intrinsic_col {
        continue
      }
      let old_w = it.min_content_w
      it.min_content_w = None
      let new_w = grid_item_min_content_contrib(
        tree, it, true, rows, inner_w, inner_h, true, measure,
      )
      // Only a previously-cached contribution that actually changed counts:
      // definite-size items never populate the min-content cache in pass 1.
      match old_w {
        Some(o) => if new_w != o { intrinsic_col_changed = true }
        None => ()
      }
      it.max_content_w = None
      it.minimum_w = None
    }
    rerun_col = intrinsic_col_changed
  } else {
    for it in items {
      it.min_content_w = None
      it.max_content_w = None
      it.minimum_w = None
    }
  }
  let mut rerun_row = outer_h is None && (has_pct_row || flex_row_rerun)
  if rerun_row {
    for it in items {
      it.min_content_h = None
      it.max_content_h = None
      it.minimum_h = None
    }
  }
  if rerun_col {
    grid_track_sizing_algorithm(
      tree, true, inner_min_w, inner_max_w, justify_content, rerun_avail_w, rerun_inner_w,
      rerun_inner_h, columns, rows, items, true, has_baseline_item, measure,
    )
  }
  let mut intrinsic_row_changed = false
  if rerun_col && !rerun_row {
    for it in items {
      if !it.crosses_intrinsic_row {
        continue
      }
      let old_h = it.min_content_h
      it.min_content_h = None
      let new_h = grid_item_min_content_contrib(
        tree, it, false, columns, inner_w, inner_h, true, measure,
      )
      match old_h {
        Some(o) => if new_h != o { intrinsic_row_changed = true }
        None => ()
      }
      it.max_content_h = None
      it.minimum_h = None
    }
    rerun_row = intrinsic_row_changed
  }
  if rerun_row {
    grid_track_sizing_algorithm(
      tree, false, inner_min_h, inner_max_h, align_content, rerun_avail_h, rerun_inner_w,
      rerun_inner_h, rows, columns, items, true, false, measure,
    )
  }
  if intrinsic_col_changed && !has_pct_col {
    let mut final_col_sum = 0.0
    for trk in columns {
      final_col_sum = final_col_sum + trk.base_size
    }
    width = match outer_w {
      Some(v) => v
      None => {
        let c = flex_clamp_size(Some(final_col_sum + cbi_w), min_w, max_w).unwrap()
        if c < pb_w {
          pb_w
        } else {
          c
        }
      }
    }
  }
  if intrinsic_row_changed && !has_pct_row {
    let mut final_row_sum = 0.0
    for trk in rows {
      final_row_sum = final_row_sum + trk.base_size
    }
    height = match outer_h {
      Some(v) => v
      None => {
        let c = flex_clamp_size(Some(final_row_sum + cbi_h), min_h, max_h).unwrap()
        if c < pb_h {
          pb_h
        } else {
          c
        }
      }
    }
  }
  ignore(content_w)
  ignore(content_h)
  content_w = if width > cbi_w { width - cbi_w } else { 0.0 }
  content_h = if height > cbi_h { height - cbi_h } else { 0.0 }
  inner_w = Some(content_w)
  inner_h = Some(content_h)
  ignore(content_w)
  ignore(content_h)
  content_w = if width > cbi_w { width - cbi_w } else { 0.0 }
  content_h = if height > cbi_h { height - cbi_h } else { 0.0 }
  // 7. Align tracks inside container content box. The inline scrollbar
  // gutter used for the alignment origin is clamped to the inline size
  // without scrollbar (upstream `inline_scrollbar_gutter_for_alignment`).
  let (gx0, _) = style_scrollbar_gutter(style)
  let gx_align = if is_rtl {
    let inline_without_sb = if width > pb_w { width - pb_w } else { 0.0 }
    if gx0 < inline_without_sb {
      gx0
    } else {
      inline_without_sb
    }
  } else {
    0.0
  }
  let origin_l = cbi_l - (if is_rtl { gx0 } else { 0.0 }) + gx_align
  grid_align_interleaved_tracks(
    content_w, origin_l, columns, justify_content, is_rtl,
  )
  grid_align_interleaved_tracks(content_h, cbi_t, rows, align_content, false)
  // 8. Position & lay out items + accumulate scrollable overflow.
  let (gx, gy) = style_scrollbar_gutter(style)
  let is_sc = style.overflow_x.is_scroll_container() ||
    style.overflow_y.is_scroll_container()
  let bdr = resolve_style_border(style, parent_w, tree.calc_resolver)
  let pad = resolve_style_padding(style, parent_w, tree.calc_resolver)
  let pb_inset_l = bdr.left + (if is_rtl { gx } else { 0.0 })
  let pb_inset_t = bdr.top
  let client_w = if width - bdr.horizontal() - gx > 0.0 {
    width - bdr.horizontal() - gx
  } else {
    0.0
  }
  let client_h = if height - bdr.vertical() - gy > 0.0 {
    height - bdr.vertical() - gy
  } else {
    0.0
  }
  let ov_container : ScrollableOverflowContainer = {
    parent_is_scroll_container: is_sc,
    parent_width: client_w,
    parent_height: client_h,
    reversed_x: is_rtl,
    reversed_y: false,
    padding: pad,
  }
  let mut ov_rect = OverflowRect::zero()
  let mut oof_list : Array[OofCandidate] = empty_oof_candidates
  let no_direct_oof = items.length() == child_n
  for item in items {
    let cs_idx = item.col_idx_start
    let ce_idx = item.col_idx_end
    let rs_idx = item.row_idx_start
    let re_idx = item.row_idx_end
    let area_left = if is_rtl {
      if ce_idx > 0 {
        columns[ce_idx - 1].offset
      } else {
        columns[0].offset
      }
    } else if cs_idx + 1 < columns.length() {
      columns[cs_idx + 1].offset
    } else {
      columns[cs_idx].offset
    }
    let area_right = if is_rtl {
      if cs_idx + 1 < columns.length() {
        columns[cs_idx + 1].offset + columns[cs_idx + 1].base_size
      } else {
        columns[cs_idx].offset + columns[cs_idx].base_size
      }
    } else if ce_idx > 0 {
      columns[ce_idx - 1].offset + columns[ce_idx - 1].base_size
    } else {
      columns[0].offset
    }
    let area_top = if rs_idx + 1 < rows.length() {
      rows[rs_idx + 1].offset
    } else {
      rows[rs_idx].offset
    }
    let area_bottom = if re_idx > 0 {
      rows[re_idx - 1].offset + rows[re_idx - 1].base_size
    } else {
      rows[0].offset
    }
    let aw = if area_right > area_left { area_right - area_left } else { 0.0 }
    let ah = if area_bottom > area_top { area_bottom - area_top } else { 0.0 }
    let contrib = grid_align_and_position_item_full(
      tree, item, area_left, area_top, aw, ah, is_rtl, pb_inset_l, pb_inset_t, ov_container,
      measure,
    )
    ov_rect = ov_rect.union(contrib)
    if no_direct_oof && !item.oof_candidates.is_empty() {
      if oof_list.is_empty() {
        oof_list = []
      }
      for c in item.oof_candidates {
        oof_list.push(
          grid_adjust_hoisted_oof(
            tree, style, c, columns, rows, final_col_counts, final_row_counts, explicit_cols,
            explicit_rows, is_rtl, width, height, bdr, gx, gy,
          ),
        )
      }
    }
  }
  // Collect OOF candidates (direct OOF children + bubbled from items).
  if !no_direct_oof {
    let mut item_cursor = 0
    for ci in 0..<child_n {
      let child = tree.get_child_id(node, ci)
      let cs = tree.style(child)
      if cs.display == DisplayNone {
        continue
      }
      if cs.position.is_out_of_flow() {
        // Upstream `AxisStaticPosition::from_alignment`: resolve
        // self-start/self-end against the item's own direction (inline axis
        // only), then map the keyword to a physical edge: Center stays,
        // End/FlexEnd flip in RTL, everything else is logical-start.
        let justify_raw = match cs.justify_self {
          Some(j) => j
          None => style.justify_items
        }
        let align_raw = match cs.align_self {
          Some(a) => a
          None => style.align_items
        }
        let item_rtl = cs.writing_direction.is_rtl()
        let justify_kw = match justify_raw.keyword() {
          SelfStart =>
            if item_rtl != is_rtl {
              AlignItems::End
            } else {
              AlignItems::Start
            }
          SelfEnd =>
            if item_rtl != is_rtl {
              AlignItems::Start
            } else {
              AlignItems::End
            }
          other => other
        }
        let sp_x_edge : AxisStaticEdge = match justify_kw {
          Center => Center
          End | FlexEnd => if is_rtl { Start } else { End }
          _ => if is_rtl { End } else { Start }
        }
        let align_kw = match align_raw.keyword() {
          SelfStart => AlignItems::Start
          SelfEnd => AlignItems::End
          other => other
        }
        let sp_y_edge : AxisStaticEdge = match align_kw {
          Center => Center
          End | FlexEnd => End
          _ => Start
        }
        if oof_list.is_empty() {
          oof_list = []
        }
        let cs_margin = resolve_style_margin(
          cs,
          Some(content_w),
          tree.calc_resolver,
        )
        // Static-position rectangle (upstream
        // `resolve_static_position_grid_area`): when this grid is the child's
        // containing block (positioned container, absolute child), the area
        // is the child's grid area bounded by the padding box on `auto`
        // sides; otherwise it is the grid's content box.
        let (area_l, area_r, area_t, area_b) = if cs.position == Absolute &&
          style.position != Static {
          let col_pair = grid_resolve_child_oz_axis(
            cs, style, explicit_cols, true,
          )
          let row_pair = grid_resolve_child_oz_axis(
            cs, style, explicit_rows, false,
          )
          let (cs_vec, ce_vec) = grid_abs_resolve_axis(
            col_pair, final_col_counts,
          )
          let (rs_vec, re_vec) = grid_abs_resolve_axis(
            row_pair, final_row_counts,
          )
          let area_left = if is_rtl {
            match ce_vec {
              Some(i) => grid_rtl_line_as_end_edge(columns, i)
              None => bdr.left + gx
            }
          } else {
            match cs_vec {
              Some(i) => grid_line_as_start_edge(columns, i)
              None => bdr.left
            }
          }
          let area_right = if is_rtl {
            match cs_vec {
              Some(i) => grid_rtl_line_as_start_edge(columns, i)
              None => width - bdr.right
            }
          } else {
            match ce_vec {
              Some(i) => grid_line_as_end_edge(columns, i)
              None => width - bdr.right - gx
            }
          }
          let area_top = match rs_vec {
            Some(i) => grid_line_as_start_edge(rows, i)
            None => bdr.top
          }
          let area_bottom = match re_vec {
            Some(i) => grid_line_as_end_edge(rows, i)
            None => height - bdr.bottom - gy
          }
          (area_left, area_right, area_top, area_bottom)
        } else {
          (cbi_l, width - cbi_r, cbi_t, height - cbi_b)
        }
        oof_list.push({
          node: child,
          position: cs.position,
          static_x: cbi_l +
          (if cs.margin_auto.left { 0.0 } else { cs_margin.left }),
          static_y: cbi_t +
          (if cs.margin_auto.top { 0.0 } else { cs_margin.top }),
          static_x_pos: AxisStaticPosition::new(
            area_start=area_l,
            area_end=area_r,
            edge=sp_x_edge,
            safe=justify_raw.is_safe(),
          ),
          static_y_pos: AxisStaticPosition::new(
            area_start=area_t,
            area_end=area_b,
            edge=sp_y_edge,
            safe=align_raw.is_safe(),
          ),
          avoid_left: None,
          avoid_right: None,
        })
      } else if item_cursor < items.length() && items[item_cursor].node == child {
        let item_oofs = items[item_cursor].oof_candidates
        if !item_oofs.is_empty() {
          if oof_list.is_empty() {
            oof_list = []
          }
          for c in item_oofs {
            oof_list.push(
              grid_adjust_hoisted_oof(
                tree, style, c, columns, rows, final_col_counts, final_row_counts,
                explicit_cols, explicit_rows, is_rtl, width, height, bdr, gx, gy,
              ),
            )
          }
        }
        item_cursor = item_cursor + 1
      }
    }
  }
  let (final_ov, scroll_cw, scroll_ch) = finalize_scrollable_overflow(
    ov_rect, client_w, client_h, is_rtl, false, is_sc,
  )
  let gclip : ClipRect? = if layout_style_clips(style) {
    Some({ x: 0.0, y: 0.0, w: width, h: height, })
  } else {
    None
  }
  tree.set_detailed(
    node,
    DetailedGrid({
      columns: detailed_tracks_from_grid_tracks(
        final_col_counts,
        columns,
        style.grid_template_column_names,
      ),
      rows: detailed_tracks_from_grid_tracks(
        final_row_counts,
        rows,
        style.grid_template_row_names,
      ),
      areas: style.grid_template_areas,
    }),
  )
  tree.set_unrounded_layout(node, {
    order: 0U,
    z_index: style.z_index,
    x: 0.0,
    y: 0.0,
    width,
    height,
    content_width: scroll_cw,
    content_height: scroll_ch,
    clip: gclip,
  })
  // Grid container first baseline (CSS Grid §10.6): first row baseline participant, else first item.
  let mut grid_baseline : Double? = None
  if items.length() > 0 {
    let mut min_row = items[0].row_start
    for it in items {
      if it.row_start < min_row {
        min_row = it.row_start
      }
    }
    for it in items {
      if it.row_start == min_row &&
        it.participates_in_baseline(tree.style(it.node)) {
        match it.baseline {
          Some(b) => {
            grid_baseline = Some(it.y_position + b)
            break
          }
          None => ()
        }
      }
    }
    if grid_baseline is None {
      for it in items {
        if it.row_start == min_row {
          match it.baseline {
            Some(b) => {
              grid_baseline = Some(it.y_position + b)
              break
            }
            None => ()
          }
        }
      }
    }
  }
  layout_output_box(
    width,
    height,
    grid_baseline,
    final_ov.left,
    final_ov.top,
    final_ov.right,
    final_ov.bottom,
    scroll_cw,
    scroll_ch,
    oof_list,
  )
}

///|
/// CSS Grid layout entry point using [`default_leaf_measure`].
pub fn compute_grid_layout(
  tree : LayoutTree,
  node : NodeId,
  inputs : LayoutInput,
) -> LayoutOutput {
  compute_grid_layout_with_measure(tree, node, inputs, default_leaf_measure)
}
