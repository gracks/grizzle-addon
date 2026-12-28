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
--   The server says which zone to open instead (grizzle_quest_zones.cpp).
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
    if GrizzleQuestZones[questID] then
        ShowZone(GrizzleQuestZones[questID]);
    end
    if log then                 -- not from the quest tracker
        back.log = log;
        PlaceBack();
        back:Show();
    end
end);

-- Gray quests leave the log after some hours of play (doc/grizzle/gray-quests.md). When quests turn gray the server sends one
-- "GRZ_GRAYQ" "quest\t<id>\t<title>" for each, then "ask\t<hours>". Not Yet needs no answer: the hours already run.

local GRAY = "GRZ_GRAYQ";
local incoming, asked = {}, {};     -- { id, title } of each quest: still arriving; in the open prompt

StaticPopupDialogs["GRIZZLE_GRAY_QUESTS"] = {
    text = "%s",
    button1 = "Abandon",
    button2 = "Not Yet",
    timeout = 0,
    whileDead = 1,
    hideOnEscape = 1,
    OnAccept = function()
        local message = "abandon";
        for _, quest in ipairs(asked) do
            message = message .. "\t" .. quest.id;
        end
        SendAddonMessage(GRAY, message, "WHISPER", UnitName("player"));
    end,
    OnHide = function()
        asked = {};
    end,
};

local function Ask(hours)
    -- quests of a prompt that is still open join the new one
    local quests = {};
    for _, quest in ipairs(asked) do
        table.insert(quests, quest);
    end
    for _, quest in ipairs(incoming) do
        table.insert(quests, quest);
    end
    incoming = {};
    if #quests == 0 then
        return;
    end

    local many = #quests > 1;
    local text = (many and "These quests are" or "This quest is") .. " far below you now, and will leave your quest log after "
        .. (hours == 1 and "1 more hour" or hours .. " more hours") .. " of play.|n";
    for _, quest in ipairs(quests) do
        text = text .. "|n|cffffd200" .. quest.title .. "|r";
    end
    StaticPopup_Hide("GRIZZLE_GRAY_QUESTS");
    StaticPopupDialogs["GRIZZLE_GRAY_QUESTS"].button1 = many and "Abandon All" or "Abandon";
    if StaticPopup_Show("GRIZZLE_GRAY_QUESTS", text) then
        asked = quests;
    end
end

local gray = CreateFrame("Frame");
gray:RegisterEvent("CHAT_MSG_ADDON");
gray:SetScript("OnEvent", function(_, _, prefix, message, channel)
    if prefix ~= GRAY or channel ~= "WHISPER" then
        return;
    end
    local kind, first, title = strsplit("\t", message);
    if kind == "quest" then
        table.insert(incoming, { id = first, title = title });
    elseif kind == "ask" then
        Ask(tonumber(first) or 3);
    end
end);
