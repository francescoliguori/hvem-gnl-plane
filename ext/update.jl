# Notice of a newer version in the installed program. Nothing is downloaded or installed without a click, and nothing is sent.

const RELEASES = "https://github.com/francescoliguori/hvem-gnl-plane/releases/latest"

"Name of the latest release, such as v0.1.4; empty without a connection or without releases"
function latest_release(releases=RELEASES)
    address = replace(releases, "github.com/" => "api.github.com/repos/")
    try
        answer = IOBuffer(); Downloads.request(address; output=answer, timeout=5)
        return string(get(JSON.parse(String(take!(answer))), "tag_name", ""))
    catch
        return ""
    end
end

"Look for a newer version while the window is already in use"
function check_version!(a::App; latest=latest_release)
    return @async begin
        v = tryparse(VersionNumber, latest())
        if v !== nothing && v > VersionNumber(P.RELEASE)
            a.newer = string(v)
            a.page == :start && (a.rebuild = true)
        end
    end
end

function open_page(address)
    if Sys.iswindows()
        ccall((:ShellExecuteW, "shell32"), stdcall, Ptr{Cvoid}, (Ptr{Cvoid}, Cwstring, Cwstring, Ptr{Cvoid}, Ptr{Cvoid}, Cint),
            C_NULL, "open", address, C_NULL, C_NULL, 1)
    else
        run(Sys.isapple() ? `open $address` : `xdg-open $address`; wait=false)
    end
end

function version_notice!(a::App, margin)
    a.newer == "" && return
    ui = a.ui; r = area(ui, (w, h) -> (w - margin(w) - 440, 78, 440, 44))
    box!(ui, r; fill=:soft, stroke=:accent, radius=8)
    text_in!(ui, r, "Version $(a.newer) is available"; weight=:medium, colour=:text, pad=16)
    button!(() -> open_page(RELEASES), ui, part(ui, r, (x, y, w, h) -> (x + w - 184, y + 7, 130, 30)); label="Download it",
        style=:fill, tip="Open the page of the new version in the browser; its installer replaces this one")
    button!(() -> (a.newer = ""; a.rebuild = true), ui, part(ui, r, (x, y, w, h) -> (x + w - 44, y + 7, 32, 30)); icon=:close,
        iconsize=16, tip="Not now")
end
