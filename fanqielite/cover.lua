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
    local html = Http.get("https://fanqienovel.com/page/" .. id)
    if not html then return "page" end
    local json = Parser.extract_initial_state(html)
    local state = json and Parser.decode_json(json)
    if not state or not Parser.book_from_state(state, id) or state.page.bookId ~= id then return "page" end
    local data = Http.thumbnail(state.page.thumbUrl)
    if not Cover.valid(data) then return "image" end
    local image = require("ui/renderimage"):renderImageDataWithMupdf(data, #data, 225, 300)
    if not image then return "image" end
    image:free()
    return data
end

function Cover.fetch(id)
    if not Identifier.valid(id) then return nil, "书籍编号无效" end
    local trap = require("ui/trapper")
    local called, done, result = pcall(trap.dismissableRunInSubprocess, trap, function()
        local ok, data = pcall(retrieve, id)
        return ok and data or "error"
    end, "正在获取本书封面（点按取消）", true)
    if not called then return nil, "封面任务未能启动" end
    if not done then return nil, "已取消获取封面" end
    if result == "page" then return nil, "暂时无法读取官网书籍页" end
    if not Cover.valid(result) then return nil, "暂时无法获取适用的官网封面" end
    return result
end

return Cover
