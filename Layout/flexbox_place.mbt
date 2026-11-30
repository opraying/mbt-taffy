/// - **Overlay**: c-procedural — Flexbox item collection, intrinsic measurement sums, and final coordinate placement (`flex_place_items`).

///|
/// Available main/cross space for items (`determine_available_space`).
pub fn flex_determine_available_space(
  known_w : Double?,
  known_h : Double?,
  outer : SizeSpace,
  inset_w : Double,
  inset_h : Double,
) -> SizeSpace {
  let width = match known_w {
    Some(node_w) => {
      let inner = node_w - inset_w
      Definite(if inner < 0.0 { 0.0 } else { inner })
    }
    None =>
      match outer.width {
        Definite(v) => {
          let inner = v - inset_w
          Definite(if inner < 0.0 { 0.0 } else { inner })
        }
        other => other
      }
  }
  let height = match known_h {
    Some(node_h) => {
      let inner = node_h - inset_h
      Definite(if inner < 0.0 { 0.0 } else { inner })
    }
    None =>
      match outer.height {
        Definite(v) => {
          let inner = v - inset_h
          Definite(if inner < 0.0 { 0.0 } else { inner })
        }
        other => other
      }
  }
  { width, height, }
}

///|
/// Generate in-flow flex items (`generate_anonymous_flex_items`).
pub fn flex_generate_anonymous_items(
  tree : LayoutTree,
  node : NodeId,
  constants : FlexAlgoConstants,
) -> Array[FlexItem] {
  let children = tree.children(node)
  let items : Array[FlexItem] = []
  let mut order : UInt32 = 0U
  let percent_main = if constants.known_main_size_is_definite {
    Some(constants.inner_main)
  } else {
    None
  }
  let percent_cross = if constants.has_definite_cross {
    Some(constants.inner_cross)
  } else {
    None
  }
  let (percent_w, percent_h) = if constants.is_row {
    (percent_main, percent_cross)
  } else {
    (percent_cross, percent_main)
  }
  for child in children {
    let style = tree.require(child).style
    if style.display == DisplayNone || style.position.is_out_of_flow() {
      // Out of flow: placed by the containing block (`oof` candidates).
      continue
    }
    let align = match style.align_self {
      Some(a) => flex_resolve_normal_alignment(a)
      None => constants.align_items
    }
    let item = FlexItem::new(child, order~)
    item.flex_grow = style.flex_grow
    item.flex_shrink = style.flex_shrink
    item.align_self = align
    item.overflow_main = if constants.is_row {
      style.overflow_x
    } else {
      style.overflow_y
    }
    item.margin_main_start = if constants.is_row {
      style.margin.left
    } else {
      style.margin.top
    }
    item.margin_main_end = if constants.is_row {
      style.margin.right
    } else {
      style.margin.bottom
    }
    item.margin_cross_start = if constants.is_row {
      style.margin.top
    } else {
      style.margin.left
    }
    item.margin_cross_end = if constants.is_row {
      style.margin.bottom
    } else {
      style.margin.right
    }
    item.margin_main_start_auto = if constants.is_row {
      style.margin_auto.left
    } else {
      style.margin_auto.top
    }
    item.margin_main_end_auto = if constants.is_row {
      style.margin_auto.right
    } else {
      style.margin_auto.bottom
    }
    item.margin_cross_start_auto = if constants.is_row {
      style.margin_auto.top
    } else {
      style.margin_auto.left
    }
    item.margin_cross_end_auto = if constants.is_row {
      style.margin_auto.bottom
    } else {
      style.margin_auto.right
    }
    // Auto margins contribute 0 until free-space distribute.
    if item.margin_main_start_auto {
      item.margin_main_start = 0.0
    }
    if item.margin_main_end_auto {
      item.margin_main_end = 0.0
    }
    if item.margin_cross_start_auto {
      item.margin_cross_start = 0.0
    }
    if item.margin_cross_end_auto {
      item.margin_cross_end = 0.0
    }
    ignore(flex_styled_known_size(style, percent_w, percent_h))
    items.push(item)
    order = order + 1U
  }
  items
}

///|
/// Sum of items' outer target main + gaps.
pub fn flex_sum_outer_main(items : ArrayView[FlexItem], gap : Double) -> Double {
  let n = items.length()
  if n == 0 {
    return 0.0
  }
  let mut sum = 0.0
  for item in items {
    sum = sum + item.target_main + item.margin_main_sum()
  }
  sum + flex_sum_axis_gaps(gap, n)
}

