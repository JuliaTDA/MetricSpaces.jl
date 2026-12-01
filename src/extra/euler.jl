"""A sampled Euler characteristic curve (`thresholds`, integer `values`)."""
struct EulerCurve
    thresholds::Vector{Float64}
    values::Vector{Int}
end

"""Sampled directional Euler curves, with exact jump events for integration."""
struct EulerTransform{T<:Real}
    thresholds::Vector{Float64}
    directions::Matrix{Float64}
    values::Matrix{T}
    events::Vector{Tuple{Vector{Float64},Vector{T}}}
end

"""Centered integrals of directional Euler curves, in threshold×direction order."""
struct SmoothEulerTransform{T<:AbstractFloat}
    thresholds::Vector{Float64}
    directions::Matrix{Float64}
    values::Matrix{T}
end

function _euler_thresholds(thresholds)
    t = collect(Float64, thresholds)
    !isempty(t) && all(isfinite,t) && issorted(t) && allunique(t) ||
        throw(ArgumentError("thresholds must be finite, nonempty and strictly increasing"))
    return t
end

function _cubical_shape(values, mask, max_cells)
    size(values) == size(mask) || throw(ArgumentError("mask and values must have equal shape"))
    axes(values) == axes(mask) || throw(ArgumentError("mask and values must have equal axes"))
    ndims(values) > 0 && !isempty(values) || throw(ArgumentError("nonempty array required"))
    shape = 2 .* size(values) .- 1
    prod(big.(shape)) <= max_cells || throw(ArgumentError("max_cells exceeded"))
    return shape
end

function _check_cubical_values(values, mask)
    for i in eachindex(values, mask)
        mask[i] && !isfinite(values[i]) &&
            throw(ArgumentError("included vertex values must be finite"))
    end
    return nothing
end

# A cell exists only when all its corners belong to the vertex mask.
function _foreach_cubical_event(visit, values, mask, shape)
    for root in CartesianIndices(shape)
        ranges = ntuple(ndims(values)) do k
            r = root[k]
            lo = firstindex(values, k) + (r - 1) ÷ 2
            lo:(lo + iseven(r))
        end
        corners = CartesianIndices(ranges)
        all(i -> mask[i], corners) || continue
        grade = Float64(maximum(values[i] for i in corners))
        visit(grade, iseven(count(iseven, Tuple(root))) ? 1 : -1)
    end
    return nothing
end

function _cubical_events(values, mask; max_cells=10_000_000)
    shape = _cubical_shape(values, mask, max_cells)
    _check_cubical_values(values, mask)
    events = Float64[]
    weights = Int[]
    _foreach_cubical_event(values, mask, shape) do grade, weight
        push!(events, grade)
        push!(weights, weight)
    end
    return events, weights
end

@inline function _euler_jump!(jumps, thresholds, grade, weight)
    # Signed zeros are equal for sublevel inclusion, matching grade <= threshold.
    j = searchsortedfirst(thresholds, grade; lt=(<))
    j <= length(jumps) && (jumps[j] += weight)
    return nothing
end

function _sample_euler_events!(jumps, thresholds, events, weights)
    for (grade, weight) in zip(events, weights)
        _euler_jump!(jumps, thresholds, grade, weight)
    end
    cumsum!(jumps, jumps)
    return nothing
end

@inline function _add_euler_weight(total, correction, weight)
    next = total + weight
    correction += abs(total) >= abs(weight) ?
        (total - next) + weight : (weight - next) + total
    return next, correction
end

function _sample_euler_events!(jumps::AbstractVector{T}, thresholds, events, weights) where {T<:AbstractFloat}
    corrections = zeros(T, length(jumps))
    for (grade, weight) in zip(events, weights)
        j = searchsortedfirst(thresholds, grade; lt=(<))
        j <= length(jumps) || continue
        jumps[j], corrections[j] = _add_euler_weight(jumps[j], corrections[j], weight)
    end
    total = correction = zero(T)
    for j in eachindex(jumps)
        total, correction = _add_euler_weight(total, correction, jumps[j])
        total, correction = _add_euler_weight(total, correction, corrections[j])
        jumps[j] = total + correction
    end
    return nothing
end

