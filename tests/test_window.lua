-- Alembic's window: what a raider sees, what an alchemist sees, and that every tab draws and acts.
local ALLOWED = { AlembicDB = true, SLASH_ALEMBIC1 = true, SLASH_ALEMBIC2 = true, AlembicFrame = true,
  AlembicMinimapButton = true, Alembic_OnAddonCompartmentClick = true, AlembicToast = true }
local before = {}
for k in pairs(_G) do before[k] = true end

local ns = loadAddon(ALEMBIC_ROOT)
local Ledger, Orders, Window = ns.Ledger, ns.Orders, ns.Window
local TITANS, GROMSBLOOD, OIL, LOTUS, MONGOOSE = 13510, 8846, 13423, 13468, 13452
local TITANS_RECIPE, MONGOOSE_RECIPE = 17635, 17571

-- Another alchemist's menu, heard from the guild.
fire("CHAT_MSG_ADDON", "Alembic", "D;m.Brew;" .. client.now .. ";1;1;m;13510,13511", "GUILD", "Brew-ClassicBeta1")
ns.Db().settings.toured = true -- the walkthrough has a test of its own
SlashCmdList.ALEMBIC("")
flush()
local frame = Window.Frame()

local orders = 0
local function order(who, items)
  orders = orders + 1
  client.now = client.now + 1
  local o = { id = who .. "." .. orders, who = who, at = ns.Now(), rev = 1, status = "open", items = items, makers = {}, sent = {}, short = {} }
  ns.Db().orders[o.id] = o
  ns.Changed()
  return o
end

local function tabText(key)
  Window.SelectTab(key)
  return Window.Text()
end

