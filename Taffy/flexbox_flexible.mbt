/// - **Overlay**: c-procedural — Flexbox base sizing, line wrapping, flexible-length resolution, and baseline computation.

///|
/// Flex lines + base size + flexible lengths + cross/align (taffy §9.2–9.6 subset).

///|
/// A contiguous range of items in the flex item array.
#derive(Debug)
pub(all) struct FlexLine {
  start : Int32
  count : Int32
  mut cross_size : Double
  mut offset_cross : Double
}

///|
/// `FlexLine::new` layout helper.
pub fn FlexLine::new(start~ : Int32, count~ : Int32) -> FlexLine {
  { start, count, cross_size: 0.0, offset_cross: 0.0, }
}

///|
/// Row + align-self baseline + non-auto cross margins.
pub fn flex_participates_in_baseline_alignment(
  item : FlexItem,
  is_row : Bool,
) -> Bool {
  is_row &&
  item.align_self.is_baseline() &&
  !item.margin_cross_start_auto &&
  !item.margin_cross_end_auto
}

///|
/// Apply flex base sizes from style; when main/basis Auto, content-measure
/// via `tree.compute_child_layout` (ComputeSize). Auto min → min-content.
pub fn flex_apply_base_sizes(
  tree : LayoutTree,
  items : ArrayView[FlexItem],
  constants : FlexAlgoConstants,
  available : SizeSpace,
  measure : (LayoutInput, NodeId, LeafContext?, LayoutStyle) -> LayoutOutput,
) -> Unit {
  let percent_main = if constants.known_main_size_is_definite {
    Some(constants.inner_main)
  } else {
    None
  }
  for item in items {
    let style = tree.style(item.node)
    let percent_w = if constants.is_row {
      percent_main
    } else if constants.has_definite_cross {
      Some(constants.inner_cross)
    } else {
      None
    }
    let cpad = resolve_style_padding(style, percent_w, tree.calc_resolver)
    let cbdr = resolve_style_border(style, percent_w, tree.calc_resolver)
    let pad_main = if constants.is_row {
      cpad.horizontal()
    } else {
      cpad.vertical()
    }
    let border_main = if constants.is_row {
      cbdr.horizontal()
    } else {
      cbdr.vertical()
    }
    let pb_main = pad_main + border_main
    let (adj_w, adj_h) = resolve_box_sizing_adjustment(
      style,
      percent_w,
      tree.calc_resolver,
    )
    let adj_main = if constants.is_row { adj_w } else { adj_h }
    let adj_cross = if constants.is_row { adj_h } else { adj_w }
    let (size_w2, size_h2) = if constants.is_row {
      flex_styled_known_size(
        style,
        percent_main,
        if constants.has_definite_cross {
          Some(constants.inner_cross)
        } else {
          None
        },
      )
    } else {
      flex_styled_known_size(
        style,
        if constants.has_definite_cross {
          Some(constants.inner_cross)
        } else {
          None
        },
        percent_main,
      )
    }
    let main_from_size = if constants.is_row { size_w2 } else { size_h2 }
    let styled_cross_from_size = if constants.is_row {
      size_h2
    } else {
      size_w2
    }
    item.style_preferred_main = main_from_size
    item.style_cross_size = styled_cross_from_size
    // CSS Flexbox §9.2 / taffy `determine_flex_base_size`: in a single-line
    // container with a definite cross size, a stretched item whose cross size is
    // `auto` is measured at the stretched cross size (clamped by its own
    // min/max), so wrapping content reports its height at the width it will
    // really get instead of at the container's available width.
    let cross_from_size : Double? = match styled_cross_from_size {
      Some(v) => Some(v)
      None =>
        if !constants.is_wrap &&
          constants.has_definite_cross &&
          (item.align_self == Stretch || item.align_self == Normal) &&
          !item.margin_cross_start_auto &&
          !item.margin_cross_end_auto {
          let cross_pct = Some(constants.inner_cross)
          let mut s = constants.inner_cross -
            item.margin_cross_start -
            item.margin_cross_end
          let (min_c, max_c) = if constants.is_row {
            (style.min_height, style.max_height)
          } else {
            (style.min_width, style.max_width)
          }
          match flex_resolve_dimension(max_c, cross_pct) {
            Some(hi) => if s > hi + adj_cross { s = hi + adj_cross }
            None => ()
          }
          match flex_resolve_dimension(min_c, cross_pct) {
            Some(lo) => if s < lo + adj_cross { s = lo + adj_cross }
            None => ()
          }
          Some(if s > 0.0 { s } else { 0.0 })
        } else {
          None
        }
    }
    let resolved_basis = match
      flex_resolve_dimension(style.flex_basis, percent_main) {
      Some(v) => Some(v + adj_main)
      None => None
    }
    let main_stretch_size : Double? = match percent_main {
      Some(pm) => {
        let s = pm - item.margin_main_sum()
        Some(if s > 0.0 { s } else { 0.0 })
      }
      None => None
    }
    let main_dim_style = if constants.is_row {
      style.width
    } else {
      style.height
    }
    let kw_res : SizingKeywordResolution? = if style.flex_basis.is_sizing_keyword() {
      resolve_sizing_keyword(style.flex_basis, main_stretch_size, percent_main)
    } else if style.flex_basis == Auto &&
      resolved_basis is None &&
      main_from_size is None &&
      main_dim_style.is_sizing_keyword() {
      resolve_sizing_keyword(main_dim_style, main_stretch_size, percent_main)
    } else {
      None
    }
    let (basis0, definite) = match kw_res {
      Some(Exact(v)) => (v, true)
      _ =>
        match resolved_basis {
          Some(v) => (v, true)
          None =>
            // Upstream flexbox.rs:1111: the main-size fallback applies only
            // when `flex_basis` is `auto`. `content` (and an unresolved
            // percentage/calc basis in an indefinite container) must fall
            // through to content measurement and stay indefinite.
            match
              (if style.flex_basis == Auto { main_from_size } else { None }) {
              Some(v) => (v, true)
              None =>
                // CSS Flexbox §9.2 Case B: aspect-ratio + definite cross size transfers to flex base size.
                match (style.aspect_ratio, cross_from_size) {
                  (Some(ratio), Some(c_sz)) if ratio > 0.0 => {
                    let derived = if constants.is_row {
                      c_sz * ratio
                    } else {
                      c_sz / ratio
                    }
                    (derived, true)
                  }
                  _ => {
                    let offered_main = if constants.is_row {
                      available.width
                    } else {
                      available.height
                    }
                    let offered_cross = if constants.is_row {
                      available.height
                    } else {
                      available.width
                    }
                    // Upstream case E: measure into MaxContent (or the
                    // container's MinContent constraint), mapping definite
                    // available space to MaxContent.
                    let avail_main : AvailableSpace = match kw_res {
                      Some(Measure(avs)) => avs
                      _ =>
                        match offered_main {
                          MinContent => MinContent
                          _ => MaxContent
                        }
                    }
                    let cross_basis_b = if constants.has_definite_cross {
                      Some(constants.inner_cross)
                    } else {
                      None
                    }
                    let raw_min_w_b = match
                      flex_resolve_dimension(
                        style.min_width,
                        if constants.is_row {
                          percent_main
                        } else {
                          cross_basis_b
                        },
                      ) {
                      Some(v) => Some(v + adj_w)
                      None => None
                    }
                    let raw_min_h_b = match
                      flex_resolve_dimension(
                        style.min_height,
                        if constants.is_row {
                          cross_basis_b
                        } else {
                          percent_main
                        },
                      ) {
                      Some(v) => Some(v + adj_h)
                      None => None
                    }
                    let raw_max_w_b = match
                      flex_resolve_dimension(
                        style.max_width,
                        if constants.is_row {
                          percent_main
                        } else {
                          cross_basis_b
                        },
                      ) {
                      Some(v) => Some(v + adj_w)
                      None => None
                    }
                    let raw_max_h_b = match
                      flex_resolve_dimension(
                        style.max_height,
                        if constants.is_row {
                          cross_basis_b
                        } else {
                          percent_main
                        },
                      ) {
                      Some(v) => Some(v + adj_h)
                      None => None
                    }
                    let (tmin_w_b, tmin_h_b) = if style.aspect_ratio is Some(_) {
                      size_apply_aspect_ratio(
                        raw_min_w_b,
                        raw_min_h_b,
                        style.aspect_ratio,
                      )
                    } else {
                      (raw_min_w_b, raw_min_h_b)
                    }
                    let (tmax_w_b, tmax_h_b) = if style.aspect_ratio is Some(_) {
                      size_apply_aspect_ratio(
                        raw_max_w_b,
                        raw_max_h_b,
                        style.aspect_ratio,
                      )
                    } else {
                      (raw_max_w_b, raw_max_h_b)
                    }
                    let (tmin_c_b, tmax_c_b) = if constants.is_row {
                      (tmin_h_b, tmax_h_b)
                    } else {
                      (tmin_w_b, tmax_w_b)
                    }
                    let avail_cross : AvailableSpace = if constants.has_definite_cross {
                      let av3 = flex_divided_cross_space(
                          constants,
                          constants.inner_cross,
                        ) -
                        item.margin_cross_start -
                        item.margin_cross_end
                      let clamped_av3 = flex_clamp_f64(
                        if av3 < 0.0 {
                          0.0
                        } else {
                          av3
                        },
                        tmin_c_b,
                        tmax_c_b,
                      )
                      Definite(clamped_av3)
                    } else {
                      offered_cross
                    }
                    let child_avail : SizeSpace = if constants.is_row {
                      { width: avail_main, height: avail_cross, }
                    } else {
                      { width: avail_cross, height: avail_main, }
                    }
                    let measured = tree.measure_child_size(
                      item.node,
                      LayoutInput::compute_size_axis(
                        child_avail,
                        if constants.is_row {
                          Horizontal
                        } else {
                          Vertical
                        },
                        known_width=if constants.is_row {
                          None
                        } else {
                          cross_from_size
                        },
                        known_height=if constants.is_row {
                          cross_from_size
                        } else {
                          None
                        },
                        parent_width=flex_child_parent_width(constants),
                        parent_height=flex_child_parent_height(constants),
                        sizing_mode=ContentSize,
                      ),
                      measure,
                    )
                    if !measured.baseline.is_nan() {
                      item.first_baseline = Some(measured.baseline)
                    }
                    let mut m = if constants.is_row {
                      measured.width
                    } else {
                      measured.height
                    }
                    let item_ov = if constants.is_row {
                      style.overflow_x
                    } else {
                      style.overflow_y
                    }
                    if item_ov == LayoutOverflow::Scroll {
                      match avail_main {
                        Definite(limit) => if m > limit { m = limit }
                        _ => ()
                      }
                    }
                    (m, false)
                  }
                }
            }
        }
    }
    // Floor flex basis at padding+border main sum.
    let basis = if basis0 < pb_main { pb_main } else { basis0 }
    let inner = basis - pb_main
    item.flex_basis = basis
    item.inner_flex_basis = if inner < 0.0 { 0.0 } else { inner }
    item.flex_basis_is_definite = definite
    match styled_cross_from_size {
      Some(v) => {
        let pb_cross = if constants.is_row {
          cpad.vertical() + cbdr.vertical()
        } else {
          cpad.horizontal() + cbdr.horizontal()
        }
        let floored = if v < pb_cross { pb_cross } else { v }
        item.hypothetical_cross = floored
        item.target_cross = floored
      }
      None => ()
    }
    let min_dim = if constants.is_row {
      style.min_width
    } else {
      style.min_height
    }
    let cross_basis = if constants.has_definite_cross {
      Some(constants.inner_cross)
    } else {
      None
    }
    let raw_max_w = match
      flex_resolve_dimension(
        style.max_width,
        if constants.is_row {
          percent_main
        } else {
          cross_basis
        },
      ) {
      Some(v) => Some(v + adj_w)
      None => None
    }
    let raw_max_h = match
      flex_resolve_dimension(
        style.max_height,
        if constants.is_row {
          cross_basis
        } else {
          percent_main
        },
      ) {
      Some(v) => Some(v + adj_h)
      None => None
    }
    let (tr_max_w, tr_max_h) = if style.aspect_ratio is Some(_) {
      size_apply_aspect_ratio(raw_max_w, raw_max_h, style.aspect_ratio)
    } else {
      (raw_max_w, raw_max_h)
    }
    let raw_min_w = match
      flex_resolve_dimension(
        style.min_width,
        if constants.is_row {
          percent_main
        } else {
          cross_basis
        },
      ) {
      Some(v) => Some(v + adj_w)
      None => None
    }
    let raw_min_h = match
      flex_resolve_dimension(
        style.min_height,
        if constants.is_row {
          cross_basis
        } else {
          percent_main
        },
      ) {
      Some(v) => Some(v + adj_h)
      None => None
    }
    let (tr_min_w, tr_min_h) = if style.aspect_ratio is Some(_) {
      size_apply_aspect_ratio(raw_min_w, raw_min_h, style.aspect_ratio)
    } else {
      (raw_min_w, raw_min_h)
    }
    let max_main = if constants.is_row { raw_max_w } else { raw_max_h }
    let transferred_max_main = if constants.is_row {
      tr_max_w
    } else {
      tr_max_h
    }
    let transferred_min_main = if constants.is_row {
      tr_min_w
    } else {
      tr_min_h
    }
    item.max_main = max_main
    let item_overflow_main = if constants.is_row {
      style.overflow_x
    } else {
      style.overflow_y
    }
    item.resolved_minimum_main = match min_dim {
      Auto =>
        if constants.is_scroll_main {
          let mut unshrunk = basis
          match max_main {
            Some(hi) => if unshrunk > hi { unshrunk = hi }
            None => ()
          }
          if unshrunk < pb_main {
            pb_main
          } else {
            unshrunk
          }
        } else if item_overflow_main.is_scroll_container() {
          pb_main
        } else {
          let avail_cross : AvailableSpace = if constants.has_definite_cross {
            let av2 = flex_divided_cross_space(constants, constants.inner_cross) -
              item.margin_cross_start -
              item.margin_cross_end
            let (tmin_c2, tmax_c2) = if constants.is_row {
              (tr_min_h, tr_max_h)
            } else {
              (tr_min_w, tr_max_w)
            }
            Definite(
              flex_clamp_f64(
                if av2 < 0.0 {
                  0.0
                } else {
                  av2
                },
                tmin_c2,
                tmax_c2,
              ),
            )
          } else {
            MaxContent
          }
          let child_avail : SizeSpace = if constants.is_row {
            { width: MinContent, height: avail_cross, }
          } else {
            { width: avail_cross, height: MinContent, }
          }
          let measured = tree.measure_child_size(
            item.node,
            LayoutInput::compute_size_axis(
              child_avail,
              if constants.is_row {
                Horizontal
              } else {
                Vertical
              },
              known_width=if constants.is_row { None } else { cross_from_size },
              known_height=if constants.is_row { cross_from_size } else { None },
              parent_width=flex_child_parent_width(constants),
              parent_height=flex_child_parent_height(constants),
              sizing_mode=ContentSize,
            ),
            measure,
          )
          let mut min_content = if constants.is_row {
            measured.width
          } else {
            measured.height
          }
          match main_from_size {
            Some(s) => if min_content > s { min_content = s }
            None => ()
          }
          match transferred_max_main {
            Some(hi) => if min_content > hi { min_content = hi }
            None => ()
          }
          if min_content < pb_main {
            pb_main
          } else {
            min_content
          }
        }
      other => {
        let resolved_style_min = match
          flex_resolve_dimension(other, percent_main) {
          Some(v) => Some(v + adj_main)
          None => None
        }
        item.style_min_main = resolved_style_min
        match resolved_style_min {
          Some(v) => v
          None => 0.0
        }
      }
    }
    // taffy `maybe_clamp`: max first, then min, so min wins when min > max.
    let mut hypo = basis
    match transferred_max_main {
      Some(hi) => if hypo > hi { hypo = hi }
      None => ()
    }
    let hypo_min = match transferred_min_main {
      Some(tm) =>
        if tm > item.resolved_minimum_main {
          tm
        } else {
          item.resolved_minimum_main
        }
      None => item.resolved_minimum_main
    }
    if hypo < hypo_min {
      hypo = hypo_min
    }
    if hypo < pb_main {
      hypo = pb_main
    }
    item.hypothetical_main = hypo
    item.target_main = hypo
    item.hypothetical_outer_main = hypo + item.margin_main_sum()
  }
}

