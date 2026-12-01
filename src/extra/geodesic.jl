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

_geodesic_neighbor_search(X, count, d) = nothing

function _geodesic_neighbor_search(X::EuclideanSpace{D,T}, count, d) where {D,T<:Union{Float32,Float64}}
    n = length(X)
    ((d === Distances.euclidean || d === Distances.cityblock) && 1 <= D <= 8 && n >= 128 &&
     1 <= count <= min(64, n ÷ 8) && _dtm_safe_coordinates(X, X, D)) || return nothing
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

_geodesic_neighbors!(::Nothing, X, i, count, d) = k_neighbors_ids(X, X[i], count, d)

@inline function _geodesic_axis_distance(coordinates, x, i, d)
    1 <= i <= length(coordinates) || return Inf
    delta = x - @inbounds(coordinates[i])
    # Use the coordinate type to match Euclidean's rounding when squaring
    # underflows. For Manhattan, the absolute difference is already a bound.
    return Float64(d === Distances.cityblock ? abs(delta) : sqrt(abs2(delta)))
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
            distance = Float64(d(x, X[candidate]))
            # Match partialsortperm's stable order when distances tie.
            if inserted < count
                inserted += 1
            elseif (distance, candidate) >= (distances[count], ids[count])
                continue
            end
            slot = inserted
            while slot > 1 && (distance, candidate) < (distances[slot - 1], ids[slot - 1])
                ids[slot] = ids[slot - 1]
                distances[slot] = distances[slot - 1]
                slot -= 1
            end
            ids[slot] = candidate
            distances[slot] = distance
        end
    end
    return ids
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

function _geodesic_source_paths(offsets, adjacency, sources)
    n = length(offsets) - 1
    rows = length(sources)
    D = Matrix{Float64}(undef, rows, n)
    heap = Vector{Int}(undef, n)
    positions = zeros(Int, n)
    # A single output row is contiguous and can serve as the work vector.
    dist = rows == 1 ? vec(D) : Vector{Float64}(undef, n)
    for (row, source) in enumerate(sources)
        fill!(dist, Inf)
        _geodesic_dijkstra!(dist, offsets, adjacency, heap, positions, source)
        rows == 1 || copyto!(@view(D[row, :]), dist)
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