"""
    cubical_ecc(values; thresholds=nothing, mask=trues(size(values)), device=:auto)

Euler characteristic of the vertex lower-star cubical sublevel complex. A cell
enters at the maximum of its vertices and contributes (-1)^dimension. The
convention matches TDARipserer.Cubical. Mask-false vertices and their incident
cells are excluded. By default the thresholds are the included vertex grades,
or `[0.0]` for an entirely masked array. Returns `EulerCurve`.

For UInt8 matrices on the host, `device=:cpu` uses the CPU histogram and
`device=:gpu` uses CUDA when its optional extension is loaded and functional.
`device=:auto` can use the CUDA extension for large images when it is loaded.
Other element types and dimensions use the CPU.
"""
function cubical_ecc(values::AbstractArray{<:Real}; thresholds=nothing,
        mask::AbstractArray{Bool}=trues(size(values)), max_cells=10_000_000, device::Symbol=:auto)
    device in (:auto, :cpu) ||
        throw(ArgumentError("device must be :auto or :cpu for this array type"))
    shape = _cubical_shape(values, mask, max_cells)
    _check_cubical_values(values, mask)
    if isnothing(thresholds)
        grades = sort!(unique!(Float64[values[i] for i in eachindex(values, mask) if mask[i]]))
        thresholds = isempty(grades) ? [0.0] : grades
    end
    t = _euler_thresholds(thresholds)
    jumps = zeros(Int, length(t))
    _foreach_cubical_event(values, mask, shape) do grade, weight
        _euler_jump!(jumps, t, grade, weight)
    end
    return EulerCurve(t, cumsum!(jumps, jumps))
end

function cubical_ecc(values::AbstractMatrix{UInt8}; thresholds=nothing,
        mask::AbstractArray{Bool}=trues(size(values)), max_cells=10_000_000, device::Symbol=:auto)
    device in (:auto, :cpu, :gpu) ||
        throw(ArgumentError("device must be :auto, :cpu, or :gpu"))
    _cubical_shape(values, mask, max_cells)
    t = isnothing(thresholds) ? _uint8_euler_thresholds(values, mask) : _euler_thresholds(thresholds)
    bins = _uint8_histogram(values, mask, device)
    cumsum!(bins, bins)
    return EulerCurve(t, [x < 0 ? 0 : bins[1 + floor(Int, min(255, x))] for x in t])
end

function _uint8_histogram(values, mask, device)
    # The device uses signed 32-bit bins and contributes at most four
    # increments or decrements per pixel.
    fits_gpu = length(values) <= typemax(Int32) ÷ 4
    if fits_gpu && (device === :gpu ||
            (device === :auto && _prefer_gpu_euler(values, mask)))
        cuda = isdefined(Base, :get_extension) ? Base.get_extension(@__MODULE__, :MetricSpacesCUDAExt) : nothing
        if cuda !== nothing && cuda.available()
            return cuda.euler_bins(values, mask)
        end
    end
    device === :gpu &&
        throw(ArgumentError("GPU histogram requires a functional CUDA extension and a supported image size"))
    return _uint8_euler_bins(values, mask)
end

_prefer_gpu_euler(values, mask) =
    values isa Matrix{UInt8} && mask isa Union{Matrix{Bool},BitMatrix} &&
        length(values) >= 262_144

function _mark_uint8_grades!(present, values, mask, indices)
    @inbounds for i in indices
        mask[i] && (present[1 + Int(values[i])] = true)
    end
    return nothing
end

function _uint8_euler_thresholds(values, mask)
    present = falses(256)
    indices = eachindex(values, mask)
    if length(values) >= 65_536
        # Skip the rest of the image once every possible byte grade is present.
        _mark_uint8_grades!(present, values, mask, Iterators.take(indices, 4096))
        all(present) && return collect(0.0:255.0)
        indices = Iterators.drop(indices, 4096)
    end
    _mark_uint8_grades!(present, values, mask, indices)
    grades = Float64[i - 1 for i in eachindex(present) if present[i]]
    return isempty(grades) ? [0.0] : grades
end

function _uint8_euler_bins(values, mask)
    cols = size(values, 2)
    jobs = min(Threads.nthreads(), cols)
    if jobs == 1 || length(values) < 65_536
        bins = zeros(Int, 256)
        _uint8_euler_columns!(bins, values, mask, axes(values, 2))
        return bins
    end
    histograms = zeros(Int, 256, jobs)
    Threads.@threads for job in 1:jobs
        offset = firstindex(values, 2) - 1
        lo = offset + div((job - 1) * cols, jobs) + 1
        hi = offset + div(job * cols, jobs)
        _uint8_euler_columns!(view(histograms, :, job), values, mask, lo:hi)
    end
    return vec(sum(histograms; dims=2))
end

