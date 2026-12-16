# Description of a problem (geometry, material, constraints, loads, mesh, analysis) and its JSON file.
# The format is documented in README.md.

const Pt = Vector{Float64}

"Straight segment or circular arc from `a` to `b`; an arc runs counter-clockwise unless `clockwise` is true"
struct Curve
    name::String
    kind::Symbol                 # :segment | :arc
    a::Pt
    b::Pt
    centre::Pt
    clockwise::Bool
end

radius(c::Curve) = norm(c.a - c.centre)
start_angle(c::Curve) = atan(c.a[2] - c.centre[2], c.a[1] - c.centre[1])
function opening(c::Curve)
    Δ = mod(atan(c.b[2] - c.centre[2], c.b[1] - c.centre[1]) - start_angle(c), 2π)
    return c.clockwise ? (Δ == 0 ? -2π : Δ - 2π) : (Δ == 0 ? 2π : Δ)
end
curve_length(c::Curve) = c.kind == :segment ? norm(c.b - c.a) : radius(c) * abs(opening(c))

function curve_point(c::Curve, t)
    c.kind == :segment && return c.a + t * (c.b - c.a)
    θ = start_angle(c) + t * opening(c)
    return c.centre + radius(c) * [cos(θ), sin(θ)]
end

"Distance of the point p from the curve and fraction t of the length at the closest point"
function locate(c::Curve, p)
    if c.kind == :segment
        d = c.b - c.a; t = clamp(dot(p - c.a, d) / dot(d, d), 0.0, 1.0)
    else
        Δ = opening(c); θ = atan(p[2] - c.centre[2], p[1] - c.centre[1]) - start_angle(c)
        t = mod(Δ > 0 ? θ : -θ, 2π) / abs(Δ)
        t > 1 && (t = norm(p - c.a) < norm(p - c.b) ? 0.0 : 1.0)       # outside the arc: the closest end
    end
    return norm(p - curve_point(c, t)), t
end

struct Hole
    name::String
    kind::Symbol                 # :circle | :ellipse | :outline
    centre::Pt
    axes::Pt
    angle::Float64               # inclination of the first axis [degrees]
    curves::Vector{String}
end

"Where a constraint, a load or an output is applied: the node closest to a point, the nodes on a curve or on a hole, or given nodes"
struct Place
    kind::Symbol                 # :at | :on | :hole | :nodes
    label::String
    point::Pt
    nodes::Vector{Int}
end

struct Support
    place::Place
    dirs::Vector{Int}            # 1 = x, 2 = y
end

struct Load
    place::Place
    force::Pt
    imperfection::Pt
    couple::Float64
    iscouple::Bool
end

struct Output
    name::String
    place::Place
    quantity::Symbol             # :x | :y | :rotation
    scale::Float64
end

struct MeshSpec
    name::String
    kind::Symbol                 # :structured | :explicit | :cut | :gmsh
    divisions::Tuple{Int,Int}
    mesh::Union{Nothing,Mesh}
    options::Dict{String,Any}
end

Base.@kwdef struct Settings
    type::Symbol = :nonlinear              # :linear | :nonlinear | :buckling
    measure::Symbol = :green_lagrange
    max_load_factor::Float64 = 1.0
    first_increment::Float64 = 0.05
    max_steps::Int = 200
    tolerance::Float64 = 1e-4
    step_growth::Float64 = 1.2
    max_displacement_increment::Float64 = Inf
    load_levels::Vector{Float64} = Float64[]
    stop_output::String = ""
    stop_value::Float64 = Inf
    modes::Int = 4
    quadratic::Bool = false
end

struct Reference
    name::String
    load_factor::Vector{Float64}
    values::Dict{String,Vector{Float64}}
    critical::Float64                           # first critical load factor, NaN if it is not given
end

struct Problem
    name::String
    description::String
    units::String
    points::Dict{String,Pt}
    curves::Dict{String,Curve}
    outline::Vector{String}
    holes::Vector{Hole}
    material::Material
    supports::Vector{Support}
    loads::Vector{Load}
    meshes::Vector{MeshSpec}
    settings::Settings
    outputs::Vector{Output}
    references::Vector{Reference}
    default_mesh::Int
    layout::Symbol                # first arrangement of the window: :side_by_side | :stacked
    source::Any                   # contents of the file, and its folder
    dir::String
