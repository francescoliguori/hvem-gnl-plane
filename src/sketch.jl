# Changes to the description of a problem made by the page Draw. They act on the dictionary of the JSON file.

new_problem() = JSON.parse("""{"name": "New problem", "geometry": {"points": {}, "curves": {}, "outline": [], "holes": []},
    "material": {"E": 1000, "nu": 0.3, "thickness": 1}, "constraints": [], "loads": [], "mesh": [], "analysis": {"type": "nonlinear"}, "outputs": []}""")

points_of(d) = d["geometry"]["points"]
curves_of(d) = d["geometry"]["curves"]
holes_of(d) = d["geometry"]["holes"]
point_at(d, name) = Float64.(points_of(d)[name])

"An item of the drawing: (:point, name), (:curve, name) or (:hole, name)"
const Item = Tuple{Symbol,String}
place_key(item::Item) = item[1] == :point ? "at" : "on"

"""
    normalise!(d) -> d

Give the description the form used by the drawing: every section present, meshes in a list, ends of the curves and places of the
constraints, loads and outputs given by names.
"""
function normalise!(d)
    g = d["geometry"]
    haskey(g, "curves") || (g["curves"] = JSON.parse("{}"))
    for k in ("outline", "holes"); haskey(g, k) || (g[k] = Any[]); end
    for k in ("constraints", "loads", "outputs", "mesh"); haskey(d, k) || (d[k] = Any[]); end
    d["mesh"] isa AbstractDict && (d["mesh"] = Any[d["mesh"]])
    named(x) = x isa AbstractString ? x : point_named!(d, Float64.(x))
    for c in values(g["curves"]), k in ("from", "to"); c[k] = named(c[k]); end
    for (k, h) in enumerate(g["holes"]); haskey(h, "name") || (h["name"] = "hole $k"); end
    for s in ("constraints", "loads", "outputs"), x in d[s]; haskey(x, "at") && (x["at"] = named(x["at"])); end
    return d
end

function free_name(taken, prefix)
    k = 1
    while "$prefix $k" in taken; k += 1; end
    return "$prefix $k"
end
taken_names(d) = [collect(keys(curves_of(d))); [h["name"] for h in holes_of(d)]]

function free_point_name(d)
    for c in 'A':'Z'; haskey(points_of(d), string(c)) || return string(c); end
    k = 1; while haskey(points_of(d), "P$k"); k += 1; end
    return "P$k"
end

size_of(d) = isempty(points_of(d)) ? 1.0 : (X = reduce(hcat, [Float64.(v) for v in values(points_of(d))]);
    max(maximum(maximum(X, dims=2) - minimum(X, dims=2)), maximum(abs, X) * 1e-6, 1e-12))

function point_named!(d, x)
    tol = 1e-9 * size_of(d)
    for (n, v) in points_of(d); norm(Float64.(v) - x) <= tol && return String(n); end
    n = free_point_name(d); points_of(d)[n] = [x[1], x[2]]
    return n
end

curve_of(d, name) = read_curve(name, curves_of(d)[name],
    Dict{String,Pt}(k => Float64.(v) for (k, v) in points_of(d)))

"""
    add_point!(d, x) -> name

Add a point. If it is on a curve, the curve is divided there.
"""
function add_point!(d, x)
    old = length(points_of(d)); n = point_named!(d, Float64.(x))
    length(points_of(d)) == old && return n
    for c in collect(keys(curves_of(d)))
        q = curve_of(d, c); s, t = locate(q, Float64.(x))
        s <= 1e-7 * size_of(d) && 1e-7 < t < 1 - 1e-7 && split_curve!(d, String(c), n, t)
    end
    return n
end

"""
Divide a curve at the point `n`, at the fraction `t` of its length. The constraint holds on both parts, a force is shared in
proportion to the lengths.
"""
function split_curve!(d, name, n, t)
    any(l -> get(l, "on", "") == name && haskey(l, "couple"), d["loads"]) &&
        fail("\"$name\" carries a couple: remove it before dividing the side")
    c = curves_of(d)[name]; new = free_name(taken_names(d), "side"); e = deepcopy(c)
    c["to"] = n; e["from"] = n; curves_of(d)[new] = e
    for s in filter(s -> get(s, "on", "") == name, d["constraints"])
        q = deepcopy(s)
        q["on"] = new
        push!(d["constraints"], q)
    end
    for l in filter(l -> get(l, "on", "") == name, d["loads"])
        q = deepcopy(l); q["on"] = new; push!(d["loads"], q)
        for k in ("force", "imperfection")
            haskey(l, k) && (f = Float64.(l[k]); q[k] = (1 - t) .* f; l[k] = t .* f)
        end
    end
    return new
end

function curve_between(d, a, b)
    for (n, c) in curves_of(d); minmax(c["from"], c["to"]) == minmax(a, b) && return String(n); end
    return nothing
