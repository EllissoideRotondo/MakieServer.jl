module MakieServerGeometryBasicsExt

using MakieServer: MakieServer, FixedVec
using GeometryBasics: GeometryBasics as GB

const Points{N, T} = AbstractVector{<:MakieServer.Point{N, T}}

geometry(p::MakieServer.Point{N, T}) where {N, T} = GB.Point{N, T}(p.data)
geometry(v::MakieServer.Vec{N, T}) where {N, T} = GB.Vec{N, T}(v.data)
geometry(x::AbstractVector{<:Union{FixedVec, AbstractVector{<:FixedVec}}}) = map(geometry, x)

GB.Point(p::FixedVec{N, T}) where {N, T} = GB.Point{N, T}(p.data)
GB.Vec(p::FixedVec{N, T}) where {N, T} = GB.Vec{N, T}(p.data)

GB.HyperRectangle(points::Points) = GB.HyperRectangle(geometry(points))
GB.HyperRectangle{N, T}(points::Points) where {N, T} = GB.HyperRectangle{N, T}(geometry(points))
GB.HyperSphere(center::MakieServer.Point, r::Number) = GB.HyperSphere(geometry(center), r)
GB.HyperSphere{N}(center::MakieServer.Point{N}, r::Number) where {N} = GB.HyperSphere(geometry(center), r)
GB.Cylinder(a::MakieServer.Point{3}, b::MakieServer.Point{3}, r::Number) = GB.Cylinder(geometry(a), geometry(b), r)
GB.Line(a::MakieServer.Point{N}, b::MakieServer.Point{N}) where {N} = GB.Line(geometry(a), geometry(b))
GB.Triangle(a::P, b::P, c::P) where {P <: MakieServer.Point} = GB.Triangle(geometry(a), geometry(b), geometry(c))
GB.Polygon(points::Points) = GB.Polygon(geometry(points))
GB.Polygon(points::Points, holes::AbstractVector{<:Points}) = GB.Polygon(geometry(points), geometry(holes))
GB.LineString(points::Points) = GB.LineString(geometry(points))
GB.MultiPoint(points::Points) = GB.MultiPoint(geometry(points))
GB.Mesh(points::Points, faces::AbstractVector{<:GB.AbstractFace}; kws...) = GB.Mesh(geometry(points), faces; kws...)

GB.coordinates(points::Points) = geometry(points)
GB.triangle_mesh(points::Points; kws...) = GB.triangle_mesh(geometry(points); kws...)
GB.earcut_triangulate(polygon::AbstractVector{<:Points}) = GB.earcut_triangulate(geometry(polygon))
GB.connect(points::Points, faces::AbstractVector{<:GB.AbstractFace}) = GB.connect(geometry(points), faces)
GB.connect(points::Points, args...) = GB.connect(geometry(points), args...)
GB.area(points::Points, faces::AbstractVector{<:GB.AbstractFace}) = GB.area(geometry(points), faces)

Base.in(p::MakieServer.Point, shape::GB.GeometryPrimitive) = in(geometry(p), shape)
Base.:+(shape::GB.HyperRectangle{N}, v::MakieServer.Vec{N}) where {N} = shape + geometry(v)
Base.:-(shape::GB.HyperRectangle{N}, v::MakieServer.Vec{N}) where {N} = shape - geometry(v)

end
