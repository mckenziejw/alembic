# Alembic

A guild's order board for consumables, for WoW: Forever. Everyone installs it. Raiders order from a
menu of what the guild's alchemists can actually make and are told which mats to mail; an alchemist
picks the order up, the addon watches their mailbox for the mats, and mailing the consumables closes
the order. The minimap button or `/alem` opens it.

## For everyone

The first time the window opens, a walkthrough takes you through ordering, a step at a time, in
the strip under the tabs; **Skip** ends it and Settings starts it again. After that the strip says
what the tab you're on is for.

- **To do**: what's waiting on you, most pressing first: mats to mail and to whom, an order that's
  been sent and is in your mailbox (**Got it** once you have it), and for alchemists orders to
  pick up, craft and send. In grey, what you're only waiting for. Click a line to go where it's
  dealt with. The tab and the minimap button's tooltip count what's waiting.
- **Menu**: every consumable an alchemist in the guild can make and who makes it. Click one to open
  it: its icon (point at it for the game's tooltip), what it does, and the mats for however many
  you type. **Add to basket** puts that many in. The basket sits beside the menu: what's in it,
  the mats you'll mail in all, and who can make it. Click a basket line to change how many, the
  **x** to take it out, then **Place order**. The box searches the menu.
- **My orders**: each order's status, who picked it up, and the mats still to mail. Click an order
  to open it: each item with the alchemist making it, and what to mail to each of them. A notice on
  screen and a chat line tell you when something is picked up, when an alchemist has all their
  mats, and when the order has been sent; click the notice to clear it. Every half hour a notice
  says who you still owe mats, though not in combat, a raid or a dungeon. **Cancel** on an order's line calls it off (it asks twice), as does **Cancel
  order** at the foot.
  Mats count as received when the alchemist collects them from their mailbox. Until then, what
  you've posted shows as in the mail, apart from what's still to send. Only your own copy knows that.
  Likewise, consumables you collect from your alchemist show as received at once, though the
  order reads as sent only when the alchemist's copy has told yours.
- **Board**: every order waiting or being made, and who has it. Click one to open it.

An order can be shared between alchemists, each making some of it; you then mail each of them the
mats for their part. Hold your mats for an item until an alchemist has picked it up: then you know
who to mail.

- **Settings**: notices on screen, reminders and chat lines on or off, the minimap button, the
  window's size, the walkthrough, who the guild names as its crafters, and **Sync now** to ask the
  guild for anything your board is missing. The button at the end of a line changes it. Alchemists also see their bank
  characters, alts and anyone tracked, each with **Remove**, and add them in the box below
  (`bank <name>`, `alias <alt> = <main>`, `track <name>`). Everything here has a slash command
  too: `/alem help` lists them.

The minimap button opens the window; right-click it for Settings, drag it to move it, and
`/alem minimap` or the Settings tab hides it. If another addon has loaded LibDBIcon, the button is
made through that, so addons that tidy minimap buttons pick it up.

The Menu can narrow to what your class is expected to bring: list each class's consumables by
item ID in `Data/Classes.lua`, and a **For my class** button appears on the Menu for the classes
that have some.

## For alchemists

Anyone who knows an Alchemy recipe; the tabs appear by themselves.

A guild can keep that to its designated crafters. Someone who can edit the guild information adds
a line to it:

    Alchemists: Vex Ashfall, Brew Mash

Only the alchemists named are then on the menu and can pick orders up; a first name alone will do.
With no such line, every alchemist with the addon counts. `/alem crafters` shows who is named.

- **Board**: click an order to open it, and **Pick up** the items you'll make; the rest stay on the
  board for another alchemist. **Pick up all** takes everything in it you can make that nobody has.
  **Put back**, on an item or the whole order, returns it to the board, less anything already
  handed over. **Mats OK** counts the missing mats as received, for someone who
  paid another way. **Delivered** closes an order handed over where the addon couldn't see.
- **Craft**: what to make: the orders you picked up plus your own kit, less what you hold.
- **Mats**: the reagents that takes, what you have, and what's missing. **Shopping list** makes an
  Auctionator list of the missing ones.
  Mats on a bank alt count once you name it: `/alem bank <name>` (again to stop; `/alem bank`
  lists them). Each character on your account writes down what it holds whenever it's on, so a
  bank's count is as fresh as its last login. Mail counts too: what's in your mailbox and a
  bank's, as last seen open, and what you post to a character of yours from the moment it goes.
  **Elsewhere** shows the part not on you; hover for where. Only what's on you counts as ready to
  craft or hand over: on Craft, **Mats for** reads `2 (5 if fetched)` in amber when your mailbox
  and banks would cover more casts, and hovering the row says where each reagent is.
  A character you named as a bank gets a **Send** tab of its own: what it holds that your
  alchemist is short of on them, how much is already in their mailbox, and how much to post now.
  It comes down as you post, and opening a mailbox on the bank says the same in chat. It's what
  the alchemist needed when last on, for the orders they'd picked up and their kit.
- **Stock**: everything you hold that alchemy uses or makes, consumables first: on you, elsewhere
  (your mailbox and banks; hover for where), in all, how many your orders and kit need, and what
  it's worth. The box searches it.
- **My kit**: what you use a raid (`2 flask of supreme power`), times the raids you want covered.
  Stock promised to orders doesn't count as yours.
- **Accounts** and **Log**: your books. One row a raider: what's left to deliver, mats in or short,
  what the shortfall is worth, coin paid, what they owe. The log lists everything recorded and lets
  you delete a wrong entry.

**What an alchemist's addon records by itself**, for anyone with an order they picked up:

- mail collected from them: every stack and any coin;
- mail sent to them, once the server confirms it went;
- trades with them, both sides, when the trade completes.

Mail from the auction house, CODs, and people with no order is left alone; so is mail from your own
characters, unless one of them has an order with you. Characters are known by first name and surname
together, so two who share a first name are two people. Your
books cover only the items you picked up. A raider's mats cover what you picked up first, first.
Consumables you send fill it in the same order, and an order is done when every alchemist's part
of it has gone. If a raider mails from an alt,
`/alem alias <alt> = <main>`. Hand-overs the addon can't see are typed in the box on Accounts or Log:
`in <name> <n> <item>`, `out <name> <n> <item>`, `gold <name> <amount>`.

**How the guild stays in step.** Orders and menus travel on the guild's addon channel. Every change
is sent as it happens; on logging in, each member says what they hold and the others fill in what's
missing, in both directions. The newest revision of an order wins, so when two alchemists pick up
the same item in the same moment, one gets it and both see who; when they pick up different items
of one order in the same moment, both keep theirs. `/alem sync` asks again by hand.

## Limits

- Only members who are online hear a change as it happens; the rest catch up when they log in, as
  long as someone who has it is online then.
- An order lives 30 days from when it was placed, whatever its state, then drops off every board.
- An item of an order goes to one alchemist whole: ten flasks can't be split five and five.
- Only Alchemy recipes are known. A kit can hold any item, by link or id, but it's bought, not made.
- Collecting a mail with full bags records all of it, though some stays in the mailbox. Delete the
  extra on the Log tab.
- The board trusts the guild: nothing stops a member's addon claiming to be someone else.

## Crafting

On the Craft tab, **Craft next** makes one consumable's whole count: the first on the plan you
have the mats on you for, or the row you selected. The game lets an addon start a craft only from
a click or key press of yours, and one recipe a press, so a list of different consumables is one
press each. `/alem craft` does the same from a macro or key binding. Your Alchemy window has to
be open.

## Versions

Copies of different versions may not read each other's orders. Each copy says its version on the
guild channel when you log in; anyone with a newer one answers, and whoever is behind is told
once in chat to update.

## Installing

Get it from CurseForge, or download the zip from this repository's releases and put the `Alembic`
folder in `World of Warcraft/_forever_/Interface/AddOns`. Everyone in the guild who orders or
crafts needs it. `/alem` opens it.

## Working on it

    uv run --with lupa python tests/run.py            # the tests, on Lua 5.1 as the game runs
    uv run --with lupa python tests/run.py orders     # those whose file name contains "orders"
    python tools/deploy.py                            # copy this checkout into the game on this computer

The tests run the addon against `tests/wow.lua`, a stand-in for the game client that can run
several clients at once and carry what they say to each other. Nothing in them is the real game:
mail, trades, crafting and the guild channel are only proved by playing.

`Data/Recipes.lua` is generated from game data and isn't edited by hand.

## Releasing

Push a tag like `v0.2.0`. The release workflow runs the tests, builds `Alembic-v0.2.0.zip` with the
[BigWigs packager](https://github.com/BigWigsMods/packager), attaches it to a GitHub release, and
uploads it to CurseForge when the repository has a `CF_API_KEY` secret and `Alembic.toc` has the
project's id in `## X-Curse-Project-ID`. `CHANGELOG.md` is what the release says changed.
