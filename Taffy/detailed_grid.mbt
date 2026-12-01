/// - **Overlay**: builder-values — Computed CSS Grid track positions (`DetailedGridInfo`, `DetailedGridTracksInfo`) and W3C CSS Grid §9.1 absolute grid-area containing-block resolution.

///|
/// Physical start and end coordinates of a single computed grid track relative to the grid container's border box.
#derive(Eq, Debug)
pub(all) struct DetailedGridTrackPos {
  start : Double
  end : Double
}

///|
/// Format `DetailedGridTrackPos` using its debug representation.
pub impl Show for DetailedGridTrackPos with fn output(self, logger) {
  logger.write_string(@debug.to_string(self))
}

///|
/// Computed track counts and positions along one grid axis (columns or rows).
#derive(Eq, Debug)
pub(all) struct DetailedGridTracksInfo {
  negative_implicit : Int32
  explicit : Int32
  positive_implicit : Int32
  positions : Array[DetailedGridTrackPos]
  empty_axis_line : Double?
  line_names : Array[Array[String]]
}

///|
/// Format `DetailedGridTracksInfo` using its debug representation.
pub impl Show for DetailedGridTracksInfo with fn output(self, logger) {
  logger.write_string(@debug.to_string(self))
}

///|
/// Detailed computed grid layout metadata attached to Grid containers via `DetailedLayoutInfo::DetailedGrid`.
#derive(Eq, Debug)
pub(all) struct DetailedGridInfo {
  columns : DetailedGridTracksInfo
  rows : DetailedGridTracksInfo
  areas : Array[GridTemplateArea]
}

///|
/// Format `DetailedGridInfo` using its debug representation.
pub impl Show for DetailedGridInfo with fn output(self, logger) {
  logger.write_string(@debug.to_string(self))
}

///|
fn detailed_tracks_from_grid_tracks(
  counts : GridTrackCounts,
  tracks : Array[GridTrack],
  line_names : Array[Array[String]],
) -> DetailedGridTracksInfo {
  let positions : Array[DetailedGridTrackPos] = []
  let mut i = 1
  while i < tracks.length() {
    let t = tracks[i]
    positions.push({ start: t.offset, end: t.offset + t.base_size, })
    i = i + 2
  }
  let empty_axis_line : Double? = if positions.is_empty() && tracks.length() > 0 {
    Some(tracks[0].offset)
  } else {
    None
  }
  {
    negative_implicit: counts.negative_implicit,
    explicit: counts.explicit,
    positive_implicit: counts.positive_implicit,
    positions,
    empty_axis_line,
    line_names,
  }
}

///|
fn DetailedGridTracksInfo::resolve_named_line(
  self : DetailedGridTracksInfo,
  name : String,
  occurrence : Int32,
) -> Int32? {
  if self.line_names.is_empty() {
    return None
  }
  if occurrence > 0 {
    let mut seen : Int32 = 0
    for i in 0..<self.line_names.length() {
      for nm in self.line_names[i] {
        if nm == name {
          seen = seen + 1
          if seen == occurrence {
            return Some(self.negative_implicit + i)
          }
          break
        }
      }
    }
    None
  } else {
    let target = 0 - occurrence
    let mut seen : Int32 = 0
    let mut i = self.line_names.length() - 1
    while i >= 0 {
      for nm in self.line_names[i] {
        if nm == name {
          seen = seen + 1
          if seen == target {
            return Some(self.negative_implicit + i)
          }
          break
        }
      }
      i = i - 1
    }
    None
  }
}

///|
fn DetailedGridTracksInfo::resolve_line_index(
  self : DetailedGridTracksInfo,
  line : GridLine,
  total_tracks : Int32,
) -> Int32? {
  let idx : Int32? = match line {
    GridLineAuto | GridLineSpan(_) => None
    GridLineIndex(n) =>
      if n > 0 {
        Some(self.negative_implicit + (n - 1))
      } else if n < 0 {
        Some(self.negative_implicit + self.explicit + 1 + n)
      } else {
        None
      }
    GridLineNamed(name, occ) => self.resolve_named_line(name, occ)
  }
  match idx {
    Some(v) => if v >= 0 && v <= total_tracks { Some(v) } else { None }
    None => None
  }
}

