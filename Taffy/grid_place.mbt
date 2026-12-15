/// - **Overlay**: c-procedural — CSS Grid OriginZero `CellOccupancyMatrix`, named-line/area resolution, negative implicit track expansion, and §8.5 `Row`/`Column`/`RowDense`/`ColumnDense` auto-placement.

///|
/// Resolved OriginZero placement for one axis (`start`/`end` line or indefinite `span`).
priv enum OzPlacement {
  OzAuto
  OzLine(Int32)
  OzSpan(Int32)
}

///|
#valtype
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
    (OzLine(s), OzLine(e)) => {
      let r = @TaffyKernel.grid_resolve_line_pair(s, e)
      (r.first, r.last)
    }
    (OzLine(s), OzSpan(sp)) => {
      let r = @TaffyKernel.grid_resolve_line_span_forward(s, sp)
      (r.first, r.last)
    }
    (OzLine(s), OzAuto) => (s, s + 1)
    (OzSpan(sp), OzLine(e)) => {
      let r = @TaffyKernel.grid_resolve_line_span_backward(sp, e)
      (r.first, r.last)
    }
    (OzAuto, OzLine(e)) => (e - 1, e)
    _ => (0, 1)
  }
}

///|
/// Clamp an OriginZero line into the limited grid (upstream
/// `OriginZeroLine::clamped`).
fn grid_clamp_oz_line(v : Int32) -> Int32 {
  @TaffyKernel.grid_clamp_oz_line(v)
}

///|
/// Split a line name of the form `<area>-start` / `<area>-end` into the area
/// name and the edge (upstream `split_area_edge_name`).
fn grid_split_area_edge_name(name : String) -> (String, Bool)? {
  if name.has_suffix("-start") {
    Some((name.clamped_view(end=name.length() - 6).to_owned(), false))
  } else if name.has_suffix("-end") {
    Some((name.clamped_view(end=name.length() - 4).to_owned(), true))
  } else {
    None
  }
}

///|
/// The first edge line of the named area `name` in this axis (upstream
/// `area_line`): the minimum of the `grid-template-areas` edge and the first
/// explicit line named `<name>-start` / `<name>-end`.
fn grid_area_edge_candidate(
  name : String,
  is_end : Bool,
  line_names : Array[Array[String]],
  areas : Array[GridTemplateArea],
  is_col : Bool,
) -> Int32? {
  let target = name + (if is_end { "-end" } else { "-start" })
  let mut best : Int32? = None
  for ln in 0..<line_names.length() {
    for nm in line_names[ln] {
      if nm == target {
        match best {
          Some(b) => if ln < b { best = Some(ln) }
          None => best = Some(ln)
        }
      }
    }
  }
  for area in areas {
    if area.name == name {
      let cand = if is_col {
        if is_end {
          area.column_end
        } else {
          area.column_start
        }
      } else if is_end {
        area.row_end
      } else {
        area.row_start
      }
      match best {
        Some(b) => if cand < b { best = Some(cand) }
        None => best = Some(cand)
      }
    }
  }
  best
}

///|
/// Explicit lines named `name`, in OriginZero coordinates, ascending.
fn grid_explicit_named_lines(
  name : String,
  explicit_tracks : Int32,
  line_names : Array[Array[String]],
) -> Array[Int32] {
  let max_line = if line_names.length() > explicit_tracks + 1 {
    line_names.length() - 1
  } else {
    explicit_tracks
  }
  let matches : Array[Int32] = []
  for ln in 0..<=max_line {
    if ln < line_names.length() {
      for nm in line_names[ln] {
        if nm == name {
          matches.push(ln)
          break
        }
      }
    }
  }
  matches
}