end

function add_segment!(d, a::AbstractString, b::AbstractString)
    a == b && fail("a segment needs two different points")
    old = curve_between(d, a, b); old === nothing || curves_of(d)[old]["type"] != "segment" || return old
    n = free_name(taken_names(d), "side")
    curves_of(d)[n] = JSON.parse("""{"type": "segment"}""")
    curves_of(d)[n]["from"] = a
    curves_of(d)[n]["to"] = b
    return n
end

"Circular arc from a to b through the point `x`"
function add_arc!(d, a::AbstractString, b::AbstractString, x)
    a == b && fail("an arc needs two different ends")
    A, B, X = point_at(d, a), point_at(d, b), Float64.(x)
    D = 2 * ((B[1] - A[1]) * (X[2] - A[2]) - (B[2] - A[2]) * (X[1] - A[1]))
    abs(D) > 1e-6 * norm(B - A)^2 || fail("the three points of the arc are on a line")
    u, v = sum(abs2, B - A), sum(abs2, X - A)
    c = A + [(X[2] - A[2]) * u - (B[2] - A[2]) * v, (B[1] - A[1]) * v - (X[1] - A[1]) * u] / D
    n = free_name(taken_names(d), "side"); q = JSON.parse("""{"type": "arc"}""")
    q["from"] = a; q["to"] = b; q["centre"] = c; D > 0 && (q["clockwise"] = true)
    curves_of(d)[n] = q
    return n
end

"Centre of the arc with opening `Δ` (positive counter-clockwise) from A to B"
arc_centre(A, B, Δ) = (A + B) / 2 + [-(B - A)[2], (B - A)[1]] / (2tan(Δ / 2))

"Change the radius of an arc: its ends and its side do not change"
function set_radius!(d, name, r)
    c = curve_of(d, name); L = norm(c.b - c.a)
    r >= L / 2 * (1 - 1e-12) || fail("the radius must be at least half the distance between the ends of the arc, $(L / 2)")
    Δ = opening(c); φ = 2asin(min(L / 2r, 1.0)); abs(Δ) > π && (φ = 2π - φ)
    curves_of(d)[name]["centre"] = arc_centre(c.a, c.b, sign(Δ) * φ)
end

function add_circle!(d, x, r)
    r > 0 || fail("the radius of a hole must be positive")
    n = free_name(taken_names(d), "hole")
    h = JSON.parse("""{"type": "circle"}""")
    h["name"] = n
    h["centre"] = Float64.(x)
    h["radius"] = r
    push!(holes_of(d), h)
    return n
end
hole_of(d, name) = holes_of(d)[findfirst(h -> h["name"] == name, holes_of(d))]
hole_centre(d, h::AbstractDict) = h["centre"] isa AbstractString ? point_at(d, h["centre"]) :
    Float64.(h["centre"])

"Move a point: the arcs that end there keep their opening, and the dimensions their values"
function move_point!(d, name, x)
    x = Float64.(x)
    for (n, v) in points_of(d)
        n != name && norm(Float64.(v) - x) <= 1e-9 * size_of(d) && fail("there is already a point there")
    end
    arcs = [(n, curve_of(d, n)) for (n, c) in curves_of(d) if c["type"] == "arc" && name in (c["from"], c["to"],
        c["centre"])]
    points_of(d)[name] = [x[1], x[2]]
    for (n, c) in arcs
        q = curves_of(d)[n]; A, B = point_at(d, q["from"]), point_at(d, q["to"])
        if q["centre"] == name                             # the centre stays on the axis of the chord
            m = (A + B) / 2; e = [-(B - A)[2], (B - A)[1]] / norm(B - A); q["centre"] = m + dot(x - m, e) * e
        else
            q["centre"] = arc_centre(A, B, opening(c))
        end
    end
    isempty(dimensions_of(d)) || respect_dimensions!(d; keep=[name])
end

uses(x, item::Item) = get(x, place_key(item), nothing) == item[2]

"Delete a point with its curves, a curve, a hole or a dimension (by its number), with what is applied there"
function delete_item!(d, item::Item)
    kind, name = item
    kind == :dimension && (deleteat!(dimensions_of(d), parse(Int, name)); return)
    if kind == :point
        for n in [String(n) for (n, c) in curves_of(d) if name in (c["from"], c["to"])]
            delete_item!(d, (:curve, n))
        end
        for c in values(curves_of(d)); get(c, "centre", "") == name && (c["centre"] = point_at(d, name)); end
        for h in holes_of(d); get(h, "centre", "") == name && (h["centre"] = point_at(d, name)); end
        delete!(points_of(d), name)
    elseif kind == :curve
        delete!(curves_of(d), name)
    else
        filter!(h -> h["name"] != name, holes_of(d))
    end
    for s in ("constraints", "loads", "outputs"); filter!(x -> !uses(x, item), d[s]); end
    clean_dimensions!(d)
