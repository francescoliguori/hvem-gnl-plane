# Mixed element with self-equilibrated stresses. All the quantities refer to the initial configuration; x = X + u are the
# current nodal positions, ordered as (x1, y1, x2, y2, ...).

"Linear elastic material in plane stress (Saint Venant-Kirchhoff law in the Green-Lagrange strain) and thickness"
struct Material
    E::Float64
    ν::Float64
    th::Float64
end

compliance_matrix(m::Material) = [1.0 -m.ν 0.0; -m.ν 1.0 0.0; 0.0 0.0 2 * (1 + m.ν)] ./ m.E

"""
Strain measures:
- `:green_lagrange`  E_Γ, boundary-based Green-Lagrange strain with the product of the affine parts (the measure of the paper);
- `:edge`            E*, the same strain without that product;
- `:biot`            Biot strain in the frame of the mean rotation of the element (corotational kinematics).
"""
const MEASURES = (:green_lagrange, :edge, :biot)

mutable struct Elem
    nodes::Vector{Int}
    dofs::Vector{Int}
    measure::Symbol
    X::Vector{Float64}
    nb::Int
    H::Matrix{Float64}
    Hinv::Matrix{Float64}
    t::Array{Float64,3}          # nb × 2 × n: t_{k,a} = th ∫∂Ω N_a S_k n ds
    g::Matrix{Float64}           # 2 × n:      g_a = ∫∂Ω N_a n ds
    A::Float64
    trP::Vector{Float64}         # tr P_k, P_k = th ∫Ω S_k dΩ
    M::Vector{Matrix{Float64}}   # e_k = ½ Σ_ab (x_a·x_b) M_k[a,b] + c_k (Green-Lagrange measures)
    c::Vector{Float64}
    beta::Vector{Float64}        # stress parameters of the last converged point
    dbeta::Vector{Float64}       # their increment in the current step
    dbeta0::Vector{Float64}
    Ss::Vector{Float64}
    B::Matrix{Float64}
    frame::Tuple{Vector{Float64},Matrix{Float64}}   # (Xg, F): X = Xg + F ξ
    T::Matrix{Float64}                              # modes as combinations of the library
    B0::Matrix{Float64}                             # rows vec(X_c M_k): compatibility operator at u = 0
end

"Regular polygon with the number of vertices, the vertex centroid and the area of V, first edge horizontal"
function regular_polygon(V)
    n = size(V, 2)
    ρ = sqrt(2 * abs(polygon_area(V)) / (n * sin(2π / n)))
    φ = [-π / 2 - π / n + 2π * (k - 1) / n for k in 1:n]
    return vec(mean(V, dims=2)) .+ ρ .* [cos.(φ)'; sin.(φ)']
end

"""
Rigid rotation of the element with respect to its regular polygon: rotation of the polar decomposition of the mean gradient
of the displacement, linear on the edges, that takes the vertices of the regular polygon to those of the element.
"""
function element_rotation(V)
    n = size(V, 2); Vr = regular_polygon(V); u = V - Vr; Ar = polygon_area(Vr)
    F = Matrix(1.0I, 2, 2)
    for k in 1:n
        j = mod1(k + 1, n); d = Vr[:, j] - Vr[:, k]
        F .+= ((u[:, k] + u[:, j]) / 2) * [d[2], -d[1]]' / Ar
    end
    return atan(F[2, 1] - F[1, 2], F[1, 1] + F[2, 2])
end

