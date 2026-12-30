-- The camera stays close and behind you, so that others can tell from your character where you look (doc/grizzle/camera.md).
-- Dragging with the left button no longer swings it sideways, and it can't go farther out than CAP.

local CAP = 7;              -- yards, for a human
local MOST = 15;            -- yards, for the biggest shapes: the client's own default
local STOCK_CAP = "15";     -- cameraDistanceMax's default, for a player whose own setting can't be read
local SLOW = "1";           -- cameraYawMoveSpeed: about 1 degree for 1000 pixels. The client refuses 0.1
local STOCK_SPEED = "180";
local INTERVAL = 0.25;      -- s between two looks at the distance
local PREFIX = "GRZ_CAMERA";

-- Turning. The two mouse buttons' key bindings call these functions of the client, so they tell for certain which drag it is.
-- Only the left button alone is slowed: with the right one down, your character turns along.

local left, right;          -- true while the button is down
local ownSpeed;             -- the player's Mouse Look Speed while it is slowed, otherwise nil
local on;                   -- between login and logout

-- Where your character can't turn along, the camera is free: aboard a wagon, on a flight, lying dead
local function CanLookAround()
    return UnitInVehicle("player") or UnitOnTaxi("player") or UnitIsDead("player");
end

local function CheckSpeed()
    local slow = on and left and not right and not CanLookAround();
    if slow and not ownSpeed then
        ownSpeed = GetCVar("cameraYawMoveSpeed") or STOCK_SPEED;
        SetCVar("cameraYawMoveSpeed", SLOW);
    elseif not slow and ownSpeed then
        SetCVar("cameraYawMoveSpeed", ownSpeed);
        ownSpeed = nil;
    end
end

hooksecurefunc("CameraOrSelectOrMoveStart", function() left = true; CheckSpeed(); end);
hooksecurefunc("CameraOrSelectOrMoveStop", function() left = nil; CheckSpeed(); end);
hooksecurefunc("TurnOrActionStart", function() right = true; CheckSpeed(); end);
hooksecurefunc("TurnOrActionStop", function() right = nil; CheckSpeed(); end);

-- Distance. The client multiplies cameraDistanceMax by the Max Camera Distance slider (1 to 2). The slider is left as the player
-- has it and divided out. The wagons' seats have a limit of their own. The server sends how many yards bigger than a human your
-- shape is, below 0 if smaller (grizzle_camera.cpp): that much farther out the camera goes. GrizzleCameraExtra keeps it for /reload.

local ownMax;               -- the player's cameraDistanceMax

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
        if (tonumber(GetCVar("cameraYawMoveSpeed")) or 0) <= tonumber(SLOW) then
            SetCVar("cameraYawMoveSpeed", STOCK_SPEED);
        end
        ownMax = GetCVar("cameraDistanceMax") or STOCK_CAP;
        on = true;
        CheckDistance();
        self:Show();
    else
        -- The client keeps these settings, also for playing without the addon
        on = nil;
        self:Hide();
        CheckSpeed();
        SetCVar("cameraDistanceMax", ownMax or STOCK_CAP);
    end
end);
