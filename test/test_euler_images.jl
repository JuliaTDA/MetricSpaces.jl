using Random
import MLJModelInterface as MMI

@testset "Cubical ECC reference counts" begin
    @test cubical_ecc([0. 1.;1. 0.]).values==[2,1]
    ring=trues(3,3);ring[2,2]=false
    @test cubical_ecc(zeros(3,3);mask=ring).values==[0]
    @test cubical_ecc(zeros(3,3)).values==[1]
    @test cubical_ecc(zeros(3,3);mask=falses(3,3)).values==[0]
    rng=Random.Xoshiro(103)
    for _ in 1:10
        A=rand(rng,0:3,4,5)
        E=cubical_ecc(A;thresholds=0:3)
        for (k,t) in enumerate(0:3)
            M=A .<= t
            V=count(M)
            edges=sum(M[i,j] && M[i+1,j] for i in 1:3,j in 1:5)+sum(M[i,j] && M[i,j+1] for i in 1:4,j in 1:4)
            faces=sum(all(M[i:i+1,j:j+1]) for i in 1:3,j in 1:4)
            @test E.values[k]==V-edges+faces
        end
    end
    @test_throws ArgumentError cubical_ecc([NaN])
    @test_throws ArgumentError cubical_ecc([0,1];thresholds=[1,0])
end

@testset "Weighted simplicial ECT against pyECT" begin
    # pyECT 1.0.1, commit 9ac0bdff3ed9f6a34e8415bd4040b036ecc4d5df.
    # WECT(directions', 5) samples [-2, -1, 0, 1, 2] since the max vertex norm is 2.
    points = [-2. 0. 0. 1.; 0. 0. 2. 0.]
    directions = [1. 0. -1.; 0. 1. 0.]
    thresholds = -2:2
    cells = [(1,), (2,), (3,), (4,), (1,2), (1,3), (2,3), (1,2,3)]
    unit = [1 0 0; 1 0 1; 1 2 2; 2 2 2; 2 2 2]
    unweighted = ect(points, [(1,2,3)]; directions, thresholds)
    weighted = ect(points, [(1,2,3)]; directions, thresholds, weights=Dict(cells .=> 1))
    @test unweighted.values == weighted.values == unit
    @test eltype(unweighted.values) == Int
    @test sect(unweighted).values == sect(weighted).values

    weights = Dict(cells .=> [0.5, 1.25, -0.375, 0.75, 0.125, 1, -0.5, 0.25])
    # Exercise canonicalization and a default-one weight on an implicit edge.
    weights[(2,1)] = pop!(weights, (1,2))
    delete!(weights, (1,3))
    E = ect(points, [(1,2,3)]; directions, thresholds, weights)
    expected = [0.5 0 0; 0.5 0 0.75; 1 2.375 2.125; 1.75 2.375 2.125; 1.75 1.75 1.75]
    @test E.values == expected
    @test eltype(E.values) == Float64
    @test euler_table(E).value == vec(expected)
    @test sect(E).values[:,1] == [0, -0.4375, -0.875, -0.8125, 0]
    @test sect(points, [(1,2,3)]; directions, thresholds, weights).values == sect(E).values

    fine = ect(points, [(1,2,3)]; directions, thresholds, weights=Dict((1,) => 1 + 2.0^-40))
    @test fine.values[1,1] == 1 + 2.0^-40
    wide_weight = big"1" + big"2"^-80
    wide = ect(points, [(1,2,3)]; directions, thresholds, weights=Dict((1,) => wide_weight))
    @test wide.values[1,1] == wide_weight
    @test eltype(sect(wide).values) == BigFloat
    cancellation = ect(zeros(1,3), Tuple[]; directions=ones(1,1), thresholds=-1:1,
        weights=Dict((1,) => 1e16, (2,) => 1.0, (3,) => -1e16))
    @test cancellation.values[:,1] == [0, 1, 1]
    @test sect(cancellation).values[:,1] == [0, -0.5, 0]
    @test_throws ArgumentError ect(points, [(1,2,3)]; weights=Dict((1,4) => 1))
    @test_throws ArgumentError ect(points, [(1,2,3)]; weights=Dict((1,2) => 1, (2,1) => 1))
    @test_throws ArgumentError ect(points, [(1,2,3)]; weights=Dict((3,) => Inf))
    @test_throws ArgumentError ect(points, [(1,2,3)]; weights=Dict((3,) => 1im))
