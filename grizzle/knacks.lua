-- Grizzle knacks (doc/grizzle/knacks.md). Vendetta, the Warrior knack (doc/grizzle/warrior.md): while the Warrior
-- draws (the Drawing aura), a cast-bar-style bar fills over the draw, with a band where the strike peaks. The server sets
-- the aura's length to the next main-hand swing (the peak, at least Vendetta.MinDraw away) plus
-- Vendetta.AutoRelease, so the bar finds the peak from the aura; the window is the peak give or take
-- Vendetta.SweetSpot. Keep AUTO_RELEASE and SWEET_SPOT in step with those settings (defaults 500 and 250 ms).

local DRAW_SPELL_ID = 94861;   -- Drawing (SPELL_VENDETTA_DRAW)
local AUTO_RELEASE = 0.5;      -- seconds from the peak to the release by itself
local SWEET_SPOT = 0.25;       -- seconds either side of the peak
local WIDTH, HEIGHT = 195, 13; -- the stock cast bar's size

local bar = CreateFrame("StatusBar", "GrizzleVendettaBar", UIParent);
bar:SetSize(WIDTH, HEIGHT);
-- exactly where the player's cast bar shows; it follows the cast bar when the UI moves it (extra action bars)
bar:SetPoint("CENTER", CastingBarFrame, "CENTER", 0, 0);
bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar");
bar:SetStatusBarColor(0.75, 0.2, 0.1);
bar:SetMinMaxValues(0, 1);
bar:Hide();

local background = bar:CreateTexture(nil, "BACKGROUND");
background:SetAllPoints(bar);
background:SetTexture(0, 0, 0, 0.5);

local border = bar:CreateTexture(nil, "OVERLAY");
border:SetTexture("Interface\\CastingBar\\UI-CastingBar-Border");
border:SetSize(256, 64);
border:SetPoint("TOP", bar, "TOP", 0, 28);

-- the peak window, over the fill so it shows whether or not the fill has reached it
local band = bar:CreateTexture(nil, "OVERLAY");
band:SetHeight(HEIGHT);
band:SetBlendMode("ADD");

local spark = bar:CreateTexture(nil, "OVERLAY");
spark:SetTexture("Interface\\CastingBar\\UI-CastingBar-Spark");
spark:SetSize(32, 32);
spark:SetBlendMode("ADD");

local label = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall");
label:SetPoint("CENTER", bar, "CENTER", 0, 1);
label:SetText("Vendetta");

-- the draw's start and length, from the aura; nil while not drawing
local start, length;

local function FindDraw()
    for i = 1, 40 do
        local name, _, _, _, _, duration, expirationTime, _, _, _, spellId = UnitAura("player", i, "HELPFUL");
        if not name then
            return nil;
        end
        if spellId == DRAW_SPELL_ID and duration and duration > 0 then
            return expirationTime - duration, duration;
        end
    end
end

local function Place()
    local peak = length - AUTO_RELEASE;
    local from = math.max(0, peak - SWEET_SPOT) / length;
    local to = math.min(length, peak + SWEET_SPOT) / length;
    band:ClearAllPoints();
    band:SetPoint("LEFT", bar, "LEFT", from * WIDTH, 0);
    band:SetWidth(math.max(1, (to - from) * WIDTH));
    return from, to;
end

local bandFrom, bandTo = 0, 0;

bar:SetScript("OnUpdate", function(self)
    local t = (GetTime() - start) / length;
    if t >= 1 then
        self:Hide();
        return;
    end
    self:SetValue(t);
    spark:SetPoint("CENTER", self, "LEFT", t * WIDTH, 0);
    if t < bandFrom then
        band:SetTexture(1, 0.8, 0.2, 0.35);         -- the peak ahead: dim gold
    elseif t <= bandTo then
        band:SetTexture(1, 0.9, 0.4, 0.9);          -- in the peak: bright
    else
        band:SetTexture(0.5, 0.5, 0.5, 0.3);        -- past it: grey
    end
end);

local events = CreateFrame("Frame");
events:RegisterEvent("UNIT_AURA");
events:RegisterEvent("PLAYER_ENTERING_WORLD");
events:SetScript("OnEvent", function(_, event, unit)
    if event == "UNIT_AURA" and unit ~= "player" then
        return;
    end
    start, length = FindDraw();
    if start then
        bandFrom, bandTo = Place();
        bar:Show();
    else
        bar:Hide();
    end
end);

