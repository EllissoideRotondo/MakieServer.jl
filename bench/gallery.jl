const T = time(); const t0 = time_ns(); if ENV["BACKEND"] == "client"
    @eval using MakieServer.GLMakie
else
    @eval using GLMakie
end
GLMakie.activate!(visible = false)
const t1 = time_ns()
x = collect(0:0.05:10); z = [sin(i) * cos(j) for i in x, j in x]
f = Figure(size = (900, 600)); a = Axis(f[1, 1]; title = "t")
k = Observable(1.0); y = @lift sin.($k .* x)
lines!(a, x, y; label = "sin"); scatter!(a, x, cos.(x); label = "cos", markersize = 5); axislegend(a)
h = heatmap(f[1, 2], x, x, z; colormap = :viridis); Colorbar(f[1, 3], h.plot)
surface(f[2, 1:2], x, x, z; axis = (type = Axis3,))
k[] = 2.0
save(ENV["OUT"] * "/" * ENV["BACKEND"] * "_b.png", f)
const t2 = time_ns(); println("STAGE ", (t1 - t0) / 1.0e9, " ", (t2 - t1) / 1.0e9)
