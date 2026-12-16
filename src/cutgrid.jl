# Polygonal meshes obtained by cutting a regular grid of square cells with the outline and the holes of the geometry.
#  1. the boundary is replaced by the polygon through its intersections with the grid lines, with further vertices at the
#     corners and, on arcs, between two intersections that are far apart;
#  2. each cell crossed by the boundary is replaced by its parts inside the domain;
#  3. parts with a small area are merged with the neighbour that shares the longest edge;
#  4. short edges are collapsed.

const CUT_ARC = π / 6            # largest angle of a chord between two grid lines ...
const CUT_CHORD = 0.3            # ... as long as the chord is not shorter than this fraction of the cell size
const CUT_AREA = 0.12            # parts smaller than this fraction of the area of a cell are merged
const CUT_EDGE = 0.15            # edges shorter than this fraction of the cell size are collapsed
const CUT_SIDES = 14             # largest number of sides of a merged element

"Arc of an ellipse (a circle if a = b), or a segment, with the parameter running from t0 to t1 along the boundary"
struct Piece
    kind::Symbol                 # :segment | :arc
    P::Pt
    u::Pt                        # X(t) = P + t u                     (segment, t from 0 to 1)
    v::Pt                        # X(t) = P + cos(t) u + sin(t) v     (arc)
    t0::Float64
    t1::Float64
end
at(p::Piece, t) = p.kind == :segment ? p.P + t * p.u : p.P + cos(t) * p.u + sin(t) * p.v

piece(c::Curve) = c.kind == :segment ? Piece(:segment, c.a, c.b - c.a, [0.0, 0.0], 0.0, 1.0) :
                  (r = radius(c); s = start_angle(c); Piece(:arc, c.centre, [r, 0.0], [0.0, r], s,
                      s + opening(c)))

function loop_pieces(curves::Vector{Curve}, ccw::Bool)
    X = reduce(hcat, [curve_point(c, t) for c in curves for t in range(0, 1, length=33)[1:end-1]])
    (polygon_area(X) > 0) == ccw && return piece.(curves)
    return [piece(Curve(c.name, c.kind, c.b, c.a, c.centre, !c.clockwise)) for c in reverse(curves)]
end

"Pieces of the boundary of a hole, clockwise so that the domain is on the left"
function hole_pieces(p::Problem, h::Hole)
    h.kind == :outline && return loop_pieces(oriented_loop(h.curves, p.curves), false)
    c, s = cosd(h.angle), sind(h.angle)
    return [Piece(:arc, h.centre, h.axes[1] * [c, s], h.axes[2] * [-s, c], 2π, 0.0)]
end

"Parameters where the piece crosses the grid lines, its ends excluded if it is not a full circle or ellipse: (t, direction, line)"
function crossings(p::Piece, origin, h)
    out = Tuple{Float64,Int,Int}[]; lo, hi = minmax(p.t0, p.t1); tol = 1e-9 * (hi - lo)
    for d in 1:2
        if p.kind == :segment
            p.u[d] == 0 && continue
            a, b = minmax(p.P[d], p.P[d] + p.u[d])
            for k in ceil(Int, (a - origin[d]) / h):floor(Int, (b - origin[d]) / h)
                push!(out, ((origin[d] + k * h - p.P[d]) / p.u[d], d, k))
            end
        else                                              # X_d(t) = P_d + R cos(t − φ)
            R = hypot(p.u[d], p.v[d]); φ = atan(p.v[d], p.u[d])
            for k in ceil(Int, (p.P[d] - R - origin[d]) / h):floor(Int, (p.P[d] + R - origin[d]) / h)
                q = (origin[d] + k * h - p.P[d]) / R
                abs(q) < 1 - 1e-12 || continue
                for t in (φ + acos(q), φ - acos(q))
                    push!(out, (lo + mod(t - lo, 2π), d, k))
                end
            end
        end
    end
    hi - lo > 2π - 1e-9 || filter!(c -> lo + tol < c[1] < hi - tol, out)
    return sort!(out, by=first, rev=p.t1 < p.t0)
end

"Coordinates within `tol` of a grid line are moved onto it"
snap(x, origin, h, tol) = [(k = round((x[d] - origin[d]) / h); abs(x[d] - origin[d] - k * h) < tol ?
    origin[d] + k * h : x[d]) for d in 1:2]

