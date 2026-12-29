-- Tracking abilities (Find Minerals, Track Beasts) show whether they are on: the client gives them no buff icon, and the
-- minimap that showed it is gone. On the action bars and in the spellbook, the one that is on has a green light around it and
-- the word On; the others say Off. Casting it again turns it off: the server does that (SpellHandler.cpp, doc/grizzle/travel.md).

local BARS = { "ActionButton", "BonusActionButton", "MultiBarBottomLeftButton", "MultiBarBottomRightButton",
               "MultiBarRightButton", "MultiBarLeftButton" };

local tracking = {};     -- name of each tracking ability the character knows -> is it on
local marks = {};        -- button -> its light and its word, made on first use

local function Mark(button, on)
    local mark = marks[button];
    if on == nil then
        if mark then
            mark:Hide();
        end
        return;
    end
    if not mark then
        mark = CreateFrame("Frame", nil, button);        -- a frame of its own, to lie over the cooldown; it takes no clicks
        mark:SetAllPoints(button);
        mark:SetFrameLevel(button:GetFrameLevel() + 2);
        mark.light = mark:CreateTexture(nil, "ARTWORK");
        mark.light:SetTexture("Interface\\Buttons\\UI-ActionButton-Border");
        mark.light:SetBlendMode("ADD");
        mark.light:SetVertexColor(0.3, 1, 0.3);
        mark.light:SetPoint("CENTER");
        mark.light:SetSize(button:GetWidth() * 1.8, button:GetHeight() * 1.8);
        mark.word = mark:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall");
        mark.word:SetFont(NumberFontNormalSmall:GetFont(), 12, "OUTLINE");
        mark.word:SetPoint("BOTTOM", 0, 2);
        marks[button] = mark;
    end
    if on then
        mark.light:Show();
        mark.word:SetText("On");
        mark.word:SetTextColor(0.4, 1, 0.4);
    else
        mark.light:Hide();
        mark.word:SetText("Off");
        mark.word:SetTextColor(0.75, 0.75, 0.75);
    end
    mark:Show();
end

-- the ability on an action button, by itself or in a macro
local function Held(button)
    if not button.action or not HasAction(button.action) then
        return nil;
    end
    local kind, id, _, spellId = GetActionInfo(button.action);
    if kind == "spell" then
        return spellId and GetSpellInfo(spellId) or GetSpellName(id, BOOKTYPE_SPELL);
    elseif kind == "macro" then
        return (GetMacroSpell(id));
    end
end

local function MarkAction(button)
    Mark(button, tracking[Held(button) or ""]);
end

local function MarkSpell(button)
    local name;
    if SpellBookFrame.bookType ~= BOOKTYPE_PET and _G[button:GetName() .. "IconTexture"]:IsShown() then
        name = GetSpellName(SpellBook_GetSpellID(button:GetID()), BOOKTYPE_SPELL);
    end
    Mark(button, tracking[name or ""]);
end

local function MarkAll()
    for _, bar in ipairs(BARS) do
        for i = 1, 12 do
            local button = _G[bar .. i];
            if button then
                MarkAction(button);
            end
        end
    end
    for i = 1, SPELLS_PER_PAGE do
        local button = _G["SpellButton" .. i];
        if button:IsVisible() then
            MarkSpell(button);
        end
    end
end

-- reads what the client tracks; true if something changed
local function Read()
    local now, changed = {}, false;
    for id = 1, GetNumTrackingTypes() do
        local name, _, active, category = GetTrackingInfo(id);
        if name and category == "spell" then
            now[name] = active and true or false;
            changed = changed or tracking[name] ~= now[name];
        end
    end
    for name in pairs(tracking) do
        changed = changed or now[name] == nil;
    end
    tracking = now;
    return changed;
end

hooksecurefunc("ActionButton_Update", MarkAction);
hooksecurefunc("SpellButton_UpdateButton", MarkSpell);

local events = CreateFrame("Frame");
events:RegisterEvent("PLAYER_ENTERING_WORLD");
events:RegisterEvent("MINIMAP_UPDATE_TRACKING");
events:RegisterEvent("SPELLS_CHANGED");
events:RegisterEvent("UNIT_AURA");
events:RegisterEvent("UPDATE_MACROS");
events:SetScript("OnEvent", function(self, event, unit)
    if event == "UNIT_AURA" and unit ~= "player" then
        return;
    end
    if Read() or event == "UPDATE_MACROS" then
        MarkAll();
    end
end);