end

const MEASURE_NAMES = Dict("green-lagrange" => :green_lagrange, "edge" => :edge, "biot" => :biot)

struct InputError <: Exception
    msg::String
end
Base.showerror(io::IO, e::InputError) = print(io, e.msg)
fail(msg) = throw(InputError(msg))

need(d, key, where) = haskey(d, key) ? d[key] : fail("\"$key\" is missing in $where")

"Stop at an unknown key, which is usually a misspelt one"
function only_keys(d, allowed, where)
    d isa AbstractDict || fail("$where must be an object { ... }")
    for k in keys(d)
        k in allowed || fail("unknown key \"$k\" in $where; the keys are: " * join(allowed, ", "))
    end
end

number(x, where) = x isa Real && !(x isa Bool) ? Float64(x) : fail("$where must be a number")
function pair(x, where)
    x isa AbstractVector && length(x) == 2 || fail("$where must be a list of two numbers")
    return [number(x[1], where), number(x[2], where)]
end

function read_point(x, points, where)
    x isa AbstractString || return pair(x, where)
    return haskey(points, x) ? points[x] : fail("point \"$x\" in $where is not among the points of the geometry")
end

function read_curve(name, d, points)
    where = "curve \"$name\""
    d isa AbstractDict || fail("$where must be an object { ... }")
    kind = need(d, "type", where)
    kind in ("segment", "arc") || fail("$where: the type must be \"segment\" or \"arc\"")
    only_keys(d, kind == "arc" ? ("type", "from", "to", "centre", "clockwise") : ("type", "from", "to"), where)
    a = read_point(need(d, "from", where), points, where); b = read_point(need(d, "to", where), points, where)
    if kind == "segment"
        a == b && fail("$where starts and ends at the same point")
        return Curve(name, :segment, a, b, [0.0, 0.0], false)
    end
    c = read_point(need(d, "centre", where), points, where)
    ra, rb = norm(a - c), norm(b - c)
    abs(ra - rb) <= 1e-6 * ra || fail("$where: the ends are not at the same distance from the centre ($ra and $rb)")
    return Curve(name, :arc, a, b, c, get(d, "clockwise", false) === true)
end

function read_hole(d, k, points, curves)
    d isa AbstractDict || fail("hole $k must be an object { ... }")
    name = string(get(d, "name", "hole $k")); where = "hole \"$name\""
    kind = need(d, "type", where)
    if kind == "circle"
        only_keys(d, ("name", "type", "centre", "radius"), where)
        r = number(need(d, "radius", where), "the radius of $where")
        return Hole(name, :circle, read_point(need(d, "centre", where), points, where), [r, r], 0.0, String[])
    elseif kind == "ellipse"
        only_keys(d, ("name", "type", "centre", "semi_axes", "angle"), where)
        return Hole(name, :ellipse, read_point(need(d, "centre", where), points, where),
                    pair(need(d, "semi_axes", where), "the semi-axes of $where"), number(get(d, "angle", 0),
                        "the angle of $where"), String[])
    elseif kind == "outline"
        only_keys(d, ("name", "type", "curves"), where)
        c = String.(need(d, "curves", where)); check_loop(c, curves, where)
        return Hole(name, :outline, [0.0, 0.0], [0.0, 0.0], 0.0, c)
    end
    fail("$where: the type must be \"circle\", \"ellipse\" or \"outline\"")
end

function oriented_loop(names, curves)
    same(p, q) = norm(p - q) <= 1e-9 * (1 + maximum(abs, p))
    rev(c) = Curve(c.name, c.kind, c.b, c.a, c.centre, !c.clockwise)
    cs = [curves[n] for n in names]
    length(cs) > 1 && !(same(cs[1].b, cs[2].a) || same(cs[1].b, cs[2].b)) && (cs[1] = rev(cs[1]))
    for k in 2:length(cs)
        same(cs[k-1].b, cs[k].a) || (cs[k] = rev(cs[k]))
        same(cs[k-1].b, cs[k].a) || return nothing
    end
    return same(cs[end].b, cs[1].a) ? cs : nothing
end

function check_loop(names, curves, where)
    for n in names
        haskey(curves, n) || fail("curve \"$n\" in $where is not among the curves of the geometry")
    end
    oriented_loop(names, curves) === nothing && fail("the curves of $where do not form a closed loop in the given order")
