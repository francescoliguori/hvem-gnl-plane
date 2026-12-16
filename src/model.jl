# Model: elements, constraints and loads; linear solution, solution at a fixed load, buckling.

mutable struct Model
    mesh::Mesh
    mat::Material
    measure::Symbol
    els::Vector{Elem}
    nd::Int
    fixed::Vector{Int}
    Pdead::Vector{Float64}              # dead loads for a unit load factor
    couples::Vector{Any}                # conservative couples on a straight side
    asm::AsmData
end

function Model(mesh::Mesh, mat::Material; measure::Symbol=:green_lagrange)
    els = Vector{Elem}(undef, length(mesh.elems))
    foreach_block(length(els), NTHREADS[]) do e, _
        els[e] = Elem(mesh.elems[e], mesh.X, mat, measure)
    end
    nd = 2 * size(mesh.X, 2)
    return Model(mesh, mat, measure, els, nd, Int[], zeros(nd), Any[], AsmData(els, nd))
end

free_dofs(m::Model) = setdiff(1:m.nd, m.fixed)

"Fix the displacement of `node` in the direction `dir` (1 = x, 2 = y)"
fix!(m::Model, node::Int, dir::Int) = (push!(m.fixed, 2node - 2 + dir); unique!(m.fixed); m)

nodal_load!(m::Model, node::Int, f) = (m.Pdead[2node-1:2node] .+= f; m)

"Tributary lengths of nodes at the increasing abscissae `s` of a side"
tributary_lengths(s) = [((i > 1 ? s[i] - s[i-1] : 0.0) + (i < length(s) ? s[i+1] - s[i] :
    0.0)) / 2 for i in eachindex(s)]

"Force of resultant `f` uniformly distributed on a side, given its nodes and their increasing abscissae `s`"
function side_load!(m::Model, nodes::Vector{Int}, s, f)
    length(nodes) > 1 || error("a distributed force needs a side with at least two nodes")
    w = tributary_lengths(s); L = s[end] - s[1]
    for (a, wa) in zip(nodes, w); nodal_load!(m, a, f .* (wa / L)); end
    return m
end

"""
    side_couple!(m, nodes, s, M)

Conservative couple `M` on a straight side. It works on the least-squares rotation of the side,
θ = atan2(Σ w_i D_i × x_i, Σ w_i D_i · x_i), with w_i the tributary lengths and D_i the initial positions from the weighted
centroid. The nodal forces are linear across the side in the initial configuration.
"""
function side_couple!(m::Model, nodes::Vector{Int}, s, M)
    length(nodes) > 1 || error("a couple needs a side with at least two nodes")
    X = m.mesh.X[:, nodes]; w = tributary_lengths(s)
    D = X .- (X * w) / sum(w)
    sp = vec([-(w .* D[2, :])'; (w .* D[1, :])'])
    cp = vec([(w .* D[1, :])'; (w .* D[2, :])'])
    push!(m.couples, (dofs=vec([2a - 1 + i for i in 0:1, a in nodes]), sp=sp, cp=cp, M=M))
    return m
end

"Loads P(U) for a unit load factor and their derivative ∂P/∂U"
function load_vector(m::Model, U)
    P = copy(m.Pdead); KP = spzeros(m.nd, m.nd)
    X0 = vec(m.mesh.X)
    for c in m.couples
        x = X0[c.dofs] + U[c.dofs]
        S = dot(c.sp, x); C = dot(c.cp, x); r2 = S^2 + C^2
        θp = (C * c.sp - S * c.cp) / r2
        θpp = (-2S * C * (c.sp * c.sp' - c.cp * c.cp') + (S^2 - C^2) * (c.sp * c.cp' + c.cp * c.sp')) / r2^2
        P[c.dofs] .+= c.M * θp
        KP[c.dofs, c.dofs] += c.M * θpp
    end
    return P, KP
end

