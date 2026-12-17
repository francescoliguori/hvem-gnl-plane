# Colours, fonts, sizes and icons of the interface.

const LIGHT = Dict(
    :bg => "#E9ECF0", :panel => "#F6F7F9", :surface => "#FFFFFF", :canvas => "#FFFFFF", :sunken => "#EFF1F4",
    :hairline => "#DDE1E7", :field => "#C3C9D2", :strong => "#868F9E", :grid => "#E6E9EE",
    :text => "#14181F", :text2 => "#3A424E", :muted => "#586271", :faint => "#697382", :disabled => "#A7AFBA",
    :accent => "#22609E", :fill => "#22609E", :fillhover => "#1B4F84", :soft => "#E3ECF6", :onfill => "#FFFFFF",
    :success => "#17734F", :warning => "#8A5A00", :danger => "#B0263C", :idle => "#868F9E",
    :outline => "#1D232C", :edges => "#3A424E", :ghost => "#868F9E", :body => "#EDF0F5",
    :kept1 => "#C2541B", :kept2 => "#1B8A72", :kept3 => "#586271")
const DARK = Dict(
    :bg => "#101317", :panel => "#171B20", :surface => "#1F242B", :canvas => "#15191E", :sunken => "#12161A",
    :hairline => "#2B323B", :field => "#3B434E", :strong => "#6D7685", :grid => "#232930",
    :text => "#ECEFF3", :text2 => "#C3C9D2", :muted => "#9CA5B2", :faint => "#858E9C", :disabled => "#565F6C",
    :accent => "#86B6E8", :fill => "#2F6FB3", :fillhover => "#2A63A0", :soft => "#22344A", :onfill => "#FFFFFF",
    :success => "#5CC79A", :warning => "#E6B15C", :danger => "#FF8091", :idle => "#6D7685",
    :outline => "#DDE2E9", :edges => "#3A424E", :ghost => "#7A8494", :body => "#222930",
    :kept1 => "#F0935A", :kept2 => "#37A884", :kept3 => "#9CA5B2")

const SIGNED = ["#08306B", "#2166AC", "#5FA2CE", "#B5D4E9", "#F5F5F5", "#FBCFA4", "#EE9044", "#BF4B0B",
    "#7A2704"]
const POSITIVE = ["#FFFFD9", "#EDF8B1", "#C7E9B4", "#7FCDBB", "#41B6C4", "#1D91C0", "#225EA8", "#253494",
    "#081D58"]

fontfile(weight) = P.resource("assets", "fonts", "IBMPlexSans-" * Dict(:regular => "Regular",
    :medium => "Medium", :bold => "SemiBold")[weight] * ".otf")

const TOPBAR = 48
const STATUSBAR = 28
const STEPBAR = 60
const GAP = 12
const UNDER = -500
const CARDBAR = 48

