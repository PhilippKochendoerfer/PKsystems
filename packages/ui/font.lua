-- pk.ui.font: big text from a pixel font.
--
-- OC has one font with one cell size, so bigger text is drawn from
-- pixels: braille characters give 2x4 dots per cell, which look like
-- solid square pixels in OC (seen in Ocelot); half blocks ▀▄█ give 1x2.
--
-- The font: every glyph is 5 pixels wide and 8 tall. Capitals and digits
-- use rows 1 to 7, row 7 is the baseline, row 8 is for descenders
-- (g, j, p, q, y, comma). One pixel of space follows every glyph.
--
-- Sizes (cells per character, rows):
--   large   braille, the font as it is       3 cells,  2 rows
--   huge    braille, 10x16 pixels            6 cells,  4 rows
--   giant   half blocks, 10x16 pixels        12 cells, 8 rows
-- huge and giant use the hand drawn glyphs of font16.lua (digits and
-- letters); every other character is the 5x8 glyph with each pixel
-- doubled. Smoothing doubled pixels by rule was tried and did not look
-- better (tested in Ocelot).

local unicode = require("unicode")

local M = {}

M.SIZES = {
  large = {mode = "braille", scale = 1},
  huge  = {mode = "braille", scale = 2},
  giant = {mode = "half",    scale = 2},
}

local W, H = 5, 8              -- glyph size in pixels
local GAP = 1                  -- pixels between glyphs

