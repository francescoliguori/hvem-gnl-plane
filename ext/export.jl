# Files: open, save, pictures, curve, Julia commands; help.

function open_dialog!(a::App)
    running(a) && return
    leave!(a, () -> (f = a.ask_open(); isempty(f) || open_problem!(a, f)))
end

function leave!(a::App, next)
    a.dirty && a.page != :start || return next()
    s = a.ui.size[]
    open_menu!(a.ui, Rect2f(156, s[2] - 40, 240, 32), ["Save the changes first", "Leave without saving",
        "Stay here"]; width=240) do k
        k == 1 && (save_dialog!(a); a.dirty && return)
        k == 3 || (a.dirty = false; next())
    end
end

function chosen_path(a::App, name, kind)
    f = a.ask_save(name, kind)
    return isempty(f) || endswith(lowercase(f), "." * kind) ? f : f * "." * kind
end

function save_dialog!(a::App)
    leave_field!(a.ui) || return
    f = chosen_path(a, basename(a.path), "json"); isempty(f) && return
    P.write_problem(f, a.doc, a.dir, a.settings)
    a.dirty = false
    a.path = f
    a.rebuild = true
    a.phase == :error && (a.phase = :ready)
    say!(a, "Problem saved in $f")
end
say!(a::App, text) = (a.message = text; a.view.show_status())
copy!(a::App, text, what) = say!(a, try clipboard(a.ui, text); "$what copied" catch
    "The clipboard cannot be used now" end)

const EXPORTS = ["Picture of the body (PNG)", "Picture of the curve (PNG)", "Curve (CSV)",
    "Copy the Julia commands", "Values at the nodes (CSV)"]
function export_menu!(a::App, r)
    ks = [a.modal ? [1, 3, 4] : [1, 2, 3, 4]; isempty(a.probes) ? Int[] : [5]]
    names = [a.modal && k == 3 ? "Critical load factors (CSV)" : EXPORTS[k] for k in ks]
    open_menu!(k -> export!(a, ks[k]), a.ui, r, names; width=230, align=:right)
end

function export!(a::App, k)
    name = splitext(basename(a.path))[1] * "_" * replace(a.problem.meshes[a.meshnumber].name,
        r"[^A-Za-z0-9]+" => "_")
    if k == 4
        return copy!(a, julia_commands(a), "Julia commands")
    end
    f = chosen_path(a, name * (a.modal ? "_mode_$(a.at)" : "_body", "_curve", a.modal ? "_critical" : "", "",
        "_nodes")[k], k in (3, 5) ? "csv" : "png")
    isempty(f) && return
    k == 1 ? body_picture(a, f) : k == 2 ? curve_picture(a, f) : k == 5 ? write(f, node_table(a, ",")) :
        a.modal ? write_modes(a, f) : write_curve(a, f)
    say!(a, "Saved in $f")
end

"""
Displacements and stresses of the probed nodes at every step, or displacements of every mode, one line each; the stress at
a node is the mean on the elements around it
"""
function node_table(a::App, sep)
    v = a.view.body; v.corners[] === nothing && (v.corners[] = node_points(a)); c = v.corners[]
    elements = unique(searchsortedlast(a.smap.offset, q - 1) for i in a.probes for q in c[i])
    names = a.modal ? ["U1", "U2"] : ["U1", "U2", P.STRESS_NAMES...]
    lines = [join([a.modal ? ["mode", "critical load factor"] : ["load factor"];
        [n * " node $i" for i in a.probes for n in names]], sep)]
    for (k, s) in enumerate(a.stations)
        U = station_U(a, s); row = a.modal ? Any[k, a.load_factor[s.step]] : Any[station_load(a, s)]
        S = a.modal ? nothing : [P.map_stress(a.smap, a.model, U, j; linear=a.linear, elements) for j in 1:3]
        for i in a.probes
            push!(row, U[2i-1], U[2i])
            a.modal && continue
            x, y, t = (S[j][c[i]] for j in 1:3)
            append!(row, sum.((x, y, t, sqrt.(x .^ 2 .- x .* y .+ y .^ 2 .+ 3t .^ 2))) ./ length(x))
        end
        push!(lines, join(string.(row), sep))
    end
    return join(lines, "\n") * "\n"
end

function julia_commands(a::App)
    s = a.settings; d = a.problem.settings; inside = dirname(abspath(a.path)) == P.resource("data")
    file = inside ? "example(\"$(splitext(basename(a.path))[1])\")" : "raw\"$(abspath(a.path))\""
    ks = filter(k -> getfield(s, k) != getfield(d, k), collect(fieldnames(P.Settings)))
    lines = ["using PlaneHVEM", "p = read_problem($file)"]
    isempty(ks) || push!(lines, "s = Settings(; (k => getfield(p.settings, k) for k in fieldnames(Settings))..., " * join(["$k=$(repr(getfield(s, k)))" for k in ks], ", ") * ")")
    push!(lines, "sol = $(a.modal ? "buckling" : "solve")(p; mesh=$(repr(a.problem.meshes[a.meshnumber].name))$(isempty(ks) ? "" : ", settings=s"))")
    return join(lines, "\n") * "\n"
end

function write_curve(a::App, file)
    names = quantity_names(a)
    open(file, "w") do io
        println(io, join(names, ","))
        for s in a.stations; println(io, join([station_value(a, s, q) for q in 0:length(names)-1], ",")); end
    end
end

