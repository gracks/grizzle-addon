-- The wagon driver's map (doc/grizzle/wagon.md): takes the place of his gossip window. Point at a town to see the way,
-- click it to choose it (again to take that back), and hire the wagon with the button. The towns and prices are his gossip
-- options, "Lakeshire (1 silver)", so without this file the same choice is a plain list. He offers only towns the player
-- has been to, and only those are on the map. The rest of it shows what the player's own world map shows: a place not yet
-- discovered is blank. The server says which town he stands in just before the menu.
-- There is a map for each network of roads, and the window shows the one with his town on it. They are from
-- gen_wagon_map.py (wagon_map.lua).

local SCALE = 820 / GrizzleWagonMaps[1].width;
local TEXTURES = "Interface\\AddOns\\grizzle\\textures\\";
local PEN = TEXTURES .. "wagon_ink";                  -- a soft round spot: a row of them is a smooth line
local GLOW = { 1, 0.94, 0.75, 0.09 };           -- under a way; spots overlap, which adds up
local CHOSEN_INK, HOVER_INK = { 0.6, 0.07, 0.03 }, { 0.35, 0.16, 0.04 };
local SPACING = 1.5;                            -- between spots
local RING = 60 * SCALE;                        -- size of a town's mark with its glow (gen_wagon_map.py: RING_SIZE)
local DRAW_TIME = 0.35;                         -- seconds in which the way to the chosen town is drawn

local frame = CreateFrame("Frame", "GrizzleWagonMapFrame", UIParent);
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

-- The maps' pages, of which one shows. A page's data is that of its map: towns, ways and pieces
local pages = {};
for _, map in ipairs(GrizzleWagonMaps) do
    local page = CreateFrame("Frame", nil, frame);
    page:SetSize(map.width * SCALE, map.height * SCALE);
    page:SetPoint("TOP", 0, -38);
    page:Hide();
    page.map = map;
    page.marks = {};
    -- its two halves, on a frame of their own so that all of the page lies over them
    local under = CreateFrame("Frame", nil, page);
    under:SetAllPoints(page);
    under:SetFrameLevel(math.max(page:GetFrameLevel() - 1, 0));
    for half = 1, 2 do
        local picture = under:CreateTexture(nil, "ARTWORK");
        picture:SetPoint(half == 1 and "TOPLEFT" or "TOPRIGHT", page);
        picture:SetPoint(half == 1 and "BOTTOMRIGHT" or "BOTTOMLEFT", page, "BOTTOM");
        picture:SetTexture(TEXTURES .. map.textures .. "map_" .. half);
        picture:SetTexCoord(map.margin, 1 - map.margin, map.margin, 1 - map.margin);
    end
    -- What the player has discovered lies over the blank map in pieces, the same ones as on the world map
    for _, piece in ipairs(map.pieces) do
        local left, right, top, bottom, x, y, width, height = unpack(piece);
        local picture = page:CreateTexture(nil, piece.zone and "BACKGROUND" or "BORDER");   -- names over places
        picture:SetTexture(TEXTURES .. map.textures .. "places_" .. piece.sheet);
        picture:SetTexCoord(left, right, top, bottom);
        picture:SetSize(width * SCALE, height * SCALE);
        picture:SetPoint("TOPLEFT", x * SCALE, -y * SCALE);
        piece.picture = picture;
    end
    tinsert(pages, page);
end
local page = pages[1];          -- the one that shows

local info = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlightLarge");
info:SetPoint("BOTTOM", 0, 24);

local here;             -- the town he stands in
local chosen, hovered;  -- towns
local options = {};     -- by town the player has been to: the gossip option's number and its price

