# Same script for both back ends: BACKEND=vanilla|client. Checks features, writes PNGs to OUT.
const CLIENT = ENV["BACKEND"] == "client"
CLIENT ? (@eval using MakieServer.GLMakie) : (@eval using GLMakie)
GLMakie.activate!(visible = false)
out(n) = joinpath(ENV["OUT"], ENV["BACKEND"] * "_" * n * ".png")
check(n, f) = try
    r = f(); println(rpad(n, 28), r === false ? "FAIL" : "ok")
catch e
    println(rpad(n, 28), "ERROR ", first(sprint(showerror, e), 600))
end
x = collect(0:0.05:10)

check("lines", () -> (f = lines(x, sin.(x); color = :red).figure; save(out("lines"), f); true))
check(
    "layout/legend/colorbar", function ()
        f = Figure(size = (900, 600))
        a = Axis(f[1, 1]; title = "t", xlabel = L"\alpha")
        lines!(a, x, sin.(x); label = "sin"); scatter!(a, x, cos.(x); label = "cos", markersize = 5)
        axislegend(a)
        h = heatmap(f[1, 2], x, x, [sin(i) * cos(j) for i in x, j in x]; colormap = :viridis)
        Colorbar(f[1, 3], h.plot)
        surface(f[2, 1:2], x, x, [sin(i) * cos(j) for i in x, j in x]; axis = (type = Axis3,))
        return save(out("layout"), f)
    end
)
check(
    "observable + @lift", function ()
        k = Observable(1.0)
        y = @lift sin.($k .* x)
        f, a, l = lines(x, y)
        k[] = 3.0
        return save(out("obs"), f)
    end
)
check(
    "tickformat closure", function ()
        f, a, l = lines(x, x; axis = (xtickformat = v -> ["<$(round(Int, i))>" for i in v],))
        return save(out("ticks"), f)
    end
)
check("function plot", () -> save(out("fun"), lines(0 .. 3, t -> t^2).figure))
struct Orbit
    a::Float64; e::Float64
end
@recipe OrbitPlot (xs, ys) begin
    color = :blue
    peri = true
end
function Makie.plot!(p::OrbitPlot)
    lines!(p, p.xs, p.ys; color = p.color)
    p.peri[] && scatter!(p, [0.0], [0.0]; color = :orange, markersize = 20)
    return p
end
check(
    "recipe", function ()
        t = 0:0.01:2pi
        f, a, p = orbitplot(collect(cos.(t)), collect(sin.(t)); color = :green)
        p.color = :purple
        return save(out("recipe"), f)
    end
)
check(
    "mouse callback", function ()
        f, a, l = lines(x, x)
        hits = Ref(0)
        on(e -> (hits[] += 1; nothing), events(f).mouseposition)
        events(f).mouseposition[] = (100.0, 100.0)
        return hits[] == 1
    end
)
check(
    "slider callback", function ()
        f = Figure(); s = Slider(f[1, 1]; range = 0:10, startvalue = 2)
        got = Ref(0); on(v -> (got[] = v), s.value)
        set_close_to!(s, 7)
        return got[] == 7
    end
)
if CLIENT
    n = 10^6; X = collect(range(0, 1, n)); Y = Observable(rand(n))
    lines(X, Y); Z = rand(n); Y[] = Z
    println("1e6-point observable update: ", round(1.0e3 * minimum(@elapsed(Y[] = Z) for _ in 1:10); digits = 1), " ms")
    h = Figure(); println("property round trip: ", round(1.0e6 * minimum(@elapsed(h.scene) for _ in 1:2000); digits = 0), " us")
end
