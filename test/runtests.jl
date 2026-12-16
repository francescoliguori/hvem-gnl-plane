# Tests of the package: checks of the element and of the input, and the tables of the paper from the distributed examples.
#   julia --project=. -e 'using Pkg; Pkg.test()'
using PlaneHVEM, Test, LinearAlgebra, Printf
const P = PlaneHVEM
include("paper_tables.jl")

"Half a unit of the last printed digit of a number such as \"9.136\" or \"2.3e-2\""
function half_digit(s)
    m = match(r"^-?\d+\.(\d+)(?:e(-?\d+))?$", s)
    return 0.5 * 10.0^(-length(m[1]) + (m[2] === nothing ? 0 : parse(Int, m[2])))
end
"""
    @agrees value printed what

Test a computed value against the printed one. The entries listed in KNOWN_DIFFERENCES (see paper_tables.jl) are marked as
broken tests, which do not stop the suite.
"""
macro agrees(value, printed, what)
    quote
        v = $(esc(value)); s = $(esc(printed)); w = $(esc(what))
        ok = abs(v - parse(Float64, s)) <= half_digit(s) * (1 + 1e-6)
        @printf("    %-58s %12.6g   paper %-9s %s\n", w, v, s, ok ? "" : "<-- different")
        CASE[] * ": " * w in KNOWN_DIFFERENCES ? (@test_broken ok) : (@test ok)
    end
end
const CASE = Ref("")

both(table, f) = for (mesh, v) in table, (k, meas) in enumerate((:green_lagrange, :biot)); f(mesh, v, k,
    meas); end
name(meas) = meas == :biot ? "Biot" : "E_Γ"

@testset "PlaneHVEM" begin

@testset "elements" begin
    mat = P.Material(1.0, 0.3, 0.1)
    # rigid motions and constant stretch of irregular polygons
    for n in 3:P.MAX_SIDES
        r = [1 + 0.15 * sin(7k) for k in 1:n]
        V = [(r .* cos.(2π .* (1:n) ./ n))'; (r .* sin.(2π .* (1:n) ./ n))'] .+ [3.0, -2.0]
        for meas in P.MEASURES
            el = P.Elem(collect(1:n), V, mat, meas)
            n <= 9 && @test P.spurious_modes(el) == 0
            Q = [cos(2) -sin(2); sin(2) cos(2)]; S = [1.37 0.1; 0.1 0.73]
            e, _, _ = P.elem_strains(el, vec(Q * V .+ [0.4, 0.2] - V))
            @test norm(e) < 1e-11
            F = Q * S; E = meas == :biot ? S - I : (F' * F - I) / 2
            U = vec(F * V - V); X = vec(sum(V, dims=2)) / n
            σ = (1 / (1 - 0.3^2)) * (0.7 * E + 0.3 * tr(E) * I)
            @test P.element_stress(el, U, X) ≈ σ rtol = 1e-8
        end
    end
end

@testset "the triangle is the constant strain triangle" begin
    V = [0.2 2.1 0.7; -0.3 0.4 1.9]; E, ν, t = 5.0, 0.3, 0.4
    A = P.polygon_area(V); D = E / (1 - ν^2) * [1 ν 0; ν 1 0; 0 0 (1-ν)/2]
    G = [V[2, 2]-V[2, 3] V[2, 3]-V[2, 1] V[2, 1]-V[2, 2]; V[1, 3]-V[1, 2] V[1, 1]-V[1, 3] V[1, 2]-V[1, 1]] / 2A
    u = [0.3, -0.2, 0.5, 0.4, -0.6, 0.1]
    function cst(u)
        F = I + reshape(u, 2, 3) * G'; e = (F' * F - I) / 2; s = D * [e[1, 1], e[2, 2], 2e[1, 2]]
        B = zeros(3, 6)
        for a in 1:3, i in 1:2
            B[1, 2a-2+i] = F[i, 1] * G[1, a]; B[2, 2a-2+i] = F[i, 2] * G[2, a]
            B[3, 2a-2+i] = F[i, 1] * G[2, a] + F[i, 2] * G[1, a]
        end
        return A * t * (B' * D * B + kron(G' * [s[1] s[3]; s[3] s[2]] * G, Matrix(I, 2, 2))), A * t * B' * s
    end
    for meas in (:green_lagrange, :edge), v in (zero(u), u)
        el = P.Elem([1, 2, 3], V, P.Material(E, ν, t), meas); K = zeros(6, 6); S = zeros(6)
        P.elem_kernel!(K, S, el, v, :compatible, P.KernelWS(el)); Kc, Sc = cst(v)
        @test K ≈ Kc rtol = 1e-10
        @test S ≈ Sc atol = 1e-12 * norm(K)
    end
