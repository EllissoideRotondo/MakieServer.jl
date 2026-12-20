"The server process of MakieServer: it holds the figures and windows of every session."
module MakieServerHost

using CairoMakie: CairoMakie
using Dates: Dates
using GLMakie: GLMakie, Makie
using MakieServer: MakieServer as MS
using PrecompileTools: @setup_workload, @compile_workload
using Sockets: Sockets, accept, connect, listen

const Observables = MS.Observables
const T0 = Ref(0.0)

mutable struct Session
    const pid::Int
    const main::Base.PipeEndpoint
    const events::Base.PipeEndpoint
    const event_lock::ReentrantLock
    const objs::Dict{Int, Any}
    const obs::Dict{Int, Any}
    const recipes::Dict{String, Int}
    const released::MS.ReleaseQueue     # client functions that Makie dropped
    const screens::Vector{Any}          # windows to close with the session
    task::Union{Nothing, Task}
    depth::Int                          # nested calls in progress
    closed::Bool
    next::Int
    incoming::Any                       # (id, value) of an observable that the session is setting
    hooks::Vector{Symbol}               # see `plot_hook`
    # Makie keeps the following per process; `enter!` installs them per session.
    figure::Any
    backend::Module
    theme::Any                          # `nothing`: the default theme
    screen::Any                         # the window `display` reuses
end

const SESSIONS = Session[]
const PENDING = Dict{Tuple{Int, UInt}, Any}()
const RECIPES = Dict{String, Module}()
const CALL_LOCK = ReentrantLock()       # one call at a time: Makie's state is global
const ACTIVE = Ref{Union{Nothing, Session}}(nothing)
const DEFAULT_THEME = Ref{Any}(nothing)
const LOG_COMPILE = Ref(Inf)            # seconds

# One function type for all client functions, so code compiled for it is reused.
mutable struct RemoteFn <: Function
    const session::Session
    const id::Int
    RemoteFn(s::Session, id::Int) = finalizer(release_later, new(s, id))
end
function release_later(f::RemoteFn)
    MS.trypush!(f.session.released, f.id) || finalizer(release_later, f)
    return nothing
end

(f::RemoteFn)(@nospecialize(args...)) = callback(f.session, f.id, args)

"A value of the session whose type the server does not know."
mutable struct Foreign
    const session::Session
    const id::Int
    const type::String
    Foreign(s::Session, id::Int, type::String) = finalizer(release_later, new(s, id, type))
end
function release_later(f::Foreign)
    MS.trypush!(f.session.released, f.id) || finalizer(release_later, f)
    return nothing
end
Base.show(io::IO, f::Foreign) = print(io, f.type, " (in the session)")

# `ids` are the client functions that a message names. The session keeps a function until the server
# releases it, so release here those that `f` does not decode: the value of an observable that
# the server has, or all that follows an error.
function decode_message(f, s::Session, ids::Vector{Int})
    decoded = Int[]
    try
        return task_local_storage(f, :makieserver_decoded, decoded)
    finally
        MS.putback!(s.released, setdiff(ids, decoded))
    end
end
function decoded!(id::Int)
    ids = get(task_local_storage(), :makieserver_decoded, nothing)
    ids === nothing || push!(ids::Vector{Int}, id)
    return id
end

"Listener that tells the session about a change of its observable `id` by the server."
struct Forward <: Function
    session::Session
    id::Int
end
(f::Forward)(@nospecialize(v)) =
    f.session.incoming === (f.id, v) ? nothing : callback(f.session, MS.SET_OBSERVABLE, (f.id, v))

# These refer to an object of the session, so a copy is the same reference.
Base.deepcopy_internal(x::Union{RemoteFn, Foreign, Forward}, ::IdDict) = x

function session_observable(s::Session, x::MS.ObsRef)
    return get!(s.obs, x.id) do
        v = decode(s, x.val)
        o = x.any ? Observables.Observable{Any}(v) : Observables.Observable(v)
        Observables.on(Forward(s, x.id), o)
        o
    end
end
function set_observable!(s::Session, id::Int, @nospecialize(v))
    o = get(s.obs, id, nothing)
    o === nothing && return nothing
    outer = s.incoming
    s.incoming = (id, v)
    try
        o[] = v
    finally
        s.incoming = outer
    end
    return nothing
