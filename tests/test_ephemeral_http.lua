package.path = "./?.lua;./?/init.lua;" .. package.path

local canary = "FANQIELITE_SYNTHETIC_CREDENTIAL_CANARY"
local handler, last_request
local timeout_calls, reset_calls = 0, 0
local timeout_mode = "normal"
local timeout_error_value = "unsafe sensitive timeout framework error"
local http_stub = {}
local tls_create = function() return {} end

package.preload["socket.http"] = function()
    http_stub.request = function(request)
        last_request = request
        return handler(request)
    end
    return http_stub
end
package.preload["ltn12"] = function()
    return { source = { string = function(value)
        local sent = false
        return function()
            if sent then return nil end
            sent = true
            return value
        end
    end } }
end
package.preload["socketutil"] = function()
    return {
        set_timeout = function(_, block, total)
            if timeout_mode == "set_throw" then error(timeout_error_value) end
            assert(block == 10 and total == 20, "sensitive timeout mismatch")
            timeout_calls = timeout_calls + 1
        end,
        reset_timeout = function()
            reset_calls = reset_calls + 1
            if timeout_mode == "reset_throw" then error(timeout_error_value) end
        end,
    }
end
package.preload["fanqielite.verified_tls"] = function()
    return { create = tls_create }
end

local Client = require("fanqielite.ephemeral_http")

local source_file = assert(io.open("fanqielite/ephemeral_http.lua", "rb"))
local source = assert(source_file:read("*a"))
assert(source_file:close())
assert(not source:find('require("logger")', 1, true), "sensitive HTTP imported logger")
assert(not source:find("logger.", 1, true), "sensitive HTTP writes logger output")
assert(not source:match("[^%w_]print%s*%(") and not source:match("^print%s*%("),
    "sensitive HTTP writes process output")
assert(not source:find("io.", 1, true) and not source:find("os.", 1, true),
    "sensitive HTTP directly accesses filesystem or process APIs")
assert(not source:match("tostring%s*%("), "sensitive HTTP stringifies raw errors")
local main_file = assert(io.open("main.lua", "rb"))
local main_source = assert(main_file:read("*a"))
assert(main_file:close())
assert(not main_source:find("ephemeral_http", 1, true), "sensitive HTTP was enabled from the UI")

local invalid, invalid_err = Client.new({})
assert(invalid == nil and invalid_err:find("白名单无效", 1, true))
invalid = Client.new({ bad = { method = "POST", path = "https://evil.example/" } })
assert(invalid == nil, "absolute URL policy accepted")
invalid = Client.new({ bad = { method = "POST", path = "/safe?next=https://evil.example" } })
assert(invalid == nil, "dynamic query policy accepted")
invalid = Client.new({ bad = { method = "POST", path = "/safe/%2e%2e/evil" } })
assert(invalid == nil, "encoded path ambiguity accepted")
invalid = Client.new({ bad = { method = "POST", path = "/safe/../evil" } })
assert(invalid == nil, "path traversal policy accepted")

local policies = {
    synthetic_post = {
        method = "POST",
        path = "/__synthetic__/authorization",
        content_type = "application/json",
        allow_cookie = true,
        request_headers = { "X-CSRF-Token" },
        response_headers = { "Set-Cookie" },
    },
    synthetic_get = {
        method = "GET",
        path = "/__synthetic__/status",
        allow_empty = true,
        query_fields = { "aid", "token" },
        required_query_fields = { "aid" },
    },
}
local client = assert(Client.new(policies))
policies.synthetic_post.path = "/mutated"

local network_calls = 0
handler = function(request)
    network_calls = network_calls + 1
    assert(request.url == "https://fanqienovel.com/__synthetic__/authorization",
        "request escaped the copied fixed endpoint")
    assert(request.method == "POST" and request.redirect == false)
    assert(request.create == tls_create, "verified TLS connector not reused")
    assert(request.headers.Cookie == "sessionid=" .. canary, "Cookie changed")
    assert(request.headers["X-CSRF-Token"] == canary, "CSRF header changed")
    assert(request.headers["Content-Type"] == "application/json")
    assert(request.headers["Content-Length"] == 2)
    assert(request.source() == "{}" and request.source() == nil, "request body source changed")
    assert(request.sink("{\"books\":[]}") == 1)
    assert(request.sink(nil) == 1)
    return 1, 200, {
        ["content-length"] = "12",
        ["set-cookie"] = "sessionid=" .. canary .. "; Secure; HttpOnly",
        ["x-private-account"] = canary,
    }, "OK"
end

local response = assert(client:request("synthetic_post", {
    body = "{}",
    cookie = "sessionid=" .. canary,
    headers = { ["X-CSRF-Token"] = canary },
}))
assert(response.body == "{\"books\":[]}")
assert(response.status == 200)
assert(response.headers["set-cookie"]:find(canary, 1, true), "allowed Cookie not held in child memory")
assert(response.headers["x-private-account"] == nil, "unlisted response header exposed")
assert(timeout_calls == 1 and reset_calls == 1, "timeouts not set and reset")

