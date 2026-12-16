# Cantilever strip under the transverse load on distorted meshes, three random meshes for each level.
#   julia --project=. scripts/distorted_strip.jl
@isdefined(Options) || include("common.jl")

function distorted_strip(o::Options)
    println("Strip under the transverse load on distorted meshes: linear deflection w/L at load factor 1, mean error [%] on w at 10")
    p = read_problem(example("strip_transverse_load")); rows = []; means = []
    cases = [("quadrilaterals 40x2", "a", a, a == 0 ? [grid(p, 40, 2)] :
        [script_mesh("strip_40x2_a$(a)_$s") for s in 1:3]) for a in (0.0, 0.15, 0.3, 0.45)]
    append!(cases, [("dual m2", "j", j, [script_mesh("strip_dual_j$(j)_$s") for s in (j == 0 ? (1:1) :
        (1:3))]) for j in (0.0, 0.25, 0.6, 0.95)])
    for (family, symbol, level, meshes) in cases, strain in strains(o)
        reference = references("strip transverse load, 10")[STRAIN_LABEL[law(strain)]]["v"]
        linear = Float64[]
        w = Float64[]
        for (k, mesh) in enumerate(meshes)
            push!(linear, solve(p, mesh; settings=Settings(type=:linear, measure=strain)).outputs["w/L"][end])
            push!(w, solution_at(p, mesh, strain, 10.0; first_increment=0.01,
                step_growth=1.0)[1].outputs["w/L"])
            push!(rows, (family, level, k, STRAIN_LABEL[strain], linear[end], w[end],
                100 * (w[end] / abs(reference) - 1)))
        end
        push!(means, (family, level, STRAIN_LABEL[strain], mean(linear), 100 * (mean(w) / abs(reference) - 1)))
        @printf("  %-20s %s = %.2f  %-15s %7.3f %8.3f\n", family, symbol, level, STRAIN_LABEL[strain],
            means[end][4], means[end][5])
    end
    write_table(o, "distorted_strip_meshes", ["mesh", "distortion", "sample", "strain", "linear w/L",
        "w/L at 10", "error [%]"], rows)
    return write_table(o, "distorted_strip", ["mesh", "distortion", "strain", "linear w/L", "error [%]"], means)
end

abspath(PROGRAM_FILE) == @__FILE__() && run_script(distorted_strip)