end

function callback(s::Session, id::Int, @nospecialize(args::Tuple))
    s.closed && return nothing
    msg = (:cb, id, Any[encode(s, a) for a in args])
    if s.depth > 0 && current_task() === s.task
        MS.send(s.main, msg)
        while true
            r = MS.receive(s.main)
            r[1] === :ret && return decode_message(() -> decode(s, r[2]), s, r[3])
            r[1] === :err && error("in a function of the session: " * r[2])
            MS.send(s.main, run_call(s, r))
        end
    end
    return @lock s.event_lock begin
        MS.send(s.events, msg)
        r = MS.receive(s.events)
        r[1] === :err && error("in a function of the session: " * r[2])
        decode_message(() -> decode(s, r[2]), s, r[3])
    end
end

const ENUM_MODULES = (Makie.Mouse, Makie.Keyboard, Makie.MouseEventTypes)
const SmallVec = Union{Makie.Point, Makie.Vec}
plot_stub(P) = MS.Stub(
    :PlotType, P <: Makie.Plot{Makie.plot} ? :Plot :
        Base.invokelatest(Makie.plotsym, P)
)        # the recipe may be newer than the running task
function plot_type(s::Session, name::Symbol)
    name === :Plot && return Makie.Plot{Makie.plot}
    isdefined(Makie, name) && return getglobal(Makie, name)
    for src in keys(s.recipes)
        m = RECIPES[src]
        Base.invokelatest(isdefined, m, name) && return Base.invokelatest(getglobal, m, name)
    end
    error("the recipe $name has not been used in this session")
end
client_type(::Type{Makie.Point{N, T}}) where {N, T} = MS.Point{N, T}
client_type(::Type{Makie.Vec{N, T}}) where {N, T} = MS.Vec{N, T}
server_type(::Type{MS.Point{N, T}}) where {N, T} = Makie.Point{N, T}
server_type(::Type{MS.Vec{N, T}}) where {N, T} = Makie.Vec{N, T}
recast(T, x) = only(reinterpret(T, [x]))

function remote_handle(s::Session, @nospecialize(x))
    id = (s.next += 1)
    s.objs[id] = x
    return x isa Makie.Plot ? MS.HandleRef(id, plot_stub(typeof(x)).name, true) : MS.HandleRef(id, nameof(typeof(x)), false)
end

encode(s::Session, @nospecialize(x)) =
if x isa SmallVec && isconcretetype(typeof(x))
    recast(client_type(typeof(x)), x)
elseif x isa Foreign && x.session === s
    MS.ForeignRef(x.id, x.type)
elseif x isa RemoteFn && x.session === s
    MS.FnRef(x.id)
elseif x isa Type && x <: Makie.Plot
    plot_stub(x)
elseif x isa Makie.Automatic
    MS.automatic
elseif x isa Makie.ConversionTrait && isdefined(MS, nameof(typeof(x)))
    getglobal(MS, nameof(typeof(x)))()
elseif x isa Tuple
    map(y -> encode(s, y), x)
elseif x isa Pair
    encode(s, x.first) => encode(s, x.second)
elseif MS.plain(typeof(x))
    x
elseif x isa Makie.Colorant
    encode(s, Makie.RGBAf(x))
elseif x isa Function && MS.is_base_function(x)
    x
elseif x isa Enum && parentmodule(typeof(x)) in ENUM_MODULES
    MS.EnumValue(nameof(parentmodule(typeof(x))), Symbol(x))
elseif x isa Array && isconcretetype(eltype(x)) && eltype(x) <: SmallVec
    collect(reinterpret(client_type(eltype(x)), x))
elseif x isa Array && isconcretetype(eltype(x)) && MS.plain(eltype(x))
    x
else
    remote_handle(s, x)
end

module_named(m::Symbol) = m === :Makie ? Makie : m === :GLMakie ? GLMakie : m === :CairoMakie ? CairoMakie : Base

decode(s::Session, @nospecialize(x)) =
if x isa MS.HandleRef
    s.objs[x.id]
elseif x isa MS.FixedVec
    recast(server_type(typeof(x)), x)
elseif x isa Array && isconcretetype(eltype(x)) && eltype(x) <: MS.FixedVec
    collect(reinterpret(server_type(eltype(x)), x))
