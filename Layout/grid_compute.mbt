/// - **Overlay**: c-procedural — CSS Grid track sizing, alignment (`grid_align_tracks`), item placement, and `compute_grid_layout`.

///|
/// Max preferred contribution per Auto track under row-major auto-place.
/// Non-Auto slots stay 0; empty Auto → 0. Single-track (span=1) items feed
/// their track directly.
fn grid_auto_track_preferred_sizes(
  tree : LayoutTree,
  node : NodeId,
  cols : Array[GridTrackSize],
  rows : Array[GridTrackSize],
  parent_w : Double?,
  parent_h : Double?,
) -> (Array[Double], Array[Double]) {
  let col_n = cols.length()
  let row_n = rows.length()
  let col_pref : Array[Double] = Array::make(col_n, 0.0)
  let row_pref : Array[Double] = Array::make(row_n, 0.0)
  if col_n == 0 || row_n == 0 {
    return (col_pref, row_pref)
  }
  let (placements, _) = grid_auto_place_items(tree, node, col_n, row_n)
  for item in placements {
    let (child, col, row, cs, rs) = item
    let need_col = cs == 1 &&
      (match cols[col] {
        Simple(Auto) => true
        Simple(Length(_) | Percent(_) | Fr(_)) | MinMax(_, _) => false
      })
    let need_row = rs == 1 &&
      (match rows[row] {
        Simple(Auto) => true
        Simple(Length(_) | Percent(_) | Fr(_)) | MinMax(_, _) => false
      })
    if need_col || need_row {
      let (pw, ph) = grid_item_preferred(tree, child, parent_w, parent_h)
      if need_col && pw > col_pref[col] {
        col_pref[col] = pw
      }
      if need_row && ph > row_pref[row] {
        row_pref[row] = ph
      }
    }
  }
  (col_pref, row_pref)
}

///|
/// Replace Auto tracks with Length(preferred); other tracks unchanged.
fn grid_tracks_resolve_auto(
  tracks : Array[GridTrackSize],
  auto_pref : Array[Double],
) -> Array[GridTrackSize] {
  let out : Array[GridTrackSize] = []
  for i in 0..<tracks.length() {
    match tracks[i] {
      Simple(Auto) => out.push(Simple(Length(auto_pref[i])))
      Simple(Length(v)) => out.push(Simple(Length(v)))
      Simple(Percent(v)) => out.push(Simple(Percent(v)))
      Simple(Fr(v)) => out.push(Simple(Fr(v)))
      MinMax(min_d, max_d) => out.push(MinMax(min_d, max_d))
    }
  }
  out
}

///|
/// Prefer known/styled outer, else Length-track sum + inter-track gaps +
/// padding when that axis has only Length tracks (no Percent / Fr — those
/// need a definite content box or free-space pass), else available/pad
/// fallback. When any Fr is present, do not invent an fr intrinsic: fall
/// back to known → available → pad.
fn grid_axis_size_with_tracks(
  known : Double?,
  available : Double?,
  pad : Double,
  tracks : Array[GridTrackSize],
  gap : Double,
) -> Double {
  match known {
    Some(v) => v
    None =>
      if tracks.length() > 0 && grid_tracks_any_fr(tracks) {
        grid_fallback_axis(None, available, pad)
      } else if tracks.length() > 0 && !grid_tracks_any_percent(tracks) {
        grid_sum_length_tracks(tracks) +
        flex_sum_axis_gaps(gap, tracks.length()) +
        pad
      } else {
        grid_fallback_axis(None, available, pad)
      }
  }
}

///|
/// Content-box size for percent / fr track resolution: outer − pad, floored at 0.
fn grid_content_basis(outer : Double, pad : Double) -> Double {
  let inner = outer - pad
  if inner < 0.0 {
    0.0
  } else {
    inner
  }
}

