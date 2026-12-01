# An event gives the simultaneous vertex map and the positive-dimensional
# simplices first appearing after that map. Point vertices are implicit at zero.
struct ModuleRipsEvent{T}
    diameter::T
    contractions::Vector{Pair{Int,Int}}
    faces::Vector{Vector{Int}}
end

function _module_tree(n, merges)
    total = n + length(merges)
    children = [Int[] for _ in 1:total]
    leaves = [i <= n ? [i] : Int[] for i in 1:total]
    parent = zeros(Int, total)
    for (i, group) in enumerate(merges)
        v = n + i
        length(group) >= 2 || throw(ArgumentError("node $v needs at least two children"))
        for u in group
            u isa Integer && 1 <= u < v || throw(ArgumentError("invalid child $u of node $v"))
            parent[u] == 0 || throw(ArgumentError("node $u has more than one parent"))
            parent[u] = v
            push!(children[v], u)
            append!(leaves[v], leaves[u])
        end
        sort!(children[v])
    end
    all(!iszero, @view(parent[1:total-1])) || throw(ArgumentError("hierarchy must have a single root"))
    return children, leaves, parent
end

# Compare c <= a+b without overflowing when a and b are machine integers.
function _module_triangle(c, a, b)
    short, long = minmax(a, b)
    c <= long && return true
    if c isa Rational || long isa Rational
        return big(c) - big(long) <= short
    end
    return c - long <= short
end

function _module_geometry(D::AbstractMatrix{T}, children, leaves, n) where {T}
    total = length(children)
    diam = fill!(Vector{T}(undef, total), zero(D[1, 1]))
    contact = fill!(Vector{Union{T,Nothing}}(undef, total), nothing)
    for i in 1:n
        iszero(D[i,i]) || throw(ArgumentError("nonzero diagonal at point $i"))
    end
    for v in n+1:total
        group = children[v]
        diam[v] = maximum(u -> diam[u], group)
        for j in 2:length(group), i in 1:j-1
            a, b = group[i], group[j]
            d = D[first(leaves[a]), first(leaves[b])]
            isfinite(d) && d > 0 || throw(ArgumentError("cross distances must be finite and positive"))
            for x in leaves[a], y in leaves[b]
                D[x,y] == d && D[y,x] == d ||
                    throw(ArgumentError("asymmetric or nonconstant distances between nodes $a and $b"))
            end
            _module_triangle(max(diam[a], diam[b]), d, d) ||
                throw(ArgumentError("triangle inequality fails between nodes $a and $b"))
            for u in (a, b)
                old = contact[u]
                contact[u] = isnothing(old) ? d : min(old, d)
            end
            diam[v] = max(diam[v], d)
            for k in 1:i-1
                x = first(leaves[group[k]])
                e = D[x, first(leaves[a])]
                f = D[x, first(leaves[b])]
                _module_triangle(d,e,f) && _module_triangle(e,d,f) && _module_triangle(f,d,e) ||
                    throw(ArgumentError("triangle inequality fails at node $v"))
            end
        end
    end
    # A child's complement is the union of its siblings and its parent's complement.
    owner = collect(1:total)
    for v in total:-1:n+1
        for u in children[v]
            if !isnothing(contact[v]) && contact[u] >= contact[v]
                contact[u] = contact[v]
                owner[u] = owner[v]
            end
        end
    end
    return contact, owner
end

function _validated_module_hierarchy(D, merges)
    Base.require_one_based_indexing(D)
    n = size(D, 1)
    n > 0 && n == size(D, 2) || throw(ArgumentError("expected a nonempty square metric matrix"))
    children, leaves, parent = _module_tree(n, merges)
    contact, owner = _module_geometry(D, children, leaves, n)
    return children, leaves, parent, contact, owner
end

function _module_faces!(record, D, leaves, children, stop, face, next, birth)
    for i in next:length(children)
        u = children[i]
        grade = birth
        for a in face
            grade = max(grade, D[first(leaves[a]), first(leaves[u])])
        end
        # The parent contracts at stop, so equality makes this face disappear
        # before it can appear. A superset has at least this birth grade.
        !isnothing(stop) && grade >= stop && continue
        push!(face, u)
        length(face) >= 2 && push!(record(grade).faces, copy(face))
        _module_faces!(record, D, leaves, children, stop, face, i+1, grade)
        pop!(face)
    end
