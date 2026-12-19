"Client scripts that cover Makie's plot types, blocks and common argument types."
module Workload

using MakieServer.GLMakie
using MakieServer.GLMakie: Makie
import MakieServer.CairoMakie as CM

struct DemoKind{A} end
const Demo{A} = Makie.MS.Plot{DemoKind{A}}

function try_step(f, name)
    try
        f()
    catch e
        @warn "workload step failed" name exception = first(sprint(showerror, e), 1500)
    end
    return nothing
end

function plots_2d(T)
    x = collect(T, range(0, 10, 50))
    y = T.(sin.(x))
    z = T[sin(i) * cos(j) for i in x, j in x]
    p = [Point2f(a, b) for (a, b) in zip(x, y)]
    return [
        :lines => a -> (lines!(a, x, y; color = :red, linewidth = 2, linestyle = :dash); lines!(a, x, y; color = y, colormap = :plasma); lines!(a, p; color = (:blue, 0.5)); lines!(a, 0:0.1:4.9, y); lines!(a, y)),
        :scatter => a -> (scatter!(a, x, y; markersize = 8, marker = :rect, strokewidth = 1); scatter!(a, p; color = x); scatter!(a, 1:50, y; markersize = x, label = "s")),
        :scatterlines => a -> scatterlines!(a, x, y; color = :black),
        :linesegments => a -> linesegments!(a, x, y),
        :heatmap => a -> (heatmap!(a, x, x, z; colormap = :viridis, colorrange = (-1, 1)); heatmap!(a, z)),
        :image => a -> image!(a, z),
        :contour => a -> contour!(a, x, x, z; levels = 5, labels = true),
        :contourf => a -> contourf!(a, x, x, z; levels = 5),
        :band => a -> band!(a, x, y .- 1, y .+ 1; color = (:blue, 0.2)),
        :barplot => a -> (barplot!(a, 1:5, x[1:5]; color = 1:5); barplot!(a, x[1:5]; bar_labels = :y)),
        :hist => a -> (hist!(a, y; bins = 10); hist!(a, y; normalization = :pdf)),
        :density => a -> density!(a, y),
        :errorbars => a -> (errorbars!(a, x, y, abs.(y)); rangebars!(a, x, y, y .+ 1)),
        :stairs => a -> stairs!(a, x, y),
        :stem => a -> stem!(a, x, y),
        :boxplot => a -> boxplot!(a, repeat(1:5, 10), y),
        :violin => a -> violin!(a, repeat(1:5, 10), y),
        :hvlines => a -> (hlines!(a, [0.0]; color = :gray); vlines!(a, [1.0, 2.0]); hlines!(a, 0.5); vlines!(a, 1); hspan!(a, 0, 1); vspan!(a, 0.0, 1.0); ablines!(a, 0, 1)),
        :text => a -> (text!(a, 1, 1; text = "a"); text!(a, p[1:2]; text = ["a", "b"], align = (:center, :bottom), fontsize = 12); text!(a, 1.0, 2.0; text = L"x^2")),
        :poly => a -> (poly!(a, p; color = :green, strokewidth = 1); poly!(a, Rect(0, 0, 1, 1)); poly!(a, Circle(Point2f(0, 0), 1.0f0))),
        :arrows => a -> arrows2d!(a, x, y, y, y),
        :series => a -> series!(a, z[1:3, :]),
        :pie => a -> pie!(a, x[2:5]),
        :spy => a -> spy!(a, z),
        :hexbin => a -> hexbin!(a, x, y),
        :streamplot => a -> streamplot!(a, q -> Point2f(q[2], -q[1]), -2 .. 2, -2 .. 2),
        :tri => a -> (tricontourf!(a, x, y, y); triplot!(a, x, y); voronoiplot!(a, x, y)),
        :ecdf => a -> ecdfplot!(a, y),
        :qq => a -> (qqplot!(a, y, y); qqnorm!(a, y)),
        :crossbar => a -> crossbar!(a, 1:5, x[1:5], x[1:5] .- 1, x[1:5] .+ 1),
        :rainclouds => a -> rainclouds!(a, repeat(["a", "b"], 25), y),
        :annotation => a -> (annotation!(a, 1, 1; text = "a"); bracket!(a, 0, 0, 1, 1; text = "b"); tooltip!(a, 1, 1, "t")),
        :function => a -> lines!(a, 0 .. 3, t -> t^2),
        :waterfall => a -> waterfall!(a, y[1:5]),
    ]
end

