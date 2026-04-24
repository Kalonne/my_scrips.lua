script_name("Auto Call")
script_author("Kalonne")
script_version("1.0")

require "lib.moonloader"
local sampev = require "lib.samp.events"
local vkeys = require "vkeys"


local SCRIPT_NAME = "{FFCC00}[Auto Call]{FFFFFF}"
local PHONEBOOK_DIALOG_TITLE = "Òåëåôîííàÿ êíèãà"


local waiting_for_number = false
local phone_number = nil
local need_to_call = false
local need_close_dialog = false
local need_esc_after_number = false

local function press_esc_once()
    setVirtualKeyDown(vkeys.VK_ESCAPE, true)
    wait(50) 
    setVirtualKeyDown(vkeys.VK_ESCAPE, false)
    wait(100) 
    sampAddChatMessage(SCRIPT_NAME .. " Íàæàòà êíîïêà ESC", -1)
end

function main()
    if not isSampLoaded() or not isSampfuncsLoaded() then return end
    while not isSampAvailable() do wait(0) end
    
    sampRegisterChatCommand("cal", cmd_cal)
    sampAddChatMessage(SCRIPT_NAME .. " Ñêğèïò çàãğóæåí. Èñïîëüçóé: /cal [id]", -1)
    
    while true do
        wait(0)
        
        if need_close_dialog then
            wait(200)
            setVirtualKeyDown(vkeys.VK_RETURN, true)
            wait(50)
            setVirtualKeyDown(vkeys.VK_RETURN, false)
            need_close_dialog = false
            sampAddChatMessage(SCRIPT_NAME .. " Äèàëîã çàêğûò (Enter)", -1)
        end
        

        if need_esc_after_number then
            wait(200)
            press_esc_once()
            need_esc_after_number = false
        end

        if need_to_call and phone_number then
            wait(500)
            sampSendChat(string.format("/call %s", phone_number))
            sampAddChatMessage(SCRIPT_NAME .. " Çâîíèì íà íîìåğ: " .. phone_number, 0x00FF00)
            wait(500) 
            press_esc_once()
            need_to_call = false
            phone_number = nil
        end
    end
end

function cmd_cal(params)
    local id = tonumber(params)
    if id == nil then
        sampAddChatMessage(SCRIPT_NAME .. " Èñïîëüçóé: /cal [id]", -1)
        return
    end
    
    waiting_for_number = true
    phone_number = nil
    need_to_call = false
    need_close_dialog = false
    need_esc_after_number = true
    
    sampSendChat(string.format("/number %d", id))
end

function sampev.onShowDialog(dialogId, style, title, button1, button2, text)
    if waiting_for_number and title == PHONEBOOK_DIALOG_TITLE then
        need_close_dialog = true
        return false
    end
    return true
end

function sampev.onServerMessage(color, text)
    if not text then return true end
    
    if waiting_for_number then
        local number = text:match("%{33CCFF%}(%d+)")
        if number and #number >= 3 and #number <= 8 then
            phone_number = number
            waiting_for_number = false
            need_to_call = true
            sampAddChatMessage(SCRIPT_NAME .. " Íîìåğ ïîëó÷åí: " .. phone_number, 0x00FF00)
            need_esc_after_number = false
            return false
        end
    end
    return true
end