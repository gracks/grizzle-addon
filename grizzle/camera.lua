-- The camera stays close and behind you, so that others can tell from your character where you look (doc/grizzle/camera.md).
-- Dragging with the left button is only a glance to the side, and the camera can't go farther out than CAP.

local CAP = 7;              -- yards, for a human
local MOST = 15;            -- yards, for the biggest shapes: the client's own default
local STOCK_CAP = "15";     -- cameraDistanceMax's default, for a player whose own setting can't be read
-- The Mouse Look Speed, sideways (degrees for 800 pixels) and up and down (for 600), with the client's defaults
local STOCK_SPEEDS = { cameraYawMoveSpeed = 180, cameraPitchMoveSpeed = 90 };
local LEAST_SPEED = 10;     -- a lower one at login is left over from a glance
local INTERVAL = 0.25;      -- s between two looks at the distance
local PREFIX = "GRZ_CAMERA";

-- Turning. The two mouse buttons' key bindings call these functions of the client, so they tell for certain which drag it is.
-- The left button alone is a glance to the side, as by turning your head: the longer it is held, the stiffer the camera turns, and at the
-- release it swings back behind you. Its tilt stays where you leave it, as each player likes another. An addon can't read the camera's angle or the mouse during a drag, so there is no exact limit.
-- With the right button down, your character turns along.

local SOFT, STIFF = 0.5, 0.08;  -- the turning speed at the press and after a while, as shares of the player's own
local STIFFEN = 0.35;       -- s in which most of the difference goes
local BACK = 2;             -- s that the client may take to swing back
-- The client swings the camera back by itself under Camera Following Style "Always". Its tilt would go back too: not with the second one at 0
local SWING = { cameraSmoothStyle = "2", cameraSmoothViewDataAlwaysPitchFactor = "0" };

local left, right;          -- true while the button is down
local ownSpeeds;            -- the player's own STOCK_SPEEDS settings during a glance, otherwise nil
local ownSwing;             -- the player's own SWING settings from a glance until the camera is back, otherwise nil
local held, back;           -- s since the press, and until ownSwing is put back
local on;                   -- between login and logout

-- Where your character can't turn along, the camera is free: aboard a wagon, on a flight, lying dead
local function CanLookAround()
    return UnitInVehicle("player") or UnitOnTaxi("player") or UnitIsDead("player");
end

local function SetSpeeds()
    local share = STIFF + (SOFT - STIFF) * math.exp(-held / STIFFEN);
    for name, speed in pairs(ownSpeeds) do
        SetCVar(name, string.format("%.1f", math.max(speed * share, 1)));   -- the client refuses 0.1
    end
end

local function SwingOff()
    for name, value in pairs(ownSwing or {}) do
        SetCVar(name, value);
    end
    ownSwing, back = nil, nil;
end

local glance = CreateFrame("Frame");
glance:Hide();

local function CheckButtons()
    local glancing = on and left and not right and not CanLookAround();
    if glancing and not ownSpeeds then
        ownSpeeds = {};
        for name, stock in pairs(STOCK_SPEEDS) do
            ownSpeeds[name] = tonumber(GetCVar(name)) or stock;
        end
        held, back = 0, nil;
        SetSpeeds();
        if not ownSwing then
            ownSwing = {};
            for name, value in pairs(SWING) do
                ownSwing[name] = GetCVar(name);
                if ownSwing[name] then
                    SetCVar(name, value);
                end
            end
        end
        glance:Show();
    elseif not glancing and ownSpeeds then
        for name, speed in pairs(ownSpeeds) do
            SetCVar(name, speed);
        end
        ownSpeeds, back = nil, BACK;
    end
end

glance:SetScript("OnUpdate", function(self, elapsed)
    if ownSpeeds then
        held = held + elapsed;
        SetSpeeds();
    elseif back then
        back = back - elapsed;
        if back <= 0 or CanLookAround() then    -- wagon.lua has the styles during a ride
            SwingOff();
        end
    else
        self:Hide();
    end
end);

hooksecurefunc("CameraOrSelectOrMoveStart", function() left = true; CheckButtons(); end);
hooksecurefunc("CameraOrSelectOrMoveStop", function() left = nil; CheckButtons(); end);
hooksecurefunc("TurnOrActionStart", function() right = true; CheckButtons(); end);
hooksecurefunc("TurnOrActionStop", function() right = nil; CheckButtons(); end);

-- Distance. The client multiplies cameraDistanceMax by the Max Camera Distance slider (1 to 2). The slider is left as the player
-- has it and divided out. The wagons' seats have a limit of their own. The server sends how many yards bigger than a human your
-- shape is, below 0 if smaller (grizzle_camera.cpp): that much farther out the camera goes. GrizzleCameraExtra keeps it for /reload.

local ownMax;               -- the player's cameraDistanceMax

-- After a wagon ride the client leaves the camera where it was aboard, too close or beyond the limit. All the way out is then the limit
local aboard;
local again;                -- looks left until the second call, in case the seat's own limit still counted at the first

local function CheckRide()
    local was = aboard;
    aboard = UnitInVehicle("player");
    if aboard then
        again = nil;
    elseif was then
        CameraZoomOut(MOST);
        again = 4;
    elseif again then
        again = again - 1;
        if again == 0 then
            CameraZoomOut(0.01);
            again = nil;
        end
    end
end

local function CheckDistance()
    local factor = tonumber(GetCVar("cameraDistanceMaxFactor")) or 1;
    if factor <= 0 then
        factor = 1;
    end
    local max = math.min(CAP + (GrizzleCameraExtra or 0), MOST) / factor;
    if math.abs((tonumber(GetCVar("cameraDistanceMax")) or 0) - max) > 0.01 then
        SetCVar("cameraDistanceMax", string.format("%.3f", max));
        CameraZoomOut(0.01);    -- the client applies a lower limit only as the camera zooms out
    end
end

local frame = CreateFrame("Frame");
frame:Hide();
local since = 0;
frame:SetScript("OnUpdate", function(_, elapsed)
    since = since + elapsed;
    if since >= INTERVAL then
        since = 0;
        CheckDistance();
        CheckRide();
    end
end);

frame:RegisterEvent("PLAYER_LOGIN");
frame:RegisterEvent("PLAYER_LOGOUT");
frame:RegisterEvent("CHAT_MSG_ADDON");
frame:SetScript("OnEvent", function(self, event, prefix, message, channel)
    if event == "CHAT_MSG_ADDON" then
        if prefix == PREFIX and channel == "WHISPER" then
            GrizzleCameraExtra = tonumber(message) or 0;
            if on then
                CheckDistance();
            end
        end
    elseif event == "PLAYER_LOGIN" then
        -- Left over from a client that closed without PLAYER_LOGOUT
        for name, stock in pairs(STOCK_SPEEDS) do
            if (tonumber(GetCVar(name)) or 0) < LEAST_SPEED then
                SetCVar(name, stock);
            end
        end
        ownMax = GetCVar("cameraDistanceMax") or STOCK_CAP;
        on = true;
        CheckDistance();
        self:Show();
    else
        -- The client keeps these settings, also for playing without the addon
        on = nil;
        self:Hide();
        CheckButtons();
        SwingOff();
        SetCVar("cameraDistanceMax", ownMax or STOCK_CAP);
    end
end);
