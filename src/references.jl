# Solutions of the inextensible Euler-Bernoulli strip, used to check the examples.

"Strip rolled up by an end couple, θ = M L / EI: axial and transverse displacement of the tip over L"
rollup_exact(θ) = abs(θ) < 1e-12 ? (0.0, 0.0) : (sin(θ) / θ - 1, (1 - cos(θ)) / θ)

"Complete elliptic integrals K(k) and E(k), by the arithmetic-geometric mean"
function elliptic_KE(k)
    a = 1.0; b = sqrt(1 - k^2); c = k; s = 0.5 * c^2; p = 0.5
    while abs(c) > 1e-15
        a, b, c = (a + b) / 2, sqrt(a * b), (a - b) / 2
        p *= 2; s += p * c^2
    end
    K = π / (2a)
    return K, K * (1 - s)
end

"Cantilever under an axial load, at the tip rotation α: load over the critical one, lateral and axial tip displacement over L"
function compressed_elastica(α)
    k = sin(α / 2); K, E = elliptic_KE(k)
    return (2K / π)^2, 2k / K, 2 - 2E / K
end

"Cantilever under a transverse dead load P = λ EI / L²: deflection and shortening of the tip over L, tip rotation"
function transverse_elastica(λ; n=4000)
    function shoot(κ0)
        h = 1 / n; θ = 0.0; κ = κ0; x = 0.0; y = 0.0
        f(θ, κ) = (κ, -λ * cos(θ))
        for _ in 1:n
            k1 = f(θ, κ); k2 = f(θ + h / 2 * k1[1], κ + h / 2 * k1[2])
            k3 = f(θ + h / 2 * k2[1], κ + h / 2 * k2[2]); k4 = f(θ + h * k3[1], κ + h * k3[2])
            θn = θ + h / 6 * (k1[1] + 2k2[1] + 2k3[1] + k4[1])
            θm = θ + h / 2 * k2[1]
            x += h / 6 * (cos(θ) + 4cos(θm) + cos(θn)); y += h / 6 * (sin(θ) + 4sin(θm) + sin(θn))
            κ += h / 6 * (k1[2] + 2k2[2] + 2k3[2] + k4[2]); θ = θn
        end
        return κ, x, y, θ
    end
    lo, hi = 0.0, λ
    for _ in 1:80
        mid = (lo + hi) / 2
        shoot(mid)[1] < 0 ? (lo = mid) : (hi = mid)
    end
    _, x, y, θ = shoot((lo + hi) / 2)
    return y, 1 - x, θ
end
