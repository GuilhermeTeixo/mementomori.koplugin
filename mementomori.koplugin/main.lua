--[[--
Memento Mori — mostra sua vida em semanas dentro do KOReader.

Inspirado em calendários "life in weeks" (ex.: memento-mori-calendar.netlify.app).
Você informa sua data de nascimento uma vez; a partir daí o plugin sempre
recalcula quantas semanas você já viveu com base na data atual do sistema.

@module koplugin.MementoMori

Copyright (C) 2026 Guilherme

This program is free software: you can redistribute it and/or modify
it under the terms of the GNU Affero General Public License as published
by the Free Software Foundation, either version 3 of the License, or
(at your option) any later version.

This program is distributed in the hope that it will be useful,
but WITHOUT ANY WARRANTY; without even the implied warranty of
MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the
GNU Affero General Public License for more details.

You should have received a copy of the GNU Affero General Public License
along with this program. If not, see <https://www.gnu.org/licenses/>.
]]--

local Blitbuffer = require("ffi/blitbuffer")
local CenterContainer = require("ui/widget/container/centercontainer")
local DataStorage = require("datastorage")
local Dispatcher = require("dispatcher")
local Device = require("device")
local FrameContainer = require("ui/widget/container/framecontainer")
local Font = require("ui/font")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local InfoMessage = require("ui/widget/infomessage")
local InputContainer = require("ui/widget/container/inputcontainer")
local InputDialog = require("ui/widget/inputdialog")
local lfs = require("libs/libkoreader-lfs")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local Widget = require("ui/widget/widget")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local TextWidget = require("ui/widget/textwidget")
local Screen = Device.screen
local T = require("ffi/util").template

-- ===================== Tradução própria do plugin =====================
-- O gettext padrão do KOReader só carrega traduções empacotadas junto do
-- app; não há hoje um jeito simples de plugins de terceiros contribuírem
-- strings nele. Então usamos um dicionário próprio (mementomori_l10n.lua),
-- bem simples de estender: basta editar aquele arquivo, sem recompilar nada.
-- O nome do arquivo é único de propósito: um "l10n.lua" genérico poderia
-- colidir com o de outro plugin no cache de módulos do Lua.
local L10N = require("mementomori_l10n")

local function detectLanguage()
    local lang = G_reader_settings and G_reader_settings:readSetting("language")
    -- Sem idioma salvo, o KOReader está no padrão (inglês/C): não assumir pt.
    if not lang or lang == "" or lang == "C" then return "en" end
    return lang:match("^(%a%a)") or "en"
end

local dict = L10N[detectLanguage()]

-- Strings-fonte são em português (pt-BR). Se não houver tradução pro
-- idioma atual (ou o idioma já for português), devolve o texto original.
local function _(msgid)
    if dict and dict[msgid] then
        return dict[msgid]
    end
    return msgid
end

local WEEKS_PER_YEAR = 52
local DEFAULT_LIFE_EXPECTANCY = 90
local WORLD_LIFE_EXPECTANCY = 73.3 -- expectativa de vida ao nascer no mundo (ONU, World Population Prospects 2024)
local SETTING_BIRTHDATE = "memento_mori_birthdate"
local SETTING_LIFE_EXPECTANCY = "memento_mori_life_expectancy"
local SETTING_LIFE_EXPECTANCY_MODE = "memento_mori_life_expectancy_mode" -- "custom" | "world" (média mundial/ONU); "average" era a antiga média
-- nacional (IBGE) e é tratado como "world" pra não quebrar quem já tinha salvo
local SETTING_FOOTER_FORMAT = "memento_mori_footer_format" -- "years_weeks" | "years" | "weeks"
local SETTING_MARGIN = "memento_mori_margin" -- "compact" | "normal" | "wide"
local SETTING_THEME = "memento_mori_theme" -- "light" | "dark"
local MARGINS = { compact = 4, normal = 10, wide = 20 } -- em unidades de scaleBySize
local SETTING_SCREENSAVER_ENABLED = "memento_mori_screensaver_enabled"
local SETTING_SCREENSAVER_SIGNATURE = "memento_mori_screensaver_signature"

--[[ ===================== Grid (o desenho das semanas) ===================== ]]