///|
/// Build per-track origin offsets and sizes from Length / Percent / Fr /
/// minmax templates. Length fixed; Percent → basis×p; Fr shares remaining
/// space after fixed + gap when `basis` is Some.
///
/// `minmax(min, max)` lite:
/// - both fixed (Length/Percent): base = min_px; cap = max(min,max); Stretch
///   later clamps via `grid_clamp_track_sizes`
/// - `minmax(min, Fr)`: base contributes min_px to fixed_sum; Fr grows above
///   the floor (`size = min + fr_share`)
/// - if max < min, max is floored by min (CSS)
///
/// Remaining < 0 or zero fr weight → Fr tracks get 0 (minmax-fr keeps floor).
/// Without a definite basis, Fr resolves to 0. Offsets insert `gap` between
/// consecutive tracks (taffy gutter-lite; uniform both axes).
fn grid_track_offsets_sizes(
  tracks : Array[GridTrackSize],
  origin : Double,
  basis : Double?,
  gap : Double,
) -> (Array[Double], Array[Double]) {
  let n = tracks.length()
  let sizes : Array[Double] = Array::make(n, 0.0)
  // Cap for non-fr minmax (None = no ceil). Applied after fr + returned for
  // Stretch clamp in place.
  let caps : Array[Double?] = Array::make(n, None)
  let mut fixed_sum = 0.0
  let mut fr_total = 0.0
  // Floor stored for minmax(_, Fr) so fr pass can do min + share.
  let fr_floors : Array[Double] = Array::make(n, 0.0)
  let is_minmax_fr : Array[Bool] = Array::make(n, false)
  for i in 0..<n {
    match tracks[i] {
      Simple(Length(v)) => {
        sizes[i] = v
        fixed_sum = fixed_sum + v
      }
      Simple(Percent(p)) =>
        match basis {
          Some(b) => {
            let v = p * b
            sizes[i] = v
            fixed_sum = fixed_sum + v
          }
          None => sizes[i] = 0.0
        }
      Simple(Fr(f)) => {
        sizes[i] = 0.0
        fr_total = fr_total + f
      }
      Simple(Auto) => sizes[i] = 0.0
      MinMax(min_d, max_d) => {
        let min_px = grid_minmax_min_px(min_d, basis)
        match max_d {
          Fr(f) => {
            sizes[i] = min_px
            fixed_sum = fixed_sum + min_px
            fr_floors[i] = min_px
            is_minmax_fr[i] = true
            fr_total = fr_total + f
          }
          Auto | Length(_) | Percent(_) => {
            let max_opt = grid_minmax_max_px(max_d, basis)
            let hi = match max_opt {
              Some(m) => grid_minmax_floor_max(min_px, m)
              // Auto max → treat as fixed at min (no free growth beyond stretch cap)
              None => min_px
            }
            sizes[i] = min_px
            fixed_sum = fixed_sum + min_px
            caps[i] = Some(hi)
          }
        }
      }
    }
  }
  let gap_total = flex_sum_axis_gaps(gap, n)
  match basis {
    Some(b) => {
      let remaining = b - fixed_sum - gap_total
      let free = if remaining < 0.0 { 0.0 } else { remaining }
      if fr_total > 0.0 {
        let fr_unit = free / fr_total
        for i in 0..<n {
          match tracks[i] {
            Simple(Fr(f)) => sizes[i] = f * fr_unit
            MinMax(_, Fr(f)) =>
              if is_minmax_fr[i] {
                sizes[i] = fr_floors[i] + f * fr_unit
              }
            Simple(Auto | Length(_) | Percent(_)) => ()
            MinMax(_, Auto | Length(_) | Percent(_)) => ()
          }
        }
      }
    }
    None => ()
  }
  // Ceil non-fr minmax after preferred/fr assignment.
  for i in 0..<n {
    match caps[i] {
      Some(hi) => if sizes[i] > hi { sizes[i] = hi }
      None => ()
    }
  }
  let offsets : Array[Double] = Array::make(n, 0.0)
  let mut cursor = origin
  for i in 0..<n {
    offsets[i] = cursor
    cursor = cursor + sizes[i]
    if i + 1 < n {
      cursor = cursor + gap
    }
  }
  (offsets, sizes)
}

///|
/// Clamp track sizes to minmax ceilings after Stretch growth.
/// `tracks` + definite `basis` re-derive caps; non-minmax tracks untouched.
fn grid_clamp_track_sizes_in_place(
  tracks : ArrayView[GridTrackSize],
  sizes : Array[Double],
  basis : Double?,
) -> Unit {
  let n = tracks.length()
  let mut i = 0
  while i < n && i < sizes.length() {
    match tracks[i] {
      MinMax(min_d, max_d) =>
        match max_d {
          Fr(_) => {
            // Floor only — fr max is unlimited above min.
            let min_px = grid_minmax_min_px(min_d, basis)
            if sizes[i] < min_px {
              sizes[i] = min_px
            }
          }
          Auto | Length(_) | Percent(_) => {
            let min_px = grid_minmax_min_px(min_d, basis)
            let max_opt = grid_minmax_max_px(max_d, basis)
            if sizes[i] < min_px {
              sizes[i] = min_px
            }
            match max_opt {
              Some(m) => {
                let hi = grid_minmax_floor_max(min_px, m)
                if sizes[i] > hi {
                  sizes[i] = hi
                }
              }
              None => ()
            }
          }
        }
      Simple(_) => ()
    }
    i = i + 1
  }
}

