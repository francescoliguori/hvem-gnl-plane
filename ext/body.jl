# The body: deformed mesh, stress map, constraints and loads.

loop_points(loops, X) = reduce(vcat, [push!([Point2f(X[1, i], X[2, i]) for i in l],
    Point2f(NaN)) for l in loops])
edge_list(m::P.Mesh) = sort(unique(minmax(e[k],
    e[mod1(k + 1, length(e))]) for e in m.elems for k in eachindex(e)))

function body_region(a::App)
    X = a.model.mesh.X; lo = vec(minimum(X, dims=2)); hi = vec(maximum(X, dims=2))
    f = a.linear ? a.factor : 1.0
    for k in unique(round.(Int, range(1, length(a.U), length=min(length(a.U), 40))))
        x = X + f * reshape(a.U[k], 2, :)
        lo = min.(lo, vec(minimum(x, dims=2))); hi = max.(hi, vec(maximum(x, dims=2)))
    end
    return lo, hi
end

"Colour map and limits; for a signed stress the two sides of zero have the same scale"
function stress_colours(signed::Bool, lo, hi)
    signed || return Makie.to_colormap(cgrad(POSITIVE)), (0.0, max(hi, 1e-300))
    lo, hi = min(lo, 0.0), max(hi, 0.0); M = max(-lo, hi, 1e-300); g = cgrad(SIGNED)
    return RGBAf[g[0.5 + 0.5t] for t in range(lo / M, hi / M, length=256)], (lo, hi)
end

const QUANTITIES = [P.STRESS_NAMES; "U1"; "U2"; "|U|"]
quantity_name(a::App) = modal(a) ? MODE_LABEL : QUANTITIES[a.component]
"von Mises and |U| have no sign"
unsigned(a::App) = a.component in (4, 7)

"Values of the coloured quantity at the points of the map"
function station_values(a::App, s::Station)
    U = station_U(a, s)
    a.component <= 4 && return P.map_stress(a.smap, a.model, U, a.component; linear=a.linear)
    d = P.map_points(a.smap, a.model, U) - a.view.body.base; k = a.component - 4
    return k <= 2 ? d[k, :] : [hypot(d[1, i], d[2, i]) for i in axes(d, 2)]
end

"The same colours in 12 bands of equal width"
banded(cm, n=12) = (N = length(cm); [cm[round(Int, (floor(n * (k - 0.5) / N) + 0.5) * N / n + 0.5)] for k in 1:N])

function stress_range(a::App, v)
    a.range == 3 && return a.typed
    a.range == 1 && return P.colour_range(v)
    key = (a.component, length(a.stations))
    get(a.view.ranges, key, nothing) === nothing || return a.view.ranges[key]
    rs = [P.colour_range(station_values(a, a.stations[k])) for k in unique(round.(Int,
        range(1, length(a.stations), length=min(60, length(a.stations)))))]
    return a.view.ranges[key] = (minimum(first, rs), maximum(last, rs))
end

"Map from the coordinates of the body to the pixels of the window"
function to_pixels(limits, viewport)
    o, w = limits.origin, limits.widths; O, W = viewport.origin, viewport.widths
    return p -> Point2f(O[1] + (p[1] - o[1]) / w[1] * W[1], O[2] + (p[2] - o[2]) / w[2] * W[2])
end

const GAPPT = Point2f(NaN)
stroke!(S, pts...) = (append!(S, pts); push!(S, GAPPT))

function arrow!(S, tail, tip)
    d = normalize(tip - tail); n = Vec2f(-d[2], d[1])
    stroke!(S, tail, tip); stroke!(S, tip - 7d + 4.5n, tip, tip - 7d - 4.5n)
end

"Positions along a polyline at the given fractions of its length, and the directions of the polyline there"
function along(p, fractions)
    s = [0; cumsum(norm(p[k+1] - p[k]) for k in 1:length(p)-1)]
    return map(fractions) do f
        t = f * s[end]; k = clamp(searchsortedlast(s, t), 1, length(p) - 1); e = Vec2f((p[k+1] - p[k])...)
        p[k] + (t - s[k]) / max(s[k+1] - s[k], 1f-6) * (p[k+1] - p[k]), e / max(norm(e), 1f-6)
    end
