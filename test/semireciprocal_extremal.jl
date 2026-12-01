using Graphs: SimpleDiGraph, add_edge!

@testset "Three-hop refinement on the 90-vertex extremal graph" begin
    # The period-three construction from Open Math 024, E010. Its natural
    # vertex labels start at zero; translate only when inserting an arc.
    graph = SimpleDiGraph(90)
    arc(u, v) = add_edge!(graph, u + 1, v + 1)
    for u in 0:5
        arc(u, mod(u + 1, 6))
    end
    for (u, v) in ((6, 7), (7, 6), (1, 0), (2, 6))
        arc(u, v)
    end
    prefix = [(5, 0, 6, 7), (3, 4, 7, 9), (8, 6, 11, 3), (5, 0, 12, 11)]
    tail = [(11, 15, 1, 2), (3, 13, 15, 16), (0, 14, 13, 18)]
    for i in 3:36
        j = 3 * (i ÷ 3 - 1) + (0, 2, 1)[mod(i, 3) + 1]
        push!(tail, (tail[j + 1][4], 17 + 2j, tail[i][2], 16 + 2(i - 1)))
    end
    for (step, (b, c, p, q)) in enumerate(vcat(prefix, tail))
        u = 8 + 2(step - 1)
        arc(c, u)
        arc(u, p)
        arc(q, u + 1)
        arc(u + 1, b)
    end
    result = semireciprocal_clustering(graph; hops=3)
    @test result.depth == semireciprocal_depth_bound(90, 3) == 43
    @test sort!(reduce(vcat, result.blocks)) == collect(1:90)
end