function body_picture(a::App, file)
    v = a.view.body; l = v.ax.finallimits[]; m = a.model.mesh; vp = v.ax.scene.viewport[].widths
    fig = Figure(size=(vp[1] + 130, vp[2] + 20), backgroundcolor=:white, fonts=(; regular=fontfile(:regular),
        bold=fontfile(:bold)))
    ax = Axis(fig[1, 1]; autolimitaspect=1, backgroundcolor=:white); hidedecorations!(ax); hidespines!(ax)
    x = v.nodes[]; loops = P.boundary_loops(m)
    a.ghost && lines!(ax, loop_points(loops, m.X); color="#868F9E", linewidth=1, linestyle=:dash)
    mesh!(ax, v.pts[], [GLMakie.GLTriangleFace(t...) for t in eachcol(a.smap.triangles)]; color=v.vals[],
        colormap=v.cmap[], colorrange=v.crange[],
          lowclip=first(v.cmap[]), highclip=last(v.cmap[]), FLAT...)
    v.lines_on[] && linesegments!(ax, [Point2f(x[1, i], x[2, i]) for e in v.edges for i in e];
        color=("#3A424E", 0.6), linewidth=0.8)
    lines!(ax, loop_points(loops, x); color="#1D232C", linewidth=1.4)
    Colorbar(fig[1, 2]; colormap=v.cmap[], limits=v.crange[], lowclip=first(v.cmap[]), highclip=last(v.cmap[]),
        label=quantity_name(a), height=Relative(0.6), size=12, spinewidth=0)
    limits!(ax, l)
    save(file, fig; px_per_unit=3)
end

function curve_picture(a::App, file)
    names = quantity_names(a); qy, qx = a.quantities; c = palette(false); l = a.view.curve.ax.finallimits[]
    fig = Figure(size=(560, 420), backgroundcolor=:white, fonts=(; regular=fontfile(:regular),
        bold=fontfile(:bold)))
    ax = Axis(fig[1, 1]; xlabel=pretty(names[qx+1]), ylabel=pretty(names[qy+1]), topspinevisible=false,
        rightspinevisible=false)
    lines!(ax, a.view.curve.pts[]; color=c[:accent], linewidth=2, label=curve_name(a))
    for (k, st) in zip(a.kept, KEPT_STYLE)
        lines!(ax, Point2f.(series(k, names[qx+1]), series(k, names[qy+1])); color=c[st[1]], linestyle=st[2],
            linewidth=2, label=k.name)
    end
    for r in references(a)
        x, y = series(r, names[qx+1]), series(r, names[qy+1])
        x === nothing || y === nothing || scatter!(ax, Point2f.(x, y); color=:white, strokecolor=:black,
            strokewidth=1, markersize=7, label=r.name)
    end
    limits!(ax, l); Legend(fig[2, 1], ax; orientation=:horizontal, framevisible=false)
    save(file, fig; px_per_unit=3)
end

const DRAW_HELP = [("Select, point, segment, arc, hole", "V, P, S, A, C"), ("Dimension", "D"),
    ("Ortho", "F8, or hold Shift"), ("Snap to the ends, to the grid", "F3, F9"), ("End the chain of segments",
    "Esc"), ("Delete the selected item", "Delete"), ("Undo, redo", "Ctrl+Z, Ctrl+Y"),
                   ("Move a point or a number", "drag with Select"),
                       ("Change a dimension", "click its number twice"), ("Fit to the window", "F"),
                       ("New, open, save", "Ctrl+N, Ctrl+O, Ctrl+S"), ("Theme", "T"),
                       ("Zoom, move the view", "wheel, drag with the right or middle button")]
const HELP = [("Run, stop", "F5, Esc"), ("Previous or next step", "left, right arrow"),
    ("First or last step", "Home, End"), ("Play or pause", "space"), ("S11, S22, S12, von Mises", "1, 2, 3, 4"),
              ("U1, U2, |U|", "5, 6, 7"), ("Colours in bands", "B"),
              ("Mesh lines, undeformed outline", "M, U"), ("Fit to the window", "F, double click"),
                  ("Values at the nodes, copy them", "P and click on the nodes, Ctrl+C"),
                  ("Reactions at the constraints", "R"),
                  ("Keep the curve", "K"), ("Side by side or stacked", "L"), ("Theme", "T"),
              ("Open, save, export", "Ctrl+O, Ctrl+S, Ctrl+E"), ("Go to a step", "click on the curve"),
                  ("Zoom, move", "wheel, drag with the left or middle button")]

function show_help!(a::App)
    ui = a.ui
    close_menu!(ui)
    n0 = length(ui.plots)
    help = a.page in (:draw, :mesh) ? DRAW_HELP : HELP
    W, H = 460, 30 * length(help) + 76
    s = ui.size[]
    r = Observable(Rect2f(s[1] - W - 12, s[2] - TOPBAR - H - 8, W, H))
    box!(ui, r; fill=:surface, stroke=:field, radius=8, z=1000)
    widget!(ui, r; layer=1)
    row(k, h=30) = Observable(Rect2f(r[].origin[1] + 20, r[].origin[2] + H - 46 - 30k, W - 40, h))
    text_in!(ui, row(0), "Mouse and keyboard"; size=15, weight=:bold, colour=:text, z=1001)
    for (k, (what, how)) in enumerate(help)
        text_in!(ui, row(k), what; z=1001)
        text_in!(ui, row(k), how; weight=:medium, colour=:text, align=:right, z=1001)
    end
    append!(ui.menu, ui.plots[n0+1:end]); resize!(ui.plots, n0)
end
