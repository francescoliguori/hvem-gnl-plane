# Convergence studies: Cook's membrane, strip under the two end loads, roll-up, critical load factors of the strip.
#   julia --project=. scripts/convergence.jl          all of them; one only with main.jl, e.g. julia --project=. main.jl convergence_cook
@isdefined(Options) || include("common.jl")

"Meshes of the strip: rectangles and duals, each obtained by halving the cells of the previous one"
function strip_meshes(p, o; depth=5.0)
    quads = [("quadrilaterals", "$(a)x$(b)", grid(p, a, b)) for (a, b) in ((10, 1), (20, 2), (40, 4), (80, 8),
        (160, 16)) if !o.light || a <= 40]
    duals = map([(16, 1), (32, 2), (64, 4), (128, 8), (256, 16)][1:(o.light ? 3 : 5)]) do (a, b)
        # the strip of the roll-up has the same meshes, with depth 1
        m = script_mesh("strip_dual_$(a)x$(b)")
        ("duals", "$(a)x$(b)", Mesh(m.X .* [1.0, depth / 5], m.elems))
    end
    return [quads; duals]
end

"Reference of a law: displacements and energy from references.json, or calculated again on 640x64 rectangles"
function strip_reference(o, p, name, λ, strain)
    r = references(name)[STRAIN_LABEL[law(strain)]]; o.references || return (r["u"], r["v"], r["energy"])
    println("  reference on 640x64 rectangles, $(STRAIN_LABEL[law(strain)]) ...")
    x = strip_solution(p, grid(p, 640, 64), law(strain), λ)
    @printf("    u %.8f  v %.8f  energy %.6f;  in the file %.8f  %.8f  %.6f\n", x..., r["u"], r["v"],
        r["energy"])
    return x
end

"Mean displacements of the end over L, and complementary energy, at the load factor λ"
function strip_solution(p, mesh, strain, λ)
    l, m = solution_at(p, mesh, strain, λ); tip = P.side_nodes(mesh, p.curves["tip"])[1]
    return mean(l.U[2a-1] for a in tip) / 100, mean(l.U[2a] for a in tip) / 100, complementary_energy(m, l.U)
end

function strip_convergence(o, file, name, λ, output; depth=5.0, quantity)
    println(name, ": relative errors on the ", quantity, " and on the complementary energy")
    p = read_problem(example(file)); rows = []
    for strain in strains(o)
        u0, v0, Φ0 = strip_reference(o, p, output[2], λ, strain); last_ = nothing
        for (family, size_, mesh) in strip_meshes(p, o; depth=depth)
            u, v, Φ = strip_solution(p, mesh, strain, λ); n = dof(mesh)
            e = quantity == "tip displacement" ? hypot(u - u0, v - v0) / hypot(u0, v0) : abs(v / v0 - 1)
            eΦ = abs(Φ / Φ0 - 1)
            push!(rows, (family, size_, STRAIN_LABEL[strain], n, u, v, Φ, e, eΦ))
            orders = last_ !== nothing && last_[1] == family ? @sprintf("   order %5.2f %5.2f",
                order(last_[3], last_[2], e, n), order(last_[4], last_[2], eΦ, n)) : ""
            @printf("  %-15s %-8s %-15s dof %6d   %9.2e %9.2e%s\n", family, size_, STRAIN_LABEL[strain], n, e,
                eΦ, orders)
            last_ = (family, n, e, eΦ)
        end
    end
    return write_table(o, output[1], ["family", "grid", "strain", "dof", "u/L", "v/L", "energy",
        "error on the displacement", "error on the energy"], rows)
end

convergence_axial_load(o::Options) = strip_convergence(o, "strip_axial_load",
    "Strip, axial load at twice the critical one", 2.0, ("convergence_axial_load", "strip axial load, 2"); quantity="lateral displacement")
convergence_transverse_load(o::Options) = strip_convergence(o, "strip_transverse_load",
    "Strip, transverse load at load factor 10", 10.0, ("convergence_transverse_load", "strip transverse load, 10"); quantity="deflection")
convergence_roll_up(o::Options) = strip_convergence(o, "strip_roll_up", "Roll-up at load factor 0.5", 0.5,
    ("convergence_roll_up", "strip roll-up, 0.5"); depth=1.0, quantity="tip displacement")