end

function rename_item!(d, item::Item, new)
    kind, old = item; new = strip(new); new == old && return item
    isempty(new) && fail("the name is empty")
    new in (kind == :point ? keys(points_of(d)) : taken_names(d)) && fail("the name \"$new\" is already used")
    if kind == :hole
        hole_of(d, old)["name"] = String(new)
    else
        t = kind == :point ? points_of(d) : curves_of(d); v = t[old]; delete!(t, old); t[String(new)] = v
    end
    kind == :point && for c in values(curves_of(d)), k in ("from", "to", "centre"); get(c, k, "") == old &&
        (c[k] = String(new)); end
    kind == :point && for h in holes_of(d); get(h, "centre", "") == old && (h["centre"] = String(new)); end
    kind == :curve && (d["geometry"]["outline"] = [n == old ? String(new) :
        n for n in d["geometry"]["outline"]])
    kind == :curve && for h in holes_of(d); haskey(h, "curves") &&
        (h["curves"] = [n == old ? String(new) : n for n in h["curves"]]); end
    for s in ("constraints", "loads", "outputs"), x in d[s]
        uses(x, item) && (x[place_key(item)] = String(new))
    end
    for q in dimensions_of(d), k in (kind == :point ? ("from", "to") : kind == :hole ?
        ("from", "to", "radius") : ("radius",))
        get(q, k, "") == old && (q[k] = String(new))
    end
    return (kind, String(new))
end

"""
    update_outline!(d) -> message

Find the closed loops of the curves: the largest is the outline, the others are holes. The message says what is missing, and is
empty if the outline is closed and all the curves are used.
"""
function update_outline!(d)
    C = curves_of(d); at = Dict{String,Vector{String}}(); g = d["geometry"]
    for (n, c) in C, k in ("from", "to"); push!(get!(at, c[k], String[]), String(n)); end
    many = sort([p for (p, v) in at if length(v) > 2])
    left = Set(String.(keys(C)))
    loops = Vector{String}[]
    open_ends = String[]
    append!(open_ends, sort([p for (p, v) in at if length(v) == 1]))
    for n in String.(keys(C))
        n in left || continue
        loop = [n]; delete!(left, n); p0 = C[n]["from"]; p = C[n]["to"]; closed = false
        while true
            p == p0 && (closed = true; break)
            next = [m for m in at[p] if m in left]
            (length(at[p]) == 2 && length(next) == 1) || break
            m = next[1]; push!(loop, m); delete!(left, m); p = C[m]["from"] == p ? C[m]["to"] : C[m]["from"]
        end
        closed && all(q -> length(at[q]) == 2, (C[n]["from"], C[n]["to"])) && length(loop) > 1 &&
            push!(loops, loop)
    end
    curves = Dict{String,Curve}(String(n) => curve_of(d, String(n)) for n in keys(C))
    area(l) = abs(polygon_area(reduce(hcat, [curve_point(c, t) for c in oriented_loop(l,
        curves) for t in range(0, 1, length=17)[1:end-1]])))
    sort!(loops, by=area, rev=true)
    same(old, new) = Set(old) == Set(new) ? String.(old) : new
    g["outline"] = isempty(loops) ? Any[] : same(g["outline"], loops[1])
    old = [h for h in g["holes"] if h["type"] == "outline"]; filter!(h -> h["type"] != "outline", g["holes"])
    for l in loops[min(2, end + 1):end]
        k = findfirst(h -> Set(h["curves"]) == Set(l), old)
        push!(g["holes"], k === nothing ? (h = JSON.parse("""{"type": "outline"}""");
            h["name"] = free_name(taken_names(d), "hole"); h["curves"] = l; h) : old[k])
    end
    return isempty(C) ? "Draw the outline of the body" : !isempty(many) ?
        "More than two sides meet at $(many[1])" :
           !isempty(open_ends) ? "The outline is open at $(join(open_ends[1:min(end, 2)], " and "))" :
               isempty(loops) ? "The outline is not closed" : ""
end

"""
    geometry_changed!(d) -> message

To be called after a change of the geometry: the outline is found again, and the meshes given node by node and the reference
curves, which belong to the previous geometry, are removed.
"""
function geometry_changed!(d)
    message = update_outline!(d); four = length(d["geometry"]["outline"]) == 4 && isempty(holes_of(d))
    filter!(m -> m["type"] != "explicit" && (four || m["type"] != "structured"), d["mesh"])
    haskey(d, "default_mesh") && !any(m -> get(m, "name", "") == d["default_mesh"], d["mesh"]) &&
        delete!(d, "default_mesh")
    delete!(d, "reference"); clean_dimensions!(d)
    return message
end

