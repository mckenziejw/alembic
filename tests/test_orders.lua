-- Alembic's board across a guild: three game clients, two alchemists and a raider, kept in step
-- over the guild's addon channel.
local TITANS, GROMSBLOOD, OIL, LOTUS = 13510, 8846, 13423, 13468
local MONGOOSE, WISDOM = 13452, 13511
local TITANS_RECIPE, MONGOOSE_RECIPE, WISDOM_RECIPE = 17635, 17571, 17636

-- Each client knows its own recipes: IsPlayerSpell answers for whoever is asked.
local knows = {}
local function client_(name, recipes)
  local w = world(name)
  knows[name] = recipes or {}
  client.known = knows[name]
  w.ns = loadAddon(ALEMBIC_ROOT)
  return w
end
local function as(w)
  enter(w)
  client.known = knows[w.name]
  return w.ns
end
-- flush() runs timers in whichever world set them; IsPlayerSpell must follow.
local realIsPlayerSpell = IsPlayerSpell
function IsPlayerSpell(id)
  local first, surname = UnitName("player")
  return (knows[surname and (first .. " " .. surname) or first] or {})[id] == true
end

local alch = client_("Alch", { [TITANS_RECIPE] = true, [MONGOOSE_RECIPE] = true })
local brew = client_("Brew", { [TITANS_RECIPE] = true, [WISDOM_RECIPE] = true })
local thrall = client_("Thrall")
flush()

local function order(w, id)
  return w.ns.Orders.Get(id)
end

