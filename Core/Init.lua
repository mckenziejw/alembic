-- Alembic: a guild's order board for consumables. Raiders order from a menu of what the guild's
-- alchemists can make and are told which mats to send; an alchemist picks an order up, the addon
-- watches their mail for the mats, and sending the consumables closes the order.
-- This file: the shared namespace, saved data, the event dispatcher, names and money.
local ADDON, ns = ...
ns.ADDON = ADDON
ns.VERSION = "0.1.0"
ns.CALLER = "Alembic" -- the caller id Auctionator's API asks for

ns.DEFAULTS = {
  raids = 1, -- how many raids your own kit should cover
  announce = true, -- a chat line for each mail or trade recorded, and for news of orders
  rows = 16,
  toasts = true, -- news of orders also shows on screen for a few seconds (UI/Notify.lua)
  remind = false, -- mats you owe are brought up again every four hours, not only at login (Core/Todo.lua)
  scale = 1, -- of the window
  toured = false, -- whether the walkthrough has been seen, or skipped
  classOnly = false, -- the menu shows only what your class is expected to bring
}

local SCHEMA = 2 -- of the saved data: see ns.Db
local db -- AlembicDB once loaded

function ns.Db()
  if not db then
    AlembicDB = AlembicDB or {}
    db = AlembicDB
    db.settings = db.settings or {}
    for k, v in pairs(ns.DEFAULTS) do
      if db.settings[k] == nil then db.settings[k] = v end
    end
    db.orders = db.orders or {} -- [id] = order: the guild's board, kept in step by Core/Comm.lua
    db.menus = db.menus or {} -- [alchemist] = { rev, items = { [itemID] = true } }: what each can make
    db.known = db.known or {} -- [character] = { [spellID] = true }: recipes each of yours has been seen to know
    for key in pairs(db.known) do -- it was once one list for the whole account
      if type(key) ~= "string" then db.known[key] = nil end
    end
    db.log = db.log or {} -- an alchemist's own books: every mat, consumable and coin (Core/Ledger.lua)
    db.diary = db.diary or {} -- your own orders' side of it: what you sent your alchemists and had from them (Ledger.Note)
    db.nextId = db.nextId or 1
    db.alias = db.alias or {} -- [alt] = main: an alt's mail and requests count as the main's
    db.mine = db.mine or {} -- [name] = true: your own characters, whose mail is never a raider's
    db.kit = db.kit or {} -- [itemID] = how many you use a raid
    db.picked = db.picked or {} -- [order id] = { [itemID] = { at, after } }: when you picked it up (Orders.PickedAt)
    db.stock = db.stock or {} -- [character] = { at, items = { [itemID] = n } }: what each of yours held when last on
    db.wants = db.wants or {} -- [alchemist of yours] = { at, items = { [itemID] = n } }: what they're short of on them (Catalog.Wants)
    db.banks = db.banks or {} -- [character] = true: characters of yours whose stock counts as yours (/alem bank)
    db.tracked = db.tracked or {} -- [name] = true: someone outside the guild you keep a ledger for
    db.mailed = db.mailed or {} -- [raider of yours] = { [alchemist] = { [reagent] = { n, short, at } } }: mats in the mail (Orders.InMail)
    db.received = db.received or {} -- [order id] = { [itemID] = n }: what you've collected of your own orders (Orders.Collected)
    -- db.crafters: { rev, names = { sorted } }, who the guild names as its crafters (Core/Orders.lua); nil until the roster is read
    db.inbox = db.inbox or {} -- [character] = { at, by = { [sender] = { [itemID] = n } } }: players' mail in its mailbox, as last seen open (Core/Capture.lua)
    db.waiting = db.waiting or {} -- [alchemist] = { rev, by = { [raider] = { [reagent] = n } } }: mats in their mailbox, as they tell it (Core/Orders.lua)
    db.arrived = db.arrived or {} -- [order id] = when you heard it was sent: until you collect it (Core/Todo.lua)
    db.minimap = db.minimap or { hide = false, minimapPos = 215 } -- the minimap button, as LibDBIcon keeps it
    -- Before this, characters were known by first name alone, so two sharing one were one person,
    -- and orders had a different shape. Nothing saved then can be told apart now: the board, the
    -- menus and whose characters are whose start again. Your books and kit are kept.
    if db.schema ~= SCHEMA then
      db.orders, db.menus, db.known, db.picked, db.mine = {}, {}, {}, {}, {}
      db.schema = SCHEMA
    end
  end
  return db
