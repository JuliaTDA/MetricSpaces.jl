using Test
using MetricSpaces
using MetricSpaces.Datasets: sphere, swiss_roll
using Random

@testset "geodesic_distance" begin
    @testset "basic shape" begin
        Random.seed!(1)
        X = sphere(50, dim=2)
        D = geodesic_distance(X; k=8)
        n = length(X)
        @test size(D) == (n, n)
        @test all(D[i, i] == 0 for i in 1:n)
        @test isapprox(D, permutedims(D); atol=1e-10)
        @test all(D .>= 0)
    end

    @testset "geodesic >= euclidean (on a curved manifold)" begin
        Random.seed!(2)
        X = swiss_roll(200)
        D_geo = geodesic_distance(X; k=8)
        i, j = 1, 100
        eucl = dist_euclidean(X[i], X[j])
        @test D_geo[i, j] >= eucl - 1e-9   # numerical slop
    end

    @testset "disconnected components return Inf" begin
        Random.seed!(3)
        Xa = sphere(20, dim=2)
        Xb = [p .+ 1000.0 for p in sphere(20, dim=2)]
        X = vcat(Xa, Xb)
        D = geodesic_distance(X; k=3)
        @test any(isinf.(D[1:20, 21:40]))
    end

    @testset "selected origins preserve the full graph and source order" begin
        points = EuclideanSpace([(0.0,), (1.0,), (2.0,), (90.0,), (92.0,)])
        all_paths = geodesic_distance(points; k=1)
        for sources in ([5, 2, 5, 1], Int32[2], 3:5, Int[])
            @test isequal(geodesic_distance(points; k=1, sources), all_paths[sources, :])
        end
        @test_throws BoundsError geodesic_distance(points; sources=[0])
        @test_throws BoundsError geodesic_distance(points; sources=[6])
        @test size(geodesic_distance(points[1:0]; sources=Int[])) == (0, 0)
        metric = (a, b) -> a == b ? 0.0 : Inf
        @test isequal(geodesic_distance(points; k=1, d=metric, sources=[4, 1]),
                      geodesic_distance(points; k=1, d=metric)[[4, 1], :])
    end

    @testset "projected neighbors preserve distance and index ties" begin
        nearest = MetricSpaces.k_neighbors_ids
        for points in (
            EuclideanSpace([(Float64(i % 7), Float64(i ÷ 7 % 5)) for i in 1:193]),
            EuclideanSpace([(Float32(i % 7), Float32(i ÷ 7 % 5)) for i in 1:193]),
            EuclideanSpace([(ldexp(Float64(i % 5), -560), ldexp(Float64(i), -565))
                            for i in 1:193]),
        ), metric in (dist_euclidean, dist_cityblock)
            search = MetricSpaces._geodesic_neighbor_search(points, 8, metric)
            @test search !== nothing
            @test all(eachindex(points)) do i
                MetricSpaces._geodesic_neighbors!(search, points, i, 8, metric) ==
                    nearest(points, points[i], 8, metric)
            end
            generic = geodesic_distance(points; k=7, d=(x, y) -> metric(x, y))
            @test isequal(geodesic_distance(points; k=7, d=metric), generic)
        end
    end

    @testset "tree neighbors preserve ties across splits" begin
        points = EuclideanSpace([(Float32(i % 7), Float32(i ÷ 7 % 9),
                                  ldexp(Float32(i % 3), -100)) for i in 1:257])
        nearest = MetricSpaces.k_neighbors_ids
        for metric in (dist_euclidean, dist_cityblock)
            search = MetricSpaces._geodesic_kd_search(points, 9)
            @test all(eachindex(points)) do i
                MetricSpaces._geodesic_neighbors!(search, points, i, 9, metric) ==
                    nearest(points, points[i], 9, metric)
            end
        end
    end

    @testset "indexed adjacency keeps reciprocal, one-way and zero-weight edges" begin
        points = EuclideanSpace([(0.0,), (0.0,), (1.0,), (4.0,), (9.0,), (30.0,), (31.0,)])
        search = MetricSpaces._geodesic_axis_search(points, 2)
        offsets, adjacency = MetricSpaces._geodesic_indexed_adjacency(points, 2, dist_euclidean,
                                                                    search, Int32)
        @test offsets == [1, 3, 4, 6, 8, 9, 10, 11]
        @test adjacency == [(2, 0.0), (3, 1.0), (1, 0.0), (1, 1.0), (4, 3.0),
                            (3, 3.0), (5, 5.0), (4, 5.0), (7, 1.0), (6, 1.0)]
        @test MetricSpaces._geodesic_components(offsets, adjacency) == [[1, 2, 3, 4, 5], [6, 7]]
        ranks = [3, 2, 5, 7, 4, 1, 6]
        sorted_offsets, sorted_edges = MetricSpaces._geodesic_indexed_adjacency(
            points, 2, dist_euclidean, search, Int32, ranks)
        sources = [4, 2, 6, 4]
        @test isequal(MetricSpaces._geodesic_source_paths(sorted_offsets, sorted_edges, sources, ranks),
                      MetricSpaces._geodesic_source_paths(offsets, adjacency, sources))
    end

    @testset "source rows preserve floating point path order" begin
        offsets = [1, 2, 4, 6, 7]
        adjacency = [(2, 1e16), (1, 1e16), (3, 1.0), (2, 1.0), (4, 1.0), (3, 1.0)]
        D = MetricSpaces._geodesic_paths(offsets, adjacency)
        @test D[1, 4] == 1e16
        @test D[4, 1] == nextfloat(1e16)
    end

    @testset "component transposition handles interleaved vertices" begin
        offsets = [1, 2, 3, 5, 5, 7, 8, 9]
        adjacency = [(3, 1e16), (6, 0.0), (1, 1e16), (5, 1.0),
                     (3, 1.0), (7, 1.0), (2, 0.0), (5, 1.0)]
        components = [[1, 3, 5, 7], [2, 6], [4]]
        paths = MetricSpaces._geodesic_paths
        D = paths(offsets, adjacency, components)
        @test isequal(D, paths(offsets, adjacency))
        @test D[1, 7] == 1e16
        @test D[7, 1] == nextfloat(1e16)
        @test D[2, 6] == D[6, 2] == D[4, 4] == 0.0
        @test D[2, 4] == D[4, 7] == Inf
    end
end
