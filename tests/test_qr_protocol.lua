package.path = "./?.lua;./?/init.lua;" .. package.path

package.preload["socket"] = function()
    return { sleep = function() return true end }
end
package.preload["fanqielite.ephemeral_http"] = function()
    return {
        MAX_RESPONSE_BYTES = 2 * 1024 * 1024,
        new = function() error("test must inject a client") end,
    }
end

local encoded, sequence = {}, 0
package.preload["rapidjson"] = function()
    return {
        encode = function(value)
            sequence = sequence + 1
            local key = "json:" .. tostring(sequence)
            encoded[key] = value
            return key
        end,
        decode = function(value) return encoded[value] end,
    }
end

local rapidjson = require("rapidjson")
local Protocol = require("fanqielite.qr_protocol")

local token = "official-test-token-1234567890"
local qr = "https://reading.snssdk.com/ucenter_web/app/sdk-next?"
    .. "next_url=https%3A%2F%2Ffanqienovel.com%2Fbookshelf"
    .. "&token=" .. token .. "&qr_source_aid=2503"
local now = 1000
local calls = {}
local poll_count = 0
local client = {}

local function response(value, cookies)
    return {
        status = 200,
        body = rapidjson.encode(value),
        headers = cookies and { ["set-cookie"] = cookies } or {},
    }
end