end

function read_place(d, points, curves, holes, where)
    count(k -> haskey(d, k), ("at", "on", "nodes")) == 1 ||
        fail("$where needs exactly one of \"at\" (a point), \"on\" (a curve), \"nodes\" (a list of nodes)")
    if haskey(d, "at")
        return Place(:at, d["at"] isa AbstractString ? d["at"] : string(d["at"]), read_point(d["at"], points,
            where), Int[])
    elseif haskey(d, "on")
        any(h -> h.name == d["on"], holes) && return Place(:hole, d["on"], Float64[], Int[])
        haskey(curves, d["on"]) || fail("curve \"$(d["on"])\" in $where is not among the curves of the geometry")
        return Place(:on, d["on"], Float64[], Int[])
    end
    return Place(:nodes, "nodes", Float64[], Int.(d["nodes"]))
end

function read_explicit_mesh(d, where)
    N = need(d, "nodes", where); E = need(d, "elements", where)
    isempty(N) && fail("$where has no nodes")
    X = reduce(hcat, [pair(p, "a node of $where") for p in N]); nn = size(X, 2)
    els = [Int.(e) for e in E]
    for (k, e) in enumerate(els), i in e
        1 <= i <= nn || fail("$where: element $k refers to node $i, but the nodes are numbered from 1 to $nn")
    end
    return check_mesh(Mesh(X, orient_ccw!(X, els)))
end

const GMSH_ELEMENTS = ("polygons", "quadrilaterals", "triangles")

function read_mesh(d, dir)
    d isa AbstractDict || fail("a mesh must be an object { ... }")
    name = string(get(d, "name", "mesh")); where = "mesh \"$name\""; none = Dict{String,Any}()
    kind = need(d, "type", where)
    if kind == "structured"
        only_keys(d, ("name", "type", "divisions"), where)
        n = need(d, "divisions", where)
        n isa AbstractVector && length(n) == 2 && all(x -> x isa Integer && x > 0, n) ||
            fail("$where: \"divisions\" must be a list of two positive integers")
        return MeshSpec(name, :structured, (n[1], n[2]), nothing, none)
    elseif kind == "explicit"
        only_keys(d, ("name", "type", "file", "nodes", "elements"), where)
        haskey(d, "file") || return MeshSpec(name, :explicit, (0, 0), read_explicit_mesh(d, where), none)
        path = joinpath(dir, d["file"])
        isfile(path) || fail("$where: the file $(d["file"]) does not exist")
        return MeshSpec(name, :explicit, (0, 0), read_explicit_mesh(parse_json(path), where), none)
    elseif kind == "cut grid"
        only_keys(d, ("name", "type", "size"), where)
        number(need(d, "size", where), "\"size\" in $where") > 0 || fail("$where: \"size\" must be positive")
        return MeshSpec(name, :cut, (0, 0), nothing, Dict{String,Any}(d))
    elseif kind == "gmsh"
        only_keys(d, ("name", "type", "elements", "size", "hole_size", "refine", "smoothing"), where)
        get(d, "elements", "polygons") in GMSH_ELEMENTS || fail("$where: \"elements\" must be one of: " *
            join(GMSH_ELEMENTS, ", "))
        number(need(d, "size", where), "\"size\" in $where") > 0 || fail("$where: \"size\" must be positive")
        number(get(d, "hole_size", 1), "\"hole_size\" in $where") > 0 ||
            fail("$where: \"hole_size\" must be positive")
        for r in get(d, "refine", Any[])
            only_keys(r, ("at", "size", "distance"), "\"refine\" of $where")
            foreach(k -> need(r, k, "\"refine\" of $where"), ("at", "size", "distance"))
        end
        return MeshSpec(name, :gmsh, (0, 0), nothing, Dict{String,Any}(d))
    end
    fail("$where: the type must be \"structured\", \"explicit\", \"cut grid\" or \"gmsh\"")
end

