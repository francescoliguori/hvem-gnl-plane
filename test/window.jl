# Test of the window, with a hidden one driven by simulated mouse and keyboard events. It needs the packages of the window:
#   julia -t 4,1 --project=app test/window.jl
using GLMakie, NativeFileDialog, Gmsh, PlaneHVEM, Test, LinearAlgebra
const P = PlaneHVEM
const W = Base.get_extension(PlaneHVEM, :PlaneHVEMGLMakieExt)

e(a) = events(a.ui.fig)
function click(a, x, y)                                     # x from the left, y from the top
    e(a).mouseposition[] = (Float64(x), a.ui.size[][2] - y)
    for s in (Mouse.press, Mouse.release); e(a).mousebutton[] = Makie.MouseButtonEvent(Mouse.left, s); end
    W.turn!(a)
end
function key(a, k)
    for s in (Keyboard.press, Keyboard.release); e(a).keyboardbutton[] = Makie.KeyEvent(k, s); end; W.turn!(a)
end
write_text(a, s) = foreach(c -> e(a).unicode_input[] = c, s)
function wait_for(a, f; most=120)
    t = time(); while !f() && time() - t < most; sleep(0.01); W.turn!(a); end; W.turn!(a); @test f()
end
finish(a) = wait_for(a, () -> !W.running(a))

@testset "meshes generated with Gmsh" begin
    seg(a, b) = Dict("type" => "segment", "from" => a, "to" => b)
    body(mesh) = problem_from(Dict("geometry" => Dict("points" => Dict("A" => [0, 0], "B" => [10, 0],
        "C" => [10, 3], "D" => [6, 7], "E" => [0, 7], "O" => [6, 3], "M" => [2.2, 7]),
            "curves" => Dict("base" => seg("A", "B"), "right" => seg("B", "C"), "round" => Dict("type" => "arc", "from" => "C", "to" => "D", "centre" => "O"), "top" => seg("D", "E"), "left" => seg("E", "A")),
            "outline" => ["base", "right", "round", "top", "left"],
            "holes" => [Dict("name" => "pin", "type" => "circle", "centre" => [3, 3.5], "radius" => 1.3), Dict("type" => "ellipse", "centre" => [7, 3], "semi_axes" => [0.6, 1.5], "angle" => 30)]),
        "material" => Dict("E" => 1, "nu" => 0.3, "thickness" => 1), "constraints" => [Dict("on" => "base", "fix" => ["x", "y"])],
        "loads" => [Dict("at" => "M", "force" => [1e-3, 0]), Dict("on" => "pin", "force" => [0, 1e-2])], "mesh" => mesh))
    exact = 70 - (1 - π / 4) * 16 - π * 1.3^2 - π * 1.5 * 0.6
    for (el, n) in (("polygons", 3:12), ("quadrilaterals", 3:4), ("triangles", 3:3)), (h, tol) in ((0.5, 2e-3),
        (0.25, 5e-4))
        p = body(Dict("type" => "gmsh", "elements" => el, "size" => h, "hole_size" => h / 2))
        sol = solve(p; nonlinear=false)
        m = sol.mesh
        @test sum(P.polygon_area(m.X[:, e]) for e in m.elems) ≈ exact rtol = tol
        @test all(e -> length(e) in n, m.elems) && all(e -> P.spurious_modes(e) == 0, sol.model.els)
        # the loaded point is a node
        @test norm(m.X[:, P.nearest_node(m, [2.2, 7])] - [2.2, 7]) < 1e-9
        @test [sum(sol.model.Pdead[1:2:end]), sum(sol.model.Pdead[2:2:end])] ≈ [1e-3, 1e-2]
        @test all(i -> abs(norm(m.X[:, i] - [3, 3.5]) - 1.3) < 0.01, P.hole_nodes(p, m, p.holes[1])[1])
    end
    coarse, fine = (length(build_mesh(q, q.meshes[1]).elems) for q in (body(Dict("type" => "gmsh",
        "size" => 1)), body(Dict("type" => "gmsh", "size" => 1, "refine" => [Dict("at" => "A", "size" => 0.1, "distance" => 2)]))))
    @test fine > 1.2coarse
end

