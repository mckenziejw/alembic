-- The board: the guild's orders, and the menu of what its alchemists can make.
--
-- An order is { id, who, at, rev, by, status, note, items, makers, sent, short }:
--   who      the character that ordered           at       when, by the realm's clock
--   items    { [itemID] = n } ordered
--   makers   { [itemID] = alchemist } who picked each item up; an item not in it is still on offer
--   sent     { [itemID] = n } handed over so far            } each alchemist keeps their own items'
--   short    { [alchemist] = { [itemID] = n } } mats still  } and their own entry, from their books
--            to send to each                                } (Core/Ledger.lua)
--   status   "open"       something in it is still waiting for an alchemist
--            "claimed"    every item has been picked up
--            "done"       everything ordered has been handed over
--            "cancelled"  called off by whoever ordered it
--   rev, by  rises with every change, and who made it
-- An order lives 30 days from when it was placed, then drops off every board.
--
-- One order can be shared out: each alchemist picks up the items they'll make, and the raider is
-- told what to mail to each.
--
-- A menu is what one alchemist can make: { rev, items = { [itemID] = true } }.
local _, ns = ...
local Orders = {}
ns.Orders = Orders

local DAY = 86400
Orders.LIFE = 30 * DAY
local MENU_LIFE = 60 * DAY -- an alchemist not seen for this long is off the menu
local MENU = "m." -- a menu's key is this and the alchemist's name; an order's key is its id

local function live(order)
  return ns.Now() - (order.at or 0) < Orders.LIFE
end

-- Text -------------------------------------------------------------------------------------------

