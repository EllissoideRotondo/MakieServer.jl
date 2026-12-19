# Gallery-style scripts that the server workload does not contain.
const t0 = time_ns()
ENV["BACKEND"] == "client" ? (@eval using MakieServer.GLMakie) : (@eval using GLMakie)
GLMakie.activate!(visible = false)
out(n) = joinpath(ENV["OUT"], ENV["BACKEND"] * "_u_" * n * ".png")
function step(f, n)
    t = @elapsed try
        save(out(n), f())
    catch e
        println(n, " ERROR ", first(sprint(showerror, e), 900))
    end
    return println("TIME ", n, " ", round(t; digits = 3))
end
step("lorenz") do
    p = Point3f[(1, 1, 1)]
    for _ in 1:5000
        x, y, z = p[end]
        push!(p, p[end] + 0.01f0 * Vec3f(10(y - x), x * (28 - z) - y, x * y - 8z / 3))
    end
    f = Figure(); a = Axis3(f[1, 1]; protrusions = (0, 0, 0, 0), viewmode = :fit, azimuth = 1.2)
    lines!(a, p; color = 1:length(p), colormap = :inferno, transparency = true); hidedecorations!(a); f
end
step("orbit3d") do
    t = range(0, 2pi, 400)
    f = Figure(size = (1000, 700)); ls = LScene(f[1, 1]; show_axis = false)
    mesh!(ls, Sphere(Point3f(0), 0.3f0); color = :royalblue)
    for i in 1:6
        lines!(ls, cos.(t), sin.(t) .* cosd(15i), sin.(t) .* sind(15i); label = "i=$(15i)", color = Makie.wong_colors()[i])
    end
    a = Axis(f[1, 2]; yscale = log10, xlabel = L"t\;[\mathrm{s}]", ylabel = "err"); lines!(a, t[2:end], exp.(-t[2:end]); linestyle = :dot)
    colsize!(f.layout, 1, Relative(2 / 3)); f
end
step("dashboard") do
    f = Figure(size = (1200, 800), backgroundcolor = RGBf(0.98, 0.98, 0.98))
    ga = f[1, 1] = GridLayout(); gb = f[1, 2] = GridLayout()
    ax = Axis(ga[2, 1]); top = Axis(ga[1, 1]); right = Axis(ga[2, 2]); linkyaxes!(ax, right); linkxaxes!(ax, top)
    for (k, c) in zip(1:3, [:red, :green, :blue])
        d = [sin(13i * k) for i in 1:80]; e = [cos(7i + k) for i in 1:80]
        scatter!(ax, d, e; color = (c, 0.6), label = "g$k"); density!(top, d; color = (c, 0.3)); density!(right, e; direction = :y, color = (c, 0.3))
    end
    Legend(ga[1, 2], ax); hidedecorations!(top; grid = false); colgap!(ga, 10)
    xs = LinRange(0.5, 6, 50); ys = LinRange(0.5, 6, 50); d = [cos(x^1.5) * ys[4] / y for x in xs, y in ys]
    a2, hm = contourf(gb[1, 1], xs, ys, d; levels = 8); contour!(a2, xs, ys, d; color = :black, levels = 5); Colorbar(gb[1, 2], hm)
    Label(ga[1, 1, TopLeft()], "A"; font = :bold, fontsize = 26, padding = (0, 5, 5, 0)); f
end
step("int_float32_mix") do
    f, a, p = scatter(1:20, rand(Float32, 20) .* 0; marker = :utriangle, markersize = rand(20) .* 0 .+ 9, color = repeat([:red, :blue], 10))
    lines!(a, Float32.(1:20), (1:20) .^ 2); vlines!(a, [3, 5]; linestyle = :dash); xlims!(a, 0, 25); f
end
step("barstack") do
    barplot([1, 1, 2, 2], [1, 2, 3, 4]; stack = [1, 2, 1, 2], color = [1, 2, 1, 2], axis = (xticks = (1:2, ["a", "b"]), title = "bars")).figure
end
step("polar_streams") do
    f = Figure(); p = PolarAxis(f[1, 1]); heatmap!(p, 0 .. 2pi, 0 .. 1, [sin(i / 5) for i in 1:40, j in 1:20])
    a = Axis(f[1, 2]); streamplot!(a, q -> Point2f(-q[1], 2q[2]), -1 .. 1, -1 .. 1; colormap = :magma); f
end
println("TOTAL ", round((time_ns() - t0) / 1.0e9; digits = 2))
