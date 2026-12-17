# Riks arc-length method for the mixed problem in (u, β), with β eliminated element by element.

"""
    arclength(m; lamx, b0, stepx, ...) -> lam, Us, iterations, status

- `lamx`    largest load factor: the analysis ends at the first point beyond it;
- `b0`      first load increment, as a fraction of `lamx`;
- `stepx`   largest number of steps;
- `toll`    tolerance on the correction of the displacements, relative to the first increment;
- `betax`   largest growth of the step from one point to the next, `betam` the smallest;
- `dumax`   largest increment of a displacement component in a step;
- `loopx`, `loopd`  largest and desired number of iterations in a step;
- `falsex`  number of consecutive halvings of the step after which the analysis is abandoned;
- `callback(step, lam, U)`  called at every converged point; the analysis stops if it returns `false`.

`status` is `:completed` (load factor reached), `:stopped` (by the callback), `:max_steps` or `:not_converged`.
"""
function arclength(m::Model; lamx, b0, stepx, toll=1e-4, loopx=20, loopd=4, betam=0.5, betax=1.2, falsex=5,
    dumax=Inf,
                   callback=(step, lam, U) -> true)
    fr = free_dofs(m); nd = m.nd
    Ur = linear_solve(m)
    dlam = b0 * lamx
    dU = dlam * Ur
    for el in m.els
        _, B0, _ = elem_strains(el, zeros(length(el.dofs)))
        fill!(el.beta, 0)
        el.dbeta = el.Hinv * B0 * Ur[el.dofs] * dlam
        el.dbeta0 = copy(el.dbeta)
    end
    dU0 = copy(dU); dlam0 = dlam
    U = zeros(nd); Up = zeros(nd); lam = 0.0
    mu = dot(Ur[fr], Ur[fr]) / 1000
    eps = dot(dU[fr], dU[fr]) * toll^2
    lams = [0.0]; Us = [copy(U)]
    step = 0; iter = 0; npf = 0; status = :completed; F = nothing; pattern = nothing
    while abs(lam) <= lamx
        step >= stepx && (status = :max_steps; break)
        loop = 0; conv = false
        while !conv && loop < loopx
            UdU = U + dU
            Kt, S = assemble(m, UdU)
            P, KP = load_vector(m, UdU)
            nnz(KP) > 0 && (Kt = Kt - (lam + dlam) * KP)
            R = (lam + dlam) * P - S
            A = Kt[fr, fr]          # the ordering of the factorisation depends only on the pattern, which does not change
            F = pattern == (A.colptr, A.rowval) ? lu!(F, A) : lu(A)
            pattern = (A.colptr, A.rowval)
            X = F \ [P[fr] R[fr]]
            Ur .= 0; Up .= 0
            Ur[fr] = X[:, 1]
            Up[fr] = X[:, 2]
            lamp = -dot(dU[fr], Up[fr]) / (mu * dlam + dot(dU[fr], Ur[fr]))
            dlam += lamp
            Up .+= lamp * Ur
            dU .+= Up
            update_stresses!(m, Up)
            loop += 1
            conv = dot(Up[fr], Up[fr]) <= eps
        end
        if conv
            lam += dlam; U .+= dU
            dlam0 = dlam; dU0 .= dU
            β = clamp(1.0 - (0.6 * (loop - loopd)) / (loop + loopd), betam, betax)
            (mx = maximum(abs, dU0); β * mx > dumax && (β = dumax / mx))
            dlam = β * dlam0; dU .= β * dU0
            for el in m.els
                el.beta .+= el.dbeta
                el.dbeta0 .= el.dbeta
                el.dbeta .= β * el.dbeta0
            end
            step += 1; npf = 0; iter += loop
            push!(lams, lam); push!(Us, copy(U))
            callback(step, lam, Us[end]) === false && (status = :stopped; break)
        else
            # the step is repeated with half the increment
            dlam0 *= 0.5; dU0 .*= 0.5
            for el in m.els
                el.dbeta0 .*= 0.5
                el.dbeta .= el.dbeta0
            end
            dU .= dU0; dlam = dlam0
            npf += 1
            npf >= falsex && (status = :not_converged; break)
        end
    end
    return lams, Us, iter, status
end
