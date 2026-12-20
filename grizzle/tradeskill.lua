-- A taller trade-skill window (doc/grizzle/small-features.md): stock 3.3.5 shows 8 recipe rows, and with the category
-- headers in the list that's often 5 recipes. The window grows by up to 8 rows (16 in all), as far as the screen allows,
-- and everything below the list (the divider, the recipe details, the buttons) moves down with it.
-- Blizzard_TradeSkillUI is load-on-demand, so this waits for it.

local MAX_EXTRA_ROWS = 8;
local STOCK_ROWS = 8;
local ROW_HEIGHT = 16;          -- TRADE_SKILL_HEIGHT
local LIST_BOTTOM = -215;       -- frame-relative y: points anchored lower than this sit below the list and move down
local done = false;

local function textureNamed(frame, path)
    for _, region in ipairs({ frame:GetRegions() }) do
        if region:GetObjectType() == "Texture" then
            local file = region:GetTexture();
            if file and file:lower():find(path, 1, true) then
                return region;
            end
        end
    end
end

-- Moves one region or frame down by `extra` if it's anchored to TradeSkillFrame's top below the list.
local function moveDown(object, extra)
    local n = object:GetNumPoints();
    if n == 0 then
        return;
    end
    local points = {};
    local moved = false;
    for i = 1, n do
        local point, relativeTo, relativePoint, x, y = object:GetPoint(i);
        relativeTo = relativeTo or TradeSkillFrame;
        if relativeTo == TradeSkillFrame and relativePoint and relativePoint:find("^TOP") and y and y < LIST_BOTTOM then
            y = y - extra;
            moved = true;
        end
        points[i] = { point, relativeTo, relativePoint, x, y };
    end
    if moved then
        object:ClearAllPoints();
        for _, p in ipairs(points) do
            object:SetPoint(p[1], p[2], p[3], p[4], p[5]);
        end
    end
end

local function enlarge()
    if done or not TradeSkillFrame then
        return;
    end
    done = true;

    -- How many rows fit: the window opens 104 below the screen's top (UIPanelWindows), keep a little margin below it
    local room = UIParent:GetHeight() - 104 - TradeSkillFrame:GetHeight() - 8;
    local rows = math.min(MAX_EXTRA_ROWS, math.floor(room / ROW_HEIGHT));
    if rows < 1 then
        return;
    end
    local extra = rows * ROW_HEIGHT;

    -- Move what sits below the list, before the frame grows (bottom-anchored parts move by themselves)
    for _, region in ipairs({ TradeSkillFrame:GetRegions() }) do
        moveDown(region, extra);
    end
    for _, child in ipairs({ TradeSkillFrame:GetChildren() }) do
        moveDown(child, extra);
    end
    TradeSkillFrame:SetHeight(TradeSkillFrame:GetHeight() + extra);

    -- Background: the top pieces are 256 tall and the bottom ones are anchored to the bottom, so the gap between them
    -- gets the top pieces' lower rows (plain list background) again
    for _, piece in ipairs({ { "ui-classtrainer-topleft", 256 }, { "ui-classtrainer-topright", 128 } }) do
        local top = textureNamed(TradeSkillFrame, piece[1]);
        if top then
            local fill = TradeSkillFrame:CreateTexture(nil, "BACKGROUND");
            fill:SetTexture(top:GetTexture());
            fill:SetWidth(piece[2]);
            fill:SetHeight(extra);
            fill:SetPoint("TOPLEFT", top, "BOTTOMLEFT");
            fill:SetTexCoord(0, 1, (256 - extra) / 256, 1);
        end
    end

    -- The list: more rows, a taller scroll frame, and a longer scroll bar track between its top and bottom caps
    for i = STOCK_ROWS + 1, STOCK_ROWS + rows do
        local button = CreateFrame("Button", "TradeSkillSkill" .. i, TradeSkillFrame, "TradeSkillSkillButtonTemplate");
        button:SetPoint("TOPLEFT", _G["TradeSkillSkill" .. (i - 1)], "BOTTOMLEFT");
        button:Hide();
    end
    TradeSkillListScrollFrame:SetHeight(TradeSkillListScrollFrame:GetHeight() + extra);
    local capTop, capBottom;
    for _, region in ipairs({ TradeSkillListScrollFrame:GetRegions() }) do
        if region:GetObjectType() == "Texture" and (region:GetTexture() or ""):lower():find("ui-classtrainer-scrollbar", 1, true) then
            if region:GetPoint(1) == "TOPLEFT" then
                capTop = region;
            else
                capBottom = region;
            end
        end
    end
    if capTop and capBottom then
        local track = TradeSkillListScrollFrame:CreateTexture(nil, "BACKGROUND");
        track:SetTexture("Interface\\ClassTrainerFrame\\UI-ClassTrainer-ScrollBar");
        track:SetWidth(30);
        track:SetPoint("TOP", capTop, "BOTTOM");
        track:SetPoint("BOTTOM", capBottom, "TOP");
        track:SetTexCoord(0, 0.46875, 0.5, 0.9);
    end
    TRADE_SKILLS_DISPLAYED = STOCK_ROWS + rows;
end

local loader = CreateFrame("Frame");
loader:RegisterEvent("ADDON_LOADED");
loader:SetScript("OnEvent", function(self, event, addonName)
    if addonName == "Blizzard_TradeSkillUI" then
        enlarge();
        self:UnregisterEvent("ADDON_LOADED");
    end
end);
if IsAddOnLoaded("Blizzard_TradeSkillUI") then
    enlarge();
end
