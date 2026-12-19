# Build the manual: julia --project=docs docs/make.jl
using Documenter, MakieServer

makedocs(;
    sitename = "MakieServer.jl",
    modules = [MakieServer],
    format = Documenter.HTML(; prettyurls = get(ENV, "CI", "false") == "true"),
    pages = [
        "Home" => "index.md",
        "getting_started.md",
        "Guides" => ["howto/server.md", "howto/recipes.md"],
        "explanation.md",
        "api.md",
    ],
    checkdocs = :none,      # most documented names are internal or stand-ins for Makie's
)

deploydocs(; repo = "github.com/EllissoideRotondo/MakieServer.jl.git", devbranch = "main")
