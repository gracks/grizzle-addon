-- Ability slots, a prototype (doc/grizzle/ability-slots.md). The server keeps a character's slots and belt and refuses
-- everything else; this draws them and asks for changes. Nothing here shows until the server says slots are on.
--
-- The bar is made of our own secure buttons over the stock main bar: the client lets an addon's button cast only from
-- attributes that were set out of combat, which is also the feature's own rule. Changes that arrive in combat (a level
-- up, a refused request) wait for its end. While you control something else (the possess bar) the bar hides and gives
-- the keys back, through Blizzard's state driver, because that must work in combat too.

local PREFIX = "GRZ_SLOTS";
local MAX_ABILITIES, MAX_BELT, ROW = 24, 8, 12;
local SIZE, GAP = 36, 6;
local PORTAL_GROUP = "Teleports and portals";

local on = false;           -- as applied to the buttons
local abilities = {};       -- slot -> spell ID, false for an empty slot; its length is the number of slots
local belt = {};            -- slot -> item ID, the same
local known = {};           -- list of { id, name, portal }
local needsSlot = {};       -- spell name -> true
local prepared = {};        -- spell name -> slot
local incoming = {};        -- the state being received
local waiting;              -- a state to apply when combat ends
local window;
local fighting = false;     -- InCombatLockdown() is still false while PLAYER_REGEN_DISABLED runs

local function Ask(...)
    SendAddonMessage(PREFIX, strjoin("\t", ...), "WHISPER", UnitName("player"));
end

local function Error(text)
    UIErrorsFrame:AddMessage(text, 1, 0.1, 0.1, 1);
end

-- the name that the spell functions take for exactly this rank
local function FullName(id)
    local name, rank = GetSpellInfo(id);
    if not name then
        return nil;
    end
    if rank and rank ~= "" then
        return name .. "(" .. rank .. ")";
    end
    return name:find("%(") and name .. "()" or name;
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

local function UpdateAll()
    for _, button in ipairs(buttons) do
        UpdateButton(button);
    end
    for _, button in ipairs(beltButtons) do
        UpdateButton(button);
    end
end

-- puts what the cursor holds in this slot; what was there goes to the cursor, as on the stock bars
local function Place(self)
    local kind, id, book = GetCursorInfo();
    local new;
    if kind == "spell" and not self.isBelt then
        local link = GetSpellLink(id, book);
        new = link and tonumber(link:match("spell:(%d+)"));
        if not new or not needsSlot[GetSpellInfo(new) or ""] then
            Error("That doesn't need a slot.");
            return;
        end
    elseif kind == "item" and self.isBelt then
        new = id;
    else
        Error(self.isBelt and "Only items go on your belt." or "Only abilities go on your bar.");
        return;
    end
    local old = self.id;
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
    if not self.id or InCombatLockdown() or (LOCK_ACTIONBAR == "1" and not IsModifiedClick("PICKUPACTION")) then
        return;
    end
    if self.isBelt then
        PickupItem(self.id);
    else
        PickUpSpell(self.id);
    end
    Ask(self.isBelt and "beltclear" or "clear", self.slot);
end

local function SetAction(self)
    self:SetAttribute("type", self.id and (self.isBelt and "item" or "spell") or nil);
    self:SetAttribute("spell", not self.isBelt and self.id or nil);
    self:SetAttribute("item", self.isBelt and self.id and "item:" .. self.id or nil);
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
    back:SetTexture(0.05, 0.045, 0.04, 1);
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
        if not InCombatLockdown() then
            Place(self);
        end
    end);
    button:SetScript("OnEnter", function(self)
        if self.id then
            GameTooltip_SetDefaultAnchor(GameTooltip, self);
            GameTooltip:SetHyperlink((self.isBelt and "item:" or "spell:") .. self.id);
            GameTooltip:Show();
        end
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

-- opens the window; stands at the end of the belt
local opener = CreateFrame("Button", "GrizzleSlotsOpener", bar);
opener:SetSize(26, 26);
opener:SetNormalTexture("Interface\\Icons\\INV_Misc_Book_11");
opener:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD");
opener:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP");
    GameTooltip:SetText("Prepare abilities");
    GameTooltip:Show();
end);
opener:SetScript("OnLeave", function()
    GameTooltip:Hide();
end);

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

-- a slot's own keys, or else a modifier with the first key of the main bar's button in the same place
local function AddKeys(list, button, command, i, modifier)
    local keys = { GetBindingKey(command .. i) };
    if #keys == 0 and modifier then
        local base = GetBindingKey("ACTIONBUTTON" .. i);
        if base and (base == "-" or not base:find("-")) then
            keys[1] = modifier .. "-" .. base;
        end
    end
    for _, key in ipairs(keys) do
        tinsert(list, { key, button:GetName() });
    end
    local hotkey = _G[button:GetName() .. "HotKey"];
    hotkey:SetText(keys[1] and GetBindingText(keys[1], "KEY_", 1) or "");