end

@testset "input" begin
    for e in examples(), s in read_problem(example(e)).meshes
        @test size(build_mesh(read_problem(example(e)), s).X, 2) > 0
    end
    d = P.parse_json(example("cook")); bad = deepcopy(d)
    bad["material"]["E"] = -1
    @test_throws P.InputError problem_from(bad, P.resource("data"))
    bad = deepcopy(d)
    bad["materials"] = 1
    @test_throws P.InputError problem_from(bad, P.resource("data"))
    bad = deepcopy(d)
    bad["loads"][1]["on"] = "rigth"
    @test_throws P.InputError problem_from(bad, P.resource("data"))
    bad = deepcopy(d)
    bad["geometry"]["outline"] = ["bottom", "right", "left"]
    @test_throws P.InputError problem_from(bad, P.resource("data"))
    bad = deepcopy(d); bad["constraints"] = [Dict("at" => "A", "fix" => ["x", "y"])]
    @test_throws P.InputError solve(problem_from(bad, P.resource("data")); nonlinear=false)
    for (ex, sizes) in SIZES, (mesh, (nel, ndof)) in sizes
        p = read_problem(example(ex)); m = build_mesh(p, p.meshes[findfirst(s -> s.name == mesh, p.meshes)])
        @test (length(m.elems), 2size(m.X, 2)) == (nel, ndof)
    end
end

@testset "dual of a triangulation with a hole and a re-entrant corner" begin
    # 3 × 3 squares without the central one and without the upper right one, each divided into two triangles
    pts = [(i, j) for j in 0:3 for i in 0:3]; id(i, j) = 4j + i + 1; T = Int[]
    for j in 0:2, i in 0:2
        (i, j) in ((1, 1), (2, 2)) && continue
        append!(T, [id(i, j), id(i + 1, j), id(i + 1, j + 1), id(i, j), id(i + 1, j + 1), id(i, j + 1)])
    end
    X = Float64[p[k] for k in 1:2, p in pts]
    # vertex (2, 2) is shared by the hole and by the notch: keep the two apart by filling the upper right square
    append!(T, [id(2, 2), id(3, 2), id(3, 3), id(2, 2), id(3, 3), id(2, 3)])
    m = P.check_mesh(P.dual_mesh(X, reshape(T, 3, :)))
    @test sum(P.polygon_area(m.X[:, e]) for e in m.elems) ≈ 8
    els = [P.Elem(e, m.X, P.Material(1.0, 0.3, 1.0), :green_lagrange) for e in m.elems]
    @test all(el -> P.spurious_modes(el) == 0, els)
    # the cells at the corners of the hole are not convex
    @test any(m.elems) do e
        n = length(e); V = m.X[:, e]
        any(k -> (a = V[:, mod1(k + 1, n)] - V[:, k]; b = V[:, mod1(k + 2, n)] - V[:, mod1(k + 1, n)];
            a[1] * b[2] - a[2] * b[1] < -1e-9), 1:n)
    end
end

