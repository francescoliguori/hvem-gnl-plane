# Window shown while the program starts: the icon with a polygonal mesh that changes all the time. It is drawn with GDI+ by a
# thread of Windows of its own, because the thread of Julia is busy loading the program.

const SPLASH = Threads.Atomic{Int}(0)                       # 0 closed, 1 open, 2 to close
const SPLASH_TEXT = Ref("")
const P2 = NTuple{2,Float32}
const Handle = Ptr{Cvoid}

struct StartupInput
    version::UInt32
    callback::Handle
    no_thread::Int32
    no_codecs::Int32
end

struct BitmapHeader
    size::UInt32
    width::Int32
    height::Int32
    planes::UInt16
    bits::UInt16
    compression::UInt32
    image::UInt32
    xppm::Int32
    yppm::Int32
    used::UInt32
    important::UInt32
end

"Cells of the Voronoi diagram of the points in the unit square"
function cells(points)
    map(eachindex(points)) do i
        c = P2[(0, 0), (1, 0), (1, 1), (0, 1)]
        for j in eachindex(points)
            j == i && continue
            n = points[j] .- points[i]; m = (points[j] .+ points[i]) ./ 2
            side(p) = sum((p .- m) .* n)
            out = P2[]
            for k in eachindex(c)
                p, q = c[k], c[mod1(k + 1, length(c))]; a, b = side(p), side(q)
                a <= 0 && push!(out, p)
                a * b < 0 && push!(out, p .+ (q .- p) .* (a / (a - b)))
            end
            c = out
        end
        c
    end
end

"Points that move in the square and bounce on its sides"
function move!(points, speeds, dt)
    for i in eachindex(points)
        (x, y), (u, v) = points[i] .+ speeds[i] .* dt, speeds[i]
        (x < 0.06 || x > 0.94) && (u = -u)
        (y < 0.06 || y > 0.94) && (v = -v)
        speeds[i] = (u, v); points[i] = clamp.((x, y), 0.06f0, 0.94f0)
    end
end

function fill_rounded(g, colour, x, y, w, h, r; edge=0x00000000)
    path = Ref{Handle}(); @ccall "gdiplus".GdipCreatePath(0::Int32, path::Ref{Handle})::Int32
    d = Float32(2r)
    for (px, py, start) in ((x, y, 180), (x + w - 2r, y, 270), (x + w - 2r, y + h - 2r, 0), (x, y + h - 2r, 90))
        @ccall "gdiplus".GdipAddPathArc(path[]::Handle, px::Float32, py::Float32, d::Float32, d::Float32, start::Float32,
            90::Float32)::Int32
    end
    @ccall "gdiplus".GdipClosePathFigure(path[]::Handle)::Int32
    brush = Ref{Handle}(); @ccall "gdiplus".GdipCreateSolidFill(colour::UInt32, brush::Ref{Handle})::Int32
    @ccall "gdiplus".GdipFillPath(g::Handle, brush[]::Handle, path[]::Handle)::Int32
    @ccall "gdiplus".GdipDeleteBrush(brush[]::Handle)::Int32
    if edge != 0
        pen = Ref{Handle}(); @ccall "gdiplus".GdipCreatePen1(edge::UInt32, 1::Float32, 2::Int32, pen::Ref{Handle})::Int32
        @ccall "gdiplus".GdipDrawPath(g::Handle, pen[]::Handle, path[]::Handle)::Int32
        @ccall "gdiplus".GdipDeletePen(pen[]::Handle)::Int32
    end
    @ccall "gdiplus".GdipDeletePath(path[]::Handle)::Int32
end

function text(g, s, family, size, colour, y, width)
    font = Ref{Handle}(); @ccall "gdiplus".GdipCreateFont(family::Handle, size::Float32, 0::Int32, 2::Int32, font::Ref{Handle})::Int32
    format = Ref{Handle}(); @ccall "gdiplus".GdipCreateStringFormat(0::Int32, 0::UInt16, format::Ref{Handle})::Int32
    @ccall "gdiplus".GdipSetStringFormatAlign(format[]::Handle, 1::Int32)::Int32
    brush = Ref{Handle}(); @ccall "gdiplus".GdipCreateSolidFill(colour::UInt32, brush::Ref{Handle})::Int32
    w = transcode(UInt16, s); box = Ref(NTuple{4,Float32}((0, y, width, 2size)))
    @ccall "gdiplus".GdipDrawString(g::Handle, w::Ptr{UInt16}, length(w)::Int32, font[]::Handle, box::Ref{NTuple{4,Float32}},
        format[]::Handle, brush[]::Handle)::Int32
    @ccall "gdiplus".GdipDeleteBrush(brush[]::Handle)::Int32
    @ccall "gdiplus".GdipDeleteStringFormat(format[]::Handle)::Int32
    @ccall "gdiplus".GdipDeleteFont(font[]::Handle)::Int32
