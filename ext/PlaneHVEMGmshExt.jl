# Free meshes generated with Gmsh, loaded with `using Gmsh`.
module PlaneHVEMGmshExt

using PlaneHVEM, LinearAlgebra
import Gmsh: gmsh
const P = PlaneHVEM

function arc_parts(x, centre, major, t0, t1, first, last, lc; circle)
    # Gmsh finds the axes of an ellipse from the ends of the arc, which must not be symmetric: whole quarters are safe
    n = circle ? max(1, ceil(Int, abs(t1 - t0) / (0.45π))) : 4
    pts = [k == 0 ? first : k == n ? last : gmsh.model.geo.addPoint(x(t0 + (t1 - t0) * k / n)..., 0.0,
        lc) for k in 0:n]
    return [circle ? gmsh.model.geo.addCircleArc(pts[k], centre, pts[k+1]) :
        gmsh.model.geo.addEllipseArc(pts[k], centre, major, pts[k+1]) for k in 1:n]
end

"""
    gmsh_mesh(p, spec) -> Mesh

Free mesh of the geometry of the problem. The keys of the mesh section are `size`, `hole_size` (size at the holes), `refine`
(a list of points with a size and a distance), `elements` and `smoothing`. The points where a constraint, a load or an output is
applied are nodes of the triangulation if they are on the boundary or, for triangles and quadrilaterals, inside.
"""
function P.gmsh_mesh(p::P.Problem, spec::P.MeshSpec)
    o = spec.options
    h = Float64(o["size"])
    hh = Float64(get(o, "hole_size", h))
    kind = get(o, "elements", "polygons")
    isempty(p.outline) && P.fail("the outline of the geometry is not closed")
    gmsh.initialize(String[], false)                          # the settings of the user of Gmsh are not read
    try
        gmsh.option.setNumber("General.Terminal", 0); gmsh.model.add("PlaneHVEM"); geo = gmsh.model.geo
        table = Tuple{P.Pt,Int}[]; L = maximum(P.curve_length, values(p.curves))
        function point(x, lc)
            k = findfirst(t -> norm(t[1] - x) < 1e-9 * (L + norm(x)), table)
            k === nothing || return table[k][2]
            push!(table, (copy(x), geo.addPoint(x[1], x[2], 0.0, lc))); return table[end][2]
        end
        places = [pl.point for pl in [[s.place for s in p.supports]; [l.place for l in p.loads];
            [q.place for q in p.outputs]] if pl.kind == :at]
        used = falses(length(places))
        function curve(c::P.Curve, lc)
            t = [0.0, 1.0]
            for (k, x) in enumerate(places)
                d, s = P.locate(c, x)
                d < 1e-6 * L || continue
                used[k] = true; 1e-6 < s < 1 - 1e-6 && push!(t, s)
            end
            sort!(unique!(t)); out = Int[]
            for k in 1:length(t)-1
                a = point(P.curve_point(c, t[k]), lc); b = point(P.curve_point(c, t[k+1]), lc)
                if c.kind == :segment
                    push!(out, geo.addLine(a, b))
                else
                    centre = geo.addPoint(c.centre..., 0.0, lc); s0 = P.start_angle(c); Δ = P.opening(c)
                    append!(out, arc_parts(s -> c.centre + P.radius(c) * [cos(s), sin(s)], centre, 0,
                        s0 + t[k] * Δ, s0 + t[k+1] * Δ, a, b, lc; circle=true))
                end
            end
            return out
        end
        loop(names, lc) = geo.addCurveLoop(reduce(vcat,
            [curve(c, lc) for c in P.oriented_loop(names, p.curves)]))
        loops = [loop(p.outline, h)]
        for q in p.holes
            if q.kind == :outline
                push!(loops, loop(q.curves, hh)); continue
            end
            a, b = q.axes
            c, s = cosd(q.angle), sind(q.angle)
            x(t) = q.centre + a * cos(t) * [c, s] + b * sin(t) * [-s, c]
            centre = geo.addPoint(q.centre..., 0.0, hh); first = geo.addPoint(x(0.0)..., 0.0, hh)
            major = a >= b ? first : geo.addPoint(x(π / 2)..., 0.0, hh)
            push!(loops, geo.addCurveLoop(arc_parts(x, centre, major, 0.0, 2π, first, first, hh;
                circle=a == b)))
        end
        surface = geo.addPlaneSurface(loops)
        inner = [geo.addPoint(x..., 0.0, h) for (x, u) in zip(places, used) if !u]
        refine = get(o, "refine", Any[])
        centres = [geo.addPoint(P.read_point(r["at"], p.points, "\"refine\"")..., 0.0, h) for r in refine]
        geo.synchronize()
        isempty(inner) || gmsh.model.mesh.embed(0, inner, 2, surface)
        if !isempty(refine)
            field = gmsh.model.mesh.field; parts = Float64[]
            for (r, c) in zip(refine, centres)
                d = field.add("Distance"); field.setNumbers(d, "PointsList", [c])
                t = field.add("Threshold")
                field.setNumber(t, "InField", d)
                field.setNumber(t, "SizeMin", r["size"])
                field.setNumber(t, "SizeMax", h)
                field.setNumber(t, "DistMin", 0.0)
                field.setNumber(t, "DistMax", r["distance"])
                push!(parts, t)
            end
            m = field.add("Min"); field.setNumbers(m, "FieldsList", parts); field.setAsBackgroundMesh(m)
        end
        set(k, v) = gmsh.option.setNumber("Mesh." * k, v)
        set("Smoothing", get(o, "smoothing", 5))
        set("MeshSizeFromPoints", 1)
        set("MeshSizeExtendFromBoundary", 1)
        set("Algorithm", kind == "quadrilaterals" ? 8 : 6)
        kind == "quadrilaterals" && (gmsh.model.mesh.setRecombine(2, surface); set("RecombinationAlgorithm", 1))
        gmsh.model.mesh.generate(2)

        tags, x, _ = gmsh.model.mesh.getNodes()
        number = Dict(t => k for (k, t) in enumerate(tags))
        X = reshape(x, 3, :)[1:2, :]
        elems = Vector{Int}[]
        for (type, n) in ((2, 3), (3, 4))
            _, en = gmsh.model.mesh.getElementsByType(type)
            append!(elems, [[number[t] for t in q] for q in eachcol(reshape(en, n, :))])
        end
        isempty(elems) && P.fail("Gmsh generated no elements: check the outline and the holes")
        ids = sort(unique(reduce(vcat, elems))); new = zeros(Int, size(X, 2)); new[ids] = 1:length(ids)
        X = X[:, ids]; elems = [new[e] for e in elems]; P.orient_ccw!(X, elems)
        return P.check_mesh(kind == "polygons" ? P.dual_mesh(X, reduce(hcat, elems)) : P.Mesh(X, elems))
    catch e
        e isa P.InputError && rethrow()
        P.fail("Gmsh could not generate the mesh: " * replace(first(split(sprint(showerror, e), '\n')),
            "gmsh." => ""))
    finally
        gmsh.finalize()
    end
end
end
