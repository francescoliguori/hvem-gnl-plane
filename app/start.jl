# Opens the window:   julia -t 4,1 app/start.jl [problem.json]
# The first time it downloads and compiles the packages it needs, which takes some minutes.
import Pkg
Pkg.activate(@__DIR__; io=devnull)
isfile(joinpath(@__DIR__, "Manifest.toml")) || (println("First start: installing the packages ..."); Pkg.instantiate())
println("Loading PlaneHVEM ...")
using GLMakie, NativeFileDialog, Gmsh, PlaneHVEM
PlaneHVEM.gui(isempty(ARGS) ? nothing : ARGS[1]; wait=true)
