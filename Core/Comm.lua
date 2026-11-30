-- Keeps every guild member's copy of the board the same, over the guild's addon channel.
--
-- What is shared is a set of records (orders and alchemists' menus, Core/Orders.lua), each with a
-- key, a revision that rises with every change, and its contents as text. The newer revision wins;
-- between two of the same revision, the one whose text sorts later, so everyone picks alike.
--
--   D;key;rev;i;n;text   a record, in n pieces of which this is the i-th. Sent on every change.
--   H;i;n;key=rev,...    on logging in: everything the sender holds. Whoever holds something newer,
--                        or something the sender lacks, sends it; whoever holds something older...
--   Q;name;key,...       ...asks the sender for it, and the sender sends it to the guild.
--   V;version            the sender's Alembic. Said on logging in; whoever has a newer one says
--                        theirs, and whoever hears of a newer one is told once to update.
--
-- Answers wait a random moment and are dropped if someone else gets in first.
local _, ns = ...
local Comm = {}
ns.Comm = Comm

local PREFIX = "Alembic"
local PIECE = 190 -- bytes of a record a message carries; a message holds 255
local BURST, PER_SECOND = 8, 1 -- the game drops addon messages sent faster than this

local records -- { Keys() -> { [key] = rev }, Get(key) -> rev, text, Apply(key, rev, text) }
function Comm.Serve(store)
  records = store
end

-- Whether (rev, text) beats (otherRev, otherText).
function Comm.Newer(rev, text, otherRev, otherText)
  if not otherRev then return true end
  if rev ~= otherRev then return rev > otherRev end
  return (text or "") > (otherText or "")
end

-- Sending ------------------------------------------------------------------------------------------

local queue, tokens, last, pumping = {}, BURST, nil, false
local sayVersion -- below, with the rest about versions

local function online()
  return IsInGuild ~= nil and IsInGuild() and C_ChatInfo ~= nil and C_ChatInfo.SendAddonMessage ~= nil
end

local function pump()
  pumping = false
  local now = GetTime and GetTime() or 0
  if last then tokens = math.min(BURST, tokens + (now - last) * PER_SECOND) end
  last = now
  while #queue > 0 and tokens >= 1 do
    tokens = tokens - 1
    pcall(C_ChatInfo.SendAddonMessage, PREFIX, table.remove(queue, 1), "GUILD")
  end
  if #queue > 0 and not pumping then
    pumping = true
    C_Timer.After(1 / PER_SECOND, pump)
  end
end

local function send(text)
  if not (online() and ns.Identified()) then return end
  queue[#queue + 1] = text
  pump()
end

-- Sends a record to the guild now.
function Comm.Push(key)
  if not records then return end
  local rev, text = records.Get(key)
  if not rev then return end
  local n = math.max(1, math.ceil(#text / PIECE))
  for i = 1, n do
    send(string.format("D;%s;%d;%d;%d;%s", key, rev, i, n, text:sub((i - 1) * PIECE + 1, i * PIECE)))
  end
end

-- Sends a record in a moment, unless someone else sends one as new first.
local waiting = {} -- [key] = true
local function pushSoon(key)
  if waiting[key] then return end
  waiting[key] = true
  C_Timer.After(1 + math.random() * 5, function()
    if waiting[key] then
      waiting[key] = nil
      Comm.Push(key)
    end
  end)
end

-- Everything held, to the guild: said on logging in, and by /alem sync.
function Comm.Hello()
  if not (records and online()) then return end
  local pairsText, pieces = {}, {}
  local function flush()
    if #pairsText > 0 then pieces[#pieces + 1] = table.concat(pairsText, ",") end
    pairsText = {}
  end
  local size = 0
  for key, rev in pairs(records.Keys()) do
    local pair = key .. "=" .. rev
    if size + #pair + 1 > PIECE then
      flush()
      size = 0
    end
    pairsText[#pairsText + 1] = pair
    size = size + #pair + 1
  end
  flush()
  if #pieces == 0 then pieces[1] = "" end
  for i, piece in ipairs(pieces) do send(string.format("H;%d;%d;%s", i, #pieces, piece)) end
  sayVersion()
end

-- Versions -----------------------------------------------------------------------------------------
-- Copies of different versions may not read each other's orders, so everyone should hear when
-- theirs is behind. A copy run straight from the source has no version and takes no part.

local function versionNumber(text)
  local a, b, c = tostring(text or ""):match("(%d+)%.(%d+)%.?(%d*)")
  if not a then return nil end
  return tonumber(a) * 1000000 + tonumber(b) * 1000 + (tonumber(c) or 0)
end

local version -- this copy's, as the .toc gives it
local newest, announcing = 0, false -- the newest heard of, and whether ours is about to be said

function Comm.SetVersion(text)
  version, newest, announcing = versionNumber(text) and tostring(text):match("%d+%.%d+%.?%d*") or nil, 0, false
end
do
  local metadata = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
  local ok, text = pcall(function() return metadata and metadata("Alembic", "Version") end)
  Comm.SetVersion(ok and text or nil)
end

function Comm.Version()
  return version
end

function sayVersion()
  if version then send("V;" .. version) end
end

local function gotVersion(sender, text)
  local theirs, mine = versionNumber(text), versionNumber(version)
  if not (theirs and mine) then return end
  if theirs > mine then
    if theirs > newest then
      newest = theirs
      ns.Print(string.format("version %s is out (%s has it) and you have %s. Update, or your board may fall out of step with the guild's.",
        text:match("%d+%.%d+%.?%d*"), sender, version))
    end
  elseif theirs < mine and not announcing then
    -- They're behind: say ours in a moment, unless someone else does first.
    announcing = true
    C_Timer.After(2 + math.random() * 6, function()
      if announcing then
        announcing = false
        sayVersion()
      end
    end)
  end
  if theirs >= mine then announcing = false end
end

-- Receiving ----------------------------------------------------------------------------------------

local parts = {} -- [sender .. key .. rev] = { n, [i] = text }
local hellos = {} -- [sender] = { n, [i] = text }

local function whole(store, id, i, n, text)
  local p = store[id]
  if not p or p.n ~= n then
    p = { n = n }
    store[id] = p
  end
  p[i] = text
  for j = 1, n do
    if not p[j] then return nil end
  end
  store[id] = nil
  return table.concat(p, "", 1, n)
end

local function gotRecord(sender, key, rev, text)
  local mine, mineText = records.Get(key)
  if mine and not Comm.Newer(rev, text, mine, mineText) then
    -- Theirs is no newer. If it's older they'll want mine; if it's the same there's nothing to say.
    if mine == rev and mineText == text then waiting[key] = nil else pushSoon(key) end
    return
  end
  waiting[key] = nil
  records.Apply(key, rev, text, sender)
end

local function gotHello(sender, text)
  local theirs, want = {}, {}
  for key, rev in text:gmatch("([^,=]+)=(%d+)") do theirs[key] = tonumber(rev) end
  local mine = records.Keys()
  for key, rev in pairs(mine) do
    if not theirs[key] or theirs[key] < rev then pushSoon(key) end
  end
  for key, rev in pairs(theirs) do
    if not mine[key] or mine[key] < rev then want[#want + 1] = key end
  end
  -- Ask in a moment: someone else may have sent them by then.
  if #want == 0 then return end
  C_Timer.After(2 + math.random() * 6, function()
    local still, size = {}, 0
    local now = records.Keys()
    for _, key in ipairs(want) do
      if (not now[key] or now[key] < theirs[key]) and size + #key < PIECE then
        still[#still + 1] = key
        size = size + #key + 1
      end
    end
    if #still > 0 then send(string.format("Q;%s;%s", sender, table.concat(still, ","))) end
  end)
end

function Comm.Receive(text, sender)
  if not records or type(text) ~= "string" then return end
  sender = ns.Name(sender)
  if not sender or sender == ns.Me() then return end
  local kind, rest = text:match("^(%a);(.*)$")
  if kind == "D" then
    local key, rev, i, n, piece = rest:match("^([^;]+);(%d+);(%d+);(%d+);(.*)$")
    rev, i, n = tonumber(rev), tonumber(i), tonumber(n)
    if not (key and rev and i and n and i >= 1 and i <= n and n <= 40) then return end
    local full = whole(parts, sender .. ";" .. key .. ";" .. rev, i, n, piece)
    if full then gotRecord(sender, key, rev, full) end
  elseif kind == "H" then
    local i, n, piece = rest:match("^(%d+);(%d+);(.*)$")
    i, n = tonumber(i), tonumber(n)
    if not (i and n and i >= 1 and i <= n and n <= 40) then return end
    local full = whole(hellos, sender, i, n, piece .. ",")
    if full then gotHello(sender, full) end
  elseif kind == "V" then
    gotVersion(sender, rest)
  elseif kind == "Q" then
    local who, keys = rest:match("^([^;]+);(.*)$")
    if ns.Name(who) ~= ns.Me() then return end
    for key in keys:gmatch("[^,]+") do pushSoon(key) end
  end
end

ns.On("CHAT_MSG_ADDON", function(prefix, text, channel, sender)
  if prefix == PREFIX and channel == "GUILD" then Comm.Receive(text, sender) end
end)

ns.On("PLAYER_LOGIN", function()
  if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then C_ChatInfo.RegisterAddonMessagePrefix(PREFIX) end
  -- The guild isn't known the instant you log in, nor always your own name.
  ns.OnIdentified(function() C_Timer.After(8, Comm.Hello) end)
end)