end

-- setting an override binding fires UPDATE_BINDINGS again, so this does nothing when the keys are the same
local function UpdateKeys(force)
    if not on or InCombatLockdown() then
        return;
    end
    local list = {};
    for i, button in ipairs(buttons) do
        if i <= ROW then
            AddKeys(list, button, "ACTIONBUTTON", i);
        elseif i <= #abilities then
            AddKeys(list, button, "MULTIACTIONBAR1BUTTON", i - ROW, "SHIFT");
        end
    end
    for i, button in ipairs(beltButtons) do
        if i <= #belt then
            AddKeys(list, button, "MULTIACTIONBAR2BUTTON", i, "ALT");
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

local function UpdateStock()
    for _, name in ipairs(STOCK) do
        for i = 1, ROW do
            local button = _G[name .. i];
            if button and button.action and HasAction(button.action) then
                ActionButton_UpdateUsable(button);
            end
        end
    end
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

-- --- the window --------------------------------------------------------------------------------

local COLUMNS, CELL_WIDTH, CELL_HEIGHT = 4, 158, 34;
local cells, headings = {}, {};

local function CellClick(self)
    if InCombatLockdown() then
        Error("You can't change your bar or belt in combat.");
        return;
    end
    local slot = prepared[self.name];
    if slot then
        Ask("clear", slot - 1);
        return;
    end
    for _, id in ipairs(abilities) do
        if not id then
            Ask("prepare", self.id);
            return;
        end
    end
    PickUpSpell(self.id);       -- no room: the next click, on a slot, replaces what is there
end

local function MakeCell(i)
    local cell = CreateFrame("Button", nil, window);
    cell:SetSize(CELL_WIDTH, CELL_HEIGHT);
    cell:RegisterForDrag("LeftButton");
    cell:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD");
    cell.icon = cell:CreateTexture(nil, "ARTWORK");
    cell.icon:SetSize(28, 28);
    cell.icon:SetPoint("LEFT", 3, 0);
    cell.label = cell:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall");
    cell.label:SetPoint("LEFT", cell.icon, "RIGHT", 6, 0);
    cell.label:SetPoint("RIGHT", -2, 0);
    cell.label:SetJustifyH("LEFT");
    cell:SetScript("OnClick", CellClick);
    cell:SetScript("OnDragStart", function(self)
        PickUpSpell(self.id);
    end);
    cell:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT");
        GameTooltip:SetHyperlink("spell:" .. self.id);
        GameTooltip:Show();
    end);
    cell:SetScript("OnLeave", function()
        GameTooltip:Hide();
    end);
    cells[i] = cell;
    return cell;
end

local function UpdateWindow()
    if not window or not window:IsShown() then
        return;
    end
    local groups = { { "Not prepared", {} }, { "Prepared", {} }, { PORTAL_GROUP, {} } };
    for _, spell in ipairs(known) do
        tinsert(groups[spell.portal and 3 or prepared[spell.name] and 2 or 1][2], spell);
    end
    local used = 0;
    for _, id in ipairs(abilities) do
        used = used + (id and 1 or 0);
    end
    window.status:SetText(fighting and "In combat: locked" or used .. " of " .. #abilities .. " slots used");

    local n, y = 0, -44;
    for g, group in ipairs(groups) do
        local heading, list = headings[g], group[2];
        if #list == 0 then
            heading:Hide();
        else
            heading:SetText(group[1]);
            heading:SetPoint("TOPLEFT", 20, y);
            heading:Show();
            y = y - 18;
            for i, spell in ipairs(list) do
                n = n + 1;
                local cell = cells[n] or MakeCell(n);
                cell.id, cell.name = spell.id, spell.name;
                cell.label:SetText(spell.name);
                cell.icon:SetTexture((select(3, GetSpellInfo(spell.id))));
                local ready = prepared[spell.name];
                cell.icon:SetDesaturated(not ready);
                cell.icon:SetVertexColor(ready and 1 or 0.6, ready and 1 or 0.6, ready and 1 or 0.6);
                cell.label:SetTextColor(ready and 1 or 0.6, ready and 1 or 0.6, ready and 1 or 0.6);
                cell:ClearAllPoints();
                cell:SetPoint("TOPLEFT", 16 + ((i - 1) % COLUMNS) * CELL_WIDTH, y - math.floor((i - 1) / COLUMNS) * CELL_HEIGHT);
                cell:Show();
            end
            y = y - math.ceil(#list / COLUMNS) * CELL_HEIGHT - 8;
        end
    end
    for i = n + 1, #cells do
        cells[i]:Hide();
    end
    window:SetHeight(-y + 14);
end

local function Toggle()
    if not on then
        return;
    end
    if not window then
        window = CreateFrame("Frame", "GrizzleSlotsWindow", UIParent);
        window:SetWidth(COLUMNS * CELL_WIDTH + 32);
        window:SetPoint("BOTTOM", UIParent, "BOTTOM", 0, 190);
        window:SetFrameStrata("MEDIUM");
        window:SetToplevel(true);
        window:EnableMouse(true);
        window:SetMovable(true);
        window:RegisterForDrag("LeftButton");
        window:SetScript("OnDragStart", window.StartMoving);
        window:SetScript("OnDragStop", window.StopMovingOrSizing);
        window:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background", edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
                             tile = true, tileSize = 32, edgeSize = 32, insets = { left = 11, right = 12, top = 12, bottom = 11 } });
        local title = window:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge");
        title:SetPoint("TOPLEFT", 20, -18);
        title:SetText("Prepare abilities");
        window.status = window:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall");
        window.status:SetPoint("TOPRIGHT", -44, -22);
        CreateFrame("Button", nil, window, "UIPanelCloseButton"):SetPoint("TOPRIGHT", -6, -6);
        for g = 1, 3 do
            headings[g] = window:CreateFontString(nil, "ARTWORK", "GameFontNormal");
        end
        window:SetScript("OnShow", UpdateWindow);
        tinsert(UISpecialFrames, "GrizzleSlotsWindow");     -- Escape closes it
        window:Hide();
    end
    if window:IsShown() then
        window:Hide();
    else
        window:Show();
    end
