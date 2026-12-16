# Empty replacement: the file dialogs use GTK on Linux only.
module GTK3_jll
const PATH_list = String[]
const LIBPATH_list = String[]
is_available() = false
end
