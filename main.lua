local api = require("api")
-- The game's addon list displays descriptions in a fixed-width column.
local addon = {name="Costume Guide",author="Mazrim",version="1.0.0",
    desc="Plan costume and undies stats."}
local window,active=nil,false
function addon.OnLoad()
    if active then return end
    local stage="modules"
    local ok,ui,reason=pcall(function()
        local Store = require("mazrim_costume_guide/store")
        local UI = require("mazrim_costume_guide/ui")
        local Inventory = require("mazrim_costume_guide/inventory")
        stage="saved settings"
        local store=Store.open(api)
        stage="inventory reader"
        local inventory=Inventory.new(api,{equipSlots=EQUIP_SLOT})
        stage="build library and guide window"
        return UI.new(api,store,inventory)
    end)
    if ok and ui then
        window,active=ui,true
        api.Log:Info("Costume Guide ready. Open it from costume synthesis or Addon Settings.")
        return
    end
    window,active=nil,false
    local detail=tostring(ok and reason or ui)
    api.Log:Err("Costume Guide could not load ("..stage.."): "..detail)
end
function addon.OnSettingToggle()if active then window:Toggle()end end
function addon.OnUnload()
    active=false
    if window then window:Destroy()end
    window=nil
end
return addon