function read_settings(d, outputs)
    where = "the analysis"
    only_keys(d, ("type", "strain", "max_load_factor", "first_increment", "max_steps", "tolerance",
        "step_growth",
                  "max_displacement_increment", "load_levels", "stop", "modes", "buckling_problem"), where)
    kw = Dict{Symbol,Any}()
    t = get(d, "type", "nonlinear")
    t in ("linear", "nonlinear", "buckling") || fail("the type of the analysis must be \"linear\", \"nonlinear\" or \"buckling\"")
    kw[:type] = Symbol(t)
    if haskey(d, "modes")
        d["modes"] isa Integer && d["modes"] > 0 || fail("\"modes\" in $where must be a positive integer")
        kw[:modes] = d["modes"]
    end
    q = get(d, "buckling_problem", "linearised")
    q in ("linearised", "quadratic") || fail("\"buckling_problem\" must be \"linearised\" or \"quadratic\"")
    kw[:quadratic] = q == "quadratic"
    m = get(d, "strain", "green-lagrange")
    haskey(MEASURE_NAMES, m) || fail("\"strain\" must be one of: " * join(sort(collect(keys(MEASURE_NAMES))),
        ", "))
    kw[:measure] = MEASURE_NAMES[m]
    for k in (:max_load_factor, :first_increment, :tolerance, :step_growth, :max_displacement_increment)
        haskey(d, string(k)) || continue
        kw[k] = number(d[string(k)], "\"$k\" in $where"); kw[k] > 0 || fail("\"$k\" in $where must be positive")
    end
    haskey(d, "max_steps") && (kw[:max_steps] = Int(d["max_steps"]))
    haskey(d, "load_levels") && (kw[:load_levels] = sort([number(x, "a load level") for x in d["load_levels"]]))
    if haskey(d, "stop")
        w = "\"stop\" of the analysis"; only_keys(d["stop"], ("output", "value"), w)
        kw[:stop_output] = string(need(d["stop"], "output", w))
        kw[:stop_value] = number(need(d["stop"], "value", w), "the value of $w")
        any(o -> o.name == kw[:stop_output], outputs) ||
            fail("$w refers to the output \"$(kw[:stop_output])\", which is not defined")
    end
    return Settings(; kw...)
end

function parse_json(path)
    isfile(path) || fail("the file $path does not exist")
    try
        return JSON.parsefile(path)
    catch e
        fail("$(basename(path)) is not a valid JSON file: " * first(split(sprint(showerror, e), '\n')))
    end
end

"""
    read_problem(path) -> Problem

Read and check the description of a problem from a JSON file.
"""
read_problem(path::AbstractString) = problem_from(parse_json(path), dirname(abspath(path)))

