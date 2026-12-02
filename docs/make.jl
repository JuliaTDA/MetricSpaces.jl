using Documenter
using MetricSpaces

include("site.jl")

repo = "github.com/JuliaTDA/MetricSpaces.jl"
branch = "main"
publish = get(ENV, "CI", "false") == "true" || get(ENV, "JULIATDA_DOCS_DEPLOY", "false") == "true"
previews = true
format = julia_tda_format(repo, branch, "Represent observations, choose a distance and see how that choice changes neighborhoods, covers and image filtrations."; publish, previews)

makedocs(;
    root=@__DIR__,
    checkdocs = :exports,
    modules = [MetricSpaces],
    sitename = "MetricSpaces.jl",
    authors = "G. Vituri and contributors",
    format,
    pages = [
        "Home" => "index.md",
        "Getting Started" => "getting_started.md",
        "Folded channel" => "folded_channel.md",
        "Mathematical Background" => "mathematical_background.md",
        "Transformations and geodesics" => "transformations.md",
        "Nerves of covers" => "nerves.md",
        "Troubleshooting" => "troubleshooting.md",
        "Reference" => [
            "Core Types" => "types.md",
            "Distance Functions" => "distances.md",
            "Metric Balls" => "balls.md",
            "Sampling Methods" => "sampling.md",
            "Neighborhood Analysis" => "neighborhoods.md",
            "Datasets" => "datasets.md",
            "Euler transforms and images" => "euler_images.md",
        ],
        "API Reference" => "api.md",
    ],
    warnonly = [:missing_docs, :cross_references],
)

build = joinpath(@__DIR__, "build")
finish_julia_tda_docs(build)

if format.deploy_decision.all_ok
    DocumenterVitepress.deploydocs(; root=@__DIR__, repo, target=build, devbranch=branch, push_preview=previews)
end