@testset "drawing" begin
    d = P.new_problem(); P.geometry_changed!(d)
    A, B, C = (P.add_point!(d, x) for x in ([0, 0], [10, 0], [10, 4])); D = P.add_point!(d, [0, 4])
    for (a, b) in ((A, B), (B, C)); P.add_segment!(d, a, b); end
    @test occursin("open at", P.geometry_changed!(d))
    top = P.add_segment!(d, C, D)
    left = P.add_segment!(d, D, A)
    @test P.geometry_changed!(d) == "" && length(d["geometry"]["outline"]) == 4
    P.set_fixed!(d, (:curve, left), true, true)
    P.set_load!(d, (:curve, top), :force, 0.0, -8.0)
    @test P.fixed(d, (:curve, left)) == (true, true)
    # the side is divided, and its force shared
    E = P.add_point!(d, [7.5, 4]); @test P.geometry_changed!(d) == "" && length(d["geometry"]["outline"]) == 5
    @test sort([l["force"][2] for l in d["loads"]]) ≈ [-6, -2] && P.add_point!(d, [7.5, 4]) == E
    arc = P.add_arc!(d, B, C, [12, 2])
    P.delete_item!(d, (:curve, P.curve_between(d, B, C) == arc ? "side 2" : P.curve_between(d, B, C)))
    @test P.geometry_changed!(d) == ""
    @test P.radius(P.curve_of(d, arc)) ≈ 2
    P.set_radius!(d, arc, 3.0)
    c = P.curve_of(d, arc)
    @test P.radius(c) ≈ 3 && P.curve_point(c, 0.5)[1] ≈ 10 + 3 - sqrt(5)
    P.move_point!(d, C, [10, 5])
    @test abs(P.opening(P.curve_of(d, arc))) ≈ abs(P.opening(c))
    P.move_point!(d, C, [10, 4])
    hole = P.add_circle!(d, [3, 2], 1.0)
    item = P.rename_item!(d, (:curve, left), "clamp")
    @test "clamp" in d["geometry"]["outline"] && P.fixed(d, item) == (true, true)
    @test_throws P.InputError P.rename_item!(d, item, hole)
    for (a, b) in (([5, 1], [7, 1]), ([7, 1], [6, 2]), ([6, 2], [5, 1]))
        P.add_segment!(d, P.add_point!(d, a), P.add_point!(d, b))
    end
    @test P.geometry_changed!(d) == "" && length(d["geometry"]["holes"]) == 2
    P.default_output!(d)
    push!(d["mesh"], Dict("name" => "cut", "type" => "cut grid", "size" => 0.5))
    p = problem_from(d)
    sol = solve(p; nonlinear=false); @test sol.outputs[p.outputs[1].name][end] < 0
    @test sum(P.polygon_area(sol.mesh.X[:, e]) for e in sol.mesh.elems) ≈ 40 +
        9asin(2 / 3) - 2sqrt(5) - π - 1 rtol = 0.02
    f = tempname() * ".json"; P.write_problem(f, p); @test length(read_problem(f).curves) == length(p.curves)
    P.delete_item!(d, (:point, B))
    @test occursin("open", P.geometry_changed!(d)) && !haskey(d["geometry"]["curves"], arc)
    for e in examples()
        q = P.normalise!(P.parse_json(example(e)))
        n = length(q["geometry"]["outline"])
        @test P.update_outline!(q) == "" && length(q["geometry"]["outline"]) == n
    end
end

