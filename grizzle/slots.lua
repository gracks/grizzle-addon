-- Ability slots (doc/grizzle/ability-slots.md). The server keeps a character's slots and belt and refuses
-- everything else; this draws them and asks for changes. Nothing here shows until the server says slots are on.
--
-- The bar is made of our own secure buttons over the stock main bar: the client lets an addon's button cast only from
-- attributes that were set out of combat, which is also the feature's own rule. Changes that arrive in combat (a level
-- up, a refused request) wait for its end. While you control something else (the possess bar) the bar hides and gives
-- the keys back, through Blizzard's state driver, because that must work in combat too.

local PREFIX = "GRZ_SLOTS";
local MAX_ABILITIES, MAX_BELT, ROW = 24, 8, 12;
local SIZE, GAP = 36, 6;

local on = false;           -- as applied to the buttons
local abilities = {};       -- slot -> spell ID, false for an empty slot; its length is the number of slots
local belt = {};            -- slot -> item ID, the same
local needsSlot = {};       -- spell name -> true
local needsStealth = {};    -- spell name -> true: it can share a slot with an ability that doesn't
local prepared = {};        -- spell name and rank -> slot
local incoming = {};        -- the state being received
local waiting;              -- a state to apply when combat ends

local function Ask(...)
    SendAddonMessage(PREFIX, strjoin("\t", ...), "WHISPER", UnitName("player"));
end

local LOCKED = "You can't change your bar or belt in combat.";

local function Error(text)
    UIErrorsFrame:AddMessage(text, 1, 0.1, 0.1, 1);
end

-- the name that the spell functions take for exactly this rank
local function WithRank(name, rank)
    if not name then
        return nil;
    end
    if rank and rank ~= "" then
        return name .. "(" .. rank .. ")";
    end
    return name:find("%(") and name .. "()" or name;
end

local function FullName(id)
    return WithRank(GetSpellInfo(id));
end

local function PickUpSpell(id)
    local i = 1;
    while GetSpellName(i, BOOKTYPE_SPELL) do
        local link = GetSpellLink(i, BOOKTYPE_SPELL);
        if link and tonumber(link:match("spell:(%d+)")) == id then
            PickupSpell(i, BOOKTYPE_SPELL);
            return;
        end
        i = i + 1;
    end
end

-- --- the buttons -------------------------------------------------------------------------------

-- bar: the main row and the state driver; over the stock bar, and over the bar that stances and stealth put on top of it
local bar = CreateFrame("Frame", "GrizzleSlotsBar", MainMenuBar, "SecureHandlerStateTemplate");
bar:SetFrameStrata("HIGH");
bar:SetFrameLevel(30);
bar:SetPoint("BOTTOMLEFT", ActionButton1, "BOTTOMLEFT", -3, -3);
bar:SetSize(ROW * (SIZE + GAP), SIZE + GAP);
bar:EnableMouse(true);
bar:Hide();
local cover = bar:CreateTexture(nil, "BACKGROUND");
cover:SetAllPoints(bar);
cover:SetTexture(0.05, 0.045, 0.04, 1);

local buttons, beltButtons = {}, {};

-- A slot can hold two abilities: its main one, and an opener that works only in Stealth. The key casts by a macro, since the
-- client checks [stealth] as the key goes down, in combat too. What the button shows follows a moment later. A Rogue's Shadow
-- Dance (the third stance) lets openers work as Stealth does.
local isRogue = select(2, UnitClass("player")) == "ROGUE";
local STEALTH = isRogue and "[stealth][stance:3]" or "[stealth]";

local function InStealth()
    return IsStealthed() or (isRogue and GetShapeshiftForm() == 3);
end

local function UpdateButton(self)
    local name = self:GetName();
    local icon, count, hotkey = _G[name .. "Icon"], _G[name .. "Count"], _G[name .. "HotKey"];
    count:SetText("");
    if not self.id then
        icon:Hide();
        self:SetChecked(0);
        _G[name .. "Cooldown"]:Hide();
        hotkey:SetVertexColor(0.6, 0.6, 0.6);
        return;
    end

    local start, duration, enable, usable, noMana;
    if self.isBelt then
        icon:SetTexture(GetItemIcon(self.id));
        start, duration, enable = GetItemCooldown(self.id);
        local have = GetItemCount(self.id);
        usable = have > 0 and IsUsableItem(self.id);
        if not IsEquippedItem(self.id) then
            count:SetText(have);
        end
        self:SetChecked(IsCurrentItem(self.id) and 1 or 0);
    else
        local spell = FullName(self.id);
        icon:SetTexture((select(3, GetSpellInfo(self.id))));
        if spell then
            start, duration, enable = GetSpellCooldown(spell);
            usable, noMana = IsUsableSpell(spell);
            self:SetChecked((IsCurrentSpell(spell) or IsAutoRepeatSpell(spell)) and 1 or 0);
        end
    end
    icon:Show();
    if self.other then
        self.otherIcon.texture:SetTexture((select(3, GetSpellInfo(self.other))));
    end
    if usable then
        icon:SetVertexColor(1, 1, 1);
    elseif noMana then
        icon:SetVertexColor(0.5, 0.5, 1);
    else
        icon:SetVertexColor(0.4, 0.4, 0.4);
    end
    if start then
        CooldownFrame_SetTimer(_G[name .. "Cooldown"], start, duration, enable);
    end
