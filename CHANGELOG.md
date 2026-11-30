# Changelog

## 0.1.0 (2026-11-30)

- Initial release of standalone pure-MoonBit (`native + js`, zero-FFI) CSS layout engine and virtual geometry module `opraying/layout`.
- `Layout`: Consumer-neutral geometry (`Point`, `Size`, `Rect`, `ClipRect`, `Edges`, `NodeFlags`), `LayoutStyle` (Flexbox, CSS Grid, Block, Table, Out-of-Flow, Sticky, writing modes, aspect ratio, CSS shorthand parsers), slab-allocated `LayoutTree` with dirty relayout boundaries and 8-slot leaf measure caching, Flexbox/Grid/Block/Table/OOF/Sticky compute engines, cumulative 1/64-pixel zero-seam rounding (`round_tree_cumulative`), layout scope transition tracking, and measurement/caret page walks.
- `LayoutVirtual`: Headless O(log N) Fenwick tree variable-height prefix sums (`Fenwick`), virtualized list windowing + overscan + cell recycling + sticky headers + anchor preservation (`ListState`), and viewport-clamped flip/shift/cover overlay placement (`overlay_place`, `overlay_place_fitted`, `overlay_cover_origin`, `OverlayBook`).
