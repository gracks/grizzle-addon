-- The character journal (doc/grizzle/journal.md). The server keeps it; this window asks for it a page at a time
-- with an addon whisper to oneself, "GRZ_JOURNAL" "page\t<before id>" (0: the newest), and gets
-- "e\t<id>\t<time>\t<type>\t<text>" for each entry, newest first, then "end\t<1 if older entries remain>".
-- New entries come as "e" lines as they're written. Open it with the book on the character window, /journal,
-- or a key (Key Bindings, Veilmoor).

local PREFIX = "GRZ_JOURNAL";

BINDING_HEADER_GRIZZLE = "Veilmoor";
BINDING_NAME_GRIZZLE_JOURNAL = "Toggle Journal";

-- the tag each entry type shows, by the server's JournalMgr::EntryType: name, color on the dark window, and color on the
-- parchment (dark manuscript inks, each with a contrast of about 3.5 or more against the page). Seven tags, each far from
-- the others in color: Death, Peril, Victory, Treasure, Progression, Discovery, Friend.
local TAGS = {
    [1]  = { "Death",       "ff4040", "8a0a28" },   -- death
    [2]  = { "Progression", "ffff66", "393939" },   -- level gained
    [3]  = { "Progression", "ffff66", "393939" },   -- level lost
    [4]  = { "Progression", "ffff66", "393939" },   -- ability
    [5]  = { "Peril",       "ff8000", "8f4000" },   -- close call
    [6]  = { "Treasure",    "0070dd", "16348c" },   -- loot
    [7]  = { "Victory",     "a335ee", "52207c" },   -- rare killed
    [8]  = { "Treasure",    "0070dd", "16348c" },   -- find
    [9]  = { "Victory",     "a335ee", "52207c" },   -- boss
    [10] = { "Discovery",   "1eff00", "1f5a12" },   -- new zone
    [11] = { "Discovery",   "1eff00", "1f5a12" },   -- roamer sighted
    [12] = { "Victory",     "a335ee", "52207c" },   -- roamer killed
    [13] = { "Discovery",   "1eff00", "1f5a12" },   -- weather
    [14] = { "Discovery",   "1eff00", "1f5a12" },   -- night by a fire
    [15] = { "Friend",      "ff99cc", "84205a" },   -- grouped with a friend
    [16] = { "Friend",      "ff99cc", "84205a" },   -- a friend fell
    [17] = { "Discovery",   "1eff00", "1f5a12" },   -- the first line
    [18] = { "Peril",       "ff8000", "8f4000" },   -- Rotlung
    [19] = { "Victory",     "a335ee", "52207c" },   -- renegade killed
    [20] = { "Peril",       "ff8000", "8f4000" },   -- robbed by a renegade band
    [21] = { "Treasure",    "0070dd", "16348c" },   -- stolen money or pages back
    [22] = { "Discovery",   "1eff00", "1f5a12" },   -- runestone circle
    [23] = { "Discovery",   "1eff00", "1f5a12" },   -- wagon stop
};
local OTHER_TAG = { "Misc", "999999", "4a4234" };

local entries = {};      -- by id
local order = {};        -- ids, newest first
local oldest = nil;      -- the oldest id loaded
local more = false;      -- older entries remain on the server
local asked = false;     -- the first page has been asked for
local waiting = false;   -- a page is on its way

-- --- window ------------------------------------------------------------------------------------

local frame = CreateFrame("Frame", "GrizzleJournalFrame", UIParent);
frame:SetSize(420, 480);
frame:SetPoint("CENTER");
frame:SetFrameStrata("DIALOG");
frame:SetBackdrop({
    bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
    edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
    tile = true, tileSize = 32, edgeSize = 32,
    insets = { left = 11, right = 12, top = 12, bottom = 11 },
});
frame:SetMovable(true);
frame:EnableMouse(true);
frame:RegisterForDrag("LeftButton");
frame:SetScript("OnDragStart", frame.StartMoving);
frame:SetScript("OnDragStop", frame.StopMovingOrSizing);
frame:SetClampedToScreen(true);
frame:Hide();
tinsert(UISpecialFrames, "GrizzleJournalFrame");   -- Escape closes it

