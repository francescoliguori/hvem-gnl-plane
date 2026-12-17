# Use of the program during the compilation, so that the functions of the libraries are compiled in advance.
push!(LOAD_PATH, joinpath(@__DIR__, "Program"))
using GLMakie, NativeFileDialog, Gmsh, PlaneHVEM, PlaneHVEMTerminal, PlaneHVEMApp
const W = Base.get_extension(PlaneHVEM, :PlaneHVEMGLMakieExt)
a = PlaneHVEM.gui(; visible=false, wait=false)
let A = PlaneHVEMApp
    A.open_splash("Version 0"); sleep(1); A.close_splash(); while A.SPLASH[] != 0; sleep(0.05); end
end
for file in ("cook", "tapered_a", "strip_axial_load"), type in (:nonlinear, :buckling)
    W.open_problem!(a, example(file)); W.set!(a; type=type, max_steps=8); W.run!(a)
    while W.running(a); W.turn!(a); sleep(0.01); end
    W.turn!(a); W.go!(a, 2); W.turn!(a)
    for page in (:draw, :mesh, :analysis); W.go_page!(a, page); W.turn!(a); end
end
W.go_page!(a, :mesh); W.turn!(a); W.mesh_form!(a)[:type] = 2; W.generate!(a); W.turn!(a)
GLMakie.Makie.colorbuffer(a.glscreen); close(a.glscreen)
