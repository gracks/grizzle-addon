-- The GM command .getpos prints your position as one line, ".go xyz x y z map facing" (cs_misc.cpp). Chat text can't be
-- selected in 3.3.5, so this opens the line in a box, already selected: Ctrl+C, then Esc.

local frame, box;

local function CreateBox()
    frame = CreateFrame("Frame", nil, UIParent);
    frame:SetWidth(420);
    frame:SetHeight(84);
    frame:SetPoint("TOP", 0, -160);
    frame:SetFrameStrata("DIALOG");
    frame:EnableMouse(true);
    frame:SetBackdrop({
        bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
        edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
        tile = true, tileSize = 32, edgeSize = 32,
        insets = { left = 11, right = 12, top = 12, bottom = 11 },
    });

    box = CreateFrame("EditBox", "GrizzleGetPosBox", frame, "InputBoxTemplate");
    box:SetWidth(360);
    box:SetHeight(20);
    box:SetPoint("TOP", 0, -20);
    box:SetAutoFocus(false);
    local function Close()
        box:ClearFocus();
        frame:Hide();
    end
    box:SetScript("OnEscapePressed", Close);
    box:SetScript("OnEnterPressed", Close);
    box:SetScript("OnEditFocusGained", function() box:HighlightText(); end);

    local hint = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall");
    hint:SetPoint("TOP", box, "BOTTOM", 0, -6);
    hint:SetText("Ctrl+C to copy, Esc to close");

    -- For when a click elsewhere took the focus, so Esc no longer reaches the box
    local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton");
    close:SetPoint("TOPRIGHT", -4, -4);
    close:SetScript("OnClick", Close);
end

local events = CreateFrame("Frame");
events:RegisterEvent("CHAT_MSG_SYSTEM");
events:SetScript("OnEvent", function(_, _, message)
    if not message:find("^%.go xyz [%d%.%- ]+$") then
        return;
    end
    if not frame then
        CreateBox();
    end
    frame:Show();
    box:SetText(message);
    box:SetFocus();
    box:HighlightText();
end);
