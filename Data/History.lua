-- Recipes as they were before Blizzard changed them. Kept by hand: Data/Recipes.lua holds only
-- today's. A consumable handed over used up the mats its recipe took then, not what it takes now,
-- so the books cost a delivery by the recipe in force when it was made (Catalog.Reagents).
local _, ns = ...
-- Oldest first. before: when the change went live, in seconds since 1970 (UTC). rows: each recipe
-- the change touched, as it was until then, in the form of ns.RecipeRows.
ns.RecipeHistory = {
  { -- The hotfix of 11 December 2026: 26 recipes take fewer herbs. Taken as live from 18:00 UTC.
    before = 1797012000,
    rows = {
    [11476]={"Elixir of Shadow Power",9264,1,8845,3,8925,1},
    [17552]={"Mighty Rage Potion",13442,1,8846,3,8925,1},
    [17553]={"Superior Mana Potion",13443,1,8838,2,8839,2,8925,1},
    [17573]={"Greater Arcane Elixir",13454,1,13463,3,13465,1,8925,1},
    [17580]={"Major Mana Potion",13444,1,13463,3,13467,2,8925,1},
    [17635]={"Flask of the Titans",13510,1,8846,30,13423,10,13468,1,8925,1},
    [17636]={"Flask of Distilled Wisdom",13511,1,13463,30,13467,10,13468,1,8925,1},
    [17637]={"Flask of Supreme Power",13512,1,13463,30,13465,10,13468,1,8925,1},
    [17638]={"Flask of Chromatic Resistance",13513,1,13467,30,13465,10,13468,1,8925,1},
    [1244421]={"Distilled Firewater",246948,1,3819,4,8846,2,3372,1},
    [1250777]={"Elixir of Cunning",250328,1,13463,3,8846,2,8925,1},
    [1250778]={"Elixir of the Phalanx",250329,1,13464,2,8838,4,8925,1},
    [1250782]={"Greater Cleric's Elixir",250333,1,8836,3,8831,1,8925,1},
    [1250784]={"Elixir of Greater Fortitude",250335,1,8838,4,8925,1},
    [1250785]={"Elixir of Wicked Regeneration",250336,1,13464,3,13463,2,8925,1},
    [1250786]={"Elixir of the Owl",250337,1,13463,4,13465,2,18256,1},
    [1250787]={"Elixir of Sages",250338,1,13463,4,13464,2,18256,1},
    [1250790]={"Greater Mageblood Elixir",250341,1,8839,3,8836,2,8925,1},
    [1250792]={"Elixir of Nature Power",250343,1,13464,4,8838,2,8925,1},
    [1250796]={"Elixir of Greater Spirit",250347,1,8836,3,8831,2,8925,1},
    [1250797]={"Elixir of the Whale",250348,1,13463,3,8846,1,8925,1},
    [1250799]={"Elixir of Ferocity",250350,1,8846,3,8845,1,8925,1},
    [1250800]={"Elixir of the Grizzly",250351,1,8846,3,8839,1,8925,1},
    [1251734]={"Major Spellblasting Potion",250937,1,13463,2,13465,1,18256,1},
    [1251740]={"Major Frenzy Potion",250943,1,13466,3,8839,2,18256,1},
    [1251747]={"Major Mender's Potion",250949,1,13463,3,8838,1,18256,1},
    },
  },
}