-- The pieces the player has discovered, by "zone/name". The client gives only those of the map it shows, so this turns the
-- world map to each zone and back
local function Discovered()
    local found = {};
    local continent, zone, floor = GetCurrentMapContinent(), GetCurrentMapZone(), GetCurrentMapDungeonLevel();
    local asked = {};
    for _, piece in ipairs(page.map.pieces) do
        if piece.zone and not asked[piece.zone] then
            asked[piece.zone] = true;
            SetMapByID(piece.zone);
            for i = 1, GetNumMapOverlays() do
                local name = string.match(GetMapOverlayInfo(i) or "", "([^\\]+)$");
                if name then
                    found[piece.zone .. "/" .. string.lower(name)] = true;
                end
            end
        end
    end
    if WorldMapFrame:IsShown() and continent > 0 then
        SetMapZoom(continent, zone);
        if floor and floor > 0 then
            SetDungeonMapLevel(floor);
        end
    else
        SetMapToCurrentZone();
    end
    return found;
end

-- Lays out the pieces for this player. A town that can be hired to always shows, as one step into its area is enough for the
-- server and may not be for the client's piece
local function Uncover()
    local found = Discovered();
    local seen = {};            -- towns whose piece is discovered
    for _, piece in ipairs(page.map.pieces) do
        if piece.zone then
            local shown = found[piece.zone .. "/" .. piece.name];
            if piece.town then
                seen[piece.town] = shown;
                shown = shown or options[piece.town];
            end
            if shown then piece.picture:Show(); else piece.picture:Hide(); end
        end
    end
    for _, piece in ipairs(page.map.pieces) do
        if not piece.zone then
            if options[piece.town] or piece.town == here and seen[here] then
                piece.picture:Show();
            else
                piece.picture:Hide();
            end
        end
    end
    for town, mark in pairs(page.marks) do
        if town == here or options[town] then mark:Show(); else mark:Hide(); end
    end
end

local function Color(texture, color)
    texture:SetVertexColor(color[1], color[2], color[3], color[4] or 1);
end

local function Spot(parent, layer, size, color)
    local spot = parent:CreateTexture(nil, layer);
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
local function NewWay(page, ink, size, glowSize)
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
            spot = { Spot(page, "BORDER", glowSize, GLOW), Spot(page, "ARTWORK", size * width, ink) };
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
        local there = town and page.map.ways[here .. "/" .. town];
        local back = town and not there and page.map.ways[town .. "/" .. here];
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

for _, page in ipairs(pages) do
    page.hoverWay = NewWay(page, HOVER_INK, 3.6, 10);
    page.chosenWay = NewWay(page, CHOSEN_INK, 4.5, 12);
end

local ride = CreateFrame("Button", "GrizzleWagonMapRide", frame, "UIPanelButtonTemplate");
ride:SetSize(180, 24);
ride:SetPoint("BOTTOMRIGHT", -14, 16);

local function Refresh()
    page.hoverWay:Set(hovered ~= chosen and hovered or nil, 0);
    page.chosenWay:Set(chosen, DRAW_TIME);
    for name, mark in pairs(page.marks) do
        mark.ring:SetTexture(TEXTURES .. "wagon_ring_"
            .. (name == here and "here" or name == chosen and "chosen"
                or name == hovered and "hover" or "town"));
    end
    local town = hovered or chosen;
    if town then
        info:SetText("|cffffd100" .. town .. "|r   " .. options[town].text);
    elseif not next(options) then
        info:SetText("You haven't discovered another town with a wagon yet.");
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

local function AddMarks(page)
    for name, spot in pairs(page.map.towns) do
        local town = name;
        local mark = CreateFrame("Button", nil, page);
        mark:SetPoint("TOPLEFT", page, "TOPLEFT", spot[3] * SCALE, -spot[4] * SCALE);
        mark:SetPoint("BOTTOMRIGHT", page, "TOPLEFT", spot[5] * SCALE, -spot[6] * SCALE);
        mark:SetFrameLevel(page:GetFrameLevel() + 2);
        mark.ring = mark:CreateTexture(nil, "ARTWORK");
        mark.ring:SetSize(RING, RING);
        mark.ring:SetPoint("CENTER", page, "TOPLEFT", spot[1] * SCALE, -spot[2] * SCALE);
        mark:SetScript("OnEnter", function()
            if town ~= here then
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
            if town ~= here then
                PlaySound("igMainMenuOptionCheckBoxOn");
                chosen = town ~= chosen and town or nil;
                Refresh();
            end
        end);
        page.marks[town] = mark;
    end
