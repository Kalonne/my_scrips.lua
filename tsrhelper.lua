script_name("TSR Helper")
script_author("Kalonne")
script_version("2.0")

require "lib.moonloader"
local sampev = require "lib.samp.events"
local imgui = require 'mimgui'
local encoding = require 'encoding'
local inicfg = require 'inicfg'
local ffi = require 'ffi'
local new = imgui.new

encoding.default = 'CP1251'
local u8 = encoding.UTF8

-- Получаем разрешение экрана
local sw, sh = getScreenResolution()

-- ========== ПЕРЕМЕННЫЕ AUTO DELIVERY ==========
local active = true
local box_count = 0
local redBox = 0
local waiting_for_carm_dialogs = false
local carm_dialog_count = 0

-- Конфигурация
local directIni = 'tsrhelper.ini'
local ini = inicfg.load({
    settings = {
        pos_x = 50,
        pos_y = 50,
        auto_delivery = true,
        auto_screenshot = true,
        auto_screenshot_kpp = true,
        do_screenshots = true,
        materials_amount = 50,
        show_timer = true,
        timer_pos_x = 500,
        timer_pos_y = 300
    },
    user = {
        nickname = "",
        rank = "",
        tag = ""
    },
    timers = {
        last_zavod_screenshot = 0
    },
    report = {
        portfolio_link = "",
        work1_enabled = false,
        work1_link = "",
        work2_enabled = false,
        work2_link = "",
        work3_enabled = false,
        work3_link = "",
        work4_enabled = false,
        work4_link = "",
        work5_enabled = false,
        work5_link = "",
        work6_enabled = false,
        work6_link = "",
        work7_enabled = false,
        work7_link = "",
        work8_enabled = false,
        work8_link = ""
    },
    radioDLogs = {},
    radioDChoices = {
        last_sender = "",
        last_receiver = ""
    }
}, directIni)

-- ImGui переменные для счётчика
local boxSettingsWindow = new.bool(false)
local settingsWindow = new.bool(false)
local posX = new.int(ini.settings.pos_x)
local posY = new.int(ini.settings.pos_y)
local timerPosX = new.int(ini.settings.timer_pos_x)
local timerPosY = new.int(ini.settings.timer_pos_y)
local redBoxTimer = 0
local customFont = nil

-- ========== ПЕРЕМЕННЫЕ ДЛЯ ПЕРВОГО ЗАПУСКА ==========
local firstRunWindow = new.bool(false)
local inputNickname = new.char[256]()
local inputTag = new.char[256]()
local inputTagSettings = new.char[256]()
local inputRankSettings = new.char[256]()
local waitingForRankFromStats = false  -- Флаг ожидания получения ранга из /stats
local rankAcquireTimeout = 0  -- Таймер для отслеживания времени ожидания
local autoDelivery = new.bool(ini.settings.auto_delivery)
local autoScreenshot = new.bool(ini.settings.auto_screenshot)
local autoScreenshotKpp = new.bool(ini.settings.auto_screenshot_kpp)
local materialsAmount = new.int(ini.settings.materials_amount)
local showTimer = new.bool(ini.settings.show_timer)
local timerActive = false
local timerStartTime = 0
local mynick = ""
local myrank = ""
local mytag = ""
local needRankCheck = false  -- Флаг для проверки ранга после подключения
local patrol_report_count = 0  -- Счётчик сообщений о докладе
local current_patrol_territory = nil  -- Номер текущей территории патрулирования

-- ========== ПЕРЕМЕННЫЕ ДЛЯ ПОСТА КПП ==========
local kpp_active = false  -- Флаг активности поста на КПП
local kpp_start_time = 0  -- Время начала поста

-- ========== ПЕРЕМЕННЫЕ ДЛЯ ЛЕКЦИЙ И ТРЕНИРОВОК ==========
local lectureWindow = new.bool(false)
local trainingWindow = new.bool(false)
local stroiActive = false
local stroiStartTime = 0

-- ========== ПЕРЕМЕННЫЕ ДЛЯ ЛОГИРОВАНИЯ РАЦИИ [D] ==========
local radioDLogWindow = new.bool(false)
local radioDLogs = {}
local radioDActiveTab = 1  -- 1 = Правила, 2 = Логирование, 3 = Отправить сообщение

-- ========== ПЕРЕМЕННЫЕ ДЛЯ МЕНЮ ПОСТА ==========
local postWindow = new.bool(false)
local postNameInput = new.char[256]()
local autoTimeF8Post = new.bool(true)

-- Переменные для формы отправки сообщения
local radioDSender = new.int(0)  -- 0 = Пра-во, 1 = ЦЛ, 2 = ЛСПД, и т.д.
local radioDChannel = new.int(0)  -- 0 = открытый, 1 = закрытый
local radioDReceiver = new.int(0)  -- получатель
local radioDMessage = new.char[256]()
local radioDLastSender = "[Пра-во]"
local radioDLastReceiver = "[Пра-во]"

local radioOrganizations = {
    "[Пра-во]", "[ЦЛ]", "[СФФД]", "[СК]", "[ЛСПД]", "[СФПД]", 
    "[ЛВПД]", "[РКШД]", "[SWAT]", "[ФБР]", "[ЛСа]", "[СФа]", 
    "[ТСР]", "[ЛСМЦ]", "[СФМЦ]", "[ЛВМЦ]", "[СМИ ЛС]", "[СМИ СФ]", "[СМИ ЛВ]", "[Всем]"
}

-- переменные для скринов
local checkbox_do_screenshots = imgui.new.bool(ini.settings.do_screenshots ~= false)

