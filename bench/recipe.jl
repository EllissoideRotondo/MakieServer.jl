# First use of recipes the server has never seen, then a second use.
const t0 = time_ns()
ENV["BACKEND"] == "client" ? (@eval using MakieServer.GLMakie) : (@eval using GLMakie)
GLMakie.activate!(visible = false)
println("load ", round((time_ns() - t0) / 1.0e9; digits = 3))
@recipe SmallThing (xs, ys) begin
    color = :teal
    width = 2
end
function Makie.plot!(p::SmallThing)
    lines!(p, p.xs, p.ys; color = p.color, linewidth = p.width)
    return p
end
@recipe BigThing (pts,) begin
    "Color of the path."
    color = @inherit linecolor
    cmap = :viridis
    marks = 5
    labels = true
    Makie.mixin_generic_plot_attributes()...
end
function Makie.plot!(p::BigThing)
    xs = @lift(first.($(p.pts))); ys = @lift(last.($(p.pts)))
    band!(p, xs, @lift($ys .- 0.1), @lift($ys .+ 0.1); color = (:gray, 0.3))
    lines!(p, xs, ys; color = ys, colormap = p.cmap)
    scatter!(p, @lift($(p.pts)[1:$(p.marks)]); color = p.color)
    p.labels[] && text!(p, @lift($(p.pts)[1:1]); text = ["start"])
    return p
end
pts = [Point2f(x, sin(x)) for x in 0:0.1:10]
go(n, f) = println(
    rpad(n, 14), round(
        @elapsed(
            try
                save(joinpath(ENV["OUT"], ENV["BACKEND"] * "_r_$n.png"), f())
            catch e
                println(first(sprint(showerror, e), 700))
            end
        ); digits = 3
    )
)
go("small", () -> smallthing(1:3, [1.0, 2.0, 3.0]))
go("small2", () -> smallthing(1:3, [1.0, 2.0, 3.0]))
go("big", () -> bigthing(pts))
go("big2", () -> bigthing(pts; color = :red))
