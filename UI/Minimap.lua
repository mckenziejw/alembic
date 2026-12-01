-- The minimap button: click to open Alembic, right-click for its settings, drag to move it round
-- the minimap. When another addon has brought LibDBIcon (most that have a minimap button do), the
-- button is made through it, so whatever tidies or skins minimap buttons treats this one like the
-- rest; without it, a button of our own. Either way its place and whether it shows are in
-- ns.Db().minimap, in the shape LibDBIcon keeps: { hide, minimapPos (degrees) }.
local _, ns = ...
local Button = {}
ns.Minimap = Button

local ICON = "Interface\\Icons\\Trade_Alchemy"
local own -- our own button, when LibDBIcon isn't there
local lib -- LibDBIcon, when it is

local function click(_, mouse)
  if mouse == "RightButton" then ns.Window.Open("settings") else ns.Window.Toggle() end
end

local function tooltip(tip)
  tip:AddLine("Alembic")
  local n = ns.Todo and ns.Todo.Count() or 0
  if n > 0 then tip:AddLine(string.format("%d thing%s to do", n, n == 1 and "" or "s"), 1, 0.8, 0.3) end
  tip:AddLine("Click to open the order board", 1, 1, 1)
  tip:AddLine("Right-click for settings", 1, 1, 1)
  tip:AddLine("Drag to move", 0.6, 0.6, 0.6)
end

local function place()
  local angle = math.rad(ns.Db().minimap.minimapPos or 215)
  local radius = ((Minimap:GetWidth() or 140) / 2) + 5
  own:ClearAllPoints()
  own:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * radius, math.sin(angle) * radius)
end

local function follow()
  local mx, my = Minimap:GetCenter()
  local px, py = GetCursorPosition()
  local scale = Minimap:GetEffectiveScale() or 1
  if not (mx and px) then return end
  ns.Db().minimap.minimapPos = math.deg(math.atan2(py / scale - my, px / scale - mx)) % 360
  place()
end

local function build()
  own = CreateFrame("Button", "AlembicMinimapButton", Minimap)
  own:SetSize(31, 31)
  own:SetFrameStrata("MEDIUM")
  own:SetFrameLevel(8)
  own:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  own:RegisterForDrag("LeftButton")
  own:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
  local back = own:CreateTexture(nil, "BACKGROUND")
  back:SetSize(20, 20)
  back:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
  back:SetPoint("TOPLEFT", 7, -5)
  local icon = own:CreateTexture(nil, "ARTWORK")
  icon:SetSize(17, 17)
  icon:SetTexture(ICON)
  icon:SetTexCoord(0.05, 0.95, 0.05, 0.95)
  icon:SetPoint("TOPLEFT", 7, -6)
  local ring = own:CreateTexture(nil, "OVERLAY")
  ring:SetSize(53, 53)
  ring:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
  ring:SetPoint("TOPLEFT")
  own:SetScript("OnClick", click)
  own:SetScript("OnDragStart", function(self) self:SetScript("OnUpdate", follow) end)
  own:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
  own:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    tooltip(GameTooltip)
    GameTooltip:Show()
  end)
  own:SetScript("OnLeave", function() GameTooltip:Hide() end)
  place()
  own:SetShown(not ns.Db().minimap.hide)
end

function Button.IsShown()
  return not ns.Db().minimap.hide
end

function Button.SetShown(shown)
  ns.Db().minimap.hide = not shown
  if lib then
    if shown then lib:Show("Alembic") else lib:Hide("Alembic") end
  elseif own then
    own:SetShown(shown)
  end
  ns.Changed()
end

-- The game's own addon menu by the minimap, on clients that have one (named in the .toc).
function Alembic_OnAddonCompartmentClick(_, mouse)
  click(nil, mouse)
end

ns.On("PLAYER_LOGIN", function()
  if not Minimap then return end
  local broker = LibStub and LibStub("LibDataBroker-1.1", true)
  local icons = LibStub and LibStub("LibDBIcon-1.0", true)
  if broker and icons then
    local ok, object = pcall(broker.NewDataObject, broker, "Alembic", {
      type = "launcher", text = "Alembic", icon = ICON, OnClick = click, OnTooltipShow = tooltip,
    })
    if ok and object and pcall(icons.Register, icons, "Alembic", object, ns.Db().minimap) then
      lib = icons
      return
    end
  end
  build()
end)
