# Gauss-Legendre rules and exact integration of polynomials over polygons, edge by edge.

function gauss_legendre(n::Int)
    n == 1 && return [0.0], [2.0]
    β = [k / sqrt(4k^2 - 1) for k in 1:n-1]
    λ, V = eigen(SymTridiagonal(zeros(n), β))
    return λ, 2 .* V[1, :] .^ 2
end

function gauss01(n::Int)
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
    n = size(V, 2)
    c = vec(mean(V, dims=2))
    ξ, w = gauss01(ng)
    tot = nothing
    for i in 1:n
        a = V[:, i]; b = V[:, mod1(i + 1, n)]
        d1 = a - c; d2 = b - a
        J0 = d1[1] * (b[2] - c[2]) - d1[2] * (b[1] - c[1])
        for (u, wu) in zip(ξ, w), (v, wv) in zip(ξ, w)
            p = c + u * d1 + u * v * d2
            val = f(p) * (wu * wv * u * J0)
            tot = tot === nothing ? val : tot + val
        end
    end
    return tot
end

polygon_area(V) = 0.5 * sum(V[1, i] * V[2, mod1(i + 1, size(V, 2))] - V[1, mod1(i + 1, size(V, 2))] *
    V[2, i] for i in 1:size(V, 2))
