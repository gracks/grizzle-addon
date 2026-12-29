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
local prepared = {};        -- spell name and rank -> slot
local places = {};          -- spell name and rank -> { side -> slot }, for each side the player put it on
local incoming = {};        -- the state being received
local waiting;              -- a state to apply when combat ends
local loadout;              -- 0 or 1: the one in use; nil until the server says
local itemPlace = {};       -- item ID -> "belt" or "utility", as the server says; "" while it is asked

local function Ask(...)
    SendAddonMessage(PREFIX, strjoin("\t", ...), "WHISPER", UnitName("player"));
end

local LOCKED = "You can't change your bar, belt, or loadout in combat.";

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
bar:SetFrameStrata("DIALOG");      -- above the stock bar of stealth, stances, and forms, which is in HIGH
bar:SetFrameLevel(30);
bar:SetPoint("BOTTOMLEFT", ActionButton1, "BOTTOMLEFT", -3, -3);
bar:SetSize(ROW * (SIZE + GAP), SIZE + GAP);
-- That stock bar also jumps in front of its layer when it shows or is clicked. In front of ours, it took what was dropped there, utility
-- abilities too, and showed its own abilities. The bar while you control something else is the same one: ours hides then.
BonusActionBarFrame:SetToplevel(false);
bar:EnableMouse(true);
bar:Hide();
local cover = bar:CreateTexture(nil, "BACKGROUND");
cover:SetAllPoints(bar);
cover:SetTexture(0.05, 0.045, 0.04, 1);

local buttons, beltButtons = {}, {};

-- A thin verdigris line means "this takes a place on the combat bar": around the abilities in the spellbook that need one, and around
-- the bar's places. Old bronze gone green: a bright color would mean something else (equipped, rare, a quest), and brown is the belt's.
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

-- A Rogue's, a Druid's, and a Warrior's slots have other sides, for Stealth, for a Druid's forms, and for Defensive and Berserker Stance: the same as the normal bar, but for the places
-- the player changed while there. The key of such a place casts by a macro, since the client checks [stealth] and [stance] as the key
-- goes down, in combat too. What the button shows follows a moment later. A Rogue's Shadow Dance (the third stance) counts as Stealth.
-- A Druid who Prowls sees the Stealth side, then the Cat side, then the normal one.
local class = select(2, UnitClass("player"));
local isRogue = class == "ROGUE";
local isDruid = class == "DRUID";
local isWarrior = class == "WARRIOR";
local NORMAL, STEALTH, BEAR, CAT = 0, 1, 2, 3;     -- as the server counts them
local DEFENSIVE, BERSERKER = BEAR, CAT;            -- a Warrior's; the normal bar is that of Battle Stance
local SIDES = isWarrior and { [DEFENSIVE] = "defensive", [BERSERKER] = "berserker" } or { [STEALTH] = "stealth", [BEAR] = "bear", [CAT] = "cat" };
local EMPTY = 1;                                   -- in place of a spell: the player took the normal bar's ability away on this side
local FORMS = { [5487] = BEAR, [9634] = BEAR, [768] = CAT,         -- Bear Form, Dire Bear Form, Cat Form
                [71] = DEFENSIVE, [2458] = BERSERKER };                    -- Defensive Stance, Berserker Stance

-- the number that the client gives the form of this side among those the Druid knows: 0 if it isn't known
local function FormNumber(side)
    for i = 1, GetNumShapeshiftForms() do
        local name = select(2, GetShapeshiftFormInfo(i));
        for id, itsSide in pairs(FORMS) do
            if itsSide == side and name and name == GetSpellInfo(id) then
                return i;
            end
        end
    end
    return 0;
end

-- the side that a change goes to now
local function CurrentSide()
    if isRogue then
        return (IsStealthed() or GetShapeshiftForm() == 3) and STEALTH or NORMAL;
    elseif isDruid and GetShapeshiftForm() > 0 then
        local form = GetShapeshiftForm();
        if form == FormNumber(CAT) then
            return IsStealthed() and STEALTH or CAT;
        elseif form == FormNumber(BEAR) then
            return BEAR;
        end
    elseif isWarrior and GetShapeshiftForm() > 0 then
        for side in pairs(SIDES) do
            if GetShapeshiftForm() == FormNumber(side) then
                return side;
            end
        end
    end
    return NORMAL;
end