-- Widget de baixo nível: desenha diretamente no blitbuffer, um retângulo por
-- semana. É bem mais leve que criar milhares de widgets filhos.
-- A grade é dimensionada por "pitch" (distância entre o início de uma célula
-- e o da próxima), que pode ser fracionário: as posições são arredondadas na
-- hora de pintar, então algumas células ficam 1px maiores que outras e a
-- grade ocupa a área disponível inteira, sem sobrar faixa vazia por causa
-- do arredondamento pra um tamanho inteiro de quadrado.
local WeeksGrid = Widget:extend{
    weeks_lived = 0,
    weeks_total = 0,
    cols = WEEKS_PER_YEAR,
    pitch_x = 7,
    pitch_y = 7,
    gap = 1,
    decade_gap = 4, -- espaço extra inserido a cada 10 linhas (10 anos)
    label_gutter = 0, -- largura reservada pros números de década (0, 10, 20...)
    fg_color = nil, -- cor dos quadrados/texto (tema claro: preto; escuro: branco)
    bg_color = nil,
}

function WeeksGrid:init()
    local rows = math.ceil(self.weeks_total / self.cols)
    self.rows = rows
    -- número de "respiros" entre grupos de 10 anos (não conta depois da última linha)
    self.decade_gaps = math.floor((rows - 1) / 10)
    self.dimen = Geom:new{
        w = self.label_gutter + math.floor(self.cols * self.pitch_x) - self.gap,
        h = math.floor(rows * self.pitch_y) - self.gap + self.decade_gaps * self.decade_gap,
    }
    -- um rótulo por década, alinhado à primeira linha de cada grupo de 10 anos
    self.fg_color = self.fg_color or Blitbuffer.COLOR_BLACK
    self.bg_color = self.bg_color or Blitbuffer.COLOR_WHITE
    self.decade_labels = {}
    if self.label_gutter > 0 then
        local face = Font:getFace("cfont", 11)
        for row = 0, rows - 1, 10 do
            self.decade_labels[row] = TextWidget:new{
                text = tostring(row),
                face = face,
                fgcolor = self.fg_color,
            }
        end
    end
end

function WeeksGrid:getSize()
    return self.dimen
end

function WeeksGrid:paintTo(bb, x, y)
    local grid_x = x + self.label_gutter
    for row, label in pairs(self.decade_labels) do
        local ly = y + math.floor(row * self.pitch_y) + math.floor(row / 10) * self.decade_gap
        -- centra o número verticalmente na linha da década
        local label_h = label:getSize().h
        label:paintTo(bb, x, ly + math.floor((self.pitch_y - label_h) / 2))
    end
    for i = 0, self.weeks_total - 1 do
        local col = i % self.cols
        local row = (i - col) / self.cols
        local extra = math.floor(row / 10) * self.decade_gap
        local px = grid_x + math.floor(col * self.pitch_x)
        local py = y + math.floor(row * self.pitch_y) + extra
        local pw = math.floor((col + 1) * self.pitch_x) - math.floor(col * self.pitch_x) - self.gap
        local ph = math.floor((row + 1) * self.pitch_y) - math.floor(row * self.pitch_y) - self.gap

        if i < self.weeks_lived then
            -- semana já vivida: quadrado preenchido
            bb:paintRect(px, py, pw, ph, self.fg_color)
        elseif i == self.weeks_lived then
            -- semana atual: preenchido com um miolo da cor do fundo, pra destacar
            bb:paintRect(px, py, pw, ph, self.fg_color)
            if pw > 3 and ph > 3 then
                bb:paintRect(px + 1, py + 1, pw - 2, ph - 2, self.bg_color)
            end
        else
            -- semana futura: apenas contorno
            bb:paintBorder(px, py, pw, ph, 1, self.fg_color)
        end
    end
end

--[[ ===================== Montagem do calendário (compartilhada) ===================== ]]

