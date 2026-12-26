-- Finds on the world map (doc/grizzle/finds.md "Marks on the map"): while you look for a buried cache or a strongbox, a drawn
-- circle on the zone's map has it somewhere inside. Point at the circle, and the scrap of map or the letter opens beside it.
-- The server sends the list in addon whispers "GRZ_FIND", after login and when it changes: an empty one starts it, then for each
-- find <quest>\t<zone>\t<x>\t<y>\t<width>\t<title> (0-100 on the zone's map) and its text in pieces, <quest>\t+\t<piece>. Kept per
-- character for /reload. The pictures come from apps/grizzle/gen_find_marks.py.

local PREFIX = "GRZ_FIND";
local TEXTURES = "Interface\\AddOns\\grizzle\\textures\\";
local SPAN = 1.25;                              -- the ring's texture in circle widths (SPAN in gen_find_marks.py)
local DRAWINGS = 3;                             -- find_ring1.blp, ...
local SMALL = 70;                               -- a circle narrower than this on the screen gets the heavier line
local WIDTH, MARGIN = 290, 24;                  -- the scrap, and from its edge to the text
local INK = { 0.18, 0.10, 0.04 };

GrizzleFinds = GrizzleFinds or {};              -- list of { quest, zone, x, y, width, title, text } (SavedVariablesPerCharacter)

local driver = CreateFrame("Frame", nil, WorldMapButton);       -- runs while the map is open
driver:SetAllPoints();
local rings = {};                               -- those on the map now: ring.find, or nil
local open;                                     -- the find whose scrap is open

-- --- the scrap ------------------------------------------------------------------------------

local scrap = CreateFrame("Frame", nil, WorldMapFrame);
scrap:SetFrameStrata("TOOLTIP");
scrap:SetClampedToScreen(true);
scrap:SetWidth(WIDTH);
scrap:Hide();
local paper = scrap:CreateTexture(nil, "BACKGROUND");
paper:SetAllPoints();
paper:SetTexture(TEXTURES .. "find_scrap");

local function Text(font, size)
    local text = scrap:CreateFontString(nil, "OVERLAY", "GameFontNormal");
    text:SetFont(font, size);
    text:SetTextColor(INK[1], INK[2], INK[3]);
    text:SetShadowOffset(0, 0);
    text:SetWidth(WIDTH - 2 * MARGIN);
    text:SetJustifyH("LEFT");
    return text;
end
local title = Text("Fonts\\MORPHEUS.TTF", 20);
title:SetPoint("TOPLEFT", MARGIN, -MARGIN + 2);
local body = Text("Fonts\\FRIZQT__.TTF", 13);
body:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -7);
body:SetSpacing(2);

local function Open(ring)
    local find = ring and ring.find;
    if find == open then
        return;
    end
    open = find;
    if not find then
        scrap:Hide();
        return;
    end
    title:SetText(find.title);
    body:SetText((find.text:gsub("%$[Bb]", "\n")));
    scrap:SetHeight(title:GetStringHeight() + body:GetStringHeight() + 7 + 2 * MARGIN);
    -- on the side with more room
    local away = ring.radius * WorldMapButton:GetEffectiveScale() / scrap:GetEffectiveScale() + 8;     -- the map has its own scale
    scrap:ClearAllPoints();
    if find.x < 50 then
        scrap:SetPoint("LEFT", ring, "CENTER", away, 0);
    else
        scrap:SetPoint("RIGHT", ring, "CENTER", -away, 0);
    end
    scrap:Show();
end

-- --- the circles ----------------------------------------------------------------------------

local function UpdateRings()
    local continent, zone = GetCurrentMapContinent(), GetCurrentMapZone();
    local zoneName = continent and continent > 0 and zone and zone > 0 and GetCurrentMapDungeonLevel() == 0
        and (select(zone, GetMapZones(continent))) or nil;
    local wide, high = WorldMapButton:GetWidth(), WorldMapButton:GetHeight();
    local used = 0;
    for _, find in ipairs(GrizzleFinds) do
        if zoneName and find.zone == zoneName then
            used = used + 1;
            local ring = rings[used];
            if not ring then
                ring = driver:CreateTexture(nil, "ARTWORK");
                rings[used] = ring;
            end
            local width = find.width / 100 * wide;
            local small = width * (WORLDMAP_SETTINGS and WORLDMAP_SETTINGS.size or 1) < SMALL;
            ring.find, ring.radius = find, width / 2;
            ring:SetTexture(TEXTURES .. (small and "find_ring_small" or "find_ring") .. (find.quest % DRAWINGS + 1));
            ring:SetSize(width * SPAN, width * SPAN);
            ring:ClearAllPoints();
            ring:SetPoint("CENTER", WorldMapButton, "TOPLEFT", find.x / 100 * wide, -find.y / 100 * high);
            ring:Show();
        end
    end
    for i = used + 1, #rings do
        rings[i].find = nil;
        rings[i]:Hide();
    end
    Open(nil);
end

-- The circles don't take the mouse, so a click still goes to the map. Where two overlap, the one whose middle is nearer counts.
-- Under a wet or sooty page the map has no mouse, and no scrap opens.
driver:SetScript("OnUpdate", function()
    driver:SetFrameLevel(WorldMapButton:GetFrameLevel() + 3);   -- under the other marks
    local nearest, least;
    if GetMouseFocus() == WorldMapButton then
        local scale = WorldMapButton:GetEffectiveScale();
        local mouseX, mouseY = GetCursorPosition();
        mouseX, mouseY = mouseX / scale - WorldMapButton:GetLeft(), WorldMapButton:GetTop() - mouseY / scale;
        for _, ring in ipairs(rings) do
            if ring.find then
                local x = mouseX - ring.find.x / 100 * WorldMapButton:GetWidth();
                local y = mouseY - ring.find.y / 100 * WorldMapButton:GetHeight();
                local away = math.sqrt(x * x + y * y);
                if away <= ring.radius and (not least or away < least) then
                    nearest, least = ring, away;
                end
            end
        end
    end
    Open(nearest);
end);

hooksecurefunc("WorldMapFrame_Update", UpdateRings);
WorldMapFrame:HookScript("OnShow", UpdateRings);
WorldMapFrame:HookScript("OnHide", function() Open(nil); end);

local events = CreateFrame("Frame");
events:RegisterEvent("CHAT_MSG_ADDON");
events:RegisterEvent("WORLD_MAP_UPDATE");
events:SetScript("OnEvent", function(self, event, prefix, message, channel)
    if event == "CHAT_MSG_ADDON" then
        if prefix ~= PREFIX or channel ~= "WHISPER" then
            return;
        end
        if not message or message == "" then
            GrizzleFinds = {};
        else
            local quest, zone, x, y, width, name = strsplit("\t", message);
            quest = tonumber(quest);
            if zone == "+" then
                local last = GrizzleFinds[#GrizzleFinds];
                if last and last.quest == quest then
                    last.text = last.text .. (x or "");
                end
            elseif quest and name then
                table.insert(GrizzleFinds, { quest = quest, zone = zone, x = tonumber(x) or 0, y = tonumber(y) or 0,
                    width = tonumber(width) or 0, title = name, text = "" });
            end
        end
    end
    UpdateRings();
end);
