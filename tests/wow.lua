-- A small stand-in for the WoW client: frames, events, timers and the APIs the addon calls.
-- Tests set `client.*` fields to shape what the game reports, then fire events.
client = {
  now = 1795000000, -- after launch: 2026-11-18
  realm = "Classic Beta 1",
  faction = "Alliance",
  region = 1,
  professions = {}, -- { { name, rank, max, skillLine } }
  window = nil, -- { base = {professionName, professionID}, child = {...}, recipes = { [id] = learned } }
  trainer = nil, -- { services = { { name, kind, req, fee, spell, skillName } }, kindThird = bool }
  merchant = nil, -- { { item, price, stack, available, currency = {name, amount} } }
  bags = {},
  shift = false,
  known = {}, -- IsPlayerSpell
  ah = {}, -- [itemID] = { price, age }
  replicate = {}, -- full scan listings: { item, count, buyout (whole listing) }
  commodity = {}, -- [itemID] = { { unitPrice, quantity }, ... } from a commodity search
  itemResults = {}, -- [itemID] = { buyout, ... } from an item search
  searches = {}, -- itemIDs searched, in order
  posts = {}, -- auctions posted through C_AuctionHouse
  uncached = {},
  throttled = 0,
  ahVendor = {},
  chat = {},
  errors = {},
  loadRequests = {}, -- items asked for with C_Item.RequestLoadItemDataByID
  sellPrice = {}, -- [itemID] = what the client says a vendor pays; an item not here isn't loaded yet
  -- The inbox: { subject, money, invoice = { type, item, buyer, bid, buyout, deposit, cut, count },
  --   items = { { id, count } } }. Collecting empties the mail at once, as a fast server might.
  mail = {},
}

-- hooksecurefunc([table,] name, fn): fn runs after the original, with the same arguments.
-- Worlds: several game clients in one Lua state, for testing what addons say to each other. Each
-- has its own character, event frames, saved variables and slash commands; they share the clock,
-- and what one says on the guild's addon channel the others hear. world(name) makes one and enters
-- it; enter(w) goes back to one. Without any of this there is the one world, "Tester"'s.
local worlds, current = {}, nil

function hooksecurefunc(a, b, c)
  local t, name, fn = _G, a, b
  if type(a) == "table" then t, name, fn = a, b, c end
  local original = t[name]
  local home = current -- an addon's hooks only see what happens in its own client
  t[name] = function(...)
    local results = { original(...) }
    if current == home then fn(...) end
    return unpack(results)
  end
end

ERR_AUCTION_SOLD_S = "A buyer has been found for your auction of %s."
AUCTION_EXPIRED_MAIL_SUBJECT = "Auction expired: %s"
AUCTION_REMOVED_MAIL_SUBJECT = "Auction cancelled: %s"
ATTACHMENTS_MAX_RECEIVE = 16
UNKNOWNOBJECT = "Unknown"

function GetInboxNumItems() return #client.mail end
function GetInboxHeaderInfo(i)
  local m = client.mail[i]
  if not m then return nil end
  local attached = 0
  for _, it in ipairs(m.items or {}) do if it[2] > 0 then attached = attached + 1 end end
  -- m.sender: a player wrote it, so it can be answered; without one it's the auction house's.
  -- m.unknown: the server couldn't name the sender, as a string ("Unknown") or as nothing at all.
  local sender = m.sender or "Auction House"
  if m.unknown then sender = m.unknown ~= true and m.unknown or nil end
  return nil, nil, sender, m.subject, m.money or 0, m.cod or 0, 29.9, attached, false, m.returned or false,
    nil, m.sender ~= nil and not m.returned and not m.unknown, false
end
function GetInboxInvoiceInfo(i)
  local v = client.mail[i] and client.mail[i].invoice
  if not v then return nil end
  return v[1], v[2], v[3], v[4] or 0, v[5] or 0, v[6] or 0, v[7] or 0, 0, 0, 0, v[8]
end
function GetInboxItem(i, a)
  local it = client.mail[i] and client.mail[i].items and client.mail[i].items[a]
  if not (it and it[2] > 0) then return nil end
  return "item", it[1], 0, it[2], 1, true
end
local function inboxChanged() C_Timer.After(0, function() dispatch("MAIL_INBOX_UPDATE") end) end
function TakeInboxMoney(i)
  local m = client.mail[i]
  if m then m.money = 0 end
  inboxChanged()
