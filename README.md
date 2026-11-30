# `opraying/layout` (`mbt-layout`)

Zero-FFI, dual-target (`native + js`) CSS layout engine and headless virtual geometry library for MoonBit (`v0.10.22+`).

## Packages

| Package | Role |
| :--- | :--- |
| `Layout` | Taffy-0.15-class CSS layout engine (`LayoutTree`, `LayoutStyle`, `NodeId`, `LayoutBox`, `Rect`, `Point`, `Size`, `Edges`, `NodeFlags`) supporting Flexbox, CSS Grid (`minmax`, `repeat`, areas, auto-flow), Block, Table (auto/fixed + border-collapse paint hints), Out-of-Flow (`Absolute`/`Fixed`), Sticky travel ranges, incremental dirty relayout boundaries with 8-slot leaf measure caching, cumulative zero-seam device-pixel rounding (`round_tree_cumulative`), and measurement/caret page walks. |
| `LayoutVirtual` | Headless O(log N) Fenwick tree variable-height prefix sums (`Fenwick`), virtualized list windowing + overscan + cell slot recycling + anchor preservation (`ListState`), and viewport-clamped flip/shift/cover overlay placement math (`overlay_place`, `overlay_place_fitted`, `overlay_cover_origin`, `OverlayBook`). |

## Quick Start

```moonbit
let tree = @Layout.LayoutTree::new()
let child_a = tree.new_leaf(@Layout.LayoutStyle::fixed(120.0, 40.0))
let child_b = tree.new_leaf(
  { ..@Layout.LayoutStyle::default(), flex_grow: 1.0, height: @Layout.Length(40.0) },
)
let root = tree.new_with_children(
  { ..@Layout.LayoutStyle::flex_row(), gap_x: 8.0 },
  [child_a, child_b],
)
let _ = tree.compute_layout_with_measure(
  root,
  @Layout.SizeSpace::definite(width=400.0, height=100.0),
  @Layout.default_leaf_measure,
)
let box_b = tree.unrounded_layout(child_b)
println("child_b: x=" + box_b.x.to_string() + " w=" + box_b.width.to_string())
```

## Build & Verify

See [`BUILD.md`](BUILD.md) and [`AGENTS.md`](AGENTS.md).
