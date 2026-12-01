using SparseArrays
using Graphs: connected_components, dijkstra_shortest_paths, has_edge, neighbors

"""
    geodesic_distance(X::MetricSpace; k::Int = 5, d = dist_euclidean, sources = nothing)

Compute the pairwise geodesic-distance matrix for `X` via a k-nearest-neighbor
graph (using distance `d`) and Dijkstra's algorithm.

Returns an `n × n` matrix where entry `(i, j)` is the shortest-path distance from
point `i` to point `j` along the kNN graph. Disconnected components yield `Inf`.
With an integer vector `sources`, returns a `length(sources) × n` matrix of
distances from the requested origins in the given order, including repeats.

This is the manifold-aware distance underlying Isomap; useful whenever ambient
Euclidean distance doesn't reflect intrinsic geometry (e.g. swiss roll).

# Arguments
- `X::MetricSpace`: input point cloud
- `k::Int = 5`: number of nearest neighbors per point (excluding self)
- `d`: distance function (default `dist_euclidean`)
- `sources`: source indices (default `nothing` requests every point)
"""
function geodesic_distance(X::MetricSpace; k::Int=5, d=dist_euclidean,
                           sources::Union{Nothing,AbstractVector{<:Integer}}=nothing)
    selected = nothing
    if sources !== nothing
        n = length(X)
        isempty(sources) && return Matrix{Float64}(undef, 0, n)
        selected = Vector{Int}(undef, length(sources))
        for (row, source) in enumerate(sources)
            1 <= source <= n || throw(BoundsError(X, source))
            selected[row] = source
        end
    end
    query = _geodesic_neighbor_search(X, k + 1, d)
    return _geodesic_distance(X, k + 1, d, query, selected)
end

function _geodesic_distance(X, count, d, query, sources)
    n = length(X)
    g = Graph(n)
    edges = Tuple{Int,Int,Float64}[]
    nonnegative = true
    for i in 1:n
        ids = _geodesic_neighbors!(query, X, i, count, d)
        for j in ids
            j == i && continue
            if !has_edge(g, i, j)
                add_edge!(g, i, j)
                w = Float64(_dtm_neighbor_distance(d, X[i], X[j]))
                push!(edges, (i, j, w))
                nonnegative &= isfinite(w) && w >= 0
            end
        end
    end

    if !nonnegative
        # Keep Graphs' behavior for a custom distance outside Dijkstra's
        # finite, nonnegative domain.
        weights = spzeros(Float64, n, n)
        for (i, j, w) in edges
            weights[i, j] = w
            weights[j, i] = w
        end
        origins = sources === nothing ? (1:n) : sources
        D = Matrix{Float64}(undef, length(origins), n)
        for (row, source) in enumerate(origins)
            D[row, :] .= dijkstra_shortest_paths(g, source, weights).dists
        end
        return D
    end

    offsets = Vector{Int}(undef, n + 1)
    offsets[1] = 1
    for v in 1:n
        offsets[v + 1] = offsets[v] + length(neighbors(g, v))
    end
    adjacency = Vector{Tuple{Int,Float64}}(undef, offsets[end] - 1)
    position = copy(offsets)
    @inbounds for (i, j, w) in edges
        adjacency[position[i]] = (j, w)
        adjacency[position[j]] = (i, w)
        position[i] += 1
        position[j] += 1
    end
    sources === nothing || return _geodesic_source_paths(offsets, adjacency, sources)
    components = connected_components(g)
    return _geodesic_paths(offsets, adjacency, length(components) > 1 ? components : nothing)
end

struct _GeodesicAxisSearch{T}
    order::Vector{Int}
    ranks::Vector{Int}
    coordinates::Vector{T}
    ids::Vector{Int}
    distances::Vector{Float64}
end

struct _GeodesicKDSearch{P,T}
    points::Vector{P}
    order::Vector{Int}
    splits::Vector{Tuple{Int,T,T,Int,Int}}
    ids::Vector{Int}
    distances::Vector{Float64}
end

function _geodesic_distance(X, count, d, query::Union{_GeodesicAxisSearch,_GeodesicKDSearch}, sources)
    # The indexed paths are only used for finite, built-in metrics.
    label_type = length(X) <= typemax(Int32) ? Int32 : Int
    ranks = if query isa _GeodesicKDSearch && sources !== nothing &&
               length(X) >= 16_384 && length(sources) >= 4
        invperm(query.order)
    else
        nothing
    end
    offsets, adjacency = _geodesic_indexed_adjacency(X, count, d, query, label_type, ranks)
    sources === nothing || return _geodesic_source_paths(offsets, adjacency, sources, ranks)
    components = _geodesic_components(offsets, adjacency)
    return _geodesic_paths(offsets, adjacency, length(components) > 1 ? components : nothing)
end