"Vertices of the polygon that replaces a closed loop; `nothing` for a hole that crosses fewer than two grid lines"
function loop_polygon(pieces::Vector{Piece}, origin, h)
    closed = length(pieces) == 1                          # a full circle or ellipse: its ends are not corners
    V = Pt[]; ncross = 0
    for p in pieces
        cr = crossings(p, origin, h); ncross += length(cr)
        if closed
            length(cr) < 2 && return nothing
            s = p.t1 > p.t0 ? 2π : -2π
            ts = [first.(cr); cr[1][1] + s]
        else
            ts = [p.t0; first.(cr); p.t1]
        end
        for k in 1:length(ts)-1
            x = at(p, ts[k])
            j = closed ? k : k - 1                          # crossing number, 0 at the start of the piece
            j >= 1 && (x[cr[j][2]] = origin[cr[j][2]] + cr[j][3] * h)
            push!(V, snap(x, origin, h, 1e-7h))
            p.kind == :arc || continue
            len = sum(norm(at(p, a) - at(p, b)) for (a, b) in ((ts[k] + (ts[k+1] - ts[k]) * i / 32,
                ts[k] + (ts[k+1] - ts[k]) * (i + 1) / 32) for i in 0:31))
            n = ceil(Int, abs(ts[k+1] - ts[k]) / CUT_ARC - 1e-9)
            while n > 1 && len / n < CUT_CHORD * h; n -= 1; end
            closed && length(cr) == 2 && (n = max(n, 2))
            for i in 1:n-1; push!(V, snap(at(p, ts[k] + (ts[k+1] - ts[k]) * i / n), origin, h, 1e-7h)); end
        end
    end
    keep = [k for k in eachindex(V) if norm(V[k] - V[mod1(k - 1, length(V))]) > 1e-7h]
    V = V[keep]
    return ncross >= 2 && length(V) >= 3 ? V : nothing
end

function inside_polygon(x, V)
    c = false; n = length(V)
    for i in 1:n
        a, b = V[i], V[mod1(i + 1, n)]
        (a[2] > x[2]) != (b[2] > x[2]) && x[1] < a[1] + (x[2] - a[2]) / (b[2] - a[2]) * (b[1] - a[1]) &&
            (c = !c)
    end
    return c
end

"Is the polygon simple, i.e. without intersections or contacts between edges that are not consecutive?"
function is_simple(V::AbstractMatrix)
    n = size(V, 2); tol = 1e-12 * sum(abs2, V[:, 1] - V[:, 2])
    cr(i, j, k) = (V[1, j] - V[1, i]) * (V[2, k] - V[2, i]) - (V[2, j] - V[2, i]) * (V[1, k] - V[1, i])
    between(i, j, k) = min(V[1, i], V[1, j]) <= V[1, k] <= max(V[1, i], V[1, j]) &&
        min(V[2, i], V[2, j]) <= V[2, k] <= max(V[2, i], V[2, j])
    for a in 1:n-2, c in a+2:n
        a == 1 && c == n && continue
        b = a + 1; d = mod1(c + 1, n)
        s1, s2, s3, s4 = cr(a, b, c), cr(a, b, d), cr(c, d, a), cr(c, d, b)
        s1 * s2 < 0 && s3 * s4 < 0 && return false
        (abs(s1) <= tol && between(a, b, c)) || (abs(s2) <= tol && between(a, b, d)) ||
            (abs(s3) <= tol && between(c, d, a)) || (abs(s4) <= tol && between(c, d, b)) || continue
        return false
    end
    return true
end

