# Gauss-Legendre rules and exact integration of polynomials over polygons, edge by edge.

function gauss_legendre(n::Int)
    n == 1 && return [0.0], [2.0]
    β = [k / sqrt(4k^2 - 1) for k in 1:n-1]
    λ, V = eigen(SymTridiagonal(zeros(n), β))
    return λ, 2 .* V[1, :] .^ 2
end

const GAUSS01 = [(x = gauss_legendre(n); ((x[1] .+ 1) ./ 2, x[2] ./ 2)) for n in 1:20]
"Gauss-Legendre rule on [0, 1]; the arrays of the first rules are shared and must not be changed"
function gauss01(n::Int)
    n <= length(GAUSS01) && return GAUSS01[n]
    x, w = gauss_legendre(n)
    return (x .+ 1) ./ 2, w ./ 2
end

"""
    poly_integrate(f, V; ng=5)

Integral of `f` over the simple polygon (convex or not) with counter-clockwise vertices `V` (2 × n), reduced to its edges
by the divergence theorem. With X_g the mean of the vertices,

    ∫_Ω f dΩ = Σ_edges d_a ∫_edge f̃ ds,   d_a = (X − X_g)·n_a,   f̃(X) = ∫₀¹ t f(X_g + t (X − X_g)) dt.

`ng` points along the edge and `ng` in t: exact for polynomials of degree up to 2ng − 2.
"""
function poly_integrate(f, V::AbstractMatrix; ng::Int=5)
    X, w = poly_points(V, ng)
    tot = f(X[:, 1]) * w[1]
    for q in 2:length(w); tot += f(X[:, q]) * w[q]; end
    return tot
end

"Points (2 × N) and weights of the rule of `poly_integrate`"
function poly_points(V::AbstractMatrix, ng::Int)
    n = size(V, 2); c1, c2 = sum(view(V, 1, :)) / n, sum(view(V, 2, :)) / n
    ξ, w = gauss01(ng); X = Matrix{Float64}(undef, 2, n * ng^2); W = Vector{Float64}(undef, n * ng^2); q = 0
    for i in 1:n
        j = mod1(i + 1, n); d1 = (V[1, i] - c1, V[2, i] - c2); d2 = (V[1, j] - V[1, i], V[2, j] - V[2, i])
        J0 = d1[1] * (V[2, j] - c2) - d1[2] * (V[1, j] - c1)
        for (u, wu) in zip(ξ, w), (v, wv) in zip(ξ, w)
            q += 1; X[1, q] = c1 + u * d1[1] + u * v * d2[1]; X[2, q] = c2 + u * d1[2] + u * v * d2[2]
            W[q] = wu * wv * u * J0
        end
    end
    return X, W
end

polygon_area(V) = 0.5 * sum(V[1, i] * V[2, mod1(i + 1, size(V, 2))] - V[1, mod1(i + 1, size(V, 2))] *
    V[2, i] for i in 1:size(V, 2))
