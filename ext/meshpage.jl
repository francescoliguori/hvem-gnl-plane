# Page for generating and choosing the meshes, and passage from one page to another.

const MESH_ICON = Dict("structured" => :mesh_quads, "cut grid" => :mesh_cut, "explicit" => :mesh_lines,
    "polygons" => :logo, "quadrilaterals" => :mesh_quads_free, "triangles" => :mesh_triangles)
mesh_icon(m) = MESH_ICON[m["type"] == "gmsh" ? get(m, "elements", "polygons") : m["type"]]

function go_page!(a::App, page)
    (running(a) || page == a.page || a.doc === nothing) && return
    leave_field!(a.ui) || return
    page == :mesh && isempty(a.doc["geometry"]["outline"]) && return fail_message!(a, P.update_outline!(a.doc) *
        ": the mesh needs a closed outline")
    page == :analysis && !a.synced && (read_problem!(a) || return)
    a.pending = []
    a.page = page
    a.rebuild = true
    a.limits = nothing
    a.phase == :error && (a.phase = solved(a) ? :done : :ready; a.message = "Ready")
end
fail_message!(a::App, text) = (a.phase = :error; a.message = text; a.rebuild = true; nothing)

function read_problem!(a::App)
    d = a.doc
    for (k, t) in (("constraints", "There are no constraints: select a side or a point in the page Draw, and fix it"), ("loads", "There are no loads: select a side or a point in the page Draw, and give it a force"),
                   ("mesh", "There is no mesh: generate one in the page Mesh"))
        isempty(d[k]) && (fail_message!(a, t); return false)
    end
    P.default_output!(d)
    p = P.problem_from(d, a.dir); k = something(findfirst(m -> m.name == a.meshname, p.meshes), p.default_mesh)
    mesh = get!(() -> P.build_mesh(p, p.meshes[k]), a.meshes, p.meshes[k].name)
    model = try a.busy = true; P.build_model(p, mesh; measure=a.settings.measure) finally a.busy = false end
    a.problem = p
    a.meshnumber = k
    a.synced = true
    a.kept = []
    a.critical = nothing
    n = length(p.outputs)
    a.quantities = (min(a.quantities[1], n), min(max(a.quantities[2], 1), n))
    isempty(a.settings.stop_output) || any(o -> o.name == a.settings.stop_output, p.outputs) ||
        (a.settings = changed(a.settings; stop_output="", stop_value=Inf))
    set_mesh!(a, mesh; model=model)
    return true
end

structured_possible(d) = length(d["geometry"]["outline"]) == 4 && isempty(P.holes_of(d))

function mesh_form!(a::App)
    f = a.form; isempty(f) || return f
    L = P.size_of(a.doc); h = nice_length(L / 12)
    f[:type] = structured_possible(a.doc) ? 1 : 2
    f[:elements] = 1
    f[:size] = h
    f[:hole] = isempty(P.holes_of(a.doc)) ? h : nice_length(h / 2)
    f[:cell] = h
    f[:n] = if structured_possible(a.doc)
        l = [P.curve_length(P.curve_of(a.doc, String(n))) for n in a.doc["geometry"]["outline"]]
        s = min(h, minimum(l[1:2]) / 2)
        [clamp(round(Int, l[k] / s), 1, 400) for k in 1:2]
    else; [10, 10]
    end
    return f
end

function generate!(a::App)
    (leave_field!(a.ui) && isempty(a.view.bad)) || return
    f = a.form; m = P.JSON.parse("{}"); el = P.GMSH_ELEMENTS[f[:elements]]
    if f[:type] == 1
        m["name"] = "quadrilaterals $(f[:n][1])x$(f[:n][2])"; m["type"] = "structured"; m["divisions"] = f[:n]
    elseif f[:type] == 2
        holes = !isempty(P.holes_of(a.doc)) && f[:hole] != f[:size]
        m["name"] = "free $el " * short_number(f[:size]) * (holes ? ", holes " * short_number(f[:hole]) : "")
        m["type"] = "gmsh"
        m["elements"] = el
        m["size"] = f[:size]
        holes && (m["hole_size"] = f[:hole])
    else
        m["name"] = "cut grid " * short_number(f[:cell]); m["type"] = "cut grid"; m["size"] = f[:cell]
    end
    name = m["name"]; t = deepcopy(a.doc); t["mesh"] = Any[m]; delete!(t, "default_mesh")
    p = P.problem_from(t, a.dir; complete=false); a.meshes[name] = P.build_mesh(p, p.meshes[1])
    any(q -> get(q, "name", "") == name, a.doc["mesh"]) || edit!(d -> push!(d["mesh"], m), a)
    a.meshname = name; a.synced = false; a.phase = :ready; a.message = "Mesh generated"; a.rebuild = true