-- what a macro asks to know that this side shows; nil if it can't
local function Condition(side)
    if isRogue then
        return "[stealth][stance:3]";
    end
    local form = FormNumber(side == STEALTH and CAT or side);
    return form > 0 and "[stance:" .. form .. (side == STEALTH and ",stealth]" or "]") or nil;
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

-- what the button shows
local function ShowSide(self, side)
    local id = self.sides[side] or (isDruid and side == STEALTH and self.sides[CAT]) or self.main;
    self.id = id ~= EMPTY and id or nil;
end

local function UpdateAll()
    local side = CurrentSide();
    for _, button in ipairs(buttons) do
        ShowSide(button, side);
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
    local side = self.isBelt and NORMAL or CurrentSide();
    if kind == "spell" then
        local name = GetSpellName(id, book);
        if not needsSlot[name or ""] then
            SendToUtility((name or "That") .. " goes");
            return;
        elseif self.isBelt then
            Error(name .. " goes on your combat bar.");
            return;
        end
        new = tonumber(GetSpellLink(id, book):match("spell:(%d+)"));
        if side ~= NORMAL then      -- a place that is still the same as the normal bar's: that ability stays there
            old = self.sides[side] ~= EMPTY and self.sides[side] or nil;
        end
    elseif kind == "macro" or kind == "companion" then
        SendToUtility(kind == "macro" and "Macros go" or "Mounts and companions go");
        return;
    elseif kind == "item" and self.isBelt then
        if itemPlace[id] == "utility" then
            SendToUtility((GetItemInfo(id) or "That") .. " goes");
            return;
        end
        new = id;
    else
        Error(self.isBelt and "Only items go on your belt." or "Items go on your belt or your utility bar.");
        return;
    end
    ClearCursor();
    Ask(self.isBelt and "beltset" or "set", self.slot, new, side);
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
        Ask("clear", self.slot, CurrentSide());     -- on another side, the normal bar's ability shows again; if this was that one, the place is empty there
    end
end

local function SetAction(self)
    if self.isBelt then
        self:SetAttribute("type", self.id and "item" or nil);
        self:SetAttribute("item", self.id and "item:" .. self.id or nil);
        return;
    end
    local parts, stops = {}, "";
    for _, side in ipairs({ STEALTH, CAT, BEAR }) do       -- Stealth first: a Druid who Prowls is in Cat Form too
        local condition = self.sides[side] and Condition(side);
        if condition and self.sides[side] == EMPTY then
            if side == CAT and self.sides[STEALTH] then
                condition = condition:gsub("%]", ",nostealth]");
            end
            stops = stops .. "/stopmacro " .. condition .. "\n";
        elseif condition then
            tinsert(parts, condition .. " " .. FullName(self.sides[side]));
        end
    end
    local isMacro = #parts > 0 or (stops ~= "" and self.main);
    self:SetAttribute("type", isMacro and "macro" or self.main and "spell" or nil);
    self:SetAttribute("spell", self.main or nil);
    if isMacro then                                -- button:2: a right click casts on yourself, as on the other buttons
        if self.main then
            local main = FullName(self.main);
            tinsert(parts, "[button:2,target=player] " .. main);
            tinsert(parts, main);
        end
        self:SetAttribute("macrotext", stops .. "/cast " .. table.concat(parts, "; "));
    end
end

local function MakeButton(name, slot, isBelt)
    local button = CreateFrame("CheckButton", name, bar, "SecureActionButtonTemplate,ActionButtonTemplate");
    button.slot, button.isBelt = slot, isBelt;     -- the server counts slots from 0
    button.sides = {};                             -- the abilities of the other sides, where they differ from the normal one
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
        _G[name .. "NormalTexture"]:SetAlpha(0);
        MakeLine(button);
    end
    _G[name .. "Icon"]:SetDrawLayer("BORDER");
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
            GameTooltip:SetText("Combat Bar");
            GameTooltip:AddLine("Abilities that have a blue-green border in your spellbook work only while they are on this bar. You can't change it in combat.", 1, 1, 1, 1);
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

-- --- loadouts ----------------------------------------------------------------------------------

-- Two of them, each with its combat bar, Stealth side and belt. The control is the stock bar's page arrows and page number, which
-- have no use while our bar covers that one: our own two buttons and number stand on the same places.
local arrows, pageNumber = {}, bar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall");
pageNumber:SetPoint("CENTER", MainMenuBarPageNumber, "CENTER", 0, 0);

