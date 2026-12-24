-- The wagon driver's map (doc/grizzle/wagon.md): takes the place of his gossip window. Point at a town to see the way,
-- click it to hire the wagon. The towns, prices and times are his gossip options, "Lakeshire (1 silver, about 40 minutes)",
-- so without this file the same choice is a plain list. The map is from gen_wagon_map.py (wagon_map.lua).

local MAP = GrizzleWagonMap;
local WIDTH = 820;
local SCALE = WIDTH / MAP.width;
local HEIGHT = MAP.height * SCALE;
local DOT = "Interface\\AddOns\\grizzle\\textures\\level_dot";
local PEN = "Interface\\AddOns\\grizzle\\textures\\wagon_ink";      -- a soft round spot: a row of them is a smooth line
local INK = { 0.16, 0.07, 0.02 };
local HERE, TOWN, CHOSEN = { 0.15, 0.4, 0.12 }, { 0.62, 0.36, 0.05 }, { 0.75, 0.08, 0.04 };

local frame = CreateFrame("Frame", "GrizzleWagonMapFrame", UIParent);
frame:SetSize(WIDTH + 28, HEIGHT + 86);
frame:SetPoint("CENTER", 0, 30);
frame:SetFrameStrata("DIALOG");
frame:SetBackdrop({
    bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
    edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
    tile = true, tileSize = 32, edgeSize = 32,
    insets = { left = 11, right = 12, top = 12, bottom = 11 },
});
frame:EnableMouse(true);
frame:Hide();
tinsert(UISpecialFrames, "GrizzleWagonMapFrame");   -- Escape closes it

local title = frame:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge");
title:SetPoint("TOP", 0, -16);

local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton");
close:SetPoint("TOPRIGHT", -5, -5);

local page = CreateFrame("Frame", nil, frame);
page:SetSize(WIDTH, HEIGHT);
page:SetPoint("TOP", 0, -38);
local picture = page:CreateTexture(nil, "BACKGROUND");
picture:SetAllPoints();
picture:SetTexture("Interface\\AddOns\\grizzle\\textures\\wagon_map");
picture:SetTexCoord(0, MAP.width / MAP.texture, 0, MAP.height / MAP.texture);

local info = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlightLarge");
info:SetPoint("TOP", page, "BOTTOM", 0, -10);

local here;             -- the town he stands in
local options = {};     -- by town: the gossip option's number and its price and time
local marks = {};
local spots = {};       -- of the chosen way

local function Color(texture, color)
    texture:SetVertexColor(color[1], color[2], color[3]);
end

local function Spot(layer, size, color)
    local spot = page:CreateTexture(nil, layer);
    spot:SetTexture(PEN);
    spot:SetSize(size, size);
    Color(spot, color);
    return spot;
end

-- Calls place(x, y) for spots about 2 apart from one point on the map to another, without the last
local function Along(x0, y0, x1, y1, place)
    local steps = math.max(1, math.ceil(math.sqrt((x1 - x0) ^ 2 + (y1 - y0) ^ 2) * SCALE / 2));
    for i = 0, steps - 1 do
        place((x0 + (x1 - x0) * i / steps) * SCALE, -(y0 + (y1 - y0) * i / steps) * SCALE);
    end
end

for i = 1, #MAP.dashes, 4 do
    Along(MAP.dashes[i], MAP.dashes[i + 1], MAP.dashes[i + 2], MAP.dashes[i + 3], function(x, y)
        Spot("BORDER", 4, INK):SetPoint("CENTER", page, "TOPLEFT", x, y);
    end);
end

local function ShowWay(town)
    local way = town and here and (MAP.ways[here .. "/" .. town] or MAP.ways[town .. "/" .. here]);
    local count = 0;
    for i = 1, way and #way - 3 or 0, 2 do
        Along(way[i], way[i + 1], way[i + 2], way[i + 3], function(x, y)
            count = count + 1;
            spots[count] = spots[count] or Spot("ARTWORK", 7, CHOSEN);
            spots[count]:SetPoint("CENTER", page, "TOPLEFT", x, y);
            spots[count]:Show();
        end);
    end
    for i = count + 1, #spots do
        spots[i]:Hide();
    end
    for name, mark in pairs(marks) do
        Color(mark.dot, name == here and HERE or name == town and CHOSEN or TOWN);
    end
    if town then
        info:SetText("|cffffd100" .. town .. "|r   " .. options[town].text);
    else
        info:SetText(GetGossipText());
    end