@testset "dimensions" begin
    function plate()
        d = P.new_problem(); for x in ([0, 0], [10, 0], [10, 5], [0, 5]); P.add_point!(d, x); end
        for (a, b) in ("AB", "BC", "CD", "DA") .|> (s -> (s[1:1], s[2:2])); P.add_segment!(d, a, b); end
        P.geometry_changed!(d); return d
    end
    at(d, n) = P.point_at(d, n)
    d = plate()
    k = P.add_dimension!(d, "A", "B", "horizontal", [5, -1])
    @test P.dimensions_of(d)[k]["value"] == 10
    P.set_dimension!(d, k, 12)
    @test at(d, "A") == [0, 0] && at(d, "B") ≈ [12, 0] && at(d, "C") ≈ [12, 5] && at(d, "D") == [0, 5]
    v = P.add_dimension!(d, "A", "D", "vertical", [-1, 2])
    P.set_dimension!(d, v, 4)
    @test at(d, "C") ≈ [12, 4] && at(d, "D") ≈ [0, 4]
    P.move_point!(d, "B", [14, 1])
    @test P.measure(d, P.dimensions_of(d)[k]) ≈ 12 && P.measure(d, P.dimensions_of(d)[v]) ≈ 4 &&
        at(d, "B") ≈ [14, 1]
    d = plate()
    for (a, b, s) in (("A", "B", "horizontal"), ("B", "C", "vertical"))
        P.add_dimension!(d, a, b, s, [5, -1])
    end
    c = P.add_dimension!(d, "A", "C", "aligned", [5, 3])
    old = deepcopy(d)
    P.move_point!(d, "A", [1, 1])
    @test P.measure(d, P.dimensions_of(d)[c]) ≈ sqrt(125)
    d = plate()
    for (a, b) in (("A", "B"), ("D", "C"))
        P.add_dimension!(d, a, b, "horizontal", [5, -1])
    end
    e = P.add_dimension!(d, "A", "D", "vertical", [0, 0])
    P.add_dimension!(d, "D", "A", "vertical", [0, 0])
    # twice the same distance, with two values
    @test_throws P.InputError P.set_dimension!(d, e, 7)
    d = plate()
    P.move_point!(d, "C", [13, 9])
    s = P.add_dimension!(d, "B", "C", "aligned", [12, 4])
    P.set_dimension!(d, s, 10)
    @test at(d, "B") == [10, 0] && norm(at(d, "C") - at(d, "B")) ≈ 10
    P.add_dimension!(d, "B", "C", "horizontal", [12, 4])
    P.set_dimension!(d, 2, 6)
    @test at(d, "C") - at(d, "B") ≈ [6, 8]
    d = plate()
    h = P.add_circle!(d, [4, 2], 1.0)
    r = P.add_radius!(d, h, [6, 3])
    P.set_dimension!(d, r, 1.5)
    @test P.hole_of(d, h)["radius"] == 1.5
    g = P.add_dimension!(d, "A", h, "horizontal", [2, 1])
    P.set_dimension!(d, g, 3)
    @test P.hole_centre(d, P.hole_of(d, h)) ≈ [3, 2] && at(d, "A") == [0, 0]
    P.delete_item!(d, (:curve, P.curve_between(d, "B", "C")))
    arc = P.add_arc!(d, "B", "C", [12, 2.5])
    P.geometry_changed!(d)
    r = P.add_radius!(d, arc, [13, 3])
    P.set_dimension!(d, r, 4)
    @test P.radius(P.curve_of(d, arc)) ≈ 4
    w = P.add_dimension!(d, "A", "B", "horizontal", [5, -1])
    P.set_dimension!(d, w, 12)
    @test P.radius(P.curve_of(d, arc)) ≈ 4 && at(d, "B") ≈ [12, 0]
    P.rename_item!(d, (:hole, h), "pin")
    P.rename_item!(d, (:point, "A"), "O")
    @test P.measure(d, P.dimensions_of(d)[g]) ≈ 3
    P.delete_item!(d, (:hole, "pin"))
    @test length(P.dimensions_of(d)) == 2
    P.delete_item!(d, (:dimension, "1"))
    @test length(P.dimensions_of(d)) == 1
    way(x) = P.dimension_direction([0.0, 0.0], [100.0, 50.0], x; near=25)
    @test way([50.0, 30.0]) == "aligned" && way([50.0, 120.0]) == "horizontal" &&
        way([50.0, -60.0]) == "horizontal"
    @test way([-70.0, 25.0]) == "vertical" && way([180.0, 25.0]) == "vertical" &&
        way([105.0, 130.0]) == "horizontal" && P.dimension_direction([0.0, 0.0], [10.0, 0.0], [5.0, 40.0];
        near=5) == "horizontal"
end

