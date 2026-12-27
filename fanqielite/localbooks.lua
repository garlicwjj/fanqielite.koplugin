-- Local references live outside the network library and its JSON export.
local Local = { LIMIT = 500 }

function Local.format(name)
    if type(name) ~= "string" then return end
    local ext = name:match(".+%.([%a]+)$")
    ext = ext and ext:lower()
    if ext == "epub" or ext == "txt" then return ext:upper() end
end

local function valid(relative)
    if type(relative) ~= "string" or #relative > 1024 or relative:find("[%z\1-\31\127\\]")
            or relative:sub(1,1)=="/" or relative:find("//",1,true)
            or ("/"..relative):find("/.",1,true) then return false end
    local first = (relative:match("^[^/]+") or ""):lower()
    return first ~= "system" and first ~= "koreader" and Local.format(relative:match("[^/]+$"))
end

local function stamp(n)
    return type(n)=="number" and n>=0 and n<1e11 and math.floor(n) or 0
end

function Local.load(saved)
    local list, seen = {}, {}
    if type(saved) ~= "table" then return list end
    -- A missing entry must not hide all later books on the next save.
    local keys = {}
    for key in pairs(saved) do
        if type(key) == "number" and key > 0 and key % 1 == 0 then
            keys[#keys + 1] = key
        end
    end
    table.sort(keys)
    for _, key in ipairs(keys) do
        local item = saved[key]
        if type(item)=="table" and valid(item.path) and not seen[item.path] then
            seen[item.path]=true
            list[#list+1]={path=item.path, added_at=stamp(item.added_at), last_opened_at=stamp(item.last_opened_at)}
            if #list>=Local.LIMIT then break end
        end
    end
    return list
end

function Local.find(list, relative)
    for i,item in ipairs(list or {}) do
        if item.path==relative then return item,i end
    end
end

-- Recheck the selected file on every open, including after removable storage
-- has been remounted. Never resolve a link outside user storage.
function Local.resolve(root, relative)
    if type(root)~="string" or not root:match("^/[^/]") or not valid(relative) then return end
    local ok, path = pcall(function()
        local ffi = require("ffi/util")
        local lfs = require("libs/libkoreader-lfs")
        local base = ffi.realpath(root)
        if not base or base=="/" then return end
        local file=base.."/"..relative
        if ffi.realpath(file)==file and lfs.symlinkattributes(file,"mode")=="file"
                and lfs.attributes(file,"size")>0 then return file end
    end)
    if ok then return path end
end

function Local.relative(root, file)
    if type(root)~="string" or type(file)~="string" then return end
    local prefix=root:gsub("/+$","").."/"
    if file:sub(1,#prefix)~=prefix then return end
    local relative=file:sub(#prefix+1)
    if valid(relative) then return relative end
end

function Local.view(library, list)
    if not list or #list==0 then return library end
    local books={}
    for _, book in ipairs(library.books) do books[#books+1]=book end
    for _, item in ipairs(list) do
        local format=Local.format(item.path)
        books[#books+1]={
            id="local:"..item.path, local_path=item.path, format=format,
            title=item.path:match("([^/]+)%.[%a]+$"), author="本机文件",
            chapters={}, current_index=1, added_at=item.added_at,
            updated_at=item.added_at, last_opened_at=item.last_opened_at,
        }
    end
    return {books=books, sort=library.sort}
end

return Local