local rejected, rejected_err = client:request("missing_operation", { body = canary })
assert(rejected == nil and network_calls == 1)
assert(not rejected_err:find(canary, 1, true), "unknown operation leaked credentials")
rejected = client:request("synthetic_post", { body = "{}", url = "https://evil.example/" })
assert(rejected == nil and network_calls == 1, "dynamic URL input accepted")
rejected = client:request("synthetic_post", { body = "{}", headers = { Authorization = canary } })
assert(rejected == nil and network_calls == 1, "unlisted credential header accepted")
rejected = client:request("synthetic_post", { body = "{}", cookie = "bad\r\nX-Leak: " .. canary })
assert(rejected == nil and network_calls == 1, "header injection accepted")
rejected = client:request("synthetic_get", { body = canary })
assert(rejected == nil and network_calls == 1, "GET body accepted")
rejected = client:request("synthetic_get", { query = { aid = "2503", unknown = canary } })
assert(rejected == nil and network_calls == 1, "unknown query input accepted")
rejected = client:request("synthetic_get", { query = { token = canary } })
assert(rejected == nil and network_calls == 1, "missing required query input accepted")

http_stub.PROXY = "http://proxy.invalid:8080"
rejected, rejected_err = client:request("synthetic_get", { query = { aid = "2503" } })
assert(rejected == nil and network_calls == 1 and rejected_err:find("HTTP 代理", 1, true))
http_stub.PROXY = nil

handler = function() error("raw network failure " .. canary) end
rejected, rejected_err = client:request("synthetic_get", { query = { aid = "2503" } })
assert(rejected == nil and not rejected_err:find(canary, 1, true), "raw exception leaked")
assert(reset_calls == 2, "timeout not reset after exception")

handler = function() return nil, "certificate verify failed " .. canary end
rejected, rejected_err = client:request("synthetic_get", { query = { aid = "2503" } })
assert(rejected == nil and rejected_err:find("证书验证失败", 1, true))
assert(not rejected_err:find(canary, 1, true), "TLS error leaked")

handler = function(request)
    assert(request.sink(string.rep("x", Client.MAX_RESPONSE_BYTES + 1)) == nil)
    return nil, "response too large " .. canary
end
rejected, rejected_err = client:request("synthetic_get", { query = { aid = "2503" } })
assert(rejected == nil and rejected_err:find("超过 2 MB", 1, true))
assert(not rejected_err:find(canary, 1, true), "oversized response error leaked")

handler = function() return 1, 302, { location = "https://evil.example/" }, "Found " .. canary end
rejected, rejected_err = client:request("synthetic_get", { query = { aid = "2503" } })
assert(rejected == nil and rejected_err:find("重定向", 1, true))
assert(not rejected_err:find(canary, 1, true), "redirect status leaked")

handler = function(request)
    assert(request.sink("ok") == 1)
    return 1, 200, { ["content-length"] = "3" }, "OK"
end
rejected, rejected_err = client:request("synthetic_get", { query = { aid = "2503" } })
assert(rejected == nil and rejected_err:find("传输不完整", 1, true))

assert(timeout_calls == 6 and reset_calls == 6, "attempted requests did not reset timeouts")

timeout_mode = "set_throw"
local timeout_tostring_calls = 0
timeout_error_value = setmetatable({}, { __tostring = function()
    timeout_tostring_calls = timeout_tostring_calls + 1
    return canary
end })
local calls_before_setup_failure = network_calls
local resets_before_setup_failure = reset_calls
local setup_contained, setup_result, setup_err = pcall(
    client.request, client, "synthetic_get", { query = { aid = "2503" } })
assert(setup_contained, "timeout setup exception escaped the sensitive HTTP boundary")
assert(setup_result == nil and network_calls == calls_before_setup_failure,
    "sensitive request continued after timeout setup failed")
assert(setup_err:find("配置一次性授权网络超时", 1, true),
    "sensitive timeout setup failure was not classified")
assert(not setup_err:find(canary, 1, true), "sensitive timeout setup error leaked")
assert(reset_calls == resets_before_setup_failure + 1,
    "sensitive timeout setup failure did not attempt a best-effort reset")
assert(timeout_tostring_calls == 0, "sensitive timeout setup error was stringified")

timeout_mode = "reset_throw"
handler = function(request)
    network_calls = network_calls + 1
    assert(request.sink("ok") == 1)
    return 1, 200, { ["content-length"] = "2" }, "OK"
end
local reset_contained, reset_result, reset_err = pcall(
    client.request, client, "synthetic_get", { query = { aid = "2503" } })
assert(reset_contained, "timeout reset exception escaped the sensitive HTTP boundary")
assert(reset_result == nil, "sensitive response was accepted after timeout reset failed")
assert(reset_err:find("恢复 KOReader 网络超时", 1, true)
        and reset_err:find("重启 KOReader", 1, true),
    "sensitive timeout reset failure lacked a safe recovery action")
assert(not reset_err:find(canary, 1, true), "sensitive timeout reset error leaked")
assert(timeout_tostring_calls == 0, "sensitive timeout reset error was stringified")
timeout_mode = "normal"
timeout_error_value = "unsafe sensitive timeout framework error"
local polling = assert(Client.new({ qr_poll = { method = "GET", path = "/status" } }))
require("fanqielite.verified_tls").create = function()
    return { connect = function(self)
        local lines = { "HTTP/", "1.1 200 OK", "Set-Cookie: " .. canary, "" }
        self.send = function(_, data) return #data end
        self.receive = function() return table.remove(lines, 1) end
        return 1
    end }
end
for count, expected in ipairs({ "read_status", "read_status", "read_headers", "read_body" }) do
    handler = function(request)
        local connection = request.create()
        assert(connection:connect("fanqienovel.com", 443))
        assert(connection:send("GET") == 3)
        for n = 1, count do connection:receive("*l") end
        error(canary)
    end
    local result, message, reason = polling:request("qr_poll")
    assert(not result and reason == expected and not message:find(canary, 1, true))
end
print("ephemeral HTTP tests passed")