-- the page: the quest log's parchment (its UI-QuestDetails textures, as QuestLogDetailFrame shows them), in dark ink.
-- The four textures (256 + 128 wide, 256 + 256 tall) draw a whole frame; only its parchment is used, texture pixels
-- x 48-322 and y 75-414: a soft left margin (the parchment starts at x 21, but its dark band there was too heavy), the
-- top edge, the torn right and bottom edges. If the client has no such texture, the dark window stays.
local PAGE_W, PAGE_H = 420 - 23, 480 - 23;                -- inside the dialog border
local SX, SY = PAGE_W / (322 - 48), PAGE_H / (414 - 75);  -- frame size per texture pixel
local PIECES = {                                          -- file, texture pixels used (left, right, top, bottom), file size
    { "TopLeft",  48, 256, 75, 256, 256 },
    { "TopRight",  0,  66, 75, 256, 128 },
    { "BotLeft",  48, 256,  0, 158, 256 },
    { "BotRight",  0,  66,  0, 158, 128 },
};
local pages = {};
local parchment = true;
for i, p in ipairs(PIECES) do
    -- BORDER, not BACKGROUND: the backdrop (black at 60%) can draw over BACKGROUND textures and darken the page
    local tex = frame:CreateTexture(nil, "BORDER");
    local x = (i % 2 == 1) and 0 or (256 - 48) * SX;
    local y = (i <= 2) and 0 or (256 - 75) * SY;
    tex:SetPoint("TOPLEFT", 11 + x, -12 - y);
    tex:SetSize((p[3] - p[2]) * SX, (p[5] - p[4]) * SY);
    tex:SetTexCoord(p[2] / p[6], p[3] / p[6], p[4] / 256, p[5] / 256);
    parchment = tex:SetTexture("Interface\\QuestFrame\\UI-QuestDetails-" .. p[1]) and parchment;
    pages[i] = tex;
end
if not parchment then
    for _, tex in ipairs(pages) do
        tex:Hide();
    end
end
local INK = { 0.18, 0.12, 0.06 };
local DATE_COLOR = parchment and "4a2e12" or "ffd100";

local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge");
title:SetPoint("TOP", 0, -22);
if parchment then
    title:SetFont("Fonts\\MORPHEUS.TTF", 20);
    title:SetTextColor(INK[1], INK[2], INK[3]);
    title:SetShadowOffset(0, 0);   -- a shadow blurs dark ink, as the game's letters show none
end
title:SetText("Journal");

local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton");
close:SetPoint("TOPRIGHT", -6, -6);

local scroll = CreateFrame("ScrollFrame", "GrizzleJournalScroll", frame, "UIPanelScrollFrameTemplate");
scroll:SetPoint("TOPLEFT", 22, -48);
scroll:SetPoint("BOTTOMRIGHT", -40, 50);

local content = CreateFrame("Frame", nil, scroll);
content:SetSize(350, 10);
scroll:SetScrollChild(content);

-- the entries, in blocks one below the other: the client cuts a single font string off at about 8190 characters
local BLOCK_CHARS = 4000;
local LINE_GAP = 3;
local blocks = {};
local function Block(i)
    if not blocks[i] then
        local text = content:CreateFontString(nil, "OVERLAY", "GameFontHighlight");
        text:SetWidth(350);
        text:SetJustifyH("LEFT");
        text:SetJustifyV("TOP");
        text:SetSpacing(LINE_GAP);
        if parchment then
            text:SetTextColor(INK[1], INK[2], INK[3]);
            text:SetShadowOffset(0, 0);
        end
        blocks[i] = text;
    end
    return blocks[i];
end

local function ShowBlocks(texts)
    local height = 0;
    for i, t in ipairs(texts) do
        local block = Block(i);
        block:SetPoint("TOPLEFT", 0, -height);
        block:SetText(t);
        block:Show();
        height = height + block:GetStringHeight() + LINE_GAP;
    end
    for i = #texts + 1, #blocks do
        blocks[i]:Hide();
    end
    content:SetHeight(height + 4);
    scroll:UpdateScrollChildRect();
