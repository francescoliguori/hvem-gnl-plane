# Empty replacement: the Gmsh library for Windows does not load it.
module METIS_jll
const PATH_list = String[]
const LIBPATH_list = String[]
is_available() = false
end
