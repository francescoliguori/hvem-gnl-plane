# Empty replacement: the Gmsh library for Windows does not load it.
module HDF5_jll
const PATH_list = String[]
const LIBPATH_list = String[]
is_available() = false
end