-- Rows from the top, "X" = pixel; rows left out at the end are empty.
M.GLYPHS = {
  [" "] = "",
  ["!"] = "..X.. ..X.. ..X.. ..X.. ..X.. ..... ..X..",
  ["\""] = ".X.X. .X.X. .X.X.",
  ["#"] = ".X.X. .X.X. XXXXX .X.X. XXXXX .X.X. .X.X.",
  ["$"] = "..X.. .XXXX X.X.. .XXX. ..X.X XXXX. ..X..",
  ["%"] = "XX... XX..X ...X. ..X.. .X... X..XX ...XX",
  ["&"] = ".XX.. X..X. X.X.. .X... X.X.X X..X. .XX.X",
  ["'"] = "..X.. ..X.. ..X..",
  ["("] = "...X. ..X.. .X... .X... .X... ..X.. ...X.",
  [")"] = ".X... ..X.. ...X. ...X. ...X. ..X.. .X...",
  ["*"] = "..... ..X.. X.X.X .XXX. X.X.X ..X..",
  ["+"] = "..... ..X.. ..X.. XXXXX ..X.. ..X..",
  [","] = "..... ..... ..... ..... ..... .XX.. ..X.. .X...",
  ["-"] = "..... ..... ..... XXXXX",
  ["."] = "..... ..... ..... ..... ..... .XX.. .XX..",
  ["/"] = "....X ....X ...X. ..X.. .X... X.... X....",
  ["0"] = ".XXX. X...X X..XX X.X.X XX..X X...X .XXX.",
  ["1"] = "..X.. .XX.. ..X.. ..X.. ..X.. ..X.. .XXX.",
  ["2"] = ".XXX. X...X ....X ...X. ..X.. .X... XXXXX",
  ["3"] = "XXXXX ...X. ..X.. ...X. ....X X...X .XXX.",
  ["4"] = "...X. ..XX. .X.X. X..X. XXXXX ...X. ...X.",
  ["5"] = "XXXXX X.... XXXX. ....X ....X X...X .XXX.",
  ["6"] = "..XX. .X... X.... XXXX. X...X X...X .XXX.",
  ["7"] = "XXXXX ....X ...X. ..X.. .X... .X... .X...",
  ["8"] = ".XXX. X...X X...X .XXX. X...X X...X .XXX.",
  ["9"] = ".XXX. X...X X...X .XXXX ....X ...X. .XX..",
  [":"] = "..... .XX.. .XX.. ..... .XX.. .XX..",
  [";"] = "..... .XX.. .XX.. ..... .XX.. .XX.. ..X.. .X...",
  ["<"] = "...X. ..X.. .X... X.... .X... ..X.. ...X.",
  ["="] = "..... ..... XXXXX ..... XXXXX",
  [">"] = ".X... ..X.. ...X. ....X ...X. ..X.. .X...",
  ["?"] = ".XXX. X...X ....X ...X. ..X.. ..... ..X..",
  ["@"] = ".XXX. X...X ....X .XX.X X.X.X X.X.X .XXX.",
  ["A"] = ".XXX. X...X X...X XXXXX X...X X...X X...X",
  ["B"] = "XXXX. X...X X...X XXXX. X...X X...X XXXX.",
  ["C"] = ".XXX. X...X X.... X.... X.... X...X .XXX.",
  ["D"] = "XXX.. X..X. X...X X...X X...X X..X. XXX..",
  ["E"] = "XXXXX X.... X.... XXXX. X.... X.... XXXXX",
  ["F"] = "XXXXX X.... X.... XXXX. X.... X.... X....",
  ["G"] = ".XXX. X...X X.... X.XXX X...X X...X .XXXX",
  ["H"] = "X...X X...X X...X XXXXX X...X X...X X...X",
  ["I"] = ".XXX. ..X.. ..X.. ..X.. ..X.. ..X.. .XXX.",
  ["J"] = "..XXX ...X. ...X. ...X. ...X. X..X. .XX..",
  ["K"] = "X...X X..X. X.X.. XX... X.X.. X..X. X...X",
  ["L"] = "X.... X.... X.... X.... X.... X.... XXXXX",
  ["M"] = "X...X XX.XX X.X.X X.X.X X...X X...X X...X",
  ["N"] = "X...X X...X XX..X X.X.X X..XX X...X X...X",
  ["O"] = ".XXX. X...X X...X X...X X...X X...X .XXX.",
  ["P"] = "XXXX. X...X X...X XXXX. X.... X.... X....",
  ["Q"] = ".XXX. X...X X...X X...X X.X.X X..X. .XX.X",
  ["R"] = "XXXX. X...X X...X XXXX. X.X.. X..X. X...X",
  ["S"] = ".XXXX X.... X.... .XXX. ....X ....X XXXX.",
  ["T"] = "XXXXX ..X.. ..X.. ..X.. ..X.. ..X.. ..X..",
  ["U"] = "X...X X...X X...X X...X X...X X...X .XXX.",
  ["V"] = "X...X X...X X...X X...X X...X .X.X. ..X..",
  ["W"] = "X...X X...X X...X X.X.X X.X.X X.X.X .X.X.",
  ["X"] = "X...X X...X .X.X. ..X.. .X.X. X...X X...X",
  ["Y"] = "X...X X...X .X.X. ..X.. ..X.. ..X.. ..X..",
  ["Z"] = "XXXXX ....X ...X. ..X.. .X... X.... XXXXX",
  ["["] = ".XXX. .X... .X... .X... .X... .X... .XXX.",
  ["\\"] = "X.... X.... .X... ..X.. ...X. ....X ....X",
  ["]"] = ".XXX. ...X. ...X. ...X. ...X. ...X. .XXX.",
  ["^"] = "..X.. .X.X. X...X",
  ["_"] = "..... ..... ..... ..... ..... ..... ..... XXXXX",
  ["`"] = ".X... ..X..",
  ["a"] = "..... ..... .XXX. ....X .XXXX X...X .XXXX",
  ["b"] = "X.... X.... XXXX. X...X X...X X...X XXXX.",
  ["c"] = "..... ..... .XXX. X.... X.... X...X .XXX.",
  ["d"] = "....X ....X .XXXX X...X X...X X...X .XXXX",
  ["e"] = "..... ..... .XXX. X...X XXXXX X.... .XXX.",
  ["f"] = "..XX. .X..X .X... XXX.. .X... .X... .X...",
  ["g"] = "..... ..... .XXXX X...X X...X .XXXX ....X .XXX.",
  ["h"] = "X.... X.... X.XX. XX..X X...X X...X X...X",
  ["i"] = "..X.. ..... .XX.. ..X.. ..X.. ..X.. .XXX.",
  ["j"] = "...X. ..... ..XX. ...X. ...X. ...X. X..X. .XX..",
  ["k"] = "X.... X.... X..X. X.X.. XX... X.X.. X..X.",
  ["l"] = ".XX.. ..X.. ..X.. ..X.. ..X.. ..X.. .XXX.",
  ["m"] = "..... ..... XX.X. X.X.X X.X.X X.X.X X.X.X",
  ["n"] = "..... ..... X.XX. XX..X X...X X...X X...X",
  ["o"] = "..... ..... .XXX. X...X X...X X...X .XXX.",
  ["p"] = "..... ..... XXXX. X...X X...X XXXX. X.... X....",
  ["q"] = "..... ..... .XXXX X...X X...X .XXXX ....X ....X",
  ["r"] = "..... ..... X.XX. XX..X X.... X.... X....",
  ["s"] = "..... ..... .XXXX X.... .XXX. ....X XXXX.",
  ["t"] = ".X... .X... XXX.. .X... .X... .X..X ..XX.",
  ["u"] = "..... ..... X...X X...X X...X X..XX .XX.X",
  ["v"] = "..... ..... X...X X...X X...X .X.X. ..X..",
  ["w"] = "..... ..... X...X X...X X.X.X X.X.X .X.X.",
  ["x"] = "..... ..... X...X .X.X. ..X.. .X.X. X...X",
  ["y"] = "..... ..... X...X X...X X...X .XXXX ....X .XXX.",
  ["z"] = "..... ..... XXXXX ...X. ..X.. .X... XXXXX",
  ["{"] = "...X. ..X.. ..X.. .X... ..X.. ..X.. ...X.",
  ["|"] = "..X.. ..X.. ..X.. ..X.. ..X.. ..X.. ..X..",
  ["}"] = ".X... ..X.. ..X.. ...X. ..X.. ..X.. .X...",
  ["~"] = "..... ..... .X... X.X.X ...X.",
  ["Ä"] = "X...X ..... .XXX. X...X XXXXX X...X X...X",
  ["Ö"] = "X...X ..... .XXX. X...X X...X X...X .XXX.",
  ["Ü"] = "X...X ..... X...X X...X X...X X...X .XXX.",
  ["ä"] = ".X.X. ..... .XXX. ....X .XXXX X...X .XXXX",
  ["ö"] = ".X.X. ..... .XXX. X...X X...X X...X .XXX.",
  ["ü"] = ".X.X. ..... X...X X...X X...X X..XX .XX.X",
  ["ß"] = ".XXX. X...X X..X. X.X.. X..X. X...X X.XX. X....",
  ["°"] = ".XX.. X..X. .XX..",
}
local UNKNOWN = "?"