@testset "drawing in the window" begin
    a = PlaneHVEM.gui(; visible=false, wait=false); W.turn!(a)
    at(x, y) = (p = W.px_of(a)(Point2f(x, y)); W.turn!(a); click(a, p[1], a.ui.size[][2] - p[2]); W.turn!(a))
    function tick(tip)
        w = a.ui.widgets[findfirst(w -> w.tip == tip, a.ui.widgets)].rect[]
        click(a, w.origin[1] + 8, a.ui.size[][2] - w.origin[2] - w.widths[2] / 2)
        W.turn!(a)
    end
    click(a, 1130, 600); @test a.page == :draw
    for p in ((0, 0), (16, 0), (16, 4), (8, 12), (0, 12), (0, 0)); at(p...); end
    @test length(a.doc["geometry"]["outline"]) == 5 && isempty(a.pending)
    key(a, Keyboard.c)
    at(4, 5)
    at(6, 5)
    @test a.item == (:hole, "hole 1") && a.doc["geometry"]["holes"][1]["radius"] == 2
    key(a, Keyboard.a)
    at(16, 4)
    at(8, 12)
    at(14, 10)
    key(a, Keyboard.v)
    at(12, 8)
    @test a.item[1] == :curve
    key(a, Keyboard.delete)
    @test length(a.doc["geometry"]["outline"]) == 5 && any(c -> c["type"] == "arc",
        values(a.doc["geometry"]["curves"]))
    at(8, 0)
    tick("No displacement in the direction x")
    tick("No displacement in the direction y")
    @test a.doc["constraints"][1]["fix"] == ["x", "y"]
    W.go_page!(a, :analysis); W.turn!(a); @test a.page == :draw && a.phase == :error
    at(4, 12); W.edit!(d -> P.set_load!(d, a.item, :force, 30.0, 0.0), a); W.turn!(a); n = length(a.undo)
    W.undo!(a)
    @test isempty(a.doc["loads"])
    W.redo!(a)
    @test length(a.doc["loads"]) == 1 && length(a.undo) == n
    W.turn!(a)
    click(a, 144, 836); @test a.page == :mesh
    for (type, element) in ((2, 1), (2, 2), (2, 3), (3, 1))
        a.form[:type] = type
        a.form[:elements] = element
        W.generate!(a)
        W.turn!(a)
    end
    @test length(a.doc["mesh"]) == 4 && a.phase == :ready
    click(a, 144, 836); @test a.page == :analysis && length(a.problem.outputs) == 1
    key(a, Keyboard.f5)
    finish(a)
    u = a.levels[end].outputs[a.problem.outputs[1].name]
    W.choose_mesh!(a, 1)
    W.turn!(a)
    key(a, Keyboard.f5)
    finish(a)
    @test a.phase == :done; @test a.levels[end].outputs[a.problem.outputs[1].name] ≈ u rtol = 0.05
    f = joinpath(mktempdir(), "mine.json")
    a.ask_save = (_, _) -> f
    W.save_dialog!(a)
    @test !a.dirty && length(read_problem(f).meshes) == 4
    W.go_page!(a, :draw)
    W.turn!(a)
    W.edit!(d -> P.delete_item!(d, (:hole, "hole 1")), a; geometry=true)
    W.turn!(a)
    W.leave!(a, () -> W.new_drawing!(a))
    @test !isempty(a.ui.menu) && !isempty(a.doc["loads"])
    key(a, Keyboard.escape)
    close(a.glscreen)
end