"The common plots with every kind of coordinate array that scripts pass."
function mixed_types()
    n = 20
    axes = Any[collect(1.0:n), collect(1:n), collect(Float32, 1:n), 1:n, 1.0:1.0:n, LinRange(1, n, n)]
    colors = repeat([:red, :blue], 10)
    out = Pair{Symbol, Any}[]
    for (i, x) in enumerate(axes), y in (i < 4 ? axes : axes[1:2])
        push!(out, :mixed => a -> (lines!(a, x, y); scatter!(a, x, y); scatter!(a, x, y; color = colors, markersize = collect(1.0:n)); scatterlines!(a, x, y)))
    end
    for x in axes
        push!(out, :mixed_stats => a -> (barplot!(a, x, x); stem!(a, x, x); stairs!(a, x, x); band!(a, x, x, x); density!(a, collect(Float64, x); direction = :y); hist!(a, collect(x))))
        push!(
            out, :mixed_grid => function (a)
                for z in (rand(n, n), rand(Float32, n, n))
                    heatmap!(a, x, x, z); contour!(a, x, x, z; color = :black); contourf!(a, x, x, z)
                end
                return
            end
        )
    end
    push!(
        out, :mixed_bars => a -> (
            barplot!(a, [1, 1, 2, 2], [1, 2, 3, 4]; stack = [1, 2, 1, 2], color = [1, 2, 1, 2]);
            barplot!(a, [1, 1, 2, 2], [1.0, 2.0, 3.0, 4.0]; dodge = [1, 2, 1, 2], color = [:red, :blue, :red, :blue])
        )
    )
    push!(out, :mixed_rules => a -> (hlines!(a, [1, 2]); vlines!(a, [1, 2]; linestyle = :dash); hlines!(a, [1.0, 2.0]; color = [:red, :blue]); errorbars!(a, 1:n, 1:n, fill(0.5, n)); text!(a, 1:2, 1:2; text = ["a", "b"])))
    push!(out, :mixed_intervals => a -> (heatmap!(a, 0 .. 1, 0 .. 1, rand(n, n)); image!(a, 0 .. 1, 0 .. 1, rand(n, n)); contour!(a, 0 .. 1, 0 .. 1, rand(n, n)); heatmap!(a, rand(1:5, n, n)); image!(a, [RGBf(0, 0, 0) for _ in 1:n, _ in 1:n])))
    return out
end

function plots_3d(T)
    x = collect(T, range(-2, 2, 20))
    z = T[sin(i) * cos(j) for i in x, j in x]
    p = [Point3f(a, sin(a), cos(a)) for a in x]
    v = T[i * j * k for i in x, j in x, k in x]
    return [
        :lines3 => a -> (lines!(a, x, x, x; color = x); lines!(a, p; color = :red); lines!(a, x, x, zeros(T, 20); linewidth = 2)),
        :scatter3 => a -> (scatter!(a, x, x, x; markersize = 5); scatter!(a, p; color = :blue)),
        :surface => a -> (surface!(a, x, x, z; colormap = :viridis); wireframe!(a, x, x, z; color = (:black, 0.2))),
        :meshscatter => a -> (meshscatter!(a, p; markersize = 0.1, color = x); meshscatter!(a, x, x, x)),
        :mesh => a -> (mesh!(a, Sphere(Point3f(0, 0, 0), 1.0f0); color = :gray); mesh!(a, Rect3f(Vec3f(0, 0, 0), Vec3f(1, 1, 1)); color = (:red, 0.5), transparency = true)),
        :volume => a -> (volume!(a, v); contour!(a, v; levels = 3)),
        :contour3d => a -> contour3d!(a, x, x, z),
        :arrows3 => a -> arrows3d!(a, p, p),
        :voxels => a -> voxels!(a, v),
        :segments3 => a -> linesegments!(a, p),
        :text3 => a -> text!(a, p[1:2]; text = ["a", "b"]),
    ]
end

