-- Lodestone Dust (doc/grizzle/lodestone.md): while you have its buff, iron filings on the world map gather at the place
-- where you stand, round a red point that marks it exactly. They lie scattered when the map opens, creep together, follow
-- you, and drift apart as the buff ends.
-- Works on any map you turn to that your place is on. The textures come from apps/grizzle/gen_lodestone_filings.py. A wet
-- or sooty map covers the filings (wetmap.lua, soot.lua).

local DUST = 94950;                             -- the item's spell, its own buff
local TEXTURES = "Interface\\AddOns\\grizzle\\textures\\";
local RINGS = { { 7, 5.5 }, { 9, 9 } };         -- filings and px from your place
local UNEVEN = 0.6;                             -- px a filing may lie nearer or farther than its ring
local FILING, GLOW, POINT = 5.5, 30, 3;         -- px
local POINT_AFTER, POINT_FADE = 0.8, 0.5;       -- s after the filings scatter that the point starts to show, and takes
local SCATTER = 170;                            -- px, how far off the filings can lie before they gather
local GATHER = { 2.5, 6 };                      -- how fast a filing comes in, slowest and fastest (share of the way per s)
local FADE = 5;                                 -- s at the end in which they drift apart
local TURNS = 8;                                -- directions in the texture

local expires;                                  -- GetTime() at which the buff ends, or nil

local driver = CreateFrame("Frame", nil, WorldMapButton);       -- runs while the map is open
local dust = CreateFrame("Frame", nil, driver);
dust:SetAllPoints(WorldMapButton);
dust:Hide();

local glow = dust:CreateTexture(nil, "ARTWORK");
glow:SetTexture(TEXTURES .. "lodestone_glow");
glow:SetAlpha(0.8);

local point = dust:CreateTexture(nil, "OVERLAY");
point:SetTexture(TEXTURES .. "lodestone_point");

local filings = {};
for _, ring in ipairs(RINGS) do
    for i = 1, ring[1] do
        local angle = (i + math.random() * 0.25) / ring[1] * 2 * math.pi;
        local away = ring[2] + (math.random() * 2 - 1) * UNEVEN;
        local texture = dust:CreateTexture(nil, "OVERLAY");
        texture:SetTexture(TEXTURES .. "lodestone_filings");
        local turn = math.floor(angle / math.pi * TURNS + 0.5) % TURNS;     -- it points away from the middle
        texture:SetTexCoord(turn / TURNS, (turn + 1) / TURNS, 0, 1);
        table.insert(filings, { texture = texture, x = math.cos(angle) * away, y = math.sin(angle) * away,
            speed = GATHER[1] + math.random() * (GATHER[2] - GATHER[1]) });
    end
end

local shownMap;                                 -- the map the filings lie on
local gathering = 0;                            -- s since they lay scattered on it

local function Scatter(x, y)
    for _, f in ipairs(filings) do
        local angle, away = math.random() * 2 * math.pi, SCATTER * math.sqrt(math.random());
        f.atX, f.atY = x + math.cos(angle) * away, y + math.sin(angle) * away;
    end
end

driver:SetScript("OnHide", function()
    shownMap = nil;
    dust:Hide();
end);

driver:SetScript("OnUpdate", function(self, elapsed)
    local left = expires and expires - GetTime() or 0;
    local x, y = GetPlayerMapPosition("player");
    if left <= 0 or not x or (x == 0 and y == 0) then
        shownMap = nil;
        dust:Hide();
        return;
    end

    -- the small map is the big one shrunk: keep the filings' size on the screen
    local size = 1 / (WORLDMAP_SETTINGS and WORLDMAP_SETTINGS.size or 1);
    x, y = x * WorldMapButton:GetWidth(), -y * WorldMapButton:GetHeight();
    local map = GetCurrentMapContinent() .. ":" .. GetCurrentMapZone() .. ":" .. GetCurrentMapDungeonLevel() .. ":" .. size;
    if map ~= shownMap then
        shownMap = map;
        dust:SetFrameLevel(WorldMapButton:GetFrameLevel() + 6);     -- over the tombstone, under soot and water
        gathering = 0;
        glow:SetSize(GLOW * size, GLOW * size);
        point:SetSize(POINT * size, POINT * size);
        for _, f in ipairs(filings) do
            f.texture:SetSize(FILING * size, FILING * size);
        end
        Scatter(x, y);
        dust:Show();
    end

    local ending = math.min(1, left / FADE);
    local apart = size * (1 + 3 * (1 - ending));
    dust:SetAlpha(ending);
    glow:SetPoint("CENTER", dust, "TOPLEFT", x, y);
    gathering = gathering + elapsed;
    point:SetPoint("CENTER", dust, "TOPLEFT", x, y);
    point:SetAlpha(math.max(0, math.min(1, (gathering - POINT_AFTER) / POINT_FADE)));
    for _, f in ipairs(filings) do
        local step = 1 - math.exp(-f.speed * elapsed);
        f.atX = f.atX + (x + f.x * apart - f.atX) * step;
        f.atY = f.atY + (y + f.y * apart - f.atY) * step;
        f.texture:SetPoint("CENTER", dust, "TOPLEFT", f.atX, f.atY);
    end
end);

local events = CreateFrame("Frame");
events:RegisterEvent("UNIT_AURA");
events:RegisterEvent("PLAYER_ENTERING_WORLD");
events:SetScript("OnEvent", function(self, event, unit)
    if event == "UNIT_AURA" and unit ~= "player" then
        return;
    end
    expires = nil;
    for i = 1, 40 do
        local name, _, _, _, _, _, ends, _, _, _, spellId = UnitBuff("player", i);
        if not name then
            break;
        end
        if spellId == DUST then
            expires = ends;
            break;
        end
    end
end);
