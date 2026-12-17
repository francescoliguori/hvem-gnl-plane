# A hidden window is used during the installation, to shorten the first start.
@compile_workload begin
    try
        a = P.gui(; visible=false, wait=false)
        for file in ("cook", "shallow_arch")
            open_problem!(a, P.example(file)); turn!(a)
            a.settings = changed(a.settings; max_steps=8); run!(a)
            t = time(); while running(a) && time() - t < 60; turn!(a); sleep(0.01); end
            turn!(a); go!(a, 2); a.component = 4; update_body!(a); keep_curve!(a); turn!(a)
            a.component = 7; a.bands = true; a.reacting = true; a.probes = [1]; update_body!(a); node_table(a, ",")
            a.bands = false; a.reacting = false; a.probes = Int[]
            switch_theme!(a)
            turn!(a)
            show_help!(a)
            close_menu!(a.ui)
            export_menu!(a, Rect2f(900, 800, 100, 30))
            close_menu!(a.ui)
            read_pointer!(a, Point2f(700, 400)); fit_body!(a); Makie.colorbuffer(a.glscreen)
        end
        open_problem!(a, P.example("strip_axial_load"))
        choose_mesh!(a, 1)
        a.settings = changed(a.settings; type=:buckling)
        turn!(a)
        run!(a)
        t = time(); while running(a) && time() - t < 60; turn!(a); sleep(0.01); end
        turn!(a); go!(a, 2); turn!(a)
        new_drawing!(a)
        turn!(a)
        for x in ([0, 0], [4, 0], [4, 3], [0, 3], [0, 0])
            place!(a, Float64.(x))
            turn!(a)
        end
        choose_tool!(a, :hole)
        place!(a, [2.0, 1.5])
        turn!(a)
        place!(a, [2.5, 1.5])
        turn!(a)
        a.tool = :select
        k = P.curves_of(a.doc)
        n = String.(keys(k))
        a.item = (:curve, n[1])
        edit!(d -> P.set_fixed!(d, a.item, true, true), a)
        turn!(a)
        sketch_move!(a, Point2f(700, 400))
        a.item = (:curve, n[3])
        edit!(d -> P.set_load!(d, a.item, :force, 0.0, -1.0), a)
        turn!(a)
        undo!(a)
        turn!(a)
        redo!(a)
        turn!(a)
        choose_tool!(a, :dimension)
        turn!(a)
        a.measure = (kind=:pair, from="A", to="B")
        sketch_move!(a, Point2f(700, 300))
        dimension_click!(a, Point2f(700, 300), px_of(a))
        turn!(a)
        leave_field!(a.ui)
        use_dimension!(a, 1, "5")
        turn!(a)
        choose_tool!(a, :segment)
        a.ortho = true
        push!(a.pending, [0.0, 0.0])
        sketch_move!(a, Point2f(690, 320))
        a.ortho = false
        a.pending = []
        turn!(a)
        go_page!(a, :mesh)
        turn!(a)
        a.form[:type] = 3
        a.form[:cell] = 0.5
        generate!(a)
        turn!(a)
        go_page!(a, :analysis)
        turn!(a)
        a.page = :start; a.rebuild = true; turn!(a)
        close(a.glscreen); GLMakie.closeall(; empty_shader=false)
    catch e
        @debug "PlaneHVEM: no window during the installation" exception = e
    end
    empty!(FONT); Makie.cleanup_globals()
end
