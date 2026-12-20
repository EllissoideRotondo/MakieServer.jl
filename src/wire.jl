# Types that cross the socket. The server loads this package too, so both sides agree on them.

struct HandleRef         # an object that lives in the server
    id::Int
    kind::Symbol
    plot::Bool           # kind names a plot type
end
struct ObsRef            # an Observable that lives in the client
    id::Int
    val::Any
    any::Bool            # the type of the value can change
end
struct FnRef             # a function that lives in the client
    id::Int
end
struct ForeignRef        # a client value of a type that the server does not know
    id::Int
    type::String
end
struct SpecRef           # a call of Makie.SpecApi
    name::Symbol
    args::Vector{Any}
    kws::Vector{Pair{Symbol, Any}}
end
struct Automatic end     # Makie.automatic
const automatic = Automatic()
struct EnumValue         # a value of a Makie enum, such as Mouse.left
    mod::Symbol
    name::Symbol
end

"A Makie function, type or constant, by name."
struct Stub{F} <: Function      # one type per name, so a method of the user belongs to one function
    mod::Symbol
    name::Symbol
    Stub(mod::Symbol, name::Symbol) = new{mod === :PlotType ? mod : Symbol(mod, :., name)}(mod, name)
end
Base.show(io::IO, s::Stub) = print(io, s.mod, ".", s.name)
Base.show(io::IO, ::MIME"text/plain", s::Stub) = print(io, s.mod, ".", s.name, " (runs in MakieServer)")

for (name, abstract, parent) in TRAITS
    super = name === :ConversionTrait ? :Any : parent
    @eval $(abstract ? :(abstract type $name <: $super end) : :(struct $name <: $super end))
end

# A broadcast of a point with numbers gives a point.
struct FixedStyle{P, N} <: Broadcast.AbstractArrayStyle{1} end
FixedStyle{P, N}(::Val{1}) where {P, N} = FixedStyle{P, N}()
FixedStyle{P, N}(::Val{M}) where {P, N, M} = Broadcast.DefaultArrayStyle{M}()
Base.BroadcastStyle(::FixedStyle{P, N}, ::FixedStyle{Q, N}) where {P, Q, N} = FixedStyle{Point, N}()
function Base.copy(bc::Broadcast.Broadcasted{FixedStyle{P, N}}) where {P, N}
    if axes(bc) == (Base.OneTo(N),)
        values = ntuple(i -> bc[i], Val(N))
        values isa NTuple{N, Number} && return P(values)
    end
    return copy(convert(Broadcast.Broadcasted{Broadcast.DefaultArrayStyle{1}}, bc))
end

# Fixed-size vectors with the memory layout of GeometryBasics, which takes 0.2 s to load.
for P in (:Point, :Vec)
    @eval begin
        struct $P{N, T <: Number} <: AbstractVector{T}
            data::NTuple{N, T}
            $P{N, T}(x::NTuple{N, Any}) where {N, T <: Number} = new{N, T}(map(T, x))
        end
        $P{N, T}(x::Vararg{Number, N}) where {N, T <: Number} = $P{N, T}(x)
        $P{N, T}(x::Number) where {N, T <: Number} = $P{N, T}(ntuple(_ -> x, Val(N)))
        $P{N, T}(x::AbstractVector) where {N, T <: Number} = $P{N, T}(ntuple(i -> x[i], Val(N)))
        $P{N}(x::NTuple{N, Number}) where {N} = $P{N, promote_type(map(typeof, x)...)}(x)
        $P{N}(x::Vararg{Number, N}) where {N} = $P{N}(x)
        $P{N}(x::AbstractVector{T}) where {N, T} = $P{N, T}(x)
        $P(x::NTuple{N, Number}) where {N} = $P{N}(x)
        $P(x::Number...) = $P(x)
        Base.size(::$P{N}) where {N} = (N,)
        Base.@propagate_inbounds Base.getindex(p::$P, i::Int) = p.data[i]
        Base.convert(::Type{$P{N, T}}, x::Union{Tuple, AbstractVector}) where {N, T <: Number} = $P{N, T}(x)
        Base.convert(::Type{$P{N, T}}, x::$P{N, T}) where {N, T <: Number} = x
        Base.:-(a::$P) = $P(map(-, a.data))
        Base.:*(a::$P, s::Number) = $P(map(x -> x * s, a.data))
        Base.:*(s::Number, a::$P) = a * s
        Base.:/(a::$P, s::Number) = $P(map(x -> x / s, a.data))
        Base.zero(::Type{$P{N, T}}) where {N, T <: Number} = $P{N, T}(ntuple(_ -> zero(T), Val(N)))
        Base.BroadcastStyle(::Type{<:$P{N}}) where {N} = FixedStyle{$P, N}()
        Base.rand(rng::AbstractRNG, ::Random.SamplerType{$P{N, T}}) where {N, T <: Number} =
            $P{N, T}(ntuple(_ -> rand(rng, T), Val(N)))
        Base.randn(rng::AbstractRNG, ::Type{$P{N, T}}) where {N, T <: Number} =
            $P{N, T}(ntuple(_ -> randn(rng, T), Val(N)))
    end
