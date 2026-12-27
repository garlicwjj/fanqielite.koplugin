local Identifier = require("fanqielite.identifier")
local Cover = {}
local header = "\137PNG\r\n\26\n\0\0\0\13IHDR\0\0\0\225\0\0\1\44"
local trailer = "\0\0\0\0IEND\174\66\96\130"

function Cover.valid(data)
    return type(data) == "string" and #data >= 57 and #data <= 524288
        and data:sub(1,#header) == header and data:sub(-#trailer) == trailer
        and data:find(trailer, #header+1, true) == #data-#trailer+1
end

-- Only use the URL from the public page, never an imported URL or account cookies.
local function retrieve(id)
    local Http = require("fanqielite.http")
    local Parser = require("fanqielite.parser")
    local html, _, kind, stop = Http.get("https://fanqienovel.com/page/" .. id)
    if not html and (stop or kind) then return stop or kind end
    if not html then return "page" end
    local json = Parser.extract_initial_state(html)
    local state = json and Parser.decode_json(json)
    if not state or not Parser.book_from_state(state, id) or state.page.bookId ~= id then return "page" end
    local data, reason = Http.thumbnail(state.page.thumbUrl)
    if not data and reason then return reason end
    if not Cover.valid(data) then return "image" end
    local image = require("ui/renderimage"):renderImageDataWithMupdf(data, #data, 225, 300)
    if not image then return "image" end
    image:free()
    return data
end

function Cover.fetch(id, prompt)
    if not Identifier.valid(id) then return nil, "书籍编号无效" end
    local trap = require("ui/trapper")
    local called, done, result = pcall(trap.dismissableRunInSubprocess, trap, function()
        local ok, data = pcall(retrieve, id)
        return ok and data or "error"
    end, prompt or "正在获取本书封面（点按取消）", true)
    if not called then return nil, "封面任务未能启动", "failed" end
    if result == "blocked" then return nil, "官网暂不接受封面请求", "blocked" end
    if result == "retryable" then return nil, "网络或官网暂不可用", "unavailable" end
    if not done then return nil, "已取消获取封面", "cancelled" end
    if result == "page" then return nil, "暂时无法读取官网书籍页" end
    if not Cover.valid(result) then return nil, "暂时无法获取适用的官网封面" end
    return result
end

Cover.BATCH = 8

function Cover.pending(storage, sorted, imported)
    local wanted, ids = {}, {}
    for _, book in ipairs(imported or sorted) do wanted[book.id] = true end
    for _, book in ipairs(sorted) do
        if wanted[book.id] and storage:cover_missing(book.id) then
            ids[#ids+1] = book.id
            wanted[book.id] = nil
        end
    end
    return { ids=ids, next_index=1, saved=0, failures=0 }
end

-- Run inside Trapper.wrap. Only one image crosses the child boundary at a time.
function Cover.batch(storage, queue, eligible)
    local last = math.min(#queue.ids, queue.next_index + Cover.BATCH - 1)
    for i=queue.next_index,last do
        local id = queue.ids[i]
        if eligible(id) and storage:cover_missing(id) then
            local data, _, stop = Cover.fetch(id,
                "正在补齐封面  " .. i .. " / " .. #queue.ids .. "\n点按停止，书架已保存")
            if stop then return stop end
            if data and eligible(id) and storage:cover_missing(id) then
                if not storage:write_cover(id, data, true) then return "storage" end
                queue.saved = queue.saved + 1
                queue.failures = 0
            elseif not data then
                queue.failures = queue.failures + 1
                if queue.failures >= 3 then return "failed" end
            end
        end
        queue.next_index = i+1
    end
    return last < #queue.ids and "more" or "done"
end

return Cover
