# Comparison with Makie

Each script draws the same figures with MakieServer (`BACKEND=client`) and with Makie (`BACKEND=vanilla`) and writes PNG files to the directory `OUT`. The files of the two runs are identical byte for byte.

```
OUT=/tmp BACKEND=client  julia --project=bench/client  bench/simple.jl
OUT=/tmp BACKEND=vanilla julia --project=bench/vanilla bench/simple.jl
```

The table gives the time from the launch of Julia to its exit, with the server already running. The first two rows are medians of five runs. The others are single runs, and their client time includes the compilation in the server of plots that it had not drawn before. Julia 1.13.4, Makie 0.24.17, Linux, hidden windows.

| Script | Content | MakieServer | Makie |
|:--|:--|--:|--:|
| `simple.jl` | one line plot | 0.34 s | 4.04 s |
| `gallery.jl` | lines, scatter, heat map, surface, `@lift` | 0.78 s | 7.80 s |
| `recipe.jl` | user recipes | 4.6 s | 9.1 s |
| `features.jl` | layouts, ticks, observables | 4.2 s | 14.6 s |
| `unseen.jl` | six figures | 4.0 s | 33.6 s |
| `heldout.jl` | five figures | 6.0 s | 33.7 s |

`sciml.jl` draws solutions of OrdinaryDiffEq and uses the environments `bench/sciml` and `bench/sciml_vanilla`.
