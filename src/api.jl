# Handles behave like the object they name.
Base.getproperty(@nospecialize(h::Handle), n::Symbol) = rpc(:Base, :getproperty, Any[h, n])
Base.setproperty!(@nospecialize(h::Handle), n::Symbol, @nospecialize(v)) = (rpc(:Base, :setproperty!, Any[h, n, v]); v)
Base.propertynames(@nospecialize(h::Handle)) = Tuple(rpc(:Server, :propertynames, Any[h]))
Base.setindex!(@nospecialize(h::Handle), @nospecialize(v), @nospecialize(i...)) = (rpc(:Base, :setindex!, Any[h, v, i...]); v)
Base.iterate(@nospecialize(h::Handle), st = 1) = rpc(:Server, :iterate, Any[h, st])
for f in (
        :getindex, :length, :size, :firstindex, :lastindex, :first, :last, :keys, :values, :haskey, :get,
        :isopen, :close, :empty!, :delete!, :push!, :pop!, :append!, :insert!, :deleteat!, :notify, :copy, :!,
        :resize!, :merge, :merge!, :get!, :parent, :inv,
    )
    @eval Base.$f(@nospecialize(h::Handle), @nospecialize(args...); kw...) = rpc(:Base, $(QuoteNode(f)), Any[h, args...], kwvector(kw))
end
for f in (:minimum, :maximum, :extrema)
    @eval Base.$f(@nospecialize(h::Handle)) = rpc(:Base, $(QuoteNode(f)), Any[h])
end
Base.first(@nospecialize(h::Handle), n::Integer) = rpc(:Base, :first, Any[h, n])
Base.last(@nospecialize(h::Handle), n::Integer) = rpc(:Base, :last, Any[h, n])
Base.lastindex(@nospecialize(h::Handle), d::Int) = rpc(:Base, :lastindex, Any[h, d])
for f in (:filter, :findfirst, :findlast, :findall)
    @eval Base.$f(f::Function, h::Handle) = $f(f, collect(h))
end
Base.in(@nospecialize(x), h::Handle) = rpc(:Base, :in, Any[x, h])
Base.:(==)(a::Handle, b::Handle) = a === b || rpc(:Base, :(===), Any[a, b])
Base.hash(h::Handle, seed::UInt) = hash(rpc(:Base, :objectid, Any[h]), seed)
# As in Makie, a block or a plot is a scalar in a broadcast.
Base.broadcastable(h::Handle) = Ref(h)
const ServerArray = Union{Handle{:Array}, Handle{:PermutedDimsArray}}
Base.broadcastable(h::ServerArray) = collect(h)
Base.reverse(h::ServerArray) = reverse(collect(h))
Base.get(f::Function, h::Handle, k) = haskey(h, k) ? h[k] : f()
Base.isapprox(a::Handle, b::Handle; kw...) = rpc(:Base, :isapprox, Any[a, b], kwvector(kw))
const Operand = Union{Number, FixedVec, AbstractString}        # for rectangles, quaternions and rich text
for f in (:+, :-, :*, :/)
    @eval Base.$f(a::Handle, b::Union{Handle, Operand}) = rpc(:Base, $(QuoteNode(f)), Any[a, b])
    @eval Base.$f(a::Operand, b::Handle) = rpc(:Base, $(QuoteNode(f)), Any[a, b])
end
Base.map!(f, @nospecialize(h::Handle), inputs, outputs) = rpc(:Base, :map!, Any[f, h, inputs, outputs])
const Hotkey = Union{EnumValue, Handle}
Base.:|(a::Hotkey, b::Hotkey) = rpc(:Base, :|, Any[a, b])
Base.:&(a::Hotkey, b::Hotkey) = rpc(:Base, :&, Any[a, b])
Base.show(io::IO, @nospecialize(h::Handle)) = print(io, type_name(typeof(h)), " (in MakieServer)")
Base.show(io::IO, e::EnumValue) = print(io, e.mod, ".", e.name)

"Block until the window `screen` closes."
function Base.wait(screen::Handle{:Screen})
    while isopen(screen)
        sleep(0.05)
    end
    return nothing
end

is_figure(h::Handle) = h isa Union{Handle{:Figure}, Handle{:FigureAxisPlot}, Handle{:Scene}}

Base.showable(::MIME"image/png", h::Handle) = is_figure(h)
Base.show(io::IO, ::MIME"image/png", h::Handle) = write(io, rpc(:Server, :png, Any[h]))

"""
    display(fig; keep = false, kw...)

Open `fig` in a window of the server and return the window. It closes when the session ends
unless `keep = true`. Other keywords are GLMakie screen options.
"""
function Base.display(h::Handle; keep::Bool = false, kw...)
    is_figure(h) || return invoke(display, Tuple{Any}, h)
    if any(d -> !(d isa TextDisplay) && displayable(d, MIME"image/png"()), Base.Multimedia.displays)
        return invoke(display, Tuple{Any}, h)        # a notebook or an editor
    end
    return rpc(:Server, :display, Any[h, keep], kwvector(kw))
