-- Grizzle Mage spires (doc/grizzle/spires.md): a mark on the world map at each ring of runestones the character has found, on
-- the zone's map and on the continent's. The server sends the list in addon whispers "GRZ_SPIRE", after login and when it
-- changes: an empty one starts it, then one for each ring, <zone>\t<x>\t<y>\t<continent>\t<x>\t<y>\t<place>\t<ring> (x, y 0-100).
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
            local zone, x, y, continent, cx, cy, place, number = strsplit("\t", message);
            if place then
                table.insert(GrizzleSpires, { zone = zone, x = tonumber(x) or 0, y = tonumber(y) or 0,
                    continent = tonumber(continent), cx = tonumber(cx) or 0, cy = tonumber(cy) or 0, place = place, ring = tonumber(number) });
            end
        end
    end
    UpdatePins();
end);

-- A Mage may own a teleport or portal to a ring still to be found: a red line above the description says what is missing, in the
-- spell's tooltip and in the trainer's window, until the ring is found
local TELEPORT, PORTAL, RINGS = 94970, 94985, 13;       -- the first spell IDs, + the ring's number (apps/grizzle/spire_portals.py)
local MISSING = "|cffff2020Requires Runestone Circle discovery|r\n";

local function IsMissing(ring)
    for _, found in ipairs(GrizzleSpires) do
        if found.ring == ring then
            return false;
        end
    end
    return true;
end

local function RingOfSpell(spell)
    for _, first in ipairs({ TELEPORT, PORTAL }) do
        if spell >= first and spell < first + RINGS then
            return spell - first;
        end
    end
end

local function OnSpell(tooltip)
    local _, _, spell = tooltip:GetSpell();
    local ring = spell and RingOfSpell(spell);
    if not ring or not IsMissing(ring) then
        return;
    end
    local line = _G[tooltip:GetName() .. "TextLeft" .. tooltip:NumLines()];
    local text = line and line:GetText();
    if text and not text:find(MISSING, 1, true) then
        line:SetText(MISSING .. text);
        tooltip:Show();
    end
end
GameTooltip:HookScript("OnTooltipSetSpell", OnSpell);
ItemRefTooltip:HookScript("OnTooltipSetSpell", OnSpell);

local function OnTrainerSelection(id)
    local name = id and GetTrainerServiceInfo(id);
    if not name then
        return;
    end
    for ring = 0, RINGS - 1 do
        if (name == GetSpellInfo(TELEPORT + ring) or name == GetSpellInfo(PORTAL + ring)) and IsMissing(ring) then
            ClassTrainerSkillDescription:SetText(MISSING .. (GetTrainerServiceDescription(id) or ""));
            return;
        end
    end
end

local trainer = CreateFrame("Frame");
trainer:RegisterEvent("ADDON_LOADED");
trainer:SetScript("OnEvent", function(self, event, addon)
    if ClassTrainer_SetSelection and (addon == "Blizzard_TrainerUI" or addon:lower() == "grizzle") then
        hooksecurefunc("ClassTrainer_SetSelection", OnTrainerSelection);
        self:UnregisterAllEvents();
    end
end);