elseif x isa MS.ObsRef
    session_observable(s, x)
elseif x isa MS.FnRef
    RemoteFn(s, decoded!(x.id))
elseif x isa MS.ForeignRef
    Foreign(s, decoded!(x.id), x.type)
elseif x isa MS.SpecRef
    getproperty(Makie.SpecApi, x.name)(map(a -> decode(s, a), x.args)...; (k => decode(s, v) for (k, v) in x.kws)...)
elseif x isa Vector{MS.SpecRef} && isempty(x)
    Makie.PlotSpec[]
elseif x isa MS.Automatic
    Makie.automatic
elseif x isa MS.ConversionTrait
    getglobal(Makie, nameof(typeof(x)))()
elseif x isa MS.Stub && x.mod === :PlotType
    plot_type(s, x.name)
elseif x isa MS.Stub
    getglobal(module_named(x.mod), x.name)
elseif x isa MS.EnumValue
    getglobal(getglobal(Makie, x.mod), x.name)
elseif x isa Union{Tuple, NamedTuple}
    map(y -> decode(s, y), x)
elseif x isa Pair
    decode(s, x.first) => decode(s, x.second)
elseif x isa Dict{Any, Any}
    Dict(decode(s, k) => decode(s, v) for (k, v) in x)
elseif x isa Array && !isbitstype(eltype(x)) && eltype(x) !== String
    map(y -> decode(s, y), x)
else
    x
end

# Makie asks the session to convert arguments that live there.

function hook(generic, name::Symbol, args::Tuple, kws)
    s = args[findfirst(a -> a isa Foreign, args)].session
    r = callback(s, 0, (name, args, Tuple(kws)))
    return r === MS.NO_METHOD || s.closed ? generic() : r
end

# One method per combination of argument positions up to four arguments, which avoids ambiguities.
for n in 1:4, mask in 1:(2^n - 1)
    a = [Symbol(:a, i) for i in 1:n]
    sig = [isodd(mask >> (i - 1)) ? :($(a[i])::Foreign) : a[i] for i in 1:n]
    @eval begin
        Makie.convert_arguments(P::Type{<:Makie.Plot}, $(sig...); kw...) = hook(:convert_arguments, (P, $(a...)), kw) do
            invoke(Makie.convert_arguments, Tuple{Type{<:Makie.AbstractPlot}, Vararg{Any}}, P, $(a...); kw...)
        end
        Makie.convert_arguments(P::Makie.ConversionTrait, $(sig...); kw...) = hook(:convert_arguments, (P, $(a...)), kw) do
            invoke(Makie.convert_arguments, Tuple{Makie.ConversionTrait, Vararg{Any}}, P, $(a...))
        end
        Makie.expand_dimensions(P::Makie.ConversionTrait, $(sig...)) =
            hook(() -> nothing, :expand_dimensions, (P, $(a...)), ())
        Makie.conversion_trait(P::Type{<:Makie.Plot}, $(sig...)) =
            hook(() -> Makie.conversion_trait(P), :conversion_trait, (P, $(a...)), ())
        Makie.used_attributes(P::Type{<:Makie.Plot}, $(sig...)) =
            hook(() -> (), :used_attributes, (P, $(a...)), ())
        Makie.plottype($(sig...)) = hook(() -> Makie.Plot{Makie.plot}, :plottype, ($(a...),), ())
    end
end
Makie.convert_single_argument(x::Foreign) = hook(() -> x, :convert_single_argument, (x,), ())

