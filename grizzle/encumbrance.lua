-- Encumbrance (doc/grizzle/encumbrance.md): shows what you carry and what you can carry. The server decides both and
-- tells the addon ("GRZ_LOAD"); what one item weighs comes from encumbrance_weights.lua, the server's own table.
-- While the system is off on the server, none of this shows.

local ENCUMBERED = 99700;       -- Encumbrance.cpp
local NEARLY = 0.9;             -- of the limit: the backpack's title turns yellow

local load, limit, slow, stopped, perStrength;      -- pounds, percent, true/false; nil while the system is off
local band = 0;                                     -- 0 fine, 1 nearly full, 2 over the limit, 3 stopped

local COLORS = { [0] = { 1, 1, 1 }, { 1, 0.82, 0 }, { 1, 0.5, 0.25 }, { 1, 0.13, 0.13 } };
local WARNINGS = { [2] = "You are encumbered.", [3] = "You carry too much to move." };      -- nothing until there is a problem

local function Pounds(value)
    local text = string.format("%.2f", value):gsub("0+$", ""):gsub("%.$", "");
    return text .. " lb";
end

-- Rounded up when over, so that it never reads "120 / 120" while you are slowed
local function LoadText()
    local shown = load > limit and math.ceil(load) or math.floor(load);
    return shown .. " / " .. limit .. " lb";
end

-- The backpack's title is your load
local function ShowTitle()
    for i = 1, NUM_CONTAINER_FRAMES do
        local frame = _G["ContainerFrame" .. i];
        if frame and frame:IsShown() and frame:GetID() == 0 then
            local title = _G["ContainerFrame" .. i .. "Name"];
            if load then
                title:SetText(LoadText());
                title:SetTextColor(unpack(COLORS[band]));
            else
                title:SetText(GetBagName(0));
                title:SetTextColor(1, 1, 1);
            end
        elseif frame then
            _G["ContainerFrame" .. i .. "Name"]:SetTextColor(1, 1, 1);     -- the frames are shared: this one may have been the backpack
        end
    end
end
hooksecurefunc("ContainerFrame_GenerateFrame", ShowTitle);

MainMenuBarBackpackButton:HookScript("OnEnter", function()
    if load then
        local color = COLORS[band];
        GameTooltip:AddLine("Carrying " .. LoadText(), color[1], color[2], color[3]);
        GameTooltip:Show();
    end
end);

local events = CreateFrame("Frame");
events:RegisterEvent("CHAT_MSG_ADDON");
events:SetScript("OnEvent", function(_, _, prefix, message, _, sender)
    if prefix ~= "GRZ_LOAD" or sender ~= UnitName("player") then return; end
    local a, b, c, d, e = strsplit("\t", message);
    load, limit, slow, stopped, perStrength = tonumber(a), tonumber(b), tonumber(c), d == "1", tonumber(e);
    local was = band;
    if not (load and limit) then
        load, band = nil, 0;
    else
        load, limit = load / 100, limit / 100;
        band = stopped and 3 or load > limit and 2 or load >= limit * NEARLY and 1 or 0;
    end
    if band > was and WARNINGS[band] then
        UIErrorsFrame:AddMessage(WARNINGS[band], unpack(COLORS[band]));
    end
    ShowTitle();
end);

-- What one of an item weighs, in pounds
local function ItemWeight(link)
    local id = link and tonumber(link:match("item:(%d+)"));
    if not id then return; end
    local weight = GrizzleWeights.items[id];
    if not weight then
        local _, _, _, _, _, kind, subkind, _, slot = GetItemInfo(id);
        if not kind then return; end
        if kind == "Armor" then
            weight = GrizzleWeights.armor[1][slot] or (GrizzleWeights.armor[subkind] or {})[slot];
        end
        if not weight then
            local rest = GrizzleWeights.types[kind];
            weight = rest and (rest[subkind] or rest[1]) or GrizzleWeights.other;
        end
    end
    return weight / 100;
end

-- How many percent less a bag's contents weigh
local function BagReduction(link)
    local _, _, _, level, _, kind, subkind = GetItemInfo(link or 0);
    if kind ~= "Container" or subkind ~= GrizzleWeights.bags.kind then return 0; end
    if level >= GrizzleWeights.bags.betterLevel then return GrizzleWeights.bags.better; end
    return level >= GrizzleWeights.bags.level and GrizzleWeights.bags.less or 0;
end

local function AddWeight(tooltip)
    if not load then return; end
    local _, link = tooltip:GetItem();
    local weight = ItemWeight(link);
    if not weight then return; end
    local less = BagReduction(link);
    if less > 0 then
        tooltip:AddLine("Items in this bag weigh " .. less .. "% less.", 0, 1, 0);
    end
    tooltip:AddLine("Weight: " .. Pounds(weight), 1, 1, 1);
    tooltip:Show();
end
for _, tooltip in ipairs({ GameTooltip, ItemRefTooltip, ShoppingTooltip1, ShoppingTooltip2 }) do
    tooltip:HookScript("OnTooltipSetItem", AddWeight);
end

-- In your bags: what the whole stack adds to your load, less in a Blacksmithing Bag
hooksecurefunc(GameTooltip, "SetBagItem", function(self, bag, slot)
    local _, count = GetContainerItemInfo(bag, slot);
    local weight = load and count and ItemWeight(GetContainerItemLink(bag, slot));
    if not weight then return; end
    local less = bag >= 1 and bag <= NUM_BAG_SLOTS and BagReduction(GetInventoryItemLink("player", ContainerIDToInventoryID(bag))) or 0;
    local total = weight * count * (100 - less) / 100;
    if total == weight then return; end
    local one = "Weight: " .. Pounds(weight);
    for i = 2, self:NumLines() do
        local line = _G["GameTooltipTextLeft" .. i];
        if line and line:GetText() == one then
            line:SetText("Weight: " .. Pounds(total));
            self:Show();
            return;
        end
    end
end);

-- The debuff names the slow, which its spell can't
local function AddSlow(tooltip, unit, spellId)
    if spellId == ENCUMBERED and slow and slow > 0 and UnitIsUnit(unit, "player") then
        for i = 2, tooltip:NumLines() do
            local line = _G[tooltip:GetName() .. "TextLeft" .. i];
            local text = line and line:GetText();
            if text and text:find("lowered by the weight", 1, true) then
                line:SetText((text:gsub("lowered by the weight", "lowered by " .. slow .. "%% by the weight")));
            end
        end
        tooltip:AddLine("Falls deal " .. slow * 2 .. "% more damage to you.", 1, 0.82, 0, true);       -- Encumbrance::GetFallDamageBonus
        tooltip:AddLine("Carrying " .. LoadText() .. ".", 1, 0.82, 0, true);
        tooltip:Show();
    end
end
hooksecurefunc(GameTooltip, "SetUnitAura", function(self, unit, index, filter)
    AddSlow(self, unit, select(11, UnitAura(unit, index, filter)));
end);
hooksecurefunc(GameTooltip, "SetUnitDebuff", function(self, unit, index, filter)
    AddSlow(self, unit, select(11, UnitDebuff(unit, index, filter)));
end);

-- The character sheet's Strength
hooksecurefunc("PaperDollFrame_SetStat", function(frame, index)
    if index == 1 and load and perStrength and frame.tooltip2 then
        local _, strength = UnitStat("player", 1);
        frame.tooltip2 = frame.tooltip2 .. "\nIncreases the weight you can carry by " .. Pounds(math.floor(strength * perStrength));
    end
end);
