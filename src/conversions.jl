# Makie's conversion interface. Makie runs the conversion in the server and asks the session
# only for arguments that live here, so the methods below serve direct calls.

"Return whether a package or the user, rather than MakieServer, defines the method that `f(args...)` calls."
function user_method(f, args)
    m = try
        which(f, Tuple{map(Core.Typeof, args)...})
    catch
        return true        # ambiguous: let the call report it
    end
    return m.module !== @__MODULE__
end

for f in (:convert_arguments, :convert_single_argument, :plottype, :used_attributes, :conversion_trait, :expand_dimensions)
    @eval begin
        """
            Makie.$($(string(f)))(args...)

        Makie's conversion function. Add methods for your own types as with Makie; they run in
        the session.
        """
        $f(@nospecialize(args...); kw...) = rpc(:Makie, $(QuoteNode(f)), Any[args...], kwvector(kw))
    end
end

const NO_METHOD = :MakieServer_no_method
function conversion_hook(name::Symbol, args::Tuple, kws::Tuple)
    f = getglobal(@__MODULE__, name)
    user_method(f, args) || return NO_METHOD
    return f(args...; kws...)
end

# Plot types, by name in the server. A recipe is added when the session first uses it.
const PLOT_TYPES = Dict{Symbol, Any}(n => Plot{f} for (n, f) in PLOTS)
const PLOT_NAMES = Dict{Symbol, Symbol}(f => n for (n, f) in reverse(PLOTS))
plot_type(name::Symbol) = name === :Plot ? Plot{:plot} : get(() -> Plot{name}, PLOT_TYPES, name)

"Return the recipe function that `@recipe` defined together with the plot kind `T`."
function recipe_stub end

plot_kind(T::Type) = (P = Base.unwrap_unionall(T)) isa DataType ? Base.unwrap_unionall(P.parameters[1]).parameters[1] : nothing
function plot_name(T::Type)
    F = plot_kind(T)
    return F isa DataType ? recipe_stub(F.name.wrapper).name : F isa Symbol ? get(PLOT_NAMES, F, :Plot) : :Plot
end
function encode_plot_type(c::Connection, T::Type)
    plot_kind(T) isa DataType && register_recipes(c)
    return Stub(:PlotType, plot_name(T))
end

handle_type(r::HandleRef) = r.plot ? concrete(plot_type(r.kind)) : Handle{r.kind}
concrete(T::Type) = T isa UnionAll ? T{Nothing} : T

# Abstract types of Makie and unions, such as `Block`.
group_type(types::Vector{Symbol}, plots::Bool) =
    Union{map(t -> Handle{t}, types)..., (plots ? (Plot,) : ())...}
const GROUP_TYPES = Pair{Symbol, Any}[n => group_type(types, plots) for (n, types, plots) in GROUPS]
function makie_type(T::Type)
    T <: Handle || return nothing
    T isa DataType && return type_name(T)
    i = findfirst(g -> g.second == T, GROUP_TYPES)
    return i === nothing ? nothing : GROUP_TYPES[i].first
end

"A plot, block or layout of `Makie.SpecApi`; the server builds it when it is used."
struct Spec
    name::Symbol
    args::Vector{Any}
    kws::Vector{Pair{Symbol, Any}}
    Spec(name::Symbol, @nospecialize(args...); kw...) = new(name, Any[args...], kwvector(kw))
end
struct SpecApiType end
const SpecApi = SpecApiType()
Base.getproperty(::SpecApiType, name::Symbol) = (args...; kw...) -> Spec(name, args...; kw...)

"Stand-in for the hook of `ComputePipeline`; a new object from the session always converts again."
module ComputePipeline
    is_same(@nospecialize(a), @nospecialize(b)) = false
end

# A Makie extension of another package is included in the module `m` with its imports changed:
# Makie becomes the stand-in, and the dependencies of the package are found through the package.
function redirect_imports(m::Module, pkg::Module)
    function path(p::Expr)
        root, rest = p.args[1], p.args[2:end]
        root in (:., :Base, :Core) && return p
        root in (:Makie, :GLMakie, :CairoMakie) && return Expr(:., :., :., :MakieServer, root, rest...)
        root === :GeometryBasics && return Expr(:., :., :., :MakieServer, :Makie, rest...)
        if !isdefined(m, root)
            id = Base.identify_package(pkg, string(root))
            id === nothing && return p
            Core.eval(m, :(const $root = $(Base.require(id))))
        end
        return Expr(:., :., :., root, rest...)
    end
    clause(c) = c.head === :. ? path(c) : Expr(c.head, clause(c.args[1]), c.args[2:end]...)
    walk(x) = x
    walk(x::Expr) = x.head in (:using, :import) ? Expr(x.head, map(clause, x.args)...) : Expr(x.head, map(walk, x.args)...)
    return walk
end

"Include the Makie extension of `pkg` in the module `m`, which must define `MakieServer`."
function include_extension(m::Module, pkg::Module)
    name = nameof(pkg)
    isdefined(m, name) || Core.eval(m, :(const $name = $pkg))
    Base.include(redirect_imports(m, pkg), m, makie_extension(pkg))
    return nothing
end

function makie_extension(pkg::Module)
    root = pkgdir(pkg)
    project = TOML.parsefile(joinpath(root, "Project.toml"))
    for (name, triggers) in get(project, "extensions", Dict())
        ts = triggers isa String ? [triggers] : triggers
        any(in(("Makie", "GLMakie", "CairoMakie")), ts) || continue
        for file in (joinpath(root, "ext", name * ".jl"), joinpath(root, "ext", name, name * ".jl"))
            isfile(file) && return file
        end
    end
    throw(ArgumentError("$pkg has no extension for Makie"))
end

"""
    MakieServer.load_extension(MyPackage)

Load the Makie extension of `MyPackage` for this session, so that its plot recipes and
conversions work with MakieServer. SciMLBase needs no call.
"""
function load_extension(pkg::Module)
    m = Module(Symbol(nameof(pkg), :MakieServerExt))
    Core.eval(m, :(const MakieServer = $(@__MODULE__)))
    return include_extension(m, pkg)
end
