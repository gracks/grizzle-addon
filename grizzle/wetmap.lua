-- The wet map (doc/grizzle/weather.md "The wet map"): while you're Drenched, the world map is a sodden page nobody can
-- read. If it's open when you get wet, stains spread over it and the ink bleeds; opened later, it's already wet. The
-- pages come from apps/grizzle/gen_wet_maps.py. What you haven't explored bleeds like the blank map it was.

local WET_SPELL_ID = 61870;                     -- Drenched (Wet.SpellId)
local TEXTURES = "Interface\\AddOns\\grizzle\\textures\\wetmap\\";
local PLAIN = "Elwynn_base";                    -- for maps without a wet page of their own (dungeon floors)
local SOAK_TIME = 5;                            -- s for the stains to cover the map, and to dry off again
local STAINS = {                                -- where water comes through (x 0-1.5, y 0-1), and how much later than the first
    { 0.2, 0.15, 0 }, { 1.15, 0.3, 0.06 }, { 0.65, 0.75, 0.12 }, { 1.4, 0.9, 0.2 }, { 0.1, 0.85, 0.28 }, { 0.75, 0.2, 0.34 },
};
local STAIN_SPEED = 0.75;
local FRONT = 0.12;                             -- share of the time a spot takes to get wet
local FRONT_SHADE = 0.5;                        -- how much darker the edge of a stain is
local WIDTH, HEIGHT = 1002, 668;                -- WorldMapDetailFrame, before its scale
local COLUMNS, ROWS = 32, 56;                   -- tiles
local STRIPS = 4;                               -- a texture can fade only from left to right, so where a tile also changes
                                                -- from top to bottom it's cut into this many strips
local BORDER = { 8, 47 };                       -- px from the edge where the map's torn border stays dry, and where it doesn't
local EXPLORED_EDGE = 60;                       -- px over which an explored part fades into the unexplored

local function Smooth(x)
    x = math.max(0, math.min(1, x));
    return x * x * (3 - 2 * x);
end

-- --- when each spot gets wet ----------------------------------------------------------------

local function Random(seed)
    return (math.sin(seed * 127.1 + 3.7) * 43758.5453) % 1;
end

local function Noise(x, y, seed)
    local i, j = math.floor(x), math.floor(y);
    local f, g = Smooth(x - i), Smooth(y - j);
    local function At(a, b)
        return Random(a * 17 + b * 131 + seed);
    end
    return (At(i, j) * (1 - f) + At(i + 1, j) * f) * (1 - g) + (At(i, j + 1) * (1 - f) + At(i + 1, j + 1) * f) * g;
end

-- the corners of the tiles, row by row
local points = {};

local function MakePoints()
    local first, last = math.huge, -math.huge;
    for row = 0, ROWS do
        for column = 0, COLUMNS do
            local x, y = column / COLUMNS * 1.5, row / ROWS;
            local starts = math.huge;
            for _, stain in ipairs(STAINS) do
                starts = math.min(starts, stain[3] + math.sqrt((x - stain[1]) ^ 2 + (y - stain[2]) ^ 2) / STAIN_SPEED);
            end
            starts = starts + (Noise(x * 4, y * 4, 3) * 0.6 + Noise(x * 9, y * 9, 53) * 0.4 - 0.5) * 0.35;
            first, last = math.min(first, starts), math.max(last, starts);
            local px, py = column / COLUMNS * WIDTH, y * HEIGHT;
            local edge = math.min(px, WIDTH - px, py, HEIGHT - py);
            table.insert(points, { x = px, y = py, starts = starts, wet = 0, shade = 1, explored = 1,
                inside = Smooth((edge - BORDER[1]) / (BORDER[2] - BORDER[1])) });
        end
    end
    for _, point in ipairs(points) do
        point.starts = (point.starts - first) / (last - first) * (1 - FRONT);
    end
end

-- --- the page ---------------------------------------------------------------------------------

local driver = CreateFrame("Frame", nil, WorldMapDetailFrame);  -- runs while the map is open
local sheet = CreateFrame("Frame", nil, driver);                -- the wet page, over everything drawn on the map
sheet:SetAllPoints(WorldMapDetailFrame);
sheet:Hide();
local tiles = {};                               -- { 4 corners, whole = a piece, strips = pieces }, the last two while in use
local spare = {};                               -- pieces to use again. A piece: { under, over }, two textures in one place
local underPage, overPage;                      -- the pages they show; see SetPage

