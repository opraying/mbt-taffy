/// - **Overlay**: c-procedural — Full CSS Grid container layout (`compute_grid_layout`, `compute_grid_layout_with_measure`), 2-pass track sizing, OOF collection, and scrollable overflow.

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
    col_gap,
    col_auto_reps,
    fn(ci) { occ_mat.column_is_occupied(ci) },
  )
  let rows = grid_initialize_tracks(
    final_row_counts,
    style.grid_template_rows,
    style.grid_auto_rows,
    row_gap,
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
  let width = match outer_w {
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
  let height = match outer_h {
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
  if outer_w is None && has_pct_col {
    for it in items {
      it.min_content_w = None
      it.max_content_w = None
      it.minimum_w = None
    }
    grid_track_sizing_algorithm(
      tree, true, inner_min_w, inner_max_w, justify_content, avail_grid_w, inner_w,
      inner_h, columns, rows, items, true, has_baseline_item, measure,
    )
  }
  if outer_h is None && has_pct_row {
    for it in items {
      it.min_content_h = None
      it.max_content_h = None
      it.minimum_h = None
    }
    grid_track_sizing_algorithm(
      tree, false, inner_min_h, inner_max_h, align_content, avail_grid_h, inner_w,
      inner_h, rows, columns, items, true, false, measure,
    )
  }
  ignore(content_w)
  ignore(content_h)
  content_w = if width > cbi_w { width - cbi_w } else { 0.0 }
  content_h = if height > cbi_h { height - cbi_h } else { 0.0 }
  // 7. Align tracks inside container content box.
  grid_align_interleaved_tracks(
    content_w, cbi_l, columns, justify_content, is_rtl,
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
        oof_list.push(c)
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
        let sp_x_edge : AxisStaticEdge = match
          (match cs.justify_self {
            Some(j) => j
            None => style.justify_items
          }) {
          Center => Center
          FlexEnd => if is_rtl { Start } else { End }
          _ => if is_rtl { End } else { Start }
        }
        let sp_y_edge : AxisStaticEdge = match
          (match cs.align_self {
            Some(a) => a
            None => style.align_items
          }) {
          Center => Center
          FlexEnd => End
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
        oof_list.push({
          node: child,
          position: cs.position,
          static_x: cbi_l +
          (if cs.margin_auto.left { 0.0 } else { cs_margin.left }),
          static_y: cbi_t +
          (if cs.margin_auto.top { 0.0 } else { cs_margin.top }),
          static_x_pos: AxisStaticPosition::new(
            area_start=cbi_l,
            area_end=width - cbi_r,
            edge=sp_x_edge,
          ),
          static_y_pos: AxisStaticPosition::new(
            area_start=cbi_t,
            area_end=height - cbi_b,
            edge=sp_y_edge,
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
            oof_list.push(c)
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
