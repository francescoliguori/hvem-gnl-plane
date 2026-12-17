# Page for drawing the geometry and for assigning constraints and loads. The changes to the description are in src/sketch.jl.

const TOOLS = ((:select, "Select", "Select: click a point, a side or a hole, then set its constraint or its load on the left; drag a point to move it (V)"),
               (:point, "Point", "Point: click to add a point; on a side, it divides the side (P)"),
               (:segment, "Segment", "Segment: click one end after the other; Esc ends the chain (S)"),
               (:arc, "Arc", "Arc: click the two ends, then a point of the arc (A)"),
               (:hole, "Hole", "Hole: click the centre, then a point of the circle (C)"),
               (:dimension, "Dimension", "Dimension: click a side, two points or a hole, then place the number and type the value (D)"))

function new_drawing!(a::App)
    load_doc!(a, P.new_problem(), pwd(), "new_problem.json")
    a.settings = P.Settings()
    a.problem = nothing
    a.kept = []
    a.stacked = false
    a.component = 1
    a.range = 1
    a.quantities = (0, 1)
    a.tool = :segment
    a.page = :draw
    a.phase = :ready
    a.message = "Ready"
    a.stale = false
    a.U = [Float64[]]; a.levels = []; a.rebuild = true
end

"Change the description with `f`, so that it can be undone; nothing changes if `f` finds an error"
function edit!(f, a::App; geometry=false)
    old = deepcopy(a.doc); a.rebuild = true
    try
        f(a.doc); geometry && P.geometry_changed!(a.doc)
    catch e
        a.doc = old; e isa P.InputError || rethrow()
        a.phase = :error; a.message = uppercasefirst(e.msg); return false
    end
    geometry && forget_meshes!(a)
    push!(a.undo, old); length(a.undo) > 100 && popfirst!(a.undo); a.redo = []
    a.dirty = true; a.synced = false; a.phase = :ready; a.message = "Ready"
    return true
end

function forget_meshes!(a::App)
    a.meshes = Dict()
    a.form = Dict{Symbol,Any}()
    any(m -> get(m, "name", "") == a.meshname, a.doc["mesh"]) || (a.meshname = "")
end

function undo!(a::App, from=a.undo, to=a.redo)
    isempty(from) && return
    push!(to, a.doc)
    a.doc = pop!(from)
    a.pending = []
    a.measure = nothing
    a.editing = 0
    a.synced = false
    a.dirty = true
    a.phase = :ready
    a.message = "Ready"
    item_exists(a, a.item) || (a.item = nothing); forget_meshes!(a); a.rebuild = true
end
redo!(a::App) = undo!(a, a.redo, a.undo)

items(d) = P.Item[[(:point, String(n)) for n in keys(P.points_of(d))];
    [(:curve, String(n)) for n in keys(P.curves_of(d))]; [(:hole, String(h["name"])) for h in P.holes_of(d)]]
item_exists(a::App, i) = i !== nothing && (i[1] == :dimension ?
    parse(Int, i[2]) <= length(P.dimensions_of(a.doc)) : i in items(a.doc))
applied_to(d, x) = haskey(x, "at") ? (:point, String(x["at"])) :
    (any(h -> h["name"] == x["on"], P.holes_of(d)) ? :hole : :curve, String(x["on"]))
placed(x) = haskey(x, "at") || haskey(x, "on")

function delete_selected!(a::App)
    i = a.item; i === nothing && return
    a.item = nothing; edit!(d -> P.delete_item!(d, i), a; geometry=i[1] != :dimension)
end
function choose_tool!(a::App, t)
    a.tool = t
    a.pending = []
    a.measure = nothing
    a.editing = 0
    t == :select || (a.item = nothing)
    a.rebuild = true
end

on_grid(a::App, q) = a.snap ? a.grid .* round.(q ./ a.grid) .+ 0.0 : q                # + 0.0: no negative zeros

function item_at(a::App, p, px)
    d = a.doc; best, dist = nothing, 9.0
    for n in keys(P.points_of(d))
        t = norm(px(Point2f(P.point_at(d, n)...)) - p)
        t < dist && ((best, dist) = ((:point, String(n)), t))
    end
    best === nothing || return best
    dist = 7.0
    for i in items(d)
        i[1] == :point && continue
        q = px.(Point2f.(P.item_points(d, i)))
        for k in 1:length(q)-1
            e = q[k+1] - q[k]
            t = clamp(dot(p - q[k], e) / max(dot(e, e), 1f-9), 0, 1)
            s = norm(p - q[k] - t * e)
            s < dist && ((best, dist) = (i, s))
        end
        i[1] == :hole && norm(px(Point2f(middle_of(d, i)...)) - p) < 12 && return i
    end
    return best