"""
    problem_from(d, dir=pwd()) -> Problem

The same from a dictionary with the structure of the JSON file; the mesh files are searched in `dir`. With `complete=false`
the constraints, the loads and the mesh may be missing.
"""
function problem_from(d::AbstractDict, dir::AbstractString=pwd(); complete::Bool=true)
    if !complete
        d = merge(Dict{String,Any}("constraints" => [], "loads" => [], "mesh" => []), Dict{String,Any}(d))
    end
    only_keys(d, ("name", "description", "units", "geometry", "material", "constraints", "loads", "mesh",
        "analysis", "outputs", "reference", "layout", "default_mesh"), "the file")
    get(d, "layout", "side by side") in ("side by side", "stacked") ||
        fail("\"layout\" must be \"side by side\" or \"stacked\"")
    g = need(d, "geometry", "the file")
    only_keys(g, ("points", "curves", "outline", "holes", "dimensions"), "the geometry")
    points = Dict{String,Pt}(k => pair(v, "point \"$k\"") for (k, v) in need(g, "points", "the geometry"))
    curves = Dict{String,Curve}(k => read_curve(k, v, points) for (k, v) in get(g, "curves",
        Dict{String,Any}()))
    outline = String.(get(g, "outline", String[]))
    isempty(outline) || check_loop(outline, curves, "the outline")
    holes = Hole[read_hole(h, k, points, curves) for (k, h) in enumerate(get(g, "holes", Any[]))]

    m = need(d, "material", "the file"); only_keys(m, ("E", "nu", "thickness"), "the material")
    mat = Material(number(need(m, "E", "the material"), "E"), number(need(m, "nu", "the material"), "nu"),
                   number(need(m, "thickness", "the material"), "the thickness"))
    mat.E > 0 && mat.th > 0 || fail("E and the thickness must be positive")
    -1 < mat.ν <= 0.5 || fail("nu must be between -1 and 0.5")

    supports = Support[]
    for (k, c) in enumerate(need(d, "constraints", "the file"))
        w = "constraint $k"; only_keys(c, ("at", "on", "nodes", "fix"), w)
        f = need(c, "fix", w)
        f isa AbstractVector && !isempty(f) && all(in(("x", "y")), f) ||
            fail("\"fix\" in $w must be [\"x\"], [\"y\"] or [\"x\", \"y\"]")
        push!(supports, Support(read_place(c, points, curves, holes, w), [x == "x" ? 1 : 2 for x in f]))
    end
    complete && isempty(supports) && fail("there are no constraints")

    loads = Load[]
    for (k, c) in enumerate(need(d, "loads", "the file"))
        w = "load $k"; only_keys(c, ("at", "on", "force", "imperfection", "couple"), w)
        haskey(c, "force") != haskey(c, "couple") || fail("$w needs either \"force\" or \"couple\"")
        pl = read_place(c, points, curves, holes, w)
        if haskey(c, "force")
            push!(loads, Load(pl, pair(c["force"], "the force of $w"), pair(get(c, "imperfection", [0, 0]),
                "the imperfection of $w"), 0.0, false))
        else
            haskey(c, "imperfection") && fail("the imperfection of $w needs a \"force\"")
            pl.kind == :on && curves[pl.label].kind == :segment ||
                fail("the couple of $w must be applied on a segment")
            push!(loads, Load(pl, [0.0, 0.0], [0.0, 0.0], number(c["couple"], "the couple of $w"), true))
        end
    end
    complete && isempty(loads) && fail("there are no loads")

    outputs = Output[]
    quantities = Dict("displacement x" => :x, "displacement y" => :y, "rotation" => :rotation)
    for (k, c) in enumerate(get(d, "outputs", Any[]))
        w = "output $k"; only_keys(c, ("name", "at", "on", "nodes", "quantity", "scale"), w)
        q = need(c, "quantity", w)
        haskey(quantities, q) || fail("\"quantity\" in $w must be \"displacement x\", \"displacement y\" or \"rotation\"")
        pl = read_place(c, points, curves, holes, w)
        q == "rotation" && pl.kind != :on && fail("the rotation in $w needs a side (\"on\")")
        push!(outputs, Output(string(need(c, "name", w)), pl, quantities[q], number(get(c, "scale", 1.0),
            "the scale of $w")))
    end
    allunique(o.name for o in outputs) || fail("two outputs have the same name")

    ms = need(d, "mesh", "the file"); ms isa AbstractDict && (ms = [ms])
    complete && isempty(ms) && fail("there is no mesh")
    meshes = MeshSpec[read_mesh(x, dir) for x in ms]
    allunique(x.name for x in meshes) || fail("two meshes have the same name")
    first_ = haskey(d, "default_mesh") ? findfirst(x -> x.name == d["default_mesh"], meshes) : 1
    first_ === nothing && fail("\"default_mesh\" is \"$(d["default_mesh"])\", which is not the name of a mesh")
    for x in meshes
        x.kind == :structured && length(outline) != 4 &&
            fail("the structured mesh \"$(x.name)\" needs an outline of four curves")
        x.kind == :structured && !isempty(holes) && fail("the structured mesh \"$(x.name)\" cannot have holes")
    end

    refs = Reference[]
    for (k, r) in enumerate(get(d, "reference", Any[]))
        w = "reference $k"; only_ = haskey(r, "critical_load_factor") && !haskey(r, "load_factor")
        lam = only_ ? Float64[] : Float64.(need(r, "load_factor", w))
        vals = Dict{String,Vector{Float64}}(key => Float64.(v) for (key, v) in r if !(key in ("name",
            "load_factor", "critical_load_factor")))
        for (key, v) in vals
            any(o -> o.name == key, outputs) || fail("$w: \"$key\" is not the name of an output")
            length(v) == length(lam) || fail("$w: \"$key\" and \"load_factor\" have different lengths")
        end
        push!(refs, Reference(string(get(r, "name", "reference")), lam, vals,
            number(get(r, "critical_load_factor", NaN), "the critical load factor of $w")))
    end
    return Problem(string(get(d, "name", "problem")), string(get(d, "description", "")),
        string(get(d, "units", "")), points, curves,
                   outline, holes, mat, supports, loads, meshes,
                       read_settings(get(d, "analysis", Dict{String,Any}()), outputs),
                   outputs, refs, first_, get(d, "layout", "") == "stacked" ? :stacked : :side_by_side, d,
                       string(dir))