end

function family(name)
    f = Ref{Handle}()
    for n in (name, "Segoe UI")
        @ccall("gdiplus".GdipCreateFontFamilyFromName(n::Cwstring, C_NULL::Handle, f::Ref{Handle})::Int32) == 0 && return f[]
    end
    return C_NULL
end

"The tile of the icon, of side t at (x, y), with the mesh of the points"
function icon(g, x, y, t, points)
    fill_rounded(g, 0xFF22609E, x, y, t, t, 0.16t)
    a = 0.17t; s = t - 2a; pen = Ref{Handle}()
    @ccall "gdiplus".GdipCreatePen1(0xFFFFFFFF::UInt32, (0.04t)::Float32, 2::Int32, pen::Ref{Handle})::Int32
    @ccall "gdiplus".GdipSetPenLineJoin(pen[]::Handle, 2::Int32)::Int32
    for c in cells(points)
        q = [P2((x + a + s * p[1], y + a + s * p[2])) for p in c]
        @ccall "gdiplus".GdipDrawPolygon(g::Handle, pen[]::Handle, q::Ptr{P2}, length(q)::Int32)::Int32
    end
    @ccall "gdiplus".GdipDeletePen(pen[]::Handle)::Int32
    @ccall "gdiplus".GdipCreatePen1(0xFFFFFFFF::UInt32, (0.06t)::Float32, 2::Int32, pen::Ref{Handle})::Int32
    @ccall "gdiplus".GdipDrawRectangle(g::Handle, pen[]::Handle, (x + a)::Float32, (y + a)::Float32, s::Float32, s::Float32)::Int32
    @ccall "gdiplus".GdipDeletePen(pen[]::Handle)::Int32
end

