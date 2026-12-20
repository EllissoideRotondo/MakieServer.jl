mutable struct Connection
    const main::Base.PipeEndpoint      # strictly nested calls, client first
    const events::Base.PipeEndpoint    # callbacks that the server starts on its own
    const lock::ReentrantLock
    const fns::Dict{Int, Any}
    const obs::WeakKeyDict{Any, Int}
    const recipes::Dict{String, Int}
    const released::ReleaseQueue       # handles
    const released_obs::ReleaseQueue
    next::Int
    last_event::Any                    # keeps handles in the last event reply alive
    incoming::Any                      # (id, value) of an observable that the server is setting
    active::Int                        # calls that wait for a reply
    unread::Int                        # replies to come; more than `active` after an interrupt
    hooks::Vector{Symbol}              # functions with methods of the user for recipes
    world::UInt                        # world age in which `hooks` was found
end
Connection(main, events, lock, fns, obs, recipes, released, released_obs) =
    Connection(main, events, lock, fns, obs, recipes, released, released_obs, 0, nothing, nothing, 0, 0, Symbol[], 0)

const CONN = Ref{Union{Nothing, Connection}}(nothing)

struct Internal end

"""
An object that lives in the server, such as a `Figure` or an `Axis`. Properties, indexing
and iteration are forwarded. The server drops the object after the handle is collected.

The parameter names the type: `Axis` is `Handle{:Axis}`, and `Lines` is `Plot{:lines}`,
which is `Handle{PlotKind{:lines}}`.
"""
mutable struct Handle{K}
    const id::Int
    const conn::Connection
    const source::Union{Nothing, Handle}       # the handle that owns the object, if not this one
    Handle{K}(::Internal, id::Int, c::Connection) where {K} = finalizer(release_later, new{K}(id, c, nothing))
    Handle{K}(::Internal, h::Handle) where {K} = new{K}(getfield(h, :id), getfield(h, :conn), h)
end
function release_later(h::Handle)
    trypush!(getfield(h, :conn).released, getfield(h, :id)) || finalizer(release_later, h)
    return nothing
end
struct PlotKind{F} end
"Makie's plot types; `Lines` is `Plot{:lines}`."
const Plot{F} = Handle{PlotKind{F}}

"Return the name of the type `T` in the server."
type_name(::Type{Handle{K}}) where {K} = K isa Symbol ? K : plot_name(Handle{K})
type_name(T::Type{<:Plot}) = plot_name(T)

(T::Type{<:Handle})(@nospecialize(args...)) = rpc(:Makie, type_name(T), Any[args...])
Core.kwcall(@nospecialize(kw::NamedTuple), T::Type{<:Handle}, @nospecialize(args...)) =
    rpc(:Makie, type_name(T), Any[args...], kwvector(kw))

newid!(c::Connection) = (c.next += 1)
function register_fn!(c::Connection, @nospecialize(f))
    id = newid!(c)
    c.fns[id] = f
    ids = get(task_local_storage(), :makieserver_message, nothing)
    ids === nothing || push!(ids, id)
    return id
end

"""
Return the packed message `message(ids)`; `ids` collects the functions registered for it. If
packing fails, forget these functions, because the server releases only those that it received.
"""
function pack_message(@nospecialize(message), c::Connection, ids = Int[])
    try
        return task_local_storage(() -> pack(message(ids)), :makieserver_message, ids)
    catch
        foreach(id -> delete!(c.fns, id), ids)
        rethrow()
    end
end

function obs_ref(c::Connection, x::AbstractObservable)
    id = get(c.obs, x, 0)
    if id == 0
        id = newid!(c)
        c.obs[x] = id
        on(v -> (CONN[] === c && c.incoming !== (id, v) && rpc(:Server, :setobs, Any[id, v]); nothing), x)
        release(_) = trypush!(c.released_obs, id) || finalizer(release, x)
        x isa Observable && finalizer(release, x)
    end
    T = eltype(x)
    return ObsRef(id, encode(c, x[]), !isconcretetype(T) || T <: AbstractArray && !isconcretetype(eltype(T)))
end

# The server changed its copy of an observable of the session.
const SET_OBSERVABLE = -1
function set_observable!(c::Connection, id::Int, @nospecialize(v))
    x = findfirst(==(id), c.obs)
    x === nothing && return nothing
    outer = c.incoming
    c.incoming = (id, v)
    try
        x[] = v
    finally
        c.incoming = outer
    end
    return nothing
end

