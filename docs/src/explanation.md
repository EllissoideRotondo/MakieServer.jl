# How it works

## Where code runs

Figures, axes and plots live in the server, while the script holds typed handles to them. A call such as `lines!(ax, x, y)` sends its name and arguments through a Unix socket (a named pipe on Windows), and the server returns a handle to the plot. Because a handle carries the type of its object, dispatch on `Axis` or on a plot type works as it does with Makie.

The functions of the script run in its own session. When the server needs one of them, for a `lift`, an event handler, the body of a recipe or the conversion of a type that it does not know, it calls back through the socket and waits for the result. No code is copied to the server, so a function can use every package and every variable of the session; the price is that it compiles in each new session, as any Julia code does.

## What compiles, and when

The server is precompiled with a set of common plots, which are fast from the first call. Other plot types and options compile on their first use, after which they stay compiled until the server stops. The cost is therefore paid once for all sessions rather than once for each script.

Measured times are in the [benchmark notes](https://github.com/EllissoideRotondo/MakieServer.jl/blob/main/bench/README.md).

## Separation of sessions

Each session has its own current figure, theme and back end. The server handles one call at a time, however, so a slow callback in one session delays the others. The socket, or on Windows the file that holds the random name of the pipe, is in a directory that only the user can read, since both sides execute what they receive.

## Limits

- MakieServer does not load GeometryBasics, which would make each script start more slowly, so it has its own `Point` and `Vec` types. A script that also loads GeometryBasics must qualify the shared names, for example `import GeometryBasics as GB`. Plots accept the values of both, and an extension lets the constructors and the common functions of GeometryBasics accept the points of MakieServer, as in `GB.Polygon(points)`.
- Every property access is a message to the server, about 30 µs each. Pass arrays, not loops over single points.
- The attribute block of `@recipe` can use only Makie names and literals.
- Makie does not choose the axis type for an array type of the session; pass, for example, `axis = (; type = Axis3)`.
- WGLMakie and RPRMakie are not available.
- The server uses about 1.5 GB of memory.
