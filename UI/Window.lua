-- The window. For everyone: the Menu to order from, My orders, and the Board. For alchemists as
-- well: what to Craft, the Mats it takes, My kit, and their books (Accounts and the Log).
local _, ns = ...
local Window = {}
ns.Window = Window

local WIDTH, ROW, PAD = 920, 22, 14
local MAX_COLUMNS = 8
local COLS = 1.12 -- the columns' widths below were drawn for smaller text: they're this much wider
local GUIDE = 34 -- the strip under the tabs that says what a tab is for, and walks a newcomer through
local TOP = 84 + GUIDE -- from the window's top to the list
local SIDE, GAP = 280, 10 -- the basket beside the menu
local DETAIL_ROWS = 6 -- rows of the list an opened consumable takes
local DETAIL = DETAIL_ROWS * ROW
local ORDER_ITEMS, ORDER_LINES = 8, 11 -- of an opened order: the items listed, and lines in all
local BASKET_LINE, BASKET_LINES, BASKET_ITEMS = 20, 14, 6
local MOST = 1000 -- of one consumable in an order
local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"
local GREEN, RED, GREY, WHITE = { 0.4, 0.9, 0.4 }, { 1, 0.45, 0.4 }, { 0.6, 0.6, 0.6 }, { 1, 1, 1 }
local AMBER = { 1, 0.8, 0.3 }

local frame
local rowFrames, headers = {}, {}
-- expanded: the consumable opened on the menu. basket: { [itemID] = how many }.
local state = { tab = "menu", offset = 0, rows = {}, selected = nil, expanded = nil, message = nil, basket = {}, filter = "",
  views = {} } -- views: [tab] = which of its views is up
local expand -- function(item): opens a consumable on the menu, or with nil shuts the one open
local selectTab
local reveal -- function(key, extra): scrolls so a row and the extra rows under it show

-- Which of a tab's views is up: its key and its spec; nil for a tab without any.
local function viewsOf(t)
  if type(t.views) == "function" then return t.views() end
  return t.views
end

local function viewOf(t)
  local views = viewsOf(t)
  if not views then return nil end
  for _, v in ipairs(views) do
    if v[1] == state.views[t.key] then return v[1], v end
  end
  return views[1][1], views[1]
end

-- The items the menu narrows to for this character's class (Data/Classes.lua): nil when none are listed.
local function classSet()
  local class
  if UnitClass then _, class = UnitClass("player") end
  local list = class and ns.ClassItems and ns.ClassItems[class]
  if not list or #list == 0 then return nil end
  local set = {}
  for _, id in ipairs(list) do set[id] = true end
  return set
end

local function num(n)
  if not n or n == 0 then return "" end
  return tostring(math.ceil(n - 1e-6))
end

-- Tabs ----------------------------------------------------------------------------------------
-- A tab is its columns, its rows, what its box takes, and its buttons.
--   a column   { title, width (nil: takes the rest), function(row) -> text, colour }
--   a button   { title, width, function(row) -> message, function(row) -> whether it can be pressed }
--              row is the selected one, or nil; without the last function a button needs a row.
--   crafter    only alchemists see the tab (or, on a button, the button)
--   help       what the tab is for and what to do on it, shown under the tabs
--   icons      rows have an item: its icon goes before the first column
--   views      { { key, title, empty }, ... }: the tab shows one of these at a time, chosen by
--              buttons at the foot; rows(view) is told which. Or a function giving that, or nil
--              when the tab has only the one view for this character.
-- A column may put a button on each row: action(row) -> its label (nil: none), run(row) -> message.

local function matsCell(a)
  if not a.isShort then
    if next(a.received) or a.openUnits > 0 then return "all in", GREEN end
    return "", GREY
  end
  -- Sent and waiting in your mailbox isn't short, only not collected yet.
  local there, rest = ns.Capture.Cover(a.who, a.short)
  if next(there) and not next(rest) then return "in your mailbox", AMBER end
  local _, kinds = ns.Catalog.List(rest)
  return kinds == 1 and (ns.Catalog.List(rest)) or (kinds .. " kinds short"), RED
end

local function statusCell(o)
  local text = ns.Orders.StatusText(o)
  -- Yours, and all collected, though the alchemist's copy hasn't said it's sent yet.
  if ns.Orders.Active(o) and ns.Orders.AllGot(o) then return "received", GREEN end
  -- One you're making, whose mats have come and sit in your mailbox.
  if ns.Orders.Working(o) then
    local there, rest = ns.Capture.Cover(o.who, ns.Orders.Short(o, ns.Me()))
    if next(there) and not next(rest) then return "mats in your mailbox", AMBER end
  end
  if o.status == "claimed" and next(ns.Orders.Short(o)) then
    -- Yours, with everything still owed already posted: it only waits to be collected.
    for _, crafter in ipairs(ns.Orders.Crafters(o)) do
      if next((ns.Orders.ToSend(o, crafter))) then return text, RED end
    end
    return "mats in the mail", AMBER
  end
  if o.status == "claimed" then return text, GREEN end
  return text, o.status == "open" and WHITE or GREY
end

local function alchemists(o)
  return table.concat(ns.Orders.Crafters(o), ", ")
end