local function MakeTiles()
    MakePoints();
    for row = 1, ROWS do
        for column = 1, COLUMNS do
            local corner = (row - 1) * (COLUMNS + 1) + column;
            table.insert(tiles, { column = column, row = row, points[corner], points[corner + 1],
                points[corner + COLUMNS + 1], points[corner + COLUMNS + 2] });
        end
    end
end

-- a piece for part `part` of `parts` of a tile, counted from its top
local function TakePiece(tile, part, parts)
    local piece = table.remove(spare)
        or { under = sheet:CreateTexture(nil, "BACKGROUND"), over = sheet:CreateTexture(nil, "ARTWORK") };
    local left, right = (tile.column - 1) / COLUMNS, tile.column / COLUMNS;
    local top, bottom = (tile.row - 1 + (part - 1) / parts) / ROWS, (tile.row - 1 + part / parts) / ROWS;
    for name, texture in pairs(piece) do
        local page = name == "under" and underPage or overPage;
        if page then
            texture:SetTexture(TEXTURES .. page);
        end
        texture:SetTexCoord(left, right, top, bottom);
        texture:SetSize(WIDTH / COLUMNS, HEIGHT / ROWS / parts);
        texture:ClearAllPoints();
        texture:SetPoint("TOPLEFT", left * WIDTH, -top * HEIGHT);
    end
    return piece;
end

local function GiveBack(piece)
    piece.under:Hide();
    piece.over:Hide();
    table.insert(spare, piece);
end

local function GiveBackAll(tile)
    if tile.whole then
        GiveBack(tile.whole);
        tile.whole = nil;
    end
    if tile.strips then
        for _, piece in ipairs(tile.strips) do
            GiveBack(piece);
        end
        tile.strips = nil;
    end
end

-- Under is the unexplored page, or the only one; over it the explored page, as far as you've explored
local pageKey;

local function SetPage()
    local map = GetMapInfo();
    local floor = GetCurrentMapDungeonLevel() - (DungeonUsesTerrainMap() and 1 or 0);
    if not map then
        map = GetCurrentMapContinent() == WORLDMAP_COSMIC_ID and "Cosmic" or "World";
    end
    local overlays = GetNumMapOverlays();
    local key = map .. ":" .. floor .. ":" .. overlays;
    if key == pageKey then
        return false;
    end
    pageKey = key;

    underPage, overPage = map, nil;
    if floor > 0 or GrizzleWetMaps[map] == nil then
        underPage = PLAIN;
    elseif GrizzleWetMaps[map] then
        underPage, overPage = map .. "_base", overlays > 0 and map or nil;
    end
    for _, point in ipairs(points) do
        local hidden = 1;
        for i = 1, overPage and overlays or 0 do
            local name, width, height, left, top = GetMapOverlayInfo(i);
            if name and name ~= "" then
                hidden = hidden * (1 - Smooth(math.min(point.x - left, left + width - point.x) / EXPLORED_EDGE)
                    * Smooth(math.min(point.y - top, top + height - point.y) / EXPLORED_EDGE));
            end
        end
        point.explored = hidden < 0.02 and 1 or hidden > 0.98 and 0 or 1 - hidden;  -- even parts need no strips
    end
    for _, tile in ipairs(tiles) do
        GiveBackAll(tile);                      -- pieces take their page when they're taken
    end
    return true;
end

local function Shade(texture, left, right, leftAlpha, rightAlpha)
    if leftAlpha == 0 and rightAlpha == 0 then
        texture:Hide();
        return;
    end
    texture:SetGradientAlpha("HORIZONTAL", left, left, left, leftAlpha, right, right, right, rightAlpha);
    texture:Show();
end

local function Same(a, b)
    return a.wet == b.wet and a.shade == b.shade and (a.explored == b.explored or not overPage);
end

