# types

# metric spaces
""" 
A collection of objects represented by `Vector{T}`. A distance is supplied
separately to geometric operations.
"""
MetricSpace{T} = Vector{T} where {T}

"""
A type to model metric spaces where each element is an array of the same length.
"""
EuclideanSpace{N, T} = MetricSpace{SVector{N, T}} where {N, T}

"""
    EuclideanSpace(X::Vector)

Constructs a `EuclideanSpace` from a vector of points with the same dimension.

# Arguments
- `X::Vector`: A list of points, such as tuples or vectors of coordinates.

# Returns
- `EuclideanSpace{N, T2}`: An instance of `EuclideanSpace` with dimension `N` (the length of the inner vectors) and element type `T2`.

# Throws
- An error if the inner vectors of `X` do not all have the same length.

# Notes
- Stores each point as an `SVector`; use `as_matrix` for a coordinate matrix.
"""
function EuclideanSpace(X::Vector)
    min_dim, max_dim = extrema(length, X)
    min_dim == max_dim || error("All vectors should have the same length.")

    points = SVector{min_dim}.(X)
    return convert(EuclideanSpace{min_dim, eltype(eltype(points))}, points)
end

"""
    EuclideanSpace(M::Matrix{T}) where {T}

Constructs a `EuclideanSpace` object from a matrix `M` of type `Matrix{T}`. 
Each column of the matrix `M` is interpreted as a point in the Euclidean space, 
and the resulting space is constructed from the collection of these points.

# Arguments
- `M::Matrix{T}`: A matrix where each column represents a point in the Euclidean space.

# Returns
- A `EuclideanSpace` object containing the points represented by the columns of `M`.

# Example
"""
function EuclideanSpace(M::Matrix{T}) where {T}
    size(M, 2) > 0 || throw(ArgumentError("a point matrix must have at least one column"))
    return map(SVector{size(M, 1),T}, eachcol(M))
end

"""
    as_matrix(X::EuclideanSpace)

Convert an Euclidean space into a matrix.
"""
function as_matrix(X::EuclideanSpace)
    reduce(hcat, X)
end

function as_matrix(X::EuclideanSpace{D,T}) where {D,T<:Union{Float32,Float64}}
    (iszero(D) || isempty(X) || !isconcretetype(T)) && return reduce(hcat, X)
    return copyto!(Matrix{T}(undef, D, length(X)), reinterpret(T, X))
end

# covering

"""
A vector of integers, generally interpreted as 
indexes of a metric space.
"""
SubsetIndex = Vector{<:Integer}

"""
A covering is interpreted as a vector of subsets of indexes 
of a given metric space `X`.
"""
CoveringIndices = Vector{<:SubsetIndex}
