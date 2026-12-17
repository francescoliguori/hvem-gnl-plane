# Controls drawn in the pixel space of the figure. Each has a rectangle that follows the size of the window, and all the mouse
# and keyboard events pass through one dispatcher.

mutable struct Widget
    rect::Observable{Rect2f}
    layer::Int                              # 0 window, 1 open menu
    enabled::Observable{Bool}
    hovered::Observable{Bool}
    tip::String
    click::Any
    drag::Any
end

mutable struct Ui
    fig::Figure
    scene::Scene
    size::Observable{NTuple{2,Float64}}
    colours::Dict{Symbol,RGBAf}
    widgets::Vector{Widget}
    plots::Vector{Any}
    menu::Vector{Any}
    hover::Union{Nothing,Widget}
    capture::Union{Nothing,Widget}
    focus::Any
    tip::Observable{String}
    keys::Any                               # function of a key and its modifiers: the shortcuts of the window
    failure::Any                            # function of an exception raised by a control
    pool::Dict{Symbol,Vector{Any}}
    kind::IdDict{Any,Symbol}
    order::Int
end

const FONT = Dict{Symbol,Any}()
font(w::Symbol) = get!(() -> Makie.to_font(fontfile(w)), FONT, w)

palette(dark::Bool) = Dict(k => Makie.to_color(v) |> RGBAf for (k, v) in (dark ? DARK : LIGHT))

function Ui(fig::Figure; dark::Bool=false)
    s = fig.scene
    sz = Observable((0.0, 0.0))
    on(v -> (w = Float64.(Tuple(widths(v))); w == sz[] || (sz[] = w)), s.viewport; update=true)
    ui = Ui(fig, s, sz, palette(dark), Widget[], Any[], Any[], nothing, nothing, nothing, Observable(""),
        (k, m) -> false, e -> showerror(stderr, e), Dict{Symbol,Vector{Any}}(), IdDict{Any,Symbol}(), 0)
    e = events(fig)
    on(p -> Consume(guard(() -> mouse_moved(ui, p), ui)), e.mouseposition; priority=1000)
    on(b -> Consume(guard(() -> mouse_button(ui, b), ui)), e.mousebutton; priority=1000)
    on(k -> Consume(guard(() -> key_pressed(ui, k), ui)), e.keyboardbutton; priority=1000)
    on(c -> Consume(guard(() -> typed(ui, c), ui)), e.unicode_input; priority=1000)
    on(_ -> Consume(!isempty(ui.menu)), e.scroll; priority=1000)
    return ui
end

"Run a handler; an error is shown in the window, and does not stop the loop that draws it"
guard(f::Function, ui) = guarded(f, ui)
function guarded(f, ui)
    try
        return f() === true
    catch err
        err isa InterruptException && rethrow()
        ui.failure(err)
        return true
    end
end

function clear!(ui::Ui)
    close_menu!(ui); ui.focus = nothing; ui.hover = nothing; ui.capture = nothing
    for p in reverse(ui.plots)
        p isa Observables.ObserverFunction ? off(p) : p isa Makie.Block ? delete!(p) : dismiss!(ui, p)
    end
    ui.order = 0; empty!(ui.plots); empty!(ui.widgets); ui.tip[] = ""
    return ui
end

function dismiss!(ui::Ui, p)
    k = get(ui.kind, p, :none); k == :none && return delete!(Makie.parent_scene(p), p)
    p.visible = false; push!(get!(() -> Any[], ui.pool, k), p)
end

"Plot of the given kind with these attributes: a hidden one, or a new one made by `create(x; attributes...)`"
function pooled!(create, ui::Ui, kind::Symbol, x, z; attributes...)
    v = get(ui.pool, kind, nothing)
    if v === nothing || isempty(v)
        p = create(x; attributes...); ui.kind[p] = kind
    else
        p = pop!(v); Makie.update!(p; arg1=x, visible=true, attributes...)
    end
    return own!(ui, raise!(ui, p, z))
