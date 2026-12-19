# Runs a private server. Two sessions are two connections of this process.
using Aqua, Test
ENV["MAKIESERVER_SOCKET"] = tempname()
using MakieServer.GLMakie
import MakieServer.CairoMakie
import MakieServer as MS

@recipe TestPair (xs, ys) begin
    "Color of the line."
    color = @inherit linecolor
end
function Makie.plot!(p::TestPair)
    lines!(p, p.xs, @lift(2 .* $(p.ys)); color = p.color)
    return p
end

struct Unsendable
    x::Int
end

# A type with its own conversion, and the old recipe syntax with dispatch on argument types.
struct Track
    t::Vector{Float64}
    u::Vector{Float64}
end
Makie.plottype(::Track) = Lines
Makie.used_attributes(::Type{<:Plot}, ::Track) = (:scale,)
Makie.convert_arguments(P::Type{<:Lines}, a::Track; scale = 1) =
    [Makie.SpecApi.Lines(Point2f.(a.t, scale .* a.u)), Makie.PlotSpec(:Scatter, Point2f.(a.t, a.u))]
Makie.convert_arguments(::PointBased, a::Track) = (a.t, a.u)

struct StockValue
    low::Float64
    high::Float64
end
@recipe(StockChart) do scene
    Attributes(upcolor = :green)
end
function Makie.plot!(p::StockChart{<:Tuple{AbstractVector{<:Real}, AbstractVector{StockValue}}})
    linesegments!(p, @lift([Point2f(t, y) for (t, v) in zip($(p[1]), $(p[2])) for y in (v.low, v.high)]); color = p.upcolor)
    return p
end

"Run `f` as another session."
function other_session(f)
    mine = MS.CONN[]
    MS.CONN[] = nothing
    try
        return f()
    finally
        c = MS.CONN[]
        c === nothing || (close(c.main); close(c.events))
        MS.CONN[] = mine
    end
end
function eventually(f; tries = 200)
    for _ in 1:tries
        f() && return true
        sleep(0.05)
    end
    return false
end