@testset "dimensions and snapping in the window" begin
    a = PlaneHVEM.gui(; visible=false, wait=false); W.new_drawing!(a); W.turn!(a)
    function go(x, y)
        W.turn!(a)
        p = W.px_of(a)(Point2f(x, y))
        e(a).mouseposition[] = (Float64(p[1]), Float64(p[2]))
        W.turn!(a)
    end
    at(x, y) = (go(x, y); p = e(a).mouseposition[]; click(a, p[1], a.ui.size[][2] - p[2]); W.turn!(a))
    function type_value(s)
        @test a.editing > 0 && a.ui.focus !== nothing; write_text(a, s); key(a, Keyboard.enter); W.turn!(a)
    end
    pt(n) = P.point_at(a.doc, n)
    # horizontal, then vertical
    key(a, Keyboard.f8)
    @test a.ortho
    at(0, 0)
    at(12.2, 1.3)
    at(12.4, 6)
    @test pt("B") == [12, 0] && pt("C") == [12, 6]
    key(a, Keyboard.f8)
    at(4, 9)
    at(0, 9)
    go(0.1, 0.1)
    @test startswith(a.view.readout[], "end point")
    at(0.1, 0.1)
    @test length(a.doc["geometry"]["outline"]) == 5
    key(a, Keyboard.p)
    go(6.1, 0.1)
    @test startswith(a.view.readout[], "middle") && occursin("x 6", a.view.readout[])
    e(a).keyboardbutton[] = Makie.KeyEvent(Keyboard.left_shift, Keyboard.press)
    key(a, Keyboard.s)
    at(3, 3)
    go(7.3, 3.9)
    @test startswith(a.view.readout[], "ortho")
    key(a, Keyboard.escape)
    e(a).keyboardbutton[] = Makie.KeyEvent(Keyboard.left_shift, Keyboard.release)
    key(a, Keyboard.d)
    M = (pt("C") + pt("D")) / 2
    at(M...)
    @test a.measure.kind == :pair
    way() = W.proposed(a, Point2f(e(a).mouseposition[]), W.px_of(a))["direction"]
    for (d, w) in (([0.2, 0.5], "aligned"), ([0.5, 4], "horizontal"), ([0, -5], "horizontal"),
        ([6.5, 0.3], "vertical"), ([-7, 0.3], "vertical"))
        go((M + d)...)
        @test way() == w
    end
    at((M + [0.5, 3.2])...); type_value("6"); @test pt("C")[1] - pt("D")[1] ≈ 6 && pt("B")[1] ≈ pt("C")[1]
    at(6, 0)
    at(6, -1.5)
    type_value("14")
    @test pt("A") == [0, 0] && pt("B") ≈ [14, 0] && pt("C")[1] - pt("D")[1] ≈ 6
    key(a, Keyboard.c)
    at(4, 4)
    at(5, 4)
    key(a, Keyboard.d)
    at(4 + cosd(45), 4 + sind(45))
    at(6, 6)
    type_value("1.5")
    @test a.doc["geometry"]["holes"][1]["radius"] == 1.5
    at(0, 0); at(4, 4); at(2, -0.9); type_value("3"); @test a.doc["geometry"]["holes"][1]["centre"] ≈ [3, 4]
    key(a, Keyboard.v)
    at(10, 4)
    q = W.dimension_strokes(a.doc, P.dimensions_of(a.doc)[2], W.px_of(a))[2]
    pick() = (click(a, q[1], a.ui.size[][2] - q[2]); W.turn!(a))
    pick()
    @test a.item == (:dimension, "2") && a.editing == 0
    sleep(0.1)
    pick()
    @test a.editing == 2
    write_text(a, "-3")
    key(a, Keyboard.enter)
    W.turn!(a)
    @test P.dimensions_of(a.doc)[2]["value"] == 14 && a.editing == 0 && a.phase == :error
    n = length(P.dimensions_of(a.doc))
    a.item = (:dimension, "2")
    key(a, Keyboard.delete)
    @test length(P.dimensions_of(a.doc)) == n - 1
    W.undo!(a)
    @test length(P.dimensions_of(a.doc)) == n
    # press at the pixel p, move to the point (x, y), release
    function drag(p, x, y)
        e(a).mouseposition[] = (Float64(p[1]), Float64(p[2]))
        W.turn!(a)
        e(a).mousebutton[] = Makie.MouseButtonEvent(Mouse.left, Mouse.press)
        W.turn!(a)
        for t in (0.5, 1.0)
            r = p + t * (W.px_of(a)(Point2f(x, y)) - p)
            e(a).mouseposition[] = (Float64(r[1]), Float64(r[2]))
            W.turn!(a)
        end
        e(a).mousebutton[] = Makie.MouseButtonEvent(Mouse.left, Mouse.release); W.turn!(a)
    end
    number(k) = Point2f(W.dimension_strokes(a.doc, P.dimensions_of(a.doc)[k], W.px_of(a))[2])
    before = deepcopy(P.points_of(a.doc))
    u = length(a.undo)
    # only the number moves
    drag(number(2), 7, -2.5)
    @test P.points_of(a.doc) == before && P.dimensions_of(a.doc)[2]["value"] == 14 && length(a.undo) == u + 1
    @test isapprox(W.coordinates(a, number(2))[2], -2.5; atol=0.1)
    c = pt("C")
    drag(Point2f(W.px_of(a)(Point2f(c...))), c[1], 7)
    @test pt("C")[2] ≈ 7 && pt("B")[1] - pt("A")[1] ≈ 14 && pt("C")[1] - pt("D")[1] ≈ 6
    W.undo!(a); W.turn!(a); @test pt("C") ≈ c
    @test W.use_dimension!(a, 1, "6") && a.phase != :error
    f = joinpath(mktempdir(), "d.json")
    P.write_problem(f, a.doc, a.dir, a.settings)
    @test length(P.parse_json(f)["geometry"]["dimensions"]) == n
    close(a.glscreen)
