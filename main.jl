# Use without the window:
#   julia --project=. main.jl                         menu
#   julia --project=. main.jl cook strip_roll_up      examples or scripts, by name
#   julia --project=. main.jl my_problem.json         a file of your own
#   julia --project=. main.jl --help                  options
foreach(f -> include(joinpath(@__DIR__, "scripts", f)), ("common.jl", "patch_test.jl", "order_test.jl",
    "distorted_strip.jl", "convergence.jl"))

const SCRIPTS = [patch_test => "patch test on four meshes",
    order_test => "order of the strain measures on single elements",
    distorted_strip => "strip on distorted meshes",
                 convergence_cook => "convergence, Cook's membrane",
                     convergence_axial_load => "convergence, strip under the axial load",
                     convergence_transverse_load => "convergence, strip under the transverse load",
                 convergence_critical_loads => "convergence, critical load factors of the strip",
                     convergence_roll_up => "convergence, roll-up"]

const USAGE = """
Usage: julia --project=. main.jl [names or files] [options]

The names are those of the list: examples, scripts, "examples", "scripts" or "all". Without names a menu appears.

  --list                 list of the examples and of the scripts
  --version              version of the program
  --output=FOLDER        folder of the results (default: results)
  --strain=NAME,...      green-lagrange, edge, biot (default: that of the file; for the scripts, those of the paper)
Input files only:
  --mesh=NAME            mesh of the file, by name or number, or "all" (default: the one chosen in the file)
  --type=NAME            linear, nonlinear, buckling (default: that of the file)
Scripts only:
  --light                leave out the finest meshes
  --references           calculate the reference solutions again, on meshes up to 640x64 (several minutes each)
"""

entries() = [[(name, read_problem(example(name)).name) for name in examples()];
    [(string(f), text) for (f, text) in SCRIPTS]]

function print_list()
    n = length(examples())
    for (k, (name, text)) in enumerate(entries())
        k == 1 && println("Input files"); k == n + 1 && println("\nScripts")
        @printf("  %2d  %-28s %s\n", k, name, text)
    end
end

function menu(io=stdin)
    print_list()
    println("\nNumbers or names separated by spaces, ranges such as 1-4, the path of a JSON file, or all. Enter to leave.")
    print("> "); names = first.(entries()); chosen = String[]
    for t in eachsplit(readline(io))
        r = match(r"^(\d+)(?:-(\d+))?$", t)
        r === nothing && (push!(chosen, t); continue)
        a = parse(Int, r[1]); b = r[2] === nothing ? a : parse(Int, r[2])
        1 <= a <= b <= length(names) || P.fail("$t is not in the list")
        append!(chosen, names[a:b])
    end
    return chosen
end

function expand(names)
    scripts = [string(f) for (f, _) in SCRIPTS]
    groups = Dict("all" => [examples(); scripts], "examples" => examples(), "scripts" => scripts)
    return unique(reduce(vcat, [get(groups, n, [n]) for n in names]; init=String[]))
end

file_name(parts...) = replace(join(parts, "_"), r"[^A-Za-z0-9.]+" => "_")