end

own!(ui::Ui, x) = (push!(ui.plots, x); x)
own!(ui::Ui, a, b, rest...) = (foreach(x -> own!(ui, x), (a, b, rest...)); a)
watch!(f, ui::Ui, obs...; update=false) = (for o in obs; own!(ui, on(_ -> f(), o)); end; update && f(); nothing)

"Rectangle that follows the window: f(width, height) -> (x, y from the top, width, height)"
function area(ui::Ui, f)
    r = Observable(Rect2f(0, 0, 1, 1))
    own!(ui, on(ui.size; update=true) do (w, h)
        x, y, a, b = f(w, h); new = Rect2f(round(x), round(h - y - b), max(round(a), 1), max(round(b), 1))
        new == r[] || (r[] = new)
    end)
    return r
end
"Part of a rectangle: f(x, y, w, h), with y from the bottom as in the scene, gives the origin and the size of the part"
function part(ui, r, f)
    o = Observable(Rect2f(0, 0, 1, 1))
    own!(ui, on(q -> (o[] = Rect2f(f(q.origin..., q.widths...)...)), r; update=true))
    o
end

function rounded(r::Rect2f, ρ)
    x, y = r.origin; w, h = r.widths; ρ = min(ρ, w / 2, h / 2)
    ρ <= 0 && return Point2f[(x, y), (x + w, y), (x + w, y + h), (x, y + h)]
    return [Point2f(cx + ρ * cos(a), cy + ρ * sin(a)) for (cx, cy, a0) in ((x + w - ρ, y + h - ρ, 0),
        (x + ρ, y + h - ρ, π / 2), (x + ρ, y + ρ, π), (x + w - ρ, y + ρ, 3π / 2))
            for a in range(a0, a0 + π / 2, length=8)]
end

const FLAT = (shading=NoShading, inspectable=false)
"Depth of a plot: z, and a little more for those drawn later, which stay above"
raise!(ui::Ui, p, z) = (ui.order += 1; translate!(p, 0, 0, z + 0.01ui.order); p)

function box!(ui, r; fill=:panel, stroke=nothing, radius=0, z=0, width=1)
    c(x) = x isa Symbol ? ui.colours[x] : RGBAf(x)
    shape(q) = rounded(stroke === nothing ? q : Rect2f(q.origin .+ 0.5, q.widths .- 1), radius)
    p = pooled!((x; kw...) -> poly!(ui.scene, x; inspectable=false, kw...), ui, :box, shape(r[]), z;
        color=c(fill), strokewidth=stroke === nothing ? 0.0 : Float64(width),
                strokecolor=stroke === nothing ? RGBAf(0, 0, 0, 0) : c(stroke))
    own!(ui, on(q -> Makie.update!(p; arg1=shape(q)), r))
    return p
end

function line!(ui, pts; colour=:hairline, width=1, z=0, kw...)
    return own!(ui, raise!(ui, lines!(ui.scene, pts; color=ui.colours[colour], linewidth=width,
        inspectable=false, kw...), z))
end