end

-- what the button shows and gives to the cursor: the opener in Stealth, the main ability out of it
local function ShowHalf(self)
    if self.isBelt then
        return;
    end
    local hidden = self.opener and InStealth();
    self.id = hidden and self.opener or self.main;
    self.other = self.opener and (hidden and self.main or self.opener);
    if self.other then self.otherIcon:Show(); else self.otherIcon:Hide(); end
end

local function UpdateAll()
    for _, button in ipairs(buttons) do
        ShowHalf(button);
        UpdateButton(button);
    end
    for _, button in ipairs(beltButtons) do
        UpdateButton(button);
    end
end

-- something for the utility bars (the two stock bars on the right side) was dropped on a slot
local function SendToUtility(what)
    if MultiBarRight:IsShown() then
        Error(what .. " on your utility bar.");
    else
        Error(what .. " on your utility bar. Turn on the right action bar in the Interface options.");
    end
end

-- puts what the cursor holds in this slot; what was there goes to the cursor, as on the stock bars
local function Place(self)
    local kind, id, book = GetCursorInfo();
    local new, old = nil, self.id;
    if kind == "spell" then
        local name = GetSpellName(id, book);
        if not needsSlot[name or ""] then
            SendToUtility((name or "That") .. " goes");
            return;
        elseif self.isBelt then
            Error(name .. " goes on your ability bar.");
            return;
        end
        new = tonumber(GetSpellLink(id, book):match("spell:(%d+)"));
        -- an ability takes the place of one of its own kind; the server works out the same (SetAbility)
        old = self.main;
        if old and needsStealth[name] ~= needsStealth[GetSpellInfo(old)] then
            old = needsStealth[name] and self.opener or nil;
        end
    elseif kind == "macro" or kind == "companion" then
        SendToUtility(kind == "macro" and "Macros go" or "Mounts and companions go");
        return;
    elseif kind == "item" and self.isBelt then
        new = id;
    else
        Error(self.isBelt and "Only items go on your belt." or "Items go on your belt or your utility bar.");
        return;
    end
    ClearCursor();
    Ask(self.isBelt and "beltset" or "set", self.slot, new);
    if old and old ~= new then
        if self.isBelt then
            PickupItem(old);
        else
            PickUpSpell(old);
        end
    end
end

local function Lift(self)
    if InCombatLockdown() then
        Error(LOCKED);
        return;
    end
    if not self.id or (LOCK_ACTIONBAR == "1" and not IsModifiedClick("PICKUPACTION")) then
        return;
    end
    if self.isBelt then
        PickupItem(self.id);
    else
        PickUpSpell(self.id);
    end
    if self.isBelt then
        Ask("beltclear", self.slot);
    else
        Ask("clear", self.slot, self.opener and self.id == self.opener and 1 or 0);
    end
end

local function SetAction(self)
    if self.isBelt then
        self:SetAttribute("type", self.id and "item" or nil);
        self:SetAttribute("item", self.id and "item:" .. self.id or nil);
        return;
    end
    self:SetAttribute("type", self.main and (self.opener and "macro" or "spell") or nil);
    self:SetAttribute("spell", self.main or nil);
    if self.main and self.opener then              -- button:2: a right click casts on yourself, as on the other buttons
        local main = FullName(self.main);
        self:SetAttribute("macrotext", "/cast " .. STEALTH .. " " .. FullName(self.opener) .. "; [button:2,target=player] " .. main .. "; " .. main);
    end
end

