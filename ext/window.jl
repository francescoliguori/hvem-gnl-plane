# The window: top bar, start page, settings, step bar, status bar, and the loop that keeps them up to date.

side_width(w) = w < 1280 ? 264 : 288
size_class(s) = (s[1] < 1280, s[2] < 800)

function build!(a::App)
    ui = a.ui; old = a.view
    keep = old === nothing || old.body === nothing || a.limits === nothing ? nothing : old.body.ax.finallimits[]
    old !== nothing && haskey(old, :ax) && old.page == a.page && (a.region = old.ax.finallimits[])
    old !== nothing && haskey(old, :ax) && old.page != a.page && (a.region = nothing)
    a.rebuild = false; a.clock[:build] = time(); clear!(ui); ui.scene.backgroundcolor[] = ui.colours[:bg]
    a.view = (; page=a.page, class=size_class(ui.size[]), body=nothing, ranges=Dict{Any,Any}(),
        show_status=() -> nothing)
    top_bar!(a)
    parts = a.page == :start ? start_page!(a) : a.page == :draw ? draw_page!(a) : a.page == :mesh ?
        mesh_page!(a) : analysis_page!(a)
    a.view = merge(a.view, parts, status_bar!(a))
    if a.page == :analysis
        update_body!(a); fit_curve!(a); update_curve!(a)
        keep === nothing ? fit_body!(a) : limits!(a.view.body.ax, keep)
        a.limits = :fitted; automatic_lines!(a)
    elseif a.page != :start
        a.region isa Rect ? limits!(a.view.ax, a.region) : fit_canvas!(a)
        a.page == :draw && (a.view.pointer[] = Point2f(events(ui.fig).mouseposition[]); update_sketch!(a);
            a.editing > 0 && value_field!(a))
        a.phase == :error && banner!(a, part(ui, page_card(a), (x, y, w, h) -> (x + 10, y + h - CARDBAR - 46,
            w - 20, 36)), a.message)
    end
    a.clock[:build] = 0.0
    return
end

function top_bar!(a::App)
    ui = a.ui
    box!(ui, area(ui, (w, h) -> (0, 0, w, TOPBAR)); fill=:panel, z=UNDER)
    line!(ui, lift(s -> [Point2f(0, s[2] - TOPBAR + 0.5), Point2f(s[1], s[2] - TOPBAR + 0.5)], ui.size))
    icon_in!(ui, area(ui, (w, h) -> (16, 12, 24, 24)), :logo; size=24, colour=ui.colours[:accent])
    text_in!(ui, area(ui, (w, h) -> (48, 0, 90, TOPBAR)), "PlaneHVEM"; size=15, weight=:bold, colour=:text)
    line!(ui, lift(s -> [Point2f(144.5, s[2] - 34), Point2f(144.5, s[2] - 14)], ui.size))
    free = Observable(!running(a))
    left(x, w) = area(ui, (W, H) -> (x, 8, w, 32))
    right(x) = area(ui, (W, H) -> (W - x - 32, 8, 32, 32))
    button!(() -> leave!(a, () -> (a.page = :start; a.rebuild = true)), ui, left(156, 106); label="Examples",
        icon=:examples, active=Observable(a.page == :start), enabled=free, tip="Choose an example")
    button!(() -> leave!(a, () -> new_drawing!(a)), ui, left(266, 74); label="New", icon=:new, enabled=free,
        tip="Draw a new problem (Ctrl+N)")
    button!(() -> open_dialog!(a), ui, left(344, 82); label="Open", icon=:open, enabled=free,
        tip="Open a problem from a JSON file (Ctrl+O)")
    button!(() -> save_dialog!(a), ui, left(430, 80); label="Save", icon=:save,
        enabled=Observable(a.page != :start), tip="Save the problem, with these settings, in a JSON file (Ctrl+S)")
    button!(() -> show_help!(a), ui, right(12); icon=:help, tip="Help: mouse and keyboard (F1)")
    button!(() -> switch_theme!(a), ui, right(48); icon=a.dark ? :sun : :moon, tip=a.dark ? "Light theme (T)" :
        "Dark theme (T)")
    a.page == :start || page_tabs!(a)
    if a.page == :analysis
        button!(() -> switch_layout!(a), ui, right(84); icon=a.stacked ? :side_by_side : :stacked,
            tip=a.stacked ? "Body and curve side by side (L)" : "Body above the curve (L)")
        q = area(ui, (W, H) -> (W - 248, 8, 122, 32))
        button!(() -> export_menu!(a, q[]), ui, q; label="Export", icon=:export, arrow=true, align=:left,
            enabled=Observable(solved(a) && !running(a)), tip="Pictures, curve, Julia commands (Ctrl+E)")
    end
end