"Text in a rectangle: `align` is :left, :center or :right; the capital letters are centred vertically, or
the text starts at the top"
function text_in!(ui, r, str; size=13, weight=:regular, colour=:text2, align=:left, pad=0, z=0, dy=0, top=false)
    isrich(t) = t isa Makie.RichText; value(x) = x isa Observable ? x[] : x
    function place(q, rich)
        x = align == :left ? q.origin[1] + pad : align == :right ? q.origin[1] + q.widths[1] - pad :
            q.origin[1] + q.widths[1] / 2
        Point2f(round(x), round(top ? q.origin[2] + q.widths[2] : q.origin[2] + q.widths[2] / 2 + dy - (rich ?
            1 : 0.35 * size)))
    end
    # a rich text is aligned by its box
    anchor(rich) = (align, top ? :top : rich ? :center : :baseline)
    ink(x) = RGBAf(x isa Symbol ? ui.colours[x] : x); tell(t) = isrich(t) ? t : String(t); t = tell(value(str))
    attributes = (; fontsize=Float64(size), font=font(weight), color=ink(value(colour)))
    # plain or rich: not from the pool
    if str isa Observable && !(eltype(str) <: AbstractString)
        shown = Observable{Any}(t)
        p = own!(ui, raise!(ui, text!(ui.scene, lift((q, t) -> place(q, isrich(t)), r, shown); text=shown,
            align=lift(t -> anchor(isrich(t)), shown), inspectable=false, attributes...), z))
        own!(ui, on(t -> (shown[] = tell(t)), str))
    else
        both(q, t) = [(t, place(q, isrich(t)))]; now = Ref{Any}(t)
        p = pooled!((x; kw...) -> text!(ui.scene, x; inspectable=false, kw...), ui, isrich(t) ? :rich : :text,
            both(r[], t), z; align=anchor(isrich(t)), attributes...)
        own!(ui, on(q -> Makie.update!(p; arg1=both(q, now[])), r))
        str isa Observable && own!(ui, on(t -> (now[] = String(t); Makie.update!(p; arg1=both(r[], now[]))),
            str))
    end
    colour isa Observable && own!(ui, on(x -> (p.color = ink(x)), colour))
    return p
end

function icon_in!(ui, r, name; size=20, colour=ui.colours[:text2], align=:center, pad=0, z=0)
    P = name isa Observable ? lift(n -> ICON_POINTS[n], name) : Observable(ICON_POINTS[name])
    pts = lift(r, P) do q, p
        x = align == :left ? q.origin[1] + pad : align == :right ? q.origin[1] + q.widths[1] - pad - size :
            q.origin[1] + (q.widths[1] - size) / 2
        o = Point2f(round(x), round(q.origin[2] + (q.widths[2] - size) / 2))
        [o + Float32(size / 24) * t for t in p]
    end
    filled = !(name isa Observable) && name in FILLED_ICONS
    p = filled ? poly!(ui.scene, lift(q -> filter(!isnan, q), pts); color=colour, strokewidth=0,
        inspectable=false) :
        lines!(ui.scene, pts; color=colour, linewidth=1.6 * size / 20, joinstyle=:round, linecap=:round,
            inspectable=false)
    return own!(ui, raise!(ui, p, z))
end

text_width(str, size, weight=:regular) = isempty(str) ? 0.0 :
    sum(Makie.FreeTypeAbstraction.hadvance(Makie.FreeTypeAbstraction.get_extent(font(weight),
    c)) for c in str) * size

function fit_text(str, width, size, weight=:regular)
    text_width(str, size, weight) <= width && return str
    c = collect(str)
    while !isempty(c) && text_width(String(c) * "…", size, weight) > width; pop!(c); end
    return rstrip(String(c)) * "…"
end

function wrap_text(str, width, size; most=3)
    out = String[]; l = ""
    for w in split(str)
        t = isempty(l) ? w : l * " " * w
        text_width(t, size) <= width ? (l = t) : (push!(out, l); l = w)
    end
    push!(out, l)
    length(out) > most && (out = out[1:most]; out[end] = fit_text(out[end] * " …", width, size))
    return join(out, "\n")
end

"v_C is shown with a subscript"
function pretty(name::AbstractString)
    m = match(r"^([^_\s]+)_([^_\s]+)$", name)
    return m === nothing ? name : rich(String(m[1]), subscript(String(m[2])))
end

function show_number(x; digits=4)
    isfinite(x) || return "–"
    x == 0 && return "0"
    s = abs(x) >= 1e5 || abs(x) < 1e-4 ? Printf.format(Printf.Format("%.$(digits - 1)e"), x) :
        Printf.format(Printf.Format("%.$(clamp(digits - 1 - floor(Int, log10(abs(x))), 0, 8))f"), x)
    return replace(s, "-" => "−")
