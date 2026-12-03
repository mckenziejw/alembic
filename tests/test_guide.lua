-- What helps someone find their way: the walkthrough, the strip under the tabs, the To do tab,
-- notices on screen, reminders of mats owed, a button on the line to cancel, and the class filter.
local ns = loadAddon(ALEMBIC_ROOT)
local Orders, Window, Todo, Notify = ns.Orders, ns.Window, ns.Todo, ns.Notify
local TITANS, WISDOM, LOTUS = 13510, 13511, 13468

fire("CHAT_MSG_ADDON", "Alembic", "D;m.Brew;" .. client.now .. ";1;1;m;13510,13511", "GUILD", "Brew-ClassicBeta1")
SlashCmdList.ALEMBIC("")
flush()
local frame = Window.Frame()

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
local function tabTitle(key)
  for _, b in ipairs(frame.tabs) do
    if b.key == key then return b:GetText() end
  end
end
local function lastNotice()
  local h = Notify.History[#Notify.History]
  if h then return h.text, h.tab end
end
local function chatCount(text)
  local n = 0
  for _, line in ipairs(client.chat) do
    if line:find(text, 1, true) then n = n + 1 end
  end
  return n
end
-- What Brew's copy says of an order of Tester's.
local function fromBrew(o, rev, status, sent, short)
  fire("CHAT_MSG_ADDON", "Alembic", string.format("D;%s;%d;1;1;o;Tester;%d;%s;Brew;;13510:%d;13510:Brew;%s;%s", o.id, rev, o.at, status,
    o.items[TITANS], sent or "", short or ""), "GUILD", "Brew-ClassicBeta1")
end

local first

test("someone new is walked through ordering, each step passed by doing it", function()
  eq(select(1, Window.Tour()), 1, "it starts on its own")
  eq(select(2, Window.Tour()), 5, "five steps for a raider")
  check(Window.GuideText():find("Step 1 of 5:  Click a consumable.", 1, true), Window.GuideText())
  check(frame.guide.next:IsShown() and frame.guide.skip:IsShown(), "Next and Skip")
  rowFor(function(m) return m.item == TITANS end):Click("LeftButton")
  check(Window.GuideText():find("Step 2 of 5:  Choose how many", 1, true), Window.GuideText())
  frame.detail.qty:SetText("2")
  frame.detail.add:Click()
  check(Window.GuideText():find("Step 3 of 5:", 1, true), Window.GuideText())
  action("Place order"):Click()
  flush()
  first = Orders.List(function(o) return o.who == "Tester" end)[1]
  check(first, "ordered")
  check(Window.GuideText():find("Step 4 of 5:  When an alchemist picks it up", 1, true), Window.GuideText())
  check(Window.Text():find("2 Flask of the Titans | waiting for an alchemist", 1, true), "it moved to My orders: " .. Window.Text())
  frame.guide.next:Click()
  check(Window.GuideText():find("Step 5 of 5:  To do shows", 1, true), Window.GuideText())
  eq(frame.guide.next:GetText(), "Done", "the last step ends it")
  check(not frame.guide.skip:IsShown(), "nothing left to skip")
  frame.guide.next:Click()
  eq(Window.Tour(), nil, "over")
  eq(ns.Setting("toured"), true, "and remembered")
  check(Window.GuideText():find("What's waiting on you", 1, true), "the strip says what the tab is for: " .. Window.GuideText())
end)

test("every tab says what it's for, and the walkthrough can be taken again or skipped", function()
  for _, t in ipairs(Window.TABS) do
    check(t.help ~= nil, t.key .. " has no help")
  end
  Window.SelectTab("menu")
  check(Window.GuideText():find("1. Click a consumable    2. Add to basket    3. Place order", 1, true), Window.GuideText())
  check(not frame.guide.next:IsShown(), "no walkthrough buttons")
  Window.SelectTab("settings")
  check(Window.Text():find("Walkthrough | seen | ", 1, true), Window.Text())
  rowFor(function(r) return r.key == "tour" end).act:Click()
  eq(select(1, Window.Tour()), 1, "started again")
  check(Window.Text():find("Flask of the Titans", 1, true), "on the Menu")
  frame.guide.skip:Click()
  eq(Window.Tour(), nil, "skipped")
end)

test("To do: waiting, then mats to mail once it's picked up, with a notice on screen", function()
  Window.SelectTab("todo")
  eq(tabTitle("todo"), "To do", "nothing to do yet")
  local text = Window.Text()
  check(text:find("Waiting for an alchemist: 2 Flask of the Titans", 1, true), text)
  eq(Todo.Count(), 0, "waiting isn't a thing to do")
  fromBrew(first, 5, "claimed", "", "Brew=8846:60,13423:20,13468:2,18256:2")
  local said, where = lastNotice()
  check(said and said:find("Brew picked up your order", 1, true), tostring(said))
  eq(where, "orders", "clicking it opens My orders")
  check(#client.sounds > 0, "with a sound")
  eq(Todo.Count(), 1, "one thing to do")
  eq(tabTitle("todo"), "To do (1)", "counted on the tab")
  text = Window.Text()
  check(text:find("Mail Brew: 60 Gromsblood", 1, true), text)
  AlembicMinimapButton:Run("OnEnter")
  check(tooltipText():find("1 thing to do", 1, true), tooltipText())
  -- its button goes to the order
  local row = rowFor(function(t) return t.kind == "mail" end)
  eq(row.act:GetText(), "Open", "a button on the line")
  row.act:Click()
  check(Window.OrderText() and Window.OrderText():find("Still to mail Brew", 1, true), tostring(Window.OrderText()))
  -- clicking a notice clears it, and nothing else
  Window.SelectTab("menu")
  Notify.Show("something happened", "orders")
  eq((Notify.Current()), "something happened", "up")
  Notify.Frame():Click("LeftButton")
  eq(Notify.Current(), nil, "cleared")
  check(Window.Text():find("Flask of the Titans | Brew", 1, true), "the window stays where it was")
  -- switched off, nothing shows
  ns.SetSetting("toasts", false)
  local n = #Notify.History
  Notify.Show("unseen", "orders")
  eq(#Notify.History, n, "no notice")
  ns.SetSetting("toasts", true)
end)

test("mats owed are brought up every four hours, and not in a fight, a raid group or at a mailbox", function()
  local OWE = "You owe mats: Brew 60 Gromsblood"
  client.uptime = 10000
  local had = chatCount(OWE)
  eq(ns.Setting("remind"), false, "off unless asked for")
  tick()
  eq(chatCount(OWE), had, "so nothing is said")
  ns.SetSetting("remind", true)
  tick()
  eq(chatCount(OWE), had + 1, "reminded")
  eq((lastNotice()), "You owe mats to Brew.", "on screen, just who")
  client.uptime = client.uptime + 7200
  tick()
  eq(chatCount(OWE), had + 1, "not again so soon")
  client.uptime = client.uptime + 14400
  client.combat = true
  tick()
  eq(chatCount(OWE), had + 1, "not in combat")
  client.combat, client.instance = nil, "raid"
  tick()
  eq(chatCount(OWE), had + 1, "nor in a raid")
  client.instance, client.raid = nil, true
  tick()
  eq(chatCount(OWE), had + 1, "nor in a raid group, wherever you are")
  client.raid = nil
  tick()
  eq(chatCount(OWE), had + 2, "once you're free")
  -- opening a mailbox says nothing
  client.uptime = client.uptime + 14500
  fire("MAIL_SHOW")
  fire("MAIL_CLOSED")
  eq(chatCount(OWE), had + 2, "not at the mailbox")
  client.uptime = client.uptime - 14500
  -- chat lines off: a reminder is still said; reminders off: nothing is
  ns.SetSetting("announce", false)
  client.uptime = client.uptime + 14500
  tick()
  eq(chatCount(OWE), had + 3, "reminders have their own switch")
  ns.SetSetting("announce", true)
  ns.SetSetting("remind", false)
  client.uptime = client.uptime + 14500
  tick()
  eq(chatCount(OWE), had + 3, "off")
  -- the one at login is said all the same
  check(ns.Todo.Remind(), "said")
  eq(chatCount(OWE), had + 4, "whatever the switch")
end)

test("an order sent asks to be collected, until it is", function()
  fromBrew(first, 9, "done", "13510:2", "")
  check((lastNotice()):find("has been sent: check your mail", 1, true), (lastNotice()))
  Window.SelectTab("todo")
  local row = rowFor(function(t) return t.kind == "collect" end)
  check(row, "asked to collect: " .. Window.Text())
  check(row.data.text:find("Collect from your mailbox: 2 Flask of the Titans", 1, true), row.data.text)
  eq(row.act:GetText(), "Got it", "its button")
  row.act:Click()
  check(not rowFor(function(t) return t.kind == "collect" end), "gone")
  eq(Todo.Count(), 0, "nothing left to do")
  -- collected from the mailbox, it goes on its own
  local o = Orders.Place({ [TITANS] = 1 })
  flush()
  fromBrew(o, 5, "claimed", "", "")
  fromBrew(o, 9, "done", "13510:1", "")
  eq(Todo.Count(), 1, "another to collect")
  client.mail = { { sender = "Brew", subject = "flask", items = { { TITANS, 1 } } } }
  fire("MAIL_SHOW")
  fire("MAIL_INBOX_UPDATE")
  AutoLootMailItem(1)
  flush()
  fire("MAIL_CLOSED")
  eq(Todo.Count(), 0, "collected")
end)

test("an order can be cancelled from its own line, in two presses", function()
  local o = Orders.Place({ [WISDOM] = 3 })
  flush()
  Window.SelectTab("orders")
  local function line() return rowFor(function(r) return r.id == o.id end) end
  eq(line().act:GetText(), "Cancel", "a button on the line")
  check(not rowFor(function(r) return r.id == first.id end).act:IsShown(), "none on an order that's done")
  line().act:Click()
  local _, hint = Window.Text()
  check(hint:find("Press again to cancel this order.", 1, true), hint)
  eq(Orders.Get(o.id).status, "open", "not yet")
  eq(line().act:GetText(), "Sure?", "it asks")
  -- clicking elsewhere takes the question back
  line():Click("LeftButton")
  eq(line().act:GetText(), "Cancel", "asked afresh")
  line().act:Click()
  line().act:Click()
  flush()
  eq(Orders.Get(o.id).status, "cancelled", "cancelled")
  check(not line().act:IsShown(), "and no button left")
  check(action("Cancel order"), "the button at the foot is still there")
end)

test("the menu narrows to a class's consumables once some are listed", function()
  Window.SelectTab("menu")
  eq(action("For my class"), nil, "no button while nothing is listed")
  ns.ClassItems.PRIEST = { WISDOM }
  Window.Refresh()
  check(action("For my class"), "now there is")
  action("For my class"):Click()
  local text = Window.Text()
  check(text:find("Distilled Wisdom", 1, true) and not text:find("Titans", 1, true), text)
  check(action("Show everything"), "and it turns into the way back")
  action("Show everything"):Click()
  check(Window.Text():find("Titans", 1, true), "everything again")
  client.class = "WARRIOR"
  Window.Refresh()
  eq(action("For my class"), nil, "a class with none listed has no button")
  client.class = nil
  ns.ClassItems.PRIEST = {}
end)

test("rows of items carry their icon", function()
  client.icons = { [TITANS] = "titans-icon" }
  Window.SelectTab("menu")
  local row = rowFor(function(m) return m.item == TITANS end)
  check(row.icon:IsShown(), "shown")
  eq(row.icon:GetTexture(), "titans-icon", "the item's")
  Window.SelectTab("orders")
  check(not rowFor(function() return true end).icon:IsShown(), "none on an order")
end)

test("an alchemist's To do: orders to pick up, then to craft and to send", function()
  client.known[17635] = true
  fire("NEW_RECIPE_LEARNED", 17635)
  client.now = client.now + 1
  local o = { id = "Thrall.1", who = "Thrall", at = ns.Now(), rev = 1, status = "open", items = { [TITANS] = 2 }, makers = {}, sent = {}, short = {} }
  ns.Db().orders[o.id] = o
  ns.Changed()
  flush()
  Window.SelectTab("todo")
  local text = Window.Text()
  check(text:find("Pick up Thrall's order: 2 Flask of the Titans", 1, true), text)
  rowFor(function(t) return t.kind == "claim" end):Click("LeftButton")
  check(Window.OrderText() and Window.OrderText():find("Thrall's order", 1, true), "the Board, with the order open")
  Orders.Claim(o.id)
  flush()
  Window.SelectTab("todo")
  text = Window.Text()
  check(text:find("Waiting on Thrall's mats: 2 Flask of the Titans", 1, true), text)
  ns.Ledger.Waive(o)
  flush()
  text = Window.Text()
  check(text:find("Craft for Thrall: 2 Flask of the Titans", 1, true), text)
  client.bags[TITANS] = 2
  ns.Changed()
  flush()
  text = Window.Text()
  check(text:find("Send Thrall: 2 Flask of the Titans", 1, true), text)
  client.bags[TITANS] = nil
  eq(#client.errors, 0, "no errors")
end)