function run_splash()
    @ccall "user32".SetProcessDpiAwarenessContext(Handle(-4)::Handle)::Cint
    z = @ccall("user32".GetDpiForSystem()::UInt32) / 96
    m, W, H = 24z, 360z, 290z; w, h = round(Int32, W + 2m), round(Int32, H + 2m)
    area = zeros(Int32, 4); @ccall "user32".SystemParametersInfoW(0x30::UInt32, 0::UInt32, area::Ptr{Int32}, 0::UInt32)::Cint
    x0, y0 = Int32((area[1] + area[3] - w) ÷ 2), Int32((area[2] + area[4] - h) ÷ 2)
    window = @ccall "user32".CreateWindowExW(0x08080080::UInt32, "STATIC"::Cwstring, "PlaneHVEM"::Cwstring, 0x80000000::UInt32,
        x0::Cint, y0::Cint, w::Cint, h::Cint, C_NULL::Handle, C_NULL::Handle, C_NULL::Handle, C_NULL::Handle)::Handle
    window == C_NULL && return
    screen = @ccall "user32".GetDC(C_NULL::Handle)::Handle
    memory = @ccall "gdi32".CreateCompatibleDC(screen::Handle)::Handle
    bits = Ref{Handle}(); header = Ref(BitmapHeader(40, w, -h, 1, 32, 0, 0, 0, 0, 0, 0))
    dib = @ccall "gdi32".CreateDIBSection(memory::Handle, header::Ref{BitmapHeader}, 0::UInt32, bits::Ref{Handle}, C_NULL::Handle,
        0::UInt32)::Handle
    @ccall "gdi32".SelectObject(memory::Handle, dib::Handle)::Handle
    token = Ref{UInt}(); input = Ref(StartupInput(1, C_NULL, 0, 0))
    @ccall "gdiplus".GdiplusStartup(token::Ref{UInt}, input::Ref{StartupInput}, C_NULL::Handle)::Int32
    image = Ref{Handle}()
    @ccall "gdiplus".GdipCreateBitmapFromScan0(w::Int32, h::Int32, (4w)::Int32, 0xE200B::Int32, bits[]::Handle, image::Ref{Handle})::Int32
    graphics = Ref{Handle}(); @ccall "gdiplus".GdipGetImageGraphicsContext(image[]::Handle, graphics::Ref{Handle})::Int32
    g = graphics[]
    @ccall "gdiplus".GdipSetSmoothingMode(g::Handle, 4::Int32)::Int32
    @ccall "gdiplus".GdipSetTextRenderingHint(g::Handle, 4::Int32)::Int32
    @ccall "gdiplus".GdipSetPixelOffsetMode(g::Handle, 4::Int32)::Int32
    title, small = family("Segoe UI Semibold"), family("Segoe UI")
    points = P2[(0.25, 0.3), (0.72, 0.22), (0.55, 0.62), (0.2, 0.78), (0.82, 0.8), (0.4, 0.5)]
    speeds = [P2((0.55cos(a), 0.55sin(a))) for a in (0.4, 2.2, 3.9, 5.3, 1.3, 4.6)]
    message = zeros(UInt8, 48); alpha = 255; clock = time(); shown = false
    while alpha > 0
        GC.safepoint()
        while @ccall("user32".PeekMessageW(message::Ptr{UInt8}, C_NULL::Handle, 0::UInt32, 0::UInt32, 1::UInt32)::Cint) != 0
            @ccall "user32".DispatchMessageW(message::Ptr{UInt8})::Int
        end
        now = time(); move!(points, speeds, Float32(now - clock)); clock = now
        @ccall "gdiplus".GdipGraphicsClear(g::Handle, 0::UInt32)::Int32
        for k in 1:6
            fill_rounded(g, 0x06000000, m - k, m - k + 3z, W + 2k, H + 2k, 14z + k)
        end
        fill_rounded(g, 0xFFFFFFFF, m, m, W, H, 14z; edge=0xFFD5DCE5)
        icon(g, m + (W - 120z) / 2, m + 40z, 120z, points)
        text(g, "PlaneHVEM", title, 26z, 0xFF14181F, m + 184z, 2m + W)
        text(g, SPLASH_TEXT[], small, 15z, 0xFF586271, m + 224z, 2m + W)
        SPLASH[] == 2 && (alpha -= 64)
        blend = Ref(0x01000000 | UInt32(max(alpha, 0)) << 16)
        @ccall "user32".UpdateLayeredWindow(window::Handle, screen::Handle, Ref((x0, y0))::Ref{NTuple{2,Int32}},
            Ref((w, h))::Ref{NTuple{2,Int32}}, memory::Handle, Ref((Int32(0), Int32(0)))::Ref{NTuple{2,Int32}}, 0::UInt32,
            blend::Ref{UInt32}, 2::UInt32)::Cint
        shown || (@ccall("user32".ShowWindow(window::Handle, 4::Cint)::Cint); shown = true)
        while time() - now < 1 / 40                         # short waits, so that the collector of Julia never waits long
            @ccall "kernel32".Sleep(4::UInt32)::Cvoid
            GC.safepoint()
        end
    end
    @ccall "user32".DestroyWindow(window::Handle)::Cint
    @ccall "gdiplus".GdipDeleteGraphics(g::Handle)::Int32
    @ccall "gdiplus".GdipDisposeImage(image[]::Handle)::Int32
    @ccall "gdi32".DeleteDC(memory::Handle)::Cint
    @ccall "gdi32".DeleteObject(dib::Handle)::Cint
    @ccall "user32".ReleaseDC(C_NULL::Handle, screen::Handle)::Cint
end

function splash_thread(::Handle)::UInt32
    try
        run_splash()
    catch
    end
    SPLASH[] = 0
    return 0
end

"Open the window of the start, on Windows only"
function open_splash(subtitle)
    Sys.iswindows() && Threads.atomic_cas!(SPLASH, 0, 1) == 0 || return
    SPLASH_TEXT[] = subtitle
    f = @cfunction(splash_thread, UInt32, (Handle,))
    thread = @ccall "kernel32".CreateThread(C_NULL::Handle, 0::Csize_t, f::Handle, C_NULL::Handle, 0::UInt32, C_NULL::Handle)::Handle
    thread == C_NULL ? (SPLASH[] = 0) : @ccall("kernel32".CloseHandle(thread::Handle)::Cint)
    return
end

close_splash() = (Threads.atomic_cas!(SPLASH, 1, 2); nothing)
