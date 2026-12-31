-- Grizzle travel (doc/grizzle/travel.md): no minimap and no map position. The world is found by
-- looking at it: the minimap is hidden, and the world map shows no arrow for you or your party (Lodestone Dust shows your
-- place for a while: lodestone.lua).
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
local PARTY_GLIDE = 0.2;    -- s
local partyMarks = {};
for i = 1, 4 do
    local m = dial:CreateTexture(nil, "OVERLAY");
    m:SetTexture("Interface\\AddOns\\grizzle\\textures\\compass_marker");
    m:SetBlendMode("ADD");
    m:SetSize(PARTY_SIZE, PARTY_SIZE);
    m:Hide();
    partyMarks[i] = m;
end

-- Who shows, and which way they are (a few times a second)
local function FindParty()
    local px, py = GetPlayerMapPosition("player");
    for i = 1, 4 do
        local m, unit = partyMarks[i], "party" .. i;
        local x, y = GetPlayerMapPosition(unit);
        if not UnitExists(unit) or not px or (px == 0 and py == 0) or not x or (x == 0 and y == 0)
            or CheckInteractDistance(unit, 2) then
            m.target, m.bearing = nil, nil;
            m:Hide();
        else
            m.target = math.deg(math.atan2((x - px) * 1.5, py - y)) % 360;
            m.bearing = m.bearing or m.target;
            local _, class = UnitClass(unit);
            local color = class and RAID_CLASS_COLORS[class];
            if color then
                m:SetVertexColor(color.r, color.g, color.b);
            else
                m:SetVertexColor(1, 1, 1);
            end
        end
    end
end

-- Every frame, or the marks fall behind the letters as you turn. A new direction comes in steps (a far member's position twice a second), so
-- the marks glide to it
local function PlaceParty(elapsed)
    local glide = 1 - math.exp(-elapsed / PARTY_GLIDE);
    for i = 1, 4 do
        local m = partyMarks[i];
        if m.target then
            m.bearing = (m.bearing + ((m.target - m.bearing + 540) % 360 - 180) * glide) % 360;
            local delta = (m.bearing - heading + 540) % 360 - 180;
            local alpha = PARTY_ALPHA;
            if math.abs(delta) > 90 then
                delta = delta > 0 and 90 or -90;
                alpha = alpha * 0.5;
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
    if partyElapsed >= 0.1 then
        partyElapsed = 0;
        FindParty();
    end
    PlaceParty(elapsed);
end);

-- What you're tracking (doc/grizzle/travel.md "Tracking on the compass"): creatures are arrowheads like the party's,
-- in a color by kind; herbs, ore and other things are still, four-pointed glints. Nearer is bigger and brighter. The
-- server whispers GRZ_TRACK <mark> <mark>..., each mark <kind><id>:<degrees>:<yards>, or nothing when there's nothing;
-- a list too long for one message goes on in more, which start with "+".
local TRACK_PREFIX = "GRZ_TRACK";
local TRACK_RANGE = 80;                         -- yd, the server's RANGE
local TRACK_GLIDE = 0.2;                        -- s, time constant of the glide
local TRACK_FADE = 0.4;                         -- s for a mark to come or go
local TRACK_ALPHA = { 0.45, 0.95 };             -- farthest, nearest
local ARROW_SIZE = { 5, 7.5 };
local GLINT_SIZE = { 6, 9 };                  -- a little larger: so thin a shape looks smaller than it is
local TRACK_ARROWS = {                          -- by creature type
    c1 = { 1, 0.91, 0.69 },         -- beast
    c2 = { 1, 0.45, 0.35 },         -- dragonkin
    c3 = { 0.72, 0.9, 0.25 },       -- demon
    c4 = { 0.45, 0.75, 1 },         -- elemental
    c5 = { 0.8, 0.62, 0.45 },       -- giant
    c6 = { 0.75, 0.55, 1 },         -- undead
};
local TRACK_GLINTS = {
    h = { 0.5, 0.88, 0.42 },        -- herbs
    m = { 0.95, 0.63, 0.31 },       -- ore
    t = { 1, 0.85, 0.3 },           -- treasure
    f = { 0.5, 0.8, 0.95 },         -- schools of fish
};
-- A mark that is new flashes once: a glint that swells over it and is gone. One that was here a moment ago doesn't: the server sends
-- only the nearest few, so marks come and go as you walk.
local FLASH_TIME = 0.7;                         -- s
local FLASH_AGAIN = 60;                         -- s a mark must be away before it flashes again
local FLASH_SIZE = { arrow = 2.2, glint = 3.5 };        -- times the mark's size, at the height of the flash
local trackMarks, spareMarks = {}, {};          -- by kind and id; textures to use again
local lastMarked = {};                          -- kind and id -> when the mark went

