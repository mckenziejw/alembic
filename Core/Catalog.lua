-- The Alchemy recipes (Data/Recipes.lua) unpacked, item names, prices, and finding an item from
-- what someone typed: a link, an id, or a few words of its name.
local _, ns = ...
local Catalog = {}
ns.Catalog = Catalog

local REAGENTS_AT = 4 -- RecipeRows fields before the reagent id, qty pairs
local CHEAP = 10000 -- a vendor reagent at 1g or less is a vial or the like

local recipes = {} -- [spellID] = unpacked recipe
local making -- [itemID] = the recipe that makes it

local function unpackRow(id, row)
  local reagents = {}
  for i = REAGENTS_AT, #row, 2 do
    reagents[#reagents + 1] = { id = row[i], qty = row[i + 1] }
  end
  return { id = id, name = row[1], output = row[2], qty = row[3], reagents = reagents }
end

function Catalog.Recipe(id)
  local recipe = recipes[id]
  if recipe then return recipe end
  local row = ns.RecipeRows[id]
  if not row then return nil end
  recipe = unpackRow(id, row)
  recipes[id] = recipe
  return recipe
end

-- A recipe as it was at a time gone by: Blizzard changes what recipes take (Data/History.lua).
local past = {} -- [row] = unpacked recipe
local function asOf(recipe, at)
  for _, change in ipairs(ns.RecipeHistory or {}) do
    local row = at < change.before and change.rows[recipe.id]
    if row then
      past[row] = past[row] or unpackRow(recipe.id, row)
      return past[row]
    end
  end
  return recipe
end

-- The recipes this character has been seen to know. Saved data is shared by every character on
-- the account, so each has its own list.
local function seen()
  local all, me = ns.Db().known, ns.Me()
  if not me then return {} end
  all[me] = all[me] or {}
  return all[me]
end

-- Whether this character has learned a recipe: the game says so now, or said so before, or the
-- profession window did. The game can say no to everything for a while after logging in, so a yes
-- is remembered.
local function known(spellID)
  local saved = seen()
  if saved[spellID] then return true end
  if not IsPlayerSpell then return false end
  local ok, has = pcall(IsPlayerSpell, spellID)
  if ok and has == true then
    saved[spellID] = true
    return true
  end
  return false
end

-- What this character can make: { [itemID] = true }.
function Catalog.Known()
  local out = {}
  for id, row in pairs(ns.RecipeRows) do
    if known(id) then out[row[2]] = true end
  end
  return out
end

-- The profession window lists recipes the game's spellbook check can miss.
local function scan()
  local ui = C_TradeSkillUI
  if not (ui and ui.GetAllRecipeIDs and ui.GetRecipeInfo) then return end
  if (ui.IsTradeSkillLinked and ui.IsTradeSkillLinked()) or (ui.IsTradeSkillGuild and ui.IsTradeSkillGuild())
    or (ui.IsNPCCrafting and ui.IsNPCCrafting()) then
    return -- someone else's recipes
  end
  local saved = seen()
  for _, id in ipairs(ui.GetAllRecipeIDs() or {}) do
    if ns.RecipeRows[id] then
      local info = ui.GetRecipeInfo(id)
      -- The window is the last word: it's the one place a recipe is seen to be not known.
      if info then saved[id] = info.learned == true or nil end
    end
  end
end
-- Each of these may be the first moment the game admits to a recipe. PublishMenu says nothing
-- unless what you can make has changed.
for _, event in ipairs({ "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE", "NEW_RECIPE_LEARNED", "SPELLS_CHANGED" }) do
  ns.On(event, function()
    if event ~= "SPELLS_CHANGED" then scan() end
    if ns.Orders then ns.Orders.PublishMenu() end
  end)
end

-- The recipe that makes an item: one you know when there's a choice, else the lowest id.
function Catalog.Making(itemID)
  if not making then
    making = {}
    local ids = {}
    for id in pairs(ns.RecipeRows) do ids[#ids + 1] = id end
    table.sort(ids)
    for _, id in ipairs(ids) do
      local output = ns.RecipeRows[id][2]
      making[output] = making[output] or {}
      table.insert(making[output], id)
    end
  end
  local list = making[itemID]
  if not list then return nil end
  for _, id in ipairs(list) do
    if known(id) then return Catalog.Recipe(id) end
  end
  return Catalog.Recipe(list[1])
end

-- Vials and the like: vendor reagents cheap enough that nobody looks for them on the auction house.
function Catalog.IsVial(itemID)
  local price = ns.VendorItems[itemID]
  return price ~= nil and price <= CHEAP
end

-- What `units` of an item take to make: { [reagentID] = qty }, vials included: whoever orders
-- supplies them too. Fractions are kept (a recipe that makes two halves its reagents a unit).
-- at: what they took at that time, for something already made; without it, what they take today.
function Catalog.Reagents(itemID, units, into, at)
  into = into or {}
  local recipe = Catalog.Making(itemID)
  if not recipe then return into end
  if at then recipe = asOf(recipe, at) end
  for _, reagent in ipairs(recipe.reagents) do
    into[reagent.id] = (into[reagent.id] or 0) + reagent.qty * units / recipe.qty
  end
  return into
end

function Catalog.ItemName(id)
  local name = C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(id)
  if not name and GetItemInfo then name = GetItemInfo(id) end
  return name or ns.ItemNames[id] or ("item " .. tostring(id))
end

-- What using an item does, in the game's words ("Increases your Agility by 25..."); nil when the
-- client can't say, or can't yet.
function Catalog.Effect(id)
  local itemSpell = (C_Item and C_Item.GetItemSpell) or GetItemSpell
  if not itemSpell then return nil end
  local ok, _, spell = pcall(itemSpell, id)
  if not (ok and spell) then return nil end
  local describe = (C_Spell and C_Spell.GetSpellDescription) or GetSpellDescription
  if not describe then return nil end
  local found, text = pcall(describe, spell)
  if found and type(text) == "string" and text ~= "" then return (text:gsub("%s+", " ")) end
  if C_Spell and C_Spell.RequestLoadSpellData then pcall(C_Spell.RequestLoadSpellData, spell) end
  return nil
end

-- Copper for one unit: the cheaper of a vendor and Auctionator's last scan. nil when neither knows.
function Catalog.Price(id)
  local vendor = ns.VendorItems[id]
  local auction
  local api = Auctionator and Auctionator.API and Auctionator.API.v1
  if api and api.GetAuctionPriceByItemID then
    local ok, price = pcall(api.GetAuctionPriceByItemID, ns.CALLER, id)
    if ok and type(price) == "number" and price > 0 then auction = price end
  end
  if vendor and auction then return math.min(vendor, auction) end
  return vendor or auction
end

-- The game's count of an item: in your bags, or with the bank as well.
local function gameCount(id, withBank)
  local n = 0
  if C_Item and C_Item.GetItemCount then
    local ok, got = pcall(C_Item.GetItemCount, id, withBank)
    if ok and type(got) == "number" then n = got end
  end
  if GetItemCount then
    local ok, got = pcall(GetItemCount, id, withBank)
    if ok and type(got) == "number" and got > n then n = got end
  end
  return n
end

-- How many this character holds, bank included. The game's own count with the bank is used when
-- it has one; should it leave the bank out while you're away from it, what was in the bank when
-- it was last open (readBank, below) is added to what's in your bags.
function Catalog.HaveHere(id)
  local n = gameCount(id, true)
  local mine = ns.Identified() and ns.Db().stock[ns.Me()]
  local banked = mine and mine.bank and mine.bank[id]
  if banked then n = math.max(n, gameCount(id, false) + banked) end
  return n
end

-- Stock on your other characters -------------------------------------------------------------------
-- Saved data is one file for the account, so each character writes down what it holds of anything
-- alchemy uses, and the others read it. It's as fresh as that character's last time on. Only the
-- characters you name as banks (/alem bank) count: a raiding alt's flasks are its own.
--
-- A character's entry is { at, items, bank, bankAt, mail, mailAt }: items in its bags and bank,
-- the bank's share of that as last seen open, and mail in its mailbox as last seen open. What you post to a character of yours is added to its mail at once;
-- its own look at its mailbox then puts that right.

local interesting -- [itemID] = true: every reagent and product of the recipes
local function tracked()
  if not interesting then
    interesting = {}
    for _, row in pairs(ns.RecipeRows) do
      interesting[row[2]] = true
      for i = REAGENTS_AT, #row, 2 do interesting[row[i]] = true end
    end
  end
  return interesting
end

-- Everything alchemy uses or makes, and what's on your kit: { [itemID] = "made" | "mat" }. What a
-- recipe makes is "made" even when another recipe uses it.
function Catalog.StockItems()
  local out = {}
  for id in pairs(tracked()) do out[id] = Catalog.Making(id) and "made" or "mat" end
  for id in pairs(ns.Db().kit) do out[id] = out[id] or "made" end
  return out
end

-- Writes down what this character holds.
function Catalog.Snapshot()
  if not ns.Identified() then return end
  local items = {}
  local function count(id)
    local n = Catalog.HaveHere(id)
    if n > 0 then items[id] = n end
  end
  for id in pairs(tracked()) do count(id) end
  for id in pairs(ns.Db().kit) do count(id) end
  local stock = ns.Db().stock
  local mine = stock[ns.Me()] or {}
  -- Holding nothing at all, where there was something, is the game not answering (as it doesn't
  -- on the way out), not an emptied character: what was written stays.
  if not next(items) and mine.items and next(mine.items) then return end
  mine.at, mine.items = ns.Now(), items
  stock[ns.Me()] = mine
end

-- The bank, read slot by slot while it's open: the one time its contents are certain.
local bankOpen = false
local function bankBags()
  local ids, seen = {}, {}
  local function add(id)
    if type(id) == "number" and not seen[id] then
      seen[id] = true
      ids[#ids + 1] = id
    end
  end
  add(BANK_CONTAINER or -1)
  local first = (NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4) + 1
  for id = first, first + (NUM_BANKBAGSLOTS or 7) - 1 do add(id) end
  local index = Enum and Enum.BagIndex
  for i = 1, 8 do add(index and index["CharacterBankTab_" .. i]) end
  return ids
end

local function slotItem(bag, slot)
  if C_Container and C_Container.GetContainerItemInfo then
    local ok, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
    if ok and type(info) == "table" then return info.itemID, info.stackCount end
    return nil
  end
  if GetContainerItemInfo then
    local ok, _, count, _, _, _, _, _, _, _, id = pcall(GetContainerItemInfo, bag, slot)
    if ok then return id, count end
  end
end

local function readBank()
  if not (bankOpen and ns.Identified()) then return end
  local slotsOf = (C_Container and C_Container.GetContainerNumSlots) or GetContainerNumSlots
  if not slotsOf then return end
  local wanted, bank, slots = Catalog.StockItems(), {}, 0
  for _, bag in ipairs(bankBags()) do
    local ok, n = pcall(slotsOf, bag)
    for slot = 1, ok and type(n) == "number" and n or 0 do
      slots = slots + 1
      local id, count = slotItem(bag, slot)
      if id and wanted[id] then bank[id] = (bank[id] or 0) + (count or 1) end
    end
  end
  if slots == 0 then return end -- nothing could be read, which isn't an empty bank
  local stock = ns.Db().stock
  local mine = stock[ns.Me()] or { at = ns.Now(), items = {} }
  mine.bank, mine.bankAt = bank, ns.Now()
  stock[ns.Me()] = mine
  Catalog.Snapshot()
  if ns.Window and ns.Window.IsShown() then ns.Changed() end
end
ns.On("BANKFRAME_OPENED", function()
  bankOpen = true
  readBank()
  C_Timer.After(1, readBank) -- its contents can take a moment to arrive
end)
ns.On("BANKFRAME_CLOSED", function() bankOpen = false end)
ns.On("PLAYERBANKSLOTS_CHANGED", function() C_Timer.After(0.5, readBank) end)
ns.On("BAG_UPDATE_DELAYED", function()
  if bankOpen then readBank() end
end)

-- Writes down what's in this character's mailbox, while it's open. A COD isn't yours until paid.
local function readMailbox()
  if not (ns.Identified() and GetInboxNumItems and GetInboxHeaderInfo and GetInboxItem) then return end
  local mail = {}
  for i = 1, GetInboxNumItems() or 0 do
    local _, _, _, _, _, cod, _, itemCount = GetInboxHeaderInfo(i)
    if (itemCount or 0) > 0 and not (cod and cod > 0) then
      for slot = 1, ATTACHMENTS_MAX_RECEIVE or 16 do
        local _, id, _, count = GetInboxItem(i, slot)
        if id then mail[id] = (mail[id] or 0) + (count or 1) end
      end
    end
  end
  local stock = ns.Db().stock
  local mine = stock[ns.Me()] or { at = ns.Now(), items = {} }
  mine.mail, mine.mailAt = mail, ns.Now()
  stock[ns.Me()] = mine
end
ns.On("MAIL_INBOX_UPDATE", function()
  readMailbox()
  if ns.Window and ns.Window.IsShown() then ns.Changed() end
end)

-- You posted items to a character of yours: they're in its mailbox now.
function Catalog.Posted(who, items)
  who = ns.Name(who)
  if not who or who == ns.Me() then return end
  local stock = ns.Db().stock
  local theirs = stock[who] or { at = 0, items = {} }
  theirs.mail = theirs.mail or {}
  for id, n in pairs(items) do theirs.mail[id] = (theirs.mail[id] or 0) + n end
  theirs.mailAt = theirs.mailAt or ns.Now()
  stock[who] = theirs
  ns.Changed()
end

-- How many are yours but not on this character, and where: n, { { label, n, at }, ... }. Your own
-- mailbox, then each bank's bags and bank and its mailbox.
function Catalog.Elsewhere(id)
  local db, me, total, where = ns.Db(), ns.Me(), 0, {}
  local function add(label, n, at)
    if n and n > 0 then
      total = total + n
      where[#where + 1] = { label = label, n = n, at = at }
    end
  end
  local mine = db.stock[me]
  if mine and mine.mail then add("Your mailbox", mine.mail[id], mine.mailAt) end
  local names = {}
  for name in pairs(db.banks) do
    if name ~= me and db.stock[name] then names[#names + 1] = name end
  end
  table.sort(names)
  for _, name in ipairs(names) do
    local stock = db.stock[name]
    add(name, stock.items[id], stock.at)
    if stock.mail then add(name .. "'s mailbox", stock.mail[id], stock.mailAt) end
  end
  return total, where
end

-- How many you hold: this character, your mailbox, and your banks.
function Catalog.Have(id)
  return Catalog.HaveHere(id) + (Catalog.Elsewhere(id))
end

-- Names or stops naming a character as a bank. Returns whether it is one now, and whether it has
-- been seen: one that hasn't logged in with Alembic has nothing written down yet.
function Catalog.SetBank(name, on)
  name = ns.Name(name)
  if not name then return nil end
  local banks = ns.Db().banks
  if on == nil then on = not banks[name] end
  banks[name] = on or nil
  ns.Changed()
  return on, ns.Db().stock[name] ~= nil
end

-- What an alchemist needs to hand: so a bank of theirs can see what to post ------------------------

-- Writes down what this character, an alchemist, is short of on them for the orders they picked
-- up and their kit: consumables to hand over or keep, and the mats for what's still to make. What
-- is in their mailbox or on a bank doesn't count as on them: that's what the banks are to send.
function Catalog.WriteWants()
  if not (ns.Identified() and ns.Plan and ns.Orders) then return end
  local wants, me = ns.Db().wants, ns.Me()
  if not ns.Orders.IsCrafter() then
    wants[me] = nil
    return
  end
  local items = {}
  local function want(id, need)
    local short = math.ceil(need - Catalog.HaveHere(id) - 1e-6)
    if short > 0 then items[id] = short end
  end
  local crafts, mats, buys = ns.Plan.Build()
  for _, c in ipairs(crafts) do want(c.item, c.raiders + c.mine) end
  for _, m in ipairs(mats) do want(m.item, m.need) end
  for _, m in ipairs(buys) do want(m.item, m.need) end
  wants[me] = { at = ns.Now(), items = items }
end

-- What this character holds that your alchemists are short of:
--   { { item, name, who, short, posted, here, send }, ... }, by alchemist and name.
-- short is what they lack on them, posted what's already in their mailbox, send what to post now.
function Catalog.ToSend()
  local db, me, out = ns.Db(), ns.Me(), {}
  for who, wants in pairs(db.wants) do
    if who ~= me then
      local mail = db.stock[who] and db.stock[who].mail or {}
      for id, short in pairs(wants.items) do
        local here, posted = Catalog.HaveHere(id), mail[id] or 0
        local send = math.min(here, short - posted)
        if send > 0 then
          out[#out + 1] = { key = who .. ":" .. id, item = id, name = Catalog.ItemName(id), who = who, short = short,
            posted = posted, here = here, send = send, at = wants.at }
        end
      end
    end
  end
  table.sort(out, function(a, b)
    if a.who ~= b.who then return a.who < b.who end
    return a.name < b.name
  end)
  return out
end

local snapping = false
local function snapSoon()
  if snapping then return end
  snapping = true
  C_Timer.After(2, function()
    snapping = false
    Catalog.Snapshot()
    Catalog.WriteWants()
  end)
end
Catalog.SnapSoon = snapSoon
ns.On("BAG_UPDATE_DELAYED", snapSoon)

-- A bank at the mailbox is told what to post.
ns.On("MAIL_SHOW", function()
  if not (ns.Identified() and ns.Db().banks[ns.Me()] and ns.Setting("announce")) then return end
  local by, order = {}, {}
  for _, row in ipairs(Catalog.ToSend()) do
    if not by[row.who] then
      by[row.who] = {}
      order[#order + 1] = row.who
    end
    by[row.who][row.item] = row.send
  end
  for _, who in ipairs(order) do
    ns.Print(string.format("%s is short of what you hold: post them %s. (/alem lists it on the Send tab.)", who, (Catalog.List(by[who], 8))))
  end
end)
ns.On("PLAYER_LOGIN", function() ns.OnIdentified(snapSoon) end)

-- Finding an item ---------------------------------------------------------------------------------

local function words(text)
  local out = {}
  for w in text:lower():gmatch("[%w']+") do out[#out + 1] = w end
  return out
end

-- The item some text names: a link, "item:1234", a bare id, or words of a name the data has.
-- craftedOnly: only what a recipe makes. Returns the id; or nil and the names it could have meant
-- (none when nothing matched).
function Catalog.Find(text, craftedOnly)
  if type(text) ~= "string" then return nil, {} end
  local id = tonumber(text:match("item:(%d+)")) or tonumber(text:match("^%s*(%d+)%s*$"))
  if id then
    if craftedOnly and not Catalog.Making(id) then return nil, {} end
    return id
  end
  local wanted = words(text)
  if #wanted == 0 then return nil, {} end
  local exact, hits = table.concat(wanted, " "), {}
  for item, name in pairs(ns.ItemNames) do
    if not craftedOnly or Catalog.Making(item) then
      local lower = name:lower()
      if table.concat(words(lower), " ") == exact then return item end
      local all = true
      for _, w in ipairs(wanted) do
        if not lower:find(w, 1, true) then
          all = false
          break
        end
      end
      if all then hits[#hits + 1] = item end
    end
  end
  if #hits == 1 then return hits[1] end
  local names = {}
  for _, item in ipairs(hits) do names[#names + 1] = ns.ItemNames[item] end
  table.sort(names)
  return nil, names
end

-- "5 flask of the titans, 10x [Elixir of the Mongoose]" -> { { item, n }, ... }; or nil and why.
-- A part with no number means one.
function Catalog.ParseItems(text, craftedOnly)
  local out = {}
  -- A link's name may hold a comma; swap each link for its id before splitting.
  text = (text or ""):gsub("|cn[^:|]*:", ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  text = text:gsub("|Hitem:(%d+)[^|]*|h%[[^%]]*%]|h", " item:%1 ")
  -- "5 [Flask] 2 [Elixir]": links next to each other need no comma.
  text = text:gsub("(item:%d+)%s+(%d)", "%1, %2"):gsub("(item:%d+)%s+(item:)", "%1, %2")
  for part in text:gmatch("[^,;]+") do
    part = part:gsub("^%s+", ""):gsub("%s+$", "")
    if part ~= "" then
      local n, rest = part:match("^(%d+)%s*[xX]?%s+(.+)$")
      if not n then rest, n = part:match("^(.-)%s*[xX]%s*(%d+)$") end
      if not n then n, rest = 1, part end
      n = tonumber(n)
      local item, maybe = Catalog.Find(rest, craftedOnly)
      if not item then
        if #maybe > 1 then
          local shown = {}
          for i = 1, math.min(4, #maybe) do shown[i] = maybe[i] end
          return nil, string.format('"%s" could be %s%s', rest, table.concat(shown, ", "), #maybe > 4 and ", ..." or "")
        end
        return nil, string.format('no %s called "%s"', craftedOnly and "alchemy recipe makes anything" or "item I know is", rest)
      end
      if n < 1 or n > 10000 then return nil, "a quantity must be between 1 and 10000" end
      out[#out + 1] = { item = item, n = n }
    end
  end
  if #out == 0 then return nil, "no item named" end
  return out
end

-- "20 Dreamfoil, 5 Black Lotus" from { [itemID] = qty }, biggest first.
function Catalog.List(items, limit)
  local parts = {}
  for id, n in pairs(items) do
    n = math.ceil(n - 1e-6)
    if n > 0 then parts[#parts + 1] = { id = id, n = n, name = Catalog.ItemName(id) } end
  end
  table.sort(parts, function(a, b)
    if a.n ~= b.n then return a.n > b.n end
    return a.name < b.name
  end)
  local text = {}
  for i, p in ipairs(parts) do
    if limit and i > limit then
      text[#text + 1] = string.format("and %d more", #parts - limit)
      break
    end
    text[#text + 1] = p.n .. " " .. p.name
  end
  return table.concat(text, ", "), #parts
end
