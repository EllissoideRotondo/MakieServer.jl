# MakieServer.jl

[![CI](https://github.com/EllissoideRotondo/MakieServer.jl/actions/workflows/CI.yml/badge.svg)](https://github.com/EllissoideRotondo/MakieServer.jl/actions/workflows/CI.yml)
[![Documentation](https://img.shields.io/badge/docs-dev-blue.svg)](https://ellissoiderotondo.github.io/MakieServer.jl/dev/)
[![Aqua QA](https://juliatesting.github.io/Aqua.jl/dev/assets/badge.svg)](https://github.com/JuliaTesting/Aqua.jl)

MakieServer.jl is a client for [Makie](https://docs.makie.org) that draws in a separate Julia process, shared by all sessions of a user. The server pays the cost of loading Makie and compiling the first plot once, when it starts; a script then connects to it in a fraction of a second and contains ordinary Makie code.

Features include:

- the GLMakie and CairoMakie back ends, with interactive windows, `save` and `record`
- observables, `@lift`, and interactive blocks such as `Slider` and `Menu`
- recipes, `convert_arguments` for your own types, and `Makie.SpecApi`
- `plot(sol)` for SciML solutions, and the Makie extensions of other packages

The package suits short scripts that are started many times; for one long REPL session, Makie itself is the simpler choice. It is experimental, and tested on Linux and Windows with Julia 1.13 and Makie 0.24.

Most of the code, tests and documentation was written by an AI assistant (Claude) under human direction, and has not had a full independent review.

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
| One line plot | 4.19 s | 0.40 s | 10x |
| Lines, scatter, heat map, surface and `@lift` | 8.00 s | 0.90 s | 8.9x |
| Five figures that the server has not drawn before | 33.1 s | 6.2 s | 5.4x |

Measured with Julia 1.13.4 and Makie 0.24.17 on Linux; the first two rows are medians of five runs, the third is a single run. The scripts and further results are in [bench](bench/README.md).

## Documentation

The [manual](https://ellissoiderotondo.github.io/MakieServer.jl/dev/) has a tutorial, guides to the control of the server and to recipes and other packages, an explanation of which code runs in which process, and the reference of the functions that MakieServer adds. Everything else is in the [documentation of Makie](https://docs.makie.org).

## Limits

- The server uses about 1.5 GB of memory, and stopping it closes the windows of every session.
- A plot type that the server has not drawn since its start compiles on first use.
- The server handles one call at a time, so a slow callback delays the other sessions.

The manual has the [full list](https://ellissoiderotondo.github.io/MakieServer.jl/dev/explanation/#Limits).
