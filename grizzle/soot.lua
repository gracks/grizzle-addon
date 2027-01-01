-- The sooty map (doc/grizzle/weather.md "The sooty map"): an enemy's fire that hits you hard, or a campfire you step
-- on, covers your world map in soot.
-- It lasts 2 minutes from the last such hit, or until you get Drenched. Smoke drifts over it at first. The textures come from
-- apps/grizzle/gen_soot.py. Like the wet map, it's only for show: the server knows nothing of it.

local HARD_HIT = 0.10;                          -- share of your health a fire hit must take
local FIRE = 0x4;                               -- damage school mask
local TEXTURES = "Interface\\AddOns\\grizzle\\textures\\";
local WIDTH, HEIGHT = 1002, 668;                -- WorldMapDetailFrame, before its scale
local COLUMNS, ROWS = 32, 56;                   -- tiles
local STRIPS = 4;                               -- see wetmap.lua: a texture fades only from left to right
local SPREAD_TIME = 2;                          -- s for the soot to cover an open map
local SPOTS = { { 0.45, 0.6 }, { 1.12, 0.2 }, { 0.93, 0.85 } };     -- where it starts (x 0-1.5, y 0-1)
local FRONT = 0.35;                             -- share of the spreading a spot takes to go black
local DURATION = 120;                           -- s until the map is clean
local CLEAR_TIME = 10;                          -- the last s of them, in which the soot draws back to where it started
local WASH_TIME = 5;                            -- s to wash off an open map; the wet map spreads as long (SOAK_TIME)
local SMOKE_TIME, SMOKE_FADE = 14, 6;           -- s of thick smoke after the hit, and s it takes to thin
local THICK_SMOKE, THIN_SMOKE = 0.8, 0.25;
-- the smoke's two layers: share of the texture's width across the map, widths it drifts per s, top and bottom of the texture
local SMOKE = { { 0.5, 0.012, 0, 1 }, { 0.34, -0.008, 0.15, 0.85 } };

local function Smooth(x)
    x = math.max(0, math.min(1, x));
    return x * x * (3 - 2 * x);
end

-- --- the soot ---------------------------------------------------------------------------------

local driver = CreateFrame("Frame", nil, WorldMapDetailFrame);  -- runs while the map is open
local sheet = CreateFrame("Frame", nil, driver);
sheet:SetAllPoints(WorldMapDetailFrame);
sheet:Hide();

local points = {};                              -- the corners of the tiles, row by row: soot 0-1, starts 0-1
local tiles = {};                               -- { 4 corners, whole = texture, strips = textures }, the last two while in use
local spare = {};                               -- textures to use again

local function MakeTiles()
    local last = 0;
    for row = 0, ROWS do
        for column = 0, COLUMNS do
            local x, y = column / COLUMNS * 1.5, row / ROWS;
            local starts = math.huge;
            for _, spot in ipairs(SPOTS) do
                starts = math.min(starts, math.sqrt((x - spot[1]) ^ 2 + (y - spot[2]) ^ 2));
            end
            last = math.max(last, starts);
            table.insert(points, { x = x, y = y, starts = starts, soot = 0, shown = 0 });
        end
    end
    for _, point in ipairs(points) do
        point.starts = point.starts / last * (1 - FRONT);
    end
    for row = 1, ROWS do
        for column = 1, COLUMNS do
            local corner = (row - 1) * (COLUMNS + 1) + column;
            table.insert(tiles, { column = column, row = row, points[corner], points[corner + 1],
                points[corner + COLUMNS + 1], points[corner + COLUMNS + 2] });
        end
    end
end

-- a texture for part `part` of `parts` of a tile, counted from its top
local function Take(tile, part, parts)
    local texture = table.remove(spare);
    if not texture then
        texture = sheet:CreateTexture(nil, "BACKGROUND");
        texture:SetTexture(TEXTURES .. "map_soot");
    end
    local left, top = (tile.column - 1) / COLUMNS, (tile.row - 1 + (part - 1) / parts) / ROWS;
    texture:SetTexCoord(left, tile.column / COLUMNS, top, (tile.row - 1 + part / parts) / ROWS);
    texture:SetSize(WIDTH / COLUMNS, HEIGHT / ROWS / parts);
    texture:ClearAllPoints();
    texture:SetPoint("TOPLEFT", left * WIDTH, -top * HEIGHT);
    texture:Show();
    return texture;
end

local function GiveBack(tile)
    if tile.whole then
        tile.whole:Hide();
        table.insert(spare, tile.whole);
        tile.whole = nil;
    end
    if tile.strips then
        for _, strip in ipairs(tile.strips) do
            strip:Hide();
            table.insert(spare, strip);
        end
        tile.strips = nil;
    end
end

