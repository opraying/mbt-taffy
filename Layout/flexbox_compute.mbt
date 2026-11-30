/// - **Overlay**: c-procedural — CSS Flexbox container layout engine (`FlexItem`, `FlexAlgoConstants`, `compute_flexbox_layout`).

///|
/// First slice of taffy 0.15 `compute/flexbox.rs` into `LayoutTree`.
/// Source mirror: `taffy 0.15 src/compute/flexbox.rs`.
/// Full preliminary / line collect / flexible lengths still TODO.

///|
/// `AlignItems::Normal` → Stretch (taffy `resolve_normal_alignment`).
pub fn flex_resolve_normal_alignment(alignment : AlignItems) -> AlignItems {
  match alignment {
    Normal => Stretch
    other => other
  }
}

///|
/// Sum of gaps between `num_items` flex items (`sum_axis_gaps`).
pub fn flex_sum_axis_gaps(gap : Double, num_items : Int32) -> Double {
  if num_items <= 1 {
    0.0
  } else {
    gap * (num_items - 1).to_double()
  }
}

///|
/// Resolve a style Dimension against an optional parent axis size.
pub fn flex_resolve_dimension(dim : Dimension, parent : Double?) -> Double? {
  match dim {
    Auto | Fr(_) => None
    Length(v) => Some(v)
    Percent(p) =>
      match parent {
        None => None
        Some(basis) => Some(p * basis)
      }
  }
}

///|
/// Clamp `size` into [min, max] when present. Matches taffy `maybe_clamp`
/// (`base.min(max).max(min)`): when min > max, min wins (CSS).
pub fn flex_clamp_size(size : Double?, min : Double?, max : Double?) -> Double? {
  match size {
    None => None
    Some(v) => {
      let mut out = v
      match max {
        Some(hi) => if out > hi { out = hi }
        None => ()
      }
      match min {
        Some(lo) => if out < lo { out = lo }
        None => ()
      }
      Some(out)
    }
  }
}

///|
/// Edges sum on both axes → Size (padding+border contribution).
pub fn flex_edges_sum_axes(e : Edges) -> (Double, Double) {
  (e.horizontal(), e.vertical())
}

///|
/// Intermediate flex item (subset of taffy `FlexItem`).
#derive(Debug)
pub(all) struct FlexItem {
  node : NodeId
  order : UInt32
  mut flex_grow : Double
  mut flex_shrink : Double
  mut flex_basis : Double
  mut inner_flex_basis : Double
  mut flex_basis_is_definite : Bool
  mut violation : Double
  mut frozen : Bool
  mut target_main : Double
  mut target_cross : Double
  mut outer_target_main : Double
  mut offset_main : Double
  mut offset_cross : Double
  mut hypothetical_main : Double
  mut hypothetical_cross : Double
  mut hypothetical_outer_main : Double
  mut resolved_minimum_main : Double
  mut max_main : Double?
  mut align_self : AlignItems
  mut margin_main_start : Double
  mut margin_main_end : Double
  mut margin_cross_start : Double
  mut margin_cross_end : Double
  mut margin_main_start_auto : Bool
  mut margin_main_end_auto : Bool
  mut margin_cross_start_auto : Bool
  mut margin_cross_end_auto : Bool
  mut baseline : Double
  mut first_baseline : Double?
  mut overflow_main : LayoutOverflow
}

///|
/// `FlexItem::new` layout helper.
pub fn FlexItem::new(node : NodeId, order~ : UInt32) -> FlexItem {
  {
    node,
    order,
    flex_grow: 0.0,
    flex_shrink: 0.0,
    flex_basis: 0.0,
    inner_flex_basis: 0.0,
    flex_basis_is_definite: false,
    violation: 0.0,
    frozen: false,
    target_main: 0.0,
    target_cross: 0.0,
    outer_target_main: 0.0,
    offset_main: 0.0,
    offset_cross: 0.0,
    hypothetical_main: 0.0,
    hypothetical_cross: 0.0,
    hypothetical_outer_main: 0.0,
    resolved_minimum_main: 0.0,
    max_main: None,
    align_self: Stretch,
    margin_main_start: 0.0,
    margin_main_end: 0.0,
    margin_cross_start: 0.0,
    margin_cross_end: 0.0,
    margin_main_start_auto: false,
    margin_main_end_auto: false,
    margin_cross_start_auto: false,
    margin_cross_end_auto: false,
    baseline: 0.0,
    first_baseline: None,
    overflow_main: Visible,
  }
}

///|
/// `FlexItem::margin_main_sum` layout helper.
pub fn FlexItem::margin_main_sum(self : FlexItem) -> Double {
  self.margin_main_start + self.margin_main_end
}