"Rotation of the chord from node a to node b, in (−π, π]"
function chord_rotation(mesh::Mesh, U, a, b)
    d0 = mesh.X[:, b] - mesh.X[:, a]
    d = d0 + U[2b-1:2b] - U[2a-1:2a]
    return atan(d0[1] * d[2] - d0[2] * d[1], d0' * d)
end

function linear_solve(m::Model)
    for el in m.els; fill!(el.beta, 0); fill!(el.dbeta, 0); end
    K, _ = assemble(m, zeros(m.nd); stresses=:none)
    P, _ = load_vector(m, zeros(m.nd))
    fr = free_dofs(m); U = zeros(m.nd)
    U[fr] = lu(K[fr, fr]) \ P[fr]
    return U
end

"""
    newton_at(m, U0, λ; tol=1e-10, itmax=30) -> U, iterations, converged

Equilibrium at the fixed load factor `λ` by Newton's method from `U0`, normally the last point of the path below `λ`.
"""
function newton_at(m::Model, U0, λ; tol=1e-10, itmax=30)
    U = copy(U0); fr = free_dofs(m)
    for it in 1:itmax
        K, S = assemble(m, U; stresses=:compatible)
        P, KP = load_vector(m, U)
        R = λ * P - S
        K = K - λ * KP
        dU = zeros(m.nd); dU[fr] = lu(K[fr, fr]) \ R[fr]
        U .+= dU
        all(isfinite, U) || return U, it, false
        norm(dU[fr]) <= tol * max(norm(U[fr]), 1.0) && return U, it, true
    end
    return U, itmax, false
end

"Stress parameters β = H⁻¹ e(U) of an element"
stress_parameters(el::Elem, U) = el.Hinv * elem_strains(el, U[el.dofs])[1]

"""
Stress tensor of the element at the point `Xp` of the initial configuration: second Piola-Kirchhoff stress for the
Green-Lagrange measures, stress conjugate to the Biot strain in the rotated frame for `:biot`.
"""
function element_stress(el::Elem, U, Xp)
    s = mode_components(Xp, el.frame, el.T) * stress_parameters(el, U)
    return [s[1] s[3]; s[3] s[2]]
end

"Complementary energy ½ Σ_e βᵀ H β"
complementary_energy(m::Model, U) = sum((e = elem_strains(el, U[el.dofs])[1];
    0.5 * dot(e, el.Hinv * e)) for el in m.els)

"""
    buckling_matrices(m) -> K0, K1, K2, Kg, free

Matrices, on the free degrees of freedom, of the buckling problem along the linear fundamental path λ(q̂, β̂). For the
Green-Lagrange measures the energy is cubic and the problem (K0 + λ K1 + λ² K2) v = 0 is exact on that path. Kg is the
geometric matrix of the linearised problem (K0 + λ Kg) v = 0, which neglects the displacements before buckling.
"""
function buckling_matrices(m::Model)
    fr = free_dofs(m)
    q = linear_solve(m)
    I = Int[]; J = Int[]
    V0 = Float64[]; V1 = Float64[]; V2 = Float64[]; Vg = Float64[]
    for el in m.els
        for j in el.dofs, i in el.dofs; push!(I, i); push!(J, j); end
        u0 = zeros(length(el.dofs))
        _, B0, _ = elem_strains(el, u0)
        _, Bq, _ = elem_strains(el, q[el.dofs])
        B1 = Bq - B0
        β = el.Hinv * (B0 * q[el.dofs])
        _, _, G = elem_strains(el, u0, β)
        append!(V0, vec(B0' * el.Hinv * B0))
        append!(V1, vec(G + B0' * el.Hinv * B1 + B1' * el.Hinv * B0))
        append!(V2, vec(B1' * el.Hinv * B1))
        append!(Vg, vec(G))
    end
    S(V) = sparse(I, J, V, m.nd, m.nd)[fr, fr]
    return S(V0), S(V1), S(V2), S(Vg), fr
end

"""
    buckling(m; nev=1, quadratic=false) -> multipliers, modes

Smallest positive critical multipliers along the linear fundamental path and their modes (columns), from the linearised or
the quadratic problem (the latter only with the Green-Lagrange measures).
"""
function buckling(m::Model; nev::Int=1, quadratic::Bool=false)
    quadratic && m.measure == :biot && error("the quadratic buckling problem needs a Green-Lagrange measure")
    K0, K1, K2, Kg, fr = buckling_matrices(m)
    n = length(fr); sym(A) = (A + A') / 2
    # in terms of μ = 1/λ the smallest positive multipliers are the largest eigenvalues
    if quadratic
        In = sparse(1.0I, n, n); Z = spzeros(n, n)
        A = [-sym(K1) -sym(K2); In Z]; B = [sym(K0) Z; Z In]
    else
        A = -sym(Kg); B = sym(K0)
    end
    k = min(nev + 4, size(A, 1) - 2)
    μ, v = eigs(A, B; nev=k, which=:LR, v0=ones(size(A, 1)), maxiter=10000, tol=1e-12)
    ok = [i for i in eachindex(μ) if real(μ[i]) > 0 && abs(imag(μ[i])) < 1e-8 * abs(μ[i])]
    ok = ok[sortperm(real.(μ[ok]), rev=true)]; ok = ok[1:min(nev, length(ok))]
    modes = zeros(m.nd, length(ok))
    for (c, i) in enumerate(ok)
        w = real.(v[1:n, i]); modes[fr, c] = w / w[argmax(abs.(w))]
    end
    return [1 / real(μ[i]) for i in ok], modes
end
