script_name("File Analyzer by Хакер Arizona RP")
script_version("35.6 - Ultimate Stability")
script_author("Хакер Arizona RP")

-- [[ ПОДКЛЮЧЕНИЕ БИБЛИОТЕК ]]
require "lib.moonloader"
local inicfg = require 'inicfg'
local imgui = require "mimgui"
local ffi = require 'ffi'
local encoding = require "encoding"
encoding.default = "CP1251"
u8 = encoding.UTF8

local vkeys_loaded = false
local vkeys = nil
-- [ИСПРАВЛЕНО] Добавлена проверка 'and lib', чтобы скрипт не падал при поврежденном файле vkeys.lua
local pcall_ok, lib = pcall(require, 'vkeys')
if pcall_ok and lib then
    vkeys = lib
    vkeys_loaded = true
end

-- [[ НАСТРОЙКИ И ПУТИ ]]
local config_path = getGameDirectory() .. '\\moonloader\\config\\FileAnalyzer.ini'
local config = inicfg.load(nil, config_path) or {
    main = { theme_id = 0 },
    manual_commands = {},
    command_aliases = {},
    key_bindings = {}
}
if not config.main then config.main = { theme_id = 0 } end
if not config.manual_commands then config.manual_commands = {} end
if not config.command_aliases then config.command_aliases = {} end
if not config.key_bindings then config.key_bindings = {} end

-- [ИСПРАВЛЕНО] Функция сохранения переписана для предотвращения ошибки 'ptree is too deep'
function saveConfig()
    -- Создаем "чистую" таблицу для сохранения, чтобы избежать ошибок с вложенностью
    local clean_config = {
        main = {},
        manual_commands = {},
        command_aliases = {},
        key_bindings = {}
    }
    -- Копируем только простые значения (строки, числа, булевы), которые поддерживает inicfg
    if config.main then
        for k, v in pairs(config.main) do
            if type(v) == 'string' or type(v) == 'number' or type(v) == 'boolean' then
                clean_config.main[k] = v
            end
        end
    end
    if config.manual_commands then
        for k, v in pairs(config.manual_commands) do
            if type(v) == 'string' then
                clean_config.manual_commands[k] = v
            end
        end
    end
    if config.command_aliases then
        for k, v in pairs(config.command_aliases) do
            if type(v) == 'string' then
                clean_config.command_aliases[k] = v
            end
        end
    end
    if config.key_bindings then
        for k, v in pairs(config.key_bindings) do
            if type(v) == 'string' or type(v) == 'number' then
                clean_config.key_bindings[k] = v
            end
        end
    end
    return inicfg.save(clean_config, config_path)
end


if not io.open(config_path, "r") then
    saveConfig()
end

-- [[ ГЛОБАЛЬНЫЕ ПЕРЕМЕННЫЕ ]]
local window_state = imgui.new.bool(false)
local discovered_data = {}
local status_text = "Готов к сканированию..."
local search_text_buffer = imgui.new.char[256]()
local selected_script_index = -1
local manual_cmd_buffer = imgui.new.char[128]()
local gui_error_message = nil
local target_script_for_action = nil
local new_filename_buffer = imgui.new.char[256]()
local show_rename_popup = false
local show_delete_popup = false
local selected_command_for_alias = nil
local alias_buffer = imgui.new.char[128]()
local is_waiting_for_key = false
local command_to_bind = nil
local active_binds = {}

-- [[ ТЕМЫ И СТИЛИ ]]
local theme_names = {
    "Ночной Хакер", "Киберпанк 2077", "Дракула", "Солнечный Ожог", "Матрица",
    "Арктический Синий", "Ретровейв", "Классический Светлый", "Горящая Лава", "Изумрудный Лес",
    "Голубой Кибер", "Стиль на заказ", "Вишневая ночь", "Гламурный Розовый", "Красная",
    "Зеленая", "Nord", "Royal Purple"
}
local theme_id = tonumber(config.main.theme_id) or 0
if theme_id < 0 or theme_id >= #theme_names then theme_id = 0 end
local themes = {}


function isGameFocused()
    if isPauseMenuActive() then return false end
    if sampisDialogActive and sampisDialogActive() then return false end
    if sampisChatInputActive and sampisChatInputActive() then return false end
    if sampGetCursorMode and sampGetCursorMode() ~= 0 then return false end
    return true
end

