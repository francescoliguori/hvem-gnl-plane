# main.jl as a package, so that it is compiled in advance. In the program main.jl and the scripts are copied beside `src`.
module PlaneHVEMTerminal
using PrecompileTools
const FOLDER = joinpath(@__DIR__, "..")
include(isfile(joinpath(FOLDER, "main.jl")) ? joinpath(FOLDER, "main.jl") : joinpath(FOLDER, "..", "..", "main.jl"))

@compile_workload begin
    redirect_stdout(() -> main(["cook", "patch_test", "--output=" * mktempdir()]), devnull)
end
end
