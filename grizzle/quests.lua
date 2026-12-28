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

-- Quests that turned gray: a prompt suggests abandoning them, once (doc/grizzle/gray-quests.md). The server sends one
-- "GRZ_GRAYQ" "quest\t<id>\t<title>" for each, then "ask". Keeping them needs no answer: it doesn't ask about them again.

local GRAY = "GRZ_GRAYQ";
local GREEN = "Interface\\AddOns\\grizzle\\textures\\button_green_";
local RED = "Interface\\Buttons\\UI-DialogBox-Button-";
local incoming, asked = {}, {};     -- { id, title } of each quest: still arriving; in the open prompt

local function ColorButton(button, art)
    button:GetNormalTexture():SetTexture(art .. "Up");
    button:GetPushedTexture():SetTexture(art .. "Down");
    button:GetHighlightTexture():SetTexture(art .. "Highlight");
end

-- the client's popup frames are shared, so the gold frame and the green button go again when it hides
StaticPopupDialogs["GRIZZLE_GRAY_QUESTS"] = {
    text = "%s",
    button1 = "Let It Go",
    button2 = "Keep It",
    timeout = 0,
    whileDead = 1,
    hideOnEscape = 1,
    OnShow = function(self)
        self.grizzleBackdrop = self:GetBackdrop();
        self:SetBackdrop({
            bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
            edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Gold-Border",
            tile = true, tileSize = 32, edgeSize = 32,
            insets = { left = 11, right = 12, top = 12, bottom = 11 },
        });
        ColorButton(self.button1, GREEN);
    end,
    OnAccept = function()
        local message = "abandon";
        for _, quest in ipairs(asked) do
            message = message .. "\t" .. quest.id;
        end
        SendAddonMessage(GRAY, message, "WHISPER", UnitName("player"));
        PlaySound("igQuestLogAbandonQuest");
    end,
    OnHide = function(self)
        asked = {};
        if self.grizzleBackdrop then
            self:SetBackdrop(self.grizzleBackdrop);
            self.grizzleBackdrop = nil;
        end
        ColorButton(self.button1, RED);
    end,
};

local function Ask()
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
    local text = "|TInterface\\QuestFrame\\UI-QuestLog-BookIcon:40|t|n|cffffd200You have outgrown "
        .. (many and "these quests" or "this quest") .. "|r|n";
    for _, quest in ipairs(quests) do
        text = text .. "|n|cffa0a0a0" .. quest.title .. "|r";
    end
    text = text .. "|n|n" .. (many and "Their challenge is" or "Its challenge is") .. " behind you. Let "
        .. (many and "them" or "it") .. " go, and make room for new adventures.";
    StaticPopup_Hide("GRIZZLE_GRAY_QUESTS");
    StaticPopupDialogs["GRIZZLE_GRAY_QUESTS"].button1 = many and "Let Them Go" or "Let It Go";
    StaticPopupDialogs["GRIZZLE_GRAY_QUESTS"].button2 = many and "Keep Them" or "Keep It";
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
    local kind, id, title = strsplit("\t", message);
    if kind == "quest" then
        table.insert(incoming, { id = id, title = title });
    elseif kind == "ask" then
        Ask();
    end
end);