end

local older = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate");
older:SetSize(130, 22);
older:SetPoint("BOTTOM", 0, 18);
older:SetText("Older entries");

local function Render()
    local texts = {};   -- full blocks
    local lines = {};   -- the block being filled
    local chars = 0;
    local lastDay;
    for _, id in ipairs(order) do
        local e = entries[id];
        local day = date("%B %d, %Y", e.time);
        if day ~= lastDay then
            if lastDay then
                tinsert(lines, " ");
            end
            tinsert(lines, "|cff" .. DATE_COLOR .. day .. "|r");
            lastDay = day;
        end
        local tag = TAGS[e.type] or OTHER_TAG;
        local line = "|cff" .. (parchment and tag[3] or tag[2]) .. "[" .. tag[1] .. "]|r " .. e.text;
        tinsert(lines, line);
        chars = chars + #line;
        if chars > BLOCK_CHARS then
            tinsert(texts, table.concat(lines, "\n"));
            lines = {};
            chars = 0;
        end
    end
    if #order == 0 then
        lines[1] = waiting and "..." or "The pages are empty.";
    end
    if #lines > 0 then
        tinsert(texts, table.concat(lines, "\n"));
    end
    ShowBlocks(texts);
    if more and not waiting then
        older:Enable();
    else
        older:Disable();
    end
end

local function AskPage(before)
    waiting = true;
    SendAddonMessage(PREFIX, "page\t" .. (before or 0), "WHISPER", UnitName("player"));
    Render();
end

older:SetScript("OnClick", function()
    if oldest then
        AskPage(oldest);
    end
end);

frame:SetScript("OnShow", function()
    title:SetText(UnitName("player") .. "'s Journal");
    if not asked then
        asked = true;
        AskPage(0);
    else
        Render();
    end
end);

function GrizzleJournal_Toggle()
    if frame:IsShown() then
        frame:Hide();
    else
        frame:Show();
    end
end

SLASH_GRIZZLEJOURNAL1 = "/journal";
SlashCmdList["GRIZZLEJOURNAL"] = GrizzleJournal_Toggle;

-- --- the book on the character window -----------------------------------------------------------

local book = CreateFrame("Button", "GrizzleJournalButton", PaperDollFrame);
book:SetSize(28, 28);
book:SetPoint("TOPLEFT", CharacterModelFrame, "TOPLEFT", 4, -4);
book:SetNormalTexture("Interface\\Icons\\INV_Misc_Book_09");
book:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD");
book:SetFrameLevel(CharacterModelFrame:GetFrameLevel() + 2);
book:SetScript("OnClick", GrizzleJournal_Toggle);
book:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT");
    GameTooltip:SetText("Journal");
    GameTooltip:Show();
end);
book:SetScript("OnLeave", function()
    GameTooltip:Hide();
end);

-- --- server messages ---------------------------------------------------------------------------

local function Add(id, time, type, line)
    if entries[id] then
        -- an entry written again (a death that took a level): the new text, in the same place
        entries[id].type = type;
        entries[id].text = line or "";
        return;
    end
    entries[id] = { time = time, type = type, text = line or "" };
    tinsert(order, id);
    table.sort(order, function(a, b) return a > b; end);
    if not oldest or id < oldest then
        oldest = id;
    end
end

local events = CreateFrame("Frame");
events:RegisterEvent("CHAT_MSG_ADDON");
events:SetScript("OnEvent", function(self, event, prefix, message, channel)
    if prefix ~= PREFIX or channel ~= "WHISPER" then
        return;
    end
    local kind, a, b, c, d = strsplit("\t", message or "");
    if kind == "e" then
        local id, time = tonumber(a), tonumber(b);
        if id and time then
            -- a new entry before the first page: the first page brings it
            if asked then
                Add(id, time, tonumber(c), d);
            end
        end
    elseif kind == "end" then
        waiting = false;
        more = a == "1";
    end
    if frame:IsShown() then
        Render();
    end
end);