@inline _geodesic_rank(::Nothing, vertex) = vertex
@inline _geodesic_rank(ranks, vertex) = @inbounds ranks[vertex]

function _geodesic_indexed_adjacency(X, count, d, query, ::Type{I}, ranks=nothing) where {I}
    n = length(X)
    chosen = Matrix{I}(undef, count, n)
    offsets = zeros(Int, n + 1)
    offsets[1] = 1
    if ranks !== nothing
        # Nearby queries reuse the same branches and leaves. Keep the choices
        # in input order for the subsequent reciprocal-edge pass.
        @inbounds for i in query.order
            ids = _geodesic_neighbors!(query, X, i, count, d)
            for slot in 1:count
                chosen[slot, i] = ids[slot]
            end
        end
    end
    @inbounds for i in 1:n
        u = _geodesic_rank(ranks, i)
        ids = ranks === nothing ? _geodesic_neighbors!(query, X, i, count, d) : @view(chosen[:, i])
        for slot in 1:count
            j = Int(ids[slot])
            # If the lower origin already selected this edge, its forward
            # entry is still present in that column.
            if j == i || (j < i && _geodesic_has_forward_neighbor(chosen, j, I(i)))
                chosen[slot, i] = 0
            else
                chosen[slot, i] = j
                v = _geodesic_rank(ranks, j)
                offsets[u + 1] += 1
                offsets[v + 1] += 1
            end
        end
    end
    @inbounds for i in 1:n
        offsets[i + 1] += offsets[i]
    end
    adjacency = Vector{Tuple{Int,Float64}}(undef, offsets[end] - 1)
    next = copy(offsets)
    @inbounds for i in 1:n
        u = _geodesic_rank(ranks, i)
        for slot in 1:count
            j = Int(chosen[slot, i])
            j == 0 && continue
            v = _geodesic_rank(ranks, j)
            w = Float64(_dtm_neighbor_distance(d, X[i], X[j]))
            adjacency[next[u]] = (v, w)
            adjacency[next[v]] = (u, w)
            next[u] += 1
            next[v] += 1
        end
    end
    return offsets, adjacency
end

@inline function _geodesic_has_forward_neighbor(chosen, origin, candidate)
    @inbounds for slot in axes(chosen, 1)
        chosen[slot, origin] == candidate && return true
    end
    return false
end

function _geodesic_components(offsets, adjacency)
    n = length(offsets) - 1
    seen = falses(n)
    components = Vector{Int}[]
    @inbounds for root in 1:n
        seen[root] && continue
        vertices = [root]
        seen[root] = true
        head = 1
        while head <= length(vertices)
            u = vertices[head]
            for edge in offsets[u]:(offsets[u + 1] - 1)
                v = adjacency[edge][1]
                if !seen[v]
                    seen[v] = true
                    push!(vertices, v)
                end
            end
            head += 1
        end
        length(vertices) == n || sort!(vertices)
        push!(components, vertices)
    end
    return components
end

_geodesic_neighbor_search(X, count, d) = nothing

function _geodesic_neighbor_search(X::EuclideanSpace{D,T}, count, d) where {D,T<:Union{Float32,Float64}}
    n = length(X)
    ((d === Distances.euclidean || d === Distances.cityblock) && 1 <= D <= 8 && n >= 128 &&
     1 <= count <= min(64, n ÷ 8) && _dtm_safe_coordinates(X, X, D)) || return nothing
    if 2 <= D <= 4 && n >= 4096 && count <= 32
        return _geodesic_kd_search(X, count)
    end
    return _geodesic_axis_search(X, count)
end

function _geodesic_axis_search(X::EuclideanSpace{D}, count) where {D}
    spans = ntuple(Val(D)) do axis
        lo, hi = extrema(point -> point[axis], X)
        Float64(hi) - Float64(lo)
    end
    axis = argmax(spans)
    order = sortperm(X; by=x -> x[axis])
    coordinates = [X[i][axis] for i in order]
    return _GeodesicAxisSearch(order, invperm(order), coordinates,
                               Vector{Int}(undef, count), Vector{Float64}(undef, count))
end

const _GEODESIC_LEAF_SIZE = 16

function _geodesic_kd_search(X::EuclideanSpace{D,T}, count) where {D,T}
    n = length(X)
    order = collect(1:n)
    internal_nodes = nextpow(2, cld(n, _GEODESIC_LEAF_SIZE)) - 1
    splits = Vector{Tuple{Int,T,T,Int,Int}}(undef, internal_nodes)
    _geodesic_build_splits!(splits, order, X, 1, 1, n)
    return _GeodesicKDSearch(X[order], order, splits,
                              Vector{Int}(undef, count), Vector{Float64}(undef, count))
end

