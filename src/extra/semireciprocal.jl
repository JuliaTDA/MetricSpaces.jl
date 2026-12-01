function _bounded_reach!(queue, distance, adjacency, source, hops)
    empty!(queue)
    fill!(distance, -1)
    push!(queue, source)
    distance[source] = 0
    head = 1
    while head <= length(queue)
        u = queue[head]
        head += 1
        # A BFS processes distances in order.
        distance[u] == hops && break
        for v in adjacency[u]
            distance[v] == -1 || continue
            distance[v] = distance[u] + 1
            push!(queue, v)
        end
    end
    return queue
end

function _semireciprocal_components(g, block, hops)
    n = length(block)
    n == 1 && return [block]
    index = Dict(vertex => i for (i, vertex) in enumerate(block))
    forward = [Int[] for _ in block]
    backward = [Int[] for _ in block]
    for (i, vertex) in enumerate(block), neighbor in Graphs.outneighbors(g, vertex)
        j = get(index, neighbor, 0)
        (j == 0 || j == i) && continue
        push!(forward[i], j)
        push!(backward[j], i)
    end

    components = Vector{Int}[]
    assigned = falses(n)
    outgoing = Int[]
    incoming = Int[]
    forward_distance = zeros(Int, n)
    backward_distance = zeros(Int, n)
    for source in 1:n
        assigned[source] && continue
        component = [source]
        assigned[source] = true
        head = 1
        while head <= length(component)
            u = component[head]
            head += 1
            _bounded_reach!(outgoing, forward_distance, forward, u, hops)
            _bounded_reach!(incoming, backward_distance, backward, u, hops)
            for v in outgoing
                (assigned[v] || backward_distance[v] == -1) && continue
                assigned[v] = true
                push!(component, v)
            end
        end
        push!(components, block[sort!(component)])
    end
    return components
end

"""
    semireciprocal_clustering(g::Graphs.AbstractGraph; hops=2)

Refine a directed graph into stable semi-reciprocal clusters. Start with a single
block of all vertices. In each round, link two vertices in a block if each can
reach the other in at most `hops` edges using only vertices of that block. Replace
each block simultaneously by the connected components of its links.

Return `(blocks, depth)` as a named tuple. Each block contains ascending vertex
labels, and blocks are ordered by their first label. `depth` counts strict
parallel refinement rounds. An empty graph has no blocks and depth zero.
`hops` must be a positive integer. Self-loops have no effect.
"""
function semireciprocal_clustering(g::Graphs.AbstractGraph; hops::Integer=2)
    Graphs.is_directed(g) || throw(ArgumentError("expected a directed graph"))
    hops > 0 || throw(ArgumentError("hops must be positive"))
    stable = Vector{Int}[]
    vertices = sort!(Int[v for v in Graphs.vertices(g)])
    isempty(vertices) && return (blocks=stable, depth=0)
    active = [vertices]
    depth = 0
    while !isempty(active)
        next = Vector{Int}[]
        for block in active
            pieces = _semireciprocal_components(g, block, hops)
            if length(pieces) == 1
                push!(stable, block)
            else
                append!(next, pieces)
            end
        end
        # A stable block never changes again, since all its paths lie inside it.
        depth += !isempty(next)
        active = next
    end
    return (blocks=sort!(stable; by=first), depth=depth)
end

"""
    semireciprocal_depth_bound(n::Integer, hops::Integer)

Bound the number of strict parallel rounds of [`semireciprocal_clustering`](@ref)
on directed graphs with `n` vertices. For one, two, or three hops the bound is
the exact maximum. For larger hop budgets this returns the general bound
`n - 1` for nonempty graphs. Empty and singleton graphs have depth zero.
"""
function semireciprocal_depth_bound(n::Integer, hops::Integer)
    n >= 0 || throw(ArgumentError("vertex count must be nonnegative"))
    hops > 0 || throw(ArgumentError("hops must be positive"))
    n <= 1 && return zero(n)
    hops == 1 && return one(n)
    if hops == 2
        n <= 3 && return one(n)
        n == 4 && return oftype(n, 2)
        return (n - 1) ÷ 2
    end
    if hops == 3
        n <= 5 && return one(n)
        n <= 7 && return oftype(n, 2)
        return (n - 4) ÷ 2
    end
    return n - 1
end
