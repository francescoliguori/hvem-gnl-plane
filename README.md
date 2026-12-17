# PlaneHVEM

Analysis of plane elastic bodies in large displacements with hybrid virtual elements on polygonal meshes. The stresses are
self-equilibrated polynomials, the displacements are known only on the edges of the elements, and the strain is a
Green-Lagrange measure computed from the boundary, with which no stabilisation is needed. The equilibrium path is
traced with Riks' arc-length method.

The folder `data` holds the examples of the paper as JSON files that can be read and changed by hand. The package is written
in Julia, and the numerical part does not depend on the graphical interface.

## Windows installer

`PlaneHVEM-0.1.5-windows-setup.exe`, among the files of the release, installs the window without Julia, for the current user
only. It needs a 64-bit processor from 2013 on and 1.4 GB of disk. Windows may warn that the publisher is unknown, because
the program has no digital signature. At the start the installed program asks GitHub for the number of the latest release,
and if there is a newer one it shows a notice with a link to its page. It sends nothing else. The folder `bin` of the program
also has `PlaneHVEM-terminal.exe`, which takes the arguments of `main.jl` described below.

The installed program contains Julia, Gmsh, UMFPACK and other libraries, and as a whole it is distributed under the GNU General Public
License, version 3. The licences and the addresses of the sources are in its folder `licences`. The scripts that build it are in
`packaging`.

## Installation from the source and first start

