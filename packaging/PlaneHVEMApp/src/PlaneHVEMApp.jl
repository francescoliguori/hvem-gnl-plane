# Entry points of the compiled program: the window and the terminal version.
module PlaneHVEMApp

using GLMakie, NativeFileDialog, Gmsh, PlaneHVEM

module Terminal
include(joinpath(@__DIR__, "..", "..", "..", "main.jl"))
end

const LOG = Ref{IO}(devnull)

function failure(e, trace)
    text = sprint(showerror, e, trace)
    println(LOG[], text); flush(LOG[])
    return Cint(1)
end

function window_main()::Cint
    folder = joinpath(get(ENV, "LOCALAPPDATA", tempdir()), "PlaneHVEM"); mkpath(folder)
    LOG[] = open(joinpath(folder, "log.txt"), "w")
    redirect_stdout(LOG[]); redirect_stderr(LOG[])            # the program has no console
    try
        PlaneHVEM.gui(isempty(ARGS) ? nothing : ARGS[1]; wait=true)
        return 0
    catch e
        return failure(e, catch_backtrace())
    end
end

function terminal_main()::Cint
    try
        Terminal.main(ARGS)
        return 0
    catch e
        e isa PlaneHVEM.InputError || rethrow()
        println(e.msg)
        return 1
    end
end

end