@testset "cut grid" begin
    seg(a, b) = Dict("type" => "segment", "from" => a, "to" => b)
    plate(holes, size) = problem_from(Dict("geometry" => Dict("points" => Dict("A" => [0, 0], "B" => [10, 0],
        "C" => [10, 3], "D" => [6, 7], "E" => [0, 7], "O" => [6, 3]),
            "curves" => Dict("base" => seg("A", "B"), "right" => seg("B", "C"), "round" => Dict("type" => "arc", "from" => "C", "to" => "D", "centre" => "O"),
                             "top" => seg("D", "E"), "left" => seg("E", "A")),
            "outline" => ["base", "right", "round", "top", "left"], "holes" => holes),
        "material" => Dict("E" => 1, "nu" => 0.3, "thickness" => 1), "constraints" => [Dict("on" => "base", "fix" => ["x", "y"])],
        "loads" => [Dict("on" => "top", "force" => [1, 0])], "mesh" => Dict("type" => "cut grid", "size" => size)))
    holes = [Dict("type" => "circle", "centre" => [3, 3.5], "radius" => 1.3), Dict("type" => "ellipse",
        "centre" => [7, 3], "semi_axes" => [1.5, 0.6], "angle" => 30)]
    exact = 10 * 7 - (1 - π / 4) * 16 - π * 1.3^2 - π * 1.5 * 0.6
    for (size, tol) in ((1, 0.03), (0.5, 0.01), (0.3, 0.005), (0.1, 0.001))
        p = plate(holes, size); m = build_mesh(p, p.meshes[1])
        @test sum(P.polygon_area(m.X[:, e]) for e in m.elems) ≈ exact rtol = tol
        # conforming: each edge has one or two elements, and the boundary is closed
        edges = Dict{Tuple{Int,Int},Int}()
        for e in m.elems, k in eachindex(e)
            a = minmax(e[k], e[mod1(k + 1, length(e))])
            edges[a] = get(edges, a, 0) + 1
        end
        @test maximum(values(edges)) == 2
        n = zeros(Int, Base.size(m.X, 2)); for ((a, b), c) in edges; c == 1 && (n[a] += 1; n[b] += 1); end
        @test all(in((0, 2)), n)
        @test 1 - (length(n) - length(edges) + length(m.elems)) == 2
    end
    sol = solve(plate(holes, 0.5); nonlinear=false)
    @test all(el -> P.spurious_modes(el) == 0, sol.model.els) && all(isfinite, sol.U[end])
end

@testset "stop during the analysis" begin
    p = read_problem(example("cook")); n = Ref(0)
    sol = solve(p; mesh=1, onstep=s -> (n[] += 1; n[] < 4))
    @test sol.status == :stopped && length(sol.load_factor) == 5
    full = solve(p; mesh=1)
    @test full.status == :completed && full.load_factor[1:5] == sol.load_factor
end

@testset "stress map" begin
    p = read_problem(example("cook")); sol = solve(p; mesh="dual m2"); m = sol.model
    s = P.StressMap(m); U = sol.U[end]
    @test P.map_points(s, m, zeros(m.nd))[:, 1] ≈ vec(sum(reshape(m.els[1].X, 2, :),
        dims=2)) / length(m.els[1].nodes)
    @test P.map_stress(s, m, U, 1)[1] ≈ element_stress(m.els[1], U, P.map_points(s, m, zeros(m.nd))[:, 1])[1, 1]
end

@testset "table: Cook's membrane" begin
    CASE[] = "cook"
    println("\n  Cook's membrane, v_C at load factor 1 and its error [%]")
    p = read_problem(example("cook"))
    both(COOK, (mesh, v, k, meas) -> begin
        x = solve(p; mesh=mesh, measure=meas).levels[1].outputs["v_C"]
        @agrees(x, v[2k-1], "$mesh, $(name(meas))")
        @agrees(100 * (x / COOK_REFERENCE[k] - 1), v[2k], "$mesh, $(name(meas)), error")
    end)
end

"Cubic spline through the points (x, y), with the third derivative continuous at the second and at the last but one"
function spline(x, y)
    # unknowns: second derivatives
    n = length(x); h = diff(x); s = diff(y) ./ h; A = zeros(n, n); b = zeros(n)
    A[1, 1:3] = [h[2], -(h[1] + h[2]), h[1]]; A[n, n-2:n] = [h[n-1], -(h[n-2] + h[n-1]), h[n-2]]
    for i in 2:n-1; A[i, i-1:i+1] = [h[i-1], 2 * (h[i-1] + h[i]), h[i]]; b[i] = 6 * (s[i] - s[i-1]); end
    M = A \ b
    return t -> begin
        i = clamp(searchsortedlast(x, t), 1, n - 1); u = t - x[i]
        y[i] + u * (s[i] - h[i] * (2M[i] + M[i+1]) / 6) + u^2 * M[i] / 2 + u^3 * (M[i+1] - M[i]) / 6h[i]
    end
end
strip_reference(meas, load) = P.parse_json(joinpath(@__DIR__, "strip_references.json"))[string(meas)][load]