local function MakeButton(name, slot, isBelt)
    local button = CreateFrame("CheckButton", name, bar, "SecureActionButtonTemplate,ActionButtonTemplate");
    button.slot, button.isBelt = slot, isBelt;     -- the server counts slots from 0
    button:RegisterForClicks("AnyUp");
    button:RegisterForDrag("LeftButton", "RightButton");
    button:SetAttribute("unit2", "player");        -- a right click casts on yourself, as on the stock bars
    local back = button:CreateTexture(nil, "BACKGROUND");
    back:SetPoint("TOPLEFT", -2, 2);
    back:SetPoint("BOTTOMRIGHT", 2, -2);
    if isBelt then                                 -- brown leather, so it doesn't look like more ability slots
        back:SetTexture(0.2, 0.11, 0.05, 1);
        _G[name .. "NormalTexture"]:SetVertexColor(1, 0.7, 0.35);
    else
        back:SetTexture(0.05, 0.045, 0.04, 1);
    end
    _G[name .. "Icon"]:SetDrawLayer("BORDER");
    if not isBelt then                             -- the ability that shares the slot, small in the corner
        local other = CreateFrame("Frame", nil, button);
        other:SetSize(15, 15);
        other:SetPoint("BOTTOMLEFT", 1, 1);
        other:SetFrameLevel(button:GetFrameLevel() + 2);
        local edge = other:CreateTexture(nil, "BACKGROUND");
        edge:SetAllPoints(other);
        edge:SetTexture(0, 0, 0, 1);
        other.texture = other:CreateTexture(nil, "ARTWORK");
        other.texture:SetPoint("TOPLEFT", 1, -1);
        other.texture:SetPoint("BOTTOMRIGHT", -1, 1);
        other.texture:SetTexCoord(0.08, 0.92, 0.08, 0.92);
        other:Hide();
        button.otherIcon = other;
    end
    button:SetScript("PreClick", function(self)
        self.placing = GetCursorInfo() and not InCombatLockdown();
        if self.placing then
            self:SetAttribute("type", nil);        -- this click drops what the cursor holds; it must not cast too
        end
    end);
    button:SetScript("PostClick", function(self)
        if self.placing then
            self.placing = nil;
            SetAction(self);
            Place(self);
        end
        UpdateButton(self);
    end);
    button:SetScript("OnDragStart", Lift);
    button:SetScript("OnReceiveDrag", function(self)
        if InCombatLockdown() then
            Error(LOCKED);
        else
            Place(self);
        end
    end);
    button:SetScript("OnEnter", function(self)
        GameTooltip_SetDefaultAnchor(GameTooltip, self);
        if self.id then
            GameTooltip:SetHyperlink((self.isBelt and "item:" or "spell:") .. self.id);
        elseif self.isBelt then
            GameTooltip:SetText("Belt");
            GameTooltip:AddLine("In combat, you can only use items that are on your belt.", 1, 1, 1, 1);
        else
            GameTooltip:SetText("Ability Bar");
            GameTooltip:AddLine("Most class abilities work only while they are on this bar. You can't change it in combat.", 1, 1, 1, 1);
        end
        GameTooltip:Show();
    end);
    button:SetScript("OnLeave", function()
        GameTooltip:Hide();
    end);
    button:Hide();
    return button;
end

for i = 1, MAX_ABILITIES do
    local button = MakeButton("GrizzleSlotsButton" .. i, i - 1, false);
    if i == 1 then
        button:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", 3, 3);
    elseif i == ROW + 1 then
        button:SetPoint("BOTTOMLEFT", MultiBarBottomLeft, "BOTTOMLEFT", 0, 0);
    else
        button:SetPoint("LEFT", buttons[i - 1], "RIGHT", GAP, 0);
    end
    buttons[i] = button;
end
for i = 1, MAX_BELT do
    local button = MakeButton("GrizzleBeltButton" .. i, i - 1, true);
    if i == 1 then
        button:SetPoint("BOTTOMLEFT", MultiBarBottomRight, "BOTTOMLEFT", 0, 0);
    else
        button:SetPoint("LEFT", beltButtons[i - 1], "RIGHT", GAP, 0);
    end
    beltButtons[i] = button;
end

-- --- keys --------------------------------------------------------------------------------------

bar:SetAttribute("_onstate-slots", [[
    self:ClearBindings();
    if newstate == "show" then
        for i = 1, self:GetAttribute("keys") or 0 do
            self:SetBindingClick(true, self:GetAttribute("key" .. i), self:GetAttribute("button" .. i));
        end
        self:Show();
    else
        self:Hide();
    end
]]);

local lastKeys;

