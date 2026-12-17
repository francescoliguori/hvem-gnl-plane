# The equilibrium curve: current path, kept curves, reference curves, table of the values.

function parse_number(s)
    v = tryparse(Float64, replace(strip(s), "−" => "-", "," => ".")); v !== nothing && isfinite(v) ? v : nothing
end

quantity_names(a::App) = ["Load factor"; [o.name for o in a.problem.outputs]]
series(k::Kept, name) = name == "Load factor" ? k.load_factor : k.outputs[name]
series(r::P.Reference, name) = name == "Load factor" ? r.load_factor : get(r.values, name, nothing)
current_series(a::App, q) = [station_value(a, s, q) for s in a.stations]

function value_at(levels::Vector{P.LoadLevel}, name, λ)
    k = findfirst(l -> l.load_factor == λ, levels)
    return k === nothing ? NaN : get(levels[k].outputs, name, NaN)
end
function value_at(r::P.Reference, name, λ)
    y = get(r.values, name, nothing); x = r.load_factor
    (y === nothing || !issorted(x) || !(x[1] <= λ <= x[end])) && return NaN
    k = clamp(searchsortedlast(x, λ), 1, length(x) - 1)
    return y[k] + (λ - x[k]) / (x[k+1] - x[k]) * (y[k+1] - y[k])
end

const KEPT_STYLE = ((:kept1, :dash), (:kept2, :dot), (:kept3, :dashdot))
const ROW = 26

shown_kept(a::App) = solved(a) && !running(a) ? filter(k -> k.name != curve_name(a), a.kept) : a.kept
references(a::App) = a.linear ? P.Reference[] : filter(r -> !isempty(r.load_factor), a.problem.references)
table_height(a::App) = solved(a) && !running(a) && !a.linear ?
    40 + ROW * (1 + length(shown_kept(a)) + length(references(a))) : isempty(a.kept) ? 0 :
    40 + ROW * length(a.kept)