///|
/// Upstream `lines_named`: explicit lines named `name`, merged with the
/// area edge line when `name` is a `<area>-start` / `<area>-end` name. A
/// template-area name itself (without suffix) only matches literal lines.
fn grid_lines_named(
  name : String,
  explicit_tracks : Int32,
  line_names : Array[Array[String]],
  areas : Array[GridTemplateArea],
  is_col : Bool,
) -> Array[Int32] {
  let mut result = grid_explicit_named_lines(name, explicit_tracks, line_names)
  match grid_split_area_edge_name(name) {
    Some((base, is_end)) =>
      match grid_area_edge_candidate(base, is_end, line_names, areas, is_col) {
        Some(v) => {
          let mut present = false
          for x in result {
            if x == v {
              present = true
            }
          }
          if !present {
            let merged : Array[Int32] = []
            let mut inserted = false
            for x in result {
              if !inserted && v < x {
                merged.push(v)
                inserted = true
              }
              merged.push(x)
            }
            if !inserted {
              merged.push(v)
            }
            result = merged
          }
        }
        None => ()
      }
    None => ()
  }
  result
}

///|
/// Upstream `nth_line_forwards`: the `n`th line in `lines` not before
/// `first_line`; if there are not enough, implicit lines after the explicit
/// grid are assumed to also be in `lines` (CSS Grid §8.3).
fn grid_nth_line_forwards(
  lines : Array[Int32],
  first_line : Int32,
  n_in : Int32,
  explicit_tracks : Int32,
) -> Int32 {
  let n = if n_in < 1 { 1 } else { n_in }
  let first = if first_line < 0 { 0 } else { first_line }
  let mut eligible_len = 0
  let mut found : Int32? = None
  for ln in lines {
    if ln >= first {
      eligible_len = eligible_len + 1
      if eligible_len == n {
        found = Some(ln)
      }
    }
  }
  match found {
    Some(v) => grid_clamp_oz_line(v)
    None => {
      let base = if first > explicit_tracks + 1 {
        first
      } else {
        explicit_tracks + 1
      }
      grid_clamp_oz_line(base + (n - eligible_len) - 1)
    }
  }
}

///|
/// Upstream `nth_line_backwards`: the `n`th line in `lines` not after
/// `last_line`; if there are not enough, implicit lines before the explicit
/// grid are assumed to also be in `lines` (CSS Grid §8.3).
fn grid_nth_line_backwards(
  lines : Array[Int32],
  last_line : Int32,
  n_in : Int32,
  explicit_tracks : Int32,
) -> Int32 {
  let n = if n_in < 1 { 1 } else { n_in }
  let last = if last_line > explicit_tracks {
    explicit_tracks
  } else {
    last_line
  }
  let eligible : Array[Int32] = []
  for ln in lines {
    if ln <= last {
      eligible.push(ln)
    }
  }
  if eligible.length() >= n {
    grid_clamp_oz_line(eligible[eligible.length() - n])
  } else {
    let base = if last < -1 { last } else { -1 }
    grid_clamp_oz_line(base - (n - eligible.length()) + 1)
  }
}

///|
/// Upstream `find_named_line`: a bare custom-ident (`occ == 0`) first matches
/// the named-area edge (`<name>-start` for a start line, `<name>-end` for an
/// end line); otherwise the `occ`th literal named line (from the end for
/// negative occurrences), continuing into the implicit grid when there are
/// not enough matching lines.
fn grid_find_named_line(
  name : String,
  occ : Int32,
  is_end : Bool,
  explicit_tracks : Int32,
  line_names : Array[Array[String]],
  areas : Array[GridTemplateArea],
  is_col : Bool,
) -> OzPlacement {
  if occ == 0 {
    match grid_area_edge_candidate(name, is_end, line_names, areas, is_col) {
      Some(v) => return OzLine(grid_clamp_oz_line(v))
      None => ()
    }
  }
  let lines = grid_lines_named(name, explicit_tracks, line_names, areas, is_col)
  if occ >= 0 {
    OzLine(grid_nth_line_forwards(lines, 0, occ, explicit_tracks))
  } else {
    OzLine(
      grid_nth_line_backwards(lines, explicit_tracks, -occ, explicit_tracks),
    )
  }
}