///|
/// Collect items into lines. Index-based (no borrows).
/// `known_main_size_is_definite` gates wrapping; when indefinite, MaxContent
/// stays single-line while Definite/MinContent still wrap (row-vs-available).
pub fn flex_collect_lines(
  items : ArrayView[FlexItem],
  is_wrap : Bool,
  known_main_size_is_definite : Bool,
  main_available : AvailableSpace,
  gap_main : Double,
) -> Array[FlexLine] {
  let n = items.length()
  let lines : Array[FlexLine] = []
  if n == 0 {
    return lines
  }
  if !is_wrap {
    lines.push(FlexLine::new(start=0, count=n))
    return lines
  }
  if !known_main_size_is_definite {
    match main_available {
      MaxContent => {
        lines.push(FlexLine::new(start=0, count=n))
        return lines
      }
      MinContent | Definite(_) => ()
    }
  }
  match main_available {
    MaxContent => {
      lines.push(FlexLine::new(start=0, count=n))
      lines
    }
    MinContent => {
      for i = 0; i < n; i = i + 1 {
        lines.push(FlexLine::new(start=i, count=1))
      }
      lines
    }
    Definite(limit) => {
      // Allow tiny IEEE-754 ULP drift (e.g., `(sum + padding) - padding` across power-of-2 boundaries)
      let wrap_eps = 1.0e-6
      let mut start = 0
      while start < n {
        let mut line_length = 0.0
        let mut end = start
        while end < n {
          let gap = if end == start { 0.0 } else { gap_main }
          let next_len = line_length + items[end].hypothetical_outer_main + gap
          if next_len > limit + wrap_eps && end != start {
            break
          }
          line_length = next_len
          end = end + 1
        }
        lines.push(FlexLine::new(start~, count=end - start))
        start = end
      }
      lines
    }
  }
}

