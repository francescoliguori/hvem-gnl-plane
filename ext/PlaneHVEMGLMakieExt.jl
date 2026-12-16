# Graphical interface of PlaneHVEM, loaded with `using GLMakie, NativeFileDialog`.
module PlaneHVEMGLMakieExt

using PlaneHVEM, GLMakie, LinearAlgebra, Printf
import NativeFileDialog, JSON
import PlaneHVEM: Downloads
using PrecompileTools
import GLMakie.Makie: Observables
const P = PlaneHVEM

include("style.jl")
include("widgets.jl")
include("state.jl")
include("body.jl")
include("curve.jl")
include("side.jl")
include("modes.jl")
include("draw.jl")
include("dimension.jl")
include("meshpage.jl")
include("update.jl")
include("window.jl")
include("export.jl")
include("precompile.jl")
end
