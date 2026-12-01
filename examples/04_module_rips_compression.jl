# Run from the package root with julia --project=. examples/04_module_rips_compression.jl
using MetricSpaces: module_rips_face_count, module_rips_tower

# Points come in triples. At diameter one the closed Rips complex permits
# at most one point per triple, giving four choices per triple including none.
function triple_metric(parts)
    ispow2(parts) || throw(ArgumentError("expected a power-of-two number of triples"))
    n = 3parts
    D = [i == j ? 0 : cld(i, 3) == cld(j, 3) ? 2 : 1 for i in 1:n, j in 1:n]
    merges = Vector{Int}[]
    function parent(a, b)
        push!(merges, [a, b])
        return n + length(merges)
    end
    level = [parent(parent(i, i + 1), i + 2) for i in 1:3:n]
    while length(level) > 1
        level = [parent(level[i], level[i + 1]) for i in 1:2:length(level)]
    end
    return D, merges
end

D, merges = triple_metric(64)
raw_faces = module_rips_face_count(D, merges, 1)
tower = module_rips_tower(D, merges)

@assert raw_faces == big(4)^64 - 1
@assert tower.npoints == 192 && tower.vertex_relations == 190
@assert tower.positive_face_count == 1 && tower.presentation_size == 383
@assert tower.presentation_size <= tower.size_bound

println("Closed Rips at diameter 1: ", raw_faces, " nonempty faces")
println("Approximate tower across all scales: ", tower.npoints, " initial vertices + ",
        tower.vertex_relations, " vertex relations + ", tower.positive_face_count,
        " face addition = ", tower.presentation_size)