///|
/// Distribute free space on one line (`resolve_flexible_lengths`).
pub fn flex_resolve_flexible_lengths(
  items : ArrayView[FlexItem],
  line : FlexLine,
  inner_main : Double?,
  gap_main : Double,
  allow_shrink~ : Bool = true,
) -> Unit {
  let end = line.start + line.count
  let n = line.count
  if n <= 0 || line.start < 0 || end > items.length() {
    return
  }
  let gap_sum = flex_sum_axis_gaps(gap_main, n)
  let mut hypo_sum = 0.0
  for i = line.start; i < end; i = i + 1 {
    // SAFETY: `0 <= line.start <= i < end <= items.length()` guarded above.
    hypo_sum = hypo_sum + items.unsafe_get(i).hypothetical_outer_main
  }
  let used_factor = gap_sum + hypo_sum
  let container = match inner_main {
    Some(v) => v
    None => used_factor
  }
  let growing = used_factor < container
  let shrinking = allow_shrink && used_factor > container
  let exactly = !growing && !shrinking
  for i = line.start; i < end; i = i + 1 {
    let item = items.unsafe_get(i)
    item.target_main = item.hypothetical_main
    let freeze = exactly ||
      (item.flex_grow == 0.0 && item.flex_shrink == 0.0) ||
      (growing && item.flex_basis > item.hypothetical_main) ||
      (shrinking && item.flex_basis < item.hypothetical_main)
    item.frozen = freeze
    item.outer_target_main = item.target_main + item.margin_main_sum()
  }
  if exactly {
    return
  }
  let mut used_space = gap_sum
  for i = line.start; i < end; i = i + 1 {
    let item = items.unsafe_get(i)
    let add = if item.frozen {
      item.outer_target_main
    } else {
      item.flex_basis + item.margin_main_sum()
    }
    used_space = used_space + add
  }
  let initial_free = container - used_space
  while true {
    let mut all_frozen = true
    for i = line.start; i < end; i = i + 1 {
      if !items.unsafe_get(i).frozen {
        all_frozen = false
      }
    }
    if all_frozen {
      break
    }
    used_space = gap_sum
    let mut sum_grow = 0.0
    let mut sum_shrink = 0.0
    let mut sum_scaled_shrink = 0.0
    for i = line.start; i < end; i = i + 1 {
      let item = items.unsafe_get(i)
      if item.frozen {
        used_space = used_space + item.outer_target_main
      } else {
        used_space = used_space + item.flex_basis + item.margin_main_sum()
        sum_grow = sum_grow + item.flex_grow
        sum_shrink = sum_shrink + item.flex_shrink
        sum_scaled_shrink = sum_scaled_shrink +
          item.inner_flex_basis * item.flex_shrink
      }
    }
    let mut free = container - used_space
    if growing && sum_grow < 1.0 && sum_grow > 0.0 {
      let scaled = initial_free * sum_grow
      if scaled.abs() < free.abs() {
        free = scaled
      }
    } else if shrinking && sum_shrink < 1.0 && sum_shrink > 0.0 {
      let scaled = initial_free * sum_shrink
      if scaled.abs() < free.abs() {
        free = scaled
      }
    }
    if free != 0.0 {
      if growing && sum_grow > 0.0 {
        for i = line.start; i < end; i = i + 1 {
          let item = items.unsafe_get(i)
          if !item.frozen {
            item.target_main = item.flex_basis +
              free * (item.flex_grow / sum_grow)
          }
        }
      } else if shrinking && sum_scaled_shrink > 0.0 {
        for i = line.start; i < end; i = i + 1 {
          let item = items.unsafe_get(i)
          if !item.frozen {
            let scaled = item.inner_flex_basis * item.flex_shrink
            item.target_main = item.flex_basis +
              free * (scaled / sum_scaled_shrink)
          }
        }
      }
    }
    let mut total_violation = 0.0
    for i = line.start; i < end; i = i + 1 {
      let item = items.unsafe_get(i)
      if item.frozen {
        continue
      }
      let unclamped = item.target_main
      // taffy `maybe_clamp(resolved_min, max)`: min wins over max.
      let mut clamped = unclamped
      match item.max_main {
        Some(hi) => if clamped > hi { clamped = hi }
        None => ()
      }
      if clamped < item.resolved_minimum_main {
        clamped = item.resolved_minimum_main
      }
      if clamped < 0.0 {
        clamped = 0.0
      }
      item.violation = clamped - unclamped
      item.target_main = clamped
      item.outer_target_main = clamped + item.margin_main_sum()
      total_violation = total_violation + item.violation
    }
    for i = line.start; i < end; i = i + 1 {
      let item = items.unsafe_get(i)
      if item.frozen {
        continue
      }
      if total_violation > 0.0 {
        item.frozen = item.violation > 0.0
      } else if total_violation < 0.0 {
        item.frozen = item.violation < 0.0
      } else {
        item.frozen = true
      }
    }
  }
}