local function tabsShown()
  local out = {}
  for _, b in ipairs(frame.tabs) do
    if b:IsShown() then out[#out + 1] = b:GetText() end
  end
  return table.concat(out, ", ")
end

local function rowFor(pick)
  for _, row in ipairs(Window.Rows()) do
    if row:IsShown() and row.data and pick(row.data) then return row end
  end
end

local function action(title)
  for _, b in ipairs(frame.actions) do
    if b:IsShown() and b:GetText() == title then return b end
  end
end

test("a raider sees the menu, their orders and the board", function()
  check(frame:IsShown(), "shown")
  eq(tabsShown(), "To do, Menu, My orders, Board, Log, Settings", "six tabs")
  -- The Log is their diary: no books, no box to type entries in, no views to choose between.
  local noted = Ledger.Note({ k = "out", who = "Brew", item = GROMSBLOOD, n = 20, via = "mail" })
  local text, hint = tabText("log")
  check(text:find("Brew | you sent 20 Gromsblood | mail", 1, true), text)
  check(not frame.entry:IsShown(), "nothing to type")
  check(not frame.views[1]:IsShown(), "one view")
  Ledger.Remove(noted.id)
  text, hint = tabText("log")
  check(hint:find("What you send an alchemist", 1, true), hint)
  eq(#ns.Db().diary, 0, "deleted")
  Window.SelectTab("menu")
  local text = Window.Text()
  check(text:find("Flask of the Titans | Brew | ", 1, true), text)
  check(text:find("Flask of Distilled Wisdom | Brew", 1, true), text)
  check(not frame.detail:IsShown(), "nothing opened yet")
  local lines, note = Window.BasketText()
  eq(lines, "", "an empty basket")
  check(note:find("Nothing in it yet", 1, true), note)
end)

test("clicking a consumable opens it: icon, what it does, what it takes", function()
  client.icons = { [TITANS] = "titans-icon" }
  client.itemSpells = { [TITANS] = 17626 }
  client.spellText = { [17626] = "Increases your maximum health by 1200 for 2 hrs." }
  client.ah[LOTUS] = { 500000, 0 }
  local d = frame.detail
  rowFor(function(m) return m.item == TITANS end):Click("LeftButton")
  check(d:IsShown(), "opened")
  eq(d.icon:GetTexture(), "titans-icon", "the item's icon")
  eq(d.name:GetText(), "Flask of the Titans", "name")
  eq(d.makers:GetText(), "Made by Brew", "who makes it")
  eq(d.effect:GetText(), "Increases your maximum health by 1200 for 2 hrs.", "what it does")
  eq(d.qty:GetText(), "1", "starts at one")
  check(d.mats:GetText():find("Mats for 1:  30 Gromsblood, 10 Stonescale Oil, 1 Black Lotus", 1, true), d.mats:GetText())
  check(d.mats:GetText():find("about 50g", 1, true), d.mats:GetText())
  eq(d.add:GetText(), "Add to basket", "add")
  check(not d.remove:IsShown(), "nothing to remove")
  -- fewer rows fit under it
  local shown = 0
  for _, row in ipairs(Window.Rows()) do
    if row:IsShown() then shown = shown + 1 end
  end
  check(shown <= ns.Setting("rows") - 6, "the list makes room: " .. shown)
  d.iconButton:Run("OnEnter")
  -- clicking it again shuts it
  rowFor(function(m) return m.item == TITANS end):Click("LeftButton")
  check(not d:IsShown(), "shut")
  eq(next(ns.Db().orders), nil, "and nothing was ordered")
  client.ah[LOTUS] = nil
end)

test("filling a basket and ordering", function()
  local flask = rowFor(function(m) return m.item == TITANS end)
  check(not action("Place order"):IsEnabled(), "nothing to order yet")
  local d = frame.detail
  flask:Click("LeftButton")
  -- typing a quantity
  d.qty:SetText("4")
  d.qty:Run("OnTextChanged")
  check(d.mats:GetText():find("Mats for 4:  120 Gromsblood, 40 Stonescale Oil, 4 Black Lotus", 1, true), d.mats:GetText())
  -- the steppers; with shift, five
  d.more:Click()
  eq(d.qty:GetText(), "5", "one more")
  client.shift = true
  d.more:Click()
  client.shift = false
  d.less:Click()
  eq(d.qty:GetText(), "9", "five more, one less")
  d.qty:SetText("")
  d.qty:Run("OnTextChanged")
  check(not d.add:IsEnabled(), "nothing typed, nothing to add")
  d.qty:SetText("6")
  d.qty:Run("OnEnterPressed")
  check(not d:IsShown(), "adding shuts it")
  local text = Window.Text()
  check(text:find("Flask of the Titans | Brew | 6", 1, true), text)
  local lines, note = Window.BasketText()
  eq(lines, "Flask of the Titans = 6\nMats you'll mail\nGromsblood = 180\nStonescale Oil = 60\nBlack Lotus = 6\nCrystal Vial = 6", "the basket")
  check(note:find("Can be made by Brew.", 1, true), note)
  eq(frame.basket.count:GetText(), "6 of 1 kind", "count")
  check(action("Place order"):IsEnabled(), "can order")
  -- opening it again starts from what's in the basket, and can change or remove it
  flask = rowFor(function(m) return m.item == TITANS end)
  flask:Click("LeftButton")
  eq(d.qty:GetText(), "6", "what's in the basket")
  eq(d.add:GetText(), "Update basket", "update")
  check(not d.add:IsEnabled(), "nothing changed yet")
  check(d.remove:IsShown(), "can remove")
  d.remove:Click()
  eq(Window.BasketText(), "", "removed")
  -- the basket's own lines: click to open on the menu, x to take out
  rowFor(function(m) return m.item == TITANS end):Click("LeftButton")
  d.qty:SetText("2")
  d.add:Click()
  local wisdom = rowFor(function(m) return m.item ~= TITANS end)
  wisdom:Click("LeftButton")
  d.add:Click()
  eq(frame.basket.count:GetText(), "3 of 2 kinds", "two kinds")
  local line = frame.basket.lines[1]
  eq(line.left:GetText(), "Flask of Distilled Wisdom", "by name")
  line.drop:Click()
  eq(frame.basket.count:GetText(), "2 of 1 kind", "taken out")
  frame.entry:SetText("wisdom")
  frame.entry:Run("OnTextChanged")
  frame.basket.lines[1]:Click()
  check(d:IsShown() and d.item == TITANS, "opened from the basket, past the search")
  eq(frame.entry:GetText(), "", "the search is cleared")
  d.qty:SetText("6")
  d.add:Click()
  -- the search box narrows the menu
  frame.entry:SetText("wisdom")
  frame.entry:Run("OnTextChanged")
  text = Window.Text()
  check(text:find("Distilled Wisdom", 1, true) and not text:find("Titans", 1, true), text)
  frame.entry:SetText("")
  frame.entry:Run("OnTextChanged")
  action("Place order"):Click()
  flush()
  local mine = Orders.List(function(o) return o.who == "Tester" end)
  eq(#mine, 1, "one order")
  eq(mine[1].items[TITANS], 6, "six flasks")
  local _, said = Window.Text()
  check(said:find("Ordered", 1, true), said)
  text = tabText("orders")
  check(text:find("6 Flask of the Titans | waiting for an alchemist |  |  | ", 1, true), text)
end)

test("an order picked up shows who to mail and what; then it can be cancelled", function()
  local o = Orders.List(function(o) return o.who == "Tester" end)[1]
  fire("CHAT_MSG_ADDON", "Alembic", string.format("D;%s;5;1;1;o;Tester;%d;claimed;Brew;;13510:6;13510:Brew;;Brew=8846:180,13423:60,13468:6", o.id, o.at),
    "GUILD", "Brew-ClassicBeta1")
  local text = tabText("orders")
  check(text:find("6 Flask of the Titans | waiting on mats | Brew | 180 Gromsblood, 60 Stonescale Oil, 6 Black Lotus", 1, true), text)
  rowFor(function() return true end):Run("OnEnter")
  check(tooltipText():find("Still to mail Brew: 180 Gromsblood", 1, true), tooltipText())
  rowFor(function() return true end):Click("LeftButton")
  -- opened, it says who is making what and what to mail them
  local opened = Window.OrderText()
  check(opened:find("Tester's order, placed just now", 1, true), opened)
  check(opened:find("6 Flask of the Titans | Brew", 1, true), opened)
  check(opened:find("Still to mail Brew: 180 Gromsblood, 60 Stonescale Oil, 6 Black Lotus", 1, true), opened)
  check(not opened:find("[", 1, true), "a raider gets no buttons: " .. opened)
  action("Cancel order"):Click()
  flush()
  eq(Orders.Get(o.id).status, "cancelled", "cancelled")
  check(not action("Cancel order"):IsEnabled(), "and can't be cancelled twice")
end)

test("the board, to a raider, has no buttons", function()
  order("Thrall", { [TITANS] = 2, [MONGOOSE] = 5 })
  local text = tabText("board")
  check(text:find("Thrall | 5 Elixir of the Mongoose, 2 Flask of the Titans | waiting for an alchemist", 1, true), text)
  check(not text:find("Tester", 1, true), "cancelled orders aren't on it")
  eq(action("Pick up all"), nil, "no pick up")
  rowFor(function(r) return r.who == "Thrall" end):Click("LeftButton")
  local opened = Window.OrderText()
  check(opened:find("5 Elixir of the Mongoose | not picked up", 1, true), opened)
  check(not opened:find("[", 1, true), "nor in the opened order: " .. opened)
  rowFor(function(r) return r.who == "Thrall" end):Click("LeftButton")
  eq(Window.OrderText(), nil, "clicking again shuts it")
end)

test("learning alchemy brings the alchemist's tabs", function()
  client.known[TITANS_RECIPE], client.known[MONGOOSE_RECIPE] = true, true
  fire("NEW_RECIPE_LEARNED", TITANS_RECIPE)
  eq(tabsShown(), "To do (1), Menu, My orders, Board, Craft, Mats, Stock, My kit, Accounts, Log, Settings", "all eleven")
  local text = tabText("menu")
  check(text:find("Flask of the Titans | Brew, Tester", 1, true), text)
end)

test("an alchemist picks an order up off the board, and can put it back", function()
  Window.SelectTab("board")
  local o = Orders.List(function(o) return o.who == "Thrall" end)[1]
  local function line(item)
    for _, l in ipairs(frame.order.lines) do
      if l:IsShown() and l.item == item then return l end
    end
  end
  check(not action("Pick up all"):IsEnabled(), "nothing selected")
  rowFor(function(r) return r.who == "Thrall" end):Click("LeftButton")
  check(action("Pick up all"):IsEnabled(), "can pick up")
  check(not action("Put back"):IsEnabled(), "can't put back what isn't yours")
  -- the opened order has a button for each item
  local opened = Window.OrderText()
  check(opened:find("5 Elixir of the Mongoose | not picked up [Pick up]", 1, true), opened)
  check(opened:find("2 Flask of the Titans | not picked up [Pick up]", 1, true), opened)
  line(TITANS).act:Click()
  flush()
  eq(o.makers[TITANS], "Tester", "the flasks are yours")
  eq(o.makers[MONGOOSE], nil, "the elixirs are still on the board")
  local text, hint = Window.Text()
  check(hint:find("Thrall is being told to mail you: 60 Gromsblood, 20 Stonescale Oil, 2 Black Lotus, 2 Crystal Vial.", 1, true), hint)
  check(text:find("Thrall | 5 Elixir of the Mongoose, 2 Flask of the Titans | partly picked up | Tester", 1, true), text)
  opened = Window.OrderText()
  check(opened:find("2 Flask of the Titans | you [Put back]", 1, true), "it stays open: " .. tostring(opened))
  check(opened:find("5 Elixir of the Mongoose | not picked up [Pick up]", 1, true), opened)
  check(opened:find("Thrall has still to mail you: 60 Gromsblood", 1, true), opened)
  -- another alchemist takes the elixirs
  fire("CHAT_MSG_ADDON", "Alembic", string.format("D;%s;%d;1;1;o;Thrall;%d;claimed;Brew;;13452:5,13510:2;13452:Brew,13510:Tester;;Brew=13465:10,13466:10/Tester=8846:60,13423:20,13468:2",
    o.id, o.rev + 1, o.at), "GUILD", "Brew-ClassicBeta1")
  flush()
  o = Orders.Get(o.id)
  opened = Window.OrderText()
  check(opened:find("5 Elixir of the Mongoose | Brew", 1, true) and not opened:find("Brew [", 1, true), opened)
  check(opened:find("Still to mail Brew: 10 ", 1, true), opened)
  check(not action("Pick up all"):IsEnabled(), "nothing left to pick up")
  text = Window.Text()
  check(text:find("waiting on mats | Brew, Tester", 1, true), text)
  -- Brew puts them back; putting yours back too, then taking the lot
  fire("CHAT_MSG_ADDON", "Alembic", string.format("D;%s;%d;1;1;o;Thrall;%d;open;Brew;;13452:5,13510:2;13510:Tester;;Tester=8846:60,13423:20,13468:2",
    o.id, o.rev + 1, o.at), "GUILD", "Brew-ClassicBeta1")
  flush()
  o = Orders.Get(o.id)
  line(TITANS).act:Click()
  flush()
  eq(o.makers[TITANS], nil, "put back")
  eq(o.status, "open", "back on the board")
  action("Pick up all"):Click()
  flush()
  eq(o.status, "claimed", "all picked up")
  eq(o.makers[MONGOOSE], "Tester", "elixirs and all")
  action("Put back"):Click()
  flush()
  eq(next(o.makers), nil, "and all put back")
  action("Pick up all"):Click()
  flush()
  eq(o.status, "claimed", "and picked up again")
  rowFor(function(r) return r.who == "Thrall" end):Click("LeftButton") -- shut, as the next tests expect
end)

test("the alchemist's tabs follow the books", function()
  client.ah[GROMSBLOOD] = { 100, 0 }
  Ledger.Items("in", "Thrall", GROMSBLOOD, 60)
  Ledger.Items("in", "Thrall", OIL, 20)
  client.bags[TITANS] = 1
  flush()
  local text = tabText("accounts")
  check(text:find("Thrall | 7 | 1 | 4 kinds short | 100g+ |  | 100g | just now", 1, true), text)
  text = tabText("craft")
  check(text:find("Flask of the Titans | Thrall | 2 | 1 | 1 | 0", 1, true), text)
  check(text:find("Elixir of the Mongoose | Thrall | 5 |  | 5 | 0", 1, true), text)
  text = tabText("mats")
  check(text:find("Gromsblood | 30 |  |  | 30 | 30s 00c | auction", 1, true), text)
  check(text:find("Crystal Vial | 6 |  |  | 6 | 30s 00c | vendor", 1, true), text)
  text = tabText("log")
  check(text:find("Thrall | sent you 20 Stonescale Oil | manual", 1, true), text)
  -- An alchemist's Log has their books and, apart, the diary of their own orders.
  check(frame.entry:IsShown(), "the books take typed entries")
  eq(frame.views[1]:GetText(), "My books", "books first")
  Ledger.Note({ k = "in", who = "Brew", item = MONGOOSE, n = 5, via = "mail" })
  frame.views[2]:Click()
  flush()
  text = Window.Text()
  check(text:find("Brew | sent you 5 Elixir of the Mongoose | mail", 1, true), text)
  check(not text:find("Stonescale Oil", 1, true), "and not the books: " .. text)
  check(not frame.entry:IsShown(), "nothing to type on the diary")
  frame.views[1]:Click()
  flush()
  check(not Window.Text():find("Elixir of the Mongoose", 1, true), "nor the diary in the books")
  ns.Db().diary = {}
  eq(#client.errors, 0, "no errors")
end)

test("what a bank alt holds counts as stock, once it's named as a bank", function()
  local db = ns.Db()
  -- each character writes down what it holds
  client.bags[GROMSBLOOD] = 4
  fire("BAG_UPDATE_DELAYED")
  flush()
  eq(db.stock.Tester.items[GROMSBLOOD], 4, "this character's is written down")
  eq(db.stock.Tester.items[TITANS], 1, "consumables too")
  -- as the bank alt did, last time it was on
  db.stock["Tester Bank"] = { at = ns.Now() - 7200, items = { [GROMSBLOOD] = 20, [MONGOOSE] = 2 } }
  local text, hint = tabText("mats")
  check(text:find("Gromsblood | 30 | 4 |  | 26 | 26s 00c | auction", 1, true), "not counted until it's named: " .. text)
  check(hint:find("/alem bank <name>", 1, true), hint)
  client.chat = {}
  SlashCmdList.ALEMBIC("bank tester bank")
  flush()
  check(chatText():find("Tester Bank's bags and bank count towards your stock", 1, true), chatText())
  text = tabText("mats")
  check(text:find("Gromsblood | 30 | 24 | 20 | 6 | 6s 00c | auction", 1, true), text)
  rowFor(function(m) return m.item == GROMSBLOOD end):Run("OnEnter")
  check(tooltipText():find("On this character = 4", 1, true), tooltipText())
  check(tooltipText():find("Tester Bank, ", 1, true) and tooltipText():find(" = 20", 1, true), tooltipText())
  -- the elixirs on the bank needn't be made again, but only mats on you can be used
  text = tabText("craft")
  check(text:find("Elixir of the Mongoose | Thrall | 5 | 2 | 3 | 0", 1, true), text)
  check(text:find("Flask of the Titans | Thrall | 2 | 1 | 1 | 0", 1, true), "four gromsblood here make no flask: " .. text)
  eq(ns.Catalog.HaveHere(GROMSBLOOD), 4, "here")
  eq(ns.Catalog.Have(GROMSBLOOD), 24, "in all")
  -- mats in your own mailbox count, from when it was last open; a COD's don't
  client.mail = {
    { sender = "Tester Bank", subject = "mats", items = { { GROMSBLOOD, 6 }, { OIL, 10 } } },
    { subject = "Auction won", items = { { LOTUS, 1 } } },
    { sender = "Seller", subject = "cod", cod = 500, items = { { GROMSBLOOD, 99 } } },
  }
  fire("MAIL_INBOX_UPDATE")
  flush()
  eq(db.stock.Tester.mail[GROMSBLOOD], 6, "the mailbox is written down")
  eq(db.stock.Tester.mail[LOTUS], 1, "auction mail too")
  eq(ns.Catalog.Have(GROMSBLOOD), 30, "and counts: 4 here, 6 in the mail, 20 on the bank")
  eq(ns.Catalog.HaveHere(GROMSBLOOD), 4, "but isn't on you")
  -- the Craft tab says what fetching would allow
  client.bags[8925] = 5 -- vials, which are on you
  text = tabText("craft")
  check(text:find("Flask of the Titans | Thrall | 2 | 1 | 1 | 0 (1 if fetched)", 1, true), text)
  rowFor(function(c) return c.item == TITANS end):Run("OnEnter")
  local tip = tooltipText()
  check(tip:find("    on you = 4", 1, true), tip)
  check(tip:find("    Your mailbox = 6", 1, true) and tip:find("    Tester Bank = 20", 1, true), tip)
  text = tabText("mats")
  check(text:find("Gromsblood | 30 | 30 | 26 |  | ", 1, true), text)
  rowFor(function(m) return m.item == GROMSBLOOD end):Run("OnEnter")
  check(tooltipText():find("Your mailbox, as of just now = 6", 1, true), tooltipText())
  -- posting mats to the bank puts them in its mailbox, as far as you're concerned
  local entries = #db.log
  client.letter = { items = { { GROMSBLOOD, 4 } } }
  fire("MAIL_SEND_INFO_UPDATE")
  SendMail("tester bank", "for the bank", "")
  flush()
  eq(db.stock["Tester Bank"].mail[GROMSBLOOD], 4, "on its way to the bank")
  eq(#db.log, entries, "and it's no delivery")
  client.bags[GROMSBLOOD] = nil -- they left your bags
  eq(ns.Catalog.Have(GROMSBLOOD), 30, "still yours: 6 in your mail, 20 on the bank, 4 in its mail")
  rowFor(function(m) return m.item == GROMSBLOOD end):Run("OnEnter")
  check(tooltipText():find("Tester Bank's mailbox", 1, true), tooltipText())
  -- a COD to a character of yours, or mail to anyone else, moves no stock
  client.letter = { items = { { OIL, 5 } } }
  SetSendMailCOD(100)
  fire("MAIL_SEND_INFO_UPDATE")
  SendMail("Tester Bank", "cod", "")
  flush()
  SetSendMailCOD(0)
  eq(db.stock["Tester Bank"].mail[OIL], nil, "a COD isn't counted")
  -- emptying your mailbox takes it off the mail count
  client.mail = {}
  fire("MAIL_INBOX_UPDATE")
  flush()
  eq(ns.Catalog.Have(GROMSBLOOD), 24, "the mail is collected")
  client.bags[GROMSBLOOD] = 4
  db.stock["Tester Bank"].mail = nil
  client.bags[8925] = nil
  -- the Stock tab: everything held, wherever it is; consumables first
  local hint
  text, hint = tabText("stock")
  check(text:find("Elixir of the Mongoose | consumable |  | 2 | 2 | 5 | ", 1, true), text)
  check(text:find("Flask of the Titans | consumable | 1 |  | 1 | 2 | ", 1, true), text)
  check(text:find("Gromsblood | material | 4 | 20 | 24 | 30 | 24s 00c", 1, true), text)
  check(text:find("Flask of the Titans", 1, true) < text:find("Gromsblood", 1, true), "consumables come first")
  check(not text:find("Black Lotus", 1, true), "what you hold none of isn't listed")
  check(hint:find(" kinds, worth about ", 1, true), hint)
  rowFor(function(r) return r.item == GROMSBLOOD end):Run("OnEnter")
  check(tooltipText():find("On this character = 4", 1, true) and tooltipText():find("Tester Bank, as of", 1, true), tooltipText())
  frame.entry:SetText("groms")
  frame.entry:Run("OnTextChanged")
  eq(Window.Text():find("Flask", 1, true), nil, "the box searches it")
  frame.entry:SetText("")
  frame.entry:Run("OnTextChanged")
  SlashCmdList.ALEMBIC("bank")
  check(chatText():find("your banks: Tester Bank (as of ", 1, true), chatText())
  SlashCmdList.ALEMBIC("bank Someone New")
  check(chatText():find("Someone New will count towards your stock once they've logged in", 1, true), chatText())
  SlashCmdList.ALEMBIC("bank Someone New")
  SlashCmdList.ALEMBIC("bank Tester Bank")
  flush()
  eq(next(db.banks), nil, "and un-named")
  client.bags[GROMSBLOOD] = nil
  text = tabText("mats")
  check(text:find("Gromsblood | 30 |  |  | 30 | 30s 00c | auction", 1, true), text)
  eq(#client.errors, 0, "no errors")
end)

test("a character's own stock survives logging out, and its bank is read while open", function()
  local db = ns.Db()
  client.bags[GROMSBLOOD] = 7
  fire("BAG_UPDATE_DELAYED")
  flush()
  eq(db.stock.Tester.items[GROMSBLOOD], 7, "written down")
  -- on the way out the game answers nothing: that mustn't wipe what was written
  local held = client.bags
  client.bags = {}
  fire("PLAYER_LOGOUT")
  fire("BAG_UPDATE_DELAYED")
  flush()
  eq(db.stock.Tester.items[GROMSBLOOD], 7, "still written down")
  client.bags = held
  -- a client whose count leaves the bank out away from it: the bank is read slot by slot while open
  local slots = { [-1] = { { OIL, 20 }, { GROMSBLOOD, 10 }, { 99999, 1 } }, [6] = { { GROMSBLOOD, 20 } } }
  C_Container = {
    GetContainerNumSlots = function(bag) return slots[bag] and #slots[bag] or 0 end,
    GetContainerItemInfo = function(bag, slot)
      local it = slots[bag] and slots[bag][slot]
      return it and { itemID = it[1], stackCount = it[2] }
    end,
  }
  fire("BANKFRAME_OPENED")
  flush()
  eq(db.stock.Tester.bank[GROMSBLOOD], 30, "the bank's gromsblood, across its bags")
  eq(db.stock.Tester.bank[99999], nil, "nothing alchemy doesn't use")
  fire("BANKFRAME_CLOSED")
  eq(ns.Catalog.HaveHere(GROMSBLOOD), 37, "bags and bank")
  eq(ns.Catalog.HaveHere(OIL), 20, "what's only in the bank")
  fire("BAG_UPDATE_DELAYED")
  flush()
  eq(db.stock.Tester.items[GROMSBLOOD], 37, "and that's what the other characters are told")
  -- with the bank shut it can't be read, and isn't taken for empty
  slots = {}
  fire("BAG_UPDATE_DELAYED")
  flush()
  eq(db.stock.Tester.bank[GROMSBLOOD], 30, "kept")
  C_Container = nil
  db.stock.Tester.bank = nil
  client.bags[GROMSBLOOD] = nil
  fire("BAG_UPDATE_DELAYED")
  flush()
  eq(#client.errors, 0, "no errors")
end)

test("Craft next makes one consumable's whole count a press", function()
  -- Thrall's order: two flasks (one in stock, so one to make) and five elixirs.
  client.crafted = {}
  Window.SelectTab("craft")
  check(not action("Craft next"):IsEnabled(), "no mats on you, nothing to craft")
  client.bags[GROMSBLOOD], client.bags[OIL], client.bags[LOTUS], client.bags[8925] = 30, 10, 1, 9
  client.bags[13465], client.bags[13466] = 6, 6 -- silversage and plaguebloom for three of the five elixirs
  fire("BAG_UPDATE_DELAYED")
  flush()
  local text, hint = Window.Text()
  check(text:find("Elixir of the Mongoose | Thrall | 5 |  | 5 | 3", 1, true), text)
  check(hint:find("Craft next makes one consumable's whole count a press", 1, true), hint)
  check(action("Craft next"):IsEnabled(), "something to craft")
  -- the profession window has to be open
  action("Craft next"):Click()
  text, hint = Window.Text()
  check(hint:find("Not started: open your Alchemy window first", 1, true), hint)
  eq(#client.crafted, 0, "nothing started")
  client.window = { recipes = {} }
  -- with nothing selected: the first on the plan the mats cover, for as many casts as they cover
  action("Craft next"):Click()
  eq(#client.crafted, 1, "one press, one consumable")
  eq(client.crafted[1].recipe, MONGOOSE_RECIPE, "the elixirs come first by name")
  eq(client.crafted[1].casts, 3, "three casts' worth of mats")
  text, hint = Window.Text()
  check(hint:find("Now making 3 Elixir of the Mongoose (mats for 3 of 5 casts)", 1, true), hint)
  -- a selected row is the one made
  rowFor(function(c) return c.item == TITANS end):Click("LeftButton")
  action("Craft next"):Click()
  eq(client.crafted[2].recipe, TITANS_RECIPE, "the flask, as selected")
  eq(client.crafted[2].casts, 1, "the one still to make")
  -- and from a macro
  client.chat = {}
  SlashCmdList.ALEMBIC("craft")
  eq(#client.crafted, 3, "the slash command presses it too")
  check(chatText():find("making 3 Elixir of the Mongoose", 1, true), chatText())
  -- not while the last is still going
  function UnitCastingInfo() return "Alchemy" end
  SlashCmdList.ALEMBIC("craft")
  eq(#client.crafted, 3, "not while a craft is under way")
  UnitCastingInfo = nil
  for _, id in ipairs({ GROMSBLOOD, OIL, LOTUS, 8925, 13465, 13466 }) do client.bags[id] = nil end
  client.window = nil
  fire("BAG_UPDATE_DELAYED")
  flush()
  eq(#client.errors, 0, "no errors")
end)

test("mats OK and delivered, from the board", function()
  local o = Orders.List(function(o) return o.who == "Thrall" end)[1]
  Window.SelectTab("board")
  rowFor(function(r) return r.who == "Thrall" end):Click("LeftButton")
  check(action("Mats OK"):IsEnabled(), "mats are short")
  action("Mats OK"):Click()
  flush()
  eq(next(Orders.Short(o)), nil, "counted as in")
  local text = Window.Text()
  check(text:find("mats in, being made", 1, true), text)
  check(Window.OrderText():find("You have all the mats.", 1, true), Window.OrderText())
  check(not action("Mats OK"):IsEnabled(), "nothing more to wave through")
  action("Delivered"):Click()
  flush()
  eq(o.status, "done", "done")
  local _, hint = Window.Text()
  check(hint:find("Marked Thrall's order as handed over", 1, true), hint)
end)

test("the kit tab and its box; the books' box", function()
  Window.SelectTab("kit")
  frame.entry:SetText("2 flask of the titans")
  frame.entry:Run("OnEnterPressed")
  flush()
  eq(ns.Db().kit[TITANS], 2, "on the kit")
  check(Window.Text():find("Flask of the Titans | 2 | 2 | 1 | 1", 1, true), (Window.Text()))
  frame.raidMore:Click()
  flush()
  eq(ns.Setting("raids"), 2, "two raids")
  frame.raidLess:Click()
  frame.raidLess:Click()
  flush()
  eq(ns.Setting("raids"), 1, "never below one")
  Window.SelectTab("log")
  frame.entry:SetText("gold thrall 5")
  frame.entry:Run("OnEnterPressed")
  flush()
  eq(Ledger.Account("Thrall").gold, 50000, "5g")
  frame.entry:SetText("nonsense")
  frame.entry:Run("OnEnterPressed")
  local _, hint = Window.Text()
  check(hint:find("Not done", 1, true), hint)
  eq(frame.entry:GetText(), "nonsense", "a line that failed stays to be fixed")
  local count = #ns.Db().log
  Window.Rows()[1]:Click("LeftButton")
  action("Delete entry"):Click()
  flush()
  eq(#ns.Db().log, count - 1, "an entry deleted")
  for _, e in ipairs(ns.Db().log) do eq(e.key, nil, "nothing written onto saved entries") end
end)

test("a long board scrolls", function()
  for i = 1, 30 do order("Raider" .. i, { [TITANS] = i }) end
  flush()
  Window.SelectTab("board")
  local _, hint = Window.Text()
  check(hint:find("1-16 of 30", 1, true), hint)
  frame.list:Run("OnMouseWheel", -1)
  _, hint = Window.Text()
  check(hint:find("4-19 of 30", 1, true), hint)
end)

test("tooltips don't raise", function()
  for _, t in ipairs(Window.TABS) do
    Window.SelectTab(t.key)
    for _, row in ipairs(Window.Rows()) do
      if row:IsShown() then row:Run("OnEnter") end
    end
  end
  eq(#client.errors, 0, "no errors")
end)

test("My orders shows what's in the mail apart from what's still to send", function()
  local o = assert(Orders.Place({ [TITANS] = 6 }))
  fire("CHAT_MSG_ADDON", "Alembic", string.format("D;%s;5;1;1;o;Tester;%d;claimed;Brew;;13510:6;13510:Brew;;Brew=8846:180,13423:60,13468:6", o.id, o.at),
    "GUILD", "Brew-ClassicBeta1")
  client.letter = { items = { { GROMSBLOOD, 100 }, { OIL, 60 } } }
  fire("MAIL_SEND_INFO_UPDATE")
  SendMail("Brew", "mats", "")
  flush()
  local text = tabText("orders")
  check(text:find("6 Flask of the Titans | waiting on mats | Brew | 80 Gromsblood, 6 Black Lotus | ", 1, true), text)
  rowFor(function(r) return r.id == o.id end):Click("LeftButton")
  local opened = Window.OrderText()
  check(opened:find("Still to mail Brew: 80 Gromsblood, 6 Black Lotus", 1, true), opened)
  check(opened:find("In the mail to Brew, until they collect it: 100 Gromsblood, 60 Stonescale Oil", 1, true), opened)
  rowFor(function(r) return r.id == o.id end):Run("OnEnter")
  check(tooltipText():find("In the mail to Brew: 100 Gromsblood, 60 Stonescale Oil", 1, true), tooltipText())
  client.letter = { items = { { GROMSBLOOD, 80 }, { LOTUS, 6 } } }
  fire("MAIL_SEND_INFO_UPDATE")
  SendMail("Brew", "the rest", "")
  flush()
  text = tabText("orders")
  check(text:find("6 Flask of the Titans | mats in the mail | Brew | nothing more: the rest is in the mail | ", 1, true), text)
  -- Brew collects it all
  fire("CHAT_MSG_ADDON", "Alembic", string.format("D;%s;6;1;1;o;Tester;%d;claimed;Brew;;13510:6;13510:Brew;;", o.id, o.at),
    "GUILD", "Brew-ClassicBeta1")
  text = tabText("orders")
  check(text:find("6 Flask of the Titans | mats in, being made | Brew | nothing more | ", 1, true), text)
  eq(next(ns.Db().mailed), nil, "and nothing is in the mail")
  -- the flasks arrive before Brew's copy has said they were sent
  client.mail = { { sender = "Brew", subject = "flasks", items = { { TITANS, 4 } } } }
  fire("MAIL_INBOX_UPDATE")
  AutoLootMailItem(1)
  flush()
  text = tabText("orders")
  check(text:find("6 Flask of the Titans | mats in, being made | Brew", 1, true), text)
  rowFor(function(r) return r.id == o.id end):Click("LeftButton")
  check(Window.OrderText():find("6 Flask of the Titans | Brew, 4 received", 1, true), Window.OrderText())
  client.mail = { { sender = "Brew", subject = "flasks", items = { { TITANS, 2 } } } }
  fire("MAIL_INBOX_UPDATE")
  AutoLootMailItem(1)
  flush()
  text = tabText("orders")
  check(text:find("6 Flask of the Titans | received | Brew", 1, true), text)
  rowFor(function(r) return r.id == o.id end):Click("LeftButton")
  check(Window.OrderText():find("6 Flask of the Titans | received from Brew", 1, true), Window.OrderText())
  client.mail = {}
  assert(Orders.Cancel(o.id))
  flush()
end)

test("the Settings tab does what the slash commands do", function()
  local text = tabText("settings")
  check(text:find("Chat lines | on | ", 1, true), text)
  check(text:find("Minimap button | on | ", 1, true), text)
  check(text:find("Guild's crafters | every alchemist | none named", 1, true), text)
  check(text:find("Version | from source | ", 1, true), text)
  check(action("Sync now"):IsEnabled(), "sync needs no row")
  -- a switch has its own button on its line
  local function line(key) return rowFor(function(r) return r.key == key end) end
  eq(line("announce").act:GetText(), "Turn off", "a switch that's on")
  check(not line("version").act:IsShown(), "nothing to press for the version")
  line("announce").act:Click()
  eq(ns.Setting("announce"), false, "chat lines off")
  check(Window.Text():find("Chat lines | off | ", 1, true), Window.Text())
  eq(line("announce").act:GetText(), "Turn on", "and its button follows")
  line("announce").act:Click()
  eq(ns.Setting("announce"), true, "and on again")
  for key, on in pairs({ toasts = true, remind = false }) do
    eq(ns.Setting(key), on, key .. " starts " .. (on and "on" or "off"))
    line(key).act:Click()
    eq(ns.Setting(key), not on, key .. " switched")
    line(key).act:Click()
  end
  -- the window's size steps through, and comes round again
  check(Window.Text():find("Window size | 100% | ", 1, true), Window.Text())
  line("scale").act:Click()
  eq(ns.Setting("scale"), 1.1, "bigger")
  eq(frame:GetScale(), 1.1, "the window follows")
  line("scale").act:Click()
  line("scale").act:Click()
  eq(ns.Setting("scale"), 0.9, "round to the smallest")
  line("scale").act:Click()
  eq(ns.Setting("scale"), 1, "and back")
  -- the box: banks, alts and people tracked
  for _, line in ipairs({ "bank Some Keeper", "alias Jaina Alt = Jaina", "track Outsider" }) do
    frame.entry:SetText(line)
    frame.entry:Run("OnEnterPressed")
  end
  text = Window.Text()
  check(text:find("Bank | Some Keeper | not seen with Alembic yet", 1, true), text)
  check(text:find("Alt | Jaina Alt | mail and orders count as Jaina's", 1, true), text)
  check(text:find("Tracked | Outsider | a ledger kept without an order", 1, true), text)
  frame.entry:SetText("nonsense")
  frame.entry:Run("OnEnterPressed")
  local _, hint = Window.Text()
  check(hint:find("Not done: bank <name>, alias <alt> = <main>, or track <name>", 1, true), hint)
  frame.entry:SetText("")
  for _, key in ipairs({ "bank.Some Keeper", "alias.Jaina Alt", "track.Outsider" }) do
    eq(line(key).act:GetText(), "Remove", key .. " can be removed")
    line(key).act:Click()
  end
  eq(ns.Db().banks["Some Keeper"], nil, "the bank is gone")
  eq(ns.Db().alias["Jaina Alt"], nil, "and the alt")
  eq(ns.Db().tracked["Outsider"], nil, "and the one tracked")
  action("Sync now"):Click()
  _, hint = Window.Text()
  check(hint:find("asked the guild", 1, true), hint)
  -- named crafters show
  client.guild = { "Tester", "Brew-Mash", "Jaina" }
  client.notes = { Tester = "Alchemist", ["Brew-Mash"] = "alchemist, alt of Tester" }
  fire("GUILD_ROSTER_UPDATE")
  text = tabText("settings")
  check(text:find("Guild's crafters | Brew Mash, Tester | marked in the guild notes", 1, true), text)
  client.notes = {}
  fire("GUILD_ROSTER_UPDATE")
  check(tabText("settings"):find("Guild's crafters | every alchemist | ", 1, true), tabText("settings"))
  client.guild = {}
end)

test("Forget, on Accounts, asks twice", function()
  Ledger.Items("in", "Jaina", GROMSBLOOD, 5)
  Ledger.Items("in", "Jaina", OIL, 5)
  tabText("accounts")
  rowFor(function(a) return a.who == "Jaina" end):Click("LeftButton")
  action("Forget"):Click()
  local _, hint = Window.Text()
  check(hint:find("Press Forget again to wipe Jaina from your books: 2 entries.", 1, true), hint)
  check(rowFor(function(a) return a.who == "Jaina" end), "still there")
  action("Forget"):Click()
  _, hint = Window.Text()
  check(hint:find("forgot Jaina: 2 entries", 1, true), hint)
  check(not rowFor(function(a) return a.who == "Jaina" end), "gone")
end)

test("the minimap button opens the window, moves, and can be hidden", function()
  local b = AlembicMinimapButton
  check(b and b:IsShown(), "there, and shown")
  check(Window.IsShown(), "the window is open")
  b:Click("LeftButton")
  check(not Window.IsShown(), "a click shuts it")
  b:Click("LeftButton")
  check(Window.IsShown(), "and opens it")
  tabText("menu")
  b:Click("RightButton")
  check(Window.Text():find("Chat lines", 1, true), "a right-click opens the settings")
  -- dragged to the top of the minimap
  Minimap.GetCenter = function() return 100, 100 end
  client.cursor = { 100, 200 }
  b:Run("OnDragStart")
  b:Run("OnUpdate")
  b:Run("OnDragStop")
  eq(b:GetScript("OnUpdate"), nil, "let go")
  eq(math.floor(ns.Db().minimap.minimapPos + 0.5), 90, "at the top")
  -- hidden from the Settings tab, shown again by the slash command
  rowFor(function(r) return r.key == "minimap" end).act:Click()
  check(not b:IsShown(), "hidden")
  eq(ns.Db().minimap.hide, true, "and remembered")
  SlashCmdList.ALEMBIC("minimap")
  check(b:IsShown(), "shown again")
  Alembic_OnAddonCompartmentClick(nil, "LeftButton")
  check(not Window.IsShown(), "the game's addon menu toggles it too")
  SlashCmdList.ALEMBIC("")
  eq(#client.errors, 0, "no errors")
end)

test("no stray globals", function()
  SlashCmdList.ALEMBIC("status Thrall")
  SlashCmdList.ALEMBIC("shop")
  SlashCmdList.ALEMBIC("sync")
  SlashCmdList.ALEMBIC("help")
  flush()
  local extra = {}
  for k in pairs(_G) do
    if not before[k] and not ALLOWED[k] then extra[#extra + 1] = tostring(k) end
  end
  table.sort(extra)
  eq(table.concat(extra, ", "), "", "unexpected globals")
end)

test("a raider's mats left in the mailbox are said to be there, until they're taken", function()
  local VIAL = 8925
  for _, id in ipairs({ TITANS, GROMSBLOOD, OIL, LOTUS, VIAL }) do client.bags[id] = nil end
  ns.Db().stock = {}
  fire("BAG_UPDATE_DELAYED")
  local o = ns.Orders.List(function(o) return o.who == "Raider1" end)[1]
  assert(ns.Orders.Claim(o.id))
  flush()
  local function todo(kind)
    for _, t in ipairs((ns.Todo.List())) do
      if t.kind == kind then return t end
    end
  end
  check(todo("unpaid").text:find("Waiting on Raider1's mats: 1 Flask of the Titans", 1, true), todo("unpaid").text)
  -- some of them arrive
  client.mail = {
    { sender = "Raider1", subject = "mats", items = { { GROMSBLOOD, 30 }, { OIL, 10 } } },
    { sender = "Raider2", subject = "hello", items = { { LOTUS, 1 } } },
    { sender = "Raider1", subject = "cod", cod = 500, items = { { LOTUS, 1 } } },
  }
  fire("MAIL_INBOX_UPDATE")
  flush()
  local t = todo("unpaid")
  check(t.wait and t.text:find("Waiting on Raider1's mats (some are in your mailbox): ", 1, true), t.text)
  check(t.text:find("Black Lotus", 1, true) and not t.text:find("Gromsblood", 1, true), t.text)
  -- and the rest: nothing is in the books yet, but nothing is missing either
  client.mail[4] = { sender = "Raider1", subject = "more", items = { { LOTUS, 1 }, { VIAL, 1 } } }
  fire("MAIL_INBOX_UPDATE")
  fire("MAIL_CLOSED")
  flush()
  eq(todo("unpaid"), nil, "not waited on any more")
  check(todo("fetch").text:find("Raider1's mats are in your mailbox: ", 1, true), todo("fetch").text)
  check(next(ns.Orders.Short(ns.Orders.Get(o.id), ns.Me())), "still short in the books")
  local text = tabText("accounts")
  check(text:find("| in your mailbox |", 1, true), text)
  -- the to-do opens the order on the board, which says the same
  Window.SelectTab("todo")
  rowFor(function(row) return row.kind == "fetch" end):Click()
  text = Window.Text()
  check(text:find("Raider1 | 1 Flask of the Titans | mats in your mailbox | ", 1, true), text)
  check(Window.OrderText():find("In your mailbox, to collect: ", 1, true), Window.OrderText())
  check(not Window.OrderText():find("has still to mail you", 1, true), Window.OrderText())
  -- taking them puts them in the books, and out of the mailbox
  fire("MAIL_SHOW")
  fire("MAIL_INBOX_UPDATE")
  AutoLootMailItem(1)
  AutoLootMailItem(4)
  flush()
  eq(next(ns.Orders.Short(ns.Orders.Get(o.id), ns.Me())), nil, "all in")
  eq(todo("fetch"), nil, "nothing left to fetch")
  client.mail = {}
  fire("MAIL_INBOX_UPDATE")
  eq(#client.errors, 0, "no errors")
end)

test("the Craft tab keeps orders apart from your own kit", function()
  -- Raider1's flask, picked up above; and a kit of two flasks a raid.
  local function view(title)
    for _, b in ipairs(frame.views) do
      if b:IsShown() and b:GetText() == title then return b end
    end
  end
  Window.SelectTab("board")
  check(not view("Orders"), "no views off the Craft tab")
  client.bags[GROMSBLOOD], client.bags[OIL], client.bags[LOTUS], client.bags[8925] = 30, 10, 1, 1
  fire("BAG_UPDATE_DELAYED")
  flush()
  local text = tabText("craft")
  check(view("Orders") and view("For myself"), "two views")
  check(text:find("Flask of the Titans | Raider1 | 1 |  | 1 | 1", 1, true), text)
  check(not text:find("your kit", 1, true), "the kit isn't among the orders")
  view("For myself"):Click()
  text = Window.Text()
  local raids = ns.Setting("raids")
  check(text:find(string.format("Flask of the Titans | your kit | %d |  | %d | 0", 2 * raids, 2 * raids), 1, true), text)
  check(not text:find("Raider1", 1, true), "nor the orders in the kit")
  -- the mats on you go to the orders first: one flask's worth makes none for the kit
  check(not action("Craft next"):IsEnabled(), "nothing for yourself to craft")
  view("Orders"):Click()
  check(action("Craft next"):IsEnabled(), "the order's can be")
  -- a flask in stock goes to the order before the kit
  client.bags[TITANS] = 1
  fire("BAG_UPDATE_DELAYED")
  flush()
  check(Window.Text():find("Flask of the Titans | Raider1 | 1 | 1 |  | ", 1, true), Window.Text())
  view("For myself"):Click()
  check(Window.Text():find(string.format("Flask of the Titans | your kit | %d |  | %d | ", 2 * raids, 2 * raids), 1, true), Window.Text())
  -- a to-do for crafting goes to the orders
  local _, hint = Window.Text()
  client.bags[TITANS] = nil
  fire("BAG_UPDATE_DELAYED")
  flush()
  Window.SelectTab("todo")
  rowFor(function(row) return row.kind == "craft" end):Click()
  check(Window.Text():find("| Raider1 |", 1, true), Window.Text())
  eq(#client.errors, 0, "no errors")
end)