end
path_length(p) = length(p) < 2 ? 0f0 : sum(norm(p[k+1] - p[k]) for k in 1:length(p)-1)

"A constraint is (points, side, directions), a load (points, side, force, couple); side = 1 if the outside is on the right"
function symbols(supports, loads, centre)
    S = Point2f[]; right(t) = Vec2f(t[2], -t[1])
    for (p, side, dirs) in supports
        both = length(dirs) == 2
        if length(p) > 1
            if path_length(p) < 34
                q = (p[1] + p[end]) / 2; t = normalize(Vec2f((p[end] - p[1])...)); p = [q - 17t, q + 17t]
            end
            base = both ? 0f0 : 5f0
            stroke!(S, [q + base * side * right(t) for (q, t) in along(p, range(0, 1, length=length(p) == 2 ?
                2 : 60))]...)
            for (q, t) in along(p, range(0, 1, length=max(3, round(Int, path_length(p) / 7))))
                o = side * right(t); stroke!(S, q + base * o, q + (base + 6) * o + 5t)
            end
        else
            q = p[1]; w = 8f0; stroke!(S, q, q + Vec2f(-w, -14), q + Vec2f(w, -14), q)
            y = both ? -14f0 : -18f0
            stroke!(S, q + Vec2f(-13, y), q + Vec2f(13, y))
            for k in -9:6:9; stroke!(S, q + Vec2f(k, y), q + Vec2f(k - 4, y - 5)); end
        end
    end
    for (p, side, force, couple) in loads
        if couple != 0
            q = (p[1] + p[end]) / 2; R = max(17f0, min(norm(p[end] - p[1]) / 2 + 8, 40f0))
            arc = [q + R * Vec2f(cos(t), sin(t)) for t in range(-0.7π, 0.7π, length=40)]
            couple < 0 && reverse!(arc)
            stroke!(S, arc[1:end-1]...); e = arc[end]; d = normalize(e - arc[end-2]); n = Vec2f(-d[2], d[1])
            stroke!(S, e - 8d + 4.5n, e, e - 8d - 4.5n)
        elseif norm(force) > 0
            d = normalize(Vec2f(force...)); len = 24f0
            anchors = length(p) == 1 ? [(p[1], nothing)] : along(p, path_length(p) < 60 ? [0.5] :
                [0.125, 0.375, 0.625, 0.875])
            for (q, t) in anchors
                o = t !== nothing ? side * right(t) : norm(q - centre) > 0 ? normalize(Vec2f((q - centre)...)) :
                    -d
                k = dot(d, o)
                k < -0.4 ? arrow!(S, q - (len + 3) * d, q - 3d) : k > 0.4 ?
                    arrow!(S, q + 3d, q + (len + 3) * d) : arrow!(S, q + 9o - len / 2 * d, q + 9o + len / 2 * d)
            end
        end
    end
    return S
end

function symbol_places(p::P.Problem, m::P.Mesh)
    directed = Set((e[k], e[mod1(k + 1, length(e))]) for e in m.elems for k in eachindex(e))
    function place(pl)
        n = try P.place_nodes(p, m, pl)[1] catch; Int[] end
        pl.kind == :hole && !isempty(n) && (n = [n; n[1]])
        return n, length(n) > 1 && !((n[1], n[2]) in directed) ? -1 : 1
    end
    return (supports=[(place(s.place)..., s.dirs) for s in p.supports],
        loads=[(place(l.place)..., l.force, l.couple) for l in p.loads])
end

function mesh_symbols(places, px, X, x)
    pt(A, n) = [px(Point2f(A[1, i], A[2, i])) for i in n]
    c = px(Point2f(sum(x[1, :]), sum(x[2, :])) / size(x, 2))
    return symbols([(pt(X, n), s, d) for (n, s, d) in places.supports if !isempty(n)],
        [(pt(x, n), s, f, m) for (n, s, f, m) in places.loads if !isempty(n)], c)