end

function short_number(x; digits=6)
    s = show_number(x; digits=digits)
    return occursin('.', s) && !occursin('e', s) ? String(rstrip(rstrip(s, '0'), '.')) : s
end

"The clipboard of the system, through the window"
function clipboard(ui::Ui)
    p = @ccall GLMakie.GLFW.libglfw.glfwGetClipboardString(glfw_window(ui)::Ptr{Cvoid})::Cstring
    return p == C_NULL ? "" : unsafe_string(p)
end
clipboard(ui::Ui, text) = @ccall GLMakie.GLFW.libglfw.glfwSetClipboardString(glfw_window(ui)::Ptr{Cvoid},
    text::Cstring)::Cvoid
glfw_window(ui::Ui) = GLMakie.to_native(Makie.getscreen(ui.scene)).handle

"Pan of the axis with the middle button, besides its own button"
function middle_pan!(ax)
    register_interaction!(ax, :middle_pan) do e::Makie.MouseEvent, ax
        e.type === Makie.MouseEventTypes.middledrag || return Consume(false)
        l = ax.targetlimits[]; v = ax.scene.viewport[]
        ax.targetlimits[] = Rect2d(l.origin .- (e.px .- e.prev_px) ./ v.widths .* l.widths, l.widths)
        return Consume(true)
    end
    return ax
end

function widget!(ui, r; click=nothing, drag=nothing, tip="", enabled=Observable(true), layer=0)
    w = Widget(r, layer, enabled isa Observable ? enabled : Observable(enabled), Observable(false), tip, click,
        drag)
    push!(ui.widgets, w)
    return w
end

"`style` is :quiet, :field (with a border), :fill (the main action) or :danger"
function button!(click, ui, r; label="", icon=nothing, style=:quiet, active=Observable(false),
    enabled=Observable(true), tip="", align=:center, iconsize=20,
                 size=13, arrow=false, layer=0, z=0)
    w = widget!(ui, r; click=_ -> click(), tip=tip, enabled=enabled, layer=layer); c = ui.colours
    back = lift(w.hovered, active, w.enabled) do h, a, e
        style == :fill ? (e ? c[h ? :fillhover : :fill] : c[:sunken]) : a ? c[:soft] : h && e ?
            c[style == :field ? :sunken : :soft] : c[style in (:field, :danger) ? :surface : :panel] |> x ->
            style == :quiet ? RGBAf(x.r, x.g, x.b, 0) : x
    end
    ink = lift(active, w.enabled) do a, e
        !e ? c[:disabled] : style == :fill ? c[:onfill] : style == :danger ? c[:danger] : a ? c[:accent] :
            c[:text2]
    end
    border = style == :field ? :field : style == :danger ? :danger : nothing
    p = box!(ui, r; fill=c[:panel], stroke=border, radius=6, z=z); paint!(ui, p, back)
    lab = label isa Observable ? label : Observable(label)
    iw = icon === nothing ? 0 : iconsize; gap = icon !== nothing && lab[] != "" ? 8 : 0
    inner = part(ui, r, (x, y, a, b) -> begin
        t = align == :center ? x + (a - iw - gap - text_width(plain(lab[]), size, :medium)) / 2 : x + 10
        (t, y, x + a - t, b)
    end)
    icon === nothing || icon_in!(ui, inner, icon; size=iconsize, colour=ink, align=:left, z=z)
    (lab[] == "" && !(label isa Observable)) || text_in!(ui, inner, lab; size=size, weight=style == :field ?
        :regular : :medium, colour=ink, pad=iw + gap, z=z)
    arrow && icon_in!(ui, r, :chevron_down; size=16, colour=ink, align=:right, pad=8, z=z)
    return w
end
plain(x) = x isa AbstractString ? x : String(x)
paint!(ui, p, obs) = (own!(ui, on(v -> (p.color = v), obs; update=true)); p)

