/// - **Overlay**: c-procedural — CSS Grid OriginZero `CellOccupancyMatrix`, named-line/area resolution, negative implicit track expansion, and §8.5 `Row`/`Column`/`RowDense`/`ColumnDense` auto-placement.

///|
/// Resolved OriginZero placement for one axis (`start`/`end` line or indefinite `span`).
priv enum OzPlacement {
  OzAuto
  OzLine(Int32)
  OzSpan(Int32)
}

///|
priv struct OzAxisPair {
  start : OzPlacement
  end : OzPlacement
}

///|
fn OzAxisPair::is_definite(self : OzAxisPair) -> Bool {
  match (self.start, self.end) {
    (OzLine(_), _) | (_, OzLine(_)) => true
    _ => false
  }
}

///|
fn OzAxisPair::indefinite_span(self : OzAxisPair) -> Int32 {
  match (self.start, self.end) {
    (OzSpan(n), _) => if n < 1 { 1 } else { n }
    (_, OzSpan(n)) => if n < 1 { 1 } else { n }
    _ => 1
  }
}

///|
/// Resolve a definite `OzAxisPair` (at least one `OzLine`) into OriginZero `[start, end)`.
fn OzAxisPair::resolve_definite(self : OzAxisPair) -> (Int32, Int32) {
  match (self.start, self.end) {
    (OzLine(s), OzLine(e)) =>
      if s == e {
        (s, s + 1)
      } else if s < e {
        (s, e)
      } else {
        (e, s)
      }
    (OzLine(s), OzSpan(sp)) => (s, s + (if sp < 1 { 1 } else { sp }))
    (OzLine(s), OzAuto) => (s, s + 1)
    (OzSpan(sp), OzLine(e)) => (e - (if sp < 1 { 1 } else { sp }), e)
    (OzAuto, OzLine(e)) => (e - 1, e)
    _ => (0, 1)
  }
}

///|
/// Resolve a single `GridLine` into an `OzPlacement` against `explicit_tracks`
/// (OriginZero: line `1` -> `0`, line `-1` -> `explicit_tracks`, line `-2` -> `explicit_tracks - 1`,
/// which may be negative when `-k` goes before the start of the explicit grid!).
fn grid_resolve_line_to_oz(
  line : GridLine,
  explicit_tracks : Int32,
  line_names : Array[Array[String]],
  areas : Array[GridTemplateArea],
  is_col : Bool,
  is_end : Bool,
) -> OzPlacement {
  match line {
    GridLineAuto => OzAuto
    GridLineSpan(n) => OzSpan(if n < 1 { 1 } else { n })
    GridLineIndex(idx) =>
      if idx > 0 {
        OzLine(idx - 1)
      } else if idx < 0 {
        OzLine(explicit_tracks + 1 + idx)
      } else {
        OzAuto
      }
    GridLineNamed(name, occ) => {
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
        OzAuto
      } else if occ > 0 {
        let k = occ - 1
        if k < matches.length() {
          OzLine(matches[k])
        } else {
          // Overflow past last named line creates implicit line beyond explicit grid.
          OzLine(explicit_tracks + (k - matches.length() + 1))
        }
      } else if occ < 0 {
        let k = matches.length() + occ
        if k >= 0 && k < matches.length() {
          OzLine(matches[k])
        } else {
          OzLine(k)
        }
      } else {
        OzLine(matches[0])
      }
    }
  }
}