"""
    stand_in(T)

Return the type of this package that represents values of the package type `T`, or `nothing`.
Extensions add methods.
"""
stand_in(::Type) = nothing
to_stand_in(S::Type, x) = S(x)

"A value that the server could read, but that a method of the user converts in the session."
struct SessionValue
    val::Any
end
unwrap(@nospecialize(x)) = x isa SessionValue ? x.val : x

function foreign(c::Connection, @nospecialize(x))
    register_recipes(c)        # the conversion of x may name them
    v = unwrap(x)
    name = string(nameof(typeof(v)))
    v isa AbstractArray && (name *= " of " * string(eltype(v)))
    return ForeignRef(register_fn!(c, x), name)
end

# An array of user structs stays in the session as a whole, so that methods for it can dispatch.
opaque(T::Type) = isconcretetype(T) && isstructtype(T) && !from_base(T) &&
    !(T <: Union{Handle, Stub, AbstractObservable, Function, AbstractArray, AbstractDict, Spec})

# Some arrays, such as an ODE solution, have their own conversion to plot arguments.
const CONVERTIBLE = Dict{Type, Bool}()
const CONVERTIBLE_WORLD = Ref(UInt(0))
function has_conversion(T::Type)
    world = Base.get_world_counter()
    world == CONVERTIBLE_WORLD[] || (empty!(CONVERTIBLE); CONVERTIBLE_WORLD[] = world)
    return get!(CONVERTIBLE, T) do
        any((convert_arguments, convert_single_argument, plottype)) do f
            any(methods(f)) do m
                m.module !== @__MODULE__() && any(Base.unwrap_unionall(m.sig).parameters[2:end]) do p
                    p isa Core.TypeofVararg && return false
                    P = Base.rewrap_unionall(p, m.sig)
                    T <: P && !(Vector{Float64} <: P)
                end
            end
        end
    end
end

function encode_array(c::Connection, @nospecialize(x::AbstractArray))
    T = eltype(x)
    x isa Array || !has_conversion(typeof(x)) || return foreign(c, x)
    isconcretetype(T) && (plain(T) || shipped(T)) && return collect(x)
    S = stand_in(T)
    S === nothing || return map(y -> to_stand_in(S, y), collect(x))
    opaque(T) && return foreign(c, x)
    T <: Spec && isempty(x) && return SpecRef[]
    return map(y -> encode(c, y), collect(x))
end

"Return whether `x` is a finite iterator of Base, such as a generator or a `zip`."
is_iterator(@nospecialize(x)) =
    (x isa Union{Base.Generator, Base.KeySet, Base.ValueIterator} || parentmodule(typeof(x)) === Base.Iterators) &&
    !(Base.IteratorSize(x) isa Base.IsInfinite)

encode(c::Connection, @nospecialize(x)) =
if plain(typeof(x)) || shipped(typeof(x))
    x
elseif x isa Spec
    SpecRef(x.name, Any[encode(c, a) for a in x.args], Pair{Symbol, Any}[k => encode(c, v) for (k, v) in x.kws])
elseif x isa Type && x <: Plot
    encode_plot_type(c, x)
elseif x isa Type && (name = makie_type(x)) !== nothing
    Stub(:Makie, name)
elseif (S = stand_in(typeof(x))) !== nothing
    to_stand_in(S, x)
elseif x isa Handle
    getfield(x, :conn) === c || error("this object belongs to a Makie server that has stopped")
    HandleRef(getfield(x, :id), :none, false)
elseif x isa Stub
    x
elseif x isa Array && isconcretetype(eltype(x)) && plain(eltype(x))
    x
elseif x isa AbstractObservable
    obs_ref(c, x)
elseif x isa Union{Tuple, NamedTuple}
    map(y -> encode(c, y), x)
elseif x isa Pair
    encode(c, x.first) => encode(c, x.second)
elseif x isa AbstractArray
    encode_array(c, x)
elseif is_iterator(x)
    encode(c, collect(x))
elseif x isa AbstractDict
    Dict{Any, Any}(encode(c, k) => encode(c, v) for (k, v) in x)
elseif x isa Function
    is_base_function(x) ? x : FnRef(register_fn!(c, x))
elseif x isa Type && (from_base(x) || in_server_package(x)) || x isa Colon || x isa Regex
    x
else
    foreign(c, x)
end

decode(c::Connection, @nospecialize(x)) =
if x isa HandleRef
    handle_type(x)(Internal(), x.id, c)
elseif x isa Union{ForeignRef, FnRef}
    c.fns[x.id]
elseif x isa Stub && x.mod === :PlotType
    plot_type(x.name)