end
const FixedVec{N, T} = Union{Point{N, T}, Vec{N, T}}
for op in (:+, :-)
    @eval Base.$op(a::Vec{N}, b::Vec{N}) where {N} = Vec(map($op, a.data, b.data))
    @eval Base.$op(a::FixedVec{N}, b::FixedVec{N}) where {N} = Point(map($op, a.data, b.data))
end
Base.isnan(p::FixedVec) = any(isnan, p.data)
Base.isinf(p::FixedVec) = any(isinf, p.data)
Base.isfinite(p::FixedVec) = all(isfinite, p.data)
const Point2{T} = Point{2, T}
const Point3{T} = Point{3, T}
const Vec2{T} = Vec{2, T}
const Vec3{T} = Vec{3, T}
const Vec4{T} = Vec{4, T}
const Point2f = Point{2, Float32}
const Point3f = Point{3, Float32}
const Point4f = Point{4, Float32}
const Point2d = Point{2, Float64}
const Point3d = Point{3, Float64}
const Vec2f = Vec{2, Float32}
const Vec3f = Vec{3, Float32}
const Vec4f = Vec{4, Float32}
const Vec2d = Vec{2, Float64}
const Vec3d = Vec{3, Float64}

const RGBf = RGB{Float32}
const RGBAf = RGBA{Float32}

from_base(T) = Base.moduleroot(parentmodule(T)) in (Base, Core)
is_base_function(@nospecialize(f)) =
    Base.issingletontype(typeof(f)) && from_base(typeof(f)) && isempty(typeof(f).parameters)

# Packages that Makie loads, so the server can read values of their types.
const SERVER_PACKAGES = (
    :ColorSchemes, :ColorTypes, :FixedPointNumbers, :GeometryBasics, :IntervalSets, :StaticArraysCore, :Unitful,
)
in_server_package(T) = nameof(Base.moduleroot(parentmodule(T))) in SERVER_PACKAGES
known_to_server(T::Type) = T isa DataType && (from_base(T) || in_server_package(T)) &&
    all(p -> !(p isa Type) || known_to_server(p), T.parameters)
"Return whether the session can send values of the package type `T` unchanged."
shipped(T::Type) = T isa DataType && in_server_package(T) && known_to_server(T)

"Return whether values of type `T` can be sent unchanged."
plain(T::Type) =
if T <: Union{FixedVec, RGBf, RGBAf, EnumValue, LaTeXString, Automatic, ConversionTrait}
    true
elseif T <: Tuple
    isconcretetype(T) && all(plain, fieldtypes(T))
elseif T <: Union{Number, AbstractString, Symbol, Nothing, Missing, Char, AbstractRange}
    from_base(T) && all(p -> !(p isa Type) || plain(p), T.parameters)
else
    nameof(Base.moduleroot(parentmodule(T))) === :Dates
end

"""
Return the bytes of a message with the given `parts`. Nothing is sent if their serialization fails.

A session sends its calls, `(:call, ids, released, released_obs)` and `(mod, name, args, kws)`,
and the results of its functions, `(:ret, ids)` and the value, in two parts. The server can
always read the first, so it knows what the message is when the second has an unknown type.
"""
function pack(@nospecialize(parts...))
    buf = IOBuffer()
    write(buf, Int64(0))
    foreach(x -> serialize(buf, x), parts)
    n = position(buf)
    seekstart(buf)
    write(buf, Int64(n - 8))
    return take!(buf)
end

# An interrupt between or within these transfers would leave half a message in the socket.
send_packed(io::IO, bytes::Vector{UInt8}) = (disable_sigint(() -> write(io, bytes)); nothing)
send(io::IO, @nospecialize(msg)) = send_packed(io, pack(msg))

receive(io::IO) = receive_parts(io)[1]
"Return the first part of a message and the buffer from which `read_body` reads the second."
function receive_parts(io::IO)
    n = read(io, Int64)
    buf = IOBuffer(disable_sigint(() -> read(io, n)))
    return deserialize(buf), buf
end
function read_body(buf::IOBuffer, what::String)
    try
        return deserialize(buf)
    catch e
        error("the server cannot read the $what: ", sprint(showerror, e))
    end
end

"Ids of collected objects; finalizers add to it, so it never blocks."
struct ReleaseQueue
    lock::Threads.SpinLock
    ids::Vector{Int}
end
ReleaseQueue() = ReleaseQueue(Threads.SpinLock(), Int[])
function trypush!(q::ReleaseQueue, id::Int)
    trylock(q.lock) || return false
    try
        push!(q.ids, id)
    finally
        unlock(q.lock)
    end
    return true
end
putback!(q::ReleaseQueue, ids::Vector{Int}) = (@lock q.lock append!(q.ids, ids); nothing)
function drain!(q::ReleaseQueue)
    isempty(q.ids) && return Int[]
    @lock q.lock begin
        ids = copy(q.ids)
        empty!(q.ids)
        return ids
    end
end