end

function show_mesh!(a::App, name)
    haskey(a.meshes, name) || (p = P.problem_from(a.doc, a.dir; complete=false);
        a.meshes[name] = P.build_mesh(p, p.meshes[findfirst(m -> m.name == name, p.meshes)]))
    a.meshname == name || (a.synced = false)
    a.meshname = name; a.rebuild = true
end

function remove_mesh!(a::App, name)
    edit!(d -> (filter!(m -> m["name"] != name, d["mesh"]); get(d, "default_mesh", "") == name &&
        delete!(d, "default_mesh")), a)
    a.meshname == name && (a.meshname = isempty(a.doc["mesh"]) ? "" : a.doc["mesh"][end]["name"])
end

lost_holes(p, mesh) = [h.name for h in p.holes if (try P.hole_nodes(p, mesh, h); false catch; true end)]

function mesh_page!(a::App)
    ui = a.ui; c = ui.colours; d = a.doc; f = mesh_form!(a); s = Side(a)
    for (k, m) in enumerate(d["mesh"]); haskey(m, "name") || (m["name"] = "mesh $k"); end
    a.meshname == "" && !isempty(d["mesh"]) && (a.meshname = get(d, "default_mesh", d["mesh"][1]["name"]))
    if a.meshname != "" && !haskey(a.meshes, a.meshname)
        try show_mesh!(a, a.meshname)
            a.rebuild = false
        catch e
            a.phase = :error
            a.message = uppercasefirst(first(split(sprint(showerror, e), '\n')))
        end
    end
    mesh = get(a.meshes, a.meshname, nothing)
    spec = mesh === nothing ? nothing : d["mesh"][findfirst(m -> m["name"] == a.meshname, d["mesh"])]

    title!(s, d["name"]); rule!(s); heading!(s, "Type of mesh")
    can = structured_possible(d)
    can || f[:type] != 1 || (f[:type] = 2)
    type = Observable(f[:type])
    q = put(s, 16, inner(s), 32)
    s.y += 38
    segments!(ui, q, ["Structured", "Free", "Cut grid"], type; weights=[1.15, 0.8, 1.0], off=can ? 0 : 1)
    own!(ui, on(k -> (k == 1 && !can ? (a.message = "A structured mesh needs an outline of four sides and no holes"; a.phase = :error) : (f[:type] = k); a.rebuild = true), type))
    note!(s, (can ? "Quadrilaterals in rows, between four sides." : "",
        "Elements of the given size on any shape, generated with Gmsh.", "Square cells, cut along the outline and the holes.")[f[:type]]; most=2)
    s.y += 6
    if f[:type] == 1
        for k in 1:2
            field_row!(s, "Elements along $(d["geometry"]["outline"][k])", string(f[:n][k]);
                check="must be a positive integer") do x
                v = tryparse(Int, x); v !== nothing && v > 0 && (f[:n][k] = v; true)
            end
        end
    elseif f[:type] == 2
        for (k, (l, ic)) in enumerate((("Polygons", :logo), ("Quadrilaterals", :mesh_quads_free),
            ("Triangles", :mesh_triangles)))
            button!(() -> (f[:elements] = k; a.rebuild = true), ui, put(s, 16, inner(s), 34); label=l, icon=ic,
                style=:field, align=:left, active=Observable(f[:elements] == k),
                    tip=("Dual of the triangulation: one polygon around each of its vertices",
                        "Triangles joined in pairs; some triangles may remain", "Constant strain triangles: they need finer meshes")[k]); s.y += 38
        end
        s.y += 2; positive_row!(() -> f[:size], v -> (f[:size] = v), s, "Element size")
        isempty(P.holes_of(d)) || positive_row!(() -> f[:hole], v -> (f[:hole] = v), s, "Size at the holes")
    else
        positive_row!(() -> f[:cell], v -> (f[:cell] = v), s, "Cell size")
    end
    button!(() -> generate!(a), ui, put(s, 16, inner(s), 36, 2); label="Generate the mesh", style=:field,
        size=14)
    s.y += 46

    if mesh !== nothing
        p = P.problem_from(d, a.dir; complete=false)
        cut = spec["type"] == "cut grid" ? count(e -> is_cut(mesh, e, spec["size"]), mesh.elems) : 0
        n = extrema(length.(mesh.elems))
        for (l, v) in (("Elements", string(length(mesh.elems)) * (cut > 0 ? ", $cut cut" : "")),
            ("Sides of an element", n[1] == n[2] ? string(n[1]) : "$(n[1]) to $(n[2])"),
            ("Degrees of freedom", string(2size(mesh.X, 2))))
            r = put(s, 16, inner(s), 24)
            text_in!(ui, r, l)
            text_in!(ui, r, v; weight=:medium, colour=:text, align=:right)
            s.y += 24
        end
        lost = lost_holes(p, mesh)
        isempty(lost) || note!(s, "Too small for these elements, and ignored: " * join(lost, ", ");
            colour=:warning)
    end
    rule!(s); heading!(s, "Meshes of this problem"); isempty(d["mesh"]) && note!(s, "None yet.")
    most = max(1, floor(Int, room(s) / 32))
    M = d["mesh"]
    first_ = max(1, min(something(findfirst(m -> m["name"] == a.meshname, M), 1) - most + 2, length(M) - most +
        1))
    for m in M[first_:min(end, first_ + most - 1)]
        name = m["name"]
        list_row!(() -> show_mesh!(a, name), s, mesh_icon(m), name, "", name == a.meshname;
            close=() -> remove_mesh!(a, name))
    end
    main_button!(() -> go_page!(a, :analysis), s, "Continue to the analysis"; enabled=!isempty(d["mesh"]))

    card = page_card(a)
    ax = canvas!(a, card)
    head = part(ui, card, (x, y, w, h) -> (x, y + h - CARDBAR, w, CARDBAR))
    text_in!(ui, head, mesh === nothing ? "No mesh yet" : a.meshname; pad=16, weight=:bold, colour=:text)
    spec !== nothing && spec["type"] == "cut grid" &&
        text_in!(ui, head, "the shaded elements are cut by the outline or by a hole";
        pad=30 + text_width(a.meshname, 13, :bold), colour=:muted)
    button!(() -> fit_canvas!(a), ui, part(ui, head, (X, Y, w, _) -> (X + w - 40, Y + 8, 32, 32)); icon=:fit,
        tip="Fit to the window (F, or double click)")
    marks = Observable([GAPPT])
    if mesh === nothing
        b = body_rings(d)
        b === nothing || poly!(ax, [body_shape(b)]; color=c[:body], strokecolor=c[:outline], strokewidth=1.6,
            inspectable=false)
        redraw = (l, w) -> (marks[] = clip_strokes(drawn_symbols(d, to_pixels(l, w)), w))
    else
        X = mesh.X; at(i) = Point2f(X[1, i], X[2, i])
        if spec["type"] == "cut grid"
            shaded = [Makie.GeometryBasics.Polygon(at.(e)) for e in mesh.elems if is_cut(mesh, e, spec["size"])]
            isempty(shaded) || poly!(ax, shaded; color=c[:soft], strokewidth=0, inspectable=false)
        end
        linesegments!(ax, [at(i) for e in edge_list(mesh) for i in e]; color=c[a.dark ? :muted : :edges],
            linewidth=length(mesh.elems) > 3000 ? 0.5 : 0.9, inspectable=false)
        lines!(ax, loop_points(P.boundary_loops(mesh), X); color=c[:outline], linewidth=1.8, inspectable=false)
        places = symbol_places(P.problem_from(d, a.dir; complete=false), mesh)
        redraw = (l, w) -> (marks[] = clip_strokes(mesh_symbols(places, to_pixels(l, w), X, X), w))
    end
    line!(ui, marks; colour=:outline, width=1.5, z=20, joinstyle=:round, linecap=:round)
    own!(ui, onany(redraw, ax.finallimits, ax.scene.viewport)...)
    own!(ui, on(b -> Consume(guard(ui) do
        (b.button == Mouse.left && b.action == Mouse.press && on_canvas(a, events(ui.fig).mouseposition[])) ||
            return false
        t = time(); double = t - a.clock[:click] < 0.35; a.clock[:click] = t; double && fit_canvas!(a); double
    end), events(ui.fig).mousebutton; priority=900))
    return (; body=nothing, ax)
end

is_cut(m::P.Mesh, e, h) = length(e) != 4 || abs(P.polygon_area(m.X[:, e]) - h^2) > 1e-6 * h^2
