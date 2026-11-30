-- Matching EllesmereUI. EUI's skinning API (SKINNING_API.md in its folder) paints frames we hand it in
-- the user's current theme and keeps them in step with live accent and style changes. Without EUI, or
-- with its skinning turned off for Alembic, nothing here runs and the stock Blizzard look stays.
local _, ns = ...
local Skin = {}
ns.Skin = Skin

local S -- the skinning facade EUI hands us, once it does
local listeners = {}

function Skin.Active()
  return S ~= nil
end

-- Skin.Apply("Button", button) calls S.Button(button) when skinning is on, and nothing otherwise.
function Skin.Apply(primitive, ...)
  local fn = S and S[primitive]
  if fn then return fn(...) end
end

-- The accent colour: EUI's live accent, else Blizzard gold.
function Skin.Accent()
  if S and S.GetAccentColor then return S.GetAccentColor() end
  return 1, 0.82, 0
end

function Skin.AccentHex()
  local r, g, b = Skin.Accent()
  return string.format("|cff%02x%02x%02x", math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5))
end

-- Sets a FontString's size and keeps its face: EUI's font once S.Font has applied it, else Blizzard's.
-- S.Font keeps the size it finds, so the two can run in either order.
function Skin.SetTextSize(fs, size)
  local path, _, flags = fs:GetFont()
  if path then fs:SetFont(path, size, flags or "") end
end

-- Frames register how to skin themselves; this runs them when EUI hands us the facade (frames may be
-- built before or after that) and again whenever the user's accent or theme changes live.
function Skin.OnChange(fn)
  listeners[#listeners + 1] = fn
  if S then fn() end
end

local function notify()
  for _, fn in ipairs(listeners) do
    local ok, err = pcall(fn)
    if not ok then
      local handler = geterrorhandler and geterrorhandler()
      if handler then handler(err) end
    end
  end
end

if EllesmereUI and EllesmereUI.RegisterSkin then
  EllesmereUI.RegisterSkin("Alembic", function(facade)
    S = facade
    if S.OnLooksChanged then S.OnLooksChanged(notify) end
    notify()
  end)
end