function _geodesic_build_splits!(splits, order, X::EuclideanSpace{D}, node, lo, hi) where {D}
    hi - lo < _GEODESIC_LEAF_SIZE && return nothing
    indices = @view order[lo:hi]
    spans = ntuple(Val(D)) do axis
        a, b = extrema(i -> X[i][axis], indices)
        b - a
    end
    axis = argmax(spans)
    coordinate(i) = @inbounds X[i][axis]
    key(i) = (coordinate(i), i)
    middle = (lo + hi) >>> 1
    median = key(partialsort!(indices, middle - lo + 1; by=key))
    # Partial sorting guarantees the median, so explicitly partition all IDs.
    j, left_id, right_id = lo, typemax(Int), typemax(Int)
    right_lo = oftype(first(median), Inf)
    @inbounds for i in lo:hi
        id = order[i]
        candidate = key(id)
        if candidate <= median
            order[i], order[j] = order[j], id
            j += 1
            left_id = min(left_id, id)
        else
            right_lo = min(right_lo, first(candidate))
            right_id = min(right_id, id)
        end
    end
    splits[node] = (axis, first(median), right_lo, left_id, right_id)
    _geodesic_build_splits!(splits, order, X, 2node, lo, middle)
    _geodesic_build_splits!(splits, order, X, 2node + 1, middle + 1, hi)
    return nothing
end

_geodesic_neighbors!(::Nothing, X, i, count, d) = k_neighbors_ids(X, X[i], count, d)

@inline function _geodesic_axis_bound(delta, d)
    # Use the coordinate type to match Euclidean's rounding when squaring
    # underflows. For Manhattan, the absolute difference is already a bound.
    return Float64(d === Distances.cityblock ? abs(delta) : sqrt(abs2(delta)))
end

@inline function _geodesic_axis_distance(coordinates, x, i, d)
    1 <= i <= length(coordinates) || return Inf
    return _geodesic_axis_bound(x - @inbounds(coordinates[i]), d)
end

# Both metrics return finite, nonnegative distances on indexed coordinates.
@inline _geodesic_precedes(d, i, other_d, other_i) =
    d < other_d || (d == other_d && i < other_i)

@inline function _geodesic_insert_neighbor!(ids, distances, count, filled, candidate, distance)
    @inbounds begin
        # Match partialsortperm's stable order when distances tie.
        if filled < count
            filled += 1
        elseif !_geodesic_precedes(distance, candidate, distances[count], ids[count])
            return filled
        end
        slot = filled
        while slot > 1 && _geodesic_precedes(distance, candidate, distances[slot - 1], ids[slot - 1])
            ids[slot] = ids[slot - 1]
            distances[slot] = distances[slot - 1]
            slot -= 1
        end
        ids[slot] = candidate
        distances[slot] = distance
    end
    return filled
end

function _geodesic_neighbors!(search::_GeodesicAxisSearch, X, i, count, d)
    coordinates, order = search.coordinates, search.order
    ids, distances = search.ids, search.distances
    @inbounds begin
        x = X[i]
        lo = search.ranks[i]
        hi = lo + 1
        coordinate = coordinates[lo]
        lower = 0.0
        upper = _geodesic_axis_distance(coordinates, coordinate, hi, d)
        inserted = 0
        while lo > 0 || hi <= length(order)
            inserted == count && min(lower, upper) > distances[count] && break
            if lo > 0 && (hi > length(order) || lower <= upper)
                candidate = order[lo]
                lo -= 1
                lower = _geodesic_axis_distance(coordinates, coordinate, lo, d)
            else
                candidate = order[hi]
                hi += 1
                upper = _geodesic_axis_distance(coordinates, coordinate, hi, d)
            end
            inserted = _geodesic_insert_neighbor!(ids, distances, count, inserted,
                                                   candidate, Float64(d(x, X[candidate])))
        end
    end
    return ids
end

function _geodesic_neighbors!(search::_GeodesicKDSearch, X, i, count, d)
    _geodesic_kd_visit!(search, X[i], count, d, 1, 1, length(X), 0)
    return search.ids
end

function _geodesic_kd_visit!(search, x, count, d, node, lo, hi, filled)
    ids, distances = search.ids, search.distances
    @inbounds begin
        if hi - lo < _GEODESIC_LEAF_SIZE
            for i in lo:hi
                distance = Float64(d(x, search.points[i]))
                filled = _geodesic_insert_neighbor!(ids, distances, count, filled,
                                                     search.order[i], distance)
            end
            return filled
        end
        axis, left_hi, right_lo, left_id, right_id = search.splits[node]
        p = x[axis]
        middle = (lo + hi) >>> 1
        if p <= left_hi
            filled = _geodesic_kd_visit!(search, x, count, d, 2node, lo, middle, filled)
            bound = _geodesic_axis_bound(max(zero(p), right_lo - p), d)
            if filled < count || _geodesic_precedes(bound, right_id, distances[count], ids[count])
                filled = _geodesic_kd_visit!(search, x, count, d, 2node + 1, middle + 1, hi, filled)
            end
        else
            filled = _geodesic_kd_visit!(search, x, count, d, 2node + 1, middle + 1, hi, filled)
            bound = _geodesic_axis_bound(p - left_hi, d)
            if filled < count || _geodesic_precedes(bound, left_id, distances[count], ids[count])
                filled = _geodesic_kd_visit!(search, x, count, d, 2node, lo, middle, filled)
            end
        end
    end
    return filled
