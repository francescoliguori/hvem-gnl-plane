# Buckling analysis: critical load factors, gallery of the modes, controls of the mode in view.
# The modes are kept as the configurations of a linear analysis: `a.U[k+1]` is the mode k and `a.load_factor[k+1]` its load.

modal(a::App) = solved(a) || running(a) ? a.modal : a.settings.type == :buckling

const MODE_LABEL = "|u|"

function mode_displacement(a::App, U)
    d = P.map_points(a.smap, a.model, U) - P.map_points(a.smap, a.model, zero(U)); u = reshape(U, 2, :)
    return [hypot(d[1, i], d[2, i]) for i in axes(d, 2)] ./ maximum(hypot(u[1, i], u[2, i]) for i in axes(u, 2))
end

function finish_buckling!(a::App, b)
    n = length(b.load_factor)
    a.load_factor = [0.0; b.load_factor]
    a.U = [[zeros(a.model.nd)]; [b.modes[:, k] for k in 1:n]]
    a.stations = [Station(k + 1, 0) for k in 1:n]
    a.levels = []
    a.at = 1
    a.phase = :done
    a.message = "First critical load factor $(show_number(b.load_factor[1]; digits=5))"
    n < a.settings.modes && (a.message *= "; no other positive ones were found")
    a.message *= "; time of the analysis " * duration(a.seconds)
    a.critical = (a.meshnumber, a.model.measure, b.load_factor[1])
    a.factor = automatic_factor(a)
    a.limits = nothing
    a.rebuild = true
end

function known_critical(a::App)
    c = a.critical; (c === nothing || a.linear && solved(a)) && return nothing
    return c[1] == a.meshnumber && c[2] == (solved(a) || running(a) ? a.model.measure : a.settings.measure) ?
        c[3] : nothing
end

function critical_line!(a::App, ax)
    λ = known_critical(a); qy, qx = a.quantities; (λ === nothing || (qy == 0) == (qx == 0)) && return
    c = a.ui.colours
    (qy == 0 ? hlines! : vlines!)(ax, [λ]; color=c[:text2], linestyle=:dash, linewidth=1.2, inspectable=false)
    at = lift(l -> qy == 0 ? Point2f(l.origin[1] + l.widths[1], λ) : Point2f(λ, l.origin[2] + l.widths[2]),
        ax.finallimits)
    text!(ax, at; text="critical load factor $(show_number(λ))", font=font(:medium), fontsize=12,
        color=c[:text2], align=(:right, qy == 0 ? :top : :bottom),
          rotation=qy == 0 ? 0.0 : π / 2, offset=qy == 0 ? (-6, -16) : (-3, -6), inspectable=false)
end

