package.path = "./?.lua;./?/init.lua;" .. package.path

local handler
local http_stub = {}
local timeout_calls, reset_calls = {}, 0
local timeout_mode = "normal"
local timeout_error_value = "unsafe timeout framework error"
local certificate_names = { "fanqienovel.com" }
local certificate_mode = "valid"
local tls_config, closed_tls_connections = nil, 0

package.preload["ssl.https"] = function()
    return { tcp = function(config)
        tls_config = config
        return function()
            local connection = {}
            function connection:connect(host, port)
                assert((host == "fanqienovel.com" or host == "p3-novel-sign.byteimg.com")
                    and port == 443, "unexpected TLS destination")
                return 1
            end
            function connection:getpeercertificate()
                if certificate_mode == "missing" then return nil end
                return { extensions = function()
                    if certificate_mode == "extensions_error" then error("malformed certificate") end
                    if certificate_mode == "no_san" then return {} end
                    return { subject_alt_name = { dNSName = certificate_names } }
                end }
            end
            function connection:close()
                closed_tls_connections = closed_tls_connections + 1
                return 1
            end
            return connection
        end
    end }
end
package.preload["socket.http"] = function()
    http_stub.request = function(request)
        local connection = request.create()
        local connected, connect_err = connection:connect(request.url:match("^https://([^/]+)"), 443)
        if not connected then return nil, connect_err end
        return handler(request)
    end
    return http_stub
end
package.preload["datastorage"] = function()
    return { getDataDir = function() return "/mock/koreader" end }