elseif x isa Tuple && !plain(typeof(x))
    map(y -> decode(c, y), x)
elseif x isa Pair
    decode(c, x.first) => decode(c, x.second)
else
    x
end

# Return the packed reply: the server waits for one even if the value cannot be serialized.
# Return the value too: the server may still need a handle in it when the reply is sent.
function run_callback(c::Connection, msg)
    try
        args = Any[decode(c, a) for a in msg[3]]
        val = Base.invokelatest(c.fns[msg[2]], args...)
        return val, pack_message(ids -> (:ret, encode(c, val), ids), c)
    catch e
        return nothing, pack((:err, sprint(showerror, e, catch_backtrace())))
    end
end

function event_loop(c::Connection)
    try
        while !eof(c.events)
            msg = receive(c.events)
            c.last_event, reply = run_callback(c, msg)
            send_packed(c.events, reply)
        end
    catch e
        e isa Union{Base.IOError, EOFError} || rethrow()
    end
    return nothing
end

const NO_KW = Pair{Symbol, Any}[]

function receive_reply(c::Connection)
    msg = receive(c.main)
    msg[1] === :cb || (c.unread -= 1)
    return msg
end

# An interrupt ends a call in the session only. Read the rest of its messages, and refuse its
# callbacks, so that the next message belongs to the next call.
function settle!(c::Connection)
    while c.unread > c.active
        msg = receive_reply(c)
        if msg[1] === :cb
            send(c.main, (:err, "the call was interrupted"))
        else
            msg[1] === :ret && decode(c, msg[2])       # the server frees the collected handles
            foreach(id -> delete!(c.fns, id), msg[3])
        end
    end
    return nothing
end

"Call `mod.name` in the server and return its result, serving nested callbacks meanwhile."
function rpc(mod::Symbol, name::Symbol, args::Vector{Any}, kws::Vector{Pair{Symbol, Any}} = NO_KW)
    c = connection()
    update_hooks!(c)
    return GC.@preserve args kws @lock c.lock begin
        released = Int[]
        released_obs = Int[]
        registered = Int[]       # functions in the message
        delivered = false
        waiting = false
        try
            settle!(c)
            released = drain!(c.released)        # before encoding: no id below can be in it
            released_obs = drain!(c.released_obs)
            call = pack_message(c, registered) do ids
                eargs = Any[encode(c, a) for a in args]
                ekws = Pair{Symbol, Any}[k => encode(c, v) for (k, v) in kws]
                (:call, mod, name, eargs, ekws, released, released_obs, ids)
            end
            c.active += 1           # a reply is due only for a call that was sent
            waiting = true
            c.unread += 1
            send_packed(c.main, call)
            delivered = true
            while true
                msg = receive_reply(c)
                if msg[1] === :cb
                    _, reply = run_callback(c, msg)
                    settle!(c)
                    send_packed(c.main, reply)
                    continue
                end
                val = msg[1] === :ret ? decode(c, msg[2]) : nothing
                foreach(id -> delete!(c.fns, id), msg[3])
                msg[1] === :ret && return val
                delivered = msg[1] !== :unreadable
                delivered || foreach(id -> delete!(c.fns, id), registered)
                throw(MakieServerError(string(mod, ".", name), msg[2]))
            end
        catch e
            e isa Union{Base.IOError, EOFError} || rethrow()
            CONN[] === c && (CONN[] = nothing)
            error("the Makie server has stopped; its figures are gone, and the next plot starts a server")
        finally
            waiting && (c.active -= 1)
            delivered || (putback!(c.released, released); putback!(c.released_obs, released_obs))
        end
    end
end

"An error raised in the server by the call `name`."
struct MakieServerError <: Exception
    name::String
    msg::String
end
Base.showerror(io::IO, e::MakieServerError) = print(io, "in ", e.name, ": ", e.msg)

function kwvector(@nospecialize(kw::NamedTuple))
    out = Pair{Symbol, Any}[]
    for i in 1:nfields(kw)
        push!(out, Pair{Symbol, Any}(fieldname(typeof(kw), i), getfield(kw, i)))
    end
    return out
end
kwvector(kw::Base.Pairs) = kwvector(values(kw))

(@nospecialize(s::Stub))(@nospecialize(args...)) = rpc(s.mod, s.name, Any[args...])
Core.kwcall(@nospecialize(kw::NamedTuple), @nospecialize(s::Stub), @nospecialize(args...)) =
    rpc(s.mod, s.name, Any[args...], kwvector(kw))
