# Getting started

In this tutorial we draw a curve whose frequency follows a slider, save the figure, and open it in a window.

## Load the package

A MakieServer script differs from a Makie script in its first line, where `using MakieServer.GLMakie` replaces `using GLMakie`:

```julia
using MakieServer.GLMakie
```

Everything that Makie exports is now available. The first plot starts the server if none runs; the first start after the installation takes some minutes, and later scripts connect at once.

## Draw the figure

We place an axis above a slider and compute the curve from the value of the slider:

```julia
fig = Figure(; size = (700, 450))
ax = Axis(fig[1, 1]; title = "Sine", xlabel = "x", ylabel = "sin(k x)")
k = Slider(fig[2, 1]; range = 0.5:0.1:5, startvalue = 1)

x = range(0, 10; length = 500)
lines!(ax, x, @lift(sin.($(k.value) .* x)); linewidth = 3)
```

`Figure`, `Axis` and `Slider` return handles to objects in the server. A handle has the type and the properties of the object: `ax isa Axis` is `true`, and `ax.title = "New title"` changes the title. The function in `@lift` runs in our session each time the slider moves.

## Save and display

We set the slider from code and save the figure:

```julia
set_close_to!(k, 2)
save("sine.png", fig)
```

![A sine curve above a slider](assets/sine.png)

`display` opens a window. The windows of a script close when the script ends, so the last line waits for the user to close the window:

```julia
wait(display(fig))
```

For vector output, write `using MakieServer.CairoMakie` and save to a `.pdf` or `.svg` file.
