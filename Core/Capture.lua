-- Fills an alchemist's books by watching the mailbox and the trade window: what someone with an
-- order sends you goes in, what you send them goes out. Mail from the auction house, from the game,
-- between your own characters, and from anyone without an order is left alone.
local _, ns = ...
local Capture = {}
ns.Capture = Capture

local RECEIVE = ATTACHMENTS_MAX_RECEIVE or 16
local SEND = ATTACHMENTS_MAX_SEND or 12
local TRADE_SLOTS = 6 -- the seventh slot shows an item without trading it

local function itemID(link)
  return type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
end

-- Who counts ---------------------------------------------------------------------------------------

-- Whose mail and trades go in the books: anyone with an order you picked up, anyone already in the
-- books, their alts, and anyone you chose with /alem track. Everyone else's are their own affair.
function Capture.Tracked(name)
  name = ns.Name(name)
  if not name or name == ns.Me() then return false end
  -- Your own characters' mail is yours to shuffle about, unless one of them ordered from you.
  if ns.IsMine(name) then return ns.Orders.HasWith(name) end
  local db = ns.Db()
  if db.tracked[name] or db.alias[name] or ns.Ledger.Account(name) then return true end
  return ns.Orders.HasWith(name)
end

-- Said once a session, and only to an alchemist with orders on: an alt's mats are the usual cause.
local told = {}
local function untracked(who, what)
  if told[who] or #ns.Orders.Mine() == 0 or ns.Orders.MakingMine(who) then return end
  told[who] = true
  ns.Print(string.format("%s %s isn't in your books: they have no order with you. If it's a raider's alt, /alem alias %s = <main>.",
    what, who, who))
end

