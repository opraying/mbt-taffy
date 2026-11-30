/// - **Overlay**: c-procedural — CSS Grid named-line resolution, explicit placement, and dense/sparse auto-placement.

///|
/// Resolve a single `GridLine` (`GridLineIndex` or `GridLineNamed`) to a
/// 0-based grid line index (`0..=explicit_tracks`).
/// Also checks implicit `<area>-start` / `<area>-end` lines from `grid_template_areas`.
fn grid_resolve_named_or_indexed_line(
  line : GridLine,
  explicit_tracks : Int32,
  line_names : Array[Array[String]],
  areas : Array[GridTemplateArea],
  is_col : Bool,
  is_end : Bool,
) -> Int32? {
  match line {
    GridLineAuto | GridLineSpan(_) => None
    GridLineIndex(idx) =>
      if idx > 0 {
        let zero = idx - 1
        Some(if zero < 0 { 0 } else { zero })
      } else if idx < 0 {
        let from_end = explicit_tracks + 1 + idx
        Some(if from_end < 0 { 0 } else { from_end })
      } else {
        None
      }
    GridLineNamed(name, occ) => {
      // Collect matching 0-based line indices from explicit line_names + implicit area lines.
      let max_line = if line_names.length() > explicit_tracks + 1 {
        line_names.length() - 1
      } else {
        explicit_tracks
      }
      let matches : Array[Int32] = []
      for ln in 0..<=max_line {
        let mut hit = false
        if ln < line_names.length() {
          for nm in line_names[ln] {
            if nm == name {
              hit = true
            }
          }
        }
        if !hit {
          for area in areas {
            let a_start = if is_col {
              area.column_start
            } else {
              area.row_start
            }
            let a_end = if is_col { area.column_end } else { area.row_end }
            if name == area.name + "-start" && ln == a_start {
              hit = true
            } else if name == area.name + "-end" && ln == a_end {
              hit = true
            } else if name == area.name {
              if (!is_end && ln == a_start) || (is_end && ln == a_end) {
                hit = true
              }
            }
          }
        }
        if hit {
          matches.push(ln)
        }
      }
      if matches.length() == 0 {
        None
      } else if occ > 0 {
        let k = occ - 1
        if k < matches.length() {
          Some(matches[k])
        } else {
          Some(matches[matches.length() - 1])
        }
      } else if occ < 0 {
        let k = matches.length() + occ
        if k >= 0 && k < matches.length() {
          Some(matches[k])
        } else {
          Some(matches[0])
        }
      } else {
        Some(matches[0])
      }
    }
  }
}

///|
/// Resolve one axis (`col` or `row`) for a child into `(definite_start : Int?, span : Int)`.
fn grid_resolve_child_axis_placement(
  child_style : LayoutStyle,
  container_style : LayoutStyle,
  explicit_tracks : Int32,
  is_col : Bool,
) -> (Int32?, Int32) {
  let areas = container_style.grid_template_areas
  // 1. Check `grid_area` against `grid_template_areas` first.
  match child_style.grid_area {
    Some(area_name) => {
      for a in areas {
        if a.name == area_name {
          let s = if is_col { a.column_start } else { a.row_start }
          let e = if is_col { a.column_end } else { a.row_end }
          let span = if e > s { e - s } else { 1 }
          return (Some(s), span)
        }
      }
      // Also check `<area>-start` / `<area>-end` in explicit line_names
      let names = if is_col {
        container_style.grid_template_column_names
      } else {
        container_style.grid_template_row_names
      }
      let s_opt = grid_resolve_named_or_indexed_line(
        GridLineNamed(area_name + "-start", 1),
        explicit_tracks,
        names,
        areas,
        is_col,
        false,
      )
      let e_opt = grid_resolve_named_or_indexed_line(
        GridLineNamed(area_name + "-end", 1),
        explicit_tracks,
        names,
        areas,
        is_col,
        true,
      )
      match (s_opt, e_opt) {
        (Some(s), Some(e)) => {
          let lo = if s <= e { s } else { e }
          let hi = if s <= e { e } else { s }
          return (Some(lo), if hi > lo { hi - lo } else { 1 })
        }
        _ => ()
      }
    }
    None => ()
  }
  let start_line = if is_col {
    child_style.grid_column_start
  } else {
    child_style.grid_row_start
  }
  let end_line = if is_col {
    child_style.grid_column_end
  } else {
    child_style.grid_row_end
  }
  let raw_span = if is_col { child_style.colspan } else { child_style.rowspan }
  let fallback_span = if raw_span <= 1 { 1 } else { raw_span }
  let line_names = if is_col {
    container_style.grid_template_column_names
  } else {
    container_style.grid_template_row_names
  }
  let s_pos = grid_resolve_named_or_indexed_line(
    start_line, explicit_tracks, line_names, areas, is_col, false,
  )
  let e_pos = grid_resolve_named_or_indexed_line(
    end_line, explicit_tracks, line_names, areas, is_col, true,
  )
  let s_span : Int32? = match start_line {
    GridLineSpan(n) => Some(if n < 1 { 1 } else { n })
    _ => None
  }
  let e_span : Int32? = match end_line {
    GridLineSpan(n) => Some(if n < 1 { 1 } else { n })
    _ => None
  }
  match (s_pos, e_pos) {
    (Some(s), Some(e)) =>
      if s == e {
        (Some(s), 1)
      } else if s < e {
        (Some(s), e - s)
      } else {
        (Some(e), s - e)
      }
    (Some(s), None) => {
      let sp = match e_span {
        Some(n) => n
        None => fallback_span
      }
      (Some(s), sp)
    }
    (None, Some(e)) => {
      let sp = match s_span {
        Some(n) => n
        None => fallback_span
      }
      let start = if e - sp >= 0 { e - sp } else { 0 }
      (Some(start), sp)
    }
    (None, None) => {
      let sp = match (s_span, e_span) {
        (Some(n), _) => n
        (None, Some(n)) => n
        (None, None) => fallback_span
      }
      (None, sp)
    }
  }
}