end

function ns.Setting(key)
  local value = ns.Db().settings[key]
  if value == nil then return ns.DEFAULTS[key] end
  return value
end

function ns.SetSetting(key, value)
  ns.Db().settings[key] = value
  ns.Changed()
end

-- The realm's clock, so every member dates orders alike.
function ns.Now()
  return (GetServerTime and GetServerTime()) or time()
end

function ns.Print(msg)
  local frame = DEFAULT_CHAT_FRAME
  local line = "|cff66ccffAlembic|r: " .. tostring(msg)
  if frame then frame:AddMessage(line) else print(line) end
end

-- Names ---------------------------------------------------------------------------------------

-- A character on this server has a first name and a surname, and only the two together are one
-- character: "Vex Ashfall" and "Vex Emberly" are two. Mail and the guild channel give both, with a
-- space; UnitName gives the first name, and the surname apart where other clients give a realm. So
-- a name is kept as "First Surname" everywhere, and never with a realm: names are unique here.

local function squeeze(text)
  return ((text or ""):gsub("%s", ""):lower())
end

local function isRealm(text)
  local s = squeeze(text)
  return s ~= "" and (s == squeeze(GetNormalizedRealmName and GetNormalizedRealmName()) or s == squeeze(GetRealmName and GetRealmName()))
end

-- A surname is letters and nothing else; a realm here has a digit, a space or a mark.
local function isSurname(text)
  return type(text) == "string" and text ~= "" and not text:find("[%z\1-\64\91-\96\123-\127]") and not isRealm(text)
end

local function capital(word)
  if word:byte(1) < 128 then return word:sub(1, 1):upper() .. word:sub(2):lower() end
  return word
end

-- A character's name as everything here keys it: "Thrall Hellscream", however it was typed or
-- arrived ("thrall hellscream", "Thrall Hellscream-Realm 4 PvP", "Thrall-Hellscream").
function ns.Name(name)
  if type(name) ~= "string" then return nil end
  name = name:gsub("^%s+", ""):gsub("%s+$", ""):gsub("%s+", " ")
  if name == "" then return nil end
  local who, where = name:match("^([^%-]+)%-(.+)$")
  who = (who or name):gsub("%s+$", "")
  if where and isSurname(where) and not who:find(" ", 1, true) then who = who .. " " .. where end
  return (who:gsub("%S+", capital))
end

-- Who a unit is, surname and all; and whether a surname was to be had.
function ns.UnitName(unit)
  if not UnitName then return nil end
  local first, second = UnitName(unit)
  if type(first) ~= "string" or first == "" or first == UNKNOWNOBJECT then return nil end
  if first:find(" ", 1, true) then return ns.Name(first), true end
  if isSurname(second) then return ns.Name(first .. " " .. second), true end
  -- A client that folds the surname into the unit's shown name.
  local shown = GetUnitName and GetUnitName(unit)
  if type(shown) == "string" and shown:find("^" .. first:gsub("%p", "%%%0") .. " %a+$") then return ns.Name(shown), true end
  return ns.Name(first), false
end

-- The raider a name stands for: an alt's main, else itself.
function ns.Main(name)
  name = ns.Name(name)
  return name and (ns.Db().alias[name] or name)
end

-- This character. For a few seconds after logging in the game may not give the surname; nothing
-- is said to the guild or saved under your name until it does (ns.OnIdentified), or until it has
-- been asked long enough that there seems to be none. Should it turn up after that, the whole
-- name takes over from there.
local me, identified, waiting = nil, false, {}
function ns.Me()
  if me then return me end
  local name, full = ns.UnitName("player")
  if not (name and full) then return name or "?" end
  me = name
  if identified then -- it went by its first name for a while
    local mine = ns.Db().mine
    mine[name:match("^%S+")] = nil
    mine[name] = true
    C_Timer.After(0, function()
      if ns.Orders then ns.Orders.PublishMenu() end
    end)
  end
  return me
