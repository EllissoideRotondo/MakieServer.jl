# Comparison with Makie

Each script draws the same figures with MakieServer (`BACKEND=client`) and with Makie (`BACKEND=vanilla`) and writes PNG files to the directory `OUT`. The files of the two runs are identical byte for byte.

```
OUT=/tmp BACKEND=client  julia --project=bench/client  bench/simple.jl
OUT=/tmp BACKEND=vanilla julia --project=bench/vanilla bench/simple.jl
```

The table gives the time from the launch of Julia to its exit, with the server already running. The first two rows are medians of five runs, after one run that is not counted. The others are single runs, each with a server started just before, and their client time includes the compilation in the server of plots that it had not drawn before. Julia 1.13.4, Makie 0.24.17, Linux, hidden windows.

| Script | Content | MakieServer | Makie |
|:--|:--|--:|--:|
| `simple.jl` | one line plot | 0.40 s | 4.19 s |
| `gallery.jl` | lines, scatter, heat map, surface, `@lift` | 0.90 s | 8.00 s |
| `recipe.jl` | user recipes | 4.7 s | 9.2 s |
| `features.jl` | layouts, ticks, observables | 5.8 s | 14.7 s |
| `unseen.jl` | six figures | 4.0 s | 32.4 s |
| `heldout.jl` | five figures | 6.2 s | 33.1 s |

`sciml.jl` draws solutions of OrdinaryDiffEq and uses the environments `bench/sciml` and `bench/sciml_vanilla`.