///|
/// Resolve a single `GridLine` into an `OzPlacement` against `explicit_tracks`
/// (OriginZero: line `1` -> `0`, line `-1` -> `explicit_tracks`, line `-2` -> `explicit_tracks - 1`,
/// which may be negative when `-k` goes before the start of the explicit grid!).
/// A `GridLineNamedSpan` resolves to a placeholder span 1 here; the joint
/// pair resolution below turns it into a definite line against a definite
/// opposing edge (upstream `resolve_line_names`).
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
    GridLineNamedSpan(_, _) => OzSpan(1)
    GridLineIndex(idx) =>
      if idx > 0 {
        let v = idx - 1
        OzLine(if v > MAX_GRID_TRACKS { MAX_GRID_TRACKS } else { v })
      } else if idx < 0 {
        let v = explicit_tracks + 1 + idx
        OzLine(if v < -MAX_GRID_TRACKS { -MAX_GRID_TRACKS } else { v })
      } else {
        OzAuto
      }
    GridLineNamed(name, occ) =>
      grid_find_named_line(
        name, occ, is_end, explicit_tracks, line_names, areas, is_col,
      )
  }
}

///|
/// Jointly resolve a start/end placement pair (upstream
/// `NamedLineResolverAxis::resolve_line_names`): a named span against a
/// definite opposing line counts matching named lines forwards from the
/// start line or backwards from the end line, continuing into the implicit
/// grid when there are not enough matching lines. An unresolved named span
/// becomes span 1.
fn grid_resolve_pair_to_oz(
  start_line : GridLine,
  end_line : GridLine,
  explicit_tracks : Int32,
  line_names : Array[Array[String]],
  areas : Array[GridTemplateArea],
  is_col : Bool,
) -> (OzPlacement, OzPlacement) {
  let mut s = grid_resolve_line_to_oz(
    start_line, explicit_tracks, line_names, areas, is_col, false,
  )
  let mut e = grid_resolve_line_to_oz(
    end_line, explicit_tracks, line_names, areas, is_col, true,
  )
  match start_line {
    GridLineNamedSpan(name, count) =>
      match e {
        OzLine(ev) =>
          s = OzLine(
            grid_nth_line_backwards(
              grid_lines_named(name, explicit_tracks, line_names, areas, is_col),
              ev - 1,
              count,
              explicit_tracks,
            ),
          )
        _ => ()
      }
    _ => ()
  }
  match end_line {
    GridLineNamedSpan(name, count) =>
      match s {
        OzLine(sv) =>
          e = OzLine(
            grid_nth_line_forwards(
              grid_lines_named(name, explicit_tracks, line_names, areas, is_col),
              sv + 1,
              count,
              explicit_tracks,
            ),
          )
        _ => ()
      }
    _ => ()
  }
  (s, e)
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
  let (s0, e0) = grid_resolve_pair_to_oz(
    start_line, end_line, explicit_tracks, line_names, areas, is_col,
  )
  let mut s = s0
  let mut e = e0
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
#valtype
priv struct OccupiedInterval {
  start : Int32
  end : Int32
}

///|
/// Sparse per-track occupied intervals + auto-placement cursor (taffy `TrackIntervals`).
#unsafe_cycle_free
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
#unsafe_cycle_free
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
/// Clamp an OriginZero `[start, end)` span into the limited grid
/// `[-MAX_GRID_TRACKS, MAX_GRID_TRACKS]` (CSS Grid §8.4 overlarge grids,
/// Chrome behaviour): spans that would extend past the limit are shifted
/// back so the end (or start) lands on the limit, preserving the span.
fn grid_clamp_oz_span(s : Int32, e : Int32) -> (Int32, Int32) {
  // Runtime-identical to the former local logic; the span/bounds invariants
  // (non-empty, within ±10000, in-limit spans preserved) are proved in
  // `@TaffyKernel.grid_clamp_oz_span_range` (Milestone 6).
  let r = @TaffyKernel.grid_clamp_oz_span_range(s, e)
  (r.first, r.last)
}

///|
#valtype
priv struct OzRect {
  col_s : Int32
  col_e : Int32
  row_s : Int32
  row_e : Int32
}

///|
/// Full CSS Grid §8.5 Grid Item Placement Algorithm (`Row`, `Column`, `RowDense`, `ColumnDense`).
/// Returns `(placed_oz_rects, final_col_counts, final_row_counts, matrix)` where each rect is
/// `{ col_s, col_e, row_s, row_e }` in OriginZero coordinates matching `placements` order.
fn grid_place_items_oz(
  explicit_cols : Int32,
  explicit_rows : Int32,
  placements : Array[(OzAxisPair, OzAxisPair)],
  flow : GridAutoFlow,
) -> (Array[OzRect], GridTrackCounts, GridTrackCounts, CellOccupancyMatrix) {
  let n = placements.length()
  let result : Array[OzRect] = Array::make(n, {
    col_s: 0,
    col_e: 1,
    row_s: 0,
    row_e: 1,
  })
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
          result[i] = { col_s: s, col_e: s + 1, row_s: p, row_e: p + 1, }
        } else {
          result[i] = { col_s: p, col_e: p + 1, row_s: s, row_e: s + 1, }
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
      result[i] = { col_s: cs, col_e: ce, row_s: rs, row_e: re, }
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
          result[i] = { col_s: cs, col_e: ce, row_s: rs, row_e: re, }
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
            result[i] = { col_s: cs, col_e: ce, row_s: rs, row_e: re, }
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
            result[i] = { col_s: cs, col_e: ce, row_s: rs, row_e: re, }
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
  // Clamp placements into the limited grid (overlarge grids): definite
  // lines past `MAX_GRID_TRACKS` resolve to the last in-limit tracks
  // instead of creating implicit tracks beyond the limit.
  let mut clamped_cols = mat.cols
  let mut clamped_rows = mat.rows
  let mut col_clamped_any = false
  let mut row_clamped_any = false
  for i in 0..<result.length() {
    let r = result[i]
    let (ncs, nce) = grid_clamp_oz_span(r.col_s, r.col_e)
    let (nrs, nre) = grid_clamp_oz_span(r.row_s, r.row_e)
    if ncs != r.col_s || nce != r.col_e {
      col_clamped_any = true
    }
    if nrs != r.row_s || nre != r.row_e {
      row_clamped_any = true
    }
    result[i] = { col_s: ncs, col_e: nce, row_s: nrs, row_e: nre, }
  }
  if col_clamped_any {
    let mut neg_c = 0
    let mut max_end_c = explicit_cols
    for i in 0..<result.length() {
      let r = result[i]
      if -r.col_s > neg_c {
        neg_c = -r.col_s
      }
      if r.col_e > max_end_c {
        max_end_c = r.col_e
      }
    }
    clamped_cols = {
      negative_implicit: neg_c,
      explicit: explicit_cols,
      positive_implicit: if max_end_c > explicit_cols {
        max_end_c - explicit_cols
      } else {
        0
      },
    }
  }
  if row_clamped_any {
    let mut neg_r = 0
    let mut max_end_r = explicit_rows
    for i in 0..<result.length() {
      let r = result[i]
      if -r.row_s > neg_r {
        neg_r = -r.row_s
      }
      if r.row_e > max_end_r {
        max_end_r = r.row_e
      }
    }
    clamped_rows = {
      negative_implicit: neg_r,
      explicit: explicit_rows,
      positive_implicit: if max_end_r > explicit_rows {
        max_end_r - explicit_rows
      } else {
        0
      },
    }
  }
  (result, clamped_cols, clamped_rows, mat)
}