function scanMoonloaderDirectory()
    status_text = "Идет сканирование..."
    local old_selected_filename = (selected_script_index ~= -1 and discovered_data[selected_script_index]) and discovered_data[selected_script_index].filename or nil
    config = inicfg.load(nil, config_path)
    discovered_data = {}
    selected_script_index = -1
    selected_command_for_alias = nil

    local moonloader_path = getGameDirectory() .. '\\moonloader\\'

    pcall(function()
        for filename in lfs.dir(moonloader_path) do
            if filename:lower():match('^.+(%.lua_?)$') and filename ~= thisScript().name then
                local file_path = moonloader_path .. filename
                local file = io.open(file_path, "r")
                if file then
                    local content = file:read("*a")
                    file:close()
                    local script_info = { filename = filename, full_path = file_path, commands = {}, inis = {}, manual_commands = {} }
                    for cmd in content:gmatch('[sS][aA][mM][pP]?[rR]egisterChatCommand%s*%(%s*["\'](.-)["\']') do if not table.concat(script_info.commands):find(cmd) then table.insert(script_info.commands, cmd) end end
                    for cmd in content:gmatch('[sS][aA][mM][pP]?[rR]egisterChatCommand%s*%(%s*%[%[(.-)%]%]') do if not table.concat(script_info.commands):find(cmd) then table.insert(script_info.commands, cmd) end end
                    for ini in content:gmatch('inicfg.load%s*%(.-,["\'](.-)["\']') do if not table.concat(script_info.inis):find(ini) then table.insert(script_info.inis, ini) end end

                    if config.manual_commands and config.manual_commands[filename] then
                        local commands_string = config.manual_commands[filename]
                        if type(commands_string) == 'string' then
                            for command in commands_string:gmatch("([^,]+)") do
                                table.insert(script_info.manual_commands, command)
                            end
                        end
                    end

                    table.insert(discovered_data, script_info)
                end
            end
        end
        table.sort(discovered_data, function(a, b) return a.filename:lower() < b.filename:lower() end)
        status_text = "Сканирование завершено. Найдено скриптов: " .. #discovered_data

        if old_selected_filename then
            for i, script in ipairs(discovered_data) do
                if script.filename == old_selected_filename then selected_script_index = i; break end
            end
        end
    end)
end

