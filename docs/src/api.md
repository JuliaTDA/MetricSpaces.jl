# API Reference

The guides explain conventions and show executable examples. This page collects public docstrings by task. Distance wrapper names and normalization helpers are explained in [Distance Functions](@ref) and [Transformations and geodesic distances](@ref).

## Core types and intervals

```@autodocs
Modules = [MetricSpaces]
Order = [:type, :constant, :function]
Pages = ["types.jl", "real.jl"]
Public = true
Private = false
```

## Distance matrices and norms

```@autodocs
Modules = [MetricSpaces]
Order = [:type, :constant, :function]
Pages = ["distances.jl", "norm.jl"]
Public = true
Private = false
```

## Balls and nearest neighbors

```@autodocs
Modules = [MetricSpaces]
Order = [:type, :constant, :function]
Pages = ["ball.jl", "neighborhood.jl"]
Public = true
Private = false
```

The index-returning helper is available with its module qualifier:

```@docs
MetricSpaces.k_neighbors_ids
```

## Filters and density scores

```@autodocs
Modules = [MetricSpaces]
Order = [:type, :constant, :function]
Pages = ["filters.jl"]
Public = true
Private = false
```

## Landmark and random sampling

```@autodocs
Modules = [MetricSpaces]
Order = [:type, :constant, :function]
Pages = ["sampling.jl"]
Public = true
Private = false
```

## Coordinate transformations

```@autodocs
Modules = [MetricSpaces]
Order = [:type, :constant, :function]
Pages = ["transformations.jl"]
Public = true
Private = false
```

## Geodesic distances

```@autodocs
Modules = [MetricSpaces]
Order = [:type, :constant, :function]
Pages = ["geodesic.jl"]
Public = true
Private = false
```

## Metric-module Rips towers

```@docs
module_rips_tower
module_rips_face_count
module_rips_scale
```

## Rips model size certificates

```@docs
rips_cup_size_bound
```

## Semi-reciprocal clustering of directed graphs

The directed four-cycle splits into opposite pairs in the first two-hop round.
Neither pair retains any non-loop edges in its induced graph, so the second
round splits both pairs into singletons.

```@example semireciprocal
using Graphs, MetricSpaces
g = SimpleDiGraph(4)
for u in 1:4
    add_edge!(g, u, mod1(u + 1, 4))
end
result = semireciprocal_clustering(g; hops=2)
@assert result == (blocks=[[1], [2], [3], [4]], depth=2)
@assert result.depth == semireciprocal_depth_bound(4, 2)
```

```@docs
semireciprocal_clustering
semireciprocal_depth_bound
```

## Cover nerves

```@autodocs
Modules = [MetricSpaces]
Order = [:type, :constant, :function]
Pages = ["nerve.jl"]
Public = true
Private = false
```

## Binary-image filtrations

```@autodocs
Modules = [MetricSpaces]
Order = [:type, :constant, :function]
Pages = ["images.jl"]
Public = true
Private = false
```

## Euler curves and transforms

```@autodocs
Modules = [MetricSpaces]
Order = [:type, :constant, :function]
Pages = ["euler.jl"]
Public = true
Private = false
```

## Dataset generators

```@autodocs
Modules = [MetricSpaces.Datasets]
Order = [:function]
Public = true
Private = false
```