function segments!(ui, r, labels, choice::Observable{Int}; enabled=Observable(true),
    tips=fill("", length(labels)), weights=ones(length(labels)), off=0)
    box!(ui, r; fill=:sunken, stroke=:hairline, radius=6)
    total = sum(weights); c = ui.colours
    for (k, l) in enumerate(labels)
        a0 = sum(weights[1:k-1]; init=0.0) / total; a1 = a0 + weights[k] / total
        q = part(ui, r, (x, y, w, h) -> (x + 2 + a0 * (w - 4), y + 2, (a1 - a0) * (w - 4), h - 4))
        wd = widget!(ui, q; click=_ -> (choice[] == k || (choice[] = k)), tip=tips[k], enabled=enabled)
        p = box!(ui, q; fill=:surface, stroke=:field, radius=5)
        own!(ui, on(i -> (p.visible = i == k), choice; update=true))
        col = lift((i, e, h) -> !e || k == off ? c[:disabled] : i == k ? c[:accent] : h ? c[:text] : c[:text2],
            choice, enabled, wd.hovered)
        text_in!(ui, q, l; weight=:medium, colour=col, align=:center)
    end
end

function close_menu!(ui)
    isempty(ui.menu) && return
    foreach(p -> p isa Observables.ObserverFunction ? off(p) : dismiss!(ui, p), ui.menu); empty!(ui.menu)
    filter!(w -> w.layer == 0, ui.widgets); ui.hover = nothing
end

function open_menu!(pick, ui, r::Rect2f, labels; current=0, width=r.widths[1], align=:left)
    close_menu!(ui); n0 = length(ui.plots)
    H = 32; h = H * length(labels) + 8; w = max(width, maximum(text_width(plain(l), 13) for l in labels) + 48)
    x = align == :left ? r.origin[1] : r.origin[1] + r.widths[1] - w
    y = r.origin[2] - 4 - h; y < 8 && (y = min(r.origin[2] + r.widths[2] + 4, ui.size[][2] - h - 8))
    box!(ui, Observable(Rect2f(x, y, w, h)); fill=:surface, stroke=:field, radius=6, z=1000)
    widget!(ui, Observable(Rect2f(x, y, w, h)); layer=1)
    for (k, l) in enumerate(labels)
        q = Observable(Rect2f(x + 4, y + h - 4 - k * H, w - 8, H))
        button!(() -> (close_menu!(ui); pick(k)), ui, q; label=l, align=:left, active=Observable(k == current),
            layer=1, z=1001)
    end
    append!(ui.menu, ui.plots[n0+1:end]); resize!(ui.plots, n0)
end

function dropdown!(ui, r, labels::Observable, choice::Observable{Int}; prefix="", enabled=Observable(true),
    tip="")
    shown = Observable{Any}("")
    own!(ui, onany((ls, k, q) -> (shown[] = 1 <= k <= length(ls) ? (ls[k] isa AbstractString ?
        fit_text(prefix * ls[k], q.widths[1] - 38, 13) : ls[k]) : ""), labels, choice, r; update=true)...)
    button!(ui, r; label=shown, style=:field, align=:left, arrow=true, enabled=enabled, tip=tip) do
        open_menu!(k -> (choice[] = k), ui, r[], labels[]; current=choice[])
    end
end

mutable struct Field
    widget::Widget
    text::Observable{String}
    caret::Observable{Int}
    all::Observable{Bool}
    bad::Observable{Bool}
    accept::Any                             # function of the text: false if it is not valid
    before::String
    active::Observable{Bool}
end

