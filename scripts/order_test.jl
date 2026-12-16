# Order of the strain measures on single elements of decreasing size, under a smooth deformation.
#   julia --project=. scripts/order_test.jl
# Two checks: with the exact positions on the boundary and their exact mean, which isolates the error of the measure, and with the
# generalised strains of the element, which knows the positions of the vertices only.
@isdefined(Options) || include("common.jl")

const CENTRE = [0.6, -0.4]
position(X) = [cos(0.7) -sin(0.7); sin(0.7) cos(0.7)] * [X[1] + 0.3sin(X[2]) + 0.2X[1]^2, X[2] + 0.4sin(X[1]) +
    0.25X[1] * X[2]]
gradient(X) = [cos(0.7) -sin(0.7); sin(0.7) cos(0.7)] * [1+0.4X[1] 0.3cos(X[2]);
    0.4cos(X[1])+0.25X[2] 1+0.25X[1]]
rotation_of(F) = (θ = atan(F[2, 1] - F[1, 2], F[1, 1] + F[2, 2]); [cos(θ) -sin(θ); sin(θ) cos(θ)])

function gauss(n)
    λ, v = eigen(SymTridiagonal(zeros(n), [k / sqrt(4k^2 - 1) for k in 1:n-1]))
    return (λ .+ 1) ./ 2, v[1, :] .^ 2
end

"Points and weights in the element, for the exact work of the smooth deformation, which is not a polynomial"
function interior_points(V; n=14)
    g, w = gauss(n); c = vec(mean(V, dims=2)); X = Vector{Float64}[]; W = Float64[]
    for k in axes(V, 2)
        a, b = V[:, k] - c, V[:, mod1(k + 1, end)] - c
        for (u, wu) in zip(g, w), (v, wv) in zip(g, w)
            push!(X, c + u * a + v * (1 - u) * b); push!(W, wu * wv * (1 - u) * abs(a[1] * b[2] - a[2] * b[1]))
        end
    end
    return X, W
end

"Points on the edges, with the outward normals multiplied by the weights"
function edge_points(V; n=20)
    g, w = gauss(n); X = Vector{Float64}[]; N = Vector{Float64}[]
    for k in axes(V, 2)
        a, b = V[:, k], V[:, mod1(k + 1, end)]; d = b - a
        for (u, wu) in zip(g, w); push!(X, a + u * d); push!(N, wu * [d[2], -d[1]]); end
    end
    return X, N
end

"Largest relative errors of the work of the modes, (all the modes, constant modes), for each measure"
function measure_errors(V)
    n = size(V, 2)
    mat = Material(1.0, 0.0, 1.0)
    els = Dict(s => P.Elem(collect(1:n), V, mat, s) for s in P.MEASURES)
    el = els[:green_lagrange]; nb = el.nb; A = el.A; h = sqrt(A)
    modes(X) = (c = P.mode_components(X, el.frame, el.T); [[c[1, k] c[3, k]; c[3, k] c[2, k]] for k in 1:nb])
    Xi, Wi = interior_points(V)
    Xe, Ne = edge_points(V)
    Si = modes.(Xi)
    Se = modes.(Xe)
    xe = position.(Xe)
    Fi = gradient.(Xi)
    F̄ = sum(x * N' for (x, N) in zip(xe, Ne)) / A
    T = [sum(x * (S[k] * N)' for (x, S, N) in zip(xe, Se, Ne)) for k in 1:nb]
    P̄ = [sum(w * S[k] for (w, S) in zip(Wi, Si)) for k in 1:nb]
    # affine part of the gradient from its first moments, by parts on the boundary
    Xc = sum(w * X for (w, X) in zip(Wi, Xi)) / A
    z(X) = (X - Xc) / h
    x̄ = sum(w * position(X) for (w, X) in zip(Wi, Xi))
    Z = sum(w * z(X) * z(X)' for (w, X) in zip(Wi, Xi)); e(i) = [i == 1, i == 2]
    Q = [sum(z(X)[i] * x * N' for (X, x, N) in zip(Xe, xe, Ne)) - x̄ * e(i)' / h for i in 1:2]
    G = [sum(inv(Z)[i, j] * Q[j] for j in 1:2) for i in 1:2]; F̂(X) = z(X)[1] * G[1] + z(X)[2] * G[2]
    work(f) = [sum(w * dot(S[k], f(X, F)) for (w, S, X, F) in zip(Wi, Si, Xi, Fi)) for k in 1:nb]
    exact = work((X, F) -> (F' * F - I) / 2)
    exact_biot = work((X, F) -> (R = rotation_of(F); (R' * F + F' * R) / 2 - I))
    edge = [dot(F̄, T[k]) - dot(P̄[k], F̄' * F̄ + I) / 2 for k in 1:nb]
    values = Dict(:edge => edge, :green_lagrange => edge + work((X, F) -> (H = F̂(X); H' * H / 2)),
        :biot => [dot(rotation_of(F̄), T[k]) - tr(P̄[k]) for k in 1:nb])
    F0 = gradient(CENTRE)
    scale = A * maximum(abs, (F0' * F0 - I) / 2) .* [maximum(S -> maximum(abs, S[k]), Si) for k in 1:nb]
    u = vec(reduce(hcat, position.(eachcol(V))) - V)
    errors(v, s) = (d = abs.(v - (s == :biot ? exact_biot : exact)) ./ scale; (maximum(d), maximum(d[1:3])))
    return Dict((s, kind) => errors(kind == :exact ? values[s] : P.elem_strains(els[s], u)[1],
        s) for s in P.MEASURES for kind in (:exact, :element))
end

function order_test(o::Options)
    println("Order of the strain measures: slope of the error between h = 0.25 and h = 0.03125, all the modes and constant modes")
    sizes = [0.5 / 2^j for j in 0:5]; rows = []; slopes = []
    @printf("  %-22s %-15s %20s %20s\n", "element", "strain", "exact boundary", "data of the element")
    for c in P.parse_json(P.resource("scripts", "meshes", "order_elements.json"))
        V0 = reduce(hcat, [Float64.(v) for v in c["vertices"]]); name = "$(c["shape"]), $(c["sides"]) sides"
        E = [measure_errors(CENTRE .+ h * V0) for h in sizes]
        for s in (isempty(o.strains) ? P.MEASURES : Tuple(o.strains))
            for (j, h) in enumerate(sizes)
                push!(rows, (c["sides"], c["shape"], h, STRAIN_LABEL[s], E[j][s, :exact]...,
                    E[j][s, :element]...))
            end
            function slope(kind, i)
                x = log.(sizes[2:5])
                y = [log(E[j][s, kind][i]) for j in 2:5]
                dot(x .- mean(x), y) / sum(abs2, x .- mean(x))
            end
            q = [slope(k, i) for k in (:exact, :element) for i in 1:2]
            push!(slopes, (c["sides"], c["shape"], STRAIN_LABEL[s], round.(q, digits=3)...))
            @printf("  %-22s %-15s %10.2f %9.2f %10.2f %9.2f\n", name, STRAIN_LABEL[s], q...)
        end
    end
    write_table(o, "order_test_slopes", ["sides", "shape", "strain", "all modes", "constant modes",
        "element: all modes", "element: constant modes"], slopes)
    return write_table(o, "order_test", ["sides", "shape", "h", "strain", "all modes", "constant modes",
        "element: all modes", "element: constant modes"], rows)
end

abspath(PROGRAM_FILE) == @__FILE__() && run_script(order_test)
