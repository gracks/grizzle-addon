-- The camera stays close and behind you, so that others can tell from your character where you look (doc/grizzle/camera.md).
-- Dragging with the left button no longer swings it sideways, and it can't go farther out than CAP.

local CAP = 7;              -- yards
local FORM_CAP = 15;        -- yards, while transformed: the client's own default
local STOCK_CAP = "15";     -- cameraDistanceMax's default, for a player whose own setting can't be read
local SLOW = "0.1";         -- cameraYawMoveSpeed: the least that the client takes, 0.1 degrees for 1000 pixels
local STOCK_SPEED = "180";
local INTERVAL = 0.25;      -- s between two looks at the cap

local FORMS = {};           -- buffs that turn you into something else, by spell ID
for _, spellId in ipairs({
    5487, 9634, 768, 783, 1066, 24858, 33891, 33943, 40120, -- Druid: bear, dire bear, cat, travel, aquatic, moonkin, tree, flight
    99412, 99413,           -- Lead the Herd's stags
    2645, 47241,            -- Ghost Wolf, Metamorphosis
    90093,                  -- Disguised
    95001, 95004, 95007, 95008, 95010, 95011, 95013, 95014, 95015, 95016, 95017, 95022, 95023, 95027, 95028, 95029, 95033,
    95034,                  -- curios
    99261, 99263, 99264, 99265, -- concoctions
    99675, 99679, 99684,    -- Oakpaw's Acorn, Nefaru's Fang, The Regent's Amulet
}) do
    FORMS[spellId] = true;
end

-- Turning. Only the left button alone is slowed: with the right one down, your character turns along.

local ownSpeed;             -- the player's Mouse Look Speed while it is slowed, otherwise nil

-- Where your character can't turn along, the camera is free: aboard a wagon, on a flight, lying dead
local function CanLookAround()
    return UnitInVehicle("player") or UnitOnTaxi("player") or UnitIsDead("player");
end

local function Slow(slow)
    if slow and not ownSpeed then
        ownSpeed = GetCVar("cameraYawMoveSpeed") or STOCK_SPEED;
        SetCVar("cameraYawMoveSpeed", SLOW);
    elseif not slow and ownSpeed then
        SetCVar("cameraYawMoveSpeed", ownSpeed);
        ownSpeed = nil;
    end
end

local function CheckButtons()
    Slow(IsMouseButtonDown("LeftButton") and not IsMouseButtonDown("RightButton") and not IsMouselooking()
        and not CanLookAround());
end

-- Distance. The client multiplies cameraDistanceMax by the Max Camera Distance slider (1 to 2). The slider is left as the player
-- has it and divided out. Vehicle seats have a limit of their own, so wagons aren't held to this one.

local ownMax;               -- the player's cameraDistanceMax

local function Cap()
    for i = 1, 40 do
        local name, _, _, _, _, _, _, _, _, _, spellId = UnitBuff("player", i);
        if not name then
            break;
        end
        if FORMS[spellId] then
            return FORM_CAP;
        end
    end
    return CAP;
end

local function CheckDistance()
    local factor = tonumber(GetCVar("cameraDistanceMaxFactor")) or 1;
    if factor <= 0 then
        factor = 1;
    end
    local max = Cap() / factor;
    if math.abs((tonumber(GetCVar("cameraDistanceMax")) or 0) - max) > 0.01 then
        SetCVar("cameraDistanceMax", string.format("%.3f", max));
    end
end

local frame = CreateFrame("Frame");
frame:Hide();
local since = 0;
frame:SetScript("OnUpdate", function(_, elapsed)
    CheckButtons();
    since = since + elapsed;
    if since >= INTERVAL then
        since = 0;
        CheckDistance();
    end
end);

frame:RegisterEvent("PLAYER_LOGIN");
frame:RegisterEvent("PLAYER_LOGOUT");
frame:SetScript("OnEvent", function(self, event)
    if event == "PLAYER_LOGIN" then
        -- Left over from a client that closed without PLAYER_LOGOUT
        if (tonumber(GetCVar("cameraYawMoveSpeed")) or 0) < 1 then
            SetCVar("cameraYawMoveSpeed", STOCK_SPEED);
        end
        ownMax = GetCVar("cameraDistanceMax") or STOCK_CAP;
        CheckDistance();
        self:Show();
    else
        -- The client keeps these settings, also for playing without the addon
        self:Hide();
        Slow(false);
        SetCVar("cameraDistanceMax", ownMax or STOCK_CAP);
    end
end);

-- At the press itself, before the mouse moves; OnUpdate alone would be a frame late
WorldFrame:HookScript("OnMouseDown", function(_, button)
    if button == "LeftButton" and frame:IsShown() and not IsMouseButtonDown("RightButton") and not CanLookAround() then
        Slow(true);
    elseif button == "RightButton" then
        Slow(false);
    end
end);
