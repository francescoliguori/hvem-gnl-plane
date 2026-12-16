# Builds the Windows program in packaging/build/PlaneHVEM.
#   julia packaging/build.jl            all of it, about half an hour
#   julia packaging/build.jl --update   only PlaneHVEM, on the libraries already compiled, a few minutes
# The installer is then made from installer.iss.
import Pkg
const HERE = @__DIR__
const ROOT = dirname(HERE)
const TO = findfirst(startswith("--to="), ARGS)
const OUT = TO === nothing ? joinpath(HERE, "build", "PlaneHVEM") : ARGS[TO][6:end]          # another copy of the program, for the checks
const APP = joinpath(HERE, "PlaneHVEMApp")
const UPDATE = "--update" in ARGS
UPDATE && !isdir(OUT) && error("the libraries are not compiled yet: run build.jl without --update")

if !UPDATE
    Pkg.activate(APP); Pkg.instantiate()
    cp(joinpath(APP, "Manifest.toml"), joinpath(HERE, "Program", "Manifest.toml"); force=true)      # the same versions
end
UPDATE && (ENV["JULIA_PKG_PRECOMPILE_AUTO"] = "0")             # PlaneHVEM is compiled in the program, not here
Pkg.activate(joinpath(HERE, "Program")); Pkg.resolve(); Pkg.instantiate()
Pkg.activate(HERE); Pkg.instantiate()
using PackageCompiler
include("finish.jl")

if !UPDATE
    create_app(APP, OUT; force=true, include_lazy_artifacts=false,
        executables=["PlaneHVEM" => "window_main", "PlaneHVEM-terminal" => "terminal_main"],
        precompile_execution_file=joinpath(HERE, "precompile.jl"),
        cpu_target=CPU)
    finish_libraries(OUT)
end
install_package(OUT, ROOT)
println("Program in ", OUT)