end

"""
    module_rips_tower(D, merges)
    module_rips_tower(points, distance, merges)

Construct a simplicial tower approximating closed Vietoris–Rips on a finite
metric with a supplied hierarchy of metric modules. Each module must have
constant distance to each individual point outside it. Distances and module
equalities are checked without a tolerance. The multiplicative homotopy
interleaving factor is `sqrt(2)` when events are placed at their rescaled grades.

`D` is a nonempty, one-based, square distance matrix. Label the points
`1:n`. Entry `merges[i]` lists the children of node `n+i` (at least two).
A child must precede its parent. The final node is the root and every other
node has exactly one parent. A singleton has no merges. The three-argument
form builds the matrix using `distance(points[i], points[j])`.

The returned named tuple contains:

- `npoints` singleton vertices present at zero.
- `events`, sorted by exact, unscaled input `diameter`. At each event apply all
  `contractions` (old-node => new-node pairs) simultaneously, retaining all
  unlisted vertices and taking the set image of each simplex. Then add the
  listed positive-dimensional `faces`, in increasing dimension with sorted vertex labels. The resulting
  stage is present at the event and up to the next one. Use [`module_rips_scale`](@ref)
  to convert an event diameter to the model's radius or diameter scale.
- `positive_face_count`, `vertex_relations` and `presentation_size`. The latter
  counts initial vertices, vertex relations and positive-dimensional face
  additions. `size_bound` is the hierarchy bound `2n-1 + Σ(2^b-1-b)`, with
  `b` the number of children of each internal node.

The hierarchy is input, not inferred. Each pair of leaves is checked at its
least common ancestor. Validation uses O(n² + Σ b³) distance/triangle checks.
Enumerating sibling faces can be exponential in the maximum arity.

# Examples

```jldoctest
julia> using MetricSpaces

julia> D = [0 2 1; 2 0 1; 1 1 0];

julia> tower = module_rips_tower(D, [[1, 2], [4, 3]]);

julia> only(tower.events).contractions == [1 => 4, 2 => 4]
true

julia> only(tower.events).faces == [[3, 4]]
true

julia> tower.presentation_size
5
```
"""
function module_rips_tower(D::AbstractMatrix{T}, merges) where {T<:Real}
    children, leaves, parent, contact, owner = _validated_module_hierarchy(D, merges)
    n = size(D, 1)
    total = length(children)
    records = Dict{T, ModuleRipsEvent{T}}()
    record(d) = get!(records, d) do
        ModuleRipsEvent{T}(d, Pair{Int,Int}[], Vector{Int}[])
    end

    for u in 1:total-1
        p = parent[u]
        p == total && continue
        # Skip an internal block subsumed by another at its own contact grade.
        (u <= n || contact[u] < contact[p]) && push!(record(contact[p]).contractions, u => owner[p])
    end
    bound = 2 * big(n) - 1
    for v in n+1:total
        group = children[v]
        bound += (big(1) << length(group)) - 1 - length(group)
        _module_faces!(record, D, leaves, group, contact[v], Int[], 1, zero(D[1,1]))
    end
    events = sort!(collect(values(records)); by = event -> event.diameter)
    positive_face_count = 0
    for event in events
        sort!(event.faces; by=length, alg=Base.Sort.MergeSort)
        positive_face_count += length(event.faces)
    end
    vertex_relations = n == 1 ? 0 : n - length(children[total])
    presentation_size = n + vertex_relations + positive_face_count
    return (; npoints=n, events, positive_face_count, vertex_relations, presentation_size, size_bound=bound)
end

function module_rips_tower(points::AbstractVector, distance, merges)
    isempty(points) && throw(ArgumentError("expected a nonempty point collection"))
    return module_rips_tower([distance(x,y) for x in points, y in points], merges)
end