"Symmetric stretch of the element from the tensor of its second moments of area, scaled with that of the regular polygon"
function element_stretch(V)
    A = polygon_area(V); Xc = poly_integrate(p -> p, V; ng=2) / A
    J = poly_integrate(p -> (d = p - Xc; d * d'), V; ng=2)
    Vr = regular_polygon(V); Xr = vec(mean(Vr, dims=2))
    j = tr(poly_integrate(p -> (d = p - Xr; d * d'), Vr; ng=2)) / 2
    E = eigen(Symmetric(J / j))
    return E.vectors * Diagonal(sqrt.(max.(E.values, 0.0))) * E.vectors'
end

"""
    local_frame(V) -> (Xg, F)

Local coordinates of the modes, X = Xg + F ξ with F = √A U Q: Q is the rotation of the element and U its stretch with unit
determinant. The modes are transformed as S = F S_loc Fᵀ, which preserves the zero divergence.
"""
function local_frame(V)
    φ = element_rotation(V)
    R = [cos(φ) -sin(φ); sin(φ) cos(φ)]
    Vs = element_stretch(V)
    return vec(mean(V, dims=2)), sqrt(abs(polygon_area(V))) * (Vs / sqrt(det(Vs))) * R
end

"Modes S_k at the point Xp, as 2 × 2 tensors in the global frame"
function mode_tensors(Xp, frame, T::AbstractMatrix)
    Xg, F = frame
    ξ = F \ (Xp - Xg)
    L = stress_library(ξ[1], ξ[2])[:, 1:size(T, 2)] * T'
    return [F * [L[1, k] L[3, k]; L[3, k] L[2, k]] * F' for k in axes(T, 1)]
end

"Modes S_k at the point Xp, as columns (S11, S22, S12) in the global frame"
function mode_components(Xp, frame, T::AbstractMatrix)
    Xg, F = frame
    ξ = F \ (Xp - Xg)
    L = stress_library(ξ[1], ξ[2])[:, 1:size(T, 2)] * T'
    K = size(T, 1); V = zeros(3, K)
    a, b, c, d = F[1, 1], F[1, 2], F[2, 1], F[2, 2]
    @inbounds for k in 1:K
        m11 = L[1, k]; m22 = L[2, k]; m12 = L[3, k]
        V[1, k] = a * (a * m11 + b * m12) + b * (a * m12 + b * m22)
        V[2, k] = c * (c * m11 + d * m12) + d * (c * m12 + d * m22)
        V[3, k] = a * (c * m11 + d * m12) + b * (c * m12 + d * m22)
    end
    return V
end

"Boundary operators t, g and flexibility H of the first L columns of the library, with exact edge integration"
function library_operators(V, frame, mat::Material, L::Int)
    n = size(V, 2); th = mat.th
    t = zeros(L, 2, n); g = zeros(2, n)
    Lib = zeros(3, NLIB); C = zeros(3, L); QC = zeros(3, L); H = zeros(L, L)
    ξq, wq = gauss01(4)
    for i in 1:n
        j = mod1(i + 1, n); d1, d2 = V[1, j] - V[1, i], V[2, j] - V[2, i]; ℓ = hypot(d1, d2); n1, n2 = d2 / ℓ, -d1 / ℓ
        g[1, i] += ℓ / 2 * n1; g[2, i] += ℓ / 2 * n2; g[1, j] += ℓ / 2 * n1; g[2, j] += ℓ / 2 * n2
        for (s, w) in zip(ξq, wq)
            global_components!(C, Lib, V[1, i] + s * d1, V[2, i] + s * d2, frame)
            for k in 1:L                                       # traction S_k n, shared by the two ends of the edge
                c = w * ℓ * th; t1 = (C[1, k] * n1 + C[3, k] * n2) * c; t2 = (C[3, k] * n1 + C[2, k] * n2) * c
                t[k, 1, i] += (1 - s) * t1; t[k, 2, i] += (1 - s) * t2; t[k, 1, j] += s * t1; t[k, 2, j] += s * t2
            end
        end
    end
    Q = compliance_matrix(mat); X, w = poly_points(V, LIB_DEG[L] + 1)
    for q in eachindex(w)
        global_components!(C, Lib, X[1, q], X[2, q], frame); mul!(QC, Q, C); mul!(H, transpose(C), QC, w[q] * th, 1.0)
    end
    return t, g, (H + H') / 2
end

"Components (S11, S22, S12) in the global frame of the first columns of the library at (x, y), written in the columns of C"
function global_components!(C, Lib, x, y, frame)
    Xg, F = frame; d1, d2 = x - Xg[1], y - Xg[2]
    D = F[1, 1] * F[2, 2] - F[1, 2] * F[2, 1]
    stress_library!(Lib, (F[2, 2] * d1 - F[1, 2] * d2) / D, (F[1, 1] * d2 - F[2, 1] * d1) / D)
    a, b, c, e = F[1, 1], F[1, 2], F[2, 1], F[2, 2]
    @inbounds for k in axes(C, 2)
        m11 = Lib[1, k]; m22 = Lib[2, k]; m12 = Lib[3, k]
        C[1, k] = a * (a * m11 + b * m12) + b * (a * m12 + b * m22)
        C[2, k] = c * (c * m11 + e * m12) + e * (c * m12 + e * m22)
        C[3, k] = a * (c * m11 + e * m12) + b * (c * m12 + e * m22)
    end
    return C
end

"""
    affine_gradients(V, g, A, ng) -> Xc, s, L

Affine part of the projected gradients of the hat functions, from the boundary: ∇φ_a ≈ g_a / A + L_aᵀ (X − Xc) / s with
s = √A. The integral of φ_a over the element is m_a = A/n + g_a·(Xc − Xv), Xv mean of the vertices.
"""
function affine_gradients(V, g, A, ng::Int)
    n = size(V, 2); s = sqrt(A)
    Xc = poly_integrate(p -> p, V; ng=ng) / A; Xv = vec(sum(V, dims=2)) / n
    m = [A / n + dot(g[:, a], Xc - Xv) for a in 1:n]
    b = zeros(2, 2, n)                                         # b[i, j, a] = ∫ z_i ∂_jφ_a
    for k in 1:n
        k2 = mod1(k + 1, n); d = V[:, k2] - V[:, k]; nℓ = (d[2], -d[1])
        z0 = (V[:, k] - Xc) / s; z1 = (V[:, k2] - Xc) / s
        for j in 1:2, i in 1:2
            b[i, j, k] += nℓ[j] * (z0[i] / 3 + z1[i] / 6)
            b[i, j, k2] += nℓ[j] * (z0[i] / 6 + z1[i] / 3)
        end
    end
    for a in 1:n, i in 1:2; b[i, i, a] -= m[a] / s; end
    Mz = poly_integrate(p -> (z = (p - Xc) / s; z * z'), V; ng=ng)
    return Xc, s, [Mz \ b[:, :, a] for a in 1:n]
end

"Contribution of the product of the affine parts to the matrices M_k of E_Γ: th ∫ Ĝᵀ S_k Ĝ"
function affine_product(V, g, A, frame, T, th)
    n = size(V, 2); nb = size(T, 1)
    deg = LIB_DEG[findlast(vec(any(T .!= 0, dims=1)))]
    ng = max(cld(n - 1, 2) + 3, cld(deg + 4, 2))               # exact for the degree deg + 2 of the integrand
    Xc, s, L = affine_gradients(V, g, A, ng)
    Xg, F = frame; Fi = inv(F); f11, f12, f21, f22 = F[1, 1], F[1, 2], F[2, 1], F[2, 2]
    X, w = poly_points(V, ng)
    Lib = zeros(3, NLIB); C = zeros(3, nb); G = zeros(2, n); Mh = zeros(n, n, nb)
    for q in eachindex(w)
        z1, z2 = (X[1, q] - Xc[1]) / s, (X[2, q] - Xc[2]) / s
        for a in 1:n, i in 1:2; G[i, a] = L[a][1, i] * z1 + L[a][2, i] * z2; end
        d1, d2 = X[1, q] - Xg[1], X[2, q] - Xg[2]
        stress_library!(Lib, Fi[1, 1] * d1 + Fi[1, 2] * d2, Fi[2, 1] * d1 + Fi[2, 2] * d2)
        mul!(C, Lib, transpose(T))
        for k in 1:nb                                          # S_k = F [C1 C3; C3 C2] Fᵀ, then w Gᵀ S_k G
            m11, m22, m12 = C[1, k], C[2, k], C[3, k]
            b11 = f11 * m11 + f12 * m12; b12 = f11 * m12 + f12 * m22; b21 = f21 * m11 + f22 * m12; b22 = f21 * m12 + f22 * m22
            s11 = b11 * f11 + b12 * f12; s12 = b11 * f21 + b12 * f22; s21 = b21 * f11 + b22 * f12; s22 = b21 * f21 + b22 * f22
            @inbounds for b in 1:n
                g1 = w[q] * (s11 * G[1, b] + s12 * G[2, b]); g2 = w[q] * (s21 * G[1, b] + s22 * G[2, b])
                for a in 1:n; Mh[a, b, k] += G[1, a] * g1 + G[2, a] * g2; end
            end
        end
    end
    return [th * (Mh[:, :, k] + Mh[:, :, k]') / 2 for k in 1:nb]
end

"""
    Elem(nodes, X, mat, measure)

Element with the vertices `nodes` (counter-clockwise) among the columns of `X`.
"""
function Elem(nodes::Vector{Int}, Xall::AbstractMatrix, mat::Material, measure::Symbol)
    measure in MEASURES || error("unknown strain measure $measure")
    V = Matrix(Xall[:, nodes]); n = length(nodes); th = mat.th
    polygon_area(V) > 0 || error("element with negative area: its nodes must be listed counter-clockwise")
    frame = local_frame(V)
    T = stress_modes(n)
    L = findlast(vec(any(T .!= 0, dims=1))); T = T[:, 1:L]
    tl, g, Hl = library_operators(V, frame, mat, L)
    nb = size(T, 1)
    t = zeros(nb, 2, n)
    for a in 1:n; t[:, :, a] = T * tl[:, :, a]; end
    H = T * Hl * T'; H = (H + H') / 2
    T = hcat(T, zeros(nb, NLIB - L))
    A = polygon_area(V)
    trP = [sum(V[i, a] * t[k, i, a] for i in 1:2, a in 1:n) for k in 1:nb]
    M = Matrix{Float64}[]; c = zeros(nb)
    if measure != :biot
        for k in 1:nb
            tk = t[k, :, :]
            P = V * tk'; P = (P + P') / 2
            C = g' * tk / A
            D = g' * P * g / A^2
            push!(M, C + C' - D)
            c[k] = -0.5 * trP[k]
        end
        measure == :green_lagrange && (M = M .+ affine_product(V, g, A, frame, T, th))
    end
    dofs = vec([2 * a - 1 + i for i in 0:1, a in nodes])
    z = zeros(nb)
    Vc = V .- mean(V, dims=2)
    B0 = measure == :biot ? zeros(0, 0) : reduce(vcat, [vec(Vc * M[k])' for k in 1:nb])
    return Elem(copy(nodes), dofs, measure, vec(V), nb, H, inv(H), t, g, A, trP, M, c,
                copy(z), copy(z), copy(z), copy(z), zeros(nb, 2n), frame, T, B0)
end

"""
    elem_strains(el, u, β=nothing) -> e, B, G

Generalised strains e(u), their derivative B and, if the stress parameters `β` are given, the geometric matrix
G = Σ_k β_k ∂²e_k/∂u². The positions are referred to the centroid of the vertices to limit the round-off.
"""
function elem_strains(el::Elem, u::AbstractVector, β=nothing)
    el.measure == :biot && return biot_strains(el, el.X + u, β)
    n = length(el.nodes); nb = el.nb
    U2 = reshape(u, 2, n); X2 = reshape(el.X, 2, n)
    Uc = U2 .- mean(U2, dims=2); Xc = X2 .- mean(X2, dims=2)
    Yc = Xc + Uc
    e = zeros(nb); B = zeros(nb, 2n)
    for k in 1:nb
        Y = Yc * el.M[k]
        e[k] = 0.5 * sum(Uc .* (Y + Xc * el.M[k]))
        B[k, :] = vec(Y)
    end
    β === nothing && return e, B, nothing
    Mβ = sum(β[k] * el.M[k] for k in 1:nb)
    return e, B, kron(Mβ, Matrix(1.0I, 2, 2))
end

"Generalised Biot strains from the current positions x: the rotation is that of the polar decomposition of the mean gradient"
function biot_strains(el::Elem, x::AbstractVector, β=nothing)
    n = length(el.nodes); nb = el.nb
    X2 = reshape(x, 2, n)
    e = zeros(nb); B = zeros(nb, 2n)
    A = el.A; g = el.g
    Fb = X2 * g' / A
    s = Fb[2, 1] - Fb[1, 2]; cθ = Fb[1, 1] + Fb[2, 2]; r2 = s^2 + cθ^2
    θ = atan(s, cθ)
    R = [cos(θ) -sin(θ); sin(θ) cos(θ)]
    Rp = [-sin(θ) -cos(θ); cos(θ) -sin(θ)]
    as = vec([-g[2, :]'; g[1, :]']) ./ A
    ac = vec(g) ./ A
    θx = (cθ * as - s * ac) / r2
    ρ = zeros(nb); v = zeros(2n, nb)
    for k in 1:nb
        tk = el.t[k, :, :]
        T = X2 * tk'
        e[k] = sum(R .* T) - el.trP[k]
        ρ[k] = sum(Rp .* T)
        v[:, k] = vec(Rp * tk)
        B[k, :] = vec(R * tk) + ρ[k] * θx
    end
    β === nothing && return e, B, nothing
    Hθ = (-2s * cθ * (as * as' - ac * ac') + (s^2 - cθ^2) * (as * ac' + ac * as')) / r2^2
    G = zeros(2n, 2n)
    for k in 1:nb
        vk = v[:, k]
        G .+= β[k] .* (vk * θx' + θx * vk' - (e[k] + el.trP[k]) * (θx * θx') + ρ[k] * Hθ)
    end
    return e, B, G
end

struct KernelWS
    Uc::Matrix{Float64}
    UM::Matrix{Float64}
    e::Vector{Float64}
    σ::Vector{Float64}
    βi::Vector{Float64}
    v::Vector{Float64}
    v2::Vector{Float64}
    Mβ::Matrix{Float64}
    HB::Matrix{Float64}
end
KernelWS(el::Elem) = (n = length(el.nodes); nb = el.nb;
                      KernelWS(zeros(2, n), zeros(2, n), zeros(nb), zeros(nb), zeros(nb), zeros(nb), zeros(nb),
                               zeros(n, n), zeros(nb, 2n)))

"""
    elem_kernel!(Ke, Se, el, u, stresses, ws)

Tangent matrix Ke = Bᵀ H⁻¹ B + G and internal forces Se = Bᵀ H⁻¹ e of the element at the displacements `u`.
`stresses` selects the parameters of the geometric matrix G (see `assemble`).
"""
function elem_kernel!(Ke, Se, el::Elem, u, stresses, ws::KernelWS)
    nb = el.nb; n = length(el.nodes); B = el.B
    if el.measure == :biot
        βi = stresses == :mixed ? el.beta + el.dbeta :
             stresses == :compatible ? el.Hinv * elem_strains(el, u)[1] : zeros(nb)
        e, Bx, G = elem_strains(el, u, βi)
        σ = el.Hinv * e
        Se .= Bx' * σ; B .= Bx
        stresses == :mixed && (el.Ss .= σ .- βi)
        Ke .= Bx' * el.Hinv * Bx .+ G
        return nothing
    end
    Uc = ws.Uc; UM = ws.UM
    copyto!(Uc, u)
    @inbounds for i in 1:2
        s = 0.0
        for a in 1:n; s += Uc[i, a]; end
        s /= n
        for a in 1:n; Uc[i, a] -= s; end
    end
    @inbounds for k in 1:nb
        Mk = el.M[k]
        for b in 1:n, i in 1:2
            p = 0.0
            for a in 1:n; p += Uc[i, a] * Mk[a, b]; end
            UM[i, b] = p
        end
        ek = 0.0
        for j in 1:2n
            ek += el.B0[k, j] * Uc[j] + 0.5 * Uc[j] * UM[j]
            B[k, j] = el.B0[k, j] + UM[j]
        end
        ws.e[k] = ek
    end
    mul!(ws.σ, el.Hinv, ws.e)
    if stresses == :mixed
        ws.βi .= el.beta .+ el.dbeta
    elseif stresses == :compatible
        ws.βi .= ws.σ
    else
        fill!(ws.βi, 0.0)
    end
    Mβ = ws.Mβ; fill!(Mβ, 0.0)
    for k in 1:nb
        ws.βi[k] == 0 || axpy!(ws.βi[k], el.M[k], Mβ)
    end
    mul!(ws.HB, el.Hinv, B)
    mul!(Ke, transpose(B), ws.HB)
    @inbounds for b in 1:n, a in 1:n
        gab = Mβ[a, b]
        for i in 1:2; Ke[2(a-1)+i, 2(b-1)+i] += gab; end
    end
    mul!(Se, transpose(B), ws.σ)
    stresses == :mixed && (el.Ss .= ws.σ .- ws.βi)
    return nothing
end

"Number of spurious (zero-energy) deformation modes of the element in the initial configuration"
function spurious_modes(el::Elem)
    _, B, _ = elem_strains(el, zeros(length(el.dofs)))
    μ = eigvals(Symmetric(B' * el.Hinv * B))
    return count(<(1e-10 * maximum(μ)), μ) - 3
end
