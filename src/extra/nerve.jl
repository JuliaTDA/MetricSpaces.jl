"""
    nerve_1d(C::Vector, edge_condition::Function) -> Graph

Constructs the 1-dimensional nerve (graph) of a given covering `C`.

Each element of the covering corresponds to a node in the graph. An edge is added between nodes `i` and `j` if `edge_condition(C[i], C[j])` returns `true`.

# Arguments
- `C::Vector`: A collection of sets representing the covering.
- `edge_condition::Function`: A function `(a, b) -> Bool` that determines whether an edge should be added between two covering elements.

# Returns
- `Graph`: A graph where nodes represent covering elements and edges are determined by the edge condition.

"""
function nerve_1d(C::Vector, edge_condition::Function)
    n = C |> length
    g = Graph(n)

    for i ∈ 1:n
        for j ∈ (i + 1):n
            if edge_condition(C[i], C[j])
                add_edge!(g, i, j)
            end
        end
    end

    return g
end

"""
    nerve_1d(C::Vector) -> Graph

Constructs the 1-dimensional nerve (graph) of a given covering `C`.

Each element of the covering corresponds to a node in the graph. An edge is added between nodes `i` and `j` if the corresponding sets `C[i]` and `C[j]` are not disjoint (i.e., they have a non-empty intersection).

# Arguments
- `C::Vector`: A collection of sets representing the covering.

# Returns
- `Graph`: A graph where nodes represent covering elements and edges represent non-disjoint intersections between covering sets.

"""
nerve_1d(C::Vector) = nerve_1d(C, (a, b) -> !isdisjoint(a, b))

# Predicate constructors

"""
    min_intersection(n::Int) -> Function

Returns a predicate that checks whether two sets have at least `n` elements in common.

# Example
```julia
nerve_1d(cover, min_intersection(3))
```
"""
function min_intersection(n::Int)
    (a, b) -> begin
        sb = Set(b)
        count(x -> x in sb, a) >= n
    end
end

"""
    percentage_intersection(p::Real; mode::Symbol=:or) -> Function

Returns a predicate that checks whether two sets overlap by at least a fraction `p` of their sizes.

- `mode=:or`: edge if `|A∩B|/|A| >= p` OR `|A∩B|/|B| >= p`
- `mode=:and`: edge if `|A∩B|/|A| >= p` AND `|A∩B|/|B| >= p` (mutual overlap)

# Example
```julia
nerve_1d(cover, percentage_intersection(0.5))              # mode=:or (default)
nerve_1d(cover, percentage_intersection(0.5, mode=:and))   # mutual overlap
```
"""
function percentage_intersection(p::Real; mode::Symbol=:or)
    (a, b) -> begin
        sb = Set(b)
        inter = count(x -> x in sb, a)
        if mode == :or
            inter >= p * length(a) || inter >= p * length(b)
        else
            inter >= p * length(a) && inter >= p * length(b)
        end
    end
end

"""
    jaccard_threshold(t::Real) -> Function

Returns a predicate that checks whether the Jaccard similarity `|A∩B| / |A∪B|` of two sets is at least `t`.

# Example
```julia
nerve_1d(cover, jaccard_threshold(0.3))
```
"""
function jaccard_threshold(t::Real)
    (a, b) -> begin
        sb = Set(b)
        inter = count(x -> x in sb, a)
        union_size = length(a) + length(b) - inter
        union_size == 0 ? false : inter / union_size >= t
    end
end

"""
    nerve_2d(C::Vector) -> NamedTuple{(:graph, :triangles)}

Constructs the 2-dimensional nerve of a covering `C`.

Returns a NamedTuple with:
- `graph::Graph`: nodes are covering elements; edges connect non-disjoint pairs.
- `triangles::Vector{NTuple{3,Int}}`: triples `(i,j,k)` with `i<j<k` such that
  `C[i] ∩ C[j] ∩ C[k]` is non-empty (Čech-style 2-simplex condition).

# Example
```julia
C = [[1,2,3,4], [3,4,5], [4,5,6]]
result = nerve_2d(C)
result.graph       # Graph with 3 nodes, 3 edges
result.triangles   # [(1,2,3)] — triple intersection {4} is non-empty
```
"""
function nerve_2d(C::Vector)
    layers = nerve_simplices(C, 2)
    g = Graph(length(C))
    if length(layers) >= 2
        for edge in layers[2]
            add_edge!(g, edge...)
        end
    end
    triangles = length(layers) >= 3 ? NTuple{3,Int}[Tuple(s) for s in layers[3]] :
        NTuple{3,Int}[]
    return (graph = g, triangles = triangles)
end

function _witness_subsets!(found::Set{NTuple{N,Int}}, sets, buffer, depth, start) where {N}
    if depth > N
        push!(found, ntuple(i -> buffer[i], Val(N)))
        return nothing
    end
    @inbounds for i in start:(length(sets) - N + depth)
        buffer[depth] = sets[i]
        _witness_subsets!(found, sets, buffer, depth + 1, i + 1)
    end
    return nothing
end

function _nerve_layer(memberships, ::Val{N}) where {N}
    found = Set{NTuple{N,Int}}()
    buffer = Vector{Int}(undef, N)
    for sets in memberships
        _witness_subsets!(found, sets, buffer, 1, 1)
    end
    return collect.(sort!(collect(found)))
end

"""
    nerve_simplices(cover, max_dim)

Return the nerve layers through dimension `max_dim`, stopping at the first
empty layer. Layer `d + 1` contains sorted vertex lists of dimension `d`.
Every cover element has a vertex. A higher simplex requires a single
observation shared by all its cover elements.
"""
function nerve_simplices(cover::AbstractVector, max_dim::Integer)
    max_dim >= 0 || throw(ArgumentError("max_dim must be nonnegative"))
    layers = [[[i] for i in 1:length(cover)]]
    (isempty(cover) || max_dim == 0) && return layers
    memberships = Dict{eltype(eltype(cover)),Vector{Int}}()
    for (i, group) in enumerate(cover), point in group
        ids = get!(Vector{Int}, memberships, point)
        (isempty(ids) || last(ids) != i) && push!(ids, i)
    end
    witnesses = Set(values(memberships))
    for d in 1:max_dim
        layer = _nerve_layer(witnesses, Val(d + 1))
        push!(layers, layer)
        isempty(layer) && break
    end
    return layers
end

"""
    simplices(complex, dim::Integer)

Iterate over the simplices of dimension `dim` as tuples of vertex labels.
A dimension absent from the complex has an empty iterator. Accepts a flat
vector of simplex tuples or the result of [`nerve_2d`](@ref); other complex types
can implement this interface without changing their storage.
"""
function simplices(complex::AbstractVector{<:Tuple}, dim::Integer)
    return (s for s in complex if !isempty(s) && length(s) - 1 == dim)
end

function simplices(nerve::NamedTuple{(:graph,:triangles),<:Tuple{Graphs.AbstractGraph,AbstractVector}},
        dim::Integer)
    return dim == 2 ? (Tuple(t) for t in nerve.triangles) : simplices(nerve.graph, dim)
end

function simplices(graph::Graphs.AbstractGraph, dim::Integer)
    dim == 0 && return ((v,) for v in Graphs.vertices(graph))
    dim == 1 && return ((Graphs.src(e), Graphs.dst(e)) for e in Graphs.edges(graph))
    return ()
end