local function Draw()
    for _, point in ipairs(points) do
        point.changed = point.soot ~= point.shown;
        point.shown = point.soot;
        point.alpha = Smooth(point.soot);
    end
    for _, tile in ipairs(tiles) do
        local a, b, c, d = tile[1], tile[2], tile[3], tile[4];
        if a.changed or b.changed or c.changed or d.changed then
            if a.alpha + b.alpha + c.alpha + d.alpha == 0 then
                GiveBack(tile);
            elseif a.alpha == c.alpha and b.alpha == d.alpha then
                if not tile.whole then
                    GiveBack(tile);
                    tile.whole = Take(tile, 1, 1);
                end
                tile.whole:SetGradientAlpha("HORIZONTAL", 1, 1, 1, a.alpha, 1, 1, 1, b.alpha);
            else
                if not tile.strips then
                    GiveBack(tile);
                    tile.strips = {};
                    for i = 1, STRIPS do
                        tile.strips[i] = Take(tile, i, STRIPS);
                    end
                end
                for i, strip in ipairs(tile.strips) do
                    local down = (i - 0.5) / STRIPS;
                    strip:SetGradientAlpha("HORIZONTAL", 1, 1, 1, a.alpha * (1 - down) + c.alpha * down,
                        1, 1, 1, b.alpha * (1 - down) + d.alpha * down);
                end
            end
        end
    end
end

-- --- the smoke --------------------------------------------------------------------------------

-- It thins as the soot draws back. Each layer is two pieces, since the texture's end comes by.
local function MakeSmoke()
    for _, layer in ipairs(SMOKE) do
        for i = 1, 2 do
            local piece = sheet:CreateTexture(nil, "ARTWORK");
            piece:SetTexture(TEXTURES .. "map_smoke");
            piece:SetHeight(HEIGHT);
            table.insert(layer, piece);
        end
    end
end

local function DrawSmoke(strength)
    for _, layer in ipairs(SMOKE) do
        local share, drift, top, bottom, first, second = unpack(layer);
        local from = (GetTime() * drift) % 1;
        local split = math.min(1, (1 - from) / share);          -- how far across the map the texture ends
        first:SetTexCoord(from, from + split * share, top, bottom);
        first:SetWidth(math.max(0.01, split * WIDTH));
        first:SetPoint("TOPLEFT", 0, 0);
        first:SetAlpha(strength);
        if split < 1 then
            second:SetTexCoord(0, (1 - split) * share, top, bottom);
            second:SetWidth(math.max(0.01, (1 - split) * WIDTH));
            second:SetPoint("TOPLEFT", split * WIDTH, 0);
            second:SetAlpha(strength);
            second:Show();
        else
            second:Hide();
        end
    end
end

-- --- the debuff --------------------------------------------------------------------------------

-- The server knows nothing of the soot, so this icon is only drawn to look like a debuff, after your real ones.
local debuff = CreateFrame("Button", "GrizzleSootDebuff", BuffFrame, "DebuffButtonTemplate");
debuff:Hide();
debuff.symbol:Hide();
GrizzleSootDebuffIcon:SetTexture("Interface\\Icons\\INV_Misc_Map08");
GrizzleSootDebuffBorder:SetVertexColor(DebuffTypeColor["none"].r, DebuffTypeColor["none"].g, DebuffTypeColor["none"].b);
local smudge = debuff:CreateTexture(nil, "ARTWORK");
smudge:SetTexture(TEXTURES .. "soot_icon");
smudge:SetAllPoints();

debuff:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT");
    GameTooltip:SetText("Sooty Map");
    GameTooltip:AddLine("Fire has covered your world map in soot.", 1, 1, 1, true);
    local time = math.max(1, math.ceil(self.timeLeft or 0));        -- as the stock tooltips count
    GameTooltip:AddLine(time < 60 and SPELL_TIME_REMAINING_SEC:format(time) or SPELL_TIME_REMAINING_MIN:format(math.ceil(time / 60)));
    GameTooltip:Show();
end);
debuff:SetScript("OnLeave", function()
    GameTooltip:Hide();
end);

-- the same places as DebuffButton_UpdateAnchors (BuffFrame.lua), which finds its buttons by name
local function PlaceDebuff()
    if not debuff:IsShown() then
        return;
    end
    local index = DEBUFF_ACTUAL_DISPLAY + 1;
    debuff:ClearAllPoints();
    if index == 1 then
        local buffs = BUFF_ACTUAL_DISPLAY + BuffFrame.numEnchants - GrizzleFoldedBuffs();    -- campbuffs.lua
        if BuffFrame.numConsolidated > 0 then
            buffs = buffs - BuffFrame.numConsolidated + 1;
        end
        local rows, height = math.ceil(buffs / BUFFS_PER_ROW), TempEnchant1:GetHeight();
        local down = rows < 2 and 2 * BUFF_ROW_SPACING + height or rows * (BUFF_ROW_SPACING + height);
        debuff:SetPoint("TOPRIGHT", ConsolidatedBuffs, "BOTTOMRIGHT", 0, -down);
    elseif index % BUFFS_PER_ROW == 1 then
        debuff:SetPoint("TOP", _G["DebuffButton" .. index - BUFFS_PER_ROW], "BOTTOM", 0, -BUFF_ROW_SPACING);
    else
        debuff:SetPoint("RIGHT", _G["DebuffButton" .. index - 1], "LEFT", -5, 0);
    end
end

hooksecurefunc("BuffFrame_Update", PlaceDebuff);

-- --- getting sooty and clean ------------------------------------------------------------------