end

function clip_strokes(S, vp)
    out = Point2f[]; i = 1
    while i <= length(S)
        j = findnext(isnan, S, i); g = S[i:j]; i = j + 1
        all(p -> all(vp.origin .- 2 .<= p .<= vp.origin .+ vp.widths .+ 2), g[1:end-1]) && append!(out, g)
    end
    return isempty(out) ? [GAPPT] : out
end

function nice_length(x)
    e = 10.0^floor(log10(x))
    return x / e >= 5 ? 5e : x / e >= 2 ? 2e : e
end

function body_card!(a::App, card)
    ui = a.ui; c = ui.colours; narrow = a.ui.size[][1] < 1280 && !a.stacked
    box!(ui, card; fill=:canvas, stroke=:hairline, radius=8, z=UNDER)
    head = part(ui, card, (x, y, w, h) -> (x, y + h - CARDBAR, w, CARDBAR))
    foot = part(ui, card, (x, y, w, h) -> (x, y, w, 30))
    line!(ui, lift(q -> [Point2f(q.origin[1] + 1, q.origin[2] + 0.5), Point2f(q.origin[1] + q.widths[1] - 1,
        q.origin[2] + 0.5)], head))
    line!(ui, lift(q -> [Point2f(q.origin[1] + 1, q.origin[2] + 30.5), Point2f(q.origin[1] + q.widths[1] - 1,
        q.origin[2] + 30.5)], foot))
    at(x, w; right=false) = part(ui, head, (X, Y, W, H) -> (right ? X + W - x - w : X + x, Y + 8, w, 32))
    comp = Observable(a.component)
    kind = a.model.measure == :biot ? "stresses conjugate to the Biot strain" : "second Piola-Kirchhoff stresses"
    modal(a) ? text_in!(ui, at(16, 220), "Displacement of the mode"; weight=:bold, colour=:text) :
        dropdown!(ui, at(8, narrow ? 112 : 136), Observable(Any[QUANTITIES...]), comp;
            tip="Colours: $kind (keys 1 to 4) or displacements (5 to 7)")
    ranges = ["this step", "whole path", "typed values"]; rng = Observable(a.range)
    modal(a) || dropdown!(ui, narrow ? at(128, 118) : at(152, 156), Observable(Any[ranges...]), rng;
        prefix=narrow ? "" : "Range: ", tip="Values at the two ends of the colours")
    lines_on = Observable(true); ghost_on = Observable(a.ghost)
    button!(() -> (a.meshlines = !lines_on[]; lines_on[] = a.meshlines), ui, at(80, 32; right=true);
        icon=:mesh_lines, active=lines_on, tip="Mesh lines (M)")
    button!(() -> (a.ghost = !a.ghost; ghost_on[] = a.ghost), ui, at(44, 32; right=true); icon=:undeformed,
        active=ghost_on, tip="Undeformed outline (U)")
    button!(() -> fit_body!(a), ui, at(8, 32; right=true); icon=:fit,
        tip="Fit to the window (F, or double click)")
    bands_on = Observable(a.bands)
    button!(() -> bands!(a), ui, at(116, 32; right=true); icon=:bands, active=bands_on, tip="Colours in bands (B)")
    reactions_on = Observable(a.reacting)
    modal(a) || button!(() -> reactions!(a), ui, at(152, 32; right=true); icon=:reactions, active=reactions_on,
        tip="Reactions at the constraints (R), after an analysis")
    probe_on = Observable(a.probing)
    button!(() -> probe!(a, !a.probing), ui, at(188, 32; right=true); icon=:probe, active=probe_on,
        tip="Values at the nodes (P): click on a node to add it, again to remove it; Ctrl+C copies them")

    frame = part(ui, card, (x, y, w, h) -> (x + 4, y + 34, w - 8 - 96, h - CARDBAR - 38))
    ax = own!(ui, Axis(ui.fig; bbox=frame, backgroundcolor=c[:canvas], autolimitaspect=1, xzoomlock=false,
        panbutton=Mouse.left))
    hidedecorations!(ax); hidespines!(ax)
    for k in (:rectanglezoom, :limitreset); deregister_interaction!(ax, k); end
    middle_pan!(ax)
    m = a.model.mesh; loops = P.boundary_loops(m); edges = edge_list(m); places = symbol_places(a.problem, m)
    base = P.map_points(a.smap, a.model, zeros(a.model.nd))
    nodes = Observable(copy(m.X)); pts = Observable(to_points(base))
    vals = Observable(zeros(Float32, a.smap.np))
    cmap = Observable(fill(c[:body], 256))
    crange = Observable((0.0, 1.0))
    faces = [GLMakie.GLTriangleFace(t...) for t in eachcol(a.smap.triangles)]
    gh = lines!(ax, loop_points(loops, m.X); color=c[:ghost], linewidth=1.2, linestyle=:dash, inspectable=false)
    mesh!(ax, pts, faces; color=vals, colormap=cmap, colorrange=crange, lowclip=lift(first, cmap),
        highclip=lift(last, cmap), FLAT...)
    seg = linesegments!(ax, lift(x -> [Point2f(x[1, i], x[2, i]) for e in edges for i in e], nodes);
        color=(c[:edges], 0.6), linewidth=0.9, inspectable=false)
    own!(ui, on(v -> (seg.visible = v), lines_on))
    outline = lines!(ax, lift(x -> loop_points(loops, x), nodes); color=c[:outline], linewidth=1.6,
        inspectable=false)
    moved = Observable(false); own!(ui, onany((g, v) -> (gh.visible = g && v), ghost_on, moved; update=true)...)

    probed = Observable(Point2f[])
    translate!(scatter!(ax, probed; color=c[:accent], strokecolor=c[:canvas], strokewidth=1.5, markersize=10,
        inspectable=false), 0, 0, 10)
    translate!(text!(ax, lift(p -> [(string(k), q) for (k, q) in enumerate(p)], probed); color=c[:accent],
        fontsize=13, font=font(:bold), offset=(6, 4), align=(:left, :bottom), inspectable=false), 0, 0, 10)
    probe_count = Observable(0); reaction_count = Observable(0)
    top = a.phase in (:failed, :error) ? 48 : 8                          # below the banner of the analysis page
    probe_cells = table!(ui, lift(q -> Point2f(q.origin[1] + 8, q.origin[2] + q.widths[2] - top), frame),
        probe_count, [(20, :left), (56, :right), (90, :right), (90, :right), (96, :right)], PROBES)
    # below the values at the nodes, or beside them if there is no room
    reaction_cells = table!(ui, lift(frame, probe_count, reaction_count) do q, n, k
        below = n > 0 ? 26 * (n + 1) + 14 : 0; x, y = q.origin; w, h = q.widths
        below + 26 * (k + 1) + 6 <= h - top ? Point2f(x + 8, y + h - top - below) : Point2f(x + 388, y + h - top)
    end, reaction_count, [(140, :left), (96, :right), (96, :right)], REACTIONS + 1)

    vp = ax.scene.viewport; lim = ax.finallimits
    marks = lift((l, v, x) -> clip_strokes(mesh_symbols(places, to_pixels(l, v), m.X, x), v), lim, vp, nodes)
    line!(ui, marks; colour=:outline, width=1.5, z=20, joinstyle=:round, linecap=:round)
    scale = lift(lim, vp) do l, v
        L = nice_length(90 * l.widths[1] / v.widths[1]); L, L * v.widths[1] / l.widths[1]
    end
    line!(ui, lift((s, v) -> (x = v.origin[1] + 10; y = v.origin[2] + 10; Point2f[(x, y + 5), (x, y),
        (x + s[2], y), (x + s[2], y + 5)]), scale, vp); colour=:muted, width=1.2, z=20)
    text_in!(ui, lift((s, v) -> Rect2f(v.origin[1] + 10, v.origin[2] + 12, s[2], 16), scale, vp),
        lift(s -> short_number(s[1]), scale); size=12, colour=:muted, align=:center, z=20)

    bar = part(ui, card, (x, y, w, h) -> (H = min(310, h - CARDBAR - 38 - 70);
        (x + w - 84, y + 34 + (h - CARDBAR - 34 - H) / 2 - 8, 14, H)))
    cb = own!(ui, Colorbar(ui.fig; bbox=bar, colormap=cmap, limits=crange, lowclip=lift((m, k) -> k in (4, 7) ||
        modal(a) ? RGBAf(0, 0, 0, 0) : first(m), cmap, comp), highclip=lift(last, cmap),
        ticklabelfont=font(:regular),
                           ticklabelsize=12, ticklabelcolor=c[:muted], tickcolor=c[:strong], spinewidth=0,
                               ticksize=5, vertical=true, flipaxis=true, size=14))
    title = part(ui, bar, (x, y, w, h) -> (x - 6, y + h + 20, 96, 18))
    ttl = text_in!(ui, title, lift(k -> modal(a) ? MODE_LABEL : QUANTITIES[k], comp); weight=:bold,
        colour=:text)
    shows(v) = (cb.blockscene.visible[] = v; ttl.visible = v)
    if a.range == 3 && !modal(a)
        for (k, f) in ((2, (x, y, w, h) -> (x - 6, y + h + 12, 78, 28)),
            (1, (x, y, w, h) -> (x - 6, y - 40, 78, 28)))
            field!(ui, part(ui, bar, f), Observable(show_number(a.typed[k]; digits=3)); tip=k == 1 ?
                "Value of the lowest colour" : "Value of the highest colour") do s
                v = parse_number(s)
                (v === nothing || (k == 1 ? v >= a.typed[2] : v <= a.typed[1])) && return false
                a.typed = k == 1 ? (v, a.typed[2]) : (a.typed[1], v); update_body!(a); true
            end
        end
        ttl.visible = false
    end
    under = Observable(""); extremes = Observable("")
    text_in!(ui, foot, under; size=12, pad=12)
    text_in!(ui, foot, extremes; size=12, colour=:muted, align=:right, pad=12)

    own!(ui, on(k -> (a.component = k; unsigned(a) && a.range == 3 && (a.range = 1; a.rebuild = true);
        update_body!(a)), comp))
    own!(ui, on(rng) do k
        k == 3 && (a.typed = Float64.(crange[])); old = a.range; a.range = k
        (k == 3) == (old == 3) ? update_body!(a) : (a.rebuild = true)
    end)
    return (; ax, nodes, pts, vals, cmap, crange, under, extremes, lines_on, ghost_on, comp, moved, shows,
        edges, outline, values=Ref(Float64[]), probe_on, probed, probe_count, probe_cells, corners=Ref{Any}(nothing),
        base, bands_on, reactions_on, reaction_count, reaction_cells)
