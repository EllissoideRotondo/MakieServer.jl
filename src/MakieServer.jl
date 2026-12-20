"""
Plot with Makie in a separate, warm server process. Write `using MakieServer.GLMakie` or
`using MakieServer.CairoMakie` in place of `using GLMakie`; the rest of the script is
Makie code. User functions (callbacks, `lift`, recipe bodies) run in the calling session.
"""
module MakieServer

using Colors: RGB, RGBA, @colorant_str
using Contour: Contour
using LaTeXStrings: LaTeXStrings, LaTeXString, latexstring, @L_str
using Observables: Observables, Observable, AbstractObservable, on, off, onany
using PrecompileTools: @compile_workload
using Random: Random, AbstractRNG
using Serialization: serialize, deserialize
using Sockets: Sockets, connect, listen, accept
using TOML: TOML
using FileWatching.Pidfile: mkpidlock

public start, stop, restart, status, release!, load_extension, GLMakie, CairoMakie

const PROTOCOL = 7

include("names.jl")
include("wire.jl")
include("client.jl")
include("conversions.jl")
include("api.jl")
include("control.jl")

const LOCAL = [
    :Observable, :AbstractObservable, :on, :off, :onany, :lift, :save, :record, :plot!,
    :LaTeXString, :latexstring, :RGBf, :RGBAf, :Point, :Vec, :Point2, :Point3, :Point2f, :Point3f,
    :Point4f, :Point2d, :Point3d, :Vec2, :Vec3, :Vec4, :Vec2f, :Vec3f, :Vec4f, :Vec2d, :Vec3d,
    Symbol("@L_str"), Symbol("@lift"), Symbol("@recipe"), Symbol("@colorant_str"),
    Symbol("@extract"), Symbol("@extractvalue"), Symbol("@get_attribute"),
    :Plot, :convert_arguments, :convert_single_argument, :plottype, :used_attributes, :conversion_trait,
    :expand_dimensions, :SpecApi, :automatic, :Automatic, :Observables, :ComputePipeline, first.(TRAITS)...,
]
const LOCAL_PLOTS = first.(PLOTS)

"Stand-in for the module Makie."
module Makie
    import ..MakieServer as MS
    for (m, vals) in MS.ENUMS
        body = [:(const $v = $(MS.EnumValue(m, v))) for v in vals]
        Core.eval(@__MODULE__, Expr(:module, false, m, Expr(:block, body...)))
        Core.eval(@__MODULE__, Expr(:export, m))
    end
    for n in MS.LOCAL
        Core.eval(@__MODULE__, Expr(:import, Expr(:(:), Expr(:., :., :., :MakieServer), Expr(:., n))))
        Core.eval(@__MODULE__, Expr(:export, n))
    end
    for n in MS.STUBS
        Core.eval(@__MODULE__, :(const $n = $(MS.Stub(:Makie, n))))
    end
    for n in MS.TYPES
        Core.eval(@__MODULE__, :(const $n = $(MS.Handle{n})))
    end
    for (n, T) in [MS.GROUP_TYPES; [n => MS.Plot{f} for (n, f) in MS.PLOTS]]
        Core.eval(@__MODULE__, :(const $n = $T))
    end
    const Contours = MS.Contour
    const PlotSpec = MS.Spec
    const BlockSpec = MS.Spec
    const GridLayoutSpec = MS.Spec
    Core.eval(@__MODULE__, Expr(:export, :PlotSpec, MS.EXPORTED..., MS.LOCAL_PLOTS...))
end

for B in (:GLMakie, :CairoMakie)
    names = [:PlotSpec; MakieServer.LOCAL; EXPORTED; first.(ENUMS); LOCAL_PLOTS]
    @eval @doc $("Stand-in for the module $B: the names of Makie, drawn in the server by $B.") module $B
        import ..Makie
        $(Expr(:import, Expr(:(:), Expr(:., :., :., :Makie), [Expr(:., n) for n in names]...)))
        import ..MakieServer as MS
        export Makie, $(names...)
        const Screen = MS.Stub($(QuoteNode(B)), :Screen)
        "Make this back end active for the session; keywords are screen options."
        activate!(; kw...) = (MS.rpc(:Server, :activate, Any[$(QuoteNode(B))], MS.kwvector(kw)); nothing)
        "Close the windows of this session."
        closeall() = MS.rpc(:Server, :closeall, Any[])
    end
end

# Compile the client against a fake server that answers every call with a handle.
@compile_workload begin
    path = tempname()
    srv = listen_at(path)
    function fake(io)
        receive(io)[1] === :events && return nothing
        send(io, (:ret, nothing, Int[]))
        while true
            name, args = try
                _, body = receive_parts(io)
                read_body(body, "arguments")[2:3]
            catch
                return nothing
            end
            if name === :iterate
                st = args[2]
                send(io, (:ret, st > 3 ? nothing : (HandleRef(1, :Axis, false), st + 1), Int[]))
            elseif name === :set_close_to!
                send(io, (:cb, 1, Any[1.0]))
                receive(io)
                send(io, (:ret, 1.0, Int[]))
            else
                send(io, (:ret, HandleRef(1, name === :lines! ? :Lines : :Figure, name === :lines!), Int[]))
            end
        end
    end
    t = @async for _ in 1:2
        let io = accept(srv)
            @async fake(io)
        end
    end
    detect_backend()
    c = open_connection(path, :GLMakie)
    wait(t)
    CONN[] = c
    x = collect(0.0:0.1:1.0)
    fig, ax, l = Makie.lines(x, x; color = :red, axis = (title = "a", xlabel = "x"))
    f = Makie.Figure(; size = (600, 400))
    a = Makie.Axis(f[1, 1]; title = "a")
    o = Observable(x)
    Makie.lines!(a, 0:0.1:1, o; color = (:red, 0.5), label = "a", linewidth = 2)
    Makie.scatter!(a, 1:3, rand(Float32, 3); markersize = 3)
    Makie.scatter!(a, [Point2f(1, 2)]; color = [RGBf(1, 0, 0)])
    Makie.heatmap!(a, x, x, rand(3, 3); colormap = :viridis)
    o[] = x
    a.title = "b"
    on(v -> nothing, l)
    Makie.set_close_to!(l, 1)
    save("a.png", f; px_per_unit = 2)
    CONN[] = nothing
    close(c.main)
    close(c.events)
    close(srv)
    remove_path(path)
end

end