# Makie has methods that match any argument, such as `convert_arguments(::NoConversion, args...)`.
# Resolve each ambiguity with them by a method for the intersection of both signatures.
for f in (Makie.convert_arguments, Makie.plottype, Makie.used_attributes, Makie.conversion_trait)
    own = filter(m -> m.module === @__MODULE__, collect(methods(f)))
    seen = Set()
    for m in filter(m -> any(o -> Base.isambiguous(o, m), own), collect(methods(f)))
        T = Base.unwrap_unionall(m.sig).parameters[3:end]
        first_type = Base.rewrap_unionall(Base.unwrap_unionall(m.sig).parameters[2], m.sig)
        vararg = !isempty(T) && T[end] isa Core.TypeofVararg
        count = vararg && !isdefined(T[end], :N) ? (max(1, length(T) - 1):4) :
            vararg ? (T[end].N:T[end].N) : (length(T):length(T))
        for n in count, mask in 1:(2^n - 1)
            types = [i <= length(T) && !(T[i] isa Core.TypeofVararg) ? Base.rewrap_unionall(T[i], m.sig) : Any for i in 1:n]
            all(i -> !isodd(mask >> (i - 1)) || types[i] === Any, 1:n) || continue
            a = [Symbol(:a, i) for i in 1:n]
            sig = [isodd(mask >> (i - 1)) ? :($(a[i])::Foreign) : :($(a[i])::$(types[i])) for i in 1:n]
            generic = Tuple{first_type, types...}
            (generic, mask) in seen && continue
            push!(seen, (generic, mask))
            @eval Makie.$(nameof(f))(P::$first_type, $(sig...); kw...) = hook($(QuoteNode(nameof(f))), (P, $(a...)), kw) do
                invoke($f, $generic, P, $(a...); kw...)
            end
        end
    end
end

function foreign_hint(args)
    types = unique(String[a.type for a in args if a isa Foreign])
    isempty(types) && return ""
    return string(
        "\nMakie cannot convert arguments of these types, which belong to the session: ", join(types, ", "),
        ". Define `Makie.convert_arguments` for them, or pass numbers or points."
    )
end

# Session state

# `Makie.fast_deepcopy` shares the nested attributes, so a change of a back end's settings
# in one session would reach the others.
copy_theme(x) = x
copy_theme(x::Makie.Observable) = Makie.Observable{Any}(copy_theme(x[]))
function copy_theme(x::Makie.Attributes)
    out = Makie.Attributes()
    for (k, v) in x
        out[k] = copy_theme(v)
    end
    return out
end

function install_theme!(theme)
    current = Makie.CURRENT_DEFAULT_THEME
    empty!(current)
    merge!(current, copy_theme(theme === nothing ? DEFAULT_THEME[] : theme))
    return nothing
end

function enter!(s::Session)
    old = ACTIVE[]
    old === s && return nothing
    Makie.CURRENT_FIGURE[] = s.figure
    Makie.CURRENT_BACKEND[] = s.backend
    (old === nothing ? nothing : old.theme) === s.theme || install_theme!(s.theme)
    ACTIVE[] = s
    return nothing
end

function leave!(s::Session, name::Symbol)
    s.figure = Makie.CURRENT_FIGURE[]
    s.backend = Makie.CURRENT_BACKEND[]
    if name in (:set_theme!, :update_theme!, :activate)
        s.theme = copy_theme(Makie.CURRENT_DEFAULT_THEME)
    end
    return nothing
end

# Operations that are not plain Makie calls

# GLMakie draws every file output of the process on one hidden screen.
is_window(x) = x isa GLMakie.Screen && !(x in GLMakie.SINGLETON_SCREEN)

"Stands for a window that was closed and whose `Screen` GLMakie uses again for another one."
struct ClosedWindow end
Base.isopen(::ClosedWindow) = false
Base.close(::ClosedWindow) = nothing

# GLMakie recycles closed screens, so `screen` may be known from its earlier use.
function add_screen!(s::Session, screen)
    for o in SESSIONS
        filter!(x -> x !== screen, o.screens)
        o.screen === screen && (o.screen = nothing)
        for (id, x) in o.objs
            x === screen && (o.objs[id] = ClosedWindow())
        end
    end
    push!(s.screens, screen)
    return screen
end

function show_window(s::Session, fig, keep::Bool; kw...)
    s.backend === GLMakie || return display(fig; kw...)
    scene = Makie.get_scene(fig)
    screen = nothing
    for x in filter(x -> x isa GLMakie.Screen, scene.current_screens)
        if is_window(x) && isopen(x)        # shown already: as in GLMakie, the window stays
            screen = x
            isempty(kw) || Makie.apply_screen_config!(x, Makie.merge_screen_config(GLMakie.ScreenConfig, Dict{Symbol, Any}(kw)), scene)
            kw = (;)
        else                                # a scene can be on one screen only
            delete!(x, scene)
            x.scene = nothing
        end
    end
    if screen === nothing && isempty(kw) && s.screen !== nothing && isopen(s.screen)
        screen = s.screen
    elseif screen === nothing
        screen = add_screen!(s, GLMakie.Screen(; kw...))
    end
    display(screen, fig)
    keep && filter!(x -> x !== screen, s.screens)
    if any(x -> x === screen, s.screens)
        s.screen = screen
    elseif s.screen === screen              # a kept window is not reused for another figure
        s.screen = nothing
    end
    return screen