-- What the raider has still to mail, and to whom when there's more than one alchemist.
local function toMail(o)
  local crafters = ns.Orders.Crafters(o)
  if not ns.Orders.Active(o) or #crafters == 0 then return "" end
  local parts, posted = {}, false
  for _, crafter in ipairs(crafters) do
    local toSend, inMail = ns.Orders.ToSend(o, crafter)
    local text, n = ns.Catalog.List(toSend, 3)
    if n > 0 then parts[#parts + 1] = (#crafters > 1 and (crafter .. ": ") or "") .. text end
    if next(inMail) then posted = true end
  end
  if #parts == 0 then
    if posted then return "nothing more: the rest is in the mail", AMBER end
    return "nothing more", GREEN
  end
  return table.concat(parts, "; "), RED
end

local function placed(o)
  return ns.Ago(ns.Now() - o.at), GREY
end

local function working(o)
  return ns.Orders.Working(o)
end

-- Picks up an item of an order, or all you can make of it; and puts back. Each returns what to say.
local function pickUp(o, item)
  local ok, why = ns.Orders.Claim(o.id, item)
  if not ok then return "Not picked up: " .. why end
  local mats, n = ns.Catalog.List(ns.Orders.Short(ok, ns.Me()))
  return n > 0 and (o.who .. " is being told to mail you: " .. mats .. ".") or (o.who .. "'s mats are already with you.")
end

local function putBack(o, item)
  local ok, why = ns.Orders.Release(o.id, item)
  return ok and "Back on the board." or ("Not put back: " .. why)
end

local RANK = { open = 1, claimed = 2, done = 3, cancelled = 4 }
local function byStatus(orders)
  table.sort(orders, function(a, b)
    if RANK[a.status] ~= RANK[b.status] then return RANK[a.status] < RANK[b.status] end
    if a.at ~= b.at then return a.at < b.at end
    return a.id < b.id
  end)
  return orders
end

local SCALES = { 0.9, 1, 1.1, 1.25 } -- the window's sizes, as Settings steps through them

local BOOKS = "in <name> <n> <item>     out <name> <n> <item>     gold <name> <amount>"

-- Goes to where a to-do is dealt with, with its order opened.
local function goTo(t)
  if t.kind == "craft" then state.views.craft = "orders" end
  selectTab(t.tab)
  if t.order then
    state.selected = t.order
    Window.Refresh()
    reveal(t.order, ORDER_LINES + 2) -- on a long board it may be far down
    Window.Refresh()
  end
end

local TABS = {
  {
    key = "todo",
    title = function()
      local n = ns.Todo.Count()
      return n > 0 and string.format("To do (%d)", n) or "To do"
    end,
    help = "What's waiting on you. Click a line to go to it.",
    empty = "Nothing waiting on you.",
    columns = {
      { "To do", nil, function(t) return t.text, t.wait and GREY or WHITE end },
      { "", 80, function() return "" end,
        action = function(t) return t.kind == "collect" and "Got it" or "Open" end,
        run = function(t)
          if t.kind ~= "collect" then return goTo(t) end
          ns.Todo.GotIt(t.order)
          return "Noted: you have it."
        end },
    },
    rows = function() return (ns.Todo.List()) end,
    click = function(t) goTo(t) end,
  },
  {
    key = "menu", title = "Menu", filter = true, side = true, detail = "menu", icons = true,
    help = "1. Click a consumable    2. Add to basket    3. Place order",
    placeholder = "Search the menu",
    empty = "Nothing on the menu yet. An alchemist's recipes appear here once they log in with Alembic.",
    columns = {
      { "Consumable", nil, function(m) return m.name end },
      { "Made by", 150, function(m) return table.concat(m.crafters, ", "), GREY end },
      { "In basket", 70, function(m) return num(state.basket[m.item]), GREEN end },
    },
    rows = function()
      local wanted = {}
      for w in state.filter:lower():gmatch("%S+") do wanted[#wanted + 1] = w end
      local out = {}
      local class = ns.Setting("classOnly") and classSet() or nil
      for _, m in ipairs(ns.Orders.Menu()) do
        local name, all = m.name:lower(), not class or class[m.item] == true
        for _, w in ipairs(wanted) do
          if not name:find(w, 1, true) then all = false end
        end
        if all then out[#out + 1] = m end
      end
      return out
    end,
    -- Click opens a consumable: what it is, what it takes, and how many you want. Again shuts it.
    click = function(m)
      expand(state.expanded ~= m.item and m.item or nil)
    end,
    status = function()
      if ns.Setting("classOnly") and classSet() then return "Showing your class's consumables." end
      return "Click a consumable to see what it is and choose how many."
    end,
    buttons = {
      { "Place order", 110, function()
        local order, why = ns.Orders.Place(state.basket)
        if not order then return "Not ordered: " .. why end
        state.basket = {}
        state.tourPlaced = true
        expand(nil)
        return "Ordered. My orders will show who to mail the mats to."
      end, function() return next(state.basket) ~= nil end },
      { "Empty basket", 110, function()
        state.basket = {}
        expand(nil)
      end, function() return next(state.basket) ~= nil end },
      -- Only once the class has consumables listed for it.
      { function() return ns.Setting("classOnly") and "Show everything" or "For my class" end, 120, function()
        ns.SetSetting("classOnly", not ns.Setting("classOnly"))
        state.offset = 0
        expand(nil)
      end, function() return true end, show = function() return classSet() ~= nil end },
    },
  },
  {
    key = "orders", title = "My orders", detail = "order",
    help = "Mail the mats listed to your alchemist. Your consumables come back by mail.",
    empty = "You haven't ordered anything. Pick what you want on the Menu.",
    columns = {
      { "Order", nil, function(o) return ns.Orders.ItemsText(o, 3) end },
      { "Status", 160, statusCell },
      { "Alchemist", 110, alchemists },
      { "Mats to mail", 250, toMail },
      -- Asks twice: it can't be undone.
      { "", 70, function() return "" end,
        action = function(o)
          if ns.Orders.Active(o) then return state.confirm == o.id and "Sure?" or "Cancel" end
        end,
        run = function(o)
          if state.confirm ~= o.id then
            state.confirm = o.id
            return "Press again to cancel this order."
          end
          state.confirm = nil
          local ok, why = ns.Orders.Cancel(o.id)
          return ok and "Cancelled." or ("Not cancelled: " .. why)
        end },
    },
    status = function() return "Click an order to see who is making what, and what to mail to whom." end,
    rows = function()
      return byStatus(ns.Orders.List(function(o) return ns.IsMine(o.who) end))
    end,
    buttons = {
      { "Cancel order", 110, function(o)
        local ok, why = ns.Orders.Cancel(o.id)
        return ok and "Cancelled." or ("Not cancelled: " .. why)
      end, function(o) return o ~= nil and ns.Orders.Active(o) end },
    },
  },
  {
    key = "board", title = "Board", detail = "order",
    help = function()
      return ns.Orders.IsCrafter()
        and "Click an order, then pick up what you'll make."
        or "Every open order in the guild."
    end,
    empty = "The board is clear: nothing waiting, nothing being made.",
    columns = {
      { "Raider", 120, function(o) return o.who end },
      { "Order", nil, function(o) return ns.Orders.ItemsText(o, 3) end },
      { "Status", 160, statusCell },
      { "Alchemist", 130, alchemists },
      { "Placed", 70, placed },
    },
    status = function()
      return ns.Orders.IsCrafter() and "Click an order to open it and pick up the items you'll make." or "Click an order to see who is making what."
    end,
    rows = function()
      return byStatus(ns.Orders.List(function(o) return o.status == "open" or o.status == "claimed" end))
    end,
    buttons = {
      -- Whole orders at a time; the opened order has a button for each item.
      { "Pick up all", 90, function(o) return pickUp(o) end, function(o) return ns.Orders.CanClaim(o) end, crafter = true },
      { "Put back", 80, function(o) return putBack(o) end, working, crafter = true },
      { "Mats OK", 80, function(o)
        ns.Ledger.Waive(o)
        return "Counted " .. o.who .. "'s missing mats as received."
      end, function(o) return working(o) and next(ns.Orders.Short(o, ns.Me())) ~= nil end, crafter = true },
      { "Delivered", 90, function(o)
        ns.Ledger.Delivered(o)
        return "Marked " .. o.who .. "'s order as handed over."
      end, working, crafter = true },
    },
  },
  {
    key = "craft", title = "Craft", crafter = true, icons = true,
    help = "What to make. Craft next makes the next one you have mats for.",
    views = {
      { "orders", "Orders", "No orders to make." },
      { "mine", "For myself", "Your kit is stocked. My kit sets what you keep." },
    },
    columns = {
      { "Consumable", nil, function(c) return c.name end },
      { "For", 170, function(c) return c.whom and table.concat(c.whom, ", ") or "your kit", GREY end },
      { "Wanted", 70, function(c) return num(c.want) end },
      { "Have", 60, function(c) return num(c.have) end },
      { "To make", 70, function(c) return num(c.make), c.make > 0 and WHITE or GREY end },
      -- How many of the casts your mats cover; in amber, how many they would with what's in
      -- your mailbox and on your banks fetched.
      { "Mats for", 110, function(c)
        if c.make == 0 then return "" end
        if c.canMake >= c.crafts then return tostring(c.canMake), GREEN end
        if c.canFetch > c.canMake then return string.format("%d (%d if fetched)", c.canMake, c.canFetch), AMBER end
        return tostring(c.canMake), RED
      end },
    },
    rows = function(view) return ns.Plan.View(view) end,
    status = function()
      for _, c in ipairs(state.rows) do
        if c.make > 0 and c.canMake > 0 then
          return "Craft next makes one consumable's whole count a press: the game allows no more. Select a row to choose which."
        end
      end
      return "Nothing here you have the mats on you for."
    end,
    buttons = {
      -- The selected row, or without one the first on show you have the mats for.
      { "Craft next", 100, function(c)
        if not c then
          for _, row in ipairs(state.rows) do
            if row.make > 0 and row.canMake > 0 then c = row break end
          end
        end
        local ok, message = ns.Plan.Craft(c)
        return (ok and "Now " or "Not started: ") .. message .. "."
      end, function(c)
        if c then return c.make > 0 and c.canMake > 0 end
        for _, row in ipairs(state.rows) do
          if row.make > 0 and row.canMake > 0 then return true end
        end
        return false
      end },
    },
    shop = true,
  },
  {
    key = "mats", title = "Mats", crafter = true, icons = true,
    help = "The mats your crafts need, and what's missing.",
    empty = "No mats needed.",
    columns = {
      { "Reagent", nil, function(m) return m.name .. (m.buy and "  (to buy)" or "") end },
      { "Need", 70, function(m) return num(m.need) end },
      { "Have", 70, function(m) return num(m.have) end },
      { "Elsewhere", 70, function(m) return num(m.away), AMBER end },
      { "Missing", 70, function(m) return num(m.missing), RED end },
      { "Cost", 90, function(m) return m.missing > 0 and ns.Money(m.cost) or "" end },
      { "From", 70, function(m) return m.missing > 0 and (m.vendor and "vendor" or "auction") or "", GREY end },
    },
    rows = function()
      local _, mats, buys = ns.Plan.Build()
      local out = {}
      for _, m in ipairs(mats) do out[#out + 1] = m end
      for _, m in ipairs(buys) do out[#out + 1] = m end
      for _, m in ipairs(out) do m.key = m.item end
      return out
    end,
    status = function()
      if not next(ns.Db().banks) then return "Mats on a bank alt? /alem bank <name> counts what it holds, mailbox and all." end
    end,
    shop = true,
  },
  {
    key = "stock", title = "Stock", crafter = true, filter = true, icons = true,
    help = "What you and your banks hold.",
    placeholder = "Search your stock",
    empty = "You hold nothing alchemy uses or makes.",
    columns = {
      { "Item", nil, function(s) return s.name end },
      { "Kind", 90, function(s) return s.made and "consumable" or "material", GREY end },
      { "On you", 70, function(s) return num(s.here) end },
      { "Elsewhere", 70, function(s) return num(s.away), AMBER end },
      { "Total", 70, function(s) return num(s.have) end },
      -- For orders you picked up and your kit: consumables to hand over or keep, mats to make them.
      { "Needed", 70, function(s)
        if s.need == 0 then return "" end
        return num(s.need), s.need > s.have and RED or GREEN
      end },
      { "Worth", 90, function(s) return s.worth and ns.Money(s.worth) or "", GREY end },
    },
    rows = function()
      local crafts, mats, buys = ns.Plan.Build()
      local need = {}
      for _, c in ipairs(crafts) do need[c.item] = c.raiders + c.mine end
      for _, m in ipairs(mats) do need[m.item] = (need[m.item] or 0) + m.need end
      for _, m in ipairs(buys) do need[m.item] = (need[m.item] or 0) + m.need end
      local wanted = {}
      for w in state.filter:lower():gmatch("%S+") do wanted[#wanted + 1] = w end
      local out = {}
      for item, kind in pairs(ns.Catalog.StockItems()) do
        local here = ns.Catalog.HaveHere(item)
        local away, where = ns.Catalog.Elsewhere(item)
        local name, all = ns.Catalog.ItemName(item), true
        for _, w in ipairs(wanted) do
          if not name:lower():find(w, 1, true) then all = false end
        end
        if here + away > 0 and all then
          local price = ns.Catalog.Price(item)
          out[#out + 1] = {
            key = item, item = item, name = name, made = kind == "made", here = here, away = away, where = where,
            have = here + away, need = need[item] or 0, worth = price and price * (here + away),
          }
        end
      end
      table.sort(out, function(a, b)
        if a.made ~= b.made then return a.made end
        return a.name < b.name
      end)
      return out
    end,
    status = function()
      local worth, unpriced = 0, 0
      for _, s in ipairs(state.rows) do
        if s.worth then worth = worth + s.worth else unpriced = unpriced + 1 end
      end
      local banks = next(ns.Db().banks) and "" or "  /alem bank <name> adds a bank alt's."
      return string.format("%d kinds, worth about %s%s.%s", #state.rows, ns.Money(worth), unpriced > 0 and " and some unpriced" or "", banks)
    end,
  },
  {
    -- For a character you named as a bank: what it holds that your alchemists are short of.
    key = "send", title = "Send", show = function() return ns.Db().banks[ns.Me()] == true end, icons = true,
    help = "Mats your alchemists are short of. Post them the last column.",
    empty = "Nothing you hold is needed by your alchemists right now.",
    columns = {
      { "Item", nil, function(s) return s.name end },
      { "For", 130, function(s) return s.who, GREY end },
      { "They're short", 90, function(s) return num(s.short), RED end },
      { "In their mail", 90, function(s) return num(s.posted), AMBER end },
      { "You hold", 70, function(s) return num(s.here) end },
      { "Post them", 80, function(s) return num(s.send), GREEN end },
    },
    rows = function() return ns.Catalog.ToSend() end,
    status = function()
      local row = state.rows[1]
      return row and string.format("What %s needed %s. Post the last column; it updates as you send.", row.who, ns.Ago(ns.Now() - row.at)) or nil
    end,
  },
  {
    key = "kit", title = "My kit", crafter = true, icons = true,
    help = "What you use each raid. It's added to your crafting.",
    placeholder = "<n> <item> a raid     e.g.  2 flask of supreme power     (0 <item> removes it)",
    empty = "Your own consumables: type what you use a raid below, e.g.  2 flask of supreme power",
    columns = {
      { "Consumable", nil, function(k) return k.name end },
      { "A raid", 70, function(k) return num(k.perRaid) end },
      { "Target", 70, function(k) return num(k.target) end },
      { "Have", 70, function(k) return k.have > 0 and tostring(k.have) or "0" end },
      { "Short", 70, function(k) return num(k.short), RED end },
    },
    rows = function()
      local out = ns.Plan.Kit()
      for _, k in ipairs(out) do k.key = k.item end
      return out
    end,
    buttons = {
      { "Remove", 80, function(k)
        ns.Plan.SetKit(k.item, 0)
        return "off your kit: " .. k.name
      end },
    },
    raids = true,
  },
  {
    key = "accounts", title = "Accounts", crafter = true,
    help = "Each raider's deliveries, mats and coin.",
    placeholder = BOOKS,
    empty = "Nobody in your books yet. Pick an order up on the Board: mail and trades with whoever placed it are recorded.",
    columns = {
      { "Raider", nil, function(a) return a.who end },
      { "To deliver", 70, function(a) return num(a.openUnits) end },
      { "Ready", 50, function(a) return num(a.ready), GREEN end },
      { "Mats", 190, matsCell },
      { "Short worth", 90, function(a)
        if not a.isShort then return "" end
        return ns.Money(a.shortValue) .. (a.unpriced > 0 and "+" or "")
      end },
      { "Paid", 80, function(a) return a.gold ~= 0 and ns.Money(a.gold) or "" end },
      { "Owes", 80, function(a)
        if math.abs(a.balance) < 1 then return "" end
        return ns.Money(a.balance), a.balance > 0 and RED or GREEN
      end },
      { "Last", 70, function(a) return ns.Ago(ns.Now() - (a.lastAt or 0)), GREY end },
    },
    rows = function()
      local ready = {}
      for _, r in ipairs(ns.Ledger.Open()) do ready[r.who] = (ready[r.who] or 0) + r.ready end
      local out = ns.Ledger.List()
      for _, a in ipairs(out) do a.ready, a.key = ready[a.who] or 0, a.who end
      table.sort(out, function(a, b)
        local aBusy, bBusy = a.openUnits > 0 or a.isShort, b.openUnits > 0 or b.isShort
        if aBusy ~= bBusy then return aBusy end
        return a.who < b.who
      end)
      return out
    end,
    buttons = {
      -- Wipes a raider's entries: asks twice, since it can't be undone.
      { "Forget", 80, function(a)
        if state.forgetting ~= a.who then
          state.forgetting = a.who
          local n = 0
          for _, e in ipairs(ns.Db().log) do
            if ns.Main(e.who) == a.who then n = n + 1 end
          end
          return string.format("Press Forget again to wipe %s from your books: %d entries. It can't be undone.", a.who, n)
        end
        state.forgetting = nil
        ns.Db().tracked[a.who] = nil
        return string.format("forgot %s: %d entries", a.who, ns.Ledger.Forget(a.who))
      end, keep = true },
    },
  },
  {
    -- An alchemist's books, and for everyone the diary of their own orders: what went to and
    -- came from the alchemists making them. Someone who only orders sees just the diary.
    key = "log", title = "Log",
    help = "Everything recorded, newest first.",
    views = function()
      if not ns.Orders.IsCrafter() then return nil end
      return {
        { "books", "My books", "Nothing recorded yet." },
        { "mine", "My orders", "Nothing recorded yet. What you send an alchemist making your order, and what you collect from them, is listed here." },
      }
    end,
    placeholder = function()
      return ns.Orders.IsCrafter() and state.views.log ~= "mine" and BOOKS or nil
    end,
    empty = "Nothing recorded yet. What you send an alchemist making your order, and what you collect from them, is listed here.",
    columns = {
      { "When", 80, function(e) return ns.Ago(ns.Now() - e.at), GREY end },
      { "With", 140, function(e)
        local main = ns.Main(e.who)
        return main ~= e.who and (e.who .. " (" .. main .. ")") or e.who
      end },
      { "What", nil, function(e)
        if e.k == "gold" then return (e.n >= 0 and "paid you " or "you paid ") .. ns.Money(math.abs(e.n)) end
        local name = ns.Catalog.ItemName(e.item)
        if e.k == "in" then return string.format("sent you %d %s", e.n, name), GREEN end
        return string.format("you sent %d %s", e.n, name)
      end },
      { "By", 70, function(e) return e.via or "", GREY end },
    },
    rows = function(view)
      local log, out = view == "books" and ns.Db().log or ns.Db().diary, {}
      for i = #log, 1, -1 do
        out[#out + 1] = log[i]
      end
      return out
    end,
    buttons = {
      { "Delete entry", 110, function(e)
        ns.Ledger.Remove(e.id)
        return "deleted"
      end },
    },
  },
  {
    -- What the slash commands set, for those who'd rather click: /alem help lists the same.
    key = "settings", title = "Settings",
    help = "The button on each line changes it.",
    placeholder = function()
      return ns.Orders.IsCrafter() and "bank <name>     alias <alt> = <main>     track <name>" or nil
    end,
    empty = "",
    columns = {
      { "Setting", 150, function(r) return r.label end },
      { "Now", 200, function(r) return r.value, r.colour end },
      { "", nil, function(r) return r.note, GREY end },
      { "", 80, function() return "" end, action = function(r) return r.act end, run = function(r) return r.run() end },
    },
    rows = function()
      local out = {}
      local function row(key, label, value, note, more)
        local r = more or {}
        r.key, r.label, r.value, r.note = key, label, value, note
        out[#out + 1] = r
      end
      -- A setting that is on or off, and what to say when it's changed.
      local function onOff(key, label, note, said, get, set)
        get = get or function() return ns.Setting(key) end
        set = set or function(on) ns.SetSetting(key, on) end
        local on = get() and true or false
        row(key, label, on and "on" or "off", note, {
          colour = on and GREEN or GREY, act = on and "Turn off" or "Turn on",
          run = function()
            set(not on)
            return said .. " " .. (on and "off" or "on")
          end,
        })
      end
      onOff("toasts", "On-screen notices", "news of your orders, on screen", "on-screen notices")
      onOff("remind", "Reminders every 4 hours", "of mats you owe; you're always reminded at login", "4-hourly reminders")
      onOff("announce", "Chat lines", "news of orders, and each mail or trade recorded", "chat lines")
      onOff("minimap", "Minimap button", "click it to open Alembic; drag it round the minimap", "minimap button", ns.Minimap.IsShown, ns.Minimap.SetShown)
      local scale = ns.Setting("scale")
      row("scale", "Window size", string.format("%d%%", math.floor(scale * 100 + 0.5)), "", {
        act = "Change",
        run = function()
          local nextScale = SCALES[1]
          for i, v in ipairs(SCALES) do
            if math.abs(v - scale) < 0.01 then nextScale = SCALES[i % #SCALES + 1] end
          end
          ns.SetSetting("scale", nextScale)
          return string.format("window size %d%%", math.floor(nextScale * 100 + 0.5))
        end,
      })
      row("tour", "Walkthrough", ns.Setting("toured") and "seen" or "not seen", "how to order, step by step", {
        act = "Start", run = function() return Window.StartTour() end,
      })
      local names = ns.Orders.CrafterList()
      row("crafters", "Guild's crafters", names and table.concat(names, ", ") or "every alchemist",
        names and "marked in the guild notes" or "none named. To name one, write \"alchemist\" in their guild note")
      row("version", "Version", ns.Comm.Version() or "from source", "you're told in chat when a guildmate has a newer one")
      if ns.Orders.IsCrafter() then
        local function list(kind, label, map, note, remove)
          local sorted = {}
          for name in pairs(map) do sorted[#sorted + 1] = name end
          table.sort(sorted)
          for _, name in ipairs(sorted) do
            row(kind .. "." .. name, label, name, note(name, map[name]), { act = "Remove", run = function() return remove(name) end })
          end
        end
        list("bank", "Bank", ns.Db().banks, function(name)
          local stock = ns.Db().stock[name]
          return stock and ("counts as your stock, as of " .. ns.Ago(ns.Now() - stock.at)) or "not seen with Alembic yet"
        end, function(name) return select(2, ns.Commands.Bank(name)) end)
        list("alias", "Alt", ns.Db().alias, function(_, main) return "mail and orders count as " .. main .. "'s" end,
          function(name) return select(2, ns.Commands.Alias(name)) end)
        list("track", "Tracked", ns.Db().tracked, function() return "a ledger kept without an order" end, function(name)
          ns.Db().tracked[name] = nil
          ns.Changed()
          return "no longer keeping a ledger for " .. name
        end)
      end
      return out
    end,
    buttons = {
      { "Sync now", 90, function()
        return select(2, ns.Commands.Sync()) .. " for anything your board is missing"
      end, function() return true end },
    },
  },
}
Window.TABS = TABS

local function visible(t)
  if t.show then return t.show() end
  return not t.crafter or ns.Orders.IsCrafter()
end

local function tab()
  for _, t in ipairs(TABS) do
    if t.key == state.tab and visible(t) then return t end
  end
  return TABS[1]
end

-- What a row is selected by. Log entries and requests have an id; nothing is written onto a log
-- entry, since those are saved.
local function keyOf(row)
  return row.key or row.id
end

local function selected()
  for _, row in ipairs(state.rows) do
    if keyOf(row) == state.selected then return row end
  end
end

-- Tooltips ------------------------------------------------------------------------------------

local function itemLines(title, items, r, g, b)
  local text, n = ns.Catalog.List(items)
  if n > 0 then GameTooltip:AddLine(title .. ": " .. text, r, g, b, true) end
end

local function showTooltip(self, row)
  local t = tab()
  GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
  if row.items and row.status then -- an order
    GameTooltip:AddLine(row.who .. "'s order", 1, 1, 1)
    itemLines("Ordered", row.items, 1, 0.82, 0)
    itemLines("Mats in all", ns.Orders.Mats(row), 0.8, 0.8, 0.8)
    itemLines("Handed over", row.sent, 0.4, 0.9, 0.4)
    if ns.Orders.Active(row) then
      for _, crafter in ipairs(ns.Orders.Crafters(row)) do
        local short = ns.Orders.Short(row, crafter)
        local toSend, inMail = ns.Orders.ToSend(row, crafter)
        itemLines("Still to mail " .. crafter, toSend, 1, 0.45, 0.4)
        itemLines("In the mail to " .. crafter, inMail, 1, 0.8, 0.3)
        if not next(short) then GameTooltip:AddLine(crafter .. " has all the mats.", 0.4, 0.9, 0.4) end
      end
      if next(ns.Orders.ItemsOf(row, nil)) then
        GameTooltip:AddLine("Hold the mats for what nobody has picked up yet.", 0.6, 0.6, 0.6, true)
      end
    end
  elseif t.key == "accounts" then
    GameTooltip:AddLine(row.who, 1, 1, 1)
    local open = {}
    for _, r in ipairs(row.open) do open[r.item] = (open[r.item] or 0) + r.left end
    itemLines("To deliver", open, 1, 0.82, 0)
    itemLines("Delivered", row.delivered, 0.8, 0.8, 0.8)
    itemLines("Sent you, in all", row.received, 0.8, 0.8, 0.8)
    itemLines("Still to send", row.short, 1, 0.45, 0.4)
    itemLines("Spare, held for them", row.spare, 0.4, 0.9, 0.4)
    if row.gold ~= 0 then GameTooltip:AddLine((row.gold > 0 and "Paid you " or "You paid ") .. ns.Money(math.abs(row.gold)), 0.8, 0.8, 0.8) end
    local alts = {}
    for alt, main in pairs(ns.Db().alias) do
      if main == row.who then alts[#alts + 1] = alt end
    end
    table.sort(alts)
    if #alts > 0 then GameTooltip:AddLine("Alts: " .. table.concat(alts, ", "), 0.6, 0.6, 0.6, true) end
  elseif t.key == "mats" or t.key == "stock" then
    GameTooltip:AddLine(row.name, 1, 1, 1)
    GameTooltip:AddDoubleLine("On this character", tostring((row.have or 0) - (row.away or 0)), 0.8, 0.8, 0.8, 1, 1, 1)
    for _, w in ipairs(row.where or {}) do
      GameTooltip:AddDoubleLine(w.label .. (w.at and w.at > 0 and (", as of " .. ns.Ago(ns.Now() - w.at)) or ""), tostring(w.n), 0.8, 0.8, 0.8, 1, 1, 1)
    end
  elseif t.key == "menu" or t.key == "craft" or t.key == "kit" then
    GameTooltip:AddLine(ns.Catalog.ItemName(row.item), 1, 1, 1)
    local recipe = ns.Catalog.Making(row.item)
    if recipe then
      local units = row.make or row.short or state.basket[row.item] or 0
      for _, reagent in ipairs(recipe.reagents) do
        local each = reagent.qty / recipe.qty
        GameTooltip:AddDoubleLine(ns.Catalog.ItemName(reagent.id),
          units > 0 and string.format("%s each, %s in all", num(each), num(each * units)) or (num(each) .. " each"), 0.8, 0.8, 0.8, 1, 1, 1)
        -- On the Craft tab: what of it is to hand, and what could be fetched from where.
        if t.key == "craft" and units > 0 then
          local away, where = ns.Catalog.Elsewhere(reagent.id)
          GameTooltip:AddDoubleLine("    on you", tostring(ns.Catalog.HaveHere(reagent.id)), 0.6, 0.6, 0.6, 0.6, 0.6, 0.6)
          for _, w in ipairs(away > 0 and where or {}) do
            GameTooltip:AddDoubleLine("    " .. w.label, tostring(w.n), 1, 0.8, 0.3, 1, 0.8, 0.3)
          end
        end
      end
    else
      GameTooltip:AddLine("No alchemy recipe makes this: it's bought.", 0.6, 0.6, 0.6, true)
    end
  else
    GameTooltip:Hide()
    return
  end
  GameTooltip:Show()
end

-- Drawing -------------------------------------------------------------------------------------

local function itemIcon(item)
  if C_Item and C_Item.GetItemIconByID then
    local ok, icon = pcall(C_Item.GetItemIconByID, item)
    if ok and icon then return icon end
  end
  return GetItemIcon and GetItemIcon(item) or QUESTION
end

-- An item's name in its quality colour, when the client knows it.
local function itemName(item)
  local name = ns.Catalog.ItemName(item)
  local quality = C_Item and C_Item.GetItemQualityByID and C_Item.GetItemQualityByID(item)
  local colour = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
  if colour and colour.hex then return colour.hex .. name .. "|r" end
  return name
end

local function showItemTooltip(self)
  if not self.item then return end
  GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
  GameTooltip:SetItemByID(self.item)
  GameTooltip:Show()
end

-- What some mats cost to buy today, as text: nil when no price is known, "+" when only some are.
local function matsCost(mats)
  local total, unpriced = 0, 0
  for id, n in pairs(mats) do
    local price = ns.Catalog.Price(id)
    if price then total = total + price * math.ceil(n - 1e-6) else unpriced = unpriced + 1 end
  end
  if total <= 0 then return nil end
  return ns.Money(total) .. (unpriced > 0 and "+" or "")
end

-- The consumable opened on the menu ---------------------------------------------------------------

local function typedQty()
  local n = tonumber(frame.detail.qty:GetText() or "")
  if not n then return 0 end
  return math.max(0, math.min(MOST, math.floor(n)))
end

-- The parts of the opened consumable that follow the quantity typed.
local function detailNumbers()
  local d = frame.detail
  if not d.item then return end
  local n, inBasket = typedQty(), state.basket[d.item]
  local units = math.max(1, n)
  local mats = ns.Catalog.Reagents(d.item, units)
  local text, kinds = ns.Catalog.List(mats)
  local cost = matsCost(mats)
  d.mats:SetText(string.format("Mats for %d:  %s%s", units, kinds > 0 and text or "none to send",
    cost and ("   |cff999999about " .. cost .. " to buy|r") or ""))
  d.add:SetText(inBasket and "Update basket" or "Add to basket")
  d.add:SetEnabled(n >= 1 and n ~= inBasket)
  d.remove:SetShown(inBasket ~= nil)
end

local function showDetail(m, y)
  local d = frame.detail
  d:ClearAllPoints()
  d:SetPoint("TOPLEFT", frame.list, "TOPLEFT", 0, -y)
  d:SetPoint("TOPRIGHT", frame.list, "TOPRIGHT", 0, -y)
  if d.item ~= m.item then -- newly opened: what's typed is left alone while it stays open
    local item = m.item
    d.item, d.iconButton.item = item, item
    d.icon:SetTexture(itemIcon(item))
    d.name:SetText(itemName(item))
    local effect = ns.Catalog.Effect(item)
    d.effect:SetText(effect or "")
    if not effect then -- the client may not have its text to hand the first time it's asked
      C_Timer.After(0.6, function()
        if d.item == item then d.effect:SetText(ns.Catalog.Effect(item) or "") end
      end)
    end
    d.qty:SetText(tostring(state.basket[item] or 1))
  end
  d.makers:SetText("Made by " .. table.concat(m.crafters, ", "))
  detailNumbers()
  d:Show()
  if state.focusQty then
    state.focusQty = nil
    d.qty:SetFocus()
    d.qty:HighlightText()
  end
end

-- The order opened on a board -------------------------------------------------------------------------

-- An opened order as lines: each item with who's making it, then what to mail each alchemist.
--   { item, left, right, colour, action ("Pick up" | "Put back"; alchemists only) }
local function orderLines(o)
  local lines, items, me = {}, {}, ns.Me()
  local active, crafter = ns.Orders.Active(o), ns.Orders.IsCrafter()
  for item, n in pairs(o.items) do items[#items + 1] = { item = item, n = n, name = ns.Catalog.ItemName(item) } end
  table.sort(items, function(a, b) return a.name < b.name end)
  local show = #items > ORDER_ITEMS and ORDER_ITEMS - 1 or #items
  for i = 1, show do
    local it = items[i]
    local maker, sent, got = o.makers[it.item], o.sent[it.item] or 0, ns.Orders.Got(o, it.item)
    local line = { item = it.item, left = it.n .. " " .. it.name }
    if sent >= it.n then
      line.right, line.colour = "sent by " .. (maker == me and "you" or maker or "?"), GREEN
    elseif got >= it.n then
      line.right, line.colour = "received from " .. (maker or "?"), GREEN
    elseif maker then
      line.right = (maker == me and "you" or maker)
        .. (got > sent and string.format(", %d received", got) or sent > 0 and string.format(", %d sent", sent) or "")
      line.colour = WHITE
      if active and crafter and maker == me then line.action = "Put back" end
    else
      line.right, line.colour = active and "not picked up" or "", GREY
      if ns.Orders.CanClaim(o, it.item) then line.action = "Pick up" end
    end
    lines[#lines + 1] = line
  end
  if #items > show then
    lines[#lines + 1] = { left = string.format("and %d more: the buttons below take the whole order", #items - show), colour = GREY }
  end
  if not active then return lines end
  for _, name in ipairs(ns.Orders.Crafters(o)) do
    if #lines >= ORDER_LINES then break end
    local unfinished = false
    for item, n in pairs(ns.Orders.ItemsOf(o, name)) do
      if (o.sent[item] or 0) < n then unfinished = true end
    end
    if unfinished then
      local toSend, inMail = ns.Orders.ToSend(o, name)
      local text, n = ns.Catalog.List(toSend)
      local posted, some = ns.Catalog.List(inMail)
      -- Yours to make: what's come and waits in your mailbox isn't still to mail.
      local there = {}
      if name == me then
        there, toSend = ns.Capture.Cover(o.who, ns.Orders.Short(o, me))
        text, n = ns.Catalog.List(toSend)
        posted, some = "", 0
      end
      if n > 0 then
        lines[#lines + 1] = { left = (name == me and (o.who .. " has still to mail you: ") or ("Still to mail " .. name .. ": ")) .. text, colour = RED }
      end
      if next(there) and #lines < ORDER_LINES then
        lines[#lines + 1] = { left = "In your mailbox, to collect: " .. (ns.Catalog.List(there)), colour = AMBER }
      end
      if some > 0 and #lines < ORDER_LINES then
        lines[#lines + 1] = { left = "In the mail to " .. name .. ", until they collect it: " .. posted, colour = AMBER }
      end
      if n == 0 and some == 0 and not next(there) then
        lines[#lines + 1] = { left = (name == me and "You have" or (name .. " has")) .. " all the mats.", colour = GREEN }
      end
    end
  end
  if next(ns.Orders.ItemsOf(o, nil)) and #lines < ORDER_LINES and ns.IsMine(o.who) then
    lines[#lines + 1] = { left = "Hold the mats for what nobody has picked up yet.", colour = GREY }
  end
  return lines
end

-- How many rows of the list an opened row takes below itself.
local function detailRows(t, row)
  if t.detail == "menu" then return DETAIL_ROWS end
  return #orderLines(row) + 2
end

local function showOrder(o, y)
  local d = frame.order
  local lines = orderLines(o)
  d.data = o
  d:ClearAllPoints()
  d:SetPoint("TOPLEFT", frame.list, "TOPLEFT", 0, -y)
  d:SetPoint("TOPRIGHT", frame.list, "TOPRIGHT", 0, -y)
  d:SetHeight((#lines + 2) * ROW)
  d.title:SetText(string.format("%s's order, placed %s%s", o.who, ns.Ago(ns.Now() - o.at), o.note and (':  "' .. o.note .. '"') or ""))
  for i, l in ipairs(d.lines) do
    local line = lines[i]
    l.item = line and line.item
    if line then
      local colour = line.colour or WHITE
      l.icon:SetShown(line.item ~= nil)
      if line.item then l.icon:SetTexture(itemIcon(line.item)) end
      l.left:SetText(line.left)
      l.left:ClearAllPoints()
      l.left:SetPoint("LEFT", l, "LEFT", line.item and 22 or 0, 0)
      l.left:SetPoint("RIGHT", l, "RIGHT", line.item and -292 or -4, 0)
      l.right:SetText(line.right or "")
      l.right:SetTextColor(colour[1], colour[2], colour[3])
      if line.item then l.left:SetTextColor(1, 1, 1) else l.left:SetTextColor(colour[1], colour[2], colour[3]) end
      l.act:SetShown(line.action ~= nil)
      l.act:SetText(line.action or "")
      l:Show()
    else
      l:Hide()
    end
  end
  d:Show()
end

-- The basket ---------------------------------------------------------------------------------------

-- The basket as lines { left, right, colour, item (a basket line), head }, and the note under them.
local function basketLines()
  local lines, items = {}, {}
  for item, n in pairs(state.basket) do items[#items + 1] = { item = item, n = n, name = ns.Catalog.ItemName(item) } end
  if #items == 0 then
    return lines, "Nothing in it yet. Click a consumable on the menu, choose how many, and add it.", GREY
  end
  table.sort(items, function(a, b) return a.name < b.name end)
  local show = #items > BASKET_ITEMS and BASKET_ITEMS - 1 or #items
  for i = 1, show do
    lines[#lines + 1] = { left = items[i].name, right = tostring(items[i].n), item = items[i].item }
  end
  if #items > show then lines[#lines + 1] = { left = string.format("and %d more", #items - show), colour = GREY } end

  local all, mats = ns.Orders.Mats(nil, state.basket), {}
  for id, n in pairs(all) do
    n = math.ceil(n - 1e-6)
    if n > 0 then mats[#mats + 1] = { n = n, name = ns.Catalog.ItemName(id) } end
  end
  table.sort(mats, function(a, b)
    if a.n ~= b.n then return a.n > b.n end
    return a.name < b.name
  end)
  lines[#lines + 1] = { left = "Mats you'll mail", head = true }
  if #mats == 0 then lines[#lines + 1] = { left = "none", colour = GREY } end
  local room = BASKET_LINES - #lines
  show = #mats > room and room - 1 or #mats
  for i = 1, show do lines[#lines + 1] = { left = mats[i].name, right = tostring(mats[i].n), colour = GREY } end
  if #mats > show then lines[#lines + 1] = { left = string.format("and %d more", #mats - show), colour = GREY } end

  local makers = ns.Orders.Makers(state.basket)
  local cost = matsCost(all)
  cost = cost and (" Mats are about " .. cost .. " to buy.") or ""
  if #makers == 0 then return lines, "Takes more than one alchemist: each will say what to mail them." .. cost, GREY end
  return lines, "Can be made by " .. table.concat(makers, ", ") .. "." .. cost, GREY
end

local function drawBasket()
  local b = frame.basket
  local lines, note, noteColour = basketLines()
  local units, kinds = 0, 0
  for _, n in pairs(state.basket) do units, kinds = units + n, kinds + 1 end
  b.count:SetText(kinds > 0 and string.format("%d of %d kind%s", units, kinds, kinds == 1 and "" or "s") or "")
  for i, l in ipairs(b.lines) do
    local line = lines[i]
    l.item = line and line.item
    if line then
      local colour = line.head and { ns.Skin.Accent() } or line.colour or WHITE
      l.left:SetText(line.left)
      l.left:SetTextColor(colour[1], colour[2], colour[3])
      l.right:SetText(line.right or "")
      l.right:SetTextColor(colour[1], colour[2], colour[3])
      l.icon:SetShown(line.item ~= nil)
      l.drop:SetShown(line.item ~= nil)
      if line.item then l.icon:SetTexture(itemIcon(line.item)) end
      l.left:ClearAllPoints()
      l.left:SetPoint("LEFT", l, "LEFT", line.head and 0 or 20, 0)
      l.left:SetPoint("RIGHT", l.right, "LEFT", -4, 0)
      l:Show()
    else
      l:Hide()
    end
  end
  b.note:SetText(note)
  b.note:SetTextColor(noteColour[1], noteColour[2], noteColour[3])
end

local function markSelected(button, isSelected)
  if ns.Skin.Active() then
    button:SetEnabled(true)
    ns.Skin.Apply("SetTabSelection", button, isSelected)
  else
    button:SetEnabled(not isSelected)
  end
end

local function layoutColumns(t)
  local listWidth = WIDTH - 2 * PAD - (t.side and SIDE + GAP or 0)
  frame.list:SetWidth(listWidth)
  local fixed = 0
  local function wide(col) return col[2] and math.floor(col[2] * COLS + 0.5) end
  for _, col in ipairs(t.columns) do fixed = fixed + (wide(col) or 0) end
  local x = 0
  for i = 1, MAX_COLUMNS do
    local col = t.columns[i]
    local h = headers[i]
    if col then
      local width = wide(col) or math.max(120, listWidth - fixed)
      col.x, col.width = x, width
      h:ClearAllPoints()
      h:SetPoint("BOTTOMLEFT", frame.list, "TOPLEFT", x, 2)
      h:SetWidth(width - 6)
      h:SetJustifyH(i == 1 and "LEFT" or (col[2] and "RIGHT" or "LEFT"))
      h:SetText(col[1])
      h:Show()
      x = x + width
    else
      h:Hide()
    end
  end
end

-- The walkthrough -----------------------------------------------------------------------------------
-- The steps of ordering, one at a time in the strip under the tabs. A step is passed by doing
-- what it says (done) or by pressing Next; Skip ends it. Seen once, unless asked for on Settings.

local function tourSteps()
  local steps = {
    { tab = "menu", text = "Click a consumable.",
      done = function() return state.expanded ~= nil or next(state.basket) ~= nil end },
    { tab = "menu", text = "Choose how many, then Add to basket.",
      done = function() return next(state.basket) ~= nil end },
    { tab = "menu", text = "Press Place order, bottom right.",
      done = function() return state.tourPlaced == true end },
    { tab = "orders", text = "When an alchemist picks it up, mail them the mats listed here." },
    { tab = "todo", text = "To do shows what's waiting on you. That's it." },
  }
  if ns.Orders.IsCrafter() then
    steps[#steps + 1] = { tab = "board", text = "Alchemists: open an order here and pick up what you'll make." }
    steps[#steps + 1] = { tab = "craft", text = "Craft it here, then mail it to the raider." }
  end
  return steps
end

-- Moves the walkthrough to a step, and the window to that step's tab; past the last, ends it.
local function tourGo(i)
  local steps = tourSteps()
  if not i or i > #steps then
    state.tour, state.tourPlaced = nil, nil
    ns.Db().settings.toured = true
    return
  end
  state.tour = i
  if steps[i].tab ~= state.tab then
    state.tab, state.offset, state.selected, state.message, state.filter, state.confirm = steps[i].tab, 0, nil, nil, "", nil
    expand(nil)
    if frame then frame.entry:SetText("") end
  end
end

-- Passes the steps already done. Returns whether that changed the tab.
local function tourCheck()
  if not state.tour then return false end
  local was, steps = state.tab, tourSteps()
  for _ = 1, #steps do
    local step = state.tour and steps[state.tour]
    if not (step and step.done and step.done()) then break end
    tourGo(state.tour + 1)
  end
  return state.tab ~= was
end

function Window.StartTour()
  state.tour, state.tourPlaced = nil, nil
  tourGo(1)
  return "Follow the steps under the tabs."
end

-- The walkthrough's step on show and how many there are; nil when it isn't running.
function Window.Tour()
  if state.tour then return state.tour, #tourSteps() end
end

-- The strip under the tabs: the walkthrough's step, else what this tab is for.
local function drawGuide(t)
  local g = frame.guide
  local touring = state.tour ~= nil
  if touring then
    local steps = tourSteps()
    g.text:SetText(string.format("Step %d of %d:  %s", state.tour, #steps, steps[state.tour].text))
    g.next:SetText(state.tour == #steps and "Done" or "Next")
    g.skip:SetShown(state.tour < #steps)
  else
    local help = t.help
    if type(help) == "function" then help = help() end
    g.text:SetText(help or "")
    g.skip:Hide()
  end
  -- Hard to miss: large, in the accent colour, and on a tinted band while the walkthrough runs.
  local r, gr, b = ns.Skin.Accent()
  g.text:SetTextColor(r, gr, b)
  g.bg:SetColorTexture(r, gr, b, touring and 0.18 or 0.06)
  g.next:SetShown(touring)
  g.text:ClearAllPoints()
  g.text:SetPoint("TOPLEFT", g, "TOPLEFT", 8, -3)
  g.text:SetPoint("BOTTOMRIGHT", g, "BOTTOMRIGHT", touring and -170 or -8, 3)
end

-- Scrolls so a row and the `extra` rows opened under it all show.
function reveal(key, extra)
  local fit = ns.Setting("rows") - extra
  for i, row in ipairs(state.rows) do
    if keyOf(row) == key then
      if i <= state.offset then state.offset = i - 1 elseif i - state.offset > fit then state.offset = i - fit end
    end
  end
end

local function draw()
  if tourCheck() then return Window.Refresh() end
  local t = tab()
  local count = ns.Setting("rows")
  drawGuide(t)
  -- An opened row takes the room of several: that many fewer fit, and the list scrolls that much further.
  local opened, openKey = nil, t.detail == "menu" and state.expanded or t.detail == "order" and state.selected
  if openKey then
    for _, row in ipairs(state.rows) do
      if keyOf(row) == openKey then opened = row end
    end
  end
  local extra = opened and detailRows(t, opened) or 0
  local maxOffset = math.max(0, #state.rows - count + extra)
  state.offset = math.max(0, math.min(maxOffset, state.offset))
  local y, height, detailed, last = 0, count * ROW, false, state.offset
  for i = 1, count do
    local row = rowFrames[i]
    local data = state.rows[i + state.offset]
    if y + ROW > height then data = nil end
    row.data = data
    if data then
      row:ClearAllPoints()
      row:SetPoint("TOPLEFT", frame.list, "TOPLEFT", 0, -y)
      row:SetPoint("TOPRIGHT", frame.list, "TOPRIGHT", 0, -y)
      y, last = y + ROW, i + state.offset
      if data == opened and y + extra * ROW <= height then
        if t.detail == "menu" then showDetail(data, y) else showOrder(data, y) end
        y, detailed = y + extra * ROW, t.detail
      end
      local iconed = t.icons and data.item ~= nil
      row.icon:SetShown(iconed and true or false)
      if iconed then row.icon:SetTexture(itemIcon(data.item)) end
      local acting = nil
      for c = 1, MAX_COLUMNS do
        local col, cell = t.columns[c], row.cells[c]
        if col then
          local text, colour = col[3](data)
          local indent = c == 1 and iconed and ROW or 0
          local title = col.action and col.action(data)
          if title then
            acting = col
            row.act:SetText(title)
            row.act:SetWidth(col.width - 8)
            row.act:ClearAllPoints()
            row.act:SetPoint("RIGHT", row, "LEFT", col.x + col.width - 2, 0)
          end
          cell:ClearAllPoints()
          cell:SetPoint("LEFT", row, "LEFT", col.x + 2 + indent, 0)
          cell:SetWidth(col.width - 6 - indent)
          cell:SetJustifyH(c == 1 and "LEFT" or (col[2] and "RIGHT" or "LEFT"))
          cell:SetText(text or "")
          colour = colour or WHITE
          cell:SetTextColor(colour[1], colour[2], colour[3])
          cell:Show()
        else
          cell:Hide()
        end
      end
      row.act.col = acting
      row.act:SetShown(acting ~= nil)
      row.selected:SetShown(keyOf(data) == state.selected or data == opened)
      row:Show()
    else
      row:Hide()
    end
  end
  if detailed ~= "menu" then frame.detail:Hide() end
  if detailed ~= "order" then frame.order:Hide() end
  if t.side then drawBasket() end
  local picked = selected()
  for _, b in ipairs(frame.actions) do
    local can = b.spec and b.spec[4]
    if can then b:SetEnabled(can(picked) and true or false) else b:SetEnabled(picked ~= nil) end
  end
  if state.message then
    frame.hint:SetText(state.message)
  elseif #state.rows == 0 then
    local _, view = viewOf(t)
    frame.hint:SetText(view and view[3] or t.empty)
  else
    local more = last - state.offset < #state.rows
      and string.format("%d-%d of %d. Scroll for more.", state.offset + 1, last, #state.rows) or nil
    local status = t.status and t.status() or nil
    frame.hint:SetText(more and status and (more .. "  " .. status) or more or status or "")
  end
end

function Window.Refresh()
  if not (frame and frame:IsShown()) then return end
  tourCheck()
  frame:SetScale(ns.Setting("scale"))
  local t = tab()
  -- Before anything that reads the tab's data: a panel left up would cover the next tab.
  frame.basket:SetShown(t.side == true)
  if not t.detail then
    frame.detail:Hide()
    frame.order:Hide()
  end
  state.rows = t.rows(viewOf(t))
  local previous
  local showing = 0
  for _, other in ipairs(TABS) do
    if visible(other) then showing = showing + 1 end
  end
  -- An alchemist who is also a bank has every tab: they narrow to fit.
  local tabWidth = math.min(96, math.floor((WIDTH - 2 * PAD - 4 * (showing - 1)) / showing))
  for i, b in ipairs(frame.tabs) do
    local title = TABS[i].title
    b:SetText(type(title) == "function" and title() or title)
    markSelected(b, b.key == t.key)
    b:SetShown(visible(TABS[i]))
    b:SetWidth(tabWidth)
    if b:IsShown() then
      b:ClearAllPoints()
      if previous then b:SetPoint("LEFT", previous, "RIGHT", 4, 0) else b:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, -40) end
      previous = b
    end
  end
  layoutColumns(t)
  -- This tab's buttons, right to left along the foot.
  local shown = {}
  for _, b in ipairs(frame.actions) do
    b.spec = nil
    b:Hide()
  end
  local crafter = ns.Orders.IsCrafter()
  for _, spec in ipairs(t.buttons or {}) do
    if (crafter or not spec.crafter) and (not spec.show or spec.show()) then
      local b = frame.actions[#shown + 1]
      b.spec = spec
      b:SetText(type(spec[1]) == "function" and spec[1]() or spec[1])
      b:SetWidth(spec[2])
      b:Show()
      table.insert(shown, 1, b) -- the first named sits leftmost
    end
  end
  frame.shop:SetShown(t.shop == true)
  if t.shop then shown[#shown + 1] = frame.shop end
  local right = -PAD
  for _, b in ipairs(shown) do
    b:ClearAllPoints()
    b:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", right, PAD)
    right = right - b:GetWidth() - 6
  end
  -- The tab's views, along the foot from the left.
  for i, b in ipairs(frame.views) do
    local views = viewsOf(t)
    local v = views and views[i]
    b.view = v and v[1]
    b:SetShown(v ~= nil)
    if v then
      b:SetText(v[2])
      markSelected(b, v[1] == viewOf(t))
    end
  end
  for _, w in ipairs(frame.raidWidgets) do w:SetShown(t.raids == true) end
  frame.raidMore:ClearAllPoints()
  frame.raidMore:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", right - 10, PAD)
  frame.raidCount:SetText("Raids to cover: " .. ns.Setting("raids"))
  local placeholder = t.placeholder
  if type(placeholder) == "function" then placeholder = placeholder() end
  frame.entry:SetShown(placeholder ~= nil)
  frame.entry.placeholder:SetText(placeholder or "")
  frame.entry.placeholder:SetShown((frame.entry:GetText() or "") == "")
  draw()
end

-- Opens a consumable on the menu, scrolled to where all of it shows; nil shuts the one open.
function expand(item)
  state.expanded = item
  if not frame then return end
  frame.detail.item = nil -- the quantity starts again from what's in the basket
  if not item then return frame.detail.qty:ClearFocus() end
  state.focusQty = true
  reveal(item, DETAIL_ROWS)
end

function selectTab(key)
  state.tab, state.offset, state.selected, state.message, state.filter = key, 0, nil, nil, ""
  state.forgetting, state.confirm = nil, nil
  expand(nil)
  if frame then frame.entry:SetText("") end
  Window.Refresh()
end
Window.SelectTab = selectTab

-- Building the frame --------------------------------------------------------------------------

local function button(parent, text, width, onClick)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(width, 22)
  b:SetText(text)
  b:SetScript("OnClick", onClick)
  return b
end

local function newRow(i)
  local row = CreateFrame("Button", nil, frame.list)
  row:SetHeight(ROW) -- draw() places it
  if i % 2 == 0 then
    local bg = row:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(1, 1, 1, 0.03)
  end
  local hover = row:CreateTexture(nil, "HIGHLIGHT")
  hover:SetAllPoints()
  hover:SetColorTexture(1, 1, 1, 0.06)
  local r, g, b = ns.Skin.Accent()
  row.selected = row:CreateTexture(nil, "BACKGROUND", nil, 1)
  row.selected:SetAllPoints()
  row.selected:SetColorTexture(r, g, b, 0.15)
  row.selected:Hide()
  row.cells = {}
  for c = 1, MAX_COLUMNS do
    row.cells[c] = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    row.cells[c]:SetWordWrap(false)
    ns.Skin.Apply("Font", row.cells[c])
  end
  row.icon = row:CreateTexture(nil, "ARTWORK")
  row.icon:SetSize(ROW - 4, ROW - 4)
  row.icon:SetPoint("LEFT", 1, 0)
  row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  row.icon:Hide()
  -- A button of the row's own, for a column that has one (draw places it).
  row.act = button(row, "", 70, function(self)
    if not (row.data and self.col) then return end
    state.message = self.col.run(row.data)
    ns.Ledger.Invalidate()
    Window.Refresh()
  end)
  row.act:SetHeight(ROW - 2)
  row.act:Hide()
  row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  row:SetScript("OnClick", function(self, mouse)
    if not self.data then return end
    state.message, state.confirm = nil, nil
    local t = tab()
    if t.click then
      t.click(self.data, mouse)
    else
      local key = keyOf(self.data)
      state.selected = state.selected ~= key and key or nil
      if state.selected and t.detail then reveal(key, detailRows(t, self.data)) end
    end
    draw()
  end)
  row:SetScript("OnEnter", function(self)
    if self.data then showTooltip(self, self.data) end
  end)
  row:SetScript("OnLeave", function() GameTooltip:Hide() end)
  return row
end

local function label(parent, template, justify)
  local fs = parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlight")
  fs:SetJustifyH(justify or "LEFT")
  fs:SetWordWrap(false)
  return fs
end

local function createDetail()
  local d = CreateFrame("Frame", nil, frame.list)
  d:SetHeight(DETAIL)
  d:EnableMouse(true) -- clicks on it aren't clicks on the list
  local bg = d:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetColorTexture(0, 0, 0, 0.35)
  local r, g, b = ns.Skin.Accent()
  d.edge = d:CreateTexture(nil, "BORDER")
  d.edge:SetPoint("TOPLEFT")
  d.edge:SetPoint("BOTTOMLEFT")
  d.edge:SetWidth(2)
  d.edge:SetColorTexture(r, g, b, 0.8)

  -- The icon; pointing at it shows the game's own tooltip for the item.
  d.iconButton = CreateFrame("Button", nil, d)
  d.iconButton:SetSize(36, 36)
  d.iconButton:SetPoint("TOPLEFT", 12, -8)
  d.icon = d.iconButton:CreateTexture(nil, "ARTWORK")
  d.icon:SetAllPoints()
  d.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  d.iconButton:SetScript("OnEnter", showItemTooltip)
  d.iconButton:SetScript("OnLeave", function() GameTooltip:Hide() end)

  d.name = label(d, "GameFontNormal")
  d.name:SetPoint("TOPLEFT", d.iconButton, "TOPRIGHT", 10, -3)
  d.name:SetPoint("RIGHT", d, "RIGHT", -10, 0)
  d.makers = label(d)
  d.makers:SetPoint("TOPLEFT", d.name, "BOTTOMLEFT", 0, -4)
  d.makers:SetPoint("RIGHT", d, "RIGHT", -10, 0)
  d.makers:SetTextColor(GREY[1], GREY[2], GREY[3])
  d.effect = label(d)
  d.effect:SetPoint("TOPLEFT", d, "TOPLEFT", 12, -52)
  d.effect:SetPoint("RIGHT", d, "RIGHT", -10, 0)
  d.effect:SetHeight(28)
  d.effect:SetWordWrap(true)
  d.effect:SetJustifyV("TOP")
  d.effect:SetTextColor(0.4, 0.9, 0.4)
  d.mats = label(d)
  d.mats:SetPoint("TOPLEFT", d, "TOPLEFT", 12, -84)
  d.mats:SetPoint("RIGHT", d, "RIGHT", -10, 0)

  d.howMany = label(d)
  d.howMany:SetPoint("BOTTOMLEFT", d, "BOTTOMLEFT", 12, 11)
  d.howMany:SetText("How many")
  local function step(by)
    return function()
      if IsShiftKeyDown and IsShiftKeyDown() then by = by * 5 end
      d.qty:SetText(tostring(math.max(1, math.min(MOST, typedQty() + by))))
      detailNumbers()
    end
  end
  d.less = button(d, "-", 22, function() step(-1)() end)
  d.less:SetPoint("LEFT", d.howMany, "RIGHT", 8, 0)
  d.qty = CreateFrame("EditBox", nil, d, "InputBoxTemplate")
  d.qty:SetSize(40, 20)
  d.qty:SetPoint("LEFT", d.less, "RIGHT", 8, 0)
  d.qty:SetAutoFocus(false)
  d.qty:SetNumeric(true)
  d.qty:SetMaxLetters(4)
  d.qty:SetJustifyH("CENTER")
  d.more = button(d, "+", 22, function() step(1)() end)
  d.more:SetPoint("LEFT", d.qty, "RIGHT", 4, 0)
  local function done()
    expand(nil)
    state.message = nil
    Window.Refresh()
  end
  local function add()
    local n = typedQty()
    if not d.item or n < 1 then return end
    state.basket[d.item] = n
    done()
  end
  d.add = button(d, "Add to basket", 120, add)
  d.add:SetPoint("LEFT", d.more, "RIGHT", 12, 0)
  d.remove = button(d, "Remove", 80, function()
    if d.item then state.basket[d.item] = nil end
    done()
  end)
  d.remove:SetPoint("LEFT", d.add, "RIGHT", 6, 0)
  d.qty:SetScript("OnTextChanged", detailNumbers)
  d.qty:SetScript("OnEnterPressed", add)
  d.qty:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  d:Hide()
  return d
end

local function createOrder()
  local d = CreateFrame("Frame", nil, frame.list)
  d:EnableMouse(true)
  local bg = d:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetColorTexture(0, 0, 0, 0.35)
  local r, g, b = ns.Skin.Accent()
  d.edge = d:CreateTexture(nil, "BORDER")
  d.edge:SetPoint("TOPLEFT")
  d.edge:SetPoint("BOTTOMLEFT")
  d.edge:SetWidth(2)
  d.edge:SetColorTexture(r, g, b, 0.8)
  d.title = label(d)
  d.title:SetPoint("TOPLEFT", 12, -7)
  d.title:SetPoint("RIGHT", d, "RIGHT", -10, 0)
  d.title:SetTextColor(GREY[1], GREY[2], GREY[3])
  d.lines = {}
  for i = 1, ORDER_LINES do
    local l = CreateFrame("Button", nil, d)
    l:SetHeight(ROW)
    l:SetPoint("TOPLEFT", 12, -ROW - 4 - (i - 1) * ROW)
    l:SetPoint("TOPRIGHT", -10, -ROW - 4 - (i - 1) * ROW)
    l.icon = l:CreateTexture(nil, "ARTWORK")
    l.icon:SetSize(ROW - 4, ROW - 4)
    l.icon:SetPoint("LEFT", 0, 0)
    l.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    -- Picks this item up, or puts it back.
    l.act = button(l, "", 80, function()
      local o = d.data
      if not (o and l.item) then return end
      state.message = ns.Orders.Working(o) and o.makers[l.item] == ns.Me() and putBack(o, l.item) or pickUp(o, l.item)
      ns.Ledger.Invalidate()
      Window.Refresh()
    end)
    l.act:SetHeight(ROW - 2)
    l.act:SetPoint("RIGHT", 0, 0)
    l.right = label(l, "GameFontHighlight", "RIGHT")
    l.right:SetPoint("RIGHT", l, "RIGHT", -88, 0)
    l.right:SetWidth(200)
    l.left = label(l)
    l.left:SetPoint("LEFT", 22, 0)
    l.left:SetPoint("RIGHT", l, "RIGHT", -10, 0)
    l:SetScript("OnEnter", showItemTooltip)
    l:SetScript("OnLeave", function() GameTooltip:Hide() end)
    d.lines[i] = l
  end
  d:Hide()
  return d
end

local function createBasket(height)
  local b = CreateFrame("Frame", nil, frame)
  b:SetSize(SIDE, height)
  b:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -PAD, -(TOP - 16))
  local bg = b:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetColorTexture(1, 1, 1, 0.04)
  b.title = label(b, "GameFontNormal")
  b.title:SetPoint("TOPLEFT", 8, -7)
  b.title:SetText("Your basket")
  b.count = label(b, "GameFontHighlight", "RIGHT")
  b.count:SetPoint("TOPRIGHT", -8, -9)
  b.count:SetTextColor(GREY[1], GREY[2], GREY[3])
  b.lines = {}
  for i = 1, BASKET_LINES do
    local l = CreateFrame("Button", nil, b)
    l:SetHeight(BASKET_LINE)
    l:SetPoint("TOPLEFT", 8, -28 - (i - 1) * BASKET_LINE)
    l:SetPoint("TOPRIGHT", -8, -28 - (i - 1) * BASKET_LINE)
    local hover = l:CreateTexture(nil, "HIGHLIGHT")
    hover:SetAllPoints()
    hover:SetColorTexture(1, 1, 1, 0.06)
    l.icon = l:CreateTexture(nil, "ARTWORK")
    l.icon:SetSize(BASKET_LINE - 4, BASKET_LINE - 4)
    l.icon:SetPoint("LEFT", 0, 0)
    l.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    -- Takes the line out of the basket.
    l.drop = CreateFrame("Button", nil, l)
    l.drop:SetSize(BASKET_LINE - 2, BASKET_LINE - 2)
    l.drop:SetPoint("RIGHT", 0, 0)
    l.drop.text = label(l.drop, "GameFontHighlight", "CENTER")
    l.drop.text:SetAllPoints()
    l.drop.text:SetText("x")
    l.drop.text:SetTextColor(RED[1], RED[2], RED[3])
    l.drop:SetScript("OnClick", function()
      if not l.item then return end
      state.basket[l.item] = nil
      if state.expanded == l.item then expand(nil) end
      Window.Refresh()
    end)
    l.right = label(l, "GameFontHighlight", "RIGHT")
    l.right:SetPoint("RIGHT", l.drop, "LEFT", -4, 0)
    l.left = label(l)
    -- Click a line to open it on the menu and change how many.
    l:SetScript("OnClick", function()
      if not l.item then return end
      local item, found = l.item, false
      for _, row in ipairs(state.rows) do found = found or keyOf(row) == item end
      if not found then -- the search is hiding it
        state.filter = ""
        frame.entry:SetText("")
        Window.Refresh()
      end
      expand(item)
      Window.Refresh()
    end)
    l:SetScript("OnEnter", showItemTooltip)
    l:SetScript("OnLeave", function() GameTooltip:Hide() end)
    b.lines[i] = l
  end
  b.note = label(b)
  b.note:SetPoint("BOTTOMLEFT", 8, 6)
  b.note:SetPoint("BOTTOMRIGHT", -8, 6)
  b.note:SetHeight(46)
  b.note:SetWordWrap(true)
  b.note:SetJustifyV("BOTTOM")
  b:Hide()
  return b
end

local function submit(box)
  if tab().filter then return box:ClearFocus() end
  local text = box:GetText() or ""
  local ok, message = ns.Commands.Entry(state.tab, text)
  if message then state.message = (ok and "Noted: " or "Not done: ") .. message end
  if ok then box:SetText("") end
  ns.Ledger.Invalidate()
  Window.Refresh()
end

local function create()
  local count = ns.Setting("rows")
  frame = CreateFrame("Frame", "AlembicFrame", UIParent, "BackdropTemplate")
  frame:SetSize(WIDTH, TOP + 60 + count * ROW)
  frame:SetScale(ns.Setting("scale"))
  frame:SetPoint("CENTER")
  frame:SetFrameStrata("HIGH")
  frame:SetBackdrop({
    bgFile = "Interface/DialogFrame/UI-DialogBox-Background-Dark",
    edgeFile = "Interface/DialogFrame/UI-DialogBox-Border",
    tile = true, tileSize = 32, edgeSize = 24,
    insets = { left = 6, right = 6, top = 6, bottom = 6 },
  })
  frame:SetMovable(true)
  frame:SetClampedToScreen(true)
  frame:EnableMouse(true)
  frame:RegisterForDrag("LeftButton")
  frame:SetScript("OnDragStart", frame.StartMoving)
  frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
  frame:SetScript("OnShow", function()
    ns.Ledger.Invalidate() -- prices and bags may have moved while it was shut
    Window.Refresh()
  end)
  frame:Hide()
  table.insert(UISpecialFrames, "AlembicFrame")

  frame.title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  frame.title:SetPoint("TOPLEFT", 16, -14)
  frame.title:SetText("Alembic")
  frame.close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
  frame.close:SetPoint("TOPRIGHT", -4, -4)

  frame.tabs = {}
  for i, t in ipairs(TABS) do
    local b = button(frame, type(t.title) == "function" and t.title() or t.title, 84, function() selectTab(t.key) end)
    b.key = t.key
    frame.tabs[i] = b
  end

  -- Under the tabs: what this tab is for, or the walkthrough's step with its buttons.
  local g = CreateFrame("Frame", nil, frame)
  g:SetPoint("TOPLEFT", PAD, -66)
  g:SetPoint("TOPRIGHT", -PAD, -66)
  g:SetHeight(GUIDE)
  g.bg = g:CreateTexture(nil, "BACKGROUND")
  g.bg:SetAllPoints()
  g.text = g:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  g.text:SetJustifyH("LEFT")
  g.text:SetJustifyV("MIDDLE")
  g.text:SetWordWrap(true)
  g.next = button(g, "Next", 70, function()
    tourGo(state.tour and state.tour + 1)
    Window.Refresh()
  end)
  g.next:SetPoint("RIGHT", -8, 0)
  g.skip = button(g, "Skip", 70, function()
    tourGo(nil)
    Window.Refresh()
  end)
  g.skip:SetPoint("RIGHT", g.next, "LEFT", -6, 0)
  frame.guide = g

  frame.list = CreateFrame("Frame", nil, frame)
  frame.list:SetPoint("TOPLEFT", PAD, -TOP)
  frame.list:SetSize(WIDTH - 2 * PAD, count * ROW)
  frame.list:EnableMouseWheel(true)
  frame.list:SetScript("OnMouseWheel", function(_, delta)
    state.offset = state.offset - delta * 3
    draw()
  end)
  for i = 1, MAX_COLUMNS do
    headers[i] = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    headers[i]:SetWordWrap(false)
  end
  for i = 1, count do rowFrames[i] = newRow(i) end
  frame.detail = createDetail()
  frame.order = createOrder()
  frame.basket = createBasket(count * ROW + 16)

  frame.hint = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  frame.hint:SetPoint("TOPLEFT", frame.list, "BOTTOMLEFT", 2, -6)
  frame.hint:SetPoint("RIGHT", frame, "RIGHT", -PAD, 0)
  frame.hint:SetJustifyH("LEFT")
  frame.hint:SetWordWrap(false)

  -- The box: requests, kit lines and corrections, by tab.
  frame.entry = CreateFrame("EditBox", nil, frame, "InputBoxTemplate")
  frame.entry:SetHeight(20)
  frame.entry:SetPoint("BOTTOMLEFT", PAD + 6, PAD + 1)
  frame.entry:SetWidth(WIDTH - 2 * PAD - 380)
  frame.entry:SetAutoFocus(false)
  frame.entry:SetMaxLetters(200)
  frame.entry.placeholder = frame.entry:CreateFontString(nil, "OVERLAY", "GameFontDisable")
  frame.entry.placeholder:SetPoint("LEFT", 2, 0)
  frame.entry:SetScript("OnTextChanged", function(self)
    local text = self:GetText() or ""
    self.placeholder:SetShown(text == "")
    if tab().filter and text ~= state.filter then
      state.filter, state.offset = text, 0
      Window.Refresh()
    end
  end)
  frame.entry:SetScript("OnEnterPressed", submit)
  frame.entry:SetScript("OnEscapePressed", function(self)
    if (self:GetText() or "") ~= "" then self:SetText("") else self:ClearFocus() end
  end)
  -- Shift-click an item anywhere to drop its link into the box.
  local function insert(link)
    if frame.entry:IsShown() and frame.entry:HasFocus() and type(link) == "string" then frame.entry:Insert(link) end
  end
  if hooksecurefunc then
    if ChatFrameUtil and ChatFrameUtil.InsertLink then
      hooksecurefunc(ChatFrameUtil, "InsertLink", insert)
    elseif ChatEdit_InsertLink then
      hooksecurefunc("ChatEdit_InsertLink", insert)
    end
  end

  frame.actions = {}
  for i = 1, 4 do
    frame.actions[i] = button(frame, "", 100, function(self)
      local row = selected()
      if not self.spec or (not row and not self.spec[4]) then return end
      state.message = self.spec[3](row)
      if not tab().detail and not self.spec.keep then state.selected = nil end -- an opened order stays open
      ns.Ledger.Invalidate()
      Window.Refresh()
    end)
  end
  frame.views = {}
  for i = 1, 2 do
    local b = button(frame, "", 110, function(self)
      if not self.view then return end
      state.views[tab().key] = self.view
      state.offset, state.selected, state.message = 0, nil, nil
      Window.Refresh()
    end)
    if i == 1 then b:SetPoint("BOTTOMLEFT", PAD, PAD) else b:SetPoint("LEFT", frame.views[i - 1], "RIGHT", 4, 0) end
    frame.views[i] = b
  end
  frame.shop = button(frame, "Shopping list", 110, function()
    local n = ns.Plan.Shop()
    state.message = n and n > 0 and string.format('Auctionator list "%s": %d items.', ns.Plan.LIST, n) or "See chat."
    draw()
  end)

  -- How many raids your kit covers.
  local function raids(by)
    return function() ns.SetSetting("raids", math.max(1, math.min(20, ns.Setting("raids") + by))) end
  end
  frame.raidCount = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  -- In the foot, left of the tab's buttons (Refresh places the "+"): the tabs can fill the top.
  frame.raidMore = button(frame, "+", 24, raids(1))
  frame.raidLess = button(frame, "-", 24, raids(-1))
  frame.raidLess:SetPoint("RIGHT", frame.raidMore, "LEFT", -2, 0)
  frame.raidCount:SetPoint("RIGHT", frame.raidLess, "LEFT", -6, 0)
  frame.raidWidgets = { frame.raidCount, frame.raidLess, frame.raidMore }

  ns.Skin.OnChange(function()
    ns.Skin.Apply("Shell", frame, { bottomBar = 40 })
    ns.Skin.Apply("CloseButton", frame.close)
    ns.Skin.Apply("EditBox", frame.entry)
    ns.Skin.Apply("Font", frame.entry.placeholder)
    for _, b in ipairs(frame.tabs) do ns.Skin.Apply("Tab", b) end
    for _, b in ipairs(frame.actions) do ns.Skin.Apply("Button", b) end
    ns.Skin.Apply("Button", frame.guide.next)
    ns.Skin.Apply("Button", frame.guide.skip)
    ns.Skin.Apply("Font", frame.guide.text)
    local d, basket = frame.detail, frame.basket
    for _, b in ipairs(frame.views) do ns.Skin.Apply("Button", b) end
    for _, b in ipairs({ frame.shop, frame.raidLess, frame.raidMore, d.less, d.more, d.add, d.remove }) do ns.Skin.Apply("Button", b) end
    ns.Skin.Apply("EditBox", d.qty)
    for _, fs in ipairs({ frame.title, frame.hint, frame.raidCount, d.name, d.makers, d.effect, d.mats, d.howMany, basket.title, basket.count, basket.note }) do
      ns.Skin.Apply("Font", fs)
    end
    for _, l in ipairs(basket.lines) do
      for _, fs in ipairs({ l.left, l.right, l.drop.text }) do ns.Skin.Apply("Font", fs) end
    end
    local r, g, b = ns.Skin.Accent()
    d.edge:SetColorTexture(r, g, b, 0.8)
    frame.order.edge:SetColorTexture(r, g, b, 0.8)
    ns.Skin.Apply("Font", frame.order.title)
    for _, l in ipairs(frame.order.lines) do
      ns.Skin.Apply("Button", l.act)
      ns.Skin.Apply("Font", l.left)
      ns.Skin.Apply("Font", l.right)
    end
    for _, h in ipairs(headers) do ns.Skin.Apply("Font", h) end
    for _, row in ipairs(rowFrames) do
      for _, c in ipairs(row.cells) do ns.Skin.Apply("Font", c) end
      ns.Skin.Apply("Button", row.act)
    end
    if frame:IsShown() then Window.Refresh() end
  end)
end

function Window.IsShown()
  return frame ~= nil and frame:IsShown()
end

-- The first time the window opens: someone who has never ordered is walked through it; anyone
-- with something waiting on them lands on To do.
local function first(asked)
  create()
  if asked then return end -- opened for a tab by name: the walkthrough waits for a plain opening
  local mine = false
  for _, o in pairs(ns.Db().orders) do
    if ns.IsMine(o.who) then mine = true end
  end
  if not ns.Setting("toured") and not mine then
    tourGo(1)
  elseif ns.Todo.Count() > 0 then
    state.tab = "todo"
  end
end

function Window.Toggle()
  if not frame then first() end
  frame:SetShown(not frame:IsShown())
end

-- Opens the window on a tab.
function Window.Open(key)
  if not frame then first(true) end
  frame:Show()
  selectTab(key)
end

-- For tests: the strip under the tabs.
function Window.GuideText()
  return frame and frame.guide.text:GetText()
end

-- For tests: the rows on show, as text.
function Window.Text()
  local lines = {}
  for i = 1, ns.Setting("rows") do
    local row = rowFrames[i]
    if row and row:IsShown() then
      local cells = {}
      for c, col in ipairs(tab().columns) do
        if col then cells[#cells + 1] = row.cells[c]:GetText() or "" end
      end
      lines[#lines + 1] = table.concat(cells, " | ")
    end
  end
  return table.concat(lines, "\n"), frame and frame.hint:GetText()
end

-- For tests: the basket panel as text, and its note.
function Window.BasketText()
  local lines = {}
  for _, l in ipairs(frame.basket.lines) do
    if l:IsShown() then lines[#lines + 1] = l.left:GetText() .. ((l.right:GetText() or "") ~= "" and (" = " .. l.right:GetText()) or "") end
  end
  return table.concat(lines, "\n"), frame.basket.note:GetText()
end

-- For tests: the opened order as text, or nil when none is open.
function Window.OrderText()
  local d = frame.order
  if not d:IsShown() then return nil end
  local lines = { d.title:GetText() }
  for _, l in ipairs(d.lines) do
    if l:IsShown() then
      lines[#lines + 1] = l.left:GetText() .. " | " .. (l.right:GetText() or "") .. (l.act:IsShown() and (" [" .. l.act:GetText() .. "]") or "")
    end
  end
  return table.concat(lines, "\n")
end

function Window.Frame()
  return frame
end

function Window.Rows()
  return rowFrames
end
