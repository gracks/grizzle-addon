-- Lodestone Dust (doc/grizzle/lodestone.md): while you have its buff, the world map marks the place where you stand: a red
-- point with iron filings round it. It follows you, on any map your place is on, and fades as the buff ends. The texture
-- comes from apps/grizzle/gen_lodestone_mark.py. A wet or sooty map covers it (wetmap.lua, soot.lua).

local DUST = 94950;                             -- the item's spell, its own buff
local MARK = 19;                                -- px, the whole texture (WIDTH in gen_lodestone_mark.py)
local FADE_IN, FADE_OUT = 0.25, 5;              -- s, as the map opens and at the end of the buff

local expires;                                  -- GetTime() at which the buff ends, or nil
local shown = 0;                                -- s the mark has been up

local driver = CreateFrame("Frame", nil, WorldMapButton);       -- runs while the map is open
local mark = driver:CreateTexture(nil, "OVERLAY");
mark:SetTexture("Interface\\AddOns\\grizzle\\textures\\lodestone_mark");
mark:Hide();

local function HideMark()
    shown = 0;
    mark:Hide();
end

driver:SetScript("OnHide", HideMark);
driver:SetScript("OnUpdate", function(self, elapsed)
    local left = expires and expires - GetTime() or 0;
    local x, y = GetPlayerMapPosition("player");
    if left <= 0 or not x or (x == 0 and y == 0) then
        HideMark();
        return;
    end

    if shown == 0 then
        self:SetFrameLevel(WorldMapButton:GetFrameLevel() + 6);     -- over the tombstone, under soot and water
    end
    shown = shown + elapsed;
    -- the small map is the big one shrunk: keep the mark's size on the screen
    local size = MARK / (WORLDMAP_SETTINGS and WORLDMAP_SETTINGS.size or 1);
    mark:SetSize(size, size);
    mark:SetPoint("CENTER", WorldMapButton, "TOPLEFT", x * WorldMapButton:GetWidth(), -y * WorldMapButton:GetHeight());
    mark:SetAlpha(math.min(1, shown / FADE_IN, left / FADE_OUT));
    mark:Show();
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
