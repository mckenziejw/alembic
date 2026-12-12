-- Alembic's books: an alchemist's accounts worked out from mats in, consumables out, coin and the
-- orders they picked up, and what that writes back onto those orders.
local ns = loadAddon(ALEMBIC_ROOT)
local Ledger, Catalog = ns.Ledger, ns.Catalog
local TITANS, GROMSBLOOD, OIL, LOTUS, VIAL = 13510, 8846, 13423, 13468, 8925
local MONGOOSE, SILVERSAGE, PLAGUEBLOOM = 13452, 13465, 13466

-- Tester is an alchemist who knows every recipe. order(...) is an order from someone else that
-- Tester has picked up.
for id in pairs(ns.RecipeRows) do client.known[id] = true end
ns.Orders.PublishMenu()
local orders = 0
local function order(who, items, note)
  orders = orders + 1
  local o = { id = who .. "." .. orders, who = ns.Name(who), at = ns.Now(), rev = 1, status = "open", items = items, makers = {},
    sent = {}, short = {}, note = note }
  ns.Db().orders[o.id] = o
  return assert(ns.Orders.Claim(o.id))
end

local function reset()
  local db = ns.Db()
  db.log, db.alias, db.kit, db.tracked, db.orders = {}, {}, {}, {}, {}
  client.bags, client.ah = {}, {}
  Ledger.Invalidate()
end