function page_tabs!(a::App)
    ui = a.ui; c = ui.colours; x0(w) = max((w - 300) / 2, 524)
    for (k, (p, l, tip)) in enumerate(((:draw, "Draw", "Geometry, constraints, loads and material"),
        (:mesh, "Mesh", "Generate and choose the meshes"), (:analysis, "Analyse", "Analysis and results")))
        q = area(ui, (w, h) -> (x0(w) + 100(k - 1), 0, 100, TOPBAR)); on_ = a.page == p
        w = widget!(ui, q; click=_ -> go_page!(a, p), tip=tip, enabled=Observable(!running(a)))
        text_in!(ui, q, l; size=14, weight=:medium, align=:center,
            colour=lift(h -> c[on_ || h ? :text : running(a) ? :disabled : :muted], w.hovered))
        on_ && box!(ui, part(ui, q, (x, y, W, H) -> (x + 14, y, W - 28, 3)); fill=:accent)
    end
end

const STATE_COLOUR = Dict(:ready => :idle, :running => :accent, :done => :success, :stopped => :idle,
    :failed => :warning, :error => :danger)

function status_bar!(a::App)
    ui = a.ui; c = ui.colours; r = area(ui, (w, h) -> (0, h - STATUSBAR, w, STATUSBAR))
    box!(ui, r; fill=:panel, z=UNDER)
    line!(ui, lift(s -> [Point2f(0, STATUSBAR + 0.5), Point2f(s[1], STATUSBAR + 0.5)], ui.size))
    text = Observable("")
    colour = Observable(c[:idle])
    info = a.page == :start ? "version $(P.RELEASE)" :
        join(filter(!isempty, [basename(a.path), get(a.doc, "units", "") == "" ? "" :
        "units: " * a.doc["units"], a.dirty ? "not saved" : ""]), "   ")
    own!(ui, scatter!(ui.scene, lift(q -> [Point2f(q.origin[1] + 22, q.origin[2] + STATUSBAR / 2)], r);
        color=colour, markersize=9, inspectable=false))
    text_in!(ui, r, lift((t, q) -> fit_text(t, q.widths[1] - 60 - text_width(info, 12), 12), text, r); size=12,
        pad=34)
    text_in!(ui, r, info; size=12, colour=:muted, align=:right, pad=16)
    function show()
        tip = ui.tip[]
        wrong = haskey(a.view, :bad) && !isempty(a.view.bad)
        text[] = wrong ? a.message : tip != "" ? tip : a.stale && a.phase != :running ?
            "Settings changed: press Run to update" : a.phase == :running && !a.modal ? "Running: step $(length(a.U) - 1)" : a.message
        colour[] = c[wrong ? :danger : a.stale && a.phase != :running ? :warning : STATE_COLOUR[a.phase]]
    end
    watch!(show, ui, ui.tip; update=true)
    return (; show_status=show)
end

const CARDS = [("cook", "Cook's membrane", "Tapered panel bent by a vertical force."),
               ("shallow_arch", "Shallow arch", "Force at the crown: snap-through with two limit points."),
               ("strip_roll_up", "Roll-up of a cantilever", "A couple at the free end bends the strip into a full circle."),
               ("strip_axial_load", "Strip under an axial load",
                   "Compressed strip, followed far beyond the critical load."),
               ("strip_transverse_load", "Strip under a transverse load",
                   "Force at the free end, with very large rotations.")]

