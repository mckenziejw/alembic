-- What's waiting on you: mats to mail, consumables to collect, and for an alchemist orders to pick
-- up, craft and send. The window lists it (its To do tab), the minimap button counts it, and the
-- mats you owe are brought up again every few hours, if you ask.
local _, ns = ...
local Todo = {}
ns.Todo = Todo

local ARRIVED_LIFE = 7 * 86400 -- how long "collect it from your mailbox" stays up unanswered
local EVERY = 4 * 3600 -- seconds between reminders of mats owed

-- Everything to do, most pressing first, then what you're only waiting on:
--   { key, text, kind, tab (where it's dealt with), order (to open there), wait (nothing to do yet),
--     who, mats (kind "mail": to whom, and what) }
-- Kinds: mail, collect, send, craft, fetch (a raider's mats are in your mailbox), claim, bank.
function Todo.List()
  local out, waits, me = {}, {}, ns.Me()
  local function add(list, item)
    list[#list + 1] = item
  end

  -- Your own orders.
  for _, o in ipairs(ns.Orders.List(function(o) return ns.IsMine(o.who) end)) do
    local items = ns.Orders.ItemsText(o, 3)
    if ns.Orders.Active(o) and not ns.Orders.AllGot(o) then
      local posted = false
      for _, crafter in ipairs(ns.Orders.Crafters(o)) do
        local toSend, inMail = ns.Orders.ToSend(o, crafter)
        if next(toSend) then
          add(out, { key = "mail." .. o.id .. "." .. crafter, kind = "mail", tab = "orders", order = o.id, who = crafter, mats = toSend,
            text = string.format("Mail %s: %s", crafter, (ns.Catalog.List(toSend, 5))) })
        elseif next(inMail) then
          posted = true
        end
      end
      if next(ns.Orders.ItemsOf(o, nil)) then
        add(waits, { key = "open." .. o.id, kind = "open", tab = "orders", order = o.id, wait = true,
          text = "Waiting for an alchemist: " .. items })
      elseif posted then
        add(waits, { key = "posted." .. o.id, kind = "posted", tab = "orders", order = o.id, wait = true,
          text = "Mats in the mail: " .. items })
      elseif not next(ns.Orders.Short(o)) then
        add(waits, { key = "making." .. o.id, kind = "making", tab = "orders", order = o.id, wait = true,
          text = "Being made: " .. items })
      end
    end
    local arrived = ns.Db().arrived[o.id]
    if o.status == "done" and arrived and ns.Now() - arrived < ARRIVED_LIFE then
      add(out, { key = "collect." .. o.id, kind = "collect", tab = "orders", order = o.id,
        text = "Collect from your mailbox: " .. items })
    end
  end

  if ns.Orders.IsCrafter() then
    -- What you're making, by raider: to send now, to craft, or still short of mats.
    local by, order = {}, {}
    for _, r in ipairs(ns.Ledger.Open()) do
      if not by[r.who] then
        by[r.who] = { ready = {}, craft = {}, unpaid = {}, order = r.order }
        order[#order + 1] = r.who
      end
      local b = by[r.who]
      if r.ready > 0 then b.ready[r.item] = (b.ready[r.item] or 0) + r.ready end
      local rest = r.left - r.ready
      if rest > 0 then
        local into = r.paid and b.craft or b.unpaid
        into[r.item] = (into[r.item] or 0) + rest
      end
    end
    for _, who in ipairs(order) do
      local b = by[who]
      local id = b.order and b.order.id
      if next(b.ready) then
        add(out, { key = "send." .. who, kind = "send", tab = "board", order = id,
          text = string.format("Send %s: %s", who, (ns.Catalog.List(b.ready, 5))) })
      end
      if next(b.craft) then
        add(out, { key = "craft." .. who, kind = "craft", tab = "craft",
          text = string.format("Craft for %s: %s", who, (ns.Catalog.List(b.craft, 5))) })
      end
      if next(b.unpaid) then
        local a = ns.Ledger.Account(who)
        local there, rest = ns.Capture.Cover(who, a and a.short)
        if next(there) and not next(rest) then
          add(out, { key = "fetch." .. who, kind = "fetch", tab = "board", order = id,
            text = string.format("%s's mats are in your mailbox: %s", who, (ns.Catalog.List(there, 5))) })
        else
          add(waits, { key = "unpaid." .. who, kind = "unpaid", tab = "board", order = id, wait = true,
            text = string.format(next(there) and "Waiting on %s's mats (some are in your mailbox): %s" or "Waiting on %s's mats: %s",
              who, (ns.Catalog.List(next(there) and rest or b.unpaid, 5))) })
        end
      end
    end
    local waiting = ns.Orders.List(function(o) return ns.Orders.CanClaim(o) end)
    if #waiting > 0 then
      add(out, { key = "claim", kind = "claim", tab = "board", order = waiting[1].id,
        text = #waiting == 1 and string.format("Pick up %s's order: %s", waiting[1].who, ns.Orders.ItemsText(waiting[1], 3))
          or string.format("%d orders to pick up", #waiting) })
    end
  end

  -- A bank of yours: what your alchemists are short of that this character holds.
  if ns.Db().banks[me] then
    local by, order = {}, {}
    for _, s in ipairs(ns.Catalog.ToSend()) do
      if not by[s.who] then
        by[s.who] = {}
        order[#order + 1] = s.who
      end
      by[s.who][s.item] = s.send
    end
    for _, who in ipairs(order) do
      add(out, { key = "bank." .. who, kind = "bank", tab = "send", text = string.format("Post %s: %s", who, (ns.Catalog.List(by[who], 5))) })
    end
  end

  local count = #out
  for _, w in ipairs(waits) do out[#out + 1] = w end
  return out, count
end

-- How many things are waiting on you.
function Todo.Count()
  return (select(2, Todo.List()))
end

-- You have it: stop asking you to collect an order from the mailbox.
function Todo.GotIt(id)
  ns.Db().arrived[id] = nil
  ns.Changed()
end

-- Reminders ---------------------------------------------------------------------------------------

local last -- GetTime() of the last reminder

local function busy()
  if InCombatLockdown and InCombatLockdown() then return true end
  if IsInRaid and IsInRaid() then return true end -- in a raid group, wherever you are
  if IsInInstance then
    local inside, kind = IsInInstance()
    if inside and (kind == "raid" or kind == "party" or kind == "pvp" or kind == "arena") then return true end
  end
  return false
end

-- Says who you owe mats: on screen just that, in chat with what. Returns whether there was anything to say.
function Todo.Remind()
  local owed = {}
  for _, t in ipairs((Todo.List())) do
    if t.kind == "mail" then owed[#owed + 1] = t end
  end
  if #owed == 0 then return false end
  last = GetTime and GetTime() or 0
  local names, seen, lines = {}, {}, {}
  for _, t in ipairs(owed) do
    if not seen[t.who] then
      seen[t.who] = true
      names[#names + 1] = t.who
    end
    lines[#lines + 1] = t.who .. " " .. (ns.Catalog.List(t.mats, 5))
  end
  ns.Tell("You owe mats: " .. table.concat(lines, "; ") .. ".", "orders",
    { chat = true, screen = "You owe mats to " .. table.concat(names, ", ") .. "." })
  return true
end

-- Called every minute or so: reminds when it's been long enough, and you're free to read it.
-- Only when asked for in Settings; the one at login is said regardless.
function Todo.Tick()
  if not ns.Setting("remind") then return end
  local now = GetTime and GetTime() or 0
  if last and now - last < EVERY then return end
  if busy() then return end
  Todo.Remind()
end

ns.On("PLAYER_LOGIN", function()
  local db = ns.Db()
  for id, at in pairs(db.arrived) do
    if not db.orders[id] or ns.Now() - at >= ARRIVED_LIFE then db.arrived[id] = nil end
  end
  -- Once the guild has had a moment to say what changed while you were away.
  ns.OnIdentified(function()
    C_Timer.After(20, function()
      if not last and not busy() then Todo.Remind() end
    end)
  end)
  if C_Timer.NewTicker then C_Timer.NewTicker(60, Todo.Tick) end
end)
