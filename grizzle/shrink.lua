-- Mage spells that move the camera in while they last: Shrink (doc/grizzle/mage.md), as you get small, and Arcane Raven
-- (doc/grizzle/arcane-raven.md), whose bird is smaller than you. It moves back out as they end.
-- 3.3.5 can't read how far out the camera is, so it moves a fixed distance both ways, as the mouse wheel does.

local ZOOM = {              -- yards, by the buff's spell ID
    [94930] = 5,            -- Shrink
    [94938] = 1.5,           -- Arcane Raven
};
local FRESH = 3;            -- s: only a buff this new moves the camera in, not one you log in or /reload with
local GONE_DELAY = 0.5;     -- s the buff must be missing first: buffs can be missing for a moment around a loading screen

local active = {};          -- spell ID -> true while the camera counts as moved in for it
local gone = {};            -- spell ID -> s the buff has been missing

local function FindBuffs()
    local found = {};
    for i = 1, 40 do
        local name, _, _, _, _, duration, expires, _, _, _, spellId = UnitBuff("player", i);
        if not name then
            break;
        end
        if ZOOM[spellId] then
            found[spellId] = (expires or 0) - (duration or 0);
        end
    end
    return found;
end

local waiting = CreateFrame("Frame");
waiting:Hide();
waiting:SetScript("OnUpdate", function(self, elapsed)
    local found;
    for spellId, missing in pairs(gone) do
        missing = missing + elapsed;
        gone[spellId] = missing;
        if missing >= GONE_DELAY then
            gone[spellId] = nil;
            found = found or FindBuffs();
            if not found[spellId] then
                active[spellId] = nil;
                CameraZoomOut(ZOOM[spellId]);
            end
        end
    end
    if not next(gone) then
        self:Hide();
    end
end);

local events = CreateFrame("Frame");
events:RegisterEvent("UNIT_AURA");
events:RegisterEvent("PLAYER_ENTERING_WORLD");
events:SetScript("OnEvent", function(_, event, unit)
    if event == "UNIT_AURA" and unit ~= "player" then
        return;
    end
    local found = FindBuffs();
    for spellId, zoom in pairs(ZOOM) do
        if found[spellId] then
            gone[spellId] = nil;
            if not active[spellId] then
                active[spellId] = true;
                if GetTime() - found[spellId] < FRESH then
                    CameraZoomIn(zoom);
                end
            end
        elseif active[spellId] and not gone[spellId] then
            gone[spellId] = 0;
            waiting:Show();
        end
    end
end);