end

const PROBES = 6
const REACTIONS = 8

"A table in a box below the point `corner`: `columns` are (width, alignment); the box holds the heading and `count` rows"
function table!(ui, corner, count, columns, rows)
    r = lift((p, n) -> (h = 26 * (n + 1) + 6; Rect2f(p[1], p[2] - h, 20 + sum(first, columns), h)), corner, count)
    b = box!(ui, r; fill=:surface, stroke=:hairline, radius=6, z=25)
    own!(ui, on(n -> (b.visible = n > 0), count; update=true))
    return map(0:rows) do i
        map(enumerate(columns)) do (j, (w, align))
            x = 10 + sum(first, columns[1:j-1]; init=0); t = Observable("")
            text_in!(ui, lift(q -> Rect2f(q.origin[1] + x, q.origin[2] + q.widths[2] - 3 - 26 * (i + 1), w, 26), r), t;
                size=12, weight=i == 0 ? :medium : :regular, colour=i == 0 ? :muted : :text, align=align, z=26)
            t
        end
    end
end

fill_row!(row, texts) = for (t, s) in zip(row, texts); t[] == s || (t[] = s); end

function bands!(a::App)
    a.bands = !a.bands; a.view.body.bands_on[] = a.bands; update_body!(a)
end

function reactions!(a::App)
    modal(a) && return
    a.reacting = !a.reacting; a.view.body.reactions_on[] = a.reacting; update_reactions!(a)