end

@testset "meshes of the examples in the window" begin
    a = PlaneHVEM.gui(; visible=false, wait=false); W.turn!(a)
    for name in examples()
        W.open_problem!(a, example(name)); W.go_page!(a, :mesh); W.turn!(a); L = P.size_of(a.doc); n = length(a.doc["mesh"])
        types = W.structured_possible(a.doc) ? (1, 2, 3) : (2, 3)
        for t in types
            f = W.mesh_form!(a); f[:type] = t; f[:n] = [7, 3]; f[:size] = f[:cell] = L / 50; f[:hole] = L / 80
            W.generate!(a); W.turn!(a); @test a.phase != :error
            W.go_page!(a, :analysis); W.turn!(a); @test a.page == :analysis && a.problem.meshes[a.meshnumber].name == a.meshname
            W.go_page!(a, :mesh); W.turn!(a)
        end
        @test length(a.doc["mesh"]) == n + length(types)
        for m in [m["name"] for m in a.doc["mesh"]][1:end-1]; W.remove_mesh!(a, m); W.turn!(a); end
        W.go_page!(a, :analysis); W.turn!(a); @test a.page == :analysis && a.phase != :error
    end
    close(a.glscreen)
end

@testset "notice of a newer version" begin
    a = PlaneHVEM.gui(; visible=false, wait=false); W.turn!(a)
    tips() = [w.tip for w in a.ui.widgets]; notice() = any(t -> startswith(t, "Open the page of the new version"), tips())
    for (tag, newer) in ("" => false, "v" * P.RELEASE => false, "v0.0.9" => false, "not a version" => false, "v99.1.0" => true)
        wait(W.check_version!(a; latest=() -> tag)); W.turn!(a); @test notice() == newer
    end
    @test a.newer == "99.1.0"; a.newer = ""; a.rebuild = true; W.turn!(a); @test !notice()
    close(a.glscreen)
end

@testset "buckling in the window" begin
    a = PlaneHVEM.gui(; visible=false, wait=false); W.turn!(a)
    W.open_problem!(a, example("strip_axial_load"))
    W.turn!(a)
    W.set!(a; type=:buckling, modes=5)
    a.rebuild = true
    W.turn!(a)
    @test W.modal(a)
    key(a, Keyboard.f5)
    finish(a)
    @test a.phase == :done && length(a.stations) == 5 && isapprox(a.load_factor[2:4], [1, 9, 25]; rtol=0.05) &&
        a.factor == 10
    key(a, Keyboard.right)
    @test a.at == 2 && a.view.curve.now[] == 2 && occursin("mode 2 of 5", a.view.step.sub[])
    key(a, Keyboard._end)
    @test a.at == 5
    key(a, Keyboard.right)
    @test a.at == 5
    @test extrema(a.view.body.vals[]) == (0.0f0, 1.0f0) || maximum(a.view.body.vals[]) ≈ 1
    f = joinpath(mktempdir(), "m.csv")
    W.write_modes(a, f)
    @test length(readlines(f)) == 6 && occursin("buckling(p", W.julia_commands(a))
    W.body_picture(a, f * ".png")
    @test filesize(f * ".png") > 1000
    # the critical load is shown with the path
    W.set!(a; type=:nonlinear)
    a.rebuild = true
    W.turn!(a)
    key(a, Keyboard.f5)
    finish(a)
    @test !W.modal(a) && a.phase == :done && abs(W.known_critical(a) - 0.9987) < 1e-4
    W.choose_mesh!(a, 1); W.turn!(a); @test W.known_critical(a) === nothing
    W.open_problem!(a, example("strip_roll_up"))
    W.set!(a; type=:buckling)
    a.rebuild = true
    W.turn!(a)
    key(a, Keyboard.f5)
    finish(a)
    @test a.phase == :error && occursin("couples", a.message)
    W.open_problem!(a, example("tapered_a"))
    W.turn!(a)
    key(a, Keyboard.f5)
    while length(a.U) < 12
        sleep(0.02)
        W.turn!(a)
    end
    a.cancel[] = true
    finish(a)
    @test a.phase == :stopped
    # loads at the displacement in view
    k = length(a.stations)
    n = a.view.curve.value[]
    @test n[1] != "" && isapprox(W.parse_number(n[2]), W.parse_number(n[1]); rtol=0.05)
    W.go_page!(a, :draw); a.item = (:curve, "top"); a.rebuild = true; W.turn!(a); @test a.phase != :error
    close(a.glscreen)