end

"Write a JSON value by hand-readable rules: what fits in a line stays in a line, the nodes and the elements of a mesh one per line"
function write_json(io::IO, x, indent::Int=0)
    text = JSON.json(x); pad = "  "^(indent + 1)
    if !(x isa Union{AbstractDict,AbstractVector}) || isempty(x) || (length(text) < 125 && indent > 0)
        print(io, replace(text, r"(\"(?:[^\"\\\\]|\\\\.)*\")|([,:])" => s -> length(s) == 1 ? s * " " : s))
        return
    end
    isdict = x isa AbstractDict
    println(io, isdict ? "{" : "[")
    for (k, v) in enumerate(isdict ? pairs(x) : x)
        print(io, pad)
        isdict ? (print(io, JSON.json(string(v[1])), ": "); write_json(io, v[2], indent + 1)) :
            write_json(io, v, indent + 1)
        println(io, k < length(x) ? "," : "")
    end
    print(io, "  "^indent, isdict ? "}" : "]")
end

"""
    write_problem(path, p; settings=p.settings)

Write the problem to a JSON file with the given settings of the analysis. If the file goes to another folder, the meshes that
were in files of their own are written inside it.
"""
write_problem(path::AbstractString, p::Problem; settings::Settings=p.settings) = write_problem(path, p.source,
    p.dir, settings)
function write_problem(path::AbstractString, source::AbstractDict, dir::AbstractString, settings::Settings)
    d = deepcopy(source); s = settings; d0 = Settings()
    a = get!(() -> Dict{String,Any}(), d, "analysis")
    isempty(get(d["geometry"], "dimensions", [0])) && delete!(d["geometry"], "dimensions")
    a["type"] = string(s.type)
    (haskey(a, "modes") || s.modes != d0.modes) && (a["modes"] = s.modes)
    (haskey(a, "buckling_problem") || s.quadratic) && (a["buckling_problem"] = s.quadratic ? "quadratic" :
        "linearised")
    (haskey(a, "strain") || s.measure != d0.measure) &&
        (a["strain"] = only(k for (k, v) in MEASURE_NAMES if v == s.measure))
    for k in (:max_load_factor, :first_increment, :max_steps, :tolerance, :step_growth)
        (haskey(a, string(k)) || getfield(s, k) != getfield(d0, k)) && (a[string(k)] = getfield(s, k))
    end
    isempty(s.load_levels) ? delete!(a, "load_levels") : (a["load_levels"] = s.load_levels)
    if normpath(dirname(abspath(path))) != normpath(dir)
        for m in (d["mesh"] isa AbstractDict ? (d["mesh"],) : d["mesh"])
            haskey(m, "file") || continue
            f = parse_json(joinpath(dir, m["file"])); delete!(m, "file")
            m["nodes"] = f["nodes"]; m["elements"] = f["elements"]
        end
    end
    open(io -> (write_json(io, d); println(io)), path, "w")
    return path
end

"Structured quadrilaterals of a region with four sides: the divisions are along the first and the second curve of the outline"
function structured_mesh(p::Problem, n1::Int, n2::Int)
    c = oriented_loop(p.outline, p.curves)
    P1, P2, P3, P4 = c[1].a, c[2].a, c[3].a, c[4].a
    function f(ξ, η)                                     # transfinite interpolation of the sides
        x = (1 - η) * curve_point(c[1], ξ) + η * curve_point(c[3], 1 - ξ)
        c[2].kind == :segment && c[4].kind == :segment && return x            # the other terms cancel
        l = curve_point(c[4], 1 - η) - ((1 - η) * P1 + η * P4)
        r = curve_point(c[2], η) - ((1 - η) * P2 + η * P3)
        return x + (1 - ξ) * l + ξ * r
    end
    return check_mesh(quad_grid(n1, n2, f))
end

function build_mesh(p::Problem, s::MeshSpec)
    s.kind == :explicit && return s.mesh
    s.kind == :structured && return structured_mesh(p, s.divisions...)
    s.kind == :cut && return cut_grid_mesh(p, s.options["size"])
    hasmethod(gmsh_mesh, Tuple{Problem,MeshSpec}) ||
        fail("mesh \"$(s.name)\": load Gmsh with \"using Gmsh\" before the meshes of type \"gmsh\"")
    return gmsh_mesh(p, s)
