const T = time(); const t0 = time_ns(); if ENV["BACKEND"] == "client"
    @eval using MakieServer.GLMakie
else
    @eval using GLMakie
end
GLMakie.activate!(visible = false)
const t1 = time_ns()
x = collect(0:0.01:10)
fig, ax, l = lines(x, sin.(x); color = :red, axis = (title = "sine", xlabel = "t"))
save(ENV["OUT"] * "/" * ENV["BACKEND"] * "_b.png", fig)
const t2 = time_ns(); println("STAGE ", (t1 - t0) / 1.0e9, " ", (t2 - t1) / 1.0e9)