function start_page!(a::App)
    ui = a.ui; c = ui.colours; shapes = JSON.parsefile(P.resource("assets", "thumbnails.json"))
    margin(w) = max(24, (w - 1320) / 2); tall(w) = w < 1400 ? 262 : 300
    text_in!(ui, area(ui, (w, h) -> (margin(w), 74, 600, 40)), "Start from an example"; size=24, weight=:bold,
        colour=:text)
    text_in!(ui, area(ui, (w, h) -> (margin(w), 112, 800, 28)),
        "Choose one, then press Run. Every setting can be changed afterwards."; size=14, colour=:muted)
    version_notice!(a, margin)
    function place(k)
        i, j = (k - 1) % 3, (k - 1) ÷ 3
        return area(ui, (w, h) -> (m = margin(w); cw = (w - 2m - tall(w) - 60) / 3;
            ch = (h - 156 - STATUSBAR - 24 - 20) / 2; (m + i * (cw + 20) + (i == 2 ? tall(w) + 20 : 0),
            156 + j * (ch + 20), cw, ch)))
    end
    for (k, (file, title, text)) in enumerate(CARDS)
        q = place(k)
        w = widget!(ui, q; click=_ -> open_problem!(a, P.example(file)), tip="Open " * file * ".json")
        p = box!(ui, q; fill=:canvas, stroke=:hairline, radius=8)
        own!(ui, on(h -> (p.strokecolor = c[h ? :accent : :hairline]), w.hovered))
        line!(ui, lift(r -> [Point2f(r.origin[1] + 1, r.origin[2] + 84.5),
            Point2f(r.origin[1] + r.widths[1] - 1, r.origin[2] + 84.5)], q))
        picture!(ui, part(ui, q, (x, y, w, h) -> (x + 20, y + 100, w - 40, h - 116)), shapes[file])
        text_in!(ui, part(ui, q, (x, y, w, h) -> (x + 16, y + 48, w - 32, 24)), title; size=15, weight=:bold,
            colour=:text)
        text_in!(ui, part(ui, q, (x, y, w, h) -> (x + 16, y + 10, w - 32, 38)),
            lift(r -> wrap_text(text, r.widths[1] - 32, 13; most=2), q); colour=:muted, top=true)
        if k == 1
            b = part(ui, q, (x, y, w, h) -> (x + w - 92, y + 49, 78, 22)); box!(ui, b; fill=:soft, radius=11)
            text_in!(ui, b, "Start here"; size=12, weight=:medium, colour=:accent, align=:center)
        end
    end
    columns_card!(a, area(ui, (w, h) -> (m = margin(w); (m + 2 * ((w - 2m - tall(w) - 60) / 3 + 20), 156,
        tall(w), h - 156 - STATUSBAR - 24))), shapes)
    last_ = place(6)
    for (up, icon, title, text, tip, action) in ((true, :new, "Draw a new problem", "Draw it with the mouse.",
        "Start from an empty drawing (Ctrl+N)", () -> new_drawing!(a)),
                                                 (false, :open, "Open a file", "Your own, in a JSON file.",
                                                     "Open a problem from a JSON file (Ctrl+O)", () -> open_dialog!(a)))
        q = part(ui, last_, (x, y, w, h) -> (H = (h - 20) / 2; (x, up ? y + H + 20 : y, w, H)))
        w = widget!(ui, q; click=_ -> action(), tip=tip)
        box!(ui, q; fill=:panel, radius=8)
        edge = line!(ui, lift(r -> (z = rounded(Rect2f(r.origin .+ 0.5, r.widths .- 1), 8); [z; z[1:1]]), q);
            colour=:strong, width=1.2, linestyle=:dash)
        own!(ui, on(h -> (edge.color = c[h ? :accent : :strong]), w.hovered))
        icon_in!(ui, part(ui, q, (x, y, w, h) -> (x + 16, y, 40, h)), icon; size=34, colour=c[:accent])
        text_in!(ui, part(ui, q, (x, y, w, h) -> (x + 72, y + h / 2, w - 84, 24)), title; size=15, weight=:bold,
            colour=:text)
        text_in!(ui, part(ui, q, (x, y, w, h) -> (x + 72, y + h / 2 - 24, w - 84, 22)),
            lift(r -> fit_text(text, r.widths[1] - 84, 13), q); colour=:muted)
    end
    return (; body=nothing)
end

function columns_card!(a::App, r, shapes)
    ui = a.ui; c = ui.colours
    box!(ui, r; fill=:canvas, stroke=:hairline, radius=8, z=UNDER)
    line!(ui, lift(q -> [Point2f(q.origin[1] + 1, q.origin[2] + 84.5), Point2f(q.origin[1] + q.widths[1] - 1,
        q.origin[2] + 84.5)], r))
    text_in!(ui, part(ui, r, (x, y, w, h) -> (x + 16, y + 48, w - 32, 24)),
        lift(q -> fit_text("Tapered perforated cantilevers", q.widths[1] - 28, 15, :bold), r); size=15,
        weight=:bold, colour=:text)
    text_in!(ui, part(ui, r, (x, y, w, h) -> (x + 16, y + 10, w - 32, 38)),
        lift(q -> wrap_text("Compressed columns. Choose the layout of the holes.", q.widths[1] - 32, 13;
        most=2), r); colour=:muted, top=true)
    for (k, l) in enumerate("ABCDE")
        file = "tapered_" * lowercase(l); d = shapes[file]; lo = Float64.(d["min"]); hi = Float64.(d["max"])
        q = part(ui, r, (x, y, w, h) -> (b = (w - 16) / 5; (x + 8 + (k - 1) * b, y + 92, b, h - 100)))
        w = widget!(ui, q; click=_ -> open_problem!(a, P.example(file)), tip="Open " * file * ".json")
        edge = box!(ui, q; fill=:canvas, stroke=:canvas, radius=6, z=UNDER + 1)
        own!(ui, on(h -> (edge.strokecolor = c[h ? :accent : :canvas]), w.hovered))
        scale(z) = min((z.widths[1] - 8) / (hi[1] - lo[1]), (z.widths[2] - 52) / (hi[2] - lo[2]))
        put(pts) = lift(q) do z
            s = scale(z); o = z.origin .+ Vec2f(z.widths[1] / 2, (z.widths[2] + 24) / 2)
            [Point2f(o .+ s .* (Float64.(p) .- (lo + hi) / 2)) for p in pts]
        end
        own!(ui, raise!(ui, poly!(ui.scene, put(d["outline"][1:end-1]); color=c[:soft], strokewidth=0,
            inspectable=false), UNDER + 2))
        line!(ui, put(d["outline"]); colour=:accent, width=1.5)
        for g in d["holes"]
            own!(ui, raise!(ui, poly!(ui.scene, put(g[1:end-1]); color=c[:canvas], strokecolor=c[:accent],
                strokewidth=1, inspectable=false), UNDER + 3))
        end
        text_in!(ui, lift(z -> Rect2f(z.origin[1], z.origin[2] + (z.widths[2] + 24 - scale(z) *
            (hi[2] - lo[2])) / 2 - 28, z.widths[1], 22), q), string(l); weight=:bold, colour=:text,
            align=:center)
    end
