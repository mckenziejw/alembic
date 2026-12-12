# Alembic

## v0.2.6

- Everyone has a **Log** tab: what you sent the alchemists making your orders, by mail or trade,
  and what you collected from them. It's yours alone, and it's there to look back on when an order
  and its alchemist's books disagree. An alchemist's Log shows it beside their books, as
  **My orders**.
- Fixed: after v0.2.5, an alchemist's books costed consumables delivered before Blizzard's hotfix
  by the new, cheaper recipes, so a raider looked to have mats left over and a new order could
  show its mats as in when they weren't. A delivery is now costed by the recipe in force when it
  was made. Alchemists should update; what their orders are short of corrects itself.

## v0.2.5

- Recipes follow Blizzard's hotfix of 11 December 2026, which cut what 26 Alchemy recipes take.
  A flask is 20 of its main herb and 6 of its second, not 30 and 10: Flask of the Titans is 20
  Gromsblood and 6 Stonescale Oil. Greater Mageblood Elixir, Major and Superior Mana Potion,
  Mighty Rage Potion, Elixir of the Phalanx and others take an herb or two less.
- Everyone should update, alchemists first: what an order is short of comes from its alchemist's
  copy, and one on the old version still asks for the old amounts.

## v0.2.4

- A guild names its crafters by writing `alchemist` in their guild note, the public one every
  member can read, not the officer note.

## v0.2.3

- The optional repeat reminder of mats owed comes every four hours, not every half hour. No
  reminder, at login or after, while you're in a raid group.
- Mats a raider sent that you haven't taken out of your mailbox yet are shown as in your mailbox,
  not as missing: on To do, the Board, the opened order and Accounts. They still go in your
  books only when you take them.
- The Craft tab has two views, **Orders** and **For myself**, chosen at the foot. Stock and mats
  count towards orders first.
- Clicking a to-do scrolls the Board to its order.
- A raider's copy is told when their mats are in the alchemist's mailbox, and counts them as in the
  mail: no more reminders for mats already sent, however they were posted. Both need this version.
- A guild now names its crafters by writing `alchemist` in their officer notes, not by a line in
  the guild information. Members who can't read officer notes hear the list from a guildmate who can.

## v0.2.2

- Notices on screen: news of an order (picked up, mats all in, sent) slides in near the top of the
  screen as well as in chat. Click one to clear it.
- A reminder on screen of who you owe mats, at login. Optionally every half hour too (off by default; turn it on in Settings), though not in combat or in a raid or dungeon.
- A **To do** tab listing what's waiting on you: mats to mail, an order to collect, and for
  alchemists orders to pick up, craft and send. The tab and the minimap button count them.
- A walkthrough of ordering the first time the window opens, and a line under the tabs saying
  what each tab is for. Settings can start the walkthrough again.
- **Cancel** is on each order's own line on My orders (two presses), as well as at the foot.
- Larger text, item icons in the lists, and a window size setting.
- Settings: each line has its own button; new switches for notices and reminders.
- The Menu can narrow to the consumables listed for your class, once a list is added.
- Mats you post to your alchemist show as in the mail on My orders, apart from what's still to
  send, until the alchemist collects them.
- Consumables you collect from your alchemist are marked received on My orders straight away,
  without waiting for the alchemist's copy to say they were sent.
- Mail whose sender the game shows as Unknown: an alchemist's copy records it as the one raider
  short of what's in it (marked `mail?` in the Log), or says it couldn't tell whose it was.

## v0.2.1

- A minimap button: click to open, right-click for settings, drag to move.
- A Settings tab with what the slash commands set: chat lines, the minimap button, sync, banks,
  alts and people tracked. Accounts has a **Forget** button.
- A guild can name its crafters: a line `Alchemists: Firstname Lastname, Firstname Lastname` in the guild information keeps the
  menu and the board to them. With no such line every alchemist counts, as before. `/alem crafters`
  shows who is named.
- Vials are now among the mats whoever orders supplies, like every other reagent.
- My kit: the "Raids to cover" buttons no longer sit on top of the tabs.

## v0.2.0

First public version.

- Order consumables from a menu of what your guild's alchemists can make; the basket shows the
  mats you'll mail.
- A board shared with the guild. Alchemists pick up whole orders or single items, so one order
  can be shared between them.
- Mail and trades with whoever ordered are recorded: mats arriving and consumables going out
  update the order, and it closes when everything has been handed over.
- For alchemists: what to craft, with a Craft next button; mats needed; their own kit; stock
  across bags, bank, mailbox and bank alts; and a Send tab on a bank alt for what to post.
- Anyone on an older version is told when a newer one is out.