"`accept(text)` uses the value and returns false if it is not valid"
function field!(accept, ui, r, text::Observable{String}; enabled=Observable(true), tip="", z=0)
    caret = Observable(0)
    all = Observable(false)
    bad = Observable(false)
    active = Observable(false)
    c = ui.colours
    f = Ref{Field}()
    w = widget!(ui, r; click=p -> enter_field!(ui, f[], p), tip=tip, enabled=enabled)
    p = box!(ui, r; fill=:surface, stroke=:field, radius=6, z=z)
    paint!(ui, p, lift(e -> c[e ? :surface : :sunken], w.enabled))
    own!(ui, onany((b, a) -> (p.strokecolor = c[b ? :danger : a ? :accent : :field]), bad, active;
        update=true)...)
    shown = lift((t, a, q) -> a ? t : fit_text(t, q.widths[1] - 20, 13), text, active, r)
    sel = box!(ui, lift((q, t) -> Rect2f(q.origin[1] + 9, q.origin[2] + 6, text_width(t, 13) + 2,
        q.widths[2] - 12), r, text); fill=:soft, z=z)
    own!(ui, onany((a, s) -> (sel.visible = a && s), active, all; update=true)...)
    text_in!(ui, r, shown; colour=lift(e -> c[e ? :text : :disabled], w.enabled), pad=10, z=z)
    bar = own!(ui, linesegments!(ui.scene, lift((q, t, k) -> (x = q.origin[1] + 10.5 + text_width(first(t, k),
        13); [Point2f(x, q.origin[2] + 7), Point2f(x, q.origin[2] + q.widths[2] - 7)]), r, text, caret);
                                 color=c[:accent], linewidth=1.5, inspectable=false))
    raise!(ui, bar, z); own!(ui, onany((a, s) -> (bar.visible = a && !s), active, all; update=true)...)
    f[] = Field(w, text, caret, all, bad, accept, text[], active)
    own!(ui, on(_ -> ui.focus === f[] || (bad[] = false), text))
    return f[]
end

function enter_field!(ui, f::Field, p)
    if ui.focus !== f
        leave_field!(ui); ui.focus = f; f.all[] = true; f.caret[] = length(f.text[]); f.active[] = true
    else
        f.all[] = false; x = p[1] - f.widget.rect[].origin[1] - 10; t = f.text[]
        f.caret[] = argmin([abs(text_width(first(t, k), 13) - x) for k in 0:length(t)]) - 1
    end
    return true
end

function leave_field!(ui; restore=false)
    f = ui.focus; f === nothing && return true
    restore && (f.text[] = f.before)
    ok = f.accept(strip(f.text[])) !== false
    f.bad[] = !ok; ok && (f.before = f.text[]); ui.focus = nothing; f.active[] = false
    return ok
end

function edit!(f::Field, insert::AbstractString, back=0, ahead=0)
    t = collect(f.text[]); k = f.caret[]
    f.all[] && (empty!(t); k = 0; back = ahead = 0; f.all[] = false)
    a = max(k - back, 0); b = min(k + ahead, length(t))
    f.text[] = String([t[1:a]; collect(insert); t[b+1:end]]); f.caret[] = a + length(insert)
end

function slider!(moved, ui, r, n::Observable{Int}, k::Observable{Int}; enabled=Observable(true), tip="")
    c = ui.colours; R = 8
    x(q, i, m) = q.origin[1] + R + (q.widths[1] - 2R) * (m <= 1 ? 0 : (i - 1) / (m - 1))
    y(q) = q.origin[2] + q.widths[2] / 2
    function go(p)
        q = r[]
        moved(clamp(round(Int, 1 + (p[1] - q.origin[1] - R) / (q.widths[1] - 2R) * (n[] - 1)), 1, n[]))
        true
    end
    w = widget!(ui, r; click=go, drag=go, enabled=enabled, tip=tip)
    own!(ui, lines!(ui.scene, lift(q -> [Point2f(q.origin[1] + R, y(q)), Point2f(q.origin[1] + q.widths[1] - R,
        y(q))], r); color=c[:field], linewidth=4, linecap=:round, inspectable=false))
    own!(ui, lines!(ui.scene, lift((q, i, m) -> [Point2f(q.origin[1] + R, y(q)), Point2f(x(q, i, m), y(q))], r,
        k, n); color=lift(e -> c[e ? :accent : :strong], w.enabled), linewidth=4, linecap=:round,
        inspectable=false))
    own!(ui, scatter!(ui.scene, lift((q, i, m) -> [Point2f(x(q, i, m), y(q))], r, k, n); color=c[:surface],
        strokecolor=lift(e -> c[e ? :accent : :strong], w.enabled), strokewidth=2.5, markersize=15,
        inspectable=false))
    return i -> Point2f(x(r[], i, n[]), y(r[]))