end
function middle_of(d, i)
    h = P.hole_of(d, i[2])
    h["type"] == "outline" ? (q = P.item_points(d, i); sum(q) / length(q)) : P.hole_centre(d, h)
end

function place!(a::App, x)
    t = a.tool; n = a.pending; a.rebuild = true
    if t in (:point, :select, :dimension)
        name = ""; edit!(d -> (name = P.add_point!(d, x)), a; geometry=true) && (a.item = (:point, name))
    elseif t == :segment
        isempty(n) && (push!(n, x); return)
        norm(n[end] - x) == 0 && return
        meets = false
        ok = edit!(a; geometry=true) do d
            i = P.add_point!(d, n[end])
            j = P.add_point!(d, x)
            P.add_segment!(d, i, j)
            meets = count(c -> j in (c["from"], c["to"]), values(P.curves_of(d))) > 1
        end
        a.pending = ok && !meets ? [x] : []
    elseif t == :arc
        length(n) == 1 && norm(n[1] - x) == 0 && return
        push!(n, x); length(n) == 3 || return
        edit!(d -> P.add_arc!(d, P.add_point!(d, n[1]), P.add_point!(d, n[2]), n[3]), a; geometry=true)
        a.pending = []
    else
        push!(n, x); length(n) == 2 || return
        name = ""
        edit!(d -> (name = P.add_circle!(d, n[1], norm(n[2] - n[1]))), a; geometry=true) &&
            (a.item = (:hole, name))
        a.pending = []
    end
end

function body_rings(d)
    o = d["geometry"]["outline"]; isempty(o) && return nothing
    C = Dict(String(n) => P.curve_of(d, String(n)) for n in o)
    ring = reduce(vcat, [[P.curve_point(c, t) for t in range(0, 1, length=c.kind == :segment ? 2 :
        49)[1:end-1]] for c in P.oriented_loop(o, C)])
    return ring, [P.item_points(d, (:hole, String(h["name"])))[1:end-1] for h in P.holes_of(d)]
end
body_shape(b) = Makie.GeometryBasics.Polygon(Point2f.(b[1]), Vector{Point2f}[Point2f.(h) for h in b[2]])
in_body(b, x) = b !== nothing && P.inside_polygon(x, b[1]) && !any(h -> P.inside_polygon(x, h), b[2])

function drawn_symbols(d, px)
    b = body_rings(d); X = b === nothing ? [P.point_at(d, n) for n in keys(P.points_of(d))] : b[1]
    function points(x)
        q = P.item_points(d, applied_to(d, x)); length(q) == 1 && return px.(Point2f.(q)), 1
        e = q[2] - q[1]; return px.(Point2f.(q)), in_body(b, (q[1] + q[2]) / 2 + 1e-4 * [e[2], -e[1]]) ? -1 : 1
    end
    isempty(X) && return [GAPPT]
    return symbols([(points(x)..., x["fix"]) for x in d["constraints"] if placed(x)],
                   [(points(x)..., Float64.(get(x, "force", [0, 0])),
                       Float64(get(x, "couple", 0))) for x in d["loads"] if placed(x)],
                       px(Point2f((sum(X) / length(X))...)))
end

join_lines(v) = isempty(v) ? [GAPPT] : reduce(vcat, [push!(Point2f.(q), GAPPT) for q in v])

function canvas!(a::App, card; foot=0)
    ui = a.ui; c = ui.colours; box!(ui, card; fill=:canvas, stroke=:hairline, radius=8, z=UNDER)
    level(y0) = line!(ui, lift(q -> [Point2f(q.origin[1] + 1, y0(q) + 0.5),
        Point2f(q.origin[1] + q.widths[1] - 1, y0(q) + 0.5)], card))
    level(q -> q.origin[2] + q.widths[2] - CARDBAR); foot > 0 && level(q -> q.origin[2] + foot)
    ax = own!(ui, Axis(ui.fig; bbox=part(ui, card, (x, y, w, h) -> (x + 4, y + foot + 4, w - 8,
        h - CARDBAR - foot - 8)), backgroundcolor=c[:canvas], autolimitaspect=1,
                       panbutton=a.page == :draw ? Mouse.right : Mouse.left))
    hidedecorations!(ax)
    hidespines!(ax)
    for k in (:rectanglezoom, :limitreset)
        deregister_interaction!(ax, k)
    end
    return middle_pan!(ax)