-- Put one glyph (rows of "X" and ".") into bm at x0, y0 (0-based
-- offsets), every pixel scale x scale.
local function put(bm, glyph, x0, y0, scale)
  local y = 0
  for row in glyph:gmatch("%S+") do
    for x = 1, #row do
      if row:sub(x, x) == "X" then
        for sy = 1, scale do
          for sx = 1, scale do
            bm[y0 + y * scale + sy][x0 + (x - 1) * scale + sx] = true
          end
        end
      end
    end
    y = y + 1
  end
end

-- The text as a pixel bitmap: bm[y][x] = true (1-based), and its size.
-- scale 2: the hand drawn 10x16 glyph where there is one, otherwise the
-- 5x8 glyph doubled; both are 12 pixels wide with the space.
local function bitmap(s, scale)
  local big = scale == 2 and require("pk.ui.font16") or {}
  local n = unicode.len(s)
  local step = (W + GAP) * scale
  local bm = {}
  for y = 1, H * scale do bm[y] = {} end
  for i = 1, n do
    local ch = unicode.sub(s, i, i)
    if big[ch] then
      put(bm, big[ch], (i - 1) * step, 0, 1)
    else
      put(bm, M.GLYPHS[ch] or M.GLYPHS[UNKNOWN], (i - 1) * step, 0, scale)
    end
  end
  return bm, n * step, H * scale
end

-- bit of the dot in column c (0..1), row r (0..3) of a braille character
local BIT = {[0] = {[0] = 0x01, 0x02, 0x04, 0x40}, [1] = {[0] = 0x08, 0x10, 0x20, 0x80}}

local function braille(bm, bw, bh)
  local rows = {}
  for cy = 0, math.ceil(bh / 4) - 1 do
    local parts = {}
    for cx = 0, math.ceil(bw / 2) - 1 do
      local bits = 0
      for c = 0, 1 do
        for r = 0, 3 do
          local row = bm[cy * 4 + r + 1]
          if row and row[cx * 2 + c + 1] then bits = bits + BIT[c][r] end
        end
      end
      parts[#parts + 1] = bits == 0 and " " or unicode.char(0x2800 + bits)
    end
    rows[#rows + 1] = table.concat(parts)
  end
  return rows
end

local HALF = {[0] = " ", "▀", "▄", "█"}       -- 1 = top, 2 = bottom

local function half(bm, bw, bh)
  local rows = {}
  for cy = 0, math.ceil(bh / 2) - 1 do
    local top, bottom = bm[cy * 2 + 1] or {}, bm[cy * 2 + 2] or {}
    local parts = {}
    for x = 1, bw do
      parts[x] = HALF[(top[x] and 1 or 0) + (bottom[x] and 2 or 0)]
    end
    rows[#rows + 1] = table.concat(parts)
  end
  return rows
end

-- The text s in size (a name of SIZES) as one string per cell row.
function M.render(s, size)
  local sz = M.SIZES[size]
  local bm, bw, bh = bitmap(s, sz.scale)
  return (sz.mode == "braille" and braille or half)(bm, bw, bh)
end

return M