-- One chat line for what was just recorded.
local function announce(who, verb, items, copper)
  if not ns.Setting("announce") then return end
  local parts = {}
  local text = ns.Catalog.List(items)
  if text ~= "" then parts[#parts + 1] = text end
  if copper and copper > 0 then parts[#parts + 1] = ns.Money(copper) end
  if #parts > 0 then ns.Print(string.format("%s %s: %s", verb, who, table.concat(parts, ", "))) end
end

local function record(kind, who, items, via)
  for item, n in pairs(items) do
    if n > 0 then ns.Ledger.Items(kind, who, item, n, via) end
  end
end

-- Your own orders' side: what passes between you and an alchemist who is making or made an order
-- of yours goes in your diary (Ledger.Note), whether or not you keep books yourself.
local function note(kind, who, items, via)
  for item, n in pairs(items) do
    if n > 0 then ns.Ledger.Note({ k = kind, who = who, item = item, n = n, via = via }) end
  end
end

local function noteGold(who, copper, via)
  if copper ~= 0 then ns.Ledger.Note({ k = "gold", who = who, n = copper, via = via }) end
end

-- Mail you collect --------------------------------------------------------------------------------

-- Whether a subject is one of the auction house's ("Auction expired: ..."), whatever the item.
local function auctionSubject(subject)
  if type(subject) ~= "string" then return false end
  for _, form in ipairs({ AUCTION_EXPIRED_MAIL_SUBJECT, AUCTION_REMOVED_MAIL_SUBJECT, AUCTION_WON_MAIL_SUBJECT,
    AUCTION_SOLD_MAIL_SUBJECT, AUCTION_OUTBID_MAIL_SUBJECT }) do
    if type(form) == "string" then
      local pattern = "^" .. form:gsub("%p", "%%%0"):gsub("%%%%s", ".*") .. "$"
      if subject:find(pattern) then return true end
    end
  end
  return false
end

-- A mail from another player: { who, tracked, unknown, money, items = { [slot] = { item, n } } }.
-- tracked: it goes in your books. unknown: the game couldn't name who sent it (a server hiccup:
-- the name may come with the next look at the inbox). nil for the auction house, the game, a COD
-- you'd pay for, and mail that is nobody's business.
local function readMail(index)
  if not GetInboxHeaderInfo then return nil end
  local _, _, sender, subject, money, cod, _, itemCount, _, wasReturned, _, canReply, isGM = GetInboxHeaderInfo(index)
  if isGM then return nil end
  if GetInboxInvoiceInfo and GetInboxInvoiceInfo(index) then return nil end
  if cod and cod > 0 then return nil end
  local m = { money = money or 0, items = {} }
  if type(sender) ~= "string" or sender == "" or sender == UNKNOWNOBJECT or sender == UNKNOWN then
    if auctionSubject(subject) or ((itemCount or 0) == 0 and m.money == 0) then return nil end
    m.unknown = true
  else
    -- Mail nobody can answer is the auction house's or the game's. A mail of yours that came back
    -- is from the raider it was sent to, and taking it undoes the delivery.
    if canReply == false and not wasReturned then return nil end
    m.who = ns.Name(sender)
    m.tracked = Capture.Tracked(m.who)
    if not m.tracked then
      if ns.IsMine(sender) then return nil end -- your own, and no order: say nothing
      if not ns.Orders.MadeMine(m.who) then -- not your alchemist either
        if (itemCount or 0) > 0 or m.money > 0 then untracked(m.who, "mail from") end
        return nil
      end
    end
  end
  if itemCount and itemCount > 0 and GetInboxItem then
    for slot = 1, RECEIVE do
      local _, id, _, count = GetInboxItem(index, slot)
      if id then m.items[slot] = { item = id, n = count or 1 } end
    end
  end
  return m
end

-- Whose a mail with no sender's name must be: the one raider with an order you picked up who is
-- short of something in it. nil when there's none, or more than one.
local function guess(m)
  if m.guess ~= nil then return m.guess or nil end
  local me, found, many = ns.Me(), nil, false
  for _, o in ipairs(ns.Orders.Mine()) do
    local short = ns.Orders.Short(o, me)
    for _, it in pairs(m.items) do
      if short[it.item] and found ~= o.who then
        many = found ~= nil
        found = o.who
      end
    end
  end
  m.guess = (found and not many) and found or false
  return m.guess or nil
end

-- What was just taken from a mail: your alchemist's consumables are marked received on your
-- orders; the rest goes in your books under whoever sent it.
local function took(m, items, money)
  if m.who and ns.Orders.MadeMine(m.who) then
    note("in", m.who, items, "mail")
    noteGold(m.who, money, "mail")
  end
  local got = ns.Orders.Collected(m.who, items) -- with no name, from whichever alchemist is making it
  if got then
    for item in pairs(got) do items[item] = (items[item] or 0) - got[item] end
    if ns.Setting("announce") then
      ns.Print(string.format("received%s for your order: %s", m.who and (" from " .. m.who) or "", (ns.Catalog.List(got))))
    end
  end
  local rest = {}
  for item, n in pairs(items) do
    if n > 0 then rest[item] = n end
  end
  if not next(rest) and money == 0 then return end
  local who, via = m.who, "mail"
  if m.unknown then
    if #ns.Orders.Mine() == 0 then return end -- no orders picked up: nobody's mail is your business
    who, via = guess(m), "mail?"
    if not who then
      if not m.warned then
        m.warned = true
        ns.Print("the game didn't name who sent that mail, so it isn't in your books. If it was for an order: /alem in <name> <n> <item>, or Mats OK on the Board.")
      end
      return
    end
    if not m.said then
      m.said = true
      ns.Print(string.format("the game didn't name who sent that mail. %s is the only one short of what's in it, so it's recorded as theirs; delete it on the Log tab if that's wrong.", who))
    end
  elseif not m.tracked then
    return
  end
  record("in", who, rest, via)
  if money > 0 then ns.Ledger.Gold(who, money, via) end
  announce(who, "mail from", rest, money)
end

-- Mats left in the mailbox -------------------------------------------------------------------------
-- Bags are small: a raider's mats may sit in the mailbox until it's time to craft. They aren't in
-- the books until taken, but what the mailbox held when last open is written down by sender, so
-- the window can say the mats have come.

local function noteInbox()
  if not (ns.Identified() and GetInboxHeaderInfo and GetInboxItem) then return end
  local by = {}
  for i = 1, (GetInboxNumItems and GetInboxNumItems() or 0) do
    local _, _, sender, _, _, cod, _, itemCount, _, wasReturned, _, canReply, isGM = GetInboxHeaderInfo(i)
    local named = type(sender) == "string" and sender ~= "" and sender ~= UNKNOWNOBJECT and sender ~= UNKNOWN
    local theirs = named and not isGM and not wasReturned and canReply ~= false and not (cod and cod > 0)
      and not (GetInboxInvoiceInfo and GetInboxInvoiceInfo(i))
    local who = theirs and (itemCount or 0) > 0 and ns.Name(sender)
    if who then
      by[who] = by[who] or {}
      for slot = 1, RECEIVE do
        local _, id, _, count = GetInboxItem(i, slot)
        if id then by[who][id] = (by[who][id] or 0) + (count or 1) end
      end
    end
  end
  ns.Db().inbox[ns.Me()] = { at = ns.Now(), by = by }
  ns.Orders.PublishWaiting() -- so whoever sent them sees they've come
end

-- What someone (their alts counted) has in this character's mailbox, as last seen open.
function Capture.Waiting(who)
  local out = {}
  local seen = ns.Db().inbox[ns.Me()]
  who = ns.Main(who)
  if not (seen and who) then return out end
  for sender, items in pairs(seen.by) do
    if ns.Main(sender) == who then
      for item, n in pairs(items) do out[item] = (out[item] or 0) + n end
    end
  end
  return out
end

-- Of the mats someone is short of: what's in your mailbox to collect, and what isn't anywhere yet.
function Capture.Cover(who, short)
  local waiting, there, rest = Capture.Waiting(who), {}, {}
  for item, n in pairs(short or {}) do
    local have = math.min(n, waiting[item] or 0)
    if have > 1e-6 then there[item] = have end
    if n - have > 1e-6 then rest[item] = n - have end
  end
  return there, rest
end

-- The inbox as last drawn: by the time a take is seen, the client may have emptied the mail.
local inbox = {}
ns.On("MAIL_INBOX_UPDATE", function()
  local seen = {}
  for i = 1, (GetInboxNumItems and GetInboxNumItems() or 0) do seen[i] = readMail(i) end
  inbox = seen
  noteInbox()
end)
ns.On("MAIL_CLOSED", function() inbox = {} end)

local function tookItem(index, slot)
  local m = inbox[index]
  local it = m and m.items[slot]
  if not it then return end
  m.items[slot] = nil
  took(m, { [it.item] = it.n }, 0)
end

local function tookMoney(index)
  local m = inbox[index]
  if not (m and m.money > 0) then return end
  local money = m.money
  m.money = 0
  took(m, {}, money)
end

local function tookAll(index)
  local m = inbox[index]
  if not m then return end
  local items = {}
  for slot, it in pairs(m.items) do
    items[it.item] = (items[it.item] or 0) + it.n
    m.items[slot] = nil
  end
  local money = m.money
  m.money = 0
  took(m, items, money)
end

if hooksecurefunc then
  if TakeInboxItem then hooksecurefunc("TakeInboxItem", function(index, slot) tookItem(index, slot) end) end
  if TakeInboxMoney then hooksecurefunc("TakeInboxMoney", function(index) tookMoney(index) end) end
  if AutoLootMailItem then hooksecurefunc("AutoLootMailItem", function(index) tookAll(index) end) end
end

-- Mail you send -----------------------------------------------------------------------------------

-- What is attached to the letter being written, kept as it changes: once SendMail has run the
-- client may already have cleared it. The mail window sets the coin just before it sends.
local draft = { items = {}, money = 0, cod = 0 }
if hooksecurefunc then
  if SetSendMailMoney then hooksecurefunc("SetSendMailMoney", function(copper) draft.money = tonumber(copper) or 0 end) end
  if SetSendMailCOD then hooksecurefunc("SetSendMailCOD", function(copper) draft.cod = tonumber(copper) or 0 end) end
end
local function readDraft()
  local items, any = {}, false
  if GetSendMailItem then
    for slot = 1, SEND do
      local _, id, _, count = GetSendMailItem(slot)
      if id then
        items[id] = (items[id] or 0) + (count or 1)
        any = true
      end
    end
  end
  return items, any
end
ns.On("MAIL_SEND_INFO_UPDATE", function() draft.items = readDraft() end)

local sending -- the letter on its way, until the server says it went
local posting -- the same, when it's to a character of yours: stock on the move, not a delivery
local mailing -- the same, whoever it's to: mats for an order of yours are then in the mail (Orders.Mailed)
local function sent(recipient)
  sending, posting, mailing = nil, nil, nil
  local who = ns.Name(recipient)
  if not who then return end
  local items, any = readDraft()
  if not any then items = draft.items end
  local cod = math.max(GetSendMailCOD and GetSendMailCOD() or 0, draft.cod)
  local isCod = cod > 0
  local money = math.max(GetSendMailMoney and GetSendMailMoney() or 0, draft.money)
  if isCod then money = 0 end -- a COD asks for coin, it doesn't send any
  if not isCod then mailing = { who = who, items = items, money = money } end
  if not isCod and (ns.IsMine(who) or ns.Db().banks[who]) then posting = { who = who, items = items } end
  if not Capture.Tracked(who) then return end
  sending = { who = who, items = items, money = money }
end
if hooksecurefunc and SendMail then hooksecurefunc("SendMail", sent) end

ns.On("MAIL_SEND_SUCCESS", function()
  local s, p, m = sending, posting, mailing
  sending, posting, mailing, draft.items, draft.money, draft.cod = nil, nil, nil, {}, 0, 0
  if p then ns.Catalog.Posted(p.who, p.items) end
  if m and ns.Orders.MadeMine(m.who) then
    note("out", m.who, m.items, "mail")
    noteGold(m.who, -m.money, "mail")
  end
  local noted = m and ns.Orders.Mailed(m.who, m.items)
  if noted and ns.Setting("announce") then
    ns.Print(string.format("in the mail to %s for your order: %s. It counts once they collect it.", m.who, (ns.Catalog.List(noted))))
  end
  if not s then return end
  record("out", s.who, s.items, "mail")
  if s.money > 0 then ns.Ledger.Gold(s.who, -s.money, "mail") end
  announce(s.who, "mailed to", s.items, s.money)
end)
ns.On("MAIL_FAILED", function() sending, posting, mailing, draft.money, draft.cod = nil, nil, nil, 0, 0 end)

-- Trades ------------------------------------------------------------------------------------------

local trade -- the trade as last accepted by either side
local function readTrade()
  local who = ns.UnitName("NPC")
  if not who then return nil end
  local t = { who = who, mine = {}, theirs = {} }
  for slot = 1, TRADE_SLOTS do
    local id = GetTradePlayerItemLink and itemID(GetTradePlayerItemLink(slot))
    if id then
      local _, _, count = GetTradePlayerItemInfo(slot)
      t.mine[id] = (t.mine[id] or 0) + (count or 1)
    end
    id = GetTradeTargetItemLink and itemID(GetTradeTargetItemLink(slot))
    if id then
      local _, _, count = GetTradeTargetItemInfo(slot)
      t.theirs[id] = (t.theirs[id] or 0) + (count or 1)
    end
  end
  t.myMoney = tonumber(GetPlayerTradeMoney and GetPlayerTradeMoney()) or 0
  t.theirMoney = tonumber(GetTargetTradeMoney and GetTargetTradeMoney()) or 0
  return t
end

ns.On("TRADE_SHOW", function() trade = nil end)
ns.On("TRADE_ACCEPT_UPDATE", function(mine, theirs)
  if mine == 1 or theirs == 1 then trade = readTrade() or trade end
end)
ns.On("TRADE_REQUEST_CANCEL", function() trade = nil end)

ns.On("UI_INFO_MESSAGE", function(kind, message)
  local done = (LE_GAME_ERR_TRADE_COMPLETE and kind == LE_GAME_ERR_TRADE_COMPLETE)
    or (ERR_TRADE_COMPLETE and message == ERR_TRADE_COMPLETE)
  if not (done and trade) then return end
  local t = trade
  trade = nil
  if ns.Orders.MadeMine(ns.Name(t.who)) then
    note("in", t.who, t.theirs, "trade")
    note("out", t.who, t.mine, "trade")
    noteGold(t.who, t.theirMoney - t.myMoney, "trade")
  end
  if ns.IsMine(t.who) and not Capture.Tracked(t.who) then return end
  if not Capture.Tracked(t.who) then return untracked(t.who, "the trade with") end
  record("in", t.who, t.theirs, "trade")
  record("out", t.who, t.mine, "trade")
  local net = t.theirMoney - t.myMoney
  if net ~= 0 then ns.Ledger.Gold(t.who, net, "trade") end
  announce(t.who, "trade, from", t.theirs, t.theirMoney)
  announce(t.who, "trade, to", t.mine, t.myMoney)
end)