-- Constrói o widget visual do calendário (título + grid + rodapé), pronto pra
-- ser exibido em tela (dentro de um CenterContainer) ou pintado direto num
-- blitbuffer offscreen (pra gerar a imagem da tela de descanso).
-- Retorna o widget e as dimensões calculadas pra caber na tela atual.
-- Idade exata (anos completos + semanas desde o último aniversário), pra o
-- rodapé não adiantar o aniversário como faria um simples semanas/52.
-- A grade continua com 52 quadrados por ano, que é a convenção do formato.
local function exactAge(birth_date)
    local y, m, d = birth_date:match("^(%d%d%d%d)-(%d%d)-(%d%d)$")
    y, m, d = tonumber(y), tonumber(m), tonumber(d)
    local now = os.date("*t")
    local years = now.year - y
    local birthday_this_year = os.time{ year = now.year, month = m, day = d, hour = 0, min = 0, sec = 0 }
    if os.time() < birthday_this_year then
        years = years - 1
        birthday_this_year = os.time{ year = now.year - 1, month = m, day = d, hour = 0, min = 0, sec = 0 }
    end
    local weeks_since_birthday = math.floor(os.difftime(os.time(), birthday_this_year) / (7 * 24 * 60 * 60))
    return years, weeks_since_birthday
end

local function formatFooter(weeks_lived, total_weeks, footer_format, birth_date)
    local years_lived, weeks_into_year = exactAge(birth_date)
    local remaining_weeks = math.max(0, total_weeks - weeks_lived)
    local remaining_years = math.floor(remaining_weeks / WEEKS_PER_YEAR)

    if footer_format == "weeks" then
        return T(_("%1 semanas vividas  ·  %2 semanas restantes"), weeks_lived, remaining_weeks)
    elseif footer_format == "years" then
        return T(_("%1 anos vividos  ·  %2 anos restantes"), years_lived, remaining_years)
    end
    return T(
        _("%1 anos e %2 semanas vividos  ·  %3 semanas restantes"),
        years_lived, weeks_into_year, remaining_weeks
    )
end

local function themeColors(theme)
    if theme == "dark" then
        return Blitbuffer.COLOR_WHITE, Blitbuffer.COLOR_BLACK
    end
    return Blitbuffer.COLOR_BLACK, Blitbuffer.COLOR_WHITE
end

local function buildCalendarWidget(weeks_lived, life_expectancy, footer_format, birth_date, margin_name, theme)
    local total_weeks = math.floor(life_expectancy * WEEKS_PER_YEAR)
    if weeks_lived > total_weeks then
        weeks_lived = total_weeks
    end

    -- Dimensiona a grade pra ocupar a tela de verdade. A altura é quem manda
    -- (80-90 linhas contra 52 colunas), então sobra largura: em vez de deixar
    -- faixa vazia dos lados, as células esticam um pouco na horizontal, com
    -- teto de 18% pra continuarem parecendo quadrados, não retângulos.
    local margin = Screen:scaleBySize(MARGINS[margin_name] or MARGINS.normal)
    local rows = math.ceil(total_weeks / WEEKS_PER_YEAR)
    local decade_gaps = math.floor((rows - 1) / 10)
    local label_gutter = Screen:scaleBySize(24) -- números de década na margem esquerda
    local avail_w = Screen:getWidth() - margin * 2 - label_gutter
    local avail_h = Screen:getHeight() - Screen:scaleBySize(68) - margin -- título, rodapé e respiros

    local pitch_y = avail_h / rows
    local decade_gap = math.max(2, math.floor(pitch_y * 0.45))
    pitch_y = (avail_h - decade_gaps * decade_gap) / rows
    local pitch_x = math.min(avail_w / WEEKS_PER_YEAR, pitch_y * 1.18)
    -- em telas muito estreitas a largura manda, e aí a altura acompanha
    pitch_y = math.min(pitch_y, pitch_x * 1.18)
    local gap = math.max(1, math.min(3, math.floor(math.min(pitch_x, pitch_y) * 0.16)))

    local fg_color, bg_color = themeColors(theme)
    local grid = WeeksGrid:new{
        weeks_lived = weeks_lived,
        weeks_total = total_weeks,
        pitch_x = pitch_x,
        pitch_y = pitch_y,
        gap = gap,
        decade_gap = decade_gap,
        label_gutter = label_gutter,
        fg_color = fg_color,
        bg_color = bg_color,
    }

    local title = TextWidget:new{
        text = _("Memento mori"),
        face = Font:getFace("cfont", 18),
        fgcolor = fg_color,
    }

    local footer = TextWidget:new{
        text = formatFooter(weeks_lived, total_weeks, footer_format, birth_date),
        face = Font:getFace("cfont", 14),
        fgcolor = fg_color,
    }

    local content = VerticalGroup:new{
        align = "center",
        title,
        VerticalSpan:new{ width = Screen:scaleBySize(10) },
        grid,
        VerticalSpan:new{ width = Screen:scaleBySize(10) },
        footer,
    }

    local widget = FrameContainer:new{
        background = bg_color,
        bordersize = 0,
        padding = 0,
        content,
    }

    return widget