-- Vendetta's tooltip leaves out two things the client would show for a stock strike: "Melee Range" (it targets the
-- Warrior) and the cooldown (the second press uses the same button, so the server starts it, not the spell's data).
-- Two texts of our own stand where the client would put them, right of the rage cost and of the "Next melee" line.
-- Keep COOLDOWN in step with Vendetta.Cooldown.
local VENDETTA = "Vendetta";
local COOLDOWN = 20;           -- seconds

local rangeText, cooldownText;
local extra = CreateFrame("Frame", nil, GameTooltip);
extra:Hide();

local function RightText()
    local text = GameTooltip:CreateFontString(nil, "ARTWORK", "GameTooltipText");
    text:SetTextColor(1, 1, 1);
    text:Hide();
    return text;
end

-- the right edge of `text` at the tooltip's right margin, on the line `left`; the tooltip gets its width only once shown
local function Align(text, left)
    text:ClearAllPoints();
    text:SetPoint("TOPRIGHT", left, "TOPLEFT", GameTooltip:GetWidth() - 20, 0);
end

local costLine, swingLine;
extra:SetScript("OnUpdate", function()
    Align(rangeText, costLine);
    Align(cooldownText, swingLine);
end);

GameTooltip:HookScript("OnTooltipSetSpell", function(self)
    if self:GetSpell() ~= VENDETTA then
        return;
    end
    costLine, swingLine = nil, nil;
    for i = 2, self:NumLines() do
        local line = _G["GameTooltipTextLeft" .. i];
        if line and line:GetText() == SPELL_ON_NEXT_SWING then
            costLine, swingLine = _G["GameTooltipTextLeft" .. (i - 1)], line;
            break;
        end
    end
    if not swingLine then
        return;
    end
    if not rangeText then
        rangeText, cooldownText = RightText(), RightText();
        rangeText:SetText(MELEE_RANGE);
        cooldownText:SetFormattedText(SPELL_RECAST_TIME_SEC, COOLDOWN);
    end
    Align(rangeText, costLine);
    Align(cooldownText, swingLine);
    rangeText:Show();
    cooldownText:Show();
    extra:Show();
end);

GameTooltip:HookScript("OnTooltipCleared", function()
    if rangeText then
        rangeText:Hide();
        cooldownText:Hide();
    end
    extra:Hide();
end);

-- Reactive abilities glow: Sucker Punch, the Rogue knack (doc/grizzle/rogue.md), and the Warrior's Overpower, Victory Rush and Revenge
-- (doc/grizzle/warrior.md, "The reaction cue"). While one can be used and is off cooldown, every button of
-- it on the action bars glows and pulses. 3.3.5 has no spell-alert glow of its own, so this draws one: the equipped-item
-- border in gold, over the button. Whether it is open comes from the client (IsUsableSpell): Sucker Punch needs its
-- hidden Opening aura, Overpower a dodge by the target or Taste for Blood, Revenge a dodge, parry or block, Victory Rush a
-- catch by Brace. The Warrior's three also show their icon beside the character, where the eyes are in a fight: a gold edge around it runs
-- out with the time left. The icon stays still and the button pulses, so only one thing moves.

local SUCKER_PUNCH = GetSpellInfo(94880) or "Sucker Punch";
local OVERPOWER = GetSpellInfo(7384);
local REVENGE = GetSpellInfo(6572);
local TASTE_FOR_BLOOD = GetSpellInfo(60503);
local VICTORY_RUSH = GetSpellInfo(34428);
local REACTIVES = { SUCKER_PUNCH, VICTORY_RUSH, OVERPOWER, REVENGE };

local BARS = { ActionButton = 12, BonusActionButton = 12, MultiBarBottomLeftButton = 12, MultiBarBottomRightButton = 12,
               MultiBarRightButton = 12, MultiBarLeftButton = 12, GrizzleSlotsButton = 24 };

local glows = {};   -- button -> its glow texture, made on first use

-- the reactive ability on this button, or nil
local function Reactive(button)
    local slot = button.action or (ActionButton_GetPagedID and ActionButton_GetPagedID(button));
    if not slot or not HasAction(slot) then
        return nil;
    end
    local kind, id, _, spellId = GetActionInfo(slot);
    if kind ~= "spell" then
        return nil;
    end
    local name = spellId and GetSpellInfo(spellId) or GetSpellName(id, BOOKTYPE_SPELL);
    for _, reactive in ipairs(REACTIVES) do
        if name == reactive then
            return reactive;
        end
    end
end

local function Glow(button)
    local glow = glows[button];
    if not glow then
        glow = button:CreateTexture(nil, "OVERLAY");
        glow:SetTexture("Interface\\Buttons\\UI-ActionButton-Border");
        glow:SetBlendMode("ADD");
        glow:SetVertexColor(1, 0.8, 0.2);
        glow:SetPoint("CENTER", button, "CENTER", 0, 0);
        glow:SetSize(button:GetWidth() * 1.8, button:GetHeight() * 1.8);
        glows[button] = glow;
    end
    return glow;
end

-- it can be used now and is off cooldown (the global cooldown doesn't count). Sucker Punch also counts as open when only
-- the energy is short; the Warrior's need their 5 rage, as an empty rage bar would otherwise light them
local function IsOpen(name)
    local usable, noPower = IsUsableSpell(name);
    if not usable and not (noPower and name == SUCKER_PUNCH) then
        return false;
    end
    local start, duration = GetSpellCooldown(name);
    return not start or start == 0 or duration <= 1.5;
end

-- the icon beside the character
local CUE_ICON, CUE_EDGE = 48, 5;   -- the icon's size and its edge's width
local REACTION_TIME = 5;            -- seconds a dodge, parry or block keeps them open (the server's REACTIVE_TIMER_START)

local VICTORY_TIME = 3;             -- seconds Brace's catch keeps Victory Rush open (Victorious, 32216)
local ICONS = { [OVERPOWER] = 7384, [VICTORY_RUSH] = 34428, [REVENGE] = 6572 };   -- the spell whose icon it shows
local cue = CreateFrame("Frame", "GrizzleReactionCue", UIParent);
cue:SetSize(CUE_ICON + 2 * CUE_EDGE, CUE_ICON + 2 * CUE_EDGE);
cue:SetPoint("LEFT", UIParent, "CENTER", 120, -10);
cue:Hide();

local edge = cue:CreateTexture(nil, "BACKGROUND");
edge:SetAllPoints(cue);
edge:SetTexture(1, 0.81, 0.23);

-- the time gone, as a cooldown's dark sweep in reverse, over the edge only: the icon stands on top of it
local sweep = CreateFrame("Cooldown", nil, cue, "CooldownFrameTemplate");
sweep:SetAllPoints(cue);
sweep:SetReverse(true);

local front = CreateFrame("Frame", nil, cue);
front:SetPoint("CENTER", cue, "CENTER", 0, 0);
front:SetSize(CUE_ICON, CUE_ICON);
front:SetFrameLevel(sweep:GetFrameLevel() + 2);
local icon = front:CreateTexture(nil, "ARTWORK");
icon:SetAllPoints(front);

local shown;            -- the ability the icon shows, or nil
local lastReaction = {};   -- ability -> when its last dodge, parry or block was

-- when the time left started, and how long it is
local function Window(name)
    if name == OVERPOWER then
        local _, _, _, _, _, duration, expires = UnitAura("player", TASTE_FOR_BLOOD or "", nil, "HELPFUL");
        if expires and duration and duration > 0 then
            return expires - duration, duration;
        end
    end
    local now, last = GetTime(), lastReaction[name];
    if name == VICTORY_RUSH then
        return now, VICTORY_TIME;     -- it opens at most once per Brace, so it always starts as the icon shows
    end
    return last and now - last < REACTION_TIME and last or now, REACTION_TIME;
end

local function StartCue(name)
    shown = name;
    icon:SetTexture((select(3, GetSpellInfo(ICONS[name]))));
    sweep:SetCooldown(Window(name));
    cue:Show();
end

local function StopCue()
    shown = nil;
    cue:Hide();
end

local function HideGlows()
    for _, glow in pairs(glows) do
        glow:Hide();
    end
end

local watch = CreateFrame("Frame");
local _, class = UnitClass("player");
if class ~= "WARRIOR" and class ~= "ROGUE" then
    watch:Hide();
end

-- look ten times a second for what is open; while something is, find its buttons again each frame (bar pages change
-- with stances, stealth and paging) and pulse them
local open, anyOpen, sinceLook = {}, false, 0;
watch:SetScript("OnUpdate", function(_, elapsed)
    sinceLook = sinceLook + elapsed;
    if sinceLook >= 0.1 then
        sinceLook = 0;
        local was = anyOpen;
        anyOpen = false;
        for _, name in ipairs(REACTIVES) do
            open[name] = IsOpen(name);
            anyOpen = anyOpen or open[name];
        end
        -- one icon at a time: Victory Rush first, as it closes soonest
        local wanted = open[VICTORY_RUSH] and VICTORY_RUSH or open[OVERPOWER] and OVERPOWER or open[REVENGE] and REVENGE or nil;
        if wanted ~= shown then
            if wanted then
                StartCue(wanted);
            else
                StopCue();
            end
        end
        if was and not anyOpen then
            HideGlows();
        end
    end
    if not anyOpen then
        return;
    end
    local alpha = 0.6 + 0.4 * math.sin(GetTime() * 12);
    for bar, count in pairs(BARS) do
        for i = 1, count do
            local button = _G[bar .. i];
            if button then
                local name = button:IsVisible() and Reactive(button);
                if name and open[name] then
                    local glow = Glow(button);
                    glow:SetAlpha(alpha);
                    glow:Show();
                elseif glows[button] then
                    glows[button]:Hide();
                end
            end
        end
    end
end);

-- a new dodge, parry or block starts the time over; the client only says that the ability is still open
local AVOIDED = { DODGE = true, PARRY = true, BLOCK = true };
if class == "WARRIOR" then
    local fight = CreateFrame("Frame");
    fight:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED");
    fight:SetScript("OnEvent", function(_, _, _, event, source, _, _, dest, _, _, ...)
        local miss, blocked;
        if event == "SWING_MISSED" then
            miss = ...;
        elseif event == "SPELL_MISSED" then
            miss = select(4, ...);
        elseif event == "SWING_DAMAGE" then
            blocked = select(5, ...);
        elseif event == "SPELL_DAMAGE" then
            blocked = select(8, ...);
        else
            return;
        end
        local me, name = UnitGUID("player"), nil;
        if source == me and miss == "DODGE" then
            name = OVERPOWER;
        elseif dest == me and (AVOIDED[miss] or (blocked and blocked > 0)) then
            name = REVENGE;
        end
        if name then
            lastReaction[name] = GetTime();
            if shown == name then
                sweep:SetCooldown(Window(name));
            end
        end
    end);
end