function client:request(operation, input)
    calls[#calls + 1] = { operation = operation, input = input }
    if operation == "qr_init" then
        assert(input.query.aid == "2503" and input.query.iid == nil)
        return response({ message = "success", data = {
            error_code = 0,
            expire_time = 1060,
            qrcode_index_url = qr,
            token = token,
        } }, {
            "passport_csrf_token=csrf-value; Path=/; Secure",
            "reg-store-region=cn; Path=/; HttpOnly",
        })
    elseif operation == "qr_poll" then
        poll_count = poll_count + 1
        assert(input.query.token == token and input.query.aid == "2503")
        assert(input.headers["X-TT-Passport-CSRF-Token"] == "csrf-value")
        if poll_count == 1 then
            return response({ message = "success", data = { error_code = 0, status = "new" } })
        elseif poll_count == 2 then
            return response({ message = "success", data = { error_code = 0, status = "scanned" } })
        end
        return response({ message = "success", data = { error_code = 0, status = "confirmed" } },
            "sessionid=session-value; Path=/; HttpOnly")
    elseif operation == "shelf" then
        local q = assert(input.query, "missing web bookshelf parameters")
        assert(q.aid == "1967" and q.iid == "0" and q.version_code == "57700"
            and q.update_version_code == "57700" and not q.token and not q.sdk_version)
        assert(input.cookie:find("sessionid=session%-value"), "authenticated Cookie missing")
        return response({ code = 0, data = { book_shelf_info = {
            { book_id = "7134567890123456789", book_type = 0 },
            { book_id = "7134567890123456789", book_type = "0" },
            { book_type = 3 },
        } } })
    elseif operation == "details" then
        local posted = rapidjson.decode(input.body)
        assert(#posted.book_ids == 1 and posted.book_ids[1] == "7134567890123456789")
        return response({ code = 0, data = { book_list = {{
            book_id = "7134567890123456789",
            book_name = "协议测试书",
            author_name = "测试作者",
            thumb_url = "//example.invalid/cover.jpg",
        }} } })
    elseif operation == "progress" then
        return response({ code = 0, data = {{
            book_id = "7134567890123456789",
            item_id = "7134567890123456701",
            origin_chapter_title = "第一章",
        }} })
    elseif operation == "logout" then
        assert(input.query.need_redirect == "0" and input.query.sdk_version == Protocol.SDK_VERSION)
        assert(input.cookie:find("sessionid=session%-value"), "logout lost authenticated Cookie")
        return response({ message = "success", data = { error_code = 0 } })
    end
end

local options = {
    client = client,
    clock = function() return now end,
    sleep = function() now = now + 1; return true end,
}
local start = assert(Protocol.begin(options))
assert(start.qr_payload == qr and start.token == token and start.expires_at == 1060)
assert(start.cookie:find("passport_csrf_token=csrf%-value"))
assert(Protocol.validate_start(start, options, true))

local outcome = Protocol.finish(start, options)
assert(outcome.kind == "success" and outcome.logout_ok == true)
assert(outcome.progress_found == true and #outcome.payload.books == 1)
assert(outcome.duplicates == 1 and outcome.unsupported == 1)
local book = outcome.payload.books[1]
assert(book.id == "7134567890123456789" and book.title == "协议测试书")
assert(book.author == "测试作者" and book.cover_url == "https://example.invalid/cover.jpg")
assert(book.current_chapter_id == "7134567890123456701"
    and book.current_chapter_title == "第一章")
assert(poll_count == 3, "poll status sequence did not complete")

local invalid_start = {
    qr_payload = qr:gsub("token=[^&]+", "token=wrong", 1),
    token = token,
    cookie = "passport_csrf_token=csrf-value",
    expires_at = 1060,
}
assert(Protocol.validate_start(invalid_start, options, true) == nil,
    "mismatched QR token was accepted")

local verification_client = { request = function(_, operation)
    if operation == "qr_poll" then
        return response({ message = "error", data = { error_code = 2046, status = "new" } })
    end
end }
local verification = Protocol.finish(start, {
    client = verification_client,
    clock = function() return 1001 end,
    sleep = function() return true end,
})
assert(verification.kind == "error" and verification.code == "verification_required")

local delays, queries = {}, 0
local recovered = Protocol.finish(start, {
    clock = options.clock,
    sleep = function(seconds) table.insert(delays, seconds) end,
    client = { request = function(_, op, input)
        if op == "qr_poll" then
            queries = queries + 1
            if queries <= 3 then return nil, "private", "dns" end
        end
        return client:request(op, input)
    end },
})
assert(recovered.kind == "success" and table.concat(delays, ",") == "1,2,4")

local late, requests = 1058, 0
local expired = Protocol.finish(start, {
    clock = function() return late end,
    sleep = function() late = 1060 end,
    client = { request = function()
        requests = requests + 1
        return nil, "private", "dns"
    end },
})
assert(expired.code == "expired" and requests == 1)

for reason, expected_calls in pairs({ dns = 4, timeout = 2, interrupted = 2, limited = 1,
        tls = 1, denied = 1, verification_required = 1, headers = 1 }) do
    local attempts = 0
    local failure = Protocol.finish(start, {
        clock = function() return 1001 end,
        sleep = function() return true end,
        client = { request = function(_, op)
            assert(op == "qr_poll")
            attempts = attempts + 1
            return nil, "private error", reason
        end },
    })
    assert(failure.code == reason and attempts == expected_calls)
end

for _, mode in ipairs({ "timeout", "limited", "invalid", "exception", "missing", "partial", "unsupported" }) do
    local attempts, exits = 0, 0
    local transport = {}
    function transport:request(operation, input)
        if operation == "shelf" then
            attempts = attempts + 1
            if mode == "exception" then error("private") end
            if mode == "invalid" then return response({ code = -1 }) end
            if mode == "partial" or mode == "unsupported" then
                return response({code=0, data={has_more=mode=="partial", book_shelf_info={{book_type=1}}}})
            end
            if mode == "limited" or (mode == "timeout" and attempts == 1) then
                return nil, "private", mode
            end
        elseif operation == "details" then
            assert(input.headers.Origin == "https://fanqienovel.com")
            if mode == "missing" then return response({ code = 0, data = { book_list = {} } }) end
        elseif operation == "logout" then exits = exits + 1 end
        return client:request(operation, input)
    end
    local result = Protocol.finish(start, { client = transport, clock = options.clock, sleep = options.sleep })
    assert(exits == 1 and result.logout_ok)
    if mode == "timeout" then assert(attempts == 2 and result.kind == "success")
    else
        local expected = { invalid = "shelf_rejected", limited = "shelf_limited",
            exception = "shelf_exception", missing = "details_items",
            partial = "shelf_partial", unsupported = "shelf_unsupported" }
        assert(attempts == 1 and result.code == expected[mode])
    end
end

for _, rejected in ipairs({
    { body = "" }, { body = "<html>unexpected</html>" },
    response({ message = "error", data = { error_code = 0 } }),
    response({ message = "success", data = { error_code = 1 } }),
    response({ message = "success" }),
}) do
    local result = Protocol.finish(start, {
        clock = options.clock, sleep = options.sleep,
        client = { request = function(_, operation, input)
            if operation == "logout" then return rejected end
            return client:request(operation, input)
        end },
    })
    assert(result.kind == "success" and result.logout_ok == false,
        "unconfirmed logout must warn without discarding validated books")
end

print("QR protocol tests passed")