# Icons on a 24 × 24 grid, y downwards, drawn as strokes: absolute commands M, L, H, V, A, Z only.
const ICONS = Dict(
    :logo => "M4 4 H20 V20 H4 Z M9 4 L8 9 L4 11.5 M8 9 L14 12 L20 9 M14 12 L13 16.5 L4 17 M13 16.5 L16 20",
    :examples => "M4 4 H10 V10 H4 Z M14 4 H20 V10 H14 Z M4 14 H10 V20 H4 Z M14 14 H20 V20 H14 Z",
    :open => "M3 18 V6.5 A1 1 0 0 1 4 5.5 H9 L11 8 H18 A1 1 0 0 1 19 9 V11 M3 18 L6 11 H21.5 L18.5 18 A1 1 0 0 1 17.8 18.5 H3.5 Z",
    :save => "M5 4 H16 L20 8 V19 A1 1 0 0 1 19 20 H5 A1 1 0 0 1 4 19 V5 A1 1 0 0 1 5 4 Z M8 4 V8.5 H14.5 V4 M7.5 20 V13.5 H16.5 V20",
    :export => "M12 15 V4 M8 8 L12 4 L16 8 M5 13 V19 A1 1 0 0 0 6 20 H18 A1 1 0 0 0 19 19 V13",
    :run => "M7.5 4.8 L19 12 L7.5 19.2 Z",
    :stop => "M6.5 6.5 H17.5 V17.5 H6.5 Z",
    :pause => "M9 5.5 V18.5 M15 5.5 V18.5",
    :previous => "M14.5 5.5 L8 12 L14.5 18.5",
    :next => "M9.5 5.5 L16 12 L9.5 18.5",
    :first => "M17 5.5 L10.5 12 L17 18.5 M6.5 5.5 V18.5",
    :last => "M7 5.5 L13.5 12 L7 18.5 M17.5 5.5 V18.5",
    :fit => "M4 9 V4 H9 M15 4 H20 V9 M20 15 V20 H15 M9 20 H4 V15",
    :reactions => "M12 13.5 L16.5 19 H7.5 Z M5 19 H19 M12 3.5 V10 M9 6.5 L12 3.5 L15 6.5",
    :bands => "M5 4 H19 V20 H5 Z M5 8 H19 M5 12 H19 M5 16 H19",
    :probe => "M4.8 17 A2.2 2.2 0 1 1 9.2 17 A2.2 2.2 0 1 1 4.8 17 Z M8.6 15.4 L12.5 11.5 M12.5 4.5 H20 V11.5 H12.5 Z",
    :mesh_lines => "M4 4 H20 V20 H4 Z M4 13 L10 11 L13.5 4 M10 11 L14 16 L20 13.5 M14 16 L13 20",
    :undeformed => "M3.5 4 V12 M3.5 8 H6.5 M9.5 8 H12.5 M15.5 8 H18.5 M3.5 8 A19 19 0 0 1 18.5 20",
    :keep => "M9 4 H15 L14.2 10 L17 13.5 H7 L9.8 10 Z M12 13.5 V20.5",
    :side_by_side => "M4 5 H20 V19 H4 Z M13.5 5 V19",
    :stacked => "M4 5 H20 V19 H4 Z M4 12.5 H20",
    :moon => "M19.5 14.2 A8 8 0 1 1 9.8 4.5 A6.3 6.3 0 0 0 19.5 14.2 Z",
    :sun => "M8.2 12 A3.8 3.8 0 1 1 15.8 12 A3.8 3.8 0 1 1 8.2 12 Z M12 3 V5 M12 19 V21 M3 12 H5 M19 12 H21 M5.6 5.6 L7 7 M17 17 L18.4 18.4 M5.6 18.4 L7 17 M17 7 L18.4 5.6",
    :help => "M3.5 12 A8.5 8.5 0 1 1 20.5 12 A8.5 8.5 0 1 1 3.5 12 Z M9.6 9.6 A2.4 2.4 0 1 1 12 12 V13.8 M12 16.6 V16.8",
    :close => "M6.5 6.5 L17.5 17.5 M17.5 6.5 L6.5 17.5",
    :chevron_down => "M7 10 L12 15 L17 10",
    :chevron_right => "M10 7 L15 12 L10 17",
    :warning => "M12 4 L21 19.5 H3 Z M12 10 V14.2 M12 16.8 V17",
    :check => "M5.5 12.5 L10 17 L18.5 7.5",
    :new => "M6 3.5 H14 L18.5 8 V20.5 H6 Z M12 11 V17 M9 14 H15",
    :select => "M6 4 L18.5 11.2 L12.6 12.8 L9.8 18.6 Z",
    :point => "M9.4 12 A2.6 2.6 0 1 1 14.6 12 A2.6 2.6 0 1 1 9.4 12 Z M12 3.5 V7 M12 17 V20.5 M3.5 12 H7 M17 12 H20.5",
    :segment => "M3.5 18.5 A2 2 0 1 1 7.5 18.5 A2 2 0 1 1 3.5 18.5 Z M16.5 5.5 A2 2 0 1 1 20.5 5.5 A2 2 0 1 1 16.5 5.5 Z M7 17 L17 7",
    :arc => "M3.5 18.5 A2 2 0 1 1 7.5 18.5 A2 2 0 1 1 3.5 18.5 Z M16.5 5.5 A2 2 0 1 1 20.5 5.5 A2 2 0 1 1 16.5 5.5 Z M5.5 16.5 A11 11 0 0 1 16.5 5.5",
    :dimension => "M4 5 V19 M20 5 V19 M4 12 H20 M7.5 8.5 L4 12 L7.5 15.5 M16.5 8.5 L20 12 L16.5 15.5",
    :hole => "M4 4 H20 V20 H4 Z M7.8 12 A4.2 4.2 0 1 1 16.2 12 A4.2 4.2 0 1 1 7.8 12 Z",
    :delete => "M4.5 7 H19.5 M9.5 7 V4.5 H14.5 V7 M6.5 7 L7.5 20 H16.5 L17.5 7 M10.5 11 V16 M13.5 11 V16",
    :undo => "M8 5 L4 9 L8 13 M4 9 H14.5 A5 5 0 0 1 14.5 19 H9",
    :redo => "M16 5 L20 9 L16 13 M20 9 H9.5 A5 5 0 0 0 9.5 19 H15",
    :constraint => "M12 5 L17.5 14 H6.5 Z M4 14 H20 M7 14 L5 18 M12 14 L10 18 M17 14 L15 18",
    :load => "M12 3.5 V14.5 M8 10.5 L12 14.5 L16 10.5 M4.5 19 H19.5",
    :mesh_quads => "M4 4 H20 V20 H4 Z M4 12 H20 M12 4 V20",
    :mesh_quads_free => "M4 4 H20 V20 H4 Z M11 10.5 L4 13.5 M11 10.5 L13.5 4 M11 10.5 L20 8.5 M11 10.5 L9.5 20",
    :mesh_triangles => "M4 4 H20 V20 H4 Z M4 4 L12.5 11.5 L20 4 M12.5 11.5 L20 20 M12.5 11.5 L4 20",
    :mesh_cut => "M4 4 H20 V20 H14 A10 10 0 0 0 4 10 Z M12 4 V14 M10 12 H20")
