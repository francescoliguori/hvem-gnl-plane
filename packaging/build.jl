# Builds the Windows program in packaging/build/PlaneHVEM:   julia packaging/build.jl
# With --finish only the last part is repeated, on the program already compiled. The installer is then made from installer.iss.
import Pkg
const HERE = @__DIR__
const ROOT = dirname(HERE)
const OUT = joinpath(HERE, "build", "PlaneHVEM")
Pkg.activate(joinpath(HERE, "PlaneHVEMApp")); Pkg.instantiate()
Pkg.activate(HERE); Pkg.instantiate()
using PackageCompiler
include("finish.jl")

"--finish" in ARGS || create_app(joinpath(HERE, "PlaneHVEMApp"), OUT; force=true, include_lazy_artifacts=false,
    executables=["PlaneHVEM" => "window_main", "PlaneHVEM-terminal" => "terminal_main"],
    precompile_execution_file=joinpath(HERE, "precompile.jl"),
    cpu_target="haswell,-rdrnd")                              # processors from 2013 on

finish(OUT, ROOT)
println("Program in ", OUT)