end

function top_widget(ui, p)
    menu = !isempty(ui.menu)
    for w in Iterators.reverse(ui.widgets)
        menu && w.layer == 0 && continue
        q = w.rect[]
        all(q.origin .<= p .<= q.origin .+ q.widths) && return w
    end
    return nothing
end

function mouse_moved(ui, p)
    p = Point2f(p)
    ui.capture === nothing || (ui.capture.drag(p); return true)
    w = top_widget(ui, p)
    if w !== ui.hover
        ui.hover === nothing || (ui.hover.hovered[] = false)
        ui.hover = w; w === nothing || (w.hovered[] = true)
        ui.tip[] = w === nothing ? "" : w.tip
    end
    return !isempty(ui.menu)
end

function mouse_button(ui, b)
    p = Point2f(events(ui.fig).mouseposition[])
    if b.action == Mouse.release
        was = ui.capture !== nothing; ui.capture = nothing
        return was
    end
    w = top_widget(ui, p)
    if w === nothing || w.layer == 0
        had = !isempty(ui.menu); close_menu!(ui); had && return true
    end
    ui.focus !== nothing && (w === nothing || w !== ui.focus.widget) && leave_field!(ui)
    w = top_widget(ui, p)
    w === nothing && return false
    b.button == Mouse.left && w.enabled[] || return true
    w.drag === nothing || (ui.capture = w)
    w.click === nothing || w.click(p)
    return true
end

function typed(ui, c)
    ui.focus === nothing && return false
    isprint(c) && edit!(ui.focus, string(c))
    return true
end

function key_pressed(ui, k)
    k.action == Keyboard.release && return false
    state = events(ui.fig).keyboardstate; held(a, b) = a in state || b in state
    mods = (ctrl=held(Keyboard.left_control, Keyboard.right_control) || held(Keyboard.left_super,
        Keyboard.right_super), shift=held(Keyboard.left_shift, Keyboard.right_shift))
    if !isempty(ui.menu)
        k.key == Keyboard.escape && close_menu!(ui)
        return true
    end
    f = ui.focus
    f === nothing && return ui.keys(k.key, mods) === true
    n = length(f.text[])
    if k.key in (Keyboard.enter, Keyboard.kp_enter, Keyboard.tab); leave_field!(ui)
    elseif k.key == Keyboard.escape; leave_field!(ui; restore=true)
    elseif k.key == Keyboard.backspace; edit!(f, "", 1, 0)
    elseif k.key == Keyboard.delete; edit!(f, "", 0, 1)
    elseif k.key == Keyboard.left; f.caret[] = f.all[] ? 0 : max(f.caret[] - 1, 0); f.all[] = false
    elseif k.key == Keyboard.right; f.caret[] = f.all[] ? n : min(f.caret[] + 1, n); f.all[] = false
    elseif k.key == Keyboard.home; f.caret[] = 0; f.all[] = false
    elseif k.key == Keyboard._end; f.caret[] = n; f.all[] = false
    elseif mods.ctrl && k.key == Keyboard.a; f.all[] = true
    elseif mods.ctrl && k.key == Keyboard.c; try clipboard(ui, f.text[]) catch end
    elseif mods.ctrl && k.key == Keyboard.v; edit!(f, replace((try clipboard(ui) catch; "" end), r"\s+" => " "))
    end
    return true
end
