using MetricSpaces

function folded_channel()
    left = [[-0.39, y] for y in 3.2:-0.1:0.1]
    bend = [[0.39cos(t), 0.39sin(t)] for t in range(π, 2π; length=13)]
    right = [[0.39, y] for y in 0.1:0.1:3.2]
    return vcat(left, bend, right)
end

function render_folded_channel()
    X = EuclideanSpace(folded_channel())
    query, opposite = 6, length(X) - 5
    radius = 1.05
    ambient = [dist_euclidean(X[query], p) for p in X]
    along = vec(geodesic_distance(X; k=2, sources=[query]))
    shortcut = vec(geodesic_distance(X; k=16, sources=[query]))

    fig = Figure(size=(1080, 440), backgroundcolor="#f5f0fa", fontsize=17)
    for (i, (title, distances)) in enumerate([
        ("Straight line", ambient),
        ("Along the graph · k = 2", along),
        ("Along the graph · k = 16", shortcut),
    ])
        distance = round(distances[opposite]; digits=2)
        ax = Axis(fig[1, i]; title, subtitle="Across the fold  $(distance)",
            aspect=DataAspect(), backgroundcolor="#f5f0fa", titlecolor="#2f1749", titlesize=18)
        hidespines!(ax)
        hidedecorations!(ax)
        xlims!(ax, -0.6, 0.6)
        ylims!(ax, -0.54, 3.48)

        lines!(ax, first.(X), last.(X); color="#d9cce5", linewidth=2)
        selected = findall(<(radius), distances)
        scatter!(ax, first.(X), last.(X); color="#aca0ba", markersize=7)
        scatter!(ax, first.(X[selected]), last.(X[selected]); color="#684097", markersize=10)
        scatter!(ax, [X[query][1]], [X[query][2]]; color="#ffb96d", markersize=18,
            strokecolor="#47265d", strokewidth=2.0)
        scatter!(ax, [X[opposite][1]], [X[opposite][2]]; color=:transparent, markersize=18,
            strokecolor="#47265d", strokewidth=2.0)
        if distances[opposite] < radius
            lines!(ax, [X[query][1], X[opposite][1]], [X[query][2], X[opposite][2]];
                color="#684097", linestyle=:dot, linewidth=1.7)
        end
    end
    Label(fig[2, 1:3], "Gold is the query point. Purple marks distances strictly below 1.05.";
        color="#523b67", tellwidth=false)
    return fig
end

if abspath(PROGRAM_FILE) == @__FILE__
    using CairoMakie
    save(joinpath(@__DIR__, "folded-channel.png"), render_folded_channel(); px_per_unit=1.5)
end
