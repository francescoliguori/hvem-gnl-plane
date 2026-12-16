# Last part of the build: removal of what only a developer needs, PlaneHVEM with its data, licences.
import TOML
include("licences.jl")

const CPU = "haswell,-rdrnd"                                   # processors from 2013 on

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

const MANIFEST = """<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<assembly manifestVersion="1.0" xmlns="urn:schemas-microsoft-com:asm.v1">
  <application xmlns="urn:schemas-microsoft-com:asm.v3"><windowsSettings>
    <activeCodePage xmlns="http://schemas.microsoft.com/SMI/2019/WindowsSettings">UTF-8</activeCodePage>
  </windowsSettings></application>
</assembly>
"""
"Make the program read its own path as UTF-8: without it the folder could not have accented letters"
function set_manifest(file)
    h = ccall((:BeginUpdateResourceW, "kernel32"), stdcall, Ptr{Cvoid}, (Cwstring, Cint), file, 0); h == C_NULL && error("cannot open $file")
    ok = ccall((:UpdateResourceW, "kernel32"), stdcall, Cint, (Ptr{Cvoid}, Ptr{Cvoid}, Ptr{Cvoid}, UInt16, Ptr{UInt8}, UInt32),
        h, Ptr{Cvoid}(24), Ptr{Cvoid}(1), 0x0409, MANIFEST, sizeof(MANIFEST))
    ok != 0 && ccall((:EndUpdateResourceW, "kernel32"), stdcall, Cint, (Ptr{Cvoid}, Cint), h, 0) != 0 ||
        error("cannot write the manifest of $file")
end

function finish_libraries(out)
    depot = joinpath(out, "share", "julia")
    trim(joinpath(depot, "artifacts"))
    strip_debug(joinpath(out, "lib", "julia", "sys.dll"))
    copy_characters(depot)
    without_console(joinpath(out, "bin", "PlaneHVEM.exe"))
end

"Run `f` with the linker and the libraries that Julia needs to compile a package, which are then removed from the program"
function with_linker(f, out)
    julia = normpath(Sys.BINDIR, ".."); added = String[]
    for (folder, pattern) in (("libexec/julia", r"^lld\.exe$"), ("lib", r"\.a$"), ("lib/julia", r"\.a$")), n in readdir(joinpath(julia, folder))
        to = joinpath(out, folder, n); occursin(pattern, n) && !isfile(to) || continue
        cp(joinpath(julia, folder, n), to); push!(added, to)
    end
    try f() finally foreach(x -> rm(x; force=true), added) end
end

"Copy PlaneHVEM and its data into the program, and compile it there"
function install_package(out, root)
    depot = joinpath(out, "share", "julia"); share = joinpath(out, "share", "PlaneHVEM"); packages = joinpath(depot, "packages")
    foreach(d -> rm(d; recursive=true, force=true), (share, packages, joinpath(depot, "compiled"), joinpath(depot, "logs")))
    mkpath(share)
    for (from, to) in ((root, "PlaneHVEM"), (joinpath(root, "packaging", "Terminal"), "PlaneHVEMTerminal"))
        mkpath(joinpath(packages, to))
        for f in ("Project.toml", "src", "ext"); ispath(joinpath(from, f)) && cp(joinpath(from, f), joinpath(packages, to, f)); end
    end
    terminal = joinpath(packages, "PlaneHVEMTerminal"); mkpath(joinpath(terminal, "scripts")); cp(joinpath(root, "main.jl"), joinpath(terminal, "main.jl"))
    for f in readdir(joinpath(root, "scripts")); endswith(f, ".jl") && cp(joinpath(root, "scripts", f), joinpath(terminal, "scripts", f)); end
    for d in ("data", "assets", "scripts"); cp(joinpath(root, d), joinpath(share, d)); end
    cp(joinpath(root, "README.md"), joinpath(out, "README.md"); force=true)
    cp(joinpath(root, "packaging", "PlaneHVEM.ico"), joinpath(out, "PlaneHVEM.ico"); force=true)

    foreach(n -> set_manifest(joinpath(out, "bin", n)), ("PlaneHVEM.exe", "PlaneHVEM-terminal.exe"))
    program = joinpath(root, "packaging", "Program"); environment = joinpath(share, "environment"); mkpath(environment)
    cp(joinpath(program, "Project.toml"), joinpath(environment, "Project.toml"))
    manifest = TOML.parsefile(joinpath(program, "Manifest.toml"))
    for (name, entries) in manifest["deps"], e in entries
        haskey(e, "path") && (e["path"] = "../../julia/packages/" * name)
    end
    open(io -> TOML.print(io, manifest), joinpath(environment, "Manifest.toml"), "w")

    code = "A = only(m for (k, m) in Base.loaded_modules if k.name == \"PlaneHVEMApp\"); A.load(A.WINDOW); A.load(A.TERMINAL)"
    clean = filter(p -> !startswith(p[1], "JULIA"), collect(ENV))
    with_linker(() -> run(setenv(`$(joinpath(out, "bin", "julia.exe")) --startup-file=no -e $code`, [clean; "JULIA_CPU_TARGET" => CPU; "JULIA_DEPOT_PATH" => depot])), out)
    rm(joinpath(depot, "logs"); recursive=true, force=true)
    collect_licences(out, joinpath(program, "Manifest.toml"), root)
end
