# Gallery-style scripts that the server workload does not contain.
const t0 = time_ns()
ENV["BACKEND"] == "client" ? (@eval using MakieServer.GLMakie) : (@eval using GLMakie)
GLMakie.activate!(visible = false)
out(n) = joinpath(ENV["OUT"], ENV["BACKEND"] * "_v_" * n * ".png")
function step(f, n)
    t = @elapsed try
        save(out(n), f())
    catch e
        println(n, " ERROR ", first(sprint(showerror, e), 900))
    end
    return println("TIME ", n, " ", round(t; digits = 3))
end
step("phase") do
    f = Figure(size = (900, 400)); a = Axis(f[1, 1]; title = "Duffing", xticks = -2:1:2, xminorticksvisible = true)
    xs = range(-2, 2, 21)
    arrows2d!(a, [Point2f(x, y) for x in xs for y in xs], [0.1f0 * Vec2f(y, x - x^3) for x in xs for y in xs]; color = :gray)
    for e in (0.1, 0.5)
        q = range(-1.5, 1.5, 300); v = [sqrt(max(0, 2e + s^2 - s^4 / 2)) for s in q]
        lines!(a, q, v; linewidth = 3, label = "E=$e"); lines!(a, q, -v; linewidth = 3, color = :black)
    end
    axislegend(a; position = :lt, nbanks = 2); b = Axis(f[1, 2]; xreversed = true, yscale = sqrt); stairs!(b, 1:10, (1:10) .^ 2; step = :center); f
end
step("stats") do
    f = Figure(); g = repeat(1:3, inner = 40); y = [sin(37i) + g[i] for i in 1:120]
    boxplot!(Axis(f[1, 1]), g, y; color = g, show_notch = true); violin!(Axis(f[1, 2]), g, y; side = :left, color = (:teal, 0.4))
    hist!(Axis(f[2, 1]), y; bins = 15, normalization = :probability, strokewidth = 1, color = :values); ecdfplot!(Axis(f[2, 2]), y; color = :red); f
end
step("trajectory3d") do
    t = range(0, 20, 600); P = [Point3f(cos(s) * (1 + s / 20), sin(s) * (1 + s / 20), s / 10) for s in t]
    f = Figure(); a = Axis3(f[1, 1]; aspect = :data, xlabel = "x [km]", perspectiveness = 0.5, elevation = 0.4)
    lines!(a, P; color = collect(t), colormap = :turbo, linewidth = 2); scatter!(a, [P[1], P[end]]; color = [:green, :red], markersize = 15)
    text!(a, P[end]; text = "end"); Colorbar(f[1, 2]; limits = (0, 20), colormap = :turbo, label = "t"); f
end
step("image_mesh") do
    f = Figure(); image!(Axis(f[1, 1]; aspect = DataAspect()), [RGBf(i / 30, j / 30, 0.5) for i in 1:30, j in 1:30]; interpolate = false)
    a = Axis3(f[1, 2]); x = LinRange(-3, 3, 40); surface!(a, x, x, [exp(-(i^2 + j^2)) for i in x, j in x]; colormap = :deep, colorrange = (0, 1), shading = NoShading)
    meshscatter!(a, Point3f[(0, 0, 1.5), (1, 1, 1)]; markersize = 0.3, color = [1, 2]); f
end
step("timeseries") do
    with_theme(theme_light()) do
        f = Figure(); a = Axis(f[1, 1]; xlabel = "n"); b = Axis(f[1, 1]; yaxisposition = :right, ylabel = "r"); hidexdecorations!(b)
        n = 0:200; lines!(a, n, cumsum(sin.(n ./ 9)); color = Cycled(2)); scatter!(b, n[1:10:end], n[1:10:end] .^ 2; marker = '★', markersize = 14)
        band!(a, n, fill(-2, 201), fill(3, 201); color = (:orange, 0.2)); vspan!(a, 50, 80; color = (:red, 0.1)); f
    end
end
println("TOTAL ", round((time_ns() - t0) / 1.0e9; digits = 2))
