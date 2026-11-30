-- Alembic watching an alchemist's mailbox and trade window.
local ns = loadAddon(ALEMBIC_ROOT)
local Ledger = ns.Ledger
local TITANS, GROMSBLOOD, OIL = 13510, 8846, 13423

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
  db.log, db.alias, db.tracked, db.orders = {}, {}, {}, {}
  client.mail, client.sent, client.letter, client.trade = {}, {}, { items = {} }, nil
  client.chat = {}
  Ledger.Invalidate()
  -- Thrall and Jaina each have an order with Tester, so their mail is Tester's business.
  order("Thrall", { [TITANS] = 5 })
  order("Jaina", { [TITANS] = 1 })
end

local function inbox(mails)
  client.mail = mails
  fire("MAIL_INBOX_UPDATE")
end

local function log(kind)
  local out = {}
  for _, e in ipairs(ns.Db().log) do
    if e.k == kind then out[#out + 1] = e end
  end
  return out
end

test("opening a raider's mail records each stack and the coin", function()
  reset()
  inbox({ { sender = "Thrall", subject = "mats", money = 50000, items = { { GROMSBLOOD, 20 }, { GROMSBLOOD, 10 }, { OIL, 10 } } } })
  AutoLootMailItem(1)
  flush()
  local a = Ledger.Account("Thrall")
  eq(a.held[GROMSBLOOD], 30, "gromsblood")
  eq(a.held[OIL], 10, "oil")
  eq(a.gold, 50000, "5g")
  eq(log("in")[1].via, "mail", "by mail")
  check(chatText():find("mail from Thrall", 1, true), "announced")
  -- The inbox redraws with the mail emptied: nothing is counted twice.
  AutoLootMailItem(1)
  flush()
  eq(Ledger.Account("Thrall").held[GROMSBLOOD], 30, "still thirty")
end)

test("taking attachments one at a time", function()
  reset()
  inbox({ { sender = "Thrall", subject = "mats", money = 100, items = { { GROMSBLOOD, 20 }, { OIL, 5 } } } })
  TakeInboxItem(1, 2)
  flush()
  eq(Ledger.Account("Thrall").held[OIL], 5, "the oil")
  eq(Ledger.Account("Thrall").held[GROMSBLOOD], nil, "not the gromsblood yet")
  TakeInboxItem(1, 1)
  TakeInboxMoney(1)
  flush()
  eq(Ledger.Account("Thrall").held[GROMSBLOOD], 20, "now the gromsblood")
  eq(Ledger.Account("Thrall").gold, 100, "and the coin")
end)

test("two identical mails are two lots", function()
  reset()
  inbox({
    { sender = "Thrall", subject = "", items = { { GROMSBLOOD, 20 } } },
    { sender = "Thrall", subject = "", items = { { GROMSBLOOD, 20 } } },
  })
  AutoLootMailItem(1)
  flush()
  table.remove(client.mail, 1) -- the emptied mail goes; the next takes its place
  fire("MAIL_INBOX_UPDATE")
  AutoLootMailItem(1)
  flush()
  eq(Ledger.Account("Thrall").held[GROMSBLOOD], 40, "forty")
end)

test("auction house mail, CODs and your own alts are left alone", function()
  reset()
  ns.Db().mine["Myalt"] = true
  inbox({
    { subject = "Auction expired: Gromsblood", items = { { GROMSBLOOD, 20 } } },
    { sender = "Seller", subject = "cod", cod = 5000, items = { { GROMSBLOOD, 20 } } },
    { sender = "Myalt", subject = "", items = { { GROMSBLOOD, 20 } } },
  })
  for i = 1, 3 do AutoLootMailItem(i) end
  flush()
  eq(#ns.Db().log, 0, "nothing recorded")
end)

test("only people with an order count, until you track them or name their main", function()
  reset()
  inbox({
    { sender = "Stranger", subject = "", items = { { GROMSBLOOD, 20 } } },
    { sender = "Jaina", subject = "", items = { { OIL, 5 } } },
    { sender = "Thrallbank", subject = "", items = { { OIL, 7 } } },
  })
  for i = 1, 3 do AutoLootMailItem(i) end
  flush()
  eq(Ledger.Account("Stranger"), nil, "the stranger isn't recorded")
  eq(Ledger.Account("Jaina").held[OIL], 5, "Jaina, who ordered, is")
  check(chatText():find("/alem alias Stranger = <main>", 1, true), "and you're told what to do about an alt")
  SlashCmdList.ALEMBIC("track stranger")
  SlashCmdList.ALEMBIC("alias thrallbank thrall")
  inbox({
    { sender = "Stranger", subject = "", items = { { GROMSBLOOD, 20 } } },
    { sender = "Thrallbank", subject = "", items = { { OIL, 7 } } },
  })
  AutoLootMailItem(1)
  AutoLootMailItem(2)
  flush()
  eq(Ledger.Account("Stranger").held[GROMSBLOOD], 20, "tracked now")
  eq(Ledger.Account("Thrall").received[OIL], 7, "and the alt's oil is Thrall's")
end)

test("someone with no alchemy records nothing and is told nothing", function()
  reset()
  ns.Db().orders, ns.Db().menus = {}, {}
  inbox({ { sender = "Friend", subject = "", items = { { GROMSBLOOD, 20 } } } })
  AutoLootMailItem(1)
  flush()
  eq(#ns.Db().log, 0, "nothing recorded")
  eq(chatText(), "", "and no chatter")
  ns.Orders.PublishMenu()
end)

test("mailing consumables out is a delivery once the mail has gone", function()
  reset()
  client.letter = { items = { { TITANS, 3 }, [3] = { TITANS, 2 } }, money = 0 }
  fire("MAIL_SEND_INFO_UPDATE")
  SendMail("thrall", "flasks", "")
  eq(#log("out"), 0, "not before the server answers")
  flush()
  local a = Ledger.Account("Thrall")
  eq(a.delivered[TITANS], 5, "five delivered")
  eq(a.openUnits, 0, "nothing left to deliver")
  eq(ns.Orders.List(function(o) return o.who == "Thrall" end)[1].status, "done", "and the order is done")
  eq(log("out")[1].via, "mail", "by mail")
end)

test("a delivery that comes back unopened is undone", function()
  reset()
  Ledger.Items("out", "Thrall", TITANS, 5, "mail")
  eq(Ledger.Account("Thrall").openUnits, 0, "delivered")
  inbox({ { sender = "Thrall", subject = "flasks", returned = true, items = { { TITANS, 2 } } } })
  AutoLootMailItem(1)
  flush()
  local a = Ledger.Account("Thrall")
  eq(a.held[TITANS], 2, "the flasks are held for them again")
  eq(a.spare[TITANS], 2, "as spare, to send again")
end)

test("a mail that fails isn't recorded", function()
  reset()
  client.sendFails = true
  client.letter = { items = { { TITANS, 3 } } }
  fire("MAIL_SEND_INFO_UPDATE")
  SendMail("Thrall", "flasks", "")
  flush()
  client.sendFails = nil
  eq(#ns.Db().log, 0, "nothing")
  -- and the next letter, with nothing attached, records nothing either
  client.letter = { items = {} }
  fire("MAIL_SEND_INFO_UPDATE")
  SendMail("Thrall", "hello", "")
  flush()
  eq(#ns.Db().log, 0, "still nothing")
end)

test("coin mailed out comes off what they've paid; a COD's doesn't", function()
  reset()
  client.letter = { items = {} }
  SetSendMailMoney(20000)
  SendMail("Thrall", "change", "")
  flush()
  eq(Ledger.Account("Thrall").gold, -20000, "2g back")
  client.letter = { items = { { TITANS, 1 } } }
  SetSendMailMoney(0)
  SetSendMailCOD(90000)
  fire("MAIL_SEND_INFO_UPDATE")
  SendMail("Thrall", "cod", "")
  flush()
  eq(Ledger.Account("Thrall").gold, -20000, "unchanged")
  eq(Ledger.Account("Thrall").delivered[TITANS], 1, "but the flask went")
end)

test("a completed trade records both sides", function()
  reset()
  client.trade = { who = "Thrall", mine = { { TITANS, 2 } }, theirs = { { GROMSBLOOD, 20 }, { GROMSBLOOD, 20 }, { OIL, 20 } },
    myMoney = 0, theirMoney = 30000 }
  fire("TRADE_SHOW")
  fire("TRADE_ACCEPT_UPDATE", 0, 1)
  fire("TRADE_ACCEPT_UPDATE", 1, 1)
  fire("TRADE_CLOSED")
  fire("UI_INFO_MESSAGE", LE_GAME_ERR_TRADE_COMPLETE, ERR_TRADE_COMPLETE)
  local a = Ledger.Account("Thrall")
  eq(a.received[GROMSBLOOD], 40, "gromsblood in")
  eq(a.delivered[TITANS], 2, "flasks out")
  eq(a.gold, 30000, "3g")
  eq(a.short[GROMSBLOOD], 110, "150 needed for five flasks, forty sent")
  -- the message again (or another info message) records nothing more
  fire("UI_INFO_MESSAGE", LE_GAME_ERR_TRADE_COMPLETE, ERR_TRADE_COMPLETE)
  eq(Ledger.Account("Thrall").received[GROMSBLOOD], 40, "once")
end)

test("a cancelled trade records nothing", function()
  reset()
  client.trade = { who = "Thrall", mine = {}, theirs = { { GROMSBLOOD, 20 } } }
  fire("TRADE_SHOW")
  fire("TRADE_ACCEPT_UPDATE", 0, 1)
  fire("TRADE_REQUEST_CANCEL")
  fire("TRADE_CLOSED")
  fire("UI_INFO_MESSAGE", 1, "Trade cancelled.")
  eq(#ns.Db().log, 0, "nothing")
  -- nor does a later trade's completion borrow it
  client.trade = { who = "Jaina", mine = {}, theirs = {} }
  fire("TRADE_SHOW")
  fire("UI_INFO_MESSAGE", LE_GAME_ERR_TRADE_COMPLETE, ERR_TRADE_COMPLETE)
  eq(#ns.Db().log, 0, "still nothing")
end)