end

"Sums of the reactions on each constraint and of the loads, at the step in view; none while the analysis runs"
function update_reactions!(a::App)
    v = a.view.body
    if !a.reacting || a.modal || !solved(a) || running(a)
        foreach(row -> fill_row!(row, ("", "", "")), v.reaction_cells); v.reaction_count[] = 0; return
    end
    s = a.stations[a.at]
    r = P.reactions(a.problem, a.model, station_U(a, s), station_load(a, s); linear=a.linear)
    big = maximum(x -> isnan(x) ? 0.0 : abs(x), Iterators.flatten((x, y) for (_, x, y) in r); init=0.0)
    number(x) = isnan(x) ? "" : show_number(abs(x) < 1e-9big ? 0.0 : x)
    r = length(r) > REACTIONS + 1 ? [r[1:REACTIONS]; r[end:end]] : r
    fill_row!(v.reaction_cells[1], ("Reactions", "RF1", "RF2"))
    for (k, row) in enumerate(v.reaction_cells[2:end])
        fill_row!(row, k <= length(r) ? (k == length(r) ? "Sum of the loads" : r[k][1], number(r[k][2]),
            number(r[k][3])) : ("", "", ""))
    end
    v.reaction_count[] = length(r)
end

"Points of the stress map at each node, one for each element around it"
function node_points(a::App)
    pts = [Int[] for _ in axes(a.model.mesh.X, 2)]
    for (el, c, o) in zip(a.model.els, a.smap.cells, a.smap.offset), (k, i) in enumerate(el.nodes)
        j = findfirst(q -> c.W[k, q] == 1, axes(c.W, 2)); j === nothing || push!(pts[i], o + j)
    end
    return pts
