local Cover = require("fanqielite.cover")
local id = "7633875868615461950"
local png = "\137PNG\r\n\26\n\0\0\0\13IHDR\0\0\0\225\0\0\1\44" .. string.rep("x",30)
    .. "\0\0\0\0IEND\174\66\96\130"
local page = {bookId=id, thumbUrl="fresh"}
local cancelled, decode_error, wrong_size, calls = false, false, false, 0
package.loaded["ui/trapper"] = {
    dismissableRunInSubprocess = function(_, callback, label, raw)
        assert(raw and label:find("取消"))
        if cancelled then return false end
        return true, callback()
    end,
}
package.loaded.rapidjson = { decode = function() return {page=page} end }
package.loaded["fanqielite.http"] = {
    get = function(url)
        assert(url=="https://fanqienovel.com/page/"..id)
        return "window.__INITIAL_STATE__={}"
    end,
    thumbnail = function(url)
        assert(url == "fresh")
        calls = calls + 1
        return wrong_size and png:sub(1,30) or png
    end,
}
package.loaded["ui/renderimage"] = {renderImageDataWithMupdf = function(_, data, size, w, h)
    assert(data==png and #data==size and w==225 and h==300)
    if decode_error then error("private") end
    return {free=function() end}
end}
assert(Cover.fetch(id)==png)
cancelled = true
assert(not Cover.fetch(id) and calls==1)
cancelled = false
page.bookId = "7633875868615461951"
assert(not Cover.fetch(id) and calls==1)
page.bookId = id
wrong_size = true
assert(not Cover.fetch(id))
wrong_size, decode_error = false, true
local data, reason = Cover.fetch(id)
assert(not data and not reason:find("private"))
assert(not Cover.valid(png .. png))
assert(not Cover.valid(png:sub(1,24)..string.rep("x",524288)..png:sub(-12)))
print("cover tests passed")