end

function ns.Identified()
  return identified
end

-- Runs fn once this character's whole name is known: now, if it is.
function ns.OnIdentified(fn)
  if identified then return fn() end
  waiting[#waiting + 1] = fn
end

local function identify(tries)
  local name, full = ns.UnitName("player")
  if not (name and full) and tries > 0 then
    return C_Timer.After(1, function() identify(tries - 1) end)
  end
  identified = true
  ns.Me()
  local fns = waiting
  waiting = {}
  for _, fn in ipairs(fns) do fn() end
end

function ns.IsMine(name)
  name = ns.Name(name)
  return name ~= nil and (name == ns.Me() or ns.Db().mine[name] == true)
end

-- Money and time ------------------------------------------------------------------------------

-- "12g 05s", "45s 10c", "1,234g"
function ns.Money(copper)
  if copper == nil then return "?" end
  local sign = copper < 0 and "-" or ""
  copper = math.floor(math.abs(copper) + 0.5)
  local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
  if g >= 100 then
    local text = tostring(g):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
    return sign .. text .. "g"
  end
  if g > 0 then return string.format("%s%dg %02ds", sign, g, s) end
  if s > 0 then return string.format("%s%ds %02dc", sign, s, c) end
  return string.format("%s%dc", sign, c)
end

function ns.Ago(seconds)
  if not seconds then return "never" end
  if seconds < 90 then return "just now" end
  if seconds < 5400 then return string.format("%dm ago", math.floor(seconds / 60 + 0.5)) end
  if seconds < 172800 then return string.format("%dh ago", math.floor(seconds / 3600 + 0.5)) end
  return string.format("%dd ago", math.floor(seconds / 86400 + 0.5))
end

-- Events --------------------------------------------------------------------------------------

local handlers = {}
local frame = CreateFrame("Frame")

local function report(err)
  local handler = geterrorhandler and geterrorhandler()
  if handler then handler(err) else ns.Print("error: " .. tostring(err)) end
end
ns.Report = report

frame:SetScript("OnEvent", function(_, event, ...)
  for _, fn in ipairs(handlers[event] or {}) do
    local ok, err = pcall(fn, ...)
    if not ok then report(err) end
  end
end)

-- An event this client does not have would stop the whole file loading; skip it instead.
function ns.On(event, fn)
  if not handlers[event] then
    handlers[event] = {}
    if not pcall(frame.RegisterEvent, frame, event) then return end
  end
  table.insert(handlers[event], fn)
end

-- Anything that changes orders, the ledger or a setting calls this. An alchemist's orders are
-- brought in step with their books at once; the window redraws once, a moment later.
local pending, syncing = false, false
function ns.Changed()
  if ns.Ledger then
    ns.Ledger.Invalidate()
    if not syncing then
      syncing = true
      local ok, err = pcall(ns.Ledger.Reconcile)
      syncing = false
      if not ok then ns.Report(err) end
    end
  end
  if ns.Orders and ns.Orders.SettleMailed then ns.Orders.SettleMailed() end -- mats collected are no longer in the mail
  if ns.Orders and ns.Orders.PublishWaiting then ns.Orders.PublishWaiting() end -- nor in your mailbox
  if ns.Catalog and ns.Catalog.SnapSoon then ns.Catalog.SnapSoon() end -- what's needed may have moved
  if pending then return end
  pending = true
  C_Timer.After(0, function()
    pending = false
    if ns.Window and ns.Window.Refresh then ns.Window.Refresh() end
  end)
end

-- SavedVariables arrive with ADDON_LOADED; drop anything made before so it points at the saved table.
ns.On("ADDON_LOADED", function(name)
  if name == ADDON then
    db = nil
    ns.Db()
  end
end)

ns.On("PLAYER_LOGIN", function()
  me, identified = nil, false
  ns.OnIdentified(function()
    ns.Db().mine[ns.Me()] = true
    ns.Changed()
  end)
  identify(10)
end)

-- Bags change as you craft, loot and trade: the stock columns follow.
ns.On("BAG_UPDATE_DELAYED", function()
  if ns.Window and ns.Window.IsShown and ns.Window.IsShown() then ns.Changed() end
end)
