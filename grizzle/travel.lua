-- Grizzle travel (doc/grizzle/travel.md): no minimap and no map position. The world is found by
-- looking at it: the minimap is hidden, and the world map shows no arrow for you or your party.
-- What the minimap cluster carried that's still wanted (day/night and calendar, clock, mail,
-- PvP queue) moves to the top right corner, and a small compass sits at the top of the screen.
-- The Dungeon Finder is off on the server, so its button goes too.

-- --- minimap: hide it, keep the useful buttons ------------------------------------------------

local corner = CreateFrame("Frame", "GrizzleCornerFrame", UIParent);
corner:SetSize(120, 40);
corner:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -8, -4);

local function Keep(frame, ...)
    if not frame then
        return;
    end
    frame:SetParent(corner);
    frame:ClearAllPoints();
    frame:SetPoint(...);
end

local function KeepClock()
    if TimeManagerClockButton then
        Keep(TimeManagerClockButton, "TOPRIGHT", GameTimeFrame, "TOPLEFT", 4, -6);
    end
end

local function HideMinimap()
    MinimapCluster:Hide();
    Keep(GameTimeFrame, "TOPRIGHT", corner, "TOPRIGHT", 0, 0);
    KeepClock();
    Keep(MiniMapMailFrame, "TOPRIGHT", GameTimeFrame, "BOTTOMRIGHT", 2, 2);
    Keep(MiniMapBattlefieldFrame, "TOPRIGHT", MiniMapMailFrame, "TOPLEFT", 2, 0);
end

MinimapCluster:HookScript("OnShow", function(self) self:Hide(); end);

-- the clock comes from Blizzard_TimeManager, which can load after us
local minimapFrame = CreateFrame("Frame");
minimapFrame:RegisterEvent("PLAYER_LOGIN");
minimapFrame:RegisterEvent("ADDON_LOADED");
minimapFrame:SetScript("OnEvent", function(self, event, name)
    if event == "PLAYER_LOGIN" then
        HideMinimap();
    elseif name == "Blizzard_TimeManager" then
        KeepClock();
    end
end);

-- the buffs sat left of the minimap; move them right, up to the clock. Blizzard re-places them
-- (UIParent_UpdateTopFramePositions), so this runs after it and remembers where it put each frame.
local BUFF_SHIFT = 70;      -- pixels to the right

local function ShiftBuffs()
    for _, name in ipairs({ "ConsolidatedBuffs", "BuffFrame", "TemporaryEnchantFrame" }) do
        local frame = _G[name];
        local relativeTo = frame and select(2, frame:GetPoint(1));
        -- only frames Blizzard anchors to the screen or the minimap (the rest follow them), and only once per placing
        if relativeTo == UIParent or relativeTo == MinimapCluster then
            local right, top = frame:GetRight(), frame:GetTop();
            if right and top and (not frame.grizzleRight or math.abs(frame.grizzleRight - right) > 0.5) then
                frame:ClearAllPoints();
                frame:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", right - UIParent:GetRight() + BUFF_SHIFT, top - UIParent:GetTop());
                frame.grizzleRight = right + BUFF_SHIFT;
            end
        end
    end
end

if UIParent_UpdateTopFramePositions then
    hooksecurefunc("UIParent_UpdateTopFramePositions", ShiftBuffs);
end
local buffFrame = CreateFrame("Frame");
buffFrame:RegisterEvent("PLAYER_ENTERING_WORLD");
buffFrame:SetScript("OnEvent", ShiftBuffs);

-- the zone map (Shift-M) is a minimap too
ToggleBattlefieldMinimap = function() end;

-- --- world map: no arrow for you or your party --------------------------------------------

local function HideIfShown(frame)
    if frame and frame:IsShown() then
        frame:Hide();
    end
end

-- nor the ping that marks you when the map opens
if WorldMapFrame_PingPlayerPosition then
    WorldMapFrame_PingPlayerPosition = function() end;
end

-- runs after Blizzard's WorldMapButton_OnUpdate has placed them
WorldMapButton:HookScript("OnUpdate", function()
    HideIfShown(WorldMapPlayer);
    HideIfShown(WorldMapPing);
    if ShowWorldMapArrowFrame then
        ShowWorldMapArrowFrame(nil);
    end
    for i = 1, MAX_PARTY_MEMBERS do
        HideIfShown(_G["WorldMapParty" .. i]);
    end
    for i = 1, MAX_RAID_MEMBERS do
        HideIfShown(_G["WorldMapRaid" .. i]);
    end
end);