///|
/// `flex_refresh_targets_as_outer` layout helper.
pub fn flex_refresh_targets_as_outer(items : ArrayView[FlexItem]) -> Unit {
  for item in items {
    item.outer_target_main = item.target_main + item.margin_main_sum()
    item.hypothetical_outer_main = item.hypothetical_main +
      item.margin_main_sum()
  }
}

///|
/// `flex_determine_hypothetical_cross` layout helper.
pub fn flex_determine_hypothetical_cross(
  tree : LayoutTree,
  items : ArrayView[FlexItem],
  lines : ArrayView[FlexLine],
  constants : FlexAlgoConstants,
  available_space : SizeSpace,
  measure : (LayoutInput, NodeId, LeafContext?, LayoutStyle) -> LayoutOutput,
) -> Unit {
  // The parent's definite cross size is a cap even when this container's
  // own cross size is auto. Otherwise a column item reports its
  // max-content width and paints wider than the column.
  let offered_cross = if constants.is_row {
    available_space.height
  } else {
    available_space.width
  }
  let container_cross : Double? = if constants.has_definite_cross {
    Some(constants.inner_cross)
  } else {
    match offered_cross {
      Definite(v) => Some(v)
      _ => None
    }
  }
  for line in lines {
    let end = line.start + line.count
    for i = line.start; i < end; i = i + 1 {
      let item = items[i]
      let style = tree.style(item.node)
      let basis = container_cross
      let (min_dim, max_dim) = if constants.is_row {
        (style.min_height, style.max_height)
      } else {
        (style.min_width, style.max_width)
      }
      let (adj_w, adj_h) = style_box_sizing_adjustment(style)
      let adj_cross = if constants.is_row { adj_h } else { adj_w }
      let (pb_w, pb_h) = style_padding_border_axes(style)
      let pb_cross = if constants.is_row { pb_h } else { pb_w }
      let min_cross = match flex_resolve_dimension(min_dim, basis) {
        Some(v) => Some(v + adj_cross)
        None => None
      }
      let max_cross = match flex_resolve_dimension(max_dim, basis) {
        Some(v) => Some(v + adj_cross)
        None => None
      }
      // Transferred min/max cross sizes (through aspect-ratio) clamp the
      // hypothetical cross size and its available space.
      let (min_cross_t, max_cross_t) = {
        let main_basis_h = if constants.is_row {
          flex_child_parent_width(constants)
        } else {
          flex_child_parent_height(constants)
        }
        let (main_min_dim, main_max_dim) = if constants.is_row {
          (style.min_width, style.max_width)
        } else {
          (style.min_height, style.max_height)
        }
        let adj_main_h = if constants.is_row { adj_w } else { adj_h }
        let raw_main_min = match
          flex_resolve_dimension(main_min_dim, main_basis_h) {
          Some(v) => Some(v + adj_main_h)
          None => None
        }
        let raw_main_max = match
          flex_resolve_dimension(main_max_dim, main_basis_h) {
          Some(v) => Some(v + adj_main_h)
          None => None
        }
        if style.aspect_ratio is Some(_) {
          let (tmn_w, tmn_h) = if constants.is_row {
            size_apply_aspect_ratio(raw_main_min, min_cross, style.aspect_ratio)
          } else {
            size_apply_aspect_ratio(min_cross, raw_main_min, style.aspect_ratio)
          }
          let (tmx_w, tmx_h) = if constants.is_row {
            size_apply_aspect_ratio(raw_main_max, max_cross, style.aspect_ratio)
          } else {
            size_apply_aspect_ratio(max_cross, raw_main_max, style.aspect_ratio)
          }
          if constants.is_row {
            (tmn_h, tmx_h)
          } else {
            (tmn_w, tmx_w)
          }
        } else {
          (min_cross, max_cross)
        }
      }
      let cross_dim_style = if constants.is_row {
        style.height
      } else {
        style.width
      }
      // CSS Sizing Level 4: when cross dimension is Auto and aspect-ratio is
      // set, derive the hypothetical cross size from the resolved target_main
      // (after flex-grow / flex-shrink).
      let cross_is_auto = cross_dim_style == Auto
      match style.aspect_ratio {
        Some(ratio) if ratio > 0.0 && cross_is_auto && item.target_main > 0.0 => {
          let derived = if constants.is_row {
            item.target_main / ratio
          } else {
            item.target_main * ratio
          }
          let cross0 = flex_clamp_f64(derived, min_cross_t, max_cross_t)
          let cross = if cross0 < pb_cross { pb_cross } else { cross0 }
          item.hypothetical_cross = cross
          item.target_cross = cross
          continue
        }
        _ => ()
      }
      // Cross sizing keyword (`min-content` / `max-content` / `fit-content` / `stretch`).
      let cross_stretch : Double? = match container_cross {
        Some(v) => {
          let s = flex_divided_cross_space(constants, v) -
            item.margin_cross_start -
            item.margin_cross_end
          Some(if s > 0.0 { s } else { 0.0 })
        }
        None => None
      }
      let kw_cross = resolve_sizing_keyword(
        cross_dim_style, cross_stretch, container_cross,
      )
      match kw_cross {
        Some(Exact(v)) => {
          let cross0 = flex_clamp_f64(v, min_cross, max_cross)
          let cross = if cross0 < pb_cross { pb_cross } else { cross0 }
          item.hypothetical_cross = cross
          item.target_cross = cross
          continue
        }
        _ => ()
      }
      if item.target_cross > 0.0 || item.hypothetical_cross > 0.0 {
        continue
      }
      let stretched_cross = item.align_self == Stretch &&
        !item.margin_cross_start_auto &&
        !item.margin_cross_end_auto &&
        cross_is_auto
      let item_style_h = tree.style(item.node)
      let cross_indefinite_avail = item.style_cross_size is None &&
        tree.child_count(item.node) > 0 &&
        !stretched_cross &&
        (
          constants.is_row ||
          (
            item_style_h.display == Flex &&
            (
              !item_style_h.flex_direction.is_row() ||
              !item_style_h.flex_wrap.is_wrap()
            )
          )
        )
      let avail_cross : AvailableSpace = match kw_cross {
        Some(Measure(avs)) => avs
        _ =>
          if cross_indefinite_avail {
            // Propagate an outer min-content constraint (e.g. a grid
            // min-content track measuring this container) instead of
            // measuring children at max-content.
            match offered_cross {
              MinContent => MinContent
              _ => MaxContent
            }
          } else {
            match container_cross {
              Some(v) => {
                let avail_v = flex_divided_cross_space(constants, v) -
                  item.margin_cross_start -
                  item.margin_cross_end
                let limited = flex_clamp_size(
                  Some(if avail_v < 0.0 { 0.0 } else { avail_v }),
                  min_cross_t,
                  max_cross_t,
                )
                Definite(limited.unwrap())
              }
              // No definite container cross size: propagate the outer
              // constraint (MinContent/MaxContent) like upstream
              // `determine_hypothetical_cross_size` instead of forcing
              // MaxContent.
              None => offered_cross
            }
          }
      }
      let available : SizeSpace = if constants.is_row {
        { width: Definite(item.target_main), height: avail_cross, }
      } else {
        { width: avail_cross, height: Definite(item.target_main), }
      }
      let measured = tree.measure_child_size(
        item.node,
        LayoutInput::compute_size_axis(
          available,
          if constants.is_row {
            Vertical
          } else {
            Horizontal
          },
          known_width=if constants.is_row {
            Some(item.target_main)
          } else {
            None
          },
          known_height=if constants.is_row {
            None
          } else if constants.has_definite_main || item.flex_basis_is_definite {
            Some(item.target_main)
          } else {
            None
          },
          parent_width=flex_child_parent_width(constants),
          parent_height=flex_child_parent_height(constants),
          sizing_mode=ContentSize,
        ),
        measure,
      )
      if !measured.baseline.is_nan() {
        item.first_baseline = Some(measured.baseline)
      }
      let raw = if constants.is_row { measured.height } else { measured.width }
      // No cap at the container cross size: fixed/content-derived cross
      // sizes overflow (upstream `determine_hypothetical_cross_size` only
      // clamps by the item's transferred min/max cross sizes).
      let capped = raw
      let cross0 = flex_clamp_f64(capped, min_cross_t, max_cross_t)
      let cross = if cross0 < pb_cross { pb_cross } else { cross0 }
      item.hypothetical_cross = cross
      item.target_cross = cross
    }
  }
}