-- The client writes most special keys out in full ("Left Arrow", "Middle Mouse"), too long for a button.
local SHORT = { LEFT = "Lt", RIGHT = "Rt", UP = "Up", DOWN = "Dn", SPACE = "Spc", BACKSPACE = "Bsp", ENTER = "Ent", ESCAPE = "Esc",
                CAPSLOCK = "Cap", INSERT = "Ins", DELETE = "Del", HOME = "Hm", PAGEUP = "PgU", PAGEDOWN = "PgD", NUMLOCK = "NL",
                MOUSEWHEELUP = "WU", MOUSEWHEELDOWN = "WD", NUMPADDIVIDE = "N/", NUMPADMULTIPLY = "N*", NUMPADMINUS = "N-",
                NUMPADPLUS = "N+", NUMPADDECIMAL = "N." };

local function ShortKey(binding)
    local modifiers, key = binding:match("^(.*%-)(.+)$");  -- "SHIFT--" is Shift with the minus key
    if not key then
        modifiers, key = "", binding;
    end
    modifiers = modifiers:gsub("CTRL", "c"):gsub("SHIFT", "s"):gsub("ALT", "a");
    local pad, mouse = key:match("^NUMPAD(%d)$"), key:match("^BUTTON(%d+)$");
    return modifiers .. (SHORT[key] or pad and "N" .. pad or mouse and "M" .. mouse or GetBindingText(key, "KEY_", 1));
end

local DEFAULT_KEYS = { "1", "2", "3", "4", "5", "6", "7", "8", "9", "0", "-", "=" };

local function IsUtilityKey(key)
    return (GetBindingAction(key) or ""):find("^MULTIACTIONBAR[34]BUTTON") ~= nil;
end

-- a key that a button of the game already has: an action bar's, a stance's, a pet's, or one with a spell, item, or macro of its own
local function IsButtonKey(key)
    local action = GetBindingAction(key) or "";
    return action:find("ACTIONBUTTON") ~= nil or action:find("^MULTIACTIONBAR") ~= nil or action:find("^SHAPESHIFTBUTTON") ~= nil
        or action:find("^CLICK ") ~= nil or action:find("^SPELL ") ~= nil or action:find("^ITEM ") ~= nil or action:find("^MACRO ") ~= nil;
end

-- A slot without a key of its own gets a modifier with the first key of the main bar's button in the same place: the first of
-- the modifiers that gives a free key. A key the player gave to another button stays there.
local function SpareKey(i, modifiers, taken)
    local base = IsUtilityKey(DEFAULT_KEYS[i]) and DEFAULT_KEYS[i] or GetBindingKey("ACTIONBUTTON" .. i);
    if not base or (base ~= "-" and base:find("-")) then
        return nil;
    end
    for _, modifier in ipairs(modifiers) do
        local key = modifier .. "-" .. base;
        if not taken[key] and not IsButtonKey(key) then
            return key;
        end
    end
end

local spareKeys = {};       -- the game's name for a slot's key -> the key it has without being bound, for the Key Bindings window