function fixed(d, item::Item)
    f = [String.(s["fix"]) for s in d["constraints"] if uses(s, item)]
    return any(v -> "x" in v, f), any(v -> "y" in v, f)
end

function place_at(item::Item)
    q = JSON.parse("{}"); q[place_key(item)] = item[2]
    return q
end

function set_fixed!(d, item::Item, x::Bool, y::Bool)
    filter!(s -> !uses(s, item), d["constraints"]); delete!(d, "reference")
    (x || y) && (q = place_at(item); q["fix"] = [k for (k, v) in (("x", x), ("y", y)) if v];
        push!(d["constraints"], q))
end

"Load of the item: (:none, 0, 0), (:force, Fx, Fy) or (:couple, M, 0)"
function load_on(d, item::Item)
    for l in d["loads"]
        uses(l, item) && return haskey(l, "force") ? (:force, Float64(l["force"][1]), Float64(l["force"][2])) :
            (:couple, Float64(l["couple"]), 0.0)
    end
    return (:none, 0.0, 0.0)
end

function imperfection_on(d, item::Item)
    k = findfirst(l -> uses(l, item), d["loads"])
    k === nothing ? [0.0, 0.0] : Float64.(get(d["loads"][k], "imperfection", [0, 0]))
end
function set_imperfection!(d, item::Item, f)
    l = d["loads"][findfirst(l -> uses(l, item), d["loads"])]; delete!(d, "reference")
    all(iszero, f) ? delete!(l, "imperfection") : (l["imperfection"] = Float64.(f))
end

function set_load!(d, item::Item, kind::Symbol, a=0.0, b=0.0)
    kind == :couple && (item[1] != :curve || curves_of(d)[item[2]]["type"] != "segment") &&
        fail("a couple can be applied only on a segment")
    old = kind == :force ? imperfection_on(d, item) : [0.0, 0.0]
    filter!(l -> !uses(l, item), d["loads"]); delete!(d, "reference")
    kind == :none && return
    q = place_at(item)
    kind == :force ? (q["force"] = [a, b]; all(iszero, old) || (q["imperfection"] = old)) : (q["couple"] = a)
    push!(d["loads"], q)
end

is_output(d, item::Item, quantity) = any(o -> uses(o, item) && o["quantity"] == quantity, d["outputs"])

function set_output!(d, item::Item, quantity, on::Bool)
    on == is_output(d, item, quantity) && return
    if on
        q = JSON.parse("{}")
        q["name"] = replace(quantity, "displacement x" => "u", "displacement y" => "v") * " of " * item[2]
        any(o -> o["name"] == q["name"], d["outputs"]) && (q["name"] *= " (" * string(item[1]) * ")")
        q[place_key(item)] = item[2]; q["quantity"] = quantity; push!(d["outputs"], q)
    else
        s = get(get(d, "analysis", Dict()), "stop", nothing)
        for o in d["outputs"]
            uses(o, item) && o["quantity"] == quantity && s !== nothing && s["output"] == o["name"] &&
                delete!(d["analysis"], "stop")
        end
        filter!(o -> !(uses(o, item) && o["quantity"] == quantity), d["outputs"])
    end
end

"If no output is defined, follow the displacement of the first load in its main direction (the rotation for a couple)"
function default_output!(d)
    isempty(d["outputs"]) && !isempty(d["loads"]) || return
    l = d["loads"][1]; haskey(l, "at") || haskey(l, "on") || return
    kind = haskey(l, "at") ? :point : any(h -> h["name"] == l["on"], holes_of(d)) ? :hole : :curve
    f = all(iszero, get(l, "imperfection", [0, 0])) ? get(l, "force", [0, 0]) : l["imperfection"]
    q = haskey(l, "couple") ? "rotation" : abs(f[1]) > abs(f[2]) ? "displacement x" : "displacement y"
    set_output!(d, (kind, String(get(l, "at", get(l, "on", "")))), q, true)
end

function item_points(d, item::Item; n=48)
    item[1] == :point && return [point_at(d, item[2])]
    item[1] == :curve && (c = curve_of(d, item[2]); return c.kind == :segment ? [c.a, c.b] :
        [curve_point(c, t) for t in range(0, 1, length=n)])
    h = hole_of(d, item[2])
    h["type"] == "outline" && return reduce(vcat,
        [[curve_point(c, t) for t in range(0, 1, length=c.kind == :segment ? 2 :
        n)] for c in oriented_loop(h["curves"], Dict(String(k) => curve_of(d,
        String(k)) for k in h["curves"]))])
    a, b = h["type"] == "circle" ? (h["radius"], h["radius"]) : h["semi_axes"]
    c, s = cosd(get(h, "angle", 0)), sind(get(h, "angle", 0))
    x = hole_centre(d, h)
    return [x + a * cos(t) * [c, s] + b * sin(t) * [-s, c] for t in range(0, 2π, length=2n)]
end
