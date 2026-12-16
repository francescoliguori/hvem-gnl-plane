# Rows of the panel on the left, shared by the pages.

mutable struct Side
    a::App
    width::Int
    y::Float64
    bad::Set{String}
end

function Side(a::App)
    ui = a.ui; W = side_width(ui.size[][1])
    box!(ui, area(ui, (w, h) -> (0, TOPBAR + 1, W, h - TOPBAR - STATUSBAR - 1)); fill=:panel, z=UNDER)
    line!(ui, lift(q -> [Point2f(W + 0.5, STATUSBAR), Point2f(W + 0.5, q[2] - TOPBAR)], ui.size))
    s = Side(a, W, TOPBAR + 12.0, Set{String}()); a.view = merge(a.view, (; bad=s.bad))
    return s
end
inner(s::Side) = s.width - 32
put(s::Side, x, w, h, dy=0) = (t = s.y + dy; area(s.a.ui, (_, _) -> (x, t, w, h)))
at_foot(s::Side, up, h) = area(s.a.ui, (_, H) -> (16, H - STATUSBAR - up, inner(s), h))
room(s::Side) = s.a.ui.size[][2] - STATUSBAR - 72 - s.y

function rule!(s::Side)
    t = s.y + 10; W = s.width; s.y += 20
    line!(s.a.ui, lift(q -> [Point2f(16, q[2] - t - 0.5), Point2f(W - 16, q[2] - t - 0.5)], s.a.ui.size))
end
function heading!(s::Side, t)
    text_in!(s.a.ui, put(s, 16, inner(s), 24), fit_text(t, inner(s), 13, :bold); weight=:bold, colour=:text)
    s.y += 28
end

function title!(s::Side, name)
    ui = s.a.ui; q = put(s, 16, inner(s), 26); t = fit_text(name, inner(s) - 16, 17, :bold); s.y += 30
    text_in!(ui, q, t; size=17, weight=:bold, colour=:text)
    s.a.dirty && own!(ui, scatter!(ui.scene, lift(r -> [Point2f(r.origin[1] + text_width(t, 17, :bold) + 12,
        r.origin[2] + 13)], q); color=ui.colours[:accent], markersize=7, inspectable=false))
end

function note!(s::Side, text; most=4, colour=:muted)
    for l in split(wrap_text(text, inner(s), 13; most=most), '\n')
        text_in!(s.a.ui, put(s, 16, inner(s), 19), l; colour=colour); s.y += 19
    end
end

"`use(text)` returns false if the value is wrong, and the status bar then shows `check`"
function field_row!(use, s::Side, label, value; tip="", check="", enabled=Observable(true),
    width=s.width < 288 ? 80 : 92)
    a = s.a
    text_in!(a.ui, put(s, 16, inner(s), 30), label)
    q = put(s, s.width - 16 - width, width, 30)
    s.y += 36
    t = Observable(String(value))
    field!(a.ui, q, t; enabled=enabled, tip=tip) do x
        ok = use(x) !== false
        ok ? delete!(s.bad, label) : push!(s.bad, label)
        ok || (a.message = label * " " * check)
        ok && a.phase == :ready && (a.message = "Ready")
        a.view.show_status(); ok
    end
    return t
end

function positive_row!(get, set, s::Side, label; kw...)
    num(x) = replace(string(x), r"\.0$" => "")
    field_row!(s, label, num(get()); check="must be a positive number", kw...) do x
        v = parse_number(x); (v === nothing || v <= 0) && return false
        v == get() || set(v); true
    end
end

function checkbox!(change, ui, q, label, ticked::Bool; tip="")
    b = part(ui, q, (X, Y, W, H) -> (X, Y + (H - 16) / 2, 16, 16)); state = Observable(ticked); c = ui.colours
    w = widget!(ui, q; click=_ -> (state[] = !state[]; change(state[])), tip=tip)
    p = box!(ui, b; fill=:surface, stroke=:strong, radius=3)
    own!(ui, onany((v, h) -> (p.color = c[v ? :fill : :surface]; p.strokecolor = c[v ? :fill : h ? :accent :
        :strong]), state, w.hovered; update=true)...)
    i = icon_in!(ui, b, :check; size=14, colour=c[:onfill])
    own!(ui, on(v -> (i.visible = v), state; update=true))
    text_in!(ui, q, label; pad=24)
end

function list_row!(click, s::Side, icon, name, note, chosen::Bool; close=nothing, tip="")
    ui = s.a.ui; q = put(s, 10, s.width - 20, 30); c = ui.colours; s.y += 32
    w = widget!(ui, q; click=_ -> click(), tip=tip); p = box!(ui, q; fill=:panel, radius=6)
    paint!(ui, p, lift(h -> c[chosen || h ? :soft : :panel], w.hovered))
    icon_in!(ui, q, icon; size=18, colour=c[chosen ? :accent : :text2], align=:left, pad=6)
    right = close === nothing ? 6 : 32; nw = min(text_width(note, 13), 0.55inner(s))
    text_in!(ui, q, fit_text(name, s.width - 20 - 34 - right - nw - 8, 13, :medium); pad=34, weight=:medium,
        colour=:text)
    note == "" || text_in!(ui, part(ui, q, (x, y, W, h) -> (x, y, W - right, h)), fit_text(note, nw + 1, 13);
        colour=:muted, align=:right)
    close === nothing || button!(close, ui, part(ui, q, (x, y, W, h) -> (x + W - 28, y + 3, 24, 24));
        icon=:close, iconsize=16, tip="Remove")
end

main_button!(f, s::Side, label; icon=nothing, tip="", enabled=true) = button!(f, s.a.ui, at_foot(s, 56, 40);
    label=label, icon=icon, style=:fill, size=14, tip=tip, enabled=Observable(enabled))