"""
    cut_grid_mesh(p, h) -> Mesh

Mesh of the geometry of the problem obtained by cutting a grid of square cells of size `h`, with its origin at the lower left
corner of the bounding box of the outline. Square cells away from the boundary, polygons along it.
"""
function cut_grid_mesh(p::Problem, h::Real)
    isempty(p.outline) && fail("the cut grid needs the outline of the geometry")
    outline = oriented_loop(p.outline, p.curves)
    B = reduce(hcat, [curve_point(c, t) for c in outline for t in range(0, 1, length=201)])
    origin = vec(minimum(B, dims=2)); n1, n2 = ceil.(Int, (vec(maximum(B, dims=2)) - origin) ./ h .- 1e-6)
    n1 * n2 > 2_000_000 && fail("the cells of the grid are too small: more than two million")
    loops = Vector{Pt}[]
    V = loop_polygon(loop_pieces(outline, true), origin, h)
    V === nothing && fail("the cells of the grid are larger than the domain")
    push!(loops, V); lost = String[]
    for hole in p.holes
        W = loop_polygon(hole_pieces(p, hole), origin, h)
        W === nothing ? push!(lost, hole.name) : push!(loops, W)
    end
    isempty(lost) || @warn "holes too small for the cells of the grid, ignored: " * join(lost, ", ")

    # parts of the cells: the boundary is divided into chains, each inside one cell, with the domain on the left
    chains = Dict{Tuple{Int,Int},Vector{Vector{Pt}}}()
    for V in loops
        n = length(V)
        cell = map(1:n) do k
            a, b = V[k], V[mod1(k + 1, n)]; d = (b - a) / norm(b - a)
            q = ((a + b) / 2 + 1e-6h * [-d[2], d[1]] - origin) / h
            (floor(Int, q[1]), floor(Int, q[2]))
        end
        k0 = findfirst(k -> cell[k] != cell[mod1(k - 1, n)], 1:n)
        k0 === nothing && fail("the cells of the grid are larger than the domain")
        chain = Pt[]
        for j in 0:n-1
            k = mod1(k0 + j, n)
            push!(chain, V[k])
            if j == n - 1 || cell[mod1(k + 1, n)] != cell[k]
                push!(chain, V[mod1(k + 1, n)])
                push!(get!(chains, cell[k], Vector{Pt}[]), chain); chain = Pt[]
            end
        end
    end
    corner(i, j) = [origin[1] + i * h, origin[2] + j * h]
    polys = Vector{Pt}[]
    for i in 0:n1-1, j in 0:n2-1
        C = [corner(i, j), corner(i + 1, j), corner(i + 1, j + 1), corner(i, j + 1)]
        if !haskey(chains, (i, j))
            x = corner(i + 0.5, j + 0.5)
            inside_polygon(x, loops[1]) && !any(V -> inside_polygon(x, V), loops[2:end]) && push!(polys, C)
            continue
        end
        ch = chains[(i, j)]
        function perimeter(x)                             # position along the sides of the cell, from 0 to 4
            q = (x - C[1]) / h; e = 1e-6
            abs(q[2]) < e && return q[1]
            abs(q[1] - 1) < e && return 1 + q[2]
            abs(q[2] - 1) < e && return 3 - q[1]
            abs(q[1]) < e && return 4 - q[2]
            fail("the grid cannot be cut: change the cell size slightly")
        end
        s0 = [perimeter(c[1]) for c in ch]; s1 = [perimeter(c[end]) for c in ch]; used = falses(length(ch))
        for k in eachindex(ch)
            used[k] && continue
            Q = Pt[]; c = k
            while !used[c]
                used[c] = true; append!(Q, ch[c])
                ahead = [mod(s0[m] - s1[c] + 1e-6, 4) - 1e-6 for m in eachindex(ch)]
                m = argmin(ahead)
                for s in floor(Int, s1[c] + 1e-6)+1:ceil(Int, s1[c] + ahead[m] - 1e-6)-1
                    push!(Q, C[mod(s, 4)+1])
                end
                c = m
            end
            push!(polys, Q)
        end
    end

    id = Dict{Tuple{Int,Int},Int}(); X = Pt[]
    node(x) = get!(id, (round(Int, (x[1] - origin[1]) / (1e-6h)), round(Int, (x[2] - origin[2]) / (1e-6h)))) do
        push!(X, x); length(X)
    end
    distinct(e) = [e[k] for k in eachindex(e) if e[k] != e[mod1(k - 1, length(e))]]
    coords(e) = reduce(hcat, X[e])
    elems = [distinct(node.(Q)) for Q in polys]
    filter!(e -> length(e) >= 3 && polygon_area(coords(e)) > 1e-8 * h^2, elems)
    all(e -> is_simple(coords(e)), elems) || fail("the grid cannot be cut: change the cell size slightly")

    merge_small_elements!(elems, coords, X, h)
    onoutline = falses(length(X)); iscorner = falses(length(X)); isgrid = falses(length(X))
    for k in eachindex(X)
        q = (X[k] - origin) / h; isgrid[k] = all(abs.(q - round.(q)) .< 1e-6)
        iscorner[k] = any(c -> norm(c.a - X[k]) < 1e-6h, outline)
        onoutline[k] = any(c -> locate(c, X[k])[1] < 1e-6h, outline)
    end
    rank = [iscorner[k] ? 3 : onoutline[k] ? 2 : isgrid[k] ? 1 : 0 for k in eachindex(X)]
    elems = collapse_short_edges(elems, X, rank, h)
    used = sort(unique(vcat(elems...))); new = zeros(Int, length(X)); new[used] = 1:length(used)
    return check_mesh(Mesh(coords(used), [new[e] for e in elems]))