///|
/// Sum of items' intrinsic main contributions + gaps, clamping Scroll items to
/// `item.flex_basis + margin_main` so overflowing scrollports never expand parents.
pub fn flex_sum_outer_main_intrinsic(
  items : ArrayView[FlexItem],
  gap : Double,
) -> Double {
  let n = items.length()
  if n == 0 {
    return 0.0
  }
  let mut sum = 0.0
  for item in items {
    let main_contrib = if item.overflow_main == LayoutOverflow::Scroll {
      item.flex_basis
    } else {
      item.target_main
    }
    sum = sum + main_contrib + item.margin_main_sum()
  }
  sum + flex_sum_axis_gaps(gap, n)
}

///|
/// Max outer cross among items.
pub fn flex_max_outer_cross(items : ArrayView[FlexItem]) -> Double {
  let mut max = 0.0
  for item in items {
    let outer = item.target_cross +
      item.margin_cross_start +
      item.margin_cross_end
    if outer > max {
      max = outer
    }
  }
  max
}

///|
/// `flex_place_items` layout helper.
pub fn flex_place_items(
  tree : LayoutTree,
  items : ArrayView[FlexItem],
  lines : ArrayView[FlexLine],
  constants : FlexAlgoConstants,
  padding : Edges,
  measure : (LayoutInput, NodeId, LeafContext?, LayoutStyle) -> LayoutOutput,
) -> Unit {
  let pad_main_start = if constants.is_row { padding.left } else { padding.top }
  let pad_cross_start = if constants.is_row {
    padding.top
  } else {
    padding.left
  }
  let mut cross_cursor = pad_cross_start
  let n_lines = lines.length()
  for k = 0; k < n_lines; k = k + 1 {
    // wrap-reverse: place last collected line first (visual cross-start).
    let li = if constants.is_wrap_reverse { n_lines - 1 - k } else { k }
    let line = lines[li]
    // gap + align-content free-space already baked into line.offset_cross
    cross_cursor = cross_cursor + line.offset_cross
    let end = line.start + line.count
    let mut used_no_gap = 0.0
    let mut any_auto_margin = false
    for i = line.start; i < end; i = i + 1 {
      used_no_gap = used_no_gap + items[i].outer_target_main
      if items[i].margin_main_start_auto || items[i].margin_main_end_auto {
        any_auto_margin = true
      }
    }
    let gap_sum = flex_sum_axis_gaps(constants.gap_main, line.count)
    let free_raw = constants.inner_main - used_no_gap - gap_sum
    let free_main = if any_auto_margin || free_raw <= 0.0 {
      0.0
    } else {
      free_raw
    }
    let mut main_cursor = pad_main_start
    for i = line.start; i < end; i = i + 1 {
      let item = items[i]
      let is_first = i == line.start
      let main_off = flex_compute_alignment_offset(
        free_main,
        line.count,
        0.0,
        constants.justify_content,
        false,
        is_first,
      )
      if is_first {
        main_cursor = main_cursor + main_off
      } else {
        main_cursor = main_cursor + constants.gap_main + main_off
      }
      let main_pos = main_cursor + item.margin_main_start
      let cross_pos = cross_cursor + item.offset_cross
      let (x0, y0, w, h) = if constants.is_row {
        (main_pos, cross_pos, item.target_main, item.target_cross)
      } else {
        (cross_pos, main_pos, item.target_cross, item.target_main)
      }
      // direction:rtl — reverse inline axis (row main / column cross).
      let (x, y) = if constants.is_rtl {
        if constants.is_row {
          (constants.container_main - x0 - w, y0)
        } else {
          (constants.container_cross - x0 - w, y0)
        }
      } else {
        (x0, y0)
      }
      // Final PerformLayout pass (taffy calculate_flex_item) so nested flex
      // children get laid out under known target sizes.
      let avail = SizeSpace::definite(width=w, height=h)
      let child_in = LayoutInput::perform_layout_known(avail, Some(w), Some(h))
      // Side-effect: nested flex/leaf PerformLayout under known targets.
      // Box size stays algorithm targets (measure may ignore known_*).
      ignore(tree.compute_child_layout(item.node, child_in, measure))
      let item_style = tree.require(item.node).style
      let iclip : ClipRect? = if layout_style_clips(item_style) {
        Some({ x: 0.0, y: 0.0, w, h, })
      } else {
        None
      }
      tree.set_unrounded_layout(item.node, {
        order: item.order,
        z_index: item_style.z_index,
        x,
        y,
        width: w,
        height: h,
        clip: iclip,
      })
      main_cursor = main_cursor + item.target_main + item.margin_main_sum()
    }
    cross_cursor = cross_cursor + line.cross_size
  }
}
