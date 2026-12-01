import Graphs

function _cup_vertex(v, n)
    v isa Integer && !(v isa Bool) && 1 <= v <= n ||
        throw(ArgumentError("a simplex or odd edge contains an invalid vertex $v"))
    return Int(v)
end

function _cup_odd_edges(graph, odd_edges)
    n = Graphs.nv(graph)
    odd = Set{Tuple{Int,Int}}()
    for edge in odd_edges
        if edge isa Graphs.AbstractEdge
            u, v = Graphs.src(edge), Graphs.dst(edge)
        else
            endpoints = collect(edge)
            length(endpoints) == 2 || throw(ArgumentError("an odd edge must have two endpoints"))
            u, v = endpoints
        end
        a, b = minmax(_cup_vertex(u, n), _cup_vertex(v, n))
        a != b && Graphs.has_edge(graph, a, b) || throw(ArgumentError("($a, $b) is not an edge"))
        push!(odd, (a, b))
    end
    return odd
end

function _cup_toggle!(terms, term)
    if term in terms
        delete!(terms, term)
    else
        push!(terms, term)
    end
end

function _cup_cycle(graph, odd, chain)
    n = Graphs.nv(graph)
    dimension = 0
    simplices = Set{Tuple{Vararg{Int}}}()
    for term in chain
        vertices = sort!([_cup_vertex(v, n) for v in term])
        d = length(vertices) - 1
        d >= 1 || throw(ArgumentError("cycle simplices must have positive dimension"))
        dimension in (0, d) || throw(ArgumentError("cycle simplices must have the same dimension"))
        dimension = d
        for j in eachindex(vertices), i in 1:j-1
            a, b = vertices[i], vertices[j]
            a != b && Graphs.has_edge(graph, a, b) ||
                throw(ArgumentError("cycle simplex $vertices is not a clique with distinct vertices"))
        end
        _cup_toggle!(simplices, Tuple(vertices))
    end
    dimension > 0 || throw(ArgumentError("supply at least one simplex to specify the cycle dimension"))
    boundary = Set{Tuple{Vararg{Int}}}()
    evaluation = false
    for simplex in simplices
        # Alexander–Whitney cup power in the common increasing vertex order.
        evaluation ⊻= all((simplex[i], simplex[i+1]) in odd for i in 1:dimension)
        for j in eachindex(simplex)
            _cup_toggle!(boundary, Tuple(simplex[i] for i in eachindex(simplex) if i != j))
        end
    end
    isempty(boundary) || throw(ArgumentError("the supplied chain has a nonzero boundary over F₂"))
    return dimension, length(simplices), evaluation
end

function _cup_parity_systole(graph, odd)
    isempty(odd) && return nothing
    n = Int(Graphs.nv(graph))
    # Nodes 1:n and n+1:2n represent the two sheets of the parity cover.
    adjacent = [Int[] for _ in 1:2n]
    for edge in Graphs.edges(graph)
        u, v = Int(Graphs.src(edge)), Int(Graphs.dst(edge))
        flip = minmax(u,v) in odd
        for shift in (0,n)
            a = u + shift
            b = v + (flip ? n-shift : shift)
            push!(adjacent[a], b)
            push!(adjacent[b], a)
        end
    end
    # Every odd closed walk passes an endpoint of an odd edge. One chosen
    # endpoint per such edge suffices since a shortest walk can start there.
    roots = BitSet(first(e) for e in odd)
    visit = zeros(Int, 2n)
    distance = zeros(Int, 2n)
    queue = Vector{Int}(undef, 2n)
    best = typemax(Int)
    for root in roots
        queue[1] = root
        visit[root] = root
        distance[root] = 0
        head, tail = 1, 1
        while head <= tail
            u = queue[head]
            head += 1
            step = distance[u] + 1
            step >= best && break
            for v in adjacent[u]
                if v == root + n
                    best = step
                    break
                end
                visit[v] == root && continue
                visit[v] = root
                distance[v] = step
                tail += 1
                queue[tail] = v
            end
        end
        best == 3 && break  # a simple undirected graph has no shorter odd circuit
    end
    return best == typemax(Int) ? nothing : best
end

"""
    rips_cup_size_bound(graph, odd_edges, cycle; power=1)

Check a mod-two cup-power certificate for the inclusion of the clique complex of a
simple undirected Graphs.jl graph into the clique complex of its `power`th graph
power. Edges have length one. The closed Rips diameter grades are `1` and `power`,
so the corresponding ball radii are `1//2` and `power//2`. For disconnected graphs
these stages also come from the metric truncated at `power + 1` across all pairs.

`odd_edges` lists the edges labelled one, as endpoint pairs or Graphs.jl edges.
All other edges have label zero. `cycle` is a nonempty iterable of positive-dimensional
simplices, each an iterable of distinct vertex indices in `1:nv(graph)`. Terms may
be unordered and repeated terms cancel over F₂. A malformed simplex, mixed dimensions,
or a chain with nonzero mod-two boundary raises `ArgumentError`.

`parity_systole` is the length of a shortest closed walk with odd label sum, or
`nothing` if none exists. `extends` checks whether the edge labels extend to a
1-cocycle at the requested power (equivalently, the systole exceeds `3*power`,
or is infinite). `cup_evaluation` is the Boolean evaluation on the supplied
cycle at the source, or `nothing` if the labels already fail on a source triangle.
If the class extends and the evaluation is one in degree `d`, `minimum_faces`
is the exact integer `2^(d+1)-1`, a lower bound on the number of nonempty faces
in any simplicial complex factoring this inclusion up to homotopy. Otherwise
`minimum_faces` is `nothing` and this certificate yields no lower bound.

The double-cover breadth-first searches take at most `O(V*(V+E))` time and
`O(V+E)` graph storage. The verifier operates on the supplied chain without
enumerating higher-dimensional cliques or constructing the powered graph.

# Example
```julia
using MetricSpaces, Graphs
g = cycle_graph(7)
z = [(src(e), dst(e)) for e in edges(g)]
cert = rips_cup_size_bound(g, [(1, 7)], z; power=2)
(cert.parity_systole, cert.minimum_faces)  # (7, 3)
```
"""
function rips_cup_size_bound(graph::Graphs.AbstractGraph, odd_edges, cycle; power::Integer=1)
    power >= 1 && !(power isa Bool) || throw(ArgumentError("power must be a positive integer"))
    Graphs.is_directed(graph) && throw(ArgumentError("an undirected graph is required"))
    any(e -> Graphs.src(e) == Graphs.dst(e), Graphs.edges(graph)) &&
        throw(ArgumentError("self-loops are not allowed"))
    odd = _cup_odd_edges(graph, odd_edges)
    dimension, terms, value = _cup_cycle(graph, odd, cycle)
    systole = _cup_parity_systole(graph, odd)
    extends = isnothing(systole) || power <= (systole-1) ÷ 3
    source_cocycle = isnothing(systole) || systole > 3
    minimum_faces = extends && value ? (big(1) << (dimension+1))-1 : nothing
    return (; dimension, cycle_terms=terms, parity_systole=systole, extends,
            cup_evaluation=source_cocycle ? value : nothing, minimum_faces,
            source_radius=1//2, target_radius=power//2)
end