end
package.preload["socketutil"] = function()
    return {
        set_timeout = function(_, block, total)
            if timeout_mode == "set_throw" then error(timeout_error_value) end
            timeout_calls[#timeout_calls + 1] = { block = block, total = total }
        end,
        reset_timeout = function()
            reset_calls = reset_calls + 1
            if timeout_mode == "reset_throw" then error(timeout_error_value) end
        end,
    }
end

local Http = require("fanqielite.http")

local function contains(text, expected, label)
    if not text or not text:find(expected, 1, true) then
        error((label or "assertion") .. ": expected text containing " .. expected .. ", got " .. tostring(text))
    end
end

local called = false
handler = function() called = true end
local rejected, rejected_err = Http.get("http://fanqienovel.com/page/1234567890")
assert(rejected == nil and not called, "non-HTTPS request was attempted")
contains(rejected_err, "已拒绝", "scheme rejection")

rejected, rejected_err = Http.get("https://evil.example/fanqienovel.com/page/1234567890")
assert(rejected == nil and not called, "non-official host request was attempted")
contains(rejected_err, "非番茄官方", "host rejection")

handler = function(request)
    assert(request.redirect == false, "redirects must be disabled")
    assert(request.method == "GET")
    assert(request.headers["Connection"] == "close")
    assert(tls_config.verify == "peer", "certificate chain verification not enabled")
    assert(tls_config.cafile == "/mock/koreader/data/ca-bundle.crt", "KOReader CA bundle not used")
    assert(type(tls_config.options) == "table", "TLS protocol restrictions missing")
    local options = {}
    for _, option in ipairs(tls_config.options) do options[option] = true end
    assert(options.no_sslv2 and options.no_sslv3 and options.no_tlsv1 and options.no_tlsv1_1,
        "obsolete TLS protocols not disabled")
    assert(request.sink("hello") == 1)
    assert(request.sink(nil) == 1)
    return 1, 200, { ["content-length"] = "5" }, "OK"
end
local body = assert(Http.get("https://fanqienovel.com/page/1234567890"))
assert(body == "hello", "successful body mismatch")
assert(timeout_calls[#timeout_calls].block == 10 and timeout_calls[#timeout_calls].total == 20)
assert(reset_calls == 1, "timeout not reset after success")

http_stub.PROXY = "http://proxy.invalid:8080"
handler = function() error("request continued through HTTP proxy") end
local proxied, proxy_err = Http.get("https://fanqienovel.com/page/1234567890")
assert(proxied == nil)
contains(proxy_err, "HTTP 代理", "proxy rejection message")
http_stub.PROXY = nil

certificate_names = { "evil.example" }
handler = function() error("request continued after hostname mismatch") end
local mismatch, mismatch_err = Http.get("https://fanqienovel.com/page/1234567890")
assert(mismatch == nil)
contains(mismatch_err, "证书验证失败", "hostname mismatch message")
assert(closed_tls_connections == 1, "hostname mismatch did not close TLS connection")

certificate_mode = "no_san"
certificate_names = { "fanqienovel.com" }
local no_san, no_san_err = Http.get("https://fanqienovel.com/page/1234567890")
assert(no_san == nil)
contains(no_san_err, "证书验证失败", "missing SAN message")
assert(closed_tls_connections == 2, "missing SAN did not close TLS connection")

certificate_mode = "valid"
certificate_names = { "*.fanqienovel.com" }
local apex_wildcard, apex_wildcard_err = Http.get("https://fanqienovel.com/page/1234567890")
assert(apex_wildcard == nil)
contains(apex_wildcard_err, "证书验证失败", "wildcard apex mismatch message")
assert(closed_tls_connections == 3, "wildcard apex mismatch did not close TLS connection")

certificate_mode = "missing"
local missing_certificate, missing_certificate_err = Http.get("https://fanqienovel.com/page/1234567890")
assert(missing_certificate == nil)
contains(missing_certificate_err, "证书验证失败", "missing certificate message")
assert(closed_tls_connections == 4, "missing certificate did not close TLS connection")

certificate_mode = "extensions_error"
local malformed_certificate, malformed_certificate_err = Http.get("https://fanqienovel.com/page/1234567890")
assert(malformed_certificate == nil)
contains(malformed_certificate_err, "证书验证失败", "malformed certificate message")
assert(closed_tls_connections == 5, "malformed certificate did not close TLS connection")

certificate_mode = "valid"
certificate_names = { "fanqienovel.com" }

handler = function()
    return 1, 200, {
        ["content-length"] = "0",
        ["Bdturing-Verify"] = "private-challenge-value",
        ["x-ms-token"] = "private-response-token",
    }, "OK"
end
local challenged, challenge_err = Http.get("https://fanqienovel.com/api/author/search/search_book/v1")
assert(challenged == nil)
contains(challenge_err, "官方安全验证", "verification challenge message")
contains(challenge_err, "Kindle 无法显示", "verification action message")
assert(not challenge_err:find("private%-challenge%-value"), "challenge value leaked into error")
assert(not challenge_err:find("private%-response%-token"), "response token leaked into error")

handler = function() return 1, 200, { ["content-length"] = "0" }, "OK" end
local empty, empty_err = Http.get("https://fanqienovel.com/page/1234567890")
assert(empty == nil)
contains(empty_err, "返回空内容", "empty response message")
contains(empty_err, "本地数据未改变", "empty response safety message")

local observed_large_body = string.rep("x", 1300000)
handler = function(request)
    assert(request.sink(observed_large_body) == 1)
    return 1, 200, { ["content-length"] = tostring(#observed_large_body) }, "OK"
end
local accepted_large = assert(Http.get("https://fanqienovel.com/page/1234567890"))
assert(#accepted_large == #observed_large_body,
    "observed 1.3 MB official page size was rejected")

handler = function(request)
    local ok, err = request.sink(string.rep("x", 2 * 1024 * 1024 + 1))
    assert(ok == nil and err == "response too large")
    return nil, err
end
local oversized, oversized_err, oversized_kind = Http.get("https://fanqienovel.com/page/1234567890")
assert(oversized == nil)
contains(oversized_err, "2 MB", "size limit message")
contains(oversized_err, "本地数据未改变", "safe failure message")
assert(oversized_kind == nil, "oversized response must not offer immediate retry")

handler = function() return nil, "timeout" end
local timed_out, timeout_err, timeout_kind = Http.get("https://fanqienovel.com/page/1234567890")
assert(timed_out == nil)
contains(timeout_err, "网络连接超时", "timeout message")
assert(timeout_kind == "retryable", "timeout should offer an explicit retry")

local original_time = os.time
local now = 100
os.time = function() return now end
handler = function(request)
    assert(request.sink("first") == 1)
    now = 121
    local ok, err = request.sink("late")
    assert(ok == nil and err == "sink timeout")
    return nil, err
end
local deadline, deadline_err = Http.get("https://fanqienovel.com/page/1234567890")
os.time = original_time
assert(deadline == nil)
contains(deadline_err, "网络连接超时", "total timeout message")

handler = function(request)
    request.sink("short")
    return 1, 200, { ["content-length"] = "99" }, "OK"
end
local incomplete, incomplete_err, incomplete_kind = Http.get("https://fanqienovel.com/page/1234567890")
assert(incomplete == nil)
contains(incomplete_err, "传输不完整", "incomplete response message")
assert(incomplete_kind == "retryable", "incomplete transfer should offer an explicit retry")

handler = function() return 1, 302, { location = "https://example.com" }, "Found" end
local redirected, redirect_err = Http.get("https://fanqienovel.com/page/1234567890")
assert(redirected == nil)
contains(redirect_err, "重定向", "redirect message")

local status_cases = {
    { 403, "需要登录或授权", nil },
    { 404, "检查书籍链接", nil },
    { 429, "稍后再试", nil },
    { 503, "官方服务暂时异常", "retryable" },
    { 999, "HTTP 未知", nil },
}
for _, case in ipairs(status_cases) do
    handler = function() return 1, case[1], {}, "Error" end
    local result, err, kind = Http.get("https://fanqienovel.com/page/1234567890")
    assert(result == nil)
    contains(err, case[2], "HTTP " .. tostring(case[1]) .. " message")
    assert(kind == case[3], "HTTP " .. tostring(case[1]) .. " retry classification mismatch")
end

handler = function() error("certificate verify failed") end
local crashed, certificate_err, certificate_kind = Http.get("https://fanqienovel.com/page/1234567890")
assert(crashed == nil)
contains(certificate_err, "证书验证失败", "certificate message")
assert(certificate_kind == nil, "certificate failure must require corrective action before retry")
assert(reset_calls == 20, "timeout must reset after every attempted request")

local credential_canary = "COOKIE_SESSION_TOKEN_CANARY_4d91"
handler = function() return nil, "raw socket failure " .. credential_canary end
local transport_failed, transport_err, transport_kind = Http.get("https://fanqienovel.com/page/1234567890")
assert(transport_failed == nil)
contains(transport_err, "无法连接番茄官方服务", "generic transport message")
assert(not transport_err:find(credential_canary, 1, true), "raw transport error leaked")
assert(transport_kind == "retryable", "generic transport failure should offer an explicit retry")
assert(reset_calls == 21, "timeout must reset after raw transport failure")

local transport_tostring_calls = 0
handler = function()
    error(setmetatable({}, { __tostring = function()
        transport_tostring_calls = transport_tostring_calls + 1
        return credential_canary
    end }))
end
local object_failed, object_err = Http.get("https://fanqienovel.com/page/1234567890")
assert(object_failed == nil)
contains(object_err, "无法连接番茄官方服务", "object transport message")
assert(not object_err:find(credential_canary, 1, true), "transport error object leaked")
assert(transport_tostring_calls == 0, "transport error object invoked __tostring")
assert(reset_calls == 22, "timeout must reset after object transport failure")

timeout_mode = "set_throw"
local timeout_canary = "FANQIELITE_TIMEOUT_ERROR_CANARY_91a7"
local timeout_tostring_calls = 0
timeout_error_value = setmetatable({}, { __tostring = function()
    timeout_tostring_calls = timeout_tostring_calls + 1
    return timeout_canary
end })
called = false
handler = function() called = true; return 1, 200, {}, "OK" end
local resets_before_setup_failure = reset_calls
local setup_contained, setup_result, setup_err = pcall(
    Http.get, "https://fanqienovel.com/page/1234567890")
assert(setup_contained, "timeout setup exception escaped the public HTTP boundary")
assert(setup_result == nil and called == false,
    "request continued after timeout setup failed")
contains(setup_err, "配置网络超时", "timeout setup failure message")
contains(setup_err, "本地数据未改变", "timeout setup data-safety message")
assert(reset_calls == resets_before_setup_failure + 1,
    "timeout setup failure did not attempt a best-effort reset")
assert(not setup_err:find(timeout_canary, 1, true) and timeout_tostring_calls == 0,
    "timeout setup failure leaked or stringified the raw exception")

timeout_mode = "reset_throw"
handler = function(request)
    assert(request.sink("hello") == 1)
    return 1, 200, { ["content-length"] = "5" }, "OK"
end
local reset_contained, reset_result, reset_err = pcall(
    Http.get, "https://fanqienovel.com/page/1234567890")
assert(reset_contained, "timeout reset exception escaped the public HTTP boundary")
assert(reset_result == nil, "response was accepted after timeout reset failed")
contains(reset_err, "恢复 KOReader 网络超时", "timeout reset failure message")
contains(reset_err, "重启 KOReader", "timeout reset recovery action")
contains(reset_err, "本地数据未改变", "timeout reset data-safety message")
assert(not reset_err:find(timeout_canary, 1, true) and timeout_tostring_calls == 0,
    "timeout reset failure leaked or stringified the raw exception")
timeout_mode = "normal"
timeout_error_value = "unsafe timeout framework error"

local cover = "https://p3-novel-sign.byteimg.com/novel-pic/abc~tplv-resize:225:300.image?x-expires=123"
assert(not Http.get(cover))
assert(not Http.thumbnail(cover:gsub("byteimg.com","byteimg.com.evil.test")))
assert(not Http.thumbnail(cover .. "&token=private"))
assert(not Http.thumbnail(cover:gsub("225:300","900:1200")))
handler = function(request)
    assert(request.url == cover and request.redirect == false)
    assert(request.headers.Accept == "image/png" and not request.headers.Cookie)
    assert(request.sink("test"))
    return 1, 200, {}
end
certificate_names = { "fanqienovel.com" }
assert(not Http.thumbnail(cover), "CDN must not accept the website certificate")
certificate_names = { "*.byteimg.com" }
assert(Http.thumbnail(cover) == "test")
for _, code in ipairs({401,403,429}) do
    handler = function() return 1,code,{} end
    assert(select(2,Http.thumbnail(cover))=="blocked")
end
handler = function() return 1,200,{["bdturing-verify"]="1"} end
assert(select(2,Http.thumbnail(cover))=="blocked")
handler = function() return nil,"timeout" end
assert(select(2,Http.thumbnail(cover))=="retryable")
handler = function(request)
    request.sink(string.rep("x",524289))
    return 1,200,{}
end
assert(not Http.thumbnail(cover))
print("http tests passed")
