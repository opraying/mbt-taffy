/// - **Overlay**: c-procedural — Flexbox cross-axis line sizing, item alignment, `align-content`, and auto-margin distribution.

///|
/// `flex_determine_line_cross_sizes` layout helper.
pub fn flex_determine_line_cross_sizes(
  items : ArrayView[FlexItem],
  lines : ArrayView[FlexLine],
  constants : FlexAlgoConstants,
) -> Unit {
  for line in lines {
    let end = line.start + line.count
    let mut max_baseline = 0.0
    let mut has_baseline = false
    for i = line.start; i < end; i = i + 1 {
      if flex_participates_in_baseline_alignment(items[i], constants.is_row) {
        has_baseline = true
        if items[i].baseline > max_baseline {
          max_baseline = items[i].baseline
        }
      }
    }
    let mut max_cross = 0.0
    for i = line.start; i < end; i = i + 1 {
      let item = items[i]
      let outer = item.target_cross +
        item.margin_cross_start +
        item.margin_cross_end
      let contrib = if has_baseline &&
        flex_participates_in_baseline_alignment(item, constants.is_row) {
        max_baseline - item.baseline + outer
      } else {
        outer
      }
      if contrib > max_cross {
        max_cross = contrib
      }
    }
    line.cross_size = max_cross
  }
}

///|
/// `flex_sum_line_cross` layout helper.
pub fn flex_sum_line_cross(
  lines : ArrayView[FlexLine],
  gap_cross : Double,
) -> Double {
  let n = lines.length()
  if n == 0 {
    return 0.0
  }
  let mut sum = 0.0
  for line in lines {
    sum = sum + line.cross_size
  }
  sum + flex_sum_axis_gaps(gap_cross, n)
}

///|
/// `flex_determine_used_cross` layout helper.
pub fn flex_determine_used_cross(
  tree : LayoutTree,
  items : ArrayView[FlexItem],
  lines : ArrayView[FlexLine],
  _constants : FlexAlgoConstants,
) -> Unit {
  for line in lines {
    let end = line.start + line.count
    for i = line.start; i < end; i = i + 1 {
      let item = items[i]
      let style = tree.require(item.node).style
      let cross_dim = if _constants.is_row { style.height } else { style.width }
      let cross_is_auto = match cross_dim {
        Auto => true
        _ => false
      }
      if item.align_self == Stretch && cross_is_auto {
        let stretched = line.cross_size -
          item.margin_cross_start -
          item.margin_cross_end
        // taffy `determine_used_cross_size`: the stretched size still honours
        // the item's cross min/max (`maybe_clamp`, min wins).
        let basis = Some(_constants.inner_cross)
        let (min_dim, max_dim) = if _constants.is_row {
          (style.min_height, style.max_height)
        } else {
          (style.min_width, style.max_width)
        }
        let clamped = flex_clamp_size(
          Some(if stretched < 0.0 { 0.0 } else { stretched }),
          flex_resolve_dimension(min_dim, basis),
          flex_resolve_dimension(max_dim, basis),
        )
        item.target_cross = clamped.unwrap()
      }
    }
  }
}

///|
/// `flex_align_items_cross` layout helper.
pub fn flex_align_items_cross(
  items : ArrayView[FlexItem],
  lines : ArrayView[FlexLine],
  constants : FlexAlgoConstants,
) -> Unit {
  for line in lines {
    let end = line.start + line.count
    let mut max_baseline = 0.0
    for i = line.start; i < end; i = i + 1 {
      if flex_participates_in_baseline_alignment(items[i], constants.is_row) {
        if items[i].baseline > max_baseline {
          max_baseline = items[i].baseline
        }
      }
    }
    for i = line.start; i < end; i = i + 1 {
      let item = items[i]
      let outer = item.target_cross +
        item.margin_cross_start +
        item.margin_cross_end
      let free = line.cross_size - outer
      let align_off = match item.align_self {
        FlexStart | Stretch | Normal => 0.0
        FlexEnd => free
        Center => free / 2.0
        Baseline =>
          if constants.is_row && !constants.is_wrap_reverse {
            max_baseline - item.baseline
          } else {
            0.0
          }
      }
      item.offset_cross = item.margin_cross_start + align_off
    }
  }
}

///|
/// taffy `apply_alignment_fallback` (Safe + AlignContent).
fn flex_apply_alignment_fallback(
  free_space : Double,
  num_items : Int32,
  alignment_mode : AlignContent,
  is_safe : Bool,
) -> AlignContent {
  if is_safe && free_space < 0.0 {
    match alignment_mode {
      Start | End | FlexStart | FlexEnd | Center => Start
      Stretch | SpaceBetween | SpaceAround | SpaceEvenly => alignment_mode
    }
  } else if num_items <= 1 {
    match alignment_mode {
      SpaceBetween => FlexStart
      SpaceAround | SpaceEvenly => Center
      other => other
    }
  } else {
    alignment_mode
  }
}