end

--[[ ===================== Tela cheia do calendário ===================== ]]

local MementoMoriView = InputContainer:extend{
    weeks_lived = 0,
    life_expectancy = DEFAULT_LIFE_EXPECTANCY,
    footer_format = "years_weeks",
    birth_date = nil,
    margin = "normal",
    theme = "light",
}

function MementoMoriView:init()
    self.dimen = Geom:new{ w = Screen:getWidth(), h = Screen:getHeight() }
    -- avisa o UIManager que isso é uma tela cheia, não um popup pequeno,
    -- pra ele fazer um refresh completo em vez de só repintar a região
    -- onde o item de menu foi tocado
    self.covers_fullscreen = true

    -- monta tabelas novas (por instância), em vez de reaproveitar uma
    -- tabela compartilhada da classe
    self.ges_events = {}
    self.key_events = {}

    if Device:isTouchDevice() then
        self.ges_events.Close = {
            GestureRange:new{ ges = "tap", range = self.dimen }
        }
    end
    self.key_events.Close = { { "Back" } }

    local total_weeks = math.floor(self.life_expectancy * WEEKS_PER_YEAR)
    local weeks_lived = self.weeks_lived
    if weeks_lived > total_weeks then
        weeks_lived = total_weeks
    end

    local calendar_widget = buildCalendarWidget(weeks_lived, self.life_expectancy, self.footer_format, self.birth_date, self.margin, self.theme)

    local fg_color = themeColors(self.theme)
    local hint = TextWidget:new{
        text = _("Toque na tela para fechar"),
        face = Font:getFace("cfont", 12),
        fgcolor = fg_color,
    }

    local content = VerticalGroup:new{
        align = "center",
        calendar_widget,
        VerticalSpan:new{ width = Screen:scaleBySize(6) },
        hint,
    }

    self[1] = CenterContainer:new{
        dimen = self.dimen,
        content,
    }
end

function MementoMoriView:paintTo(bb, x, y)
    -- fundo do tema na tela inteira, não só atrás da grade
    local _, bg_color = themeColors(self.theme)
    bb:paintRect(x, y, self.dimen.w, self.dimen.h, bg_color)
    self[1]:paintTo(bb, x, y)
end

function MementoMoriView:onClose()
    UIManager:close(self)
    return true
end

--[[ ===================== Plugin / integração com o menu ===================== ]]

local MementoMori = WidgetContainer:extend{
    name = "mementomori",
    is_doc_only = false,
}

function MementoMori:onDispatcherRegisterActions()
    Dispatcher:registerAction("memento_mori_open", {
        category = "none",
        event = "MementoMoriOpen",
        title = _("Memento Mori (vida em semanas)"),
        general = true,
    })
end

function MementoMori:init()
    self:onDispatcherRegisterActions()
    self.ui.menu:registerToMainMenu(self)
end

function MementoMori:onMementoMoriOpen()
    self:showCalendar()
    return true
end

