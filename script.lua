script_name('Aztec Helper (No-GUI Edition)')
script_author('Fixed by Assistant')
script_description('FPS optimizer and key binds. Saves settings to INI file.')
script_version('3.2') -- Полностью исправлена работа с .ini файлом

require "lib.moonloader"
local inicfg = require 'inicfg' -- Библиотека для работы с .ini файлами
local sampev = require 'lib.samp.events'
local vkeys = require 'vkeys'
local memory = require 'memory'

-- ИСПРАВЛЕНО: Указан правильный путь к конфиг-файлу, который поймет inicfg
local INI_PATH = "config/Aztec Helper Settings.ini"

-- Переменные
local original_draw_distance, original_shadows, original_clouds, original_rain
local fps_mode_active = false
local current_reset_method = 'jump' -- Значение по умолчанию

function main()
    if not isSampLoaded() or not isSampfuncsLoaded() then return end
    while not isSampAvailable() do wait(100) end
    
    load_config() -- Загружаем настройки
    save_original_settings()
    
    sampRegisterChatCommand('fpsup', cmd_fps_up)
    sampRegisterChatCommand('fpsdef', cmd_fps_default)
    sampRegisterChatCommand('fpsstatus', cmd_fps_status)
    sampRegisterChatCommand('sbiv', cmd_set_sbiv)
    
    sampAddChatMessage('{00BFFF}[Aztec Helper]: {FFFFFF}Загружен. Настройки сохранены.', -1)
    sampAddChatMessage('{00BFFF}[Info]: {FFFFFF}Текущий сбив: {00FF00}'..current_reset_method..'{FFFFFF}. Используйте /sbiv для смены.', -1)
    sampAddChatMessage('{00BFFF}[Binds]: {FFFFFF}1 - /rec 1 | F2 - /armour | Q - сбить анимацию', -1)
    
    while true do
        wait(0)
        handle_key_binds()
    end
end

-- ИСПРАВЛЕНО: Полностью переписанная, простая и рабочая функция загрузки
function load_config()
    local config = inicfg.load(nil, INI_PATH)

    -- Если конфига нет, создаем его с настройками по умолчанию и выходим
    if not config then
        save_config()
        return
    end
    
    -- Если конфиг есть, читаем из него настройки
    if config.Settings and config.Settings.ResetMethod then
        local saved_method = config.Settings.ResetMethod
        if saved_method == 'jump' or saved_method == 'force' or saved_method == 'classic' or saved_method == 'move' then
            current_reset_method = saved_method
        end
    else
        -- Если в конфиге нет нужных полей, перезаписываем его
        save_config()
    end
end

function save_config()
    local config_to_save = {
        Settings = {
            ResetMethod = current_reset_method
        }
    }
    inicfg.save(config_to_save, INI_PATH)
end

function cmd_set_sbiv(arg)
    local method = tostring(arg or ""):lower()
    
    if method == 'jump' or method == 'force' or method == 'classic' or method == 'move' then
        current_reset_method = method
        sampAddChatMessage('{00BFFF}[Aztec Helper]: {FFFFFF}Метод сбива изменен на: {00FF00}' .. current_reset_method, -1)
        save_config()
    else
        sampAddChatMessage('{00BFFF}[Aztec Helper]: {FFFFFF}Текущий метод: {00FF00}'..current_reset_method, -1)
        sampAddChatMessage('{FFFF00}Доступные методы: {FFFFFF}jump, force, classic, move', -1)
    end
end

function handle_key_binds()
    if sampIsChatInputActive() or sampIsDialogActive() or isPauseMenuActive() then return end
    if wasKeyPressed(vkeys.VK_1) then sampProcessChatInput('/crypto') end
    if wasKeyPressed(vkeys.VK_F2) then sampSendChat('/armour'); sampAddChatMessage('{00BFFF}[Bind]: {FFFFFF}/armour', -1) end
    if wasKeyPressed(vkeys.VK_Q) then
        if isCharInAnyCar(PLAYER_PED) then return end
        if current_reset_method == 'jump' then sbiv_jump()
        elseif current_reset_method == 'force' then sbiv_force()
        elseif current_reset_method == 'classic' then sbiv_classic()
        elseif current_reset_method == 'move' then sbiv_move()
        end
    end
end

-----------------------------------------------------------
-- СПИСОК ВСЕХ ДОСТУПНЫХ СБИВОВ АНИМАЦИИ --
-----------------------------------------------------------
function sbiv_jump() taskJump(PLAYER_PED, false) end
function sbiv_force() clearCharTasksImmediately(PLAYER_PED) end
function sbiv_classic() clearCharTasksImmediately(PLAYER_PED); taskPlayAnim(PLAYER_PED, "crack", "CRACK", 4.0, false, false, false, false, -1) end
function sbiv_move() local x, y, z = getCharCoordinates(PLAYER_PED); taskGoToCoordAnyMeans(PLAYER_PED, x + 0.1, y, z, 1.2, 0, false, 1) end
-----------------------------------------------------------

function save_original_settings()
    original_draw_distance = memory.getfloat(0xB7C4F0, true); original_shadows = memory.getuint8(0x8D5104, true); original_clouds = memory.getuint8(0xC812D4, true); original_rain = memory.getfloat(0xC812CC, true)
end

function cmd_fps_up()
    memory.setuint8(0x8D5104, 0, true); memory.setfloat(0xC812CC, 0.0, true); memory.setuint8(0xC812D4, 0, true); memory.setfloat(0xB7C4F0, 50.0, true)
    fps_mode_active = true; sampAddChatMessage('{00BFFF}[FPS Boost]: {00FF00}Режим повышения FPS активирован!', -1)
end

function cmd_fps_default()
    if not original_draw_distance then return end
    memory.setuint8(0x8D5104, original_shadows, true); memory.setfloat(0xC812CC, original_rain, true); memory.setuint8(0xC812D4, original_clouds, true); memory.setfloat(0xB7C4F0, original_draw_distance, true)
    fps_mode_active = false; sampAddChatMessage('{00BFFF}[FPS Boost]: {FF0000}Стандартные настройки восстановлены!', -1)
end

function cmd_fps_status()
    local status = fps_mode_active and '{00FF00}ВКЛЮЧЕН' or '{FF0000}ВЫКЛЮЧЕН'
    sampAddChatMessage('{00BFFF}[FPS Status]: {FFFFFF}Режим повышения FPS: ' .. status, -1)
end