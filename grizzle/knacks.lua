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

-- Sucker Punch, the Rogue knack (doc/grizzle/rogue.md): while its window is open (the hidden Opening aura, the spell's
-- CasterAuraSpell, SuckerPunch.Window long) and it's off cooldown, every Sucker Punch button on the stock action bars
-- glows and pulses. 3.3.5 has no spell-alert glow of its own, so this draws one: the equipped-item border in gold, over
-- the button. The window shows as the spell being usable (IsUsableSpell is false without its CasterAuraSpell).

local SUCKER_PUNCH = "Sucker Punch";
local BARS = { "ActionButton", "BonusActionButton", "MultiBarBottomLeftButton", "MultiBarBottomRightButton",
               "MultiBarRightButton", "MultiBarLeftButton" };

local glows = {};   -- button -> its glow texture, made on first use

local function IsSuckerPunch(button)
    local slot = button.action or (ActionButton_GetPagedID and ActionButton_GetPagedID(button));
    if not slot or not HasAction(slot) then
        return false;
    end
    local kind, id, _, spellId = GetActionInfo(slot);
    if kind ~= "spell" then
        return false;
    end
    local name = spellId and GetSpellInfo(spellId) or GetSpellName(id, BOOKTYPE_SPELL);
    return name == SUCKER_PUNCH;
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

-- the window is open and the punch is off cooldown (the global cooldown doesn't count)
local function IsOpen()
    local usable, noMana = IsUsableSpell(SUCKER_PUNCH);
    if not usable and not noMana then
        return false;
    end
    local start, duration = GetSpellCooldown(SUCKER_PUNCH);
    return not start or start == 0 or duration <= 1.5;
end

local pulse = CreateFrame("Frame");
pulse:Hide();

local function HideGlows()
    for _, glow in pairs(glows) do
        glow:Hide();
    end
end

-- while open: find the buttons again each frame (bar pages change with stealth and paging), and pulse
pulse:SetScript("OnUpdate", function(self)
    if not IsOpen() then
        self:Hide();
        HideGlows();
        return;
    end
    local alpha = 0.6 + 0.4 * math.sin(GetTime() * 12);
    for _, bar in ipairs(BARS) do
        for i = 1, 12 do
            local button = _G[bar .. i];
            if button then
                if button:IsVisible() and IsSuckerPunch(button) then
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

local opening = CreateFrame("Frame");
opening:RegisterEvent("SPELL_UPDATE_USABLE");
opening:RegisterEvent("SPELL_UPDATE_COOLDOWN");
opening:RegisterEvent("UNIT_AURA");
opening:SetScript("OnEvent", function(_, event, unit)
    if event == "UNIT_AURA" and unit ~= "player" then
        return;
    end
    if IsOpen() then
        pulse:Show();
    end
end);