///|
/// CSS Grid placement with `grid-template-areas`, named/indexed lines,
/// `colspan`/`rowspan`, `grid-auto-flow: row | column | row dense | column dense`.
/// Returns `(placed_items, total_rows_used, total_cols_used)` where each item is
/// `(child_nid, col, row, colspan, rowspan)`.
fn grid_place_all_items(
  tree : LayoutTree,
  node : NodeId,
  col_n_in : Int32,
  max_rows : Int32,
) -> (Array[(NodeId, Int32, Int32, Int32, Int32)], Int32, Int32) {
  let container_style = tree.require(node).style
  let flow = container_style.grid_auto_flow
  let is_col_flow = flow.is_column()
  let is_dense = flow.is_dense()
  let mut col_n = col_n_in
  for a in container_style.grid_template_areas {
    if a.column_end > col_n {
      col_n = a.column_end
    }
  }
  if col_n <= 0 && !is_col_flow {
    return ([], 0, 0)
  }
  let mut grid_cols = if col_n > 0 { col_n } else { 1 }
  let explicit_rows = if max_rows > 0 {
    max_rows
  } else {
    let mut mr = container_style.grid_template_rows.length()
    for a in container_style.grid_template_areas {
      if a.row_end > mr {
        mr = a.row_end
      }
    }
    mr
  }
  // Pre-collect in-flow children and their resolved (col_start?, col_span, row_start?, row_span)
  let children_info : Array[(NodeId, Int32?, Int32, Int32?, Int32)] = []
  let n = tree.child_count(node)
  let mut i : Int32 = 0
  while i < n {
    let child = tree.get_child_id(node, i)
    let child_style = tree.require(child).style
    if grid_child_skips_auto_place(child_style) {
      i = i + 1
      continue
    }
    let (c_start, c_span_raw) = grid_resolve_child_axis_placement(
      child_style, container_style, grid_cols, true,
    )
    let (r_start, r_span_raw) = grid_resolve_child_axis_placement(
      child_style, container_style, explicit_rows, false,
    )
    match c_start {
      Some(cs0) =>
        if cs0 + c_span_raw > grid_cols && col_n_in <= 0 {
          grid_cols = cs0 + c_span_raw
        }
      None => ()
    }
    children_info.push((child, c_start, c_span_raw, r_start, r_span_raw))
    i = i + 1
  }
  let placed_slots : Array[(NodeId, Int32, Int32, Int32, Int32)?] = Array::make(
    children_info.length(),
    None,
  )
  let mut occ_cols = if grid_cols > 0 { grid_cols } else { 1 }
  let mut occ_rows = if explicit_rows > 0 { explicit_rows } else { 1 }
  let mut occupied : Array[Bool] = Array::make(occ_cols * occ_rows, false)
  let ensure_grid = (need_c : Int32, need_r : Int32) => {
    let next_c = if need_c > occ_cols { need_c } else { occ_cols }
    let next_r = if need_r > occ_rows { need_r } else { occ_rows }
    if next_c > occ_cols || next_r > occ_rows {
      let next_occ : Array[Bool] = Array::make(next_c * next_r, false)
      for r in 0..<occ_rows {
        for c in 0..<occ_cols {
          if occupied[r * occ_cols + c] {
            next_occ[r * next_c + c] = true
          }
        }
      }
      occupied = next_occ
      occ_cols = next_c
      occ_rows = next_r
    }
  }
  let is_free = (c0 : Int32, r0 : Int32, cs : Int32, rs : Int32) => {
    ensure_grid(c0 + cs, r0 + rs)
    let mut ok = true
    for r in r0..<(r0 + rs) {
      for c in c0..<(c0 + cs) {
        if occupied[r * occ_cols + c] {
          ok = false
        }
      }
    }
    ok
  }
  let mark_used = (c0 : Int32, r0 : Int32, cs : Int32, rs : Int32) => {
    ensure_grid(c0 + cs, r0 + rs)
    for r in r0..<(r0 + rs) {
      for c in c0..<(c0 + cs) {
        occupied[r * occ_cols + c] = true
      }
    }
  }
  let mut used_rows = 0
  let mut used_cols = grid_cols
  let record_place = (
    idx : Int32,
    child : NodeId,
    c : Int32,
    r : Int32,
    cs : Int32,
    rs : Int32,
  ) => {
    mark_used(c, r, cs, rs)
    placed_slots[idx] = Some((child, c, r, cs, rs))
    if r + rs > used_rows {
      used_rows = r + rs
    }
    if c + cs > used_cols {
      used_cols = c + cs
    }
  }
  // Pass 1: Definite on BOTH axes (e.g. grid-area or explicit row+col start/end).
  for idx in 0..<children_info.length() {
    let (child, c_opt, cs_raw, r_opt, rs_raw) = children_info[idx]
    match (c_opt, r_opt) {
      (Some(c0), Some(r0)) => {
        let c = if c0 < 0 { 0 } else { c0 }
        let r = if r0 < 0 { 0 } else { r0 }
        let cs = if col_n > 0 && c + cs_raw > col_n {
          if col_n - c > 1 {
            col_n - c
          } else {
            1
          }
        } else {
          cs_raw
        }
        let rs = if max_rows > 0 && r + rs_raw > max_rows {
          if max_rows - r > 1 {
            max_rows - r
          } else {
            1
          }
        } else {
          rs_raw
        }
        if max_rows <= 0 || r < max_rows {
          record_place(idx, child, c, r, cs, rs)
        }
      }
      _ => ()
    }
  }
  // Pass 2 & 3: Remaining items in order (locked row / locked col / auto)
  let mut cursor_r = 0
  let mut cursor_c = 0
  for idx in 0..<children_info.length() {
    if placed_slots[idx] is Some(_) {
      continue
    }
    let (child, c_opt, cs_raw, r_opt, rs_raw) = children_info[idx]
    let cs = if col_n > 0 && cs_raw > col_n { col_n } else { cs_raw }
    let rs = if max_rows > 0 && rs_raw > max_rows { max_rows } else { rs_raw }
    if !is_col_flow {
      // Row-major (or RowDense)
      match (c_opt, r_opt) {
        (Some(c_fixed), None) => {
          let c = if c_fixed < 0 {
            0
          } else if col_n > 0 && c_fixed >= col_n {
            col_n - 1
          } else {
            c_fixed
          }
          let eff_cs = if col_n > 0 && c + cs > col_n { col_n - c } else { cs }
          let mut r = if is_dense { 0 } else { cursor_r }
          while true {
            if max_rows > 0 && r >= max_rows {
              break
            }
            let eff_rs = if max_rows > 0 && r + rs > max_rows {
              max_rows - r
            } else {
              rs
            }
            if is_free(c, r, eff_cs, eff_rs) {
              record_place(idx, child, c, r, eff_cs, eff_rs)
              if !is_dense {
                cursor_r = r
                cursor_c = c + eff_cs
                if col_n > 0 && cursor_c >= col_n {
                  cursor_r = cursor_r + 1
                  cursor_c = 0
                }
              }
              break
            }
            r = r + 1
          }
        }
        (None, Some(r_fixed)) => {
          let r = if r_fixed < 0 { 0 } else { r_fixed }
          if max_rows <= 0 || r < max_rows {
            let eff_rs = if max_rows > 0 && r + rs > max_rows {
              max_rows - r
            } else {
              rs
            }
            let mut c = if is_dense || r != cursor_r { 0 } else { cursor_c }
            while c + cs <= grid_cols {
              if is_free(c, r, cs, eff_rs) {
                record_place(idx, child, c, r, cs, eff_rs)
                if !is_dense {
                  cursor_r = r
                  cursor_c = c + cs
                  if cursor_c >= grid_cols {
                    cursor_r = cursor_r + 1
                    cursor_c = 0
                  }
                }
                break
              }
              c = c + 1
            }
          }
        }
        _ => {
          let mut r = if is_dense { 0 } else { cursor_r }
          let mut c = if is_dense { 0 } else { cursor_c }
          let mut found = false
          while !found {
            if max_rows > 0 && r >= max_rows {
              break
            }
            if c + cs > grid_cols {
              r = r + 1
              c = 0
              continue
            }
            let eff_rs = if max_rows > 0 && r + rs > max_rows {
              max_rows - r
            } else {
              rs
            }
            if is_free(c, r, cs, eff_rs) {
              record_place(idx, child, c, r, cs, eff_rs)
              if !is_dense {
                cursor_r = r
                cursor_c = c + cs
                if cursor_c >= grid_cols {
                  cursor_r = cursor_r + 1
                  cursor_c = 0
                }
              }
              found = true
            } else {
              c = c + 1
            }
          }
        }
      }
    } else {
      // Column-major (`grid-auto-flow: column` / `column dense`)
      let row_limit = if explicit_rows > 0 { explicit_rows } else { 1 }
      let mut c = if is_dense { 0 } else { cursor_c }
      let mut r = if is_dense { 0 } else { cursor_r }
      match (c_opt, r_opt) {
        (None, Some(r_fixed)) => {
          let rf = if r_fixed < 0 { 0 } else { r_fixed }
          let mut col_scan = if is_dense { 0 } else { cursor_c }
          while true {
            if is_free(col_scan, rf, cs, rs) {
              record_place(idx, child, col_scan, rf, cs, rs)
              if !is_dense {
                cursor_c = col_scan
                cursor_r = rf + rs
                if cursor_r >= row_limit {
                  cursor_c = cursor_c + 1
                  cursor_r = 0
                }
              }
              break
            }
            col_scan = col_scan + 1
          }
        }
        (Some(c_fixed), None) => {
          let cf = if c_fixed < 0 { 0 } else { c_fixed }
          let mut row_scan = if is_dense || cf != cursor_c {
            0
          } else {
            cursor_r
          }
          while true {
            if max_rows > 0 && row_scan >= max_rows {
              break
            }
            if is_free(cf, row_scan, cs, rs) {
              record_place(idx, child, cf, row_scan, cs, rs)
              if !is_dense {
                cursor_c = cf
                cursor_r = row_scan + rs
              }
              break
            }
            row_scan = row_scan + 1
          }
        }
        _ => {
          let mut found = false
          while !found {
            if r + rs > row_limit {
              c = c + 1
              r = 0
              continue
            }
            if is_free(c, r, cs, rs) {
              record_place(idx, child, c, r, cs, rs)
              if !is_dense {
                cursor_c = c
                cursor_r = r + rs
                if cursor_r >= row_limit {
                  cursor_c = cursor_c + 1
                  cursor_r = 0
                }
              }
              found = true
            } else {
              r = r + 1
            }
          }
        }
      }
    }
  }
  let placed : Array[(NodeId, Int32, Int32, Int32, Int32)] = []
  for slot in placed_slots {
    match slot {
      Some(item) => placed.push(item)
      None => ()
    }
  }
  (placed, used_rows, used_cols)
}

///|
/// Row-major / flow-aware auto-placement with `colspan`, `rowspan`,
/// `grid-template-areas`, named lines, and `dense` packing.
fn grid_auto_place_items(
  tree : LayoutTree,
  node : NodeId,
  col_n : Int32,
  max_rows : Int32,
) -> (Array[(NodeId, Int32, Int32, Int32, Int32)], Int32) {
  let (placed, used_rows, _) = grid_place_all_items(tree, node, col_n, max_rows)
  (placed, used_rows)
}