end

function picture!(ui, r, d)
    c = ui.colours; lo = Float64.(d["min"]); hi = Float64.(d["max"])
    function put(q, pts)
        s = minimum(q.widths ./ (hi - lo))
        o = q.origin .+ (q.widths .- s .* (hi - lo)) ./ 2
        [x === nothing ? Point2f(NaN) : Point2f(o .+ s .* (Float64.(x) .- lo)) for x in pts]
    end
    draw(pts; kw...) = line!(ui, lift(q -> put(q, pts), r); kw...)
    own!(ui, raise!(ui, poly!(ui.scene, lift(q -> filter(!isnan, put(q, d["last"])), r); color=c[:soft],
        strokewidth=0, inspectable=false), 0))
    draw(d["first"]; colour=:ghost, width=1.2, linestyle=:dash)
    for s in d["between"]; line = draw(s; colour=:accent, width=1); line.alpha = 0.45; end
    isempty(d["edges"]) || (line = draw(d["edges"]; colour=:accent, width=0.8); line.alpha = 0.6)
    draw(d["last"]; colour=:accent, width=1.8)
end

function analysis_page!(a::App)
    ui = a.ui; s0 = side_width(ui.size[][1])
    settings_panel!(a)
    X = s0 + GAP; Y = TOPBAR + GAP; below = STATUSBAR + GAP + STEPBAR + GAP
    if a.stacked
        body = area(ui, (w, h) -> (X, Y, w - X - GAP, round(0.44 * (h - Y - below - GAP))))
        curve = area(ui, (w, h) -> (b = round(0.44 * (h - Y - below - GAP)); (X, Y + b + GAP, w - X - GAP,
            h - Y - below - GAP - b)))
    else
        cw(w) = max(352, round(0.4 * (w - X - 2GAP)))
        body = area(ui, (w, h) -> (X, Y, w - X - 2GAP - cw(w), h - Y - below))
        curve = area(ui, (w, h) -> (w - GAP - cw(w), Y, cw(w), h - Y - below))
    end
    b = body_card!(a, body); c = curve_card!(a, curve)
    st = step_bar!(a, area(ui, (w, h) -> (X, h - STATUSBAR - GAP - STEPBAR, w - X - GAP, STEPBAR)))
    message = a.phase == :failed ? "The path is not complete. Try a smaller first increment, or a finer mesh." :
        a.phase == :error ? a.message : ""
    message == "" || banner!(a, part(ui, body, (x, y, w, h) -> (x + 10, y + h - CARDBAR - 46, w - 20, 36)),
        message)
    own!(ui, on(b -> Consume(guard(() -> plain_click!(a, b), ui)), events(ui.fig).mousebutton; priority=900))
    return (; body=b, curve=c, step=st, press=Ref(Point2f(NaN)), pointer=Ref(Point2f(NaN)))
end

function banner!(a, r, text)
    ui = a.ui; box!(ui, r; fill=:panel, stroke=a.phase == :error ? :danger : :warning, radius=6, z=30)
    icon_in!(ui, r, :warning; size=18, colour=ui.colours[a.phase == :error ? :danger : :warning], align=:left,
        pad=10, z=31)
    text_in!(ui, r, lift(q -> fit_text(text, q.widths[1] - 48, 13), r); pad=36, colour=:text, z=31)
end

function set!(a::App; kw...)
    a.settings = changed(a.settings; kw...); a.stale = solved(a); a.dirty = true; a.view.show_status()
end

const STRAINS = [:green_lagrange, :edge, :biot]
const STRAIN_NAMES = Any["Green–Lagrange", "Edge", "Biot"]

