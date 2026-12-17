# State of the window: the problem, the results and the choices of the user. The controls are rebuilt from it.

struct Kept
    name::String
    dof::Int
    load_factor::Vector{Float64}
    outputs::Dict{String,Vector{Float64}}
    levels::Vector{P.LoadLevel}
end

"A position of the step bar: a point of the path, or a solution at a prescribed load"
struct Station
    step::Int                            # number of the step, or of the first step beyond the prescribed load
    level::Int                           # number of the prescribed load, 0 for a point of the path
end

Base.@kwdef mutable struct App
    ui::Ui
    glscreen::Any = nothing
    dark::Bool
    page::Symbol = :start                    # :start | :draw | :mesh | :analysis
    doc::Any = nothing                       # description of the problem, as in the file
    dir::String = ""
    dirty::Bool = false
    synced::Bool = false
    undo::Vector{Any} = []
    redo::Vector{Any} = []
    tool::Symbol = :select                   # :select | :point | :segment | :arc | :hole | :dimension
    item::Any = nothing
    pending::Vector{P.Pt} = []
    grab::Any = nothing
    measure::Any = nothing
    editing::Int = 0                         # number of the dimension whose value is being typed, or 0
    grid::Float64 = 1.0
    snap::Bool = true
    ends::Bool = true
    middles::Bool = true
    ortho::Bool = false
    region::Any = nothing
    form::Dict{Symbol,Any} = Dict()
    meshes::Dict{String,P.Mesh} = Dict()
    meshname::String = ""
    problem::Union{Nothing,P.Problem} = nothing
    path::String = ""
    meshnumber::Int = 1
    settings::P.Settings = P.Settings()
    model::Any = nothing
    smap::Any = nothing
    busy::Bool = false                       # the model is being built, by several threads: no drawing meanwhile
    seconds::Float64 = 0.0                   # time of the last analysis, without the drawing
    phase::Symbol = :ready                   # :ready | :running | :done | :stopped | :failed | :error
    message::String = "Ready"
    stale::Bool = false
    linear::Bool = false
    modal::Bool = false
    critical::Any = nothing                  # (mesh, strain measure, first critical load factor), or nothing
    load_factor::Vector{Float64} = [0.0]
    U::Vector{Vector{Float64}} = []
    outputs::Dict{String,Vector{Float64}} = Dict()
    levels::Vector{P.LoadLevel} = []
    stations::Vector{Station} = []
    at::Int = 1
    kept::Vector{Kept} = []
    queue::Channel{Any} = Channel{Any}(Inf)
    cancel::Threads.Atomic{Bool} = Threads.Atomic{Bool}(false)
    component::Int = 1
    range::Int = 1                           # 1 this step, 2 whole path, 3 typed values
    typed::Tuple{Float64,Float64} = (0.0, 1.0)
    meshlines::Union{Nothing,Bool} = nothing # nothing: automatic
    ghost::Bool = true
    probing::Bool = false
    reacting::Bool = false
    bands::Bool = false
    probes::Vector{Int} = []                 # nodes whose values are shown
    stacked::Bool = false
    more::Bool = false
    quantities::Tuple{Int,Int} = (0, 1)      # vertical and horizontal axis: 0 load factor, k the output k
    factor::Float64 = 1.0
    limits::Any = nothing
    playing::Bool = false
    view::Any = nothing
    rebuild::Bool = false
    newer::String = ""                       # number of a newer version of the installed program
    clock::Dict{Symbol,Float64} = Dict(:map => 0.0, :play => 0.0, :click => 0.0, :drag => 0.0)
    ask_open::Any = () -> NativeFileDialog.pick_file(""; filterlist="json")
    ask_save::Any = (name, kind) -> NativeFileDialog.save_file(name; filterlist=kind)
end
App(ui, dark) = App(; ui, dark)

changed(s::P.Settings; kw...) = P.Settings(; (k => getfield(s, k) for k in fieldnames(P.Settings))..., kw...)
solved(a::App) = length(a.U) > 1
running(a::App) = a.phase == :running