@testset "table: cantilever strip, axial load" begin
    CASE[] = "axial"
    println("\n  Cantilever strip, axial load: critical multiplier, largest error [%] on the load")
    p = read_problem(example("strip_axial_load"))
    both(AXIAL, (mesh, v, k, meas) -> begin
        r = strip_reference(meas, "axial")
        α = Float64.(r["tip rotation"])
        load = spline(α, Float64.(r["load_factor"]))
        sol = solve(p; mesh=mesh, measure=meas)
        err = maximum(abs(λ / load(abs(a)) - 1) for (λ, a) in zip(sol.load_factor,
            sol.outputs["tip rotation"]) if 0.2 <= abs(a) <= min(maximum(α), deg2rad(165)))
        λc = buckling(p, sol.mesh; measure=meas, modes=1).load_factor[1]
        @agrees(λc, v[2k-1], "$mesh, $(name(meas)), critical multiplier")
        @agrees(100err, v[2k], "$mesh, $(name(meas)), error")
    end)
end

@testset "table: cantilever strip, transverse load" begin
    CASE[] = "transverse"
    println("\n  Cantilever strip, transverse load: largest errors [%] on w and u")
    p = read_problem(example("strip_transverse_load"))
    both(TRANSVERSE, (mesh, v, k, meas) -> begin
        r = strip_reference(meas, "transverse"); λr = Float64.(r["load_factor"])
        sol = solve(p; mesh=mesh, measure=meas); in_range = findall(λ -> 0.5 <= λ <= 10, sol.load_factor)
        # the solution at 10 has a finer reference, 640x64
        for (j, q) in enumerate(("w/L", "-u/L"))
            f = spline(λr, Float64.(r[q])); e10 = abs(sol.levels[1].outputs[q] / r["at 10"][j] - 1)
            @agrees(100 * max(e10, maximum(abs(sol.outputs[q][i] / f(sol.load_factor[i]) - 1) for i in in_range)), v[2k-2+j], "$mesh, $(name(meas)), $(q[1:1] == "w" ? "w" : "u")")
        end
    end)
end

@testset "elastica in the files of the strip" begin
    a = read_problem(example("strip_axial_load")).references
    r = a[findfirst(x -> haskey(x.values, "tip rotation"), a)]
    @test all(isapprox(collect(P.compressed_elastica(r.values["tip rotation"][i])),
        [r.load_factor[i], r.values["v/L"][i], r.values["-u/L"][i]]; rtol=1e-5) for i in 1:5:length(r.load_factor))
    r = read_problem(example("strip_transverse_load")).references[1]
    @test all(isapprox(collect(P.transverse_elastica(r.load_factor[i])[1:2]),
        [r.values["w/L"][i], r.values["-u/L"][i]]; rtol=1e-5) for i in 2:8:length(r.load_factor))
end

@testset "table: roll-up" begin
    CASE[] = "roll-up"
    println("\n  Roll-up: largest error of the tip centroid over L")
    p = read_problem(example("strip_roll_up"))
    both(ROLLUP, (mesh, v, k, meas) -> begin
        sol = solve(p; mesh=mesh, measure=meas)
        @test length(sol.levels) == 4
        err = maximum(norm([l.outputs["u/L"], l.outputs["v/L"]] .- P.rollup_exact(2π *
            l.load_factor)) for l in sol.levels)
        @agrees(err, v[k], "$mesh, $(name(meas))")
    end)
end

@testset "table: shallow arch" begin
    CASE[] = "arch"
    println("\n  Shallow arch: loads [kN] at the limit points, buckling multipliers of E_Γ")
    p = read_problem(example("shallow_arch"))
    both(ARCH, (mesh, v, k, meas) -> begin
        sol = solve(p; mesh=mesh, measure=meas); i = limit_points(sol)
        @agrees(sol.load_factor[i[1]], v[2k-1], "$mesh, $(name(meas)), P_A")
        @agrees(sol.load_factor[i[2]], v[2k], "$mesh, $(name(meas)), P_C")
        if meas == :green_lagrange
            @agrees(buckling(p, sol.mesh; quadratic=true).load_factor[1], v[5], "$mesh, quadratic buckling")
            @agrees(buckling(p, sol.mesh).load_factor[1], v[6], "$mesh, linearised buckling")
        end
    end)
