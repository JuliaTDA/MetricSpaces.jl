using Graphs: SimpleGraph, SimpleDiGraph, Edge, edges, vertices, neighbors, add_edge!, cycle_graph
using Random: MersenneTwister, shuffle

# Quotient of a barycentric cross-polytope boundary by its antipodal action.
# A flag of nested signed faces contributes one simplex of the projective cycle.
function projective_cup_fixture(d)
    axes = d+1
    offset = 3^axes ÷ 2
    graph = SimpleGraph(offset)
    odd = Set{Tuple{Int,Int}}()
    chain = Vector{Vector{Int}}()
    # Signed ternary sums uniquely label the nonempty signed faces in ±1:±offset.
    function flag!(faces, mask)
        if length(faces) == axes
            first(faces) < 0 && return # one from each antipodal pair of flags
            simplex = abs.(faces)
            push!(chain, simplex)
            for j in 2:axes, i in 1:j-1
                a, b = minmax(simplex[i], simplex[j])
                add_edge!(graph, a, b)
                signbit(faces[i]) != signbit(faces[j]) && push!(odd,(a,b))
            end
            return
        end
        lastface = isempty(faces) ? 0 : last(faces)
        for i in 0:axes-1
            bit = 1 << i
            iszero(mask & bit) || continue
            for sign in (-1,1)
                push!(faces, lastface + sign*3^i)
                flag!(faces, mask | bit)
                pop!(faces)
            end
        end
    end
    flag!(Int[],0)
    return graph, odd, chain
end

# Independent minimum over simple odd circuits: any odd closed walk splits
# into simple cycles and at least one has odd parity.
function exhaustive_parity_systole(g, odd)
    best = nv(g)+1
    function visit(path, parity)
        for v in neighbors(g, last(path))
            newparity = xor(parity, minmax(last(path),v) in odd)
            if v == first(path) && length(path) >= 3 && newparity
                best = min(best, length(path))
            elseif v > first(path) && v ∉ path
                push!(path, v)
                visit(path,newparity)
                pop!(path)
            end
        end
    end
    for u in vertices(g)
        visit([u],false)
    end
    return best <= nv(g) ? best : nothing
end

@testset "Graph Rips cup certificates" begin
    for n in 3:10
        graph = cycle_graph(n)
        z = [Tuple(e) for e in edges(graph)]
        for m in 1:4
            cert = rips_cup_size_bound(graph, [Edge(n,1)], z; power=m)
            @test cert.parity_systole == n
            @test cert.extends == (n > 3m)
            @test cert.cup_evaluation === (n > 3 ? true : nothing)
            @test cert.minimum_faces === nothing || cert.minimum_faces isa BigInt
            @test cert.minimum_faces == (n > 3m ? 3 : nothing)
            @test (cert.source_radius,cert.target_radius) == (1//2,m//2)
        end
    end
    for d in [2,3]
        g, odd, z = projective_cup_fixture(d)
        cert = rips_cup_size_bound(g, odd, z)
        @test cert.parity_systole == 4
        @test cert.cycle_terms == 2^d * factorial(d+1)
        @test cert.dimension == d
        @test cert.cup_evaluation && cert.extends
        @test cert.minimum_faces == 2^(d+1)-1
        @test isnothing(rips_cup_size_bound(g,odd,z; power=2).minimum_faces)
        @test rips_cup_size_bound(g,odd,vcat(z,z)).cup_evaluation == false
        gauge = Set(Tuple(e) for e in edges(g) if xor(Tuple(e) in odd, isodd(sum(Tuple(e)))))
        rng = MersenneTwister(d)
        @test rips_cup_size_bound(g,gauge,[shuffle(rng,s) for s in z]) == cert
    end
    g = cycle_graph(5)
    z = [Tuple(e) for e in edges(g)]
    add_edge!(g,1,3)
    es = [Tuple(e) for e in edges(g)]
    for mask in 0:2^length(es)-1
        odd = Set(es[i] for i in eachindex(es) if isodd(mask >> (i-1)))
        @test rips_cup_size_bound(g,odd,z).parity_systole === exhaustive_parity_systole(g,odd)
    end
    g = SimpleGraph(8)
    for (a,b) in [(1,2),(2,3),(3,4),(1,4),(5,6),(6,7),(5,7)]
        add_edge!(g,a,b)
    end
    z = [[1,2],[2,3],[3,4],[4,1]]
    @test rips_cup_size_bound(g,[1=>4,4=>1],z).minimum_faces == 3
    @test isnothing(rips_cup_size_bound(g,[(1,4),(1,2)],z; power=big(10)^40).parity_systole)
    @test isnothing(rips_cup_size_bound(g,[(1,4),(5,7)],z).cup_evaluation)
    @test rips_cup_size_bound(g,[],z).extends
    @test rips_cup_size_bound(g,[],z;power=typemax(Int)).target_radius == typemax(Int)//2
    @test_throws ArgumentError rips_cup_size_bound(g,[(1,8)],z)
    @test_throws ArgumentError rips_cup_size_bound(g,[(1,2,3)],z)
    @test_throws ArgumentError rips_cup_size_bound(g,[],[])
    @test_throws ArgumentError rips_cup_size_bound(g,[],[[1]])
    @test_throws ArgumentError rips_cup_size_bound(g,[],[[1,2],[3,4]])
    @test_throws ArgumentError rips_cup_size_bound(g,[],[[1,2],[1,2,3]])
    @test_throws ArgumentError rips_cup_size_bound(g,[],[[1,1]])
    @test_throws ArgumentError rips_cup_size_bound(g,[],[[1,8]])
    @test_throws ArgumentError rips_cup_size_bound(g,[],[[1,9]])
    @test_throws ArgumentError rips_cup_size_bound(g,[],z;power=0)
    @test_throws ArgumentError rips_cup_size_bound(SimpleDiGraph(8),[],z)
    add_edge!(g,1,1)
    @test_throws ArgumentError rips_cup_size_bound(g,[],z)
end
