# The scripts against the numbers of the paper, on the meshes of the option --light, and the main file.
module Scripts
include(joinpath(@__DIR__, "..", "main.jl"))
end

# linear deflection, errors [%] with E_Γ and with Biot
const DISTORTION = Dict(
    ("quadrilaterals 40x2", 0.0) => ("0.334", "-0.054", "-0.072"), ("quadrilaterals 40x2", 0.15) => ("0.332", "-0.089", "-0.11"),
    ("quadrilaterals 40x2", 0.3) => ("0.328", "-0.25", "-0.28"), ("quadrilaterals 40x2", 0.45) => ("0.320", "-0.59", "-0.64"),
    ("dual m2", 0.0) => ("0.329", "-0.11", "-0.19"), ("dual m2", 0.25) => ("0.330", "-0.099", "-0.14"),
    ("dual m2", 0.6) => ("0.330", "-0.10", "-0.14"), ("dual m2", 0.95) => ("0.330", "-0.11", "-0.15"))

@testset "scripts" begin
    CASE[] = "scripts"; folder = mktempdir(); full = get(ENV, "PLANEHVEM_FULL", "") == "true"
    o = Scripts.Options(output=folder, light=!full)

    @test all(r -> r[5] < 1e-12 && r[6] < 1e-10, Scripts.patch_test(o))

    Scripts.order_test(o)
    slopes = Dict("green-lagrange" => (3, 4), "edge" => (2, 2), "biot" => (1, 2))
    rows = split.(readlines(joinpath(folder, "order_test_slopes.csv"))[2:end], ",")
    @test length(rows) == 24
    @test all(r -> all(abs.(parse.(Float64, r[4:5]) .- slopes[r[3]]) .< 0.06), rows)

    for (mesh, level, strain, linear, err) in Scripts.distorted_strip(o)
        v = DISTORTION[mesh, level]
        @agrees(linear, v[1], "$mesh, distortion $level, linear deflection")
        @agrees(err, v[strain == "biot" ? 3 : 2], "$mesh, distortion $level, $strain, error")
    end

    points = Dict(Tuple(r[1:4]) => parse.(Float64, r[5:6]) for r in split.(readlines(joinpath(@__DIR__, "figure_points.csv"))[2:end], ";"))
    all_strains = Scripts.Options(output=folder, light=!full, strains=[:green_lagrange, :edge, :biot])
    for (f, options) in ((Scripts.convergence_cook, all_strains), (Scripts.convergence_axial_load, o),
                         (Scripts.convergence_transverse_load, o), (Scripts.convergence_critical_loads, o),
                         (Scripts.convergence_roll_up, o))
        rows = f(options)
        @test all(r -> isapprox([r[end-1], r[end]], points[string(f), r[1], r[2], r[3]]; rtol=1e-3), rows)
    end
end

@testset "main file" begin
    folder = mktempdir(); own = joinpath(folder, "own.json"); cp(example("cook"), own); cp(P.resource("data", "meshes"), joinpath(folder, "meshes"))
    results = joinpath(folder, "results"); run(args...) = Scripts.main([args..., "--output=" * results])
    run("cook", own, "--mesh=dual m1", "--strain=green-lagrange,biot")
    @test readlines(joinpath(results, "own_dual_m1_biot.csv")) == readlines(joinpath(results, "cook_dual_m1_biot.csv"))
    @test startswith(readlines(joinpath(results, "cook_dual_m1_green_lagrange_levels.csv"))[2], "1.0,9.195")
    run("strip_axial_load", "--type=buckling", "--mesh=1")
    @test length(readlines(joinpath(results, "strip_axial_load_quadrilaterals_8x2_green_lagrange_critical.csv"))) == 5
    @test Scripts.menu(IOBuffer("1 3-4 order_test\n")) == ["cook", "strip_axial_load", "strip_roll_up", "order_test"]
    @test isempty(Scripts.menu(IOBuffer("\n"))) && length(Scripts.expand(["all"])) == 18
    @test_throws P.InputError Scripts.menu(IOBuffer("99\n"))
    @test_throws P.InputError run("no_such_name")
    @test_throws P.InputError run("cook", "--wrong")
end