function blocks(out)
    f = Figure(; size = (900, 700), fontsize = 14, backgroundcolor = :white, figure_padding = 10)
    x = collect(0:0.1:10)
    a = Axis(
        f[1, 1]; title = "t", subtitle = "s", xlabel = "x", ylabel = L"y^2", xscale = identity, yscale = log10,
        limits = (0, 10, 1.0e-2, 10), xticks = 0:2:10, xtickformat = v -> string.(v), aspect = 1, xgridvisible = false
    )
    l1 = lines!(a, x, x .+ 1; label = "a")
    s1 = scatter!(a, x, x .+ 2; label = "b")
    axislegend(a; position = :rb)
    Legend(f[1, 2], a, "title"; framevisible = false)
    Legend(f[1, 3], [l1, s1], ["a", "b"])
    h = heatmap(f[2, 1], x, x, rand(101, 101))
    Colorbar(f[2, 2], h.plot; label = "c")
    Colorbar(f[2, 3]; limits = (0, 1), colormap = :viridis, vertical = false)
    Label(f[0, :], "super"; fontsize = 20, tellwidth = false)
    g = f[3, 1:2] = GridLayout()
    s = Slider(g[1, 1]; range = 0:0.1:10, startvalue = 3)
    on(v -> nothing, s.value)
    set_close_to!(s, 5)
    IntervalSlider(g[1, 2]; range = 0:10, startvalues = (2, 5))
    SliderGrid(g[2, 1], (label = "a", range = 0:10, format = "{:.1f}", startvalue = 2))
    b = Button(g[2, 2]; label = "go")
    on(v -> nothing, b.clicks)
    Toggle(g[3, 1]; active = true)
    Checkbox(g[3, 2])
    m = Menu(g[4, 1]; options = ["a", "b"], default = "a")
    on(v -> nothing, m.selection)
    Textbox(g[4, 2]; placeholder = "x")
    Box(g[5, 1]; color = :gray)
    p = PolarAxis(f[3, 3]; title = "polar")
    lines!(p, x, x)
    a2 = Axis(f[2, 4]; yaxisposition = :right)
    linkxaxes!(a, a2)
    hidedecorations!(a2; grid = false)
    hidespines!(a2, :t, :r)
    xlims!(a2, 0, 1); ylims!(a2, 0.0, 1.0); limits!(a2, 0, 1, 0, 1); autolimits!(a2); reset_limits!(a2)
    colsize!(f.layout, 1, Relative(0.4)); rowsize!(f.layout, 1, Auto(1.0)); colgap!(f.layout, 5); rowgap!(f.layout, 5)
    resize_to_layout!(f)
    a.title = "u"
    a.xlabel[]
    on(e -> Consume(false), events(f).mousebutton)
    on(e -> nothing, events(f).keyboardbutton)
    on(e -> nothing, events(f).mouseposition)
    save(joinpath(out, "ws_blocks.png"), f)
    return f
end