///|
/// taffy `align_tracks` lite — when the content box is larger than
/// `sum(track sizes) + gaps`, distribute free space per `AlignContent`:
/// - FlexStart / Start: pack at origin (keep sizes)
/// - Center / FlexEnd / End: shift the packed run
/// - SpaceBetween / SpaceAround / SpaceEvenly: spread extra space
/// - Stretch: grow every track equally when free > 0 (Auto max-sizing not
///   distinguished after Auto→Length resolve — lite grows all tracks)
///
/// Gaps stay separate and are fed into `flex_compute_alignment_offset`
/// (taffy stores gutters as tracks and passes gap=0). Mutates `sizes` in
/// place under Stretch; returns per-track origins.

///|
/// Clamp resolved grid track sizes against `minmax(min, max)` bounds and return a new array.
pub fn grid_clamp_track_sizes(
  tracks : ArrayView[GridTrackSize],
  sizes : ArrayView[Double],
  basis : Double?,
) -> Array[Double] {
  let out = sizes.to_owned()
  grid_clamp_track_sizes_in_place(tracks, out, basis)
  out
}

///|
/// Internal in-place track alignment (mutates `sizes` when `alignment == Stretch`).
fn grid_align_tracks_in_place(
  sizes : Array[Double],
  origin : Double,
  content_box : Double,
  gap : Double,
  alignment : AlignContent,
) -> Array[Double] {
  let n = sizes.length()
  let offsets : Array[Double] = Array::make(n, 0.0)
  if n == 0 {
    return offsets
  }
  let mut used = 0.0
  for i in 0..<n {
    used = used + sizes[i]
  }
  let gap_total = flex_sum_axis_gaps(gap, n)
  let free_raw = content_box - used - gap_total
  // Only distribute when content box is larger; clamp so overflow does not
  // collapse style gaps (flex_compute_alignment_offset zeros gap when free<0).
  let free = match alignment {
    Stretch =>
      if free_raw > 0.0 {
        let add = free_raw / n.to_double()
        for i in 0..<n {
          sizes[i] = sizes[i] + add
        }
        0.0
      } else {
        0.0
      }
    FlexStart
    | FlexEnd
    | Center
    | SpaceBetween
    | SpaceAround
    | SpaceEvenly
    | Start
    | End => if free_raw > 0.0 { free_raw } else { 0.0 }
  }
  // Style gaps always applied between tracks; pass gap=0 into the alignment
  // helper so free-space shares stay separate (taffy stores gutters as tracks).
  let mut cursor = origin
  for i in 0..<n {
    let spacing = flex_compute_alignment_offset(
      free,
      n,
      0.0,
      alignment,
      false,
      i == 0,
    )
    if i == 0 {
      offsets[i] = cursor + spacing
    } else {
      offsets[i] = cursor + gap + spacing
    }
    cursor = offsets[i] + sizes[i]
  }
  offsets
}

///|
/// Align grid tracks along an axis inside `content_box` according to `AlignContent`,
/// returning `(offsets, aligned_sizes)` where `aligned_sizes` reflects `Stretch` growth.
pub fn grid_align_tracks_with_sizes(
  sizes : ArrayView[Double],
  origin : Double,
  content_box : Double,
  gap : Double,
  alignment : AlignContent,
) -> (Array[Double], Array[Double]) {
  let copy = sizes.to_owned()
  let offsets = grid_align_tracks_in_place(
    copy, origin, content_box, gap, alignment,
  )
  (offsets, copy)
}

///|
/// Align grid tracks along an axis inside `content_box` according to `AlignContent`.
pub fn grid_align_tracks(
  sizes : ArrayView[Double],
  origin : Double,
  content_box : Double,
  gap : Double,
  alignment : AlignContent,
) -> Array[Double] {
  let (offsets, _) = grid_align_tracks_with_sizes(
    sizes, origin, content_box, gap, alignment,
  )
  offsets
}

