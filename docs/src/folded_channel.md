```@raw html
<script setup>
import foldedChannelFigure from './assets/folded-channel.png'
import foldedChannelSource from './assets/folded-channel.jl?url'
</script>
```

# Can nearby points lie on opposite sides of a fold?

Imagine measurements taken along a U-shaped channel. Two stations across the
fold are only 0.78 units apart in the plane. A route constrained to follow
the channel travels more than six units between them. Which distance should
determine their neighborhood?

```@raw html
<img :src="foldedChannelFigure" width="1620" height="660" alt="The same U-shaped channel three ways. The point opposite the query is within the straight-line neighborhood and the k=16 graph neighborhood. The k=2 neighborhood stays on the query's own arm.">
```

## Measure the same pair three ways

The example generates 77 stations in order along the channel. To run the
examples locally, download the script and call
`include("folded-channel.jl")` from the directory containing it.

```@raw html
<a :href="foldedChannelSource" download="folded-channel.jl">Download Julia script</a>
```

```@example folded
using MetricSpaces
Base.include(@__MODULE__, joinpath(pkgdir(MetricSpaces), "docs", "src", "assets", "folded-channel.jl")) # hide

X = EuclideanSpace(folded_channel())
query, opposite = 6, length(X) - 5
ambient = dist_euclidean(X[query], X[opposite])
along = vec(geodesic_distance(X; k=2, sources=[query]))
shortcut = vec(geodesic_distance(X; k=16, sources=[query]))

(across_the_fold=ambient, along_the_channel=along[opposite],
    through_a_shortcut=shortcut[opposite])
```

The graph connects each point to its `k` nearest other observations and
treats connections as undirected. The edge weights are the Euclidean distances
between their endpoints. At `k=2` the graph follows the bend and the shortest
path is approximately 6.62 units. At `k=16` the graph adds an edge across the
fold and the shortest path shrinks to 0.78, equal to the straight-line
distance.

## Ask the same neighborhood question

The radius is fixed at 1.05 in all three panels. The `sources` keyword computes
the query's row of graph distances, which `vec` turns into a vector.
An observation at distance exactly 1.05 would be outside each open ball.

```@example folded
radius = 1.05
by_coordinate = ball_ids(X, X[query], radius)
along_the_channel = findall(<(radius), along)
with_shortcuts = findall(<(radius), shortcut)

@assert all(isfinite, along)
@assert opposite in by_coordinate && opposite ∉ along_the_channel
@assert opposite in with_shortcuts

(straight_line=length(by_coordinate),
    follows_the_bend=length(along_the_channel),
    permits_shortcuts=length(with_shortcuts))
```

Check both connectivity and plausible long-range pairs when choosing `k`.
This example uses roughly equally spaced observations on a curve. Uneven sampling can
leave disconnected pieces or make shortcuts appear at a much smaller `k`.
If a downstream method accepts a precomputed distance matrix, preserve the same
observation order and decide how to handle infinite distances before passing it
on.

To regenerate the figure, add `CairoMakie` to an environment with
`MetricSpaces` and run `julia --project=/path/to/environment folded-channel.jl`.
The script writes the PNG beside itself. See
[transformations and geodesic distances](transformations.md) for the
dense matrix and connectivity conventions.