end

function probe!(a::App, on::Bool)
    a.probing = on; a.view.body.probe_on[] = on
    on || (empty!(a.probes); update_probes!(a))
end

"Adds the node nearest to the pixel p, or removes it if it is there already; false if no node is near"
function probe_at!(a::App, p)
    v = a.view.body; vp = v.ax.scene.viewport[]; l = v.ax.finallimits[]; x = v.nodes[]
    q = l.origin .+ (p .- vp.origin) ./ vp.widths .* l.widths
    d, i = findmin(k -> hypot(x[1, k] - q[1], x[2, k] - q[2]), axes(x, 2))
    d * vp.widths[1] / l.widths[1] > 16 && return false
    k = findfirst(==(i), a.probes)
    k === nothing ? (push!(a.probes, i); length(a.probes) > PROBES && popfirst!(a.probes)) : deleteat!(a.probes, k)
    update_probes!(a)
    return true
end

"The displacements of the probed nodes, and the mean of the coloured quantity on the elements around each of them"
function update_probes!(a::App)
    v = a.view.body; n = length(a.probes); x = v.nodes[]; U = station_U(a, a.stations[a.at]); vals = v.values[]
    v.probed[] = [Point2f(x[1, i], x[2, i]) for i in a.probes]
    n > 0 && !isempty(vals) && v.corners[] === nothing && (v.corners[] = node_points(a))
    head = ("", "Node", "U1", "U2", quantity_name(a))
    for (r, row) in enumerate(v.probe_cells)
        i = r == 1 || r - 1 > n ? 0 : a.probes[r-1]
        fill_row!(row, r == 1 && n > 0 ? head : i == 0 ? ("", "", "", "", "") : (string(r - 1), string(i),
            show_number(U[2i-1]), show_number(U[2i]), isempty(vals) ? "" :
            show_number(sum(vals[v.corners[][i]]) / length(v.corners[][i]))))
    end
    v.probe_count[] = n
end

to_points(A) = [Point2f(A[1, i], A[2, i]) for i in axes(A, 2)]