test("the menu is what the alchemists can make, and says who", function()
  local ns = as(thrall)
  local menu = ns.Orders.Menu()
  eq(#menu, 3, "three consumables between them")
  local by = {}
  for _, m in ipairs(menu) do by[m.item] = table.concat(m.crafters, "+") end
  eq(by[TITANS], "Alch+Brew", "both make the flask")
  eq(by[MONGOOSE], "Alch", "one makes the elixir")
  eq(by[WISDOM], "Brew", "the other the wisdom flask")
  check(not ns.Orders.IsCrafter(), "Thrall is no alchemist")
  check(as(alch).Orders.IsCrafter(), "Alch is")
end)

local id
test("an order reaches everyone's board, and tells the alchemists", function()
  client.chat = {}
  local ns = as(thrall)
  local o = assert(ns.Orders.Place({ [TITANS] = 2, [MONGOOSE] = 5 }))
  id = o.id
  as(alch)
  flush()
  local seen = order(alch, id)
  check(seen, "on Alch's board")
  eq(seen.who, "Thrall", "from Thrall")
  eq(seen.items[MONGOOSE], 5, "with what was ordered")
  eq(seen.status, "open", "open")
  check(chatText():find("New order from Thrall: 5 Elixir of the Mongoose, 2 Flask of the Titans", 1, true), chatText())
  check(order(brew, id), "and on Brew's")
end)

test("an order no single alchemist can make is shared out, each picking up their items", function()
  local SILVERSAGE = 13465
  local o = assert(as(thrall).Orders.Place({ [MONGOOSE] = 3, [WISDOM] = 1 }))
  flush()
  local _, why = thrall.ns.Orders.Place({ [13512] = 1 })
  check(why:find("no alchemist makes", 1, true), why)
  -- Alch takes what Alch can make: the elixirs
  client.chat = {}
  assert(as(alch).Orders.Claim(o.id))
  as(thrall)
  flush()
  local t = order(thrall, o.id)
  eq(t.makers[MONGOOSE], "Alch", "the elixirs are Alch's")
  eq(t.makers[WISDOM], nil, "the flask is still on offer")
  eq(t.status, "open", "so the order is still open")
  eq(thrall.ns.Orders.StatusText(t), "partly picked up", "and says so")
  check(chatText():find("Alch picked up 3 Elixir of the Mongoose from your order. Mail them: ", 1, true), chatText())
  eq(thrall.ns.Orders.Short(t, "Alch")[SILVERSAGE], 6, "what to mail Alch")
  local _, taken = as(brew).Orders.Claim(o.id, MONGOOSE)
  check(taken:find("Alch has it", 1, true), taken)
  -- Brew takes just the flask, by name
  client.chat = {}
  assert(as(brew).Orders.Claim(o.id, WISDOM))
  as(thrall)
  flush()
  t = order(thrall, o.id)
  eq(t.makers[WISDOM], "Brew", "the flask is Brew's")
  eq(t.status, "claimed", "all picked up")
  eq(table.concat(thrall.ns.Orders.Crafters(t), "+"), "Alch+Brew", "two alchemists")
  check(chatText():find("Brew picked up 1 Flask of Distilled Wisdom from your order. Mail them: ", 1, true), chatText())
  check(next(thrall.ns.Orders.Short(t, "Brew")), "what to mail Brew")
  eq(thrall.ns.Orders.Short(t, "Alch")[SILVERSAGE], 6, "Alch's part is as it was")
  eq(thrall.ns.Orders.Short(t, "Brew")[SILVERSAGE], nil, "and isn't asked of Brew's")
  -- each delivers their own; it's done when both have
  as(alch)
  client.letter = { items = { { MONGOOSE, 3 } } }
  fire("MAIL_SEND_INFO_UPDATE")
  SendMail("Thrall", "elixirs", "")
  flush()
  eq(order(brew, o.id).sent[MONGOOSE], 3, "Brew sees Alch's elixirs have gone")
  eq(order(brew, o.id).status, "claimed", "but the order isn't done")
  check(next(order(brew, o.id).short.Brew), "and Brew's part survived Alch's writing")
  -- Brew puts the flask back; Alch can't make it, so it waits
  client.chat = {}
  assert(as(brew).Orders.Release(o.id, WISDOM))
  as(thrall)
  flush()
  t = order(thrall, o.id)
  eq(t.status, "open", "open again")
  eq(t.makers[WISDOM], nil, "the flask is back on the board")
  eq(t.short.Brew, nil, "and nothing is owed to Brew")
  check(chatText():find("Brew put 1 Flask of Distilled Wisdom from your order back on the board", 1, true), chatText())
  eq(#brew.ns.Ledger.Open(), 0, "nothing for Brew to make")
  -- and picks it up again and delivers
  assert(as(brew).Orders.Claim(o.id))
  flush()
  client.chat = {}
  client.letter = { items = { { WISDOM, 1 } } }
  fire("MAIL_SEND_INFO_UPDATE")
  SendMail("Thrall", "flask", "")
  as(thrall)
  flush()
  eq(order(thrall, o.id).status, "done", "done once both parts have gone")
  eq(order(alch, o.id).status, "done", "on Alch's board too")
  check(chatText():find("Your order (3 Elixir of the Mongoose, 1 Flask of Distilled Wisdom) has been sent", 1, true), chatText())
end)

test("two alchemists picking up different items at the same moment both keep theirs", function()
  local o = assert(as(thrall).Orders.Place({ [MONGOOSE] = 1, [WISDOM] = 1 }))
  flush()
  -- Neither has heard the other when they click.
  assert(as(alch).Orders.Claim(o.id))
  enter(brew)
  client.known = knows.Brew
  assert(brew.ns.Orders.Claim(o.id))
  flush()
  for _, w in ipairs({ alch, brew, thrall }) do
    local seen = order(w, o.id)
    eq(seen.makers[MONGOOSE], "Alch", w.name .. " has the elixir as Alch's")
    eq(seen.makers[WISDOM], "Brew", w.name .. " has the flask as Brew's")
    eq(seen.status, "claimed", w.name .. " has it all picked up")
    check(next(seen.short.Alch) and next(seen.short.Brew), w.name .. " knows what to mail each")
  end
  assert(as(thrall).Orders.Cancel(o.id))
  flush()
  eq(order(alch, o.id).status, "cancelled", "cancelled")
end)

test("an alchemist can only pick up what they can make", function()
  local ns = as(brew)
  local ok, why = ns.Orders.Claim(id, MONGOOSE)
  eq(ok, nil, "Brew can't")
  check(why:find("Elixir of the Mongoose", 1, true), why)
  eq(order(brew, id).status, "open", "still open")
end)

test("picking it up tells the raider which mats to mail", function()
  client.chat = {}
  local ns = as(alch)
  assert(ns.Orders.Claim(id))
  as(thrall)
  flush()
  local o = order(thrall, id)
  eq(o.status, "claimed", "claimed")
  eq(table.concat(ns.Orders.Crafters(o), "+"), "Alch", "by Alch")
  eq(ns.Orders.Short(o)[GROMSBLOOD], 60, "gromsblood to send")
  eq(ns.Orders.Short(o)[LOTUS], 2, "lotus to send")
  eq(ns.Orders.Short(o)[8925], 7, "and the vials: two flasks, five elixirs")
  check(chatText():find("Alch picked up your order", 1, true), chatText())
  check(chatText():find("Mail them: 60 Gromsblood", 1, true), chatText())
  -- and the other alchemist can no longer take it
  local ok, why = as(brew).Orders.Claim(id)
  eq(ok, nil, "taken")
  check(why:find("Alch has it", 1, true), why)
end)

test("the alchemist collecting the mats shows on the raider's order", function()
  client.chat = {}
  local ns = as(alch)
  client.mail = { { sender = "Thrall", subject = "mats", items = { { GROMSBLOOD, 20 }, { GROMSBLOOD, 20 }, { GROMSBLOOD, 20 }, { OIL, 20 } } } }
  fire("MAIL_INBOX_UPDATE")
  AutoLootMailItem(1)
  flush()
  as(thrall)
  flush()
  local o = order(thrall, id)
  eq(ns.Orders.Short(o)[GROMSBLOOD], nil, "gromsblood in")
  eq(ns.Orders.Short(o)[OIL], nil, "oil in")
  eq(ns.Orders.Short(o)[LOTUS], 2, "lotus still to come")
  eq(ns.Orders.Short(o)[13465], 10, "and the elixirs' silversage")
  -- the rest arrives, with the mats for the three elixirs Alch sent before any came
  as(alch)
  client.mail = { { sender = "Thrall", subject = "", items = { { LOTUS, 2 }, { 13465, 16 }, { 13466, 16 }, { 8925, 10 } } } }
  fire("MAIL_INBOX_UPDATE")
  client.chat = {}
  AutoLootMailItem(1)
  flush()
  as(thrall)
  eq(next(thrall.ns.Orders.Short(order(thrall, id))), nil, "nothing more to send")
  check(chatText():find("Alch has all the mats for your order", 1, true), chatText())
  eq(thrall.ns.Orders.StatusText(order(thrall, id)), "mats in, being made", "and says so")
end)

test("mailing what was ordered closes it, for everyone", function()
  client.chat = {}
  as(alch)
  client.letter = { items = { { TITANS, 2 } } }
  fire("MAIL_SEND_INFO_UPDATE")
  SendMail("Thrall", "flasks", "")
  flush()
  eq(order(alch, id).status, "claimed", "the elixirs are still to go")
  eq(order(alch, id).sent[TITANS], 2, "two flasks sent")
  client.letter = { items = { { MONGOOSE, 5 } } }
  fire("MAIL_SEND_INFO_UPDATE")
  SendMail("Thrall", "elixirs", "")
  flush()
  eq(order(alch, id).status, "done", "done on Alch's board")
  as(thrall)
  flush()
  eq(order(thrall, id).status, "done", "and on Thrall's")
  check(chatText():find("Your order (5 Elixir of the Mongoose, 2 Flask of the Titans) has been sent", 1, true), chatText())
  eq(order(brew, id).status, "done", "and on Brew's")
  eq(#alch.ns.Ledger.Open(), 0, "nothing left for Alch to deliver")
end)

test("two alchemists picking up the same order at once: one gets it, both agree", function()
  local o = assert(as(thrall).Orders.Place({ [TITANS] = 1 }))
  flush()
  -- Neither has heard the other when they click.
  assert(as(alch).Orders.Claim(o.id))
  enter(brew)
  client.known = knows.Brew
  assert(brew.ns.Orders.Claim(o.id))
  flush()
  local a, b, t = order(alch, o.id), order(brew, o.id), order(thrall, o.id)
  eq(a.makers[TITANS], b.makers[TITANS], "the alchemists agree")
  eq(t.makers[TITANS], a.makers[TITANS], "and so does the raider")
  local loser = a.makers[TITANS] == "Alch" and brew or alch
  eq(#loser.ns.Ledger.Open(), 0, "the one who lost isn't working on it")
  eq(thrall.ns.Orders.Short(t, a.makers[TITANS])[GROMSBLOOD], 30, "and the raider knows what to send")
  eq(next(thrall.ns.Orders.Short(t, loser.name)), nil, "and to whom")
  assert(as(thrall).Orders.Cancel(o.id))
  flush()
end)

test("cancelling tells the alchemist, and only the raider may", function()
  client.chat = {}
  local o = assert(as(thrall).Orders.Place({ [TITANS] = 1 }))
  flush()
  assert(as(brew).Orders.Claim(o.id))
  flush()
  local ok, why = as(alch).Orders.Cancel(o.id)
  eq(ok, nil, "not Alch's to cancel")
  as(brew)
  flush()
  assert(thrall.ns.Orders.Get(o.id))
  enter(thrall)
  assert(thrall.ns.Orders.Cancel(o.id))
  as(brew)
  flush()
  eq(order(brew, o.id).status, "cancelled", "cancelled on Brew's board")
  check(chatText():find("Thrall cancelled their order", 1, true), chatText())
  eq(#brew.ns.Ledger.Open(), 0, "nothing for Brew to make")
end)

test("someone who was offline catches up on logging in, both ways", function()
  brew.online = false
  local o = assert(as(thrall).Orders.Place({ [TITANS] = 3 }))
  flush()
  eq(order(brew, o.id), nil, "Brew missed it")
  -- Meanwhile Brew, alone, learns a recipe; nobody hears.
  as(brew)
  knows.Brew[MONGOOSE_RECIPE] = true
  fire("NEW_RECIPE_LEARNED", MONGOOSE_RECIPE)
  local menuBefore
  for _, m in ipairs(thrall.ns.Orders.Menu()) do
    if m.item == MONGOOSE then menuBefore = table.concat(m.crafters, "+") end
  end
  eq(menuBefore, "Alch", "Thrall hasn't heard of Brew's new recipe")
  -- Brew logs in.
  brew.online = true
  as(brew)
  fire("PLAYER_LOGIN")
  check(order(brew, o.id), "Brew has the order now")
  eq(order(brew, o.id).items[TITANS], 3, "all of it")
  as(thrall)
  local menuAfter
  for _, m in ipairs(thrall.ns.Orders.Menu()) do
    if m.item == MONGOOSE then menuAfter = table.concat(m.crafters, "+") end
  end
  eq(menuAfter, "Alch+Brew", "and Thrall has Brew's new recipe")
  assert(thrall.ns.Orders.Cancel(o.id))
  flush()
end)

test("a busy board goes out no faster than the game allows", function()
  for _, w in ipairs({ alch, brew, thrall }) do w.heard = {} end
  as(thrall)
  local t0 = client.uptime
  for i = 1, 20 do assert(thrall.ns.Orders.Place({ [TITANS] = i })) end
  flush()
  local count = 0
  for _, m in ipairs(alch.heard) do
    if m.from:find("Thrall", 1, true) then count = count + 1 end
  end
  eq(count, 20, "every order arrives")
  check(client.uptime - t0 >= 10, "spread over seconds, not all at once: " .. (client.uptime - t0))
  eq(#alch.ns.Orders.List(function(o) return o.status == "open" end), 20, "and all are on the board")
end)

test("orders drop off every board after thirty days, and can't come back", function()
  local n = #as(alch).Orders.List()
  check(n >= 20, "a full board")
  client.now = client.now + 31 * 86400
  eq(#alch.ns.Orders.List(), 0, "all gone")
  -- A client holding old copies says hello: nobody takes them back.
  as(thrall)
  fire("PLAYER_LOGIN")
  eq(#alch.ns.Orders.List(), 0, "still gone")
  eq(next(thrall.ns.Db().orders), nil, "and cleared from what's saved")
  eq(#alch.ns.Orders.Menu(), 3, "the menu outlives them")
end)

test("no guild: orders stay yours, nothing is sent", function()
  client.inGuild = false
  for _, w in ipairs({ alch, brew, thrall }) do w.heard = {} end
  local ns = as(alch)
  assert(ns.Orders.Place({ [TITANS] = 1 }))
  fire("PLAYER_LOGIN")
  eq(#brew.heard, 0, "silence")
  client.inGuild = true
end)

test("junk on the channel is ignored", function()
  local ns = as(alch)
  local before = #ns.Orders.List()
  for _, text in ipairs({ "", "X;1", "D;;;;", "D;key;1;1;1;o;who", "D;k;1;2;1;x", "D;k;1;1;99;x", "H;1;1;a=b", "Q;Alch;nothing",
    "D;k;1;1;1;o;Thrall;" .. client.now .. ";nonsense;;;13510:1;;;" }) do
    fire("CHAT_MSG_ADDON", "Alembic", text, "GUILD", "Thrall-ClassicBeta1")
  end
  fire("CHAT_MSG_ADDON", "Alembic", "D;k;1;1;1;o;Thrall;" .. client.now .. ";open;;;13510:1;;;", "WHISPER", "Thrall-ClassicBeta1")
  fire("CHAT_MSG_ADDON", "Other", "D;k;1;1;1;o;Thrall;" .. client.now .. ";open;;;13510:1;;;", "GUILD", "Thrall-ClassicBeta1")
  eq(#ns.Orders.List(), before, "nothing came of it")
  eq(#client.errors, 0, "and nothing broke")
  -- Nobody else gets to say what you can make.
  fire("CHAT_MSG_ADDON", "Alembic", "D;m.Alch;" .. (client.now + 5) .. ";1;1;m;", "GUILD", "Thrall-ClassicBeta1")
  check(ns.Orders.IsCrafter(), "still an alchemist")
end)

test("what was saved under first names alone is started afresh, books and kit aside", function()
  local w = world("Oldie")
  knows.Oldie = { [TITANS_RECIPE] = true }
  client.known = knows.Oldie
  AlembicDB = {
    orders = { ["Thrall.old.1"] = { id = "Thrall.old.1", who = "Thrall", at = client.now, rev = 4, status = "claimed", crafter = "Oldie",
      items = { [TITANS] = 2 }, sent = { [TITANS] = 1 }, short = { [GROMSBLOOD] = 30 } } },
    menus = { Vex = { rev = client.now, items = { [TITANS] = true } } }, mine = { Vex = true },
    kit = { [TITANS] = 2 }, log = { { id = 1, at = client.now, k = "gold", who = "Thrall", n = 5 } }, nextId = 2,
  }
  w.ns = loadAddon(ALEMBIC_ROOT)
  flush()
  local db = w.ns.Db()
  eq(order(w, "Thrall.old.1"), nil, "the old board is gone")
  eq(db.menus.Vex, nil, "and the old menus")
  eq(db.mine.Vex, nil, "and whose characters were whose")
  check(db.menus.Oldie and db.mine.Oldie, "this character's are made again")
  eq(db.kit[TITANS], 2, "the kit is kept")
  eq(#db.log, 1, "and the books")
  SlashCmdList.ALEMBIC("")
  flush()
  for _, key in ipairs({ "board", "orders", "accounts", "menu" }) do
    w.ns.Window.SelectTab(key)
    eq(w.ns.Window.Frame().basket:IsShown(), key == "menu", "the basket shows on the menu only: " .. key)
  end
  eq(#client.errors, 0, "nothing broke")
end)

test("a login when the game denies every recipe doesn't take the menu down; an alt shares none of it", function()
  -- Saved data is one file for the account: the alchemist's menu, emptied by such a login.
  local saved = { schema = 2, menus = { Maker = { rev = client.now - 100, items = {} } }, known = { [TITANS_RECIPE] = true } }
  local w = world("Maker")
  knows.Maker = {}
  client.known = knows.Maker
  AlembicDB = saved
  w.ns = loadAddon(ALEMBIC_ROOT)
  flush()
  check(not w.ns.Orders.IsCrafter(), "nothing known yet, nothing claimed")
  eq(saved.known[TITANS_RECIPE], nil, "the account-wide list of recipes is dropped")
  -- the game catches up
  knows.Maker[TITANS_RECIPE] = true
  fire("SPELLS_CHANGED")
  flush()
  check(saved.menus.Maker.items[TITANS], "the menu is back")
  check(alch.ns.Db().menus.Maker and alch.ns.Db().menus.Maker.items[TITANS], "and the guild has it")
  -- and denies everything again
  knows.Maker[TITANS_RECIPE] = nil
  fire("PLAYER_LOGIN")
  fire("SPELLS_CHANGED")
  flush()
  check(saved.menus.Maker.items[TITANS], "the menu stays up")
  check(alch.ns.Db().menus.Maker.items[TITANS], "for the guild too")
  -- an alt on the same account, with the same saved data
  w.online = false
  local alt = world("Alty")
  knows.Alty = {}
  client.known = knows.Alty
  AlembicDB = saved
  alt.ns = loadAddon(ALEMBIC_ROOT)
  flush()
  check(not alt.ns.Orders.IsCrafter(), "the alt is no alchemist")
  local made
  for _, m in ipairs(alt.ns.Orders.Menu()) do
    if m.item == TITANS then made = table.concat(m.crafters, "+") end
  end
  check(made and made:find("Maker", 1, true), "but sees the main's menu: " .. tostring(made))
  eq(#client.errors, 0, "nothing broke")
end)

test("two characters who share a first name are two people", function()
  for _, w in ipairs({ alch, brew, thrall }) do w.online = false end
  -- The alchemist and their alt, on one account: the same saved data.
  local saved = { schema = 2 }
  local main = world("Vex Ashfall")
  knows["Vex Ashfall"] = { [TITANS_RECIPE] = true }
  client.known = knows["Vex Ashfall"]
  AlembicDB = saved
  -- For a moment after logging in the game gives the first name alone.
  client.noSurname = true
  main.ns = loadAddon(ALEMBIC_ROOT)
  eq(main.ns.Me(), "Vex", "asked for long enough, it goes by what it has")
  client.noSurname = false
  fire("SPELLS_CHANGED")
  flush()
  eq(main.ns.Me(), "Vex Ashfall", "the surname arrives")
  check(saved.menus["Vex Ashfall"], "the menu is under the whole name")
  eq(saved.menus.Vex, nil, "and only that")
  check(saved.mine["Vex Ashfall"] and not saved.mine.Vex, "which is marked as yours")
  main.online = false

  local alt = world("Vex Emberly")
  knows["Vex Emberly"] = {}
  client.known = knows["Vex Emberly"]
  AlembicDB = saved
  alt.ns = loadAddon(ALEMBIC_ROOT)
  flush()
  eq(alt.ns.Me(), "Vex Emberly", "the alt is itself")
  check(not alt.ns.Orders.IsCrafter(), "and no alchemist")
  local o = assert(alt.ns.Orders.Place({ [TITANS] = 1 }))
  eq(o.who, "Vex Emberly", "its order is its own")
  eq(alt.ns.Orders.Claim(o.id), nil, "which it can't pick up")
  alt.online = false

  -- Back on the alchemist: the alt's order is there, and the alt's mail counts towards it.
  enter(main)
  client.known = knows["Vex Ashfall"]
  main.online = true
  AlembicDB = saved
  main.ns = loadAddon(ALEMBIC_ROOT)
  flush()
  local ns = main.ns
  assert(ns.Orders.Claim(o.id))
  eq(ns.Orders.Get(o.id).makers[TITANS], "Vex Ashfall", "picked up under the whole name")
  client.mail = { { sender = "Vex Emberly", subject = "mats", items = { { GROMSBLOOD, 20 }, { GROMSBLOOD, 10 }, { OIL, 10 }, { 8925, 1 } } } }
  fire("MAIL_INBOX_UPDATE")
  AutoLootMailItem(1)
  flush()
  local short = ns.Orders.Short(ns.Orders.Get(o.id), "Vex Ashfall")
  eq(short[GROMSBLOOD], nil, "the alt's gromsblood is in")
  eq(short[LOTUS], 1, "the lotus is still to come")
  -- but mail from a character of yours with no order is still left alone
  saved.mine["Vex Banker"] = true
  client.mail = { { sender = "Vex Banker", subject = "", items = { { LOTUS, 1 } } } }
  fire("MAIL_INBOX_UPDATE")
  AutoLootMailItem(1)
  flush()
  eq(ns.Orders.Short(ns.Orders.Get(o.id), "Vex Ashfall")[LOTUS], 1, "your banker's lotus isn't the alt's")
  -- typed corrections take two-word names
  SlashCmdList.ALEMBIC("in vex emberly 1 black lotus")
  eq(next(ns.Orders.Short(ns.Orders.Get(o.id), "Vex Ashfall")), nil, "typed in under the whole name")
  SlashCmdList.ALEMBIC("gold Vex Emberly 5")
  eq(ns.Ledger.Account("Vex Emberly").gold, 50000, "coin too")
  SlashCmdList.ALEMBIC("alias Vex Banker = Vex Emberly")
  eq(ns.Main("vex banker"), "Vex Emberly", "an alt named with =")
  SlashCmdList.ALEMBIC("alias Thrall Bank Thrall Hellscream")
  eq(ns.Main("Thrall Bank"), "Thrall Hellscream", "or as four words")
  SlashCmdList.ALEMBIC("alias Thrall Bank")
  eq(ns.Main("Thrall Bank"), "Thrall Bank", "and undone")
  -- a trade names the other side whole as well
  client.trade = { who = "Vex Emberly" }
  eq(ns.UnitName("NPC"), "Vex Emberly", "the trade partner")
  client.trade = nil
  eq(#client.errors, 0, "nothing broke")
end)

test("a bank sees what its alchemist is short of, and what's left as it posts", function()
  local saved = { schema = 2 }
  local function login(name, recipes, bags)
    local w = world(name)
    knows[name] = recipes
    client.known = recipes
    client.bags, client.mail = bags, {}
    AlembicDB = saved
    w.ns = loadAddon(ALEMBIC_ROOT)
    flush()
    return w.ns
  end
  -- The alchemist: an order for two flasks picked up, a little gromsblood to hand.
  local ns = login("Stock Maker", { [TITANS_RECIPE] = true }, { [GROMSBLOOD] = 10, [8925] = 5 })
  saved.orders["Thrall.w.1"] = { id = "Thrall.w.1", who = "Thrall", at = ns.Now(), rev = 1, status = "open", items = { [TITANS] = 2 },
    makers = {}, sent = {}, short = {} }
  assert(ns.Orders.Claim("Thrall.w.1"))
  SlashCmdList.ALEMBIC("bank stock keeper")
  flush()
  eq(saved.wants["Stock Maker"].items[GROMSBLOOD], 50, "short of fifty gromsblood on them")
  eq(saved.wants["Stock Maker"].items[TITANS], 2, "and the two flasks themselves")
  eq(saved.wants["Stock Maker"].items[8925], nil, "but not vials, which they have")
  SlashCmdList.ALEMBIC("")
  flush()
  local shown = {}
  for _, b in ipairs(ns.Window.Frame().tabs) do
    if b:IsShown() then shown[#shown + 1] = b:GetText() end
  end
  check(not table.concat(shown, ","):find("Send", 1, true), "the alchemist, no bank, has no Send tab")

  -- The bank: holds some of it, and one flask ready made.
  client.chat = {}
  ns = login("Stock Keeper", {}, { [GROMSBLOOD] = 80, [OIL] = 5, [TITANS] = 1, [13465] = 40 })
  eq(saved.wants["Stock Keeper"], nil, "a bank that's no alchemist wants nothing")
  local rows = ns.Catalog.ToSend()
  local by = {}
  for _, r in ipairs(rows) do by[r.item] = r end
  eq(by[GROMSBLOOD].send, 50, "post the fifty they're short of, not all eighty")
  eq(by[OIL].send, 5, "all the oil it has, though they need twenty")
  eq(by[TITANS].send, 1, "and the flask")
  eq(by[13465], nil, "not what nobody needs")
  fire("MAIL_SHOW")
  check(chatText():find("Stock Maker is short of what you hold: post them 50 Gromsblood, 5 Stonescale Oil, 1 Flask of the Titans", 1, true), chatText())
  SlashCmdList.ALEMBIC("")
  flush()
  ns.Window.SelectTab("send")
  local text, hint = ns.Window.Text()
  check(text:find("Gromsblood | Stock Maker | 50 |  | 80 | 50", 1, true), text)
  check(hint:find("What Stock Maker needed", 1, true), hint)
  -- posting some: what's left to post comes down
  client.letter = { items = { { GROMSBLOOD, 20 }, { GROMSBLOOD, 10 } } }
  fire("MAIL_SEND_INFO_UPDATE")
  SendMail("Stock Maker", "mats", "")
  client.bags[GROMSBLOOD] = 50
  flush()
  text = ns.Window.Text()
  check(text:find("Gromsblood | Stock Maker | 50 | 30 | 50 | 20", 1, true), text)
  eq(#client.errors, 0, "nothing broke")
end)

test("whoever is behind hears that a newer version is out, once", function()
  local saved = {}
  local function login(name, version)
    local w = world(name)
    knows[name] = {}
    client.known = knows[name]
    AlembicDB = { schema = 2 }
    w.ns = loadAddon(ALEMBIC_ROOT)
    w.ns.Comm.SetVersion(version)
    flush()
    w.chat = {}
    return w
  end
  local old, new, dev = login("Version Old", "0.2.0"), login("Version New", "v0.10.1"), login("Version Dev", "@project-version@")
  eq(new.ns.Comm.Version(), "0.10.1", "a tag's v is dropped")
  eq(dev.ns.Comm.Version(), nil, "a copy from source has no version")
  -- the old one logs in and says what it has; the new one answers
  enter(old)
  client.chat = {}
  old.ns.Comm.Hello()
  flush()
  local heard = chatText()
  check(heard:find("version 0.10.1 is out (Version New has it) and you have 0.2.0", 1, true), heard)
  local _, times = heard:gsub("is out", "")
  eq(times, 1, "told once")
  -- hearing it again says nothing more
  enter(new)
  new.ns.Comm.Hello()
  enter(old)
  flush()
  _, times = chatText():gsub("is out", "")
  eq(times, 1, "still once")
  -- the newer one and the one from source are told nothing
  local said = {}
  for _, m in ipairs(dev.heard) do
    if m.text:sub(1, 2) == "V;" then said[m.from:match("^[^%-]+")] = m.text end
  end
  eq(said["Version New"], "V;0.10.1", "the new one said its version")
  eq(said["Version Dev"], nil, "the one from source never does")
  eq(#client.errors, 0, "nothing broke")
end)

test("guild notes name the crafters; with none named, every alchemist is one", function()
  local function menuBy(w)
    local by = {}
    for _, m in ipairs(as(w).Orders.Menu()) do by[m.item] = table.concat(m.crafters, "+") end
    return by
  end
  local function tell(notes)
    client.notes = notes
    for _, w in ipairs({ alch, brew, thrall }) do
      as(w)
      fire("GUILD_ROSTER_UPDATE")
    end
    flush()
  end
  for _, w in ipairs({ alch, brew, thrall }) do w.online = true end
  client.guild = { "Alch", "Brew", "Thrall", "Someone Else-Realm 4 PvP" }
  -- notes that say nothing of it: as before
  tell({ Alch = "main tank", Thrall = "dkp 40" })
  eq(as(thrall).Orders.CrafterList(), nil, "nobody named")
  check(menuBy(thrall)[TITANS]:find("Alch+Brew", 1, true), "both on the menu")
  check(as(alch).Orders.IsCrafter(), "Alch an alchemist")
  -- a line naming one of them
  client.chat = {}
  -- an officer note saying so names nobody: only the public one counts
  client.officerNotes = { Alch = "alchemist" }
  tell({ Alch = "main tank" })
  eq(as(thrall).Orders.CrafterList(), nil, "still nobody named")
  tell({ Alch = "main tank", Brew = "Main (Alchemist)", ["Someone Else-Realm 4 PvP"] = "alchemist" })
  eq(table.concat(as(thrall).Orders.CrafterList(), "+"), "Brew+Someone Else", "the names, tidied")
  local by = menuBy(thrall)
  eq(by[TITANS], "Brew", "only Brew makes the flask now")
  check(not (by[MONGOOSE] or ""):find("Alch", 1, true), "and Alch is off the elixir too")
  eq(table.concat(as(thrall).Orders.Makers({ [TITANS] = 1 }), "+"), "Brew", "Brew alone can make an order of it")
  check(not as(alch).Orders.IsCrafter(), "Alch is no longer a crafter")
  check(as(brew).Orders.IsCrafter(), "Brew is")
  check(chatText():find("you aren't one, so you're not on the menu", 1, true), chatText())
  local o = assert(as(thrall).Orders.Place({ [TITANS] = 1 }))
  as(alch)
  flush()
  check(not alch.ns.Orders.CanClaim(alch.ns.Orders.Get(o.id)), "nothing for Alch to pick up")
  local ok, why = alch.ns.Orders.Claim(o.id)
  eq(ok, nil, "and picking up is refused")
  check(why:find("names its crafters", 1, true), why)
  client.chat = {}
  SlashCmdList.ALEMBIC("crafters")
  check(chatText():find("your guild's crafters, from its guild notes: Brew, Someone Else", 1, true), chatText())
  check(chatText():find("not seen with Alembic and an Alchemy recipe yet: Someone Else", 1, true), chatText())
  as(brew)
  flush()
  assert(brew.ns.Orders.Claim(o.id))
  -- a first name alone will do for someone with a surname
  eq(as(thrall).Orders.Designated("Brew Mash"), true, "by first name")
  eq(thrall.ns.Orders.Designated("Alch Mash"), false, "and not otherwise")
  -- the roster not being there yet changes nothing; the notes going does
  local roster, notes = client.guild, client.notes
  client.guild = {}
  tell({})
  check(not as(alch).Orders.IsCrafter(), "no roster is no news")
  client.guild, client.notes = roster, notes
  -- a list passed round by a v0.2.3 copy isn't heard
  as(thrall)
  thrall.ns.Comm.Receive("D;crafters;" .. (thrall.ns.Now() + 5) .. ";1;1;c;Alch", "Brew")
  eq(table.concat(thrall.ns.Orders.CrafterList(), "+"), "Brew+Someone Else", "Thrall goes by the notes")
  tell({ Alch = "main tank" })
  check(as(alch).Orders.IsCrafter(), "Alch is back")
  check(menuBy(thrall)[MONGOOSE]:find("Alch", 1, true), "with the elixir")
  client.chat = {}
  SlashCmdList.ALEMBIC("crafters")
  check(chatText():find("names no crafters", 1, true), chatText())
  client.guild, client.notes, client.officerNotes = {}, {}, {}
  eq(#client.errors, 0, "nothing broke")
end)

test("mats a raider posts are in the mail, on their side only, until the alchemist collects", function()
  local maker = client_("Mail Maker", { [TITANS_RECIPE] = true })
  local raider = client_("Mail Raider")
  flush()
  local o = assert(as(raider).Orders.Place({ [TITANS] = 2 }))
  as(maker)
  flush()
  assert(maker.ns.Orders.Claim(o.id))
  as(raider)
  flush()
  local Orders = raider.ns.Orders
  local function mine() return Orders.Get(o.id) end
  eq(Orders.Short(mine(), "Mail Maker")[GROMSBLOOD], 60, "sixty gromsblood owed")
  -- mail to someone who's owed nothing, and a COD, are nobody's business
  client.chat = {}
  client.letter = { items = { { GROMSBLOOD, 20 } } }
  fire("MAIL_SEND_INFO_UPDATE")
  SendMail("Brew", "a gift", "")
  flush()
  client.letter = { items = { { GROMSBLOOD, 20 } } }
  fire("MAIL_SEND_INFO_UPDATE")
  SetSendMailCOD(100)
  SendMail("Mail Maker", "for a price", "")
  flush()
  eq(next(Orders.InMail(mine(), "Mail Maker")), nil, "nothing in the mail yet")
  -- two stacks of gromsblood and the oil
  client.letter = { items = { { GROMSBLOOD, 20 }, { GROMSBLOOD, 20 }, { OIL, 20 }, { MONGOOSE, 1 } } }
  fire("MAIL_SEND_INFO_UPDATE")
  SendMail("Mail Maker", "mats", "")
  flush()
  local toSend, inMail = Orders.ToSend(mine(), "Mail Maker")
  eq(inMail[GROMSBLOOD], 40, "forty gromsblood in the mail")
  eq(inMail[OIL], 20, "and the oil")
  eq(inMail[MONGOOSE], nil, "but not what wasn't owed")
  eq(toSend[GROMSBLOOD], 20, "twenty still to send")
  eq(toSend[OIL], nil, "no more oil")
  eq(toSend[LOTUS], 2, "the lotus still")
  eq(Orders.Short(mine(), "Mail Maker")[GROMSBLOOD], 60, "the alchemist has counted none of it")
  check(chatText():find("in the mail to Mail Maker for your order: ", 1, true), chatText())
  check(chatText():find("40 Gromsblood", 1, true), chatText())
  eq(next(as(maker).Orders.InMail(maker.ns.Orders.Get(o.id), "Mail Maker")), nil, "the alchemist's copy knows nothing of it")
  -- the alchemist collects: counted, so no longer in the mail
  client.mail = { { sender = "Mail Raider", subject = "mats", items = { { GROMSBLOOD, 20 }, { GROMSBLOOD, 20 }, { OIL, 20 } } } }
  fire("MAIL_INBOX_UPDATE")
  AutoLootMailItem(1)
  flush()
  as(raider)
  flush()
  eq(Orders.Short(mine(), "Mail Maker")[GROMSBLOOD], 20, "twenty owed now")
  toSend, inMail = Orders.ToSend(mine(), "Mail Maker")
  eq(next(inMail), nil, "nothing in the mail")
  eq(toSend[GROMSBLOOD], 20, "and twenty to send")
  -- more than is owed: only what's owed shows
  client.letter = { items = { { GROMSBLOOD, 20 }, { GROMSBLOOD, 10 }, { LOTUS, 2 }, { 8925, 2 } } }
  fire("MAIL_SEND_INFO_UPDATE")
  SendMail("Mail Maker", "the rest", "")
  flush()
  toSend, inMail = Orders.ToSend(mine(), "Mail Maker")
  eq(next(toSend), nil, "nothing more to send")
  eq(inMail[GROMSBLOOD], 20, "the twenty owed, not the thirty posted")
  eq(inMail[LOTUS], 2, "and the lotus")
  -- the order cancelled: nothing is owed, so nothing is noted
  assert(Orders.Cancel(o.id))
  flush()
  eq(next(raider.ns.Db().mailed), nil, "forgotten once nothing is owed")
  eq(#client.errors, 0, "nothing broke")
end)

test("mats seen in the alchemist's mailbox count as in the mail for the raider, however they were posted", function()
  local maker = client_("Box Maker", { [TITANS_RECIPE] = true })
  local raider = client_("Box Raider")
  flush()
  local o = assert(as(raider).Orders.Place({ [TITANS] = 2 }))
  as(maker)
  flush()
  assert(maker.ns.Orders.Claim(o.id))
  as(raider)
  flush()
  local Orders = raider.ns.Orders
  local function mine() return Orders.Get(o.id) end
  local function owes()
    for _, t in ipairs((raider.ns.Todo.List())) do
      if t.kind == "mail" then return t end
    end
  end
  check(owes(), "the raider owes mats")
  -- the raider's copy saw nothing posted (an alt, an old version); the alchemist opens the mailbox
  as(maker)
  client.mail = {
    { sender = "Box Raider", subject = "mats", items = { { GROMSBLOOD, 20 }, { GROMSBLOOD, 20 }, { OIL, 20 } } },
    { sender = "Thrall", subject = "not yours", items = { { GROMSBLOOD, 20 } } },
  }
  fire("MAIL_INBOX_UPDATE")
  fire("MAIL_CLOSED")
  flush()
  as(raider)
  flush()
  local toSend, inMail = Orders.ToSend(mine(), "Box Maker")
  eq(inMail[GROMSBLOOD], 40, "forty gromsblood, as the alchemist's mailbox has it")
  eq(inMail[OIL], 20, "and the oil")
  eq(toSend[GROMSBLOOD], 20, "twenty still to send")
  eq(toSend[OIL], nil, "no more oil")
  check(owes().text:find("20 Gromsblood", 1, true), owes().text)
  eq(Orders.Short(mine(), "Box Maker")[GROMSBLOOD], 60, "none of it counted in yet")
  -- what the raider's own copy saw posted is the same mail, not more
  raider.ns.Db().mailed["Box Raider"] = { ["Box Maker"] = { [GROMSBLOOD] = { n = 40, short = 60, at = raider.ns.Now() } } }
  toSend, inMail = Orders.ToSend(mine(), "Box Maker")
  eq(inMail[GROMSBLOOD], 40, "forty, not eighty")
  raider.ns.Db().mailed = {}
  -- the rest arrives: nothing left to send, so nothing to be reminded of
  as(maker)
  client.mail[3] = { sender = "Box Raider", subject = "rest", items = { { GROMSBLOOD, 20 }, { LOTUS, 2 }, { 8925, 2 } } }
  fire("MAIL_INBOX_UPDATE")
  flush()
  as(raider)
  flush()
  eq(next((Orders.ToSend(mine(), "Box Maker"))), nil, "nothing more to send")
  eq(owes(), nil, "and no to-do for it")
  client.chat = {}
  eq(raider.ns.Todo.Remind(), false, "nor a reminder")
  -- the alchemist takes it all: counted in, and no longer waiting
  as(maker)
  AutoLootMailItem(1)
  AutoLootMailItem(3)
  flush()
  eq(next(maker.ns.Db().waiting["Box Maker"].by), nil, "the alchemist's mailbox holds none of it now")
  as(raider)
  flush()
  eq(next(Orders.Short(mine(), "Box Maker")), nil, "all in")
  eq(next(Orders.InMail(mine(), "Box Maker")), nil, "and nothing in the mail")
  -- nobody else says what's in your mailbox
  as(maker)
  maker.ns.Comm.Receive("D;w.Box Maker;" .. (maker.ns.Now() + 99) .. ";1;1;w;Box Raider:8846=5", "Box Raider")
  eq(next(maker.ns.Db().waiting["Box Maker"].by), nil, "a copy that says otherwise is ignored")
  client.mail = {}
  eq(#client.errors, 0, "nothing broke")
end)

test("consumables a raider collects are marked received before the alchemist's copy says sent", function()
  local maker = client_("Got Maker", { [TITANS_RECIPE] = true })
  local raider = client_("Got Raider")
  flush()
  local o = assert(as(raider).Orders.Place({ [TITANS] = 3 }))
  as(maker)
  flush()
  assert(maker.ns.Orders.Claim(o.id))
  as(raider)
  flush()
  -- the alchemist logs off before the raider hears anything was sent
  maker.online = false
  local Orders = raider.ns.Orders
  local function mine() return Orders.Get(o.id) end
  eq(Orders.Got(mine(), TITANS), 0, "none yet")
  client.chat = {}
  client.mail = { { sender = "Got Maker", subject = "flasks", items = { { TITANS, 2 }, { GROMSBLOOD, 1 } } } }
  fire("MAIL_INBOX_UPDATE")
  AutoLootMailItem(1)
  flush()
  eq(Orders.Got(mine(), TITANS), 2, "two received")
  eq(mine().sent[TITANS], nil, "though nothing is marked sent")
  check(not Orders.AllGot(mine()), "one to come")
  check(chatText():find("received from Got Maker for your order: 2 Flask of the Titans", 1, true), chatText())
  check(not chatText():find("isn't in your books", 1, true), chatText())
  -- the last one, in a mail the game can't put a name to
  client.mail = { { unknown = true, subject = "flask", items = { { TITANS, 5 } } } }
  fire("MAIL_INBOX_UPDATE")
  TakeInboxItem(1, 1)
  flush()
  eq(Orders.Got(mine(), TITANS), 3, "all three, and no more than were ordered")
  check(Orders.AllGot(mine()), "all received")
  eq(#raider.ns.Db().log, 0, "a raider keeps no books")
  -- mail from someone who isn't making it changes nothing
  local second = assert(Orders.Place({ [TITANS] = 1 }))
  client.mail = { { sender = "Brew", subject = "a gift", items = { { TITANS, 1 } } } }
  fire("MAIL_INBOX_UPDATE")
  AutoLootMailItem(1)
  flush()
  eq(Orders.Got(Orders.Get(second.id), TITANS), 0, "nobody has picked the second up")
  eq(#client.errors, 0, "nothing broke")
end)

test("mats collected from a sender the game can't name go to the one raider short of them, or nowhere", function()
  local maker = client_("Named Maker", { [TITANS_RECIPE] = true, [MONGOOSE_RECIPE] = true })
  local one = client_("Raider One")
  local two = client_("Raider Two")
  flush()
  local first = assert(as(one).Orders.Place({ [TITANS] = 1 }))
  local ns = as(maker)
  flush()
  assert(ns.Orders.Claim(first.id))
  local function short(o, item) return ns.Orders.Short(ns.Orders.Get(o.id), "Named Maker")[item] end
  eq(short(first, GROMSBLOOD), 30, "thirty gromsblood owed")
  -- the auction house's mail with no name is still the auction house's
  client.chat = {}
  client.mail = { { unknown = true, subject = "Auction expired: Gromsblood", items = { { GROMSBLOOD, 20 } } } }
  fire("MAIL_INBOX_UPDATE")
  AutoLootMailItem(1)
  flush()
  eq(short(first, GROMSBLOOD), 30, "nothing counted")
  check(not chatText():find("didn't name", 1, true), "and nothing said: " .. chatText())
  -- one raider is short of it: theirs
  client.mail = { { unknown = "Unknown", subject = "mats", money = 5000, items = { { GROMSBLOOD, 20 }, { OIL, 10 } } } }
  fire("MAIL_INBOX_UPDATE")
  AutoLootMailItem(1)
  flush()
  eq(short(first, GROMSBLOOD), 10, "twenty counted as Raider One's")
  eq(short(first, OIL), nil, "and the oil")
  eq(ns.Ledger.Account("Raider One").gold, 5000, "and the coin")
  check(chatText():find("Raider One is the only one short of what's in it, so it's recorded as theirs", 1, true), chatText())
  local last = ns.Db().log[#ns.Db().log]
  check(last.via == "mail?", "marked as a guess in the log")
  -- the name turning up before it's taken needs no guess
  client.mail = { { unknown = true, subject = "mats", items = { { GROMSBLOOD, 5 } } } }
  fire("MAIL_INBOX_UPDATE")
  client.mail[1].unknown, client.mail[1].sender = nil, "Raider One"
  fire("MAIL_INBOX_UPDATE")
  AutoLootMailItem(1)
  flush()
  eq(short(first, GROMSBLOOD), 5, "counted in the ordinary way")
  -- two raiders short of the same thing: nobody's, and said so once
  local second = assert(as(two).Orders.Place({ [TITANS] = 1 }))
  as(maker)
  flush()
  assert(ns.Orders.Claim(second.id))
  client.chat = {}
  client.mail = { { unknown = true, subject = "mats", items = { { GROMSBLOOD, 5 }, { LOTUS, 1 } } } }
  fire("MAIL_INBOX_UPDATE")
  TakeInboxItem(1, 1)
  TakeInboxItem(1, 2)
  flush()
  eq(short(first, GROMSBLOOD), 5, "not counted for one")
  eq(short(second, GROMSBLOOD), 30, "nor the other")
  local _, times = chatText():gsub("didn't name who sent that mail, so it isn't in your books", "")
  eq(times, 1, "said once for the mail")
  eq(#client.errors, 0, "nothing broke")
end)

test("whoever orders keeps a diary of what went to their alchemist and what came back", function()
  local maker = client_("Diary Maker", { [TITANS_RECIPE] = true })
  local raider = client_("Diary Raider")
  flush()
  local o = assert(as(raider).Orders.Place({ [TITANS] = 2 }))
  as(maker)
  flush()
  assert(maker.ns.Orders.Claim(o.id))
  as(raider)
  flush()
  local function diary()
    local out = {}
    for _, e in ipairs(raider.ns.Db().diary) do
      out[#out + 1] = table.concat({ e.k, e.who, tostring(e.item or "coin"), e.n, e.via, e.me }, " ")
    end
    return table.concat(out, "; ")
  end
  eq(diary(), "", "nothing yet")
  -- mats and coin posted to the alchemist
  client.letter = { items = { { GROMSBLOOD, 20 }, { GROMSBLOOD, 20 }, { OIL, 20 } } }
  fire("MAIL_SEND_INFO_UPDATE")
  SetSendMailMoney(50000)
  SendMail("Diary Maker", "mats", "")
  flush()
  check(diary():find("out Diary Maker " .. GROMSBLOOD .. " 40 mail Diary Raider", 1, true), diary())
  check(diary():find("out Diary Maker " .. OIL .. " 20 mail Diary Raider", 1, true), diary())
  check(diary():find("gold Diary Maker coin -50000 mail Diary Raider", 1, true), diary())
  -- mail to anyone else, and a COD, are not the order's business
  local n = #raider.ns.Db().diary
  client.letter = { items = { { GROMSBLOOD, 20 } } }
  fire("MAIL_SEND_INFO_UPDATE")
  SetSendMailMoney(0)
  SendMail("Brew", "a gift", "")
  flush()
  client.letter = { items = { { GROMSBLOOD, 20 } } }
  fire("MAIL_SEND_INFO_UPDATE")
  SetSendMailCOD(100)
  SendMail("Diary Maker", "for a price", "")
  flush()
  SetSendMailCOD(0)
  eq(#raider.ns.Db().diary, n, "neither is written down")
  -- what they collect from the alchemist: the flasks, and anything else in the mail
  client.mail = { { sender = "Diary Maker", subject = "flasks", items = { { TITANS, 2 }, { GROMSBLOOD, 3 } } } }
  fire("MAIL_INBOX_UPDATE")
  AutoLootMailItem(1)
  flush()
  check(diary():find("in Diary Maker " .. TITANS .. " 2 mail", 1, true), diary())
  check(diary():find("in Diary Maker " .. GROMSBLOOD .. " 3 mail", 1, true), diary())
  -- a trade, both ways
  client.trade = { who = "Diary Maker", mine = { { LOTUS, 2 } }, theirs = { { OIL, 4 } }, myMoney = 10000, theirMoney = 0 }
  fire("TRADE_SHOW")
  fire("TRADE_ACCEPT_UPDATE", 1, 1)
  fire("TRADE_CLOSED")
  fire("UI_INFO_MESSAGE", LE_GAME_ERR_TRADE_COMPLETE, ERR_TRADE_COMPLETE)
  check(diary():find("out Diary Maker " .. LOTUS .. " 2 trade", 1, true), diary())
  check(diary():find("in Diary Maker " .. OIL .. " 4 trade", 1, true), diary())
  check(diary():find("gold Diary Maker coin -10000 trade", 1, true), diary())
  -- leftovers sent back once the order is done still count: it was their alchemist
  raider.ns.Orders.Get(o.id).status = "done"
  client.mail = { { sender = "Diary Maker", subject = "spare", items = { { GROMSBLOOD, 7 } } } }
  fire("MAIL_INBOX_UPDATE")
  TakeInboxItem(1, 1)
  flush()
  check(diary():find("in Diary Maker " .. GROMSBLOOD .. " 7 mail", 1, true), diary())
  eq(#raider.ns.Db().log, 0, "and none of it is books")
  -- the alchemist's side is their books, not a diary
  as(maker)
  eq(#maker.ns.Db().diary, 0, "the alchemist's diary is empty")
  eq(#client.errors, 0, "nothing broke")
end)