-- setting an override binding fires UPDATE_BINDINGS again, so this does nothing when the keys are the same
local function UpdateKeys(force)
    if not on or InCombatLockdown() then
        return;
    end
    local list, taken, without = {}, {}, {};
    local function Add(button, key)
        tinsert(list, { key, button:GetName() });
        taken[key] = true;
    end
    local function AddOwn(button, command, i, modifiers)
        local keys = { GetBindingKey(command .. i) };
        for _, key in ipairs(keys) do
            Add(button, key);
        end
        _G[button:GetName() .. "HotKey"]:SetText(keys[1] and ShortKey(keys[1]) or "");
        if #keys == 0 and modifiers then
            tinsert(without, { button, command .. i, i, modifiers });
        end
    end
    for i, button in ipairs(buttons) do
        if i <= ROW then
            AddOwn(button, "ACTIONBUTTON", i);
        elseif i <= #abilities then
            AddOwn(button, "MULTIACTIONBAR1BUTTON", i - ROW, { "SHIFT", "ALT" });
        end
    end
    for i, button in ipairs(beltButtons) do
        if i <= #belt then
            AddOwn(button, "MULTIACTIONBAR2BUTTON", i, { "ALT", "SHIFT" });
        end
    end
    wipe(spareKeys);
    for _, slot in ipairs(without) do           -- after every slot has its own keys
        local button, command, i, modifiers = unpack(slot);
        local key = SpareKey(i, modifiers, taken);
        if key then
            Add(button, key);
            spareKeys[command] = key;
            _G[button:GetName() .. "HotKey"]:SetText(ShortKey(key));
        end
    end
    local all = "";
    for _, bind in ipairs(list) do
        all = all .. bind[1] .. "=" .. bind[2] .. ";";
    end
    if all == lastKeys and not force then
        return;
    end
    lastKeys = all;
    ClearOverrideBindings(bar);
    for i, bind in ipairs(list) do
        bar:SetAttribute("key" .. i, bind[1]);
        bar:SetAttribute("button" .. i, bind[2]);
        if bar:GetAttribute("state-slots") == "show" then
            SetOverrideBindingClick(bar, true, bind[1], bind[2]);
        end
    end
    bar:SetAttribute("keys", #list);
end

-- The game's Key Bindings window calls these bars BottomLeft and BottomRight, and shows no key for a slot that has a spare one.
local function MarkBindings()
    if not on or not KEY_BINDINGS_DISPLAYED then       -- the window loads when first opened
        return;
    end
    for i = 1, KEY_BINDINGS_DISPLAYED do
        local button = _G["KeyBindingFrameBinding" .. i .. "Key1Button"];
        local command = button and button:IsVisible() and button.commandName or "";
        local row, slot = command:match("^MULTIACTIONBAR([12])BUTTON(%d+)$");
        if row then
            _G["KeyBindingFrameBinding" .. i .. "Description"]:SetText(row == "1" and "Ability Bar Slot " .. slot + ROW or "Belt Slot " .. slot);
            if not GetBindingKey(command) then
                local spare = spareKeys[command];
                button:SetText((spare and GRAY_FONT_COLOR_CODE .. GetBindingText(spare, "KEY_") or NORMAL_FONT_COLOR_CODE .. NOT_BOUND)
                    .. FONT_COLOR_CODE_CLOSE);
            end
        end
    end
end

local bindingEvents = CreateFrame("Frame");
bindingEvents:RegisterEvent("ADDON_LOADED");
bindingEvents:SetScript("OnEvent", function(self)
    if KeyBindingFrame_Update then
        self:UnregisterAllEvents();
        hooksecurefunc("KeyBindingFrame_Update", MarkBindings);
    end
end);

-- --- the stock bars ----------------------------------------------------------------------------

local STOCK = { "ActionButton", "BonusActionButton", "MultiBarBottomLeftButton", "MultiBarBottomRightButton",
                "MultiBarRightButton", "MultiBarLeftButton" };

-- an ability without a slot looks dark on the stock bars too
hooksecurefunc("ActionButton_UpdateUsable", function(self)
    if not on or not self.action then
        return;
    end
    local kind, bookSlot, _, id = GetActionInfo(self.action);
    local name = kind == "spell" and (id and GetSpellInfo(id) or GetSpellName(bookSlot, BOOKTYPE_SPELL));
    if name and needsSlot[name] and not prepared[name] then
        _G[self:GetName() .. "Icon"]:SetVertexColor(0.2, 0.2, 0.2);
    end
end);

local function IsUtility(button)
    return button.buttonType == "MULTIACTIONBAR3BUTTON" or button.buttonType == "MULTIACTIONBAR4BUTTON";
end

-- the utility bars get the same short key names as ours; the stock text comes back when slots are off
local function LabelStock(self)
    if not IsUtility(self) then
        return;
    end
    local command = self.buttonType;
    local key = GetBindingKey(command .. self:GetID()) or GetBindingKey("CLICK " .. self:GetName() .. ":LeftButton");
    if key then
        _G[self:GetName() .. "HotKey"]:SetText(on and ShortKey(key) or GetBindingText(key, "KEY_", 1));
    end
end
hooksecurefunc("ActionButton_UpdateHotkeys", LabelStock);

-- an empty utility button says what goes there, as an empty slot does
hooksecurefunc("ActionButton_SetTooltip", function(self)
    if on and IsUtility(self) and not HasAction(self.action) then
        GameTooltip_SetDefaultAnchor(GameTooltip, self);        -- the stock tooltip found nothing to show, and closed
        GameTooltip:SetText("Utility Bar");
        GameTooltip:AddLine("For long buffs, mounts, professions, macros, and all other abilities that have a blue-green border in your spellbook. "
            .. "They don't need a place on your ability bar.", 1, 1, 1, 1);
        GameTooltip:Show();
    end
end);

local function UpdateStock()
    for i = 1, ROW do
        LabelStock(_G["MultiBarRightButton" .. i]);
        LabelStock(_G["MultiBarLeftButton" .. i]);
    end
    for _, name in ipairs(STOCK) do
        for i = 1, ROW do
            local button = _G[name .. i];
            if button and button.action and HasAction(button.action) then
                ActionButton_UpdateUsable(button);
            end
        end
    end
end

-- A thin verdigris line around the icon, in place of the stock slot, means "this needs no slot". Old bronze gone green: a
-- bright color would mean something else (equipped, rare, a quest), and brown is the belt's.
local function MakeLine(button)
    local line = CreateFrame("Frame", nil, button);
    line:SetPoint("TOPLEFT", -2, 2);
    line:SetPoint("BOTTOMRIGHT", 2, -2);
    -- from the outside in: a dark edge, the line, a dark edge
    for _, ring in ipairs({ { 0, 1, 0, 0, 0, 1 }, { 1, 2, 0.30, 0.50, 0.46, 1 }, { 3, 1, 0, 0, 0, 0.6 } }) do
        local inset, width, red, green, blue, alpha = unpack(ring);
        for _, side in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
            local edge = line:CreateTexture(nil, "OVERLAY");
            edge:SetTexture(red, green, blue, alpha);
            if side == "TOP" or side == "BOTTOM" then
                local y = side == "TOP" and -inset or inset;
                edge:SetPoint(side .. "LEFT", inset, y);
                edge:SetPoint(side .. "RIGHT", -inset, y);
                edge:SetHeight(width);
            else                                   -- between the other two, so the corners aren't drawn twice
                local x = side == "LEFT" and inset or -inset;
                edge:SetPoint("TOP" .. side, x, -inset - width);
                edge:SetPoint("BOTTOM" .. side, x, inset + width);
                edge:SetWidth(width);
            end
        end
    end
    return line;
end

local function SetLine(button, shown)
    if shown and not button.freeLine then
        button.freeLine = MakeLine(button);
    end
    if button.freeLine then
        if shown then button.freeLine:Show(); else button.freeLine:Hide(); end
    end
    _G[button:GetName() .. "Background"]:SetAlpha(shown and 0 or 1);
end

-- The spellbook: an ability on the bar shows its key (only the rank that is on the bar), one that isn't has a dark icon and a faded name (a dark icon alone
-- hardly shows on one that is gray anyway, like Revenge), and one that needs no slot has a thin line. This only reads and
-- recolors: calling the stock SpellButton_UpdateButton from here would make the client block casting from the spellbook.
local function MarkSpell(self)
    local name = self:GetName();
    local icon, title, rank = _G[name .. "IconTexture"], _G[name .. "SpellName"], _G[name .. "SubSpellName"];
    if not self.slotKey then
        self.slotKey = self:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall");
        self.slotKey:SetFont(NumberFontNormalSmall:GetFont(), 12, "OUTLINE");      -- the stock one has jagged edges
        self.slotKey:SetPoint("TOPRIGHT", -1, -2);
    end
    self.slotKey:SetText("");
    title:SetAlpha(1);
    rank:SetAlpha(1);
    SetLine(self, false);
    if not on or SpellBookFrame.bookType == BOOKTYPE_PET or not icon:IsShown() then
        return;
    end
    local spell, spellRank = GetSpellName(SpellBook_GetSpellID(self:GetID()), BOOKTYPE_SPELL);
    local slot = spell and prepared[WithRank(spell, spellRank)];
    if slot then
        self.slotKey:SetText(_G["GrizzleSlotsButton" .. slot .. "HotKey"]:GetText() or "");
    elseif spell and needsSlot[spell] then
        icon:SetVertexColor(0.35, 0.35, 0.35);
        title:SetAlpha(0.5);
        rank:SetAlpha(0.5);
    elseif spell then
        SetLine(self, true);
    end