function modes_card!(a::App, card)
    ui = a.ui; c = ui.colours; n = solved(a) ? length(a.stations) : 0; s = a.settings; now = Observable(a.at)
    box!(ui, card; fill=:canvas, stroke=:hairline, radius=8, z=UNDER)
    head = part(ui, card, (x, y, w, h) -> (x, y + h - CARDBAR, w, CARDBAR))
    line!(ui, lift(q -> [Point2f(q.origin[1] + 1, q.origin[2] + 0.5), Point2f(q.origin[1] + q.widths[1] - 1,
        q.origin[2] + 0.5)], head))
    text_in!(ui, head, "Critical load factors"; size=15, weight=:bold, colour=:text, pad=16)
    if n == 0
        text_in!(ui, card, running(a) ? "Calculating the critical load factors" :
            "Press Run to calculate the critical load factors"; colour=:faint, align=:center)
        return (; ax=nothing, now)
    end
    refs = filter(r -> isfinite(r.critical), a.problem.references)
    rows = n + 1 + (isempty(refs) ? 0 : length(refs) + 1)
    left = a.stacked ? part(ui, card, (x, y, w, h) -> (x, y, round(0.46w), h)) : card
    row(k) = part(ui, left, (x, y, w, h) -> (r = min(26, (h - CARDBAR - 70) / rows);
        (x + 10, y + h - CARDBAR - 8 - r * k, w - 20, r)))
    column(q, right) = part(ui, q, (x, y, w, h) -> (x, y, w - right, h))
    function line_of(k, t, value, other; weight=:regular, colour=:text2, size=13)
        q = row(k); text_in!(ui, q, t; pad=8, size=size, weight=weight, colour=colour)
        text_in!(ui, column(q, 106), value; align=:right, size=size, weight=weight, colour=colour)
        text_in!(ui, column(q, 8), other; align=:right, size=size, weight=weight, colour=colour)
    end
    λ = a.load_factor[2:end]
    line_of(1, "Mode", "load factor", "over the first"; weight=:bold, colour=:muted, size=12)
    for k in 1:n
        q = row(k + 1); w = widget!(ui, q; click=_ -> go!(a, k), tip="Show the mode $k")
        back = box!(ui, q; fill=:soft, radius=5, z=UNDER + 1)
        own!(ui, onany((i, h) -> (back.visible = i == k || h), now, w.hovered; update=true)...)
        line_of(k + 1, string(k), show_number(λ[k]; digits=5), short_number(round(λ[k] / λ[1]; sigdigits=4));
            colour=:text)
    end
    if !isempty(refs)
        line_of(n + 2, "Reference, mode 1", "", "difference"; weight=:bold, colour=:muted, size=12)
        for (k, r) in enumerate(refs)
            e = 100 * (λ[1] / r.critical - 1); t = string(round(abs(e); digits=2))
            line_of(n + 2 + k, r.name, show_number(r.critical; digits=5), (e < 0 ? "−" : "+") * t * " %")
        end
    end
    words = (s.type == :buckling && s.quadratic ? "Linear path, with the displacements before buckling." :
        "Linear path; the displacements before buckling are neglected.") *
            (any(l -> any(!iszero, l.imperfection), a.problem.loads) ? " The imperfection is left out." : "")
    foot = part(ui, left, (x, y, w, h) -> (x + 18, y + 10, w - 36, 36))
    text_in!(ui, foot, lift(q -> wrap_text(words, q.widths[1], 12; most=2), foot); size=12, colour=:muted,
        top=true)
    top(h) = CARDBAR + 8 + min(26, (h - CARDBAR - 70) / rows) * rows + 14
    gallery = a.stacked ? part(ui, card, (x, y, w, h) -> (x + round(0.46w), y + 8, w - round(0.46w) - 10,
        h - CARDBAR - 16)) : part(ui, card, (x, y, w, h) -> (x + 10, y + 54, w - 20, h - top(h) - 54))
    mode_gallery!(a, gallery, now)
    return (; ax=nothing, now)
end

function mode_gallery!(a::App, r, now)
    ui = a.ui
    c = ui.colours
    m = a.model.mesh
    loops = P.boundary_loops(m)
    n = length(a.stations)
    L = maximum(maximum(m.X, dims=2) - minimum(m.X, dims=2))
    shapes = [(u = reshape(a.U[k+1], 2, :); m.X + 0.12L / maximum(abs, u) * sign(a.factor) * u) for k in 1:n]
    lo = vec(minimum(reduce(hcat, shapes), dims=2))
    hi = vec(maximum(reduce(hcat, shapes), dims=2))
    tall = (hi[2] - lo[2]) / (hi[1] - lo[1])
    function split(q)
        size_(k) = min((q[1] / k - 12) / (hi[1] - lo[1]), (q[2] / cld(n, k) - 34) / (hi[2] - lo[2]))
        k = argmax(size_, 1:n); return k, cld(n, k), size_(k)
    end
    for k in 1:n
        cell = part(ui, r, (x, y, W, H) -> begin
            nc, nr, _ = split((W, H)); i, j = (k - 1) % nc, (k - 1) ÷ nc; w, h = W / nc, H / nr
            (x + i * w + 2, y + H - (j + 1) * h + 2, w - 4, h - 4)
        end)
        w = widget!(ui, cell; click=_ -> go!(a, k), tip="Show the mode $k")
        back = box!(ui, cell; fill=:soft, radius=5, z=UNDER + 1)
        own!(ui, onany((i, h) -> (back.visible = i == k || h), now, w.hovered; update=true)...)
        put(x) = lift(cell, r) do q, all_
            s = split(all_.widths)[3]
            o = q.origin .+ Vec2f(q.widths[1] / 2, (q.widths[2] + 22) / 2)
            mid = (lo + hi) / 2
            s > 0 ? [Point2f(o[1] + s * (p[1] - mid[1]), o[2] + s * (p[2] - mid[2])) for p in loop_points(loops,
                x)] : [GAPPT]
        end
        line!(ui, put(m.X); colour=:ghost, width=0.8, z=UNDER + 2)
        line!(ui, put(shapes[k]); colour=:accent, width=1.2, z=UNDER + 3)
        text_in!(ui, part(ui, cell, (x, y, w, h) -> (x, y + 2, w, 20)), string(k); size=12, weight=:medium,
            align=:center)
    end