function curve_card!(a::App, card)
    modal(a) && return modes_card!(a, card)
    ui = a.ui
    c = ui.colours
    names = quantity_names(a)
    qy, qx = a.quantities
    narrow = ui.size[][1] < 1280 && !a.stacked
    box!(ui, card; fill=:canvas, stroke=:hairline, radius=8, z=UNDER)
    head = part(ui, card, (x, y, w, h) -> (x, y + h - CARDBAR, w, CARDBAR))
    line!(ui, lift(q -> [Point2f(q.origin[1] + 1, q.origin[2] + 0.5), Point2f(q.origin[1] + q.widths[1] - 1,
        q.origin[2] + 0.5)], head))
    at(x, w; right=false) = part(ui, head, (X, Y, W, H) -> (right ? X + W - x - w : X + x, Y + 8, w, 32))
    labels = Any[pretty(n) for n in names]
    wide = a.stacked ? 170 : narrow ? 112 : 124
    wx = narrow ? 92 : a.stacked ? 170 : 108
    iy = Observable(qy + 1); ix = Observable(qx + 1)
    dropdown!(ui, at(8, wide), Observable(labels), iy; tip="Quantity of the vertical axis")
    text_in!(ui, at(8 + wide, 60), "against"; align=:center, colour=:muted)
    dropdown!(ui, at(8 + wide + 60, wx), Observable(labels), ix; tip="Quantity of the horizontal axis")
    own!(ui, onany((y, x) -> (a.quantities = (y - 1, x - 1); a.rebuild = true), iy, ix)...)
    button!(() -> keep_curve!(a), ui, at(44, narrow ? 32 : 76; right=true); label=narrow ? "" : "Keep",
        icon=:keep, iconsize=18,
            enabled=Observable(solved(a) && !running(a) && !a.linear),
                tip="Keep this curve to compare it with the next ones, at most three (K)")
    button!(() -> fit_curve!(a), ui, at(8, 32; right=true); icon=:fit, tip="Fit to the window (double click)")

    T = table_height(a); away = a.stacked ? 210 : 118
    frame = part(ui, card, (x, y, w, h) -> (x + 60, y + T + 48, w - 60 - 22, h - CARDBAR - T - 48 - 18))
    ax = own!(ui, Axis(ui.fig; bbox=frame, backgroundcolor=c[:canvas], panbutton=Mouse.left,
        xlabel=labels[qx+1], ylabel=labels[qy+1],
                       xgridcolor=c[:grid], ygridcolor=c[:grid], topspinevisible=false, rightspinevisible=false,
                           leftspinecolor=c[:strong], bottomspinecolor=c[:strong],
                       xticksvisible=false, yticksvisible=false, xticklabelcolor=c[:muted],
                           yticklabelcolor=c[:muted], xlabelcolor=c[:text2], ylabelcolor=c[:text2],
                       xticklabelsize=12, yticklabelsize=12, xlabelsize=13, ylabelsize=13,
                           xticklabelfont=font(:regular), yticklabelfont=font(:regular),
                       xlabelfont=font(:medium), ylabelfont=font(:medium), yticklabelspace=34.0,
                           xticks=WilkinsonTicks(6; k_min=4), yticks=WilkinsonTicks(6; k_min=4)))
    for k in (:rectanglezoom, :limitreset); deregister_interaction!(ax, k); end
    middle_pan!(ax)

    for (k, st) in zip(shown_kept(a), KEPT_STYLE)
        lines!(ax, Point2f.(series(k, names[qx+1]), series(k, names[qy+1])); color=c[st[1]], linestyle=st[2],
            linewidth=2, inspectable=false)
    end
    for r in references(a)
        x, y = series(r, names[qx+1]), series(r, names[qy+1])
        x === nothing || y === nothing || scatter!(ax, Point2f.(x, y); color=:transparent,
            strokecolor=c[:text2], strokewidth=1.3, markersize=8, inspectable=false)
    end
    pts = Observable(Point2f[(0, 0)])
    now = Observable(Point2f[(0, 0)])
    guide = Observable(Point2f[(0, 0), (0, 0)])
    lines!(ax, guide; color=c[:accent], linestyle=:dot, linewidth=1.3, inspectable=false)
    lines!(ax, pts; color=c[:accent], linewidth=2.4, inspectable=false)
    dots = scatter!(ax, pts; color=c[:accent], markersize=6, inspectable=false)
    if solved(a) && !running(a)
        lev = [Point2f(station_value(a, s, qx), station_value(a, s, qy)) for s in a.stations if s.level > 0]
        isempty(lev) || scatter!(ax, lev; marker=:diamond, color=c[:canvas], strokecolor=c[:accent],
            strokewidth=1.5, markersize=10, inspectable=false)
        for i in P.limit_points(a.load_factor)
            s = Station(i, 0)
            p = Point2f(station_value(a, s, qx), station_value(a, s, qy))
            top = a.load_factor[i] > a.load_factor[i-1]
            scatter!(ax, p; marker=top ? :dtriangle : :utriangle, color=c[:text2], markersize=10,
                marker_offset=Vec2f(0, top ? 10 : -10), inspectable=false)
            text!(ax, p; text="limit point, $(show_number(a.load_factor[i]))", font=font(:medium), fontsize=12,
                color=c[:text2], align=(:center, top ? :bottom : :top),
                  offset=(0, top ? 18 : -18), inspectable=false)
        end
    end
    critical_line!(a, ax)
    mark = scatter!(ax, now; color=c[:canvas], strokecolor=c[:accent], strokewidth=2.5, markersize=14,
        inspectable=false)
    dot = scatter!(ax, now; color=c[:accent], markersize=5, inspectable=false)
    mark.visible = dot.visible = solved(a) || running(a)
    hint = text_in!(ui, frame, "Press Run to follow the equilibrium path"; colour=:faint, align=:center, z=20)
    hint.visible = !solved(a) && !running(a)

    value = Observable(Any["" for _ in 1:8]); title = Observable{Any}("")
    if T > 0
        line!(ui, lift(q -> [Point2f(q.origin[1] + 1, q.origin[2] + T + 0.5),
            Point2f(q.origin[1] + q.widths[1] - 1, q.origin[2] + T + 0.5)], card))
        row(k) = part(ui, card, (x, y, w, h) -> (x + 14, y + T - 32 - ROW * k, w - 28, ROW))
        text_in!(ui, row(0), "Curves"; weight=:bold, size=12, colour=:muted)
        text_in!(ui, part(ui, row(0), (x, y, w, h) -> (x, y, w - away, h)), "dof"; weight=:bold, size=12,
            colour=:muted, align=:right)
        text_in!(ui, part(ui, row(0), (x, y, w, h) -> (x, y, w - 30, h)), title; weight=:bold, size=12,
            colour=:muted, align=:right)
        n = 0
        function entry(name, dof, colour, style, bold, remove)
            n += 1; q = row(n); k = n
            if style === :circles
                own!(ui, scatter!(ui.scene, lift(r -> [Point2f(r.origin[1] + t,
                    r.origin[2] + ROW / 2) for t in (5, 14, 23)], q); color=:transparent, strokecolor=c[colour],
                    strokewidth=1.3, markersize=8, inspectable=false))
            else
                line!(ui, lift(r -> [Point2f(r.origin[1], r.origin[2] + ROW / 2), Point2f(r.origin[1] + 28,
                    r.origin[2] + ROW / 2)], q); colour=colour, width=2.4, linestyle=style)
            end
            text_in!(ui, q, lift(r -> fit_text(name, r.widths[1] - 38 - away - 46, 13), q); pad=38,
                weight=bold ? :medium : :regular, colour=bold ? :text : :text2)
            dof > 0 && text_in!(ui, part(ui, q, (x, y, w, h) -> (x, y, w - away, h)), string(dof); align=:right)
            text_in!(ui, part(ui, q, (x, y, w, h) -> (x, y, w - 30, h)), lift(v -> v[k], value); align=:right,
                weight=bold ? :bold : :regular, colour=bold ? :text : :text2)
            remove === nothing || button!(remove, ui, part(ui, q, (x, y, w, h) -> (x + w - 22, y + 2, 22, 22));
                icon=:close, iconsize=16, tip="Remove this curve")
        end
        solved(a) && !running(a) && !a.linear && entry(curve_name(a), a.model.nd, :accent, :solid, true,
            nothing)
        for (k, st) in zip(shown_kept(a), KEPT_STYLE)
            entry(k.name, k.dof, st[1], st[2], false, () -> (filter!(x -> x !== k, a.kept); a.rebuild = true))
        end
        solved(a) && !running(a) && !a.linear && for r in references(a); entry(r.name, 0, :text2, :circles,
            false, nothing); end
    end
    return (; ax, pts, now, guide, hint, value, title, dots)