end
for _, page in ipairs(pages) do
    AddMarks(page);
end

local told;                     -- the town the server named, until the next gossip window
local listener = CreateFrame("Frame");
listener:RegisterEvent("CHAT_MSG_ADDON");
listener:SetScript("OnEvent", function(_, _, prefix, message, channel)
    if prefix == "GRZ_WAGONTOWN" and channel == "WHISPER" then
        told = message;
    end
end);

-- Whether the gossip window that opens is that of a driver for hire, every option being a town on the map. There are none
-- if the player hasn't been to another town
local function ReadOptions(...)
    wipe(options);
    here, told = told, nil;
    local count = select("#", ...) / 2;
    local found;
    for _, other in ipairs(pages) do
        if here and other.map.towns[here] then found = other; end
    end
    if not found or GetNumGossipAvailableQuests() + GetNumGossipActiveQuests() > 0 then
        return false;
    end
    for i = 1, count do
        local town, text = string.match((select(i * 2 - 1, ...)), "^(.-) %((%d.+)%)$");
        if not town or not found.map.towns[town] then
            return false;
        end
        options[town] = { index = i, text = text };
    end
    page:Hide();
    page = found;
    frame:SetSize(page.map.width * SCALE + 28, page.map.height * SCALE + 86);
    page:Show();
    return true;
end

