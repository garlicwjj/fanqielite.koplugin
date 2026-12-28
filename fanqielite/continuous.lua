-- Hooks belong to one verified ReaderUI document, never to reader classes.
local UI = require("ui/uimanager")
local Continuous = {}

function Continuous.detach(plugin)
    local state = plugin.continuous
    if not state then return end
    plugin.continuous = nil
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