end

table_output(a::App) = (q = a.quantities[2] > 0 ? a.quantities[2] : a.quantities[1]; q == 0 ? 1 : q)

function update_curve!(a::App; path=true)
    v = a.view.curve; qy, qx = a.quantities
    modal(a) && (v.now[] = a.at; return)
    path && (v.pts[] = Point2f.(current_series(a, qx), current_series(a, qy)))
    s = a.stations[a.at]; p = Point2f(station_value(a, s, qx), station_value(a, s, qy))
    v.dots.visible = (solved(a) || running(a)) && length(a.stations) <= 60
    v.now[] = [p]; l = v.ax.finallimits[]
    v.guide[] = solved(a) ? [Point2f(l.origin[1], p[2]), p, Point2f(p[1], l.origin[2])] : [p, p]
    (table_height(a) == 0 || isempty(a.problem.outputs)) && return
    λ = s.level > 0 ? station_load(a, s) : a.settings.max_load_factor
    name = a.problem.outputs[table_output(a)].name
    main = !running(a) && solved(a) && !a.linear
    x = Float64[]
    if main && isempty(a.levels) && qx > 0
        v0 = abs(station_value(a, s, qx)); name = a.problem.outputs[qx].name; push!(x, station_load(a, s))
        append!(x, load_at(k.load_factor, k.outputs[name], v0) for k in shown_kept(a))
        append!(x, (y = series(r, name); y === nothing ? NaN : load_at(r.load_factor, y,
            v0)) for r in references(a))
        v.value[] = Any[[show_number(t) for t in x]; ["" for _ in length(x)+1:8]]
        v.title[] = "load at $(show_number(v0; digits=2))"
        return
    end
    main && push!(x, s.level > 0 || !isempty(a.levels) && a.levels[end].load_factor == λ ?
        value_at(a.levels, name, λ) : NaN)
    append!(x, value_at(k.levels, name, λ) for k in shown_kept(a))
    main && append!(x, value_at(r, name, λ) for r in references(a))
    v.value[] = Any[[show_number(t) for t in x]; ["" for _ in length(x)+1:8]]
    n = pretty(name)
    v.title[] = n isa AbstractString ? "$(fit_text(n, a.stacked ? 130 : 40, 12)) at $(short_number(λ))" :
        rich(n, " at $(short_number(λ))")