end
function page_card(a::App)
    W = side_width(a.ui.size[][1])
    area(a.ui, (w, h) -> (W + GAP, TOPBAR + GAP, w - W - 2GAP, h - TOPBAR - STATUSBAR - 2GAP))
end

function fit_canvas!(a::App)
    X = [reduce(vcat, [P.item_points(a.doc, i) for i in items(a.doc)]; init=P.Pt[]); a.pending]
    isempty(X) && (X = [[0.0, 0.0], [20.0, 12.0] .* a.grid])
    A = reduce(hcat, X)
    lo, hi = vec(minimum(A, dims=2)), vec(maximum(A, dims=2))
    L = max(maximum(hi - lo), 4a.grid)
    m = (lo + hi) / 2
    w = (hi - lo) / 2 .+ 0.13L
    limits!(a.view.ax, m[1] - w[1], m[1] + w[1], m[2] - w[2], m[2] + w[2])
end

px_of(a::App) = to_pixels(a.view.ax.finallimits[], a.view.ax.scene.viewport[])
function coordinates(a::App, p)
    l = a.view.ax.finallimits[]
    v = a.view.ax.scene.viewport[]
    [Float64(l.origin[k] + (p[k] - v.origin[k]) / v.widths[k] * l.widths[k]) for k in 1:2]
end
function on_canvas(a::App, p)
    v = a.view.ax.scene.viewport[]; all(v.origin .<= p .<= v.origin .+ v.widths) && a.ui.hover === nothing
end

function draw_page!(a::App)
    ui = a.ui; c = ui.colours; foot = 47; draw_panel!(a); card = page_card(a); ax = canvas!(a, card; foot)
    tool_bar!(a, part(ui, card, (x, y, w, h) -> (x, y + h - CARDBAR, w, CARDBAR)))
    low = part(ui, card, (X, Y, w, _) -> (X, Y, w, foot))
    spacing = Observable(a.grid)
    coordinate_bar!(a, low, spacing)
    readout = Observable(""); text_in!(ui, low, readout; size=12, colour=:muted, align=:right, pad=14)

    dots = lift(ax.finallimits, ax.scene.viewport, spacing) do l, v, s
        while 12l.widths[1] / s > v.widths[1]; s *= s / 10.0^floor(log10(s) + 1e-9) ≈ 2 ? 2.5 : 2; end
        r(k) = s * ceil(l.origin[k] / s):s:l.origin[k]+l.widths[k]
        vec([Point2f(x, y) for x in r(1), y in r(2)])
    end
    scatter!(ax, dots; color=c[:field], markersize=2.5, inspectable=false)
    nothing_yet = Makie.GeometryBasics.Polygon(Point2f[(0, 0), (0, 0), (0, 0)])
    polys = Observable([nothing_yet]); body = poly!(ax, polys; color=c[:body], strokewidth=0, inspectable=false)
    over, sides, chosen, band = (Observable([GAPPT]) for _ in 1:4)
    points, marked = Observable(Point2f[]), Observable(Point2f[])
    lines!(ax, over; color=(c[:accent], 0.35), linewidth=7, inspectable=false)
    lines!(ax, sides; color=c[:outline], linewidth=1.8, inspectable=false)
    lines!(ax, chosen; color=c[:accent], linewidth=3, inspectable=false)
    lines!(ax, band; color=c[:accent], linewidth=1.6, linestyle=:dash, inspectable=false)
    scatter!(ax, points; color=c[:canvas], strokecolor=c[:outline], strokewidth=1.6, markersize=9,
        inspectable=false)
    scatter!(ax, marked; color=c[:canvas], strokecolor=c[:accent], strokewidth=2.5, markersize=11,
        inspectable=false)
    none = [("", Point2f(0))]; names = Observable(none); notes = Observable(none)
    shift = Observable([Vec2f(0)])
    text!(ax, names; fontsize=13, font=font(:medium), color=c[:text], align=(:center, :center), offset=shift,
        inspectable=false)
    text!(ax, notes; fontsize=12, font=font(:regular), color=c[:muted], align=(:center, :center),
        inspectable=false)
    marks, quiet, strong_, glyph = (Observable([GAPPT]) for _ in 1:4)
    line!(ui, marks; colour=:outline, width=1.5, z=20, joinstyle=:round, linecap=:round)
    line!(ui, quiet; colour=:muted, width=1.1, z=20)
    line!(ui, strong_; colour=:accent, width=1.4, z=20)
    line!(ui, glyph; colour=:kept1, width=1.8, z=22)
    numberplot = own!(ui, raise!(ui, text!(ui.scene, none; fontsize=12, font=font(:medium), color=[c[:text]],
        align=(:center, :center), inspectable=false), 21))
    v = (; body=nothing, ax, readout, polys, bodyplot=body, over, sides, chosen, band, points, marked, names,
        shift, notes, marks, quiet, strong_, glyph, numberplot, allnotes=Ref(none), drag=Ref{Any}(nothing),
        pointer=Ref(Point2f(NaN)), press=Ref(Point2f(NaN)))
    own!(ui, onany((_, _) -> annotate!(a, v), ax.finallimits, ax.scene.viewport)...)
    own!(ui, on(b -> Consume(guard(() -> sketch_click!(a, b), ui)), events(ui.fig).mousebutton; priority=900))
    return v
