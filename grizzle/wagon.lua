-- The wagon driver's map (doc/grizzle/wagon.md): takes the place of his gossip window. Point at a town to see the way,
-- click it to choose it (again to take that back), and hire the wagon with the button. The towns and prices are his gossip options, "Lakeshire (1 silver)",
-- so without this file the same choice is a plain list. The map is from gen_wagon_map.py (wagon_map.lua).

local MAP = GrizzleWagonMap;
local WIDTH = 820;
local SCALE = WIDTH / MAP.width;
local HEIGHT = MAP.height * SCALE;
local TEXTURES = "Interface\\AddOns\\grizzle\\textures\\wagon_";
local PEN = TEXTURES .. "ink";                  -- a soft round spot: a row of them is a smooth line
local GLOW = { 1, 0.94, 0.75, 0.09 };           -- under a way; spots overlap, which adds up
local CHOSEN_INK, HOVER_INK = { 0.6, 0.07, 0.03 }, { 0.35, 0.16, 0.04 };
local SPACING = 1.5;                            -- between spots
local RING = 60 * SCALE;                        -- size of a town's mark with its glow (gen_wagon_map.py: RING_SIZE)
local DRAW_TIME = 0.35;                         -- seconds in which the way to the chosen town is drawn

local frame = CreateFrame("Frame", "GrizzleWagonMapFrame", UIParent);
frame:SetSize(WIDTH + 28, HEIGHT + 86);
frame:SetPoint("CENTER", 0, 30);
frame:SetFrameStrata("DIALOG");
frame:SetBackdrop({
    bgFile = "Interface\\Buttons\\WHITE8X8",         -- solid: the usual dialog background lets the chat show through
    edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
    tile = true, tileSize = 32, edgeSize = 32,
    insets = { left = 11, right = 12, top = 12, bottom = 11 },
});
frame:SetBackdropColor(0.05, 0.04, 0.03, 1);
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
for half = 1, 2 do
    local picture = page:CreateTexture(nil, "BACKGROUND");
    picture:SetPoint(half == 1 and "TOPLEFT" or "TOPRIGHT");
    picture:SetPoint(half == 1 and "BOTTOMRIGHT" or "BOTTOMLEFT", page, "BOTTOM");
    picture:SetTexture(TEXTURES .. "map_" .. half);
    picture:SetTexCoord(MAP.margin, 1 - MAP.margin, MAP.margin, 1 - MAP.margin);
end

local info = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlightLarge");
info:SetPoint("TOP", page, "BOTTOM", 0, -10);

local here;             -- the town he stands in
local chosen, hovered;  -- towns
local options = {};     -- by town: the gossip option's number and its price
local marks = {};

local function Color(texture, color)
    texture:SetVertexColor(color[1], color[2], color[3], color[4] or 1);
end

local function Spot(layer, size, color)
    local spot = page:CreateTexture(nil, layer);
    spot:SetTexture(PEN);
    spot:SetSize(size, size);
    Color(spot, color);
    return spot;
end

-- Calls place(x, y) for spots about SPACING apart from one point on the map to another, without the last
local function Along(x0, y0, x1, y1, place)
    local steps = math.max(1, math.ceil(math.sqrt((x1 - x0) ^ 2 + (y1 - y0) ^ 2) * SCALE / SPACING));
    for i = 0, steps - 1 do
        place((x0 + (x1 - x0) * i / steps) * SCALE, -(y0 + (y1 - y0) * i / steps) * SCALE);
    end
end

-- A line of ink from here to a town: Set(town, time) draws it within that time, Set(nil) wipes it off
local function NewWay(ink, size, glowSize)
    local way = CreateFrame("Frame", nil, page);
    local spots, drawn, count, elapsed, time = {}, 0, 0, 0, 0;

    local function Draw(_, passed)
        elapsed = elapsed + passed;
        local upto = elapsed >= time and count or math.floor(count * elapsed / time);
        for i = drawn + 1, upto do
            for _, texture in ipairs(spots[i]) do
                texture:Show();
            end
        end
        drawn = upto;
        if drawn == count then
            way:SetScript("OnUpdate", nil);
        end
    end

    local function Place(x, y)
        count = count + 1;
        local spot = spots[count];
        if not spot then
            -- a quill's line, of uneven width
            local at = count * SPACING / SCALE;
            local width = 1 + 0.22 * math.sin(at * 0.11 + 1) * math.sin(at * 0.043) + 0.12 * math.sin(at * 0.31);
            spot = { Spot("BORDER", glowSize, GLOW), Spot("ARTWORK", size * width, ink) };
            spots[count] = spot;
        end
        for _, texture in ipairs(spot) do
            texture:SetPoint("CENTER", page, "TOPLEFT", x, y);
            texture:Hide();
        end
    end

    function way:Set(town, drawTime)
        if town == self.town then
            return;
        end
        self.town = town;
        for i = 1, drawn do
            for _, texture in ipairs(spots[i]) do
                texture:Hide();
            end
        end
        drawn, count, elapsed, time = 0, 0, 0, drawTime or 0;
        local there = town and MAP.ways[here .. "/" .. town];
        local back = town and not there and MAP.ways[town .. "/" .. here];
        if there then
            for i = 1, #there - 3, 2 do
                Along(there[i], there[i + 1], there[i + 2], there[i + 3], Place);
            end
        elseif back then
            for i = #back - 1, 3, -2 do
                Along(back[i], back[i + 1], back[i - 2], back[i - 1], Place);
            end
        end
        self:SetScript("OnUpdate", Draw);
        Draw(self, 0);
    end
    return way;
end