local stock = GossipFrame:GetScript("OnEvent");
GossipFrame:SetScript("OnEvent", function(self, event, ...)
    if event == "GOSSIP_SHOW" and ReadOptions(GetGossipOptions()) then
        title:SetText(UnitName("npc") or "");
        chosen, hovered = nil, nil;
        page.hoverWay:Set(nil);          -- the ways start in another town now
        page.chosenWay:Set(nil);
        Uncover();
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

-- Keeps the camera behind the wagon, or at the angle to it that the player sets with the mouse, as the client leaves it at one
-- compass direction. The server sends the road's direction, averaged so that its small swings don't show. The camera stands
-- still until that is WAIT degrees off, then glides all the way there. It turns under the player's hand too, or the angle
-- they set wouldn't stay the same.
-- Zoomed in to INSIDE yards or less, it keeps to the wagon itself instead, or the cabin would swing around the rider: a stiff spring, always
-- on, with a little give.
-- The client has two following styles: one for when the player moves, and one ("tracking") for when something else moves them.
-- Both pull the camera to behind the rider, who may sit sideways, and don't know of FlipCameraYaw. So both are off meanwhile.
-- After the ride the camera glides to behind the character, and the client's own style takes back what the player turned it with
-- the mouse (camera.lua). All that wagon.lua turned it must be taken back for that, and the
-- character lands facing another way than the camera reckoned with aboard. At once, either would be a jump
local WAIT = 10;                -- degrees
local PACE = 2;                 -- 1/s: a glide takes about 2 s
local INSIDE = 6;               -- yards
local STIFF = 5;                -- the pace inside
local STIFFEN = 2;              -- how much it rises to that in a second, so that coming in is soft
local NEAR, MOST = 4, 15;       -- yards: the seats' own limits (NEAR inside only), in wagon.py. A ride inside begins at NEAR
local SETTLE = 1.5;             -- s for the client to glide to a view
local FORESEE = 1;              -- s that the last message is good for
local HOP = 1;                  -- s in which a rider who gets off may still be turned by the server
-- The saved views that a ride begins with, inside and outside: their defaults are right behind the rider, the second this many yards away.
-- The first is the first-person view, the only one that is level (the others look down by 10 degrees or more); the seat's limit keeps it at NEAR.
-- DOWN_VIEW looks down by 20, over the dwarven wagon's lantern
local CLOSE_VIEW, DOWN_VIEW = 1, 3;
local FAR_VIEW, FAR = 5, 13.88;
local STYLES = { "cameraSmoothStyle", "cameraSmoothTrackingStyle" };
local turner = CreateFrame("Frame");
turner:Hide();
local direction, turning, age;  -- the last message: degrees, degrees per second, s since
local first, added;             -- degrees: the direction at the start, and what the camera was turned in this ride
local within, rate;             -- as direction and turning, of the wagon itself
local ahead;                    -- degrees from the way the wagon points to the camera's, to the left: 180 looks back
local pace;                     -- inside, now
local distance, least = FAR, 0; -- yards: counted along, as 3.3.5 can't read it, and the seat's own least
local settle;                   -- s until SETTLE is over; nil after that, or if the player has zoomed
local gliding, speed;           -- speed in degrees per second
local landing, facing;          -- s since the ride ended, until the camera is behind the character; the way they faced last

-- The player's own styles are kept in a saved variable, as the client would keep ours if it closes during a ride
local function StylesOff()
    if not GrizzleWagonCamera then
        GrizzleWagonCamera = {};
        for _, name in ipairs(STYLES) do
            GrizzleWagonCamera[name] = GetCVar(name);
        end
    end
    for _, name in ipairs(STYLES) do
        SetCVar(name, "0");     -- "Never adjust camera"
    end
end

local function StylesBack()
    for name, style in pairs(GrizzleWagonCamera or {}) do
        SetCVar(name, style);
    end
    GrizzleWagonCamera = nil;
end

-- The shortest turn that comes to the same
local function Short(degrees)
    return (degrees + 180) % 360 - 180;
end

local function TakeBackTurns()
    if first then
        FlipCameraYaw(-Short(added));
    end
    first, direction, landing, facing = nil, nil, nil, nil;
end

-- A spring without overshoot: starts and ends softly, and is exact at any frame rate
local function Glide(target, elapsed, pace)
    pace = pace or PACE;
    local off = added - target;
    local pull, fade = speed + pace * off, math.exp(-pace * elapsed);
    local turned = target + (off + pull * elapsed) * fade;
    speed = (speed - pace * pull * elapsed) * fade;
    FlipCameraYaw(turned - added);
    added = turned;
    return math.abs(added - target) < 1.5 and math.abs(speed) < 3;
end

-- Keeps the view where it is while the character turns
local function Hold(from, to)
    local turn = Short(from - to);
    FlipCameraYaw(turn);
    added = added + turn;
end

hooksecurefunc("CameraZoomIn", function(yards) distance, settle = math.max(distance - yards, least), nil; end);
hooksecurefunc("CameraZoomOut", function(yards) distance, settle = math.min(distance + yards, MOST), nil; end);

-- The hearse's camera also tilts with the road, to keep its place in the low cabin. The client has no command that tilts it by an angle,
-- only ones that tilt it at a speed, which keep exact time. So every TILT_STEP it gets the speed that brings it there by the next one.
-- Zoomed out, and after the ride, it goes back to level. What the player tilts with the mouse adds to this
local TILT_STEP = 0.25;         -- s
local TILT_MOST = 30;           -- degrees per second
local tilter = CreateFrame("Frame");
tilter:Hide();
local climb, climbing, heard;   -- the last message: degrees, degrees per second, s since
local tilted, tiltSpeed, tiltNext = 0, 0, 0;    -- what it was tilted up in this ride, how fast it is now, s until the next step

local function TiltAt(speed)
    local most = tonumber(GetCVar("cameraPitchMoveSpeed")) or 0;
    if math.abs(speed) < 0.1 or most < 1 then
        speed = 0;
    end
    if tiltSpeed > 0 and speed <= 0 then
        MoveViewDownStop();
    elseif tiltSpeed < 0 and speed >= 0 then
        MoveViewUpStop();
    end
    -- The names say where the camera goes: from lower down it looks up
    if speed > 0 then
        MoveViewDownStart(speed / most);
    elseif speed < 0 then
        MoveViewUpStart(-speed / most);
    end
    tiltSpeed = speed;
end

-- A view has just been set, with a tilt of its own
local function TiltAnew()
    TiltAt(0);
    climb, tilted = nil, 0;
    tilter:Hide();
end

tilter:SetScript("OnUpdate", function(self, elapsed)
    tilted = tilted + tiltSpeed * elapsed;
    heard, tiltNext = heard + elapsed, tiltNext - elapsed;
    if tiltNext > 0 then
        return;
    end
    tiltNext = TILT_STEP;
    local aboard = first and not landing;
    local goal = aboard and climb and distance <= INSIDE and climb + climbing * math.min(heard + TILT_STEP, FORESEE) or 0;
    TiltAt(math.max(-TILT_MOST, math.min((goal - tilted) / TILT_STEP, TILT_MOST)));
    if not aboard and tiltSpeed == 0 then
        climb = nil;
        self:Hide();
    end
end);

-- A fifth word begins a ride: "outside", or for a view inside how many degrees to the left of the wagon's way it looks,
-- with a sixth, "down", if it looks down from higher up. The view starts
-- behind whatever the client's camera follows, which may sit sideways, and turns from there
local function Take(message)
    local now, turn, wagon, wagonTurn, start, down = strsplit(" ", message);
    now, turn, wagon, wagonTurn = tonumber(now), tonumber(turn), tonumber(wagon), tonumber(wagonTurn);
    if not (now and turn and wagon and wagonTurn) or not (first and not landing or start) then
        return;
    end
    if start then
        TakeBackTurns();
        StylesOff();
        -- The client glides to a view, but jumps to the one it is already in, as it is after an earlier ride. So it leaves that
        -- first, which doesn't show: the glide starts from where the camera is
        local inside = start ~= "outside";
        local view = not inside and FAR_VIEW or down and DOWN_VIEW or CLOSE_VIEW;
        if GetCVar("cameraView") == tostring(view) then
            SetView(2);
        end
        ResetView(view);
        SetView(view);
        TiltAnew();
        local aside = Short(now - math.deg(GetPlayerFacing()));
        first, added = now - aside, 0;
        gliding, speed, pace = true, 0, PACE;
        ahead = tonumber(start) or 0;
        distance, least, settle = FAR, inside and NEAR or 0, nil;
        if inside then
            CameraZoomIn(MOST);     -- in the same glide: with a zoom, the seat's limit stops it at NEAR
            settle = SETTLE;
        end
        turner:Show();
    end
    direction, turning, within, rate, age = now, turn, wagon, wagonTurn, 0;
end

local function EndRide(atOnce)
    if first and not atOnce then
        landing = landing or 0;
    else
        TakeBackTurns();
        StylesBack();
    end
    turner:Show();
end

-- From getting off until the camera is behind the character
local function Land(elapsed)
    landing = landing + elapsed;
    if not facing and UnitInVehicle("player") then
        if landing > HOP then
            EndRide(true);
        end
        return;
    end
    local now = math.deg(GetPlayerFacing());
    if not facing then          -- until now the camera reckoned with the way they faced when the ride began: `first`
        Hold(first, now);
        added, speed, landing = Short(added), 0, 0;
        StylesBack();           -- for what the player turned with the mouse, which Glide doesn't know of
        if GrizzleCamera_SwingBack then
            GrizzleCamera_SwingBack();
        end
    elseif landing < HOP and not IsMouselooking() then
        Hold(facing, now);      -- not under the player's own hand
    end
    facing = now;
    if Glide(0, elapsed) and landing >= HOP then
        EndRide(true);
    end
end

turner:RegisterEvent("CHAT_MSG_ADDON");
turner:RegisterEvent("PLAYER_LEAVING_WORLD");
turner:RegisterEvent("PLAYER_LOGIN");
turner:SetScript("OnEvent", function(_, event, prefix, message, channel)
    if event == "PLAYER_LEAVING_WORLD" then
        EndRide(true);
        TiltAnew();
    elseif event == "PLAYER_LOGIN" then
        StylesBack();
    elseif prefix == "GRZ_WAGONVIEW" and channel == "WHISPER" then
        if message and message ~= "" then
            Take(message);
        else
            EndRide();
        end
    elseif prefix == "GRZ_WAGONTILT" and channel == "WHISPER" and first and not landing then
        local now, perSecond = strsplit(" ", message or "");
        now, perSecond = tonumber(now), tonumber(perSecond);
        if now and perSecond then
            climb, climbing, heard = now, perSecond, 0;
            tilter:Show();
        end
    end
end);
turner:SetScript("OnUpdate", function(self, elapsed)
    if landing then
        Land(elapsed);
    elseif direction then
        age = age + elapsed;
        if settle then
            settle = settle - elapsed;
            if settle <= 0 then
                CameraZoomIn(MOST);     -- in case the view's own distance won; at NEAR it does nothing
            end
        end
        local soon = math.min(age, FORESEE);
        if distance <= INSIDE then
            pace = math.min(pace + STIFFEN * elapsed, STIFF);
            Glide(within + rate * soon + ahead - first, elapsed, pace);
            gliding = true;     -- zoomed out, it goes on from here
            return;
        end
        pace = PACE;
        local target = direction + turning * soon + ahead - first;
        if not gliding and math.abs(added - target) >= WAIT then
            gliding, speed = true, 0;
        end
        if gliding and Glide(target, elapsed) then
            gliding = false;
        end
    else
        self:Hide();
    end
end);

-- In a party, the server asks whoever paid whether all are ready, once they are aboard. Enter answers too, but not in combat,
-- when the client allows no new key bindings
local READY = "GRZ_WAGONREADY";
local keys = CreateFrame("Frame");
keys:RegisterEvent("CHAT_MSG_ADDON");
keys:RegisterEvent("PLAYER_REGEN_DISABLED");
keys:RegisterEvent("PLAYER_REGEN_ENABLED");

local function BindEnter()
    local dialog = StaticPopup_Visible("GRIZZLE_WAGON_READY");
    if not InCombatLockdown() then
        ClearOverrideBindings(keys);
        if dialog then
            SetOverrideBindingClick(keys, true, "ENTER", dialog .. "Button1");
        end
    end
end

local function WhoIsMissing()
    local missing = {};
    for i = 1, GetNumPartyMembers() do
        local unit = "party" .. i;
        if UnitIsConnected(unit) and not UnitInVehicle(unit) then
            table.insert(missing, (UnitName(unit)));
        end
    end
    return #missing > 0 and RED_FONT_COLOR_CODE .. "Not aboard: " .. table.concat(missing, ", ") .. FONT_COLOR_CODE_CLOSE or "Your party is aboard.";
end

local function ShowMissing(self)
    local town = self.data;
    local text = "Ready to leave for " .. (town or "") .. "?|n|n" .. WhoIsMissing();
    if text ~= self.wagonText then
        self.wagonText = text;
        _G[self:GetName() .. "Text"]:SetText(text);
        StaticPopup_Resize(self, "GRIZZLE_WAGON_READY");
    end
end

StaticPopupDialogs["GRIZZLE_WAGON_READY"] = {
    text = "Ready to leave?",
    button1 = "Begin Journey",
    timeout = 0,
    whileDead = 1,
    OnShow = function(self)
        self.wagonText = nil;
    end,
    OnUpdate = ShowMissing,
    OnAccept = function()
        SendAddonMessage(READY, "1", "WHISPER", UnitName("player"));
    end,
    OnHide = function()
        if not InCombatLockdown() then
            ClearOverrideBindings(keys);
        end
    end,
};

keys:SetScript("OnEvent", function(_, event, prefix, message, channel)
    if event == "PLAYER_REGEN_DISABLED" then
        ClearOverrideBindings(keys);        -- the last moment to do it: Enter must open the chat once the question is gone
    elseif event == "PLAYER_REGEN_ENABLED" then
        BindEnter();
    elseif prefix == READY and channel == "WHISPER" then
        if message and message ~= "" then
            local dialog = StaticPopup_Show("GRIZZLE_WAGON_READY");
            if dialog then
                dialog.data = message;
                BindEnter();
            end
        else
            StaticPopup_Hide("GRIZZLE_WAGON_READY");
        end
    end
end);
