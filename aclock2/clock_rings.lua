require 'cairo'

local _dir = debug.getinfo(1,'S').source:match('^@(.*/)') or './'
local theme = dofile(_dir .. '../theme.lua')

local function hex_rgb(hex)
    return math.floor(hex / 65536) / 255,
           math.floor(hex / 256) % 256 / 255,
           hex % 256 / 255
end

local function arc(cr, cx, cy, radius, lw, r, g, b, a, frac)
    if frac <= 0 then return end
    local s = -math.pi / 2
    local e = s + frac * 2 * math.pi
    cairo_set_line_width(cr, lw)
    cairo_set_line_cap(cr, CAIRO_LINE_CAP_ROUND)
    cairo_set_source_rgba(cr, r, g, b, a)
    cairo_arc(cr, cx, cy, radius, s, e)
    cairo_stroke(cr)
end

local function full_circle(cr, cx, cy, radius, lw, r, g, b, a)
    cairo_set_line_width(cr, lw)
    cairo_set_line_cap(cr, CAIRO_LINE_CAP_BUTT)
    cairo_set_source_rgba(cr, r, g, b, a)
    cairo_arc(cr, cx, cy, radius, 0, 2 * math.pi)
    cairo_stroke(cr)
end

-- Tick marks contained within the bezel ring.
-- Quarter-hour positions (i % 3 == 0) drawn at 4px, others at 2px.
local function tick_marks(cr, cx, cy, radius, ring_lw, count, r, g, b, a)
    local half = 3
    cairo_set_line_cap(cr, CAIRO_LINE_CAP_ROUND)
    cairo_set_source_rgba(cr, r, g, b, a)
    for i = 0, count - 1 do
        cairo_set_line_width(cr, (i % 3 == 0) and 2 or 1)
        local angle = -math.pi / 2 + i * 2 * math.pi / count
        local ca, sa = math.cos(angle), math.sin(angle)
        cairo_move_to(cr, cx + (radius - half) * ca, cy + (radius - half) * sa)
        cairo_line_to(cr, cx + (radius + half) * ca, cy + (radius + half) * sa)
        cairo_stroke(cr)
    end
end

-- Ring layout (lw=9, gap=6 between inner pairs):
--   minutes  r=33  → edges 28.5 – 37.5
--   gap 6         → 37.5 – 43.5
--   hours    r=48  → edges 43.5 – 52.5
--   gap 6         → 52.5 – 58.5
--   seconds  r=63  → edges 58.5 – 67.5
--   gap 3.5       → 67.5 – 71
--   bezel    r=78  → edges 71   – 85   (lw=14)

-- Fraction (0-1) of the current wall-clock second, without forking.
-- /proc/uptime has sub-second precision but ticks over at a different moment
-- from the wall clock. The true wall-minus-uptime offset always lies between
-- now-up and now-up+1, so clamping to that range locks on within a second,
-- and re-locks if the system clock is changed.
local clock_offset
local function second_fraction(now)
    local f = io.open("/proc/uptime")
    if not f then return 0 end
    local up = tonumber(f:read("*l"):match("^%S+"))
    f:close()
    local lo = now - up
    clock_offset = math.max(lo, math.min(lo + 1, clock_offset or lo))
    return up + clock_offset - now
end

function conky_draw_clock()
    if conky_window == nil then return end

    local cs = cairo_xlib_surface_create(
        conky_window.display,
        conky_window.drawable,
        conky_window.visual,
        conky_window.width,
        conky_window.height
    )
    local cr = cairo_create(cs)

    local W  = conky_window.width
    local H  = conky_window.height
    local cx = W / 2
    local cy = H / 2

    local now = os.time()
    local t   = os.date("*t", now)
    local h12 = t.hour % 12
    local m   = t.min

    local s = t.sec + second_fraction(now)

    -- smooth fractions: each unit carries sub-unit precision
    local sec_frac  = s / 60
    local min_frac  = (m + s / 60) / 60
    local hour_frac = (h12 + m / 60 + s / 3600) / 12

    -- ── colors ───────────────────────────────────────────────────────
    local c_sec  = { 0.08, 0.76, 0.76 }  -- teal
    local c_min  = { 0.16, 0.60, 0.36 }  -- green
    local c_hour = { 0.596, 0.984, 0.596 }  -- pale green #98FB98
    local c_bg   = { 0.06, 0.28, 0.34 }  -- disc fill
    local c_track= { 0.18, 0.20, 0.28 }  -- dim track rings

    -- ── background disc ──────────────────────────────────────────────
    cairo_arc(cr, cx, cy, 69, 0, 2 * math.pi)
    cairo_set_source_rgba(cr, c_bg[1], c_bg[2], c_bg[3], 0.90)
    cairo_fill(cr)

    -- ── outer bezel ring + hour tick marks ───────────────────────────
    local br, bg, bb = hex_rgb(theme.border_color)
    full_circle(cr, cx, cy, 78, 14, br, bg, bb, 1.0)
    tick_marks (cr, cx, cy, 78, 14, 12, 1.0, 1.0, 1.0, 0.95)

    -- ── track rings (dim full circles) ───────────────────────────────
    full_circle(cr, cx, cy, 63, 9, c_track[1], c_track[2], c_track[3], 0.55)
    full_circle(cr, cx, cy, 48, 9, c_track[1], c_track[2], c_track[3], 0.55)
    full_circle(cr, cx, cy, 33, 9, c_track[1], c_track[2], c_track[3], 0.55)

    -- ── ring 1 – teal – seconds ───────────────────────────────────────
    arc(cr, cx, cy, 63, 9, c_sec[1],  c_sec[2],  c_sec[3],  1.00, sec_frac)

    -- ── ring 2 – green – minutes ──────────────────────────────────────
    arc(cr, cx, cy, 48, 9, c_min[1],  c_min[2],  c_min[3],  1.00, min_frac)

    -- ── ring 3 – red/pink – hours ─────────────────────────────────────
    arc(cr, cx, cy, 33, 9, c_hour[1], c_hour[2], c_hour[3], 1.00, hour_frac)

    -- ── centre dot ───────────────────────────────────────────────────
    -- cairo_set_source_rgba(cr, 0.08, 0.76, 0.76, 1.00)
    -- cairo_arc(cr, cx, cy, 7, 0, 2 * math.pi)
    -- cairo_fill(cr)

    -- ── time text ────────────────────────────────────────────────────
    local ampm  = t.hour < 12 and "a" or "p"
    local h12d  = h12 == 0 and 12 or h12
    local label = string.format("%d:%02d%s", h12d, m, ampm)
    cairo_select_font_face(cr, "DejaVu Sans",
        CAIRO_FONT_SLANT_NORMAL, CAIRO_FONT_WEIGHT_BOLD)
    cairo_set_font_size(cr, 12)

    local te = cairo_text_extents_t:create()
    cairo_text_extents(cr, label, te)
    local tx = cx - (te.width  / 2 + te.x_bearing)
    local ty = cy - (te.height / 2 + te.y_bearing)
    te:destroy()

    cairo_set_source_rgba(cr, 1.0, 1.0, 1.0, 0.95)
    cairo_move_to(cr, tx, ty)
    cairo_show_text(cr, label)

    cairo_destroy(cr)
    cairo_surface_destroy(cs)
end