end
function TakeInboxItem(i, a)
  local it = client.mail[i] and client.mail[i].items and client.mail[i].items[a]
  if it then it[2] = 0 end
  inboxChanged()
end
function AutoLootMailItem(i)
  TakeInboxMoney(i)
  for a in ipairs((client.mail[i] or {}).items or {}) do TakeInboxItem(i, a) end
end

-- Timers run when flushed, each in the world that set it, with the uptime clock moved on to when
-- it was due.
local timers = {}
client.uptime = 0
function GetTime() return client.uptime end
-- Tickers don't run on their own: a test calls tick() to run every one of this world's once.
local tickers = {}
C_Timer = {
  After = function(delay, fn)
    timers[#timers + 1] = { fn = fn, world = current, due = client.uptime + (tonumber(delay) or 0) }
  end,
  NewTicker = function(every, fn)
    tickers[#tickers + 1] = { fn = fn, world = current }
  end,
}
function tick()
  for _, t in ipairs(tickers) do
    if t.world == current then t.fn() end
  end
  flush()
end
function UnitClass() return "Class", client.class or "PRIEST" end
function InCombatLockdown() return client.combat == true end
function IsInRaid() return client.raid == true end
function IsInInstance() return client.instance ~= nil, client.instance or "none" end
client.sounds = {}
function PlaySound(id) client.sounds[#client.sounds + 1] = id end
function flush()
  local guard, back = 0, current
  while #timers > 0 do
    local batch = timers
    timers = {}
    for _, t in ipairs(batch) do
      if t.world ~= current then enter(t.world) end
      client.uptime = math.max(client.uptime, t.due)
      t.fn()
    end
    guard = guard + 1
    assert(guard < 200, "timers keep scheduling timers")
  end
  if back ~= current then enter(back) end
end

-- The client's string.format refuses what plain Lua 5.1 lets through: %d of an infinity or a NaN
-- raises "integer overflow attempting to store inf". Raise here too, so tests catch it.
do
  local format = string.format
  local function strict(fmt, ...)
    local n = 0
    for spec in tostring(fmt):gmatch("%%[%-+ #0]*%d*%.?%d*([%a%%])") do
      if spec ~= "%" then
        n = n + 1
        local v = select(n, ...)
        if (spec == "d" or spec == "i" or spec == "u" or spec == "x" or spec == "X" or spec == "c" or spec == "o")
          and type(v) == "number" and (v ~= v or v == math.huge or v == -math.huge) then
          error("integer overflow attempting to store " .. tostring(v), 2)
        end
      end
    end
    return format(fmt, ...)
  end
  string.format = strict
  getmetatable("").__index.format = strict
end

function time() return client.now end
function date(fmt, t) return os.date(fmt, t or client.now) end
function geterrorhandler()
  return function(err) client.errors[#client.errors + 1] = tostring(err) end
end

-- Frames --------------------------------------------------------------------------------------

local eventFrames = {}
local Mock = {}
-- Unknown methods (capitalised, like the client's) do nothing; unknown fields stay nil.
local function noop() end
Mock.__index = function(self, key)
  local method = Mock[key]
  if method ~= nil then return method end
  if type(key) == "string" and key:match("^%u") then return noop end
end

local function new(kind, name)
  local f = setmetatable({ kind = kind, scripts = {}, shown = true, checked = false, enabled = true, width = 100 }, Mock)
  if name then _G[name] = f end
  return f
end

function Mock:SetScript(script, fn) self.scripts[script] = fn end
function Mock:GetScript(script) return self.scripts[script] end
function Mock:HookScript(script, fn) self.scripts[script] = fn end
function Mock:Run(script, ...)
  local fn = self.scripts[script]
  if fn then return fn(self, ...) end
end
function Mock:Show()
  local was = self.shown
  self.shown = true
  if not was then self:Run("OnShow") end
end
function Mock:Hide() self.shown = false end
function Mock:IsShown() return self.shown end
function Mock:SetShown(v) if v then self:Show() else self:Hide() end end
function Mock:RegisterEvent(event)
  eventFrames[event] = eventFrames[event] or {}
  table.insert(eventFrames[event], self)
end
function Mock:CreateFontString() return new("FontString") end
function Mock:CreateTexture() return new("Texture") end
function Mock:SetText(t) self.text = t end
function Mock:SetTextColor(r, g, b) self.color = { r, g, b } end
function Mock:GetText() return self.text end
function Mock:SetTexture(t) self.texture = t end
function Mock:GetTexture() return self.texture end
function Mock:GetStringWidth() return #(self.text or "") * (client.charWidth or 6) end
function Mock:GetFontString() return self.fontString end
function Mock:SetEnabled(v) self.enabled = v and true or false end
function Mock:IsEnabled() return self.enabled end
function Mock:SetChecked(v) self.checked = v and true or false end
function Mock:GetChecked() return self.checked end
function Mock:SetWidth(w) self.width = w end
function Mock:GetWidth() return self.width end
function Mock:SetHeight(h) self.height = h end
function Mock:GetHeight() return self.height end
function Mock:SetSize(w, h) self.width, self.height = w, h end
function Mock:SetScale(s) self.scale = s end
function Mock:GetScale() return self.scale or 1 end
function Mock:SetPoint(...) self.point = { ... } end -- the last anchor set
function Mock:ClearAllPoints() self.point = nil end
-- FontStrings start at the size of the small templates they're made from.
function Mock:SetFont(path, size, flags) self.font = { path, size, flags } end
function Mock:GetFont()
  local f = self.font or { "Fonts\\FRIZQT__.TTF", 10, "" }
  return f[1], f[2], f[3]
end
function Mock:Click(...) return self:Run("OnClick", ...) end

function CreateFrame(kind, name, parent, template)
  local f = new(kind, name)
  f.parent, f.template = parent, template
  if kind == "Button" and template == "UIPanelButtonTemplate" then
    f.fontString = new("FontString")
    f.SetText = function(self, t)
      self.text = t
      self.fontString.text = t
    end
  end
  return f
end

-- Deliver an event now; fire also runs whatever timers that queued.
function dispatch(event, ...)
  for _, f in ipairs(eventFrames[event] or {}) do f:Run("OnEvent", event, ...) end
end

function fire(event, ...)
  dispatch(event, ...)
  flush()
end

UIParent = new("Frame", "UIParent")
Minimap = new("Frame", "Minimap")
function GetCursorPosition() return client.cursor and client.cursor[1] or 0, client.cursor and client.cursor[2] or 0 end
UISpecialFrames = {}
SlashCmdList = {}

current = { name = "Tester", frames = eventFrames, slash = SlashCmdList, online = true, heard = {} }
worlds[1] = current
function enter(w)
  current.db = AlembicDB
  current = w
  eventFrames, SlashCmdList, AlembicDB = w.frames, w.slash, w.db
end
function world(name)
  local w = { name = name, frames = {}, slash = {}, online = true, heard = {} }
  worlds[#worlds + 1] = w
  enter(w)
  return w
end

-- The guild's addon channel: everyone online in the guild hears it a moment later, the sender too.
-- client.inGuild = false: this character has no guild. w.online = false: that client is logged off.
-- w.heard lists what reached a world: { from, text }.
client.inGuild = true
function IsInGuild() return client.inGuild end
C_ChatInfo = {
  RegisterAddonMessagePrefix = function() return true end,
  SendAddonMessage = function(prefix, text, channel)
    assert(#text <= 255, "an addon message of " .. #text .. " bytes")
    if channel ~= "GUILD" or not client.inGuild or not current.online then return end
    -- A first name and surname arrive as they are; a lone name with its realm, as on other clients.
    local from = current.name:find(" ", 1, true) and current.name or (current.name .. "-" .. GetNormalizedRealmName())
    for _, w in ipairs(worlds) do
      if w.online then
        timers[#timers + 1] = { world = w, due = client.uptime, fn = function()
          w.heard[#w.heard + 1] = { from = from, text = text }
          dispatch("CHAT_MSG_ADDON", prefix, text, channel, from)
        end }
      end
    end
  end,
}

local tipLines = {}
GameTooltip = new("GameTooltip", "GameTooltip")
function GameTooltip:SetOwner() tipLines = {} end
function GameTooltip:AddLine(t) tipLines[#tipLines + 1] = tostring(t) end
function GameTooltip:AddDoubleLine(a, b) tipLines[#tipLines + 1] = tostring(a) .. " = " .. tostring(b) end
function tooltipText() return table.concat(tipLines, "\n") end

DEFAULT_CHAT_FRAME = { AddMessage = function(_, msg) client.chat[#client.chat + 1] = msg end }
function chatText() return table.concat(client.chat, "\n") end

function GetSpellDescription(id) return client.spellText and client.spellText[id] end
function IsShiftKeyDown() return client.shift end

-- Character -----------------------------------------------------------------------------------

-- "Vex Ashfall" is first name and surname: the first comes back alone, the surname where other
-- clients give a realm. client.noSurname: the game hasn't got it yet.
function UnitName(unit)
  local name = current.name
  if unit == "NPC" then name = client.trade and client.trade.who end
  if not name then return nil end
  local first, surname = name:match("^(%S+) (%S+)$")
  if not first then return name end
  if unit ~= "NPC" and client.noSurname then return first end
  return first, surname
end
function GetRealmName() return client.realm end
function GetNormalizedRealmName() return (client.realm:gsub("%s", "")) end
function UnitFactionGroup() return client.faction end
function GetCurrentRegion() return client.region end
function GetCVar(name) if name == "portal" then return "US" end end
function GetMoney() return client.money or 1000000 end
function IsPlayerSpell(id) return client.known[id] == true end

function GetProfessions()
  local out = {}
  for i = 1, 6 do out[i] = client.professions[i] and i or nil end
  return out[1], out[2], out[3], out[4], out[5], out[6]
end
function GetProfessionInfo(i)
  local p = client.professions[i]
  return p.name, 0, p.rank, p.max, 0, 0, p.skillLine, 0
end

C_Item = {
  GetItemNameByID = function() return nil end,
  GetItemID = function(location) return location and location.itemID end,
  RequestLoadItemDataByID = function(id) client.loadRequests[#client.loadRequests + 1] = id end,
  GetItemCount = function(id) return client.bags[id] or 0 end,
  GetItemIconByID = function(id) return client.icons and client.icons[id] end,
  GetItemSpell = function(id)
    local spell = client.itemSpells and client.itemSpells[id]
    if spell then return "spell " .. spell, spell end
  end,
  GetItemInfo = function(id)
    local price = client.sellPrice[id]
    if price then return "item " .. id, nil, 1, 1, 1, "", "", 20, "", 1, price end
  end,
}

-- Profession window ---------------------------------------------------------------------------

C_TradeSkillUI = {
  IsTradeSkillLinked = function() return false end,
  IsTradeSkillGuild = function() return false end,
  IsNPCCrafting = function() return false end,
  GetAllRecipeIDs = function()
    local ids = {}
    for id in pairs(client.window and client.window.recipes or {}) do ids[#ids + 1] = id end
    table.sort(ids)
    return ids
  end,
  GetRecipeInfo = function(id)
    local learned = client.window.recipes[id]
    if learned == nil then return nil end
    return { recipeID = id, learned = learned }
  end,
  -- client.crafted lists what was started: { recipe, casts }.
  IsTradeSkillReady = function() return client.window ~= nil end,
  CraftRecipe = function(id, casts)
    client.crafted = client.crafted or {}
    client.crafted[#client.crafted + 1] = { recipe = id, casts = casts }
  end,
  GetBaseProfessionInfo = function() return client.window and client.window.base end,
  GetChildProfessionInfo = function() return client.window and client.window.child end,
}

-- Trainer -------------------------------------------------------------------------------------

function IsTradeskillTrainer() return client.trainer ~= nil end
function GetNumTrainerServices() return client.trainer and #client.trainer.services or 0 end
function GetTrainerServiceInfo(i)
  local s = client.trainer.services[i]
  if client.trainer.kindThird then return s.name, "Rank 1", s.kind end
  return s.name, s.kind, 0, false
end
function GetTrainerServiceSkillReq(i)
  local s = client.trainer.services[i]
  return s.skillName, s.req, true
end
function GetTrainerServiceCost(i) return client.trainer.services[i].fee, 0 end
C_TooltipInfo = {
  GetTrainerService = function(i)
    local s = client.trainer.services[i]
    return s.spell and { id = s.spell } or {}
  end,
}

-- Merchant ------------------------------------------------------------------------------------

function GetMerchantNumItems() return client.merchant and #client.merchant or 0 end
function GetMerchantItemID(i) return client.merchant[i].item end
function GetMerchantItemInfo(i)
  local m = client.merchant[i]
  return "item", 0, m.price, m.stack or 1, m.available or -1, true, true, m.currency ~= nil
end
function GetMerchantItemCostInfo(i) return client.merchant[i].currency and 1 or 0 end
function GetMerchantItemCostItem(i)
  local c = client.merchant[i].currency
  return 0, c.amount, nil, c.name
end

-- Auction house -------------------------------------------------------------------------------

C_AuctionHouse = {
  GetNumReplicateItems = function() return #client.replicate end,
  GetReplicateItemInfo = function(i) -- zero-based, like the client
    local l = client.replicate[i + 1]
    if l.fail then error("listing " .. i .. " could not be read") end
    -- loading = n: the client hasn't the item yet, for n more reads (true: never). Only the itemID is known.
    if l.loading == true or (l.loading and l.loading > 0) then
      if l.loading ~= true then l.loading = l.loading - 1 end
      return nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, l.item, false
    end
    return "name", 0, l.count, 1, true, 1, "", 0, 0, l.buyout, 0, false, nil, "Seller", "Seller", 0, l.item, true
  end,
  GetNumCommoditySearchResults = function(id) return #(client.commodity[id] or {}) end,
  GetCommoditySearchResultInfo = function(id, i)
    local r = client.commodity[id][i]
    return { itemID = id, unitPrice = r[1], quantity = r[2] }
  end,
  HasSearchResults = function() return true end,
  HasFullCommoditySearchResults = function() return true end,
  GetCommoditySearchResultsQuantity = function(id)
    local n = 0
    for _, r in ipairs(client.commodity[id] or {}) do n = n + r[2] end
    return n
  end,
  -- Items that aren't commodities: client.itemResults[itemID] = { row, ... }. A row is a buyout (one
  -- auction), or { buyout, n }: n identical auctions grouped, at that buyout apiece, as the client does.
  GetNumItemSearchResults = function(key) return #(client.itemResults[key.itemID] or {}) end,
  GetItemSearchResultInfo = function(key, i)
    local row = client.itemResults[key.itemID][i]
    if type(row) == "table" then return { itemKey = key, buyoutAmount = row[1], quantity = row[2] } end
    return { itemKey = key, buyoutAmount = row, quantity = 1 }
  end,
  MakeItemKey = function(id) return { itemID = id } end,
  -- client.uncached[id] = n: the client knows the item after n asks.
  GetItemKeyInfo = function(key)
    local n = client.uncached[key.itemID]
    if n and n > 0 then
      client.uncached[key.itemID] = n - 1
      return nil
    end
    return { itemID = key.itemID }
  end,
  -- client.throttled = n: the server is busy for the next n checks.
  IsThrottledMessageSystemReady = function()
    if client.throttled > 0 then
      client.throttled = client.throttled - 1
      return false
    end
    return true
  end,
  -- Posting: client.posts records each call.
  PostCommodity = function(location, duration, quantity, unitPrice)
    client.posts[#client.posts + 1] = { item = location.itemID, n = quantity, price = unitPrice }
  end,
  PostItem = function(location, duration, quantity, bid, buyout)
    client.posts[#client.posts + 1] = { item = location.itemID, n = quantity, price = buyout }
  end,
  CalculateCommodityDeposit = function(itemID, duration, quantity) return 15 * quantity end,
  CalculateItemDeposit = function(location, duration, quantity) return 100 * quantity end,
  -- Answers arrive a moment later; an item nobody answers for gets no event at all.
  SendSearchQuery = function(key)
    local id = key.itemID
    client.searches[#client.searches + 1] = id
    if client.commodity[id] then
      C_Timer.After(0, function() dispatch("COMMODITY_SEARCH_RESULTS_UPDATED", id) end)
    elseif client.itemResults[id] then
      C_Timer.After(0, function() dispatch("ITEM_SEARCH_RESULTS_UPDATED", key) end)
    end
  end,
}
Enum = { AuctionHouseSortOrder = { Price = 0 } }

-- Sending mail, trading, whispers, the guild -------------------------------------------------------

-- The letter being written: client.letter = { items = { { id, count } }, money = copper, cod = copper }.
-- SendMail records it in client.sent and answers a moment later; client.sendFails makes it fail.
ATTACHMENTS_MAX_SEND = 12
client.letter = { items = {} }
client.sent = {}
function GetSendMailItem(slot)
  local it = client.letter.items[slot]
  if not it then return nil end
  return "item", it[1], 0, it[2], 1
end
function GetSendMailMoney() return client.letter.money or 0 end
function SetSendMailMoney(copper) client.letter.money = copper end
function SetSendMailCOD(copper) client.letter.cod = copper end
function GetSendMailCOD() return client.letter.cod or 0 end
function SendMail(recipient, subject, body)
  client.sent[#client.sent + 1] = { to = recipient, letter = client.letter }
  local failed = client.sendFails
  -- The attachments are gone from the letter before the answer comes.
  if not failed then client.letter = { items = {} } end
  C_Timer.After(0, function() dispatch(failed and "MAIL_FAILED" or "MAIL_SEND_SUCCESS") end)
end

-- client.trade = { who, mine = { { id, count } }, theirs = { ... }, myMoney, theirMoney }
ERR_TRADE_COMPLETE = "Trade complete."
LE_GAME_ERR_TRADE_COMPLETE = 227
local function tradeLink(side, slot)
  local it = client.trade and client.trade[side] and client.trade[side][slot]
  return it and string.format("|cffffffff|Hitem:%d::::::::60:::::|h[item %d]|h|r", it[1], it[1]) or nil
end
local function tradeInfo(side, slot)
  local it = client.trade and client.trade[side] and client.trade[side][slot]
  if not it then return nil end
  return "item", 0, it[2], 1
end
function GetTradePlayerItemLink(slot) return tradeLink("mine", slot) end
function GetTradeTargetItemLink(slot) return tradeLink("theirs", slot) end
function GetTradePlayerItemInfo(slot) return tradeInfo("mine", slot) end
function GetTradeTargetItemInfo(slot) return tradeInfo("theirs", slot) end
function GetPlayerTradeMoney() return client.trade and client.trade.myMoney or 0 end
function GetTargetTradeMoney() return tostring(client.trade and client.trade.theirMoney or 0) end

client.whispers = {} -- { to, text }
function SendChatMessage(text, kind, _, target)
  if kind == "WHISPER" then client.whispers[#client.whispers + 1] = { to = target, text = text } end
end

client.guild = {} -- member names, as the roster gives them: "Name-Realm"
function GetNumGuildMembers() return #client.guild end
client.notes = {} -- guild notes (the public ones), by the name the roster gives
client.officerNotes = {} -- and officer notes, which only some ranks are shown
function GetGuildRosterInfo(i)
  local name = client.guild[i]
  if not name then return nil end
  return name, nil, nil, nil, nil, nil, client.notes[name] or "", client.officerNotes[name] or ""
end

-- Auctionator ---------------------------------------------------------------------------------

auctionator = { lists = {}, callbacks = {}, config = { replicate_scan_3 = true } }
Auctionator = {
  Config = {
    Options = { REPLICATE_SCAN = "replicate_scan_3" },
    Get = function(option) return auctionator.config[option] end,
  },
  API = {
    v1 = {
      GetAuctionPriceByItemID = function(_, id) return client.ah[id] and client.ah[id][1] end,
      GetAuctionAgeByItemID = function(_, id) return client.ah[id] and client.ah[id][2] end,
      GetVendorPriceByItemID = function(_, id) return client.ahVendor[id] end,
      RegisterForDBUpdate = function(_, fn) table.insert(auctionator.callbacks, fn) end,
      ConvertToSearchString = function(_, term)
        local s = string.format('"%s";;;;;;;;;;;;;%d', term.searchString, term.quantity or 0)
        if term.maxPrice then s = s .. ";max=" .. term.maxPrice end
        return s
      end,
      CreateShoppingList = function(_, name, searches) auctionator.lists[name] = searches end,
    },
  },
}
function auctionatorScanned()
  for _, fn in ipairs(auctionator.callbacks) do fn() end
  flush()
end

-- Loading the addon ---------------------------------------------------------------------------

function loadAddon(root)
  local ns = {}
  local name = ADDON_NAME or root:match("([^/]+)$") -- the folder may not be named for the addon
  local toc = assert(io.open(root .. "/" .. name .. ".toc")):read("*a")
  for line in toc:gmatch("[^\r\n]+") do
    if not line:match("^##") and line:match("%S") then
      local path = root .. "/" .. line:gsub("\\", "/")
      local chunk = assert(loadfile(path))
      chunk(name, ns)
    end
  end
  -- Data/Ledger.lua holds whatever was fetched last; tests bring their own tables.
  ns.LedgerTables = {}
  ns.HistoryTables = {}
  -- Blizzard retunes what recipes take, and Data/Recipes.lua follows. The tests' sums are worked out
  -- for the flask as it was first written down, so they keep that recipe whatever the data says now.
  if ns.RecipeRows and ns.RecipeRows[17635] then
    ns.RecipeRows[17635] = { "Flask of the Titans", 13510, 1, 8846, 30, 13423, 10, 13468, 1, 8925, 1 }
  end
  fire("ADDON_LOADED", name)
  fire("PLAYER_LOGIN")
  return ns
end
