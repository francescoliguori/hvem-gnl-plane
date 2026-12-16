# Use of the program during the compilation, so that its functions are compiled in advance.
using PlaneHVEMApp, PlaneHVEM, GLMakie, NativeFileDialog, Gmsh
const W = Base.get_extension(PlaneHVEM, :PlaneHVEMGLMakieExt)
a = PlaneHVEM.gui(; visible=false, wait=false)
for file in ("cook", "tapered_a", "strip_axial_load"), type in (:nonlinear, :buckling)
    W.open_problem!(a, example(file)); W.set!(a; type=type, max_steps=8); W.run!(a)
    while W.running(a); W.turn!(a); sleep(0.01); end
    W.turn!(a); W.go!(a, 2); W.turn!(a)
    for page in (:draw, :mesh, :analysis); W.go_page!(a, page); W.turn!(a); end
end
GLMakie.Makie.colorbuffer(a.glscreen); close(a.glscreen)
PlaneHVEMApp.Terminal.main(["cook", "patch_test", "--output=" * mktempdir()])
