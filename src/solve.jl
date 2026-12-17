# Analysis of a problem: linear solution, equilibrium path, solutions at given loads, critical loads.

struct LoadLevel
    load_factor::Float64
    U::Vector{Float64}
    outputs::Dict{String,Float64}
end

"""
Result of `solve`: `load_factor[i]` and `U[i]` are the points of the path (the first is the unloaded configuration),
`outputs` the values of each output at the same points, `levels` the solutions at the prescribed load factors, with the largest
load factor among them when the path reaches it.
"""
mutable struct Solution
    problem::Problem
    mesh::Mesh
    model::Model
    nonlinear::Bool
    load_factor::Vector{Float64}
    U::Vector{Vector{Float64}}
    outputs::Dict{String,Vector{Float64}}
    levels::Vector{LoadLevel}
    iterations::Int
    status::Symbol
    message::String
end

"Value v of a rotation, shifted by whole turns so as to be close to the previous one"
function unwrap(v, prev, scale)
    T = 2π * abs(scale)
    return prev + mod(v - prev + T / 2, T) - T / 2
end

function warn_spurious(m::Model)
    bad = findall(el -> spurious_modes(el) > 0, m.els)
    isempty(bad) || @warn "$(length(bad)) elements have deformation modes without stiffness (the first is element $(bad[1])): change the mesh"
end

const NO_STIFFNESS = "the structure can move without deforming: check the constraints"

"Stop with a clear message if the constraints leave one of the three rigid motions of the plane"
function check_constraints(m::Model)
    X = m.mesh.X .- sum(m.mesh.X, dims=2) ./ size(m.mesh.X, 2); L = maximum(abs, X)
    R = [isodd(i) ? (1.0, 0.0, -X[2, (i+1)÷2] / L)[k] : (0.0, 1.0, X[1, i÷2] / L)[k] for i in m.fixed, k in 1:3]
    rank(R; rtol=1e-9) == 3 || fail(NO_STIFFNESS)
end

"""
    solve(p; mesh, settings, measure, nonlinear, onstep) -> Solution

Analyse the problem `p` on one of its meshes, by number or name. In a linear analysis the path has two points, the unloaded
configuration and the solution at the largest load factor. `onstep(sol)` is called at every new point of the path, and the
analysis stops if it returns `false`.
"""
solve(p::Problem; mesh=p.default_mesh, kw...) = solve(p, chosen_mesh(p, mesh); kw...)

function chosen_mesh(p::Problem, mesh)
    k = mesh isa Integer ? mesh : findfirst(s -> s.name == mesh, p.meshes)
    k === nothing && fail("there is no mesh \"$mesh\"; the meshes are: " * join((s.name for s in p.meshes),
        ", "))
    return build_mesh(p, p.meshes[k])
end

function solve(p::Problem, msh::Mesh; settings::Settings=p.settings, measure::Symbol=settings.measure,
               nonlinear::Bool=settings.type != :linear, onstep=sol -> true, model=nothing)
    s = settings
    m = model === nothing ? build_model(p, msh; measure=measure) : model
    m.measure == measure && m.mesh === msh || error("the model is not that of the mesh with the measure $measure")
    warn_spurious(m)
    fs = [(o, output_function(p, msh, o)) for o in p.outputs]
    U0 = zeros(m.nd)
    sol = Solution(p, msh, m, nonlinear, [0.0], [U0], Dict(o.name => [f(U0)] for (o, f) in fs), LoadLevel[], 0,
        :running, "")
    function record(lam, U)
        push!(sol.load_factor, lam); push!(sol.U, U)
        for (o, f) in fs
            v = sol.outputs[o.name]; x = f(U)
            push!(v, o.quantity == :rotation ? unwrap(x, v[end], o.scale) : x)
        end
    end
    check_constraints(m)
    U = try linear_solve(m) catch e; e isa SingularException ? fail(NO_STIFFNESS) : rethrow() end
    maximum(abs, U) < 1e9 * maximum(abs, msh.X) || fail(NO_STIFFNESS)                 # false also for NaN
    if !nonlinear
        record(s.max_load_factor, s.max_load_factor * U)
        sol.status = :completed; sol.message = "Linear solution"
        onstep(sol)
        return sol
    end
    target = false
    function callback(step, lam, U)
        record(lam, U)
        go = onstep(sol) !== false
        target = !isempty(s.stop_output) && abs(sol.outputs[s.stop_output][end]) >= s.stop_value
        return go && !target
    end
    status = :not_converged
    try
        _, _, sol.iterations, status = arclength(m; lamx=s.max_load_factor, b0=s.first_increment,
            stepx=s.max_steps, toll=s.tolerance,
                                                 betax=s.step_growth, dumax=s.max_displacement_increment,
                                                     callback=callback)
    catch e
        e isa SingularException || rethrow()
        length(sol.U) == 1 && fail(NO_STIFFNESS)
    end
    sol.status = target ? :target : status
    sol.message = Dict(:completed => "Largest load factor reached",
        :target => "Value of \"$(s.stop_output)\" reached",
                       :stopped => "Stopped", :max_steps => "Largest number of steps reached",
                       :not_converged => "No convergence, even after halving the step several times")[sol.status]
    sol.status == :stopped && return sol
    # the last step goes beyond the largest load factor: the solution at that load is always added
    for λ in sort(unique(sol.status == :completed ? [s.load_levels; s.max_load_factor] : s.load_levels))
        lev = solve_at(sol, λ)
        lev === nothing ? (sol.message *= "; no solution at the load factor $λ") : push!(sol.levels, lev)
    end
    return sol
