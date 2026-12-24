-- Shrink, the Mage spell (doc/grizzle/mage.md): the camera moves in as you get small and back out as you grow again.
-- 3.3.5 can't read how far out the camera is, so it moves a fixed distance both ways, as the mouse wheel does.

local SHRINK_SPELL_ID = 94930;
local ZOOM = 5;             -- yards
local FRESH = 3;            -- s: only a buff this new moves the camera in, not one you log in or /reload with
local GONE_DELAY = 0.5;     -- s the buff must be missing first: buffs can be missing for a moment around a loading screen

local shrunk = false;       -- the camera is moved in
local gone = 0;

local function FindShrink()
    for i = 1, 40 do
        local name, _, _, _, _, duration, expires, _, _, _, spellId = UnitBuff("player", i);
        if not name then
            return nil;
        end
        if spellId == SHRINK_SPELL_ID then
            return true, (expires or 0) - (duration or 0);
        end
    end
end

local waiting = CreateFrame("Frame");
waiting:Hide();
waiting:SetScript("OnUpdate", function(self, elapsed)
    gone = gone + elapsed;
    if gone < GONE_DELAY then
        return;
    end
    self:Hide();
    if shrunk and not FindShrink() then
        shrunk = false;
        CameraZoomOut(ZOOM);
    end
end);

local events = CreateFrame("Frame");
events:RegisterEvent("UNIT_AURA");
events:RegisterEvent("PLAYER_ENTERING_WORLD");
events:SetScript("OnEvent", function(_, event, unit)
    if event == "UNIT_AURA" and unit ~= "player" then
        return;
    end
    local found, start = FindShrink();
    if found then
        waiting:Hide();
        if not shrunk then
            shrunk = true;
            if GetTime() - start < FRESH then
                CameraZoomIn(ZOOM);
            end
        end
    elseif shrunk and not waiting:IsShown() then
        gone = 0;
        waiting:Show();
    end
end);