function _uint8_euler_columns!(bins, values, mask, cols)
    first_row, first_col = firstindex(values, 1), firstindex(values, 2)
    @inbounds for j in cols, i in axes(values, 1)
        mask[i, j] || continue
        pixel = values[i, j]
        bins[1 + Int(pixel)] += 1
        has_left = i > first_row && mask[i - 1, j]
        has_above = j > first_col && mask[i, j - 1]
        if has_left
            bins[1 + Int(max(pixel, values[i - 1, j]))] -= 1
        end
        if has_above
            bins[1 + Int(max(pixel, values[i, j - 1]))] -= 1
        end
        if has_left && has_above && mask[i - 1, j - 1]
            grade = max(pixel, values[i - 1, j], values[i, j - 1], values[i - 1, j - 1])
            bins[1 + Int(grade)] += 1
        end
    end
    return nothing
end

"""
    sample_directions(d; n=32, rng=Random.default_rng())

Unit directions: equally spaced angles in 2D, a Fibonacci sphere in 3D, and
normalized seeded Gaussian samples in higher dimensions. 1D returns ±1.
"""
function sample_directions(d::Integer; n::Integer=32, rng=Random.default_rng())
    d>0 && n>0 || throw(ArgumentError("positive dimension and sample count required"))
    d==1 && return reshape([-1.0,1.0],1,2)
    d==2 && return [f(2π*j/n) for f in (cos,sin), j in 0:n-1]
    if d==3
        z = [1-2*(j+0.5)/n for j in 0:n-1]
        angle = [π*(3-sqrt(5))*j for j in 0:n-1]
        return permutedims(hcat(sqrt.(1 .- z.^2).*cos.(angle),sqrt.(1 .- z.^2).*sin.(angle),z))
    end
    P = Random.randn(rng,d,n)
    return P ./ sqrt.(sum(abs2,P; dims=1))
end

function _directions(directions,d)
    D = Matrix{Float64}(directions)
    size(D,1)==d && size(D,2)>0 && all(isfinite,D) || throw(ArgumentError("directions must be a finite d×n matrix"))
    lengths = sqrt.(sum(abs2,D; dims=1))
    all(>(0),lengths) || throw(ArgumentError("directions cannot be zero"))
    return D ./ lengths
end

function _euler_result(D,events::Vector{Tuple{Vector{Float64},Vector{T}}},
        thresholds,n_thresholds) where {T}
    n_thresholds>=2 || throw(ArgumentError("n_thresholds must be at least two"))
    if isnothing(thresholds)
        births = reduce(vcat,first.(events); init=Float64[])
        lo,hi = isempty(births) ? (-1.0,1.0) : extrema(births)
        lo==hi && ((lo,hi)=(lo-0.5,hi+0.5))
        thresholds = range(lo,hi; length=n_thresholds)
    end
    t = _euler_thresholds(thresholds)
    C = zeros(T, length(t), length(events))
    for (j, (births, weights)) in enumerate(events)
        _sample_euler_events!(view(C, :, j), t, births, weights)
    end
    return EulerTransform(t,D,C,events)
end

function _simplicial_euler_weights(ordered, weights::Nothing)
    return [isodd(length(s)) ? 1 : -1 for s in ordered]
end

function _simplicial_euler_weights(ordered, weights::AbstractDict)
    T = Float64
    for (s, w) in weights
        s isa Tuple && all(i -> i isa Integer, s) ||
            throw(ArgumentError("weights must be keyed by tuples of vertex indices"))
        w isa Real && isfinite(w) ||
            throw(ArgumentError("simplex weights must be finite real numbers"))
        T = promote_type(T, typeof(float(w)))
    end
    positions = Dict(s => i for (i, s) in enumerate(ordered))
    signed = T[isodd(length(s)) ? 1 : -1 for s in ordered]
    assigned = falses(length(ordered))
    for (s, w) in weights
        simplex = Tuple(sort!(collect(s)))
        i = get(positions, simplex, 0)
        i > 0 || throw(ArgumentError("weight specified for a simplex outside the complex"))
        assigned[i] && throw(ArgumentError("multiple weights specified for the same simplex"))
        assigned[i] = true
        signed[i] *= w
    end
    return signed
end

