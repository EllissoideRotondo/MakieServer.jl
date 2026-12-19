# MakieServer.jl

MakieServer.jl is a client for [Makie](https://docs.makie.org) that draws in a separate Julia process, the server, which stays warm between scripts. Loading Makie and compiling the first plot takes several seconds in each new Julia session; the server pays that cost when it starts, and every later script connects to it in a fraction of a second. Scripts contain ordinary Makie code, and all Julia sessions of a user share one server.

The package suits work in which short scripts are started many times. In one long REPL session, Makie itself costs its load time only once and is the simpler choice. For a browser or a remote machine, use WGLMakie.

## Installation

```julia
pkg> add https://github.com/EllissoideRotondo/MakieServer.jl
```

The package is tested on Linux and Windows with Julia 1.13 and Makie 0.24. The first start of the server installs and precompiles GLMakie and CairoMakie in an environment of its own, which takes some minutes. The project of a script does not need Makie as a dependency.

## Contents

### Tutorial

The tutorial draws a figure with a slider, saves it and opens a window.

```@contents
Pages = ["getting_started.md"]
Depth = 2
```

### Tasks

These pages cover the control of the server and the use of recipes, including those of other packages.

```@contents
Pages = ["howto/server.md", "howto/recipes.md"]
Depth = 2
```

### Background and reference

The explanation says which code runs where, and what follows from it.

```@contents
Pages = ["explanation.md", "api.md"]
Depth = 2
```

## Contributing

Report a defect or ask a question in the [issue tracker](https://github.com/EllissoideRotondo/MakieServer.jl/issues). A report is most useful with a script that also runs with Makie itself, so that the two outputs can be compared.