///|
fn collect_subtree_layout_state(
  tree : LayoutTree,
  node : NodeId,
  out : Array[(NodeId, LayoutBox, (LayoutInput, LayoutOutput)?)],
) -> Unit {
  out.push((node, tree.unrounded_layout(node), tree.get_last(node)))
  let count = tree.child_count(node)
  for i = 0; i < count; i = i + 1 {
    collect_subtree_layout_state(tree, tree.get_child_id(node, i), out)
  }
}

///|
fn flex_calculate_children_base_lines_for_mode(
  tree : LayoutTree,
  items : ArrayView[FlexItem],
  lines : ArrayView[FlexLine],
  constants : FlexAlgoConstants,
  parent_is_perform_layout : Bool,
  measure : (LayoutInput, NodeId, LeafContext?, LayoutStyle) -> LayoutOutput,
) -> Unit {
  if !constants.is_row {
    return
  }
  for line in lines {
    let end = line.start + line.count
    let mut n_base = 0
    for i = line.start; i < end; i = i + 1 {
      if flex_participates_in_baseline_alignment(items[i], true) {
        n_base = n_base + 1
      }
    }
    if n_base == 0 {
      continue
    }
    for i = line.start; i < end; i = i + 1 {
      let item = items[i]
      if !flex_participates_in_baseline_alignment(item, true) {
        continue
      }
      let available : SizeSpace = {
        width: Definite(item.target_main),
        height: MaxContent,
      }
      let is_leaf = tree.child_count(item.node) == 0
      // taffy measures container baselines under PerformLayout so percentage/styled
      // sizes on the item itself do not short-circuit baseline generation. For leaves,
      // ComputeSize gives identical output without overwriting `unrounded_layout`; for
      // containers when the parent is probing (`!parent_is_perform_layout`), snapshot
      // and restore subtree layout state so baseline items aren't left at `(0, 0)`.
      let st_i = tree.style(item.node)
      let measure_input = {
        ..LayoutInput::compute_size_axis(
          available,
          Both,
          known_width=Some(item.target_main),
          known_height=if item.target_cross > 0.0 &&
            flex_item_height_is_definite(item, st_i, constants) {
            Some(item.target_cross)
          } else {
            None
          },
          parent_width=flex_child_parent_width(constants),
          parent_height=flex_child_parent_height(constants),
          sizing_mode=ContentSize,
        ),
        run_mode: if is_leaf {
          ComputeSize
        } else {
          PerformLayout
        },
      }
      let saved : Array[(NodeId, LayoutBox, (LayoutInput, LayoutOutput)?)] = []
      if !is_leaf && !parent_is_perform_layout {
        collect_subtree_layout_state(tree, item.node, saved)
      }
      let measured = tree.compute_child_layout(
        item.node,
        measure_input,
        measure,
      )
      if !saved.is_empty() {
        for entry in saved {
          let (nid, prev_box, prev_last) = entry
          tree.set_unrounded_layout(nid, prev_box)
          tree.set_last(nid, prev_last)
          tree.cache_clear_final_only(nid)
        }
      }
      match measured.first_baseline {
        Some(b0) => item.first_baseline = Some(b0)
        None => ()
      }
      // taffy `child_first_baseline`: scroll containers clamp the baseline to
      // their border box (synthesizing from the bottom edge when none reported).
      let raw_base = match item.first_baseline {
        Some(b) => b
        None => measured.height
      }
      let base = if st_i.overflow_y.is_scroll_container() {
        let clamped = if raw_base > measured.height {
          measured.height
        } else {
          raw_base
        }
        if clamped < 0.0 {
          0.0
        } else {
          clamped
        }
      } else {
        raw_base
      }
      item.baseline = base + item.margin_cross_start
    }
  }
}