end

function tool_bar!(a::App, head)
    ui = a.ui; x = 8; at(x, w) = part(ui, head, (X, Y, _, _) -> (X + x, Y + 8, w, 32))
    for (k, label, tip) in TOOLS
        w = round(Int, text_width(label, 13, :medium)) + 52
        button!(() -> choose_tool!(a, k), ui, at(x, w); label=label, icon=k, active=Observable(a.tool == k),
            tip=tip)
        x += w + 4
    end
    x0 = x + 6
    line!(ui, lift(q -> [Point2f(q.origin[1] + x0, q.origin[2] + 14), Point2f(q.origin[1] + x0,
        q.origin[2] + 34)], head))
    button!(() -> delete_selected!(a), ui, at(x0 + 8, 94); label="Delete", icon=:delete,
        enabled=Observable(a.item !== nothing), tip="Delete the selected item (Delete)")
    for (k, (ic, f, on, tip)) in enumerate(((:fit, () -> fit_canvas!(a), true, "Fit to the window (F)"),
        (:redo, () -> redo!(a), !isempty(a.redo), "Redo (Ctrl+Y)"), (:undo, () -> undo!(a), !isempty(a.undo),
        "Undo (Ctrl+Z)")))
        button!(f, ui, part(ui, head, (X, Y, w, _) -> (X + w - 4 - 36k, Y + 8, 32, 32)); icon=ic,
            enabled=Observable(on), tip=tip)
    end
end

function coordinate_bar!(a::App, low, spacing)
    ui = a.ui
    at(x, w) = part(ui, low, (X, Y, _, _) -> (X + x, Y + 8, w, 30))
    x0 = isempty(a.pending) ? [0.0, 0.0] : a.pending[end]
    xy = [Observable(short_number(t)) for t in x0]
    for (k, n, x) in ((1, "x", 14), (2, "y", 108))
        text_in!(ui, at(x, 12), n)
        field!(t -> parse_number(t) !== nothing, ui, at(x + 14, 70), xy[k];
            tip="Coordinate $n of the next point")
    end
    k = length(a.pending) + 1
    verb = a.tool == :segment ? ("Start here", "Draw to here")[min(k, 2)] : a.tool == :arc ?
        ("First end", "Second end", "Through here")[k] : a.tool == :hole ? ("Centre", "Circle through")[k] :
        "Add point"
    button!(ui, at(204, 104); label=verb, style=:field,
        tip="Use the typed coordinates as a click of the present tool") do
        v = [parse_number(t[]) for t in xy]; any(isnothing, v) || place!(a, Float64.(v))
    end
    text_in!(ui, at(322, 36), "Snap"; weight=:bold, colour=:text)
    checkbox!(v -> (a.snap = v), ui, at(364, 54), "grid", a.snap;
        tip="The clicks go to the nearest point of the grid (F9)")
    field!(ui, at(420, 52), Observable(short_number(a.grid));
        tip="Distance between the points of the grid") do x
        v = parse_number(x); (v === nothing || v <= 0) && return false
        a.grid = v; spacing[] = v; true
    end
    checkbox!(v -> (a.ends = v), ui, at(484, 58), "ends", a.ends;
        tip="The clicks go to the end points of the sides and to the centres of the holes, if they are near (F3)")
    checkbox!(v -> (a.middles = v), ui, at(546, 76), "middles", a.middles;
        tip="The clicks go to the middles of the sides, if they are near")
    checkbox!(v -> (a.ortho = v), ui, at(630, 62), "ortho", a.ortho;
        tip="Only horizontal and vertical lines from the last point (F8, or hold Shift)")
end