end
hooksecurefunc("SpellButton_UpdateButton", MarkSpell);

local function UpdateSpellbook()
    for i = 1, SPELLS_PER_PAGE do
        local button = _G["SpellButton" .. i];
        if button:IsVisible() then
            _G["SpellButton" .. i .. "IconTexture"]:SetVertexColor(1, 1, 1);
            MarkSpell(button);
        end
    end
end

-- While you drag something, the places it belongs glow and the others go dark. Each glows in its own color: the client's blue for
-- the ability bar, leather for the belt, and for the utility bars the verdigris of the line around their abilities in the spellbook.
-- A dark utility button also takes the drop itself and says where the ability goes.
local GLOW = { ability = { 0.6, 0.8, 1 }, belt = { 1, 0.65, 0.3 }, utility = { 0.45, 1, 0.85 } };

local function RefuseDrop()
    local kind, id, book = GetCursorInfo();
    if kind == "spell" then
        Error(GetSpellName(id, book) .. " goes on your ability bar.");
    end
end

local function SetHint(button, hint, place)
    if hint and not button.hint then
        button.hint = CreateFrame("Frame", nil, button);        -- a frame of its own, to lie over the cooldown
        button.hint:SetAllPoints(button);
        button.hint:SetFrameLevel(button:GetFrameLevel() + 3);
        button.hint.texture = button.hint:CreateTexture(nil, "OVERLAY");
        button.hint.texture:SetAllPoints(button.hint);
        button.hint:SetScript("OnReceiveDrag", RefuseDrop);
        button.hint:SetScript("OnMouseDown", RefuseDrop);       -- a click also drops what the cursor holds
    end
    if not hint then
        if button.hint then button.hint:Hide(); end
        return;
    end
    local texture = button.hint.texture;
    if hint == "glow" then                                      -- the client's own light for a button under the mouse
        texture:SetTexture("Interface\\Buttons\\ButtonHilight-Square");
        texture:SetDesaturated(1);
        texture:SetVertexColor(unpack(GLOW[place]));
        texture:SetBlendMode("ADD");
    else
        texture:SetTexture(0, 0, 0, 0.7);
        texture:SetDesaturated(nil);
        texture:SetVertexColor(1, 1, 1);
        texture:SetBlendMode("BLEND");
    end
    button.hint:EnableMouse(place == "utility" and hint == "dark");
    button.hint:Show();