function settings_panel!(a::App)
    ui = a.ui
    p = a.problem
    st = a.settings
    s = Side(a)
    free = Observable(!running(a))
    short = ui.size[][2] < 800
    m = a.model.mesh
    title!(s, p.name); p.description == "" || short && a.more || note!(s, p.description; most=short ? 3 : 5)
    rule!(s); heading!(s, "Mesh")
    mesh = Observable(a.meshnumber)
    dropdown!(ui, put(s, 16, inner(s), 32), Observable(Any[m.name for m in p.meshes]), mesh; enabled=free,
        tip="Meshes of the problem")
    own!(ui, on(k -> choose_mesh!(a, k), mesh)); s.y += 36
    text_in!(ui, put(s, 16, inner(s), 22), "$(length(m.elems)) elements   $(size(m.X,
        2)) nodes   $(a.model.nd) dof"; size=12, colour=:muted)
    s.y += 22
    rule!(s); heading!(s, "Analysis")
    types = [:linear, :nonlinear, :buckling]; kind = Observable(findfirst(==(st.type), types))
    segments!(ui, put(s, 16, inner(s), 32), ["Linear", "Nonlinear", "Buckling"], kind; enabled=free,
        weights=[0.8, 1.1, 1],
              tips=["Small displacements", "Equilibrium path in large displacements",
                  "Critical load factors along the linear path, and their modes"])
    own!(ui, on(k -> (set!(a; type=types[k]); a.rebuild = true), kind)); s.y += 42
    path = st.type == :nonlinear
    st.type == :buckling && buckling_rows!(s, free)
    if path
        text_in!(ui, put(s, 16, inner(s), 32), "Strain")
        strain = Observable(findfirst(==(st.measure), STRAINS))
        dropdown!(ui, put(s, s.width - 16 - 164, 164, 32), Observable(STRAIN_NAMES), strain; enabled=free,
            tip="Edge is the Green–Lagrange strain without the term due to the rotation that varies inside an element: less accurate on coarse meshes")
        own!(ui, on(k -> set!(a; measure=STRAINS[k]), strain)); s.y += 38
    end
    setting(key, label; tip="") = positive_row!(() -> getfield(a.settings, key), v -> set!(a; key => v), s,
        label; enabled=free, tip=tip)
    st.type == :buckling || setting(:max_load_factor, path ? "Largest load factor" : "Load factor";
        tip="The loads of the problem are multiplied by the load factor")
    if path
        setting(:first_increment, "First increment"; tip="First load increment, as a fraction of the largest load factor")
        field_row!(s, "Also solve at", isempty(st.load_levels) ? "none" : join(short_number.(st.load_levels),
            ", "); enabled=free, tip="Load factors at which the solution is also computed, for instance 0.5, 1", check="must be a list of numbers") do x
            v = x in ("", "none", "-") ? Float64[] : [tryparse(Float64, t) for t in split(x, r"[,;\s]+";
                keepempty=false)]
            any(t -> t === nothing || t <= 0, v) && return false
            sort(v) == a.settings.load_levels || set!(a; load_levels=sort(Float64.(v))); true
        end
        button!(() -> (a.more = !a.more; a.rebuild = true), ui, put(s, 8, 130, 28, 2); label="More settings",
            icon=a.more ? :chevron_down : :chevron_right, iconsize=16, align=:left)
        s.y += 34
        if a.more
            field_row!(s, "Largest number of steps", string(st.max_steps); enabled=free,
                check="must be a positive integer") do x
                v = tryparse(Int, x); (v === nothing || v < 1) && return false
                v == a.settings.max_steps || set!(a; max_steps=v); true
            end
            setting(:tolerance, "Tolerance"; tip="On the correction of the displacements, relative to the first increment")
            field_row!(s, "Step growth", short_number(st.step_growth); enabled=free,
                tip="Largest ratio between two consecutive steps: with 1 they never grow",
                check="must be at least 0.5") do x
                v = parse_number(x); (v === nothing || v < 0.5) && return false
                v == a.settings.step_growth || set!(a; step_growth=v); true
            end
            button!(() -> (a.stale = solved(a) && a.settings != p.settings; a.settings = p.settings;
                a.rebuild = true), ui, put(s, 6, 190, 28); label="Restore the values of the file", enabled=free,
                align=:left)
        end
    end
    progress = Observable(["", "", ""])
    if running(a) && a.modal
        main_button!(() -> nothing, s, "Calculating"; enabled=false)
    elseif running(a)
        for (k, l) in enumerate(["Step", "Load factor", st.stop_output])
            l == "" && continue
            q = at_foot(s, 60 + 26 * (4 - k) - (st.stop_output == "" ? 26 : 0), 24)
            text_in!(ui, q, uppercasefirst(l))
            text_in!(ui, q, lift(v -> v[k], progress); weight=:medium, colour=:text, align=:right)
        end
        button!(() -> (a.cancel[] = true), ui, at_foot(s, 56, 40); label="Stop", icon=:stop, style=:danger,
            size=14, tip="Stop after the present step (Esc)")
    else
        main_button!(() -> start!(a), s, "Run"; icon=:run, tip="Start the analysis (F5)")
    end
    a.view = merge(a.view, (; progress))