-- --- Dungeon Finder button ----------------------------------------------------------------

LFDMicroButton:Hide();
LFDMicroButton:HookScript("OnShow", function(self) self:Hide(); end);
MainMenuMicroButton:ClearAllPoints();
MainMenuMicroButton:SetPoint("BOTTOMLEFT", PVPMicroButton, "BOTTOMRIGHT", -3, 0);

-- --- compass ------------------------------------------------------------------------------

local COMPASS_WIDTH = 220;      -- shows 90 degrees either side of where you face
local POINTS = { [0] = "N", [45] = "NE", [90] = "E", [135] = "SE", [180] = "S", [225] = "SW", [270] = "W", [315] = "NW" };

local compass = CreateFrame("Frame", "GrizzleCompass", UIParent);
compass:SetSize(COMPASS_WIDTH, 18);
compass:SetPoint("TOP", UIParent, "TOP", 0, -6);
compass:SetAlpha(0.8);

-- everything that tells direction sits on the dial, which Lost Bearings (below) fades out as one
local dial = CreateFrame("Frame", nil, compass);
dial:SetAllPoints(compass);

local line = compass:CreateTexture(nil, "BACKGROUND");
line:SetTexture(0, 0, 0, 0.35);
line:SetPoint("LEFT");
line:SetPoint("RIGHT");
line:SetHeight(1);

local mark = compass:CreateTexture(nil, "ARTWORK");
mark:SetTexture(1, 0.82, 0, 0.9);
mark:SetSize(1, 6);
mark:SetPoint("BOTTOM", compass, "BOTTOM", 0, 0);

local labels = {};
for bearing, text in pairs(POINTS) do
    -- N/E/S/W yellow at 13, the diagonals white at 9 (the stock font objects are too close in size to tell apart)
    local cardinal = bearing % 90 == 0;
    local label = dial:CreateFontString(nil, "OVERLAY", "GameFontNormal");
    local font, _, flags = label:GetFont();
    label:SetFont(font, cardinal and 13 or 9, flags);
    label:SetText(text);
    if not cardinal then
        label:SetTextColor(1, 1, 1);
    end
    labels[bearing] = label;
end

