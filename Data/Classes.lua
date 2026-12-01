-- The consumables each class is expected to bring to a raid. The Menu's "For my class" button
-- narrows the menu to these; while a class has none listed here, that button doesn't show for it.
--   [class, as the game names it in capitals] = { itemID, itemID, ... }
-- e.g.  WARRIOR = { 13510, 13452 },  -- Flask of the Titans, Elixir of the Mongoose
local _, ns = ...
ns.ClassItems = {
  DRUID = {},
  HUNTER = {},
  MAGE = {},
  PALADIN = {},
  PRIEST = {},
  ROGUE = {},
  SHAMAN = {},
  WARLOCK = {},
  WARRIOR = {},
}
