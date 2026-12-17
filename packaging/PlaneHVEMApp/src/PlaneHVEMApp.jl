# The fixed part of the compiled program: the libraries and the two entry points. PlaneHVEM itself is loaded at the start from the
# folder of the program, where it is compiled apart, so that a change to it does not need the compilation of all the rest.
module PlaneHVEMApp

using GLMakie, NativeFileDialog, Gmsh, Arpack, JSON, PrecompileTools, LinearAlgebra, Printf, SparseArrays, Statistics

include("splash.jl")

const WINDOW = Base.PkgId(Base.UUID("2d1f513b-5834-4d1e-a3cf-7d91fca28f25"), "PlaneHVEM")
const TERMINAL = Base.PkgId(Base.UUID("5f0d2d0e-9d0c-4c57-a0c4-6a2f4b1f7c55"), "PlaneHVEMTerminal")

"Load one of the two packages from the folder of the program only"
function load(package)
    share = normpath(joinpath(Sys.BINDIR, "..", "share"))
    copy!(LOAD_PATH, [joinpath(share, "PlaneHVEM", "environment"), "@stdlib"]); copy!(DEPOT_PATH, [joinpath(share, "julia")])
    return Base.require(package)
end

function window_main()::Cint
    folder = joinpath(get(ENV, "LOCALAPPDATA", tempdir()), "PlaneHVEM"); mkpath(folder)
    log = open(joinpath(folder, "log.txt"), "w")
    redirect_stdout(log); redirect_stderr(log)                # the program has no console
    project = joinpath(Sys.BINDIR, "..", "share", "julia", "packages", "PlaneHVEM", "Project.toml")
    version = isfile(project) ? match(r"version = \"(.*)\"", read(project, String)) : nothing
    open_splash(version === nothing ? "" : "Version " * version[1])
    try
        P = load(WINDOW)
        Base.invokelatest(P.gui, isempty(ARGS) ? nothing : ARGS[1]; wait=true, shown=close_splash)
        return 0
    catch e
        println(log, sprint(showerror, e, catch_backtrace())); flush(log)
        return 1
    finally
        close_splash()
    end
end

terminal_main()::Cint = Base.invokelatest(load(TERMINAL).run_main, ARGS)

end