function annotate!(a::App, v=a.view)
    d = a.doc
    l = v.ax.finallimits[]
    w = v.ax.scene.viewport[]
    px = to_pixels(l, w)
    s = l.widths[1] / w.widths[1]
    b = body_rings(d)
    v.marks[] = clip_strokes(drawn_symbols(d, px), w); out = Tuple{String,Point2f}[]
    for n in String.(keys(P.curves_of(d)))
        c = P.curve_of(d, n)
        m = P.curve_point(c, 0.5)
        e = normalize(P.curve_point(c, 0.51) - P.curve_point(c, 0.49))
        o = [e[2], -e[1]]
        norm(px(Point2f(c.a...)) - px(Point2f(c.b...))) < 30 && continue
        in_body(b, m + 1e-3 * norm(c.b - c.a) * o) && (o = -o)
        far = P.load_on(d, (:curve, n))[1] == :force ? 26 : 0
        push!(out, (n, Point2f((m + s * (18 + far + abs(o[1]) * text_width(n, 12) / 2) * o)...)))
    end
    for h in P.holes_of(d)
        n = String(h["name"]); x = first.(P.item_points(d, (:hole, n)))
        (a.item == (:hole, n) || (maximum(x) - minimum(x)) / s > text_width(n, 12)) &&
            push!(out, (n, Point2f(middle_of(d, (:hole, n))...)))
    end
    v.allnotes[] = out
    quiet, chosen, numbers, ink = Point2f[], Point2f[], Tuple{String,Point2f}[], RGBAf[]; c = a.ui.colours
    for (k, q) in enumerate(P.dimensions_of(d))
        S, x = dimension_strokes(d, q, px)
        on_ = a.item == (:dimension, string(k))
        append!(on_ ? chosen : quiet, S)
        k != a.editing && all(w.origin .<= x .<= w.origin .+ w.widths) &&
            (push!(numbers, (dimension_text(q), x)); push!(ink, c[on_ ? :accent : :text]))
    end
    v.quiet[] = clip_strokes(quiet, w)
    v.strong_[] = clip_strokes(chosen, w)
    isempty(numbers) && (push!(numbers, ("", Point2f(0))); push!(ink, c[:text]))
    Makie.update!(v.numberplot; arg1=numbers, color=ink); show_notes!(v, px, numbers)
end

function show_notes!(v, px, numbers)
    function free((n, x))
        q = px(x)
        !any(((t, y),) -> t != "" && abs(q[1] - y[1]) < (text_width(n, 12) + text_width(t, 12)) / 2 + 6 &&
            abs(q[2] - y[2]) < 17, numbers)
    end
    out = filter(free, v.allnotes[]); v.notes[] = isempty(out) ? [("", Point2f(0))] : out
end

function update_sketch!(a::App)
    v = a.view
    d = a.doc
    b = body_rings(d)
    i = a.item
    N = [String(n) for n in keys(P.points_of(d))]
    at(n) = Point2f(P.point_at(d, n)...)
    v.bodyplot.visible = b !== nothing; b === nothing || (v.polys[] = [body_shape(b)])
    v.sides[] = join_lines([P.item_points(d, j) for j in items(d) if j[1] != :point])
    v.points[] = at.(N); m = isempty(N) ? Point2f(0) : sum(at.(N)) / length(N)
    v.shift[] = isempty(N) ? [Vec2f(0)] : [(e = at(n) - m; norm(e) > 0 ? 16f0 * normalize(Vec2f(e...)) :
        Vec2f(-12, 12)) for n in N]
    v.names[] = isempty(N) ? [("", Point2f(0))] : [(n, at(n)) for n in N]
    v.chosen[] = i === nothing || i[1] in (:point, :dimension) ? [GAPPT] : join_lines([P.item_points(d, i)])
    v.marked[] = i === nothing ? [Point2f(x...) for x in a.pending] : i[1] == :point ? [at(i[2])] :
        i[1] == :curve ? [at(P.curves_of(d)[i[2]][k]) for k in ("from", "to")] : Point2f[]
    annotate!(a); rubber!(a)
end