"""
    ect(points, simplices; directions=nothing, thresholds=nothing, n_thresholds=64,
        weights=nothing)

Directional lower-star ECT of a simplicial shape. Points are columns of a matrix
or a vector of coordinate vectors. `simplices` may list maximal faces: all faces
and all input vertices are added. Directions are normalized. A common threshold
grid is used across directions; row order is fixed in `euler_table`.

Pass a dictionary from tuples of vertex indices to finite real weights to
compute the weighted ECT. Keys may be in any vertex order and must identify
distinct simplices in the face closure, including singletons for vertices.
An unspecified cell has weight one. At its maximum vertex height, a simplex
contributes its weight multiplied by `(-1)^dimension`. Weighted values use at
least Float64 precision. With `weights=nothing`, values are integers.
"""
function ect(points, simplices; directions=nothing, thresholds=nothing, n_thresholds=64,
        weights::Union{Nothing,AbstractDict}=nothing)
    X = points isa AbstractMatrix ? Matrix{Float64}(points) : reduce(hcat,collect(points))
    !isempty(X) && all(isfinite,X) || throw(ArgumentError("finite nonempty points required"))
    D = _directions(isnothing(directions) ? sample_directions(size(X,1)) : directions,size(X,1))
    faces = Set{Tuple{Vararg{Int}}}((i,) for i in axes(X,2))
    function addface(s)
        s in faces && return
        push!(faces,s)
        length(s)==1 && return
        for i in eachindex(s)
            addface(Tuple(s[j] for j in eachindex(s) if j!=i))
        end
    end
    for s in simplices
        v = Tuple(sort!(collect(Int,s)))
        !isempty(v) && allunique(v) && all(i -> i in axes(X,2),v) || throw(ArgumentError("invalid simplex"))
        addface(v)
    end
    ordered = sort!(collect(faces); by=s -> (length(s),s))
    signed = _simplicial_euler_weights(ordered, weights)
    events = map(eachcol(D)) do direction
        heights = vec(sum(X .* direction; dims=1))
        (Float64[maximum(heights[i] for i in s) for s in ordered], copy(signed))
    end
    return _euler_result(D,events,thresholds,n_thresholds)
end

"""
    ect(mask::AbstractArray{Bool}; directions, thresholds, spacing, origin)

ECT of a vertex-based cubical shape; included cells have all corners in `mask`.
`spacing` must be positive and `origin` sets the first vertex's coordinates.
The convention agrees with `cubical_ecc` and TDARipserer.Cubical.
"""
function ect(mask::AbstractArray{Bool}; directions=nothing, thresholds=nothing,
        n_thresholds=64, spacing=ones(ndims(mask)), origin=zeros(ndims(mask)), max_cells=10_000_000)
    spacing,origin = _image_geometry(mask,spacing,origin)
    D = _directions(isnothing(directions) ? sample_directions(ndims(mask)) : directions,ndims(mask))
    events = map(eachcol(D)) do direction
        heights = [sum(direction[k]*(origin[k]+spacing[k]*(i[k]-1)) for k in 1:ndims(mask)) for i in CartesianIndices(mask)]
        _cubical_events(heights,mask; max_cells=max_cells)
    end
    return _euler_result(D,events,thresholds,n_thresholds)
end

"""
    sect(E::EulerTransform)
    sect(args...; kwargs...)

Exact integral of each ECC after subtracting its average on `[first(t),last(t)]`.
Uses jump events, not trapezoidal interpolation of sampled ECC values. Both
endpoints are zero (up to roundoff). The second form first calls `ect`.
Reference: Meng et al. (2022), https://arxiv.org/abs/2204.12699.
"""
function sect(E::EulerTransform{T}) where {T}
    a,b = first(E.thresholds),last(E.thresholds)
    b>a || throw(ArgumentError("SECT needs at least two different thresholds"))
    values = zeros(promote_type(Float64, T),length(E.thresholds),size(E.directions,2))
    for (j,(births,weights)) in enumerate(E.events)
        function integral(t)
            total = correction = zero(eltype(values))
            for (s,w) in zip(births,weights)
                total, correction = _add_euler_weight(total, correction, w * max(t - max(s, a), 0))
            end
            return total + correction
        end
        average = integral(b)/(b-a)
        values[:,j] = [integral(t)-average*(t-a) for t in E.thresholds]
    end
    return SmoothEulerTransform(copy(E.thresholds),copy(E.directions),values)
end
sect(args...;kwargs...) = sect(ect(args...;kwargs...))

"""NamedTuple column table of an ECC/ECT/SECT, suitable for Tables.jl/DataFrames."""
euler_table(C::EulerCurve) = (threshold=copy(C.thresholds),value=copy(C.values))
euler_table(E::Union{EulerTransform,SmoothEulerTransform}) =
    (direction=repeat(collect(axes(E.directions,2)); inner=length(E.thresholds)),
     threshold=repeat(E.thresholds; outer=size(E.directions,2)),value=vec(copy(E.values)))