# Count weighted cliques, including the empty clique. At a mixed quotient,
# partition by whether the clique uses the pivot. Choose a low-degree pivot
# so the branch that includes it has a small common-neighbor search space.
function _module_weighted_cliques(adjacency, weights, candidates)
    pivot = 0
    min_degree = length(candidates)
    any_edge = false
    for i in candidates
        degree = count(j -> adjacency[i, j], candidates)
        any_edge |= degree > 0
        if degree < min_degree
            min_degree, pivot = degree, i
        end
    end
    if !any_edge
        return 1 + sum((weights[i] for i in candidates); init=big(0))
    elseif min_degree == length(candidates) - 1
        return prod((1 + weights[i] for i in candidates); init=big(1))
    end
    remaining = filter(!=(pivot), candidates)
    neighbors = filter(j -> adjacency[pivot, j], remaining)
    return _module_weighted_cliques(adjacency, weights, remaining) +
           weights[pivot] * _module_weighted_cliques(adjacency, weights, neighbors)
end

"""
    module_rips_face_count(D, merges, diameter)
    module_rips_face_count(points, distance, merges, diameter)

Count all nonempty faces of the raw closed Vietoris–Rips complex as a
`BigInt`. Include each edge of length at most `diameter`, using a finite
nonnegative diameter in the units of the input distances. The hierarchy and
metric are validated as in [`module_rips_tower`](@ref).

At each node, a face uses a clique of its child blocks. For each used
child, the child’s own nonempty face count gives the number of choices.
The algorithm uses a product at complete quotients and a sum at edgeless
quotients. A mixed quotient may require exponential work in its arity.
No raw faces or tower events are materialized.

# Examples

```jldoctest
julia> using MetricSpaces

julia> D = [0 2 1; 2 0 1; 1 1 0];

julia> module_rips_face_count(D, [[1, 2], [4, 3]], 1)
5

julia> module_rips_face_count(D, [[1, 2], [4, 3]], 2)
7
```
"""
function module_rips_face_count(D::AbstractMatrix{<:Real}, merges, diameter::Real)
    isfinite(diameter) && diameter >= 0 || throw(ArgumentError("expected a finite nonnegative diameter"))
    children, leaves = _validated_module_hierarchy(D, merges)
    n = size(D, 1)
    counts = fill(big(1), length(children))
    for v in (n + 1):length(children)
        group = children[v]
        representatives = [first(leaves[u]) for u in group]
        adjacent = falses(length(group), length(group))
        for j in eachindex(group), i in 1:(j - 1)
            if D[representatives[i], representatives[j]] <= diameter
                adjacent[i, j] = adjacent[j, i] = true
            end
        end
        counts[v] = _module_weighted_cliques(adjacent, counts[group], collect(eachindex(group))) - 1
    end
    return last(counts)
end

function module_rips_face_count(points::AbstractVector, distance, merges, diameter::Real)
    isempty(points) && throw(ArgumentError("expected a nonempty point collection"))
    return module_rips_face_count([distance(x, y) for x in points, y in points], merges, diameter)
end

"""
    module_rips_scale(diameter; convention=:diameter, squared=false)

Convert a raw event diameter of [`module_rips_tower`](@ref) to its closed,
rescaled model grade. The diameter grade is `sqrt(2)*diameter`. For closed
Rips with threshold `2r`, use `convention=:radius` to get `diameter/sqrt(2)`.
With `squared=true`, integer and rational arguments give an exact squared grade
using arbitrary-precision arithmetic.
"""
function module_rips_scale(diameter::Real; convention=:diameter, squared::Bool=false)
    convention in (:diameter, :radius) || throw(ArgumentError("convention must be :diameter or :radius"))
    isfinite(diameter) && diameter >= 0 || throw(ArgumentError("expected a finite nonnegative diameter"))
    if squared
        d = diameter isa Union{Integer,Rational} ? big(diameter) : diameter
        return convention === :diameter ? 2 * d^2 : d^2 * (1//2)
    end
    d = float(diameter)
    c = sqrt(oftype(d, 2))
    return convention === :diameter ? d*c : d/c
end