function rubber!(a::App)
    v = a.view; p = v.pointer[]; n = a.pending; px = px_of(a)
    if a.tool == :dimension && !any(isnan, p)
        m = a.measure; w = v.ax.scene.viewport[]
        v.glyph[] = m === nothing || m.kind != :first ? [GAPPT] :
            snap_glyph(px(Point2f(P.anchor_at(a.doc, m.name)...)), :end)
        m === nothing || m.kind == :first || (annotate_proposal!(a, proposed(a, p, px), px, w))
        return
    end
    (isempty(n) || any(isnan, p)) && (v.band[] = [GAPPT]; return)
    x, _ = snap_target(a, coordinates(a, p), px)
    v.band[] = if a.tool == :hole
        r = norm(x - n[1]); [Point2f((n[1] + r * [cos(t), sin(t)])...) for t in range(0, 2π, length=73)]
    elseif a.tool == :arc && length(n) == 2
        t = P.new_problem(); P.points_of(t)["A"] = n[1]; P.points_of(t)["B"] = n[2]
        try Point2f.(P.item_points(t, (:curve, P.add_arc!(t, "A", "B", x)))) catch; Point2f.(n) end
    else
        [Point2f(n[end]...), Point2f(x...)]
    end
end

function annotate_proposal!(a::App, q, px, w)
    v = a.view
    S, x = dimension_strokes(a.doc, q, px)
    v.strong_[] = clip_strokes(S, w)
    D = P.dimensions_of(a.doc)
    c = a.ui.colours
    numbers = Tuple{String,Point2f}[(dimension_text(t), dimension_strokes(a.doc, t, px)[2]) for t in [D; [q]]]
    Makie.update!(v.numberplot; arg1=numbers, color=[fill(c[:text], length(D)); c[:accent]])
    show_notes!(v, px, numbers)
end

function sketch_click!(a::App, b)
    p = Point2f(events(a.ui.fig).mouseposition[]); v = a.view
    if b.action == Mouse.release
        v.drag[] === nothing && return false
        name, old, moved = v.drag[]; v.drag[] = nothing
        if moved
            new = a.doc; a.doc = old
            name isa Int ? edit!(d -> (P.dimensions_of(d)[name]["offset"] = P.dimensions_of(new)[name]["offset"]), a) : edit!(d -> P.move_point!(d, name, P.point_at(new, name)), a; geometry=true)
        end
        return true
    end
    b.button == Mouse.left && on_canvas(a, p) || return false
    px = px_of(a)
    a.tool == :dimension && (dimension_click!(a, p, px); return true)
    a.tool == :select || (place!(a, snap_target(a, coordinates(a, p), px)[1]); return true)
    a.phase == :error && (a.phase = :ready; a.message = "Ready"; a.rebuild = true)
    k = dimension_at(a, p, px)
    if k !== nothing
        a.item == (:dimension, string(k)) && time() - a.clock[:drag] > 0.05 && (a.editing = k)
        a.item = (:dimension, string(k))
        a.rebuild = true
        a.clock[:drag] = time()
        a.grab = (k, p)
        return true
    end
    i = item_at(a, p, px); i == a.item || (a.item = i; a.rebuild = true)
    i !== nothing && i[1] == :point && (a.grab = (i[2], p))
    return true
end

function sketch_move!(a::App, p)
    v = a.view; v.pointer[] = p; d = a.doc
    if a.grab !== nothing && !(Mouse.left in events(a.ui.fig).mousebuttonstate); a.grab = nothing; end
    if a.grab !== nothing && v.drag[] === nothing && norm(p - a.grab[2]) > 4
        v.drag[] = (a.grab[1], deepcopy(d), false)
        a.grab = nothing
        a.editing = 0
    end
    show(x, kind=:free) = (v.readout[] = (SNAP_NAMES[kind] == "" ? "" : SNAP_NAMES[kind] * "   ") *
        "x $(short_number(x[1]))   y $(short_number(x[2]))")
    if v.drag[] !== nothing
        name, old, _ = v.drag[]; px = px_of(a); a.doc = deepcopy(old)
        if name isa Int
            q = P.dimensions_of(a.doc)[name]
            q["offset"] = coordinates(a, p) - P.dimension_origin(a.doc, q)
            v.drag[] = (name, old, true)
            annotate!(a)
            return
        end
        x, kind = snap_target(a, coordinates(a, p), px; base=P.point_at(old, name), except=name)
        try P.move_point!(a.doc, name, x)
            P.update_outline!(a.doc)
        catch e
            e isa P.InputError || rethrow()
            a.doc = deepcopy(old)
        end
        v.drag[] = (name, old, true)
        update_sketch!(a)
        v.glyph[] = snap_glyph(px(Point2f(x...)), kind)
        show(P.point_at(a.doc, name), kind)
        return
    end
    on_canvas(a, p) || (v.readout[] = ""; v.over[] = [GAPPT]; v.glyph[] = [GAPPT]; return)
    px = px_of(a)
    picks = a.tool == :select || a.tool == :dimension && (a.measure === nothing || a.measure.kind == :first)
    x, kind = picks || a.tool == :dimension ? (coordinates(a, p), :free) : snap_target(a, coordinates(a, p), px)
    show(x, kind)
    v.glyph[] = snap_glyph(px(Point2f(x...)), kind)
    i = picks ? item_at(a, p, px) : nothing
    v.over[] = i === nothing || i[1] == :point ? [GAPPT] : join_lines([P.item_points(d, i)])
    rubber!(a)