function MementoMori:addToMainMenu(menu_items)
    -- Escolhas visuais abrem a pré-visualização do calendário ao serem
    -- aplicadas; tocar na tela fecha a prévia e volta pro menu, que
    -- continua aberto embaixo (keep_menu_open).
    local function marginItem(value, label)
        return {
            text = label,
            checked_func = function() return self:getMargin() == value end,
            keep_menu_open = true,
            callback = function(touchmenu_instance)
                G_reader_settings:saveSetting(SETTING_MARGIN, value)
                G_reader_settings:flush()
                if touchmenu_instance then touchmenu_instance:updateItems() end
                self:showPreview()
            end,
        }
    end
    local function themeItem(value, label)
        return {
            text = label,
            checked_func = function() return self:getTheme() == value end,
            keep_menu_open = true,
            callback = function(touchmenu_instance)
                G_reader_settings:saveSetting(SETTING_THEME, value)
                G_reader_settings:flush()
                if touchmenu_instance then touchmenu_instance:updateItems() end
                self:showPreview()
            end,
        }
    end
    local function footerItem(value, label)
        return {
            text = label,
            checked_func = function() return self:getFooterFormat() == value end,
            keep_menu_open = true,
            callback = function(touchmenu_instance)
                G_reader_settings:saveSetting(SETTING_FOOTER_FORMAT, value)
                G_reader_settings:flush()
                if touchmenu_instance then touchmenu_instance:updateItems() end
                self:showPreview()
            end,
        }
    end

    menu_items.memento_mori = {
        text = _("Memento Mori (vida em semanas)"),
        sorting_hint = "more_tools",
        sub_item_table = {
            {
                text = _("Ver calendário de semanas"),
                keep_menu_open = true,
                callback = function() self:showCalendar() end,
            },
            {
                text_func = function()
                    local bd = self:getBirthDate()
                    if bd then
                        return T(_("Data de nascimento: %1"), bd)
                    end
                    return _("Definir data de nascimento")
                end,
                keep_menu_open = true,
                callback = function() self:promptBirthDate() end,
            },
            {
                text_func = function()
                    if self:getLifeExpectancyMode() == "world" then
                        return T(_("Expectativa de vida: %1 anos (média mundial)"), WORLD_LIFE_EXPECTANCY)
                    end
                    return T(_("Expectativa de vida: %1 anos"), self:getLifeExpectancy())
                end,
                keep_menu_open = true,
                sub_item_table = {
                    {
                        text = T(_("Usar média mundial (%1 anos - ONU)"), WORLD_LIFE_EXPECTANCY),
                        checked_func = function() return self:getLifeExpectancyMode() == "world" end,
                        keep_menu_open = true,
                        callback = function(touchmenu_instance)
                            G_reader_settings:saveSetting(SETTING_LIFE_EXPECTANCY_MODE, "world")
                            G_reader_settings:flush()
                            if touchmenu_instance then touchmenu_instance:updateItems() end
                            self:showPreview()
                        end,
                    },
                    {
                        text_func = function()
                            return T(
                                _("Definir expectativa personalizada (atual: %1 anos)"),
                                G_reader_settings:readSetting(SETTING_LIFE_EXPECTANCY) or DEFAULT_LIFE_EXPECTANCY
                            )
                        end,
                        checked_func = function() return self:getLifeExpectancyMode() == "custom" end,
                        callback = function(touchmenu_instance)
                            self:promptLifeExpectancy()
                            if touchmenu_instance then touchmenu_instance:updateItems() end
                        end,
                    },
                },
            },
            {
                text = _("Aparência"),
                keep_menu_open = true,
                sub_item_table = {
                    {
                        text = _("Margem"),
                        keep_menu_open = true,
                        sub_item_table = {
                            marginItem("compact", _("Compacta")),
                            marginItem("normal", _("Normal")),
                            marginItem("wide", _("Ampla")),
                        },
                    },
                    {
                        text = _("Tema"),
                        keep_menu_open = true,
                        sub_item_table = {
                            themeItem("light", _("Claro")),
                            themeItem("dark", _("Escuro")),
                        },
                    },
                    {
                        text = _("Formato do rodapé"),
                        keep_menu_open = true,
                        sub_item_table = {
                            footerItem("years_weeks", _("Anos e semanas")),
                            footerItem("years", _("Somente anos")),
                            footerItem("weeks", _("Somente semanas")),
                        },
                    },
                    {
                        text = _("Pré-visualização"),
                        keep_menu_open = true,
                        callback = function() self:showPreview() end,
                    },
                },
            },
            {
                text = _("Configurar como tela de descanso"),
                keep_menu_open = true,
                callback = function() self:setupScreensaver() end,
            },
            {
                text = _("Gerar imagem agora (ver caminho)"),
                keep_menu_open = true,
                callback = function() self:generateImageNow() end,
            },
        },
    }
