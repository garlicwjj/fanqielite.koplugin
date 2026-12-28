local DataStorage = require("datastorage")
local ffiUtil = require("ffi/util")
local Identifier = require("fanqielite.identifier")
local lfs = require("libs/libkoreader-lfs")
local SafeTemporary = require("fanqielite.safetemporary")

local Storage = {}
Storage.__index = Storage
Storage.MAX_CHAPTER_BYTES = 2 * 1024 * 1024
Storage.MAX_CACHED_CHAPTERS = 12
local XHTML_PREFIX = '<?xml version="1.0" encoding="utf-8"?>'

function Storage.validate_chapter_contents(contents)
    if type(contents) ~= "string" or contents == "" then
        return nil, "章节缓存为空"
    end
    if #contents > Storage.MAX_CHAPTER_BYTES then
        return nil, "章节缓存过大"
    end
    if contents:sub(1, #XHTML_PREFIX) ~= XHTML_PREFIX then
        return nil, "章节缓存格式无效"
    end
    for index = 1, #contents do
        local byte = contents:byte(index)
        if byte < 32 and byte ~= 9 and byte ~= 10 and byte ~= 13 then
            return nil, "章节缓存包含非法控制字符"
        end
    end
    if not contents:find('xmlns="http://www.w3.org/1999/xhtml"', 1, true)
            or not contents:find("<body>", 1, true) then
        return nil, "章节缓存格式无效"
    end
    if not contents:match("</body></html>%s*$") then
        return nil, "章节缓存不完整"
    end
    return true
end

local function chapter_item_id(name)
    return type(name) == "string" and name:match("^(%d+)%.xhtml$") or nil
end

function Storage.is_cache_name(name)
    local item_id = chapter_item_id(name)
        or (type(name) == "string" and name:match("^(%d+)%.xhtml%.tmp$") or nil)
    return Identifier.valid(item_id)
end

local function mkdir(path)
    local attributes_call, mode = pcall(lfs.attributes, path, "mode")
    if not attributes_call then return nil end
    if mode == "directory" then return true end
    local mkdir_call, created = pcall(lfs.mkdir, path)
    return mkdir_call and created or nil
end

local function directory_entries(path)
    local opened, iterator, state = pcall(lfs.dir, path)
    if not opened or type(iterator) ~= "function" then return nil, "无法打开缓存目录" end
    local entries = {}
    local iterated = pcall(function()
        for name in iterator, state do entries[#entries + 1] = name end
    end)
    if not iterated then return nil, "无法遍历缓存目录" end
    return entries
end

local function discard(path)
    pcall(os.remove, path)
end

local function remove_file(path)
    local called, removed = pcall(os.remove, path)
    return called and removed and true or false
end

local function safe_storage_root(storage)
    if type(storage.parent) ~= "string" or storage.parent == ""
            or type(storage.root) ~= "string" or storage.root == "" then
        return nil, "缓存根目录配置无效"
    end
    local parent_call, real_parent = pcall(ffiUtil.realpath, storage.parent)
    local root_call, real_root = pcall(ffiUtil.realpath, storage.root)
    if not parent_call or type(real_parent) ~= "string"
            or not root_call or type(real_root) ~= "string" then
        return nil, "无法确认缓存根目录安全范围"
    end
    real_parent = real_parent:gsub("/+$", "")
    real_root = real_root:gsub("/+$", "")
    if real_root ~= real_parent .. "/fanqielite" then
        return nil, "缓存根目录超出插件安全范围，已拒绝操作"
    end
    return real_root
end

local function safe_cache_file(storage, book_id, directory, name)
    local item_id = chapter_item_id(name)
    if not Identifier.valid(book_id) or not Identifier.valid(item_id) then
        return nil, "缓存标识无效"
    end
    local path = directory .. "/" .. name
    local real_root, root_err = safe_storage_root(storage)
    if not real_root then return nil, root_err end
    local directory_call, real_directory = pcall(ffiUtil.realpath, directory)
    local path_call, real_path = pcall(ffiUtil.realpath, path)
    if not directory_call or type(real_directory) ~= "string"
            or not path_call or type(real_path) ~= "string" then
        return nil, "无法确认缓存文件安全范围"
    end
    real_directory = real_directory:gsub("/+$", "")
    real_path = real_path:gsub("/+$", "")
    if real_directory ~= real_root .. "/" .. book_id
            or real_path ~= real_directory .. "/" .. name then
        return nil, "缓存文件超出插件安全范围，已拒绝操作"
    end
    return path
end

local function safe_regular_cache_file(storage, book_id, directory, name)
    local path, path_err = safe_cache_file(storage, book_id, directory, name)
    if not path then return nil, path_err end
    local attributes_call, mode = pcall(lfs.attributes, path, "mode")
    if not attributes_call then return nil, "无法读取缓存文件状态" end
    if mode ~= "file" then return nil end
    return path
end

-- LuaFileSystem variants return nil alone, nil/message, or nil/message/errno.
-- When errno is unavailable, verify absence without parsing localized messages.
local function cache_mode(parent, name, failure)
    local path = parent .. "/" .. name
    local ok, mode, err, errno = pcall(lfs.attributes, path, "mode")
    if not ok then return nil, failure end
    if mode then return mode end
    if errno ~= nil and errno ~= 2 then return nil, failure end
    if errno == nil and err ~= nil then
        local entries = directory_entries(parent)
        if not entries then return nil, failure end
        for _, entry in ipairs(entries) do
            if entry == name then return nil, failure end
        end
    end
    -- stat also reports ENOENT for a dangling link. Never replace one.
    local checked, link, _, link_errno = pcall(lfs.symlinkattributes, path, "mode")
    if not checked or link or (link_errno ~= nil and link_errno ~= 2) then
        return nil, failure
    end
    return nil
end

local function safe_book_directory(storage, book_id, create)
    if not Identifier.valid(book_id) then
        return nil, "缓存标识无效"
    end
    local real_root, root_err = safe_storage_root(storage)
    if not real_root then return nil, root_err end
    local path = storage.root .. "/" .. book_id
    local mode, attributes_err = cache_mode(storage.root, book_id, "无法读取缓存目录")
    if mode == nil then
        if attributes_err then return nil, attributes_err end
        if not create then return nil end
        if not mkdir(path) then return nil, "无法创建缓存目录" end
        mode = "directory"
    end
    if mode ~= "directory" then return nil, "缓存路径不是目录" end

    local path_call, real_path = pcall(ffiUtil.realpath, path)
    if not path_call or type(real_path) ~= "string" then
        return nil, "无法确认缓存目录安全范围"
    end
    real_path = real_path:gsub("/+$", "")
    if real_path ~= real_root .. "/" .. book_id then
        return nil, "缓存目录超出插件安全范围，已拒绝操作"
    end
    return path
end

local function verify_chapter_file(path)
    local open_call, file = pcall(io.open, path, "rb")
    if not open_call or not file then return nil, "无法打开章节缓存" end
    local read_call, contents = pcall(file.read, file, Storage.MAX_CHAPTER_BYTES + 1)
    local close_call, closed = pcall(file.close, file)
    if not read_call or type(contents) ~= "string" then return nil, "无法读取章节缓存" end
    if not close_call or not closed then return nil, "无法关闭章节缓存" end
    return Storage.validate_chapter_contents(contents)
end

function Storage:new()
    local parent = DataStorage:getDataDir():gsub("/+$", "")
    local root = parent .. "/fanqielite"
    mkdir(root)
    return setmetatable({ root = root, parent = parent }, self)
end

function Storage:book_dir(book_id)
    return safe_book_directory(self, book_id, true)
end

-- Only missing files are eligible for automatic downloads. Leave even
-- custom or unreadable local covers to the explicit manual update action.
function Storage:cover_missing(book_id)
    if not Identifier.valid(book_id) then return false end
    local root = safe_storage_root(self)
    if not root then return false end
    local dir = root .. "/covers"
    local mode = lfs.symlinkattributes(dir, "mode")
    if mode and (mode ~= "directory" or ffiUtil.realpath(dir) ~= dir) then return false end
    return lfs.symlinkattributes(dir .. "/" .. book_id .. ".png", "mode") == nil
end

function Storage:write_cover(book_id, data, only_missing)
    if not Identifier.valid(book_id) or not require("fanqielite.cover").valid(data) then return nil end
    local root = safe_storage_root(self)
    if not root then return nil end
    local dir = root .. "/covers"
    if not mkdir(dir) or ffiUtil.realpath(dir) ~= dir then return nil end
    local path = dir .. "/" .. book_id .. ".png"
    local mode = lfs.symlinkattributes(path, "mode")
    if only_missing and mode then return nil end
    if mode and (mode ~= "file" or ffiUtil.realpath(path) ~= path) then return nil end
    local tmp = path .. ".tmp"
    if not SafeTemporary.prepare(tmp, "封面临时文件") then return nil end
    local f = io.open(tmp, "wb")
    if not f then return nil end
    local ok, saved = pcall(function()
        return f:write(data) and ffiUtil.fsyncOpenedFile(f)
    end)
    local closed, success = pcall(f.close, f)
    if not ok or not saved or not closed or not success then discard(tmp); return nil end
    local check = io.open(tmp, "rb")
    if not check then discard(tmp); return nil end
    local matches = check:read(524289) == data
    check:close()
    if not matches or (only_missing and not self:cover_missing(book_id))
            or not os.rename(tmp, path) then discard(tmp); return nil end
    pcall(ffiUtil.fsyncDirectory, dir)
    return true
end

function Storage:chapter_path(book_id, item_id)
    if not Identifier.valid(item_id) then return nil, "缓存标识无效" end
    local directory, directory_err = self:book_dir(book_id)
    if not directory then return nil, directory_err end
    return directory .. "/" .. item_id .. ".xhtml"
end

function Storage:write_chapter(book_id, item_id, contents, reading_id)
    local valid, validation_err = Storage.validate_chapter_contents(contents)
    if not valid then return nil, validation_err end
    local path, path_err = self:chapter_path(book_id, item_id)
    if not path then return nil, path_err end
    local temporary = path .. ".tmp"
    local prepared, prepare_err = SafeTemporary.prepare(temporary, "临时缓存")
    if not prepared then return nil, prepare_err end
    local open_call, file = pcall(io.open, temporary, "wb")
    if not open_call or not file then return nil, "无法创建临时缓存" end
    local write_call, ok = pcall(file.write, file, contents)
    local sync_call, synced = true, nil
    if write_call and ok then
        sync_call, synced = pcall(ffiUtil.fsyncOpenedFile, file)
    end
    local close_call, closed = pcall(file.close, file)
    if not write_call or not ok then
        discard(temporary)
        return nil, "写入缓存失败"
    end
    if not sync_call or not synced then
        discard(temporary)
        return nil, "同步章节缓存失败"
    end
    if not close_call or not closed then
        discard(temporary)
        return nil, "完成缓存写入失败"
    end
    local verified = verify_chapter_file(temporary)
    if not verified then
        discard(temporary)
        return nil, "写入后的章节缓存校验失败"
    end
    local rename_call, renamed = pcall(os.rename, temporary, path)
    if not rename_call or not renamed then
        discard(temporary)
        return nil, "无法替换章节缓存"
    end
    -- File contents were synced before rename. Directory sync is best-effort
    -- because failure is only observable after the atomic replacement.
    pcall(ffiUtil.fsyncDirectory, path)
    local _, prune_err = self:prune(book_id, Storage.MAX_CACHED_CHAPTERS, path, reading_id)
    return path, nil, prune_err
end

function Storage:cached_chapter(book_id, item_id)
    if not Identifier.valid(book_id) or not Identifier.valid(item_id) then
        return nil, "缓存标识无效"
    end
    local directory, directory_err = safe_book_directory(self, book_id, false)
    if not directory then return nil, directory_err end
    local mode, err = cache_mode(directory, item_id .. ".xhtml", "无法读取缓存状态")
    if mode == nil then return nil, err end
    if mode ~= "file" then return nil, "缓存路径不是普通文件" end
    local safe_path, file_err = safe_cache_file(self, book_id, directory, item_id .. ".xhtml")
    if not safe_path then return nil, file_err end
    local valid, validation_err = verify_chapter_file(safe_path)
    if not valid then return nil, validation_err, true end
    return safe_path
end

function Storage:verified_cached_chapter_ids(book_id)
    local directory, directory_err = safe_book_directory(self, book_id, false)
    if not directory then
        if directory_err then return nil, nil, directory_err end
        return {}, {}
    end
    local entries, entries_err = directory_entries(directory)
    if not entries then return nil, nil, entries_err end
    local readable, damaged = {}, {}
    local candidate_count = 0
    for _, name in ipairs(entries) do
        if Identifier.valid(chapter_item_id(name)) then
            candidate_count = candidate_count + 1
            if candidate_count > Storage.MAX_CACHED_CHAPTERS then
                return nil, nil, "缓存文件数量异常，已停止完整性检查"
            end
        end
    end
    for _, name in ipairs(entries) do
        local item_id = chapter_item_id(name)
        if Identifier.valid(item_id) then
            local path, file_err = safe_regular_cache_file(
                self, book_id, directory, name)
            if file_err then return nil, nil, file_err end
            if path then
                local verified = verify_chapter_file(path)
                if verified then readable[item_id] = true
                else damaged[item_id] = true end
            end
        end
    end
    return readable, damaged
end

function Storage:prune(book_id, keep, protected_path, reading_id)
    keep = tonumber(keep)
    if not keep or keep ~= keep or keep < 0 or keep ~= math.floor(keep) then
        return nil, "缓存保留数量无效"
    end
    local path, path_err = self:book_dir(book_id)
    if not path then return nil, path_err end
    local files = {}
    local entries, entries_err = directory_entries(path)
    if not entries then return nil, entries_err end
    for _, name in ipairs(entries) do
        if Identifier.valid(chapter_item_id(name)) then
            local full, file_err = safe_regular_cache_file(self, book_id, path, name)
            if file_err then return nil, file_err end
            if full then
                local attributes_call, modified = pcall(lfs.attributes, full, "modification")
                if not attributes_call then return nil, "无法读取缓存文件状态" end
                files[#files + 1] = {
                    path = full,
                    reading = reading_id ~= nil and chapter_item_id(name) == reading_id,
                    time = type(modified) == "number" and modified or 0,
                }
            end
        end
    end
    table.sort(files, function(a, b)
        local a_protected = protected_path ~= nil and a.path == protected_path
        local b_protected = protected_path ~= nil and b.path == protected_path
        if a_protected ~= b_protected then return a_protected end
        if a.reading ~= b.reading then return a.reading end
        if a.time ~= b.time then return a.time > b.time end
        return a.path < b.path
    end)
    local removed, failed = 0, 0
    for index = keep + 1, #files do
        if remove_file(files[index].path) then
            removed = removed + 1
        else
            failed = failed + 1
        end
    end
    if failed > 0 then
        return removed, "已自动清理 " .. tostring(removed) .. " 个旧缓存，但有 "
            .. tostring(failed) .. " 个无法删除"
    end
    return removed
end

function Storage:cached_count(book_id)
    local path, path_err = safe_book_directory(self, book_id, false)
    if not path then
        if path_err then return nil, path_err end
        return 0
    end
    local entries, entries_err = directory_entries(path)
    if not entries then return nil, entries_err end
    local count = 0
    for _, name in ipairs(entries) do
        if Identifier.valid(chapter_item_id(name)) then
            local full, file_err = safe_regular_cache_file(self, book_id, path, name)
            if file_err then return nil, file_err end
            if full then count = count + 1 end
        end
    end
    return count
end

function Storage:clear_book(book_id)
    local path, path_err = safe_book_directory(self, book_id, false)
    if not path then
        if path_err then return nil, path_err end
        return 0
    end
    local entries, entries_err = directory_entries(path)
    if not entries then return nil, entries_err end
    local removed, failed = 0, 0
    for _, name in ipairs(entries) do
        if Storage.is_cache_name(name) then
            if remove_file(path .. "/" .. name) then
                removed = removed + 1
            else
                failed = failed + 1
            end
        end
    end
    if failed > 0 then
        return removed, "已清理 " .. tostring(removed) .. " 个，但有 "
            .. tostring(failed) .. " 个无法删除"
    end
    pcall(lfs.rmdir, path) -- May remain when an unowned file is present; never delete that file.
    return removed
end

return Storage
