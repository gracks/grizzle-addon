-- Lodestone Dust (doc/grizzle/lodestone.md): using it puts a mark on the world map where you stand, a red point with iron
-- filings round it. The mark stays there while you walk on, for as long as the buff lasts, and its filings drift off. The
-- textures come from apps/grizzle/gen_lodestone_mark.py. A wet or sooty map covers it (wetmap.lua, soot.lua).

local DUST = 94950;                             -- the item's spell, its own buff
local MARK = 44;                                -- px, the whole texture (WIDTH in gen_lodestone_mark.py)
local STAGES = 5;                               -- lodestone_mark1.tga, ... (AGES in gen_lodestone_mark.py)
local FADE_IN, FADE_OUT = 0.25, 10;             -- s, as the map opens and at the end of the buff

-- The place, on every map that has it: "map:floor" = { x, y } (SavedVariablesPerCharacter). The buff says whether it shows.
GrizzleLodestone = GrizzleLodestone or nil;

local expires, duration;                        -- GetTime() at which the buff ends, or nil; how long it lasts in all, s
local shown = 0;                                -- s the mark has been up
local stage;                                    -- the texture it has

local driver = CreateFrame("Frame", nil, WorldMapButton);       -- runs while the map is open
local mark = driver:CreateTexture(nil, "OVERLAY");
mark:Hide();

-- The map the world map shows. The world (and the cosmos, where no one stands) has no name.
local function ShownMap()
    return (GetMapInfo() or "World") .. ":" .. (GetCurrentMapDungeonLevel() or 0);
end

-- Notes where the player is on every map that has the place: the client gives a position only on the map it shows, so this
-- turns it to each map of the continent and back. Nothing is drawn in between.
local function Pour()
    local places = {};
    local function Note()
        local x, y = GetPlayerMapPosition("player");
        if x and (x ~= 0 or y ~= 0) then
            places[ShownMap()] = { x, y };
        end
    end

    local continent, zone, floor = GetCurrentMapContinent(), GetCurrentMapZone(), GetCurrentMapDungeonLevel();
    SetMapToCurrentZone();
    Note();
    local here = GetCurrentMapContinent();
    if here > 0 then                            -- not in an instance
        for i = 0, select("#", GetMapZones(here)) do
            SetMapZoom(here, i);                -- 0: the continent
            Note();
        end
        SetMapZoom(0);                          -- the world
        Note();
    end
    if WorldMapFrame:IsShown() and here > 0 and continent >= 0 then
        SetMapZoom(continent, zone);
        if floor and floor > 0 then
            SetDungeonMapLevel(floor);
        end
    else
        SetMapToCurrentZone();
    end
    GrizzleLodestone = places;
end

local function HideMark()
    shown = 0;
    mark:Hide();
end

driver:SetScript("OnHide", HideMark);
driver:SetScript("OnUpdate", function(self, elapsed)
    local left = expires and expires - GetTime() or 0;
    local place = left > 0 and GrizzleLodestone and GrizzleLodestone[ShownMap()];
    if not place then
        HideMark();
        return;
    end

    if shown == 0 then
        self:SetFrameLevel(WorldMapButton:GetFrameLevel() + 6);     -- over the tombstone, under soot and water
    end
    shown = shown + elapsed;
    local now = math.max(1, math.min(STAGES, math.floor((1 - left / duration) * STAGES) + 1));
    if now ~= stage then
        stage = now;
        mark:SetTexture("Interface\\AddOns\\grizzle\\textures\\lodestone_mark" .. stage);
    end
    -- the small map is the big one shrunk: keep the mark's size on the screen
    local size = MARK / (WORLDMAP_SETTINGS and WORLDMAP_SETTINGS.size or 1);
    mark:SetSize(size, size);
    mark:SetPoint("CENTER", WorldMapButton, "TOPLEFT", place[1] * WorldMapButton:GetWidth(), -place[2] * WorldMapButton:GetHeight());
    mark:SetAlpha(math.min(1, shown / FADE_IN, left / FADE_OUT));
    mark:Show();
end);

local events = CreateFrame("Frame");
events:RegisterEvent("UNIT_AURA");
events:RegisterEvent("PLAYER_ENTERING_WORLD");
events:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED");
events:SetScript("OnEvent", function(self, event, unit, spell)
    if event ~= "PLAYER_ENTERING_WORLD" and unit ~= "player" then
        return;
    end
    if event == "UNIT_SPELLCAST_SUCCEEDED" then
        if spell == GetSpellInfo(DUST) then
            Pour();
        end
        return;
    end
    expires = nil;
    for i = 1, 40 do
        local name, _, _, _, _, lasts, ends, _, _, _, spellId = UnitBuff("player", i);
        if not name then
            break;
        end
        if spellId == DUST and lasts > 0 then
            expires, duration = ends, lasts;
            break;
        end
    end
end);