end

function start!(a::App)
    (a.page == :analysis && !running(a)) || return
    ok = leave_field!(a.ui)
    ok && isempty(a.view.bad) || return
    run!(a)
end

function step_bar!(a::App, r)
    ui = a.ui; c = ui.colours
    box!(ui, r; fill=:canvas, stroke=:hairline, radius=8, z=UNDER)
    n = Observable(length(a.stations))
    k = Observable(a.at)
    on_ = Observable(solved(a) && !running(a))
    title = Observable("")
    sub = Observable{Any}("")
    playing = Observable(false)
    left(x, w=32) = part(ui, r, (X, Y, W, H) -> (X + x, Y + 14, w, 32))
    if a.modal && solved(a)
        mode_bar!(a, left)
    elseif a.linear && solved(a)
        text_in!(ui, left(16, 160), "Displacements multiplied by"); t = Observable(short_number(a.factor))
        field!(ui, left(196, 90), t; tip="Magnification of the displacements in the drawing") do x
            v = parse_number(x); (v === nothing || v < 0) && return false
            a.factor = v; update_body!(a); fit_body!(a); true
        end
        button!(() -> (a.factor = 1.0; t[] = "1"; update_body!(a); fit_body!(a)), ui, left(298, 88);
            label="True scale", style=:field)
        button!(() -> (a.factor = automatic_factor(a); t[] = short_number(a.factor); update_body!(a);
            fit_body!(a)), ui, left(394, 88); label="Automatic", style=:field)
    else
        for (i, (ic, f, tip)) in enumerate(((:first, () -> go!(a, 1), "First step (Home)"),
            (:previous, () -> go!(a, a.at - 1), "Previous step (left arrow)"), (nothing, () -> play!(a),
            "Play or pause (space)"),
                                            (:next, () -> go!(a, a.at + 1), "Next step (right arrow)"),
                                                (:last, () -> go!(a, length(a.stations)), "Last step (End)")))
            ic === nothing ? button!(f, ui, left(12 + 36 * (i - 1)); icon=lift(p -> p ? :pause : :run, playing),
                style=:field, enabled=on_, tip=tip) :
                button!(f, ui, left(12 + 36 * (i - 1)); icon=ic, enabled=on_, tip=tip)
        end
        bar = part(ui, r, (X, Y, W, H) -> (X + 204, Y + 12, W - 204 - 214, 36))
        pos = slider!(i -> go!(a, i), ui, bar, n, k; enabled=on_, tip="Steps of the path")
        if solved(a) && !running(a)
            L = [i for (i, s) in enumerate(a.stations) if s.level > 0]
            M = [findfirst(==(Station(i, 0)), a.stations) for i in P.limit_points(a.load_factor)]
            isempty(L) || own!(ui, scatter!(ui.scene, lift(_ -> [pos(i) + Vec2f(0, 18) for i in L], bar);
                marker=:diamond, color=c[:canvas], strokecolor=c[:accent], strokewidth=1.4, markersize=8,
                inspectable=false))
            isempty(M) || own!(ui, scatter!(ui.scene, lift(_ -> [pos(i) + Vec2f(0, 18) for i in M], bar);
                marker=:dtriangle, color=c[:text2], markersize=8, inspectable=false))
        end
    end
    right = part(ui, r, (X, Y, W, H) -> (X + W - 198, Y, 190, H))
    text_in!(ui, right, title; size=16, weight=:bold, colour=:text, dy=9)
    text_in!(ui, right, sub; size=12, colour=:muted, dy=-11)
    return (; n, k, title, sub, playing)
end

function go!(a::App, k; pause=true)
    (a.view.step === nothing || isempty(a.stations)) && return
    pause && (a.playing = false; a.view.step.playing[] = false)
    k = clamp(k, 1, length(a.stations)); k == a.at && a.view.step.k[] == k && return
    a.at = k; show_station!(a)
end

