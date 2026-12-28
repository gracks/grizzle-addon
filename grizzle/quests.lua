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

-- Show Map in the quest log opens the world map in the log's place. Two additions (doc/grizzle/small-features.md):
-- * The client learns a quest's zone from its quest markers, which Grizzle turns off, so the map stayed on your own zone.
--   It now opens on the zone the quest is listed under in the log. For a class, profession or event
--   quest the server says where it is handed in (grizzle_quest_zones.cpp).
-- * A button on the map goes back to the log.

GrizzleQuestZones = GrizzleQuestZones or {};    -- quest ID -> zone (SavedVariablesPerCharacter, for a /reload)

local zones = CreateFrame("Frame");
zones:RegisterEvent("CHAT_MSG_ADDON");
zones:SetScript("OnEvent", function(_, _, prefix, message, channel)
    if prefix == "GRZ_QZONE" and channel == "WHISPER" then
        local quest, zone = strsplit("\t", message);
        GrizzleQuestZones[tonumber(quest) or 0] = zone;
    end
end);

local function ListedUnder(questID)
    local header;
    for i = 1, GetNumQuestLogEntries() do
        local title, _, _, _, isHeader, _, _, _, id = GetQuestLogTitle(i);
        if isHeader then
            header = title;
        elseif id == questID then
            return header;
        end
    end
end

local function ShowZone(name)
    for continent = 1, select("#", GetMapContinents()) do
        for zone, zoneName in ipairs({ GetMapZones(continent) }) do
            if zoneName == name then
                SetMapZoom(continent, zone);
                return;
            end
        end
    end
end

local back = CreateFrame("Button", "GrizzleQuestLogButton", WorldMapFrame, "UIPanelButtonTemplate");
back:SetSize(100, 22);
back:SetText(QUEST_LOG);
back:Hide();
back:SetScript("OnClick", function(self)
    local log = self.log;       -- hiding the map clears it
    HideUIPanel(WorldMapFrame);
    ShowUIPanel(log);
end);
WorldMapFrame:HookScript("OnHide", function() back:Hide(); end);

-- the bottom left corner, where the client's Track Quest box would be with quest markers on
local function PlaceBack()
    back:ClearAllPoints();
    if WORLDMAP_SETTINGS.size == WORLDMAP_WINDOWED_SIZE then
        back:SetPoint("BOTTOMLEFT", WorldMapDetailFrame, "BOTTOMLEFT", 2, -25);
    else
        back:SetPoint("BOTTOMLEFT", WorldMapPositioningGuide, "BOTTOMLEFT", 16, 5);
    end
end
hooksecurefunc("WorldMap_ToggleSizeDown", PlaceBack);
hooksecurefunc("WorldMap_ToggleSizeUp", PlaceBack);

hooksecurefunc("WorldMap_OpenToQuest", function(questID, log)
    if GetQuestWorldMapAreaID(questID) == 0 then
        ShowZone(GrizzleQuestZones[questID] or ListedUnder(questID));
    end
    if log then                 -- not from the quest tracker
        back.log = log;
        PlaceBack();
        back:Show();
    end
end);
