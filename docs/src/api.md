# API reference

The modules `MakieServer.GLMakie` and `MakieServer.CairoMakie` provide the names of Makie, whose [documentation](https://docs.makie.org) applies. This page lists what MakieServer adds.

## Server

```@docs
MakieServer.start
MakieServer.stop
MakieServer.restart
MakieServer.status
```

## Figures

```@docs
Base.display(::MakieServer.Handle)
MakieServer.release!
```

## Packages

```@docs
MakieServer.load_extension
```