function convergence_cook(o::Options)
    println("Cook's membrane: v_C at load factor 1 and its error [%]")
    p = read_problem(example("cook")); rows = []
    v_C(mesh, s) = solution_at(p, mesh, s, 1.0)[1].outputs["v_C"]
    meshes = [[("quadrilaterals", "$(n)x$(n)", grid(p, n, n)) for n in (2, 4, 8, 16, 32) if !o.light ||
        n <= 16];
              [("duals", s, script_mesh(f)) for (s, f) in (("m1", "cook_m1"), ("m2", "cook_m2"),
                  ("m3", "cook_m3"), ("m4", "cook_m4"), ("m5", "cook_m5"),
                  ("32x32", "cook_dual_32x32")) if !o.light || s != "32x32"]]
    for strain in strains(o)
        reference = references("cook, 1")[STRAIN_LABEL[law(strain)]]["v_C"]
        if o.references
            println("  reference on 128x128 quadrilaterals, $(STRAIN_LABEL[law(strain)]) ...")
            x = v_C(grid(p, 128, 128), law(strain))
            @printf("    v_C %.6f;  in the file %.6f\n", x, reference); reference = x
        end
        for (family, size_, mesh) in meshes
            v = v_C(mesh, strain)
            push!(rows, (family, size_, STRAIN_LABEL[strain], length(mesh.elems), dof(mesh), v,
                100 * (v / reference - 1)))
            @printf("  %-15s %-8s %-15s dof %6d   %8.4f %8.3f\n", family, size_, STRAIN_LABEL[strain],
                dof(mesh), v, rows[end][end])
        end
    end
    return write_table(o, "convergence_cook", ["family", "grid", "strain", "elements", "dof", "v_C",
        "error [%]"], rows)
end

function convergence_critical_loads(o::Options)
    println("Critical load factors of the strip under the axial load: errors on the first and on the fourth")
    p = read_problem(example("strip_axial_load"))
    rows = []
    q = [(20, 2), (40, 4), (80, 8), (160, 16)][1:(o.light ? 2 : 4)]
    d = [(32, 2), (64, 4), (128, 8), (256, 16)][1:(o.light ? 2 : 4)]
    families = [("quadrilaterals", [("$(a)x$(b)", grid(p, a, b)) for (a, b) in q]), ("distorted quadrilaterals",
        [("$(a)x$(b)", script_mesh("strip_$(a)x$(b)_a0.3")) for (a, b) in q]),
                ("duals, j = 0", [("$(a)x$(b)", script_mesh("strip_dual_$(a)x$(b)_j0")) for (a, b) in d]),
                    ("duals, j = 0.25", [("$(a)x$(b)", script_mesh("strip_dual_$(a)x$(b)")) for (a, b) in d])]
    # the quadratic problem for the Green-Lagrange measures, the linearised one for Biot
    critical(mesh, s) = buckling(p, mesh; measure=s, modes=4, quadratic=s != :biot).load_factor
    for strain in strains(o)
        r = references("strip critical loads")[STRAIN_LABEL[law(strain)]]; λr = Float64.(r["extrapolated"])
        if o.references
            println("  reference on 320x32 and 640x64 rectangles, $(STRAIN_LABEL[law(strain)]) ...")
            a, b = critical(grid(p, 320, 32), law(strain)), critical(grid(p, 640, 64), law(strain))
            x = b + (b - a) / 3; println("    ", x, "\n    in the file ", λr); λr = x
        end
        for (family, meshes) in families, (size_, mesh) in meshes
            λ = critical(mesh, strain); e = abs.(λ ./ λr .- 1)
            push!(rows, (family, size_, STRAIN_LABEL[strain], dof(mesh), λ..., e[1], e[4]))
            @printf("  %-25s %-8s %-15s dof %6d   %9.2e %9.2e\n", family, size_, STRAIN_LABEL[strain],
                dof(mesh), e[1], e[4])
        end
    end
    return write_table(o, "convergence_critical_loads", ["family", "grid", "strain", "dof", "load 1", "load 2",
        "load 3", "load 4", "error 1", "error 4"], rows)
end

if abspath(PROGRAM_FILE) == @__FILE__()
    run_script(o -> foreach(f -> (f(o); println()), (convergence_cook, convergence_axial_load,
        convergence_transverse_load, convergence_critical_loads, convergence_roll_up)))
end