///|
/// Resolve `Normal` → `Stretch` for grid item alignment
/// (taffy grid Normal branch lite; replaced/aspect exceptions TODO).
fn grid_resolve_normal_alignment(alignment : AlignItems) -> AlignItems {
  match alignment {
    Normal => Stretch
    other => other
  }
}

///|
/// taffy `align_item_within_area` lite (in-flow, LTR, no baseline shim / OOF
/// insets / safe overflow). Returns the start coordinate of the item.
pub fn grid_align_item_within_area(
  area_start : Double,
  area_size : Double,
  alignment : AlignItems,
  resolved_size : Double,
  margin_start : Double,
  margin_end : Double,
) -> Double {
  let non_auto = margin_start + margin_end
  let free_raw = area_size - resolved_size - non_auto
  let free = if free_raw < 0.0 { 0.0 } else { free_raw }
  let offset = match alignment {
    Stretch | FlexStart | Normal | Baseline => margin_start
    FlexEnd => margin_start + free
    Center => margin_start + free / 2.0
  }
  area_start + offset
}

///|
/// Axis size inside a cell: inherent style size wins; else Stretch fills the
/// area minus margins; else 0 (no child measure pass in this lite).
fn grid_item_axis_size(
  inherent : Double?,
  alignment : AlignItems,
  area_size : Double,
  margin_start : Double,
  margin_end : Double,
) -> Double {
  match inherent {
    Some(v) => v
    None =>
      match alignment {
        Stretch | Normal => {
          let avail = area_size - margin_start - margin_end
          if avail < 0.0 {
            0.0
          } else {
            avail
          }
        }
        FlexStart | FlexEnd | Center | Baseline => 0.0
      }
  }
}

///|
/// Align + size a placed 1×1 grid item into its cell
/// (taffy `align_and_position_item` lite subset).
///
/// `justify-items` / `justify-self` are not on `LayoutStyle` yet — lite reuses
/// `align_items` / `align_self` for **both** axes (Stretch default). Track
/// place-content is handled separately by `grid_align_tracks` (align_content
/// reused for both axes; no justify_content field yet).
fn grid_align_and_position_item(
  tree : LayoutTree,
  child : NodeId,
  area_x : Double,
  area_y : Double,
  area_w : Double,
  area_h : Double,
  container_align : AlignItems,
) -> Unit {
  let style = tree.require(child).style
  let resolved = grid_resolve_normal_alignment(
    match style.align_self {
      Some(v) => v
      None => container_align
    },
  )
  // justify-items lite: same resolved value until a dedicated field lands.
  let justify = resolved
  let align = resolved
  let (inherent_w, inherent_h) = style_sized_axes(
    style,
    Some(area_w),
    Some(area_h),
  )
  let m = style.margin
  let ma = style.margin_auto
  let width_for_auto = match inherent_w {
    Some(v) => v
    None =>
      match justify {
        Stretch | Normal => {
          let ml0 = if ma.left { 0.0 } else { m.left }
          let mr0 = if ma.right { 0.0 } else { m.right }
          let avail = area_w - ml0 - mr0
          if avail < 0.0 {
            0.0
          } else {
            avail
          }
        }
        FlexStart | FlexEnd | Center | Baseline => 0.0
      }
  }
  let (ml, mr) = resolve_horizontal_auto_margins(
    area_w,
    width_for_auto,
    m.left,
    m.right,
    ma.left,
    ma.right,
  )
  let mt = m.top
  let mb = m.bottom
  let width = grid_item_axis_size(inherent_w, justify, area_w, ml, mr)
  let height = grid_item_axis_size(inherent_h, align, area_h, mt, mb)
  let x = grid_align_item_within_area(area_x, area_w, justify, width, ml, mr)
  let y = grid_align_item_within_area(area_y, area_h, align, height, mt, mb)
  let iclip : ClipRect? = if layout_style_clips(style) {
    Some({ x: 0.0, y: 0.0, w: width, h: height, })
  } else {
    None
  }
  if tree.child_count(child) > 0 {
    ignore(
      tree.compute_child_layout(
        child,
        LayoutInput::perform_layout(SizeSpace::definite(width~, height~)),
        default_leaf_measure,
      ),
    )
  }
  tree.set_unrounded_layout(child, {
    order: 0U,
    z_index: style.z_index,
    x,
    y,
    width,
    height,
    clip: iclip,
  })
}