-- The Twinned Bindstone's marker (doc/grizzle/bindstone.md "On the compass"): toward the other half, brighter the
-- closer it is. A solid cyan arrowhead under the letter row, pointing up at the bearing: drawn additive over the
-- letters it washed out (Greg's playtest, Oct 28 2026). The server whispers GRZ_BIND <angle>\t<step 1-3>\t<ok|trouble|pulled>, or nothing for no marker.
-- The marker glides to each new bearing instead of jumping (Greg's playtest, Nov 4 2026: "very jumpy").
local BIND_PREFIX = "GRZ_BIND";
local BIND_ALPHA = { 0.4, 0.55, 0.75 };        -- by step, far to near
local BIND_SIZE = 9;
local BIND_GLIDE = 0.15;                        -- s, time constant of the glide
local bind;                                     -- { bearing (shown), target, step, state }, or nil
local heading = 0;

local marker = dial:CreateTexture(nil, "ARTWORK");
marker:SetTexture("Interface\\AddOns\\grizzle\\textures\\compass_marker");
marker:SetVertexColor(0.2, 0.85, 1);
marker:SetSize(BIND_SIZE, BIND_SIZE);
marker:Hide();
local markerAlpha = 0;

local function PlaceMarker()
    if not bind then
        marker:Hide();
        return;
    end
    local delta = (bind.bearing - heading + 540) % 360 - 180;
    local alpha = BIND_ALPHA[bind.step] or BIND_ALPHA[1];
    if math.abs(delta) > 90 then
        -- behind you: at the nearer end of the strip, dimmer
        delta = delta > 0 and 90 or -90;
        alpha = alpha * 0.6;
    end
    marker:ClearAllPoints();
    marker:SetPoint("TOP", compass, "BOTTOM", delta * COMPASS_WIDTH / 180, -1);
    markerAlpha = alpha;
    marker:Show();
end

-- trouble (holder dead or fighting): a slow, uneven flicker; pulled (they're coming to you): a pulse
local markerAnim = CreateFrame("Frame");
markerAnim:SetScript("OnUpdate", function(self, elapsed)
    if not bind then
        return;
    end
    local gap = (bind.target - bind.bearing + 540) % 360 - 180;
    if gap ~= 0 then
        bind.bearing = math.abs(gap) < 0.05 and bind.target or (bind.bearing + gap * (1 - math.exp(-elapsed / BIND_GLIDE))) % 360;
        PlaceMarker();
    end
    local t = GetTime();
    local alpha, size = markerAlpha, BIND_SIZE;
    if bind.state == "trouble" then
        alpha = alpha * (0.6 + 0.4 * math.sin(t * 2.5) * math.sin(t * 4.1));
    elseif bind.state == "pulled" then
        local beat = 0.5 + 0.5 * math.sin(t * 6);
        alpha = math.min(1, alpha * (1 + 0.6 * beat));
        size = BIND_SIZE * (1 + 0.3 * beat);
    end
    marker:SetAlpha(alpha);
    marker:SetSize(size, size);
end);

local bindEvents = CreateFrame("Frame");
bindEvents:RegisterEvent("CHAT_MSG_ADDON");
bindEvents:SetScript("OnEvent", function(self, event, prefix, message, channel)
    if prefix ~= BIND_PREFIX or channel ~= "WHISPER" then
        return;
    end
    local angle, step, state = strsplit("\t", message or "");
    angle = tonumber(angle);
    if angle then
        -- the server's angle runs like GetPlayerFacing: 0 = north, counter-clockwise
        local target = (360 - math.deg(angle)) % 360;
        bind = { bearing = bind and bind.bearing or target, target = target, step = tonumber(step) or 1, state = state or "ok" };
    else
        bind = nil;
    end
    PlaceMarker();
end);

local lastFacing;
compass:SetScript("OnUpdate", function()
    local facing = GetPlayerFacing();
    if not facing or facing == lastFacing then
        return;
    end
    lastFacing = facing;
    -- GetPlayerFacing: radians, 0 = north, counter-clockwise; compass bearings run clockwise
    heading = (360 - math.deg(facing)) % 360;
    PlaceMarker();
    for bearing, label in pairs(labels) do
        local delta = (bearing - heading + 540) % 360 - 180;
        if math.abs(delta) <= 90 then
            label:ClearAllPoints();
            label:SetPoint("CENTER", compass, "CENTER", delta * COMPASS_WIDTH / 180, 0);
            label:SetAlpha(1 - (math.abs(delta) / 90) ^ 2);
            label:Show();
        else
            label:Hide();
        end
    end
end);

-- Party members on the compass (doc/grizzle/small-features.md "Party on the compass"): a small arrowhead in their
-- class color under the letter row, like the bindstone's (the strip sits too near the top of the screen for a row above), toward each party member in your zone who's out of trade range (11 yd). Behind
-- you: at the nearer end of the strip, dimmer. Bearings come from the map positions; a zone map's yards run 3:2.
local PARTY_SIZE = 7;
local PARTY_ALPHA = 0.9;
local partyMarks = {};
for i = 1, 4 do
    local m = dial:CreateTexture(nil, "OVERLAY");
    m:SetTexture("Interface\\AddOns\\grizzle\\textures\\compass_marker");
    m:SetBlendMode("ADD");
    m:SetSize(PARTY_SIZE, PARTY_SIZE);
    m:Hide();
    partyMarks[i] = m;
end

local function PlaceParty()
    local px, py = GetPlayerMapPosition("player");
    for i = 1, 4 do
        local m, unit = partyMarks[i], "party" .. i;
        local x, y = GetPlayerMapPosition(unit);
        if not UnitExists(unit) or not px or (px == 0 and py == 0) or not x or (x == 0 and y == 0)
            or CheckInteractDistance(unit, 2) then
            m:Hide();
        else
            local bearing = math.deg(math.atan2((x - px) * 1.5, py - y)) % 360;
            local delta = (bearing - heading + 540) % 360 - 180;
            local alpha = PARTY_ALPHA;
            if math.abs(delta) > 90 then
                delta = delta > 0 and 90 or -90;
                alpha = alpha * 0.5;
            end
            local _, class = UnitClass(unit);
            local color = class and RAID_CLASS_COLORS[class];
            if color then
                m:SetVertexColor(color.r, color.g, color.b);
            else
                m:SetVertexColor(1, 1, 1);
            end
            m:SetAlpha(alpha);
            m:ClearAllPoints();
            m:SetPoint("TOP", compass, "BOTTOM", delta * COMPASS_WIDTH / 180, -1);
            m:Show();
        end
    end
end

-- map positions are on the map the world map shows: back to your own zone when it isn't open
local partyFrame = CreateFrame("Frame");
partyFrame:RegisterEvent("ZONE_CHANGED_NEW_AREA");
partyFrame:RegisterEvent("PLAYER_ENTERING_WORLD");
partyFrame:SetScript("OnEvent", function()
    if not WorldMapFrame:IsShown() then
        SetMapToCurrentZone();
    end
end);
WorldMapFrame:HookScript("OnHide", SetMapToCurrentZone);
local partyElapsed = 0;
partyFrame:SetScript("OnUpdate", function(self, elapsed)
    partyElapsed = partyElapsed + elapsed;
    if partyElapsed < 0.1 then
        return;
    end
    partyElapsed = 0;
    if GetNumPartyMembers() == 0 then
        for i = 1, 4 do
            partyMarks[i]:Hide();
        end
        return;
    end
    PlaceParty();
end);

-- Lost Bearings (doc/grizzle/weather.md): for a while after lightning strikes you, static crackles where the letters
-- and markers were. Textures: apps/grizzle/gen_compass_static.py, eight lines in one file, a row each.
-- An enemy's lightning spell that hits you does the same for a moment, without the debuff.
local LOST_BEARINGS = 90067;
local STATIC_ROWS = 8;
local STATIC_RATE = 1 / 11;                     -- s each line stays
local LOST_IN, LOST_OUT = 0.4, 1.4;             -- s for the letters to go, and to come back
local CRACKLE_TIME = 3;                         -- s of static after an enemy's lightning spell

local static = compass:CreateTexture(nil, "OVERLAY");
static:SetTexture("Interface\\AddOns\\grizzle\\textures\\compass_static");
static:SetSize(COMPASS_WIDTH, COMPASS_WIDTH / 8);
static:SetPoint("CENTER", compass, "CENTER", 0, 0);
static:Hide();

local isLost, lost, staticAge, staticAlpha = false, 0, STATIC_RATE, 1;      -- lost: 0 = compass as usual, 1 = only static
local crackleUntil = 0;

local lostFrame = CreateFrame("Frame");
lostFrame:Hide();
lostFrame:SetScript("OnUpdate", function(self, elapsed)
    local on = isLost or GetTime() < crackleUntil;
    if on then
        lost = math.min(1, lost + elapsed / LOST_IN);
    else
        lost = math.max(0, lost - elapsed / LOST_OUT);
    end
    dial:SetAlpha(1 - lost);
    if lost == 0 and not on then
        static:Hide();
        self:Hide();
        return;
    end

    staticAge = staticAge + elapsed;
    if staticAge >= STATIC_RATE then
        staticAge = 0;
        staticAlpha = 0.55 + 0.45 * math.random();
        local top = (math.random(STATIC_ROWS) - 1) / STATIC_ROWS;
        local left = math.random(2) - 1;        -- 1: mirrored
        static:SetTexCoord(left, 1 - left, top, top + 1 / STATIC_ROWS);
    end
    static:SetAlpha(lost * staticAlpha);
    static:Show();
end);

local lostEvents = CreateFrame("Frame");
lostEvents:RegisterEvent("UNIT_AURA");
lostEvents:RegisterEvent("PLAYER_ENTERING_WORLD");
lostEvents:SetScript("OnEvent", function(self, event, unit)
    if event == "UNIT_AURA" and unit ~= "player" then
        return;
    end
    isLost = false;
    for i = 1, 40 do
        local name, _, _, _, _, _, _, _, _, _, spellId = UnitDebuff("player", i);
        if not name then
            break;
        end
        if spellId == LOST_BEARINGS then
            isLost = true;
            break;
        end
    end
    if isLost then
        lostFrame:Show();
    end
end);

-- Enemy lightning: direct hits of spells named for it (Lightning Bolt, Chain Lightning, Forked Lightning...). Not
-- Lightning Shield, which answers each of your own blows and would keep the static up all fight.
local crackleEvents = CreateFrame("Frame");
crackleEvents:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED");
crackleEvents:SetScript("OnEvent", function(self, _, _, event, _, _, sourceFlags, destGUID, _, _, _, spellName)
    if event ~= "SPELL_DAMAGE" or destGUID ~= UnitGUID("player")
        or bit.band(sourceFlags, COMBATLOG_OBJECT_REACTION_FRIENDLY) ~= 0 then
        return;
    end
    if spellName:find("Lightning", 1, true) and not spellName:find("Shield", 1, true) then
        crackleUntil = GetTime() + CRACKLE_TIME;
        lostFrame:Show();
    end
end);
