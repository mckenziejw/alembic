# Alembic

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
