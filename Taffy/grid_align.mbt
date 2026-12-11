/// - **Overlay**: c-procedural — CSS Grid track alignment (`grid_align_tracks`), item alignment (`justify-items`/`align-items`/`margin:auto`), and final item placement.

///|
/// Internal in-place track alignment helper for public `grid_align_tracks` / `grid_align_tracks_with_sizes`.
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
  let free = match alignment.keyword() {
    Stretch | Normal =>
      if free_raw > 0.0 {
        let add = free_raw / n.to_double()
        for i in 0..<n {
          sizes[i] = sizes[i] + add
        }
        0.0
      } else {
        0.0
      }
    _ => if free_raw > 0.0 { free_raw } else { 0.0 }
  }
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
/// Align an item inside `[area_start, area_start + area_size)` along one axis.
pub fn grid_align_item_within_area(
  area_start : Double,
  area_size : Double,
  alignment : AlignItems,
  resolved_size : Double,
  margin_start : Double,
  margin_end : Double,
) -> Double {
  let non_auto = margin_start + margin_end
  let free = area_size - resolved_size - non_auto
  let eff = if alignment.is_safe() && free < 0.0 {
    AlignItems::Start
  } else {
    alignment.keyword()
  }
  let offset = match eff {
    Stretch | FlexStart | Start | SelfStart | Normal | Baseline => margin_start
    FlexEnd | End | SelfEnd => margin_start + free
    Center => margin_start + free / 2.0
    _ => margin_start
  }
  area_start + offset
}

///|
/// Align interleaved `[Gutter, Track, ...]` tracks inside `content_box_size` per `AlignContent`,
/// supporting RTL reversal and skipping collapsed `auto-fit` tracks (Taffy `alignment.rs`).
fn grid_align_interleaved_tracks(
  content_box_size : Double,
  origin : Double,
  tracks : Array[GridTrack],
  alignment : AlignContent,
  is_rtl : Bool,
) -> Unit {
  let mut used = 0.0
  let mut num_tracks = 0
  for i in 0..<tracks.length() {
    used = used + tracks[i].base_size
    if i % 2 == 1 && !tracks[i].is_collapsed {
      num_tracks = num_tracks + 1
    }
  }
  let free_space = content_box_size - used
  // Upstream `align_tracks`: `apply_alignment_fallback` first (Normal->Stretch,
  // single-track/overflow distributed fallbacks, safe->Start on overflow), then
  // `keyword.reversed()` for RTL (Start<->End, FlexStart<->FlexEnd, Stretch->End;
  // Normal/Center/Space* unchanged). Reversing before the fallback (or not at all
  // for Normal) loses the End offset for default `normal` RTL grids.
  let eff_align : AlignContent = if is_rtl {
    match flex_apply_alignment_fallback(free_space, num_tracks, alignment) {
      Start | Stretch => End
      End => Start
      FlexStart => FlexEnd
      FlexEnd => FlexStart
      SafeStart => SafeEnd
      SafeEnd => SafeStart
      SafeFlexStart => SafeFlexEnd
      SafeFlexEnd => SafeFlexStart
      other => other
    }
  } else {
    alignment
  }
  let empty_off = if num_tracks == 0 {
    flex_compute_alignment_offset(free_space, 0, 0.0, eff_align, false, true)
  } else {
    0.0
  }
  let mut cursor = origin + empty_off
  let mut seen = false
  let n = tracks.length()
  for step in 0..<n {
    let idx = if is_rtl { n - 1 - step } else { step }
    let trk = tracks[idx]
    let is_gutter = idx % 2 == 0
    let is_non_collapsed = !is_gutter && !trk.is_collapsed
    let is_first = is_non_collapsed && !seen
    let off = if is_non_collapsed {
      flex_compute_alignment_offset(
        free_space, num_tracks, 0.0, eff_align, false, is_first,
      )
    } else {
      0.0
    }
    trk.offset = cursor + off
    cursor = cursor + off + trk.base_size
    if is_non_collapsed {
      seen = true
    }
  }
}

