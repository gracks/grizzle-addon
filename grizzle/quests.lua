-- Automatic Quest Tracking starts off (doc/grizzle/small-features.md): new quests stay off the tracker until you
-- shift-click them or make progress (that's the separate Automatic Quest Progress Updates, left on). Set once per
-- character, so turning it back on in Interface > Objectives sticks.

GrizzleQuestTrackingSet = GrizzleQuestTrackingSet or nil;   -- (SavedVariablesPerCharacter)

local events = CreateFrame("Frame");
events:RegisterEvent("VARIABLES_LOADED");   -- by now the character's saved settings are in, so they can't undo this
events:SetScript("OnEvent", function()
    if GrizzleQuestTrackingSet then
        return;
    end
    GrizzleQuestTrackingSet = true;
    SetCVar("autoQuestWatch", "0");
    AUTO_QUEST_WATCH = "0";   -- the quest log reads this copy, which the options panel takes from the setting at login
end);
