# Solutions of OrdinaryDiffEq, drawn through the Makie extension of SciMLBase.
using OrdinaryDiffEqTsit5

function lorenz(u, p, t)
    return [p[1] * (u[2] - u[1]), u[1] * (p[2] - u[3]) - u[2], u[1] * u[2] - p[3] * u[3]]
end
prob = ODEProblem(lorenz, [1.0, 0.0, 0.0], (0.0, 20.0), (10.0, 28.0, 8 / 3))
sol = solve(prob, Tsit5())
decay = solve(ODEProblem((u, p, t) -> -u, 1.0, (0.0, 4.0)), Tsit5())
ensemble = EnsembleSolution([sol, solve(remake(prob; u0 = [1.01, 0.0, 0.0]), Tsit5())], 0.0, true)

t0 = time()
if get(ENV, "BACKEND", "client") == "client"
    using MakieServer.CairoMakie
else
    using CairoMakie
end
out = get(ENV, "OUT", mktempdir())
t1 = time()
f, ax, p = plot(sol)
axislegend(ax)
save(joinpath(out, "sol.png"), f)
t2 = time()
f = Figure()
lines(f[1, 1], sol; idxs = (1, 3))
scatter(f[1, 2], sol; idxs = 2, plotdensity = 100)
lines(f[2, 1], sol; idxs = (1, 2, 3), axis = (; type = Axis3))
lines(f[2, 2], decay; tspan = (1, 3), color = :red)
save(joinpath(out, "options.png"), f)
# Makie alone picks a 3D axis here, because an ensemble is a three-dimensional array.
save(joinpath(out, "ensemble.png"), plot(ensemble; idxs = 1, trajectories = 1:2, axis = (; type = Axis)).figure)
t3 = time()
println("load ", round(t1 - t0; digits = 2), "  plot(sol) ", round(t2 - t1; digits = 2), "  options ", round(t3 - t2; digits = 2))
