# `opraying/taffy` (`mbt-taffy`)

Zero-FFI, dual-target (`native + js`) CSS layout engine (`taffy-0.16.0` parity) and headless virtual geometry library for MoonBit (`v0.10.22+`).

## Packages

| Package | Role |
| :--- | :--- |
| `Taffy` | Taffy-0.16.0-class CSS layout engine (`LayoutTree`, `LayoutStyle`, `NodeId`, `LayoutBox`, `Rect`, `Point`, `Size`, `Edges`, `NodeFlags`, `DetailedGridInfo`) supporting Flexbox (incl. `Balance`/`BalanceReverse`), full CSS Grid (`minmax`, `repeat(auto-fill/auto-fit)`, areas, named lines, multi-span water-filling, dense auto-flow, Grid OOF grid-area CB), Block/Float/Clear (`TextAlign`, `Contain`), Table (auto/fixed + border-collapse paint hints), Out-of-Flow (`Static`/`Relative`/`Absolute`/`Fixed`), Sticky travel ranges, percentage/calc `padding`/`margin`/`border`/`gap`, `Dimension::Calc`, `Safe*` Box Alignment, 9-slot bit-packed `LayoutCache`, hoisted OOF cumulative zero-seam device-pixel rounding (`round_tree_cumulative`), `print_tree`, and measurement/caret page walks. |
| `TaffyVirtual` | Headless O(log N) Fenwick tree variable-height prefix sums (`Fenwick`), virtualized list windowing + overscan + cell slot recycling + anchor preservation (`ListState`), and viewport-clamped flip/shift/cover overlay placement math (`overlay_place`, `overlay_place_fitted`, `overlay_cover_origin`, `OverlayBook`). |

## Quick Start

```moonbit
let tree = @Taffy.LayoutTree::new()
let child_a = tree.new_leaf(@Taffy.LayoutStyle::fixed(120.0, 40.0))
let child_b = tree.new_leaf(
  { ..@Taffy.LayoutStyle::css_default(), flex_grow: 1.0, height: @Taffy.Length(40.0) },
)
let root = tree.new_with_children(
  { ..@Taffy.LayoutStyle::flex_row(), column_gap: 8.0 },
  [child_a, child_b],
)
let _ = tree.compute_layout_with_measure(
  root,
  @Taffy.SizeSpace::definite(width=400.0, height=100.0),
  @Taffy.default_leaf_measure,
)
let box_b = tree.unrounded_layout(child_b)
println("child_b: x=" + box_b.x.to_string() + " w=" + box_b.width.to_string())
```

## Build & Verify

See [`BUILD.md`](BUILD.md) and [`AGENTS.md`](AGENTS.md).