end

function gmsh_mesh end

"Nodes of the mesh on a curve of the geometry, in order along it, and their abscissae"
function side_nodes(msh::Mesh, c::Curve)
    L = maximum(maximum(msh.X, dims=2) - minimum(msh.X, dims=2))
    h = Dict{Int,Float64}()                              # longest boundary edge at each boundary node
    for (a, b) in boundary_edges(msh), i in (a, b)
        h[i] = max(get(h, i, 0.0), norm(msh.X[:, a] - msh.X[:, b]))
    end
    found = Tuple{Float64,Int}[]
    for (i, hi) in h
        d, t = locate(c, msh.X[:, i])
        # on an arc some nodes of a dual mesh are at the midpoints of chords of length up to 2 hi
        tol = 1e-8 * L + (c.kind == :arc ? 0.6 * hi^2 / radius(c) : 0.0)
        d <= tol && push!(found, (t, i))
    end
    isempty(found) && fail("no node of the mesh lies on the curve \"$(c.name)\"")
    sort!(found)
    return last.(found), first.(found) .* curve_length(c)
end

hole_centre(p::Problem, h::Hole) = h.kind == :outline ? sum(curve_point(c, 0.5) for c in oriented_loop(h.curves,
    p.curves)) / length(h.curves) : h.centre

"Nodes on the boundary of a hole, in order, and their abscissae"
function hole_nodes(p::Problem, msh::Mesh, h::Hole)
    loops = boundary_loops(msh)
    area(l) = abs(polygon_area(msh.X[:, l[1:end-1]]))
    outer = argmax(area.(loops))
    x = hole_centre(p, h)
    k = findfirst(i -> i != outer && inside_polygon(x, [msh.X[:, n] for n in loops[i][1:end-1]]),
        eachindex(loops))
    k === nothing && fail("the mesh has no nodes on the $(h.name): the hole is too small for its elements")
    n = loops[k][1:end-1]
    return n, [0.0; cumsum(norm(msh.X[:, n[i+1]] - msh.X[:, n[i]]) for i in 1:length(n)-1)]
end

function place_nodes(p::Problem, msh::Mesh, pl::Place)
    pl.kind == :on && return side_nodes(msh, p.curves[pl.label])
    if pl.kind == :hole
        h = only(h for h in p.holes if h.name == pl.label)
        return hole_nodes(p, msh, h)
    end
    pl.kind == :at && return [nearest_node(msh, pl.point)], Float64[]
    all(i -> 1 <= i <= size(msh.X, 2), pl.nodes) ||
        fail("a list of nodes refers to a node that is not in the mesh")
    return pl.nodes, Float64[]
end

"""
    build_model(p, msh; measure, imperfection=true) -> Model

Elements, constraints and loads of the problem on the mesh `msh`, with or without the forces given as imperfections.
"""
function build_model(p::Problem, msh::Mesh; measure::Symbol=p.settings.measure, imperfection::Bool=true)
    m = Model(msh, p.material; measure=measure)
    for s in p.supports, a in place_nodes(p, msh, s.place)[1], dir in s.dirs
        fix!(m, a, dir)
    end
    for l in p.loads
        ns, s = place_nodes(p, msh, l.place); force = imperfection ? l.force + l.imperfection : l.force
        if l.iscouple
            side_couple!(m, ns, s, l.couple)
        elseif l.place.kind == :on
            side_load!(m, ns, s, force)
        elseif l.place.kind == :hole
            x = msh.X[:, ns]; e = [norm(x[:, k] - x[:, mod1(k + 1, length(ns))]) for k in eachindex(ns)]
            for (k, a) in enumerate(ns)
                nodal_load!(m, a, force .* ((e[k] + e[mod1(k - 1, length(ns))]) / 2sum(e)))
            end
        else
            nodal_load!(m, ns[1], force)
        end
    end
    return m
end

function output_function(p::Problem, msh::Mesh, o::Output)
    ns, _ = place_nodes(p, msh, o.place)
    o.quantity == :rotation && return U -> o.scale * chord_rotation(msh, U, ns[1], ns[end])
    off = o.quantity == :x ? 1 : 0
    return U -> o.scale * mean(U[2a-off] for a in ns)
end
