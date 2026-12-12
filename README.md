# Alembic

A guild order board for consumables, for WoW: Forever.

Raiders order flasks, elixirs and potions from a menu of what the guild's alchemists can make. The
addon says which mats to mail and to whom, watches the alchemist's mailbox for them, and closes the
order when the consumables are sent.

Everyone in the guild who orders or crafts needs it.

- [Install](#install)
- [Quick start](#quick-start)
- [The tabs](#the-tabs)
- [For alchemists](#for-alchemists)
- [For officers](#for-officers)
- [Slash commands](#slash-commands)
- [How it works](#how-it-works)
- [Limits](#limits)
- [Working on it](#working-on-it)

Shorter texts to hand to a guild are in [`docs/`](docs): an
[announcement](docs/announcement.md) and a [quick start](docs/quickstart.md).

## Install

Get it from [CurseForge](https://www.curseforge.com/wow/addons/alembic), or download the zip from this repository's
[releases](https://github.com/mckenziejw/alembic/releases) and put the `Alembic` folder in
`World of Warcraft/_forever_/Interface/AddOns`. Restart the game.

The minimap button or `/alem` opens it.

Optional:

- Auctionator, for prices and shopping lists.
- EllesmereUI, whose window skin Alembic takes on. Switch it under Blizzard Skins+ > Window Skins >
  Third-Party Addons.

## Quick start

**Ordering**

1. Open the **Menu** and click a consumable.
2. Choose how many and press **Add to basket**.
3. Press **Place order**.
4. Wait for an alchemist to pick it up. You're told on screen and in chat.
5. Mail them the mats listed on **My orders**.
6. Collect your consumables from the mailbox.

Hold your mats until an alchemist has picked the item up: only then do you know who to mail.

**Crafting**

1. Open an order on the **Board** and press **Pick up** on what you'll make.
2. Collect the raider's mats from your mailbox. The addon counts them.
3. Make what's on the **Craft** tab.
4. Mail the consumables to the raider. That closes the order.

The first time the window opens, a walkthrough takes you through ordering. **Skip** ends it and
Settings starts it again.

## The tabs

| Tab | What it's for |
| --- | --- |
| **To do** | What's waiting on you, most pressing first. Click a line to go where it's dealt with. |
| **Menu** | Everything an alchemist in the guild can make, and who makes it. |
| **My orders** | Your orders: status, who has them, mats still to mail. |
| **Board** | Every order waiting or being made. |
| **Log** | What you sent the alchemists making your orders, and what you had from them. |
| **Settings** | Notices, reminders, chat lines, minimap button, window size, walkthrough. |

**To do** lists mats to mail and to whom, and orders sent to you that are in your mailbox (press
**Got it** once you have them). For alchemists it adds orders to pick up, craft and send. What
you're only waiting for is in grey. The tab and the minimap button's tooltip show the count.

**Menu.** Click a consumable to see its icon, what it does, and the mats for the amount you type.
The basket beside the menu shows what's in it, the mats you'll mail in all, and who can make it.
Click a basket line to change how many, or the **x** to take it out. The box searches the menu.

**My orders.** Click an order to see each item, the alchemist making it, and what to mail to each
of them. **Cancel** on an order's line calls it off; it asks twice.

**Log.** Mail and trades with an alchemist who is making, or made, an order of yours are written
down as they happen: the mats and coin you sent, the consumables and anything else you collected.
Only you see it, and nothing is worked out from it. It's there to look back on when an order and
your alchemist's books disagree. It starts with this version: nothing from before is in it.

- An order can be shared between alchemists. You then mail each of them the mats for their part.
- Mats count as received when the alchemist collects them. Until then, what you've posted shows
  as in the mail.
- Consumables you collect from your alchemist show as received at once.

**Notices.** News of an order slides in near the top of the screen and is said in chat: picked up,
mats all in, sent. Click a notice to clear it. At login you're reminded who you owe mats. A
reminder every four hours can be turned on in Settings. Reminders stay quiet in combat, in a raid
group, and in raids and dungeons.

**Minimap button.** Click to open, right-click for Settings, drag to move. `/alem minimap` hides it.
If another addon has loaded LibDBIcon the button is made through that, so addons that tidy minimap
buttons pick it up.

**Class filter.** The Menu can narrow to what your class is expected to bring. List each class's
consumables by item ID in `Data/Classes.lua`, and a **For my class** button appears for the classes
that have some.

## For alchemists

Anyone who knows an Alchemy recipe gets these tabs automatically.

| Tab | What it's for |
| --- | --- |
| **Board** | Pick up orders, put them back, mark them paid or delivered. |
| **Craft** | What to make, less what you hold: **Orders** you picked up, and **For myself**, your own kit. |
| **Mats** | The reagents that takes, what you have, and what's missing. |
| **Stock** | Everything you hold that alchemy uses or makes. |
| **My kit** | What you use in a raid, times the raids you want covered. |
| **Accounts**, **Log** | Your books, a row per raider, and everything recorded. |
| **Send** | On a bank character only: what to post to your alchemist. |

**Board**

- **Pick up** takes one item; **Pick up all** takes everything in the order you can make that
  nobody has. The rest stays on the board for another alchemist.
- **Put back** returns an item or the whole order, less anything already handed over.
- **Mats OK** counts the missing mats as received, for someone who paid another way.
- **Delivered** closes an order handed over where the addon couldn't see.

**Mats in your mailbox.** You can leave a raider's mats in the mailbox until you craft. Open the
mailbox once and the addon remembers what each raider sent: To do, the Board and Accounts then say
the mats are in your mailbox, not missing. They go in your books when you take them. The raider's
copy is told too, and stops asking for them.

**Craft.** Two views, chosen at the foot: **Orders** to fill and who they're for, and **For
myself**, your kit. Stock and mats count towards orders first. **Craft next** makes one consumable's whole count: the first on the plan you have the
mats on you for, or the row you selected. The game lets an addon start a craft only from a click or
key press, one recipe a press. `/alem craft` does the same from a macro or key binding. Your
Alchemy window has to be open.

**Mats.** **Shopping list** makes an Auctionator list of what's missing.

**Bank alts.** `/alem bank <name>` counts what a character of yours holds, and its mailbox, as your
stock; the same command again stops it.

- Each character on your account writes down what it holds whenever it's on, so a bank's count is
  as fresh as its last login.
- Mail counts: what's in your mailbox and a bank's as last seen open, and what you post to a
  character of yours from the moment it goes.
- **Elsewhere** shows the part not on you; hover for where. Only what's on you counts as ready to
  craft. On Craft, **Mats for** reads `2 (5 if fetched)` in amber when your mailbox and banks would
  cover more.
- The bank character gets a **Send** tab: what it holds that your alchemist is short of, how much
  is already in their mailbox, and how much to post now.

**My kit.** Type what you use a raid, such as `2 flask of supreme power`. Stock promised to orders
doesn't count as yours.

**Accounts and Log.** One row a raider: what's left to deliver, mats in or short, what the
shortfall is worth, coin paid, what they owe. The Log lists everything recorded and lets you delete
a wrong entry. It has two views, chosen at the foot: **My books**, and **My orders**, the log
everyone has of their own orders.

### What is recorded by itself

For anyone with an order you picked up:

- mail collected from them: every stack and any coin;
- mail sent to them, once the server confirms it went;
- trades with them, both sides, when the trade completes.

Left alone: auction house mail, CODs, mail from people with no order, and mail from your own
characters unless one of them has an order with you.

- Your books cover only the items you picked up.
- A raider's mats cover what you picked up first, first. Consumables you send fill it in the same
  order.
- An order is done when every alchemist's part of it has gone.
- Characters are known by first name and surname together, so two who share a first name are two
  people.
- If a raider mails from an alt: `/alem alias <alt> = <main>`.
- Hand-overs the addon can't see are typed in the box on Accounts or Log: `in <name> <n> <item>`,
  `out <name> <n> <item>`, `gold <name> <amount>`.
- Mail whose sender the game shows as Unknown is recorded as the one raider short of what's in it
  (marked `mail?` in the Log), or the addon says it couldn't tell whose it was.

## For officers

A guild can keep the menu and the board to its designated crafters: write `alchemist` anywhere in
each one's guild note (the public note, not the officer note). Capitals don't matter.

Only the alchemists so marked are then on the menu and can pick orders up. With nobody marked,
every alchemist with the addon counts. `/alem crafters` shows who is named.

Whoever can edit a member's public note can add or remove the mark, so set the guild's rank
permissions accordingly.

## Slash commands

Everything here is also in the window, most of it on the Settings tab. `/alem help` lists them in
game.

| Command | What it does |
| --- | --- |
| `/alem` | Open the window. |
| `/alem settings` | Open the Settings tab. |
| `/alem sync` | Ask the guild for anything your board is missing. |
| `/alem announce on` or `off` | Chat lines. |
| `/alem minimap` | Show or hide the minimap button. |
| `/alem crafters` | Who the guild names as its crafters. |
| `/alem in <name> <n> <item>` | Mats handed to you some other way. `out` for consumables you handed over. |
| `/alem gold <name> <amount>` | Coin they paid you (negative: you paid them). |
| `/alem status <name>` | Their account. `/alem forget <name>` wipes it. |
| `/alem alias <alt> = <main>` | Count an alt's mail as its main's. |
| `/alem track <name>` | Record mail and trades with someone who has no order. |
| `/alem kit <n> <item>` | What you use a raid (0 removes). `/alem raids <n>` sets the raids covered. |
| `/alem bank <name>` | Count a character of yours as your stock. `/alem bank` lists them. |
| `/alem craft` | Make the next consumable you have the mats for. |
| `/alem shop` | Auctionator shopping list for everything the plan is missing. |

## How it works

Orders and menus travel on the guild's addon channel. Every change is sent as it happens. On
logging in, each member says what they hold and the others fill in what's missing, in both
directions.

The newest revision of an order wins. When two alchemists pick up the same item in the same moment,
one gets it and both see who. When they pick up different items of one order, both keep theirs.

Copies of different versions may not read each other's orders. Each copy says its version when you
log in, and whoever is behind is told once in chat to update.

## Limits

- Only members who are online hear a change as it happens. The rest catch up when they log in, as
  long as someone who has it is online then.
- An order lives 30 days from when it was placed, whatever its state, then drops off every board.
- An item of an order goes to one alchemist whole: ten flasks can't be split five and five.
- Only Alchemy recipes are known. A kit can hold any item, by link or id, but it's bought, not made.
- Collecting a mail with full bags records all of it, though some stays in the mailbox. Delete the
  extra on the Log tab.
- The board trusts the guild: nothing stops a member's addon claiming to be someone else.

## Working on it

    uv run --with lupa python tests/run.py            # the tests, on Lua 5.1 as the game runs
    uv run --with lupa python tests/run.py orders     # those whose file name contains "orders"
    python tools/deploy.py                            # copy this checkout into the game on this computer

The tests run the addon against `tests/wow.lua`, a stand-in for the game client that can run
several clients at once and carry what they say to each other. Nothing in them is the real game:
mail, trades, crafting and the guild channel are only proved by playing.

`Data/Recipes.lua` is generated from game data and isn't edited by hand. When Blizzard changes a
recipe, the recipe as it was goes in `Data/History.lua`, by hand, with the time the change went
live: the books cost a delivery by the recipe in force when it was made.

### Releasing

Push a tag like `v0.2.0`. The release workflow runs the tests, builds the zip with the
[BigWigs packager](https://github.com/BigWigsMods/packager), attaches it to a GitHub release, and
uploads it to CurseForge when the repository has a `CF_API_KEY` secret and `Alembic.toc` has the
project's id in `## X-Curse-Project-ID`. `CHANGELOG.md` is what the release says changed.
