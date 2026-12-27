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
local http = package.loaded["fanqielite.http"]
local original = http.get
http.get = function() return nil,"refused",nil,"blocked" end
assert(select(3,Cover.fetch(id))=="blocked")
http.get = original
http.thumbnail = function() return nil,"retryable" end
assert(select(3,Cover.fetch(id))=="unavailable")
local books, imported, written = {}, {}, {}
for i=1,12 do
    books[i]={id=tostring(10000000000+i)}
    if i>1 then imported[#imported+1]=books[i] end
end
local storage = {
    cover_missing=function(_,key) return key~=books[2].id and not written[key] end,
    write_cover=function(_,key,bytes,missing)
        assert(bytes==png and missing and not written[key])
        written[key]=true
        return true
    end,
}
local queue = Cover.pending(storage,books,imported)
assert(#queue.ids==10 and queue.ids[1]==books[3].id)
local function eligible() return true end
Cover.fetch=function(key)
    if key==books[4].id then return nil,"bad image" end
    return png
end
assert(Cover.batch(storage,queue,eligible)=="more" and queue.saved==7)
assert(Cover.batch(storage,queue,eligible)=="done" and queue.saved==9)
assert(not written[books[4].id] and written[books[12].id])
written={}
queue=Cover.pending(storage,books,imported)
Cover.fetch=function() return nil,"failed" end
assert(Cover.batch(storage,queue,eligible)=="failed" and queue.next_index==3)
Cover.fetch=function() return png end
storage.write_cover=function() return nil end
assert(Cover.batch(storage,queue,eligible)=="storage" and queue.saved==0)
local large, calls = {}, 0
for i=1,500 do large[i]={id=tostring(90000000000+i)} end
storage.write_cover=function() return true end
queue=Cover.pending(storage,large)
Cover.fetch=function()
    calls=calls+1
    if calls>=7 then return nil,"image" end
    return png
end
assert(Cover.batch(storage,queue,eligible)=="more" and calls==8)
assert(Cover.batch(storage,queue,eligible)=="failed" and calls==9)
queue=Cover.pending(storage,large)
Cover.fetch=function() return png end
local batches=1
while Cover.batch(storage,queue,eligible)=="more" do batches=batches+1 end
assert(queue.saved==500 and batches==63)
print("cover tests passed")