const FILLED_ICONS = (:run, :stop)

"Points of an icon on its 24 × 24 grid, y upwards; the strokes are separated by NaN"
function icon_points(path::AbstractString)
    P = Point2f[]; tok = split(path); x = y = x0 = y0 = 0.0; i = 1
    num() = (v = parse(Float64, tok[i]); i += 1; v)
    while i <= length(tok)
        c = tok[i][1]; length(tok[i]) > 1 ? (tok[i] = tok[i][2:end]) : (i += 1)
        if c == 'M'
            isempty(P) || push!(P, Point2f(NaN)); x, y = num(), num(); x0, y0 = x, y
        elseif c == 'L'; x, y = num(), num()
        elseif c == 'H'; x = num()
        elseif c == 'V'; y = num()
        elseif c == 'Z'; x, y = x0, y0
        elseif c == 'A'
            r = num(); num(); num(); large = num() == 1; sweep = num() == 1; x1, y1 = num(), num()
            dx, dy = x1 - x, y1 - y; d = hypot(dx, dy); r = max(r, d / 2); h = sqrt(r^2 - d^2 / 4)
            s = large == sweep ? -1 : 1
            cx, cy = (x + x1) / 2 - s * h * dy / d, (y + y1) / 2 + s * h * dx / d
            a0 = atan(y - cy, x - cx); Δ = atan(y1 - cy, x1 - cx) - a0
            Δ = sweep ? mod(Δ, 2π) : -mod(-Δ, 2π)
            n = max(3, ceil(Int, abs(Δ) / 0.25))
            for k in 1:n-1
                push!(P, Point2f(cx + r * cos(a0 + Δ * k / n), 24 - cy - r * sin(a0 + Δ * k / n)))
            end
            x, y = x1, y1
        end
        push!(P, Point2f(x, 24 - y))
    end
    return P
end
const ICON_POINTS = Dict(k => icon_points(v) for (k, v) in ICONS)