local function ShadePiece(piece, tile, down)
    local a, b, c, d = tile[1], tile[2], tile[3], tile[4];
    local up = 1 - down;
    local leftShade, rightShade = a.shade * up + c.shade * down, b.shade * up + d.shade * down;
    local leftWet, rightWet = a.wet * up + c.wet * down, b.wet * up + d.wet * down;
    Shade(piece.under, leftShade, rightShade, leftWet, rightWet);
    if overPage then
        Shade(piece.over, leftShade, rightShade, leftWet * (a.explored * up + c.explored * down),
            rightWet * (b.explored * up + d.explored * down));
    end
end

-- soaked: 0 dry, 1 wet all over
local function Draw(soaked, all)
    for _, point in ipairs(points) do
        local share = math.max(0, math.min(1, (soaked - point.starts) / FRONT));
        local wet = Smooth(share) * point.inside;
        point.changed = all or share ~= point.share;
        if point.changed then
            point.share, point.wet, point.shade = share, wet, 1 - FRONT_SHADE * math.sin(math.pi * share);
        end
    end
    for _, tile in ipairs(tiles) do
        local a, b, c, d = tile[1], tile[2], tile[3], tile[4];
        if a.changed or b.changed or c.changed or d.changed then
            if a.wet + b.wet + c.wet + d.wet == 0 then
                GiveBackAll(tile);
            elseif Same(a, c) and Same(b, d) then
                if not tile.whole then
                    GiveBackAll(tile);
                    tile.whole = TakePiece(tile, 1, 1);
                end
                ShadePiece(tile.whole, tile, 0);
            else
                if not tile.strips then
                    GiveBackAll(tile);
                    tile.strips = {};
                    for i = 1, STRIPS do
                        tile.strips[i] = TakePiece(tile, i, STRIPS);
                    end
                end
                for i, piece in ipairs(tile.strips) do
                    ShadePiece(piece, tile, (i - 0.5) / STRIPS);
                end
            end
        end
    end
end

-- --- getting wet and drying -------------------------------------------------------------------

local isWet = false;
local soaked, drawn = 0, 0;

function GrizzleMapIsWet()                      -- soot.lua: a wet map takes no soot
    return isWet;
end

driver:SetScript("OnShow", function()
    soaked = isWet and 1 or 0;                  -- opened wet, or dried in your pack
end);

driver:SetScript("OnUpdate", function(self, elapsed)
    if isWet then
        soaked = math.min(1, soaked + elapsed / SOAK_TIME);
    else
        soaked = math.max(0, soaked - elapsed / SOAK_TIME);
    end
    if soaked == 0 then
        if drawn ~= 0 then
            drawn = 0;
            sheet:Hide();
            WorldMapFrameAreaFrame:SetAlpha(1);
        end
        return;
    end
    if #tiles == 0 then
        MakeTiles();
    end
    local newPage = SetPage();
    if newPage or soaked ~= drawn then
        Draw(soaked, newPage or drawn == 0);
        drawn = soaked;
    end
    -- over the quest areas and icons, which sit up to WORLDMAP_POI_FRAMELEVEL + 1
    if sheet:GetFrameLevel() ~= WORLDMAP_POI_FRAMELEVEL + 50 then
        sheet:SetFrameLevel(WORLDMAP_POI_FRAMELEVEL + 50);
    end
    -- the name of the place you point at hangs partly over the dry border
    WorldMapFrameAreaFrame:SetAlpha(math.max(0, 1 - 2 * soaked));
    -- nothing under it answers the mouse once half the map is gone
    local block = soaked > 0.5;
    if block ~= self.blocks then
        self.blocks = block;
        sheet:EnableMouse(block);
        if block then
            WorldMapTooltip:Hide();
        end
    end
    sheet:Show();
end);

local function IsDrenched()
    for _, aura in ipairs({ UnitDebuff, UnitBuff }) do
        for i = 1, 40 do
            local name, _, _, _, _, _, _, _, _, _, spellId = aura("player", i);
            if not name then
                break;
            end
            if spellId == WET_SPELL_ID then
                return true;
            end
        end
    end
    return false;
end

local events = CreateFrame("Frame");
events:RegisterEvent("UNIT_AURA");
events:RegisterEvent("PLAYER_ENTERING_WORLD");
events:SetScript("OnEvent", function(self, event, unit)
    if event ~= "UNIT_AURA" or unit == "player" then
        isWet = IsDrenched();
        if isWet then
            GrizzleWashSoot();
        end
    end
end);