end

function buckling_rows!(s::Side, free)
    a = s.a; ui = a.ui; st = a.settings
    text_in!(ui, put(s, 16, inner(s), 32), "Strain"); strain = Observable(findfirst(==(st.measure), STRAINS))
    dropdown!(ui, put(s, s.width - 16 - 164, 164, 32), Observable(STRAIN_NAMES), strain; enabled=free,
        tip="Strain measure, as in the nonlinear analysis")
    own!(ui, on(k -> (set!(a; measure=STRAINS[k], quadratic=a.settings.quadratic && STRAINS[k] != :biot);
        a.rebuild = true), strain))
    s.y += 38
    field_row!(s, "Number of modes", string(st.modes); enabled=free,
        tip="Critical load factors to calculate, starting from the smallest", check="must be from 1 to 10") do x
        v = tryparse(Int, x); (v === nothing || !(1 <= v <= 10)) && return false
        v == a.settings.modes || set!(a; modes=v); true
    end
    s.y += 4; text_in!(ui, put(s, 16, inner(s), 22), "Displacements before buckling"); s.y += 26
    kind = Observable(st.quadratic ? 2 : 1)
    segments!(ui, put(s, 16, inner(s), 32), ["Neglected", "Linear path"], kind; enabled=Observable(free[] &&
        st.measure != :biot),
              tips=["Linearised problem", "Quadratic problem, exact along the linear path with the Green–Lagrange measure; not available with Biot"])
    own!(ui, on(k -> set!(a; quadratic=k == 2), kind)); s.y += 42
end

function mode_bar!(a::App, left)
    ui = a.ui
    t = Observable(short_number(a.factor))
    refresh() = (t[] = short_number(a.factor); update_body!(a); fit_body!(a))
    button!(() -> go!(a, a.at - 1), ui, left(12); icon=:previous, style=:field,
        tip="Previous mode (left arrow)")
    button!(() -> go!(a, a.at + 1), ui, left(48); icon=:next, style=:field, tip="Next mode (right arrow)")
    text_in!(ui, left(100, 130), "Largest displacement")
    field!(ui, left(236, 90), t; tip="Largest displacement component of the mode in the drawing") do x
        v = parse_number(x); (v === nothing || v == 0) && return false
        a.factor = v; a.rebuild = true; true
    end
    button!(() -> (a.factor = automatic_factor(a); refresh()), ui, left(336, 88); label="Automatic",
        style=:field)
    button!(() -> (a.factor = -a.factor; a.rebuild = true), ui, left(432, 110); label="Opposite sign",
        style=:field, tip="The sign of a mode is arbitrary")
end

function write_modes(a::App, file)
    open(file, "w") do io
        println(io, "mode,critical load factor")
        for k in 1:length(a.stations); println(io, k, ",", a.load_factor[k+1]); end
    end
end
