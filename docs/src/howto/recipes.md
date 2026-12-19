# Recipes and other packages

## Define a recipe

Use `@recipe` and `Makie.plot!` as in Makie:

```julia
using MakieServer.GLMakie

@recipe Ribbon (x, y) begin
    "Half the height of the ribbon."
    width = 0.2
    color = :steelblue
end

function Makie.plot!(p::Ribbon)
    band!(p, p.x, @lift($(p.y) .- $(p.width)), @lift($(p.y) .+ $(p.width)); color = (p.color[], 0.3))
    lines!(p, p.x, p.y; color = p.color)
    return p
end

x = 0:0.1:10
fig, ax, p = ribbon(x, sin.(x); width = 0.3)
```

The attribute block can use only Makie names and literals. The body of `plot!` can use everything in the session.

Methods that adapt Makie to the recipe also work, for example:

```julia
Makie.convert_arguments(::Type{<:Ribbon}, y::AbstractVector) = (1:length(y), y)
Makie.legendelements(p::Ribbon, legend) = Makie.legendelements(p.plots[2], legend)
```

The server asks the session for methods of `boundingbox`, `conversion_trait`, `data_limits`, `extract_colormap`, `get_plots`, `legendelements`, `needs_tight_limits`, `preferred_axis_type` and `show_data`.

## Plot a type of your own

Add a method to `Makie.convert_arguments`:

```julia
struct Track
    t::Vector{Float64}
    u::Vector{Float64}
end
Makie.convert_arguments(::PointBased, a::Track) = (a.t, a.u)

lines(Track([1, 2, 3], [4, 5, 6]))
```

Methods of `Makie.plottype` and conversions that return `Makie.SpecApi` objects also work.

## Use the Makie extension of a package

Solutions of DifferentialEquations.jl and the other SciML packages need no setup: `plot(sol)` works. For another package that has a Makie extension, load the extension once in the script:

```julia
using MakieServer, MakieServer.GLMakie, MyPackage

MakieServer.load_extension(MyPackage)
```

If the extension also needs a third package, load that package before the call. The package does not change, and Makie is not loaded in the session.
