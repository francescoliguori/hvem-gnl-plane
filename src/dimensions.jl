# Dimensions of the drawing: distances between two points and radii, with a value that the geometry must respect.
#
# In the file they are in `geometry`, under `dimensions`:
#   {"from": point, "to": point, "direction": "aligned" | "horizontal" | "vertical", "value": v, "offset": [dx, dy]}
#   {"radius": name of a hole or of an arc, "value": v, "offset": [dx, dy]}
# the two points, or from the centre. They are used only by the drawing.

dimensions_of(d) = haskey(d["geometry"], "dimensions") ? d["geometry"]["dimensions"] :
    (d["geometry"]["dimensions"] = Any[])

is_hole(d, name) = any(h -> h["name"] == name, holes_of(d))
anchor_at(d, name) = haskey(points_of(d), name) ? point_at(d, name) : hole_centre(d, hole_of(d, name))

function measure(d, q)
    haskey(q, "radius") && return is_hole(d, q["radius"]) ? Float64(hole_of(d, q["radius"])["radius"]) :
        radius(curve_of(d, q["radius"]))
    e = anchor_at(d, q["to"]) - anchor_at(d, q["from"])
    return q["direction"] == "horizontal" ? abs(e[1]) : q["direction"] == "vertical" ? abs(e[2]) : norm(e)
end

"Point from which the offset of a dimension is measured"
function dimension_origin(d, q)
    haskey(q, "radius") && return is_hole(d, q["radius"]) ? hole_centre(d, hole_of(d, q["radius"])) :
        curve_of(d, q["radius"]).centre
    return (anchor_at(d, q["from"]) + anchor_at(d, q["to"])) / 2
end

"""
    add_dimension!(d, from, to, direction, x) -> number
    add_radius!(d, name, x) -> number

Add a dimension with its present measure, with the number near the point `x`.
"""
function add_dimension!(d, from, to, direction, x)
    from == to && fail("a dimension needs two different points")
    q = JSON.parse("{}")
    q["from"] = from
    q["to"] = to
    q["direction"] = String(direction)
    q["value"] = measure(d, q)
    q["value"] > 1e-9 * size_of(d) || fail("the distance in this direction is zero")
    q["offset"] = Float64.(x) - dimension_origin(d, q); push!(dimensions_of(d), q)
    return length(dimensions_of(d))
end
function add_radius!(d, name, x)
    q = JSON.parse("{}")
    q["radius"] = name
    q["value"] = measure(d, q)
    q["offset"] = Float64.(x) - dimension_origin(d, q)
    push!(dimensions_of(d), q)
    return length(dimensions_of(d))
end

"""
    set_dimension!(d, k, value)

Give a new value to dimension number `k`, and move the points accordingly: the first point of the dimension stays where it is,
the horizontal and vertical sides remain so, and the other dimensions keep their values. If this is not possible, first the
point and then the directions of the sides are released; an error says if the other dimensions do not allow the value.
"""
function set_dimension!(d, k::Int, value)
    value > 0 || fail("a dimension must be positive")
    q = dimensions_of(d)[k]; q["value"] = Float64(value)
    haskey(q, "radius") && is_hole(d, q["radius"]) && (hole_of(d, q["radius"])["radius"] = Float64(value))
    respect_dimensions!(d; keep=haskey(q, "from") ? String[q["from"]] : String[], straight=true)
end

