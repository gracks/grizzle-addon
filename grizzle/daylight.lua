-- Grizzle daylight (doc/grizzle/weather.md "Under a roof"): what being away from the sky does.
-- 1. Eyes that adjust: walking out of a dark place into the day, everything is too bright for a moment.
-- 2. Losing track of time: after a few minutes without the sky, the clock fades away until you see it again, and the
--    calendar button says why. Inns and cities (where you rest) don't do either: there are windows, and people to ask.

local GLARE_AFTER = 60;             -- s under a roof before the day dazzles you
local GLARE_TIME = 2.5;             -- s your eyes take
local GLARE_PEAK = 0.45;            -- how white the screen is at first
local DAY_FROM, DAY_TO = 7, 18;     -- game hours with a bright sky
local LOST_AFTER = 300;             -- s without the sky before you lose track of time
local CLOCK_OUT, CLOCK_IN = 5, 1;   -- s the clock takes to fade away and to come back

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

local clockAlpha = 1;
local function SetClock(alpha)
    clockAlpha = alpha;
    TimeManagerClockButton:SetAlpha(alpha);
    TimeManagerClockButton:EnableMouse(alpha > 0.5);    -- its tooltip tells the time too
end

-- the calendar button stays. The client rebuilds its tooltip every frame, so ours is written over it just after
GameTimeFrame:HookScript("OnUpdate", function(self)
    if clockAlpha > 0.5 or not GameTooltip:IsOwned(self) then
        return;
    end
    GameTooltip:ClearLines();
    GameTooltip:AddLine("You've lost track of time.", 1, 1, 1);
    GameTooltip:AddLine(" ");
    GameTooltip:AddLine(GameTimeCalendarInvitesTexture:IsShown() and GAMETIME_TOOLTIP_CALENDAR_INVITES
        or GAMETIME_TOOLTIP_TOGGLE_CALENDAR);
    GameTooltip:Show();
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

    local target = inside >= LOST_AFTER and 0 or 1;
    if clockAlpha > target then
        SetClock(math.max(target, clockAlpha - step / CLOCK_OUT));
    elseif clockAlpha < target then
        SetClock(math.min(target, clockAlpha + step / CLOCK_IN));
    end
end);

-- For testing: as if you had been under your roof for five minutes. Under one the clock fades; under the open sky, the
-- day dazzles you. /run GrizzleSkipIndoors()
function GrizzleSkipIndoors()
    inside = LOST_AFTER;
end