end

-- hints for the ability bar, the belt and the utility bars
local function HintsFor(kind, id, book)
    if not on or InCombatLockdown() then
        return;
    elseif kind == "spell" and book ~= BOOKTYPE_PET then
        if needsSlot[GetSpellName(id, book) or ""] then
            return "glow", "dark", "dark";
        end
        return "dark", "dark", "glow";
    elseif kind == "macro" or kind == "companion" then
        return "dark", "dark", "glow";
    elseif kind == "item" and GetItemSpell(id) then             -- one with a use; out of combat it works from a utility bar too
        return "dark", "glow", nil;
    end
end

local shownHints = "";

local function UpdateHints()
    local abilityHint, beltHint, utilityHint = HintsFor(GetCursorInfo());
    local all = (abilityHint or "") .. "," .. (beltHint or "") .. "," .. (utilityHint or "");
    if all == shownHints then
        return;
    end
    shownHints = all;
    for _, button in ipairs(buttons) do
        SetHint(button, abilityHint, "ability");
    end
    for _, button in ipairs(beltButtons) do
        SetHint(button, beltHint, "belt");
    end
    for i = 1, ROW do
        SetHint(_G["MultiBarRightButton" .. i], utilityHint, "utility");
        SetHint(_G["MultiBarLeftButton" .. i], utilityHint, "utility");
    end
end

-- The two stock bars under the second row and the belt go away with everything on them, or their other slots would look
-- like more of ours. They keep their place in the client's layout, and come back when slots are turned off.
local attic = CreateFrame("Frame", nil, UIParent);
attic:Hide();

local function HideStockRows(hide)
    MultiBarBottomLeft:SetParent(hide and attic or UIParent);
    MultiBarBottomRight:SetParent(hide and attic or UIParent);
end

-- Without the stock Bottom Left Bar the client puts stances and pets where the second row stands. Its setting is only
-- safe to change through this function, and takes a reload to show. The client reads its own settings a moment after
-- login: asked earlier, they look all off, and writing them back would turn the player's other bars off.
local checkIn = 5;          -- seconds until the check; nil once done

local function CheckStockBars()
    if not SHOW_MULTI_ACTIONBAR_1 then
        local _, right, side, side2 = GetActionBarToggles();
        SetActionBarToggles(1, right, side, side2);
        DEFAULT_CHAT_FRAME:AddMessage("|cffffd100Ability slots:|r type /reload once, to make room for the second row.");
    end
end

-- --- the server's state ------------------------------------------------------------------------