///|
/// Cached constants for one flex container pass (subset of taffy `AlgoConstants`).
#derive(Debug)
pub(all) struct FlexAlgoConstants {
  dir : FlexDirection
  is_row : Bool
  /// CSS direction:rtl (row main reverse / column cross reverse lite).
  is_rtl : Bool
  mut is_wrap : Bool
  is_wrap_reverse : Bool
  gap_main : Double
  gap_cross : Double
  justify_content : AlignContent
  align_items : AlignItems
  align_content : AlignContent
  mut container_main : Double
  mut container_cross : Double
  mut inner_main : Double
  mut inner_cross : Double
  content_box_main : Double
  content_box_cross : Double
  mut has_definite_main : Bool
  mut has_definite_cross : Bool
  /// Styled/inputs known main is definite (not parent-available fallback).
  known_main_size_is_definite : Bool
  mut min_main : Double?
  mut max_main : Double?
  is_scroll_main : Bool
}

///|
/// Build AlgoConstants from container style + known outer size (partial).
pub fn flex_algo_constants(
  style : LayoutStyle,
  known_width : Double?,
  known_height : Double?,
) -> FlexAlgoConstants {
  let is_row = style.flex_direction.is_row()
  let (pad_w, pad_h) = flex_edges_sum_axes(style.padding)
  // margin not in content-box inset here; padding only until border lands
  let inset_w = pad_w
  let inset_h = pad_h
  let (known_main, known_cross) = if is_row {
    (known_width, known_height)
  } else {
    (known_height, known_width)
  }
  let (inset_main, inset_cross) = if is_row {
    (inset_w, inset_h)
  } else {
    (inset_h, inset_w)
  }
  let known_main_size_is_definite = match known_main {
    Some(_) => true
    None => false
  }
  let (min_main, max_main) = if is_row {
    (
      flex_resolve_dimension(style.min_width, known_width),
      flex_resolve_dimension(style.max_width, known_width),
    )
  } else {
    (
      flex_resolve_dimension(style.min_height, known_height),
      flex_resolve_dimension(style.max_height, known_height),
    )
  }
  let is_scroll_main = if is_row {
    style.overflow_x == LayoutOverflow::Scroll
  } else {
    style.overflow_y == LayoutOverflow::Scroll
  }
  let eff_col_gap = if style.column_gap != 0.0 {
    style.column_gap
  } else {
    style.gap
  }
  let eff_row_gap = if style.row_gap != 0.0 { style.row_gap } else { style.gap }
  let gap_main = if is_row { eff_col_gap } else { eff_row_gap }
  let gap_cross = if is_row { eff_row_gap } else { eff_col_gap }
  {
    dir: style.flex_direction,
    is_row,
    is_rtl: style.writing_direction.is_rtl(),
    is_wrap: style.flex_wrap.is_wrap(),
    is_wrap_reverse: match style.flex_wrap {
      WrapReverse => true
      NoWrap | Wrap => false
    },
    gap_main,
    gap_cross,
    justify_content: style.justify_content,
    align_items: flex_resolve_normal_alignment(style.align_items),
    align_content: style.align_content,
    container_main: match known_main {
      Some(v) => v
      None => 0.0
    },
    container_cross: match known_cross {
      Some(v) => v
      None => 0.0
    },
    inner_main: match known_main {
      Some(v) => v - inset_main
      None => 0.0
    },
    inner_cross: match known_cross {
      Some(v) => v - inset_cross
      None => 0.0
    },
    content_box_main: inset_main,
    content_box_cross: inset_cross,
    has_definite_main: known_main_size_is_definite,
    has_definite_cross: match known_cross {
      Some(_) => true
      None => false
    },
    known_main_size_is_definite,
    min_main,
    max_main,
    is_scroll_main,
  }
}

///|
/// Style-based known outer size for a flex container (length/% against parent
/// available; Auto → intrinsic; then aspect-ratio; then min/max clamp).
pub fn flex_styled_known_size(
  style : LayoutStyle,
  parent_w : Double?,
  parent_h : Double?,
) -> (Double?, Double?) {
  style_sized_axes(style, parent_w, parent_h)
}

///|
/// Parent available axis → optional definite px.
pub fn flex_available_definite(space : AvailableSpace) -> Double? {
  match space {
    Definite(v) => Some(v)
    MinContent | MaxContent => None
  }
}

