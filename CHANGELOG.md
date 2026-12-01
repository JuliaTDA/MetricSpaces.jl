# Changelog

Notable changes to MetricSpaces are recorded here.

## Unreleased

- Restore multithreaded distance, neighborhood, and density calculations using Julia's thread scheduler.
- Skip sorting the indexed nearest-neighbor distances when the summary is
  the built-in minimum or maximum.
- Copy point-matrix columns directly into static vectors.
- Materialize lists of points directly as static vectors.
- Copy static floating-point coordinates directly when building point matrices.
- Share the Float64 Euclidean distance calculation between indexed queries
  and ToMATo's supplied radius neighbors.
- Reuse compact adjacency and a Dijkstra heap for geodesic distances, and
  prune low-dimensional Euclidean neighbor searches with exact axis bounds.
- Restrict the geodesic distance matrix transpose to connected components.
- Extend exact axis pruning to geodesic distances with the Manhattan metric.
- Compute geodesic distances from selected origins with the `sources` keyword.
- Use a balanced k-d tree for exact neighbor searches on large geodesic graphs.
- Build the weighted adjacency directly for indexed geodesic neighbor searches.
- Traverse large geodesic graphs in spatial order for batches of selected origins.

- Build metric-module Rips towers and count raw Rips faces from a hierarchy.
- Certify Rips model size lower bounds from persistent cup powers.
- Refine directed graphs with semi-reciprocal clustering.

- Add vertex-cubical ECC, simplicial/cubical ECT, exact centered SECT integrals,
  direction sampling and stable-order Euler tables.
- Support finite real weights per simplex in `ect`, with weighted output
  accepted by `sect` and `euler_table`.
- Add exact anisotropic Euclidean distance transforms and binary-image height,
  radial, dilation, erosion and signed-distance filtrations, with an optional MLJ adapter.

- Prepare the package for its first General registry release.
- Add complete dependency compatibility bounds and Aqua quality checks.
- Restore testing on the minimum supported Julia version.
- Remove the unused OhMyThreads dependency, whose bound made Julia 1.8
  resolution impossible.
- Replace uses of Julia 1.9's `stack` with equivalent Julia 1.8-compatible
  matrix construction.
- Record the existing `EuclideanSpace` alias constructors as expected Aqua
  piracy failures pending a future container-type redesign.

## 0.2.0

- Add geometric datasets, density estimators, sampling, transformations, and
  neighborhood constructions.
- Add geodesic distances and two-dimensional nerve construction.

## 0.1.0

- Initial public release of metric-space types and distance utilities.