end

"""
    reactions(sol, k=length(sol.U)) -> Vector{Tuple{String,Float64,Float64}}

Sums of the reactions in x and y on each constraint, at the point `k` of the path, followed by the sums of the loads, with
the name "loads". A direction that the constraint leaves free gives NaN; a node fixed by two constraints counts in the first.
"""
reactions(sol::Solution, k::Int=length(sol.U)) = reactions(sol.problem, sol.model, sol.U[k], sol.load_factor[k];
    linear=!sol.nonlinear)

function reactions(p::Problem, m::Model, U, λ; linear::Bool=false)
    if linear
        K, _ = assemble(m, zeros(m.nd); stresses=:none); S = K * U
    else
        _, S = assemble(m, U; stresses=:none)
    end
    F = λ * load_vector(m, linear ? zeros(m.nd) : U)[1]; R = S - F
    seen = falses(m.nd); out = Tuple{String,Float64,Float64}[]
    for (k, s) in enumerate(p.supports)
        r = [NaN, NaN]
        for d in s.dirs; r[d] = 0.0; end
        for a in place_nodes(p, m.mesh, s.place)[1], d in s.dirs
            i = 2a - 2 + d; seen[i] || (r[d] += R[i]); seen[i] = true
        end
        push!(out, (isempty(s.place.label) ? "constraint $k" : s.place.label, r[1], r[2]))
    end
    push!(out, ("loads", sum(F[1:2:end]), sum(F[2:2:end])))
    return out
end

"""
Result of the buckling analysis of a problem: `load_factor[k]` is the k-th critical load factor, the column `modes[:, k]` its
mode, whose largest displacement component is 1.
"""
struct BucklingSolution
    problem::Problem
    mesh::Mesh
    model::Model
    quadratic::Bool
    load_factor::Vector{Float64}
    modes::Matrix{Float64}
end

"""
    buckling(p; mesh, settings, measure, modes, quadratic) -> BucklingSolution

First critical load factors of the problem `p` along its linear path, without the forces given as imperfections. The
linearised problem neglects the displacements before buckling; the quadratic one includes them, and needs a Green-Lagrange
measure.
"""
buckling(p::Problem; mesh=p.default_mesh, kw...) = buckling(p, chosen_mesh(p, mesh); kw...)

function buckling(p::Problem, msh::Mesh; settings::Settings=p.settings, measure::Symbol=settings.measure,
    modes::Int=settings.modes,
                  quadratic::Bool=settings.quadratic)
    quadratic && measure == :biot && fail("the quadratic buckling problem needs a Green-Lagrange measure")
    any(l -> l.iscouple, p.loads) && fail("the buckling analysis is not available with couples, whose forces follow the deformation")
    m = build_model(p, msh; measure=measure, imperfection=false); warn_spurious(m)
    all(iszero, m.Pdead) && fail("there are no loads besides the imperfection")
    check_constraints(m)
    λ, v = try buckling(m; nev=modes, quadratic=quadratic) catch e; e isa Union{SingularException,
        PosDefException} ? fail(NO_STIFFNESS) : rethrow() end
    isempty(λ) && fail("no positive critical load factor was found with these loads")
    return BucklingSolution(p, msh, m, quadratic, λ, v)
end

"""
    solve_at(sol, λ) -> LoadLevel, or nothing

Solution at the load factor `λ`, by Newton iterations at fixed load from the last point of the path before the load factor
reaches `λ` for the first time.
"""
function solve_at(sol::Solution, λ)
    i = findfirst(>=(λ), sol.load_factor)
    (i === nothing || i == 1) && return nothing
    U, _, converged = newton_at(sol.model, sol.U[i-1], λ)
    converged || return nothing
    out = Dict{String,Float64}()
    for o in sol.problem.outputs
        x = output_function(sol.problem, sol.mesh, o)(U)
        out[o.name] = o.quantity == :rotation ? unwrap(x, sol.outputs[o.name][i-1], o.scale) : x
    end
    return LoadLevel(λ, U, out)
end

"Limit points of the path: positions of the local maxima and minima of the load factor"
limit_points(sol::Solution) = limit_points(sol.load_factor)
function limit_points(λ::AbstractVector)
    return [i for i in 2:length(λ)-1 if (λ[i] - λ[i-1]) * (λ[i+1] - λ[i]) < 0]
end

function write_path(path::AbstractString, sol::Solution)
    names = [o.name for o in sol.problem.outputs]
    open(path, "w") do io
        println(io, join(["load factor"; names], ","))
        for i in eachindex(sol.load_factor)
            println(io, join([sol.load_factor[i]; [sol.outputs[n][i] for n in names]], ","))
        end
    end
end