function show_station!(a::App)
    v = a.view.step; s = a.stations[a.at]; λ = station_load(a, s)
    length(a.stations) == v.n[] || (v.n[] = length(a.stations)); v.k[] = a.at
    v.title[] = solved(a) || running(a) ? "Load factor " * (s.level > 0 ? short_number(λ) :
        show_number(λ; digits=5)) : "Not analysed yet"
    q = isempty(a.problem.outputs) ? 0 : table_output(a)
    v.sub[] = if !solved(a)
    running(a) ? (a.modal ? "critical load factors" : "initial configuration") : "initial configuration"
    elseif a.modal; "critical, mode $(a.at) of $(length(a.stations))"
    elseif running(a); a.at == length(a.stations) ? "step $(s.step - 1), following the run" :
        "step $(s.step - 1)"
    elseif a.linear; "linear solution"
    elseif q > 0 && s.level > 0
        n = pretty(a.problem.outputs[q].name); t = " = " * show_number(station_value(a, s, q))
        n isa AbstractString ? (f = "prescribed load, " * n * t; text_width(f, 12) < 184 ? f :
            fit_text(n * t, 184, 12)) : rich("prescribed load, ", n, t)
    else; "step $(s.step - 1) of $(length(a.U) - 1)"
    end
    update_body!(a); update_curve!(a; path=false)
end

function play!(a::App)
    (!solved(a) || running(a) || a.linear) && return
    a.playing = !a.playing; a.view.step.playing[] = a.playing
    a.playing && a.at >= length(a.stations) - 1 && (a.at = 1)
    a.clock[:play] = time()
end

function plain_click!(a::App, b)
    a.page == :analysis && b.button == Mouse.left || return false
    p = Point2f(events(a.ui.fig).mouseposition[])
    inside(ax) = (v = ax.scene.viewport[]; all(v.origin .<= p .<= v.origin .+ v.widths))
    if b.action == Mouse.press
        a.view.press[] = p; t = time(); double = t - a.clock[:click] < 0.35; a.clock[:click] = t
        double && !a.probing && inside(a.view.body.ax) && (fit_body!(a); return true)
        double && !modal(a) && inside(a.view.curve.ax) && (fit_curve!(a); return true)
    elseif a.probing && norm(p - a.view.press[]) < 4 && inside(a.view.body.ax)
        probe_at!(a, p)
    elseif !modal(a) && norm(p - a.view.press[]) < 4 && inside(a.view.curve.ax) && solved(a) && !a.linear
        k = nearest_station(a, p); k === nothing || go!(a, k)
    end
    return false
end

function shortcut!(a::App, key, mods)
    K = Keyboard
    if mods.ctrl
        key == K.o ? open_dialog!(a) : key == K.n && !running(a) ? leave!(a, () -> new_drawing!(a)) :
            key == K.s && a.page != :start ? save_dialog!(a) :
            key == K.z && a.page in (:draw, :mesh) ? (mods.shift ? redo!(a) : undo!(a)) : key == K.y &&
                a.page in (:draw, :mesh) ? redo!(a) :
            key == K.c && a.page == :analysis && !isempty(a.probes) ?
                copy!(a, node_table(a, "\t"), "Values at the nodes") :
            key == K.e && a.page == :analysis && solved(a) && !running(a) ?
                export_menu!(a, Rect2f(a.ui.size[][1] - 248, a.ui.size[][2] - 40, 122, 32)) : return false
        return true
    end
    key == K.t && (switch_theme!(a); return true)
    key == K.f1 && (show_help!(a); return true)
    if a.page in (:draw, :mesh)
        key == K.f && (fit_canvas!(a); return true)
        a.page == :draw || return false
        for (k, t) in ((K.v, :select), (K.p, :point), (K.s, :segment), (K.a, :arc), (K.c, :hole),
            (K.d, :dimension))
            key == k && (choose_tool!(a, t); return true)
        end
        key == K.f3 && (a.ends = !a.ends; a.rebuild = true; return true)
        key == K.f8 && (a.ortho = !a.ortho; a.rebuild = true; return true)
        key == K.f9 && (a.snap = !a.snap; a.rebuild = true; return true)
        key in (K.delete, K.backspace) && (delete_selected!(a); return true)
        key == K.escape && (isempty(a.pending) && a.measure === nothing ? choose_tool!(a, :select) :
            (a.pending = []; a.measure = nothing; a.rebuild = true); return true)
        return false
    end
    a.page == :analysis || return false
    b = a.view.body
    if key == K.f5; start!(a)
    elseif key == K.escape; a.cancel[] = true
    elseif key == K.space; play!(a)
    elseif key == K.left; go!(a, a.at - 1)
    elseif key == K.right; go!(a, a.at + 1)
    elseif key == K.home; go!(a, 1)
    elseif key == K._end; go!(a, length(a.stations))
    elseif key in (K._1, K._2, K._3, K._4, K._5, K._6, K._7) && !modal(a)
        b.comp[] = findfirst(==(key), (K._1, K._2, K._3, K._4, K._5, K._6, K._7))
    elseif key == K.m; a.meshlines = !b.lines_on[]; b.lines_on[] = a.meshlines
    elseif key == K.u; a.ghost = !a.ghost; b.ghost_on[] = a.ghost
    elseif key == K.f; fit_body!(a)
    elseif key == K.p; probe!(a, !a.probing)
    elseif key == K.r; reactions!(a)
    elseif key == K.b; bands!(a)
    elseif key == K.k; keep_curve!(a)
    elseif key == K.l; switch_layout!(a)
    else; return false
    end
    return true