end
Base.display(screen::Handle, fig::Handle; kw...) = rpc(:Base, :display, Any[screen, fig], kwvector(kw))

"""
    release!(fig)

Empty `fig` and free its data in the server. The figure is unusable afterwards.
"""
release!(h::Handle) = rpc(:Server, :release, Any[h])

# Observables live in the session; a server observable is mirrored.
Observables.on(@nospecialize(f), h::Handle; kw...) = rpc(:Server, :on, Any[h, f], kwvector(kw))
Observables.off(listener::Handle{:ObserverFunction}) = rpc(:Server, :off, Any[listener])
Observables.off(::Handle, listener::Handle{:ObserverFunction}) = off(listener)
function Observables.off(h::Handle, @nospecialize(f))
    ids = Int[id for (id, g) in connection().fns if g === f]
    return rpc(:Server, :off, Any[h, ids])
end
function mirror(h::Handle)
    o = Observable{Any}(h[])
    on(v -> (o[] = v; nothing), h)
    return o
end
mirror(o::AbstractObservable) = o
const ServerObservable = Union{Handle{:Observable}, Handle{:Computed}}
mirrored(x) = x isa ServerObservable ? mirror(x) : x
# Observables skips an argument that is not an `AbstractObservable`. Find a server observable
# after up to five observables of the session.
for n in 0:5
    a = [Symbol(:a, i) for i in 1:n]
    sig = [:($x::AbstractObservable) for x in a]
    @eval begin
        Base.map(f, $(sig...), h::ServerObservable, os...; kw...) =
            map(f, $(a...), mirror(h), map(mirrored, os)...; kw...)
        Base.map!(f, result::AbstractObservable, $(sig...), h::ServerObservable, os...; kw...) =
            map!(f, result, $(a...), mirror(h), map(mirrored, os)...; kw...)
        Observables.onany(@nospecialize(f), $(sig...), h::ServerObservable, os...; kw...) =
            onany(f, $(a...), mirror(h), map(mirrored, os)...; kw...)
    end
end
Observables.throttle(dt, h::ServerObservable) = Observables.throttle(dt, mirror(h))
Observables.async_latest(h::ServerObservable, n = 1) = Observables.async_latest(mirror(h), n)
lift(@nospecialize(f), o::AbstractObservable, os::AbstractObservable...; kw...) = map(f, o, os...; kw...)
lift(@nospecialize(f), o::Union{Handle, AbstractObservable}, os::Union{Handle, AbstractObservable}...; kw...) =
    map(f, mirror(o), map(mirror, os)...; kw...)

macro lift(ex)
    obs = Any[]             # each observable once, so that a change runs the body once
    names = Symbol[]
    walk(x) = x
    function walk(x::Expr)
        if x.head === :$
            i = findfirst(==(x.args[1]), obs)
            i === nothing || return names[i]
            push!(obs, x.args[1])
            push!(names, gensym())
            return names[end]
        end
        return Expr(x.head, map(walk, x.args)...)
    end
    body = walk(ex)
    isempty(obs) && throw(ArgumentError("@lift needs at least one \$observable"))
    return :($lift($(esc(Expr(:->, Expr(:tuple, names...), body))), $(map(esc, obs)...)))
end

function extract_expr(f, plot, names)
    Meta.isexpr(names, :tuple) || throw(ArgumentError("expected a tuple of attribute names, got $names"))
    source = gensym(:plot)
    values = [:($(esc(n)) = $f($source, $(QuoteNode(n)))) for n in names.args]
    return Expr(:block, :($source = $(esc(plot))), values..., esc(names))
end
extract_value(x, key) = getfield(x, key)
extract_value(x::Union{Handle, AbstractDict}, key) = to_plain(x[key])
to_plain(x) = x isa Union{AbstractObservable, ServerObservable} ? x[] : x
converted_attribute(x, key) = rpc(:Makie, :get_attribute, Any[x, key])

"""
    @extract plot (a, b)

Assign the attributes `a` and `b` of `plot` to variables of the same names.
"""
macro extract(plot, names)
    return extract_expr(getindex, plot, names)
end

"""
    @extractvalue plot (a, b)

Assign the current values of the attributes `a` and `b` of `plot` to variables of the same names.
"""
macro extractvalue(plot, names)
    return extract_expr(extract_value, plot, names)
end

"""
    @get_attribute plot (a, b)

Like [`@extractvalue`](@ref), with each value converted as Makie converts it for drawing: a
color name becomes an `RGBAf`.
"""
macro get_attribute(plot, names)
    return extract_expr(converted_attribute, plot, names)
end


save(path::AbstractString, @nospecialize(x); kw...) = rpc(:Makie, :save, Any[abspath(path), x], kwvector(kw))
function record(@nospecialize(f), fig, path::AbstractString, iter...; kw...)
    rpc(:Makie, :record, Any[f, fig, abspath(path), iter...], kwvector(kw))
    return path