local function mapText(map)
  local ids = {}
  for id in pairs(map or {}) do ids[#ids + 1] = id end
  table.sort(ids)
  local out = {}
  for _, id in ipairs(ids) do
    local n = math.ceil(map[id] - 1e-6)
    if n > 0 then out[#out + 1] = id .. ":" .. n end
  end
  return table.concat(out, ",")
end

local function textMap(text)
  local map = {}
  for id, n in (text or ""):gmatch("(%d+):(%d+)") do map[tonumber(id)] = tonumber(n) end
  return map
end

local function clean(text)
  return ((text or ""):gsub("[;|\n\r]", " "):sub(1, 60))
end

local function makersText(makers)
  local ids = {}
  for id in pairs(makers or {}) do ids[#ids + 1] = id end
  table.sort(ids)
  local out = {}
  for _, id in ipairs(ids) do out[#out + 1] = id .. ":" .. makers[id] end
  return table.concat(out, ",")
end

local function shortText(short)
  local names = {}
  for name, mats in pairs(short or {}) do
    if next(mats) then names[#names + 1] = name end
  end
  table.sort(names)
  local out = {}
  for _, name in ipairs(names) do
    local text = mapText(short[name])
    if text ~= "" then out[#out + 1] = name .. "=" .. text end
  end
  return table.concat(out, "/")
end

local function orderText(o)
  return table.concat({ "o", o.who, o.at, o.status, o.by or "", clean(o.note), mapText(o.items), makersText(o.makers),
    mapText(o.sent), shortText(o.short) }, ";")
end

local STATUS = { open = true, claimed = true, done = true, cancelled = true }
local function textOrder(id, rev, text)
  local who, at, status, by, note, items, makers, sent, short =
    text:match("^o;([^;]+);(%d+);(%a+);([^;]*);([^;]*);([^;]*);([^;]*);([^;]*);([^;]*)$")
  if not (who and STATUS[status]) then return nil end
  local o = {
    id = id, rev = rev, who = who, at = tonumber(at), status = status, by = by ~= "" and by or nil,
    note = note ~= "" and note or nil, items = textMap(items), makers = {}, sent = textMap(sent), short = {},
  }
  if not next(o.items) then return nil end
  for item, name in makers:gmatch("(%d+):([^,]+)") do
    if o.items[tonumber(item)] then o.makers[tonumber(item)] = name end
  end
  for name, mats in short:gmatch("([^/=]+)=([^/]*)") do
    mats = textMap(mats)
    if next(mats) then o.short[name] = mats end
  end
  return o
end

local function menuText(menu)
  local ids = {}
  for id in pairs(menu.items) do ids[#ids + 1] = id end
  table.sort(ids)
  return "m;" .. table.concat(ids, ",")
end

-- The menu ---------------------------------------------------------------------------------------

local function sameSet(a, b)
  for k in pairs(a) do
    if not b[k] then return false end
  end
  for k in pairs(b) do
    if not a[k] then return false end
  end
  return true
end

-- Designated crafters ----------------------------------------------------------------------------
-- A guild names who takes orders by writing "alchemist" in their guild note (the public one, which
-- every member can read). Only the alchemists so marked are on the menu and can pick orders up.
-- With nobody marked, every alchemist is. Each copy reads the roster for itself and keeps what it
-- found in db.crafters = { rev, names = { sorted } }, for the moments after login before the
-- roster comes.
local CRAFTERS = "crafters" -- v0.2.3 passed the list round under this key; it's no longer heard
local MARK = "alchemist" -- in a guild note, however capitalised
local designated -- nil when the guild names nobody; else { names = { sorted }, set = { [name] = true } }

-- Whether someone (you, with no name) may take orders: named by the guild, or the guild names nobody.
function Orders.Designated(name)
  if not designated then return true end
  name = name or ns.Me()
  return designated.set[name] == true or designated.set[name:match("^%S+")] == true
end

-- The names the guild gives, sorted; nil when it gives none.
function Orders.CrafterList()
  return designated and designated.names
end

local told -- that you know Alchemy but aren't named: once a session
-- Takes up what db.crafters now says.
local function loadCrafters()
  local held = ns.Db().crafters
  local before = designated and table.concat(designated.names, ",") or ""
  designated = nil
  if held and #held.names > 0 then
    designated = { names = held.names, set = {} }
    for _, name in ipairs(held.names) do designated.set[name] = true end
  end
  if (designated and table.concat(designated.names, ",") or "") == before then return end
  if designated and not told and ns.Identified() and ns.Db().menus[ns.Me()] and not Orders.Designated() then
    told = true
    ns.Print("your guild names its crafters (" .. table.concat(designated.names, ", ")
      .. ") and you aren't one, so you're not on the menu. /alem crafters says more.")
  end
  ns.Changed()
end

-- Reads the guild notes off the roster.
function Orders.ReadCrafters()
  if not (GetNumGuildMembers and GetGuildRosterInfo) then return end
  local n = GetNumGuildMembers() or 0
  if n == 0 then return end -- no roster is no news: the game hands it over a while after logging in
  local names, seen = {}, {}
  for i = 1, n do
    local name, _, _, _, _, _, note = GetGuildRosterInfo(i)
    name = ns.Name(name)
    if name and not seen[name] and type(note) == "string" and note:lower():find(MARK, 1, true) then
      seen[name] = true
      names[#names + 1] = name
    end
  end
  table.sort(names)
  local db = ns.Db()
  local held = db.crafters
  if held and table.concat(held.names, ",") == table.concat(names, ",") then return end
  if not held and #names == 0 then return end
  db.crafters = { rev = ns.Now(), names = names }
  loadCrafters()
end

-- Tells the guild what you can make, when that has changed.
function Orders.PublishMenu()
  if not ns.Identified() then return end -- not under half a name
  local me, menus = ns.Me(), ns.Db().menus
  local known = ns.Catalog.Known()
  local mine = menus[me]
  -- Knowing nothing never takes a menu down: just after logging in the game can deny every
  -- recipe. A menu that's truly gone ages out.
  if not next(known) then return end
  if mine and sameSet(mine.items, known) then
    -- Unchanged; but say so again now and then, or the menu ages out.
    if ns.Now() - mine.rev < 7 * DAY then return end
  end
  menus[me] = { rev = math.max(ns.Now(), mine and mine.rev + 1 or 0), items = known }
  ns.Comm.Push(MENU .. me)
  ns.Changed()
end

function Orders.IsCrafter(name)
  local menu = ns.Db().menus[name or ns.Me()]
  return menu ~= nil and next(menu.items) ~= nil and ns.Now() - menu.rev < MENU_LIFE and Orders.Designated(name)
end

-- Everything on the menu: { item, name, crafters = { names }, mine }, by name.
function Orders.Menu()
  local byItem, out, me = {}, {}, ns.Me()
  for crafter, menu in pairs(ns.Db().menus) do
    if ns.Now() - menu.rev < MENU_LIFE and Orders.Designated(crafter) then
      for item in pairs(menu.items) do
        local row = byItem[item]
        if not row then
          row = { kind = "menu", key = item, item = item, name = ns.Catalog.ItemName(item), crafters = {} }
          byItem[item] = row
          out[#out + 1] = row
        end
        row.crafters[#row.crafters + 1] = crafter
        if crafter == me then row.mine = true end
      end
    end
  end
  for _, row in ipairs(out) do table.sort(row.crafters) end
  table.sort(out, function(a, b) return a.name < b.name end)
  return out
end

-- Orders -----------------------------------------------------------------------------------------

function Orders.Get(id)
  local o = ns.Db().orders[id]
  if o and live(o) then return o end
end

-- Live orders, oldest first. filter(order) picks.
function Orders.List(filter)
  local out = {}
  for _, o in pairs(ns.Db().orders) do
    if live(o) and (not filter or filter(o)) then out[#out + 1] = o end
  end
  table.sort(out, function(a, b)
    if a.at ~= b.at then return a.at < b.at end
    return a.id < b.id
  end)
  return out
end

-- Still on the board: waiting for an alchemist, or being made.
function Orders.Active(o)
  return o.status == "open" or o.status == "claimed"
end

-- The alchemists who picked something of an order up, by name.
function Orders.Crafters(o)
  local seen, out = {}, {}
  for _, name in pairs(o.makers) do
    if not seen[name] then
      seen[name] = true
      out[#out + 1] = name
    end
  end
  table.sort(out)
  return out
end

-- The items of an order one alchemist picked up: { [itemID] = n }. No name: those nobody has.
function Orders.ItemsOf(o, crafter)
  local out = {}
  for item, n in pairs(o.items) do
    if o.makers[item] == crafter then out[item] = n end
  end
  return out
end

-- The mats still to send one alchemist for an order; with no name, to all of them together.
function Orders.Short(o, crafter)
  if crafter then return o.short[crafter] or {} end
  local out = {}
  for _, mats in pairs(o.short) do
    for id, n in pairs(mats) do out[id] = (out[id] or 0) + n end
  end
  return out
end

-- Mats in the mail ---------------------------------------------------------------------------------
-- An order's mats count as received when the alchemist collects them, which may be hours after
-- they were posted. So the raider's own copy notes what it posts to an alchemist who is owed it:
-- db.mailed[raider][alchemist][reagent] = { n = posted and not yet counted, short = what that
-- alchemist was owed in all when last looked, at = when last posted }. As the alchemist counts
-- mats in, what they're owed falls, and that much is no longer in the mail. Nobody else hears of
-- it: it only changes what you're shown as still to send.

-- What a raider's live orders owe an alchemist in all, and those orders, oldest first.
local function owed(raider, crafter)
  local total, orders = {}, {}
  for _, o in pairs(ns.Db().orders) do
    local short = o.who == raider and Orders.Active(o) and o.short[crafter]
    if short and next(short) then
      orders[#orders + 1] = o
      for id, n in pairs(short) do total[id] = (total[id] or 0) + n end
    end
  end
  table.sort(orders, function(a, b)
    if a.at ~= b.at then return a.at < b.at end
    return a.id < b.id
  end)
  return total, orders
end

local MAIL_LIFE = 30 * DAY -- a letter not collected by then goes back

function Orders.SettleMailed()
  local mailed = ns.Db().mailed
  if not next(mailed) then return end
  for raider, to in pairs(mailed) do
    for crafter, mats in pairs(to) do
      local total = owed(raider, crafter)
      for id, e in pairs(mats) do
        local now = total[id] or 0
        if now < e.short then e.n = e.n - (e.short - now) end
        e.short = now
        if e.n <= 0 or now == 0 or ns.Now() - e.at > MAIL_LIFE then mats[id] = nil end
      end
      if not next(mats) then to[crafter] = nil end
    end
    if not next(to) then mailed[raider] = nil end
  end
end

-- You posted these to an alchemist: what of it they're owed for your orders is now in the mail.
-- Returns that part, { [reagent] = n }, or nil when none of it was owed.
function Orders.Mailed(crafter, items)
  crafter = ns.Name(crafter)
  local me = ns.Me()
  if not crafter or crafter == me then return nil end
  Orders.SettleMailed()
  local total = owed(me, crafter)
  local noted
  for id, n in pairs(items or {}) do
    if total[id] and n > 0 then
      local mailed = ns.Db().mailed
      mailed[me] = mailed[me] or {}
      mailed[me][crafter] = mailed[me][crafter] or {}
      local e = mailed[me][crafter][id] or { n = 0 }
      e.n, e.short, e.at = e.n + n, total[id], ns.Now()
      mailed[me][crafter][id] = e
      noted = noted or {}
      noted[id] = n
    end
  end
  if noted then ns.Changed() end
  return noted
end

-- The part of what an order still owes an alchemist that is in the mail to them: { [reagent] = n }.
-- What's posted covers the raider's oldest order first, as the alchemist's books will.
function Orders.InMail(o, crafter)
  local out = {}
  if not Orders.Active(o) then return out end
  -- What the raider's copy saw posted, and what the alchemist's copy says is in their mailbox:
  -- the same mats seen from either end, so the larger of the two.
  local pool = {}
  for id, e in pairs((ns.Db().mailed[o.who] or {})[crafter] or {}) do pool[id] = e.n end
  local seen = ns.Db().waiting[crafter]
  for id, n in pairs(seen and ns.Now() - seen.rev < MAIL_LIFE and seen.by[o.who] or {}) do
    pool[id] = math.max(pool[id] or 0, n)
  end
  if not next(pool) then return out end
  local _, orders = owed(o.who, crafter)
  for id, left in pairs(pool) do
    for _, other in ipairs(orders) do
      local take = math.min(left, other.short[crafter][id] or 0)
      if other == o then
        if take > 0 then out[id] = take end
        break
      end
      left = left - take
    end
  end
  return out
end

-- Mats waiting in an alchemist's mailbox ------------------------------------------------------------
-- An alchemist may leave mats in the mailbox until it's time to craft. Their copy tells the guild
-- what of each raider's is there (Core/Capture.lua reads the mailbox), as a record like any other:
-- key WAITING and their name, db.waiting[alchemist] = { rev, by = { [raider] = { [reagent] = n } } }.
-- A raider's copy counts it as in the mail, however it was posted.
local WAITING = "w."

local function waitingText(w)
  local raiders = {}
  for raider, mats in pairs(w.by) do
    local ids, parts = {}, {}
    for id in pairs(mats) do ids[#ids + 1] = id end
    table.sort(ids)
    for _, id in ipairs(ids) do parts[#parts + 1] = id .. "=" .. mats[id] end
    raiders[#raiders + 1] = raider .. ":" .. table.concat(parts, ",")
  end
  table.sort(raiders)
  return "w;" .. table.concat(raiders, ";")
end

-- Says what of the mats you're owed is in your mailbox, when that has changed.
function Orders.PublishWaiting()
  if not (ns.Identified() and ns.Capture and ns.Capture.Waiting) then return end
  local me, db = ns.Me(), ns.Db()
  local held = db.waiting[me]
  local by, done = {}, {}
  for _, o in pairs(db.orders) do
    if Orders.Active(o) and not done[o.who] and o.short[me] and next(o.short[me]) then
      done[o.who] = true
      local total, there = owed(o.who, me), ns.Capture.Waiting(o.who)
      for id, n in pairs(total) do
        local have = math.floor(math.min(n, there[id] or 0))
        if have > 0 then
          by[o.who] = by[o.who] or {}
          by[o.who][id] = have
        end
      end
    end
  end
  if not held and not next(by) then return end
  local now = { rev = 0, by = by }
  if held and waitingText(held) == waitingText(now) then return end
  now.rev = math.max(ns.Now(), held and held.rev + 1 or 0)
  db.waiting[me] = now
  ns.Comm.Push(WAITING .. me)
end

-- What an order still owes an alchemist that hasn't been posted either: { [reagent] = n }.
function Orders.ToSend(o, crafter)
  local out, inMail = {}, Orders.InMail(o, crafter)
  for id, n in pairs(Orders.Short(o, crafter)) do
    local left = n - (inMail[id] or 0)
    if left > 0 then out[id] = left end
  end
  return out, inMail
end

-- Consumables collected ---------------------------------------------------------------------------
-- An order's items count as sent when the alchemist's copy says so, which you hear only once
-- you're both online, or from someone who was. So the raider's own copy also notes what it
-- collects from the alchemist: db.received[order id][item] = n. Like mats in the mail, nobody else
-- hears of it.

-- How many of an item of an order have reached whoever ordered, as far as this copy knows.
function Orders.Got(o, item)
  local received = (ns.Db().received[o.id] or {})[item] or 0
  return math.min(o.items[item] or 0, math.max(o.sent[item] or 0, received))
end

-- Whether everything in an order has.
function Orders.AllGot(o)
  for item, n in pairs(o.items) do
    if Orders.Got(o, item) < n then return false end
  end
  return true
end

-- Whether someone is making something of a live order of yours, or made one you've yet to collect.
function Orders.MakingMine(name)
  local me, arrived = ns.Me(), ns.Db().arrived
  for _, o in pairs(ns.Db().orders) do
    if o.who == me and (Orders.Active(o) or arrived[o.id]) then
      for _, maker in pairs(o.makers) do
        if maker == name then return true end
      end
    end
  end
  return false
end

-- Whether someone is making or ever made something of an order of yours or your other characters',
-- as far back as the board remembers: whoever's mail and trades belong in your diary.
function Orders.MadeMine(name)
  if not name or name == ns.Me() then return false end
  for _, o in pairs(ns.Db().orders) do
    if ns.IsMine(o.who) then
      for _, maker in pairs(o.makers) do
        if maker == name then return true end
      end
    end
  end
  return false
end

-- You collected these from an alchemist (nil: the game didn't name the sender): what of it your
-- orders were waiting for from them is marked received, oldest order first. Returns that part,
-- { [itemID] = n }, or nil when none of it was.
function Orders.Collected(crafter, items)
  local me, mine = ns.Me(), {}
  for _, o in pairs(ns.Db().orders) do
    if o.who == me and Orders.Active(o) then mine[#mine + 1] = o end
  end
  table.sort(mine, function(a, b)
    if a.at ~= b.at then return a.at < b.at end
    return a.id < b.id
  end)
  local received, noted = ns.Db().received, nil
  for item, n in pairs(items or {}) do
    local left = n
    for _, o in ipairs(mine) do
      local maker = o.makers[item]
      if left > 0 and maker and (not crafter or maker == crafter) then
        local had = (received[o.id] or {})[item] or 0
        local take = math.min(left, o.items[item] - had)
        if take > 0 then
          received[o.id] = received[o.id] or {}
          received[o.id][item] = had + take
          left = left - take
          noted = noted or {}
          noted[item] = (noted[item] or 0) + take
        end
      end
    end
  end
  -- An order already marked sent: what you've just collected of it is what To do was asking for.
  local arrived, cleared = ns.Db().arrived, false
  for id in pairs(arrived) do
    local o = ns.Db().orders[id]
    for item in pairs(o and items or {}) do
      local maker = o.items[item] and o.makers[item]
      if maker and (not crafter or maker == crafter) then arrived[id], cleared = nil, true end
    end
  end
  if noted or cleared then ns.Changed() end
  return noted
end

-- When you picked an item of an order up, and the id your books' next entry then had: they count
-- the item from there. Kept on this computer only; without it, when the order was placed.
function Orders.PickedAt(o, item)
  local picked = ns.Db().picked[o.id]
  picked = picked and picked[item]
  if picked then return picked.at, picked.after end
  return o.at, 0
end

-- Whether you hold something of an order that isn't all handed over yet.
function Orders.Working(o)
  if not (o and Orders.Active(o)) then return false end
  local me = ns.Me()
  for item, n in pairs(o.items) do
    if o.makers[item] == me and (o.sent[item] or 0) < n then return true end
  end
  return false
end

-- Whether an item of an order (or, with none named, any item) is there for you to pick up.
function Orders.CanClaim(o, only)
  if not (o and Orders.Active(o)) then return false end
  local mine = ns.Db().menus[ns.Me()]
  if not mine or not Orders.Designated() then return false end
  for item in pairs(o.items) do
    if (not only or item == only) and not o.makers[item] and mine.items[item] then return true end
  end
  return false
end

-- The orders you picked something up from, whatever became of them.
function Orders.Mine()
  local me = ns.Me()
  return Orders.List(function(o) return next(Orders.ItemsOf(o, me)) ~= nil end)
end

-- Whether someone has an order you picked something up from: their mail is then your business.
function Orders.HasWith(name)
  local me = ns.Me()
  for _, o in pairs(ns.Db().orders) do
    if o.who == name and live(o) and next(Orders.ItemsOf(o, me)) then return true end
  end
  return false
end

-- What an order's items take to make, in all: { [reagentID] = qty }.
function Orders.Mats(order, items)
  local mats = {}
  for item, n in pairs(items or order.items) do ns.Catalog.Reagents(item, n, mats) end
  return mats
end

-- Who on the menu can make everything in { [itemID] = n }.
function Orders.Makers(items)
  local out = {}
  for crafter, menu in pairs(ns.Db().menus) do
    local all = ns.Now() - menu.rev < MENU_LIFE and Orders.Designated(crafter)
    for item in pairs(items) do
      if not menu.items[item] then all = false end
    end
    if all then out[#out + 1] = crafter end
  end
  table.sort(out)
  return out
end

-- An order's status follows from the rest of it, unless it was cancelled.
local function settle(o)
  if o.status == "cancelled" then return o end
  local done, claimed = true, true
  for item, n in pairs(o.items) do
    if (o.sent[item] or 0) < n then done = false end
    if not o.makers[item] then claimed = false end
  end
  o.status = done and "done" or claimed and "claimed" or "open"
  return o
end

-- Changes an order of ours and tells the guild.
local function update(o, fields)
  for k, v in pairs(fields or {}) do o[k] = v end
  settle(o)
  o.rev, o.by = o.rev + 1, ns.Me()
  ns.Comm.Push(o.id)
  ns.Changed()
  return o
end

local counter = 0
-- Posts an order for { [itemID] = n }. Returns it, or nil and why not.
function Orders.Place(items, note)
  local wanted = {}
  for item, n in pairs(items) do
    if n > 0 then wanted[item] = n end
  end
  if not next(wanted) then return nil, "nothing in the basket" end
  for item in pairs(wanted) do
    if #Orders.Makers({ [item] = 1 }) == 0 then return nil, "no alchemist makes " .. ns.Catalog.ItemName(item) end
  end
  counter = counter + 1
  local now = ns.Now()
  local o = {
    id = string.format("%s.%d.%d", ns.Me(), now, counter), who = ns.Me(), at = now, rev = 0, status = "open",
    items = wanted, makers = {}, sent = {}, short = {}, note = note and note ~= "" and clean(note) or nil,
  }
  ns.Db().orders[o.id] = o
  return update(o)
end

function Orders.Cancel(id)
  local o = Orders.Get(id)
  if not (o and ns.IsMine(o.who)) then return nil, "not your order" end
  if not Orders.Active(o) then return nil, "it's already " .. o.status end
  return update(o, { status = "cancelled" })
end

-- What's left to hand over of the items you hold of an order, as mats.
local function myMats(o)
  local left, me = {}, ns.Me()
  for item, n in pairs(o.items) do
    local rest = n - (o.sent[item] or 0)
    if o.makers[item] == me and rest > 0 then left[item] = rest end
  end
  return Orders.Mats(o, left), next(left) ~= nil
end

-- Picks up one item of an order, or with none named every item nobody has that you can make.
-- Returns the order, or nil and why not.
function Orders.Claim(id, only)
  local o = Orders.Get(id)
  if not o then return nil, "no such order" end
  if not Orders.Active(o) then return nil, "it's " .. o.status end
  local me, mine = ns.Me(), ns.Db().menus[ns.Me()]
  if not Orders.Designated() then return nil, "your guild names its crafters, and you aren't one (/alem crafters)" end
  local took, cant, taken = 0, nil, nil
  for item in pairs(o.items) do
    if not only or item == only then
      local maker = o.makers[item]
      if maker then
        taken = maker == me and "you already have it" or (maker .. " has it")
      elseif not (mine and mine.items[item]) then
        cant = "you can't make " .. ns.Catalog.ItemName(item)
      else
        o.makers[item] = me
        took = took + 1
        local picked = ns.Db().picked
        picked[o.id] = picked[o.id] or {}
        picked[o.id][item] = { at = ns.Now(), after = ns.Db().nextId }
      end
    end
  end
  if took == 0 then return nil, cant or taken or "nothing there to pick up" end
  -- Until the books say otherwise, every mat is still to come; ns.Changed then corrects that.
  o.short[me] = myMats(o)
  return update(o)
end

-- Puts back on the board one item you picked up, or with none named all of them. What you already
-- handed over comes off the order.
function Orders.Release(id, only)
  local o = Orders.Get(id)
  if not Orders.Working(o) then return nil, "not an order you're working on" end
  local me, back = ns.Me(), 0
  for item, n in pairs(o.items) do
    local rest = n - (o.sent[item] or 0)
    if o.makers[item] == me and rest > 0 and (not only or item == only) then
      o.items[item], o.sent[item], o.makers[item] = rest, nil, nil
      back = back + 1
      if ns.Db().picked[o.id] then ns.Db().picked[o.id][item] = nil end
    end
  end
  if back == 0 then return nil, "that isn't yours to put back" end
  local mats, holding = myMats(o)
  o.short[me] = holding and mats or nil -- the books correct it when you still hold something
  return update(o)
end

-- Writes what your books say of your part of an order: what you've handed over of your items, and
-- the mats still to come to you.
function Orders.SetPart(o, sent, short)
  local me = ns.Me()
  for item, maker in pairs(o.makers) do
    if maker == me then o.sent[item] = sent[item] end
  end
  o.short[me] = next(short) and short or nil
  return update(o)
end

-- Words for an order ------------------------------------------------------------------------------

function Orders.ItemsText(o, limit)
  return (ns.Catalog.List(o.items, limit))
end

function Orders.StatusText(o)
  if o.status == "open" then return next(o.makers) and "partly picked up" or "waiting for an alchemist" end
  if o.status == "claimed" then return next(Orders.Short(o)) and "waiting on mats" or "mats in, being made" end
  return o.status
end

-- The shared records (Core/Comm.lua) ---------------------------------------------------------------

-- In chat and on screen. tab: where in the window it's dealt with.
local function tell(text, tab)
  if ns.Tell then return ns.Tell(text, tab) end
  if ns.Setting("announce") then ns.Print(text) end
end

-- What a change someone else made means to you.
local function news(old, o)
  local me = ns.Me()
  local items = Orders.ItemsText(o, 4)
  if ns.IsMine(o.who) then
    if o.status == "done" then
      if old and old.status ~= "done" then
        if not Orders.AllGot(old) then ns.Db().arrived[o.id] = ns.Now() end -- To do asks you to collect it
        tell(string.format("Your order (%s) has been sent: check your mail.", items), "orders")
      end
      return
    end
    if not Orders.Active(o) then return end
    for _, crafter in ipairs(Orders.Crafters(o)) do
      local theirs, fresh, whole = Orders.ItemsOf(o, crafter), false, true
      for item in pairs(theirs) do
        if not old or old.makers[item] ~= crafter then fresh = true end
      end
      for item in pairs(o.items) do
        if not theirs[item] then whole = false end
      end
      local short = Orders.Short(o, crafter)
      local what = whole and ("your order (" .. items .. ")") or (ns.Catalog.List(theirs, 4) .. " from your order")
      if fresh then
        local mats, n = ns.Catalog.List(short)
        tell(string.format("%s picked up %s. %s", crafter, what, n > 0 and ("Mail them: " .. mats .. ".") or "They have the mats already."), "orders")
      elseif next(Orders.Short(old, crafter)) and not next(short) then
        tell(string.format("%s has all the mats for %s.", crafter, what), "orders")
      end
    end
    local back = {} -- [alchemist] = what they put back
    for item, crafter in pairs(old and old.makers or {}) do
      if o.items[item] and not o.makers[item] then
        back[crafter] = back[crafter] or {}
        back[crafter][item] = o.items[item]
      end
    end
    for crafter, put in pairs(back) do
      tell(string.format("%s put %s from your order back on the board.", crafter, (ns.Catalog.List(put, 4))), "orders")
    end
  elseif old and Orders.Working(old) then
    if o.status == "cancelled" then
      tell(string.format("%s cancelled their order (%s).", o.who, items), "board")
    else
      local lost = {} -- [alchemist] = what went to them instead
      for item in pairs(Orders.ItemsOf(old, me)) do
        local now = o.makers[item]
        if now and now ~= me then
          lost[now] = lost[now] or {}
          lost[now][item] = o.items[item]
        end
      end
      for crafter, went in pairs(lost) do
        tell(string.format("%s's order (%s) went to %s, who picked it up at the same moment.", o.who, (ns.Catalog.List(went, 4)), crafter), "board")
      end
    end
  elseif not old and o.status == "open" and Orders.IsCrafter() and ns.Now() - o.at < 300 then
    tell(string.format("New order from %s: %s.", o.who, items), "board")
  end
end

local function sameMap(a, b)
  a, b = a or {}, b or {}
  for k, v in pairs(a) do
    if (b[k] or 0) ~= v then return false end
  end
  for k, v in pairs(b) do
    if (a[k] or 0) ~= v then return false end
  end
  return true
end

-- Two people can change an order at the same moment, or one can change it having missed the
-- other's change; whichever copy wins then lacks what the other wrote. But each part of an order
-- has one keeper: an alchemist their own items, the raider whether it's cancelled. So what's yours
-- to keep is put back into a copy that arrives without it. Returns whether anything was.
local function keepMine(old, o)
  local me, changed = ns.Me(), false
  if old.status == "cancelled" and ns.IsMine(o.who) and o.status ~= "cancelled" then
    o.status, changed = "cancelled", true
  end
  if o.status == "cancelled" then return changed end
  for item, maker in pairs(old.makers) do
    if maker == me and o.items[item] then
      if not o.makers[item] then -- nobody else took it: it's still yours
        o.makers[item], changed = me, true
      end
      if o.makers[item] == me and ((o.sent[item] or 0) ~= (old.sent[item] or 0) or o.items[item] ~= old.items[item]) then
        o.sent[item], o.items[item], changed = old.sent[item], old.items[item], true
      end
    end
  end
  -- Written at the same moment as you put an item back: it still names you.
  if o.rev == old.rev then
    for item, maker in pairs(o.makers) do
      if maker == me and old.makers[item] ~= me then
        o.makers[item], o.sent[item], changed = nil, nil, true
        o.items[item] = old.items[item] or o.items[item]
      end
    end
  end
  local mine = next(Orders.ItemsOf(o, me)) and old.short[me] or nil
  if not sameMap(o.short[me], mine) then
    o.short[me], changed = mine, true
  end
  return changed
end

ns.Comm.Serve({
  Keys = function()
    local keys = {}
    for id, o in pairs(ns.Db().orders) do
      if live(o) then keys[id] = o.rev end
    end
    for name, menu in pairs(ns.Db().menus) do
      if ns.Now() - menu.rev < MENU_LIFE then keys[MENU .. name] = menu.rev end
    end
    for name, w in pairs(ns.Db().waiting) do
      if ns.Now() - w.rev < MAIL_LIFE then keys[WAITING .. name] = w.rev end
    end
    return keys
  end,
  Get = function(key)
    if key:sub(1, #WAITING) == WAITING then
      local w = ns.Db().waiting[key:sub(#WAITING + 1)]
      if w then return w.rev, waitingText(w) end
      return nil
    end
    if key:sub(1, #WAITING) == WAITING then
      local w = ns.Db().waiting[key:sub(#WAITING + 1)]
      if w then return w.rev, waitingText(w) end
      return nil
    end
    if key == CRAFTERS then
      local held = ns.Db().crafters
      if held then return held.rev, "c;" .. table.concat(held.names, ",") end
      return nil
    end
    if key:sub(1, #MENU) == MENU then
      local menu = ns.Db().menus[key:sub(#MENU + 1)]
      if menu then return menu.rev, menuText(menu) end
      return nil
    end
    local o = ns.Db().orders[key]
    if o and live(o) then return o.rev, orderText(o) end
  end,
  Apply = function(key, rev, text)
    if key:sub(1, #WAITING) == WAITING then
      local name = ns.Name(key:sub(#WAITING + 1))
      local list = text:match("^w;(.*)$")
      -- Nobody else says what's in your mailbox.
      if not (name and list) or name == ns.Me() or ns.Now() - rev >= MAIL_LIFE then return end
      local by = {}
      for raider, mats in list:gmatch("([^;:]+):([^;]*)") do
        raider = ns.Name(raider)
        if raider then
          by[raider] = {}
          for id, n in mats:gmatch("(%d+)=(%d+)") do by[raider][tonumber(id)] = tonumber(n) end
        end
      end
      ns.Db().waiting[name] = { rev = rev, by = by }
      return
    end
    if key == CRAFTERS then return end
    if key:sub(1, #WAITING) == WAITING then
      local name = ns.Name(key:sub(#WAITING + 1))
      local list = text:match("^w;(.*)$")
      -- Nobody else says what's in your mailbox.
      if not (name and list) or name == ns.Me() or ns.Now() - rev >= MAIL_LIFE then return end
      local by = {}
      for raider, mats in list:gmatch("([^;:]+):([^;]*)") do
        raider = ns.Name(raider)
        if raider then
          by[raider] = {}
          for id, n in mats:gmatch("(%d+)=(%d+)") do by[raider][tonumber(id)] = tonumber(n) end
        end
      end
      ns.Db().waiting[name] = { rev = rev, by = by }
      return
    end
    if key == CRAFTERS then
      local list = text:match("^c;(.*)$")
      if not list then return end
      local names, seen = {}, {}
      for name in list:gmatch("[^,]+") do
        name = ns.Name(name)
        if name and not seen[name] then
          seen[name] = true
          names[#names + 1] = name
        end
      end
      table.sort(names)
      ns.Db().crafters = { rev = rev, names = names }
      loadCrafters()
      Orders.ReadCrafters() -- a copy that reads the notes itself puts right what it's told wrongly
      return
    end
    if key:sub(1, #MENU) == MENU then
      local name = ns.Name(key:sub(#MENU + 1))
      local list = text:match("^m;([%d,]*)$")
      -- Nobody else says what you can make.
      if not (name and list) or name == ns.Me() or ns.Now() - rev >= MENU_LIFE then return end
      local items = {}
      for id in list:gmatch("%d+") do items[tonumber(id)] = true end
      ns.Db().menus[name] = { rev = rev, items = items }
    else
      local o = textOrder(key, rev, text)
      if not (o and live(o)) then return end
      local old = ns.Db().orders[key]
      local mended = old ~= nil and live(old) and keepMine(old, o)
      ns.Db().orders[key] = o
      if mended then
        settle(o)
        o.rev, o.by = o.rev + 1, ns.Me()
        ns.Comm.Push(key)
      end
      news(old, o)
    end
    ns.Changed()
  end,
})

ns.On("PLAYER_LOGIN", function()
  local db = ns.Db()
  for id, o in pairs(db.orders) do
    if not live(o) then db.orders[id] = nil end
  end
  for id in pairs(db.picked) do
    if not db.orders[id] then db.picked[id] = nil end
  end
  for id in pairs(db.received) do
    if not db.orders[id] then db.received[id] = nil end
  end
  -- A menu left empty (by an earlier version, at a login when the game denied every recipe) is no menu.
  for name, menu in pairs(db.menus) do
    if type(menu) ~= "table" or type(menu.items) ~= "table" then db.menus[name] = nil end
  end
  -- The guild notes come with the roster, some moments after it's asked for.
  loadCrafters()
  local roster = C_GuildInfo and C_GuildInfo.GuildRoster or GuildRoster
  if roster then pcall(roster) end
  Orders.ReadCrafters()
  C_Timer.After(5, Orders.ReadCrafters)
  ns.OnIdentified(function()
    Orders.PublishMenu()
    C_Timer.After(5, Orders.PublishMenu) -- and again once the game has had a moment (Core/Catalog.lua)
  end)
end)

ns.On("GUILD_ROSTER_UPDATE", function() Orders.ReadCrafters() end)
