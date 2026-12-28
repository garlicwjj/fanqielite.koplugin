-- Hooks belong to one verified ReaderUI document, never to reader classes.
local UI = require("ui/uimanager")
local Continuous = {}

function Continuous.detach(plugin)
    local state = plugin.continuous
    if not state then return end
    plugin.continuous = nil
    if state.tab and state.tab.callback == state.shelf then
        state.tab.callback = state.old_tab
    end
    if state.ui.onHome == state.shelf then state.ui.onHome = state.old_home end
    if state.status.onEndOfBook == state.finish then
        state.status.onEndOfBook = state.old_finish
    end
    if state.rolling.onGotoViewRel == state.turn then
        state.rolling.onGotoViewRel = state.old_turn
    end
end

local function at_start(rolling)
    local mode = rolling.view and rolling.view.view_mode
    return mode == "page" and rolling.current_page == 1
        or mode == "scroll" and rolling.current_pos == 0
end

function Continuous.attach(plugin)
    Continuous.detach(plugin)
    local ui = plugin.ui
    local status, rolling = ui and ui.status, ui and ui.rolling
    if not status or not rolling or type(status.onEndOfBook) ~= "function"
            or type(rolling.onGotoViewRel) ~= "function" then return end
    local book, index = plugin:current_reader_chapter()
    if not book then return end
    local doc, file, id = ui.document, ui.document.file, book.chapters[index].id
    local state = { status=status, rolling=rolling, old_finish=status.onEndOfBook,
        old_turn=rolling.onGotoViewRel }
    local function active()
        return plugin.continuous == state and plugin.ui == ui and not ui.tearing_down
            and ui.document == doc and doc.file == file
    end
    local function queue(direction)
        if state.queued or plugin.network_busy or plugin.network_wait
                or (plugin.shelf_pages and #plugin.shelf_pages > 0) then return true end
        local page, pos = rolling.current_page, rolling.current_pos
        state.queued = true
        -- ReaderRolling still updates its xpointer after dispatching EndOfBook.
        UI:nextTick(function()
            state.queued = false
            if not active() or page ~= rolling.current_page or pos ~= rolling.current_pos
                    or plugin.network_busy or plugin.network_wait
                    or (plugin.shelf_pages and #plugin.shelf_pages > 0) then return end
            local live, i = plugin:current_reader_chapter()
            if not live or live.id ~= book.id or live.chapters[i].id ~= id then
                plugin:info("当前章节已变化，请从目录重新打开。")
                return
            end
            if not live.chapters[i+direction] then
                plugin:info(direction > 0 and "已读完当前目录的最后一章。" or "已经是第一章。", 3)
                return
            end
            local function current()
                return active() and page == rolling.current_page and pos == rolling.current_pos
                    and not (plugin.shelf_pages and #plugin.shelf_pages > 0)
                    and live.chapters[i] and live.chapters[i].id == id
            end
            plugin:open_chapter(live.id, i+direction, {
                source=id, direction=direction, current=current,
            })
        end)
        return true
    end
    state.finish = function(owner, ...)
        if not active() then return state.old_finish(owner, ...) end
        return queue(1)
    end
    state.turn = function(owner, diff, ...)
        if active() and diff == -1 and at_start(owner) then return queue(-1) end
        return state.old_turn(owner, diff, ...)
    end
    plugin.continuous = state
    status.onEndOfBook, rolling.onGotoViewRel = state.finish, state.turn
    state.ui = ui
    -- SimpleUI may bind the file-browser tab when ReaderUI is shown, after
    -- ReaderReady. Chain only the current instance, after that binding.
    if ui.menu then
        UI:nextTick(function()
            if not active() then return end
            local menu = ui.menu
            local tab = menu.menu_items and menu.menu_items.filemanager
            -- MenuSorter moves tab definitions out of menu_items on first use.
            for _, item in ipairs(menu.tab_item_table or {}) do
                if item.id == "filemanager" then tab = item; break end
            end
            state.old_home = ui.onHome
            state.shelf = function()
                if not active() then return end
                if menu.onTapCloseMenu then menu:onTapCloseMenu() end
                plugin:show_home()
                return true
            end
            if tab and type(tab.callback) == "function" then
                state.tab, state.old_tab = tab, tab.callback
                tab.callback = state.shelf
            end
            if type(state.old_home) == "function" then ui.onHome = state.shelf end
        end)
    end
end

function Continuous.leave(plugin)
    local state = plugin.continuous
    if not state then return end
    plugin:close_pages()
    if state.old_tab then return state.old_tab() end
    if state.old_home then return state.old_home(state.ui) end
end

-- Keep the last painted frame over the file manager while KOReader loads
-- the next XHTML. Never replace global UI functions or change user settings.
function Continuous.switch(plugin, path, after_open)
    local reader = require("apps/reader/readerui")
    local container = require("ui/widget/container/widgetcontainer")
    local frame = container:new{ covers_fullscreen=true }
    local simple = plugin.ui.simpleui
    local suppress = simple and plugin.ui._simpleui_reload_patched
    local old = suppress and simple._suppress_closing_notice
    local function release()
        if not frame then return end
        local widget = frame
        frame = nil
        UI:close(widget)
    end
    UI:show(frame)
    if suppress then simple._suppress_closing_notice = true end
    local ok, result = pcall(reader.showReader, reader, path, nil, true, nil, after_open)
    if suppress then simple._suppress_closing_notice = old end
    if not ok or result == false then release(); return false end
    -- showReader queues its document load before this cleanup, including on
    -- devices without SimpleUI. Failure must not leave a fullscreen blocker.
    UI:nextTick(release)
    return true
end

-- Run after KOReader restores the target's sidecar. Explicit resume opens
-- never use this path; only crossing a chapter boundary changes the landing.
function Continuous.land(ui, path, direction)
    if not ui or not ui.document or ui.document.file ~= path or not ui.rolling then return end
    local r = ui.rolling
    if direction == 1 and r.view and r.view.view_mode == "page" then
        r:onGotoPage(1)
    else
        r:onGotoPercent(direction == 1 and 0 or 100)
    end
end

return Continuous
