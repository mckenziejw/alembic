-- What to make and what to buy: the raiders' open requests plus your own kit for the raids ahead,
-- against what is in your bags and bank, in your mailbox, and on the characters you named as banks.
local _, ns = ...
local Plan = {}
ns.Plan = Plan

Plan.LIST = "Alembic" -- the Auctionator shopping list

-- Your kit -----------------------------------------------------------------------------------------

-- perRaid 0 or nil takes the item off the kit.
function Plan.SetKit(item, perRaid)
  ns.Db().kit[item] = (perRaid and perRaid > 0) and perRaid or nil
  ns.Changed()
end

-- Your own consumables: { item, name, perRaid, target, have, short, craftable }, by name.
-- have is what you hold that isn't spoken for: stock less the raiders' open requests for the item.
function Plan.Kit()
  local raids = math.max(1, ns.Setting("raids"))
  local reserved = {}
  for _, r in ipairs(ns.Ledger.Open()) do reserved[r.item] = (reserved[r.item] or 0) + r.left end
  local out = {}
  for item, perRaid in pairs(ns.Db().kit) do
    local have = math.max(0, ns.Catalog.Have(item) - (reserved[item] or 0))
    local target = perRaid * raids
    out[#out + 1] = {
      kind = "kit", item = item, name = ns.Catalog.ItemName(item), perRaid = perRaid, target = target, have = have,
      short = math.max(0, target - have), craftable = ns.Catalog.Making(item) ~= nil,
    }
  end
  table.sort(out, function(a, b) return a.name < b.name end)
  return out
end

-- The plan ----------------------------------------------------------------------------------------

