# Dimensions in the page Draw: choice of what to measure, direction from the pointer, number to be typed in place.
# `a.measure` is what has been clicked: (kind=:first, name), (kind=:pair, from, to) or (kind=:radius, name).

function measurable_at(a::App, p, px)
    d = a.doc; i = item_at(a, p, px); i === nothing && return nothing
    kind, name = i
    kind == :point && return (kind=:first, name=name)
    if kind == :hole
        norm(px(Point2f(middle_of(d, i)...)) - p) < 12 && P.hole_of(d, name)["type"] != "outline" &&
            return (kind=:first, name=name)
        return P.hole_of(d, name)["type"] == "circle" ? (kind=:radius, name=name) : nothing
    end
    c = P.curves_of(d)[name]; c["type"] == "arc" && return (kind=:radius, name=name)
    A, B = P.point_at(d, c["from"]), P.point_at(d, c["to"]); k = abs(B[1] - A[1]) >= abs(B[2] - A[2]) ? 1 : 2
    return A[k] <= B[k] ? (kind=:pair, from=String(c["from"]), to=String(c["to"])) :
        (kind=:pair, from=String(c["to"]), to=String(c["from"]))
end

function proposed(a::App, p, px)
    d = a.doc; m = a.measure; q = P.JSON.Object{String,Any}(); x = coordinates(a, p)
    if m.kind == :radius
        q["radius"] = m.name
    else
        A, B = (Float64.(px(Point2f(P.anchor_at(d, n)...))) for n in (m.from, m.to))
        q["from"] = m.from
        q["to"] = m.to
        q["direction"] = P.dimension_direction(collect(A), collect(B), Float64.(collect(p)); near=44)
    end
    q["value"] = P.measure(d, q); q["offset"] = x - P.dimension_origin(d, q)
    return q
end

dimension_text(q) = (haskey(q, "radius") ? "R " : "") * short_number(q["value"])

function dimension_strokes(d, q, px)
    S = Point2f[]
    at = px(Point2f((P.dimension_origin(d, q) + Float64.(q["offset"]))...))
    w = text_width(dimension_text(q), 12, :medium) / 2 + 5
    tip(x, e) = (n = Vec2f(-e[2], e[1]); stroke!(S, x - 8e + 3n, x, x - 8e - 3n))
    if haskey(q, "radius")
        c = P.dimension_origin(d, q)
        C = px(Point2f(c...))
        r = norm(px(Point2f((c + [q["value"], 0])...)) - C)
        v = at - C
        e = norm(v) > 1 ? normalize(Vec2f(v...)) : Vec2f(1, 0)
        rim = C + r * e
        gap = min(w / max(abs(e[1]), 1f-3), 9 / max(abs(e[2]), 1f-3)); l = norm(v)
        l > r ? (stroke!(S, rim, C + max(l - gap, r) * e); tip(rim, -e)) :
            (stroke!(S, C, C + max(l - gap, 0) * e); l + gap < r && stroke!(S, C + (l + gap) * e, rim);
            tip(rim, e))
        return S, at
    end
    A, B = (px(Point2f(P.anchor_at(d, q[k])...)) for k in ("from", "to"))
    e = q["direction"] == "horizontal" ? Vec2f(1, 0) : q["direction"] == "vertical" ? Vec2f(0, 1) :
        normalize(Vec2f((B - A)...))
    n = Vec2f(-e[2], e[1])
    a1 = A + dot(at - A, n) * n
    b1 = B + dot(at - B, n) * n
    dot(b1 - a1, e) < 0 && ((A, B, a1, b1) = (B, A, b1, a1))
    L = dot(b1 - a1, e)
    for (P0, Q0) in ((A, a1), (B, b1))
        g = Q0 - P0
        norm(g) > 6 && (u = normalize(Vec2f(g...)); stroke!(S, P0 + 5u, Q0 + 4u))
    end
    t = dot(at - a1, e)
    t = L > 2w + 20 && 0 < t < L ? clamp(t, w + 9, L - w - 9) : t
    gap = min(w / max(abs(e[1]), 1f-3), 9 / max(abs(e[2]), 1f-3))
    lo, hi = min(0f0, t), max(L, t)
    t - gap > lo && stroke!(S, a1 + lo * e, a1 + (t - gap) * e)
    t + gap < hi && stroke!(S, a1 + (t + gap) * e, a1 + hi * e)
    L > 24 ? (tip(a1, -e); tip(b1, e)) : (tip(a1, e); tip(b1, -e))
    return S, a1 + t * e
end

function dimension_at(a::App, p, px)
    for (k, q) in enumerate(P.dimensions_of(a.doc))
        x = dimension_strokes(a.doc, q, px)[2]
        abs(p[1] - x[1]) < text_width(dimension_text(q), 12, :medium) / 2 + 5 && abs(p[2] - x[2]) < 10 &&
            return k
    end
    return nothing
end

function dimension_click!(a::App, p, px)
    m = a.measure; a.rebuild = true
    if m === nothing
        k = dimension_at(a, p, px); k === nothing || (a.editing = k; a.item = (:dimension, string(k)); return)
        a.measure = measurable_at(a, p, px); a.item = nothing
    elseif m.kind == :first
        i = measurable_at(a, p, px)
        i !== nothing && i.kind == :first && i.name != m.name &&
            (a.measure = (kind=:pair, from=m.name, to=i.name))
    else
        q = proposed(a, p, px); k = 0
        ok = edit!(a) do d
            x = P.dimension_origin(d, q) + q["offset"]
            k = haskey(q, "radius") ? P.add_radius!(d, q["radius"], x) : P.add_dimension!(d, q["from"], q["to"],
                q["direction"], x)
        end
        a.measure = nothing; ok && (a.editing = k; a.item = (:dimension, string(k)))
    end
