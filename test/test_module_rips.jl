using Random: MersenneTwister, shuffle!

@testset "Metric-module Rips tower" begin
    singleton = module_rips_tower(reshape([0], 1, 1), [])
    @test isempty(singleton.events)
    @test singleton.presentation_size == singleton.size_bound == 1

    D = [0 2 1; 2 0 1; 1 1 0]
    merges = [[1, 2], [4, 3]]
    result = module_rips_tower(D, merges)
    event = only(result.events)
    @test event.diameter == 1
    @test event.contractions == [1 => 4, 2 => 4]
    @test event.faces == [[3, 4]]
    @test only(module_rips_tower(D, [[2,1],[3,4]]).events).faces == event.faces
    X = EuclideanSpace([[0.0], [3.0]])
    @test only(module_rips_tower(X, dist_euclidean, [[1,2]]).events).diameter == 3
    @test result.positive_face_count == 1
    @test result.vertex_relations == 1
    @test result.presentation_size == 5
    @test result.size_bound == 7
    @test only(module_rips_tower([1,2,3], (a,b) -> D[a,b]//3, merges).events).diameter === 1//3
    @test module_rips_scale(3) ≈ 3sqrt(2)
    @test module_rips_scale(3; convention=:radius) ≈ 3/sqrt(2)
    @test module_rips_scale(typemax(Int); squared=true) == 2big(typemax(Int))^2
    @test module_rips_scale(2//3; convention=:radius, squared=true) == 2//9
    @test_throws ArgumentError module_rips_scale(1; convention=:side)
    @test_throws ArgumentError module_rips_scale(-1)
    @test_throws ArgumentError module_rips_scale(Inf)

    # All nested contractions coincide. The skipped node 6 is never a vertex.
    E = [i == j ? 0 : 1 for i in 1:5, j in 1:5]
    tied = only(module_rips_tower(E, [[1,2], [6,3], [4,5], [7,8]]).events)
    @test tied.contractions == [1=>7, 2=>7, 3=>7, 4=>8, 5=>8]
    @test tied.faces == [[7,8]]

    # Triangle checks involving two child blocks and three distinct child blocks.
    @test_throws ArgumentError module_rips_tower([0 3 1; 3 0 1; 1 1 0], merges)
    @test_throws ArgumentError module_rips_tower([0 3 1; 3 0 1; 1 1 0], [[1,2,3]])
    @test_throws ArgumentError module_rips_tower([0 1 2; 1 0 1; 2 1 0], merges)
    @test_throws ArgumentError module_rips_tower([0 1; 2 0], [[1,2]])
    @test_throws ArgumentError module_rips_tower(zeros(2,2), [[1,2]])
    @test_throws ArgumentError module_rips_tower([0 Inf; Inf 0], [[1,2]])
    @test_throws ArgumentError module_rips_tower([1 2; 2 0], [[1,2]])
    @test_throws ArgumentError module_rips_tower(zeros(0,0), [])
    @test_throws ArgumentError module_rips_tower(zeros(1,2), [])
    for bad in ([], [[1,2]], [[1,1],[4,3]], [[1,4],[2,3]], [[1],[4,2,3]], [[1,2],[1,3]])
        @test_throws ArgumentError module_rips_tower(D, bad)
    end
    @test module_rips_tower(Int8[0 120 90; 120 0 90; 90 90 0], merges).positive_face_count == 1
    @test_throws ArgumentError module_rips_tower(Int8[0 120 50; 120 0 50; 50 50 0], merges)

    # Independently reconstruct every closed quotient from its set partition.
    rng = MersenneTwister(28002)
    for n in 2:10, trial in 1:5
        groups = Vector{Int}[]
        leaves = [[i] for i in 1:n]
        active = collect(1:n)
        distances = zeros(Int, n, n)
        while length(active) > 1
            shuffle!(rng, active)
            group = [pop!(active) for _ in 1:rand(rng, 2:min(4,length(active)))]
            for j in 2:length(group), i in 1:j-1
                d = rand(rng, 5:10)
                for x in leaves[group[i]], y in leaves[group[j]]
                    distances[x,y] = distances[y,x] = d
                end
            end
            push!(groups, group)
            push!(leaves, vcat(leaves[group]...))
            push!(active, length(leaves))
        end
        tower = module_rips_tower(distances, groups)
        @test issorted([e.diameter for e in tower.events])
        @test tower.presentation_size <= tower.size_bound
        @test tower.positive_face_count == sum(length(e.faces) for e in tower.events)
        faces = Set{Tuple}(Tuple([i]) for i in 1:n)
        events = Dict(e.diameter => e for e in tower.events)
        for t in sort!(unique(vec(distances)))
            if haskey(events, t)
                e = events[t]
                moved = Dict(e.contractions)
                faces = Set{Tuple}(Tuple(sort!(unique([get(moved, x, x) for x in face]))) for face in faces)
                for face in e.faces
                    normalized = Tuple(sort(face))
                    @test !(normalized in faces)
                    for k in eachindex(normalized)
                        @test Tuple(x for x in normalized if x != normalized[k]) in faces
                    end
                    push!(faces, normalized)
                end
            end
            point_block = collect(1:n)
            for v in n+1:length(leaves)-1
                block = leaves[v]
                outside = setdiff(1:n, block)
                if minimum(distances[block,outside]) <= t
                    point_block[block] .= v
                end
            end
            blocks = sort!(unique(point_block))
            predicted = Set{Tuple}()
            for mask in 1:((1 << length(blocks))-1)
                face = [blocks[i] for i in eachindex(blocks) if isodd(mask >> (i-1))]
                if all(distances[first(leaves[a]),first(leaves[b])] <= t for a in face for b in face)
                    push!(predicted, Tuple(face))
                end
            end
            @test predicted == faces
            for x in 1:n, y in 1:n
                close_in_quotient = point_block[x] == point_block[y] ||
                    Tuple(sort([point_block[x],point_block[y]])) in faces
                @test !(distances[x,y] <= t) || close_in_quotient
                @test !close_in_quotient || distances[x,y] <= 2t
            end
        end
    end
end

function directly_count_rips_faces(D, diameter)
    n = size(D, 1)
    return count(1:((1 << n) - 1)) do mask
        sites = [i for i in 1:n if isodd(mask >> (i - 1))]
        return all(D[i, j] <= diameter for i in sites for j in sites)
    end
end

@testset "Exact metric-module Rips face count" begin
    # All labeled simple graphs on up to five vertices, encoded as 1/2 metrics.
    for n in 2:5
        pairs = [(i, j) for j in 2:n for i in 1:(j - 1)]
        for mask in 0:((1 << length(pairs)) - 1)
            D = zeros(Int, n, n)
            for (k, (i, j)) in enumerate(pairs)
                D[i, j] = D[j, i] = isodd(mask >> (k - 1)) ? 1 : 2
            end
            count_faces = module_rips_face_count(D, [collect(1:n)], 1)
            @test count_faces == directly_count_rips_faces(D, 1)
        end
    end

    # Every graph on four root blocks with unequal child weights generated by
    # adding or omitting the sole edge of each two-site block.
    groups = [[1, 2], [3, 4], [5, 6], [7, 8], [9, 10, 11, 12]]
    pairs = [(i, j) for j in 2:4 for i in 1:(j - 1)]
    for cross_mask in 0:63, inner_mask in 0:15
        D = zeros(Int, 8, 8)
        for i in 1:4
            D[2i-1, 2i] = D[2i, 2i-1] = isodd(inner_mask >> (i - 1)) ? 1 : 2
        end
        for (k, (i, j)) in enumerate(pairs)
            grade = isodd(cross_mask >> (k - 1)) ? 1 : 2
            D[groups[i], groups[j]] .= grade
            D[groups[j], groups[i]] .= grade
        end
        @test module_rips_face_count(D, groups, 1) == directly_count_rips_faces(D, 1)
    end

    D = [0 2 1; 2 0 1; 1 1 0]
    merges = [[1, 2], [3, 4]]
    for diameter in (0, 1 // 2, 1, 3 // 2, 2)
        @test module_rips_face_count(D, merges, diameter) == directly_count_rips_faces(D, diameter)
        @test module_rips_face_count(1:3, (i, j) -> D[i, j] // 3, merges, diameter // 3) ==
              directly_count_rips_faces(D, diameter)
    end
    n = 70
    E = [i == j ? 0 : 1 for i in 1:n, j in 1:n]
    @test module_rips_face_count(E, [collect(1:n)], 1) isa BigInt
    @test module_rips_face_count(E, [collect(1:n)], 1) == (big(1) << n) - 1
    @test module_rips_face_count(E, [collect(1:n)], 0) == n
    E[1, 2] = E[2, 1] = 2
    @test module_rips_face_count(E, [collect(1:n)], 1) == (big(1) << n) - (big(1) << (n - 2)) - 1
    @test module_rips_face_count(reshape([0], 1, 1), [], 0) == 1

    for diameter in (-1, Inf, NaN)
        @test_throws ArgumentError module_rips_face_count(D, merges, diameter)
    end
    @test_throws ArgumentError module_rips_face_count(zeros(0, 0), [], 1)
    @test_throws ArgumentError module_rips_face_count(zeros(1, 2), [], 1)
    @test_throws ArgumentError module_rips_face_count(D, [[1, 1], [3, 4]], 1)
    @test_throws ArgumentError module_rips_face_count(D, [[1, 2]], 1)
    @test_throws ArgumentError module_rips_face_count([0 1 2; 1 0 1; 2 1 0], merges, 1)
    @test_throws ArgumentError module_rips_face_count([0 3 1; 3 0 1; 1 1 0], merges, 1)
    @test_throws ArgumentError module_rips_face_count([0 3 1; 3 0 1; 1 1 0], [[1, 2, 3]], 1)
end