end

function parse_pair(s)
    t = split(replace(s, "−" => "-"), r"[,;\s]+"; keepempty=false); length(t) == 2 || return nothing
    v = tryparse.(Float64, t)
    return any(isnothing, v) ? nothing : Float64.(v)
end
show_pair(x) = short_number(x[1]) * ", " * short_number(x[2])

describe_load(x) = haskey(x, "force") ? "force " * show_pair(Float64.(x["force"])) :
    "couple " * short_number(Float64(x["couple"]))

function draw_panel!(a::App)
    s = Side(a); d = a.doc; i = a.item; status = P.update_outline!(d)
    title!(s, d["name"]); rule!(s)
    if i !== nothing && i[1] == :dimension
        dimension_rows!(s, parse(Int, i[2]))
    elseif i !== nothing
        item_rows!(s, i)
    else
        if isempty(P.curves_of(d)) && isempty(a.undo)
            note!(s, "Click on the grid to draw the outline, one side after the other, or type the coordinates under the drawing.")
        else
            note!(s, status == "" ? "The outline is closed. Select a side, a point or a hole to assign a constraint or a load." : status * "."; colour=status == "" ? :muted : :text)
        end
        s.y += 6
        field_row!(x -> !isempty(x) && (x == d["name"] || edit!(d -> (d["name"] = String(x)), a)), s, "Name",
            d["name"]; width=160, check="is empty")
        field_row!(x -> x == get(d, "units", "") || edit!(d -> (d["units"] = String(x)), a), s, "Units",
            get(d, "units", ""); width=160, tip="Only a label: the units of the data must be consistent")
    end
    rule!(s); heading!(s, "Assigned")
    rows = [[(:constraint, x, "fixed in " * join(x["fix"], " and ")) for x in d["constraints"]];
        [(:load, x, describe_load(x)) for x in d["loads"]]]
    isempty(rows) && (note!(s, "No constraints and no loads yet."); s.y += 4)
    most = max(1, floor(Int, (room(s) - (i === nothing ? 160 : 0)) / 32))
    for (k, (ic, x, t)) in enumerate(rows)
        k == most && length(rows) > most && (note!(s, "and $(length(rows) - k + 1) more"); break)
        placed(x) || (note!(s, "on given nodes: " * t); continue)
        j = applied_to(d, x)
        list_row!(() -> (a.tool = :select; a.item = j; a.pending = []; a.rebuild = true), s, ic, j[2], t,
            i == j)
    end
    if room(s) > 156
        rule!(s)
        heading!(s, "Material")
        m = d["material"]
        change(key) = v -> edit!(d -> (d["material"][key] = v; delete!(d, "reference")), a)
        positive_row!(() -> Float64(m["E"]), change("E"), s, "Young's modulus E")
        field_row!(s, "Poisson's ratio ν", short_number(Float64(m["nu"]));
            check="must be between −1 and 0.5") do x
            v = parse_number(x); v !== nothing && -1 < v <= 0.5 && (v == m["nu"] || change("nu")(v))
        end
        positive_row!(() -> Float64(m["thickness"]), change("thickness"), s, "Thickness")
    end
    closed = !isempty(d["geometry"]["outline"])
    main_button!(() -> go_page!(a, :mesh), s, "Continue to the mesh"; enabled=closed, tip=closed ? "" :
        "The outline must be closed")
end