end

# The finest grids, and the paths on those with h = 0.5, take long: they are calculated with PLANEHVEM_FULL=true.
@testset "table: tapered perforated cantilevers" begin
    CASE[] = "tapered"; full = get(ENV, "PLANEHVEM_FULL", "") == "true"
    println("\n  Tapered perforated cantilevers: errors [%] of the critical load and of the load at v = 0.25 H")
    load_at(λ, v, x) = (k = findfirst(>=(x), v); λ[k-1] + (λ[k] - λ[k-1]) * (x - v[k-1]) / (v[k] - v[k-1]))
    for (k, (rc, rp, cut, quads, path)) in TAPERED
        p = read_problem(example("tapered_$k"))
        λr = p.references[1].critical
        r = p.references[2]
        Pr = load_at(r.load_factor, r.values["v/H"], 0.25)
        @agrees(100λr, rc, "$k, reference critical load"); @agrees(100Pr, rp, "$k, reference load")
        for (i, h) in enumerate(("1", "0.5", "0.25"))
            (full || i < 3) || continue
            for (kind, v) in (("cut grid", cut), ("quadrilaterals", quads))
                @agrees(100 * (buckling(p; mesh="$kind h = $h", modes=1).load_factor[1] / λr - 1), v[i],
                    "$k, $kind h = $h, critical load")
            end
            (full || i == 1) || continue
            sol = solve(p; mesh="cut grid h = $h")
            @test sol.status == :target && isempty(sol.levels)
            @agrees(100 * (load_at(sol.load_factor, sol.outputs["v/H"], 0.25) / Pr - 1), path[i],
                "$k, cut grid h = $h, load")
        end
    end
end

@testset "buckling" begin
    p = read_problem(example("strip_axial_load")); b = buckling(p; modes=3, quadratic=true)
    @test isapprox(b.load_factor, [1, 9, 25]; rtol=0.05) && size(b.modes) == (b.model.nd, 3) &&
        all(maximum(abs, b.modes[:, k]) == 1 for k in 1:3)
    K0, K1, K2, Kg, fr = P.buckling_matrices(b.model)
    for k in 1:3
        v = b.modes[fr, k]
        λ = b.load_factor[k]
        @test norm(K0 * v + λ * (K1 * v) + λ^2 * (K2 * v)) < 1e-7 * norm(K0 * v)
    end
    # the imperfection enters the other analyses only
    @test any(!iszero, build_model(p, b.mesh).Pdead - b.model.Pdead)
    @test_throws P.InputError buckling(p; measure=:biot, quadratic=true)
    @test_throws P.InputError buckling(read_problem(example("strip_roll_up")))
    d = P.parse_json(example("strip_axial_load"))
    d["loads"][1]["force"] = [1, 0]
    @test_throws P.InputError buckling(problem_from(merge(d,
        Dict("loads" => [Dict("on" => "tip", "force" => [0, 0], "imperfection" => [0, 1])])),
        P.resource("data")))
    d = P.parse_json(example("strip_axial_load"))
    d["constraints"] = [Dict("on" => "clamp", "fix" => ["x"])]
    @test_throws P.InputError buckling(problem_from(d, P.resource("data")))
    # the settings of the analysis and the imperfection are written and read again
    f = joinpath(mktempdir(), "b.json")
    write_problem(f, p; settings=Settings(type=:buckling, modes=7, quadratic=true))
    q = read_problem(f)
    @test q.settings.type == :buckling && q.settings.modes == 7 && q.settings.quadratic &&
        q.loads[1].imperfection == p.loads[1].imperfection
    d = P.parse_json(example("tapered_a"))
    it = (:curve, "top")
    P.set_load!(d, it, :force, 0.0, -2.0)
    @test P.imperfection_on(d, it) == [-0.001, 0]
    P.add_point!(d, [0.0, 100.0])
    @test sum(l["imperfection"][1] for l in d["loads"]) ≈ -0.001 && length(d["loads"]) == 2
    P.set_imperfection!(d, it, [0.0, 0.0]); @test !haskey(d["loads"][1], "imperfection")
end

include("scripts.jl")

end
