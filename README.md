# MakieServer.jl

[![CI](https://github.com/EllissoideRotondo/MakieServer.jl/actions/workflows/CI.yml/badge.svg)](https://github.com/EllissoideRotondo/MakieServer.jl/actions/workflows/CI.yml)
[![Documentation](https://img.shields.io/badge/docs-dev-blue.svg)](https://ellissoiderotondo.github.io/MakieServer.jl/dev/)
[![Aqua QA](https://juliatesting.github.io/Aqua.jl/dev/assets/badge.svg)](https://github.com/JuliaTesting/Aqua.jl)

MakieServer.jl is a client for [Makie](https://docs.makie.org) that draws in a separate Julia process, which stays warm between scripts. Loading Makie and compiling the first plot takes several seconds in each new Julia session; here one server pays that cost when it starts, and every later script connects to it in a fraction of a second. The script contains ordinary Makie code, and all Julia sessions of a user share the same server.

Features include:

- the GLMakie and CairoMakie back ends, with interactive windows, `save` and `record`
- observables, `lift`, `@lift`, `on` and interactive blocks such as `Slider`, `Button` and `Menu`
- recipes made with `@recipe`, `convert_arguments` for your own types, and `Makie.SpecApi`
- `plot(sol)` for the solutions of DifferentialEquations.jl and other SciML packages
- the Makie extensions of other packages, through `MakieServer.load_extension`

The package suits work in which short scripts are started many times. In one long REPL session, Makie itself costs its load time only once and is the simpler choice. For a browser or a remote machine, use WGLMakie.

The package is experimental. It is tested on Linux with Julia 1.13 and Makie 0.24.

## Installation

```julia
pkg> add https://github.com/EllissoideRotondo/MakieServer.jl
```

The first start of the server installs and precompiles GLMakie and CairoMakie in an environment of its own, which takes some minutes. Your project does not need Makie as a dependency.

## Quick start

Write `using MakieServer.GLMakie` in place of `using GLMakie`:

```julia
using MakieServer.GLMakie

x = range(0, 10; length = 200)
k = Observable(1.0)
fig, ax, l = lines(x, @lift(sin.($k .* x)); axis = (title = "Sine", xlabel = "x"))
k[] = 2.0
save("sine.png", fig)
wait(display(fig))      # until the window closes
```

The first plot starts the server if none runs. Use `using MakieServer.CairoMakie` for vector output.

A window closes when its script ends. To leave it open, call `display(fig; keep = true)`.

To pay the cost in advance, start the server from a shell with `julia -m MakieServer start`; `status`, `stop` and `restart` work in the same way.

## Speed

The table compares the time of a whole script, from the launch of Julia to its exit, with the server already running. Both write identical PNG files.

| Script | GLMakie | MakieServer | Speedup |
|:--|--:|--:|--:|
| One line plot | 4.04 s | 0.34 s | 12x |
| Lines, scatter, heat map, surface and `@lift` | 7.80 s | 0.78 s | 10x |
| Five figures that the server has not drawn before | 33.7 s | 6.0 s | 5.6x |

Measured with Julia 1.13.4 and Makie 0.24.17 on Linux; the first two rows are medians of five runs, the third is a single run. The scripts and further results are in [bench](bench/README.md).

## Documentation

The [manual](https://ellissoiderotondo.github.io/MakieServer.jl/dev/) has a tutorial, guides to the control of the server and to recipes and other packages, an explanation of which code runs in which process, and the reference of the functions that MakieServer adds. Everything else is in the [documentation of Makie](https://docs.makie.org).

## Limits

- The server uses about 1.5 GB of memory, and stopping it closes the windows of every session.
- A plot type that the server has not drawn since its start compiles on first use.
- The server handles one call at a time, so a slow callback delays the other sessions.
- Unitful axes are not supported.

The manual has the [full list](https://ellissoiderotondo.github.io/MakieServer.jl/dev/explanation/#Limits).

## Acknowledgements

All drawing is done by [Makie.jl](https://github.com/MakieOrg/Makie.jl). The idea of a plotting process that outlives the script comes from [Gnuplot.jl](https://github.com/gcalderone/Gnuplot.jl).