function renderMainWindow()
    local sw, sh = getScreenResolution()
    imgui.SetNextWindowPos(imgui.ImVec2(sw / 2, sh / 2), imgui.Cond.FirstUseEver, imgui.ImVec2(0.5, 0.5))
    imgui.SetNextWindowSize(imgui.ImVec2(950, 700), imgui.Cond.FirstUseEver)

    imgui.Begin(u8"File Analyzer v35.6 by Хакер Arizona RP", window_state, imgui.WindowFlags.MenuBar)

    if imgui.BeginMenuBar() then
        if imgui.ArrowButton('##left_theme', imgui.Dir.Left) then
            theme_id = theme_id - 1; if theme_id < 0 then theme_id = #theme_names - 1 end
            config.main.theme_id = theme_id; themes[theme_id + 1].apply(); saveConfig()
        end
        imgui.SameLine()
        local theme_text = u8(theme_names[theme_id + 1]); local text_width = imgui.CalcTextSize(theme_text).x; local region_width = 150
        imgui.SetCursorPosX(imgui.GetCursorPosX() + (region_width - text_width) * 0.5); imgui.Text(theme_text); imgui.SameLine()
        imgui.SetCursorPosX(imgui.GetCursorPosX() + (region_width - text_width) * 0.5)
        if imgui.ArrowButton('##right_theme', imgui.Dir.Right) then
            theme_id = theme_id + 1; if theme_id >= #theme_names then theme_id = 0 end
            config.main.theme_id = theme_id; themes[theme_id + 1].apply(); saveConfig()
        end
        imgui.EndMenuBar()
    end

    if imgui.Button(u8"Сканировать", imgui.ImVec2(150, 25)) then lua_thread.create(scanMoonloaderDirectory) end
    if imgui.IsItemHovered() then imgui.SetTooltip(u8"Пересканировать папку moonloader") end
    imgui.SameLine(); imgui.Text(u8(status_text)); imgui.Separator()

    local search_text = u8(ffi.string(search_text_buffer)):lower()
    imgui.BeginChild("##script_list", imgui.ImVec2(350, 0), true)
    imgui.Text(u8"Поиск:"); imgui.SameLine()
    imgui.InputTextWithHint("##search", u8"Название скрипта...", search_text_buffer, 256)
    imgui.Separator()

    for i, script_info in ipairs(discovered_data) do
        if search_text == "" or u8(script_info.filename):lower():find(search_text, 1, true) then
            if imgui.Selectable(u8(script_info.filename), selected_script_index == i) then
                selected_script_index = i; selected_command_for_alias = nil; is_waiting_for_key = false
            end
            if imgui.IsItemClicked(1) then
                selected_script_index = i; target_script_for_action = script_info; imgui.OpenPopup("script_context_menu")
            end
        end
    end
    if imgui.BeginPopup("script_context_menu") then
        is_waiting_for_key = false
        imgui.TextDisabled(u8(target_script_for_action.filename)); imgui.Separator()
        if imgui.MenuItem(u8"Открыть файл") then os.execute('notepad.exe "' .. target_script_for_action.full_path .. '"') end
        if imgui.MenuItem(u8"Открыть папку") then os.execute('explorer.exe /select,"' .. target_script_for_action.full_path .. '"') end
        if imgui.MenuItem(u8"Копировать путь") then setClipboardText(target_script_for_action.full_path) end
        imgui.Separator()
        if imgui.MenuItem(u8"Переименовать") then ffi.copy(new_filename_buffer, target_script_for_action.filename, #target_script_for_action.filename + 1); show_rename_popup = true end
        local is_enabled = target_script_for_action.filename:sub(-4) == '.lua'
        if imgui.MenuItem(u8(is_enabled and "Отключить" or "Включить")) then
            local new_filename = is_enabled and target_script_for_action.filename .. '_' or target_script_for_action.filename:gsub('_.?$', '')
            if os.rename(target_script_for_action.full_path, getGameDirectory() .. '\\moonloader\\' .. new_filename) then
                sampAddChatMessage(string.format("{00FF00}[Analyzer] {FFFFFF}Скрипт {00FF00}%s{FFFFFF} %s.", target_script_for_action.filename, is_enabled and "отключен" or "включен"), -1); lua_thread.create(scanMoonloaderDirectory)
            else sampAddChatMessage(string.format("{FF0000}[Analyzer] {FFFFFF}Ошибка!", -1), -1) end
        end
        imgui.Separator(); if imgui.MenuItem(u8"Удалить") then show_delete_popup = true end
        imgui.EndPopup()
    end
    imgui.EndChild()

    imgui.SameLine()
    imgui.BeginChild("##details", imgui.ImVec2(0, 0), true)
    if selected_script_index ~= -1 and discovered_data[selected_script_index] then
        local script = discovered_data[selected_script_index]
        imgui.Text(u8("Информация о: " .. script.filename)); imgui.Separator()

        local all_cmds = {}; for _, cmd in ipairs(script.commands) do table.insert(all_cmds, {name = cmd, type = 'auto'}) end
        if script.manual_commands then
            for _, cmd in ipairs(script.manual_commands) do table.insert(all_cmds, {name = cmd, type = 'manual'}) end
        end

        local header_title = u8(string.format("Команды, Алиасы и Бинды (%d)", #all_cmds))
        if imgui.CollapsingHeader(header_title, imgui.TreeNodeFlags.DefaultOpen) then
            imgui.BeginChild("##cmdlist", imgui.ImVec2(0, 150), true)
            if #all_cmds == 0 then imgui.TextDisabled(u8"Команды не найдены.") end
            for _, cmd_info in ipairs(all_cmds) do
                local is_selected = selected_command_for_alias and selected_command_for_alias.name == cmd_info.name
                if imgui.Selectable(u8("/" .. cmd_info.name), is_selected) then
                    selected_command_for_alias = cmd_info
                    local current_alias = config.command_aliases[cmd_info.name] or ""; ffi.copy(alias_buffer, current_alias, #current_alias + 1)
                    is_waiting_for_key = false
                end
            end
            imgui.EndChild()
            if selected_command_for_alias then
                imgui.Separator()
                imgui.Text(u8("Псевдоним (алиас) для: /" .. selected_command_for_alias.name))
                imgui.PushItemWidth(-1)
                if imgui.InputTextWithHint("##alias_input", u8"Введи алиас и нажми Enter...", alias_buffer, 128, imgui.InputTextFlags.EnterReturnsTrue) then
                    local original_cmd = selected_command_for_alias.name; local new_alias = ffi.string(alias_buffer)
                    local old_alias = config.command_aliases[original_cmd]
                    if old_alias and old_alias ~= "" then pcall(sampUnregisterChatCommand, old_alias) end
                    if new_alias ~= "" then
                        if sampRegisterChatCommand(new_alias, function() sampProcessChatInput('/' .. original_cmd) end) then
                            config.command_aliases[original_cmd] = new_alias; sampAddChatMessage(string.format("{00FF00}[Analyzer] {FFFFFF}Алиас {00FF00}/%s{FFFFFF} для {00FF00}/%s{FFFFFF} создан.", new_alias, original_cmd), -1)
                        else
                            config.command_aliases[original_cmd] = nil; sampAddChatMessage(string.format("{FF0000}[Analyzer] {FFFFFF}Команда {FF0000}/%s{FFFFFF} уже занята!", new_alias), -1)
                        end
                    else
                        config.command_aliases[original_cmd] = nil; sampAddChatMessage(string.format("{00FF00}[Analyzer] {FFFFFF}Алиас для {00FF00}/%s{FFFFFF} удален.", original_cmd), -1)
                    end
                    saveConfig()
                end
                imgui.PopItemWidth()

                imgui.Text(u8("Горячая клавиша для: /" .. selected_command_for_alias.name))
                if not vkeys_loaded then
                    imgui.TextDisabled(u8("Биндер отключен (ошибка загрузки vkeys)"))
                    if imgui.IsItemHovered() then imgui.SetTooltip(u8"Убедитесь, что у вас установлена библиотека vkeys.lua\nи кодировка файла скрипта -- ANSI/CP1251") end
                else
                    local current_bind_vkey = config.key_bindings[selected_command_for_alias.name]
                    local bind_text = "Не назначена"
                    if current_bind_vkey then
                        local key_name = vkeys.name_by_id[tonumber(current_bind_vkey)]
                        if key_name then bind_text = key_name else bind_text = "ОШИБКА КЛАВИШИ" end
                    end

                    imgui.PushItemWidth(150)
                    if imgui.Button(u8(is_waiting_for_key and "Нажмите любую клавишу..." or bind_text)) then
                        is_waiting_for_key = not is_waiting_for_key; command_to_bind = selected_command_for_alias.name
                    end
                    imgui.PopItemWidth()

                    if current_bind_vkey then
                        imgui.SameLine()
                        if imgui.Button("x") then
                            active_binds[tonumber(current_bind_vkey)] = nil; config.key_bindings[selected_command_for_alias.name] = nil
                            saveConfig()
                            sampAddChatMessage(string.format("{00FF00}[Analyzer] {FFFFFF}Бинд с команды {00FF00}/%s{FFFFFF} снят.", selected_command_for_alias.name), -1)
                        end
                        if imgui.IsItemHovered() then imgui.SetTooltip(u8"Снять бинд") end
                    end
                end

            else
                imgui.TextDisabled(u8"Выберите команду из списка выше, чтобы настроить алиас или бинд.")
            end
            imgui.Separator()
            imgui.Text(u8"Добавление команды вручную:")
            imgui.InputTextWithHint("##addcmd", u8"Команда без /", manual_cmd_buffer, 128)
            imgui.SameLine()
            if imgui.Button(u8"Добавить") then
                local new_cmd_str = ffi.string(manual_cmd_buffer)
                if #new_cmd_str > 0 and script then
                    local command_exists = false
                    if script.manual_commands then
                        for _, existing_cmd in ipairs(script.manual_commands) do
                            if existing_cmd == new_cmd_str then command_exists = true; break end
                        end
                    end

                    if not command_exists then
                        if not config.manual_commands then config.manual_commands = {} end
                        table.insert(script.manual_commands, new_cmd_str)
                        config.manual_commands[script.filename] = table.concat(script.manual_commands, ",")

                        if saveConfig() then
                            sampAddChatMessage(string.format("{00FF00}[Analyzer] {FFFFFF}Команда {00FF00}/%s{FFFFFF} добавлена и сохранена.", new_cmd_str), -1)
                            ffi.fill(manual_cmd_buffer, 128, 0)
                        else
                            table.remove(script.manual_commands)
                            sampAddChatMessage("{FF0000}[Analyzer] {FFFFFF}Ошибка сохранения конфига!", -1)
                        end
                    else
                        sampAddChatMessage(string.format("{FFFF00}[Analyzer] {FFFFFF}Команда {FFFF00}/%s{FFFFFF} уже существует.", new_cmd_str), -1)
                    end
                end
            end
        end
    else
        imgui.Text(u8"Выберите скрипт из списка слева...")
    end
    imgui.EndChild()

    if show_rename_popup then imgui.OpenPopup(u8"Переименовать файл?"); is_waiting_for_key = false; show_rename_popup = false end
    if imgui.BeginPopupModal(u8"Переименовать файл?", nil, imgui.WindowFlags.AlwaysAutoResize) then
        imgui.Text(u8("Новое имя для: " .. u8(target_script_for_action.filename))); imgui.InputText("##newfilename", new_filename_buffer, 256)
        if imgui.Button(u8"Сохранить") then
            local new_name = ffi.string(new_filename_buffer)
            if new_name ~= "" and new_name ~= target_script_for_action.filename then
                if os.rename(target_script_for_action.full_path, getGameDirectory() .. '\\moonloader\\' .. new_name) then
                    sampAddChatMessage(string.format("{00FF00}[Analyzer] {FFFFFF}Файл переименован в {00FF00}%s", new_name), -1); lua_thread.create(scanMoonloaderDirectory)
                else sampAddChatMessage("{FF0000}[Analyzer] {FFFFFF}Ошибка!", -1) end
            end
            imgui.CloseCurrentPopup()
        end
        imgui.SameLine(); if imgui.Button(u8"Отмена") then imgui.CloseCurrentPopup() end
        imgui.EndPopup()
    end
    if show_delete_popup then imgui.OpenPopup(u8"Подтверждение удаления"); is_waiting_for_key = false; show_delete_popup = false end
    if imgui.BeginPopupModal(u8"Подтверждение удаления", nil, imgui.WindowFlags.AlwaysAutoResize) then
        imgui.Text(u8("Вы уверены, что хотите НАВСЕГДА удалить файл\n" .. u8(target_script_for_action.filename) .. "?"))
        imgui.TextColored(imgui.ImVec4(1, 0, 0, 1), u8"Это действие необратимо!")
        if imgui.Button(u8"Да, удалить", imgui.ImVec2(120, 0)) then
            if os.remove(target_script_for_action.full_path) then
                sampAddChatMessage(string.format("{00FF00}[Analyzer] {FFFFFF}Файл {00FF00}%s{FFFFFF} удален.", target_script_for_action.filename), -1); lua_thread.create(scanMoonloaderDirectory)
            else sampAddChatMessage("{FF0000}[Analyzer] {FFFFFF}Не удалось удалить файл.", -1) end
            imgui.CloseCurrentPopup()
        end
        imgui.SameLine(); if imgui.Button(u8"Отмена", imgui.ImVec2(120, 0)) then imgui.CloseCurrentPopup() end
        imgui.EndPopup()
    end

    imgui.End()
end

function main()
    if not pcall(require, 'lfs') or not pcall(require, 'inicfg') then
        sampAddChatMessage("{FF0000}[Analyzer] {FFFFFF}Критическая ошибка: отсутствует или не удалось загрузить библиотеку (lfs или inicfg).", -1)
        return
    end

    local result = sampRegisterChatCommand('anal', function() window_state[0] = not window_state[0] end)
    if not result then
        sampAddChatMessage("{FF0000}[Analyzer | ОШИБКА] {FFFFFF}Не удалось зарегистрировать команду /anal! Она уже занята другим скриптом.",-1)
    end

    if vkeys_loaded then
        for command, vkey in pairs(config.key_bindings) do active_binds[tonumber(vkey)] = command end
    end

    lua_thread.create(function()
        wait(3000)
        sampAddChatMessage("{00FF00}[Analyzer] {FFFFFF}Анализатор v35.6 загружен. Команда: {00FF00}/anal", -1)
        if not vkeys_loaded then
            sampAddChatMessage("{FFFF00}[Analyzer | INFO] {FFFFFF}Биндер клавиш отключен, т.к. не удалось загрузить библиотеку 'vkeys'.", -1)
        end

        while true do
            wait(0)
            if window_state[0] and vkeys_loaded and isKeyJustPressed(vkeys.VK_ESCAPE) then
                window_state[0] = false
            end

            if vkeys_loaded and not window_state[0] and isGameFocused() then
                for vkey, command in pairs(active_binds) do
                    if isKeyJustPressed(vkey) then sampProcessChatInput('/' .. command) end
                end
            elseif vkeys_loaded and is_waiting_for_key and not imgui.GetIO().WantCaptureKeyboard then
                for i = 1, 254 do
                    if isKeyJustPressed(i) then
                        if i ~= vkeys.VK_ESCAPE then
                            local old_vkey = config.key_bindings[command_to_bind]
                            if old_vkey then active_binds[tonumber(old_vkey)] = nil end

                            config.key_bindings[command_to_bind] = tostring(i)
                            active_binds[i] = command_to_bind
                            saveConfig()
                            sampAddChatMessage(string.format("{00FF00}[Analyzer] {FFFFFF}Клавиша {00FF00}%s{FFFFFF} назначена на команду {00FF00}/%s", vkeys.name_by_id[i] or "UNK", command_to_bind), -1)
                        end
                        is_waiting_for_key = false; command_to_bind = nil; break
                    end
                end
            end
        end
    end)
    wait(-1)
end

imgui.OnInitialize(function()
    imgui.GetIO().IniFilename = nil

    -- [[ ИЗМЕНЕНО ]]
    -- Новая система тем, основанная на полном переопределении всех цветов для максимальной совместимости.
    -- Старый метод с resetStyle() удален, так как он вызывал сбои на старых версиях mimgui.

    local function createFullTheme(theme_func)
        return {
            apply = function()
                local style = imgui.GetStyle()
                local colors = style.Colors
                local ImVec4 = imgui.ImVec4
                local Col = imgui.Col
                theme_func(colors, ImVec4, Col)
            end
        }
    end

    -- Базовая темная тема
    local function applyBaseDark(colors, ImVec4, Col)
        colors[Col.Text]                   = ImVec4(1.00, 1.00, 1.00, 1.00); colors[Col.TextDisabled]           = ImVec4(0.50, 0.50, 0.50, 1.00)
        colors[Col.WindowBg]               = ImVec4(0.10, 0.10, 0.10, 0.98); colors[Col.ChildBg]                = ImVec4(0.00, 0.00, 0.00, 0.00)
        colors[Col.PopupBg]                = ImVec4(0.08, 0.08, 0.08, 0.94); colors[Col.Border]                 = ImVec4(0.43, 0.43, 0.50, 0.50)
        colors[Col.BorderShadow]           = ImVec4(0.00, 0.00, 0.00, 0.00); colors[Col.FrameBg]                = ImVec4(0.20, 0.20, 0.20, 0.54)
        colors[Col.FrameBgHovered]         = ImVec4(0.30, 0.30, 0.30, 0.78); colors[Col.FrameBgActive]          = ImVec4(0.40, 0.40, 0.40, 0.67)
        colors[Col.TitleBg]                = ImVec4(0.04, 0.04, 0.04, 1.00); colors[Col.TitleBgActive]          = ImVec4(0.29, 0.29, 0.29, 1.00)
        colors[Col.TitleBgCollapsed]       = ImVec4(0.00, 0.00, 0.00, 0.51); colors[Col.MenuBarBg]              = ImVec4(0.14, 0.14, 0.14, 1.00)
        colors[Col.ScrollbarBg]            = ImVec4(0.02, 0.02, 0.02, 0.53); colors[Col.ScrollbarGrab]          = ImVec4(0.31, 0.31, 0.31, 1.00)
        colors[Col.ScrollbarGrabHovered]   = ImVec4(0.41, 0.41, 0.41, 1.00); colors[Col.ScrollbarGrabActive]    = ImVec4(0.51, 0.51, 0.51, 1.00)
        colors[Col.CheckMark]              = ImVec4(0.94, 0.94, 0.94, 1.00); colors[Col.SliderGrab]             = ImVec4(0.51, 0.51, 0.51, 1.00)
        colors[Col.SliderGrabActive]       = ImVec4(0.86, 0.86, 0.86, 1.00); colors[Col.Button]                 = ImVec4(0.44, 0.44, 0.44, 0.40)
        colors[Col.ButtonHovered]          = ImVec4(0.46, 0.47, 0.48, 1.00); colors[Col.ButtonActive]           = ImVec4(0.42, 0.42, 0.42, 1.00)
        colors[Col.Header]                 = ImVec4(0.28, 0.28, 0.28, 0.31); colors[Col.HeaderHovered]          = ImVec4(0.35, 0.35, 0.35, 0.80)
        colors[Col.HeaderActive]           = ImVec4(0.35, 0.35, 0.35, 1.00); colors[Col.Separator]              = colors[Col.Border]
        colors[Col.SeparatorHovered]       = ImVec4(0.60, 0.60, 0.70, 1.00); colors[Col.SeparatorActive]        = ImVec4(0.70, 0.70, 0.90, 1.00)
        colors[Col.ResizeGrip]             = ImVec4(0.26, 0.59, 0.98, 0.25); colors[Col.ResizeGripHovered]      = ImVec4(0.26, 0.59, 0.98, 0.67)
        colors[Col.ResizeGripActive]       = ImVec4(0.26, 0.59, 0.98, 0.95); colors[Col.Tab]                    = ImVec4(0.28, 0.28, 0.28, 0.86)
        colors[Col.TabHovered]             = ImVec4(0.40, 0.40, 0.40, 0.80); colors[Col.TabActive]              = ImVec4(0.35, 0.35, 0.35, 1.00)
        colors[Col.TabUnfocused]           = ImVec4(0.15, 0.15, 0.15, 0.97); colors[Col.TabUnfocusedActive]     = ImVec4(0.22, 0.22, 0.22, 1.00)
        colors[Col.PlotLines]              = ImVec4(0.61, 0.61, 0.61, 1.00); colors[Col.PlotLinesHovered]       = ImVec4(1.00, 0.43, 0.35, 1.00)
        colors[Col.PlotHistogram]          = ImVec4(0.90, 0.70, 0.00, 1.00); colors[Col.PlotHistogramHovered]   = ImVec4(1.00, 0.60, 0.00, 1.00)
        colors[Col.TextSelectedBg]         = ImVec4(0.26, 0.59, 0.98, 0.35); colors[Col.DragDropTarget]         = ImVec4(1.00, 1.00, 0.00, 0.90)
        colors[Col.NavHighlight]           = ImVec4(0.26, 0.59, 0.98, 1.00); colors[Col.NavWindowingHighlight]  = ImVec4(1.00, 1.00, 1.00, 0.70)
        colors[Col.NavWindowingDimBg]      = ImVec4(0.80, 0.80, 0.80, 0.20); colors[Col.ModalWindowDimBg]       = ImVec4(0.80, 0.80, 0.80, 0.35)
    end

    themes[1] = createFullTheme(function(colors, ImVec4, Col) applyBaseDark(colors, ImVec4, Col); colors[Col.WindowBg]=ImVec4(0.12,0.12,0.15,0.98); colors[Col.FrameBg]=ImVec4(0.2,0.2,0.25,0.54); colors[Col.TitleBgActive]=ImVec4(0.1,0.3,0.8,1); colors[Col.CheckMark]=ImVec4(0.26,0.98,0.59,1); colors[Col.SliderGrab]=ImVec4(0.24,0.52,0.88,1); colors[Col.Button]=ImVec4(0.26,0.59,0.98,0.4); colors[Col.Header]=ImVec4(0.26,0.59,0.98,0.31) end)
    themes[2] = createFullTheme(function(colors, ImVec4, Col) applyBaseDark(colors, ImVec4, Col); colors[Col.WindowBg]=ImVec4(0.01,0.04,0.08,0.98); colors[Col.FrameBg]=ImVec4(0.05,0.2,0.3,0.54); colors[Col.TitleBgActive]=ImVec4(0.01,0.31,0.56,1); colors[Col.CheckMark]=ImVec4(0.98,0.91,0,1); colors[Col.SliderGrab]=ImVec4(0.88,0.81,0,1); colors[Col.Button]=ImVec4(0.98,0.91,0,0.4); colors[Col.Header]=ImVec4(0.01,0.31,0.56,1) end)
    themes[3] = createFullTheme(function(colors, ImVec4, Col) applyBaseDark(colors, ImVec4, Col); colors[Col.WindowBg]=ImVec4(0.16,0.16,0.21,0.98); colors[Col.FrameBg]=ImVec4(0.25,0.25,0.33,0.54); colors[Col.TitleBgActive]=ImVec4(0.8,0.47,0.98,1); colors[Col.CheckMark]=ImVec4(0.33,0.98,0.51,1); colors[Col.SliderGrab]=ImVec4(0.98,0.47,0.8,1); colors[Col.Button]=ImVec4(0.8,0.47,0.98,0.4); colors[Col.Header]=ImVec4(0.8,0.47,0.98,0.31) end)
    themes[4] = createFullTheme(function(colors, ImVec4, Col) applyBaseDark(colors, ImVec4, Col); colors[Col.WindowBg]=ImVec4(0.2,0.1,0,0.98); colors[Col.FrameBg]=ImVec4(0.8,0.35,0,0.54); colors[Col.TitleBgActive]=ImVec4(0.94,0.42,0,1); colors[Col.CheckMark]=ImVec4(0.2,0.9,0.2,1); colors[Col.SliderGrab]=ImVec4(1,0.5,0,1); colors[Col.Button]=ImVec4(0.94,0.42,0,0.6); colors[Col.Header]=ImVec4(1,0.5,0,0.31) end)
    themes[5] = createFullTheme(function(colors, ImVec4, Col) applyBaseDark(colors, ImVec4, Col); colors[Col.Text]=ImVec4(0,1,0.15,1); colors[Col.WindowBg]=ImVec4(0,0,0,0.98); colors[Col.FrameBg]=ImVec4(0.05,0.15,0.08,0.54); colors[Col.TitleBgActive]=ImVec4(0,0.3,0.05,1); colors[Col.CheckMark]=ImVec4(0,1,0.15,1); colors[Col.SliderGrab]=ImVec4(0,0.8,0.12,1); colors[Col.Button]=ImVec4(0,0.6,0.1,0.7); colors[Col.Header]=ImVec4(0,0.6,0.1,0.5) end)
    themes[6] = createFullTheme(function(colors, ImVec4, Col) applyBaseDark(colors, ImVec4, Col); colors[Col.Text]=ImVec4(0.88,0.92,0.95,1); colors[Col.WindowBg]=ImVec4(0.18,0.22,0.28,0.98); colors[Col.FrameBg]=ImVec4(0.33,0.38,0.47,0.54); colors[Col.TitleBgActive]=ImVec4(0.35,0.45,0.56,1); colors[Col.CheckMark]=ImVec4(0.53,0.78,0.98,1); colors[Col.SliderGrab]=ImVec4(0.53,0.78,0.98,1); colors[Col.Button]=ImVec4(0.38,0.61,0.82,0.6); colors[Col.Header]=ImVec4(0.38,0.61,0.82,0.4) end)
    themes[7] = createFullTheme(function(colors, ImVec4, Col) applyBaseDark(colors, ImVec4, Col); colors[Col.Text]=ImVec4(0,1,1,1); colors[Col.WindowBg]=ImVec4(0.2,0.05,0.3,0.98); colors[Col.FrameBg]=ImVec4(0.5,0.1,0.6,0.54); colors[Col.TitleBgActive]=ImVec4(0.9,0,0.4,1); colors[Col.CheckMark]=ImVec4(1,0,0.5,1); colors[Col.SliderGrab]=ImVec4(1,0,0.5,1); colors[Col.Button]=ImVec4(1,0,0.5,0.4); colors[Col.Header]=ImVec4(1,0,0.5,0.31) end)
    themes[8] = createFullTheme(function(colors, ImVec4, Col) for i=0,Col.COUNT-1 do colors[i]=imgui.GetStyle().Colors[i] end; colors[Col.Text]=ImVec4(0,0,0,1); colors[Col.WindowBg]=ImVec4(0.94,0.94,0.94,1); colors[Col.FrameBg]=ImVec4(1,1,1,1); colors[Col.TitleBgActive]=ImVec4(0.3,0.6,1,1); colors[Col.CheckMark]=ImVec4(0.06,0.53,0.98,1); colors[Col.SliderGrab]=ImVec4(0.24,0.52,0.88,1); colors[Col.Button]=ImVec4(0.26,0.59,0.98,0.4); colors[Col.Header]=ImVec4(0.26,0.59,0.98,0.31) end)
    themes[9] = createFullTheme(function(colors, ImVec4, Col) applyBaseDark(colors, ImVec4, Col); colors[Col.Text]=ImVec4(1,0.9,0.8,1); colors[Col.WindowBg]=ImVec4(0.1,0.05,0.02,0.98); colors[Col.FrameBg]=ImVec4(0.6,0.2,0,0.54); colors[Col.TitleBgActive]=ImVec4(1,0.3,0,1); colors[Col.CheckMark]=ImVec4(1,0.6,0,1); colors[Col.SliderGrab]=ImVec4(1,0.5,0,1); colors[Col.Button]=ImVec4(0.8,0.3,0,0.7); colors[Col.Header]=ImVec4(0.9,0.35,0,0.6) end)
    themes[10] = createFullTheme(function(colors, ImVec4, Col) applyBaseDark(colors, ImVec4, Col); colors[Col.Text]=ImVec4(0.9,0.95,0.92,1); colors[Col.WindowBg]=ImVec4(0.05,0.15,0.1,0.98); colors[Col.FrameBg]=ImVec4(0.1,0.4,0.25,0.54); colors[Col.TitleBgActive]=ImVec4(0,0.5,0.25,1); colors[Col.CheckMark]=ImVec4(0.2,0.8,0.5,1); colors[Col.SliderGrab]=ImVec4(0.2,0.7,0.45,1); colors[Col.Button]=ImVec4(0.15,0.6,0.4,0.7); colors[Col.Header]=ImVec4(0.15,0.6,0.4,0.5) end)
    themes[11] = createFullTheme(function(colors, ImVec4, Col) applyBaseDark(colors, ImVec4, Col); colors[Col.Text]=ImVec4(0,1,1,1); colors[Col.WindowBg]=ImVec4(0,0,0,1); colors[Col.Border]=ImVec4(0,1,1,0.65); colors[Col.FrameBg]=ImVec4(0.44,0.8,0.8,0.18); colors[Col.TitleBgActive]=ImVec4(0,1,1,0.27); colors[Col.CheckMark]=ImVec4(0,1,1,0.68); colors[Col.SliderGrab]=ImVec4(0,1,1,0.36); colors[Col.Button]=ImVec4(0,0.65,0.65,0.46); colors[Col.Header]=ImVec4(0,1,1,0.33) end)
    themes[12] = createFullTheme(function(colors, ImVec4, Col) applyBaseDark(colors, ImVec4, Col); colors[Col.Text]=ImVec4(0.9,0.9,0.9,1); colors[Col.WindowBg]=ImVec4(0,0,0,1); colors[Col.Border]=ImVec4(0.82,0.77,0.78,1); colors[Col.FrameBg]=ImVec4(1,1,1,0.28); colors[Col.TitleBgActive]=ImVec4(0.46,0.46,0.46,1); colors[Col.CheckMark]=ImVec4(0.99,0.99,0.99,0.52); colors[Col.SliderGrab]=ImVec4(1,1,1,0.42); colors[Col.Button]=ImVec4(0.51,0.51,0.51,0.6); colors[Col.Header]=ImVec4(0.72,0.72,0.72,0.54) end)
    themes[13] = createFullTheme(function(colors, ImVec4, Col) applyBaseDark(colors, ImVec4, Col); colors[Col.Text]=ImVec4(0.86,0.93,0.89,0.78); colors[Col.WindowBg]=ImVec4(0.13,0.14,0.17,1); colors[Col.FrameBg]=ImVec4(0.2,0.22,0.27,1); colors[Col.FrameBgHovered]=ImVec4(0.455,0.198,0.301,0.78); colors[Col.TitleBgActive]=ImVec4(0.502,0.075,0.256,1); colors[Col.CheckMark]=ImVec4(0.71,0.22,0.27,1); colors[Col.SliderGrab]=ImVec4(0.47,0.77,0.83,0.14); colors[Col.Button]=ImVec4(0.47,0.77,0.83,0.14); colors[Col.Header]=ImVec4(0.455,0.198,0.301,0.76) end)
    themes[14] = createFullTheme(function(colors, ImVec4, Col) applyBaseDark(colors, ImVec4, Col); colors[Col.Text]=ImVec4(0,0,0,1); colors[Col.WindowBg]=ImVec4(1,1,1,0.71); colors[Col.FrameBg]=ImVec4(0.77,0.49,0.66,0.54); colors[Col.TitleBgActive]=ImVec4(0.97,0.74,0.88,0.74); colors[Col.CheckMark]=ImVec4(1,1,1,1); colors[Col.SliderGrab]=ImVec4(0.71,0.39,0.39,1); colors[Col.Button]=ImVec4(0.78,0.28,0.58,0.54); colors[Col.Header]=ImVec4(0.78,0.28,0.58,0.54) end)
    themes[15] = createFullTheme(function(colors, ImVec4, Col) applyBaseDark(colors, ImVec4, Col); colors[Col.FrameBg]=ImVec4(0.48,0.16,0.16,0.54); colors[Col.FrameBgHovered]=ImVec4(0.98,0.26,0.26,0.40); colors[Col.FrameBgActive]=ImVec4(0.98,0.26,0.26,0.67); colors[Col.TitleBgActive]=ImVec4(0.48,0.16,0.16,1.00); colors[Col.CheckMark]=ImVec4(0.98,0.26,0.26,1.00); colors[Col.SliderGrab]=ImVec4(0.88,0.26,0.24,1.00); colors[Col.SliderGrabActive]=ImVec4(0.98,0.26,0.26,1.00); colors[Col.Button]=ImVec4(0.98,0.26,0.26,0.40); colors[Col.ButtonHovered]=ImVec4(0.98,0.26,0.26,1.00); colors[Col.ButtonActive]=ImVec4(0.98,0.06,0.06,1.00); colors[Col.Header]=ImVec4(0.98,0.26,0.26,0.31); colors[Col.HeaderHovered]=ImVec4(0.98,0.26,0.26,0.80); colors[Col.HeaderActive]=ImVec4(0.98,0.26,0.26,1.00) end)
    themes[16] = createFullTheme(function(colors, ImVec4, Col) applyBaseDark(colors, ImVec4, Col); colors[Col.FrameBg]=ImVec4(0.15,0.15,0.15,1); colors[Col.TitleBgActive]=ImVec4(0,0.74,0.36,1); colors[Col.CheckMark]=ImVec4(0,0.69,0.33,1); colors[Col.SliderGrab]=ImVec4(0,0.69,0.33,1); colors[Col.Button]=ImVec4(0,0.69,0.33,1); colors[Col.Header]=ImVec4(0,0.69,0.33,1) end)
    themes[17] = createFullTheme(function(colors, ImVec4, Col) applyBaseDark(colors, ImVec4, Col); colors[Col.WindowBg]=ImVec4(0.18,0.2,0.25,0.96); colors[Col.FrameBg]=ImVec4(0.23,0.26,0.33,0.54); colors[Col.TitleBgActive]=ImVec4(0.54,0.71,0.75,1); colors[Col.CheckMark]=ImVec4(0.66,0.81,0.61,1); colors[Col.SliderGrab]=ImVec4(0.54,0.71,0.75,1); colors[Col.Button]=ImVec4(0.54,0.71,0.75,0.4); colors[Col.Header]=ImVec4(0.54,0.71,0.75,0.31) end)
    themes[18] = createFullTheme(function(colors, ImVec4, Col) applyBaseDark(colors, ImVec4, Col); colors[Col.WindowBg]=ImVec4(0.1,0.05,0.15,0.96); colors[Col.FrameBg]=ImVec4(0.2,0.15,0.25,0.54); colors[Col.TitleBgActive]=ImVec4(0.4,0.3,0.5,1); colors[Col.CheckMark]=ImVec4(0.7,0.6,0.9,1); colors[Col.SliderGrab]=ImVec4(0.5,0.4,0.6,1); colors[Col.Button]=ImVec4(0.5,0.4,0.6,0.4); colors[Col.Header]=ImVec4(0.5,0.4,0.6,0.31) end)


    if themes[theme_id + 1] and themes[theme_id + 1].apply then
        themes[theme_id + 1].apply()
    end
end)

imgui.OnFrame(function()
    if not window_state then return false end
    return window_state[0]
end, function()
    local success, err = pcall(renderMainWindow)
    if not success and not gui_error_message then
        gui_error_message = tostring(err)
        print('[ANALYZER | CRITICAL RENDER ERROR] ' .. gui_error_message)
    end
end)