///|
/// Row-major auto-place in-flow children into explicit Length/Percent/Fr/Auto
/// cells (1×1). Skips `DisplayNone` / OOF / floated children; ignores overflow
/// past cols×rows. `content_w` / `content_h` are the grid content-box sizes used
/// as % / fr bases. Uniform `gap` between consecutive columns and rows.
/// After track sizes, `content_align` distributes free space on **both** axes
/// (justify-content absent on `LayoutStyle` — reuse align_content lite), then
/// item alignment runs inside each cell.
fn grid_place_fixed_tracks(
  tree : LayoutTree,
  node : NodeId,
  cols : Array[GridTrackSize],
  rows : Array[GridTrackSize],
  pad : Edges,
  content_w : Double,
  content_h : Double,
  col_gap : Double,
  row_gap : Double,
  container_align : AlignItems,
  content_align : AlignContent,
) -> Unit {
  let col_n = cols.length()
  let row_n = rows.length()
  if col_n == 0 || row_n == 0 {
    return
  }
  let (_, col_sz) = grid_track_offsets_sizes(
    cols,
    pad.left,
    Some(content_w),
    col_gap,
  )
  let (_, row_sz) = grid_track_offsets_sizes(
    rows,
    pad.top,
    Some(content_h),
    row_gap,
  )
  // place-content / align-content lite: both axes use `content_align`.
  let col_off = grid_align_tracks_in_place(
    col_sz,
    pad.left,
    content_w,
    col_gap,
    content_align,
  )
  let row_off = grid_align_tracks_in_place(
    row_sz,
    pad.top,
    content_h,
    row_gap,
    content_align,
  )
  // minmax ceil/floor after Stretch growth. Only repack origins when a
  // minmax track is present — otherwise SpaceBetween/Evenly spacing from
  // align_tracks must be preserved.
  if grid_tracks_any_minmax(cols) {
    grid_clamp_track_sizes_in_place(cols, col_sz, Some(content_w))
    grid_repack_track_offsets(col_off, col_sz, col_gap)
  }
  if grid_tracks_any_minmax(rows) {
    grid_clamp_track_sizes_in_place(rows, row_sz, Some(content_h))
    grid_repack_track_offsets(row_off, row_sz, row_gap)
  }
  let place_cols = col_sz.length()
  let place_rows = row_sz.length()
  if place_cols == 0 || place_rows == 0 {
    return
  }
  let (placements, _) = grid_auto_place_items(
    tree, node, place_cols, place_rows,
  )
  let is_rtl = tree.require(node).style.writing_direction.is_rtl()
  let content_end_x = pad.left + content_w
  for item in placements {
    let (child, col, row, cs, rs) = item
    let end_col = col + cs - 1
    let end_row = row + rs - 1
    let ltr_x = col_off[col]
    let area_y = row_off[row]
    let area_w = col_off[end_col] + col_sz[end_col] - ltr_x
    let area_x = if is_rtl {
      pad.left + (content_end_x - (ltr_x + area_w))
    } else {
      ltr_x
    }
    let area_h = row_off[end_row] + row_sz[end_row] - area_y
    grid_align_and_position_item(
      tree, child, area_x, area_y, area_w, area_h, container_align,
    )
  }
}

