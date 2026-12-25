-- Grizzle daylight (doc/grizzle/weather.md "Under a roof"): eyes that adjust. Walking out of a dark
-- place into the day, everything is too bright for a moment. Inns and cities (where you rest) don't count: they have windows.

local GLARE_AFTER = 60;             -- s under a roof before the day dazzles you
local GLARE_TIME = 2.5;             -- s your eyes take
local GLARE_PEAK = 0.45;            -- how white the screen is at first
local DAY_FROM, DAY_TO = 7, 18;     -- game hours with a bright sky

local glare = CreateFrame("Frame", nil, WorldFrame);
glare:SetAllPoints(WorldFrame);
glare:SetFrameStrata("HIGH");
glare:EnableMouse(false);
local white = glare:CreateTexture(nil, "OVERLAY");
white:SetAllPoints(glare);
white:SetTexture(1, 0.98, 0.92);
glare:Hide();
local glareAge = 0;

glare:SetScript("OnUpdate", function(self, elapsed)
    glareAge = glareAge + elapsed;
    if glareAge >= GLARE_TIME then
        self:Hide();
        return;
    end
    white:SetAlpha(GLARE_PEAK * (1 - glareAge / GLARE_TIME) ^ 1.6);
end);

-- the last weather you were out in: a gray sky doesn't dazzle. The server sends "" indoors, so that doesn't count
local gray = false;
local weather = CreateFrame("Frame");
weather:RegisterEvent("CHAT_MSG_ADDON");
weather:SetScript("OnEvent", function(self, event, prefix, message, channel)
    if prefix == "GRZ_WEATHER" and channel == "WHISPER" and not IsIndoors() then
        gray = (strsplit("\t", message or "")) ~= "";
    end
end);

local inside = 0;                           -- s under a roof
local since = 0;
local watcher = CreateFrame("Frame");
watcher:SetScript("OnUpdate", function(self, elapsed)
    since = since + elapsed;
    if since < 0.1 then
        return;
    end
    local step = since;
    since = 0;

    if IsResting() then
        inside = 0;
    elseif IsIndoors() then
        inside = inside + math.min(step, 1);    -- a loading screen isn't time spent
    else
        local hour = GetGameTime();
        if inside >= GLARE_AFTER and hour >= DAY_FROM and hour < DAY_TO and not gray and not UnitIsDeadOrGhost("player") then
            glareAge = 0;
            white:SetAlpha(GLARE_PEAK);
            glare:Show();
        end
        inside = 0;
    end
end);

-- For testing: as if you had just come out from under a roof, so by day the light dazzles you. /run GrizzleSkipIndoors()
function GrizzleSkipIndoors()
    inside = GLARE_AFTER;
end