local function LoadoutName(i)
    return GrizzleLoadouts and GrizzleLoadouts[i + 1] or "Loadout " .. i + 1;
end

BINDING_HEADER_GRIZZLE_SLOTS = "Veilmoor Combat Bar";
BINDING_NAME_GRIZZLE_LOADOUT = "Change Loadout";

function GrizzleSlots_ChangeLoadout()          -- also the key's (Bindings.xml)
    if not on then
        return;
    elseif InCombatLockdown() then
        Error(LOCKED);
    else
        PlaySound("UChatScrollButton");
        Ask("loadout");
    end
end

local function UpdateArrows(fight)
    pageNumber:SetText((loadout or 0) + 1);
    for _, arrow in ipairs(arrows) do
        arrow:GetNormalTexture():SetDesaturated(fight and 1 or nil);
        arrow:GetNormalTexture():SetVertexColor(fight and 0.5 or 1, fight and 0.5 or 1, fight and 0.5 or 1);
    end
end

local function SaveName(popup)
    local name = strtrim(popup.editBox:GetText());
    GrizzleLoadouts = GrizzleLoadouts or {};
    GrizzleLoadouts[popup.data + 1] = name ~= "" and name or nil;
end

StaticPopupDialogs["GRIZZLE_LOADOUT_NAME"] = {
    text = "Name this loadout:",
    button1 = ACCEPT,
    button2 = CANCEL,
    hasEditBox = 1,
    maxLetters = 20,
    OnShow = function(self)
        self.editBox:SetText(LoadoutName(loadout or 0));
        self.editBox:HighlightText();
        self.editBox:SetFocus();
    end,
    OnAccept = SaveName,
    EditBoxOnEnterPressed = function(self)
        SaveName(self:GetParent());
        self:GetParent():Hide();
    end,
    EditBoxOnEscapePressed = function(self)
        self:GetParent():Hide();
    end,
    timeout = 0,
    whileDead = 1,
    hideOnEscape = 1,
};

for _, way in ipairs({ "Up", "Down" }) do
    local stock, art = _G["ActionBar" .. way .. "Button"], "Interface\\MainMenuBar\\UI-MainMenu-Scroll" .. way .. "Button-";
    local arrow = CreateFrame("Button", "GrizzleLoadout" .. way .. "Button", bar);
    arrow:SetAllPoints(stock);
    arrow:SetHitRectInsets(6, 6, 7, 7);        -- as the stock one: the art is smaller than the button
    arrow:SetNormalTexture(art .. "Up");
    arrow:SetPushedTexture(art .. "Down");
    arrow:SetHighlightTexture(art .. "Highlight", "ADD");
    arrow:RegisterForClicks("LeftButtonUp", "RightButtonUp");
    arrow:SetScript("OnClick", function(_, mouse)
        if mouse == "RightButton" then
            local popup = StaticPopup_Show("GRIZZLE_LOADOUT_NAME");
            if popup then
                popup.data = loadout or 0;
            end
        else
            GrizzleSlots_ChangeLoadout();
        end
    end);
    arrow:SetScript("OnEnter", function(self)
        GameTooltip_SetDefaultAnchor(GameTooltip, self);
        GameTooltip:SetText(LoadoutName(loadout or 0));
        GameTooltip:AddLine("Click to change to " .. LoadoutName(1 - (loadout or 0)) .. ". Each loadout has its own combat bar and belt.", 1, 1, 1, 1);
        GameTooltip:AddLine("Right-click to name this one.", 1, 1, 1, 1);
        GameTooltip:Show();
    end);
    arrow:SetScript("OnLeave", function()
        GameTooltip:Hide();
    end);
    tinsert(arrows, arrow);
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
            _G["KeyBindingFrameBinding" .. i .. "Description"]:SetText(row == "1" and "Combat Bar Slot " .. slot + ROW or "Belt Slot " .. slot);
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
        GameTooltip:AddLine("For food, long buffs, mounts, professions, macros, and all other abilities that have no blue-green border in your spellbook. "
            .. "They don't need a place on your combat bar, and many of them also work in combat.", 1, 1, 1, 1);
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

local function SetLine(button, shown)
    if shown and not button.slotLine then
        button.slotLine = MakeLine(button);
    end
    if button.slotLine then
        if shown then button.slotLine:Show(); else button.slotLine:Hide(); end
    end