end

function close_windows!(s::Session)
    foreach(x -> isopen(x) && close(x), s.screens)
    empty!(s.screens)
    s.screen = nothing
    return nothing
end

function png(fig)
    io = IOBuffer()
    show(io, MIME"image/png"(), fig)
    return take!(io)
end

function release(s::Session, x)
    fig = x isa Makie.FigureAxisPlot ? x.figure : x
    fig isa Makie.Figure && empty!(fig)
    s.figure === fig && (Makie.CURRENT_FIGURE[] = nothing)
    filter!(p -> p.second !== x && p.second !== fig, s.objs)
    return nothing
end

# A recipe arrives as text, in which the parser's reference to `Core.@doc` is an ordinary
# expression; Makie recognizes documented attributes only by the reference.
restore_doc(x) = x
function restore_doc(x::Expr)
    x.head === :. && x.args == [:Core, QuoteNode(Symbol("@doc"))] && return GlobalRef(Core, Symbol("@doc"))
    return Expr(x.head, map(restore_doc, x.args)...)
end

function recipe_module(src::String, name::Symbol)
    return get!(RECIPES, src) do
        m = Module(:SessionRecipe)
        Core.eval(m, :(const Makie = $Makie))
        Core.eval(m, :(using .Makie))
        Core.eval(m, restore_doc(Meta.parse(src)))
        Core.eval(m, recipe_methods(src, name))
        m
    end
end

# Makie calls these functions for a plot, or a plot type, whose methods are in the session.
recipe_methods(src::String, name::Symbol) = quote
    Makie.plot!(p::$name) = ($remote_plot!($src, p); p)
    Makie.conversion_trait(P::Type{<:$name}) = $plot_hook(:conversion_trait, nothing, P)
    Makie.boundingbox(p::$name, space::Symbol = :data) = $plot_hook(:boundingbox, p, p, space)
    Makie.data_limits(p::$name) = $plot_hook(:data_limits, p, p)
    Makie.extract_colormap(p::$name) = $plot_hook(:extract_colormap, p, p)
    Makie.get_plots(p::$name) = $plot_hook(:get_plots, p, p)
    Makie.legendelements(p::$name, legend) = $plot_hook(:legendelements, p, p, legend)
    Makie.needs_tight_limits(p::$name) = $plot_hook(:needs_tight_limits, p, p)
    Makie.preferred_axis_type(p::$name) = $plot_hook(:preferred_axis_type, p, p)
    Makie.show_data(i::Makie.DataInspector, p::$name, idx) = $plot_hook(:show_data, p, i, p, idx)
    Makie.show_data(i::Makie.DataInspector, p::$name, idx, source) = $plot_hook(:show_data, p, i, p, idx, source)
end
const OWNERS = WeakKeyDict{Any, Session}()      # the session of each recipe plot

"Call `Makie.name(args...)` in the session of the recipe plot `p` if the user defined a method there."
function plot_hook(name::Symbol, p, @nospecialize(args...))
    s = p === nothing ? ACTIVE[] : get(OWNERS, p, ACTIVE[])
    if s !== nothing && name in s.hooks
        r = callback(s, 0, (name, args, ()))
        r === MS.NO_METHOD || s.closed || return r
    end
    types = map(a -> a isa Makie.Plot ? Makie.Plot : a isa Type ? Type : typeof(a), args)
    return invoke(getglobal(Makie, name), Tuple{types...}, args...)
end

function remote_plot!(src::String, p)
    s = ACTIVE[]
    OWNERS[p] = s
    return callback(s, s.recipes[src], (p,))        # a `RemoteFn` would release the function
end

remove_listener(f) = Observables.off(f)
function remove_listener(x, ids)
    o = x isa Observables.AbstractObservable ? x : Makie.ComputePipeline.get_observable!(x)
    i = findfirst(((_, f),) -> f isa RemoteFn && f.id in ids, Observables.listeners(o))
    return i !== nothing && Observables.off(o, Observables.listeners(o)[i][2])
