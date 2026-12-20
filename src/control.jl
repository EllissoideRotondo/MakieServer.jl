"Return the path at which the server listens; `MAKIESERVER_SOCKET` overrides it."
socket_path() = abspath(        # the server has another working directory
    get(() -> joinpath(private_directory(), "makieserver-$(VERSION.major).$(VERSION.minor).sock"), ENV, "MAKIESERVER_SOCKET")
)
# Both sides deserialize what they read, so the socket is never in a directory of all users.
private_directory() = get(() -> mkpath(joinpath(first(DEPOT_PATH), "makieserver")), ENV, "XDG_RUNTIME_DIR")

# At `path` is a Unix socket or, on Windows, a file with the name of a pipe. Every user can list
# the pipes but not read this file, so the name is random.
@static if Sys.iswindows()
    function listen_at(path)
        name = "\\\\.\\pipe\\makieserver-" * string(rand(Random.RandomDevice(), UInt128); base = 16)
        server = listen(name)
        write(path * ".new", name)
        mv(path * ".new", path; force = true)
        return server
    end
    connect_to(path) = connect(read(path, String))
else
    function listen_at(path)
        server = listen(path)
        chmod(path, 0o600)
        return server
    end
    connect_to(path) = connect(path)
end

try_connect(path) =
try
    ispath(path) ? connect_to(path) : nothing
catch e
    e isa Union{Base.IOError, SystemError} || rethrow()
    nothing
end

# Windows does not remove a file that another session reads. A path without a server is harmless.
function remove_path(path)
    try
        rm(path; force = true)
    catch e
        e isa Base.IOError || rethrow()
    end
    return nothing
end

hello(kind::Symbol) = (kind, getpid(), PROTOCOL, rand(UInt))

function request(kind::Symbol)
    io = try_connect(socket_path())
    io === nothing && return nothing
    try
        send(io, hello(kind))
        return receive(io)
    finally
        close(io)
    end
end

# An installed package is read-only, so the server's environment is in the depot: one for each
# Julia version and package location.
function server_environment()
    root = pkgdir(@__MODULE__)
    env = joinpath(first(DEPOT_PATH), "makieserver", string("v", VERSION), string(hash(root); base = 16))
    project = joinpath(env, "Project.toml")
    isfile(project) && return env
    uuid(dir) = TOML.parsefile(joinpath(dir, "Project.toml"))["uuid"]
    server = joinpath(root, "server")
    mkpath(env)
    open(project, "w") do io
        TOML.print(
            io, Dict(
                "deps" => Dict("MakieServer" => uuid(root), "MakieServerHost" => uuid(server)),
                "sources" => Dict("MakieServer" => Dict("path" => root), "MakieServerHost" => Dict("path" => server)),
            )
        )
    end
    return env
end

# The server's manifest must be resolved again after a change of the dependencies of either package.
function installed(ready)
    root = pkgdir(@__MODULE__)
    projects = (joinpath(root, "Project.toml"), joinpath(root, "server", "Project.toml"))
    return isfile(ready) && mtime(ready) >= maximum(mtime, projects)
end

"""
Listen at `path` and return the server, or `nothing` if another process serves there. The lock
keeps two processes that start together from removing each other's socket.
"""
function claim(path)
    return mkpidlock(path * ".lock"; stale_age = 10) do
        io = try_connect(path)
        io === nothing || (close(io); return nothing)
        remove_path(path)
        return listen_at(path)
    end
end

"""
    MakieServer.start()

Start the server and wait until it is warm; return at once if it runs already. All Julia
sessions of the user share one server. The first start installs and precompiles GLMakie and
CairoMakie for the server, which takes some minutes.
"""
function start()
    path = socket_path()
    io = try_connect(path)
    if io !== nothing
        close(io)
        return nothing
    end
    env = server_environment()
    ready = joinpath(env, "ready")
    log = path * ".log"
    @info "Starting the Makie server; the first start after an installation or update takes some minutes" log
    install = installed(ready) ? "" : "using Pkg; Pkg.resolve(); Pkg.instantiate(); touch(ARGS[2]); "
    code = install * "using MakieServerHost; MakieServerHost.main(ARGS[1])"
    cmd = `$(Base.julia_cmd()[1]) --project=$env --startup-file=no -e $code $path $ready`
    # The load path of the session, for example that of `Pkg.test`, may hide Pkg from the server.
    cmd = addenv(setenv(cmd; dir = homedir()), "JULIA_LOAD_PATH" => join(("@", "@stdlib"), Sys.iswindows() ? ';' : ':'))
    # One open file for both streams: two would overwrite each other.
    proc = open(io -> run(pipeline(detach(cmd); stdin = devnull, stdout = io, stderr = io); wait = false), log, "w")
    while true
        exited = process_exited(proc)        # it exits if another session has started a server
        io = try_connect(path)
        io === nothing || (close(io); return nothing)
        exited && error("the Makie server did not start; see $log")
        sleep(0.05)
    end
    return
end

"""
    MakieServer.status()

Return the state of the server as a named tuple, or `nothing` if no server runs. The fields
are `pid`, `ram_mb`, `sessions`, `objects` (held for all sessions), `makie` and `julia` (the
versions), `windows` (open windows) and `uptime_s`.
"""
status() = request(:status)

"""
    MakieServer.stop()

Stop the server. This closes the windows of every session.
"""
function stop()
    request(:stop)
    path = socket_path()
    while (io = try_connect(path)) !== nothing
        close(io)
        sleep(0.05)
    end
    CONN[] = nothing
    return nothing
end

"""
    MakieServer.restart()

Stop the server, which closes the windows of every session, and start it again.
"""
restart() = (stop(); start())

# The stand-in module the user loaded decides the first back end; `activate!` changes it.
function detect_backend()
    for m in [Main; Base.loaded_modules_array()]
        m === @__MODULE__() && continue
        for b in (:CairoMakie, :GLMakie)
            isdefined(m, b) && getfield(m, b) === getfield(@__MODULE__, b) && return b
        end
    end
    return :GLMakie
end

function open_connection(path, backend::Symbol)
    main = connect_to(path)
    events = connect_to(path)
    key = rand(UInt)
    send(main, (:main, getpid(), PROTOCOL, key, backend))
    send(events, (:events, getpid(), PROTOCOL, key))
    reply = receive(main)
    reply[1] === :ret || error(reply[2])
    c = Connection(
        main, events, ReentrantLock(), Dict(0 => conversion_hook), WeakKeyDict(), Dict(), ReleaseQueue(), ReleaseQueue()
    )
    c.fns[SET_OBSERVABLE] = (id, v) -> set_observable!(c, id, v)
    return c
end

const CONNECT_LOCK = ReentrantLock()

function connection()
    c = CONN[]
    c === nothing || return c
    return @lock CONNECT_LOCK begin
        c = CONN[]                  # another task may have connected meanwhile
        c === nothing || return c
        start()
        c = CONN[] = open_connection(socket_path(), detect_backend())
        errormonitor(@async event_loop(c))
        c
    end
end

function (@main)(args)
    cmd = isempty(args) ? "" : args[1]
    if cmd == "start"
        start()
    elseif cmd == "stop"
        stop()
    elseif cmd == "restart"
        restart()
    elseif cmd != "status"
        println("usage: julia -m MakieServer start|stop|restart|status")
        return 1
    end
    s = status()
    println(s === nothing ? "not running" : join(("$k: $v" for (k, v) in pairs(s)), "\n"))
    return 0
end
