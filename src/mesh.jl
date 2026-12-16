# Polygonal meshes: structured quadrilaterals and duals of a triangulation.

struct Mesh
    X::Matrix{Float64}               # 2 × nn initial coordinates
    elems::Vector{Vector{Int}}
end

function orient_ccw!(X, elems)
    for e in elems
        polygon_area(X[:, e]) < 0 && reverse!(e)
    end
    return elems
end

"nx × ny grid of the unit square (ξ, η) mapped by f(ξ, η) -> (x, y)"
function quad_grid(nx, ny, f)
    id(i, j) = j * (nx + 1) + i + 1
    X = zeros(2, (nx + 1) * (ny + 1))
    for j in 0:ny, i in 0:nx
        X[:, id(i, j)] .= f(i / nx, j / ny)
    end
    elems = [[id(i, j), id(i + 1, j), id(i + 1, j + 1), id(i, j + 1)] for j in 0:ny-1 for i in 0:nx-1]
    return Mesh(X, orient_ccw!(X, elems))
end

"""
    dual_mesh(P, T)

Dual of the triangulation with vertices `P` (2 × np) and counter-clockwise triangles `T` (3 × nt): one polygon for each
vertex, with nodes at the centroids of its triangles and, on the boundary, at the midpoints of the edges and at the vertex
itself. At a re-entrant corner the polygon is not convex.
"""
function dual_mesh(P::AbstractMatrix, T::AbstractMatrix{Int})
    nt = size(T, 2); np = size(P, 2)
    edict = Dict{Tuple{Int,Int},Vector{Int}}()
    for k in 1:nt, (a, b) in ((T[1, k], T[2, k]), (T[2, k], T[3, k]), (T[3, k], T[1, k]))
        push!(get!(edict, minmax(a, b), Int[]), k)
    end
    bdedges = sort([e for (e, ts) in edict if length(ts) == 1])
    bid = Dict(e => i for (i, e) in enumerate(bdedges))
    isbd = falses(np); for e in bdedges; isbd[e[1]] = true; isbd[e[2]] = true; end
    cent = reduce(hcat, [vec(mean(P[:, T[:, k]], dims=2)) for k in 1:nt])
    mids = reduce(hcat, [(P[:, e[1]] + P[:, e[2]]) / 2 for e in bdedges])
    X = hcat(cent, mids, P); nb = length(bdedges)
    vtris = [Int[] for _ in 1:np]
    for k in 1:nt, a in T[:, k]; push!(vtris[a], k); end
    vbd = [Int[] for _ in 1:np]
    for e in bdedges; push!(vbd[e[1]], bid[e]); push!(vbd[e[2]], bid[e]); end
    function others(k, ip)                             # the other two vertices of triangle k, in order after ip
        t = T[:, k]; i = findfirst(==(ip), t)
        return t[mod1(i + 1, 3)], t[mod1(i + 2, 3)]
    end
    function fan(ip, k0, kstop)
        seq = [k0]; k = k0
        while true
            _, b = others(k, ip)
            ts = edict[minmax(ip, b)]
            length(ts) == 1 && break
            k = ts[1] == k ? ts[2] : ts[1]
            k == kstop && break
            push!(seq, k)
        end
        return seq
    end
    elems = Vector{Vector{Int}}()
    for ip in 1:np
        isempty(vtris[ip]) && continue
        if !isbd[ip]
            k0 = vtris[ip][1]
            push!(elems, fan(ip, k0, k0))
        else
            length(vbd[ip]) == 2 || error("the triangulation touches itself at a boundary vertex")
            k0 = 0; s = (0, 0)
            for bi in vbd[ip]
                e = bdedges[bi]; k = edict[e][1]
                a, _ = others(k, ip)
                minmax(ip, a) == e && (k0 = k; s = e)
            end
            seq = fan(ip, k0, 0)
            _, b = others(seq[end], ip); f = minmax(ip, b)
            push!(elems, [nt + nb + ip; nt + bid[s]; seq; nt + bid[f]])
        end
    end
    used = sort(unique(vcat(elems...)))
    newid = zeros(Int, size(X, 2)); newid[used] = 1:length(used)
    X = X[:, used]; elems = [newid[e] for e in elems]
    return Mesh(X, orient_ccw!(X, elems))
end

function boundary_edges(m::Mesh)
    cnt = Dict{Tuple{Int,Int},Int}()
    for e in m.elems, k in eachindex(e)
        key = minmax(e[k], e[mod1(k + 1, length(e))]); cnt[key] = get(cnt, key, 0) + 1
    end
    return sort([k for (k, c) in cnt if c == 1])
end

"Boundary of the mesh as closed loops of nodes"
function boundary_loops(m::Mesh)
    directed = Dict{Int,Vector{Int}}(); inner = Set{Tuple{Int,Int}}()
    for e in m.elems, k in eachindex(e); push!(inner, (e[k], e[mod1(k + 1, length(e))])); end
    for (a, b) in inner; (b, a) in inner || push!(get!(directed, a, Int[]), b); end
    loops = Vector{Int}[]
    while !isempty(directed)
        a = minimum(keys(directed)); loop = [a]
        while haskey(directed, loop[end])
            b = popfirst!(directed[loop[end]]); isempty(directed[loop[end]]) && delete!(directed, loop[end])
            push!(loop, b)
            b == a && break
        end
        push!(loops, loop)
    end
    return loops
end

nearest_node(m::Mesh, p) = argmin([hypot(m.X[1, i] - p[1], m.X[2, i] - p[2]) for i in 1:size(m.X, 2)])

function check_mesh(m::Mesh)
    nn = size(m.X, 2)
    isempty(m.elems) && error("the mesh has no elements")
    for (k, e) in enumerate(m.elems)
        all(i -> 1 <= i <= nn, e) || error("element $k refers to a node that does not exist (the mesh has $nn nodes)")
        allunique(e) || error("element $k repeats a node")
        3 <= length(e) <= MAX_SIDES || error("element $k has $(length(e)) sides: from 3 to $MAX_SIDES are allowed")
        abs(polygon_area(m.X[:, e])) > 0 || error("element $k has zero area")
    end
    free = setdiff(1:nn, vcat(m.elems...))
    isempty(free) || error("$(length(free)) nodes of the mesh belong to no element (the first is node $(free[1]))")
    return m
end
