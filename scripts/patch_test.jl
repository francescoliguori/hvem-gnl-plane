# Patch test: a square with the boundary nodes moved as in a homogeneous deformation, and the interior nodes free.
#   julia --project=. scripts/patch_test.jl
@isdefined(Options) || include("common.jl")

rotation(θ) = [cos(θ) -sin(θ); sin(θ) cos(θ)]

"Positions with the boundary nodes on x = R(θ) U₀ X, reached in `steps` equal steps of the rotation and of the stretch"
function patch_solution(m::P.Model, stretch, θ; steps)
    X = m.mesh.X; U = zeros(m.nd); boundary = unique(Iterators.flatten(P.boundary_edges(m.mesh)))
    free = setdiff(1:m.nd, [2a - k for a in boundary for k in 0:1])
    for s in 1:steps
        t = s / steps; V = rotation(t * θ) * (I + t * (stretch - I)) * X - X
        for a in boundary; U[2a-1:2a] = V[:, a]; end
        for _ in 1:50
            K, S = P.assemble(m, U; stresses=:compatible)
            d = lu(K[free, free]) \ S[free]; U[free] .-= d
            norm(d) <= 1e-13 * max(norm(U), 1.0) && break
        end
    end
    return U
end

function patch_test(o::Options)
    println("Patch test: largest relative error of the interior positions, and of the stresses")
    mat = Material(1.0, 0.3, 0.1); rows = []
    small = [1.001 2e-4; 2e-4 0.9995]; finite = [1.3 0.2; 0.2 0.8]
    for (file, name) in (("quadrilaterals", "distorted quadrilaterals"), ("hexagons", "hexagons"),
        ("voronoi", "Voronoi"), ("duals", "duals")), strain in strains(o)
        mesh = script_mesh("patch_" * file); m = P.Model(mesh, mat; measure=strain)
        for (state, stretch, θ, steps) in (("small", small, 0.0, 1), ("stretch", finite, 0.0, 10),
            ("stretch and rotation", finite, 2.0, 10))
            U = patch_solution(m, stretch, θ; steps=steps); exact = rotation(θ) * stretch * mesh.X - mesh.X
            error_u = maximum(norm, eachcol(reshape(U, 2, :) - exact)) / maximum(norm, eachcol(exact))
            E = strain == :biot ? stretch - I : (stretch^2 - I) / 2
            S = mat.E / (1 - mat.ν^2) * ((1 - mat.ν) * E + mat.ν * tr(E) * I)
            error_s = maximum(maximum(abs, element_stress(el, U,
                (x + vec(mean(reshape(el.X, 2, :), dims=2))) / 2) - S) for el in m.els for x in eachcol(reshape(el.X, 2, :))) / maximum(abs, S)
            push!(rows, (name, length(mesh.elems), STRAIN_LABEL[strain], state, error_u, error_s))
            @printf("  %-26s %-15s %-22s %9.1e %9.1e\n", name, STRAIN_LABEL[strain], state, error_u, error_s)
        end
    end
    return write_table(o, "patch_test", ["patch", "elements", "strain", "state", "position error",
        "stress error"], rows)
end

abspath(PROGRAM_FILE) == @__FILE__() && run_script(patch_test)