function load_doc!(a::App, doc, dir, path)
    a.doc = doc
    a.dir = dir
    a.path = path
    a.dirty = false
    a.synced = false
    a.undo = []
    a.redo = []
    a.tool = :select
    a.item = nothing
    a.measure = nothing
    a.editing = 0
    a.pending = []
    a.region = nothing
    a.meshes = Dict()
    a.meshname = ""
    a.form = Dict{Symbol,Any}()
    a.grid = isempty(P.points_of(doc)) ? 1.0 : nice_length(P.size_of(doc) / 12)
end

function open_problem!(a::App, path)
    running(a) && return
    # errors here leave the window as it is
    p = P.read_problem(path); mesh = P.build_mesh(p, p.meshes[p.default_mesh])
    load_doc!(a, P.normalise!(deepcopy(p.source)), p.dir, path); a.synced = true
    a.problem = p; a.meshnumber = p.default_mesh; a.settings = p.settings; a.stacked = p.layout == :stacked
    a.kept = []
    a.critical = nothing
    a.component = 1
    a.range = 1
    a.more = false
    a.quantities = (0, isempty(p.outputs) ? 0 : 1)
    a.page = :analysis
    set_mesh!(a, mesh)
end

choose_mesh!(a::App, k) = (m = P.build_mesh(a.problem, a.problem.meshes[k]); a.meshnumber = k; set_mesh!(a, m))

function set_mesh!(a::App, mesh; model=nothing)
    same = a.model !== nothing && a.model.mesh === mesh && a.smap !== nothing
    same || (a.probes = Int[])
    a.busy = true
    try
        model === nothing && (model = P.build_model(a.problem, mesh; measure=a.settings.measure))
        same || (a.smap = P.StressMap(model))                  # the map depends only on the mesh
        a.model = model
    finally
        a.busy = false
    end
    a.load_factor = [0.0]; a.U = [zeros(a.model.nd)]; a.levels = []; a.stations = [Station(1, 0)]; a.at = 1
    a.outputs = Dict(o.name => [0.0] for o in a.problem.outputs)
    a.phase = :ready
    a.message = "Ready"
    a.stale = false
    a.limits = nothing
    a.playing = false
    a.rebuild = true
end

function curve_name(a::App)
    n = a.problem.meshes[a.meshnumber].name
    a.linear && return n * (a.modal ? ", buckling" : ", linear")
    return n * (a.model.measure == :biot ? ", Biot" : a.model.measure == :edge ? ", edge" : "")
end

function run!(a::App)
    (running(a) || a.problem === nothing) && return
    leave_field!(a.ui) || return
    a.model.measure == a.settings.measure ? set_mesh!(a, a.model.mesh; model=a.model) : set_mesh!(a, a.model.mesh)
    a.modal = a.settings.type == :buckling
    a.linear = a.settings.type != :nonlinear
    a.phase = :running
    a.message = a.modal ? "Calculating the critical load factors" : "Running"
    a.modal && (a.rebuild = true)
    a.cancel[] = false
    a.queue = Channel{Any}(Inf)
    q = a.queue
    cancel = a.cancel
    p = a.problem
    mesh = a.model.mesh; model = a.model
    s = a.settings
    names = [o.name for o in p.outputs]
    function work()
        try
            t = time(); waited = 0.0
            if s.type == :buckling
                b = P.buckling(p, mesh; settings=s); a.seconds = time() - t; put!(q, b); return
            end
            sol = P.solve(p, mesh; settings=s, model=model, onstep=sol -> begin
                w = time()
                put!(q, (sol.load_factor[end], sol.U[end], [sol.outputs[n][end] for n in names]))
                yield()
                waited += time() - w
                !cancel[]
            end)
            a.seconds = time() - t - waited
            put!(q, sol)
        catch e
            put!(q, e)
        end
    end
    Threads.nthreads() > 1 ? Threads.@spawn(work()) : @async(work())
    return