function item_rows!(s::Side, i::P.Item)
    a = s.a; d = a.doc; kind, name = i; wide = 130; two = "must be two numbers: x, y"; ok(v) = v !== nothing
    heading!(s, Dict(:point => "Selected point", :curve => "Selected side", :hole => "Selected hole")[kind])
    field_row!(x -> x == name || (j = i; edit!(d -> (j = P.rename_item!(d, i, String(x))), a) &&
        (a.item = j; true)), s, "Name", name; width=wide, check="is not valid")
    place(label, p) = field_row!(s, label, show_pair(P.point_at(d, p)); width=wide, check=two) do x
        v = parse_pair(x)
        ok(v) && (v == P.point_at(d, p) || edit!(d -> P.move_point!(d, p, v), a; geometry=true))
    end
    if kind == :point
        place("Coordinates", name)
    elseif kind == :curve
        c = P.curves_of(d)[name]; place("From $(c["from"])", c["from"]); place("To $(c["to"])", c["to"])
        c["type"] == "arc" && positive_row!(() -> P.radius(P.curve_of(d, name)),
            v -> edit!(d -> (P.set_radius!(d, name, v); P.follow_radius!(d, name)), a; geometry=true), s,
            "Radius"; width=wide)
    else
        h = P.hole_of(d, name)
        h["type"] == "outline" || field_row!(s, "Centre", show_pair(P.hole_centre(d, h)); width=wide,
            check=two) do x
            v = parse_pair(x)
            ok(v) && (v == P.hole_centre(d, h) || edit!(d -> (P.hole_of(d, name)["centre"] = v;
                P.respect_dimensions!(d; keep=[name])), a; geometry=true))
        end
        h["type"] == "circle" && positive_row!(() -> Float64(h["radius"]),
            v -> edit!(d -> (P.hole_of(d, name)["radius"] = v; P.follow_radius!(d, name)), a; geometry=true), s,
            "Radius"; width=wide)
        h["type"] == "ellipse" && field_row!(s, "Semi-axes", show_pair(Float64.(h["semi_axes"])); width=wide,
            check="must be two positive numbers") do x
            v = parse_pair(x)
            ok(v) && all(>(0), v) && (v == h["semi_axes"] || edit!(d -> (P.hole_of(d, name)["semi_axes"] = v),
                a; geometry=true))
        end
    end
    label(t) = text_in!(a.ui, put(s, 16, 90, 28), t; weight=:bold, colour=:text)
    s.y += 2; label("Fixed"); fx, fy = P.fixed(d, i)
    checkbox!(v -> edit!(d -> P.set_fixed!(d, i, v, fy), a), a.ui, put(s, 108, 76, 28), "in x", fx;
        tip="No displacement in the direction x")
    checkbox!(v -> edit!(d -> P.set_fixed!(d, i, fx, v), a), a.ui, put(s, 188, 76, 28), "in y", fy;
        tip="No displacement in the direction y")
    s.y += 30
    label("In the curve"); q(t) = P.is_output(d, i, "displacement $t")
    checkbox!(v -> edit!(d -> P.set_output!(d, i, "displacement x", v), a), a.ui, put(s, 108, 76, 28), "u",
        q("x"); tip="Draw the displacement in x against the load (its mean on a side)")
    checkbox!(v -> edit!(d -> P.set_output!(d, i, "displacement y", v), a), a.ui, put(s, 188, 76, 28), "v",
        q("y"); tip="Draw the displacement in y against the load (its mean on a side)")
    s.y += 30
    label("Load"); s.y += 28; now, f1, f2 = P.load_on(d, i)
    kinds = kind == :curve && P.curves_of(d)[name]["type"] == "segment" ? [:none, :force, :couple] :
        [:none, :force]
    k0 = Observable(something(findfirst(==(now), kinds), 1))
    segments!(a.ui, put(s, 16, inner(s), 32), [uppercasefirst(String(k)) for k in kinds], k0); s.y += 40
    own!(a.ui, on(k -> edit!(d -> P.set_load!(d, i, kinds[k], kinds[k] == :couple ? 1.0 : 0.0,
        kinds[k] == :force ? -1.0 : 0.0), a), k0))
    if now == :force
        field_row!(s, kind == :point ? "Force x, y" : "Resultant x, y", show_pair((f1, f2)); width=wide,
            check=two, tip="Multiplied by the load factor. On a side or on a hole it is the resultant of a uniform load") do x
            v = parse_pair(x); ok(v) && (v == [f1, f2] || edit!(d -> P.set_load!(d, i, :force, v...), a))
        end
        field_row!(s, "Imperfection x, y", show_pair(P.imperfection_on(d, i)); width=wide, check=two,
            tip="Small force that starts the bending: it is added to the load, and left out of the buckling analysis") do x
            v = parse_pair(x)
            ok(v) && (v == P.imperfection_on(d, i) || edit!(d -> P.set_imperfection!(d, i, v), a))
        end
    elseif now == :couple
        field_row!(s, "Couple", short_number(f1); width=wide, check="must be a number different from zero",
            tip="Positive counter-clockwise, multiplied by the load factor") do x
            v = parse_number(x); ok(v) && v != 0 && (v == f1 || edit!(d -> P.set_load!(d, i, :couple, v), a))
        end
    end
end
