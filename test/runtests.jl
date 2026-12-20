# Runs a private server. Two sessions are two connections of this process.
using Aqua, Test
import ColorTypes, Colors, GeometryBasics as GB, Serialization, StaticArraysCore
using FileWatching.Pidfile: mkpidlock
using Colors: @colorant_str        # must not clash with the name that GLMakie exports
ENV["MAKIESERVER_SOCKET"] = tempname()
using MakieServer.GLMakie
import MakieServer.CairoMakie
import MakieServer as MS
pushfirst!(LOAD_PATH, joinpath(@__DIR__, "RecipePackage"))
import RecipePackage, TOML
popfirst!(LOAD_PATH)

@recipe TestPair (xs, ys) begin
    "Color of the line."
    color = @inherit linecolor
end
function Makie.plot!(p::TestPair)
    lines!(p, p.xs, @lift(2 .* $(p.ys)); color = p.color)
    return p
end

# The methods that a package can add for the plots and the arguments of its recipe.
@recipe Doubled (xs,) begin end
Makie.plot!(p::Doubled) = (lines!(p, p.xs); scatter!(p, p.xs); p)
Makie.convert_arguments(::Type{<:Doubled}, x::AbstractVector{<:Real}) = (Point2f.(x, 2 .* x),)
Makie.legendelements(p::Doubled, legend) = Makie.legendelements(p.plots[1], legend)
Makie.boundingbox(::Doubled, space::Symbol = :data) = Rect3d(Point3d(0, 0, 0), Vec3d(50, 50, 0))
Makie.preferred_axis_type(::Doubled) = Axis3
@recipe Marked (points,) begin end
Makie.conversion_trait(::Type{<:Marked}) = PointBased()
Makie.plot!(p::Marked) = (scatter!(p, p.points); p)

struct Unsendable
    x::Int
end

# A value whose serialization fails, as an interrupt at that point does.
struct Unserializable end
MS.plain(::Type{Unserializable}) = true
Serialization.serialize(::Serialization.AbstractSerializer, ::Unserializable) = error("not serializable")