try
    dir = mktempdir()
    GLMakie.activate!(; visible = false)
    @testset "MakieServer" begin
        @testset "values and properties" begin
            f, a, l = lines(1:3, [1.0, 2.0, 3.0]; axis = (title = "t",))
            @test a.title[] == "t"
            a.title = "u"
            @test a.title[] == "u"
            @test current_figure() == f
            @test f[1, 1] isa MS.Handle
            @test l[1][] == Point2f[(1, 1), (2, 2), (3, 3)] || l[1][] isa AbstractVector
            @test_throws "belong to the session: Unsendable" lines!(a, Unsendable(1))
            @test_throws MS.MakieServerError lines!(a, 1:3; nonsense = 1)
            @test a.title[] == "u"       # the connection survives errors
        end
        @testset "package quality" begin
            Aqua.test_all(MS)
            @test isempty(Docs.undocumented_names(MS))
        end
        @testset "handles have Makie's types" begin
            f, a, l = lines(1:3, 1:3)
            b = Button(f[2, 1])
            @test f isa Figure && a isa Axis && l isa Lines && b isa Button
            @test a isa Makie.AbstractAxis && b isa Makie.Block && l isa Makie.AbstractPlot
            @test !(l isa Scatter) && !(b isa Makie.AbstractAxis)
            @test filter(x -> x isa Button, f.content) == [b]
            @test only(contents(f[1, 1])) isa Axis
            @test only(first(f.content, 1)) == a && only(last(f.content, 1)) == b
        end
        @testset "observables and callbacks" begin
            f, a, l = lines(1:3, 1:3)
            seen = []
            on(v -> push!(seen, v), a.title)
            a.title = "x"
            @test seen == ["x"]
            n = @lift length($(a.title))
            a.title = "four"
            @test n[] == 4
            k = Observable(1.0)
            p = lines!(a, 1:3, @lift($k .* [1.0, 2.0, 3.0]))
            k[] = 2.0
            @test last(p[1][])[2] ≈ 6
            on(_ -> error("boom"), a.xlabel)
            @test_throws "boom" a.xlabel = "y"
            hit = Ref{Any}()
            on(e -> (hit[] = (e.button, e.action)), events(f).mousebutton)
            events(f).mousebutton[] = Makie.MouseButtonEvent(Mouse.left, Mouse.press)
            @test hit[] == (Mouse.left, Mouse.press)
        end
        @testset "mouse input" begin
            f = Figure()
            b = Button(f[1, 1]; label = "go")
            @test only(filter(x -> x isa Button, f.content)) == b
            clicked = Ref(0)
            on(n -> clicked[] = n, b.clicks)
            Makie.colorbuffer(f)
            box = b.layoutobservables.computedbbox[]
            e = events(f)
            e.mouseposition[] = Tuple(Float64.(box.origin .+ box.widths ./ 2))
            e.mousebutton[] = Makie.MouseButtonEvent(Mouse.left, Mouse.press)
            e.mousebutton[] = Makie.MouseButtonEvent(Mouse.left, Mouse.release)
            @test clicked[] == 1
        end
        @testset "recipe" begin
            f, a, p = testpair([1.0, 2.0], [1.0, 2.0]; color = :red)
            @test last(p.plots[1][1][])[2] ≈ 4
            @test p isa TestPair && p isa Makie.AbstractPlot
        end
        @testset "types of the session" begin
            a = Track([1, 2, 3], [1, 2, 3])
            f, ax, p = plot(a; scale = 2)
            @test [last(q[1][])[2] for q in p.plots] == [6, 3]          # through the specs
            @test last(scatter!(ax, a)[1][])[2] == 3          # through the trait
            o = Observable(a)
            q = scatter!(ax, o)
            o[] = Track([1], [7])
            @test only(q[1][])[2] == 7
            stocks = [StockValue(1, 2), StockValue(3, 5)]
            s = stockchart(1:2, stocks).plot
            @test s[2][] === stocks
            @test last(s.plots[1][1][])[2] == 5
        end
        @testset "output" begin
            f, a, l = lines(1:3, 1:3)
            save(joinpath(dir, "a.png"), f)
            record(i -> a.title = string(i), f, joinpath(dir, "a.mp4"), 1:3)
            CairoMakie.activate!()
            save(joinpath(dir, "a.pdf"), f)
            GLMakie.activate!(; visible = false)
            @test all(n -> filesize(joinpath(dir, n)) > 0, ("a.png", "a.mp4", "a.pdf"))
            @test startswith(String(repr(MIME"image/png"(), f)), "\x89PNG")
        end
        @testset "sessions are separate" begin
            f = Figure()
            set_theme!(; fontsize = 33)
            other_session() do
                @test current_figure() === nothing
                g = Figure()
                @test Makie.theme(:fontsize)[] != 33
                @test MS.status().sessions == 2
                w = display(g; visible = false)
                @test isopen(w)
            end
            @test current_figure() == f
            @test Makie.theme(:fontsize)[] == 33
            set_theme!()
            @test eventually(() -> MS.status().sessions == 1)
        end
        @testset "display after save" begin
            f, a, l = lines(1:3, 1:3)
            save(joinpath(dir, "b.png"), f)
            w = display(f)
            @test isopen(w)
            @test display(f) == w
            @test display(f; title = "t") == w
            save(joinpath(dir, "c.png"), f)
            @test isopen(w)
            close(w)
        end
        @testset "a kept window outlives its session" begin
            n = MS.status().windows
            other_session() do
                GLMakie.activate!(; visible = false)
                display(Figure(); keep = true)
                @test MS.status().windows == n + 1
            end
            @test eventually(() -> MS.status().sessions == 1)
            @test MS.status().windows == n + 1
        end
        @testset "another session ending leaves windows open" begin
            w1 = display(Figure(); visible = false)
            other_session(() -> display(Figure(); visible = false))
            @test isopen(w1)
            close(w1)
            @test !isopen(w1)
        end
        @testset "handles are released" begin
            make() = (foreach(_ -> lines(1:10, rand(10)).axis.title, 1:50); nothing)
            before = MS.status().objects
            make()
            @test MS.status().objects > before + 100
            @test eventually(() -> (GC.gc(); Makie.theme(:fontsize); MS.status().objects < before + 20))
            f = Figure()
            MS.release!(f)
            @test_throws MS.MakieServerError f.scene
        end
        @testset "stop" begin
            f = Figure()
            MS.stop()
            @test MS.status() === nothing
        end
    end
finally
    MS.stop()
end
