#!/usr/bin/env lua

local lu = require('luaunit')
local EnvoyMock = require('mock')

dofile('simple.lua')

Test = {}

function Test:test_with_x_foo_header()
    -- Create a request handle with x-foo header present
    local handle = EnvoyMock.createRequestHandle({
        headers = {
            [':method'] = 'GET',
            [':path'] = '/test',
            [':authority'] = 'example.com',
            ['x-foo'] = 'some-value'
        }
    })

    envoy_on_request(handle)

    -- Verify that dynamic metadata was set
    local metadata = handle:streamInfo():dynamicMetadata()
    local filter_data = metadata:get('some.filter')

    lu.assertEquals(filter_data.foo, 'bar', 'Dynamic metadata should be set when x-foo header is present')
end

function Test:test_without_x_foo_header()
    -- Create a request handle without x-foo header
    local handle = EnvoyMock.createRequestHandle({
        headers = {
            [':method'] = 'GET',
            [':path'] = '/test',
            [':authority'] = 'example.com',
            ['content-type'] = 'application/json'
        }
    })

    envoy_on_request(handle)

    -- Verify that dynamic metadata was NOT set
    local metadata = handle:streamInfo():dynamicMetadata()
    local filter_data = metadata:get('some.filter')

    lu.assertEquals(next(filter_data), nil, 'Dynamic metadata should be empty when x-foo header is not present')
end

function Test:test_with_empty_x_foo_header()
    -- Create a request handle with empty x-foo header value
    local handle = EnvoyMock.createRequestHandle({
        headers = {
            [':method'] = 'POST',
            [':path'] = '/api/endpoint',
            [':authority'] = 'api.example.com',
            ['x-foo'] = ''
        }
    })

    envoy_on_request(handle)

    -- Verify that dynamic metadata was still set (empty string is truthy in Lua)
    local metadata = handle:streamInfo():dynamicMetadata()
    local filter_data = metadata:get('some.filter')

    lu.assertEquals(filter_data.foo, 'bar', 'Dynamic metadata should be set even when x-foo header is empty string')
end

function Test:test_case_insensitive_header_check()
    -- Test with different case variations of x-foo
    local test_cases = {'X-Foo', 'X-FOO', 'x-FOO', 'X-foo'}

    for _, header_name in ipairs(test_cases) do
        local handle = EnvoyMock.createRequestHandle({
            headers = {
                [':method'] = 'GET',
                [':path'] = '/test',
                [':authority'] = 'example.com',
                [header_name] = 'test-value'
            }
        })

        envoy_on_request(handle)

        -- Verify that dynamic metadata was set regardless of case
        local metadata = handle:streamInfo():dynamicMetadata()
        local filter_data = metadata:get('some.filter')

        lu.assertEquals(filter_data.foo, 'bar',
            string.format('Dynamic metadata should be set with header case: %s', header_name))
    end
end

function Test:test_multiple_calls_same_handle()
    -- Test calling the function multiple times on the same handle
    local handle = EnvoyMock.createRequestHandle({
        headers = {
            [':method'] = 'GET',
            [':path'] = '/test',
            [':authority'] = 'example.com',
            ['x-foo'] = 'value1'
        }
    })

    -- First call
    envoy_on_request(handle)
    local metadata1 = handle:streamInfo():dynamicMetadata()
    local filter_data1 = metadata1:get('some.filter')
    lu.assertEquals(filter_data1.foo, 'bar')

    -- Second call (should overwrite)
    envoy_on_request(handle)
    local metadata2 = handle:streamInfo():dynamicMetadata()
    local filter_data2 = metadata2:get('some.filter')
    lu.assertEquals(filter_data2.foo, 'bar', 'Multiple calls should still work correctly')
end

function Test:test_with_multiple_headers()
    -- Test with x-foo and other headers present
    local handle = EnvoyMock.createRequestHandle({
        headers = {
            [':method'] = 'PUT',
            [':path'] = '/resource/123',
            [':authority'] = 'api.example.com',
            ['content-type'] = 'application/json',
            ['authorization'] = 'Bearer token123',
            ['x-foo'] = 'important-value',
            ['x-bar'] = 'other-value',
            ['user-agent'] = 'TestClient/1.0'
        }
    })

    envoy_on_request(handle)

    -- Verify that only the expected dynamic metadata was set
    local metadata = handle:streamInfo():dynamicMetadata()
    local filter_data = metadata:get('some.filter')

    lu.assertEquals(filter_data.foo, 'bar')
    lu.assertNil(filter_data.bar, 'Should not set metadata for x-bar header')
end

function Test:test_function_exists()
    -- Verify the function is properly defined
    lu.assertEquals(type(envoy_on_request), 'function', 'envoy_on_request should be defined as a function')
end

-- Run the tests
os.exit(lu.LuaUnit.run())