local sooty = false;
local hitAt = 0;                                -- when the fire hit
local spread;                                   -- 0-1 while it spreads over an open map, else nil
local washing;                                  -- 1-0 while it washes off, else nil
local drawn;                                    -- the share of the soot on the map now: 1 for all of it

local function Clean()
    sooty, spread, washing = false, nil, nil;
    for _, point in ipairs(points) do
        point.soot = 0;
    end
    Draw();
    sheet:Hide();
    debuff:Hide();
    WorldMapFrameAreaFrame:SetAlpha(1);
end

-- all of the soot at 1; below that it has drawn back toward the spots where it starts
local function Cover(share)
    if share == drawn then
        return;
    end
    drawn = share;
    for _, point in ipairs(points) do
        point.soot = math.max(0, math.min(1, (share - point.starts) / FRONT));
    end
    Draw();
end

-- A new hit on a sooty map starts the time again, and soot that was drawing back spreads again from where it is.
local function Blacken()
    if washing or GrizzleMapIsWet() then
        return;
    end
    if #tiles == 0 then
        MakeTiles();
        MakeSmoke();
    end
    spread = driver:IsVisible() and (sooty and drawn or 0) or nil;
    sooty, hitAt, drawn = true, GetTime(), nil;
    Cover(spread or 1);
    debuff.timeLeft = DURATION;
    debuff:Show();
    PlaceDebuff();
end

function GrizzleWashSoot()                      -- wetmap.lua, while you're Drenched
    if not sooty then
        return;
    elseif driver:IsVisible() then
        washing = washing or 1;
    else
        Clean();
    end
end

driver:SetScript("OnShow", function()
    if not sooty then
        return;
    end
    if washing then                             -- closed while it washed off
        Clean();
    elseif spread then
        spread = 1;
    end
end);

driver:SetScript("OnUpdate", function(self, elapsed)
    if not sooty then
        return;
    end
    if washing then
        washing = washing - elapsed / WASH_TIME;
        if washing <= 0 then
            Clean();
            return;
        end
    end
    if spread then
        spread = spread + elapsed / SPREAD_TIME;
        spread = spread < 1 and spread or nil;
    end
    local share = math.max(0, math.min(1, spread or 1, (hitAt + DURATION - GetTime()) / CLEAR_TIME));
    Cover(share);

    -- under the wet page, over the quest areas and icons
    if sheet:GetFrameLevel() ~= WORLDMAP_POI_FRAMELEVEL + 40 then
        sheet:SetFrameLevel(WORLDMAP_POI_FRAMELEVEL + 40);
    end
    if not sheet:IsShown() then
        sheet:EnableMouse(true);                -- nothing under the soot answers the mouse
        sheet:Show();
        WorldMapTooltip:Hide();
    end
    sheet:SetAlpha(washing or 1);
    local thick = 1 - Smooth((GetTime() - hitAt - SMOKE_TIME) / SMOKE_FADE);
    DrawSmoke((THIN_SMOKE + (THICK_SMOKE - THIN_SMOKE) * thick) * share);
    WorldMapFrameAreaFrame:SetAlpha(0);         -- the name of the place you point at
end);

-- counts the time also while the map is closed
CreateFrame("Frame"):SetScript("OnUpdate", function()
    if not sooty then
        return;
    end
    debuff.timeLeft = hitAt + DURATION - GetTime();
    if debuff.timeLeft <= 0 then
        Clean();
        return;
    end
    AuraButton_UpdateDuration(debuff, debuff.timeLeft);
    if GameTooltip:IsOwned(debuff) then
        debuff:GetScript("OnEnter")(debuff);
    end
end);

-- For testing, without a fire: /run GrizzleTestSoot()
GrizzleTestSoot = Blacken;

-- a hard hit by an enemy's fire: a spell, shot or blow. Burns that tick and lava don't count.
local HITS = { SPELL_DAMAGE = 12, RANGE_DAMAGE = 12, SWING_DAMAGE = 9 };    -- where the amount is; the school is 2 after it

-- A campfire's burn counts however small. It burns you again and again while you stand in it: only the first one counts,
-- so the map can get clean there.
local STEPPED_OUT = 10;                         -- s without a burn before a campfire counts again
local burnedAt = -STEPPED_OUT;

local function Burned()
    if GetTime() - burnedAt >= STEPPED_OUT then
        Blacken();
    end
    burnedAt = GetTime();
end

local events = CreateFrame("Frame");
events:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED");
events:SetScript("OnEvent", function(self, _, ...)
    local _, event, source, _, sourceFlags, target = ...;
    if event == "ENVIRONMENTAL_DAMAGE" and target == UnitGUID("player") and select(9, ...) == "FIRE" then
        Burned();
        return;
    end
    local at = HITS[event];
    if not at or target ~= UnitGUID("player") or source == target
        or bit.band(sourceFlags, COMBATLOG_OBJECT_REACTION_FRIENDLY) > 0 then
        return;
    end
    local amount, _, school = select(at, ...);
    if bit.band(school or 0, FIRE) > 0 and amount >= UnitHealthMax("player") * HARD_HIT then
        Blacken();
    end
end);