end

function load_at(λ, y, v)
    k = findfirst(>=(v), abs.(y)); (k === nothing || k == 1) && return k == 1 ? λ[1] : NaN
    p, q = abs(y[k-1]), abs(y[k]); return λ[k-1] + (λ[k] - λ[k-1]) * (v - p) / (q - p)
end

function fit_curve!(a::App)
    modal(a) && return
    v = a.view.curve; names = quantity_names(a); s = a.settings
    function limits(q)
        x = [0.0; filter(isfinite, current_series(a, q))]
        for k in a.kept; append!(x, series(k, names[q+1])); end
        for r in references(a)
            y = series(r, names[q+1])
            (y === nothing || !solved(a)) || append!(x, filter(isfinite, y))
        end
        if running(a) || !solved(a)
            q == 0 && push!(x, s.max_load_factor)
            q > 0 && names[q+1] == s.stop_output && push!(x, s.stop_value * sign(x[end] == 0 ? 1 : x[end]))
        end
        lo, hi = extrema(x); hi == lo && (hi = lo + 1)
        y = current_series(a, q); back = q > 0 && length(y) > 3 && abs(y[end]) < 0.03max(abs(lo), abs(hi))
        return lo == 0 ? (back ? -0.06hi : 0.0) : lo - 0.06(hi - lo), hi == 0 ? 0.0 : hi + 0.08(hi - lo)
    end
    xlims!(v.ax, limits(a.quantities[2])...); ylims!(v.ax, limits(a.quantities[1])...)
    update_curve!(a; path=false)
end

function follow_curve!(a::App)
    l = a.view.curve.ax.finallimits[]; p = a.view.curve.now[][1]
    all(l.origin .<= p .<= l.origin .+ l.widths) && return
    lo = min.(l.origin, p .- 0.3 .* l.widths .* (p .< l.origin))
    hi = max.(l.origin .+ l.widths, p .+ 0.3 .* l.widths .* (p .> l.origin .+ l.widths))
    limits!(a.view.curve.ax, lo[1], hi[1], lo[2], hi[2])
end

function nearest_station(a::App, p)
    v = a.view.curve; f = to_pixels(v.ax.finallimits[], v.ax.scene.viewport[])
    d = [norm(f(q) - p) for q in v.pts[]]; k = argmin(d)
    return d[k] < 40 ? k : nothing
end