end

@testset "Byte image grades from a prefix and a masked tail" begin
    image = repeat(reshape(collect(UInt8(0):UInt8(255)), 256, 1), 1, 256)
    full = cubical_ecc(image; device=:cpu)
    @test full.thresholds == collect(0.0:255.0)
    @test full.values == ones(Int, 256)

    image[256, :] .= 0
    image[end] = 255
    mask = trues(size(image))
    mask[255, :] .= false
    sparse = cubical_ecc(image; mask, device=:cpu)
    @test sparse.thresholds == [collect(0.0:253.0); 255.0]
    explicit = cubical_ecc(image; mask, thresholds=sparse.thresholds, device=:cpu)
    @test sparse.values == explicit.values

    empty = cubical_ecc(image; mask=falses(size(image)), device=:cpu)
    @test empty.thresholds == [0.0]
    @test empty.values == [0]
end

@testset "Directional ECT and exact SECT" begin
    E=ect(reshape([0.,2.],1,2),Tuple[];directions=ones(1,1),thresholds=[-1.,0.,.7,2.,3.])
    @test E.values[:,1]==[0,1,1,2,2]
    @test sect(E).values[:,1]≈[0.,-1.,-1.,-1.,0.]
    @test length(euler_table(E).value)==5
    @test all(abs.(sum(abs2,sample_directions(3;n=10);dims=1).-1).<1e-12)
    @test sample_directions(4;rng=Random.Xoshiro(4))==sample_directions(4;rng=Random.Xoshiro(4))
    shape=trues(3,3);shape[2,2]=false
    R=ect(shape;directions=[1. 0.;0. 1.],thresholds=[-1.,0.,1.,2.,3.])
    @test R.values[end,:]==[0,0]
    @test all(abs.(sect(R).values[[1,end],:]).<1e-12)
    @test_throws ArgumentError ect(shape;directions=zeros(2,1))
    @test_throws ArgumentError ect(shape;spacing=[0.,1.])
end

@testset "Exact anisotropic EDT and image filtrations" begin
    rng=Random.Xoshiro(8)
    M=rand(rng,Bool,5,4);M[1,1]=true;M[end,end]=false
    spacing=[2.,.7]
    for target in (true,false)
        D=euclidean_distance_transform(M;target=target,spacing=spacing)
        sites=findall(==(target),M)
        reference=[minimum(sqrt(sum((spacing[k]*(i[k]-j[k]))^2 for k in 1:2)) for j in sites) for i in CartesianIndices(M)]
        @test D≈reference
    end
    @test all(isinf,dilation_filtration(falses(3,3)))
    @test all(iszero,dilation_filtration(trues(3,3)))
    S=signed_distance_filtration(trues(3,3))
    @test S==[-1. -1. -1.;-1. -2. -1.;-1. -1. -1.]
    @test (signed_distance_filtration(M) .<= 0) == M
    @test erosion_filtration(M)[.!M]==fill(Inf,count(!,M))
    @test height_filtration(trues(2,2);direction=[1.,0.])==[0. 0.;1. 1.]
    @test radial_filtration(trues(3,3))[2,2]==0
    @test ImageFiltration(:dilation)(M)==dilation_filtration(M)
    @test_throws ArgumentError ImageFiltration(:unknown)
    @test_throws ArgumentError euclidean_distance_transform(M;spacing=[-1.,1.])
    if VERSION>=v"1.9" # package extensions are available from Julia 1.9
        model=image_filtration_model(:signed_distance)
        fit,cache,report=MMI.fit(model,0,[M])
        @test only(MMI.transform(model,fit,[M]))==signed_distance_filtration(M)
    end
end
