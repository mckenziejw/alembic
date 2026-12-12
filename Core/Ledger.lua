-- An alchemist's own books: one log of everything that moved between you and the people whose
-- orders you picked up, and each one's account worked out from it. Nobody else sees the log; what
-- it says about an order (how much is delivered, which mats are still to come) is written onto the
-- order, and that the guild does see.
--
-- A log entry is { id, at, k, who, ... }:
--   k = "in"    item, n   they gave you items (mail, trade, or typed in)
--   k = "out"   item, n   you gave them items
--   k = "gold"  n         copper they paid you; negative when you paid them
-- via = "mail", "trade" or "manual".
--
-- An account replays a raider's entries and what you picked up of their orders, in order of time:
-- an item of an order counts from when you picked it up, so nothing handed over before then fills it.
-- Items in are mats you hold for them. Items out are, in turn: their own mats going back; a
-- consumable delivered, which fills their oldest unfilled order and uses up the mats it took to
-- make at the time; or anything else, which they then owe you.
local _, ns = ...
local Ledger = {}
ns.Ledger = Ledger

local cache

function Ledger.Invalidate()
  cache = nil
end

-- Writing -----------------------------------------------------------------------------------------

function Ledger.Add(entry)
  local db = ns.Db()
  entry.id = db.nextId
  db.nextId = db.nextId + 1
  entry.at = entry.at or ns.Now()
  entry.who = ns.Name(entry.who)
  table.insert(db.log, entry)
  ns.Changed()
  return entry
end

-- An entry of the books or the diary, where it is in its list, and the list.
function Ledger.Entry(id)
  for _, list in ipairs({ ns.Db().log, ns.Db().diary }) do
    for i, e in ipairs(list) do
      if e.id == id then return e, i, list end
    end
  end
end

function Ledger.Remove(id)
  local entry, i, list = Ledger.Entry(id)
  if not entry then return nil end
  table.remove(list, i)
  ns.Changed()
  return entry
end

-- Your diary: the other side of the books, kept by whoever orders. What you sent an alchemist
-- making an order of yours and what you had from them, in the books' own form (k = "in": they
-- gave you; "out": you gave them; "gold": copper they paid you, negative when you paid them),
-- with `me`, the character of yours it was. Nothing is worked out from it and nobody else sees
-- it: it is there to look back on when an order and its alchemist's books disagree.
local DIARY_MAX = 500

function Ledger.Note(entry)
  local db = ns.Db()
  entry.id = db.nextId
  db.nextId = db.nextId + 1
  entry.at = entry.at or ns.Now()
  entry.who = ns.Name(entry.who)
  entry.me = ns.Me()
  table.insert(db.diary, entry)
  while #db.diary > DIARY_MAX do table.remove(db.diary, 1) end
  ns.Changed()
  return entry
end

function Ledger.Items(kind, who, item, n, via)
  return Ledger.Add({ k = kind, who = who, item = item, n = n, via = via or "manual" })
end

function Ledger.Gold(who, copper, via)
  return Ledger.Add({ k = "gold", who = who, n = copper, via = via or "manual" })
end

-- An alt's entries count as the main's from now on, and looking back. nil main: stands alone again.
function Ledger.Alias(alt, main)
  alt, main = ns.Name(alt), ns.Name(main)
  if not alt or alt == main then return false end
  local alias = ns.Db().alias
  if main then
    main = alias[main] or main -- an alias of an alias points at the same main
    if main == alt then return false end
    for other, target in pairs(alias) do
      if target == alt then alias[other] = main end
    end
  end
  alias[alt] = main
  ns.Changed()
  return true
end

-- Accounts ----------------------------------------------------------------------------------------

local function account(accounts, who)
  local a = accounts[who]
  if not a then
    a = {
      who = who,
      held = {}, -- [itemID] = what you hold of theirs; negative: what they owe you
      gold = 0, -- copper they've paid, less any you paid them
      requests = {}, -- a line for each item of each order of theirs you picked up, oldest first:
      -- { order, id, who, item, n, left, note, at }
      delivered = {}, -- [itemID] = consumables handed over
      received = {}, -- [itemID] = everything they ever gave you
    }
    accounts[who] = a
  end
  return a
end

-- at: when it was handed over. It used up the mats its recipe took then.
local function deliver(a, item, n, at)
  a.delivered[item] = (a.delivered[item] or 0) + n
  local unfilled = n
  for _, r in ipairs(a.requests) do
    if unfilled <= 0 then break end
    if r.item == item and r.left > 0 then
      local fill = math.min(unfilled, r.left)
      r.left, unfilled = r.left - fill, unfilled - fill
    end
  end
  for reagent, qty in pairs(ns.Catalog.Reagents(item, n, nil, at)) do
    a.held[reagent] = (a.held[reagent] or 0) - qty
  end