end

function server_call(s::Session, name::Symbol, args, kws)
    if name === :setobs
        return set_observable!(s, args...)
    elseif name === :iterate
        return args[2] == 1 ? iterate(args[1]) : iterate(args...)
    elseif name === :on
        return Observables.on(args[2], args[1]; kws...)
    elseif name === :off
        return remove_listener(args...)
    elseif name === :display
        return show_window(s, args...; kws...)
    elseif name === :recipe
        return Base.invokelatest(Base.invokelatest(getglobal, RECIPES[args[1]], args[2]), args[3:end]...; kws...)
    elseif name === :register
        s.recipes[args[1]] = args[3]
        recipe_module(args[1], args[2])
        return nothing
    elseif name === :hooks
        s.hooks = args[1]
        return nothing
    elseif name === :png
        return png(args[1])
    elseif name === :release
        return release(s, args[1])
    elseif name === :propertynames
        return collect(Symbol, propertynames(args[1]))
    elseif name === :plotargs
        return Tuple(args[1].converted[])
    elseif name === :activate
        module_named(args[1]).activate!(; kws...)
        return nothing
    elseif name === :closeall
        return close_windows!(s)
    end
    error("unknown server operation $name")
end

function call(s::Session, mod::Symbol, name::Symbol, args, kws)
    mod === :Server && return server_call(s, name, args, kws)
    r = Base.invokelatest(getglobal(module_named(mod), name), args...; kws...)
    name === :Screen && add_screen!(s, r)
    name in (:save, :record) && return nothing
    return r
end

function run_call(s::Session, msg)
    lock(CALL_LOCK)
    s.depth += 1
    name = :unknown
    dargs = Any[]
    t = Base.cumulative_compile_time_ns()[1]
    try
        _, mod, name, args, kws, released, released_obs, ids = msg
        foreach(id -> delete!(s.objs, id), released)        # first: the session sends them once
        foreach(id -> delete!(s.obs, id), released_obs)
        enter!(s)
        dkws = decode_message(s, ids) do
            foreach(a -> push!(dargs, decode(s, a)), args)
            Pair{Symbol, Any}[k => decode(s, v) for (k, v) in kws]
        end
        r = call(s, mod, name, dargs, dkws)
        return (:ret, encode(s, r), MS.drain!(s.released))
    catch e
        e isa Union{Base.IOError, EOFError} && rethrow()
        return (:err, sprint(showerror, e, catch_backtrace()) * foreign_hint(dargs), MS.drain!(s.released))
    finally
        leave!(s, name)
        s.depth -= 1
        unlock(CALL_LOCK)
        dt = (Base.cumulative_compile_time_ns()[1] - t) / 1.0e9
        s.depth == 0 && dt > LOG_COMPILE[] && (println("compiled ", name, " ", round(dt; digits = 3)); flush(stdout))
    end
end

function serve(s::Session)
    s.task = current_task()
    push!(SESSIONS, s)
    try
        MS.send(s.main, (:ret, nothing, Int[]))
        while !eof(s.main)
            msg = try
                MS.receive(s.main)
            catch e
                e isa Union{Base.IOError, EOFError} && rethrow()
                MS.send(s.main, (:unreadable, "the server cannot read the arguments: " * sprint(showerror, e), Int[]))
                continue
            end
            MS.send(s.main, run_call(s, msg))
        end
    catch e
        e isa Union{Base.IOError, EOFError} || rethrow()
    finally
        close_session!(s)
    end
    return nothing
end

function close_session!(s::Session)
    s.closed = true
    @lock CALL_LOCK begin
        close_windows!(s)
        if ACTIVE[] === s
            Makie.CURRENT_FIGURE[] = nothing
            s.theme === nothing || install_theme!(nothing)
            ACTIVE[] = nothing
        end
        s.figure = nothing
        empty!(s.objs)
        empty!(s.obs)
    end
    filter!(x -> x !== s, SESSIONS)
    close(s.main)
    close(s.events)
    return nothing
end

function status()
    rss = Sys.islinux() ? parse(Int, split(read("/proc/self/statm", String))[2]) * Sys.PAGESIZE : Sys.maxrss()
    return (;
        pid = getpid(), ram_mb = round(Int, rss / 2^20), sessions = length(SESSIONS),
        objects = sum(s -> length(s.objs), SESSIONS; init = 0), makie = string(pkgversion(Makie)),
        julia = string(VERSION), windows = count(x -> is_window(x) && isopen(x), GLMakie.ALL_SCREENS), uptime_s = round(Int, time() - T0[]),
    )
