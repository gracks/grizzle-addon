-- Lodestone Dust (doc/grizzle/lodestone.md): while you have its buff, the world map marks the place where you stand with an
-- arrow that points where you face and crumbles into filings as the buff runs out. Its gem is the exact place. It follows
-- you, on any map your place is on. The textures come from apps/grizzle/gen_lodestone_mark.py. A wet or sooty map covers
-- it (wetmap.lua, soot.lua).

local DUST = 94950;                             -- the item's spell, its own buff
local MARK = 40;                                -- px, the whole texture (WIDTH in gen_lodestone_mark.py)
local STAGES = 5;                               -- lodestone_mark1.tga, ... (CRUMBLED in gen_lodestone_mark.py)
local FADE_IN, FADE_OUT = 0.25, 5;              -- s, as the map opens and at the end of the buff

local expires, duration;                        -- GetTime() at which the buff ends, or nil; how long it lasts in all, s
local shown = 0;                                -- s the mark has been up
local stage;                                    -- the texture it has

local driver = CreateFrame("Frame", nil, WorldMapButton);       -- runs while the map is open
local mark = driver:CreateTexture(nil, "OVERLAY");
mark:Hide();

local function HideMark()
    shown = 0;
    mark:Hide();
end

-- Turns the mark counter-clockwise. The client can't turn a texture, so its corners' texture coordinates are turned; what's
-- in the texture stays inside a circle, so the corners never cut it.
local function Turn(angle)
    local cos, sin = math.cos(angle) / 2, math.sin(angle) / 2;
    mark:SetTexCoord(0.5 - cos + sin, 0.5 - cos - sin, 0.5 - cos - sin, 0.5 + cos - sin,
        0.5 + cos + sin, 0.5 - cos + sin, 0.5 + cos - sin, 0.5 + cos + sin);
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
    local now = math.max(1, math.min(STAGES, math.floor((1 - left / duration) * STAGES) + 1));
    if now ~= stage then
        stage = now;
        mark:SetTexture("Interface\\AddOns\\grizzle\\textures\\lodestone_mark" .. stage);
    end
    Turn(GetPlayerFacing() or 0);               -- radians, 0 = north, counter-clockwise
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
