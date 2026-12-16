# Numbers of the tables of the paper, as printed. Every entry is a string, so that the number of printed digits fixes the
# tolerance of the comparison (half a unit of the last digit).   mesh => (E_Γ ..., Biot ...)

# displacement v_C at load factor 1 and its error [%] against the reference of each law, the solution on 128x128 quadrilaterals
const COOK_REFERENCE = (9.188967, 9.399906)
const COOK = [
    "quadrilaterals 2x2" => ("8.582", "-6.61", "8.529", "-9.27"), "quadrilaterals 4x4" => ("8.891", "-3.24", "9.041", "-3.82"),
    "quadrilaterals 8x8" => ("9.073", "-1.26", "9.268", "-1.40"), "quadrilaterals 16x16" => ("9.144", "-0.48", "9.352", "-0.51"),
    "dual m1" => ("9.195", "0.07", "9.339", "-0.65"), "dual m2" => ("9.136", "-0.57", "9.208", "-2.04"), "dual m3" => ("9.156", "-0.36", "9.328", "-0.77"),
    "dual m4" => ("9.166", "-0.25", "9.361", "-0.42"), "dual m5" => ("9.177", "-0.13", "9.383", "-0.18")]

# strip with h = 5. The errors are against the path of 320x16 rectangles with the same law (strip_references.json)
# critical multiplier and largest error [%] on the load along the path, at equal tip rotation between 0.2 rad and 165 degrees
const AXIAL = [
    "quadrilaterals 8x2" => ("1.0049", "5.67", "1.0054", "11.74"), "quadrilaterals 12x2" => ("1.0013", "2.03", "1.0018", "4.50"),
    "quadrilaterals 16x2" => ("1.0001", "1.10", "1.0006", "2.36"), "quadrilaterals 40x2" => ("0.9987", "0.32", "0.9992", "0.51"),
    "dual m1" => ("1.0204", "2.20", "1.0211", "2.25"), "dual m2" => ("1.0089", "1.06", "1.0094", "1.12"), "dual m3" => ("1.0011", "0.28", "1.0016", "0.28")]

# largest errors [%] on the deflection w and on the axial displacement u, at equal load factor between 0.5 and 10
const TRANSVERSE = [
    "quadrilaterals 8x2" => ("1.10", "2.15", "2.02", "3.84"), "quadrilaterals 16x2" => ("0.18", "0.37", "0.31", "0.65"),
    "quadrilaterals 40x2" => ("0.054", "0.094", "0.072", "0.13"),
    "dual m1" => ("2.14", "4.14", "2.16", "4.21"), "dual m2" => ("1.00", "1.98", "1.00", "2.00"), "dual m3" => ("0.26", "0.53", "0.26", "0.53")]

# largest error of the tip centroid over L at the load factors 0.25, 0.5, 0.75 and 1
const ROLLUP = [
    "quadrilaterals 16x2" => ("2.3e-2", "4.9e-2"), "quadrilaterals 40x2" => ("2.2e-3", "7.5e-3"),
    "quadrilaterals 80x2" => ("8.2e-4", "1.4e-3"), "dual m1" => ("2.3e-2", "2.5e-2"), "dual m2" => ("1.8e-2", "2.0e-2")]

# loads at the limit points A and C (E_Γ, then Biot) and first multipliers of the quadratic and linearised buckling problems
const ARCH = [
    "quadrilaterals 20x2" => ("25.76", "7.60", "25.87", "7.57", "50.89", "79.72"),
    "quadrilaterals 40x4" => ("25.44", "7.87", "25.55", "7.84", "50.25", "79.00"),
    "quadrilaterals 138x4" => ("25.31", "7.99", "25.42", "7.96", "49.98", "78.81"),
    "dual m1" => ("25.02", "9.01", "25.16", "8.99", "49.40", "81.61"),
    "dual m2" => ("25.08", "8.66", "25.21", "8.62", "49.53", "80.19"),
    "dual m3" => ("24.82", "8.86", "24.95", "8.82", "49.00", "80.11")]

# tapered perforated cantilevers: reference critical load and load at v = 0.25 H (both times 100), errors [%] of the critical load on
# the cut grids and on the quadrilaterals, errors [%] of the load at v = 0.25 H on the cut grids; sizes h = 1, 0.5, 0.25
const TAPERED = [
    "a" => ("2.8898", "2.976", ("1.07", "0.27", "0.05"), ("1.70", "0.45", "0.13"), ("1.07", "0.27", "0.04")),
    "b" => ("2.6655", "2.736", ("0.77", "0.75", "0.19"), ("2.40", "0.98", "0.28"), ("0.61", "0.79", "0.18")),
    "c" => ("2.7004", "2.771", ("0.87", "0.74", "0.17"), ("2.09", "0.90", "0.28"), ("0.99", "0.78", "0.16")),
    "d" => ("2.4476", "2.488", ("0.68", "0.98", "0.30"), ("2.68", "1.56", "0.50"), ("0.80", "1.05", "0.28")),
    "e" => ("3.0804", "3.169", ("0.61", "0.39", "0.08"), ("1.97", "0.66", "0.19"), ("0.53", "0.38", "0.07"))]

# number of elements and of degrees of freedom of the meshes
const SIZES = Dict("cook" => Dict("quadrilaterals 4x4" => (16, 50), "dual m1" => (6, 32), "dual m2" => (9, 48), "dual m3" => (25, 128),
                                  "dual m4" => (81, 384), "dual m5" => (289, 1280)),
                   "strip_axial_load" => Dict("quadrilaterals 8x2" => (16, 54), "quadrilaterals 12x2" => (24, 78), "quadrilaterals 40x2" => (80, 246),
                                              "dual m1" => (51, 272), "dual m2" => (99, 528), "dual m3" => (325, 1568)),
                   "strip_transverse_load" => Dict("quadrilaterals 16x2" => (32, 102), "dual m3" => (325, 1568)),
                   "strip_roll_up" => Dict("quadrilaterals 80x2" => (160, 486), "dual m1" => (195, 1040), "dual m2" => (303, 1616)),
                   "shallow_arch" => Dict("quadrilaterals 138x4" => (552, 1390), "dual m1" => (51, 272), "dual m2" => (99, 528), "dual m3" => (195, 1040)))

# Entries known to differ from the printed ones, as "case: description"; they are marked as broken tests. None at present.
const KNOWN_DIFFERENCES = String[]
