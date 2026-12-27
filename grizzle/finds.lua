-- Finds on the world map (doc/grizzle/finds.md "Marks on the map"): while you look for a buried cache or a strongbox, a drawn
-- circle on the zone's map has it somewhere inside. Point at the circle, and the scrap of map or the letter opens beside it.
-- The server sends the list in addon whispers "GRZ_FIND", after login and when it changes: an empty one starts it, then for each
-- find <quest>\t<zone>\t<x>\t<y>\t<width>\t<title> (0-100 on the zone's map) and its text in pieces, <quest>\t+\t<piece>. Kept per
-- character for /reload. The circles' pictures come from apps/grizzle/gen_find_marks.py.

local PREFIX = "GRZ_FIND";
local TEXTURES = "Interface\\AddOns\\grizzle\\textures\\";
local SPAN = 1.25;                              -- the ring's texture in circle widths (SPAN in gen_find_marks.py)
local DRAWINGS = 3;                             -- find_ring1.blp, ...
local SMALL = 70;                               -- a circle narrower than this on the screen gets the heavier line
local WIDTH, MARGIN, GAP = 290, 17, 7;          -- the scrap, from its edge to the text, and between title and text

GrizzleFinds = GrizzleFinds or {};              -- list of { quest, zone, x, y, width, title, text } (SavedVariablesPerCharacter)

local driver = CreateFrame("Frame", nil, WorldMapButton);       -- runs while the map is open
driver:SetAllPoints();
local rings = {};                               -- those on the map now: ring.find, or nil
local open;                                     -- the find whose scrap is open

-- --- the scrap ------------------------------------------------------------------------------

-- The parchment of the quest log and the journal, in the border of the game's tooltips. Its four textures draw a whole window:
-- only plain parchment is used, from x 40 to 300 and from y 84 down as far as the text needs (to 390 at most, a popup of 340).
local LEFT, RIGHT, TOP, BOTTOM, SPLIT = 40, 300, 84, 390, 256;
local INSET = 4;                                -- from the border's outer edge to the parchment
local SCALE = (WIDTH - 2 * INSET) / (RIGHT - LEFT);

local scrap = CreateFrame("Frame", nil, WorldMapFrame);
scrap:SetFrameStrata("TOOLTIP");
scrap:SetClampedToScreen(true);
scrap:SetWidth(WIDTH);
scrap:SetBackdrop({ edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 16 });
scrap:Hide();

local function Paper(name, left, right, fileWidth)
    local paper = scrap:CreateTexture(nil, "BACKGROUND");       -- under the border
    paper:SetTexture("Interface\\QuestFrame\\UI-QuestDetails-" .. name);
    paper:SetWidth((right - left) * SCALE);
    paper.left, paper.right = left / fileWidth, right / fileWidth;
    return paper;
end
local topLeft, topRight = Paper("TopLeft", LEFT, SPLIT, 256), Paper("TopRight", 0, RIGHT - SPLIT, 128);
local botLeft, botRight = Paper("BotLeft", LEFT, SPLIT, 256), Paper("BotRight", 0, RIGHT - SPLIT, 128);
topLeft:SetPoint("TOPLEFT", INSET, -INSET);
topRight:SetPoint("TOPLEFT", topLeft, "TOPRIGHT");
botLeft:SetPoint("TOPLEFT", topLeft, "BOTTOMLEFT");
botRight:SetPoint("TOPLEFT", topLeft, "BOTTOMRIGHT");

local function SetHeight(height)
    scrap:SetHeight(height);
    local inside = height - 2 * INSET;
    local bottom = math.min(BOTTOM, TOP + inside / SCALE);      -- in the four textures joined; a longer text stretches them
    local stretch = inside / (bottom - TOP);
    for _, paper in ipairs({ topLeft, topRight }) do
        local to = math.min(bottom, SPLIT);
        paper:SetHeight((to - TOP) * stretch);
        paper:SetTexCoord(paper.left, paper.right, TOP / 256, to / 256);
    end
    for _, paper in ipairs({ botLeft, botRight }) do
        if bottom > SPLIT then
            paper:SetHeight((bottom - SPLIT) * stretch);
            paper:SetTexCoord(paper.left, paper.right, 0, (bottom - SPLIT) / 256);
            paper:Show();
        else
            paper:Hide();
        end
    end
end

local function Text(font)
    local text = scrap:CreateFontString(nil, "ARTWORK", font);
    text:SetWidth(WIDTH - 2 * MARGIN);
    text:SetJustifyH("LEFT");
    return text;
end
local title = Text("QuestTitleFont");
title:SetPoint("TOPLEFT", MARGIN, -MARGIN + 2);
local body = Text("QuestFont");
body:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -GAP);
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
    SetHeight(title:GetStringHeight() + body:GetStringHeight() + GAP + 2 * MARGIN);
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