end

function _geodesic_paths(offsets, adjacency, components=nothing)
    n = length(offsets) - 1
    D = Matrix{Float64}(undef, n, n)
    heap = Vector{Int}(undef, n)
    positions = zeros(Int, n)
    # Sources were written to contiguous columns. Return paths in the
    # original source-row order, even when reversed paths round differently.
    if components === nothing
        for source in 1:n
            dist = @view D[:, source]
            fill!(dist, Inf)
            _geodesic_dijkstra!(dist, offsets, adjacency, heap, positions, source)
        end
        _geodesic_transpose!(D)
    else
        fill!(D, Inf)
        for vertices in components
            for source in vertices
                dist = @view D[:, source]
                _geodesic_dijkstra!(dist, offsets, adjacency, heap, positions, source)
            end
            # Cross-component entries are already Inf in both directions.
            _geodesic_transpose!(D, vertices)
        end
    end
    return D
end

function _geodesic_source_paths(offsets, adjacency, sources, ranks=nothing)
    n = length(offsets) - 1
    rows = length(sources)
    D = Matrix{Float64}(undef, rows, n)
    heap = Vector{Int}(undef, n)
    positions = zeros(Int, n)
    # A single output row in the original order can serve as the work vector.
    direct = rows == 1 && ranks === nothing
    dist = direct ? vec(D) : Vector{Float64}(undef, n)
    for (row, source) in enumerate(sources)
        fill!(dist, Inf)
        _geodesic_dijkstra!(dist, offsets, adjacency, heap, positions, _geodesic_rank(ranks, source))
        if ranks !== nothing
            # Destinations remain in the input order in the returned matrix.
            @inbounds for j in 1:n
                D[row, j] = dist[ranks[j]]
            end
        elseif !direct
            copyto!(@view(D[row, :]), dist)
        end
    end
    return D
end

function _geodesic_dijkstra!(dist, offsets, adjacency, heap, positions, source)
    @inbounds begin
        dist[source] = 0.0
        heap[1] = source
        positions[source] = 1
        count = 1
        while count > 0
            u = heap[1]
            positions[u] = 0
            tail = heap[count]
            count -= 1
            if count > 0
                _geodesic_sift_down!(heap, positions, dist, tail, count)
            end
            distance = dist[u]
            for edge in offsets[u]:(offsets[u + 1] - 1)
                v, weight = adjacency[edge]
                candidate = distance + weight
                if candidate < dist[v]
                    dist[v] = candidate
                    slot = positions[v]
                    if slot == 0
                        count += 1
                        slot = count
                    end
                    _geodesic_sift_up!(heap, positions, dist, v, slot, candidate)
                end
            end
        end
    end
    return nothing
end

@inline function _geodesic_sift_up!(heap, positions, dist, vertex, slot, distance)
    @inbounds begin
        while slot > 1
            parent = slot >>> 1
            v = heap[parent]
            dist[v] <= distance && break
            heap[slot] = v
            positions[v] = slot
            slot = parent
        end
        heap[slot] = vertex
        positions[vertex] = slot
    end
    return nothing
end

@inline function _geodesic_sift_down!(heap, positions, dist, vertex, count)
    @inbounds begin
        distance = dist[vertex]
        slot = 1
        while slot <= count >>> 1
            child = 2slot
            if child < count && dist[heap[child + 1]] < dist[heap[child]]
                child += 1
            end
            v = heap[child]
            distance <= dist[v] && break
            heap[slot] = v
            positions[v] = slot
            slot = child
        end
        heap[slot] = vertex
        positions[vertex] = slot
    end
    return nothing
end

function _geodesic_transpose!(D, vertices=axes(D, 1))
    n = length(vertices)
    @inbounds for lo in 1:32:n
        hi = min(lo + 31, n)
        for j in lo:hi, i in (j + 1):hi
            u, v = vertices[j], vertices[i]
            D[u, v], D[v, u] = D[v, u], D[u, v]
        end
        for row in (hi + 1):32:n
            for j in lo:hi, i in row:min(row + 31, n)
                u, v = vertices[j], vertices[i]
                D[u, v], D[v, u] = D[v, u], D[u, v]
            end
        end
    end
    return D
end
