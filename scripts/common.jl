# What the scripts share: options, meshes, tables and output files.
using PlaneHVEM, LinearAlgebra, Printf, Statistics
const P = PlaneHVEM

"""
Options of a script: folder of the results, `light` to leave out the finest meshes, strain measures to use (empty: those of the
paper), `references` to calculate again the reference solutions, which are otherwise read from `references.json`.
"""
Base.@kwdef struct Options
    output::String = "results"
    light::Bool = false
    strains::Vector{Symbol} = Symbol[]
    references::Bool = false
end

const STRAIN_LABEL = Dict(:green_lagrange => "green-lagrange", :edge => "edge", :biot => "biot")
strains(o::Options) = isempty(o.strains) ? [:green_lagrange, :biot] : o.strains
"The edge measure has the law of the Green-Lagrange one, and the same reference"
law(strain) = strain == :biot ? :biot : :green_lagrange

"Mesh given node by node: in the folder of the scripts, or in that of the examples"
function script_mesh(name)
    f = P.resource("scripts", "meshes", name * ".json")
    return P.read_explicit_mesh(P.parse_json(isfile(f) ? f : P.resource("data", "meshes", name * ".json")),
        "mesh $name")
end
grid(p::Problem, nx, ny) = P.structured_mesh(p, nx, ny)
dof(m::Mesh) = 2size(m.X, 2)

references(name) = P.parse_json(P.resource("scripts", "references.json"))[name]

csv_field(x) = x isa AbstractString && occursin(r"[,\"]", x) ? "\"" * replace(x, "\"" => "\"\"") * "\"" : string(x)
function write_table(o::Options, name, header, rows)
    mkpath(o.output); f = joinpath(o.output, name * ".csv")
    open(f, "w") do io
        println(io, join(csv_field.(header), ",")); foreach(r -> println(io, join(csv_field.(r), ",")), rows)
    end
    println("  written: ", normpath(f))
    return rows
end

"""
    solution_at(p, mesh, strain, λ; first_increment, step_growth) -> level, model

Solution of the problem at the load factor λ: the path is followed beyond λ, and Newton's iterations at fixed load start from its
last point before λ.
"""
function solution_at(p::Problem, mesh::Mesh, strain, λ; first_increment=0.02, step_growth=1.2, max_steps=600)
    sol = solve(p, mesh; settings=Settings(measure=strain, max_load_factor=λ, first_increment=first_increment,
        step_growth=step_growth, max_steps=max_steps))
    isempty(sol.levels) && error("no solution at the load factor $λ: $(sol.message)")
    return sol.levels[end], sol.model
end

order(e1, n1, e2, n2) = log(e1 / e2) / log(sqrt(n2 / n1))

function read_options(args)
    o = Dict{Symbol,Any}(); rest = String[]
    for a in args
        if a == "--light"; o[:light] = true
        elseif a == "--references"; o[:references] = true
        elseif startswith(a, "--output="); o[:output] = String(split(a, "="; limit=2)[2])
        elseif startswith(a, "--strain=")
            o[:strains] = map(split(split(a, "="; limit=2)[2], ",")) do s
                haskey(P.MEASURE_NAMES, s) || P.fail("the strain must be one of: " *
                    join(sort(collect(keys(P.MEASURE_NAMES))), ", ") * "; separate more than one with commas")
                P.MEASURE_NAMES[s]
            end
        else; push!(rest, a)
        end
    end
    return Options(; o...), rest
end

function run_script(f, args=ARGS)
    o, rest = read_options(args)
    isempty(rest) || (println("unknown option: ", rest[1],
        "; the options are --output=FOLDER, --light, --strain=..., --references"); exit(1))
    f(o)
end
