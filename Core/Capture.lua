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
  if told[who] or #ns.Orders.Mine() == 0 then return end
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

-- Mail you collect --------------------------------------------------------------------------------

-- A mail from another player: { who, money, items = { [slot] = { item, n } } }. nil for the auction
-- house, the game, a COD you'd pay for, and your own characters.
local function readMail(index)
  if not GetInboxHeaderInfo then return nil end
  local _, _, sender, _, money, cod, _, itemCount, _, wasReturned, _, canReply, isGM = GetInboxHeaderInfo(index)
  if type(sender) ~= "string" or sender == "" or isGM then return nil end
  -- Mail nobody can answer is the auction house's or the game's. A mail of yours that came back
  -- is from the raider it was sent to, and taking it undoes the delivery.
  if canReply == false and not wasReturned then return nil end
  if GetInboxInvoiceInfo and GetInboxInvoiceInfo(index) then return nil end
  if cod and cod > 0 then return nil end
  if ns.IsMine(sender) and not Capture.Tracked(sender) then return nil end -- your own, and no order: say nothing
  local m = { who = ns.Name(sender), money = money or 0, items = {} }
  if not Capture.Tracked(m.who) then
    if (itemCount or 0) > 0 or m.money > 0 then untracked(m.who, "mail from") end
    return nil
  end
  if itemCount and itemCount > 0 and GetInboxItem then
    for slot = 1, RECEIVE do
      local _, id, _, count = GetInboxItem(index, slot)
      if id then m.items[slot] = { item = id, n = count or 1 } end
    end
  end
  return m
end

-- The inbox as last drawn: by the time a take is seen, the client may have emptied the mail.
local inbox = {}
ns.On("MAIL_INBOX_UPDATE", function()
  local seen = {}
  for i = 1, (GetInboxNumItems and GetInboxNumItems() or 0) do seen[i] = readMail(i) end
  inbox = seen
end)
ns.On("MAIL_CLOSED", function() inbox = {} end)

local function tookItem(index, slot)
  local m = inbox[index]
  local it = m and m.items[slot]
  if not it then return end
  m.items[slot] = nil
  ns.Ledger.Items("in", m.who, it.item, it.n, "mail")
  announce(m.who, "mail from", { [it.item] = it.n })
end

local function tookMoney(index)
  local m = inbox[index]
  if not (m and m.money > 0) then return end
  ns.Ledger.Gold(m.who, m.money, "mail")
  announce(m.who, "mail from", {}, m.money)
  m.money = 0
end

local function tookAll(index)
  local m = inbox[index]
  if not m then return end
  local items = {}
  for slot, it in pairs(m.items) do
    items[it.item] = (items[it.item] or 0) + it.n
    m.items[slot] = nil
  end
  record("in", m.who, items, "mail")
  local money = m.money
  if money > 0 then
    ns.Ledger.Gold(m.who, money, "mail")
    m.money = 0
  end
  announce(m.who, "mail from", items, money)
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
local function sent(recipient)
  sending, posting = nil, nil
  local who = ns.Name(recipient)
  if not who then return end
  local items, any = readDraft()
  if not any then items = draft.items end
  local isCod = math.max(GetSendMailCOD and GetSendMailCOD() or 0, draft.cod) > 0
  if not isCod and (ns.IsMine(who) or ns.Db().banks[who]) then posting = { who = who, items = items } end
  if not Capture.Tracked(who) then return end
  local money = math.max(GetSendMailMoney and GetSendMailMoney() or 0, draft.money)
  local cod = math.max(GetSendMailCOD and GetSendMailCOD() or 0, draft.cod)
  if cod > 0 then money = 0 end -- a COD asks for coin, it doesn't send any
  sending = { who = who, items = items, money = money }
end
if hooksecurefunc and SendMail then hooksecurefunc("SendMail", sent) end

ns.On("MAIL_SEND_SUCCESS", function()
  local s, p = sending, posting
  sending, posting, draft.items, draft.money, draft.cod = nil, nil, {}, 0, 0
  if p then ns.Catalog.Posted(p.who, p.items) end
  if not s then return end
  record("out", s.who, s.items, "mail")
  if s.money > 0 then ns.Ledger.Gold(s.who, -s.money, "mail") end
  announce(s.who, "mailed to", s.items, s.money)
end)
ns.On("MAIL_FAILED", function() sending, posting, draft.money, draft.cod = nil, nil, 0, 0 end)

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
  if ns.IsMine(t.who) and not Capture.Tracked(t.who) then return end
  if not Capture.Tracked(t.who) then return untracked(t.who, "the trade with") end
  record("in", t.who, t.theirs, "trade")
  record("out", t.who, t.mine, "trade")
  local net = t.theirMoney - t.myMoney
  if net ~= 0 then ns.Ledger.Gold(t.who, net, "trade") end
  announce(t.who, "trade, from", t.theirs, t.theirMoney)
  announce(t.who, "trade, to", t.mine, t.myMoney)
end)