function update_body!(a::App)
    v = a.view.body; c = a.ui.colours; s = a.stations[a.at]; U = station_U(a, s); f = a.linear ? a.factor : 1.0
    v.nodes[] = a.model.mesh.X + f * reshape(U, 2, :)
    v.pts[] = to_points(P.map_points(a.smap, a.model, U, f))
    v.moved[] = solved(a)
    if solved(a) && a.modal
        x = mode_displacement(a, U)
        v.values[] = x
        v.vals[] = Float32.(x)
        v.cmap[], _ = stress_colours(false, 0.0, 1.0)
        v.crange[] = (0.0, 1.0)
        v.extremes[] = "relative to the largest displacement"
    elseif solved(a)
        x = station_values(a, s); v.values[] = x
        cm, r = stress_colours(!unsigned(a), stress_range(a, x)...)
        r[1] < r[2] || (r = (r[1], r[1] + max(abs(r[1]), 1e-12)))
        a.range == 3 && (r = a.typed; cm = unsigned(a) ? cm : stress_colours(true, r...)[1])
        v.vals[] = Float32.(x); v.cmap[] = cm; v.crange[] = r
        v.extremes[] = "min $(show_number(minimum(x)))   max $(show_number(maximum(x)))"
    end
    a.bands && (v.cmap[] = banded(v.cmap[]))
    v.shows(solved(a))
    update_probes!(a); update_reactions!(a)
    haskey(a.view, :pointer) && (a.view.pointer[] = Point2f(NaN))
end

function fit_body!(a::App)
    lo, hi = body_region(a)
    w = max.(hi - lo, 1e-3 * maximum(hi - lo))
    pad = 0.07 * maximum(w)
    v = a.view.body
    limits!(v.ax, lo[1] - pad, hi[1] + pad, lo[2] - pad, hi[2] + pad)
    automatic_lines!(a)
end

function automatic_lines!(a::App)
    v = a.view.body; m = a.model.mesh
    thick = 2sum(P.polygon_area(m.X[:, e]) for e in m.elems) / sum(norm(m.X[:, i] - m.X[:, j]) for (i,
        j) in P.boundary_edges(m))
    v.outline.linewidth = thick * v.ax.scene.viewport[].widths[1] / v.ax.finallimits[].widths[1] < 14 ? 0.6 :
        1.6
    a.meshlines === nothing || (v.lines_on[] = a.meshlines; return)
    px = v.ax.scene.viewport[].widths[1] / v.ax.finallimits[].widths[1]; X = a.model.mesh.X
    v.lines_on[] = px * sum(norm(X[:, i] - X[:, j]) for (i, j) in v.edges) / length(v.edges) > 10
end

function read_pointer!(a::App, p)
    v = a.view.body; vp = v.ax.scene.viewport[]
    if !all(vp.origin .<= p .<= vp.origin .+ vp.widths) || a.ui.hover !== nothing; v.under[] = ""; return; end
    l = v.ax.finallimits[]; q = Point2f(l.origin .+ (p .- vp.origin) ./ vp.widths .* l.widths)
    t = "x $(show_number(q[1]))   y $(show_number(q[2]))"
    if solved(a)
        X = v.pts[]; T = a.smap.triangles
        for k in axes(T, 2)
            A, B, C = X[T[1, k]], X[T[2, k]], X[T[3, k]]
            d = (B[1] - A[1]) * (C[2] - A[2]) - (B[2] - A[2]) * (C[1] - A[1])
            d == 0 && continue
            r = ((q[1] - A[1]) * (C[2] - A[2]) - (q[2] - A[2]) * (C[1] - A[1])) / d
            s = ((B[1] - A[1]) * (q[2] - A[2]) - (B[2] - A[2]) * (q[1] - A[1])) / d
            (r < 0 || s < 0 || r + s > 1) && continue
            x = v.values[]
            t *= "   $(quantity_name(a)) $(show_number((1 - r - s) *
                x[T[1, k]] + r * x[T[2, k]] + s * x[T[3, k]]))"
            break
        end
    end
    v.under[] = t
end