///|
fn DetailedGridTracksInfo::resolve_absolute_axis(
  self : DetailedGridTracksInfo,
  start_line : GridLine,
  end_line : GridLine,
  pad_start : Double,
  pad_end : Double,
  reversed : Bool,
) -> (Double, Double) {
  let total_tracks = self.positions.length()
  let mut s_idx = self.resolve_line_index(start_line, total_tracks)
  let mut e_idx = self.resolve_line_index(end_line, total_tracks)
  match (s_idx, end_line) {
    (Some(s), GridLineSpan(n)) => {
      let cand = s + n
      if cand >= 0 && cand <= total_tracks {
        e_idx = Some(cand)
      }
    }
    _ => ()
  }
  match (start_line, e_idx) {
    (GridLineSpan(n), Some(e)) => {
      let cand = e - n
      if cand >= 0 && cand <= total_tracks {
        s_idx = Some(cand)
      }
    }
    _ => ()
  }
  if total_tracks == 0 {
    let line_pos = match self.empty_axis_line {
      Some(v) => v
      None => pad_start
    }
    let lo = match s_idx {
      Some(_) => line_pos
      None => pad_start
    }
    let hi = match e_idx {
      Some(_) => line_pos
      None => pad_end
    }
    return if hi < lo { (lo, lo) } else { (lo, hi) }
  }
  if !reversed {
    let left = match s_idx {
      Some(l) =>
        if l < total_tracks {
          self.positions[l].start
        } else {
          self.positions[total_tracks - 1].end
        }
      None => pad_start
    }
    let right = match e_idx {
      Some(l) =>
        if l > 0 {
          self.positions[l - 1].end
        } else {
          self.positions[0].start
        }
      None => pad_end
    }
    if right < left {
      (left, left)
    } else {
      (left, right)
    }
  } else {
    // RTL: track 0 is at physical right; logical start -> physical right, logical end -> physical left.
    let phys_right = match s_idx {
      Some(l) =>
        if l < total_tracks {
          self.positions[l].end
        } else {
          self.positions[total_tracks - 1].start
        }
      None => pad_end
    }
    let phys_left = match e_idx {
      Some(l) =>
        if l > 0 {
          self.positions[l - 1].start
        } else {
          self.positions[0].end
        }
      None => pad_start
    }
    if phys_right < phys_left {
      (phys_right, phys_right)
    } else {
      (phys_left, phys_right)
    }
  }
}

///|
/// Resolve the physical `(left, right, top, bottom)` containing-block rectangle for an
/// absolutely positioned direct child of a Grid container (W3C CSS Grid §9.1), relative
/// to the grid container's border box.
pub fn DetailedGridInfo::resolve_absolute_grid_area(
  self : DetailedGridInfo,
  grid_row_start : GridLine,
  grid_row_end : GridLine,
  grid_column_start : GridLine,
  grid_column_end : GridLine,
  grid_area : String?,
  is_rtl : Bool,
  pad_left : Double,
  pad_right : Double,
  pad_top : Double,
  pad_bottom : Double,
) -> (Double, Double, Double, Double) {
  let mut cs = grid_column_start
  let mut ce = grid_column_end
  let mut rs = grid_row_start
  let mut re = grid_row_end
  match grid_area {
    Some(name) =>
      for area in self.areas {
        if area.name == name {
          if cs == GridLineAuto {
            cs = GridLineIndex(area.column_start + 1)
          }
          if ce == GridLineAuto {
            ce = GridLineIndex(area.column_end + 1)
          }
          if rs == GridLineAuto {
            rs = GridLineIndex(area.row_start + 1)
          }
          if re == GridLineAuto {
            re = GridLineIndex(area.row_end + 1)
          }
          break
        }
      }
    None => ()
  }
  let (left, right) = self.columns.resolve_absolute_axis(
    cs, ce, pad_left, pad_right, is_rtl,
  )
  let (top, bottom) = self.rows.resolve_absolute_axis(
    rs, re, pad_top, pad_bottom, false,
  )
  (left, right, top, bottom)
}