end

function use_dimension!(a::App, k, text)
    v = parse_number(replace(text, r"^\s*R\s*" => ""))
    (v === nothing || v <= 0) && (a.message = "The dimension must be a positive number"; a.view.show_status();
        return false)
    a.editing = 0; a.rebuild = true; q = P.dimensions_of(a.doc)[k]
    short_number(v) == short_number(q["value"]) || edit!(d -> P.set_dimension!(d, k, v), a; geometry=true)
    return true
end

function value_field!(a::App)
    k = a.editing; D = P.dimensions_of(a.doc); k <= length(D) || (a.editing = 0; return)
    ui = a.ui; v = a.view; x = dimension_strokes(a.doc, D[k], px_of(a))[2]; box = v.ax.scene.viewport[]; W = 90
    at = [clamp(x[i], box.origin[i] + (W, 30)[i] / 2 + 4, box.origin[i] + box.widths[i] - (W,
        30)[i] / 2 - 4) for i in 1:2]
    f = field!(t -> use_dimension!(a, k, t) || (a.editing = 0; a.phase = :error; a.rebuild = true; true), ui,
        Observable(Rect2f(round(at[1] - W / 2), round(at[2] - 15), W, 30)),
        Observable(short_number(D[k]["value"])); tip="New value, then Enter; Esc keeps the present one", z=40)
    enter_field!(ui, f, Point2f(0))
end

function dimension_rows!(s::Side, k)
    a = s.a; q = P.dimensions_of(a.doc)[k]; heading!(s, "Selected dimension")
    note!(s, haskey(q, "radius") ? "Radius of $(q["radius"])" :
        "$(uppercasefirst(q["direction"])) distance from $(q["from"]) to $(q["to"])"; colour=:text)
    s.y += 4
    field_row!(x -> use_dimension!(a, k, x), s, "Value", short_number(q["value"]); width=130,
        check="must be a positive number")
    s.y += 2
    note!(s, haskey(q, "radius") ? "The ends of an arc do not move." :
        "With a new value $(q["from"]) stays where it is, and horizontal and vertical sides remain so. The other dimensions keep their values."; most=5)
end

shift_held(a::App) = any(k -> k in events(a.ui.fig).keyboardstate, (Keyboard.left_shift, Keyboard.right_shift))
const SNAP_NAMES = Dict(:end => "end point", :middle => "middle", :centre => "centre", :side => "on the side",
    :ortho => "ortho", :grid => "", :free => "")

"Point where a click goes and kind of snap; `base` is the last point, for ortho, `except` the point that is moved"
function snap_target(a::App, q, px; base=a.tool in (:segment, :arc) && length(a.pending) == 1 ? a.pending[1] :
    nothing, except="")
    d = a.doc
    here = px(Point2f(q...))
    near(x) = norm(px(Point2f(x...)) - here)
    found = Tuple{Float64,Vector{Float64},Symbol}[]
    if a.ends
        for n in keys(P.points_of(d))
            n == except || push!(found, (near(P.point_at(d, n)), P.point_at(d, n), :end))
        end
        for h in P.holes_of(d)
            h["type"] == "outline" || (x = P.hole_centre(d, h); push!(found, (near(x), x, :centre)))
        end
    end
    if a.middles
        for (n, c) in P.curves_of(d)
            except in (c["from"], c["to"]) || (x = P.curve_point(P.curve_of(d, String(n)), 0.5);
                push!(found, (near(x), x, :middle)))
        end
    end
    if !isempty(found)
        k = argmin(first.(found)); found[k][1] < 10 && return found[k][2], found[k][3]
    end
    g = on_grid(a, q)
    # Shift changes the mode while it is held
    if base !== nothing && a.ortho != shift_held(a)
        e = px(Point2f(q...)) - px(Point2f(base...))
        k = abs(e[1]) >= abs(e[2]) ? 1 : 2
        x = copy(base)
        x[k] = g[k]
        if a.ends
            t = [P.point_at(d, n)[k] for n in keys(P.points_of(d)) if n != except]
            s = norm(px(Point2f(1, 0)) - px(Point2f(0, 0)))
            isempty(t) || (j = argmin(abs.(t .- q[k])); abs(t[j] - q[k]) * s < 8 && (x[k] = t[j]))
        end
        return x, :ortho
    end
    if a.tool == :point
        for n in keys(P.curves_of(d))
            c = P.curve_of(d, String(n))
            x = P.curve_point(c, P.locate(c, g)[2])
            near(x) < 8 && return x, :side
        end
    end
    return g, a.snap ? :grid : :free
end

function snap_glyph(x, kind)
    S = Point2f[]; r = 6.5f0
    kind == :end ? stroke!(S, [x + r * Vec2f(u, v) for (u, v) in ((-1, -1), (1, -1), (1, 1), (-1, 1),
        (-1, -1))]...) : kind == :middle ? stroke!(S,
        [x + r * Vec2f(u, v) for (u, v) in ((-1.1, -0.9), (1.1, -0.9), (0, 1.1), (-1.1, -0.9))]...) :
        kind == :centre && stroke!(S, [x + r * Vec2f(cos(t), sin(t)) for t in range(0, 2π, length=25)]...)
    return isempty(S) ? [GAPPT] : S
end