end

opener:SetScript("OnClick", Toggle);
SLASH_GRIZZLESLOTS1 = "/prepare";
SlashCmdList["GRIZZLESLOTS"] = Toggle;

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
            if window then
                window:Hide();
            end
            UpdateStock();
        end
        return;
    end

    abilities, belt, known, needsSlot, prepared = state.abilities, state.belt, {}, {}, {};
    for _, entry in ipairs(state.known) do
        local name = GetSpellInfo(entry.id);
        if name then
            tinsert(known, { id = entry.id, name = name, portal = entry.portal });
            needsSlot[name] = true;
        end
    end
    table.sort(known, function(a, b) return a.name < b.name; end);
    for i, button in ipairs(buttons) do
        button.id = abilities[i] or nil;
        if button.id then
            prepared[GetSpellInfo(button.id) or ""] = i;
        end
        SetAction(button);
        if i <= #abilities then button:Show(); else button:Hide(); end
    end
    for i, button in ipairs(beltButtons) do
        button.id = belt[i] or nil;
        SetAction(button);
        if i <= #belt then button:Show(); else button:Hide(); end
    end
    opener:ClearAllPoints();
    opener:SetPoint("LEFT", beltButtons[math.max(#belt, 1)], "RIGHT", 10, 0);

    local first = not on;
    on = true;
    if first then
        RegisterStateDriver(bar, "slots", "[bonusbar:5] hide; [target=vehicle,exists] hide; show");
    end
    UpdateKeys(first);
    UpdateAll();
    UpdateStock();
    UpdateWindow();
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
        incoming = { on = true, known = {}, belt = {}, abilities = Numbers(text) };
    elseif not incoming.on then
        return;
    elseif what == "belt" then
        incoming.belt = Numbers(text);
    elseif what == "known" then
        for portal, id in text:gmatch("(p?)(%d+)") do
            tinsert(incoming.known, { id = tonumber(id), portal = portal == "p" });
        end
    elseif what == "end" then
        Apply(incoming);
        incoming = {};
    end
end

local events = CreateFrame("Frame");
for _, event in ipairs({ "CHAT_MSG_ADDON", "PLAYER_LOGIN", "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED", "UPDATE_BINDINGS",
                         "SPELL_UPDATE_COOLDOWN", "SPELL_UPDATE_USABLE", "CURRENT_SPELL_CAST_CHANGED", "BAG_UPDATE", "BAG_UPDATE_COOLDOWN",
                         "UNIT_INVENTORY_CHANGED", "UPDATE_SHAPESHIFT_FORM", "PLAYER_TARGET_CHANGED", "START_AUTOREPEAT_SPELL",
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
        if GrizzleSlots and GrizzleSlots.on then
            Apply(GrizzleSlots);
        end
        Ask("hello");
        return;
    end
    if event == "PLAYER_REGEN_ENABLED" or event == "PLAYER_REGEN_DISABLED" then
        fighting = event == "PLAYER_REGEN_DISABLED";
    end
    if event == "PLAYER_REGEN_ENABLED" and waiting then
        Apply(waiting);
    end
    if not on then
        return;
    end
    if event == "UPDATE_BINDINGS" then
        UpdateKeys();
    else
        UpdateAll();
    end
    if event == "PLAYER_REGEN_ENABLED" or event == "PLAYER_REGEN_DISABLED" then
        UpdateKeys();
        UpdateWindow();
    end
end);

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
