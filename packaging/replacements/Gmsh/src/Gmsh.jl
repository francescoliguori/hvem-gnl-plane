# The package Gmsh.jl keeps the full path of the library from the compilation, which does not exist on another computer.
# Here the library, already loaded by gmsh_jll from the folder of the program, is called by its name.
module Gmsh
import gmsh_jll
const API = replace(read(gmsh_jll.gmsh_api, String), "const lib = libgmsh" => "const lib = \"gmsh.dll\"")
occursin("const lib = \"gmsh.dll\"", API) || error("the interface of Gmsh has changed")
include_string(Gmsh, API, "gmsh.jl")
import .gmsh
export gmsh
end