end

local function replay()
  local accounts = {}
  -- The log and what you picked up, in order of time.
  local events = {}
  for _, o in ipairs(ns.Orders.Mine()) do
    if o.status ~= "cancelled" then
      -- The items of it you picked up; another alchemist's are their business.
      for item in pairs(ns.Orders.ItemsOf(o, ns.Me())) do
        local at, after = ns.Orders.PickedAt(o, item)
        -- Within a second, it comes after the entries already in the books when it was picked up.
        events[#events + 1] = { at = at, seq = after - 0.5, order = o, item = item, placed = o.at, id = o.id .. ":" .. item }
      end
    end
  end
  for i, e in ipairs(ns.Db().log) do events[#events + 1] = { at = e.at or 0, seq = e.id or i, entry = e } end
  table.sort(events, function(x, y)
    if x.at ~= y.at then return x.at < y.at end
    if x.seq ~= y.seq then return x.seq < y.seq end
    if not x.order then return false end -- the sort may hold an entry against itself
    if x.placed ~= y.placed then return x.placed < y.placed end -- picked up together: the older order first
    return x.id < y.id
  end)
  for _, event in ipairs(events) do
    local e, o = event.entry, event.order
    local who = ns.Main(e and e.who or o.who)
    if who then
      local a = account(accounts, who)
      a.lastAt = math.max(a.lastAt or 0, event.at)
      if o then
        local item = event.item
        a.requests[#a.requests + 1] = {
          order = o, id = event.id, who = who, item = item, n = o.items[item], left = o.items[item], note = o.note, at = o.at,
        }
      elseif e.k == "in" then
        a.held[e.item] = (a.held[e.item] or 0) + e.n
        a.received[e.item] = (a.received[e.item] or 0) + e.n
      elseif e.k == "out" then
        local n = e.n
        local theirs = math.max(0, math.min(n, a.held[e.item] or 0))
        if theirs > 0 then -- their own mats going back
          a.held[e.item] = a.held[e.item] - theirs
          n = n - theirs
        end
        if n > 0 then
          if ns.Catalog.Making(e.item) then
            deliver(a, e.item, n, e.at)
          else
            a.held[e.item] = (a.held[e.item] or 0) - n
          end
        end
      elseif e.k == "gold" then
        a.gold = a.gold + e.n
      end
    end
  end
  for _, a in pairs(accounts) do
    -- need: the mats their open requests take. short: what they must still send to settle what's
    -- been delivered and what's open. spare: what you hold beyond that.
    a.need, a.short, a.spare, a.open, a.openUnits = {}, {}, {}, {}, 0
    for _, r in ipairs(a.requests) do
      if r.left > 0 and ns.Orders.Active(r.order) then
        a.open[#a.open + 1] = r
        a.openUnits = a.openUnits + r.left
        ns.Catalog.Reagents(r.item, r.left, a.need)
      end
    end
    local ids = {}
    for id in pairs(a.held) do ids[id] = true end
    for id in pairs(a.need) do ids[id] = true end
    a.shortValue, a.unpriced = 0, 0
    for id in pairs(ids) do
      local over = (a.held[id] or 0) - (a.need[id] or 0)
      if over < -1e-6 then
        a.short[id] = -over
        local price = ns.Catalog.Price(id)
        if price then a.shortValue = a.shortValue + price * -over else a.unpriced = a.unpriced + 1 end
      elseif over > 1e-6 then
        a.spare[id] = over
      end
    end
    a.isShort = next(a.short) ~= nil
    -- What they owe at today's prices once their coin is counted; negative: you owe them change.
    a.balance = a.shortValue - a.gold
  end
  return accounts
end

function Ledger.Accounts()
  if not cache then cache = replay() end
  return cache
end

function Ledger.Account(who)
  return Ledger.Accounts()[ns.Main(who)]
end

-- Accounts as a list, those with something open or owed first, then by name.
function Ledger.List()
  local out = {}
  for _, a in pairs(Ledger.Accounts()) do out[#out + 1] = a end
  table.sort(out, function(a, b) return a.who < b.who end)
  return out
end

-- Every line still to deliver of the orders you're working on, oldest first. Each gets:
--   ready    units of it you could hand over now, from the stock in your bags and bank; stock goes
--            to the oldest orders first
--   paid     whether the mats for its order are all in
function Ledger.Open()
  local out = {}
  for _, a in pairs(Ledger.Accounts()) do
    for _, r in ipairs(a.open) do
      r.paid = next(ns.Orders.Short(r.order, ns.Me())) == nil
      out[#out + 1] = r
    end
  end
  table.sort(out, function(a, b)
    if a.at ~= b.at then return a.at < b.at end
    return a.id < b.id
  end)
  local stock = {}
  for _, r in ipairs(out) do
    if stock[r.item] == nil then stock[r.item] = ns.Catalog.HaveHere(r.item) end -- on a bank it isn't ready
    r.ready = math.min(r.left, stock[r.item])
    stock[r.item] = stock[r.item] - r.ready
  end
  return out
end

-- Orders in step with the books ---------------------------------------------------------------------

local function sameMap(a, b)
  for k, v in pairs(a) do
    if (b[k] or 0) ~= v then return false end
  end
  for k, v in pairs(b) do
    if (a[k] or 0) ~= v then return false end
  end
  return true
end

-- Writes onto each order you're working on what the books say of your part of it: what's been
-- handed over, and which mats are still to come to you (a raider's mats cover their oldest order
-- first). An order is done once every alchemist's part has gone. Changes go out to the guild.
function Ledger.Reconcile()
  if not ns.Orders.IsCrafter() and #ns.Orders.Mine() == 0 then return end
  for _, a in pairs(Ledger.Accounts()) do
    local pool, lines, order = {}, {}, {}
    for id, n in pairs(a.held) do pool[id] = math.max(0, n) end
    for _, r in ipairs(a.requests) do
      if ns.Orders.Active(r.order) then
        if not lines[r.order] then
          lines[r.order] = {}
          order[#order + 1] = r.order
        end
        table.insert(lines[r.order], r)
      end
    end
    for _, o in ipairs(order) do
      local sent, left, short, was = {}, {}, {}, {}
      for _, r in ipairs(lines[o]) do
        if r.n - r.left > 0 then sent[r.item] = r.n - r.left end
        if r.left > 0 then left[r.item] = r.left end
        was[r.item] = o.sent[r.item]
      end
      for reagent, need in pairs(ns.Orders.Mats(o, left)) do
        local take = math.min(pool[reagent] or 0, need)
        pool[reagent] = (pool[reagent] or 0) - take
        local missing = math.ceil(need - take - 1e-6)
        if missing > 0 then short[reagent] = missing end
      end
      if not (sameMap(sent, was) and sameMap(short, ns.Orders.Short(o, ns.Me()))) then
        ns.Orders.SetPart(o, sent, short)
      end
    end
  end
end

-- Hands over, on paper, whatever is left of your part of an order: for a delivery the addon
-- couldn't see.
function Ledger.Delivered(order)
  local n = 0
  for item, wanted in pairs(ns.Orders.ItemsOf(order, ns.Me())) do
    local left = wanted - (order.sent[item] or 0)
    if left > 0 then
      Ledger.Items("out", order.who, item, left, "manual")
      n = n + left
    end
  end
  return n
end

-- Counts the mats you're still missing for an order as received: they paid some other way.
function Ledger.Waive(order)
  local n, short = 0, {}
  for item, missing in pairs(ns.Orders.Short(order, ns.Me())) do short[item] = missing end
  for item, missing in pairs(short) do
    Ledger.Items("in", order.who, item, missing, "manual")
    n = n + 1
  end
  return n
end

-- Forgets a raider: every entry of theirs and their alts'. Returns how many went.
function Ledger.Forget(who)
  who = ns.Main(who)
  local log, kept, gone = ns.Db().log, {}, 0
  for _, e in ipairs(log) do
    if ns.Main(e.who) == who then gone = gone + 1 else kept[#kept + 1] = e end
  end
  if gone == 0 then return 0 end
  for i = #log, 1, -1 do log[i] = nil end
  for i, e in ipairs(kept) do log[i] = e end
  ns.Changed()
  return gone
end

-- A raider's account in a few lines, for chat and whispers.
function Ledger.Summary(who)
  local a = Ledger.Account(who)
  if not a then return { "nothing on record" } end
  local lines = {}
  local open = {}
  for _, r in ipairs(a.open) do open[r.item] = (open[r.item] or 0) + r.left end
  local openText, openCount = ns.Catalog.List(open)
  lines[#lines + 1] = openCount > 0 and ("to deliver: " .. openText) or "nothing to deliver"
  local shortText, shortCount = ns.Catalog.List(a.short)
  if shortCount > 0 then
    lines[#lines + 1] = "mats still to send: " .. shortText
  else
    lines[#lines + 1] = "mats are all in"
    local spareText, spareCount = ns.Catalog.List(a.spare)
    if spareCount > 0 then lines[#lines + 1] = "spare: " .. spareText end
  end
  if a.gold ~= 0 then lines[#lines + 1] = (a.gold > 0 and "paid " or "was paid ") .. ns.Money(math.abs(a.gold)) end
  return lines
end
