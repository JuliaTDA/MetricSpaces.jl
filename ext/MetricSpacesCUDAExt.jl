module MetricSpacesCUDAExt

using CUDA
using MetricSpaces

available() = CUDA.functional()

@inline _included(::Nothing, pixel) = true
@inline _included(mask::AbstractArray{Bool}, pixel) = @inbounds mask[pixel]
@inline function _included(mask::AbstractArray{UInt64}, pixel)
    bit = pixel - Int32(1)
    word = @inbounds mask[(bit >>> 6) + Int32(1)]
    return !iszero(word & (UInt64(1) << (bit & Int32(63))))
end

_device_euler_mask(mask) = CuArray(convert(Matrix{Bool}, mask))
# BitMatrix stores its column-major bits in UInt64 words.
_device_euler_mask(mask::BitMatrix) = all(mask) ? nothing : CuArray(mask.chunks)

@inline function _add_grade!(bins, grade, weight)
    CUDA.atomic_add!(pointer(bins, grade + Int32(1)), Int32(weight))
    return nothing
end

function _euler_histogram!(output, values, mask, rows, count, power_of_two)
    bins = CuStaticSharedArray(Int32, 256)
    lane = threadIdx().x
    @inbounds bins[lane] = Int32(0)
    sync_threads()

    pixel = (blockIdx().x - Int32(1)) * Int32(256) + lane
    stride = gridDim().x * Int32(256)
    @inbounds while pixel <= count
        if _included(mask, pixel)
            grade = Int32(values[pixel])
            previous = pixel - Int32(1)
            row = power_of_two ? previous & (rows - Int32(1)) : previous % rows
            has_left = row > 0 && _included(mask, previous)
            has_above = pixel > rows && _included(mask, pixel - rows)
            left = has_left ? max(grade, Int32(values[previous])) : grade
            above = has_above ? max(grade, Int32(values[pixel - rows])) : grade
            has_face = has_left && has_above && _included(mask, previous - rows)
            face = has_face ? max(left, above, Int32(values[previous - rows])) : grade
            if isnothing(mask)
                # The vertex and its left edge cancel at equal grades.
                # So do the upper edge and the face.
                if !has_left || left != grade
                    _add_grade!(bins, grade, 1)
                    has_left && _add_grade!(bins, left, -1)
                end
                if has_above && (!has_face || face != above)
                    _add_grade!(bins, above, -1)
                    has_face && _add_grade!(bins, face, 1)
                end
            else
                _add_grade!(bins, grade, 1)
                has_left && _add_grade!(bins, left, -1)
                has_above && _add_grade!(bins, above, -1)
                has_face && _add_grade!(bins, face, 1)
            end
        end
        pixel += stride
    end
    sync_threads()

    @inbounds weight = bins[lane]
    iszero(weight) || CUDA.atomic_add!(pointer(output, lane), weight)
    return nothing
end

function euler_bins(values, mask)
    pixels = CuArray(convert(Matrix{UInt8}, values))
    included = _device_euler_mask(mask)
    bins = CUDA.zeros(Int32, 256)
    # Bound the number of blocks that flush to the same global bins.
    blocks = min(cld(length(values), 256), 2048)
    rows = size(values, 1)
    CUDA.@cuda threads=256 blocks=blocks _euler_histogram!(
        bins, pixels, included, Int32(rows), Int32(length(values)), ispow2(rows))
    return Int.(Array(bins))
end

end
