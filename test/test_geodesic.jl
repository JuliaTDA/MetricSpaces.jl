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

    @testset "projected neighbors preserve distance and index ties" begin
        nearest = MetricSpaces.k_neighbors_ids
        for points in (
            EuclideanSpace([(Float64(i % 7), Float64(i ÷ 7 % 5)) for i in 1:193]),
            EuclideanSpace([(Float32(i % 7), Float32(i ÷ 7 % 5)) for i in 1:193]),
            EuclideanSpace([(ldexp(Float64(i % 5), -560), ldexp(Float64(i), -565))
                            for i in 1:193]),
        )
            search = MetricSpaces._geodesic_neighbor_search(points, 8, dist_euclidean)
            @test search !== nothing
            @test all(eachindex(points)) do i
                MetricSpaces._geodesic_neighbors!(search, points, i, 8, dist_euclidean) ==
                    nearest(points, points[i], 8, dist_euclidean)
            end
            generic = geodesic_distance(points; k=7, d=(x, y) -> dist_euclidean(x, y))
            @test isequal(geodesic_distance(points; k=7), generic)
        end
    end

    @testset "source rows preserve floating point path order" begin
        offsets = [1, 2, 4, 6, 7]
        adjacency = [(2, 1e16), (1, 1e16), (3, 1.0), (2, 1.0), (4, 1.0), (3, 1.0)]
        D = MetricSpaces._geodesic_paths(offsets, adjacency)
        @test D[1, 4] == 1e16
        @test D[4, 1] == nextfloat(1e16)
    end
end