end

function MementoMori:getBirthDate()
    return G_reader_settings:readSetting(SETTING_BIRTHDATE)
end

function MementoMori:getLifeExpectancyMode()
    local mode = G_reader_settings:readSetting(SETTING_LIFE_EXPECTANCY_MODE) or "custom"
    if mode == "average" then -- opção antiga (média nacional), removida
        return "world"
    end
    return mode
end

function MementoMori:getLifeExpectancy()
    if self:getLifeExpectancyMode() == "world" then
        return WORLD_LIFE_EXPECTANCY
    end
    return G_reader_settings:readSetting(SETTING_LIFE_EXPECTANCY) or DEFAULT_LIFE_EXPECTANCY
end

function MementoMori:getFooterFormat()
    return G_reader_settings:readSetting(SETTING_FOOTER_FORMAT) or "years_weeks"
end

function MementoMori:getTheme()
    if G_reader_settings:readSetting(SETTING_THEME) == "dark" then
        return "dark"
    end
    return "light"
end

function MementoMori:getMargin()
    local margin = G_reader_settings:readSetting(SETTING_MARGIN)
    if MARGINS[margin] then
        return margin
    end
    return "normal"
end

-- Pré-visualização das escolhas visuais: é o próprio calendário em tela
-- cheia; fechar volta pro menu que ficou aberto embaixo.
function MementoMori:showPreview()
    if self:getBirthDate() then
        self:showCalendar()
    end
end

function MementoMori:promptBirthDate()
    local dialog
    dialog = InputDialog:new{
        title = _("Data de nascimento"),
        description = _("Formato: AAAA-MM-DD, por exemplo 1990-01-01"),
        input = self:getBirthDate() or "",
        input_hint = "1990-01-01",
        buttons = {
            {
                {
                    text = _("Cancelar"),
                    id = "close",
                    callback = function() UIManager:close(dialog) end,
                },
                {
                    text = _("Salvar"),
                    is_enter_default = true,
                    callback = function()
                        local text = dialog:getInputText()
                        local y, m, d = text:match("^(%d%d%d%d)-(%d%d)-(%d%d)$")
                        if not y then
                            UIManager:show(InfoMessage:new{
                                text = _("Data inválida. Use o formato AAAA-MM-DD."),
                            })
                            return
                        end
                        -- validação de verdade: mês/dia existentes (incl.
                        -- ano bissexto) e nada de data no futuro
                        local yn, mn, dn = tonumber(y), tonumber(m), tonumber(d)
                        local days_in_month = { 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31 }
                        if yn % 4 == 0 and (yn % 100 ~= 0 or yn % 400 == 0) then
                            days_in_month[2] = 29
                        end
                        local birth_time = os.time{ year = yn, month = mn, day = dn, hour = 0, min = 0, sec = 0 }
                        if mn < 1 or mn > 12 or dn < 1 or dn > (days_in_month[mn] or 0)
                            or yn < 1900 or birth_time > os.time() then
                            UIManager:show(InfoMessage:new{
                                text = _("Data inválida. Use o formato AAAA-MM-DD."),
                            })
                            return
                        end
                        local first_time = not self:getBirthDate()
                        G_reader_settings:saveSetting(SETTING_BIRTHDATE, text)
                        G_reader_settings:flush()
                        UIManager:close(dialog)
                        if first_time then
                            -- primeira configuração: mostra a grade direto,
                            -- que é o impacto que a pessoa veio ver
                            self:showCalendar()
                        else
                            UIManager:show(InfoMessage:new{
                                text = _("Data de nascimento salva."),
                                timeout = 2,
                            })
                        end
                    end,
                },
            },
        },
    }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
end