local hoverWay = NewWay(HOVER_INK, 3.6, 10);
local chosenWay = NewWay(CHOSEN_INK, 4.5, 12);

local ride = CreateFrame("Button", "GrizzleWagonMapRide", frame, "UIPanelButtonTemplate");
ride:SetSize(180, 24);
ride:SetPoint("TOPRIGHT", page, "BOTTOMRIGHT", 0, -8);

local function Refresh()
    hoverWay:Set(hovered ~= chosen and hovered or nil, 0);
    chosenWay:Set(chosen, DRAW_TIME);
    for name, mark in pairs(marks) do
        mark.ring:SetTexture(TEXTURES .. "ring_"
            .. (name == here and "here" or name == chosen and "chosen" or name == hovered and "hover" or "town"));
    end
    local town = hovered or chosen;
    if town then
        info:SetText("|cffffd100" .. town .. "|r   " .. options[town].text);
    else
        info:SetText(GetGossipText());
    end
    if chosen then
        ride:SetText("Ride to " .. chosen);
        ride:Show();
    else
        ride:Hide();
    end
end

ride:SetScript("OnClick", function()
    PlaySound("igMainMenuOptionCheckBoxOn");
    SelectGossipOption(options[chosen].index, "", true);        -- true: no question about the price, the map has shown it
end);

for name, spot in pairs(MAP.towns) do
    local town = name;
    local mark = CreateFrame("Button", nil, page);
    mark:SetPoint("TOPLEFT", page, "TOPLEFT", spot[3] * SCALE, -spot[4] * SCALE);
    mark:SetPoint("BOTTOMRIGHT", page, "TOPLEFT", spot[5] * SCALE, -spot[6] * SCALE);
    mark:SetFrameLevel(page:GetFrameLevel() + 2);
    mark.ring = mark:CreateTexture(nil, "ARTWORK");
    mark.ring:SetSize(RING, RING);
    mark.ring:SetPoint("CENTER", page, "TOPLEFT", spot[1] * SCALE, -spot[2] * SCALE);
    mark:SetScript("OnEnter", function()
        if options[town] then
            hovered = town;
            Refresh();
        end
    end);
    mark:SetScript("OnLeave", function()
        if hovered == town then
            hovered = nil;
            Refresh();
        end
    end);
    mark:SetScript("OnClick", function()
        if options[town] then
            PlaySound("igMainMenuOptionCheckBoxOn");
            chosen = town ~= chosen and town or nil;
            Refresh();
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
        chosen, hovered = nil, nil;
        hoverWay:Set(nil);          -- the ways start in another town now
        chosenWay:Set(nil);
        Refresh();
        frame:Show();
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

-- The client keeps one camera distance for vehicles, and opens the first ride at its farthest, 50 yards, while it has none.
-- Each ride starts at this distance, not zoomed in as the last one ended
local START_DISTANCE = 12;
local function ResetDistance()
    SetCVar("cameraSavedVehicleDistance", START_DISTANCE);
end
local camera = CreateFrame("Frame");
camera:RegisterEvent("PLAYER_LOGIN");
camera:SetScript("OnEvent", ResetDistance);

-- Turns the camera with the wagon. The server gives riders a viewpoint that keeps the wagon in sight when they zoom in, but
-- with it the client leaves the camera at one compass direction. An addon can't read or set the camera's direction, only
-- turn it at some speed, so it keeps count of how far the rider was turned and the camera wasn't yet
GrizzleWagonTurn = 1;           -- -1 turns it the other way
local CATCH_UP = 0.05;          -- s in which the camera makes up for a turn: shorter jitters, longer lags
local STILL = 0.0005;           -- radians not worth turning for
local RESET_DELAY = 1;          -- s after a ride, when the client has saved its own distance
local turner = CreateFrame("Frame");
turner:Hide();
local facing, behind, speed = nil, 0, 0;    -- radians, radians, radians per second; counter-clockwise is positive

local function Turn(newSpeed)
    if newSpeed == speed then
        return;
    end
    MoveViewLeftStop();
    MoveViewRightStop();
    speed = newSpeed;
    if speed ~= 0 then
        local share = math.deg(math.abs(speed)) / (tonumber(GetCVar("cameraYawMoveSpeed")) or 180);
        if speed * GrizzleWagonTurn > 0 then
            MoveViewLeftStart(share);
        else
            MoveViewRightStart(share);
        end
    end
end

turner:RegisterEvent("CHAT_MSG_ADDON");
turner:RegisterEvent("PLAYER_LEAVING_WORLD");
turner:SetScript("OnEvent", function(self, event, prefix, message, channel)
    if event == "CHAT_MSG_ADDON" and (prefix ~= "GRZ_WAGONVIEW" or channel ~= "WHISPER") then
        return;
    end
    Turn(0);
    facing, behind = nil, 0;
    if event == "CHAT_MSG_ADDON" and message == "1" then
        self.resetIn = nil;
        self:Show();
    elseif self:IsShown() then
        self.resetIn = RESET_DELAY;
    end
end);
turner:SetScript("OnUpdate", function(self, elapsed)
    if self.resetIn then
        self.resetIn = self.resetIn - elapsed;
        if self.resetIn <= 0 then
            self.resetIn = nil;
            self:Hide();
            ResetDistance();
        end
        return;
    end
    local now = GetPlayerFacing();
    if not now then
        return;
    end
    local turned = (now - (facing or now) + math.pi) % (2 * math.pi) - math.pi;
    facing = now;
    behind = behind + turned - speed * elapsed;
    Turn(math.abs(behind) > STILL and behind / math.max(CATCH_UP, elapsed) or 0);
end);