function run_input(path, o::Options; mesh="", type="")
    p = read_problem(path); name = splitext(basename(path))[1]; s = p.settings
    type == "" || type in ("linear", "nonlinear", "buckling") ||
        P.fail("the type must be linear, nonlinear or buckling")
    k = tryparse(Int, mesh)
    meshes = mesh == "" ? [p.default_mesh] : mesh == "all" ? eachindex(p.meshes) :
        [k === nothing ? something(findfirst(m -> m.name == mesh, p.meshes), 0) : k]
    all(i -> 1 <= i <= length(p.meshes), meshes) || P.fail("there is no mesh \"$mesh\"; the meshes are: " *
        join((m.name for m in p.meshes), ", "))
    kind = type == "" ? s.type : Symbol(type); println(p.name)
    for i in meshes, strain in (isempty(o.strains) ? [s.measure] : o.strains)
        M = build_mesh(p, p.meshes[i])
        label = p.meshes[i].name
        base = file_name(name, label, STRAIN_LABEL[strain])
        println("  ", label, ", ", STRAIN_LABEL[strain], ", ", length(M.elems), " elements, ", dof(M), " dof")
        if kind == :buckling
            b = buckling(p, M; measure=strain)
            for (j, λ) in enumerate(b.load_factor); @printf("    critical load factor %2d  %.6g\n", j, λ); end
            write_table(o, base * "_critical", ["mode", "critical load factor"], enumerate(b.load_factor))
            continue
        end
        sol = solve(p, M; measure=strain, nonlinear=kind == :nonlinear); names = [q.name for q in p.outputs]
        println("    ", sol.message, ", ", length(sol.load_factor) - 1, " steps")
        row(λ, v) = @printf("    load factor %-10.6g %s\n", λ,
            join(("$n = $(round(x; sigdigits=6))" for (n, x) in zip(names, v)), "   "))
        isempty(sol.levels) ? row(sol.load_factor[end], [sol.outputs[n][end] for n in names]) :
            foreach(l -> row(l.load_factor, [l.outputs[n] for n in names]), sol.levels)
        for l in limit_points(sol); @printf("    limit point  %.6g\n", sol.load_factor[l]); end
        write_table(o, base, ["load factor"; names], ([sol.load_factor[j];
            [sol.outputs[n][j] for n in names]] for j in eachindex(sol.load_factor)))
        isempty(sol.levels) || write_table(o, base * "_levels", ["load factor"; names],
            ([l.load_factor; [l.outputs[n] for n in names]] for l in sol.levels))
    end
end

function load_gmsh(path)
    hasmethod(P.gmsh_mesh, Tuple{Problem,P.MeshSpec}) && return
    any(m -> m isa AbstractDict && get(m, "type", "") == "gmsh", (d = get(P.parse_json(path), "mesh", []);
        d isa AbstractVector ? d : [d])) || return
    Base.find_package("Gmsh") === nothing && P.fail("$(basename(path)) has meshes of Gmsh: start Julia with --project=app instead of --project=.")
    @eval using Gmsh
end

function main(args)
    "--help" in args && return print(USAGE)
    "--list" in args && return print_list()
    "--version" in args && return println("PlaneHVEM ", P.RELEASE)
    o, rest = read_options(args); kw = Dict{Symbol,String}(); names = String[]
    for a in rest
        m = match(r"^--(mesh|type)=(.*)$", a)
        m !== nothing ? (kw[Symbol(m[1])] = m[2]) : startswith(a, "--") ?
            P.fail("unknown option $a; see --help") : push!(names, a)
    end
    names = expand(isempty(names) ? menu() : names)
    scripts = Dict(string(f) => f for (f, _) in SCRIPTS)
    known = examples()
    for n in names
        haskey(scripts, n) || n in known || isfile(n) ||
            P.fail("$n is neither in the list nor a file; see --list")
    end
    summary = Tuple{String,String,Float64}[]
    for n in names
        println("\n", "="^100); t = time(); ok = "done"
        try
            if haskey(scripts, n); scripts[n](o)
            else
                path = n in known ? example(n) : n
                load_gmsh(path)
                Base.invokelatest(run_input, path, o; kw...)
            end
        catch e
            e isa InterruptException && rethrow()
            ok = "failed: " * first(split(sprint(showerror, e), '\n'))
            println("  ", ok)
        end
        push!(summary, (n, ok, time() - t))
    end
    isempty(summary) && return
    println("\n", "="^100, "\nSummary, results in ", abspath(o.output))
    for (n, ok, t) in summary; @printf("  %-40s %7.1f s  %s\n", n, t, ok); end
    all(x -> x[2] == "done", summary) || exit(1)
end

"`main` with the exit code of the program: 1 after a wrong argument"
function run_main(args)
    try
        main(args)
        return 0
    catch e
        e isa P.InputError || rethrow()
        println(e.msg)
        return 1
    end
end

abspath(PROGRAM_FILE) == @__FILE__() && exit(run_main(ARGS))
