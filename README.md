# MakieServer.jl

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

## Server control

Start the server at login, or whenever you want to pay the cost, from a shell:

```
julia -m MakieServer start
```

The commands `status`, `stop` and `restart` work in the same way. `MakieServer.start()`, `MakieServer.status()`, `MakieServer.stop()` and `MakieServer.restart()` do the same from Julia. The server uses about 1.5 GB of memory. Stopping it closes the windows of every session.

## Other packages with Makie recipes

SciMLBase.jl needs no setup. For another package that has a Makie extension, load the extension once in the script:

```julia
using MakieServer, MakieServer.GLMakie, MyPackage

MakieServer.load_extension(MyPackage)
```

## How it works

Figures, axes and plots live in the server, and the session holds typed handles to them, so that `ax isa Axis` and dispatch on plot types work. Your functions run in your session: the server calls back for a `lift`, an event handler, the body of a recipe or a conversion of your own type. Code that you write for these functions therefore compiles in each new session, as any Julia code does.

## Limits

- A plot type or option that the server has not drawn since its start compiles on first use, then stays compiled until the server stops.
- Every property access is a message to the server, about 30 µs each. Pass arrays, not loops over single points.
- The server handles one call at a time, so a slow callback delays the other sessions.
- The attribute block of `@recipe` is evaluated in the server and can use only Makie names and literals.
- Makie does not choose the axis type for an array type of your own; pass, for example, `axis = (; type = Axis3)`.
- Unitful axes are not supported.

Timings and the scripts that compare the output with that of Makie are in [bench](bench/README.md).

## Acknowledgements

All drawing is done by [Makie.jl](https://github.com/MakieOrg/Makie.jl). The idea of a plotting process that outlives the script comes from [Gnuplot.jl](https://github.com/gcalderone/Gnuplot.jl).