local function Between(range, near)
    return range[1] + (range[2] - range[1]) * near;
end

local trackFrame = CreateFrame("Frame");
trackFrame:Hide();
trackFrame:SetScript("OnUpdate", function(self, elapsed)
    local glide = 1 - math.exp(-elapsed / TRACK_GLIDE);
    for id, m in pairs(trackMarks) do
        m.shown = math.max(0, math.min(1, m.shown + (m.gone and -elapsed or elapsed) / TRACK_FADE));
        if m.gone and m.shown == 0 then
            m.texture:Hide();
            m.texture.flash:Hide();
            table.insert(spareMarks, m.texture);
            lastMarked[id] = GetTime();
            trackMarks[id] = nil;               -- clearing the current key is safe in pairs
        else
            m.bearing = (m.bearing + ((m.target - m.bearing + 540) % 360 - 180) * glide) % 360;
            m.near = m.near + (m.nearTarget - m.near) * glide;
            local delta = (m.bearing - heading + 540) % 360 - 180;
            local alpha = Between(TRACK_ALPHA, m.near) * m.shown;
            if math.abs(delta) > 90 then
                delta = delta > 0 and 90 or -90;
                alpha = alpha * 0.5;
            end
            local size = Between(m.arrow and ARROW_SIZE or GLINT_SIZE, m.near);
            m.texture:SetSize(size, size);
            m.texture:SetAlpha(alpha);
            m.texture:ClearAllPoints();
            m.texture:SetPoint("TOP", compass, "BOTTOM", delta * COMPASS_WIDTH / 180, -1);
            m.texture:Show();
            if m.flash then
                m.flash = m.flash + elapsed / FLASH_TIME;
                if m.flash >= 1 then
                    m.flash = nil;
                    m.texture.flash:Hide();
                else
                    local swell = math.sin(m.flash * math.pi);
                    local flashSize = size * (1 + (FLASH_SIZE[m.arrow and "arrow" or "glint"] - 1) * swell);
                    m.texture.flash:SetSize(flashSize, flashSize);
                    m.texture.flash:SetAlpha(swell * (math.abs(delta) == 90 and 0.6 or 1));     -- behind you: dimmer, as the mark is
                    m.texture.flash:Show();
                end
            end
        end
    end
    if not next(trackMarks) then
        self:Hide();
    end
end);

local trackEvents = CreateFrame("Frame");
trackEvents:RegisterEvent("CHAT_MSG_ADDON");
trackEvents:SetScript("OnEvent", function(self, event, prefix, message, channel)
    if prefix ~= TRACK_PREFIX or channel ~= "WHISPER" then
        return;
    end
    message = message or "";
    if message:sub(1, 1) ~= "+" then            -- "+": more marks of the list just sent
        for _, m in pairs(trackMarks) do
            m.gone = true;
        end
    end
    for id, angle, yards in message:gmatch("(%w+):(%d+):(%d+)") do
        local arrow = TRACK_ARROWS[id:match("^c%d+")] or (id:find("^c") and { 1, 1, 1 });
        local color = arrow or TRACK_GLINTS[id:sub(1, 1)] or TRACK_GLINTS.t;
        local target = (360 - tonumber(angle)) % 360;
        local near = math.max(0, 1 - tonumber(yards) / TRACK_RANGE);
        local m = trackMarks[id];
        if not m then
            local texture = table.remove(spareMarks);
            if not texture then
                texture = dial:CreateTexture(nil, "ARTWORK");
                texture.flash = dial:CreateTexture(nil, "OVERLAY");
                texture.flash:SetTexture("Interface\\AddOns\\grizzle\\textures\\compass_glint");
                texture.flash:SetBlendMode("ADD");
                texture.flash:SetPoint("CENTER", texture, "CENTER");
                texture.flash:Hide();
            end
            m = { bearing = target, near = near, shown = 0, arrow = arrow and true or false, texture = texture };
            if GetTime() - (lastMarked[id] or -FLASH_AGAIN) >= FLASH_AGAIN then
                m.flash = 0;
            end
            texture.flash:SetVertexColor((1 + color[1]) / 2, (1 + color[2]) / 2, (1 + color[3]) / 2);      -- halfway to white
            m.texture:SetTexture("Interface\\AddOns\\grizzle\\textures\\" .. (arrow and "compass_marker" or "compass_glint"));
            m.texture:SetVertexColor(color[1], color[2], color[3]);
            trackMarks[id] = m;
        end
        m.target, m.nearTarget, m.gone = target, near, false;
    end
    trackFrame:Show();
end);