function MementoMori:promptLifeExpectancy()
    local dialog
    dialog = InputDialog:new{
        title = _("Expectativa de vida (em anos)"),
        -- abre com o último valor personalizado (ou o padrão), não com o
        -- valor efetivo: se o modo atual é média mundial, mostrar 73.3 aqui
        -- faria um "salvar sem mexer" gravar 73 como personalizado
        input = tostring(G_reader_settings:readSetting(SETTING_LIFE_EXPECTANCY) or DEFAULT_LIFE_EXPECTANCY),
        input_type = "number",
        buttons = {
            {
                {
                    text = _("Cancelar"),
                    callback = function() UIManager:close(dialog) end,
                },
                {
                    text = _("Salvar"),
                    is_enter_default = true,
                    callback = function()
                        local n = tonumber(dialog:getInputText())
                        if not n or n <= 0 or n > 130 then
                            UIManager:show(InfoMessage:new{
                                text = _("Informe um número de anos válido (1-130)."),
                            })
                            return
                        end
                        G_reader_settings:saveSetting(SETTING_LIFE_EXPECTANCY, math.floor(n))
                        G_reader_settings:saveSetting(SETTING_LIFE_EXPECTANCY_MODE, "custom")
                        G_reader_settings:flush()
                        UIManager:close(dialog)
                        self:showPreview()
                    end,
                },
            },
        },
    }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
end

-- Calcula quantas semanas completas já se passaram desde o nascimento,
-- usando a data/hora atual do sistema — por isso o calendário sempre
-- "anda" sozinho, sem precisar reconfigurar nada.
function MementoMori:calculateWeeksLived(birth_date)
    local y, m, d = birth_date:match("^(%d%d%d%d)-(%d%d)-(%d%d)$")
    local birth_time = os.time{
        year = tonumber(y),
        month = tonumber(m),
        day = tonumber(d),
        hour = 0, min = 0, sec = 0,
    }
    local now = os.time()
    local diff_days = os.difftime(now, birth_time) / (24 * 60 * 60)
    local weeks = math.floor(diff_days / 7)
    if weeks < 0 then weeks = 0 end
    return weeks
end

function MementoMori:showCalendar()
    local birth_date = self:getBirthDate()
    if not birth_date then
        UIManager:show(InfoMessage:new{
            text = _("Defina primeiro sua data de nascimento."),
            timeout = 2,
        })
        self:promptBirthDate()
        return
    end

    local weeks_lived = self:calculateWeeksLived(birth_date)
    local life_expectancy = self:getLifeExpectancy()

    UIManager:show(MementoMoriView:new{
        weeks_lived = weeks_lived,
        life_expectancy = life_expectancy,
        footer_format = self:getFooterFormat(),
        birth_date = birth_date,
        margin = self:getMargin(),
        theme = self:getTheme(),
    }, "full")
end

-- Pasta onde a imagem da tela de descanso é salva. Aponte a tela de
-- descanso nativa do KOReader ("Imagem de uma pasta") pra essa pasta.
function MementoMori:getScreensaverDir()
    return DataStorage:getDataDir() .. "/memento_mori"
end

function MementoMori:getScreensaverImagePath()
    return self:getScreensaverDir() .. "/screensaver.png"
end

-- Desenha o calendário atual num blitbuffer offscreen do tamanho da tela
-- e salva como PNG. É essa imagem que a tela de descanso nativa do
-- KOReader vai exibir.
function MementoMori:generateScreensaverImage()
    local birth_date = self:getBirthDate()
    if not birth_date then
        return nil
    end

    local weeks_lived = self:calculateWeeksLived(birth_date)
    local life_expectancy = self:getLifeExpectancy()
    local widget = buildCalendarWidget(weeks_lived, life_expectancy, self:getFooterFormat(), birth_date, self:getMargin(), self:getTheme())
    local size = widget:getSize()

    local screen_w, screen_h = Screen:getWidth(), Screen:getHeight()
    local bb = Blitbuffer.new(screen_w, screen_h)
    local _, bg_color = themeColors(self:getTheme())
    bb:fill(bg_color)

    local x = math.floor((screen_w - size.w) / 2)
    local y = math.floor((screen_h - size.h) / 2)
    widget:paintTo(bb, x, y)

    local dir = self:getScreensaverDir()
    lfs.mkdir(dir)
    local path = self:getScreensaverImagePath()
    bb:writePNG(path, false)
    bb:free()

    -- lembra o que foi gerado, pra não regenerar a mesma imagem a cada suspender
    G_reader_settings:saveSetting(SETTING_SCREENSAVER_SIGNATURE, self:getScreensaverSignature())
    G_reader_settings:flush()

    return path
