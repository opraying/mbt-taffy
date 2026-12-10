/// - **Overlay**: c-procedural — CSS Flexbox container layout engine (`FlexItem`, `FlexAlgoConstants`, `compute_flexbox_layout`).

///|
/// First slice of taffy 0.15 `compute/flexbox.rs` into `LayoutTree`.
/// Source mirror: `taffy 0.15 src/compute/flexbox.rs`.
/// Full preliminary / line collect / flexible lengths still TODO.

///|
let empty_collapsed_items : Array[(NodeId, UInt32, Double)] = []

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
/// Build AlgoConstants from container style + known outer size (including border + scrollbar gutters).
pub fn flex_algo_constants(
  style : LayoutStyle,
  known_width : Double?,
  known_height : Double?,
) -> FlexAlgoConstants {
  let is_row = style.flex_direction.is_row()
  let (cbi_l, cbi_r, cbi_t, cbi_b) = resolve_content_box_inset(
    style,
    known_width,
    active_calc_resolver.val,
  )
  let inset_w = cbi_l + cbi_r
  let inset_h = cbi_t + cbi_b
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
  let inner_w_opt = match known_width {
    Some(w) => Some(if w > inset_w { w - inset_w } else { 0.0 })
    None => None
  }
  let inner_h_opt = match known_height {
    Some(h) => Some(if h > inset_h { h - inset_h } else { 0.0 })
    None => None
  }
  let eff_col_gap = resolve_style_column_gap(
    style,
    inner_w_opt,
    active_calc_resolver.val,
  )
  let eff_row_gap = resolve_style_row_gap(
    style,
    inner_h_opt,
    active_calc_resolver.val,
  )
  let gap_main = if is_row { eff_col_gap } else { eff_row_gap }
  let gap_cross = if is_row { eff_row_gap } else { eff_col_gap }
  {
    dir: style.flex_direction,
    is_row,
    is_rtl: style.writing_direction.is_rtl(),
    is_wrap: style.flex_wrap.is_wrap(),
    is_wrap_reverse: style.flex_wrap.is_reverse(),
    gap_main,
    gap_cross,
    justify_content: match style.justify_content {
      Normal => FlexStart
      other => other
    },
    align_items: flex_resolve_normal_alignment(style.align_items),
    align_content: match style.align_content {
      Normal => Stretch
      other => other
    },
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
  let style = tree.style(node)
  let parent_w = match inputs.parent_width {
    Some(_) => inputs.parent_width
    None => flex_available_definite(inputs.available.width)
  }
  let parent_h = match inputs.parent_height {
    Some(_) => inputs.parent_height
    None => flex_available_definite(inputs.available.height)
  }
  let (styled_w, styled_h) = if inputs.sizing_mode == InherentSize {
    flex_styled_known_size(style, parent_w, parent_h)
  } else {
    (None, None)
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
  let known_w = match inputs.known_width {
    Some(v) => Some(if v < pb_w { pb_w } else { v })
    None =>
      match styled_w {
        Some(v) => Some(if v < pb_w { pb_w } else { v })
        None => None
      }
  }
  let known_h = match inputs.known_height {
    Some(v) => Some(if v < pb_h { pb_h } else { v })
    None =>
      match styled_h {
        Some(v) => Some(if v < pb_h { pb_h } else { v })
        None => None
      }
  }
  if known_w is None {
    match flex_resolve_dimension(style.max_width, parent_w) {
      Some(cap0) => {
        let cap = cap0 + adj_w
        if cap > 0.0 &&
          style.flex_direction.is_row() &&
          style.flex_wrap.is_wrap() {
          let capped = {
            ..inputs,
            known_width: Some(cap),
            available: { ..inputs.available, width: Definite(cap), },
          }
          return compute_flexbox_layout(tree, node, capped, measure)
        }
        // Any other auto-width container is shrink-to-fit under its max-width:
        // content must wrap at the cap (CSS `min(max-content, max-width)`), so
        // the offered width never exceeds it.
        if cap > 0.0 {
          let over = match inputs.available.width {
            Definite(a) => a > cap
            MaxContent => true
            MinContent => false
          }
          if over {
            let capped = {
              ..inputs,
              parent_width: parent_w,
              parent_height: parent_h,
              available: { ..inputs.available, width: Definite(cap), },
            }
            return compute_flexbox_layout(tree, node, capped, measure)
          }
        }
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
          None => pb_w
        }
    }
    let height = match known_h {
      Some(v) => v
      None =>
        match parent_h {
          Some(v) => v
          None => pb_h
        }
    }
    let (gx, gy) = style_scrollbar_gutter(style)
    let cw = if width - style.border.horizontal() - gx > 0.0 {
      width - style.border.horizontal() - gx
    } else {
      0.0
    }
    let ch = if height - style.border.vertical() - gy > 0.0 {
      height - style.border.vertical() - gy
    } else {
      0.0
    }
    let out = layout_output_box(
      width,
      height,
      None,
      0.0,
      0.0,
      0.0,
      0.0,
      cw,
      ch,
      empty_oof_candidates[:],
    )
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
        content_width: cw,
        content_height: ch,
        clip: fclip,
      })
    }
    return out
  }
  let base_c = flex_algo_constants(style, known_w, known_h)
  let (cb_main, cb_cross) = if base_c.is_row {
    (cbi_w, cbi_h)
  } else {
    (cbi_h, cbi_w)
  }
  let constants = if cb_main != base_c.content_box_main ||
    cb_cross != base_c.content_box_cross {
    let eff_iw = match known_w {
      Some(w) => Some(if w > cbi_w { w - cbi_w } else { 0.0 })
      None => None
    }
    let eff_ih = match known_h {
      Some(h) => Some(if h > cbi_h { h - cbi_h } else { 0.0 })
      None => None
    }
    let gc = resolve_style_column_gap(style, eff_iw, tree.calc_resolver)
    let gr = resolve_style_row_gap(style, eff_ih, tree.calc_resolver)
    {
      ..base_c,
      content_box_main: cb_main,
      content_box_cross: cb_cross,
      inner_main: if base_c.has_definite_main {
        base_c.container_main - cb_main
      } else {
        0.0
      },
      inner_cross: if base_c.has_definite_cross {
        base_c.container_cross - cb_cross
      } else {
        0.0
      },
      gap_main: if base_c.is_row {
        gc
      } else {
        gr
      },
      gap_cross: if base_c.is_row {
        gr
      } else {
        gc
      },
    }
  } else {
    base_c
  }
  if constants.is_row {
    constants.min_main = match
      flex_resolve_dimension(style.min_width, parent_w) {
      Some(v) => Some(v + adj_w)
      None => None
    }
    constants.max_main = match
      flex_resolve_dimension(style.max_width, parent_w) {
      Some(v) => Some(v + adj_w)
      None => None
    }
  } else {
    constants.min_main = match
      flex_resolve_dimension(style.min_height, parent_h) {
      Some(v) => Some(v + adj_h)
      None => None
    }
    constants.max_main = match
      flex_resolve_dimension(style.max_height, parent_h) {
      Some(v) => Some(v + adj_h)
      None => None
    }
  }
  let mut items = flex_generate_anonymous_items(tree, node, constants)
  flex_apply_base_sizes(tree, items, constants, inputs.available, measure)
  let main_avail = if constants.is_row {
    inputs.available.width
  } else {
    inputs.available.height
  }
  let wrap_limit : AvailableSpace = match constants.max_main {
    Some(max_size) => {
      let available = match main_avail {
        Definite(v) => v - constants.content_box_main
        MinContent | MaxContent => max_size - constants.content_box_main
      }
      let available = if constants.has_definite_main {
        constants.inner_main
      } else if available < max_size - constants.content_box_main {
        available
      } else {
        max_size - constants.content_box_main
      }
      let limited = match constants.min_main {
        Some(mn) => {
          let mn_in = mn - constants.content_box_main
          if available < mn_in {
            mn_in
          } else {
            available
          }
        }
        None => available
      }
      Definite(if limited < 0.0 { 0.0 } else { limited })
    }
    None =>
      if !constants.is_row && !constants.known_main_size_is_definite {
        match main_avail {
          Definite(_) => MaxContent
          other => other
        }
      } else if constants.known_main_size_is_definite {
        Definite(constants.inner_main)
      } else {
        match main_avail {
          Definite(v) => {
            let inner = v - constants.content_box_main
            Definite(if inner > 0.0 { inner } else { 0.0 })
          }
          other => other
        }
      }
  }
  let mut lines = if style.flex_wrap.is_balanced() {
    flex_collect_balanced_lines(
      items,
      constants.known_main_size_is_definite,
      wrap_limit,
      constants.gap_main,
      style.flex_line_count,
    )
  } else {
    flex_collect_lines(
      items,
      constants.is_wrap,
      constants.known_main_size_is_definite,
      wrap_limit,
      constants.gap_main,
    )
  }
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
  // CSS Flexbox §4.4: `visibility: collapse` items act as cross-axis struts (preserving their
  // line's cross size) and are then removed from main-axis layout.
  let mut any_collapsed = false
  for it in items {
    if tree.style(it.node).visibility == Collapse {
      any_collapsed = true
      break
    }
  }
  let mut collapsed_items : Array[(NodeId, UInt32, Double)] = empty_collapsed_items
  if any_collapsed {
    let mut strut_cross = 0.0
    let col : Array[(NodeId, UInt32, Double)] = []
    let visible_items : Array[FlexItem] = []
    for it in items {
      if tree.style(it.node).visibility == Collapse {
        let c = it.target_cross + it.margin_cross_start + it.margin_cross_end
        if c > strut_cross {
          strut_cross = c
        }
        col.push((it.node, it.order, it.target_cross))
      } else {
        visible_items.push(it)
      }
    }
    collapsed_items = col
    items = visible_items
    lines = if style.flex_wrap.is_balanced() {
      flex_collect_balanced_lines(
        items,
        constants.known_main_size_is_definite,
        wrap_limit,
        constants.gap_main,
        style.flex_line_count,
      )
    } else {
      flex_collect_lines(
        items,
        constants.is_wrap,
        constants.known_main_size_is_definite,
        wrap_limit,
        constants.gap_main,
      )
    }
    for line in lines {
      if strut_cross > line.cross_size {
        line.cross_size = strut_cross
      }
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
    if lines.length() == 0 && strut_cross > 0.0 {
      let strut_line = FlexLine::new(start=0, count=0)
      strut_line.cross_size = strut_cross
      lines.push(strut_line)
    }
  }
  flex_calculate_children_base_lines(tree, items, lines, constants, measure)
  flex_determine_line_cross_sizes(items, lines, constants)
  let known_main = if constants.is_row { known_w } else { known_h }
  let known_cross = if constants.is_row { known_h } else { known_w }
  let (cbi_main, cbi_cross) = if constants.is_row {
    (cbi_w, cbi_h)
  } else {
    (cbi_h, cbi_w)
  }
  let (pb_main, pb_cross) = if constants.is_row {
    (pb_w, pb_h)
  } else {
    (pb_h, pb_w)
  }
  let cross_known_early = known_cross is Some(_)
  if cross_known_early {
    let outer = match known_cross {
      Some(v) => v
      None => 0.0
    }
    constants.container_cross = outer
    constants.inner_cross = if outer > cbi_cross {
      outer - cbi_cross
    } else {
      0.0
    }
    constants.has_definite_cross = true
    flex_handle_align_content_stretch(items, lines, constants)
  }
  let total_line_cross = flex_sum_line_cross(lines, constants.gap_cross)
  let main_outer = match known_main {
    Some(v) => v
    None => {
      // Longest line main length for multi-line wrap/balanced, else single-line sum.
      let mut longest_line = 0.0
      if lines.length() > 1 {
        for line in lines {
          let end = line.start + line.count
          let mut lsum = flex_sum_axis_gaps(constants.gap_main, line.count)
          for i = line.start; i < end; i = i + 1 {
            let it = items[i]
            let mc = if it.overflow_main == LayoutOverflow::Scroll {
              it.flex_basis
            } else {
              it.target_main
            }
            lsum = lsum + mc + it.margin_main_sum()
          }
          if lsum > longest_line {
            longest_line = lsum
          }
        }
      } else {
        longest_line = flex_sum_outer_main_intrinsic(items, constants.gap_main)
      }
      let mut raw_main = longest_line + cbi_main
      if lines.length() > 1 {
        match main_avail {
          Definite(av) => if av > raw_main { raw_main = av }
          _ => ()
        }
      }
      let clamped = flex_clamp_size(
        Some(raw_main),
        constants.min_main,
        constants.max_main,
      ).unwrap()
      if clamped < pb_main {
        pb_main
      } else {
        clamped
      }
    }
  }
  let (min_cross, max_cross) = if constants.is_row {
    (
      match flex_resolve_dimension(style.min_height, parent_h) {
        Some(v) => Some(v + adj_h)
        None => None
      },
      match flex_resolve_dimension(style.max_height, parent_h) {
        Some(v) => Some(v + adj_h)
        None => None
      },
    )
  } else {
    (
      match flex_resolve_dimension(style.min_width, parent_w) {
        Some(v) => Some(v + adj_w)
        None => None
      },
      match flex_resolve_dimension(style.max_width, parent_w) {
        Some(v) => Some(v + adj_w)
        None => None
      },
    )
  }
  let cross_outer = match known_cross {
    Some(v) => v
    None => {
      let clamped = flex_clamp_size(
        Some(total_line_cross + cbi_cross),
        min_cross,
        max_cross,
      ).unwrap()
      if clamped < pb_cross {
        pb_cross
      } else {
        clamped
      }
    }
  }
  if cross_known_early {
    constants.container_cross = cross_outer
    constants.inner_cross = if cross_outer > cbi_cross {
      cross_outer - cbi_cross
    } else {
      0.0
    }
    constants.has_definite_cross = true
  } else {
    constants.container_cross = cross_outer
    constants.inner_cross = total_line_cross
  }
  constants.container_main = main_outer
  constants.inner_main = if main_outer > cbi_main {
    main_outer - cbi_main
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
  let (gx, gy) = style_scrollbar_gutter(style)
  let is_sc = style.overflow_x.is_scroll_container() ||
    style.overflow_y.is_scroll_container()
  let pb_inset_l = style.border.left + (if constants.is_rtl { gx } else { 0.0 })
  let pb_inset_t = style.border.top
  let client_w = if width - style.border.horizontal() - gx > 0.0 {
    width - style.border.horizontal() - gx
  } else {
    0.0
  }
  let client_h = if height - style.border.vertical() - gy > 0.0 {
    height - style.border.vertical() - gy
  } else {
    0.0
  }
  let rev_x = (
      constants.is_row &&
      (
        (constants.dir.is_reverse() && !constants.is_rtl) ||
        (!constants.dir.is_reverse() && constants.is_rtl)
      )
    ) ||
    (
      !constants.is_row &&
      (
        (constants.is_wrap_reverse && !constants.is_rtl) ||
        (!constants.is_wrap_reverse && constants.is_rtl)
      )
    )
  let rev_y = (constants.is_row && constants.is_wrap_reverse) ||
    (!constants.is_row && constants.dir.is_reverse())
  let mut final_ov = OverflowRect::zero()
  let mut scroll_cw = client_w
  let mut scroll_ch = client_h
  let mut bubbled_oof : Array[OofCandidate] = empty_oof_candidates
  if inputs.run_mode == PerformLayout {
    flex_distribute_main_auto_margins(items, lines, constants)
    let ov_c : ScrollableOverflowContainer = {
      parent_is_scroll_container: is_sc,
      parent_width: client_w,
      parent_height: client_h,
      reversed_x: rev_x,
      reversed_y: rev_y,
      padding: style.padding,
    }
    let (ov_acc, bubbled) = flex_place_items_full(
      tree, items, lines, constants, cbi_l, cbi_t, pb_inset_l, pb_inset_t, ov_c,
      measure,
    )
    bubbled_oof = bubbled
    // Zero-main boxes for visibility: collapse items.
    for ci in collapsed_items {
      let (cid, corder, ccross) = ci
      let (cw_i, ch_i) = if constants.is_row {
        (0.0, ccross)
      } else {
        (ccross, 0.0)
      }
      tree.set_unrounded_layout(cid, {
        ..LayoutBox::with_order(corder),
        z_index: tree.style(cid).z_index,
        width: cw_i,
        height: ch_i,
      })
    }
    let (fov, scw, sch) = finalize_scrollable_overflow(
      ov_acc, client_w, client_h, rev_x, rev_y, is_sc,
    )
    final_ov = fov
    scroll_cw = scw
    scroll_ch = sch
    tree.set_unrounded_layout(node, {
      order: 0U,
      z_index: style.z_index,
      x: 0.0,
      y: 0.0,
      width,
      height,
      content_width: scroll_cw,
      content_height: scroll_ch,
      clip: if layout_style_clips(style) {
        Some({ x: 0.0, y: 0.0, w: width, h: height, })
      } else {
        None
      },
    })
  }
  ignore(child_count)
  let oof = flex_collect_oof_candidates(
    tree,
    node,
    constants,
    cbi_l,
    cbi_r,
    cbi_t,
    cbi_b,
    width,
    height,
    bubbled_oof[:],
  )
  let container_baseline = flex_compute_container_baseline(
    tree,
    items[:],
    lines[:],
    constants,
    cbi_t,
    inputs.run_mode == PerformLayout,
  )
  layout_output_box(
    width,
    height,
    container_baseline,
    final_ov.left,
    final_ov.top,
    final_ov.right,
    final_ov.bottom,
    scroll_cw,
    scroll_ch,
    oof,
  )
}
