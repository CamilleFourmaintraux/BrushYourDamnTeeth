-- Food that needs chewing, and food that doesn't (soup, mash, yoghurt, jam, drinks...).
-- Shared: the server records chewed meals (toothpicks work after them), and the
-- Experimental edition slows or refuses chewing with missing teeth.
BYDT = BYDT or {}

-- Eat types and name parts of food that needs no chewing. Other mods can add theirs.
BYDT.SOFT_EAT_TYPES = BYDT.SOFT_EAT_TYPES or {
    pot = true, ["2handbowl"] = true, bucket = true, teacup = true,
    candrink = true, popcan = true, glugfood = true,
}
BYDT.SOFT_NAMES = BYDT.SOFT_NAMES or {
    "soup", "stew", "broth", "porridge", "oatmeal", "yoghurt", "yogurt", "icecream", "creamocle",
    "jam", "marmalade", "honey", "pudding", "mash", "smashed", "puree", "compote", "applesauce",
    "babyfood", "custard", "gravy", "syrup", "sauce", "ketchup", "mustard", "mayonnaise",
    "peanutbutter", "butter", "dip_", "milk", "sourcream", "paste", "juice", "smoothie",
}
-- Things that sound soft but are chewed.
BYDT.CHEWED_NAMES = BYDT.CHEWED_NAMES or {
    "cookie", "doughnut", "jellybean", "jellyroll", "sandwich", "butterchunker", "dough",
}

local function call(item, method)
    local ok, value = pcall(function() return item[method](item) end)
    if ok then return value end
    return nil
end

local function smokedOrDrunk(item)
    local ok, smokable = pcall(function() return item:hasTag(ItemTag.SMOKABLE) end)
    if ok and smokable then return true end
    if call(item, "getCustomMenuOption") == getText("ContextMenu_Drink") then return true end
    return string.lower(tostring(call(item, "getEatType") or "")) == "popcan"
end

-- Whether eating this needs teeth.
function BYDT.needsChewing(item)
    if not item or smokedOrDrunk(item) then return false end
    if BYDT.SOFT_EAT_TYPES[string.lower(tostring(call(item, "getEatType") or ""))] then return false end
    local name = string.lower(tostring(call(item, "getType") or ""))
    for _, part in ipairs(BYDT.CHEWED_NAMES) do
        if string.find(name, part, 1, true) then return true end
    end
    for _, part in ipairs(BYDT.SOFT_NAMES) do
        if string.find(name, part, 1, true) then return false end
    end
    return true
end
