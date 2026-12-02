using CairoMakie
using MetricSpaces

mask = trues(5, 5)
mask[2:4, 2:4] .= false
heights = height_filtration(mask; direction=[1.0, 0.0])
curve = cubical_ecc(heights; mask)
@assert last(curve.values) == 0

paper = "#fbf9fe"
violet = "#634ba2"
green = "#15776a"
fig = Figure(size=(760, 400), fontsize=17, backgroundcolor=paper)
for (column, threshold) in enumerate((2, 4))
    ax = Axis(fig[1, column]; title="Height ≤ $threshold", aspect=DataAspect(),
        backgroundcolor=paper)
    hidedecorations!(ax)
    hidespines!(ax)
    active = mask .& (heights .<= threshold)
    for i in CartesianIndices(mask)
        mask[i] || continue
        for offset in (CartesianIndex(1, 0), CartesianIndex(0, 1))
            j = i + offset
            checkbounds(Bool, mask, j) && mask[j] || continue
            color = active[i] && active[j] ? violet : "#e2dbea"
            lines!(ax, [i[1], j[1]], [i[2], j[2]]; color, linewidth=4)
        end
    end
    vertices = findall(mask)
    scatter!(ax, [i[1] for i in vertices], [i[2] for i in vertices];
        color=[active[i] ? violet : "#e2dbea" for i in vertices], markersize=14)
    limits!(ax, 0.55, 5.45, 0.55, 5.45)
end

ax = Axis(fig[2, 1:2]; xlabel="Height threshold", ylabel="Euler characteristic χ",
    backgroundcolor=paper, yticks=0:1, xticks=0:4, ygridcolor="#e6dfee")
events = [first(curve.thresholds) - 0.4; curve.thresholds; last(curve.thresholds) + 0.4]
values = [0; curve.values; last(curve.values)]
stairs!(ax, events, values; step=:post, color=violet, linewidth=3)
vlines!(ax, [2, 4]; color=(green, 0.55), linestyle=:dash)
scatter!(ax, curve.thresholds, curve.values; color=violet, markersize=9)
ylims!(ax, -0.3, 1.3)
hidespines!(ax, :t, :r)
save(joinpath(@__DIR__, "src", "assets", "euler-ring.png"), fig; px_per_unit=1.5)