-- Lost Bearings (doc/grizzle/weather.md): for a while after lightning strikes you, a jagged line of static runs where
-- the letters and markers were. It starts frantic and slows down to a dim, drifting wave. An enemy's lightning spell
-- that hits you gives the same for a few seconds, without the debuff.
local LOST_BEARINGS = 90067;
local LOST_IN, LOST_OUT = 0.4, 1.4;             -- s for the letters to go, and to come back
local STRIKE_TIME, CRACKLE_TIME = 5, 3;         -- s the line stays frantic after a strike (as long as the slow,
                                                -- LightningStrike.SlowDuration), and after an enemy's spell
local CALM_TIME, CRACKLE_CALM = 6, 3;           -- s it then takes to slow down
local CRACKLE_LASTS = 10;                       -- s the static stays after an enemy's spell, both of these included
local CRACKLE_AGAIN = 1;                        -- s it's frantic when another spell hits while it's still there
local FAST, SLOW = 1 / 11, 1.08;                -- s a bend takes to reach its next height, frantic and calm
local SPREAD = 1.2;                             -- how unevenly the calm bends are paced: 0 = all alike
local CALM_ALPHA = 0.55;
local BENDS, SWING, TAPER = 37, 6, 30;          -- bends in the line, px they reach up or down, px the ends take to swell
local EDGE_FADE = 50;                           -- px over which the line fades out at each end, as the letters do
local LINE_WIDTH = 10;                          -- px the texture is high, glow included

local bends, pieces = {}, {};
for i = 1, BENDS do
    local x = (i - 1) / (BENDS - 1) * COMPASS_WIDTH;
    local swing = SWING * math.min(1, x / TAPER, (COMPASS_WIDTH - x) / TAPER);
    bends[i] = { x = x, swing = swing, from = 0, to = 0, y = 0, age = 1, rate = math.random() - 0.5 };
end

local static = CreateFrame("Frame", nil, compass);
static:SetAllPoints(compass);
static:Hide();
for i = 1, BENDS - 1 do
    pieces[i] = static:CreateTexture(nil, "OVERLAY");
    pieces[i]:SetTexture("Interface\\AddOns\\grizzle\\textures\\compass_static");
    local middle = (bends[i].x + bends[i + 1].x) / 2;
    local edge = math.min(1, middle / EDGE_FADE, (COMPASS_WIDTH - middle) / EDGE_FADE);
    pieces[i]:SetVertexColor(1, 1, 1, edge * edge * (3 - 2 * edge));
end