///|
/// Compute baselines for row flex items participating in baseline alignment,
/// falling back to `measured.height` when a child reports `first_baseline: None`.
pub fn flex_calculate_children_base_lines(
  tree : LayoutTree,
  items : ArrayView[FlexItem],
  lines : ArrayView[FlexLine],
  constants : FlexAlgoConstants,
  measure : (LayoutInput, NodeId, LeafContext?, LayoutStyle) -> LayoutOutput,
) -> Unit {
  flex_calculate_children_base_lines_for_mode(
    tree, items, lines, constants, true, measure,
  )
}

///|
/// Containing-block width a flex item resolves its own percentages against: the
/// container's content-box width when it is definite. Without it the child falls
/// back to its *available* width, which after flexing is the item's own size
/// (`max-w-[80%]` would then apply twice).
fn flex_child_parent_width(constants : FlexAlgoConstants) -> Double? {
  if constants.is_row {
    if constants.known_main_size_is_definite || constants.has_definite_main {
      Some(constants.inner_main)
    } else {
      None
    }
  } else if constants.has_definite_cross {
    Some(constants.inner_cross)
  } else {
    None
  }
}

///|
/// Containing-block height counterpart of `flex_child_parent_width`.
fn flex_child_parent_height(constants : FlexAlgoConstants) -> Double? {
  if constants.is_row {
    if constants.has_definite_cross {
      Some(constants.inner_cross)
    } else {
      None
    }
  } else if constants.known_main_size_is_definite {
    Some(constants.inner_main)
  } else {
    None
  }
}
