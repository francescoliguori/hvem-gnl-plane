# Last part of the build: data files, licences, and removal of what only a developer needs.
include("licences.jl")

"Remove headers, import libraries, manuals and the demonstration models of Makie"
function trim(artifacts)
    for d in readdir(artifacts; join=true)
        for sub in ("include", "cmake", "share/doc", "share/man", "share/gtk-doc", "share/info", "share/locale")
            rm(joinpath(d, sub); recursive=true, force=true)
        end
        isdir(joinpath(d, "lib")) && for (folder, _, files) in walkdir(joinpath(d, "lib")), f in files
            endswith(f, r"\.(a|lib|la|pc|cmake|o)") && rm(joinpath(folder, f))
        end
        isfile(joinpath(d, "brain.stl")) || continue
        for f in readdir(d)
            f in ("fonts", "icons", "logo.png") || rm(joinpath(d, f); recursive=true)
        end
    end
end

"Remove the debugging information of the compiled code"
strip_debug(file) = run(`$(joinpath(dirname(PackageCompiler.get_compiler_cmd().exec[1]), "strip.exe")) --strip-debug $file`)

"Characters already drawn for Makie, which otherwise downloads them at the first start"
function copy_characters(depot)
    for d in DEPOT_PATH, (folder, _, files) in walkdir(joinpath(d, "scratchspaces")), f in files
        occursin("texture_atlas", f) || continue
        to = joinpath(depot, relpath(folder, d)); mkpath(to); cp(joinpath(folder, f), joinpath(to, f); force=true)
        return
    end
    error("the characters of Makie are not in the depot: open the window once")
end

"Change the subsystem of a Windows program from console to window"
function without_console(file)
    b = read(file)
    at = Int(reinterpret(UInt32, b[0x3d:0x40])[1]) + 24 + 68 + 1
    b[at] in (0x02, 0x03) || error("unexpected subsystem in $file")
    b[at] = 0x02
    write(file, b)
end

function finish(out, root)
    depot = joinpath(out, "share", "julia"); share = joinpath(out, "share", "PlaneHVEM")
    trim(joinpath(depot, "artifacts"))
    strip_debug(joinpath(out, "lib", "julia", "sys.dll"))
    copy_characters(depot)
    rm(share; recursive=true, force=true); mkpath(share)
    for d in ("data", "assets", "scripts"); cp(joinpath(root, d), joinpath(share, d)); end
    cp(joinpath(root, "README.md"), joinpath(out, "README.md"); force=true)
    cp(joinpath(root, "packaging", "PlaneHVEM.ico"), joinpath(out, "PlaneHVEM.ico"); force=true)
    without_console(joinpath(out, "bin", "PlaneHVEM.exe"))
    collect_licences(out, joinpath(root, "packaging", "PlaneHVEMApp", "Manifest.toml"), root)
end