-- Draws a texture as a line between two points measured from the compass's left middle. The client can't turn a texture,
-- so its corners' texture coordinates are turned instead, inside a box around the line. x1 < x2.
local function DrawPiece(texture, x1, y1, x2, y2)
    local dx, dy = x2 - x1, y2 - y1;
    local length = math.sqrt(dx * dx + dy * dy);
    local cos, sin = dx / length, dy / length;
    length = length * 32 / 30;                  -- the texture's ends are clear: reach the next piece
    local right = (length * cos + LINE_WIDTH * math.abs(sin)) / 2;
    local up = (length * math.abs(sin) + LINE_WIDTH * cos) / 2;
    local function Corner(x, y)
        return 0.5 + (x * cos + y * sin) / length, 0.5 - (y * cos - x * sin) / LINE_WIDTH;
    end
    local ulx, uly = Corner(-right, up);
    local llx, lly = Corner(-right, -up);
    local urx, ury = Corner(right, up);
    local lrx, lry = Corner(right, -up);
    texture:SetTexCoord(ulx, uly, llx, lly, urx, ury, lrx, lry);
    local x, y = (x1 + x2) / 2, (y1 + y2) / 2;
    texture:ClearAllPoints();
    texture:SetPoint("BOTTOMLEFT", compass, "LEFT", x - right, y - up);
    texture:SetPoint("TOPRIGHT", compass, "LEFT", x + right, y + up);
end

local isLost, lostExpires = false, 0;
local lost = 0;                                 -- 0 = compass as usual, 1 = only static
local franticUntil, staticUntil = 0, 0;
local calmTime = CALM_TIME;
local flickerAge, flicker = 1, 1;

local function MoveBends(elapsed, calm)
    -- frantic: all bends jump at once. Calm: each glides at its own pace
    local period = FAST * (SLOW / FAST) ^ calm;
    local glide = 0.12 + 0.88 * calm;           -- share of the period spent moving
    for _, bend in ipairs(bends) do
        bend.age = bend.age + elapsed / period * (1 + bend.rate * SPREAD * calm);
        if bend.age >= 1 then
            bend.age = calm < 0.05 and 0 or bend.age % 1;
            bend.from, bend.to = bend.y, bend.swing * (2 * math.random() - 1);
        end
        local t = math.min(1, bend.age / glide);
        bend.y = bend.from + (bend.to - bend.from) * t * t * (3 - 2 * t);
    end
    for i, piece in ipairs(pieces) do
        DrawPiece(piece, bends[i].x, bends[i].y, bends[i + 1].x, bends[i + 1].y);
    end
end

local lostFrame = CreateFrame("Frame");
lostFrame:Hide();
lostFrame:SetScript("OnUpdate", function(self, elapsed)
    local now = GetTime();
    local on = isLost or now < staticUntil;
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

    local calm = math.max(0, math.min(1, (now - franticUntil) / calmTime));
    MoveBends(elapsed, calm);
    flickerAge = flickerAge + elapsed;
    if flickerAge >= FAST then
        flickerAge, flicker = 0, 0.55 + 0.45 * math.random();
    end
    static:SetAlpha(lost * (flicker + (CALM_ALPHA - flicker) * calm));
    static:Show();
end);

local lostEvents = CreateFrame("Frame");
lostEvents:RegisterEvent("UNIT_AURA");
lostEvents:RegisterEvent("PLAYER_ENTERING_WORLD");
lostEvents:SetScript("OnEvent", function(self, event, unit)
    if event == "UNIT_AURA" and unit ~= "player" then
        return;
    end
    local wasLost = isLost;
    isLost = false;
    for i = 1, 40 do
        local name, _, _, _, _, _, expires, _, _, _, spellId = UnitDebuff("player", i);
        if not name then
            break;
        end
        if spellId == LOST_BEARINGS then
            isLost = true;
            -- a new strike, or another one on top; not one you log in or cross a loading screen with
            if event == "UNIT_AURA" and (not wasLost or expires > lostExpires + 1) then
                franticUntil = math.max(franticUntil, GetTime() + STRIKE_TIME);
                calmTime = CALM_TIME;
            elseif event == "PLAYER_ENTERING_WORLD" then
                franticUntil = GetTime() - CALM_TIME;
            end
            lostExpires = expires;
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
        local now = GetTime();
        local again = isLost or now < staticUntil;
        franticUntil = math.max(franticUntil, now + (again and CRACKLE_AGAIN or CRACKLE_TIME));
        staticUntil = now + CRACKLE_LASTS;
        calmTime = CRACKLE_CALM;
        lostFrame:Show();
    end
end);
