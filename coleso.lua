-- Подключаем необходимые библиотеки
local vkeys = require 'vkeys'

-- [[ ИНФОРМАЦИЯ О СКРИПТЕ ]]
script_name("AutoSprint by Хакер Arizona RP")
script_version("5.1 (No-SF Edition)")
script_author("Хакер Arizona RP")

-- [[ ПЕРЕМЕННЫЕ И НАСТРОЙКИ ]]
local script_active = false 
local last_shift_press = 0
local double_press_delay = 0.35

-- [[ RENDER ]]
local font = renderCreateFont('Arial', 10, 5)
local render_text = nil
local render_timer = 0
local render_color = 0xFFFFFFFF

-- [[ СПИСКИ ТРАНСПОРТА ]]
local bike = {
    [481] = true, [509] = true, [510] = true, [14914] = true, [14915] = true, [14916] = true,
    [14917] = true, [15882] = true, [16920] = true, [16994] = true, [16995] = true, [16996] = true
}

-- [[ КЛЮЧЕВЫЕ ID КЛАВИШ ИГРЫ ]]
local GAME_KEY_SPRINT = 16 -- ID клавиши "Спринт"

-- Функция isInputAvailable() была полностью удалена, так как она требует SAMPFUNCS

-- [[ ОСНОВНОЙ КОД ]]
function main()
    -- Сообщение о загрузке
    lua_thread.create(function()
        wait(10000)
        render_color = 0xFF00FF00
        render_timer = os.clock()
    end)

    -- Поток для нажатия клавиш (чтобы не блокировать рендер)
    lua_thread.create(function()
        while true do
            wait(0)
            if script_active then
                setGameKeyState(GAME_KEY_SPRINT, 255)
                wait(10)
                setGameKeyState(GAME_KEY_SPRINT, 0)
            end
        end
    end)

    while true do
        wait(0)

        if render_text and os.clock() - render_timer < 3.0 then
            local sx, sy = getScreenResolution()
            local len = renderGetFontDrawTextLength(font, render_text)
            renderFontDrawText(font, render_text, sx / 2 - len / 2, sy - 150, render_color)
        end

        if not script_active then
            -- --- Блок Активации (без проверки на чат) ---
            if isKeyJustPressed(vkeys.VK_SHIFT) then
                if os.clock() - last_shift_press <= double_press_delay then
                    if isKeyDown(vkeys.VK_W) then
                        local player_ped = PLAYER_PED
                        if player_ped and doesCharExist(player_ped) then
                            local on_foot = isCharOnFoot(player_ped)
                            local on_bike = false

                            if not on_foot then
                                local vehicle = storeCarCharIsInNoSave(player_ped)
                                if vehicle and bike[getCarModel(vehicle)] then
                                    on_bike = true
                                end
                            end

                            if on_foot or on_bike then
                                script_active = true
                                render_color = 0xFF00FF00
                                render_timer = os.clock()
                            end
                        end
                    end
                end
                last_shift_press = os.clock()
            end
        else
            -- --- Блок Деактивации и Действия ---
            local should_deactivate = false
            local reason = ""

            -- Проверка на открытие чата/диалога удалена
            if not isKeyDown(vkeys.VK_W) then
                should_deactivate = true
            elseif isKeyJustPressed(vkeys.VK_SHIFT) then
                if os.clock() - last_shift_press <= double_press_delay then
                    should_deactivate = true
                end
                last_shift_press = os.clock()
            end

            if should_deactivate then
                script_active = false
                render_color = 0xFFFF0000
                render_timer = os.clock()
            end
        end
    end
end