end

function switch_theme!(a::App)
    a.dark = !a.dark; a.ui.colours = palette(a.dark); a.rebuild = true
end
switch_layout!(a::App) = (a.stacked = !a.stacked; a.limits = nothing; a.rebuild = true)

function turn!(a::App)
    get(a.clock, :build, 0.0) == 0 && !a.busy || return false
    # not while a field is being written
    a.ui.focus !== nothing && a.rebuild && a.view !== nothing && return false
    (a.rebuild || a.view === nothing || a.view.class != size_class(a.ui.size[])) &&
        (build!(a); a.page == :analysis && show_station!(a))
    if a.page == :draw
        p = Point2f(events(a.ui.fig).mouseposition[]); p == a.view.pointer[] || sketch_move!(a, p); return false
    end
    a.page == :analysis || return false
    if running(a)
        new = collect_steps!(a)
        a.rebuild && return false
        new && (a.clock[:map] = min(a.clock[:map], time()))
        if new || length(a.stations) != a.view.step.n[]
            t = time()
            # a large mesh is drawn less often, so that the window does not take time from the analysis
            if t - a.clock[:map] > max(0.05, 3get(a.clock, :draw, 0.0))
                a.clock[:map] = t
                a.modal && return false
                show_station!(a)
                update_curve!(a)
                follow_curve!(a)
                a.view.show_status()
                s = a.settings
                a.view.progress[] = ["$(length(a.U) - 1) of at most $(s.max_steps)",
                    "$(show_number(a.load_factor[end])) of $(short_number(s.max_load_factor))",
                                     s.stop_output == "" ? "" : "$(show_number(a.outputs[s.stop_output][end])) of $(short_number(s.stop_value))"]
                a.clock[:draw] = time() - t
            end
        end
    elseif a.playing && time() - a.clock[:play] > 6 / length(a.stations)
        steps = max(1, round(Int, (time() - a.clock[:play]) * length(a.stations) / 6)); a.clock[:play] = time()
        go!(a, a.at + steps; pause=false)
        a.at == length(a.stations) && (a.playing = false; a.view.step.playing[] = false)
    end
    p = Point2f(events(a.ui.fig).mouseposition[])
    p == a.view.pointer[] && !a.playing && !running(a) || (a.view.pointer[] = p; read_pointer!(a, p))
    return false
end

function P.gui(file=nothing; dark=false, size=(1440, 900), visible=true, wait=!isinteractive(), shown=() -> nothing)
    visible && println("Opening the window ...")
    fig = Figure(size=size); ui = Ui(fig; dark=dark); a = App(ui, dark)
    ui.keys = (k, m) -> shortcut!(a, k, m)
    ui.failure = e -> begin
        e isa P.InputError || @error "PlaneHVEM" exception = (e, catch_backtrace())
        a.message = uppercasefirst(first(split(sprint(showerror, e), '\n')))
        a.phase == :running || (a.phase = :error)
        # not again after an error of the construction itself
        a.rebuild = get(a.clock, :build, 0.0) == 0
    end
    file === nothing || open_problem!(a, file)
    build!(a); a.page == :analysis && show_station!(a)
    on(_ -> (guard(() -> turn!(a), ui); nothing), events(fig).tick)
    a.glscreen = GLMakie.Screen(; title="PlaneHVEM", visible=false, focus_on_show=visible, framerate=60.0)
    display(a.glscreen, fig)
    window = GLMakie.to_native(a.glscreen)
    GLMakie.GLFW.SetWindowIcon(window, Makie.load_icon.(readdir(P.resource("assets", "icons"); join=true)))
    if visible                                                # shown only once drawn: an empty window is black
        GLMakie.GLFW.SetWindowSizeLimits(window, 1180, 720, GLMakie.GLFW.DONT_CARE, GLMakie.GLFW.DONT_CARE)
        Makie.colorbuffer(a.glscreen); a.glscreen.config.visible = true; GLMakie.set_screen_visibility!(a.glscreen, true)
        shown()
    end
    check = visible && P.installed() ? check_version!(a) : nothing
    if wait
        Base.wait(a.glscreen)
        check === nothing || Base.wait(check)                # Julia crashes if it exits during a request
    end
    return a
end
