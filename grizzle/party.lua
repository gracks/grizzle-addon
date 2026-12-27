-- Party frames (doc/grizzle/small-features.md): a member out of spell range (about 40 yd) is faded, as
-- Blizzard's own raid panels do. One in another zone also has a small map on the portrait, and hovering names the zone.
-- An offline member gets neither: gray means offline.
--
-- The client doesn't tell addons a party member's zone, so each player's addon tells the party its own: "GRZ_ZONE"
-- <zone>, with "?\t" in front when it wants the others to answer with theirs. A member whose zone isn't known (no
-- addon) gets no map.

local PREFIX = "GRZ_ZONE";
local FAR_ALPHA = 0.5;
local FADE_TIME = 0.2;          -- s from one strength to the other
local BADGE_SIZE = 18;
local ZONE_COLOR = { 0.94, 0.88, 0.72 };

local zones = {};               -- by member's name; false = asked, no answer yet
local told;                     -- the zone the party last heard from us

-- --- who is in which zone ------------------------------------------------------------------------

local function Tell(ask)
    local zone = GetRealZoneText();
    if zone and zone ~= "" and GetNumPartyMembers() > 0 then
        told = zone;
        SendAddonMessage(PREFIX, (ask and "?\t" or "") .. zone, "PARTY");
        return true;
    end
end

-- Forgets who left, and asks when someone is new
local function Update()
    local members, new = {}, false;
    for i = 1, GetNumPartyMembers() do
        local name = UnitName("party" .. i);
        if name and name ~= UNKNOWNOBJECT then
            members[name] = true;
            new = new or zones[name] == nil;
        end
    end
    for name in pairs(zones) do
        if not members[name] then
            zones[name] = nil;
        end
    end
    if new then
        if Tell(true) then
            for name in pairs(members) do
                zones[name] = zones[name] or false;
            end
        end
    elseif GetRealZoneText() ~= told then
        Tell();
    end
end

local events = CreateFrame("Frame");
events:RegisterEvent("CHAT_MSG_ADDON");
events:RegisterEvent("PLAYER_ENTERING_WORLD");
events:RegisterEvent("ZONE_CHANGED_NEW_AREA");
events:RegisterEvent("PARTY_MEMBERS_CHANGED");
events:SetScript("OnEvent", function(self, event, prefix, message, channel, sender)
    if event ~= "CHAT_MSG_ADDON" then
        Update();
    elseif prefix == PREFIX and channel == "PARTY" and sender ~= UnitName("player") then
        local ask, zone = (message or ""):match("^(%??)\t?(.+)$");
        if zone then
            zones[sender] = zone;
            if ask == "?" then
                Tell();
            end
        end
    end
end);

-- The member's zone, if it's known and isn't yours
local function OtherZone(unit)
    local zone, here = zones[UnitName(unit) or ""], GetRealZoneText();
    if zone and here and here ~= "" and zone ~= here and UnitIsConnected(unit) then
        return zone;
    end
end

-- --- the frames ----------------------------------------------------------------------------------

-- The badges aren't children of the party frames: those would fade them too
local badges = {};
for i = 1, MAX_PARTY_MEMBERS do
    local badge = CreateFrame("Frame", nil, UIParent);
    badge:SetFrameStrata("MEDIUM");     -- the party frames are LOW
    badge:SetSize(BADGE_SIZE, BADGE_SIZE);
    badge:SetPoint("CENTER", _G["PartyMemberFrame" .. i], "TOPLEFT", 13, -39);
    local map = badge:CreateTexture(nil, "ARTWORK");
    map:SetPoint("TOPLEFT", 1, -1);
    map:SetPoint("BOTTOMRIGHT", -1, 1);
    SetPortraitToTexture(map, "Interface\\Icons\\INV_Misc_Map02");      -- cuts it round
    local ring = badge:CreateTexture(nil, "OVERLAY");
    ring:SetAllPoints();
    ring:SetTexture("Interface\\AddOns\\grizzle\\textures\\party_ring");
    badge:Hide();
    badges[i] = badge;
end

local shown = {};               -- each frame's strength now
local watch = CreateFrame("Frame");
watch:SetScript("OnUpdate", function(self, elapsed)
    for i = 1, MAX_PARTY_MEMBERS do
        local frame, unit = _G["PartyMemberFrame" .. i], "party" .. i;
        if frame:IsVisible() then
            local target = UnitIsConnected(unit) and not UnitInRange(unit) and FAR_ALPHA or 1;
            local now = shown[i] or target;     -- just appeared: no fade
            local step = elapsed * (1 - FAR_ALPHA) / FADE_TIME;
            now = now < target and math.min(target, now + step) or math.max(target, now - step);
            if now ~= shown[i] then
                shown[i] = now;
                frame:SetAlpha(now);
            end
            if OtherZone(unit) then
                badges[i]:Show();
            else
                badges[i]:Hide();
            end
        else
            shown[i] = nil;
            badges[i]:Hide();
        end
    end
end);

GameTooltip:HookScript("OnTooltipSetUnit", function(self)
    local _, unit = self:GetUnit();
    local zone = unit and UnitInParty(unit) and OtherZone(unit);
    if not zone then
        return;
    end
    for i = 2, self:NumLines() do
        local line = _G["GameTooltipTextLeft" .. i];
        if line and line:GetText() == zone then
            return;             -- the client named it already
        end
    end
    self:AddLine(zone, unpack(ZONE_COLOR));
    self:Show();
end);
