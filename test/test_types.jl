@testset "Types" begin
    @testset "EuclideanSpace" begin
        X = eachcol(rand(3, 5)) |> collect
        M = EuclideanSpace(X)
        @test length(M) == 5
        @test size(M) == (5,)
        for i in 1:5
            @test M[i] == X[i]
        end

        X = [[1], [2], [3, 3]]
        @test_throws ErrorException EuclideanSpace(X)

        @test EuclideanSpace([(1.0, 2.0), (3.0, 4.0)]) isa EuclideanSpace{2,Float64}
        @test EuclideanSpace([Int[], Int[]]) isa EuclideanSpace{0,Int}
        @test_throws Union{ArgumentError,MethodError} EuclideanSpace(NTuple{2,Float64}[])

        mixed = Any[[1, 2], (3.0, 4.0)]
        space = EuclideanSpace(mixed)
        @test space isa EuclideanSpace{2,Any}
        @test Tuple.(space) == [(1, 2), (3.0, 4.0)]
        mixed[1][1] = 99
        @test space[1][1] == 1
    end

    @testset "as_matrix" begin
        using StaticArrays: SVector
        M = rand(10, 10)
        X = EuclideanSpace(M)
        @test M == as_matrix(X)
        original = X[1]
        M[1, 1] = -1
        @test X[1] == original
        @test EuclideanSpace(zeros(Int, 0, 3)) == [Int[], Int[], Int[]]
        @test EuclideanSpace(Number[1 1.5; 2 3]) == [[1, 2], [1.5, 3]]
        @test_throws ArgumentError EuclideanSpace(zeros(3, 0))

        for T in (Float32, Float64), dim in (1, 3)
            coordinates = reshape(T[-0.0, Inf, 1, NaN, 2, 3][1:(2 * dim)], dim, 2)
            points = EuclideanSpace(coordinates)
            matrix = as_matrix(points)
            @test isequal(matrix, coordinates)
            matrix[1, 1] = one(T)
            @test isequal(points[1][1], -zero(T))
        end

        T = Union{Float32,Float64}
        points = [SVector{2,T}(1f0, 2.0), SVector{2,T}(3.0, 4f0)]
        @test isequal(as_matrix(points), reduce(hcat, points))
    end
end