end

function collect_steps!(a::App)
    new = false
    while isready(a.queue)
        x = take!(a.queue); new = true
        if x isa Tuple
            push!(a.load_factor, x[1]); push!(a.U, x[2])
            for (o, v) in zip(a.problem.outputs, x[3]); push!(a.outputs[o.name], v); end
            follow = a.at == length(a.stations)
            push!(a.stations, Station(length(a.U), 0)); follow && (a.at = length(a.stations))
        elseif x isa P.Solution
            finish!(a, x)
        elseif x isa P.BucklingSolution
            finish_buckling!(a, x)
        else
            a.phase = :error
            a.message = uppercasefirst(first(split(sprint(showerror, x), '\n')))
            a.rebuild = true
        end
    end
    return new
end

function finish!(a::App, sol)
    a.levels = sol.levels; n = length(a.U) - 1
    plural(k, w) = "$k $w" * (k == 1 ? "" : "s")
    a.phase = sol.status in (:completed, :target) ? :done : sol.status == :stopped ? :stopped : :failed
    a.message = a.linear ? "Linear solution" :
                sol.status == :stopped ? "Stopped at step $n" :
                sol.status == :not_converged ? "No convergence after step $n" :
                replace(sol.message, "\"" => "") * ": $(plural(n, "step")), $(plural(sol.iterations,
                    "iteration"))"
    a.message *= "; time of the analysis " * duration(a.seconds)
    a.stations = path_stations(a.load_factor, a.levels)
    k = findlast(s -> s.level > 0 && a.levels[s.level].load_factor == a.settings.max_load_factor, a.stations)
    a.at = k === nothing ? length(a.stations) : k
    a.linear && (a.factor = automatic_factor(a))
    a.limits = nothing; a.rebuild = true
end

"Seconds in words, with two significant digits below a minute"
function duration(t)
    n = round(Int, t); n >= 60 && return "$(n ÷ 60) min $(n % 60) s"
    x = round(t; sigdigits=2)
    return (x == round(x) ? string(round(Int, x)) : string(x)) * " s"
end

function path_stations(λ, levels)
    out = [Station(1, 0)]
    for i in 2:length(λ)
        for (l, v) in enumerate(levels)
            findfirst(>=(v.load_factor), λ) == i && λ[i] != v.load_factor && push!(out, Station(i, l))
        end
        push!(out, Station(i, 0))
    end
    return out
end

station_U(a::App, s::Station) = s.level > 0 ? a.levels[s.level].U : a.U[s.step]
station_load(a::App, s::Station) = s.level > 0 ? a.levels[s.level].load_factor : a.load_factor[s.step]
"Value of a quantity (0 the load factor, k the output k) at a station"
function station_value(a::App, s::Station, q::Int)
    q == 0 && return station_load(a, s)
    n = a.problem.outputs[q].name
    return s.level > 0 ? a.levels[s.level].outputs[n] : a.outputs[n][s.step]
end

"Magnification that makes small displacements visible: 1, 2 or 5 times a power of ten"
function automatic_factor(a::App)
    X = a.model.mesh.X; L = norm(maximum(X, dims=2) - minimum(X, dims=2)); u = maximum(abs, a.U[end])
    (u == 0 || u > 0.03L && !a.modal) && return 1.0             # a mode has no size of its own
    f = 0.1L / u; e = 10.0^floor(log10(f))
    return f / e >= 5 ? 5e : f / e >= 2 ? 2e : e
end

function keep_curve!(a::App)
    (!solved(a) || running(a) || a.linear) && return
    name = curve_name(a); filter!(k -> k.name != name, a.kept)
    length(a.kept) == 3 && popfirst!(a.kept)
    push!(a.kept, Kept(name, a.model.nd, copy(a.load_factor), deepcopy(a.outputs), copy(a.levels)))
    a.message = "Curve kept: choose another mesh or another strain measure, and press Run"
    a.rebuild = true
end