end

-- you use these by a click on an enemy or a thing in the world, so they are never missing from a bar
local CLICKED = {};
for _, id in ipairs({ 6603, 2366, 2575, 8613 }) do     -- Auto Attack, Herb Gathering, Mining, Skinning
    CLICKED[GetSpellInfo(id) or ""] = true;
end

-- Is this utility ability on a utility bar that shows, by itself or in a macro, or on the bar of stances and forms? Also its key, and ""
-- for the latter: such a button needs no name of a bar in the spellbook.
local function OnUtilityBar(spell)
    for _, name in ipairs({ "MultiBarRight", "MultiBarLeft" }) do
        for i = 1, _G[name]:IsShown() and ROW or 0 do
            local button = _G[name .. "Button" .. i];
            local kind, bookSlot, _, id;
            if button.action then
                kind, bookSlot, _, id = GetActionInfo(button.action);
            end
            local held;
            if kind == "spell" then
                held = id and GetSpellInfo(id) or GetSpellName(bookSlot, BOOKTYPE_SPELL);
            elseif kind == "macro" then
                held = GetMacroSpell(bookSlot);
            end
            if held == spell then
                return true, GetBindingKey(button.buttonType .. i);
            end
        end
    end
    for i = 1, GetNumShapeshiftForms() do
        if select(2, GetShapeshiftFormInfo(i)) == spell then
            return true, GetBindingKey("SHAPESHIFTBUTTON" .. i), "";
        end
    end
    return false;
end

local ON_SIDE = { stealth = "Stealth", bear = "Bear", cat = "Cat", defensive = "Defensive", berserker = "Berserker" };
-- A Warrior's normal bar is the one for Battle Stance.
local ON_COMBAT_BAR, ON_UTILITY_BAR = isWarrior and "Battle" or "Combat", "Utility";
local ON_NO_BAR = "No Bar";