///|
/// taffy `compute_alignment_offset` for AlignContent (+ gap for non-first).
fn flex_compute_alignment_offset(
  free_space : Double,
  num_items : Int32,
  gap : Double,
  alignment_mode : AlignContent,
  layout_is_flex_reversed : Bool,
  is_first : Bool,
) -> Double {
  let fallback = if num_items <= 1 { true } else { free_space < 0.0 }
  let mode = flex_apply_alignment_fallback(
    free_space, num_items, alignment_mode, fallback,
  )
  if is_first {
    match mode {
      Start => 0.0
      FlexStart => if layout_is_flex_reversed { free_space } else { 0.0 }
      End => free_space
      FlexEnd => if layout_is_flex_reversed { 0.0 } else { free_space }
      Center => free_space / 2.0
      Stretch => 0.0
      SpaceBetween => 0.0
      SpaceAround =>
        if free_space >= 0.0 {
          free_space / (2.0 * num_items.to_double())
        } else {
          free_space / 2.0
        }
      SpaceEvenly =>
        if free_space >= 0.0 {
          free_space / (num_items.to_double() + 1.0)
        } else {
          free_space / 2.0
        }
    }
  } else {
    let gap_v = if free_space >= 0.0 { gap } else { 0.0 }
    match mode {
      Start => gap_v
      FlexStart => gap_v
      End => gap_v
      FlexEnd => gap_v
      Center => gap_v
      Stretch => gap_v
      SpaceBetween => gap_v + free_space / (num_items.to_double() - 1.0)
      SpaceAround =>
        if free_space >= 0.0 {
          gap_v + free_space / num_items.to_double()
        } else {
          gap_v
        }
      SpaceEvenly =>
        if free_space >= 0.0 {
          gap_v + free_space / (num_items.to_double() + 1.0)
        } else {
          gap_v
        }
    }
  }
}

///|
/// taffy `handle_align_content_stretch` — grow line cross when free space > 0.
pub fn flex_handle_align_content_stretch(
  items : ArrayView[FlexItem],
  lines : ArrayView[FlexLine],
  constants : FlexAlgoConstants,
) -> Unit {
  ignore(items)
  if constants.align_content != AlignContent::Stretch {
    return
  }
  if !constants.has_definite_cross {
    return
  }
  let n = lines.length()
  if n == 0 {
    return
  }
  let total = flex_sum_line_cross(lines, constants.gap_cross)
  let free = constants.inner_cross - total
  if free <= 0.0 {
    return
  }
  let add = free / n.to_double()
  for line in lines {
    line.cross_size = line.cross_size + add
  }
}

///|
/// taffy `align_flex_lines_per_align_content` — set each line's `offset_cross`.
pub fn flex_align_flex_lines(
  lines : ArrayView[FlexLine],
  constants : FlexAlgoConstants,
) -> Unit {
  let n = lines.length()
  if n == 0 {
    return
  }
  let total = flex_sum_line_cross(lines, constants.gap_cross)
  let free = constants.inner_cross - total
  let mode = constants.align_content
  let rev = constants.is_wrap_reverse
  // wrap-reverse: reverse-enumerate so the last collected line is is_first.
  if rev {
    for i = 0; i < n; i = i + 1 {
      let line = lines[n - 1 - i]
      line.offset_cross = flex_compute_alignment_offset(
        free,
        n,
        constants.gap_cross,
        mode,
        rev,
        i == 0,
      )
    }
  } else {
    for i = 0; i < n; i = i + 1 {
      let line = lines[i]
      line.offset_cross = flex_compute_alignment_offset(
        free,
        n,
        constants.gap_cross,
        mode,
        rev,
        i == 0,
      )
    }
  }
}

///|

///|
/// CSS flexbox §9.5: remaining main free space → auto margins equally (lite).
pub fn flex_distribute_main_auto_margins(
  items : ArrayView[FlexItem],
  lines : ArrayView[FlexLine],
  constants : FlexAlgoConstants,
) -> Unit {
  for li = 0; li < lines.length(); li = li + 1 {
    let line = lines[li]
    let end = line.start + line.count
    let gap_sum = flex_sum_axis_gaps(constants.gap_main, line.count)
    let mut used = gap_sum
    let mut n_auto = 0
    for i = line.start; i < end; i = i + 1 {
      used = used + items[i].outer_target_main
      if items[i].margin_main_start_auto {
        n_auto = n_auto + 1
      }
      if items[i].margin_main_end_auto {
        n_auto = n_auto + 1
      }
    }
    let free = constants.inner_main - used
    if free > 0.0 && n_auto > 0 {
      let each = free / n_auto.to_double()
      for i = line.start; i < end; i = i + 1 {
        if items[i].margin_main_start_auto {
          items[i].margin_main_start = each
        }
        if items[i].margin_main_end_auto {
          items[i].margin_main_end = each
        }
        items[i].outer_target_main = items[i].target_main +
          items[i].margin_main_sum()
      }
    }
  }
}
