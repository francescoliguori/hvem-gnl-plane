# Collects the licences of the program and of the libraries that it contains in the folder `licences` of the program.
# Called by finish.jl; it stops if a library has no licence text.
import TOML, Pkg

const NOTICE = """
PlaneHVEM for Windows
=====================

The code of PlaneHVEM is by Francesco S. Liguori and Antonio Madeo, under the MIT licence (PlaneHVEM.txt).

This program also contains the Julia language and the libraries listed below. Two of them, Gmsh and UMFPACK, are under the GNU
General Public License, version 2 or later, and others are under version 3. The program as a whole is therefore distributed
under the GNU General Public License, version 3 (GPL-3.txt), without any warranty. The code of PlaneHVEM alone remains available
under the MIT licence.

Source code
-----------
PlaneHVEM, with the scripts that build this program: https://github.com/francescoliguori/hvem-gnl-plane
Julia, with the list of its libraries and their sources: https://github.com/JuliaLang/julia/tree/v$(VERSION)
Gmsh: https://gmsh.info/src
SuiteSparse (UMFPACK): https://github.com/DrTimothyAldenDavis/SuiteSparse
The other libraries: the recipes that build each version, with the address of its sources, are in
https://github.com/JuliaPackaging/Yggdrasil

Libraries
---------
"""

"Libraries whose licence is not in their binary package: the text, from the source, is in the folder texts"
const NO_TEXT = ["libcoremath.dll" => "CORE-MATH", "libzstd-1.dll" => "Zstandard"]

function collect_licences(out, manifest, root)
    folder = joinpath(out, "licences"); rm(folder; recursive=true, force=true); mkpath(joinpath(folder, "libraries")); mkpath(joinpath(folder, "packages"))
    cp(joinpath(root, "LICENSE"), joinpath(folder, "PlaneHVEM.txt"); force=true)
    cp(joinpath(Sys.BINDIR, "..", "LICENSE.md"), joinpath(folder, "Julia.md"); force=true)
    cp(joinpath(root, "packaging", "texts", "SuiteSparse.txt"), joinpath(folder, "SuiteSparse.txt"); force=true)
    cp(joinpath(root, "assets", "fonts", "OFL.txt"), joinpath(folder, "IBM-Plex-Sans.txt"); force=true)
    artifacts = joinpath(out, "share", "julia", "artifacts"); missing_ = String[]
    for d in readdir(artifacts; join=true)
        texts = joinpath(d, "share", "licenses")
        if isdir(texts)
            for l in readdir(texts); cp(joinpath(texts, l), joinpath(folder, "libraries", l); force=true); end
        elseif (k = findfirst(x -> isfile(joinpath(d, "bin", x[1])), NO_TEXT)) !== nothing
            to = joinpath(folder, "libraries", NO_TEXT[k][2]); mkpath(to)
            cp(joinpath(root, "packaging", "texts", NO_TEXT[k][2] * ".txt"), joinpath(to, "LICENSE.txt"); force=true)
        elseif any(f -> endswith(f, ".dll"), Iterators.flatten(last.(walkdir(d))))
            push!(missing_, d)
        end
    end
    isempty(missing_) || error("no licence for: " * join(missing_, ", "))
    cp(joinpath(folder, "libraries", "LinearElasticity", "LICENSE.md"), joinpath(folder, "GPL-3.txt"); force=true)
    packages = sort([(n, get(e[1], "version", ""), e[1]["uuid"]) for (n, e) in TOML.parsefile(manifest)["deps"] if haskey(e[1], "git-tree-sha1") || n == "Gmsh"])
    Pkg.activate(dirname(manifest))
    for (n, _, uuid) in packages
        endswith(n, "_jll") && continue
        dir = Base.locate_package(Base.PkgId(Base.UUID(uuid), n))
        src = dirname(dirname(dir)); files = filter(f -> occursin(r"^(licen[sc]e|copying)"i, f), readdir(src))
        for f in files; p = joinpath(folder, "packages", n * "-" * f); mkpath(dirname(p)); cp(joinpath(src, f), p; force=true); end
        isempty(files) && println("  no licence file in the package ", n)
    end
    open(joinpath(folder, "NOTICE.txt"), "w") do io
        print(io, NOTICE); foreach(((n, v, _),) -> println(io, rpad(n, 36), v), packages)
        println(io, "\nThe texts are in the folders `libraries` and `packages`.")
    end
end