end

function merge_small_elements!(elems, coords, X, h)
    area = [polygon_area(coords(e)) for e in elems]; alive = trues(length(elems))
    owner = Dict{Tuple{Int,Int},Int}()
    edges(e) = [(e[k], e[mod1(k + 1, length(e))]) for k in eachindex(e)]
    for (k, e) in enumerate(elems), ed in edges(e); owner[ed] = k; end
    changed = true
    while changed
        changed = false
        for i in sortperm(area)
            alive[i] && area[i] < CUT_AREA * h^2 || continue
            shared = Dict{Int,Float64}()
            for (a, b) in edges(elems[i])
                j = get(owner, (b, a), 0)
                j > 0 && (shared[j] = get(shared, j, 0.0) + norm(X[a] - X[b]))
            end
            for (_, j) in sort([(-l, j) for (j, l) in shared])
                next = Dict{Int,Int}(); ok = true
                for k in (i, j), (a, b) in edges(elems[k])
                    get(owner, (b, a), 0) in (i, j) && continue
                    haskey(next, a) && (ok = false); next[a] = b
                end
                (ok && length(next) <= CUT_SIDES) || continue
                ring = [first(keys(next))]
                while next[ring[end]] != ring[1]; push!(ring, next[ring[end]]); end
                length(ring) == length(next) || continue          # the union has a hole
                k = argmin(ring); ring = [ring[k:end]; ring[1:k-1]]
                elems[j] = ring; alive[i] = false; area[j] += area[i]; changed = true
                for ed in edges(ring); owner[ed] = j; end
                break
            end
        end
    end
    keepat!(elems, findall(alive))
    return elems
end

"""
Collapse the short edges. The end with the higher rank is kept (of two with the same rank, the one further to the left), and
two nodes of the outline are never joined.
"""
function collapse_short_edges(elems, X, rank, h)
    rep = collect(eachindex(X))
    root(i) = (while rep[i] != i; i = rep[i]; end; i)
    len(ed) = norm(X[ed[1]] - X[ed[2]]); short = CUT_EDGE * h * (1 + 1e-9)
    edges = sort(unique([minmax(e[k], e[mod1(k + 1, length(e))]) for e in elems for k in eachindex(e)]),
        by=ed -> (len(ed), ed))
    around = [Int[] for _ in X]; group = [[i] for i in eachindex(X)]
    for (k, e) in enumerate(elems), a in e; push!(around[a], k); end
    merged(e) = [e[k] for k in eachindex(e) if e[k] != e[mod1(k - 1, length(e))]]
    for (i, j) in edges
        len((i, j)) < short || break
        a, b = root(i), root(j)
        (a == b || len((a, b)) >= short) && continue
        rank[a] >= 2 && rank[a] == rank[b] && continue
        keep, drop = (-rank[a], X[a]) < (-rank[b], X[b]) ? (a, b) : (b, a)
        touched = unique(k for n in [group[a]; group[b]] for k in around[n])
        ok = all(touched) do k
            e = merged([(r = root(n); r == drop ? keep : r) for n in elems[k]])
            length(e) < 3 || (V = reduce(hcat, X[e]); allunique(e) && is_simple(V) && polygon_area(V) > 1e-6 *
                h^2)
        end
        ok && (rep[drop] = keep; append!(group[keep], group[drop]))
    end
    out = [merged(root.(e)) for e in elems]
    return filter(e -> length(e) >= 3, out)
end