-- Returns crafts, mats, buys:
--   crafts  per consumable: { item, name, raiders, mine, have, make, crafts, canMake, canFetch,
--           whom, orders, kit }
--           whom = the raiders it's for, sorted. orders and kit split have, make, crafts, canMake
--           and canFetch between the raiders' requests and your own kit: stock and mats go to
--           the orders first
--           raiders = units open across every request, mine = your kit's target, make = units still
--           to produce, crafts = casts that takes, canMake = casts the mats on you cover, canFetch =
--           casts they'd cover with what's in your mailbox and on your banks fetched
--   mats    per reagent: { item, name, need, have, away, where, missing, vendor, cost }
--           have counts your mailbox and banks; away is the part of it there, where says which
--   buys    kit items no recipe makes that you're short of: { item, name, missing, cost }
function Plan.Build()
  local demand = {} -- [item] = { raiders, mine }
  local function want(item)
    demand[item] = demand[item] or { raiders = 0, mine = 0, whom = {}, seen = {} }
    return demand[item]
  end
  for _, r in ipairs(ns.Ledger.Open()) do
    local d = want(r.item)
    d.raiders = d.raiders + r.left
    if not d.seen[r.who] then
      d.seen[r.who] = true
      d.whom[#d.whom + 1] = r.who
    end
  end
  local buys = {}
  for _, k in ipairs(Plan.Kit()) do
    if k.craftable then
      want(k.item).mine = k.target
    elseif k.short > 0 then
      local price = ns.Catalog.Price(k.item)
      buys[#buys + 1] = { kind = "mat", item = k.item, name = k.name, need = k.target, have = k.have, missing = k.short,
        cost = price and price * k.short, buy = true }
    end
  end

  local crafts, need = {}, {}
  for item, d in pairs(demand) do
    local recipe = ns.Catalog.Making(item)
    local have = ns.Catalog.Have(item)
    local make = math.max(0, d.raiders + d.mine - have)
    local casts = math.ceil(make / recipe.qty)
    local canMake, canFetch
    for _, reagent in ipairs(recipe.reagents) do
      need[reagent.id] = (need[reagent.id] or 0) + reagent.qty * casts
      local here = ns.Catalog.HaveHere(reagent.id) -- only what's on you can be used
      local can, could = math.floor(here / reagent.qty), math.floor((here + (ns.Catalog.Elsewhere(reagent.id))) / reagent.qty)
      canMake = canMake and math.min(canMake, can) or can
      canFetch = canFetch and math.min(canFetch, could) or could
    end
    canMake, canFetch = canMake or 0, canFetch or 0
    local forOrders = math.max(0, d.raiders - have)
    local castsOrders = math.min(casts, math.ceil(forOrders / recipe.qty))
    local castsKit = casts - castsOrders
    table.sort(d.whom)
    crafts[#crafts + 1] = {
      kind = "craft", item = item, name = ns.Catalog.ItemName(item), raiders = d.raiders, mine = d.mine, have = have,
      make = make, crafts = casts, canMake = math.min(casts, canMake), canFetch = math.min(casts, canFetch),
      whom = d.whom,
      orders = {
        have = math.min(have, d.raiders), make = forOrders, crafts = castsOrders,
        canMake = math.min(castsOrders, canMake), canFetch = math.min(castsOrders, canFetch),
      },
      kit = {
        have = math.max(0, have - d.raiders), make = make - forOrders, crafts = castsKit,
        canMake = math.min(castsKit, math.max(0, canMake - castsOrders)),
        canFetch = math.min(castsKit, math.max(0, canFetch - castsOrders)),
      },
    }
  end
  table.sort(crafts, function(a, b)
    if (a.make > 0) ~= (b.make > 0) then return a.make > 0 end
    return a.name < b.name
  end)

  local mats = {}
  for item, qty in pairs(need) do
    if qty > 0 then
      local away, where = ns.Catalog.Elsewhere(item)
      local have = ns.Catalog.HaveHere(item) + away
      local missing = math.max(0, qty - have)
      local price = ns.Catalog.Price(item)
      mats[#mats + 1] = {
        kind = "mat", item = item, name = ns.Catalog.ItemName(item), need = qty, have = have, away = away, where = where,
        missing = missing,
        vendor = ns.VendorItems[item] ~= nil, cost = price and price * missing,
      }
    end
  end
  table.sort(mats, function(a, b)
    if (a.missing > 0) ~= (b.missing > 0) then return a.missing > 0 end
    return a.name < b.name
  end)
  table.sort(buys, function(a, b) return a.name < b.name end)
  return crafts, mats, buys
end

-- Crafting -----------------------------------------------------------------------------------------
-- The game lets an addon start a craft only from a key press or click of yours, and only one
-- recipe a press: so this makes one consumable's whole count, and the next press makes the next.

-- The first thing on the plan you have the mats on you to make some of; nil when there's none.
function Plan.Next()
  for _, c in ipairs((Plan.Build())) do
    if c.make > 0 and c.canMake > 0 then return c end
  end
end

-- One side of the plan as rows of its own: view "orders" for the raiders' requests, "mine" for
-- your kit. { item, name, want, have, make, crafts, canMake, canFetch, whom }, what's to make first.
function Plan.View(view)
  local out = {}
  for _, c in ipairs((Plan.Build())) do
    local want = view == "mine" and c.mine or c.raiders
    if want > 0 then
      local part = view == "mine" and c.kit or c.orders
      out[#out + 1] = {
        kind = "craft", key = c.item, item = c.item, name = c.name, want = want, whom = view ~= "mine" and c.whom or nil,
        have = part.have, make = part.make, crafts = part.crafts, canMake = part.canMake, canFetch = part.canFetch,
      }
    end
  end
  table.sort(out, function(a, b)
    if (a.make > 0) ~= (b.make > 0) then return a.make > 0 end
    return a.name < b.name
  end)
  return out
end

-- Starts making a row of the plan: as many casts as the mats on you cover. Call it from a click.
-- Returns whether it started, and what to say.
function Plan.Craft(c)
  if not c or c.make <= 0 then return false, "nothing to make" end
  if c.canMake <= 0 then return false, "the mats for " .. c.name .. " aren't on you" end
  local recipe = ns.Catalog.Making(c.item)
  if not recipe then return false, "no recipe makes " .. c.name end
  if UnitCastingInfo and UnitCastingInfo("player") then return false, "still making the last one: wait for it to finish" end
  local casts = c.canMake
  local ui = C_TradeSkillUI
  if ui and ui.CraftRecipe then
    if ui.IsTradeSkillReady and not ui.IsTradeSkillReady() then return false, "open your Alchemy window first" end
    local ok, err = pcall(ui.CraftRecipe, recipe.id, casts)
    if not ok then return false, "the game refused: " .. tostring(err) end
  elseif DoTradeSkill and GetNumTradeSkills and GetTradeSkillInfo then
    -- An older client: recipes go by their place in the open profession window.
    local index
    for i = 1, GetNumTradeSkills() or 0 do
      local link = GetTradeSkillRecipeLink and GetTradeSkillRecipeLink(i)
      if (link and link:find(":" .. recipe.id .. "[:|]")) or GetTradeSkillInfo(i) == recipe.name then
        index = i
        break
      end
    end
    if not index then return false, "open your Alchemy window first" end
    DoTradeSkill(index, casts)
  else
    return false, "this client gives addons no way to start a craft"
  end
  local units = casts * recipe.qty
  return true, string.format("making %d %s%s", units, c.name, casts < c.crafts and string.format(" (mats for %d of %d casts)", casts, c.crafts) or "")
end

-- Shopping ----------------------------------------------------------------------------------------

-- Everything the plan is missing as one Auctionator shopping list; what a vendor sells is named in
-- chat instead. Returns how many items the list holds, or nil when it couldn't be made.
function Plan.Shop()
  local _, mats, buys = Plan.Build()
  local auction, vendor = {}, {}
  local function add(row)
    if row.missing <= 0 then return end
    if row.vendor and ns.Catalog.IsVial(row.item) then
      vendor[#vendor + 1] = string.format("%d %s", row.missing, row.name)
    else
      auction[#auction + 1] = row
    end
  end
  for _, row in ipairs(mats) do add(row) end
  for _, row in ipairs(buys) do add(row) end
  if #vendor > 0 then ns.Print("from a vendor: " .. table.concat(vendor, ", ")) end
  if #auction == 0 then
    ns.Print("nothing to buy at the auction house: what you hold covers the plan.")
    return 0
  end
  local api = Auctionator and Auctionator.API and Auctionator.API.v1
  if not (api and api.CreateShoppingList and api.ConvertToSearchString) then
    local text = {}
    for _, row in ipairs(auction) do text[#text + 1] = string.format("%d %s", row.missing, row.name) end
    ns.Print("to buy (Auctionator would make this a shopping list): " .. table.concat(text, ", "))
    return nil
  end
  local searches = {}
  for _, row in ipairs(auction) do
    local ok, search = pcall(api.ConvertToSearchString, ns.CALLER, { searchString = row.name, isExact = true, quantity = row.missing })
    if ok and search then searches[#searches + 1] = search end
  end
  table.sort(searches)
  local ok, err = pcall(api.CreateShoppingList, ns.CALLER, Plan.LIST, searches)
  if not ok then
    ns.Print("Auctionator refused the shopping list: " .. tostring(err))
    return nil
  end
  ns.Print(string.format('Auctionator shopping list "%s": %d item%s.', Plan.LIST, #searches, #searches == 1 and "" or "s"))
  return #searches
end
