# Handles behave like the object they name.
Base.getproperty(@nospecialize(h::Handle), n::Symbol) = rpc(:Base, :getproperty, Any[h, n])
Base.setproperty!(@nospecialize(h::Handle), n::Symbol, @nospecialize(v)) = (rpc(:Base, :setproperty!, Any[h, n, v]); v)
Base.propertynames(@nospecialize(h::Handle)) = Tuple(rpc(:Server, :propertynames, Any[h]))
Base.setindex!(@nospecialize(h::Handle), @nospecialize(v), @nospecialize(i...)) = (rpc(:Base, :setindex!, Any[h, v, i...]); v)
Base.iterate(@nospecialize(h::Handle), st = 1) = rpc(:Server, :iterate, Any[h, st])
for f in (
        :getindex, :length, :size, :firstindex, :lastindex, :first, :last, :keys, :values, :haskey, :get,
        :isopen, :close, :empty!, :delete!, :push!, :pop!, :append!, :insert!, :deleteat!, :notify, :copy, :!,
    )
    @eval Base.$f(@nospecialize(h::Handle), @nospecialize(args...); kw...) = rpc(:Base, $(QuoteNode(f)), Any[h, args...], kwvector(kw))
end
Base.first(@nospecialize(h::Handle), n::Integer) = rpc(:Base, :first, Any[h, n])
Base.last(@nospecialize(h::Handle), n::Integer) = rpc(:Base, :last, Any[h, n])
Base.lastindex(@nospecialize(h::Handle), d::Int) = rpc(:Base, :lastindex, Any[h, d])
for f in (:filter, :findfirst, :findlast, :findall)
    @eval Base.$f(f::Function, h::Handle) = $f(f, collect(h))
end
Base.in(@nospecialize(x), h::Handle) = rpc(:Base, :in, Any[x, h])
Base.:(==)(a::Handle, b::Handle) = a === b || rpc(:Base, :(===), Any[a, b])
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
function mirror(h::Handle)
    o = Observable{Any}(h[])
    on(v -> (o[] = v; nothing), h)
    return o
end
mirror(o::AbstractObservable) = o
lift(@nospecialize(f), o::AbstractObservable, os::AbstractObservable...; kw...) = map(f, o, os...; kw...)
lift(@nospecialize(f), o::Union{Handle, AbstractObservable}, os::Union{Handle, AbstractObservable}...; kw...) =
    map(f, mirror(o), map(mirror, os)...; kw...)
Observables.onany(@nospecialize(f), h::Handle, os::Union{Handle, AbstractObservable}...; kw...) =
    onany(f, mirror(h), map(mirror, os)...; kw...)

macro lift(ex)
    obs = Any[]
    names = Symbol[]
    walk(x) = x
    function walk(x::Expr)
        if x.head === :$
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

macro colorant_str(s)
    return :(rpc(:Server, :colorant, Any[$s]))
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
    id = c.recipes[r.src] = register_fn!(c, h -> (plot!(recipe_plot(T, h)); nothing))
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
    return rpc(:Server, :recipe, Any[r.src, r.f, args...], kws)
end
(r::RecipeStub)(@nospecialize(args...)) = call_recipe(r, Any[args...], NO_KW)
Core.kwcall(@nospecialize(kw::NamedTuple), r::RecipeStub, @nospecialize(args...)) =
    call_recipe(r, Any[args...], kwvector(kw))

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
    return quote
        struct $K{A} end
        const $T{A} = Handle{PlotKind{$K{A}}}
        const $(esc(lower)) = RecipeStub($T, $(QuoteNode(name)), $src, $(QuoteNode(lower)))
        const $(esc(bang)) = RecipeStub($T, $(QuoteNode(name)), $src, $(QuoteNode(bang)))
        $(@__MODULE__).recipe_stub(::Type{<:$K}) = $(esc(lower))
        nothing
    end
end
