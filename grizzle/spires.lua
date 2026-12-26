-- Grizzle Mage spires (doc/grizzle/spires.md): a mark on the world map at each ring of runestones the character has found, on
-- the zone's map and on the continent's. The server sends the list in addon whispers "GRZ_SPIRE", after login and when it
-- changes: an empty one starts it, then one for each ring, <zone>\t<x>\t<y>\t<continent>\t<x>\t<y>\t<place> (x, y 0-100).
-- Kept per character for /reload. The textures come from apps/grizzle/gen_spire_pins.py:
-- one drawn like the map for a zone's, and one that stands out for a continent's, which is busier.

local PREFIX = "GRZ_SPIRE";
local ZONE_SIZE, CONTINENT_SIZE = 26, 22;
local ZONE_TEXTURE = "Interface\\AddOns\\grizzle\\textures\\spire_pin_zone";
local CONTINENT_TEXTURE = "Interface\\AddOns\\grizzle\\textures\\spire_pin_continent";
local R, G, B = 0.80, 0.68, 1.0;

GrizzleSpires = GrizzleSpires or {};          -- list of { zone, x, y, continent, cx, cy, place } (SavedVariablesPerCharacter)

local pins = {};

local function Pin(i)
    if not pins[i] then
        local pin = CreateFrame("Frame", "GrizzleSpirePin" .. i, WorldMapButton);
        pin:SetFrameLevel(WorldMapButton:GetFrameLevel() + 4);
        pin:EnableMouse(true);
        pin.texture = pin:CreateTexture(nil, "OVERLAY");
        pin.texture:SetAllPoints();
        pin:SetScript("OnEnter", function(self)
            WorldMapTooltip:SetOwner(self, "ANCHOR_RIGHT");
            WorldMapTooltip:SetText("Runestone Circle", R, G, B);
            WorldMapTooltip:AddLine(self.place, 1, 1, 1);
            WorldMapTooltip:Show();
        end);
        pin:SetScript("OnLeave", function() WorldMapTooltip:Hide(); end);
        pins[i] = pin;
    end
    return pins[i];
end

local function UpdatePins()
    local continent, zone = GetCurrentMapContinent(), GetCurrentMapZone();
    local zoneName = zone and zone > 0 and (select(zone, GetMapZones(continent))) or nil;
    local used = 0;
    for _, ring in ipairs(GrizzleSpires) do
        local x, y, size;
        if zoneName then
            if ring.zone == zoneName then
                x, y, size = ring.x, ring.y, ZONE_SIZE;
            end
        elseif zone == 0 and ring.continent == continent then
            x, y, size = ring.cx, ring.cy, CONTINENT_SIZE;
        end
        if x then
            used = used + 1;
            local pin = Pin(used);
            pin.place = ring.place;
            pin.texture:SetTexture(zoneName and ZONE_TEXTURE or CONTINENT_TEXTURE);
            pin:SetSize(size, size);
            pin:ClearAllPoints();
            pin:SetPoint("CENTER", WorldMapButton, "TOPLEFT",
                x / 100 * WorldMapButton:GetWidth(), -y / 100 * WorldMapButton:GetHeight());
            pin:Show();
        end
    end
    for i = used + 1, #pins do
        pins[i]:Hide();
    end
end

hooksecurefunc("WorldMapFrame_Update", UpdatePins);
WorldMapFrame:HookScript("OnShow", UpdatePins);

local events = CreateFrame("Frame");
events:RegisterEvent("CHAT_MSG_ADDON");
events:RegisterEvent("WORLD_MAP_UPDATE");
events:SetScript("OnEvent", function(self, event, prefix, message, channel)
    if event == "CHAT_MSG_ADDON" then
        if prefix ~= PREFIX or channel ~= "WHISPER" then
            return;
        end
        if not message or message == "" then
            GrizzleSpires = {};
        else
            local zone, x, y, continent, cx, cy, place = strsplit("\t", message);
            if place then
                table.insert(GrizzleSpires, { zone = zone, x = tonumber(x) or 0, y = tonumber(y) or 0,
                    continent = tonumber(continent), cx = tonumber(cx) or 0, cy = tonumber(cy) or 0, place = place });
            end
        end
    end
    UpdatePins();
end);
