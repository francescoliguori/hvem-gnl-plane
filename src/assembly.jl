# Assembly on a precomputed sparsity pattern. The element matrices are computed in parallel; each entry of the global matrix
# is then the sum of its contributions in the order of the elements, so that the result does not depend on the number of threads.

const NTHREADS = Ref(1)

struct AsmData
    K::SparseMatrixCSC{Float64,Int}
    Ke::Vector{Matrix{Float64}}
    Se::Vector{Vector{Float64}}
    ws::Vector{Dict{Int,KernelWS}}
    # K.nzval[i] = Σ Ke[ke[p]][kq[p]] for p in kptr[i]:kptr[i+1]-1, and the same for the internal forces
    kptr::Vector{Int}; ke::Vector{Int32}; kq::Vector{Int32}
    sptr::Vector{Int}; se::Vector{Int32}; sq::Vector{Int32}
end

function gather_index(nt, contribs)
    ptr = zeros(Int, nt + 1)
    for (d, _, _) in contribs; ptr[d+1] += 1; end
    ptr[1] = 1; for i in 1:nt; ptr[i+1] += ptr[i]; end
    E = Vector{Int32}(undef, ptr[end] - 1); Q = similar(E); pos = ptr[1:nt]
    for (d, e, q) in contribs
        E[pos[d]] = e; Q[pos[d]] = q; pos[d] += 1
    end
    return ptr, E, Q
end

function AsmData(els, nd::Int)
    I = Int[]; J = Int[]
    for el in els, j in el.dofs, i in el.dofs
        push!(I, i); push!(J, j)
    end
    K = sparse(I, J, zeros(length(I)), nd, nd)
    emap = map(els) do el
        idx = Vector{Int}(undef, length(el.dofs)^2); q = 0
        for j in el.dofs, i in el.dofs
            q += 1; r = K.colptr[j]:K.colptr[j+1]-1
            idx[q] = r[searchsortedfirst(view(K.rowval, r), i)]
        end
        idx
    end
    kptr, ke, kq = gather_index(nnz(K), ((emap[e][q], e,
        q) for e in eachindex(els) for q in eachindex(emap[e])))
    sptr, se, sq = gather_index(nd, ((d, e, q) for (e, el) in enumerate(els) for (q, d) in enumerate(el.dofs)))
    return AsmData(K, [zeros(length(el.dofs), length(el.dofs)) for el in els],
        [zeros(length(el.dofs)) for el in els],
                   [Dict{Int,KernelWS}() for _ in 1:max(NTHREADS[], 1)], kptr, ke, kq, sptr, se, sq)
end

workspace(a::AsmData, t::Int, el) = get!(() -> KernelWS(el), a.ws[t], length(el.nodes))

"Run f(i, t) for i = 1:n in `nt` contiguous blocks, t being the index of the block"
function foreach_block(f, n::Int, nt::Int)
    nbl = BLAS.get_num_threads(); nbl > 1 && BLAS.set_num_threads(1)
    try
        nt = min(nt, n)
        if nt <= 1
            for e in 1:n; f(e, 1); end
        else
            Threads.@threads for t in 1:nt
                for e in div((t - 1) * n, nt)+1:div(t * n, nt); f(e, t); end
            end
        end
    finally
        nbl > 1 && BLAS.set_num_threads(nbl)
    end
    return nothing
end

"""
    assemble(m, U; stresses=:mixed) -> K, S

Tangent matrix, with the stress parameters eliminated element by element, and internal forces at the displacements `U`.
`stresses` selects the stress parameters of the geometric matrix: `:mixed` (those of the path-following iteration),
`:compatible` (β = H⁻¹ e(U)) or `:none`. K is the internal matrix of the model, overwritten by the next assembly.
"""
function assemble(m, U; stresses=:mixed)
    a = m.asm; nt = length(a.ws)
    foreach_block(length(m.els), nt) do e, t
        el = m.els[e]
        elem_kernel!(a.Ke[e], a.Se[e], el, view(U, el.dofs), stresses, workspace(a, t, el))
    end
    nz = a.K.nzval; S = zeros(m.nd)
    foreach_block(length(nz), nt) do i, _
        s = 0.0
        @inbounds for p in a.kptr[i]:a.kptr[i+1]-1; s += a.Ke[a.ke[p]][a.kq[p]]; end
        @inbounds nz[i] = s
    end
    foreach_block(m.nd, nt) do d, _
        s = 0.0
        @inbounds for p in a.sptr[d]:a.sptr[d+1]-1; s += a.Se[a.se[p]][a.sq[p]]; end
        @inbounds S[d] = s
    end
    return a.K, S
end

"Update of the stress parameters after a correction: Δβ += H⁻¹ (B Δu) + H⁻¹ e − (β + Δβ)"
function update_stresses!(m, Up)
    a = m.asm
    foreach_block(length(m.els), length(a.ws)) do e, t
        el = m.els[e]; ws = workspace(a, t, el)
        mul!(ws.v, el.B, view(Up, el.dofs))
        mul!(ws.v2, el.Hinv, ws.v)
        el.dbeta .+= ws.v2 .+ el.Ss
    end
end
