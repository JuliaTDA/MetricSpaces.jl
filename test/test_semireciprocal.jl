import Graphs

@testset "Semi-reciprocal refinement" begin
    @test semireciprocal_clustering(Graphs.SimpleDiGraph(0)) == (blocks=Vector{Int}[], depth=0)
    @test semireciprocal_clustering(Graphs.SimpleDiGraph(1)) == (blocks=[[1]], depth=0)
    @test semireciprocal_clustering(Graphs.SimpleDiGraph(3)) == (blocks=[[1], [2], [3]], depth=1)
    @test_throws ArgumentError semireciprocal_clustering(Graphs.SimpleGraph(3))
    @test_throws ArgumentError semireciprocal_clustering(Graphs.SimpleDiGraph(3); hops=0)
    @test_throws ArgumentError semireciprocal_depth_bound(-2, 2)
    @test_throws ArgumentError semireciprocal_depth_bound(2, -1)
    @test semireciprocal_depth_bound.(0:10, 2) == [0, 0, 1, 1, 2, 2, 2, 3, 3, 4, 4]
    @test semireciprocal_depth_bound.(0:10, 3) == [0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3]
    @test semireciprocal_depth_bound(5, 1) == 1
    @test semireciprocal_depth_bound(5, 4) == 4

    for hops in (2, 3)
        n = 2hops
        cycle = Graphs.SimpleDiGraph{Int32}(n)
        for u in 1:n
            Graphs.add_edge!(cycle, u, mod1(u + 1, n))
        end
        expected = (blocks=[[u] for u in 1:n], depth=2)
        @test semireciprocal_clustering(cycle; hops) == expected
        for u in 1:n
            Graphs.add_edge!(cycle, u, u)
        end
        @test semireciprocal_clustering(cycle; hops) == expected
        @test semireciprocal_clustering(cycle; hops=n-1) == (blocks=[collect(1:n)], depth=0)
    end
    pair_components = Graphs.SimpleDiGraph(4)
    for (u, v) in ((4, 2), (2, 4), (3, 1), (1, 3), (1, 2))
        Graphs.add_edge!(pair_components, u, v)
    end
    @test semireciprocal_clustering(pair_components) == (blocks=[[1, 3], [2, 4]], depth=1)

    # Independent oracle: recompute all shortest paths by Floyd–Warshall in
    # each block, then merge component labels for each mutually reachable pair.
    function oracle(arcs, n, hops)
        blocks = [collect(1:n)]
        depth = 0
        while true
            next = Vector{Int}[]
            for block in blocks
                b = length(block)
                dist = [u == v ? 0 : (arcs[u, v] ? 1 : n + 1) for u in block, v in block]
                for k in 1:b, j in 1:b, i in 1:b
                    dist[i, j] = min(dist[i, j], dist[i, k] + dist[k, j])
                end
                labels = collect(1:b)
                for i in 1:b, j in i+1:b
                    max(dist[i, j], dist[j, i]) <= hops || continue
                    replace!(labels, labels[j] => labels[i])
                end
                for label in unique(labels)
                    push!(next, block[labels .== label])
                end
            end
            length(next) == length(blocks) && return (blocks=sort!(next; by=first), depth=depth)
            blocks = next
            depth += 1
        end
    end

    n = 4
    edges = [(u, v) for u in 1:n for v in 1:n if u != v]
    for mask in 0:(1 << length(edges))-1
        g = Graphs.SimpleDiGraph(n)
        arcs = falses(n, n)
        for (k, (u, v)) in enumerate(edges)
            if isodd(mask >> (k - 1))
                Graphs.add_edge!(g, u, v)
                arcs[u, v] = true
            end
        end
        for hops in 1:4
            result = semireciprocal_clustering(g; hops)
            @test result == oracle(arcs, n, hops)
            @test result.depth <= semireciprocal_depth_bound(n, hops)
        end
    end
end

include("semireciprocal_extremal.jl")