1. Install [Julia](https://julialang.org/downloads/) 1.11 or later (tested with 1.11.6 on Windows). The numerical part alone works
   from version 1.10.
2. Open a terminal in the folder of the package and type

```
julia -t 4,1 app/start.jl
```

The first time this downloads and compiles the packages of the window, about 1 GB, which takes some minutes. Afterwards the
window opens in a few seconds. A file can be given on the same line: `julia -t 4,1 app/start.jl my_problem.json`. The option
`-t 4,1` gives four threads to the analysis and one to the window, so that drawing does not slow the analysis down.

## The window

1. Choose an example of the paper, or open a file of your own.
2. Choose the mesh and the settings on the left, and press **Run**. The curve grows while the analysis runs, and **Stop** ends it
   at the present step.
3. Move the slider at the bottom, or click on the curve: the point on the curve, the deformed body and the stress map move
   together. The analysis ends with the solution at the largest load factor, which is the one shown first; the last step of the
   path is slightly beyond it.
4. **Keep** holds the curve on the graph, to compare it with that of another mesh or of another strain measure.

| | |
|---|---|
| Colour map | S11, S22, S12, von Mises, or the displacements U1, U2, \|U\|, on the deformed body. The colours end at the 2nd and 98th percentiles of the values of the step, of the whole path, or at the values that you type; the true extremes are written below. The colours can be continuous or in 12 bands |
| Linear analysis | the displacements are multiplied by a factor, 1 if they are already visible |
| Buckling | the first critical load factors along the linear path, with a small drawing of each mode: click one to see it. The displacements before buckling can be neglected (linearised problem) or included (quadratic problem, Green-Lagrange measures only). The first critical load factor then appears on the curve of a nonlinear analysis with the same mesh and strain |
| Values at the nodes | P, or its button: click on up to six nodes to read their displacements and the value of the map, averaged on the elements around the node; click a node again to remove it. Ctrl+C copies the displacements and the stresses of these nodes at every step, and Export writes them in a CSV file |
| Reactions | R, or its button: the sums of the reactions in x and y on each constraint at the step in view, and the sums of the loads |
| Time of the analysis | in the status bar at the end of the analysis, without the time of the drawing |
| Table under the curve | the value of the output at the load in view or at the largest one; if the path is ended by a displacement, the loads of all the curves at the displacement in view |
| Export | pictures of the body and of the curve, the curve or the critical load factors in a CSV file, the values at the chosen nodes, and the Julia commands that repeat the analysis |
| Save | the problem with the present settings. To start a problem of your own, save an example and edit the copy |
| Mouse | wheel to zoom, drag with the left or the middle button to move, double click to fit |
| Keyboard | F5 run, Esc stop, arrows and Home, End for the steps, space to play, 1 to 7 for the colours, B for the bands, P for the values at the nodes, R for the reactions, F1 for the complete list |

### A problem of your own

Press **New**, and go through the three pages.

1. **Draw.** *Segment* draws the outline, one side after the other, until it closes; *Arc* takes the two ends and a third point;
   *Hole* the centre and a point of the circle; *Point* divides a side. The clicks go to the grid, and the coordinates can also be
   typed under the drawing. With *Select*, click a side, a point or a hole: on the left you change its coordinates, fix it, load it, and
   choose the displacements drawn in the curve. A compressed body needs a small *imperfection* to start bending: it is a force added
   to the load, which the buckling analysis leaves out. A point is moved by dragging it. Closed loops inside the outline become holes.

   *Dimension* sets a length. Click a side, two points, or the edge of a hole, then place the number and type the value. On an inclined
   side the pointer chooses what is measured: near the side, its length; above or below, the horizontal distance between its ends; on the
   left or on the right, the vertical one. The first point stays where it is, horizontal and vertical sides remain so, and the dimensions
   already given keep their values also in the following changes. A number is changed with a second click on it, and deleted as any item.

   The clicks snap to the *grid*, to the *ends* of the sides and the centres of the holes, and to the *middles* of the sides. With *ortho* (F8, or
   holding Shift) the lines are horizontal or vertical.
2. **Mesh.** *Structured* quadrilaterals for a region with four sides; *Free* meshes of polygons, quadrilaterals or triangles,
   generated with Gmsh; *Cut grid*, square cells cut by the outline and by the holes. Every mesh generated is added to the problem, so that
   they can be compared in the analysis.
3. **Analyse**, as for the examples.

The examples can be changed in the same way. When the geometry changes, the meshes given node by node are removed, because they
belong to the previous one.

## Use from a script

The numerical part does not need the packages of the window. Install what it needs with
`julia --project=. -e "using Pkg; Pkg.instantiate()"`, and start Julia with `julia --project=.`

```julia
using PlaneHVEM

examples()                                      # names of the distributed examples
p = read_problem(example("cook"))               # or read_problem("my_file.json")
sol = solve(p; mesh="dual m2")                  # equilibrium path on one of the meshes of the file

sol.message                                     # how the analysis ended
sol.load_factor                                 # load factor at the points of the path
sol.outputs["v_C"]                              # an output at the same points
sol.U[end]                                      # displacements (u1, v1, u2, v2, ...) at the last point
sol.levels[1].outputs["v_C"]                    # solution at the first of the prescribed load factors
write_path("cook.csv", sol)
```

| Call | Result |
|---|---|
| `solve(p; mesh, measure, nonlinear)` | `mesh` is the number or the name of a mesh of the file; `measure` is `:green_lagrange`, `:edge` or `:biot`; `nonlinear=false` gives the linear solution |
| `solve(p; onstep = sol -> ...)` | calls the function at every new point of the path; the analysis stops if it returns `false` |
| `solve_at(sol, 0.5)` | solution at the load factor 0.5, by Newton iterations at fixed load from the last point of the path below it |
| `limit_points(sol)` | positions of the maxima and minima of the load factor |
| `buckling(p; mesh, measure, modes, quadratic)` | the first `modes` critical load factors, in `load_factor`, and their modes, the columns of `modes`, along the linear path and without the imperfections; `quadratic=true` includes the displacements before buckling |
| `reactions(sol, k)` | sums of the reactions in x and y on each constraint at the point `k` of the path, the last if omitted, and the sums of the loads |
| `element_stress(sol.model.els[3], U, [x, y])` | stress tensor of element 3 at a point of the initial configuration |

With the two Green-Lagrange measures the stresses are second Piola-Kirchhoff stresses. With the Biot measure they are the
conjugate stresses in the frame that rotates with the element.

`PlaneHVEM.NTHREADS[] = 4` uses four threads for the elements, if Julia has been started with `julia -t 4`. The results do not
depend on it.

## Use without the window

`main.jl` runs the examples, the other tests of the paper and your own files from the terminal, and writes the results as CSV files.

```
julia --project=. main.jl
```

shows the list and waits for a choice, by numbers (`1 3-5`), by names, or `all`. The same names can be given on the command line.

```
julia --project=. main.jl --list
julia --project=. main.jl cook shallow_arch
julia --project=. main.jl cook --mesh=all --strain=green-lagrange,edge,biot --output=cook_results
julia --project=. main.jl strip_axial_load --type=buckling
julia --project=. main.jl my_problem.json
julia --project=. main.jl scripts --light
```

| Option | Meaning |
|---|---|
| `--output=FOLDER` | folder of the results, `results` by default |
| `--strain=...` | `green-lagrange`, `edge` or `biot`, more than one separated by commas |
| `--mesh=...`, `--type=...` | for the input files: mesh by name or number, or `all`; `linear`, `nonlinear` or `buckling` |
| `--light` | for the scripts: without the finest meshes |
| `--references` | for the scripts: calculate the reference solutions again, on meshes up to 640x64, several minutes each. They are otherwise read from `scripts/references.json` |

A file with meshes of Gmsh needs `--project=app`, the environment of the window.

| Script | Test of the paper |
|---|---|
| `patch_test` | homogeneous deformations of a square on four meshes |
| `order_test` | order of the three strain measures on single elements of decreasing size |
| `distorted_strip` | strip under the transverse load on distorted quadrilaterals and duals |
| `convergence_cook` | convergence on Cook's membrane |
| `convergence_axial_load`, `convergence_transverse_load` | convergence on the strip under the two end loads |
| `convergence_critical_loads` | convergence of the first and of the fourth critical load factor of the strip |
| `convergence_roll_up` | convergence on the roll-up |

All the scripts together take about five minutes. Their random meshes are given node by node in `scripts/meshes`.

## Examples

| File | Problem | Meshes |
|---|---|---|
| `cook` | Cook's membrane | quadrilaterals 2x2 to 16x16, dual m1 to m5 |
| `strip_axial_load` | cantilever strip, axial load P1 | quadrilaterals 8x2 to 40x2, dual m1 to m4 |
| `strip_transverse_load` | cantilever strip, transverse load P2 | quadrilaterals 8x2 to 40x2, dual m1 to m4 |
| `strip_roll_up` | roll-up of a cantilever | quadrilaterals 16x2 to 80x2, dual m1, m2 |
| `shallow_arch` | shallow arch with snap-through | quadrilaterals 20x2 to 138x4, dual m1 to m3 |
| `tapered_a` to `tapered_e` | tapered perforated cantilevers, layouts A to E: critical loads and paths | cut grids and quadrilaterals with h = 1, 0.5, 0.25 |

`julia --project=. -e "using Pkg; Pkg.test()"` runs the checks of the element and all these examples in about five minutes, and
compares the results with the tables of the paper to the last printed digit.

The strip under the two end loads has depth 5 and length 100, that of the roll-up has depth 1. The curves drawn with the first two are those of the
inextensible elastica. The errors of the tables are instead against finer meshes of the same law, 320x16 rectangles along the path and
640x64 at the load factor 10, because the elastica neglects the axial and the shear flexibility; these references are in
`test/strip_references.json`.

**Meshes of the paper and new meshes.** The polygonal meshes of the paper are duals of structured triangulations whose
interior points were moved at random. They are given node by node, in `data/meshes`, because a generator of random numbers may
change from one version of Julia to another. A dual mesh generated anew, for instance with Gmsh, has different elements: its
results are close to those of the tables, not identical. The same holds for the perforated cantilevers: a cut grid generated in the page
Mesh differs from that of the paper in a few elements along the inclined sides.

The finest meshes of the perforated cantilevers and of the scripts are left out of the tests. With the environment variable `PLANEHVEM_FULL=true`
they are included, and the tests take about 25 minutes.

## Input file

A problem is a JSON object with the sections below. An unknown or missing key stops the reading with a message that names it.

```json
{
  "name": "Cantilever",
  "description": "Free text.",
  "units": "N, mm",

  "geometry": {
    "points": { "A": [0, 0], "B": [10, 0], "C": [10, 1], "D": [0, 1] },
    "curves": {
      "bottom": {"type": "segment", "from": "A", "to": "B"},
      "tip":    {"type": "segment", "from": "B", "to": "C"},
      "top":    {"type": "segment", "from": "C", "to": "D"},
      "clamp":  {"type": "segment", "from": "D", "to": "A"}
    },
    "outline": ["bottom", "tip", "top", "clamp"]
  },

  "material": {"E": 12000, "nu": 0.3, "thickness": 1},
  "constraints": [ {"on": "clamp", "fix": ["x", "y"]} ],
  "loads": [ {"on": "tip", "force": [0, -1]} ],

  "mesh": {"type": "structured", "divisions": [20, 2]},

  "analysis": {"type": "nonlinear", "max_load_factor": 10},
  "outputs": [ {"name": "tip deflection", "on": "tip", "quantity": "displacement y", "scale": -1} ]
}
```

The units are free but must be consistent; `units` is only a label. The nodes and the elements are numbered from 1.

### `geometry`

| Key | Meaning |
|---|---|
| `points` | named points, `"name": [x, y]` |
| `curves` | named segments, `{"type": "segment", "from": ..., "to": ...}`, and arcs, `{"type": "arc", "from": ..., "to": ..., "centre": ..., "clockwise": false}`; an arc runs counter-clockwise unless `clockwise` is `true` |
| `outline` | names of the curves of the outer boundary, in order |
| `dimensions` | only for the drawing: list of `{"from": point, "to": point, "direction": "aligned", "horizontal" or "vertical", "value": ..., "offset": [dx, dy]}` and `{"radius": name of a hole or of an arc, "value": ..., "offset": [dx, dy]}`, where `offset` is the place of the number. The analysis uses the coordinates of the points |
| `holes` | list of holes: `{"type": "circle", "centre": ..., "radius": ...}`, `{"type": "ellipse", "centre": ..., "semi_axes": [a, b], "angle": degrees}` or `{"type": "outline", "curves": [...]}`, with an optional `name` |

Wherever a point is needed, it can be a name or a pair of coordinates.

### `material`

Young's modulus `E`, Poisson's ratio `nu` and `thickness`. The material is linear elastic, in plane stress.

### `constraints`, `loads`, `outputs`: where they apply

- `"at": point`: the node closest to the point;
- `"on": "curve"`: all the nodes on that curve of the geometry, or on the boundary of the hole with that name;
- `"nodes": [1, 5, 8]`: given nodes, for constraints and outputs on an explicit mesh.

**Constraints.** `"fix"` is `["x"]`, `["y"]` or `["x", "y"]`.

**Loads.** They are multiplied by the load factor.
- `"force": [Fx, Fy]` is a force with fixed direction. On a curve it is the resultant of a uniform distribution.
- `"imperfection": [Fx, Fy]`, beside `"force"`, is a small force added to it in the linear and nonlinear analyses, and left out of the
  buckling one.
- `"couple": M` is a conservative couple on a segment, positive counter-clockwise. It works on the mean rotation of the
  segment, and its forces follow the deformation.

**Outputs.** They are the quantities of the equilibrium curve. `quantity` is `"displacement x"`, `"displacement y"` (on a curve,
the mean of its nodes) or `"rotation"` (of the line through the ends of a curve, in radians). The value is multiplied by the
optional `scale`.

### `mesh`

One mesh or a list of meshes, each with a `name`. The default is the first, or the one named in `default_mesh`, beside `mesh`.

| `type` | Keys |
|---|---|
| `"structured"` | `"divisions": [n1, n2]`: quadrilaterals in a region bounded by exactly four curves, with n1 elements along the first curve of the outline and n2 along the second |
| `"explicit"` | `"nodes": [[x, y], ...]` and `"elements": [[1, 2, 3, ...], ...]`, or `"file"` with the path of a JSON file that contains them, relative to the problem; an element has from 3 to 18 sides and may be non-convex |
| `"cut grid"` | `"size"`: a regular grid of square cells of that size, cut by the outline and by the holes; square elements away from the boundary, polygons along it. A hole that crosses fewer than two grid lines is ignored, with a warning |
| `"gmsh"` | free mesh generated with Gmsh. `"size"`: size of the elements; `"elements"`: `"polygons"` (default), the dual of the triangulation, `"quadrilaterals"`, from the recombination of the triangles, with some triangles where it is not possible, or `"triangles"`; `"hole_size"`: size at the holes; `"refine"`: list of `{"at": point, "size": ..., "distance": ...}`, smaller elements around a point up to that distance. In a script it needs `using Gmsh` |

An element with three sides has only the constant stresses, and coincides with the constant strain triangle of the finite
element method: it is stiff in bending, and needs finer meshes than quadrilaterals and polygons.

### `analysis`

| Key | Meaning | Default |
|---|---|---|
| `type` | `"linear"`, `"nonlinear"` or `"buckling"` | `"nonlinear"` |
| `strain` | `"green-lagrange"`, the measure of the paper; `"edge"`, the same without the quadratic term of the part of the gradient that varies linearly inside the element, for instance of a rotation that changes along it: the two coincide for small displacements and on fine meshes, and the second is less accurate when an element bends much; `"biot"` | `"green-lagrange"` |
| `max_load_factor` | the analysis ends at the first point beyond it | 1 |
| `first_increment` | first load increment, as a fraction of `max_load_factor` | 0.05 |
| `max_steps` | largest number of steps | 200 |
| `tolerance` | on the correction of the displacements, relative to the first increment | 1e-4 |
| `step_growth` | largest ratio between two consecutive steps; with 1 the steps never grow, which helps near limit points | 1.2 |
| `max_displacement_increment` | largest increment of a displacement component in a step | none |
| `load_levels` | load factors at which the solution is also computed at fixed load, e.g. `[0.5, 1]` | none |
| `modes` | buckling: number of critical load factors | 4 |
| `buckling_problem` | `"linearised"`, or `"quadratic"` to include the displacements before buckling | `"linearised"` |
| `stop` | `{"output": name, "value": v}`: the analysis ends when the absolute value of that output reaches `v` | none |

### `layout`

First arrangement of the body and of the curve in the window: `"side by side"` (default) or `"stacked"`, better for long bodies.

### `reference`

Results to be compared with those of the analysis: a list of curves, `{"name": ..., "load_factor": [...], "output name": [...]}`, and of first
critical load factors, `{"name": ..., "critical_load_factor": ...}`.

## Structure of the code

| File | Contents |
|---|---|
| `src/quadrature.jl`, `src/stress_modes.jl` | integration of polynomials from the edges of a polygon, self-equilibrated stress modes |
| `src/elements.jl` | element: local frame, boundary operators, flexibility, strain measures, tangent matrix |
| `src/mesh.jl`, `src/cutgrid.jl` | structured quadrilaterals, dual of a triangulation, grid cut by the boundary |
| `src/model.jl`, `src/assembly.jl` | constraints, loads, assembly, linear solution, solution at fixed load, buckling |
| `src/arclength.jl` | Riks' arc-length method |
| `src/problem.jl`, `src/solve.jl` | input file, analysis of a problem |
| `src/sketch.jl`, `src/dimensions.jl` | changes to the description of a problem: what the page Draw does, without graphics |
| `main.jl`, `scripts/` | use without the window, other tests of the paper |
| `src/plotting.jl` | data of the stress maps |
| `src/references.jl` | solutions of the inextensible strip, for the reference curves and the tests |
| `ext/` | window: `style.jl` colours, fonts and icons, `widgets.jl` buttons, menus, fields, `side.jl` panel on the left, `state.jl` problem and results, `draw.jl`, `dimension.jl` and `meshpage.jl` pages of drawing and mesh, `body.jl` stress map, `curve.jl` curve, `modes.jl` critical loads and modes, `window.jl` pages and events, `export.jl` files |
| `ext/PlaneHVEMGmshExt.jl` | free meshes |
| `app/` | environment and start of the window |
| `packaging/` | scripts of the Windows program: `julia packaging/build.jl`, then Inno Setup on `installer.iss`. After a change to PlaneHVEM alone, `build.jl --update` compiles only that; `other_computer.py` checks the result; `replacements` has empty packages in place of libraries that the program does not use, and a version of Gmsh.jl that does not depend on the folder of the compilation |
| `test/runtests.jl`, `test/scripts.jl`, `test/window.jl` | tests of the numerical part; test of the window, `julia -t 4,1 --project=app test/window.jl` |

## Authors, citation and licence

Francesco S. Liguori and Antonio Madeo, DIMES, University of Calabria, Italy.

If you use this code, please cite the article it belongs to: F. S. Liguori, A. Madeo, *A boundary-based Green-Lagrange strain
measure for geometrically nonlinear hybrid virtual elements on polygonal meshes*, 2026. The data of the citation are in
`CITATION.cff`.

The code is distributed under the MIT licence (`LICENSE`), the compiled program under the GNU General Public License, version 3.

Gmsh is a separate program, with its own licence (GNU GPL, version 2 or later), downloaded by the package manager of Julia. It is
not included here.

The typeface of the window is IBM Plex Sans, distributed under the SIL Open Font License (`assets/fonts/OFL.txt`).