end

function handle_connection(io, server)
    msg = try
        MS.receive(io)
    catch e
        e isa Union{Base.IOError, EOFError} || rethrow()
        close(io)                           # a probe: `start` only checks that the server listens
        return nothing
    end
    kind = msg[1]
    if kind === :status
        MS.send(io, status())
        close(io)
    elseif kind === :stop
        close(server)
        MS.send(io, nothing)
    elseif msg[3] != MS.PROTOCOL
        MS.send(io, (:err, "the running Makie server is another MakieServer version; call MakieServer.restart()"))
        close(io)
    else
        key = (msg[2], msg[4])
        other = pop!(PENDING, key, nothing)
        other === nothing && (PENDING[key] = (io, msg); return nothing)
        (main, mmsg), (events, _) = kind === :main ? ((io, msg), other) : (other, (io, msg))
        serve(
            Session(
                msg[2], main, events, ReentrantLock(), Dict(), Dict(), Dict(), MS.ReleaseQueue(), [],
                nothing, 0, false, 0, nothing, Symbol[], nothing, module_named(mmsg[5]), nothing, nothing
            )
        )
    end
    return nothing
end

function accept_loop(server)
    while isopen(server)
        io = try
            accept(server)
        catch e
            e isa Base.IOError || rethrow()
            break
        end
        errormonitor(@async handle_connection(io, server))
    end
    return nothing
end

# The workload runs a real client in this process, so it compiles both directions.
function run_workload(f)
    path = tempname()
    server = MS.listen_at(path)
    t = @async accept_loop(server)
    MS.CONN[] = c = MS.open_connection(path, :GLMakie)
    te = @async MS.event_loop(c)
    try
        f()
    finally
        MS.CONN[] = nothing
        close(c.main)
        close(c.events)
        while !isempty(SESSIONS)
            sleep(0.01)
        end
        close(server)
        wait(t)
        wait(te)
        MS.remove_path(path)
    end
    return nothing
end

include("workload.jl")

# `recipe_module` cannot evaluate code during precompilation, so this one is static.
module DemoRecipe
    using ..Makie
    import ..recipe_methods, ..Workload
    @recipe WsDemo (xs, ys) begin
        color = :blue
        show = true
    end
    Core.eval(@__MODULE__, recipe_methods(Workload.DEMO_SOURCE, :WsDemo))
end

@setup_workload begin
    @compile_workload begin
        DEFAULT_THEME[] = copy_theme(Makie.CURRENT_DEFAULT_THEME)
        RECIPES[Workload.DEMO_SOURCE] = DemoRecipe
        run_workload(() -> Workload.run(tempdir()))
        GLMakie.closeall(; empty_shader = false)
        ACTIVE[] = nothing
        DEFAULT_THEME[] = nothing
        empty!(RECIPES)
        empty!(OWNERS)
        empty!(PENDING)
        Makie.cleanup_globals()
    end
end

"Serve at `path` until a client sends a stop request."
function main(path::AbstractString)
    T0[] = time()
    existing = MS.try_connect(path)
    existing === nothing || (close(existing); return nothing)
    if haskey(ENV, "MAKIESERVER_LOG_COMPILE")
        LOG_COMPILE[] = parse(Float64, ENV["MAKIESERVER_LOG_COMPILE"])
        Base.cumulative_compile_timing(true)
    end
    GLMakie.activate!()
    DEFAULT_THEME[] = copy_theme(Makie.CURRENT_DEFAULT_THEME)
    run_workload(() -> Workload.warmup(tempdir()))
    install_theme!(nothing)                 # the warm-up hides its windows
    existing = MS.try_connect(path)         # another session may have started one meanwhile
    existing === nothing || (close(existing); return nothing)
    MS.remove_path(path)
    server = MS.listen_at(path)
    println("ready after ", round(time() - T0[]; digits = 2), " s")
    flush(stdout)
    accept_loop(server)
    foreach(close_session!, copy(SESSIONS))
    MS.remove_path(path)
    return nothing
end

end