end

"""
    Makie.plot!(p::MyRecipe)

Add a method for a type made by `@recipe`; the body runs in the calling session.
"""
function plot! end
plot!(@nospecialize(args...); kw...) = rpc(:Makie, :plot!, Any[args...], kwvector(kw))

# The type parameter holds the argument types, for methods such as
# `plot!(p::StockChart{<:Tuple{AbstractVector{<:Real}, AbstractVector{StockValue}}})`.
function recipe_plot(T, h::Handle)
    user_method(plot!, Any[T{Nothing}(Internal(), h)]) && return T{Nothing}(Internal(), h)
    args = rpc(:Server, :plotargs, Any[h])
    return T{Tuple{map(typeof, args)...}}(Internal(), h)
end

struct RecipeStub <: Function
    T::Any
    name::Symbol
    src::String
    f::Symbol
end
Base.show(io::IO, r::RecipeStub) = print(io, r.f)
function register_recipe(c::Connection, r::RecipeStub)
    haskey(c.recipes, r.src) && return nothing
    T = r.T
    PLOT_TYPES[r.name] = T
    id = c.recipes[r.src] = newid!(c)       # for the whole session, not for the message being built
    c.fns[id] = h -> (plot!(recipe_plot(T, h)); nothing)
    rpc(:Server, :register, Any[r.src, r.name, id])
    return nothing
end
function register_recipes(c::Connection)
    ms = methods(recipe_stub)
    length(ms) == length(c.recipes) && return nothing
    for m in ms
        K = Base.unwrap_unionall(m.sig).parameters[2]           # Type{<:K}
        register_recipe(c, Base.invokelatest(recipe_stub, Base.unwrap_unionall(Base.unwrap_unionall(K).parameters[1].ub).name.wrapper))
    end
    return nothing
end
function call_recipe(r::RecipeStub, args::Vector{Any}, kws)
    register_recipe(connection(), r)
    return rpc(:Server, :recipe, Any[r.src, r.f, session_arguments(r.T, args)...], kws)
end

# Makie converts in the server, which does not know a method such as
# `convert_arguments(::Type{<:MyRecipe}, x::Vector)`. It asks the session for wrapped arguments.
function session_arguments(T, args::Vector{Any})
    has_method = any(methods(convert_arguments)) do m
        m.module !== @__MODULE__() && Type{T} <: Base.rewrap_unionall(Base.unwrap_unionall(m.sig).parameters[2], m.sig)
    end
    has_method || return args
    first_data = !isempty(args) && args[1] isa Handle && !(args[1] isa ServerObservable) ? 2 : 1
    data = map(mirrored, args[first_data:end])
    user_method(convert_arguments, Any[T, map(x -> x isa AbstractObservable ? x[] : x, data)...]) || return args
    wrap(x) = x isa AbstractObservable ? map(SessionValue, x) : SessionValue(x)
    return Any[args[1:(first_data - 1)]; map(wrap, data)]
end
(r::RecipeStub)(@nospecialize(args...)) = call_recipe(r, Any[args...], NO_KW)
Core.kwcall(@nospecialize(kw::NamedTuple), r::RecipeStub, @nospecialize(args...)) =
    call_recipe(r, Any[args...], kwvector(kw))

# A package declares `function myplot end` and its extension imports the name, so the recipe
# adds a method to that function; otherwise the recipe defines the name.
function recipe_function(m::Module, f::Symbol, stub::Expr)
    imported = f in names(m; all = true, imported = true) && Base.binding_module(m, f) !== m
    imported || return :(const $(esc(f)) = $stub)
    return :($(esc(f))(args...; kw...) = call_recipe($stub, Any[args...], kwvector(kw)))
end

"""
    @recipe Name (arg1, arg2) begin attribute = default ... end

Makie's recipe macro. The attribute block is evaluated in the server, so it can use only
Makie names and literals; the `plot!` method runs in the calling session.
"""
macro recipe(args...)
    i = findfirst(a -> a isa Symbol, args)
    i === nothing && throw(ArgumentError("@recipe needs a name"))
    name = args[i]
    src = string(Expr(:macrocall, Symbol("@recipe"), nothing, map(a -> a isa Expr ? Base.remove_linenums!(a) : a, args)...))
    lower = Symbol(lowercase(string(name)))
    bang = Symbol(lower, :!)
    T = esc(name)
    K = esc(Symbol(name, :Kind))
    stub(f) = :(RecipeStub($T, $(QuoteNode(name)), $src, $(QuoteNode(f))))
    return quote
        struct $K{A} end
        const $T{A} = Handle{PlotKind{$K{A}}}
        Core.@__doc__ $(recipe_function(__module__, lower, stub(lower)))
        $(recipe_function(__module__, bang, stub(bang)))
        $(@__MODULE__).recipe_stub(::Type{<:$K}) = $(stub(lower))
        nothing
    end
end
