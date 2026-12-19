# Server, windows and memory

## Start and stop the server

The first plot of a script starts the server. To pay the cost in advance, for example at login, start it from a shell:

```
julia -m MakieServer start
```

The commands `stop`, `restart` and `status` have the same form. Run them in a project that contains MakieServer. From Julia, call [`MakieServer.start`](@ref), [`MakieServer.stop`](@ref), [`MakieServer.restart`](@ref) and [`MakieServer.status`](@ref).

Restart the server after an update of MakieServer. Stopping the server closes the windows of every session.

If the server does not start, read its log. The error message gives the path.

## Keep a window open after the script

```julia
display(fig; keep = true)
```

The window shows the last state of the figure. Functions of the script, such as a `lift` or a button handler, no longer run, because the session has ended.

## Free the memory of a figure

The server frees an object after the session has dropped its last handle. To free a large figure at once, call [`MakieServer.release!`](@ref):

```julia
MakieServer.release!(fig)
```

## Use a separate server

Set the environment variable `MAKIESERVER_SOCKET` to the path of a file that does not exist; the server creates it. Sessions with the same path share a server.
