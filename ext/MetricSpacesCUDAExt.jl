module MetricSpacesCUDAExt

using CUDA
using MetricSpaces

available() = CUDA.functional()

function _euler_histogram!(output, values, mask, rows, count)
    bins = CuStaticSharedArray(Int32, 256)
    lane = threadIdx().x
    @inbounds bins[lane] = Int32(0)
    sync_threads()

    pixel = (blockIdx().x - Int32(1)) * Int32(256) + lane
    @inbounds if pixel <= count && mask[pixel]
        grade = Int32(values[pixel])
        CUDA.atomic_add!(pointer(bins, grade + Int32(1)), Int32(1))
        row = (pixel - Int32(1)) % rows
        has_left = row > 0 && mask[pixel - Int32(1)]
        has_above = pixel > rows && mask[pixel - rows]
        if has_left
            left = max(grade, Int32(values[pixel - Int32(1)]))
            CUDA.atomic_add!(pointer(bins, left + Int32(1)), Int32(-1))
        end
        if has_above
            above = max(grade, Int32(values[pixel - rows]))
            CUDA.atomic_add!(pointer(bins, above + Int32(1)), Int32(-1))
        end
        if has_left && has_above && mask[pixel - rows - Int32(1)]
            corner = max(left, above, Int32(values[pixel - rows - Int32(1)]))
            CUDA.atomic_add!(pointer(bins, corner + Int32(1)), Int32(1))
        end
    end
    sync_threads()

    @inbounds weight = bins[lane]
    iszero(weight) || CUDA.atomic_add!(pointer(output, lane), weight)
    return nothing
end

function euler_bins(values, mask)
    pixels = CuArray(convert(Matrix{UInt8}, values))
    included = CuArray(convert(Matrix{Bool}, mask))
    bins = CUDA.zeros(Int32, 256)
    CUDA.@cuda threads=256 blocks=cld(length(values), 256) _euler_histogram!(
        bins, pixels, included, Int32(size(values, 1)), Int32(length(values)))
    return Int.(Array(bins))
end

end