test("the data knows a flask's recipe", function()
  local r = Catalog.Making(TITANS)
  eq(r.name, "Flask of the Titans", "name")
  eq(#r.reagents, 4, "four reagents")
  check(Catalog.IsVial(VIAL), "a crystal vial is a vial")
  check(not Catalog.IsVial(LOTUS), "a black lotus is no vial, whatever a vendor sells it for")
end)

test("a request with no mats is all short, vials too", function()
  reset()
  order("thrall", { [TITANS] = 2 })
  local a = Ledger.Account("Thrall")
  eq(a.openUnits, 2, "two open")
  eq(a.short[GROMSBLOOD], 60, "gromsblood")
  eq(a.short[OIL], 20, "oil")
  eq(a.short[LOTUS], 2, "lotus")
  eq(a.short[VIAL], 2, "a vial a flask")
  check(a.isShort, "short")
end)

test("mats sent cover the request, and extra is spare", function()
  reset()
  order("Thrall", { [TITANS] = 2 })
  Ledger.Items("in", "Thrall", GROMSBLOOD, 60)
  Ledger.Items("in", "Thrall", OIL, 25)
  Ledger.Items("in", "Thrall", LOTUS, 1)
  local a = Ledger.Account("Thrall")
  eq(a.short[GROMSBLOOD], nil, "gromsblood covered")
  eq(a.spare[OIL], 5, "five oil over")
  eq(a.short[LOTUS], 1, "one lotus short")
end)

test("a delivery fills the oldest request and uses the mats", function()
  reset()
  local first = order("Thrall", { [TITANS] = 2 }, "Naxx")
  client.now = client.now + 60
  local second = order("Thrall", { [TITANS] = 3 }, "AQ")
  Ledger.Items("in", "Thrall", GROMSBLOOD, 150)
  Ledger.Items("in", "Thrall", OIL, 50)
  Ledger.Items("in", "Thrall", LOTUS, 5)
  Ledger.Items("in", "Thrall", VIAL, 5)
  Ledger.Items("out", "Thrall", TITANS, 3)
  local a = Ledger.Account("Thrall")
  eq(#a.open, 1, "the first request is done")
  eq(a.open[1].left, 2, "two left on the second")
  eq(a.open[1].note, "AQ", "the later one")
  eq(a.delivered[TITANS], 3, "three delivered")
  eq(a.held[GROMSBLOOD], 60, "mats for two flasks still held")
  check(not a.isShort, "and they cover what's open")
  -- and the orders say so, for the guild to see
  eq(first.status, "done", "the first order is done")
  eq(first.sent[TITANS], 2, "two sent")
  eq(second.status, "claimed", "the second is still being made")
  eq(second.sent[TITANS], 1, "one sent")
  eq(next(ns.Orders.Short(second)), nil, "with its mats in")
end)

test("a delivery is costed by the recipe of its day, an open order by today's", function()
  local MAGEBLOOD, BLINDWEED, TEARS = 250341, 8839, 8836
  local change = ns.RecipeHistory[1]
  check(change.rows[1250790], "the history has the elixir as it was")
  eq(Catalog.Reagents(MAGEBLOOD, 1)[BLINDWEED], 2, "two blindweed today")
  eq(Catalog.Reagents(MAGEBLOOD, 1, nil, change.before - 1)[BLINDWEED], 3, "three before the change")
  eq(Catalog.Reagents(MAGEBLOOD, 1, nil, change.before)[BLINDWEED], 2, "two from the change on")
  eq(Catalog.Reagents(TITANS, 1, nil, change.before - 1)[LOTUS], 1, "a recipe as it was, whole")
  eq(Catalog.Reagents(MONGOOSE, 1, nil, 0)[SILVERSAGE], 2, "one that never changed is today's")

  -- Twenty elixirs made and handed over before the change used all sixty blindweed sent for them.
  reset()
  local now = client.now
  client.now = change.before - 86400
  order("Thrall", { [MAGEBLOOD] = 20 })
  Ledger.Items("in", "Thrall", BLINDWEED, 60)
  Ledger.Items("in", "Thrall", TEARS, 40)
  Ledger.Items("in", "Thrall", VIAL, 20)
  Ledger.Items("out", "Thrall", MAGEBLOOD, 20)
  client.now = change.before + 86400
  Ledger.Invalidate()
  local a = Ledger.Account("Thrall")
  eq(a.held[BLINDWEED], 0, "none left over")
  eq(a.spare[TEARS], nil, "nor tears")
  -- So a new order is short of all its mats, at today's recipe.
  order("Thrall", { [MAGEBLOOD] = 10 })
  a = Ledger.Account("Thrall")
  eq(a.short[BLINDWEED], 20, "twenty blindweed for ten")
  eq(a.short[TEARS], 10, "ten tears")
  -- And one delivered now uses today's.
  Ledger.Items("in", "Thrall", BLINDWEED, 20)
  Ledger.Items("in", "Thrall", TEARS, 10)
  Ledger.Items("in", "Thrall", VIAL, 10)
  Ledger.Items("out", "Thrall", MAGEBLOOD, 10)
  a = Ledger.Account("Thrall")
  eq(a.held[BLINDWEED], 0, "all used")
  check(not a.isShort, "settled")
  client.now = now
end)

test("a delivery nobody asked for is still owed for", function()
  reset()
  Ledger.Items("out", "Jaina", MONGOOSE, 5)
  local a = Ledger.Account("Jaina")
  eq(a.short[SILVERSAGE], 10, "silversage owed")
  eq(a.short[PLAGUEBLOOM], 10, "plaguebloom owed")
  eq(a.openUnits, 0, "nothing open")
  -- and it doesn't eat an order placed afterwards
  client.now = client.now + 60
  order("Jaina", { [MONGOOSE] = 5 })
  eq(Ledger.Account("Jaina").openUnits, 5, "the later request stands")
end)

test("mats sent back are no longer held", function()
  reset()
  Ledger.Items("in", "Thrall", GROMSBLOOD, 40)
  Ledger.Items("out", "Thrall", GROMSBLOOD, 10)
  local a = Ledger.Account("Thrall")
  eq(a.held[GROMSBLOOD], 30, "thirty left")
  eq(a.spare[GROMSBLOOD], 30, "all spare")
end)

test("what's short is priced, and coin paid comes off what's owed", function()
  reset()
  client.ah[GROMSBLOOD], client.ah[OIL] = { 100, 0 }, { 200, 0 }
  order("Thrall", { [TITANS] = 1 })
  Ledger.Items("in", "Thrall", LOTUS, 1)
  Ledger.Items("in", "Thrall", VIAL, 1)
  local a = Ledger.Account("Thrall")
  eq(a.shortValue, 30 * 100 + 10 * 200, "gromsblood and oil at auction")
  eq(a.balance, 5000, "all owed")
  Ledger.Gold("Thrall", 4000)
  a = Ledger.Account("Thrall")
  eq(a.gold, 4000, "paid")
  eq(a.balance, 1000, "the rest")
end)

test("a vendor's price counts when it's the cheaper", function()
  reset()
  client.ah[LOTUS] = { 900000, 0 }
  eq(Catalog.Price(LOTUS), 500000, "the vendor's lotus")
  client.ah[LOTUS] = { 300000, 0 }
  eq(Catalog.Price(LOTUS), 300000, "the auction's lotus")
end)

test("a raider's mats cover their oldest order first", function()
  reset()
  local first = order("Thrall", { [TITANS] = 1 })
  client.now = client.now + 60
  local second = order("Thrall", { [TITANS] = 1, [MONGOOSE] = 2 })
  eq(ns.Orders.Short(first)[GROMSBLOOD], 30, "nothing in yet")
  Ledger.Items("in", "Thrall", GROMSBLOOD, 45)
  Ledger.Items("in", "Thrall", OIL, 20)
  Ledger.Items("in", "Thrall", LOTUS, 1)
  Ledger.Items("in", "Thrall", VIAL, 1)
  eq(ns.Orders.Short(first)[GROMSBLOOD], nil, "the first has its gromsblood")
  eq(next(ns.Orders.Short(first)), nil, "and everything else")
  eq(ns.Orders.Short(second)[GROMSBLOOD], 15, "the second gets what's left over")
  eq(ns.Orders.Short(second)[LOTUS], 1, "and no lotus")
  eq(ns.Orders.Short(second)[SILVERSAGE], 4, "nor silversage")
  check(first.rev > 2 and first.by == "Tester", "each change is a new revision of the order")
end)

test("a cancelled order asks for nothing; what was delivered is still owed for", function()
  reset()
  local o = order("Thrall", { [TITANS] = 4 })
  Ledger.Items("out", "Thrall", TITANS, 1)
  eq(o.sent[TITANS], 1, "one sent")
  o.status = "cancelled" -- as the raider's cancelling would leave it
  ns.Changed()
  local a = Ledger.Account("Thrall")
  eq(a.openUnits, 0, "nothing to deliver")
  eq(a.short[GROMSBLOOD], 30, "but the one delivered is still owed for")
end)

test("putting an order back takes off what was handed over", function()
  reset()
  local o = order("Thrall", { [TITANS] = 4, [MONGOOSE] = 2 })
  Ledger.Items("out", "Thrall", MONGOOSE, 2)
  assert(ns.Orders.Release(o.id))
  eq(o.status, "open", "open again")
  eq(o.makers[TITANS], nil, "the flasks are nobody's")
  eq(o.items[TITANS], 4, "and still wanted")
  eq(o.makers[MONGOOSE], "Tester", "the elixirs were yours")
  eq(o.sent[MONGOOSE], 2, "and have gone")
  local _, why = ns.Orders.Release(o.id)
  check(why, "nothing more to put back")
  eq(Ledger.Account("Thrall").short[SILVERSAGE], 4, "and Thrall still owes you for those")
end)

test("an order shared with another alchemist: only your items are your business", function()
  reset()
  local o = { id = "Thrall.shared", who = "Thrall", at = ns.Now(), rev = 1, status = "open", items = { [TITANS] = 2, [MONGOOSE] = 5 },
    makers = { [MONGOOSE] = "Brew" }, sent = {}, short = { Brew = { [SILVERSAGE] = 10, [PLAGUEBLOOM] = 10 } } }
  ns.Db().orders[o.id] = o
  assert(ns.Orders.Claim(o.id))
  eq(o.makers[TITANS], "Tester", "the flasks are yours")
  eq(o.makers[MONGOOSE], "Brew", "the elixirs stay Brew's")
  eq(o.status, "claimed", "all picked up")
  local a = Ledger.Account("Thrall")
  eq(a.openUnits, 2, "two flasks to deliver, not the elixirs")
  eq(a.short[SILVERSAGE], nil, "Brew's mats aren't owed to you")
  eq(ns.Orders.Short(o, "Tester")[GROMSBLOOD], 60, "the flasks' gromsblood is")
  eq(ns.Orders.Short(o, "Brew")[SILVERSAGE], 10, "and Brew's part is untouched")
  Ledger.Items("in", "Thrall", GROMSBLOOD, 60)
  Ledger.Items("in", "Thrall", OIL, 20)
  Ledger.Items("in", "Thrall", LOTUS, 2)
  Ledger.Items("in", "Thrall", VIAL, 2)
  eq(next(ns.Orders.Short(o, "Tester")), nil, "your mats are in")
  check(next(ns.Orders.Short(o)), "but the order as a whole is still short")
  Ledger.Items("out", "Thrall", TITANS, 2)
  eq(o.sent[TITANS], 2, "the flasks have gone")
  eq(o.status, "claimed", "but it isn't done until Brew's part has")
  eq(#Ledger.Open(), 0, "and there's nothing more for you to deliver")
  o.sent[MONGOOSE] = 5 -- as Brew's delivering would leave it
  eq(ns.Orders.Release(o.id), nil, "nothing of yours left to put back")
end)

test("mats OK and delivered, for what the addon couldn't see", function()
  reset()
  local o = order("Thrall", { [TITANS] = 1 })
  Ledger.Waive(o)
  eq(next(ns.Orders.Short(o)), nil, "the mats count as in")
  eq(o.status, "claimed", "not delivered yet")
  Ledger.Delivered(o)
  eq(o.status, "done", "done")
  eq(Ledger.Account("Thrall").isShort, false, "and nothing owed")
end)

test("an alt counts as its main, looking back too", function()
  reset()
  Ledger.Items("in", "Thrallbank", GROMSBLOOD, 30)
  order("Thrall", { [TITANS] = 1 })
  eq(Ledger.Account("Thrall").short[GROMSBLOOD], 30, "apart, the main is short")
  check(Ledger.Alias("thrallbank", "thrall"), "aliased")
  eq(Ledger.Account("Thrall").short[GROMSBLOOD], nil, "together, covered")
  eq(Ledger.Account("Thrallbank"), Ledger.Account("Thrall"), "one account")
  eq(#Ledger.List(), 1, "one raider")
  eq(ns.Orders.Short(ns.Db().orders[next(ns.Db().orders)])[GROMSBLOOD], nil, "and the order shows its gromsblood in")
  Ledger.Alias("Thrallbank", nil)
  eq(#Ledger.List(), 2, "and apart again")
end)

test("names: case and your own realm don't make a second person", function()
  eq(ns.Name("thrall"), "Thrall", "capital")
  eq(ns.Name("THRALL-ClassicBeta1"), "Thrall", "own realm dropped")
  eq(ns.Name("Thrall-Realm 4 PvP"), "Thrall", "any realm is: names are unique here")
  eq(ns.Name("vex  ashfall"), "Vex Ashfall", "a first name and a surname are one name")
  eq(ns.Name("Vex Ashfall-ClassicBeta1"), "Vex Ashfall", "with a realm")
  eq(ns.Name("Vex-Ashfall"), "Vex Ashfall", "or as some lists write it")
  check(ns.Name("Vex Ashfall") ~= ns.Name("Vex Emberly"), "and two who share a first name are two")
  eq(ns.Name("  "), nil, "blank")
end)

test("stock goes to the oldest order first", function()
  reset()
  client.now = client.now + 10
  order("Thrall", { [TITANS] = 3 })
  client.now = client.now + 10
  order("Jaina", { [TITANS] = 3 })
  client.bags[TITANS] = 4
  local open = Ledger.Open()
  eq(open[1].who, "Thrall", "oldest first")
  eq(open[1].ready, 3, "all of the first")
  eq(open[2].ready, 1, "one of the second")
  eq(open[1].paid, false, "no mats in")
end)

test("removing an entry and forgetting a raider", function()
  reset()
  local e = Ledger.Items("in", "Thrall", GROMSBLOOD, 30)
  Ledger.Items("in", "Jaina", OIL, 5)
  Ledger.Remove(e.id)
  eq(Ledger.Account("Thrall"), nil, "nothing left of Thrall")
  eq(Ledger.Forget("jaina"), 1, "one entry")
  eq(#ns.Db().log, 0, "an empty log")
end)

test("finding items from what's typed", function()
  eq(Catalog.Find("flask titans", true), TITANS, "words")
  eq(Catalog.Find("Arcane Elixir", true), 9155, "an exact name beats a longer one")
  eq(Catalog.Find("gromsblood"), GROMSBLOOD, "a herb")
  eq(Catalog.Find("gromsblood", true), nil, "a herb isn't crafted")
  local id, maybe = Catalog.Find("flask", true)
  eq(id, nil, "ambiguous")
  check(#maybe > 3, "with candidates")
  local items = Catalog.ParseItems("5 flask of the titans, 10x |cffffffff|Hitem:13452::::::::60:::::|h[Elixir of the Mongoose]|h|r", true)
  eq(#items, 2, "two parts")
  eq(items[1].item, TITANS, "the flask")
  eq(items[1].n, 5, "five")
  eq(items[2].item, MONGOOSE, "the link")
  eq(items[2].n, 10, "ten")
  items = Catalog.ParseItems("2 |cnIQ1:|Hitem:13510::|h[Flask of the Titans]|h|r 3 |Hitem:13452::|h[Elixir of the Mongoose]|h", true)
  eq(#items, 2, "links side by side")
  eq(items[2].n, 3, "three of the second")
  local none, why = Catalog.ParseItems("5 flask", true)
  eq(none, nil, "ambiguous")
  check(why:find("could be", 1, true), why)
end)
