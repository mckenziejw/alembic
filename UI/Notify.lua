-- Notices on screen: news of an order is easy to miss in chat, so it also slides in near the top
-- of the screen for a few seconds. Click one to clear it. Several queue up and show one after another.
local _, ns = ...
local Notify = {}
ns.Notify = Notify

local SHOWN_FOR = 8 -- seconds
local MOST = 5 -- waiting; older ones are dropped
local ICON = "Interface\\Icons\\Trade_Alchemy"

local toast
local queue = {}
local current -- { text, tab } on show
local token = 0
Notify.History = {} -- the last few shown, newest last: { text, tab }

local function build()
  toast = CreateFrame("Button", "AlembicToast", UIParent, "BackdropTemplate")
  toast:SetSize(420, 58)
  toast:SetPoint("TOP", UIParent, "TOP", 0, -150)
  toast:SetFrameStrata("DIALOG")
  toast:SetBackdrop({
    bgFile = "Interface/DialogFrame/UI-DialogBox-Background-Dark",
    edgeFile = "Interface/Tooltips/UI-Tooltip-Border",
    tile = true, tileSize = 32, edgeSize = 14,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
  })
  toast.icon = toast:CreateTexture(nil, "ARTWORK")
  toast.icon:SetSize(36, 36)
  toast.icon:SetPoint("LEFT", 11, 0)
  toast.icon:SetTexture(ICON)
  toast.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  toast.title = toast:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  toast.title:SetPoint("TOPLEFT", toast.icon, "TOPRIGHT", 10, 2)
  toast.title:SetText("Alembic")
  toast.more = toast:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  toast.more:SetPoint("TOPRIGHT", -10, -9)
  toast.text = toast:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  toast.text:SetPoint("TOPLEFT", toast.title, "BOTTOMLEFT", 0, -3)
  toast.text:SetPoint("RIGHT", toast, "RIGHT", -10, 0)
  toast.text:SetJustifyH("LEFT")
  toast.text:SetJustifyV("TOP")
  toast.text:SetWordWrap(true)
  toast.text:SetHeight(28)
  toast:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  toast:SetScript("OnClick", function() Notify.Dismiss() end)
  toast:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:AddLine(current and current.text or "", 1, 1, 1, true)
    GameTooltip:AddLine("Click to clear.", 0.6, 0.6, 0.6)
    GameTooltip:Show()
  end)
  toast:SetScript("OnLeave", function() GameTooltip:Hide() end)
  toast:Hide()
  ns.Skin.OnChange(function()
    ns.Skin.Apply("Panel", toast)
    ns.Skin.Apply("Font", toast.title)
    ns.Skin.Apply("Font", toast.text)
    ns.Skin.Apply("Font", toast.more)
    toast.title:SetTextColor(ns.Skin.Accent())
  end)
end

local function show()
  current = table.remove(queue, 1)
  if not current then
    if toast then toast:Hide() end
    return
  end
  if not toast then build() end
  local history = Notify.History
  history[#history + 1] = current
  if #history > 20 then table.remove(history, 1) end
  toast.text:SetText(current.text)
  toast.more:SetText(#queue > 0 and string.format("+%d more", #queue) or "")
  toast:Show()
  if PlaySound then pcall(PlaySound, SOUNDKIT and SOUNDKIT.TELL_MESSAGE or 3081) end
  token = token + 1
  local mine = token
  C_Timer.After(SHOWN_FOR, function()
    if token == mine then show() end
  end)
end

-- Puts a notice on screen. tab: where clicking it goes.
function Notify.Show(text, tab)
  if not ns.Setting("toasts") then return end
  while #queue >= MOST do table.remove(queue, 1) end
  queue[#queue + 1] = { text = text, tab = tab }
  if not current then show() end
end

-- Takes down the one on show; the next waiting, if any, follows.
function Notify.Dismiss()
  token = token + 1
  show()
end

-- What's on show, and where clicking it goes: nil when nothing is.
function Notify.Current()
  if current then return current.text, current.tab end
end

function Notify.Frame()
  return toast
end

-- News, wherever it's wanted: a chat line and a notice on screen, each with its own setting.
-- opts.chat: the chat line is said whatever the setting, for news asked for (a reminder).
-- opts.screen: what the notice says, when that's shorter than the chat line.
function ns.Tell(text, tab, opts)
  if ns.Setting("announce") or (opts and opts.chat) then ns.Print(text) end
  Notify.Show(opts and opts.screen or text, tab)
end
