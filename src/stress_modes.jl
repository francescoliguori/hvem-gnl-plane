# Self-equilibrated stress modes (S_rr, S_ss, S_rs) in the local coordinates (r, s) of the element.
# Columns of the library:  1:3 constant, 4:7 degree 1, 8:12 degree 2, 13:18 degree 3, 19:25 degree 4, 26:33 degree 5.

"Polynomial degree of the columns of the library"
const LIB_DEG = [0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 2, 3, 3, 3, 3, 3, 3, 4, 4, 4, 4, 4, 4, 4, 5, 5, 5, 5, 5, 5, 5,
    5]
const NLIB = length(LIB_DEG)

"Largest number of vertices of an element covered by the stress modes"
const MAX_SIDES = 18

stress_library(r, t) = stress_library!(zeros(3, NLIB), r, t)

"The library at (r, t) written in L, whose entries are all overwritten"
function stress_library!(L, r, t)
    fill!(L, 0)
    L[1, 1] = 1; L[2, 2] = 1; L[3, 3] = 1
    L[1, 4] = t
    L[2, 5] = r
    L[2, 6] = -t; L[3, 6] = r
    L[1, 7] = -r; L[3, 7] = t
    L[1, 8] = t^2
    L[2, 9] = r^2
    L[2, 10] = -2r * t; L[3, 10] = r^2
    L[1, 11] = -2r * t; L[3, 11] = t^2
    L[1, 12] = -r^2 / 2; L[2, 12] = -t^2 / 2; L[3, 12] = r * t
    L[1, 13] = t^3
    L[2, 14] = r^3
    L[2, 15] = -3r^2 * t; L[3, 15] = r^3
    L[1, 16] = -3r * t^2; L[3, 16] = t^3
    L[1, 17] = -r^3 / 3;  L[2, 17] = -r * t^2; L[3, 17] = r^2 * t
    L[1, 18] = -r^2 * t;  L[2, 18] = -t^3 / 3; L[3, 18] = r * t^2
    # degrees 4 and 5, from the Airy functions r^i t^(6-i) and r^i t^(7-i)
    for (first, d) in ((18, 6), (25, 7)), i in 0:d
        j = d - i; c = first + i + 1
        L[1, c] = j * (j - 1) * r^i * t^max(j - 2, 0) * (j >= 2)
        L[2, c] = i * (i - 1) * r^max(i - 2, 0) * t^j * (i >= 2)
        L[3, c] = -i * j * r^max(i - 1, 0) * t^max(j - 1, 0) * (i >= 1 && j >= 1)
    end
    return L
end

"""
    stress_modes(n) -> T

Modes of an element with `n` vertices, one per row, as combinations of the columns of the library (table of the stress
modes of the paper): 2n − 3 modes up to n = 9, complete bases from 10 to $MAX_SIDES vertices.
"""
function stress_modes(n::Int)
    if n == 6                       # constant and linear modes and two combinations of degree 2
        T = zeros(9, 25)
        for k in 1:7; T[k, k] = 1; end
        T[8, 8] = 1; T[8, 9] = -1; T[8, 12] = -2
        T[9, 10] = 1; T[9, 11] = -1
        return T
    end
    sel = n == 3 ? (1:3) : n == 4 ? (1:5) : n == 5 ? (1:7) : n == 7 ? (1:11) : n == 8 ? [1:11; 13; 14] :
          n == 9 ? [1:11; 13:16] : n == 10 ? (1:18) : 11 <= n <= 14 ? (1:25) : 15 <= n <= MAX_SIDES ? (1:33) :
          error("an element has $n sides: the stress modes cover elements with 3 to $MAX_SIDES sides")
    return Matrix(1.0I, NLIB, NLIB)[sel, 1:(n > 14 ? NLIB : 25)]
end