///|
/// Resolve `margin: auto` along one grid item axis (handles both horizontal & vertical).
fn grid_resolve_axis_auto_margins(
  area_size : Double,
  box_size : Double,
  m_start : Double,
  m_end : Double,
  start_auto : Bool,
  end_auto : Bool,
) -> (Double, Double) {
  let ms0 = if start_auto { 0.0 } else { m_start }
  let me0 = if end_auto { 0.0 } else { m_end }
  if !(start_auto || end_auto) {
    return (m_start, m_end)
  }
  let free = area_size - box_size - ms0 - me0
  if free <= 0.0 {
    return (ms0, me0)
  }
  match (start_auto, end_auto) {
    (true, true) => (free / 2.0, free / 2.0)
    (true, false) => (free, me0)
    (false, true) => (ms0, free)
    (false, false) => (ms0, me0)
  }
}

///|
/// Align, size, perform final layout, and position one placed grid item inside its grid area.
fn grid_align_and_position_item_full(
  tree : LayoutTree,
  item : GridItemState,
  area_left : Double,
  area_top : Double,
  area_w : Double,
  area_h : Double,
  is_rtl : Bool,
  padding_box_inset_left : Double,
  padding_box_inset_top : Double,
  overflow_container : ScrollableOverflowContainer,
  measure : (LayoutInput, NodeId, LeafContext?, LayoutStyle) -> LayoutOutput,
) -> OverflowRect {
  let style = tree.style(item.node)
  let (pb_w, pb_h) = resolve_padding_border_axes(
    style,
    Some(area_w),
    tree.calc_resolver,
  )
  let (adj_w, adj_h) = resolve_box_sizing_adjustment(
    style,
    Some(area_w),
    tree.calc_resolver,
  )
  fn add_opt(v : Double?, d : Double) -> Double? {
    match v {
      // `x + 0.0` only differs from `x` for `-0.0`; reuse the box otherwise.
      Some(x) => if d == 0.0 && x != 0.0 { v } else { Some(x + d) }
      None => None
    }
  }
  let sw0 = flex_resolve_dimension(style.width, Some(area_w))
  let sh0 = flex_resolve_dimension(style.height, Some(area_h))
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
  let inherent_w = if sw0 is Some(_) ||
    (style.intrinsic_width is None && sw1 is Some(_)) {
    add_opt(sw1, adj_w)
  } else {
    sw1
  }
  let inherent_h = if sh0 is Some(_) ||
    (style.intrinsic_height is None && sh1 is Some(_)) {
    add_opt(sh1, adj_h)
  } else {
    sh1
  }
  let min_w_raw = match
    add_opt(flex_resolve_dimension(style.min_width, Some(area_w)), adj_w) {
    Some(v) => Some(if v < pb_w { pb_w } else { v })
    None => Some(pb_w)
  }
  let min_h_raw = match
    add_opt(flex_resolve_dimension(style.min_height, Some(area_h)), adj_h) {
    Some(v) => Some(if v < pb_h { pb_h } else { v })
    None => Some(pb_h)
  }
  let (min_w, min_h) = size_apply_aspect_ratio(
    min_w_raw,
    min_h_raw,
    style.aspect_ratio,
  )
  let (max_w_ar, max_h_ar) = size_apply_aspect_ratio(
    flex_resolve_dimension(style.max_width, Some(area_w)),
    flex_resolve_dimension(style.max_height, Some(area_h)),
    style.aspect_ratio,
  )
  let max_w = add_opt(max_w_ar, adj_w)
  let max_h = add_opt(max_h_ar, adj_h)
  let is_replaced = style.item_is_replaced ||
    style.intrinsic_width is Some(_) ||
    style.intrinsic_height is Some(_)
  let justify : AlignItems = match item.justify_self {
    Normal =>
      if inherent_w is Some(_) || style.width.is_sizing_keyword() || is_replaced {
        AlignItems::FlexStart
      } else {
        AlignItems::Stretch
      }
    other => other
  }
  let align : AlignItems = match item.align_self {
    Normal =>
      if inherent_h is Some(_) ||
        style.height.is_sizing_keyword() ||
        style.aspect_ratio is Some(_) ||
        is_replaced {
        AlignItems::FlexStart
      } else {
        AlignItems::Stretch
      }
    other => other
  }
  let m = resolve_style_margin(style, Some(area_w), tree.calc_resolver)
  let ma = style.margin_auto
  let non_auto_ml = if ma.left { 0.0 } else { m.left }
  let non_auto_mr = if ma.right { 0.0 } else { m.right }
  let non_auto_mt = if ma.top { 0.0 } else { m.top }
  let non_auto_mb = if ma.bottom { 0.0 } else { m.bottom }
  let avail_w_inner = if area_w - non_auto_ml - non_auto_mr > 0.0 {
    area_w - non_auto_ml - non_auto_mr
  } else {
    0.0
  }
  let avail_h_inner = if area_h - non_auto_mt - non_auto_mb - item.baseline_shim >
    0.0 {
    area_h - non_auto_mt - non_auto_mb - item.baseline_shim
  } else {
    0.0
  }
  // Resolve sizing keywords on grid item (`min-content`, `max-content`, `fit-content`, `stretch`).
  let kw_w = if inherent_w is None {
    resolve_sizing_keyword(style.width, Some(avail_w_inner), Some(area_w))
  } else {
    None
  }
  let kw_h = if inherent_h is None {
    resolve_sizing_keyword(style.height, Some(avail_h_inner), Some(area_h))
  } else {
    None
  }
  let mut w_opt : Double? = match inherent_w {
    Some(_) => inherent_w
    None =>
      match kw_w {
        Some(Exact(v)) => Some(v)
        Some(Measure(avs)) => {
          let out = tree.compute_child_layout(
            item.node,
            LayoutInput::compute_size_axis(
              { width: avs, height: Definite(avail_h_inner), },
              Horizontal,
              parent_width=Some(area_w),
              parent_height=Some(area_h),
            ),
            measure,
          )
          Some(out.width)
        }
        None =>
          if justify == Stretch && !ma.left && !ma.right {
            Some(avail_w_inner)
          } else {
            None
          }
      }
  }
  // A height measured from the item's contents via a sizing keyword is not
  // definite: percentages inside the item must not resolve against it
  // (upstream `height_is_definite = false` in `align_and_position_item`).
  let mut height_is_definite = true
  let mut h_opt : Double? = match inherent_h {
    Some(_) => inherent_h
    None =>
      match kw_h {
        Some(Exact(v)) => Some(v)
        Some(Measure(avs)) => {
          height_is_definite = false
          let out = tree.compute_child_layout(
            item.node,
            LayoutInput::compute_size_axis(
              {
                width: match w_opt {
                  Some(wv) => Definite(wv)
                  None => Definite(avail_w_inner)
                },
                height: avs,
              },
              Vertical,
              known_width=w_opt,
              parent_width=Some(area_w),
              parent_height=Some(area_h),
            ),
            measure,
          )
          Some(out.height)
        }
        None =>
          if align == Stretch && !ma.top && !ma.bottom {
            Some(avail_h_inner)
          } else {
            None
          }
      }
  }
  // Apply aspect-ratio transfer if one axis was stretched/keyword-resolved.
  let (ar_w, ar_h) = size_apply_aspect_ratio(w_opt, h_opt, style.aspect_ratio)
  w_opt = flex_clamp_size(ar_w, min_w, max_w)
  h_opt = flex_clamp_size(ar_h, min_h, max_h)
  // Final PerformLayout pass on child (measures auto axes when not stretched).
  let child_avail : SizeSpace = {
    width: Definite(
      match w_opt {
        Some(v) => v
        None => avail_w_inner
      },
    ),
    height: Definite(
      match h_opt {
        Some(v) => v
        None => avail_h_inner
      },
    ),
  }
  let child_known_h = if height_is_definite { h_opt } else { None }
  // The grid area is the item's containing block: percentage padding,
  // margin and size on the item resolve against the area size even when
  // the item's own size is already known (upstream always passes the
  // grid-area size as `parent_size` here).
  let child_in = LayoutInput::perform_layout_known(
    child_avail, w_opt, child_known_h,
  ).with_parent_size(Some(area_w), Some(area_h))
  let child_out = tree.compute_child_layout(item.node, child_in, measure)
  let final_w = match w_opt {
    Some(v) => v
    None => flex_clamp_size(Some(child_out.width), min_w, max_w).unwrap()
  }
  let final_h = match h_opt {
    Some(v) => v
    None => flex_clamp_size(Some(child_out.height), min_h, max_h).unwrap()
  }
  let (ml, mr) = grid_resolve_axis_auto_margins(
    area_w,
    final_w,
    m.left,
    m.right,
    ma.left,
    ma.right,
  )
  let (mt0, mb) = grid_resolve_axis_auto_margins(
    area_h - item.baseline_shim,
    final_h,
    m.top,
    m.bottom,
    ma.top,
    ma.bottom,
  )
  let mt = mt0 + item.baseline_shim
  let eff_justify : AlignItems = if ma.left || ma.right {
    FlexStart
  } else {
    let j_safe = justify.is_safe()
    let item_rtl = style.writing_direction.is_rtl()
    let j_base = match justify.keyword() {
      SelfStart => if item_rtl != is_rtl { AlignItems::End } else { Start }
      SelfEnd => if item_rtl != is_rtl { AlignItems::Start } else { End }
      other => other
    }
    // `safe` overflow falls back to logical Start (upstream
    // `resolve_self_alignment_safety`), which is the physical right edge in
    // RTL. Resolve it here, before converting to physical keywords for
    // `grid_align_item_within_area` (whose own safe fallback is LTR Start).
    let j_logical = if j_safe && final_w + ml + mr > area_w {
      AlignItems::Start
    } else {
      j_base
    }
    if is_rtl {
      match j_logical {
        Start | FlexStart | Stretch | Normal | Baseline => AlignItems::End
        End | FlexEnd => Start
        other => other
      }
    } else {
      j_logical
    }
  }
  let eff_align : AlignItems = if ma.top || ma.bottom {
    FlexStart
  } else {
    align
  }
  let x0 = grid_align_item_within_area(
    area_left, area_w, eff_justify, final_w, ml, mr,
  )
  let y0 = grid_align_item_within_area(
    area_top, area_h, eff_align, final_h, mt, mb,
  )
  let (rdx, rdy) = if style.position.is_relative() {
    // Relative inset precedence follows the container writing direction:
    // `right` wins over `left` in RTL (`resolve_relative_inset`).
    flex_relative_offset(style.inset, Some(area_w), Some(area_h), is_rtl)
  } else {
    (0.0, 0.0)
  }
  let x = x0 + rdx
  let y = y0 + rdy
  item.y_position = y0
  item.baseline = {
    let raw_base = match child_out.first_baseline {
      Some(b) => b
      None => final_h
    }
    // Scroll containers clamp their first baseline to their border box
    // (upstream `child_first_baseline`).
    if style.overflow_y.is_scroll_container() {
      let clamped = if raw_base > final_h { final_h } else { raw_base }
      Some(if clamped < 0.0 { 0.0 } else { clamped })
    } else {
      Some(raw_base)
    }
  }
  // Translate bubbled OOF candidates from child-local to grid-container coordinates.
  if child_out.oof_candidates.length() > 0 {
    let translated : Array[OofCandidate] = []
    for c in child_out.oof_candidates {
      if c.position is Absolute {
        translated.push(oof_candidate_translate(c, x, y))
      } else {
        translated.push(c)
      }
    }
    item.oof_candidates = translated
  }
  let iclip : ClipRect? = if layout_style_clips(style) {
    Some({ x: 0.0, y: 0.0, w: final_w, h: final_h, })
  } else {
    None
  }
  let bdr = resolve_style_border(style, Some(area_w), tree.calc_resolver)
  // A scroll container's reported content size of zero is legitimate
  // (scrollbar gutter can exceed the box); only fall back for non-scroll
  // items whose leaf measure reports no content size.
  let item_is_scroll = style.overflow_x.is_scroll_container() ||
    style.overflow_y.is_scroll_container()
  let child_cw = if child_out.content_width > 0.0 || item_is_scroll {
    child_out.content_width
  } else {
    let cw0 = final_w - bdr.horizontal()
    if cw0 > 0.0 {
      cw0
    } else {
      0.0
    }
  }
  let child_ch = if child_out.content_height > 0.0 || item_is_scroll {
    child_out.content_height
  } else {
    let ch0 = final_h - bdr.vertical()
    if ch0 > 0.0 {
      ch0
    } else {
      0.0
    }
  }
  tree.set_unrounded_layout(item.node, {
    order: item.source_order,
    z_index: style.z_index,
    x,
    y,
    width: final_w,
    height: final_h,
    content_width: child_cw,
    content_height: child_ch,
    clip: iclip,
  })
  compute_scrollable_overflow_contribution(
    x - padding_box_inset_left,
    y - padding_box_inset_top,
    final_w,
    final_h,
    {
      left: child_out.overflow_left,
      top: child_out.overflow_top,
      right: child_out.overflow_right,
      bottom: child_out.overflow_bottom,
    },
    bdr,
    style.overflow_x,
    style.overflow_y,
    overflow_container,
    { left: ml, right: mr, top: mt0, bottom: mb, },
  )
}
