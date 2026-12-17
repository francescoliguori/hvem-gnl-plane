# Data of the stress maps. The triangles of an element have their own vertices, because the stress is discontinuous between elements.

function ear_clip(V)
    idx = collect(1:size(V, 2)); tris = NTuple{3,Int}[]
    cr(a, b, c) = (b[1] - a[1]) * (c[2] - a[2]) - (b[2] - a[2]) * (c[1] - a[1])
    inside(p, a, b, c) = cr(a, b, p) >= 0 && cr(b, c, p) >= 0 && cr(c, a, p) >= 0
    flat = 1e-12 * abs(polygon_area(V))
    while length(idx) > 3
        found = false
        for t in eachindex(idx)
            i, j, k = idx[mod1(t - 1, end)], idx[t], idx[mod1(t + 1, end)]
            a, b, c = V[:, i], V[:, j], V[:, k]
            cr(a, b, c) <= flat && continue
            any(q -> q ∉ (i, j, k) && inside(V[:, q], a, b, c), idx) && continue
            push!(tris, (i, j, k)); deleteat!(idx, t); found = true; break
        end
        found || break
    end
    length(idx) == 3 && push!(tris, Tuple(idx))
    return tris
end

struct CellMap
    W::Matrix{Float64}             # n × np: the points of the map are V * W, in both configurations
    S::Matrix{Float64}             # 3np × nb: stress components at the points from the stress parameters
end

struct StressMap
    cells::Vector{CellMap}
    offset::Vector{Int}            # points before those of each element
    triangles::Matrix{Int}
    np::Int
end

const STRESS_NAMES = ["S11", "S22", "S12", "von Mises"]

function StressMap(m::Model; div::Int=2)
    cells = CellMap[]; offset = Int[]; tri = NTuple{3,Int}[]; np = 0
    cr(a, b) = a[1] * b[2] - a[2] * b[1]
    for el in m.els
        n = length(el.nodes); V = reshape(el.X, 2, n); c = vec(mean(V, dims=2))
        # 0 is the mean of the vertices
        corner(k) = k == 0 ? fill(1 / n, n) : Float64[i == k for i in 1:n]
        star = all(k -> cr(V[:, k] - c, V[:, mod1(k + 1, n)] - c) > 0, 1:n)
        W = Vector{Float64}[]
        for (a, b, d) in (star ? [(0, k, mod1(k + 1, n)) for k in 1:n] : ear_clip(V))
            id = Dict{Tuple{Int,Int},Int}(); wa, wb, wd = corner(a), corner(b), corner(d)
            for i in 0:div, j in 0:div-i
                push!(W, ((div - i - j) * wa + i * wb + j * wd) / div); id[(i, j)] = np + length(W)
            end
            for i in 0:div-1, j in 0:div-1-i
                push!(tri, (id[(i, j)], id[(i + 1, j)], id[(i, j + 1)]))
                i + j < div - 1 && push!(tri, (id[(i + 1, j)], id[(i + 1, j + 1)], id[(i, j + 1)]))
            end
        end
        Wm = reduce(hcat, W); P = V * Wm
        push!(cells, CellMap(Wm, reduce(vcat, [mode_components(P[:, q], el.frame, el.T) for q in axes(P, 2)])))
        push!(offset, np); np += length(W)
    end
    return StressMap(cells, offset, reduce(hcat, [collect(t) for t in tri]), np)
end

"Positions (2 × np) of the points of the map, with the displacements U multiplied by `factor`"
function map_points(s::StressMap, m::Model, U, factor=1.0)
    x = m.mesh.X + factor * reshape(U, 2, :); P = Matrix{Float64}(undef, 2, s.np)
    for (el, c, o) in zip(m.els, s.cells, s.offset)
        P[:, o+1:o+size(c.W, 2)] = x[:, el.nodes] * c.W
    end
    return P
end

"""
Stress component number `comp` of STRESS_NAMES at the points of the map; `linear` for the stresses of the linear solution.
Only the points of `elements` are computed, the others are NaN.
"""
function map_stress(s::StressMap, m::Model, U, comp::Int; linear::Bool=false, elements=eachindex(m.els))
    v = fill(NaN, s.np)
    for e in elements
        el, c, o = m.els[e], s.cells[e], s.offset[e]
        u = U[el.dofs]
        β = el.Hinv * (linear ? elem_strains(el, zero(u))[2] * u : elem_strains(el, u)[1])
        S = reshape(c.S * β, 3, :)
        for q in axes(S, 2)
            a, b, t = S[1, q], S[2, q], S[3, q]
            v[o+q] = comp == 1 ? a : comp == 2 ? b : comp == 3 ? t : sqrt(a^2 - a * b + b^2 + 3t^2)
        end
    end
    return v
end

"Range of the colours: the 2nd and 98th percentiles of the stress, widened if they coincide"
function colour_range(v)
    s = sort(v); n = length(s)
    lo, hi = s[clamp(round(Int, 0.02n), 1, n)], s[clamp(round(Int, 0.98n), 1, n)]
    w = max(abs(lo), abs(hi), 1e-12)
    return hi - lo > 1e-6 * w ? (lo, hi) : (lo - 0.5w, hi + 0.5w)
end