///|
/// taffy `compute_grid_layout` entry — Length + Percent + Fr + Auto + minmax:
/// - ComputeSize short-circuit when both outer axes known
/// - Auto track → max preferred of 1×1 auto-placed items (style Length/% else
///   ComputeSize measure); resolved Auto becomes Length for the sum / Fr pass
/// - Length-only templates → axis size = sum(tracks)+gaps+padding when outer Auto
/// - Fr templates do not invent intrinsic size (prefer known/available/pad)
/// - minmax(min,max) → clamp(preferred, min, max); minmax(min, Fr) floors then
///   shares free space
/// - Percent/Fr resolve against the content-box once the outer size is definite;
///   Fr free space subtracts inter-track `style.gap` gutters
/// - PerformLayout auto-places in-flow children row-major into explicit cells
///   with uniform gap between consecutive columns and rows; align-content /
///   place-content lite distributes free space on both axes (justify-content
///   reused from align_content), then aligns each 1×1 item inside its cell
///   (align-items / justify-items lite)
pub fn compute_grid_layout(
  tree : LayoutTree,
  node : NodeId,
  inputs : LayoutInput,
) -> LayoutOutput {
  let style = tree.require(node).style
  let col_gap = if style.column_gap != 0.0 {
    style.column_gap
  } else {
    style.gap
  }
  let row_gap = if style.row_gap != 0.0 { style.row_gap } else { style.gap }
  let parent_w = grid_available_definite(inputs.available.width)
  let parent_h = grid_available_definite(inputs.available.height)
  let (styled_w, styled_h) = grid_styled_known_size(style, parent_w, parent_h)
  let (pad_w, pad_h) = grid_edges_sum_axes(style.padding)
  let (outer_w, outer_h) = grid_outer_node_size(
    inputs.known_width,
    inputs.known_height,
    styled_w,
    styled_h,
    pad_w,
    pad_h,
  )
  // Short-circuit: container size fully determined under ComputeSize
  // (taffy `compute_grid_layout` early return on outer_node_size).
  if inputs.run_mode == ComputeSize {
    match (outer_w, outer_h) {
      (Some(width), Some(height)) => return LayoutOutput::new(width~, height~)
      (incomplete_w, incomplete_h) => {
        ignore(incomplete_w)
        ignore(incomplete_h)
      }
    }
  }
  let (_, needed_rows, needed_cols) = grid_place_all_items(
    tree,
    node,
    style.grid_template_columns.length(),
    0,
  )
  let cols0 : Array[GridTrackSize] = []
  for t in style.grid_template_columns {
    cols0.push(t)
  }
  while cols0.length() < needed_cols {
    cols0.push(Simple(Auto))
  }
  let rows0 : Array[GridTrackSize] = []
  for t in style.grid_template_rows {
    rows0.push(t)
  }
  while rows0.length() < needed_rows {
    rows0.push(Simple(Auto))
  }
  let fixed_tracks = grid_tracks_length_percent_or_fr(cols0) &&
    grid_tracks_length_percent_or_fr(rows0)
  // Resolve Auto → Length(max preferred) before axis size / place so Length
  // sum + Fr free-space paths stay unchanged.
  let (cols, rows) = if fixed_tracks &&
    (grid_tracks_any_auto(cols0) || grid_tracks_any_auto(rows0)) {
    let item_basis_w = match outer_w {
      Some(w) => Some(grid_content_basis(w, pad_w))
      None => parent_w
    }
    let item_basis_h = match outer_h {
      Some(h) => Some(grid_content_basis(h, pad_h))
      None => parent_h
    }
    let (col_pref, row_pref) = grid_auto_track_preferred_sizes(
      tree, node, cols0, rows0, item_basis_w, item_basis_h,
    )
    (
      grid_tracks_resolve_auto(cols0, col_pref),
      grid_tracks_resolve_auto(rows0, row_pref),
    )
  } else {
    (cols0, rows0)
  }
  let (width, height) = if fixed_tracks {
    (
      grid_axis_size_with_tracks(outer_w, parent_w, pad_w, cols, col_gap),
      grid_axis_size_with_tracks(outer_h, parent_h, pad_h, rows, row_gap),
    )
  } else {
    (
      grid_fallback_axis(outer_w, parent_w, pad_w),
      grid_fallback_axis(outer_h, parent_h, pad_h),
    )
  }
  let out = LayoutOutput::new(width~, height~)
  if inputs.run_mode == PerformLayout {
    let gclip : ClipRect? = if layout_style_clips(style) {
      Some({ x: 0.0, y: 0.0, w: width, h: height, })
    } else {
      None
    }
    tree.set_unrounded_layout(node, {
      order: 0U,
      z_index: style.z_index,
      x: 0.0,
      y: 0.0,
      width,
      height,
      clip: gclip,
    })
    if fixed_tracks {
      let content_w = grid_content_basis(width, pad_w)
      let content_h = grid_content_basis(height, pad_h)
      grid_place_fixed_tracks(
        tree,
        node,
        cols,
        rows,
        style.padding,
        content_w,
        content_h,
        col_gap,
        row_gap,
        grid_resolve_normal_alignment(style.align_items),
        style.align_content,
      )
    }
  }
  out
}