end

@testset "window" begin
    a = PlaneHVEM.gui(; visible=false, wait=false)
    click(a, 300, 300); @test a.page == :analysis && a.problem.name == "Cook's membrane" && a.phase == :ready
    click(a, 144, 836); finish(a)
    @test a.phase == :done && round(W.station_value(a, a.stations[a.at], 1), digits=3) == 9.156
    key(a, Keyboard.k); @test length(a.kept) == 1
    key(a, Keyboard.left); @test a.at == 13
    key(a, Keyboard._4); @test a.component == 4 && a.view.body.crange[][1] == 0
    key(a, Keyboard.t)
    @test a.dark
    key(a, Keyboard.l)
    @test a.stacked
    key(a, Keyboard.l)
    key(a, Keyboard.t)
    click(a, 144, 211); @test !isempty(a.ui.menu); key(a, Keyboard.escape); @test isempty(a.ui.menu)
    c = a.view.curve
    p = W.to_pixels(c.ax.finallimits[], c.ax.scene.viewport[])(c.pts[][6])
    click(a, p[1], 900 - p[2])
    @test a.at == 6
    click(a, 230, 394)
    write_text(a, "abc")
    key(a, Keyboard.enter)
    @test !isempty(a.view.bad) && a.settings.max_load_factor == 1
    key(a, Keyboard.f5); @test !W.running(a)               # no analysis with a wrong value
    click(a, 230, 394)
    write_text(a, "0.5")
    key(a, Keyboard.enter)
    @test isempty(a.view.bad) && a.settings.max_load_factor == 0.5 && a.stale
    key(a, Keyboard.space); wait_for(a, () -> !a.playing); @test a.at == length(a.stations)

    dir = mktempdir(); a.ask_save = (name, kind) -> joinpath(dir, name)
    for k in 1:3; W.export!(a, k); end
    W.save_dialog!(a)
    @test length(readdir(dir)) == 4 && all(f -> filesize(joinpath(dir, f)) > 100, readdir(dir))
    @test read_problem(joinpath(dir, "cook.json")).settings.max_load_factor == 0.5
    bad = joinpath(dir, "bad.json"); write(bad, "{\"name\": 1"); a.ask_open = () -> bad
    a.dirty = false
    click(a, 385, 24)
    W.turn!(a)
    @test a.phase == :error && a.problem.name == "Cook's membrane"

    W.open_problem!(a, example("shallow_arch")); W.turn!(a); key(a, Keyboard.f5)
    wait_for(a, () -> length(a.U) > 20)
    key(a, Keyboard.escape)
    finish(a)
    @test a.phase == :stopped && W.solved(a)
    W.open_problem!(a, example("strip_transverse_load"))
    W.turn!(a)
    W.set!(a; type=:linear)
    key(a, Keyboard.f5)
    finish(a)
    @test a.linear && a.phase == :done
    close(a.glscreen)
end

