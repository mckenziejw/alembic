-- What you can type: the slash commands, and the same grammar for the box at the foot of the window.
-- Orders are placed and picked up in the window; these are an alchemist's corrections to their books.
local _, ns = ...
local Commands = {}
ns.Commands = Commands

local function trim(s)
  return ((s or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

-- "<name> <rest>" -> name, rest. A name is one word or two ("Thrall Hellscream"); it ends where
-- the number or the item link begins.
local function nameAnd(text)
  text = trim(text)
  local who, rest = text:match("^([^%d|]-)%s+(%-?[%d|].*)$")
  if not who then who, rest = text:match("^(%S+)%s*(.*)$") end
  if not who or who == "" or who:find("|", 1, true) then return nil end -- a link, not a name
  return ns.Name(who), rest or ""
end

-- "<alt> = <main>" -> alt, main. Without the "=": four words are two names of two, two words are
-- two names of one, unless together they are an alt already named, which is then undone.
local function altAndMain(text)
  local alt, main = text:match("^(.-)%s*=%s*(.-)$")
  if alt then return alt, main ~= "" and main or nil end
  local words = {}
  for w in text:gmatch("%S+") do words[#words + 1] = w end
  if #words == 4 then return words[1] .. " " .. words[2], words[3] .. " " .. words[4] end
  if #words == 2 and not ns.Db().alias[ns.Name(text)] then return words[1], words[2] end
  if #words <= 2 then return text, nil end
end

-- Items in or out, typed: "<name> <n> <item>[, ...]".
function Commands.Move(kind, text)
  local who, rest = nameAnd(text)
  if not who then return false, "who?" end
  local items, why = ns.Catalog.ParseItems(rest, false)
  if not items then return false, why end
  local moved = {}
  for _, it in ipairs(items) do
    ns.Ledger.Items(kind, who, it.item, it.n, "manual")
    moved[it.item] = (moved[it.item] or 0) + it.n
  end
  return true, string.format("%s %s: %s", kind == "in" and "from" or "to", who, (ns.Catalog.List(moved)))
end

-- "<name> <gold>": coin they paid; a negative amount is coin you paid them.
function Commands.Gold(text)
  local who, rest = nameAnd(text)
  local gold = tonumber((rest or ""):match("^(-?[%d%.]+)%s*g?$"))
  if not (who and gold) then return false, "gold <name> <amount in gold>" end
  ns.Ledger.Gold(who, math.floor(gold * 10000 + 0.5), "manual")
  return true, string.format("%s %s %s", who, gold >= 0 and "paid" or "was paid", ns.Money(math.abs(gold) * 10000))
end

-- "<n> <item>": what you use a raid; 0 takes it off.
function Commands.Kit(text)
  text = trim(text)
  local zero = text:match("^0%s+(.+)$")
  local items, why = ns.Catalog.ParseItems(zero or text, false)
  if not items then return false, why end
  local set = {}
  for _, it in ipairs(items) do
    ns.Plan.SetKit(it.item, zero and 0 or it.n)
    set[#set + 1] = zero and ("no " .. ns.Catalog.ItemName(it.item)) or (it.n .. " " .. ns.Catalog.ItemName(it.item))
  end
  return true, "your kit, a raid: " .. table.concat(set, ", ")
end

-- "<alt> = <main>": an alt's mail and orders count as its main's. "<alt>" alone undoes it.
function Commands.Alias(text)
  local alt, main = altAndMain(trim(text))
  if not (alt and ns.Ledger.Alias(alt, main)) then return false, "alias <alt> = <main>" end
  return true, main and string.format("%s counts as %s", ns.Name(alt), ns.Main(alt)) or (ns.Name(alt) .. " stands alone")
end

-- "<name>": keep a ledger for someone who has no order.
function Commands.Track(text)
  local who = ns.Name(text)
  if not who then return false, "track <name>" end
  ns.Db().tracked[who] = true
  ns.Changed()
  return true, "keeping a ledger for " .. who
end

-- "<name>": a character of yours whose bags, bank and mailbox count as your stock; again to stop.
function Commands.Bank(text)
  local who = ns.Name(text)
  if not who then return false, "bank <name>" end
  local on, seen = ns.Catalog.SetBank(who)
  if not on then return true, who .. " no longer counts towards your stock" end
  if seen then
    return true, string.format("%s's bags and bank count towards your stock, as of %s", who, ns.Ago(ns.Now() - ns.Db().stock[who].at))
  end
  return true, who .. " will count towards your stock once they've logged in with Alembic on: nothing is written down for them yet"
end

-- Asks the guild for anything your board is missing, and says again what you can make.
function Commands.Sync()
  ns.Orders.PublishMenu()
  ns.Comm.Hello()
  return true, "asked the guild"
end

-- The box at the foot of the window: what a line means depends on the tab it was typed on.
function Commands.Entry(tab, text)
  text = trim(text)
  if text == "" then return false, nil end
  if tab == "kit" then return Commands.Kit(text) end
  local first, rest = text:match("^(%S+)%s*(.*)$")
  local word = first:lower()
  if tab == "settings" then
    if word == "bank" and rest ~= "" then return Commands.Bank(rest) end
    if word == "alias" and rest ~= "" then return Commands.Alias(rest) end
    if word == "track" and rest ~= "" then return Commands.Track(rest) end
    return false, "bank <name>, alias <alt> = <main>, or track <name>"
  end
  if word == "in" or word == "out" then return Commands.Move(word, rest) end
  if word == "gold" then return Commands.Gold(rest) end
  return false, "in <name> <n> <item>, out <name> <n> <item>, or gold <name> <amount>"
end

-- Slash ---------------------------------------------------------------------------------------

local function help()
  ns.Print("/alem - open the window: order from the Menu, follow it on My orders; To do lists what's waiting on you. Alchemists pick orders up on the Board.")
  ns.Print("  Everything below is also in the window, most of it on the Settings tab (/alem settings).")
  ns.Print("  /alem sync - ask the guild for anything your board is missing. /alem announce on|off - chat lines")
  ns.Print("  /alem minimap - show or hide the minimap button")
  ns.Print("  /alem crafters - who the guild names as its crafters (a line in the guild information:  Alchemists: Firstname Lastname, ...)")
  ns.Print("For alchemists, to correct the books (mail and trades with people who ordered are recorded on their own):")
  ns.Print("  /alem in|out <name> <n> <item>[, ...] - mats or consumables handed over some other way")
  ns.Print("  /alem gold <name> <amount> - coin they paid you (negative: you paid them)")
  ns.Print("  /alem status <name> - their account. /alem forget <name> - wipe it")
  ns.Print("  /alem alias <alt> = <main> - count an alt's mail as its main's (/alem alias <alt> to undo)")
  ns.Print("  /alem track <name> - record mail and trades with someone who has no order")
  ns.Print("  /alem kit <n> <item> - what you use a raid (0 removes). /alem raids <n> - raids your kit covers (now "
    .. ns.Setting("raids") .. ")")
  ns.Print("  /alem bank <name> - count what a character of yours holds as your stock (again to stop). /alem bank - list them")
  ns.Print("  /alem craft - make the next consumable you have the mats for; one a press, so put it in a macro")
  ns.Print("  /alem shop - Auctionator shopping list for everything the plan is missing")
end

local function onOff(value)
  if value == "on" then return true end
  if value == "off" then return false end
end

local function say(ok, message)
  if message then ns.Print((ok and "" or "not done: ") .. message) end
end

SLASH_ALEMBIC1 = "/alem"
SLASH_ALEMBIC2 = "/alembic"
SlashCmdList.ALEMBIC = function(input)
  local cmd, arg = trim(input):match("^(%S*)%s*(.-)$")
  cmd = (cmd or ""):lower()
  if cmd == "" then
    ns.Window.Toggle()
  elseif cmd == "sync" then
    say(Commands.Sync())
  elseif cmd == "in" or cmd == "out" then
    say(Commands.Move(cmd, arg))
  elseif cmd == "gold" then
    say(Commands.Gold(arg))
  elseif cmd == "kit" then
    say(Commands.Kit(arg))
  elseif cmd == "raids" and tonumber(arg) then
    ns.SetSetting("raids", math.max(1, math.min(20, math.floor(tonumber(arg)))))
    ns.Print("your kit covers " .. ns.Setting("raids") .. " raid(s)")
  elseif cmd == "status" and arg ~= "" then
    local who = ns.Main(arg)
    ns.Print(who .. ": " .. table.concat(ns.Ledger.Summary(who), "; "))
  elseif cmd == "forget" and arg ~= "" then
    local who = ns.Main(arg)
    ns.Db().tracked[who] = nil
    ns.Print(string.format("forgot %s: %d entries", who, ns.Ledger.Forget(who)))
  elseif cmd == "alias" and arg ~= "" then
    say(Commands.Alias(arg))
  elseif cmd == "track" and arg ~= "" then
    say(Commands.Track(arg))
  elseif cmd == "minimap" then
    ns.Minimap.SetShown(not ns.Minimap.IsShown())
    ns.Print("minimap button " .. (ns.Minimap.IsShown() and "shown" or "hidden"))
  elseif cmd == "settings" then
    ns.Window.Open("settings")
  elseif cmd == "bank" then
    if arg ~= "" then
      say(Commands.Bank(arg))
    else
      local names = {}
      for name in pairs(ns.Db().banks) do
        local stock = ns.Db().stock[name]
        names[#names + 1] = name .. (stock and (" (as of " .. ns.Ago(ns.Now() - stock.at) .. ")") or " (not seen yet)")
      end
      table.sort(names)
      ns.Print(#names > 0 and ("your banks: " .. table.concat(names, ", ")) or "no banks named: /alem bank <name>")
    end
  elseif cmd == "crafters" then
    ns.Orders.ReadCrafters()
    local names = ns.Orders.CrafterList()
    if names then
      ns.Print("your guild's crafters, from its guild information: " .. table.concat(names, ", "))
      local absent = {}
      for _, name in ipairs(names) do
        local found = false
        for crafter in pairs(ns.Db().menus) do
          if crafter == name or crafter:match("^%S+") == name then found = true end
        end
        if not found then absent[#absent + 1] = name end
      end
      if #absent > 0 then ns.Print("not seen with Alembic and an Alchemy recipe yet: " .. table.concat(absent, ", ")) end
      if ns.Db().menus[ns.Me()] and not ns.Orders.Designated() then ns.Print("you aren't named, so you're not on the menu") end
    else
      ns.Print("your guild names no crafters, so every alchemist with Alembic is on the menu.")
      ns.Print("To name them, someone who can edit the guild information adds a line:  Alchemists: Firstname Lastname, Firstname Lastname")
    end
  elseif cmd == "craft" then
    -- For a macro or key binding: each press makes the next consumable you have the mats for.
    local c = ns.Plan.Next()
    if c then say(ns.Plan.Craft(c)) else say(false, "nothing on the plan that the mats on you cover") end
  elseif cmd == "shop" then
    ns.Plan.Shop()
  elseif cmd == "announce" and onOff(arg:lower()) ~= nil then
    ns.SetSetting("announce", onOff(arg:lower()))
    ns.Print("announce " .. arg:lower())
  else
    help()
  end
end