-- Функция сохранения логов в ini
local function saveRadioDLogs()
    ini.radioDLogs = {}
    for i, log in ipairs(radioDLogs) do
        -- Сохраняем как time|text, переводим текст в правильную кодировку
        local logText = log.text
        ini.radioDLogs[tostring(i)] = log.time .. "|" .. logText
    end
    inicfg.save(ini, directIni)
    print(string.format("[TSR Helper DEBUG] Сохранено %d логов в ini", #radioDLogs))
end

-- Функция сохранения последних выбранных организаций
local function saveRadioDChoices()
    ini.radioDChoices = {
        last_sender = tostring(radioDSender[0]),
        last_receiver = tostring(radioDReceiver[0])
    }
    inicfg.save(ini, directIni)
    print(string.format("[TSR Helper DEBUG] Сохранены выборы: отправитель=%d (%s), получатель=%d (%s)", 
        radioDSender[0], radioOrganizations[radioDSender[0] + 1],
        radioDReceiver[0], radioOrganizations[radioDReceiver[0] + 1]))
end

-- Функция загрузки последних выбранных организаций
local function loadRadioDChoices()
    if ini.radioDChoices then
        local sender = tonumber(ini.radioDChoices.last_sender) or 0
        local receiver = tonumber(ini.radioDChoices.last_receiver) or 0
        radioDSender[0] = sender
        radioDReceiver[0] = receiver
        radioDLastSender = radioOrganizations[sender + 1]
        radioDLastReceiver = radioOrganizations[receiver + 1]
        print(string.format("[TSR Helper DEBUG] Загружены выборы: отправитель=%d (%s), получатель=%d (%s)", 
            sender, radioDLastSender, receiver, radioDLastReceiver))
    else
        print("[TSR Helper DEBUG] Выборы организаций не найдены в ini")
    end
end

-- Функция конвертации UTF-8 в CP1251
local function utf8ToCP1251(utf8String)
    return encoding.UTF8(utf8String)
end

-- Функция кодирования строки для отправки в чат
local function loadRadioDLogs()
    radioDLogs = {}
    if ini.radioDLogs and next(ini.radioDLogs) then
        for k, v in pairs(ini.radioDLogs) do
            local parts = {}
            for part in string.gmatch(v, "([^|]+)") do
                table.insert(parts, part)
            end
            if #parts >= 2 then
                table.insert(radioDLogs, {time = parts[1], text = table.concat(parts, "|", 2)})
            end
        end
        print(string.format("[TSR Helper DEBUG] Загружено %d логов из ini", #radioDLogs))
    else
        print("[TSR Helper DEBUG] Логи не найдены в ini, начинаем с пустого списка")
    end
end

local function encodeForChat(text)
    return encoding.UTF8(text)
end

local function decodeFromChat(text)
    return text
end

-- Данные лекций
local lectures = {
    {
        name = "Запреты работников тюрьмы",
        lines = {
            "Запрещено покидать базу во время рабочего времени.",
            "Сотрудникам на должности 'Охранник', запрещено нахождение на территории тюремного двора...",
            "...а так же любого из корпусов тюрьмы и её блоков.",
            "Запрещена продажа комплектов формы, оружие, патрон тюрьмы и любого государственного имущества Тюрьмы.",
            "Запрещено спать на постах, на территории тюрьмы.",
            "Запрещено использовать оружие и служебный транспорт в личных целях в рабочее время.",
            "Запрещено снимать форму во время служебного времени.",
            "Запрещено спорить со старшими по должности.",
            "Запрещено нарушать Устав, законы Штата.",
            "Запрещено нарушать правила использование рации."
        }
    },
    {
        name = "Правила поведения в строю",
        lines = {
            "Всеобщее построение разрешено проводить только с разрешением Начальника или Зам. Начальника Тюрьмы.",
            "Запрещается доставать и применять оружие любого типа во время построения (Исключения: угроза сотрудникам ТСР).",
            "Запрещается покидать строй без разрешения Проводящего строй.",
            "Запрещается спать в строю, вы можете отойти по разрешению проводящего строй в комнату отдыха.",
            "Запрещается использовать телефон в строю.",
            "Запрещено пропускать построение."
        }
    },
    {
        name = "Правила поведения на посту",
        lines = {
            "Сотрудник должен быстро принимать меры в случае проникновения через пост.",
            "Сотруднику запрещено вести себя неподобающе на посту.",
            "Сотруднику запрещено спать на посту.",
            "Сотрудник ТСР в праве открыть огонь на поражение, если после проверки документов и предупреждения гражданский не покидает закрытую территорию ТСР."
        }
    },
    {
        name = "Правила ношения оружия",
        lines = {
            "Сотрудникам ТСР запрещено передавать, терять, продавать оружие.",
            "Перед выстрелом на поражение, вы обязаны предупредить преступника об этом и сделать предупредительный выстрел в воздух.",
            "Открыть огонь на поражение без предупреждения можно в том случае, если преступник начал стрелять.",
            "Открывать огонь можно только, если гражданин подошел впритык к воротам и не подчиняется приказу отойти на 20 метров.",
            "Сотрудник ТСР вправе открыть огонь, если это может навредить жизни гражданину, военному, полицейскому."
        }
    },
    {
        name = "Отпуск сотрудников",
        lines = {
            "Брать отпуск разрешено с должности Сотрудник Безопасности.",
            "С должности Сотрудник Безопасности разрешено брать отпуск максимум до 5 дней.",
            "Если сотрудник оставив заявление увольняется самостоятельно - его отпуск аннулируется.",
            "Во время отпуска строго запрещено изменять имя и фамилию.",
            "Во время отпуска запрещается находиться в каких-либо организациях."
        }
    },
    {
        name = "Правила для заключённых",
        lines = {
            "Уважаемые заключенные, минуточку внимания.",
            "Напомню несколько главных правил поведения в ТСР.",
            "Вам категорически запрещено устраивать драки и спорить с другими заключенными, за нарушение данного правила вам грозит повышение срока.",
            "Так же запрещено просить открывать клетки за деньги, за данное нарушение вы так же можете получить продление срока.",
            "Всем спасибо, теперь за работу."
        }
    }
}

-- ========== ПЕРЕМЕННЫЕ ДЛЯ ОТЧЁТА ==========
local reportWindow = new.bool(false)
local report = {
    portfolio_link = new.char[512](),
    -- Чекбоксы для работ
    work1_enabled = new.bool(false),  -- Битва за завод
    work1_link = new.char[512](),
    work2_enabled = new.bool(false),  -- 50 материалов
    work2_link = new.char[512](),
    work3_enabled = new.bool(false),  -- Пеший патруль
    work3_link = new.char[512](),
    work4_enabled = new.bool(false),  -- Поставки на каргобобе
    work4_link = new.char[512](),
    work5_enabled = new.bool(false),  -- Поставка материалов на фуре
    work5_link = new.char[512](),
    work6_enabled = new.bool(false),  -- Тренировка
    work6_link = new.char[512](),
    work7_enabled = new.bool(false),  -- Лекция
    work7_link = new.char[512](),
    work8_enabled = new.bool(false),  -- Пост 20 минут
    work8_link = new.char[512]()
}

-- Функция сохранения ссылок отчёта в INI
local function saveReportLinks()
    ini.report.portfolio_link = ffi.string(report.portfolio_link)
    ini.report.work1_enabled = report.work1_enabled[0]
    ini.report.work1_link = ffi.string(report.work1_link)
    ini.report.work2_enabled = report.work2_enabled[0]
    ini.report.work2_link = ffi.string(report.work2_link)
    ini.report.work3_enabled = report.work3_enabled[0]
    ini.report.work3_link = ffi.string(report.work3_link)
    ini.report.work4_enabled = report.work4_enabled[0]
    ini.report.work4_link = ffi.string(report.work4_link)
    ini.report.work5_enabled = report.work5_enabled[0]
    ini.report.work5_link = ffi.string(report.work5_link)
    ini.report.work6_enabled = report.work6_enabled[0]
    ini.report.work6_link = ffi.string(report.work6_link)
    ini.report.work7_enabled = report.work7_enabled[0]
    ini.report.work7_link = ffi.string(report.work7_link)
    ini.report.work8_enabled = report.work8_enabled[0]
    ini.report.work8_link = ffi.string(report.work8_link)
    inicfg.save(ini, directIni)
end

-- Функция загрузки ссылок отчёта из INI
local function loadReportLinks()
    imgui.StrCopy(report.portfolio_link, u8(ini.report.portfolio_link))
    report.work1_enabled[0] = ini.report.work1_enabled
    imgui.StrCopy(report.work1_link, u8(ini.report.work1_link))
    report.work2_enabled[0] = ini.report.work2_enabled
    imgui.StrCopy(report.work2_link, u8(ini.report.work2_link))
    report.work3_enabled[0] = ini.report.work3_enabled
    imgui.StrCopy(report.work3_link, u8(ini.report.work3_link))
    report.work4_enabled[0] = ini.report.work4_enabled
    imgui.StrCopy(report.work4_link, u8(ini.report.work4_link))
    report.work5_enabled[0] = ini.report.work5_enabled
    imgui.StrCopy(report.work5_link, u8(ini.report.work5_link))
    report.work6_enabled[0] = ini.report.work6_enabled
    imgui.StrCopy(report.work6_link, u8(ini.report.work6_link))
    report.work7_enabled[0] = ini.report.work7_enabled
    imgui.StrCopy(report.work7_link, u8(ini.report.work7_link))
    report.work8_enabled[0] = ini.report.work8_enabled
    imgui.StrCopy(report.work8_link, u8(ini.report.work8_link))
end

-- Функция проведения лекции
local function conductLecture(lectureIndex)
    lua_thread.create(function()
        local lecture = lectures[lectureIndex]
        if not lecture then return end
        
        sampSendChat(string.format("/s Сейчас я вам проведу лекцию на тему: %s!!", lecture.name))
        wait(500)
        sampSendChat("/time")
        wait(100)
        setVirtualKeyDown(0x77, true)  -- F8
        wait(50)
        setVirtualKeyDown(0x77, false)
        wait(1600)
        
        for i, line in ipairs(lecture.lines) do
            sampSendChat(line)
            wait(2250)
        end
        
        sampSendChat("/s Лекция окончена! Всем спасибо за внимание.")
        wait(500)
        sampSendChat("/time")
        wait(100)
        setVirtualKeyDown(0x77, true)  -- F8
        wait(50)
        setVirtualKeyDown(0x77, false)
    end)
end

-- Функция тренировки: Отжимания
local function trainingPushups()
    lua_thread.create(function()
        sampSendChat("Уважаемые коллеги, сейчас у нас будет тренировка.")
        wait(500)
        sampSendChat("/time")
        wait(100)
        setVirtualKeyDown(0x77, true)  -- F8
        wait(50)
        setVirtualKeyDown(0x77, false)
        wait(1600)
        sampSendChat("/s 10 отжиманий!!!")
        wait(10000)
        sampSendChat("/s 10 приседаний!!!")
        wait(10000)
        sampSendChat("/s Тренировка завершена! Всем спасибо.")
        wait(500)
        sampSendChat("/time")
        wait(100)
        setVirtualKeyDown(0x77, true)  -- F8
        wait(50)
        setVirtualKeyDown(0x77, false)
        sampAddChatMessage("[TSR Helper] Тренировка (отжимания) завершена!", 0x00FF00)
    end)
end

-- Функция тренировки: Приседания
local function trainingSquats()
    lua_thread.create(function()
        sampSendChat("Уважаемые коллеги, сейчас у нас будет тренировка.")
        wait(500)
        sampSendChat("/time")
        wait(100)
        setVirtualKeyDown(0x77, true)  -- F8
        wait(50)
        setVirtualKeyDown(0x77, false)
        wait(1600)
        sampSendChat("/s 10 приседаний!!!")
        wait(10000)
        sampSendChat("/s 10 отжиманий!!!")
        wait(10000)
        sampSendChat("/s Тренировка завершена! Всем спасибо.")
        wait(500)
        sampSendChat("/time")
        wait(100)
        setVirtualKeyDown(0x77, true)  -- F8
        wait(50)
        setVirtualKeyDown(0x77, false)
        sampAddChatMessage("[TSR Helper] Тренировка (приседания) завершена!", 0x00FF00)
    end)
end

-- Функция сбора строя
local function startStroi()
    if stroiActive then
        sampAddChatMessage("[TSR Helper] Сбор строя уже активен!", 0xFF0000)
        return
    end
    
    stroiActive = true
    stroiStartTime = os.clock()
    
    lua_thread.create(function()
        local messages = {
            {text = "5 минут", delay = 0},
            {text = "4 минуты", delay = 60000},
            {text = "3 минуты", delay = 120000},
            {text = "2 минуты", delay = 180000},
            {text = "1 минута", delay = 240000}
        }
        
        for i, msg in ipairs(messages) do
            wait(msg.delay - (i > 1 and messages[i-1].delay or 0))
            sampSendChat(string.format("/r Строй у парковки. Не приход - Выговор/Увал. Осталось %s!", msg.text))
        end
    end)
end

-- Функция очистки всех полей отчёта
local function clearReportFields()
    imgui.StrCopy(report.portfolio_link, "")
    imgui.StrCopy(report.work1_link, "")
    imgui.StrCopy(report.work2_link, "")
    imgui.StrCopy(report.work3_link, "")
    imgui.StrCopy(report.work4_link, "")
    imgui.StrCopy(report.work5_link, "")
    imgui.StrCopy(report.work6_link, "")
    imgui.StrCopy(report.work7_link, "")
    imgui.StrCopy(report.work8_link, "")
    report.work1_enabled[0] = false
    report.work2_enabled[0] = false
    report.work3_enabled[0] = false
    report.work4_enabled[0] = false
    report.work5_enabled[0] = false
    report.work6_enabled[0] = false
    report.work7_enabled[0] = false
    report.work8_enabled[0] = false
    saveReportLinks()
end

-- ========== ПЕРЕМЕННЫЕ TSR PROTOCOL ==========
local window = {
    main = new.bool(false)
}

local search = new.char[256]() -- Буфер для поиска нарушений

-- Правила использования
local rules = {
    carcer = {
        "Правила использования /carcer:",
        "- Время карцера: до 30 минут",
        "- Требуемая должность: от Сотрудника безопасности",
        "Основания для карцера:",
        "- Неадекватное поведение",
        "- Плохое поведение",
        "- Драки",
        "- Помеха руководству",
        "- Маты",
        "- Неуважительное отношение к руководству"
    },
    punish = {
        "Правила использования /punish:",
        "- /carcer [id] [номер карцера] [1-30] [причина]",
        "- /punish [id] [1-6 уровень] [причина]"
    },
    important = {
        "ВАЖНО:",
        "- Нужны доказательства (Fraps + /time + /id)",
        "- Указывать номер нарушения в причине",
        "- Хранить доказательства 5 суток",
        "- При жалобе предоставить пруфы",
        "- Понижение срока = увольнение + ЧС"
    }
}

-- Полный список нарушений
local violations = {
    {
        category = "Оскорбления",
        items = {
            {id = "1.1", name = "Оскорбление сотрудника ТСР", punish = 5, carcer = 15},
            {id = "1.2", name = "Оскорбление заключенного", punish = 3, carcer = 5},
            {id = "1.3", name = "Оскорбление гражданского", punish = 4, carcer = 10},
            {id = "1.4", name = "Оскорбление сотрудника гос.структур", punish = 5, carcer = 15}
        }
    },
    {
        category = "Хулиганство",
        items = {
            {id = "2.1", name = "Поломка вещей", punish = 2},
            {id = "2.2", name = "Разбрасывание мусора", punish = 1},
            {id = "2.3", name = "Крики в корпусах", punish = 1},
            {id = "2.4", name = "Попытка устроить драку", punish = 3, carcer = 10},
            {id = "2.5", name = "Драка", punish = 6, carcer = 30},
            {id = "2.6", name = "Выпрашивание вещей у заключённого", punish = 2},
            {id = "2.7", name = "Употребление укропа", punish = 5, carcer = 15},
            {id = "2.8", name = "Выпрашивание запрещенных вещей", punish = 5, carcer = 15},
            {id = "2.9", name = "Неадекватное общение к сотруднику", punish = 3, carcer = 15},
            {id = "2.10", name = "Неадекватное общение к заключенному", punish = 2}
        }
    },
    {
        category = "Нарушения общего порядка",
        items = {
            {id = "3.1", name = "Домогательство к сотрудникам ТСР", punish = 5, carcer = 25},
            {id = "3.2", name = "Домогательство к заключенным", punish = 3},
            {id = "3.3", name = "Угрозы сотруднику", punish = 6, carcer = 30},
            {id = "3.4", name = "Угрозы заключённому", punish = 5, carcer = 20},
            {id = "3.5", name = "Игнорирование сотрудника", punish = 4, carcer = 10},
            {id = "3.6", name = "Закрывание прохода", punish = 2, carcer = 5},
            {id = "3.7", name = "Помеха работе", punish = 4, carcer = 15},
            {id = "3.8", name = "Попытка взятки", punish = 6, carcer = 30},
            {id = "3.9", name = "Требование открытия клетки за деньги", punish = 3},
            {id = "4.1", name = "Попытка побега", punish = 6, carcer = 30}
        }
    }
}

-- ========== ФУНКЦИИ ==========
function saveBoxSettings()
    ini.settings.pos_x = posX[0]
    ini.settings.pos_y = posY[0]
    inicfg.save(ini, directIni)
end

function fontUpdate()
    customFont = renderCreateFont('Arial', 20, 5)
end

fontUpdate()

-- Применяем стиль TSR
local function applyStyle()
    local style = imgui.GetStyle()
    local colors = style.Colors
    local clr = imgui.Col
    local ImVec4 = imgui.ImVec4

    style.WindowPadding = imgui.ImVec2(10, 10)
    style.WindowRounding = 10
    style.ChildRounding = 5
    style.FramePadding = imgui.ImVec2(5, 5)
    style.ItemSpacing = imgui.ImVec2(5, 5)
    style.ScrollbarSize = 13
    style.ScrollbarRounding = 5
    style.GrabMinSize = 8
    style.GrabRounding = 5
    style.WindowTitleAlign = imgui.ImVec2(0.5, 0.5)
    style.ButtonTextAlign = imgui.ImVec2(0.5, 0.5)

    colors[clr.Text] = ImVec4(1.00, 1.00, 1.00, 1.00)
    colors[clr.TextDisabled] = ImVec4(0.50, 0.50, 0.50, 1.00)
    colors[clr.WindowBg] = ImVec4(0.06, 0.06, 0.06, 0.94)
    colors[clr.ChildBg] = ImVec4(0.08, 0.08, 0.08, 0.94)
    colors[clr.PopupBg] = ImVec4(0.08, 0.08, 0.08, 0.94)
    colors[clr.Border] = ImVec4(0.43, 0.43, 0.50, 0.50)
    colors[clr.FrameBg] = ImVec4(0.12, 0.12, 0.12, 0.94)
    colors[clr.FrameBgHovered] = ImVec4(0.20, 0.20, 0.20, 0.94)
    colors[clr.FrameBgActive] = ImVec4(0.25, 0.25, 0.25, 0.94)
    colors[clr.TitleBg] = ImVec4(0.04, 0.04, 0.04, 1.00)
    colors[clr.TitleBgActive] = ImVec4(0.08, 0.08, 0.08, 1.00)
    colors[clr.Button] = ImVec4(0.12, 0.12, 0.12, 0.94)
    colors[clr.ButtonHovered] = ImVec4(0.20, 0.20, 0.20, 0.94)
    colors[clr.ButtonActive] = ImVec4(0.25, 0.25, 0.25, 0.94)
    colors[clr.Header] = ImVec4(0.12, 0.12, 0.12, 0.94)
    colors[clr.HeaderHovered] = ImVec4(0.20, 0.20, 0.20, 0.94)
    colors[clr.HeaderActive] = ImVec4(0.25, 0.25, 0.25, 0.94)
    colors[clr.Tab] = ImVec4(0.12, 0.12, 0.12, 0.94)
    colors[clr.TabHovered] = ImVec4(0.20, 0.20, 0.20, 0.94)
    colors[clr.TabActive] = ImVec4(0.25, 0.25, 0.25, 0.94)
end

imgui.OnInitialize(function()
    applyStyle()
end)

-- Функция для перевода в нижний регистр с поддержкой кириллицы
local function russianLower(str)
    local result = str
    -- Заменяем русские заглавные буквы на строчные
    result = result:gsub("[А-Я]", function(c)
        return string.char(string.byte(c) + 32)
    end)
    -- Заменяем латинские буквы
    result = result:lower()
    return result
end

-- Функция отображения нарушений
local function renderViolations()
    imgui.InputTextWithHint('##Search', u8'Поиск нарушения', search, 256)
    imgui.SameLine()
    if imgui.Button(u8'Очистить##search') then
        imgui.StrCopy(search, '')
    end
    
    local searchRaw = ffi.string(search)
    local searchText = u8:decode(searchRaw)
    
    local totalFound = 0
    
    for _, category in ipairs(violations) do
        local hasVisibleItems = false
        
        for _, violation in ipairs(category.items) do
            local fullText = violation.id .. " " .. violation.name
            
            -- Поиск без учета регистра используя russianLower
            if russianLower(fullText):find(russianLower(searchText), 1, true) then
                hasVisibleItems = true
                totalFound = totalFound + 1
            end
        end
        
        if hasVisibleItems then
            imgui.TextColored(imgui.ImVec4(1, 0.8, 0.3, 1), u8(category.category))
            imgui.Separator()
            
            for _, violation in ipairs(category.items) do
                local fullText = violation.id .. " " .. violation.name
                if russianLower(fullText):find(russianLower(searchText), 1, true) then
                    local buttonText = string.format("%s. %s [%d lvl]%s", 
                        violation.id,
                        violation.name,
                        violation.punish,
                        violation.carcer and string.format(" + карцер %d мин", violation.carcer) or ""
                    )
                    imgui.Text(u8(buttonText))
                end
            end
            imgui.Spacing()
            imgui.Spacing()
        end
    end
end

-- Функция отображения правил
local function renderRules()
    imgui.TextWrapped(u8"Правила использования /carcer:")
    imgui.Separator()
    for _, rule in ipairs(rules.carcer) do
        imgui.BulletText(u8(rule))
    end
    imgui.NewLine()
    imgui.TextWrapped(u8"Правила использования /punish:")
    imgui.Separator()
    for _, rule in ipairs(rules.punish) do
        imgui.BulletText(u8(rule))
    end
    imgui.NewLine()
    imgui.TextWrapped(u8"Важно:")
    imgui.Separator()
    for _, rule in ipairs(rules.important) do
        imgui.BulletText(u8(rule))
    end
    imgui.NewLine()
    imgui.TextWrapped(u8"Правила докладов:")
    imgui.Separator()
    for _, rule in ipairs(rules.reports) do
        imgui.BulletText(u8(rule))
    end
end

function main()
    if not isSampLoaded() or not isSampfuncsLoaded() then return end
    while not isSampAvailable() do wait(100) end
    
    -- Проверка первого запуска
    if ini.user.nickname == "" then
        sampAddChatMessage("[TSR Helper] Первый запуск! Введите ваш игровой ник.", 0xFFFF00)
        firstRunWindow[0] = true
    else
        mynick = ini.user.nickname
        myrank = ini.user.rank
        mytag = ini.user.tag
        -- Ставим флаг для проверки ранга после подключения к серверу
        if myrank == "" then
            needRankCheck = true
        end
        -- Загружаем логи [D] и последние выбранные организации
        loadRadioDLogs()
        loadRadioDChoices()
    end
    
    sampAddChatMessage("[TSR Helper] Загружен. Активация: /tsr", 0x00FF00)
    print("[TSR Helper DEBUG] Скрипт загружен")
    print(string.format("[TSR Helper DEBUG] Текущее количество логов: %d", #radioDLogs))
    
    sampRegisterChatCommand("tsr", function()
        sampAddChatMessage("========== TSR Helper - Команды ==========", 0xFFFF00)
        sampAddChatMessage("/tsrsettings - Окно настроек скрипта", 0xFFFFFF)
        sampAddChatMessage("/tsrmenu - Открыть GUI окно с правилами и нарушениями", 0xFFFFFF)
        sampAddChatMessage("/tsrjob - Скрин прогресса работы (/jobprogress + /time + F8)", 0xFFFFFF)
        sampAddChatMessage("/tsrotchet - Генератор отчёта для выдачи похвалы", 0xFFFFFF)
        sampAddChatMessage("/tsrstroi - Окно лекций и тренировок", 0xFFFFFF)
        sampAddChatMessage("/tsrd - Рация депортамента", 0xFFFFFF)
        sampAddChatMessage("/tsrpost - Меню управления постом (Доклады)", 0xFFFFFF)
        sampAddChatMessage("/tsrstatus - Доклад о статусе (каждые 10 мин)", 0xFFFFFF)
        sampAddChatMessage("/tsrtime - Автоматический /time + скриншот (F8)", 0xFFFFFF)
        sampAddChatMessage("=========================================", 0xFFFF00)
    end)
    
    sampRegisterChatCommand("tsrmenu", function()
        window.main[0] = not window.main[0]
        imgui.Process = window.main[0]
    end)
    
    sampRegisterChatCommand("tsrsettings", function()
        settingsWindow[0] = not settingsWindow[0]
    end)
    
    sampRegisterChatCommand("tsrauto", function()
        autoDelivery[0] = not autoDelivery[0]
        active = autoDelivery[0]
        ini.settings.auto_delivery = autoDelivery[0]
        inicfg.save(ini, directIni)
        sampAddChatMessage("[TSR] Автодоставка " .. (autoDelivery[0] and "включена" or "выключена"), autoDelivery[0] and 0x00FF00 or 0xFF0000)
    end)
    
    sampRegisterChatCommand("tsrset", function()
        boxSettingsWindow[0] = not boxSettingsWindow[0]
    end)
    
    sampRegisterChatCommand("tsrjob", function()
        lua_thread.create(function()
            sampSendChat("/jobprogress")
            wait(500)
            sampSendChat("/time")
            wait(100)
            setVirtualKeyDown(0x77, true)  -- F8
            wait(50)
            setVirtualKeyDown(0x77, false)
        end)
    end)
    
    sampRegisterChatCommand("tsrotchet", function()
        reportWindow[0] = not reportWindow[0]
        if reportWindow[0] then
            loadReportLinks()
        end
    end)
    
    sampRegisterChatCommand("tsrstroi", function()
        lectureWindow[0] = not lectureWindow[0]
    end)
    
    -- Команда для изменения тега
    sampRegisterChatCommand("tsrtag", function(param)
        if param == "" then
            if mytag ~= "" then
                sampAddChatMessage("[TSR Helper] Ваш текущий тег: " .. mytag, 0x00FF00)
            else
                sampAddChatMessage("[TSR Helper] У вас нет установленного тега", 0xFFFF00)
            end
            sampAddChatMessage("[TSR Helper] Использование: /tsrtag [тег] (например: /tsrtag обп или /tsrtag ком обп)", 0xFFFFFF)
            sampAddChatMessage("[TSR Helper] Для удаления тега: /tsrtag clear", 0xFFFFFF)
        elseif param:lower() == "clear" then
            mytag = ""
            ini.user.tag = ""
            inicfg.save(ini, directIni)
            sampAddChatMessage("[TSR Helper] Тег успешно удалён!", 0x00FF00)
        else
            local tag = param
            local tag_lower = tag:lower()
            if tag_lower:find("ком") then
                local tag_part = tag_lower:match("ком%s+(.+)")
                if tag_part then
                    mytag = string.format("[Ком.%s]", tag_part:upper())
                else
                    mytag = "[Ком.ОБП]"
                end
            else
                mytag = "[" .. tag:upper() .. "]"
            end
            ini.user.tag = mytag
            inicfg.save(ini, directIni)
            sampAddChatMessage("[TSR Helper] Тег успешно изменён на: " .. mytag, 0x00FF00)
        end
    end)
    
    sampRegisterChatCommand("tsrtime", function()
        lua_thread.create(function()
            sampSendChat("/time")
            wait(100)
            setVirtualKeyDown(0x77, true)  -- F8
            wait(50)
            setVirtualKeyDown(0x77, false)
        end)
    end)

    sampRegisterChatCommand("tsrpost", function()
        postWindow[0] = not postWindow[0]
    end)

    sampRegisterChatCommand("tsrstatus", function(arg)
        if arg == "" then sampAddChatMessage("[TSR Helper] Введите местоположение!", 0xFFFF00) return end
        local surname = mynick:match("_(.+)") or mynick
        local tag_prefix = mytag ~= "" and (mytag .. " ") or ""
        sampSendChat(string.format("/r %s%s %s, местоположение: %s, состояние: стабильное.", tag_prefix, myrank, surname, arg))
    end)

    sampRegisterChatCommand("tsrd", function()
        radioDLogWindow[0] = not radioDLogWindow[0]
    end)
    
    -- Перехват команды /r для автоматической вставки тега
    sampRegisterChatCommand("r", function(text)
        if mytag ~= "" and text ~= "" then
            sampSendChat("/r " .. mytag .. " " .. text)
        elseif text ~= "" then
            sampSendChat("/r " .. text)
        end
    end)
    
    lua_thread.create(boxCounterRender)
    
    while true do
        wait(0)
        
        -- Режим перемещения счётчика мышкой
        if redBox == 1 then
            showCursor(true)
            local mouseX, mouseY = getCursorPos()
            if customFont then
                -- Показываем превью в реальном времени
                local text = string.format("%d/10", box_count > 0 and box_count or 5)
                local color = 0xFFFFFFFF
                renderFontDrawText(customFont, text, mouseX, mouseY, color)
            end
            if isKeyJustPressed(VK_LBUTTON) then 
                redBox = 0
                ini.settings.pos_x = mouseX
                ini.settings.pos_y = mouseY
                posX[0] = mouseX
                posY[0] = mouseY
                saveBoxSettings()
                showCursor(false)
                sampAddChatMessage("[TSR] Позиция сохранена!", 0x00FF00)
            end
        end
        
        -- Режим перемещения секундомера мышкой
        if redBoxTimer == 1 then
            showCursor(true)
            local mouseX, mouseY = getCursorPos()
            if customFont then
                -- Показываем превью секундомера
                local timer_text = "00:00.000"
                local timer_color = 0xFFFFFF00
                renderFontDrawText(customFont, timer_text, mouseX, mouseY, timer_color)
            end
            if isKeyJustPressed(VK_LBUTTON) then 
                redBoxTimer = 0
                ini.settings.timer_pos_x = mouseX
                ini.settings.timer_pos_y = mouseY
                timerPosX[0] = mouseX
                timerPosY[0] = mouseY
                inicfg.save(ini, directIni)
                showCursor(false)
                sampAddChatMessage("[TSR] Позиция секундомера сохранена!", 0x00FF00)
            end
        end
        
        -- Открытие TSR по NUM4
        if isKeyJustPressed(VK_NUMPAD4) and not sampIsChatInputActive() and not sampIsDialogActive() then
            window.main[0] = not window.main[0]
            imgui.Process = window.main[0]
        end
    end
end

function boxCounterRender()
    while true do
        wait(0)
        if (box_count > 0 or boxSettingsWindow[0]) and redBox == 0 and customFont then
            local text = string.format("%d/10", box_count)
            local color = box_count == 10 and 0xFF00FF00 or 0xFFFFFFFF
            renderFontDrawText(customFont, text, ini.settings.pos_x, ini.settings.pos_y, color)
        end
        
        -- Отображение секундомера
        if timerActive and showTimer[0] and customFont and redBoxTimer == 0 then
            local elapsed = os.clock() - timerStartTime
            local minutes = math.floor(elapsed / 60)
            local seconds = math.floor(elapsed % 60)
            local milliseconds = math.floor((elapsed % 1) * 1000)
            local timer_text = string.format("%02d:%02d.%03d", minutes, seconds, milliseconds)
            local timer_color = 0xFFFFFF00  -- Жёлтый цвет
            -- Отображаем на настроенной позиции
            renderFontDrawText(customFont, timer_text, ini.settings.timer_pos_x, ini.settings.timer_pos_y, timer_color)
        end
    end
end

function sampev.onServerMessage(color, text)
    if not autoDelivery[0] then return end
    
    -- Убираем цветовые коды из текста
    local clean_text = text:gsub("{%x%x%x%x%x%x}", "")
    
    -- Проверка подключения к серверу для получения ранга
    if clean_text:find("Подключились%. Входим в игру%.%.%.") and needRankCheck then
        needRankCheck = false
        lua_thread.create(function()
            wait(3000)
            sampSendChat("/stats")
        end)
    end
    
    -- Сохраняем номер территории при начале патрулирования
    local territory_start = clean_text:match("%[Патрулирование%]%s+Вы успешно начали патрулирование поста: Территория (%d+)")
    if territory_start then
        current_patrol_territory = territory_start
        patrol_report_count = 0  -- Сбрасываем счётчик при новом посту
    end
    
    -- НОВОЕ: Патрулирование - доклад о начале маршрута
    if clean_text:find("%[Патрулирование%]%s+Доложите о начале выполнения маршрута в рацию %(/r%)") then
        -- Set the report counts and save the current patrol territory
        patrol_report_count = patrol_report_count + 1
        if patrol_report_count == 2 and mynick ~= "" and myrank ~= "" and current_patrol_territory then
            local display_nick = mynick:gsub("_", " ")
            lua_thread.create(function()
                wait(1000)
                local tag_prefix = mytag ~= "" and (mytag .. " ") or ""
                local display_nick = mynick:gsub("_", " ") -- Name Surname
                local surname = mynick:match("_(.+)") or display_nick

                local formatted_message = string.format("/r %s%s %s заступил на пост: Территория %s, состояние: стабильное.", tag_prefix, myrank, surname, current_patrol_territory)
                
			 -- Make sure the formated message is not to long
		       if #formatted_message <= 127 then 
                    sampSendChat(formatted_message)
               end
                patrol_report_count = 0  -- Сбрасываем счётчик
            end)
        end
    end

    if clean_text:find("%[Патрулирование%]%s+Доложите об окончании выполнения маршрута в рацию %(/r%)") then

        local formatted_message = string.format("/r %s%s %s: заканчиваю патруль территории %s, состояние: стабильное.", tag_prefix, current_patrol_territory, myrank, display_nick)

                local display_nick = mynick:gsub("_", " ") -- Name Surname
                local surname = mynick:match("_(.+)") or display_nick
                local tag_prefix = mytag ~= "" and (mytag .. " ") or ""

            local formatted_message = string.format("/r %s%s %s заканчиваю дежурство на посту: Территория %s, состояние: стабильное.", tag_prefix, current_patrol_territory, myrank, surname)
        if patrol_report_count == 2 and mynick ~= "" and myrank ~= "" and current_patrol_territory then
            local formatted_message = string.format("/r %s%s %s: заканчиваю патруль территории %s, состояние: стабильное.", tag_prefix, current_patrol_territory, myrank, display_nick)
        end
    end
    
    -- НОВОЕ: Битва за завод - скриншот раз в 30 минут
    local zavod_reward = clean_text:match("%[Битва за завод%]%s+Вы получили %$[%d,]+ и %d+ материалов за доставку ящика%.")
    if zavod_reward and autoScreenshot[0] and checkbox_do_screenshots[0] then
        local current_time = os.time()
        local last_screenshot = tonumber(ini.timers.last_zavod_screenshot) or 0
        
        -- Проверяем прошло ли 30 минут (1800 секунд)
        if current_time - last_screenshot >= 1800 then
            lua_thread.create(function()
                sampSendChat("/time")
                wait(100)
                setVirtualKeyDown(0x77, true)  -- VK_F8
                wait(50)
                setVirtualKeyDown(0x77, false)
                
                -- Сохраняем время последнего скриншота
                ini.timers.last_zavod_screenshot = current_time
                inicfg.save(ini, directIni)
            end)
        else
            local time_left = 1800 - (current_time - last_screenshot)
            local minutes_left = math.floor(time_left / 60)
            sampAddChatMessage(string.format("[TSR Helper] Скриншот уже сделан. Следующий через %d мин.", minutes_left), 0xFFFF00)
        end
    end
        -- НОВОЕ: материалы - автоматический скриншот
    local materials_pattern = string.format("Вы уже изготовили: %d материалов и заработали %%$[%%d,]+%%.", materialsAmount[0])
    local materials_match = clean_text:match(materials_pattern)
    if materials_match and autoScreenshot[0] and checkbox_do_screenshots[0] then
        lua_thread.create(function()
            wait(5000)
            sampSendChat("/time")
            wait(100)
            setVirtualKeyDown(0x77, true)  -- F8
            wait(50)
            setVirtualKeyDown(0x77, false)
        end)
    end
    
    -- Ищем паттерн: доставка ингредиентов ТСР (теперь используем сохранённый ник)
    local nickname, id, amount = clean_text:match("([%w_]+)%[(%d+)%] доставил на вертолёте (%d+[%.%,]?%d*) ингредиентов на склад завода ТСР")
    
    -- Остановка секундомера при доставке
    if nickname and timerActive then
        timerActive = false
    end
    
    -- НОВОЕ: доставка ингредиентов Армии СФ
    local nickname_army, id_army, amount_army = clean_text:match("([%w_]+)%[(%d+)%] доставил на вертолёте (%d+[%.%,]?%d*) ингредиентов на склад завода Армии СФ")
    
    -- Остановка секундомера при доставке в армию СФ
    if nickname_army and timerActive then
        timerActive = false
    end
    
    -- НОВОЕ: доставка ингредиентов Армии ЛС
    local nickname_army_ls, id_army_ls, amount_army_ls = clean_text:match("([%w_]+)%[(%d+)%] доставил на вертолёте (%d+[%.%,]?%d*) ингредиентов на склад завода Армии ЛС")
    
    -- Остановка секундомера при доставке в армию ЛС
    if nickname_army_ls and timerActive then
        timerActive = false
    end
    
    -- Ищем паттерн патрулирования: "[Патрулирование] Патрулирование поста: Территория X завершено."
    local patrol_match = clean_text:match("%[Патрулирование%]%s+Патрулирование поста: Территория (%d+)%s+завершено%.")
    
    -- Автодоклад об окончании патрулирования
    if patrol_match and mynick ~= "" and myrank ~= "" then
        local territory = patrol_match
        local display_nick = mynick:gsub("_", " ")
        lua_thread.create(function()
            wait(1000)
            local tag_prefix = mytag ~= "" and (mytag .. " ") or ""
            sampSendChat(string.format("/r %s %s, заканчиваю дежурство на посту: %s, состояние: стабильное", myrank, display_nick, territory))
        end)
    end
    
    -- Ищем паттерн получения пропуска в тир
    local tir_match = clean_text:match("За доставку 10%-ти ящиков вы получаете 1 пропуск в тир%.")
    
    -- НОВОЕ: Пост на КПП - начало дежурства
    local kpp_start = clean_text:match("%[Информация%]%s+Начислено %$30,000 за дежурство на посту%.")
    if kpp_start and mynick ~= "" and myrank ~= "" and not kpp_active then
        kpp_active = true
        kpp_start_time = os.clock()
        
        local display_nick = mynick:gsub("_", " ")
        local display_nick = mynick:gsub("_", " ") -- Name Surname
        local surname = mynick:match("_(.+)") or display_nick
        local tag_prefix = mytag ~= "" and (mytag .. " ") or ""
        
        lua_thread.create(function()
            -- Доклад о заступлении на КПП
            sampSendChat(string.format("/r %s%s %s заступил на КПП и начал нести службу", tag_prefix, myrank, display_nick))
            sampSendChat(string.format("/r %s%s %s: КПП, состояние: стабильное.", tag_prefix, myrank, surname))
            if autoScreenshotKpp[0] and checkbox_do_screenshots[0] then
                wait(500)
                sampSendChat("/time")
                wait(100)
                setVirtualKeyDown(0x77, true)  -- F8
                wait(50)
                setVirtualKeyDown(0x77, false)
            end
            
            -- Ждём от 10 до 11 минут (600000-660000 мс)
            local wait_time_1 = math.random(600000, 660000)
            wait(wait_time_1)
            
            -- Доклад о продолжении службы
            sampSendChat(string.format("/r %s%s %s продолжает нести службу на КПП", tag_prefix, myrank, display_nick))
            sampSendChat(string.format("/r %s%s %s: продолжаю нести службу на посту: КПП. Состояние: стабильное.", tag_prefix, myrank, surname))
            if autoScreenshotKpp[0] and checkbox_do_screenshots[0] then
                wait(500)
                sampSendChat("/time")
                wait(100)
                setVirtualKeyDown(0x77, true)  -- F8
                wait(50)
                setVirtualKeyDown(0x77, false)
            end
            
            -- Ждём ещё от 10 до 11 минут (600000-660000 мс)
            local wait_time_2 = math.random(600000, 660000)
            wait(wait_time_2)
            
            -- Доклад о покидании КПП
            sampSendChat(string.format("/r %s%s %s покидает КПП", tag_prefix, myrank, display_nick))
            sampSendChat(string.format("/r %s%s %s. Заканчиваю дежурство на посту: КПП. Состояние: стабильное.", tag_prefix, myrank, surname))
            if autoScreenshotKpp[0] and checkbox_do_screenshots[0] then
                wait(500)
                sampSendChat("/time")
                wait(100)
                setVirtualKeyDown(0x77, true)  -- F8
                wait(50)
                setVirtualKeyDown(0x77, false)
            end
            
            kpp_active = false
        end)
    end
    
    -- Проверка ящиков: погрузка
    local box_loaded = clean_text:match("Вы положили ящик с патронами в грузовик!")
    if box_loaded then
        box_count = math.min(box_count + 1, 10)
    end
    
    -- Проверка ящиков: доставка
    local box_delivered = clean_text:match("Вы доставили один ящик на склад, награда: %$")
    if box_delivered then
        box_count = math.max(box_count - 1, 0)
    end
    
    if (nickname == mynick and id and amount) or (nickname_army == mynick and id_army and amount_army) or (nickname_army_ls == mynick and id_army_ls and amount_army_ls) or patrol_match or tir_match then
        lua_thread.create(function()
            -- Нажимаем Enter
            setVirtualKeyDown(0x0D, true)  -- VK_RETURN (Enter)
            wait(50)
            setVirtualKeyDown(0x0D, false)
            
            -- Ждем 2 сек
            wait(1250)
            
            -- Пишем /time
            sampSendChat("/time")
            
            -- Небольшая пауза
            wait(100)
            
            -- Нажимаем F8
            if checkbox_do_screenshots[0] then
                setVirtualKeyDown(0x77, true)  -- VK_F8
                wait(50)
                setVirtualKeyDown(0x77, false)
            end
            
            -- Небольшая пауза
            wait(100)
            
            -- Устанавливаем флаг ожидания диалогов
            waiting_for_carm_dialogs = true
            carm_dialog_count = 0
            
            -- Пишем /carm
            sampSendChat("/carm")
        end)
    end
    
    -- Логирование сообщений с префиксом [D]
    if text:find("^%[D%]") then
        local time = os.date("%H:%M:%S")
        table.insert(radioDLogs, {time = time, text = text})
        print(string.format("[TSR Helper DEBUG] Залогировано сообщение [D]: %s", text))
        -- Ограничиваем логи до 1000 последних сообщений
        if #radioDLogs > 1000 then
            table.remove(radioDLogs, 1)
        end
        -- Сохраняем логи в ini
        saveRadioDLogs()
    end
end

-- Обработка диалогов
function sampev.onShowDialog(dialogId, style, title, button1, button2, text)
    if not active then return end
    
    -- Получение ранга из /stats
    if dialogId == 235 then
        for line in text:gmatch("[^\n]+") do
            if line:find("Должность: %{......%}(.+)%((.+)%)") then
                local rank = line:match("Должность: %{......%}(.+)%((.+)%)")
                if rank then
                    -- Обновляем ранг, если он был получен из /stats (даже если уже есть значение)
                    -- Это необходимо для первого запуска и обновления через /stats
                    if waitingForRankFromStats or myrank == "" then
                        myrank = rank
                        ini.user.rank = rank
                        inicfg.save(ini, directIni)
                        print("[TSR Helper] Ранг получен: " .. rank)
                        waitingForRankFromStats = false
                        -- Закрываем диалог только если получили ранг
                        return false
                    end
                end
            end
        end
    end
    
    -- Обработка диалогов после /carm
    if waiting_for_carm_dialogs then
        carm_dialog_count = carm_dialog_count + 1
        
        if carm_dialog_count == 1 then
            -- Первый диалог - выбираем 1-й пункт
            lua_thread.create(function()
                wait(100)
                sampSendDialogResponse(dialogId, 1, 0, "")
                wait(100)
                sampCloseCurrentDialogWithButton(0)
            end)
            return false
        elseif carm_dialog_count == 2 then
            -- Второй диалог - закрываем
            lua_thread.create(function()
                wait(100)
                sampSendDialogResponse(dialogId, 1, 0, "")
                wait(100)
                sampCloseCurrentDialogWithButton(0)
                -- Сбрасываем флаги
                waiting_for_carm_dialogs = false
                carm_dialog_count = 0
            end)
            return false
        end
    end
    
    if dialogId == 15254 then
        lua_thread.create(function()
            wait(100)
            sampSendDialogResponse(dialogId, 1, 0, "")
            wait(100)
            sampCloseCurrentDialogWithButton(0)
        end)
        return false
    elseif dialogId == 15253 then
        lua_thread.create(function()
            wait(100)
            sampSendDialogResponse(dialogId, 1, 1, "")
            wait(100)
            sampCloseCurrentDialogWithButton(0)
        end)
        return false
    elseif dialogId == 0 and showTimer[0] then
        -- Проверяем текст диалога (загрузка вертолёта)
        if text:find("Вы успешно загрузили вертолет") or text:find("Введите /carm") then
            timerActive = true
            timerStartTime = os.clock()
        end
    end
end

imgui.OnFrame(function() return boxSettingsWindow[0] end, function()
    imgui.SetNextWindowSize(imgui.ImVec2(400, 300), imgui.Cond.FirstUseEver)
    imgui.Begin(u8"Настройки счётчика ящиков", boxSettingsWindow)
    
    imgui.Text(u8"Позиция счётчика на экране:")
    imgui.TextColored(imgui.ImVec4(0.5, 0.5, 0.5, 1), u8"Нажмите кнопку и выберите позицию мышкой")
    if imgui.Button(u8"Задать позицию мышкой", imgui.ImVec2(-1, 30)) then 
        redBox = 1 
        boxSettingsWindow[0] = false
    end
    
    imgui.Separator()
    imgui.Text(u8"Точная настройка:")
    if imgui.SliderInt(u8"Позиция X", posX, 0, 1920) then
        ini.settings.pos_x = posX[0]
        saveBoxSettings()
    end
    if imgui.SliderInt(u8"Позиция Y", posY, 0, 1080) then
        ini.settings.pos_y = posY[0]
        saveBoxSettings()
    end
    
    imgui.Separator()
    if imgui.Button(u8"Сбросить счётчик", imgui.ImVec2(-1, 30)) then
        box_count = 0
        sampAddChatMessage("[TSR] Счётчик сброшен!", 0x00FF00)
    end
    
    imgui.End()
end)

imgui.OnFrame(function() return postWindow[0] end, function()
    imgui.SetNextWindowSize(imgui.ImVec2(400, 260), imgui.Cond.FirstUseEver)
    local screenX, screenY = getScreenResolution()
    imgui.SetNextWindowPos(imgui.ImVec2(screenX / 2, screenY / 2), imgui.Cond.FirstUseEver, imgui.ImVec2(0.5, 0.5))
    
    imgui.Begin(u8"Управление постом", postWindow, imgui.WindowFlags.NoResize)
    
    imgui.Text(u8"Название поста:")
    imgui.PushItemWidth(-1)
    imgui.InputText(u8"##post_name", postNameInput, 256)
    imgui.PopItemWidth()
    
    imgui.Spacing()
    imgui.Checkbox(u8"Авто /time + F8 при докладе", autoTimeF8Post)
    imgui.Spacing()
    imgui.Separator()
    imgui.Spacing()
    
    local surname = mynick:match("_(.+)") or mynick
    local tag_prefix = mytag ~= "" and (mytag .. " ") or ""
    local post_name = u8:decode(ffi.string(postNameInput))
    
    if imgui.Button(u8"Начать пост", imgui.ImVec2(-1, 30)) then
        if post_name == "" then
            sampAddChatMessage("[TSR Helper] Введите название поста!", 0xFFFF00)
        else
            sampSendChat(string.format("/r %s%s %s, заступил на пост: %s, состояние: стабильное.", tag_prefix, myrank, surname, post_name))
            if autoTimeF8Post[0] then
                postWindow[0] = false
                lua_thread.create(function()
                    wait(500)
                    sampSendChat("/time")
                    wait(100)
                    setVirtualKeyDown(0x77, true)
                    wait(50)
                    setVirtualKeyDown(0x77, false)
                end)
            end
        end
    end
    
    if imgui.Button(u8"Статус поста", imgui.ImVec2(-1, 30)) then
        if post_name == "" then
            sampAddChatMessage("[TSR Helper] Введите название поста!", 0xFFFF00)
        else
            sampSendChat(string.format("/r %s%s %s, местоположение: %s, состояние: стабильное.", tag_prefix, myrank, surname, post_name))
            if autoTimeF8Post[0] then
                postWindow[0] = false
                lua_thread.create(function()
                    wait(500)
                    sampSendChat("/time")
                    wait(100)
                    setVirtualKeyDown(0x77, true)
                    wait(50)
                    setVirtualKeyDown(0x77, false)
                end)
            end
        end
    end
    
    if imgui.Button(u8"Конец поста", imgui.ImVec2(-1, 30)) then
        if post_name == "" then
            sampAddChatMessage("[TSR Helper] Введите название поста!", 0xFFFF00)
        else
            sampSendChat(string.format("/r %s%s %s, покидаю пост: %s, состояние: стабильное.", tag_prefix, myrank, surname, post_name))
            if autoTimeF8Post[0] then
                postWindow[0] = false
                lua_thread.create(function()
                    wait(500)
                    sampSendChat("/time")
                    wait(100)
                    setVirtualKeyDown(0x77, true)
                    wait(50)
                    setVirtualKeyDown(0x77, false)
                end)
            end
        end
    end
    
    imgui.End()
end)

-- Окно настроек
imgui.OnFrame(function() return settingsWindow[0] end, function()
    imgui.SetNextWindowSize(imgui.ImVec2(500, 400), imgui.Cond.FirstUseEver)
    imgui.SetNextWindowPos(imgui.ImVec2(sw / 2, sh / 2), imgui.Cond.FirstUseEver, imgui.ImVec2(0.5, 0.5))
    imgui.Begin(u8"Настройки TSR Helper", settingsWindow, imgui.WindowFlags.NoResize)
    
    imgui.TextColored(imgui.ImVec4(1, 0.8, 0, 1), u8"Основные настройки:")
    imgui.Separator()
    imgui.Spacing()
    
    -- Глобальный переключатель скриншотов
    if imgui.Checkbox(u8"Разрешить делать скриншоты (F8)", checkbox_do_screenshots) then
        ini.settings.do_screenshots = checkbox_do_screenshots[0]
        inicfg.save(ini, directIni)
    end
    imgui.Spacing()
    
    -- Автодоставка
    if imgui.Checkbox(u8"Автодоставка (автоматические скрины и /carm)", autoDelivery) then
        active = autoDelivery[0]
        ini.settings.auto_delivery = autoDelivery[0]
        inicfg.save(ini, directIni)
    end
    imgui.Spacing()
    
    -- Авто-скриншоты
    if imgui.Checkbox(u8"Автоматические скриншоты (битва за завод, материалы)", autoScreenshot) then
        ini.settings.auto_screenshot = autoScreenshot[0]
        inicfg.save(ini, directIni)
    end
    imgui.Spacing()
    
    -- Авто-скриншоты на КПП
    if imgui.Checkbox(u8"Автоматические скриншоты на посту КПП", autoScreenshotKpp) then
        ini.settings.auto_screenshot_kpp = autoScreenshotKpp[0]
        inicfg.save(ini, directIni)
    end
    imgui.Spacing()
    
    -- Количество материалов для скриншота
    imgui.Text(u8"Количество материалов для скриншота:")
    if imgui.SliderInt(u8"##materials", materialsAmount, 10, 100) then
        ini.settings.materials_amount = materialsAmount[0]
        inicfg.save(ini, directIni)
    end
    imgui.Spacing()
    
    -- Секундомер доставки
    if imgui.Checkbox(u8"Секундомер доставки материалов (вертолёт)", showTimer) then
        ini.settings.show_timer = showTimer[0]
        inicfg.save(ini, directIni)
    end
    imgui.Spacing()
    
    -- Кнопка настройки позиции секундомера
    if imgui.Button(u8"Настроить позицию секундомера", imgui.ImVec2(-1, 30)) then
        redBoxTimer = 1
        settingsWindow[0] = false
    end
    
    imgui.Spacing()
    imgui.Separator()
    imgui.Spacing()
    
    -- Управление тегом
    imgui.TextColored(imgui.ImVec4(1, 0.8, 0, 1), u8"Тег для радио:")
    imgui.Separator()
    imgui.Spacing()
    
    if mytag ~= "" then
        imgui.Text(u8"Текущий тег: " .. u8(mytag))
    else
        imgui.Text(u8"Тег не установлен")
    end
    imgui.Spacing()
    
    imgui.Text(u8"Введите новый тег:")
    imgui.PushItemWidth(200)
    imgui.InputText(u8"##tagInput", inputTagSettings, 256)
    imgui.PopItemWidth()
    
    imgui.Spacing()
    if imgui.Button(u8"Применить тег", imgui.ImVec2(150, 30)) then
        local tag_raw = ffi.string(inputTagSettings)
        local tag = u8:decode(tag_raw)
        
        if tag ~= "" then
            local tag_lower = tag:lower()
            if tag_lower:find("ком") then
                local tag_part = tag_lower:match("ком%s+(.+)")
                if tag_part then
                    mytag = string.format("[Ком.%s]", tag_part:upper())
                else
                    mytag = "[Ком.ОБП]"
                end
            else
                mytag = "[" .. tag:upper() .. "]"
            end
            ini.user.tag = mytag
            inicfg.save(ini, directIni)
            sampAddChatMessage("[TSR Helper] Тег успешно изменён на: " .. mytag, 0x00FF00)
            imgui.StrCopy(inputTagSettings, "")
        end
    end
    imgui.SameLine()
    if imgui.Button(u8"Удалить тег", imgui.ImVec2(150, 30)) then
        mytag = ""
        ini.user.tag = ""
        inicfg.save(ini, directIni)
        sampAddChatMessage("[TSR Helper] Тег удалён!", 0x00FF00)
    end
    
    imgui.Spacing()
    imgui.Separator()
    imgui.Spacing()
    
    -- Управление рангом
    imgui.TextColored(imgui.ImVec4(1, 0.8, 0, 1), u8"Должность (Ранг):")
    imgui.Separator()
    imgui.Spacing()
    
    if myrank ~= "" then
        imgui.Text(u8"Текущая должность: " .. u8(myrank))
    else
        imgui.Text(u8"Должность не установлена")
    end
    imgui.Spacing()
    
    imgui.Text(u8"Введите новую должность:")
    imgui.PushItemWidth(250)
    imgui.InputText(u8"##rankInput", inputRankSettings, 256)
    imgui.PopItemWidth()
    imgui.TextColored(imgui.ImVec4(0.5, 0.5, 0.5, 1), u8"Примеры: Новичок, Боец, Старший Боец, Сержант и т.д.")
    
    imgui.Spacing()
    if imgui.Button(u8"Обновить должность", imgui.ImVec2(150, 30)) then
        local rank_raw = ffi.string(inputRankSettings)
        local rank = u8:decode(rank_raw)
        
        if rank ~= "" then
            myrank = rank
            ini.user.rank = rank
            inicfg.save(ini, directIni)
            sampAddChatMessage("[TSR Helper] Должность успешно изменена на: " .. rank, 0x00FF00)
            imgui.StrCopy(inputRankSettings, "")
        else
            sampAddChatMessage("[TSR Helper] Ошибка! Введите корректное имя должности", 0xFF0000)
        end
    end
    imgui.SameLine()
    if imgui.Button(u8"Получить из /stats", imgui.ImVec2(150, 30)) then
        lua_thread.create(function()
            sampSendChat("/stats")
            wait(500)
        end)
        sampAddChatMessage("[TSR Helper] Отправлена команда /stats. Должность будет автоматически получена.", 0xFFFF00)
    end
    imgui.SameLine()
    if imgui.Button(u8"Удалить должность", imgui.ImVec2(150, 30)) then
        myrank = ""
        ini.user.rank = ""
        inicfg.save(ini, directIni)
        sampAddChatMessage("[TSR Helper] Должность удалена!", 0x00FF00)
    end
    
    imgui.Spacing()
    imgui.Separator()
    imgui.Spacing()
    
    -- Позиция счётчика
    imgui.TextColored(imgui.ImVec4(1, 0.8, 0, 1), u8"Позиция счётчика ящиков:")
    imgui.Separator()
    imgui.Spacing()
    
    if imgui.Button(u8"Настроить позицию счётчика", imgui.ImVec2(-1, 35)) then
        boxSettingsWindow[0] = true
        settingsWindow[0] = false
    end
    imgui.End()
end)

-- Окно первого запуска для ввода ника
imgui.OnFrame(function() return firstRunWindow[0] end, function()
    imgui.SetNextWindowSize(imgui.ImVec2(500, 320), imgui.Cond.Always)
    imgui.SetNextWindowPos(imgui.ImVec2(sw / 2, sh / 2), imgui.Cond.Always, imgui.ImVec2(0.5, 0.5))
    imgui.Begin(u8"Первый запуск TSR Helper", firstRunWindow, imgui.WindowFlags.NoResize + imgui.WindowFlags.NoCollapse)
    
    imgui.TextWrapped(u8"Добро пожаловать! Для корректной работы автодоклада и автодоставки введите ваши данные:")
    imgui.Spacing()
    imgui.Separator()
    imgui.Spacing()
    
    imgui.Text(u8"Введите ваш игровой ник (Например: Sigma_Pro):")
    imgui.InputText(u8"##nickname", inputNickname, 256)
    
    imgui.Spacing()
    imgui.Text(u8"Введите ваш тег (Например: обп, ком обп или оставьте пустым):")
    imgui.InputText(u8"##tag", inputTag, 256)
    imgui.TextColored(imgui.ImVec4(0.5, 0.5, 0.5, 1), u8"обп -> [ОБП] | ком обп -> [Ком.ОБП]")
    
    imgui.Spacing()
    imgui.TextColored(imgui.ImVec4(1, 0.8, 0.3, 1), u8"Важно: Ранг будет автоматически получен из /stats")
    imgui.Spacing()
    imgui.Separator()
    imgui.Spacing()
    
    if imgui.Button(u8"Сохранить и продолжить", imgui.ImVec2(-1, 40)) then
        local nick = ffi.string(inputNickname)
        local tag_raw = ffi.string(inputTag)
        local tag = u8:decode(tag_raw)  -- Декодируем из UTF-8 в CP1251
        
        if nick ~= "" and nick:find("_") then
            ini.user.nickname = nick
            mynick = nick
            
            -- Обработка тега
            if tag ~= "" then
                local tag_lower = tag:lower()
                if tag_lower:find("ком") then
                    -- Извлекаем часть после "ком "
                    local tag_part = tag_lower:match("ком%s+(.+)")
                    if tag_part then
                        mytag = string.format("[Ком.%s]", tag_part:upper())
                    else
                        mytag = "[Ком.ОБП]"
                    end
                else
                    mytag = "[" .. tag:upper() .. "]"
                end
                ini.user.tag = mytag
            else
                mytag = ""
                ini.user.tag = ""
            end
            
            -- Получаем ранг из /stats
            waitingForRankFromStats = true
            rankAcquireTimeout = os.time() + 15  -- Тайм-аут 15 секунд
            
            lua_thread.create(function()
                sampSendChat("/stats")
                wait(500)
            end)
            
            inicfg.save(ini, directIni)
            
            -- Показываем сообщение о том что идёт получение ранга
            sampAddChatMessage("[TSR Helper] Настройки сохранены! Получаю вашу должность из /stats...", 0xFFFF00)
            
            -- Закроем окно только если получили ранг или истёк таймаут
            -- Используем таймер для проверки
            local checkRankThread = lua_thread.create(function()
                local attempts = 0
                while attempts < 30 do  -- 30 попыток по 100мс = 3 секунды
                    if myrank ~= "" then
                        -- Ранг получен успешно
                        firstRunWindow[0] = false
                        sampAddChatMessage("[TSR Helper] Должность успешно получена: " .. myrank, 0x00FF00)
                        break
                    end
                    wait(100)
                    attempts = attempts + 1
                end
                
                if myrank == "" then
                    -- Ранг не получен, но окно закроется со статусом что нужно выполнить /stats вручную
                    firstRunWindow[0] = false
                    sampAddChatMessage("[TSR Helper] Не удалось получить должность автоматически. Пожалуйста выполните /stats вручную.", 0xFFFF00)
                end
            end)
        else
            sampAddChatMessage("[TSR Helper] Ошибка! Введите корректный ник (формат: Имя_Фамилия)", 0xFF0000)
        end
    end
    
    imgui.End()
end)

-- Окно генератора отчёта для похвалы
imgui.OnFrame(function() return reportWindow[0] end, function()
    imgui.SetNextWindowSize(imgui.ImVec2(900, 700), imgui.Cond.FirstUseEver)
    imgui.SetNextWindowPos(imgui.ImVec2(sw / 2, sh / 2), imgui.Cond.FirstUseEver, imgui.ImVec2(0.5, 0.5))
    imgui.Begin(u8"Генератор отчёта для похвалы", reportWindow, imgui.WindowFlags.NoResize)
    
    imgui.TextColored(imgui.ImVec4(1, 0.8, 0, 1), u8"Заполните форму для генерации отчёта:")
    imgui.Separator()
    imgui.Spacing()
    
    -- Основная информация
    imgui.TextColored(imgui.ImVec4(0.5, 1, 0.5, 1), u8"Ник сотрудника (автоматически):")
    imgui.Text(u8(mynick))
    
    imgui.TextColored(imgui.ImVec4(0.5, 1, 0.5, 1), u8"Должность (автоматически):")
    imgui.Text(u8(myrank))
    
    imgui.Text(u8"Портфолио (/jobprogress + /time) - ссылка:")
    imgui.PushItemWidth(250)
    if imgui.InputText(u8"##portfolio", report.portfolio_link, 512) then
        saveReportLinks()
    end
    imgui.PopItemWidth()
    
    imgui.Spacing()
    imgui.Separator()
    imgui.TextColored(imgui.ImVec4(0.5, 1, 0.5, 1), u8"Выберите выполненные работы и укажите ссылки:")
    imgui.Separator()
    imgui.Spacing()
    
    -- Работа 1: Битва за завод
    if imgui.Checkbox(u8"Битва за завод", report.work1_enabled) then
        saveReportLinks()
    end
    if report.work1_enabled[0] then
        imgui.SameLine()
        imgui.PushItemWidth(185)
        if imgui.InputText(u8"##work1", report.work1_link, 512) then
            saveReportLinks()
        end
        imgui.PopItemWidth()
    end
    
    -- Работа 2: 50 материалов
    if imgui.Checkbox(u8"50 материалов", report.work2_enabled) then
        saveReportLinks()
    end
    if report.work2_enabled[0] then
        imgui.SameLine()
        imgui.PushItemWidth(185)
        if imgui.InputText(u8"##work2", report.work2_link, 512) then
            saveReportLinks()
        end
        imgui.PopItemWidth()
    end
    
    -- Работа 3: Пеший патруль
    if imgui.Checkbox(u8"Пеший патруль", report.work3_enabled) then
        saveReportLinks()
    end
    if report.work3_enabled[0] then
        imgui.SameLine()
        imgui.PushItemWidth(185)
        if imgui.InputText(u8"##work3", report.work3_link, 512) then
            saveReportLinks()
        end
        imgui.PopItemWidth()
    end
    
    -- Работа 4: Поставки на каргобобе
    if imgui.Checkbox(u8"Поставки на каргобобе", report.work4_enabled) then
        saveReportLinks()
    end
    if report.work4_enabled[0] then
        imgui.SameLine()
        imgui.PushItemWidth(185)
        if imgui.InputText(u8"##work4", report.work4_link, 512) then
            saveReportLinks()
        end
        imgui.PopItemWidth()
    end
    
    -- Работа 5: Поставка материалов на фуре
    if imgui.Checkbox(u8"Поставка материалов на фуре", report.work5_enabled) then
        saveReportLinks()
    end
    if report.work5_enabled[0] then
        imgui.SameLine()
        imgui.PushItemWidth(185)
        if imgui.InputText(u8"##work5", report.work5_link, 512) then
            saveReportLinks()
        end
        imgui.PopItemWidth()
    end
    
    -- Работа 6: Тренировка
    if imgui.Checkbox(u8"Тренировка", report.work6_enabled) then
        saveReportLinks()
    end
    if report.work6_enabled[0] then
        imgui.SameLine()
        imgui.PushItemWidth(185)
        if imgui.InputText(u8"##work6", report.work6_link, 512) then
            saveReportLinks()
        end
        imgui.PopItemWidth()
    end
    
    -- Работа 7: Лекция
    if imgui.Checkbox(u8"Лекция", report.work7_enabled) then
        saveReportLinks()
    end
    if report.work7_enabled[0] then
        imgui.SameLine()
        imgui.PushItemWidth(185)
        if imgui.InputText(u8"##work7", report.work7_link, 512) then
            saveReportLinks()
        end
        imgui.PopItemWidth()
    end
    
    -- Работа 8: Пост 20 минут
    if imgui.Checkbox(u8"Пост 20 минут", report.work8_enabled) then
        saveReportLinks()
    end
    if report.work8_enabled[0] then
        imgui.SameLine()
        imgui.PushItemWidth(185)
        if imgui.InputText(u8"##work8", report.work8_link, 512) then
            saveReportLinks()
        end
        imgui.PopItemWidth()
    end
    
    imgui.Spacing()
    imgui.Separator()
    imgui.Spacing()
    
    imgui.TextColored(imgui.ImVec4(0.5, 1, 0.5, 1), u8"Дата и подпись (заполняются автоматически):")
    imgui.Text(u8(string.format("Дата: %s", os.date("%d.%m.%Y"))))
    local surname = mynick:match("_(.+)") or mynick
    imgui.Text(u8(string.format("Подпись: %s", surname)))
    
    imgui.Spacing()
    imgui.Separator()
    imgui.Spacing()
    
    -- Кнопка очистки
    if imgui.Button(u8"Очистить все поля", imgui.ImVec2(-1, 40)) then
        clearReportFields()
        sampAddChatMessage("[TSR Helper] Все поля отчёта очищены!", 0x00FF00)
    end
    
    imgui.Spacing()
    
    -- Кнопка копирования
    if imgui.Button(u8"Скопировать форму в буфер обмена", imgui.ImVec2(-1, 50)) then
        local portfolio = ffi.string(report.portfolio_link)
        
        -- Формируем список работ
        local works = {}
        if report.work1_enabled[0] then
            local link = ffi.string(report.work1_link)
            if link ~= "" then
                table.insert(works, string.format("[url=%s]Битва за завод[/url]", link))
            end
        end
        if report.work2_enabled[0] then
            local link = ffi.string(report.work2_link)
            if link ~= "" then
                table.insert(works, string.format("[url=%s]Материалы[/url]", link))
            end
        end
        if report.work3_enabled[0] then
            local link = ffi.string(report.work3_link)
            if link ~= "" then
                table.insert(works, string.format("[url=%s]Пеший патруль[/url]", link))
            end
        end
        if report.work4_enabled[0] then
            local link = ffi.string(report.work4_link)
            if link ~= "" then
                table.insert(works, string.format("[url=%s]Поставки на каргобобе[/url]", link))
            end
        end
        if report.work5_enabled[0] then
            local link = ffi.string(report.work5_link)
            if link ~= "" then
                table.insert(works, string.format("[url=%s]Поставка материалов на фуре[/url]", link))
            end
        end
        if report.work6_enabled[0] then
            local link = ffi.string(report.work6_link)
            if link ~= "" then
                table.insert(works, string.format("[url=%s]Тренировка[/url]", link))
            end
        end
        if report.work7_enabled[0] then
            local link = ffi.string(report.work7_link)
            if link ~= "" then
                table.insert(works, string.format("[url=%s]Лекция[/url]", link))
            end
        end
        if report.work8_enabled[0] then
            local link = ffi.string(report.work8_link)
            if link ~= "" then
                table.insert(works, string.format("[url=%s]Пост 20 минут[/url]", link))
            end
        end
        
        local works_string = table.concat(works, ", ")
        
        -- Получаем только фамилию для подписи
        local surname = mynick:match("_(.+)") or mynick
        
        -- Формируем итоговую форму с автоматической датой и подписью
        local final_report = string.format(
            "Ваш игровой Nick_Name: %s\nВаша фракция и должность: ТСР, %s\nПортфолио (( /jobprogress + /time)): [url=%s]jobprogress[/url]\nОснование для выдачи (С док-вами): %s\nДата: %s\nПодпись: %s",
            mynick,
            myrank,
            portfolio,
            works_string,
            os.date("%d.%m.%Y"),
            surname
        )
        
        -- Копируем в буфер обмена через ImGui (UTF-8)
        imgui.SetClipboardText(u8(final_report))
        sampAddChatMessage("[TSR Helper] Форма скопирована в буфер обмена!", 0x00FF00)
    end
    
    imgui.End()
end)

-- Окно лекций и тренировок
imgui.OnFrame(function() return lectureWindow[0] end, function()
    imgui.SetNextWindowSize(imgui.ImVec2(600, 600), imgui.Cond.FirstUseEver)
    imgui.SetNextWindowPos(imgui.ImVec2(sw / 2, sh / 2), imgui.Cond.FirstUseEver, imgui.ImVec2(0.5, 0.5))
    imgui.Begin(u8"Лекции и Тренировки", lectureWindow, imgui.WindowFlags.NoResize)
    
    -- Вкладка Лекции
    imgui.TextColored(imgui.ImVec4(1, 0.8, 0, 1), u8"Лекции:")
    imgui.Separator()
    imgui.Spacing()
    
    for i, lecture in ipairs(lectures) do
        if imgui.Button(u8(lecture.name), imgui.ImVec2(-1, 40)) then
            conductLecture(i)
        end
        imgui.Spacing()
    end
    
    imgui.Spacing()
    imgui.Separator()
    imgui.Spacing()
    
    -- Вкладка Тренировки
    imgui.TextColored(imgui.ImVec4(1, 0.8, 0, 1), u8"Тренировки:")
    imgui.Separator()
    imgui.Spacing()
    
    if imgui.Button(u8"Начать тренировку (Отжимания + Приседания)", imgui.ImVec2(-1, 50)) then
        trainingPushups()
    end
    imgui.Spacing()
    
    imgui.Separator()
    imgui.Spacing()
    
    -- Сбор строя
    imgui.TextColored(imgui.ImVec4(1, 0.8, 0, 1), u8"Сбор строя:")
    imgui.Separator()
    imgui.Spacing()
    
    if stroiActive then
        imgui.TextColored(imgui.ImVec4(1, 0, 0, 1), u8"Сбор строя активен!")
        local elapsed = os.clock() - stroiStartTime
        local remaining = math.max(0, 300 - elapsed)
        imgui.Text(u8(string.format("Осталось: %d секунд", remaining)))
    else
        if imgui.Button(u8"Начать сбор строя (5 минут)", imgui.ImVec2(-1, 50)) then
            if mynick ~= "" and myrank ~= "" then
                startStroi()
            else
                sampAddChatMessage("[TSR Helper] Ошибка! Не задан ник или ранг!", 0xFF0000)
            end
        end
    end
    
    imgui.Spacing()
    imgui.Separator()
    imgui.TextColored(imgui.ImVec4(0.5, 0.5, 0.5, 1), u8"Лекции: обычный чат, задержка 3 сек")
    imgui.TextColored(imgui.ImVec4(0.5, 0.5, 0.5, 1), u8"Тренировки: обычный чат + /s")
    imgui.TextColored(imgui.ImVec4(0.5, 0.5, 0.5, 1), u8"Сбор строя: /n каждые 30 сек")
    
    imgui.End()
end)

-- Основное окно TSR Protocol
imgui.OnFrame(function() return window.main[0] end, function()
    imgui.SetNextWindowSize(imgui.ImVec2(800, 600), imgui.Cond.FirstUseEver)
    imgui.SetNextWindowPos(imgui.ImVec2(sw / 2, sh / 2), imgui.Cond.FirstUseEver, imgui.ImVec2(0.5, 0.5))
    imgui.Begin(u8"TSR Protocol", window.main, imgui.WindowFlags.NoResize + imgui.WindowFlags.NoCollapse)
    if imgui.BeginTabBar("##tabs") then
        if imgui.BeginTabItem(u8"Нарушения") then
            imgui.BeginChild("##violations", imgui.ImVec2(0, -30), true)
            renderViolations()
            imgui.EndChild()
            imgui.EndTabItem()
        end
        if imgui.BeginTabItem(u8"Правила") then
            imgui.BeginChild("##rules", imgui.ImVec2(0, 0), true)
            renderRules()
            imgui.EndChild()
            imgui.EndTabItem()
        end
        imgui.EndTabBar()
    end
    imgui.End()
end)

imgui.OnFrame(function() return radioDLogWindow[0] end, function()
    imgui.SetNextWindowSize(imgui.ImVec2(1000, 600), imgui.Cond.FirstUseEver)
    imgui.SetNextWindowPos(imgui.ImVec2(300, 150), imgui.Cond.FirstUseEver)
    imgui.Begin(u8"Логирование рации [D]", radioDLogWindow)
    
    if imgui.BeginTabBar("##radioDTabs") then
        -- Первая вкладка - Отправить сообщение
        if imgui.BeginTabItem(u8"Отправить сообщение") then
            imgui.TextColored(imgui.ImVec4(1, 0.8, 0, 1), u8"Конструктор сообщения по правилам")
            imgui.Separator()
            imgui.Spacing()
            
            -- Напоминание о последних выборах
            if radioDLastSender and radioDLastSender ~= "" then
                imgui.TextColored(imgui.ImVec4(0.5, 1, 0.5, 1), u8(string.format("Последний выбор: %s -> %s", radioDLastSender, radioDLastReceiver)))
                imgui.Spacing()
            end
            
            -- Выбор отправителя
            imgui.Text(u8"Отправитель:")
            imgui.PushItemWidth(200)
            if imgui.BeginCombo(u8"##sender", u8(radioOrganizations[radioDSender[0] + 1])) then
                for i, org in ipairs(radioOrganizations) do
                    if imgui.Selectable(u8(org), radioDSender[0] == i - 1) then
                        radioDSender[0] = i - 1
                        radioDLastSender = radioOrganizations[radioDSender[0] + 1]
                        if saveRadioDChoices then saveRadioDChoices() end
                    end
                end
                imgui.EndCombo()
            end
            imgui.PopItemWidth()
            imgui.Spacing()
            
            -- Выбор канала
            imgui.Text(u8"Канал связи:")
            local isChannelOpen = imgui.new.bool(radioDChannel[0] == 0)
            local isChannelClosed = imgui.new.bool(radioDChannel[0] == 1)
            
            if imgui.Checkbox(u8"Открытый канал ( - )##chan1", isChannelOpen) then
                radioDChannel[0] = 0
            end
            imgui.SameLine()
            if imgui.Checkbox(u8"Закрытый канал (з.к.)##chan2", isChannelClosed) then
                radioDChannel[0] = 1
            end
            imgui.Spacing()
            
            -- Выбор получателя
            imgui.Text(u8"Получатель:")
            imgui.PushItemWidth(200)
            if imgui.BeginCombo(u8"##receiver", u8(radioOrganizations[radioDReceiver[0] + 1])) then
                for i, org in ipairs(radioOrganizations) do
                    if imgui.Selectable(u8(org), radioDReceiver[0] == i - 1) then
                        radioDReceiver[0] = i - 1
                        radioDLastReceiver = radioOrganizations[radioDReceiver[0] + 1]
                        if saveRadioDChoices then saveRadioDChoices() end
                    end
                end
                imgui.EndCombo()
            end
            imgui.PopItemWidth()
            imgui.Spacing()
            
            -- Текст сообщения
            imgui.Text(u8"Текст сообщения:")
            imgui.PushItemWidth(-1)
            imgui.InputTextMultiline(u8"##message", radioDMessage, 256, imgui.ImVec2(0, 100))
            imgui.PopItemWidth()
            imgui.Spacing()
            
            -- ПРЕВЬЮ (ИСПРАВЛЕННОЕ)
            imgui.TextColored(imgui.ImVec4(0.5, 1, 0.5, 1), u8"Превью сообщения:")
            
            local channelText = radioDChannel[0] == 0 and " - " or u8" з.к. " 
            local messageText = ffi.string(radioDMessage)
            
            local senderUTF = u8(radioOrganizations[radioDSender[0] + 1])
            local receiverUTF = u8(radioOrganizations[radioDReceiver[0] + 1])
            
            local preview = string.format("%s%s%s: %s", senderUTF, channelText, receiverUTF, messageText)
            imgui.TextWrapped(preview) 
            
            imgui.Spacing()
            
            -- Кнопка отправки
            if imgui.Button(u8"Отправить сообщение", imgui.ImVec2(-1, 40)) then
                local rawMessage = ffi.string(radioDMessage)
                if rawMessage:len() > 0 then
                    local channelSymbol = radioDChannel[0] == 0 and " - " or " з.к. "
                    local senderOrg = radioOrganizations[radioDSender[0] + 1]
                    local receiverOrg = radioOrganizations[radioDReceiver[0] + 1]
                    
                    -- Конвертация UTF-8 обратно в CP1251 для чата игры
                    local convertedMsg = u8:decode(rawMessage)
                    
                    -- Вернули /d в начало команды
                    local fullCommand = string.format("/d %s%s%s: %s", senderOrg, channelSymbol, receiverOrg, convertedMsg)
                    
                    sampSendChat(fullCommand)
                    sampAddChatMessage("{00FF00}[TSR Helper] {FFFFFF}Сообщение отправлено в департамент!", -1)
                    imgui.StrCopy(radioDMessage, "")
                else
                    sampAddChatMessage("{FF0000}[TSR Helper] {FFFFFF}Ошибка! Введите текст сообщения", -1)
                end
            end
            imgui.EndTabItem()
        end
        
        -- Вторая вкладка - Логирование
        if imgui.BeginTabItem(u8"Логирование [D]") then
            if imgui.Button(u8"Очистить лог", imgui.ImVec2(150, 30)) then
                radioDLogs = {}
                sampAddChatMessage("[TSR Helper] Логирование очищено", 0x00FF00)
            end
            imgui.SameLine()
            imgui.Text(u8(string.format("Всего сообщений: %d", #radioDLogs)))
            imgui.Separator()
            
            imgui.BeginChild("##radioDLogsChild", imgui.ImVec2(0, 0), true)
            for i = #radioDLogs, 1, -1 do
                local log = radioDLogs[i]
                imgui.TextColored(imgui.ImVec4(0.5, 1, 0.5, 1), u8(log.time .. " | "))
                imgui.SameLine()
                imgui.TextWrapped(u8(log.text))
                imgui.Spacing()
            end
            imgui.EndChild()
            imgui.EndTabItem()
        end
        
        imgui.EndTabBar()
    end
    
    imgui.End()
end)