-- The bar's name for an ability on the combat bar, and the slot whose key to show; nil if it is on none. One on the normal bar says only
-- that: Stealth and the forms show it too, where the player put nothing else. A Warrior's says each stance whose bar the player put it on,
-- since "Battle" alone would sound like the only one, and shows the key for the stance you are in.
local function OnCombatBar(spell)
    local slots = places[spell];
    if not slots then
        return nil;
    end
    local names, first = {}, nil;
    for side = NORMAL, CAT do
        if slots[side] then
            tinsert(names, side == NORMAL and ON_COMBAT_BAR or ON_SIDE[SIDES[side]]);
            first = first or slots[side];
        end
    end
    if isWarrior then
        return #names == 3 and "All Stances" or table.concat(names, ", "), slots[CurrentSide()] or first;
    end
    return (slots[NORMAL] or #names == 1) and names[1] or "Forms", first;
end

-- The spellbook answers two questions at a glance. What is it: the line for an ability that needs a slot, plain for a utility ability, and
-- round for a passive. Is it on a bar: its key on the icon and the bar's name below the rank, or "No Bar" in red, for each rank by itself. Icons stay bright, since the ones on no bar are those you compare. This only reads and
-- recolors: calling the stock SpellButton_UpdateButton from here would make the client block casting from the spellbook.
local function MarkSpell(self)
    local name = self:GetName();
    local icon, title, rank = _G[name .. "IconTexture"], _G[name .. "SpellName"], _G[name .. "SubSpellName"];
    local background, edge = _G[name .. "Background"], _G[name .. "NormalTexture"];
    if not self.slotKey then
        self.slotKey = self:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall");
        self.slotKey:SetFont(NumberFontNormalSmall:GetFont(), 12, "OUTLINE");      -- the stock one has jagged edges
        self.slotKey:SetPoint("TOPRIGHT", -1, -2);
        self.place = self:CreateFontString(nil, "ARTWORK", "SubSpellFont");
        self.place:SetSize(114, 18);                    -- up to the next column: "Defensive, Berserker" is long
        self.place:SetJustifyH("LEFT");
        self.place:SetFont(SubSpellFont:GetFont(), 9);
        self.place:SetShadowColor(0, 0, 0);
        self.place:SetShadowOffset(1, -1);
        self.ring = self:CreateTexture(nil, "ARTWORK");             -- around a passive: hides the light edge painted into the icon
        self.ring:SetPoint("TOPLEFT", -1, 1);
        self.ring:SetPoint("BOTTOMRIGHT", 1, -1);
        self.ring:SetTexture("Interface\\AddOns\\grizzle\\textures\\passive_ring");
    end
    self.slotKey:SetText("");
    self.ring:Hide();
    self.place:Hide();
    background:SetAlpha(1);
    edge:SetAlpha(1);
    SetLine(self, false);
    if SpellBookFrame.bookType == BOOKTYPE_PET or not icon:IsShown() then
        return;
    end
    local id = SpellBook_GetSpellID(self:GetID());
    local spell, spellRank = GetSpellName(id, BOOKTYPE_SPELL);
    if not spell then
        return;
    end
    local hasRank = spellRank and spellRank ~= "";
    icon:SetTexture(GetSpellTexture(id, BOOKTYPE_SPELL));       -- square again, when slots were turned off
    title:SetPoint("LEFT", self, "RIGHT", 4, hasRank and 4 or 2);                  -- as stock has it
    if not on then
        return;
    end

    if IsPassiveSpell(id, BOOKTYPE_SPELL) then
        background:SetAlpha(0);
        edge:SetAlpha(0);
        if pcall(SetPortraitToTexture, icon, GetSpellTexture(id, BOOKTYPE_SPELL)) then     -- cuts it round; an icon of another size stays square
            self.ring:Show();
        end
        title:SetTextColor(NORMAL_FONT_COLOR.r, NORMAL_FONT_COLOR.g, NORMAL_FONT_COLOR.b);
        return;
    end

    local placed, key, where;
    if needsSlot[spell] then
        background:SetAlpha(0);
        SetLine(self, true);
        local slot;
        where, slot = OnCombatBar(WithRank(spell, spellRank));
        placed, key = slot, slot and _G["GrizzleSlotsButton" .. slot .. "HotKey"]:GetText();
    else
        placed, key, where = OnUtilityBar(spell);
        key = key and ShortKey(key);
        where = where or ON_UTILITY_BAR;
    end
    if placed then
        self.slotKey:SetText(key or "");
    end
    if not placed then
        where = CLICKED[spell] and "" or ON_NO_BAR;
    end
    if where ~= "" then
        self.place:SetText(where);
        if not placed then
            self.place:SetTextColor(1, 0.3, 0.22);
        elseif needsSlot[spell] then                   -- a light tone of the line's verdigris, or of the page
            self.place:SetTextColor(0.80, 0.93, 0.89);
        else
            self.place:SetTextColor(0.94, 0.88, 0.75);
        end
        if hasRank then                            -- three lines now: move them up, to stay beside the icon
            title:SetPoint("LEFT", self, "RIGHT", 4, 9);
            self.place:SetPoint("TOPLEFT", rank, "TOPLEFT", 0, -10);
        else
            self.place:SetPoint("TOPLEFT", rank, "TOPLEFT", 0, 0);
        end
        self.place:Show();
    end
end
hooksecurefunc("SpellButton_UpdateButton", MarkSpell);

local function UpdateSpellbook()
    for i = 1, SPELLS_PER_PAGE do
        local button = _G["SpellButton" .. i];
        if button:IsVisible() then
            MarkSpell(button);
        end
    end
end

-- While you drag something, the places it belongs glow and the others go dark. Each glows in its own color: the
-- verdigris of its line for the combat bar, leather for the belt, and the client's blue for the utility bars.
-- A dark utility button also takes the drop itself and says where the ability goes.
local GLOW = { ability = { 0.45, 1, 0.85 }, belt = { 1, 0.65, 0.3 }, utility = { 0.6, 0.8, 1 } };

local function RefuseDrop()
    local kind, id, book = GetCursorInfo();
    if kind == "spell" then
        Error(GetSpellName(id, book) .. " goes on your combat bar.");
    elseif kind == "item" then
        Error((GetItemInfo(id) or "That") .. " goes on your belt.");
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

-- hints for the combat bar, the belt and the utility bars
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
    elseif kind == "item" and GetItemSpell(id) then             -- one with a use
        if not itemPlace[id] then
            itemPlace[id] = "";
            Ask("item", id);
        elseif itemPlace[id] == "belt" then
            return "dark", "glow", "dark";
        elseif itemPlace[id] == "utility" then
            return "dark", "dark", "glow";
        end
    end
end

-- A border around the whole bar that takes what you drag: when all its places are full, the icons hide most of their glow.
local outlines = {};

local function Outline(index, place, shown, first, last)
    local outline = outlines[index];
    if not shown then
        if outline then outline:Hide(); end
        return;
    end
    if not outline then
        outline = CreateFrame("Frame", nil, first:GetParent());
        outline:SetBackdrop({ edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 16 });
        outline:SetBackdropBorderColor(unpack(GLOW[place]));
        outlines[index] = outline;
    end
    outline:SetFrameLevel(first:GetFrameLevel() + 4);          -- over the glow
    outline:ClearAllPoints();
    outline:SetPoint("TOPLEFT", first, "TOPLEFT", -7, 7);
    outline:SetPoint("BOTTOMRIGHT", last, "BOTTOMRIGHT", 7, -7);
    outline:Show();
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
    Outline(1, "ability", abilityHint == "glow", buttons[1], buttons[math.min(ROW, #abilities)]);
    Outline(2, "ability", abilityHint == "glow" and #abilities > ROW, buttons[ROW + 1], buttons[#abilities]);
    Outline(3, "belt", beltHint == "glow" and #belt > 0, beltButtons[1], beltButtons[#belt]);
    Outline(4, "utility", utilityHint == "glow", MultiBarRightButton1, MultiBarRightButton12);
    Outline(5, "utility", utilityHint == "glow", MultiBarLeftButton1, MultiBarLeftButton12);
end

-- The two stock bars under the second row and the belt go away with everything on them, or their other slots would look
-- like more of ours. They keep their place in the client's layout, and come back when slots are turned off.
local attic = CreateFrame("Frame", nil, UIParent);
attic:Hide();

local function HideStockRows(hide)
    MultiBarBottomLeft:SetParent(hide and attic or UIParent);
    MultiBarBottomRight:SetParent(hide and attic or UIParent);
end

-- The client puts stances, pets, and the chat above the Bottom Left Bar while that bar counts as shown, also in the attic. So it only
-- counts as shown while we have a second row, or there would be a gap under them.
local function MakeRoom()
    if InCombatLockdown() then
        return;                 -- again when the fight ends
    end
    local show = SHOW_MULTI_ACTIONBAR_1 and MainMenuBar.state == "player" and (not on or #abilities > ROW);
    if (show and true or false) ~= (MultiBarBottomLeft:IsShown() and true or false) then
        if show then MultiBarBottomLeft:Show(); else MultiBarBottomLeft:Hide(); end
        UIParent_ManageFramePositions();
    end
end

hooksecurefunc("MultiActionBar_Update", MakeRoom);      -- the client shows the bar again at login, after a vehicle, and from its options

-- Without the stock Bottom Left Bar the client puts stances and pets where the second row stands. Its setting is only
-- safe to change through this function, and takes a reload to show. The client reads its own settings a moment after
-- login: asked earlier, they look all off, and writing them back would turn the player's other bars off.
local checkIn = 5;          -- seconds until the check; nil once done

local function CheckStockBars()
    if not SHOW_MULTI_ACTIONBAR_1 then
        local _, right, side, side2 = GetActionBarToggles();
        SetActionBarToggles(1, right, side, side2);
        DEFAULT_CHAT_FRAME:AddMessage("|cffffd100Combat bar:|r type /reload once, to make room for the second row.");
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
            MainMenuBarPageNumber:Show();
            HideStockRows(false);
            MakeRoom();
            UpdateStock();
            UpdateSpellbook();
        end
        return;
    end

    abilities, belt, needsSlot, prepared, places = state.abilities, state.belt, {}, {}, {};
    for _, id in ipairs(state.known) do
        needsSlot[GetSpellInfo(id) or ""] = true;
    end
    local function Place(id, itsSide, slot)
        local spell = FullName(id) or "";
        places[spell] = places[spell] or {};
        places[spell][itsSide] = places[spell][itsSide] or slot;
    end
    local side = CurrentSide();
    for i, button in ipairs(buttons) do
        button.main = abilities[i] or nil;
        button.sides = {};
        for number, name in pairs(SIDES) do
            local id = state[name] and state[name][i];
            if id then
                button.sides[number] = id;
            end
            if id and id ~= EMPTY then
                local spell = FullName(id) or "";
                prepared[spell] = prepared[spell] or i;
                if id ~= button.main then       -- the same one as on the normal bar is not a choice for this side
                    Place(id, number, i);
                end
            end
        end
        ShowSide(button, side);
        SetAction(button);
        if i <= #abilities then button:Show(); else button:Hide(); end
    end
    for i, button in ipairs(buttons) do         -- after all sides: the normal bar's place counts first
        if button.main then
            prepared[FullName(button.main) or ""] = i;
            Place(button.main, NORMAL, i);
        end
    end
    for i, button in ipairs(beltButtons) do
        button.id = belt[i] or nil;
        SetAction(button);
        if i <= #belt then button:Show(); else button:Hide(); end
    end

    local first = not on;
    on = true;
    if first then
        MainMenuBarPageNumber:Hide();
        HideStockRows(true);
        RegisterStateDriver(bar, "slots", "[bonusbar:5] hide; [target=vehicle,exists] hide; show");
    end
    MakeRoom();
    UpdateKeys(first);
    UpdateAll();
    UpdateStock();
    UpdateSpellbook();
    if loadout and state.loadout and loadout ~= state.loadout then
        UIErrorsFrame:AddMessage(LoadoutName(state.loadout), 1, 0.82, 0, 1);
        GameTooltip:Hide();                        -- it may still name the old one
    end
    loadout = state.loadout or loadout;
    UpdateArrows();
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
    local what, text, place = strsplit("\t", message);
    if what == "item" then
        itemPlace[tonumber(text)] = place;
    elseif what == "off" then
        incoming = {};
        Apply({ on = false });
    elseif what == "loadout" then
        incoming = { on = true, loadout = tonumber(text), known = {}, stealth = {}, belt = {}, abilities = {} };
    elseif not incoming.on then
        return;
    elseif what == "abilities" then
        incoming.abilities = Numbers(text);
    elseif what == "stealth" or what == "bear" or what == "cat" or what == "defensive" or what == "berserker" then
        incoming[what] = Numbers(text);
    elseif what == "belt" then
        incoming.belt = Numbers(text);
    elseif what == "known" then
        for id in text:gmatch("%d+") do
            tinsert(incoming.known, tonumber(id));
        end
    elseif what == "end" then
        Apply(incoming);
        incoming = {};
    end
end

local events = CreateFrame("Frame");
for _, event in ipairs({ "CHAT_MSG_ADDON", "VARIABLES_LOADED", "PLAYER_LOGIN", "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED", "UPDATE_BINDINGS",
                         "SPELL_UPDATE_COOLDOWN", "SPELL_UPDATE_USABLE", "CURRENT_SPELL_CAST_CHANGED", "BAG_UPDATE", "BAG_UPDATE_COOLDOWN",
                         "UNIT_INVENTORY_CHANGED", "UPDATE_SHAPESHIFT_FORM", "UPDATE_SHAPESHIFT_FORMS", "UPDATE_STEALTH", "PLAYER_TARGET_CHANGED", "START_AUTOREPEAT_SPELL",
                         "STOP_AUTOREPEAT_SPELL", "ACTIONBAR_SLOT_CHANGED", "UPDATE_MACROS" }) do
    events:RegisterEvent(event);
end
events:SetScript("OnEvent", function(_, event, prefix, message, _, sender)
    if event == "CHAT_MSG_ADDON" then
        if prefix == PREFIX and sender == UnitName("player") then
            Receive(message);
        end
        return;
    elseif event == "VARIABLES_LOADED" then        -- by now the character's saved settings are in, so they can't undo this
        if not GrizzleSpellRanksSet then           -- once for each character: only the best ranks, until the player ticks the spellbook's box
            GrizzleSpellRanksSet = true;
            SetCVar("ShowAllSpellRanks", "0");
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
    if event == "UPDATE_SHAPESHIFT_FORMS" and (isDruid or isWarrior) then
        Apply(waiting or GrizzleSlots);            -- a new form or stance may change the others' numbers in the keys' macros
    elseif event == "UPDATE_BINDINGS" then
        UpdateKeys();
        UpdateSpellbook();
        MarkBindings();
    elseif event == "ACTIONBAR_SLOT_CHANGED" or event == "UPDATE_MACROS" then
        UpdateSpellbook();      -- the utility bars changed
    else
        UpdateAll();
        if event == "UPDATE_SHAPESHIFT_FORM" and isWarrior then
            UpdateSpellbook();  -- the keys are those of the stance
        end
    end
    if event == "PLAYER_REGEN_DISABLED" then
        UpdateArrows(true);     -- InCombatLockdown isn't true yet
    elseif event == "PLAYER_REGEN_ENABLED" then
        MakeRoom();
        UpdateKeys();
        UpdateArrows();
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

-- Beside the buttons of stances, forms, and Stealth: the abilities of your other bars that this one hides and that are on cooldown, with
-- the time left, the first one ready on the left. One that isn't there is ready. Cooldowns of 6 seconds or less stay out: Overpower and
-- Revenge share one of 5, so one of them would blink there all through a fight.
local SHORT = 6;
local hiddenRow = CreateFrame("Frame", nil, bar);       -- hides with the bar, as on a vehicle
hiddenRow:SetSize(1, 1);
hiddenRow.icons = {};

local function HiddenIcon(i)
    local icon = hiddenRow.icons[i];
    if not icon then
        icon = CreateFrame("Frame", nil, hiddenRow);
        icon:SetSize(24, 24);
        icon:SetPoint("LEFT", hiddenRow, "LEFT", (i - 1) * 29, 0);
        local back = icon:CreateTexture(nil, "BACKGROUND");
        back:SetPoint("TOPLEFT", -1, 1);
        back:SetPoint("BOTTOMRIGHT", 1, -1);
        back:SetTexture(0, 0, 0, 1);
        icon.texture = icon:CreateTexture(nil, "ARTWORK");
        icon.texture:SetAllPoints();
        icon.texture:SetVertexColor(0.6, 0.6, 0.6);
        icon.time = icon:CreateFontString(nil, "OVERLAY", "NumberFontNormal");
        icon.time:SetPoint("CENTER", 1, 0);
        icon.time:SetTextColor(NORMAL_FONT_COLOR.r, NORMAL_FONT_COLOR.g, NORMAL_FONT_COLOR.b);
        icon:EnableMouse(true);
        icon:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT");
            GameTooltip:SetText(self.name);
            GameTooltip:AddLine("Not ready. On your " .. self.where .. " bar.", 1, 1, 1);
            GameTooltip:Show();
        end);
        icon:SetScript("OnLeave", function() GameTooltip:Hide(); end);
        icon:SetScript("OnHide", function(self)
            if GameTooltip:IsOwned(self) then
                GameTooltip:Hide();
            end
        end);
        hiddenRow.icons[i] = icon;
    end
    return icon;
end

local function UpdateHidden()
    local forms = GetNumShapeshiftForms();
    local waits, seen = {}, {};
    if on and forms > 0 and (isRogue or isDruid or isWarrior) then
        for _, button in ipairs(buttons) do
            if button.id and button:IsShown() then
                seen[FullName(button.id) or ""] = true;
            end
        end
        local function Look(id, where)
            local spell = id and id ~= EMPTY and FullName(id);
            if not spell or seen[spell] then
                return;
            end
            seen[spell] = true;
            local start, duration = GetSpellCooldown(spell);
            local left = start and start > 0 and duration > SHORT and start + duration - GetTime() or 0;
            if left > 0 then
                tinsert(waits, { id = id, where = where, left = left });
            end
        end
        for i = 1, #abilities do
            local button = buttons[i];
            for side, name in pairs(SIDES) do
                Look(button.sides[side], ON_SIDE[name]);
            end
            Look(button.main, ON_COMBAT_BAR);
        end
        table.sort(waits, function(a, b) return a.left < b.left; end);
        hiddenRow:ClearAllPoints();
        hiddenRow:SetPoint("LEFT", _G["ShapeshiftButton" .. forms], "RIGHT", 12, 0);
    end
    for i, wait in ipairs(waits) do
        local icon = HiddenIcon(i);
        icon.name, icon.where = (GetSpellInfo(wait.id)), wait.where;
        icon.texture:SetTexture((select(3, GetSpellInfo(wait.id))));
        icon.time:SetText(wait.left >= 60 and math.ceil(wait.left / 60) .. "m" or math.ceil(wait.left));
        icon:Show();
    end
    for i = #waits + 1, #hiddenRow.icons do
        hiddenRow.icons[i]:Hide();
    end
end

local sinceHidden = 0;
hiddenRow:SetScript("OnUpdate", function(_, elapsed)
    sinceHidden = sinceHidden + elapsed;
    if sinceHidden >= 0.1 then
        sinceHidden = 0;
        UpdateHidden();
    end
end);