///|
/// taffy `compute_flexbox_layout` entry — short-circuit when both axes known
/// under ComputeSize; empty flex uses style/available; non-empty runs base /
/// lines / flexible / cross / place (slice 2–4).
pub fn compute_flexbox_layout(
  tree : LayoutTree,
  node : NodeId,
  inputs : LayoutInput,
  measure : (LayoutInput, NodeId, LeafContext?, LayoutStyle) -> LayoutOutput,
) -> LayoutOutput {
  let style = tree.require(node).style
  let parent_w = flex_available_definite(inputs.available.width)
  let parent_h = flex_available_definite(inputs.available.height)
  let (styled_w, styled_h) = flex_styled_known_size(style, parent_w, parent_h)
  let (pad_w, pad_h) = flex_edges_sum_axes(style.padding)
  let known_w = match inputs.known_width {
    Some(v) => Some(if v < pad_w { pad_w } else { v })
    None =>
      match styled_w {
        Some(v) => Some(if v < pad_w { pad_w } else { v })
        None => None
      }
  }
  let known_h = match inputs.known_height {
    Some(v) => Some(if v < pad_h { pad_h } else { v })
    None =>
      match styled_h {
        Some(v) => Some(if v < pad_h { pad_h } else { v })
        None => None
      }
  }
  // An auto width with a resolved max is laid out AT the max, so children
  // wrap to it. Measuring them at max-content and clamping afterwards
  // leaves the children wider than the box.
  if known_w is None {
    match flex_resolve_dimension(style.max_width, parent_w) {
      Some(cap) =>
        if cap > 0.0 {
          let capped = {
            ..inputs,
            known_width: Some(cap),
            available: { ..inputs.available, width: Definite(cap), },
          }
          return compute_flexbox_layout(tree, node, capped, measure)
        }
      None => ()
    }
  }
  if inputs.run_mode == ComputeSize {
    match (known_w, known_h) {
      (Some(width), Some(height)) => return LayoutOutput::new(width~, height~)
      _ => ()
    }
  }
  let child_count = tree.child_count(node)
  if child_count == 0 {
    let width = match known_w {
      Some(v) => v
      None =>
        match parent_w {
          Some(v) => v
          None => pad_w
        }
    }
    let height = match known_h {
      Some(v) => v
      None =>
        match parent_h {
          Some(v) => v
          None => pad_h
        }
    }
    let out = LayoutOutput::new(width~, height~)
    if inputs.run_mode == PerformLayout {
      let fclip : ClipRect? = if layout_style_clips(style) {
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
        clip: fclip,
      })
    }
    return out
  }
  // Constants from styled/inputs known only — do not feed parent available as
  // percent CB (taffy known_main_size_is_definite).
  let constants = flex_algo_constants(style, known_w, known_h)
  // Resolve container min/max main against parent available (Length/%).
  if constants.is_row {
    constants.min_main = flex_resolve_dimension(style.min_width, parent_w)
    constants.max_main = flex_resolve_dimension(style.max_width, parent_w)
  } else {
    constants.min_main = flex_resolve_dimension(style.min_height, parent_h)
    constants.max_main = flex_resolve_dimension(style.max_height, parent_h)
  }
  let items = flex_generate_anonymous_items(tree, node, constants)
  flex_apply_base_sizes(tree, items, constants, inputs.available, measure)
  let main_avail = if constants.is_row {
    inputs.available.width
  } else {
    inputs.available.height
  }
  let wrap_limit : AvailableSpace = match constants.max_main {
    Some(max_size) => {
      let available = match main_avail {
        Definite(v) => v
        MinContent | MaxContent => max_size
      }
      let available = if constants.has_definite_main {
        constants.inner_main
      } else if available < max_size {
        available
      } else {
        max_size
      }
      let limited = match constants.min_main {
        Some(mn) => if available < mn { mn } else { available }
        None => available
      }
      Definite(limited)
    }
    None =>
      // Column Auto main + definite available → MaxContent (no wrap).
      if !constants.is_row && !constants.known_main_size_is_definite {
        match main_avail {
          Definite(_) => MaxContent
          other => other
        }
      } else if constants.known_main_size_is_definite {
        Definite(constants.inner_main)
      } else if constants.is_row {
        // Row may still wrap against parent available.
        main_avail
      } else {
        main_avail
      }
  }
  let lines = flex_collect_lines(
    items,
    constants.is_wrap,
    constants.known_main_size_is_definite,
    wrap_limit,
    constants.gap_main,
  )
  for line in lines {
    flex_resolve_flexible_lengths(
      items,
      line,
      if constants.has_definite_main {
        Some(constants.inner_main)
      } else {
        None
      },
      constants.gap_main,
      allow_shrink=!constants.is_scroll_main,
    )
  }
  flex_refresh_targets_as_outer(items)
  flex_determine_hypothetical_cross(
    tree,
    items,
    lines,
    constants,
    inputs.available,
    measure,
  )
  flex_calculate_children_base_lines(tree, items, lines, constants, measure)
  flex_determine_line_cross_sizes(items, lines, constants)
  let known_main = if constants.is_row { known_w } else { known_h }
  let known_cross = if constants.is_row { known_h } else { known_w }
  let (pad_main, pad_cross) = if constants.is_row {
    (pad_w, pad_h)
  } else {
    (pad_h, pad_w)
  }
  let cross_known_early = match known_cross {
    Some(_) => true
    None => false
  }
  if cross_known_early {
    let outer = match known_cross {
      Some(v) => v
      None => 0.0
    }
    constants.container_cross = outer
    constants.inner_cross = outer - pad_cross
    constants.has_definite_cross = true
    flex_handle_align_content_stretch(items, lines, constants)
  }
  let total_line_cross = flex_sum_line_cross(lines, constants.gap_cross)
  let main_outer = match known_main {
    Some(v) => v
    None => {
      let raw_main = flex_sum_outer_main_intrinsic(items, constants.gap_main) +
        pad_main
      flex_clamp_size(Some(raw_main), constants.min_main, constants.max_main).unwrap()
    }
  }
  let (min_cross, max_cross) = if constants.is_row {
    (
      flex_resolve_dimension(style.min_height, parent_h),
      flex_resolve_dimension(style.max_height, parent_h),
    )
  } else {
    (
      flex_resolve_dimension(style.min_width, parent_w),
      flex_resolve_dimension(style.max_width, parent_w),
    )
  }
  let cross_outer = match known_cross {
    Some(v) => v
    None =>
      flex_clamp_size(Some(total_line_cross + pad_cross), min_cross, max_cross).unwrap()
  }
  if cross_known_early {
    constants.container_cross = cross_outer
    constants.inner_cross = cross_outer - pad_cross
    constants.has_definite_cross = true
  } else {
    constants.container_cross = cross_outer
    constants.inner_cross = total_line_cross
  }
  constants.container_main = main_outer
  constants.inner_main = if main_outer > pad_main {
    main_outer - pad_main
  } else {
    0.0
  }
  flex_determine_used_cross(tree, items, lines, constants)
  flex_align_items_cross(items, lines, constants)
  flex_align_flex_lines(lines, constants)
  let (width, height) = if constants.is_row {
    (main_outer, cross_outer)
  } else {
    (cross_outer, main_outer)
  }
  if inputs.run_mode == PerformLayout {
    tree.set_unrounded_layout(node, {
      order: 0U,
      z_index: style.z_index,
      x: 0.0,
      y: 0.0,
      width,
      height,
      clip: if layout_style_clips(style) {
        Some({ x: 0.0, y: 0.0, w: width, h: height, })
      } else {
        None
      },
    })
    flex_distribute_main_auto_margins(items, lines, constants)
    flex_place_items(tree, items, lines, constants, style.padding, measure)
  }
  ignore(child_count)
  ignore(
    flex_determine_available_space(
      known_w,
      known_h,
      inputs.available,
      pad_w,
      pad_h,
    ),
  )
  // Absolute/fixed children are not flex items; hand them up with their
  // static position (padding box start + margin) like block_compute does.
  let oof : Array[OofCandidate] = []
  for child in tree.children(node) {
    let cs = tree.require(child).style
    if cs.display != DisplayNone && cs.position.is_out_of_flow() {
      oof.push({
        node: child,
        position: cs.position,
        static_x: style.padding.left + cs.margin.left,
        static_y: style.padding.top + cs.margin.top,
        avoid_left: None,
        avoid_right: None,
      })
    }
  }
  let container_baseline : Double? = if items.length() > 0 {
    if constants.is_row {
      let line0 = lines[0]
      let mut found : Double? = None
      let end0 = line0.start + line0.count
      for i = line0.start; i < end0; i = i + 1 {
        let it = items[i]
        if flex_participates_in_baseline_alignment(it, true) {
          let inner_b = it.baseline - it.margin_cross_start
          found = Some(
            style.padding.top + line0.offset_cross + it.offset_cross + inner_b,
          )
          break
        }
      }
      if found is None {
        let it = items[0]
        match it.first_baseline {
          Some(b) =>
            found = Some(
              style.padding.top + line0.offset_cross + it.offset_cross + b,
            )
          None => ()
        }
      }
      found
    } else {
      match items[0].first_baseline {
        Some(b) => Some(style.padding.top + items[0].margin_main_start + b)
        None => None
      }
    }
  } else {
    None
  }
  LayoutOutput::new(width~, height~)
  .with_first_baseline(container_baseline)
  .with_oof(oof)
}