"""
    respect_dimensions!(d; keep=[], straight=false)

Move the points as little as possible so that all the dimensions have their values. The points `keep` do not move, and with
`straight` the horizontal and vertical sides remain so, as long as there is a solution. The arcs keep their opening, or their
radius if it has a dimension.
"""
function respect_dimensions!(d; keep=String[], straight::Bool=false)
    Q = [q for q in dimensions_of(d) if haskey(q, "from")]
    R = [q for q in dimensions_of(d) if haskey(q, "radius")]
    arcs = [(String(n), opening(curve_of(d, String(n)))) for (n, c) in curves_of(d) if c["type"] == "arc"]
    if !isempty(Q)
        names = [String.(keys(points_of(d))); [String(h["name"]) for h in holes_of(d) if haskey(h, "centre") &&
            !(h["centre"] isa AbstractString)]]
        index = Dict(n => k for (k, n) in enumerate(names))
        at(n) = haskey(index, n) ? index[n] : index[String(hole_of(d, n)["centre"])]
        X0 = reduce(vcat, [anchor_at(d, n) for n in names])
        L = max(size_of(d), maximum(q["value"] for q in Q))
        tol = 1e-9 * L
        # (direction, point, point) of the horizontal and vertical sides
        side(k) = (X0[2k-1], X0[2k]); level = Tuple{Int,Int,Int}[]
        for c in values(curves_of(d))
            c["type"] == "segment" || continue
            i, j = index[c["from"]], index[c["to"]]
            abs(X0[2i] - X0[2j]) <= tol ? push!(level, (2, i, j)) : abs(X0[2i-1] - X0[2j-1]) <= tol &&
                push!(level, (1, i, j))
        end
        fixed_ = [at(n) for n in keep if haskey(index, n) || is_hole(d, n)]
        function solve_for(fix, lev)
            X = copy(X0); n = length(X); m = length(Q) + length(lev) + 2length(fix)
            for _ in 1:60
                c = zeros(m); J = zeros(m, n); r = 0
                for q in Q
                    i, j = at(q["from"]), at(q["to"])
                    e = X[2j-1:2j] - X[2i-1:2i]
                    e0 = X0[2j-1:2j] - X0[2i-1:2i]
                    r += 1
                    g = q["direction"] == "aligned" ? (norm(e) > 0 ? e / norm(e) : [1.0, 0.0]) :
                        q["direction"] == "horizontal" ? [e0[1] < 0 ? -1.0 : 1.0, 0.0] :
                        [0.0, e0[2] < 0 ? -1.0 : 1.0]
                    c[r] = dot(g, e) - q["value"]; J[r, 2j-1:2j] += g; J[r, 2i-1:2i] -= g
                end
                for (k, i, j) in lev
                    r += 1
                    c[r] = X[2j-2+k] - X[2i-2+k]
                    J[r, 2j-2+k] += 1
                    J[r, 2i-2+k] -= 1
                end
                for i in fix, k in 1:2; r += 1; c[r] = X[2i-2+k] - X0[2i-2+k]; J[r, 2i-2+k] = 1; end
                maximum(abs, c) <= 1e-12 * L && return X
                X -= pinv(J; rtol=1e-10) * c
                all(isfinite, X) || return nothing
            end
            return nothing
        end
        X = nothing
        for (fix, lev) in unique(((fixed_, straight ? level : empty(level)), (Int[], straight ? level :
            empty(level)), (fixed_, empty(level)), (Int[], empty(level))))
            X = solve_for(fix, lev); X === nothing || break
        end
        X === nothing && fail("this is not compatible with the other dimensions: delete one of them first")
        for (k, n) in enumerate(names)
            x = [abs(t - t0) <= 1e-13 * L ? t0 : round(t; sigdigits=14) for (t, t0) in zip(X[2k-1:2k],
                X0[2k-1:2k])]
            haskey(points_of(d), n) ? (points_of(d)[n] = x) : (hole_of(d, n)["centre"] = x)
        end
    end
    for (n, Δ) in arcs
        c = curves_of(d)[n]
        A, B = point_at(d, c["from"]), point_at(d, c["to"])
        q = findfirst(q -> q["radius"] == n, R)
        old = c["centre"] isa AbstractString ? point_at(d, c["centre"]) : Float64.(c["centre"])
        new = arc_centre(A, B, Δ); norm(new - old) <= 1e-9 * size_of(d) || (c["centre"] = new)
        q === nothing || abs(radius(curve_of(d, n)) - R[q]["value"]) <= 1e-12 * R[q]["value"] ||
            set_radius!(d, n, R[q]["value"])
    end
    return d
end

"After a direct change of a radius, its dimension has the new value"
function follow_radius!(d, name)
    for q in dimensions_of(d); get(q, "radius", "") == name && (q["value"] = measure(d, q)); end
end

function clean_dimensions!(d)
    there(n) = haskey(points_of(d), n) || is_hole(d, n)
    filter!(q -> haskey(q, "radius") ? is_hole(d, q["radius"]) && hole_of(d, q["radius"])["type"] == "circle" ||
        haskey(curves_of(d), q["radius"]) && curves_of(d)[q["radius"]]["type"] == "arc" :
                 there(q["from"]) && there(q["to"]), dimensions_of(d))
end

"""
    dimension_direction(a, b, x; near) -> "aligned", "horizontal" or "vertical"

Direction of the dimension between the points a and b when the pointer is at x, all in the same units: aligned if x is within
`near` of the line between the points; otherwise the horizontal distance if x is above or below them, and the vertical one if it is
on their left or on their right.
"""
function dimension_direction(a, b, x; near)
    e = b - a; L = norm(e); L == 0 && return "aligned"
    abs(e[2]) <= 1e-6L && return "horizontal"
    abs(e[1]) <= 1e-6L && return "vertical"
    t = clamp(dot(x - a, e) / L^2, 0, 1); norm(x - a - t * e) < near && return "aligned"
    # positive outside the range of the two points, negative inside
    out(k) = max(min(a[k], b[k]) - x[k], x[k] - max(a[k], b[k]))
    return out(2) >= out(1) ? "horizontal" : "vertical"
end