# A type that the server does not have, so that it cannot read a message with such a value.
struct Unreadable end
MS.plain(::Type{Unreadable}) = true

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
    @test Makie.current_default_theme()[:GLMakie][:visible][]        # windows show unless the script hides them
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
        @testset "points are values" begin
            p = Point2f(1, 2)
            @test p .+ 1 === Point2f(2, 3) && Vec2f(1, 2) .* p === Point2f(1, 4)
            @test p .* [1 2] == [1 2; 2 4]
            @test string.(p) == ["1.0", "2.0"]
            @test isnan(Point2f(NaN, 1)) && !isfinite(Point2f(Inf, 1))
            @test rand(Point2f, 3) isa Vector{Point2f} && randn(Vec3f) isa Vec3f
        end
        @testset "package quality" begin
            Aqua.test_all(MS)
            @test isempty(Docs.undocumented_names(MS))
        end
        @testset "server environment follows the dependencies" begin
            ready = tempname()
            @test !MS.installed(ready)
            touch(ready)
            @test MS.installed(ready)
            run(`touch -d @0 $ready`)
            @test !MS.installed(ready)
        end

        @testset "a relative socket path is made absolute" begin
            withenv("MAKIESERVER_SOCKET" => "relative.sock") do
                @test MS.socket_path() == joinpath(pwd(), "relative.sock")
            end
        end
        @testset "one server per path" begin
            path = tempname()
            lock = mkpidlock(path * ".lock")        # another process is about to listen
            late = @async MS.claim(path)
            yield()
            server = MS.listen_at(path)
            close(lock)
            @test fetch(late) === nothing
            io = MS.try_connect(path)
            @test io !== nothing
            close(io)
            close(server)
            server = MS.claim(path)                 # nobody listens
            @test server !== nothing
            close(server)
            MS.remove_path(path)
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
            square = @lift($k * $k)
            runs = Ref(0)
            on(_ -> runs[] += 1, square)
            k[] = 3.0
            @test (square[], runs[]) == (9.0, 1)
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
        @testset "observables of the server" begin
            f, a, l = lines(1:3, 1:3)
            slider = Slider(f[2, 1]; range = 1:10)
            twice = map(x -> 2x, slider.value)
            sum = map(+, Observable(100), slider.value)
            mapped, linked = Observable(0), Observable(0)
            map!(x -> 3x, mapped, slider.value)
            connect!(linked, slider.value)
            seen = Int[]
            see(x) = push!(seen, x)
            first_listener = on(see, slider.value)
            slider.value[] = 5
            @test (twice[], sum[], mapped[], linked[]) == (10, 105, 15, 5)
            @test off(first_listener)
            slider.value[] = 6
            on(see, slider.value)
            slider.value[] = 7
            @test off(slider.value, see) && !off(slider.value, see)
            slider.value[] = 8
            @test seen == [5, 7]
            local_first, third = Observable(100), Observable(0)
            calls = Ref(0)
            onany((_, _) -> calls[] += 1, local_first, slider.value)
            map!(+, third, local_first, local_first, slider.value)
            slider.value[] = 9
            @test (calls[], third[]) == (1, 209)
        end
        @testset "the server changes an observable of the session" begin
            color = Observable{Any}(:red)
            clamped = Observable{Any}(1)
            on(x -> x > 3 && (clamped[] = 3), clamped)
            attributes = Attributes(; color, clamped)
            attributes.color = :blue
            attributes.clamped = 9
            @test color[] == :blue
            @test clamped[] == 3 && attributes.clamped[] == 3
            color[] = (:red, 0.5)
            @test attributes.color[] == (:red, 0.5)
        end
        @testset "handles in collections and broadcasts" begin
            f = Figure()
            a, b = Axis(f[1, 1]), Axis(f[1, 2])
            @test only(unique([a, f.content[1]])) == a
            @test length(lines!.(a, [[1, 2], [3, 4]])) == 2
            @test length(hidedecorations!.(f.content)) == 2
            @test a.xscale[] === identity
            resize!(f, 300, 200)
            @test size(f.scene) == (300, 200)
            @test first(reverse(f.content)) == b
            @test get(() -> 9, Attributes(a = 1), :b) == 9
            @test Rect2f(0, 0, 1, 1) ≈ Rect2f(0, 0, 1, 1)
            @test all(c -> c isa RGBAf, identity.(Makie.colorbuffer(f)))
            menu = Menu(f[2, 1]; options = ["a" => 1, "b" => a])
            menu.i_selected[] = 2
            @test menu.selection[] == ("b" => a)
            @test merge(Attributes(a = 1), Attributes(b = 2)).b[] == 2
        end
        @testset "colors are those of Colors" begin
            @test RGBAf === Colors.RGBA{Float32} && colorant"red" == Colors.RGB(1, 0, 0)
            f, a, p = scatter(1:2; color = [RGBf(1, 0, 0), RGBf(0, 1, 0)])
            @test Colors.green.(p.color[]) == [0, 1]
            @test scatter(1:2; color = colorant"blue").plot.color[] == RGBAf(0, 0, 1, 1)
        end
        @testset "points in GeometryBasics" begin
            corners = [Point2f(0, 0), Point2f(1, 0), Point2f(1, 1)]
            face = [GB.TriangleFace(1, 2, 3)]
            @test GB.Rect(corners) == GB.Rect2f(0, 0, 1, 1)
            @test GB.Circle(Point2f(1, 2), 1.0f0) == GB.Circle(GB.Point2f(1, 2), 1.0f0)
            @test GB.area(corners, face) == 0.5
            @test Point2f(0.5, 0.5) in GB.Rect2f(0, 0, 1, 1)
            @test GB.connect(corners, face) == GB.connect(GB.Point2f.(corners), face)
            @test poly(GB.Polygon(corners)).plot isa Poly
            @test mesh(GB.Mesh(corners, face)).plot isa Mesh
        end
        @testset "types of Makie's dependencies" begin
            red = ColorTypes.RGB(1.0, 0.0, 0.0)
            f, a, l = lines([StaticArraysCore.SVector(1.0, 2.0), StaticArraysCore.SVector(3.0, 4.0)]; color = red)
            @test l.color[] == RGBAf(1, 0, 0, 1)
            @test last(l[1][]) == Point2f(3, 4)
            @test last(scatter!(a, GB.Point2f[(1, 2), (5, 6)]; color = [(red, 0.5), (red, 1.0)])[1][]) == Point2f(5, 6)
            @test poly!(a, GB.Rect(0, 0, 1, 1)) isa Poly
            image!(a, fill(red, 2, 2))
            @test !isempty(repr(MIME"image/png"(), f))
            menu = Menu(f[2, 1]; options = zip(["sin", "cos"], [sin, cos]))
            menu.i_selected[] = 2
            @test menu.selection[] === cos
        end
        @testset "interrupted calls" begin
            f = Figure(; figure_padding = 7)
            nap(_ = 1) = MS.rpc(:Base, :sleep, Any[0.3])
            for body in (nap, () -> MS.rpc(:Base, :foreach, Any[nap, 1:1]))
                call = @async body()
                @test eventually(() -> MS.CONN[].active > 0)
                sleep(0.1)
                schedule(call, InterruptException(); error = true)
                @test_throws TaskFailedException wait(call)
                @test f.scene isa Scene
            end
            # The next call reads the reply to the interrupted one, with the releases in it.
            c, unused = MS.CONN[], Figure()
            known = Set(keys(c.fns))
            MS.putback!(c.released, [getfield(unused, :id)])
            call = @async MS.rpc(:Base, :tuple, Any[Unreadable(), x -> x])
            while c.active == 0
                yield()
            end
            istaskdone(call) || schedule(call, InterruptException(); error = true)
            @test_throws TaskFailedException wait(call)
            @test f.scene isa Scene
            @test issubset(keys(c.fns), known)
            @test_throws "KeyError" unused.scene
        end
        @testset "unreadable messages in nested calls" begin
            c = MS.CONN[]
            function nested(_)
                try
                    MS.rpc(:Base, :tuple, Any[Unreadable()])
                catch e
                    return sprint(showerror, e)
                end
            end
            results = MS.rpc(:Base, :map, Any[nested, (1, 2)])
            @test all(contains("cannot read the arguments"), results)
            @test_throws "cannot read the result" MS.rpc(:Base, :map, Any[_ -> Unreadable(), (1,)])
            @test (c.active, c.unread) == (0, 0)
            @test Figure() isa Figure
        end
        @testset "a failed call loses no release" begin
            c = MS.connection()
            GC.gc()
            Makie.theme(:fontsize)
            push!(c.released.ids, 0)
            stopped = MS.Connection(c.main, c.events, ReentrantLock(), Dict(), WeakKeyDict(), Dict(), MS.ReleaseQueue(), MS.ReleaseQueue())
            @test_throws "has stopped" display(MS.Handle{:Figure}(MS.Internal(), 1, stopped))
            @test 0 in c.released.ids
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
            # A collection in the server must not release the recipe.
            for _ in 1:2
                MS.rpc(:Base, :foreach, Any[GC.gc, (true,)])
                Makie.theme(:fontsize)
            end
            @test testpair!(a, [1.0, 2.0], [1.0, 2.0]) isa TestPair
        end
        @testset "methods for a recipe" begin
            x = Observable([1.0, 2.0])
            @test doubled(x).axis isa Axis3
            f = Figure()
            a = Axis(f[1, 1])
            p = doubled!(a, x; label = "d")
            @test last(p.xs[]) == Point2f(2, 4)
            x[] = [1.0, 2.0, 3.0]
            @test last(p.xs[]) == Point2f(3, 6)
            legend = axislegend(a)
            @test length(only(only(legend.entrygroups[])[2]).elements) == 1
            autolimits!(a)
            @test a.finallimits[].widths[1] >= 50
            @test last(marked(1:3, 2:4).plot.points[]) == Point2f(3, 4)
            @test Makie.data_limits(p).widths[1] == 2        # not the method of `boundingbox`
        end
        @testset "attributes of a recipe" begin
            f, a, p = lines(1:3; color = :red, linewidth = 4)
            @extract p (color, linewidth)
            p.linewidth = 5
            @test (color[], linewidth[]) == (RGBAf(1, 0, 0, 1), 5)
            @test (@extractvalue p (color, linewidth)) == (RGBAf(1, 0, 0, 1), 5)
            @test (@get_attribute p (color,)) == (RGBAf(1, 0, 0, 1),)
            @test color == RGBAf(1, 0, 0, 1)
        end
        @testset "PlotSpec" begin
            f, a, p = plot(PlotSpec(:Lines, 1:3, [1, 4, 9]; color = :red))
            @test p isa Plot && !isempty(repr(MIME"image/png"(), f))
        end
        @testset "extensions of a package" begin
            MS.load_extension(RecipePackage)
            fig, ax, p = RecipePackage.bandplot([1, 2], [3, 4])
            @test p isa Plot
            @test RecipePackage.bandplot!(ax, [1, 2], [3, 4]; width = 5).width[] == 5
            @test RecipePackage.levels([1.0, 2.0], [1.0, 2.0], [1.0 1.0; 2.0 2.0]) == [1.5]
            @test RecipePackage.title() == "a = 1\n"
            @test_throws ArgumentError MS.load_extension(Test)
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
                a = Figure()
                kept = display(a; keep = true)
                w = display(Figure())           # not in the kept window
                @test w != kept
                @test display(a) == kept
                @test display(Figure()) == w
                @test MS.status().windows == n + 2
            end
            # the other session's `visible = false` stays its own
            other_session(() -> @test Makie.current_default_theme()[:GLMakie][:visible][])
            @test eventually(() -> MS.status().sessions == 1)
            @test MS.status().windows == n + 1
        end
        @testset "a closed window that another session reuses" begin
            pool = MS.Stub(:GLMakie, :SCREEN_REUSE_POOL)
            should_close = MS.rpc(:Base, :getproperty, Any[MS.Stub(:GLMakie, :GLFW), :SetWindowShouldClose])
            by_window_manager(w) = MS.rpc(:Base, :map, Any[should_close, (w.glscreen,), (true,)])
            for shut in (close, by_window_manager)
                GLMakie.closeall()
                MS.rpc(:Base, :empty!, Any[pool])
                w = display(Figure())
                shut(w)
                @test eventually(() -> MS.rpc(:Base, :length, Any[pool]) == 1)
                n = MS.status().windows
                other_session() do
                    GLMakie.activate!(; visible = false)
                    display(Figure(); keep = true)
                end
                @test MS.rpc(:Base, :length, Any[pool]) == 0        # the other session has the window
                @test !isopen(w)
                close(w)
                GLMakie.closeall()
                @test MS.status().windows == n + 1
            end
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
        @testset "a call with a stale handle still releases" begin
            c = MS.CONN[]
            stale, other = Figure(), Figure()
            MS.release!(stale)
            o = Observable([1.0, 2.0])
            l = lines(o).plot
            n = MS.status().objects
            MS.putback!(c.released, [getfield(other, :id)])
            MS.putback!(c.released_obs, [c.obs[o]])
            @test_throws MS.MakieServerError stale.scene
            @test MS.status().objects < n
            MS.rpc(:Server, :setobs, Any[c.obs[o], [3.0, 4.0]])     # the server does not know it
            @test last.(l[1][]) == [1, 2]
        end
        @testset "functions that the server does not decode are released" begin
            c = MS.CONN[]
            gc = MS.rpc(:Base, :getproperty, Any[MS.Stub(:Base, :GC), :gc])
            o = Observable{Any}(x -> string.("t", x))
            a = Axis(Figure()[1, 1]; xtickformat = o)
            stale = Figure()
            MS.release!(stale)
            identity_call(args...) = MS.rpc(:Base, :tuple, Any[args...])
            before = length(c.fns)
            for _ in 1:30
                identity_call(o)                # the server decodes the value of `o` once only
                @test_throws MS.MakieServerError identity_call(stale, x -> x)
                @test_throws "cannot read the arguments" identity_call(Unreadable(), x -> x)
                @test_throws "cannot read the result" MS.rpc(:Base, :map, Any[_ -> (x -> x, Unreadable()), (1,)])
            end
            @test eventually(() -> (GC.gc(); MS.rpc(:Base, :map, Any[gc, (true,)]); length(c.fns) < before + 10); tries = 10)
            @test a.xtickformat[]([1]) == ["t1"]        # a function in use stays
        end
        @testset "concurrent first calls share one connection" begin
            other_session() do
                a, b = fetch.([@async(Figure()) for _ in 1:2])
                @test getfield(a, :conn) === getfield(b, :conn)
                @test Axis(a[1, 1]) isa Axis && Axis(b[1, 1]) isa Axis
            end
            @test eventually(() -> MS.status().sessions == 1)
        end
        @testset "a value that cannot be serialized" begin
            c = MS.CONN[]
            @test_throws "not serializable" lines(Unserializable())
            @test (c.active, c.unread) == (0, 0)
            id = MS.register_fn!(c, () -> (x -> x, Unserializable()))
            known = Set(keys(c.fns))            # no function of a message that was not sent stays
            @test_throws "not serializable" lines(x -> x, Unserializable())
            @test Set(keys(c.fns)) == known
            MS.run_callback(c, (:cb, id, Any[]))
            @test Set(keys(c.fns)) == known
            delete!(c.fns, id)
            @test Figure() isa Figure
            f, a, l = lines(1:3, 1:3)
            @test_throws "not serializable" (a.xtickformat = _ -> Unserializable(); save(joinpath(dir, "d.png"), f))
            @test (c.active, c.unread) == (0, 0)
            @test Figure() isa Figure
        end
        @testset "stop" begin
            f = Figure()
            MS.start()                          # connects and closes
            MS.stop()
            @test MS.status() === nothing
            @test !occursin("UNHANDLED TASK ERROR", read(MS.socket_path() * ".log", String))
        end
    end
finally
    MS.stop()
end