local function Apply(state)
    if InCombatLockdown() then
        waiting = state;
        return;
    end
    waiting = nil;
    GrizzleSlots = state;       -- kept, so a reload in the middle of a fight still has a bar

    if not state.on then
        if on then
            on = false;
            lastKeys = nil;
            UnregisterStateDriver(bar, "slots");
            bar:SetAttribute("state-slots", nil);
            ClearOverrideBindings(bar);
            bar:Hide();
            HideStockRows(false);
            UpdateStock();
            UpdateSpellbook();
        end
        return;
    end

    abilities, belt, needsSlot, needsStealth, prepared = state.abilities, state.belt, {}, {}, {};
    for _, id in ipairs(state.known) do
        needsSlot[GetSpellInfo(id) or ""] = true;
    end
    for _, id in ipairs(state.stealthy or {}) do   -- none in a state saved before Dec 28 2026
        needsStealth[GetSpellInfo(id) or ""] = true;
    end
    for i, button in ipairs(buttons) do
        button.main = abilities[i] or nil;
        button.opener = button.main and state.openers and state.openers[i] or nil;
        ShowHalf(button);
        for _, id in ipairs({ button.main, button.opener }) do
            prepared[FullName(id) or ""] = i;
        end
        SetAction(button);
        if i <= #abilities then button:Show(); else button:Hide(); end
    end
    for i, button in ipairs(beltButtons) do
        button.id = belt[i] or nil;
        SetAction(button);
        if i <= #belt then button:Show(); else button:Hide(); end
    end

    local first = not on;
    on = true;
    if first then
        HideStockRows(true);
        RegisterStateDriver(bar, "slots", "[bonusbar:5] hide; [target=vehicle,exists] hide; show");
    end
    UpdateKeys(first);
    UpdateAll();
    UpdateStock();
    UpdateSpellbook();
end

-- "1,0,3" -> { 1, false, 3 }
local function Numbers(text)
    local list = {};
    for number in text:gmatch("%d+") do
        number = tonumber(number);
        tinsert(list, number > 0 and number or false);
    end
    return list;
end

local function Receive(message)
    local what, text = strsplit("\t", message);
    if what == "off" then
        incoming = {};
        Apply({ on = false });
    elseif what == "abilities" then
        incoming = { on = true, known = {}, stealthy = {}, openers = {}, belt = {}, abilities = Numbers(text) };
    elseif not incoming.on then
        return;
    elseif what == "openers" then
        incoming.openers = Numbers(text);
    elseif what == "belt" then
        incoming.belt = Numbers(text);
    elseif what == "known" then
        for id, stealthy in text:gmatch("(%d+)(s?)") do
            tinsert(incoming.known, tonumber(id));
            if stealthy == "s" then
                tinsert(incoming.stealthy, tonumber(id));
            end
        end
    elseif what == "end" then
        Apply(incoming);
        incoming = {};
    end
end

local events = CreateFrame("Frame");
for _, event in ipairs({ "CHAT_MSG_ADDON", "PLAYER_LOGIN", "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED", "UPDATE_BINDINGS",
                         "SPELL_UPDATE_COOLDOWN", "SPELL_UPDATE_USABLE", "CURRENT_SPELL_CAST_CHANGED", "BAG_UPDATE", "BAG_UPDATE_COOLDOWN",
                         "UNIT_INVENTORY_CHANGED", "UPDATE_SHAPESHIFT_FORM", "UPDATE_STEALTH", "PLAYER_TARGET_CHANGED", "START_AUTOREPEAT_SPELL",
                         "STOP_AUTOREPEAT_SPELL" }) do
    events:RegisterEvent(event);
end
events:SetScript("OnEvent", function(_, event, prefix, message, _, sender)
    if event == "CHAT_MSG_ADDON" then
        if prefix == PREFIX and sender == UnitName("player") then
            Receive(message);
        end
        return;
    elseif event == "PLAYER_LOGIN" then
        if GrizzleSlots and GrizzleSlots.on and type(GrizzleSlots.known[1]) == "number" then
            Apply(GrizzleSlots);
        end
        Ask("hello");
        return;
    end
    if event == "PLAYER_REGEN_ENABLED" and waiting then
        Apply(waiting);
    end
    if not on then
        return;
    end
    if event == "UPDATE_BINDINGS" then
        UpdateKeys();
        UpdateSpellbook();
        MarkBindings();
    else
        UpdateAll();
    end
    if event == "PLAYER_REGEN_ENABLED" then
        UpdateKeys();
    end
end);

events:SetScript("OnUpdate", UpdateHints);      -- not the bar's: that one can hide in the middle of a drag

-- out of range: the key turns red, as on the stock bars
local since = 0;
bar:SetScript("OnUpdate", function(_, elapsed)
    if checkIn then
        checkIn = checkIn - elapsed;
        if checkIn <= 0 and #abilities > ROW then
            checkIn = nil;
            CheckStockBars();
        end
    end
    since = since + elapsed;
    if since < 0.2 then
        return;
    end
    since = 0;
    for _, button in ipairs(buttons) do
        if button.id and button:IsShown() then
            local far = UnitExists("target") and IsSpellInRange(FullName(button.id) or "", "target") == 0;
            _G[button:GetName() .. "HotKey"]:SetVertexColor(far and 1 or 0.6, far and 0.1 or 0.6, far and 0.1 or 0.6);
        end
    end
end);
