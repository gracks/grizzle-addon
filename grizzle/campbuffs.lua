-- One icon for a camp (doc/grizzle/campfire.md, "One icon on the buff bar"): on your own buff bar, the stew's and the
-- kits' buffs don't get icons of their own. Warmth's tooltip lists them instead. They are ordinary buffs in every other way.

local WARMTH = 7358;            -- grizzle.lua, CampfireRest.SpellId
-- the stew's and the kits' buffs, by first and last spell (apps/grizzle/campfire.py)
local CAMP = { { 94310, 94314 }, { 94340, 94343 }, { 94385, 94399 }, { 94424, 94435 } };
local SAME_TIME = 60;           -- s: a buff that ends this close to the icon's own time doesn't show its time

local function IsCampBuff(spellId)
    for _, range in ipairs(CAMP) do
        if spellId >= range[1] and spellId <= range[2] then
            return true;
        end
    end
end

-- By place on the buff bar: the buff whose icon stands for the camp (Warmth, or the first camp buff without it), and
-- which ones have none
local host, folded, count = nil, {}, 0;

local function FindCamp()
    host, count = nil, 0;
    wipe(folded);
    local first;
    for i = 1, BUFF_MAX_DISPLAY do
        local name, _, _, _, _, _, _, _, _, _, spellId = UnitAura(PlayerFrame.unit, i, "HELPFUL");
        if not name then break; end
        if spellId == WARMTH then
            host = i;
        elseif IsCampBuff(spellId) then
            first = first or i;
            folded[i] = true;
            count = count + 1;
        end
    end
    if not host and first then
        host = first;
        folded[first] = nil;
        count = count - 1;
    end
end

-- How many buffs have no icon: whatever is placed under the buffs counts the rows without them
function GrizzleFoldedBuffs()
    return count;
end

-- A consolidated buff gets no place on the bar (BuffFrame_UpdateAllBuffAnchors). With the game's own Consolidate Buffs
-- option on, the long buffs already share an icon, so this leaves them alone
hooksecurefunc("AuraButton_Update", function(buttonName, index, filter)
    if filter ~= "HELPFUL" then return; end
    if index == 1 then
        FindCamp();
    end
    local button = _G[buttonName .. index];
    if not folded[index] or not button then return; end
    if button.consolidated then
        folded[index] = nil;
        count = count - 1;
    else
        button.consolidated = true;
    end
end);

hooksecurefunc("BuffFrame_UpdateAllBuffAnchors", function()
    for i in pairs(folded) do
        local button = _G["BuffButton" .. i];
        if button then
            button:Hide();
            button.duration:Hide();
        end
    end
end);

-- The debuffs start under the last row of buffs (DebuffButton_UpdateAnchors): count the rows again without the hidden ones
hooksecurefunc("DebuffButton_UpdateAnchors", function(buttonName, index)
    if index ~= 1 or count == 0 then return; end
    local buffs = BUFF_ACTUAL_DISPLAY + BuffFrame.numEnchants - count;
    if BuffFrame.numConsolidated > 0 then
        buffs = buffs - BuffFrame.numConsolidated + 1;
    end
    local rows, height = math.ceil(buffs / BUFFS_PER_ROW), TempEnchant1:GetHeight();
    local down = rows < 2 and 2 * BUFF_ROW_SPACING + height or rows * (BUFF_ROW_SPACING + height);
    _G[buttonName .. index]:SetPoint("TOPRIGHT", ConsolidatedBuffs, "BOTTOMRIGHT", 0, -down);
end);

-- --- the tooltip -------------------------------------------------------------------------------

-- a buff's text, with its numbers, can only be read off a tooltip
local reader = CreateFrame("GameTooltip", "GrizzleCampReader", nil, "GameTooltipTemplate");

local function BuffText(index)
    reader:SetOwner(UIParent, "ANCHOR_NONE");
    reader:SetUnitAura(PlayerFrame.unit, index, "HELPFUL");
    return reader:NumLines() >= 2 and GrizzleCampReaderTextLeft2:GetText() or "";
end

local function TimeText(seconds)
    if seconds < 60 then
        return math.ceil(seconds) .. " sec";
    end
    local minutes = math.ceil(seconds / 60);
    if minutes < 60 then
        return minutes .. " min";
    end
    return math.floor(minutes / 60) .. " hr " .. minutes % 60 .. " min";
end

-- Name, text, what the camp gave, time left. The icon's own time comes last, as in every buff's tooltip
hooksecurefunc(GameTooltip, "SetUnitAura", function(self, unit, index, filter)
    if index ~= host or count == 0 or filter ~= "HELPFUL" or not UnitIsUnit(unit, PlayerFrame.unit) then return; end

    local lines = {};
    for i = 1, self:NumLines() do
        local line = _G["GameTooltipTextLeft" .. i];
        lines[i] = { line:GetText() or "", line:GetTextColor() };
    end
    local _, _, _, _, _, duration, expires = UnitAura(unit, index, filter);
    local time = duration and duration > 0 and #lines > 2 and table.remove(lines);

    self:ClearLines();
    for i, line in ipairs(lines) do
        self:AddLine(line[1], line[2], line[3], line[4], i > 1);
    end
    for i = 1, BUFF_MAX_DISPLAY do
        if folded[i] then
            local name, _, _, _, _, lasts, ends = UnitAura(unit, i, filter);
            if name then
                local left = "";
                if lasts and lasts > 0 and math.abs(ends - (expires or 0)) > SAME_TIME then
                    left = " (" .. TimeText(ends - GetTime()) .. ")";
                end
                self:AddLine("|cffffffff" .. name .. ":|r " .. BuffText(i) .. left, 1, 0.82, 0, true);
            end
        end
    end
    if time then
        self:AddLine(time[1], time[2], time[3], time[4]);
    end
    self:Show();
end);