@testset "values at the nodes and time of the analysis" begin
    a = PlaneHVEM.gui(; visible=false, wait=false); W.turn!(a)
    W.open_problem!(a, example("cook")); W.turn!(a)
    W.set!(a; type=:nonlinear, max_steps=4); W.turn!(a); key(a, Keyboard.f5); finish(a)
    @test occursin("time of the analysis", a.message) && a.seconds > 0
    key(a, Keyboard.p); @test a.probing
    b = a.view.body; to = W.to_pixels(b.ax.finallimits[], b.ax.scene.viewport[]); x = b.nodes[]
    pixel(i) = to(Point2f(x[1, i], x[2, i]))
    for i in (5, 9)
        q = pixel(i); click(a, q[1] + 2, a.ui.size[][2] - q[2] + 2)
    end
    @test a.probes == [5, 9]
    U = a.U[end]; c = W.node_points(a)
    @test all(length(c[i]) >= 1 for i in axes(x, 2))
    row = [t[] for t in a.view.body.probe_cells[3]]
    @test row[2] == "9" && row[3] == W.show_number(U[17]) && row[4] == W.show_number(U[18])
    @test row[5] == W.show_number(sum(b.values[][c[9]]) / length(c[9]))
    key(a, Keyboard._4); @test a.view.body.probe_cells[1][5][] == "von Mises"
    q = pixel(5); click(a, q[1], a.ui.size[][2] - q[2]); @test a.probes == [9]
    key(a, Keyboard.p); @test !a.probing && isempty(a.probes) && a.view.body.probe_count[] == 0
    @test all(t[] == "" for row in a.view.body.probe_cells for t in row)
    @test W.duration(0.0432) == "0.043 s" && W.duration(12.3) == "12 s" && W.duration(119.7) == "2 min 0 s"
    close(a.glscreen)
end

@testset "displacement maps, bands, reactions, table of the nodes, middle button" begin
    a = PlaneHVEM.gui(; visible=false, wait=false); W.turn!(a)
    W.open_problem!(a, example("shallow_arch")); W.turn!(a)
    W.set!(a; type=:nonlinear, max_steps=6); W.turn!(a); key(a, Keyboard.f5); finish(a)
    U = a.U[end]; d = P.map_points(a.smap, a.model, U) - P.map_points(a.smap, a.model, zero(U))
    key(a, Keyboard._5); @test a.view.body.values[] ≈ d[1, :]
    key(a, Keyboard._7); @test a.view.body.values[] ≈ vec(hypot.(d[1, :], d[2, :])) && W.quantity_name(a) == "|U|"
    key(a, Keyboard.b); @test a.bands && length(unique(a.view.body.cmap[])) <= 12
    key(a, Keyboard.r); r = a.view.body.reaction_cells
    @test a.view.body.reaction_count[] == 3 && r[2][1][] == "left hinge" && r[4][1][] == "Sum of the loads"
    key(a, Keyboard.r); @test a.view.body.reaction_count[] == 0 && all(t[] == "" for row in r for t in row)
    key(a, Keyboard.r)
    sol = P.reactions(a.problem, a.model, U, a.load_factor[end])
    @test abs(sum(x[2] for x in sol)) < 1e-8 * abs(sol[1][2])
    @test abs(sum(x[3] for x in sol)) < 1e-8 * abs(sol[3][3])
    a.probes = [5, 40]; lines = split(W.node_table(a, ","), "\n"; keepempty=false)
    @test length(lines) == length(a.stations) + 1 && length(split(lines[2], ",")) == 1 + 2 * 6
    @test parse(Float64, split(lines[end], ",")[2]) == U[9]
    W.copy!(a, "x", "Values"); @test a.message in ("Values copied", "The clipboard cannot be used now")
    b = a.view.body.ax; l = b.finallimits[]; v = b.scene.viewport[]; p = v.origin .+ v.widths ./ 2
    e(a).mouseposition[] = Tuple(Float64.(p)); e(a).mousebutton[] = Makie.MouseButtonEvent(Mouse.middle, Mouse.press)
    e(a).mouseposition[] = Tuple(Float64.(p .+ (40, 0))); e(a).mousebutton[] = Makie.MouseButtonEvent(Mouse.middle, Mouse.release)
    W.turn!(a); @test b.finallimits[].origin[1] ≈ l.origin[1] - 40 * l.widths[1] / v.widths[1] rtol = 1e-3
    close(a.glscreen)
end