end

-- Tudo que muda o desenho da imagem, numa string só. Se a assinatura não
-- mudou desde a última geração, a imagem em disco já está certa.
function MementoMori:getScreensaverSignature()
    local birth_date = self:getBirthDate() or ""
    return table.concat({
        birth_date,
        self:calculateWeeksLived(birth_date),
        self:getLifeExpectancy(),
        self:getFooterFormat(),
        self:getMargin(),
        self:getTheme(),
        Screen:getWidth(),
        Screen:getHeight(),
    }, "|")
end

function MementoMori:enableScreensaver()
    G_reader_settings:saveSetting(SETTING_SCREENSAVER_ENABLED, true)
    G_reader_settings:flush()
end

-- Chamado pelo menu: gera a imagem agora e explica como apontar a tela de
-- descanso nativa do KOReader pra ela.
function MementoMori:setupScreensaver()
    local birth_date = self:getBirthDate()
    if not birth_date then
        UIManager:show(InfoMessage:new{
            text = _("Defina primeiro sua data de nascimento."),
            timeout = 2,
        })
        self:promptBirthDate()
        return
    end

    local path = self:generateScreensaverImage()
    if not path then
        UIManager:show(InfoMessage:new{
            text = _("Não foi possível gerar a imagem."),
        })
        return
    end
    self:enableScreensaver()

    UIManager:show(InfoMessage:new{
        text = T(
            _("Imagem gerada em:\n%1\n\nAgora vá em Configurações → Tela → Tela de descanso, escolha \"Imagem de uma pasta\" e selecione a pasta:\n%2\n\nA imagem é atualizada automaticamente toda vez que o dispositivo for suspenso."),
            path, self:getScreensaverDir()
        ),
    })
end

-- Atualiza a imagem sempre que o dispositivo for suspenso, pra tela de
-- descanso sempre refletir a semana atual.
-- Atalho direto do menu: gera a imagem agora e mostra só o caminho, sem
-- as instruções completas (úteis quando você já sabe como configurar a
-- tela de descanso e só quer o caminho pra colar/navegar até ele).
function MementoMori:generateImageNow()
    local birth_date = self:getBirthDate()
    if not birth_date then
        UIManager:show(InfoMessage:new{
            text = _("Defina primeiro sua data de nascimento."),
            timeout = 2,
        })
        self:promptBirthDate()
        return
    end

    local path = self:generateScreensaverImage()
    if not path then
        UIManager:show(InfoMessage:new{
            text = _("Não foi possível gerar a imagem."),
        })
        return
    end
    self:enableScreensaver()

    -- confere se o arquivo realmente existe no disco, pra diferenciar
    -- "não gerei a imagem" de "gerei, mas não estou achando a pasta"
    local ok = lfs.attributes(path, "mode") == "file"
    local status = ok
        and _("Arquivo criado com sucesso.")
        or _("Aviso: o arquivo não foi encontrado após a geração — verifique permissões de escrita nessa pasta.")

    UIManager:show(InfoMessage:new{
        text = T(
            _("%1\n\nCaminho completo da imagem:\n%2\n\nPasta a selecionar na tela de descanso:\n%3"),
            status, path, self:getScreensaverDir()
        ),
    })
end

function MementoMori:onSuspend()
    -- só trabalha pra quem ativou a tela de descanso, e só quando a imagem
    -- mudaria de verdade (semana nova, configuração nova, arquivo sumiu).
    -- Sem isso, todo suspender pagava o custo de gerar um PNG à toa.
    if not G_reader_settings:readSetting(SETTING_SCREENSAVER_ENABLED) then
        return
    end
    if not self:getBirthDate() then
        return
    end
    local signature = G_reader_settings:readSetting(SETTING_SCREENSAVER_SIGNATURE)
    if signature == self:getScreensaverSignature()
        and lfs.attributes(self:getScreensaverImagePath(), "mode") == "file" then
        return
    end
    self:generateScreensaverImage()
end

return MementoMori