///|
/// Resolve a child's `grid-column` or `grid-row` (including `grid-area` & `colspan`/`rowspan`)
/// into an OriginZero `OzAxisPair`.
fn grid_resolve_child_oz_axis(
  child_style : LayoutStyle,
  container_style : LayoutStyle,
  explicit_tracks : Int32,
  is_col : Bool,
) -> OzAxisPair {
  let areas = container_style.grid_template_areas
  match child_style.grid_area {
    Some(area_name) => {
      for a in areas {
        if a.name == area_name {
          let s = if is_col { a.column_start } else { a.row_start }
          let e = if is_col { a.column_end } else { a.row_end }
          return {
            start: OzLine(s),
            end: OzLine(if e > s { e } else { s + 1 }),
          }
        }
      }
      let names = if is_col {
        container_style.grid_template_column_names
      } else {
        container_style.grid_template_row_names
      }
      let s_oz = grid_resolve_line_to_oz(
        GridLineNamed(area_name + "-start", 1),
        explicit_tracks,
        names,
        areas,
        is_col,
        false,
      )
      let e_oz = grid_resolve_line_to_oz(
        GridLineNamed(area_name + "-end", 1),
        explicit_tracks,
        names,
        areas,
        is_col,
        true,
      )
      match (s_oz, e_oz) {
        (OzLine(_), OzLine(_)) => return { start: s_oz, end: e_oz, }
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
  let line_names = if is_col {
    container_style.grid_template_column_names
  } else {
    container_style.grid_template_row_names
  }
  let mut s = grid_resolve_line_to_oz(
    start_line, explicit_tracks, line_names, areas, is_col, false,
  )
  let mut e = grid_resolve_line_to_oz(
    end_line, explicit_tracks, line_names, areas, is_col, true,
  )
  // Support legacy colspan/rowspan when neither start nor end specifies a span.
  let legacy_span = if is_col {
    child_style.colspan
  } else {
    child_style.rowspan
  }
  if legacy_span > 1 {
    match (s, e) {
      (OzAuto, OzAuto) => e = OzSpan(legacy_span)
      (OzLine(_), OzAuto) => e = OzSpan(legacy_span)
      (OzAuto, OzLine(_)) => s = OzSpan(legacy_span)
      _ => ()
    }
  }
  // CSS Grid §8.3: if both start and end are spans, discard the end span.
  match (s, e) {
    (OzSpan(_), OzSpan(_)) => e = OzAuto
    _ => ()
  }
  { start: s, end: e, }
}

///|
/// One occupied OriginZero interval `[start, end)` along a single row or column track.
priv struct OccupiedInterval {
  start : Int32
  end : Int32
}

///|
/// Sparse per-track occupied intervals + auto-placement cursor (taffy `TrackIntervals`).
priv struct TrackIntervals {
  mut intervals : Array[OccupiedInterval]
  mut cursor : Int32?
}

///|
fn TrackIntervals::new() -> TrackIntervals {
  { intervals: [], cursor: None, }
}

///|
fn TrackIntervals::is_occupied(self : TrackIntervals) -> Bool {
  self.intervals.length() > 0
}

///|
/// Paint `[start, end)` as occupied, keeping intervals sorted and merged.
fn TrackIntervals::paint(
  self : TrackIntervals,
  start : Int32,
  end : Int32,
) -> Unit {
  if start >= end {
    return
  }
  let n = self.intervals.length()
  if n == 0 {
    self.intervals.push({ start, end, })
    return
  }
  let last = self.intervals[n - 1]
  if last.end <= start {
    if last.end == start {
      self.intervals[n - 1] = { start: last.start, end, }
    } else {
      self.intervals.push({ start, end, })
    }
    return
  }
  let merged : Array[OccupiedInterval] = []
  let mut cur_s = start
  let mut cur_e = end
  let mut inserted = false
  for iv in self.intervals {
    if iv.end < cur_s {
      merged.push(iv)
    } else if iv.start > cur_e {
      if !inserted {
        merged.push({ start: cur_s, end: cur_e, })
        inserted = true
      }
      merged.push(iv)
    } else {
      if iv.start < cur_s {
        cur_s = iv.start
      }
      if iv.end > cur_e {
        cur_e = iv.end
      }
    }
  }
  if !inserted {
    merged.push({ start: cur_s, end: cur_e, })
  }
  self.intervals = merged
}

///|
/// Return the exclusive end line of the last occupied interval overlapping `[start, end)`,
/// or `None` if `[start, end)` is completely free.
fn TrackIntervals::collision_next(
  self : TrackIntervals,
  start : Int32,
  end : Int32,
) -> Int32? {
  let mut i = self.intervals.length() - 1
  while i >= 0 {
    let iv = self.intervals[i]
    if iv.end <= start {
      break
    }
    if iv.start < end && iv.end > start {
      return Some(iv.end)
    }
    i = i - 1
  }
  None
}

///|
/// Sparse OriginZero `CellOccupancyMatrix` supporting negative and positive implicit
/// track expansion in all 4 directions (`taffy/compute/grid/types/cell_occupancy.rs`).
priv struct CellOccupancyMatrix {
  cols : GridTrackCounts
  rows : GridTrackCounts
  mut row_tracks : Array[TrackIntervals]
  mut col_tracks : Array[TrackIntervals]
  /// Fast-path uniform occupancy (used when all items are 1x1 auto-placed):
  /// if `fast_count >= 0`, `fast_cols` is explicit_cols (or -explicit_rows for col flow).
  fast_count : Int32
  fast_stride : Int32
  fast_col_major : Bool
}

///|
fn CellOccupancyMatrix::new(
  cols : GridTrackCounts,
  rows : GridTrackCounts,
) -> CellOccupancyMatrix {
  let row_tracks : Array[TrackIntervals] = []
  for _ in 0..<rows.len() {
    row_tracks.push(TrackIntervals::new())
  }
  let col_tracks : Array[TrackIntervals] = []
  for _ in 0..<cols.len() {
    col_tracks.push(TrackIntervals::new())
  }
  {
    cols,
    rows,
    row_tracks,
    col_tracks,
    fast_count: -1,
    fast_stride: 0,
    fast_col_major: false,
  }
}

///|
fn CellOccupancyMatrix::expand_to_fit(
  self : CellOccupancyMatrix,
  col_s : Int32,
  col_e : Int32,
  row_s : Int32,
  row_e : Int32,
) -> Unit {
  let req_neg_c = -self.cols.negative_implicit - col_s
  let req_pos_c = col_e - self.cols.implicit_end_line()
  let req_neg_r = -self.rows.negative_implicit - row_s
  let req_pos_r = row_e - self.rows.implicit_end_line()
  if req_neg_c > 0 {
    let next : Array[TrackIntervals] = []
    for _ in 0..<req_neg_c {
      next.push(TrackIntervals::new())
    }
    for t in self.col_tracks {
      next.push(t)
    }
    self.col_tracks = next
    self.cols.negative_implicit = self.cols.negative_implicit + req_neg_c
  }
  if req_pos_c > 0 {
    for _ in 0..<req_pos_c {
      self.col_tracks.push(TrackIntervals::new())
    }
    self.cols.positive_implicit = self.cols.positive_implicit + req_pos_c
  }
  if req_neg_r > 0 {
    let next : Array[TrackIntervals] = []
    for _ in 0..<req_neg_r {
      next.push(TrackIntervals::new())
    }
    for t in self.row_tracks {
      next.push(t)
    }
    self.row_tracks = next
    self.rows.negative_implicit = self.rows.negative_implicit + req_neg_r
  }
  if req_pos_r > 0 {
    for _ in 0..<req_pos_r {
      self.row_tracks.push(TrackIntervals::new())
    }
    self.rows.positive_implicit = self.rows.positive_implicit + req_pos_r
  }
}

///|
fn CellOccupancyMatrix::mark_area(
  self : CellOccupancyMatrix,
  col_s : Int32,
  col_e : Int32,
  row_s : Int32,
  row_e : Int32,
  is_auto_placed : Bool,
  primary_is_col : Bool,
) -> Unit {
  self.expand_to_fit(col_s, col_e, row_s, row_e)
  for r in row_s..<row_e {
    let ri = r + self.rows.negative_implicit
    if ri >= 0 && ri < self.row_tracks.length() {
      self.row_tracks[ri].paint(col_s, col_e)
    }
  }
  for c in col_s..<col_e {
    let ci = c + self.cols.negative_implicit
    if ci >= 0 && ci < self.col_tracks.length() {
      self.col_tracks[ci].paint(row_s, row_e)
    }
  }
  if is_auto_placed {
    if !primary_is_col {
      // Row-major: secondary axis is rows, record cursor (col_e) on starting row.
      let ri = row_s + self.rows.negative_implicit
      if ri >= 0 && ri < self.row_tracks.length() {
        let prev = self.row_tracks[ri].cursor
        match prev {
          Some(v) => if col_e > v { self.row_tracks[ri].cursor = Some(col_e) }
          None => self.row_tracks[ri].cursor = Some(col_e)
        }
      }
    } else {
      // Column-major: secondary axis is cols, record cursor (row_e) on starting col.
      let ci = col_s + self.cols.negative_implicit
      if ci >= 0 && ci < self.col_tracks.length() {
        let prev = self.col_tracks[ci].cursor
        match prev {
          Some(v) => if row_e > v { self.col_tracks[ci].cursor = Some(row_e) }
          None => self.col_tracks[ci].cursor = Some(row_e)
        }
      }
    }
  }
}

///|
/// Check if rectangle `[col_s, col_e) x [row_s, row_e)` collides; if so, return the next
/// candidate start position along `scan_axis_is_col` past the collision.
fn CellOccupancyMatrix::collision_jump(
  self : CellOccupancyMatrix,
  scan_is_col : Bool,
  scan_s : Int32,
  scan_e : Int32,
  other_s : Int32,
  other_e : Int32,
) -> Int32? {
  let mut max_next : Int32? = None
  if scan_is_col {
    // Scanning across columns for rows in [other_s, other_e).
    for r in other_s..<other_e {
      let ri = r + self.rows.negative_implicit
      if ri >= 0 && ri < self.row_tracks.length() {
        match self.row_tracks[ri].collision_next(scan_s, scan_e) {
          Some(nx) =>
            match max_next {
              Some(cur) => if nx > cur { max_next = Some(nx) }
              None => max_next = Some(nx)
            }
          None => ()
        }
      }
    }
  } else {
    // Scanning down rows for columns in [other_s, other_e).
    for c in other_s..<other_e {
      let ci = c + self.cols.negative_implicit
      if ci >= 0 && ci < self.col_tracks.length() {
        match self.col_tracks[ci].collision_next(scan_s, scan_e) {
          Some(nx) =>
            match max_next {
              Some(cur) => if nx > cur { max_next = Some(nx) }
              None => max_next = Some(nx)
            }
          None => ()
        }
      }
    }
  }
  max_next
}

///|
fn CellOccupancyMatrix::column_is_occupied(
  self : CellOccupancyMatrix,
  col_idx : Int32,
) -> Bool {
  if self.fast_count >= 0 {
    if self.fast_col_major {
      col_idx >= 0 && col_idx * self.fast_stride < self.fast_count
    } else {
      col_idx >= 0 && col_idx < self.fast_stride && col_idx < self.fast_count
    }
  } else {
    col_idx >= 0 &&
    col_idx < self.col_tracks.length() &&
    self.col_tracks[col_idx].is_occupied()
  }
}

///|
fn CellOccupancyMatrix::row_is_occupied(
  self : CellOccupancyMatrix,
  row_idx : Int32,
) -> Bool {
  if self.fast_count >= 0 {
    if self.fast_col_major {
      row_idx >= 0 && row_idx < self.fast_stride && row_idx < self.fast_count
    } else {
      row_idx >= 0 && row_idx * self.fast_stride < self.fast_count
    }
  } else {
    row_idx >= 0 &&
    row_idx < self.row_tracks.length() &&
    self.row_tracks[row_idx].is_occupied()
  }
}

///|
/// Estimate initial implicit track counts from explicit counts + item placements
/// (CSS Grid §8.5 Step 3: accommodates definite placements and maximum indefinite span).
fn grid_estimate_track_counts(
  explicit_cols : Int32,
  explicit_rows : Int32,
  placements : Array[(OzAxisPair, OzAxisPair)],
) -> (GridTrackCounts, GridTrackCounts) {
  let mut neg_c = 0
  let mut pos_c = 0
  let mut neg_r = 0
  let mut pos_r = 0
  let mut max_span_c = 1
  let mut max_span_r = 1
  for pair in placements {
    let (cp, rp) = pair
    if cp.is_definite() {
      let (s, e) = cp.resolve_definite()
      if s < 0 && -s > neg_c {
        neg_c = -s
      }
      if e > explicit_cols && e - explicit_cols > pos_c {
        pos_c = e - explicit_cols
      }
    } else {
      let sp = cp.indefinite_span()
      if sp > max_span_c {
        max_span_c = sp
      }
    }
    if rp.is_definite() {
      let (s, e) = rp.resolve_definite()
      if s < 0 && -s > neg_r {
        neg_r = -s
      }
      if e > explicit_rows && e - explicit_rows > pos_r {
        pos_r = e - explicit_rows
      }
    } else {
      let sp = rp.indefinite_span()
      if sp > max_span_r {
        max_span_r = sp
      }
    }
  }
  let total_c = neg_c + explicit_cols + pos_c
  if max_span_c > total_c {
    pos_c = pos_c + (max_span_c - total_c)
  }
  let total_r = neg_r + explicit_rows + pos_r
  if max_span_r > total_r {
    pos_r = pos_r + (max_span_r - total_r)
  }
  (
    {
      negative_implicit: neg_c,
      explicit: explicit_cols,
      positive_implicit: pos_c,
    },
    {
      negative_implicit: neg_r,
      explicit: explicit_rows,
      positive_implicit: pos_r,
    },
  )
}

///|
/// Full CSS Grid §8.5 Grid Item Placement Algorithm (`Row`, `Column`, `RowDense`, `ColumnDense`).
/// Returns `(placed_oz_rects, final_col_counts, final_row_counts, matrix)` where each rect is
/// `(col_start, col_end, row_start, row_end)` in OriginZero coordinates matching `placements` order.
fn grid_place_items_oz(
  explicit_cols : Int32,
  explicit_rows : Int32,
  placements : Array[(OzAxisPair, OzAxisPair)],
  flow : GridAutoFlow,
) -> (
  Array[(Int32, Int32, Int32, Int32)],
  GridTrackCounts,
  GridTrackCounts,
  CellOccupancyMatrix,
) {
  let n = placements.length()
  let result : Array[(Int32, Int32, Int32, Int32)] = Array::make(
    n,
    (0, 1, 0, 1),
  )
  let primary_is_col = flow.is_column()
  // Fast path: all items are 1x1 auto-placed with positive explicit primary tracks.
  let fast_stride = if primary_is_col { explicit_rows } else { explicit_cols }
  if fast_stride > 0 {
    let mut all_auto_1x1 = true
    for i in 0..<n {
      let (cp, rp) = placements[i]
      if cp.is_definite() ||
        rp.is_definite() ||
        cp.indefinite_span() != 1 ||
        rp.indefinite_span() != 1 {
        all_auto_1x1 = false
        break
      }
    }
    if all_auto_1x1 {
      for i in 0..<n {
        let p = i % fast_stride
        let s = i / fast_stride
        if primary_is_col {
          result[i] = (s, s + 1, p, p + 1)
        } else {
          result[i] = (p, p + 1, s, s + 1)
        }
      }
      let needed_sec = if n == 0 {
        0
      } else {
        (n + fast_stride - 1) / fast_stride
      }
      let final_cols : GridTrackCounts = if primary_is_col {
        let pos_c = if needed_sec > explicit_cols {
          needed_sec - explicit_cols
        } else {
          0
        }
        {
          negative_implicit: 0,
          explicit: explicit_cols,
          positive_implicit: pos_c,
        }
      } else {
        { negative_implicit: 0, explicit: explicit_cols, positive_implicit: 0, }
      }
      let final_rows : GridTrackCounts = if primary_is_col {
        { negative_implicit: 0, explicit: explicit_rows, positive_implicit: 0, }
      } else {
        let pos_r = if needed_sec > explicit_rows {
          needed_sec - explicit_rows
        } else {
          0
        }
        {
          negative_implicit: 0,
          explicit: explicit_rows,
          positive_implicit: pos_r,
        }
      }
      let fast_mat : CellOccupancyMatrix = {
        cols: final_cols,
        rows: final_rows,
        row_tracks: [],
        col_tracks: [],
        fast_count: n,
        fast_stride,
        fast_col_major: primary_is_col,
      }
      return (result, final_cols, final_rows, fast_mat)
    }
  }
  let (est_cols, est_rows) = grid_estimate_track_counts(
    explicit_cols, explicit_rows, placements,
  )
  let mat = CellOccupancyMatrix::new(est_cols, est_rows)
  let is_dense = flow.is_dense()
  // Step 1: Place items with definite positions on BOTH axes.
  for i in 0..<n {
    let (cp, rp) = placements[i]
    if cp.is_definite() && rp.is_definite() {
      let (cs, ce) = cp.resolve_definite()
      let (rs, re) = rp.resolve_definite()
      result[i] = (cs, ce, rs, re)
      mat.mark_area(cs, ce, rs, re, false, primary_is_col)
    }
  }
  // Step 2: Place items with definite SECONDARY axis only (row in Row flow, col in Column flow).
  for i in 0..<n {
    let (cp, rp) = placements[i]
    let (pri, sec) = if primary_is_col { (rp, cp) } else { (cp, rp) }
    if !sec.is_definite() || pri.is_definite() {
      continue
    }
    let (sec_s, sec_e) = sec.resolve_definite()
    let pri_span = pri.indefinite_span()
    let pri_start_grid = if primary_is_col {
      mat.rows.implicit_start_line()
    } else {
      mat.cols.implicit_start_line()
    }
    let mut pos = if is_dense {
      pri_start_grid
    } else if !primary_is_col {
      let ri = sec_s + mat.rows.negative_implicit
      if ri >= 0 && ri < mat.row_tracks.length() {
        match mat.row_tracks[ri].cursor {
          Some(c) => c
          None => pri_start_grid
        }
      } else {
        pri_start_grid
      }
    } else {
      let ci = sec_s + mat.cols.negative_implicit
      if ci >= 0 && ci < mat.col_tracks.length() {
        match mat.col_tracks[ci].cursor {
          Some(c) => c
          None => pri_start_grid
        }
      } else {
        pri_start_grid
      }
    }
    while true {
      let jump = mat.collision_jump(
        !primary_is_col,
        pos,
        pos + pri_span,
        sec_s,
        sec_e,
      )
      match jump {
        None => {
          let (cs, ce, rs, re) = if primary_is_col {
            (sec_s, sec_e, pos, pos + pri_span)
          } else {
            (pos, pos + pri_span, sec_s, sec_e)
          }
          result[i] = (cs, ce, rs, re)
          mat.mark_area(cs, ce, rs, re, true, primary_is_col)
          break
        }
        Some(next_pos) => pos = next_pos
      }
    }
  }
  // Step 4: Place remaining items (indefinite secondary axis; definite or indefinite primary axis).
  let pri_grid_start = if primary_is_col {
    mat.rows.implicit_start_line()
  } else {
    mat.cols.implicit_start_line()
  }
  let sec_grid_start = if primary_is_col {
    mat.cols.implicit_start_line()
  } else {
    mat.rows.implicit_start_line()
  }
  let mut cur_pri = pri_grid_start
  let mut cur_sec = sec_grid_start
  for i in 0..<n {
    let (cp, rp) = placements[i]
    let (pri, sec) = if primary_is_col { (rp, cp) } else { (cp, rp) }
    if sec.is_definite() {
      continue
    }
    let sec_span = sec.indefinite_span()
    let pri_start_line = if primary_is_col {
      mat.rows.implicit_start_line()
    } else {
      mat.cols.implicit_start_line()
    }
    let pri_end_line = if primary_is_col {
      mat.rows.implicit_end_line()
    } else {
      mat.cols.implicit_end_line()
    }
    if pri.is_definite() {
      let (pri_s, pri_e) = pri.resolve_definite()
      let mut s_pos = if is_dense {
        sec_grid_start
      } else if pri_s < cur_pri {
        cur_sec + 1
      } else {
        cur_sec
      }
      while true {
        let jump = mat.collision_jump(
          primary_is_col,
          s_pos,
          s_pos + sec_span,
          pri_s,
          pri_e,
        )
        match jump {
          None => {
            let (cs, ce, rs, re) = if primary_is_col {
              (s_pos, s_pos + sec_span, pri_s, pri_e)
            } else {
              (pri_s, pri_e, s_pos, s_pos + sec_span)
            }
            result[i] = (cs, ce, rs, re)
            mat.mark_area(cs, ce, rs, re, true, primary_is_col)
            if is_dense {
              cur_pri = pri_start_line
              cur_sec = sec_grid_start
            } else {
              cur_pri = pri_e
              cur_sec = s_pos
            }
            break
          }
          Some(next_s) => s_pos = next_s
        }
      }
    } else {
      let pri_span = pri.indefinite_span()
      let mut p_pos = if is_dense { pri_start_line } else { cur_pri }
      let mut s_pos = if is_dense { sec_grid_start } else { cur_sec }
      while true {
        if p_pos + pri_span > pri_end_line {
          if p_pos > pri_start_line {
            s_pos = s_pos + 1
            p_pos = pri_start_line
            continue
          }
        }
        let jump = mat.collision_jump(
          !primary_is_col,
          p_pos,
          p_pos + pri_span,
          s_pos,
          s_pos + sec_span,
        )
        match jump {
          None => {
            let (cs, ce, rs, re) = if primary_is_col {
              (s_pos, s_pos + sec_span, p_pos, p_pos + pri_span)
            } else {
              (p_pos, p_pos + pri_span, s_pos, s_pos + sec_span)
            }
            result[i] = (cs, ce, rs, re)
            mat.mark_area(cs, ce, rs, re, true, primary_is_col)
            if is_dense {
              cur_pri = pri_start_line
              cur_sec = sec_grid_start
            } else {
              cur_pri = p_pos + pri_span
              cur_sec = s_pos
            }
            break
          }
          Some(next_p) => {
            p_pos = next_p
            if p_pos + pri_span > pri_end_line {
              s_pos = s_pos + 1
              p_pos = pri_start_line
            }
          }
        }
      }
    }
  }
  (result, mat.cols, mat.rows, mat)
}