end

for name, spot in pairs(MAP.towns) do
    local town = name;
    local mark = CreateFrame("Button", nil, page);
    mark:SetSize(44, 44);
    mark:SetPoint("CENTER", page, "TOPLEFT", spot[1] * SCALE, -spot[2] * SCALE);
    mark:SetFrameLevel(page:GetFrameLevel() + 2);
    local rim = mark:CreateTexture(nil, "ARTWORK");
    rim:SetTexture(DOT);
    rim:SetSize(26, 26);
    rim:SetPoint("CENTER");
    Color(rim, INK);
    mark.dot = mark:CreateTexture(nil, "OVERLAY");
    mark.dot:SetTexture(DOT);
    mark.dot:SetSize(19, 19);
    mark.dot:SetPoint("CENTER");
    local label = mark:CreateFontString(nil, "OVERLAY");
    label:SetFont("Fonts\\MORPHEUS.TTF", 22);
    label:SetTextColor(INK[1], INK[2], INK[3]);
    label:SetShadowColor(0.95, 0.87, 0.7, 0.9);
    label:SetShadowOffset(1, -1);
    label:SetPoint("CENTER", page, "TOPLEFT", spot[3] * SCALE, -spot[4] * SCALE);
    label:SetText(town);
    mark:SetScript("OnEnter", function()
        if options[town] then
            ShowWay(town);
        end
    end);
    mark:SetScript("OnLeave", function() ShowWay(nil); end);
    mark:SetScript("OnClick", function()
        if options[town] then
            PlaySound("igMainMenuOptionCheckBoxOn");
            SelectGossipOption(options[town].index, "", true);      -- true: no question about the price, he has shown it
        end
    end);
    marks[town] = mark;
end

-- Whether the gossip window that opens is a wagon driver's, every option being a town on the map
local function ReadOptions(...)
    wipe(options);
    here = nil;
    local count = select("#", ...) / 2;
    if count == 0 or GetNumGossipAvailableQuests() + GetNumGossipActiveQuests() > 0 then
        return false;
    end
    for i = 1, count do
        local town, text = string.match((select(i * 2 - 1, ...)), "^(.-) %((%d.+)%)$");
        if not town or not MAP.towns[town] then
            return false;
        end
        options[town] = { index = i, text = text };
    end
    for town in pairs(MAP.towns) do
        if not options[town] then
            here = town;
        end
    end
    return true;
end

local stock = GossipFrame:GetScript("OnEvent");
GossipFrame:SetScript("OnEvent", function(self, event, ...)
    if event == "GOSSIP_SHOW" and ReadOptions(GetGossipOptions()) then
        title:SetText(UnitName("npc") or "");
        frame:Show();
        ShowWay(nil);
        return;
    end
    if event == "GOSSIP_CLOSED" or event == "GOSSIP_SHOW" then
        frame.closed = true;    -- the client has closed it, or shows another
        frame:Hide();
        frame.closed = nil;
    end
    return stock(self, event, ...);
end);

frame:SetScript("OnShow", function() PlaySound("igMainMenuOpen"); end);
frame:SetScript("OnHide", function(self)
    PlaySound("igMainMenuClose");
    if not self.closed then
        CloseGossip();
    end
end);

-- The client keeps one camera distance for vehicles, and opens the first ride at its farthest, 50 yards, while it has none
local FIRST_DISTANCE = 12;
local camera = CreateFrame("Frame");
camera:RegisterEvent("PLAYER_LOGIN");
camera:SetScript("OnEvent", function()
    if (tonumber(GetCVar("cameraSavedVehicleDistance")) or 0) < 0 then
        SetCVar("cameraSavedVehicleDistance", FIRST_DISTANCE);
    end
end);