function standalone(T)
    x = collect(T, range(0, 10, 50))
    fig, ax, pl = lines(x, T.(sin.(x)); color = :red, axis = (title = "a", xlabel = "x"), figure = (size = (600, 400),), label = "l")
    for f in (
            () -> scatter(x, x), () -> scatter(1:50, x), () -> lines(1:50, x), () -> lines(x), () -> heatmap(x * x'),
            () -> surface(x, x, x * x'), () -> hist(x), () -> barplot(1:50, x), () -> contourf(x, x, x * x'),
            () -> lines(x, x, x), () -> scatter(x, x, x), () -> surface(x, x, x * x'; axis = (type = Axis3, azimuth = 0.5)), () -> scatterlines(x, x),
            () -> lines(0 .. 3, sin), () -> mesh(Sphere(Point3f(0, 0, 0), 1.0f0)),
        )
        f()
    end
    return fig
end

function updates(out)
    x = collect(0:0.1:10)
    k = Observable(1.0)
    y = @lift sin.($k .* x)
    f, a, l = lines(x, y)
    pts = Observable(Point2f[(1, 2)])
    scatter!(a, pts; color = :red)
    pts[] = push!(pts[], Point2f(2, 2))
    pts3 = Observable(Point3f[(1, 2, 3), (2, 2, 2)])
    lines(f[1, 2], pts3)
    pts3[] = Point3f[(1, 2, 3), (2, 2, 2), (3, 3, 3)]
    t = Observable("a")
    a.title = "b"
    Label(f[2, 1], t)
    t[] = "c"
    record(f, joinpath(out, "ws.mp4"), 1:3) do i
        k[] = i
    end
    h = heatmap(f[2, 2], rand(5, 5))
    h.plot.colorrange = (0, 1)
    empty!(a)
    f.scene
    return f
end

const DEMO_SOURCE = "the recipe in the module DemoRecipe"
function demo_recipe()
    R = Makie.MS.RecipeStub(Demo, :WsDemo, DEMO_SOURCE, :wsdemo)
    f, a, p = R([1.0, 2.0], [1.0, 2.0]; color = :red)
    p.color = :green
    axislegend(a, [p], ["demo"])
    return f
end
Makie.legendelements(p::Demo, legend) = Makie.legendelements(p.plots[1], legend)
function Makie.plot!(p::Demo)
    lines!(p, p.xs, p.ys; color = p.color)
    p.show[] && scatter!(p, [0.0], [0.0]; color = :orange, markersize = 20)
    return p
end

struct Track
    t::Vector{Float64}
    u::Vector{Float64}
end
Makie.convert_arguments(::Type{<:Lines}, a::Track; scale = 1) = [Makie.PlotSpec(:Lines, Point2f.(a.t, scale .* a.u); label = "u")]
Makie.plottype(::Track) = Lines
Makie.used_attributes(::Type{<:Plot}, ::Track) = (:scale,)
Makie.convert_arguments(::PointBased, a::Vector{Track}) = ([Point2f(b.t[1], b.u[1]) for b in a],)
"Arguments of a type that only the session knows."
function custom_types()
    a = Track([1.0, 2.0], [1.0, 2.0])
    f, ax, p = plot(a; scale = 2)
    axislegend(ax)
    lines!(ax, a)
    scatter!(ax, [a, a])
    return f
end

function themes()
    for t in (theme_dark(), theme_latexfonts(), theme_minimal())
        with_theme(() -> lines(1:3, 1:3), t)
    end
    set_theme!(; fontsize = 12)
    update_theme!(; fontsize = 13)
    set_theme!()
    return nothing
end

"Render and save everything in both back ends."
function run(out)
    GLMakie.activate!(; visible = false)
    gl(f) = save(joinpath(out, "ws.png"), f)
    for (T, dim) in ((Float64, 2), (Float32, 2), (Float64, 3), (Float32, 3))
        for (name, add!) in (dim == 2 ? plots_2d(T) : plots_3d(T))
            try_step(name) do
                f = Figure()
                add!(dim == 2 ? Axis(f[1, 1]) : Axis3(f[1, 1]; title = "3d"))
                gl(f)
                T === Float64 || return
                dim == 3 && (g = Figure(); add!(LScene(g[1, 1])); gl(g))
            end
        end
    end
    for (name, add!) in mixed_types()
        try_step(name) do
            f = Figure()
            add!(Axis(f[1, 1]))
            gl(f)
        end
    end
    try_step(:mixed_figures) do
        x = LinRange(0, 1, 20)
        for c in (contourf(x, x, rand(20, 20)), heatmap(x, x, rand(20, 20)), contour(x, x, rand(20, 20)), surface(x, x, rand(20, 20)), hexbin(rand(50), rand(50)))
            _, _, p = c
            Colorbar(c.figure[1, 2], p; label = "c")
            gl(c)
        end
        f = Figure()
        Label(f[1, 1, TopLeft()], "A"; font = :bold, fontsize = 26, padding = (0, 5, 5, 0), halign = :right)
        p = PolarAxis(f[1, 1])
        heatmap!(p, 0 .. 2pi, 0 .. 1, rand(20, 20))
        gl(f)
    end
    for s in (
            () -> gl(blocks(out)), () -> gl(standalone(Float64)), () -> gl(standalone(Float32)), () -> gl(updates(out)), () -> gl(demo_recipe()), () -> gl(custom_types()), themes,
            () -> close(display(lines(1:3, 1:3); visible = false)),
        )
        try_step(s, s)
    end
    CM.activate!()
    for (name, add!) in plots_2d(Float64)
        try_step(name) do
            f = Figure()
            add!(Axis(f[1, 1]))
            save(joinpath(out, "ws.png"), f)
            save(joinpath(out, "ws.pdf"), f)
        end
    end
    try_step(:cairo_blocks) do
        f = blocks(out)
        foreach(e -> save(joinpath(out, "ws." * e), f), ("pdf", "svg", "png"))
    end
    return nothing
end

"A short version that fills what a precompile cache cannot hold: OpenGL state and fonts."
function warmup(out)
    GLMakie.activate!(; visible = false)
    try_step(:warmup) do
        save(joinpath(out, "ws.png"), blocks(out))
        save(joinpath(out, "ws.png"), standalone(Float64))
        f = Figure()
        for (_, add!) in plots_3d(Float64)
            add!(Axis3(f[1, 1]))
        end
        save(joinpath(out, "ws.png"), f)
        close(display(lines(1:3, 1:3); visible = false))
    end
    CM.activate!()
    try_step(() -> save(joinpath(out, "ws.pdf"), blocks(out)), :warmup_cairo)
    return nothing
end

end
