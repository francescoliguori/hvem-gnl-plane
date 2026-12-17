"""
Plane hybrid virtual element with self-equilibrated stresses for large displacements, on polygonal meshes, with a
boundary-based Green-Lagrange strain measure.

    p = read_problem(example("cook"))
    sol = solve(p; mesh="dual m2")

The graphical interface, `PlaneHVEM.gui()`, is available after `using GLMakie, NativeFileDialog`.
"""
module PlaneHVEM

using LinearAlgebra, SparseArrays, Statistics
import Arpack: eigs
import JSON, Downloads
using PrecompileTools

include("quadrature.jl")
include("stress_modes.jl")
include("mesh.jl")
include("elements.jl")
include("assembly.jl")
include("model.jl")
include("arclength.jl")
include("references.jl")
include("problem.jl")
include("cutgrid.jl")
include("sketch.jl")
include("dimensions.jl")
include("solve.jl")
include("plotting.jl")

const SOURCE = normpath(joinpath(@__DIR__, ".."))
const RELEASE = string(pkgversion(@__MODULE__))

const PROGRAM = joinpath("..", "share", "PlaneHVEM")
"Is this the compiled program? Its files are in share/PlaneHVEM"
installed() = isdir(joinpath(Sys.BINDIR, PROGRAM))
resource(parts...) = normpath(installed() ? joinpath(Sys.BINDIR, PROGRAM) : SOURCE, parts...)

examples() = [splitext(f)[1] for f in readdir(resource("data")) if endswith(f, ".json")]

example(name) = resource("data", endswith(name, ".json") ? name : name * ".json")

"""
    gui([file])

Open the window, with the problem in `file` or the start page. It needs `using GLMakie, NativeFileDialog`.
"""
function gui end

export read_problem, problem_from, write_problem, build_mesh, build_model, solve, solve_at, limit_points,
    write_path, buckling, linear_solve, reactions,
       element_stress, complementary_energy, examples, example, Settings, Material, Mesh, Problem, Solution,
           BucklingSolution

"The elements are computed and assembled by all the threads of Julia; the results do not depend on their number"
__init__() = (NTHREADS[] = Threads.nthreads())

@compile_workload begin
    for measure in (:green_lagrange, :biot)
        sol = solve(read_problem(example("cook")); mesh="dual m1", measure=measure)
        buckling(sol.model)
    end
end
end
