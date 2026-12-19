# A window to try with the mouse: move the slider, click the button, drag and zoom the axis.
using MakieServer.GLMakie

fig = Figure(; size = (800, 600))
ax = Axis(fig[1, 1:2]; title = "Clicks: 0")
frequency = Slider(fig[2, 1]; range = 0.5:0.1:5, startvalue = 1)
button = Button(fig[2, 2]; label = "New color")

x = range(0, 10; length = 500)
curve = lines!(ax, x, @lift(sin.($(frequency.value) .* x)); linewidth = 3)
on(button.clicks) do n
    ax.title = "Clicks: $n"
    curve.color = RGBf(rand(), rand(), rand())
end
on(events(fig).mousebutton) do event
    event.action == Mouse.press && println("pressed ", event.button, " at ", events(fig).mouseposition[])
end

wait(display(fig))
