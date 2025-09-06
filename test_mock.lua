#!/usr/bin/env lua

local lu = require('luaunit')
local EnvoyMock = require('mock')

-- Test Suite for BufferWrapper
TestBufferWrapper = {}

function TestBufferWrapper:setUp()
  self.buffer = EnvoyMock.createRequestHandle():body()
  self.buffer:setBytes("test data here")
end

function TestBufferWrapper:test_length()
  lu.assertEquals(self.buffer:length(), 14)

  -- Test with empty buffer
  local empty_buffer = EnvoyMock.createRequestHandle({ body = "" }):body()
  lu.assertEquals(empty_buffer:length(), 0)
end

function TestBufferWrapper:test_getBytes_valid_ranges()
  -- Test normal range
  lu.assertEquals(self.buffer:getBytes(0, 4), "test")
  lu.assertEquals(self.buffer:getBytes(5, 4), "data")
  lu.assertEquals(self.buffer:getBytes(10, 4), "here")

  -- Test edge cases
  lu.assertEquals(self.buffer:getBytes(0, 0), "")
  lu.assertEquals(self.buffer:getBytes(13, 1), "e")
end

function TestBufferWrapper:test_getBytes_error_conditions()
  -- Invalid parameter types
  lu.assertErrorMsgContains("getBytes requires numeric", self.buffer.getBytes, self.buffer, "invalid", 5)
  lu.assertErrorMsgContains("getBytes requires numeric", self.buffer.getBytes, self.buffer, 0, "invalid")

  -- Negative values
  lu.assertErrorMsgContains("non-negative", self.buffer.getBytes, self.buffer, -1, 5)
  lu.assertErrorMsgContains("non-negative", self.buffer.getBytes, self.buffer, 0, -1)

  -- Out of bounds
  lu.assertErrorMsgContains("exceeds buffer size", self.buffer.getBytes, self.buffer, 10, 10)
  lu.assertErrorMsgContains("exceeds buffer size", self.buffer.getBytes, self.buffer, 14, 1)
end

function TestBufferWrapper:test_setBytes()
  local new_data = "replacement"
  local version = self.buffer:setBytes(new_data)

  lu.assertEquals(self.buffer:length(), 11)
  lu.assertEquals(self.buffer:getBytes(0, 11), "replacement")
  lu.assertIsNumber(version)
  lu.assertTrue(version > 1) -- Version should increment

  -- Test version increments
  local version2 = self.buffer:setBytes("another")
  lu.assertTrue(version2 > version)
end

function TestBufferWrapper:test_setBytes_error_conditions()
  lu.assertErrorMsgContains("setBytes requires string", self.buffer.setBytes, self.buffer, 123)
  lu.assertErrorMsgContains("setBytes requires string", self.buffer.setBytes, self.buffer, nil)
end

function TestBufferWrapper:test_content_length_update()
  local handle = EnvoyMock.createRequestHandle({
    headers = { ["content-length"] = "10" },
    body = "original"
  })

  -- Content-Length should be updated when buffer is modified before body access
  handle._body:setBytes("new content")
  lu.assertEquals(handle:headers():get("content-length"), "11")

  -- After body access, Content-Length updates should be blocked
  local buffer = handle:body()
  buffer:setBytes("different content")
  -- Content-Length should remain the same since headers are now non-modifiable
  lu.assertEquals(handle:headers():get("content-length"), "11")
end

-- Test Suite for HeaderWrapper
TestHeaderWrapper = {}

function TestHeaderWrapper:setUp()
  self.handle = EnvoyMock.createRequestHandle({
    headers = {
      [':method'] = 'GET',
      [':path'] = '/test',
      ['Content-Type'] = 'application/json',
      ['X-Custom-Header'] = 'value1'
    }
  })
  self.headers = self.handle:headers()
end

function TestHeaderWrapper:test_get_basic()
  lu.assertEquals(self.headers:get(':method'), 'GET')
  lu.assertEquals(self.headers:get(':path'), '/test')
  lu.assertEquals(self.headers:get('content-type'), 'application/json')
  lu.assertNil(self.headers:get('non-existent'))
end

function TestHeaderWrapper:test_case_insensitivity()
  lu.assertEquals(self.headers:get('Content-Type'), 'application/json')
  lu.assertEquals(self.headers:get('CONTENT-TYPE'), 'application/json')
  lu.assertEquals(self.headers:get('content-type'), 'application/json')
  lu.assertEquals(self.headers:get('Content-type'), 'application/json')
end

function TestHeaderWrapper:test_get_error_conditions()
  lu.assertErrorMsgContains("Header key must be a string", self.headers.get, self.headers, 123)
  lu.assertErrorMsgContains("Header key must be a string", self.headers.get, self.headers, nil)
end

function TestHeaderWrapper:test_add()
  self.headers:add('x-new-header', 'new-value')
  lu.assertEquals(self.headers:get('x-new-header'), 'new-value')

  -- Test adding to existing header (should append)
  self.headers:add('x-custom-header', 'value2')
  lu.assertEquals(self.headers:get('x-custom-header'), 'value1,value2')
end

function TestHeaderWrapper:test_add_error_conditions()
  lu.assertErrorMsgContains("Header key must be a string", self.headers.add, self.headers, 123, 'value')
  lu.assertErrorMsgContains("Header value cannot be nil", self.headers.add, self.headers, 'key', nil)
end

function TestHeaderWrapper:test_remove()
  self.headers:remove('x-custom-header')
  lu.assertNil(self.headers:get('x-custom-header'))

  -- Test removing non-existent header (should not error)
  self.headers:remove('non-existent')
end

function TestHeaderWrapper:test_remove_readonly_error()
  lu.assertErrorMsgContains("Cannot remove readonly header", self.headers.remove, self.headers, ':method')
  lu.assertErrorMsgContains("Cannot remove readonly header", self.headers.remove, self.headers, ':path')
  lu.assertErrorMsgContains("Cannot remove readonly header", self.headers.remove, self.headers, ':scheme')
  lu.assertErrorMsgContains("Cannot remove readonly header", self.headers.remove, self.headers, ':authority')
end

function TestHeaderWrapper:test_replace()
  self.headers:replace('x-custom-header', 'replaced-value')
  lu.assertEquals(self.headers:get('x-custom-header'), 'replaced-value')

  -- Test replacing non-existent header (should create it)
  self.headers:replace('x-new-header', 'new-value')
  lu.assertEquals(self.headers:get('x-new-header'), 'new-value')
end

function TestHeaderWrapper:test_replace_error_conditions()
  lu.assertErrorMsgContains("Header key must be a string", self.headers.replace, self.headers, 123, 'value')
  lu.assertErrorMsgContains("Header value cannot be nil", self.headers.replace, self.headers, 'key', nil)
end

function TestHeaderWrapper:test_getAtIndex()
  -- Set up multi-value header
  self.headers:add('x-multi', 'value1')
  self.headers:add('x-multi', 'value2')
  self.headers:add('x-multi', 'value3')

  lu.assertEquals(self.headers:getAtIndex('x-multi', 0), 'value1')
  lu.assertEquals(self.headers:getAtIndex('x-multi', 1), 'value2')
  lu.assertEquals(self.headers:getAtIndex('x-multi', 2), 'value3')
  lu.assertNil(self.headers:getAtIndex('x-multi', 3))
  lu.assertNil(self.headers:getAtIndex('non-existent', 0))
end

function TestHeaderWrapper:test_getAtIndex_error_conditions()
  lu.assertErrorMsgContains("getAtIndex requires string key and numeric index",
    self.headers.getAtIndex, self.headers, 123, 0)
  lu.assertErrorMsgContains("getAtIndex requires string key and numeric index",
    self.headers.getAtIndex, self.headers, 'key', 'invalid')
end

function TestHeaderWrapper:test_header_modification_context()
  -- Headers should be modifiable initially
  self.headers:add('test-header', 'test-value')
  lu.assertEquals(self.headers:get('test-header'), 'test-value')

  -- After body access, headers should become non-modifiable
  self.handle:body()
  lu.assertErrorMsgContains("Cannot modify headers in current context",
    self.headers.add, self.headers, 'another-header', 'value')
end

function TestHeaderWrapper:test_pairs_iteration()
  local found_headers = {}
  for key, value in pairs(self.headers) do
    found_headers[key] = value
  end

  lu.assertEquals(found_headers[':method'], 'GET')
  lu.assertEquals(found_headers[':path'], '/test')
  lu.assertEquals(found_headers['content-type'], 'application/json')
end

-- Test Suite for DynamicMetadata
TestDynamicMetadata = {}

function TestDynamicMetadata:setUp()
  self.metadata = EnvoyMock.createRequestHandle():streamInfo():dynamicMetadata()
end

function TestDynamicMetadata:test_set_and_get()
  self.metadata:set('filter.name', 'key1', 'value1')
  self.metadata:set('filter.name', 'key2', 42)
  self.metadata:set('other.filter', 'key1', 'other-value')

  local filter_data = self.metadata:get('filter.name')
  lu.assertEquals(filter_data.key1, 'value1')
  lu.assertEquals(filter_data.key2, 42)

  local other_data = self.metadata:get('other.filter')
  lu.assertEquals(other_data.key1, 'other-value')
end

function TestDynamicMetadata:test_get_nonexistent()
  local empty_data = self.metadata:get('nonexistent.filter')
  lu.assertEquals(next(empty_data), nil) -- Should be empty table
end

function TestDynamicMetadata:test_set_error_conditions()
  lu.assertErrorMsgContains("Filter name and key must be strings",
    self.metadata.set, self.metadata, 123, 'key', 'value')
  lu.assertErrorMsgContains("Filter name and key must be strings",
    self.metadata.set, self.metadata, 'filter', 123, 'value')
end

function TestDynamicMetadata:test_get_error_conditions()
  lu.assertErrorMsgContains("Filter name must be a string",
    self.metadata.get, self.metadata, 123)
end

function TestDynamicMetadata:test_pairs_iteration()
  self.metadata:set('filter1', 'key1', 'value1')
  self.metadata:set('filter2', 'key1', 'value2')

  local found_filters = {}
  for filter_name, data in pairs(self.metadata) do
    found_filters[filter_name] = data
  end

  lu.assertEquals(found_filters.filter1.key1, 'value1')
  lu.assertEquals(found_filters.filter2.key1, 'value2')
end

-- Test Suite for FilterState
TestFilterState = {}

function TestFilterState:setUp()
  self.filter_state = EnvoyMock.createRequestHandle():streamInfo():filterState()
end

function TestFilterState:test_set_and_get()
  self.filter_state:set('key1', 'value1')
  self.filter_state:set('key2', 42)
  self.filter_state:set('key3', { nested = 'data' })

  lu.assertEquals(self.filter_state:get('key1'), 'value1')
  lu.assertEquals(self.filter_state:get('key2'), 42)
  lu.assertEquals(self.filter_state:get('key3').nested, 'data')
end

function TestFilterState:test_get_nonexistent()
  lu.assertNil(self.filter_state:get('nonexistent'))
end

function TestFilterState:test_overwrite()
  self.filter_state:set('key', 'original')
  self.filter_state:set('key', 'updated')
  lu.assertEquals(self.filter_state:get('key'), 'updated')
end

-- Test Suite for SslConnectionInfo
TestSslConnectionInfo = {}

function TestSslConnectionInfo:setUp()
  self.ssl_info = EnvoyMock.createRequestHandle({
    stream_info = {
      ssl_connection = {
        subject_local_certificate = "CN=local",
        subject_peer_certificate = "CN=peer",
        tls_version = "TLSv1.3",
        ciphersuite_string = "TLS_AES_256_GCM_SHA384"
      }
    }
  }):streamInfo():downstreamSslConnection()
end

function TestSslConnectionInfo:test_certificate_methods()
  lu.assertEquals(self.ssl_info:subjectLocalCertificate(), "CN=local")
  lu.assertEquals(self.ssl_info:subjectPeerCertificate(), "CN=peer")
end

function TestSslConnectionInfo:test_tls_info()
  lu.assertEquals(self.ssl_info:tlsVersion(), "TLSv1.3")
  lu.assertEquals(self.ssl_info:ciphersuiteString(), "TLS_AES_256_GCM_SHA384")
end

function TestSslConnectionInfo:test_san_methods()
  lu.assertIsTable(self.ssl_info:uriSanLocalCertificate())
  lu.assertIsTable(self.ssl_info:uriSanPeerCertificate())
  lu.assertIsTable(self.ssl_info:dnsSanLocalCertificate())
  lu.assertIsTable(self.ssl_info:dnsSanPeerCertificate())
end

function TestSslConnectionInfo:test_other_methods()
  lu.assertIsString(self.ssl_info:serialNumberPeerCertificate())
  lu.assertIsString(self.ssl_info:issuerPeerCertificate())
end

-- Test Suite for Connection
TestConnection = {}

function TestConnection:setUp()
  self.connection = EnvoyMock.createRequestHandle({
    stream_info = {
      connection = {
        id = 54321,
        remote_address = "192.168.1.100:8080",
        local_address = "10.0.0.1:443"
      }
    }
  }):connection()
end

function TestConnection:test_connection_methods()
  lu.assertEquals(self.connection:id(), 54321)
  lu.assertEquals(self.connection:remoteAddress(), "192.168.1.100:8080")
  lu.assertEquals(self.connection:localAddress(), "10.0.0.1:443")
end

function TestConnection:test_ssl_method()
  -- Test with no SSL
  lu.assertNil(self.connection:ssl())

  -- Test with SSL
  local handle_with_ssl = EnvoyMock.createRequestHandle({
    stream_info = {
      connection = {
        ssl_connection = {
          tls_version = "TLSv1.2"
        }
      }
    }
  })
  lu.assertNotNil(handle_with_ssl:connection():ssl())
end

function TestConnection:test_defaults()
  local default_connection = EnvoyMock.createRequestHandle():connection()
  lu.assertIsNumber(default_connection:id())
  lu.assertIsString(default_connection:remoteAddress())
  lu.assertIsString(default_connection:localAddress())
end

-- Test Suite for StreamInfo
TestStreamInfo = {}

function TestStreamInfo:setUp()
  self.stream_info = EnvoyMock.createRequestHandle({
    stream_info = {
      protocol = "HTTP/1.1",
      response_code = 200,
      response_code_details = "OK",
      connection_id = 98765,
      requested_server_name = "example.com",
      route_name = "test-route",
      virtual_cluster_name = "test-cluster",
      downstream_local_address = "10.0.0.1:8080",
      downstream_remote_address = "192.168.1.100:54321"
    }
  }):streamInfo()
end

function TestStreamInfo:test_basic_properties()
  lu.assertEquals(self.stream_info:protocol(), "HTTP/1.1")
  lu.assertEquals(self.stream_info:responseCode(), 200)
  lu.assertEquals(self.stream_info:responseCodeDetails(), "OK")
  lu.assertEquals(self.stream_info:connectionId(), 98765)
  lu.assertEquals(self.stream_info:requestedServerName(), "example.com")
  lu.assertEquals(self.stream_info:routeName(), "test-route")
  lu.assertEquals(self.stream_info:virtualClusterName(), "test-cluster")
end

function TestStreamInfo:test_address_methods()
  lu.assertEquals(self.stream_info:downstreamLocalAddress(), "10.0.0.1:8080")
  lu.assertEquals(self.stream_info:downstreamRemoteAddress(), "192.168.1.100:54321")
  lu.assertIsString(self.stream_info:downstreamDirectLocalAddress())
  lu.assertIsString(self.stream_info:downstreamDirectRemoteAddress())
end

function TestStreamInfo:test_metadata_and_filter_state()
  lu.assertNotNil(self.stream_info:dynamicMetadata())
  lu.assertNotNil(self.stream_info:filterState())
end

function TestStreamInfo:test_ssl_connection()
  -- Test without SSL
  lu.assertNil(self.stream_info:downstreamSslConnection())

  -- Test with SSL
  local handle_with_ssl = EnvoyMock.createRequestHandle({
    stream_info = {
      ssl_connection = {
        tls_version = "TLSv1.3"
      }
    }
  })
  lu.assertNotNil(handle_with_ssl:streamInfo():downstreamSslConnection())
end

function TestStreamInfo:test_dynamic_typed_metadata()
  -- Set some metadata first
  self.stream_info:dynamicMetadata():set("test.filter", "key", "value")

  local typed_metadata = self.stream_info:dynamicTypedMetadata("test.filter")
  lu.assertNotNil(typed_metadata)
  lu.assertEquals(typed_metadata.key, "value")

  -- Test non-existent filter
  lu.assertNil(self.stream_info:dynamicTypedMetadata("nonexistent.filter"))
end

function TestStreamInfo:test_defaults()
  local default_stream_info = EnvoyMock.createRequestHandle():streamInfo()
  lu.assertEquals(default_stream_info:protocol(), "HTTP/2")
  lu.assertEquals(default_stream_info:routeName(), "default")
  lu.assertIsNumber(default_stream_info:connectionId())
end

-- Test Suite for StreamHandle
TestStreamHandle = {}

function TestStreamHandle:setUp()
  self.handle = EnvoyMock.createRequestHandle({
    headers = {
      [':method'] = 'POST',
      [':path'] = '/api',
      [':authority'] = 'example.com',
      ['content-type'] = 'application/json'
    },
    body = '{"test": "data"}',
    trailers = {
      ['x-trailer'] = 'trailer-value'
    },
    body_chunks = { 'chunk1', 'chunk2', 'chunk3' }
  })
end

function TestStreamHandle:test_basic_accessors()
  lu.assertNotNil(self.handle:headers())
  lu.assertNotNil(self.handle:streamInfo())
  lu.assertNotNil(self.handle:connection())
  lu.assertNotNil(self.handle:metadata())
end

function TestStreamHandle:test_body_vs_body_chunks_exclusivity()
  -- Test that body() and bodyChunks() are mutually exclusive
  local handle1 = EnvoyMock.createRequestHandle({ body = "test" })
  handle1:body()
  lu.assertErrorMsgContains("Cannot call bodyChunks", handle1.bodyChunks, handle1)

  local handle2 = EnvoyMock.createRequestHandle({ body_chunks = { "chunk1", "chunk2" } })
  local chunks = handle2:bodyChunks()
  lu.assertErrorMsgContains("Cannot call body", handle2.body, handle2)
end

function TestStreamHandle:test_body_chunks_iteration()
  local handle = EnvoyMock.createRequestHandle({ body_chunks = { "chunk1", "chunk2", "chunk3" } })
  local chunks = {}

  for chunk in handle:bodyChunks() do
    table.insert(chunks, chunk:getBytes(0, chunk:length()))
  end

  lu.assertEquals(#chunks, 3)
  lu.assertEquals(chunks[1], "chunk1")
  lu.assertEquals(chunks[2], "chunk2")
  lu.assertEquals(chunks[3], "chunk3")
end

function TestStreamHandle:test_trailers_access_rules()
  -- Test that trailers require body/bodyChunks first
  local handle = EnvoyMock.createRequestHandle({ trailers = { ['x-trailer'] = 'value' } })
  lu.assertErrorMsgContains("Must call body", handle.trailers, handle)

  handle:body()
  lu.assertNotNil(handle:trailers())
end

function TestStreamHandle:test_respond()
  local handle = EnvoyMock.createRequestHandle()

  handle:respond({ [':status'] = '201', ['location'] = '/created' }, 'Created')

  lu.assertTrue(handle._responded)
  lu.assertEquals(handle._response.headers[':status'], '201')
  lu.assertEquals(handle._response.headers.location, '/created')
  lu.assertEquals(handle._response.body, 'Created')
end

function TestStreamHandle:test_respond_validation()
  local handle = EnvoyMock.createRequestHandle()

  -- Missing :status
  lu.assertErrorMsgContains("Response must include :status header",
    handle.respond, handle, { ['content-type'] = 'text/plain' }, 'body')

  -- Invalid headers type
  lu.assertErrorMsgContains("Response headers must be a table",
    handle.respond, handle, "invalid", 'body')

  -- Double respond
  handle:respond({ [':status'] = '200' }, 'OK')
  lu.assertErrorMsgContains("Response has already been sent",
    handle.respond, handle, { [':status'] = '400' }, 'Bad Request')
end

function TestStreamHandle:test_respond_after_body_access()
  local handle = EnvoyMock.createRequestHandle({ body = "test" })
  handle:body()

  lu.assertErrorMsgContains("Cannot respond after body has been accessed",
    handle.respond, handle, { [':status'] = '200' }, 'OK')
end

function TestStreamHandle:test_http_call()
  local handle = EnvoyMock.createRequestHandle()

  local headers, body = handle:httpCall(
    'test_cluster',
    { [':method'] = 'GET', [':path'] = '/api', [':authority'] = 'api.com' },
    nil,
    5000
  )

  lu.assertNotNil(headers)
  lu.assertNotNil(body)
  lu.assertEquals(headers[':status'], '200')

  -- Verify call was recorded
  lu.assertEquals(#handle._http_calls, 1)
  lu.assertEquals(handle._http_calls[1].cluster, 'test_cluster')
  lu.assertEquals(handle._http_calls[1].options.timeout_ms, 5000)
end

function TestStreamHandle:test_http_call_validation()
  local handle = EnvoyMock.createRequestHandle()

  -- Invalid cluster
  lu.assertErrorMsgContains("Cluster must be a string",
    handle.httpCall, handle, 123, {}, nil, 1000)

  -- Invalid headers
  lu.assertErrorMsgContains("Headers must be a table",
    handle.httpCall, handle, 'cluster', 'invalid', nil, 1000)

  -- Missing required headers
  lu.assertErrorMsgContains("httpCall requires :method, :path, and :authority",
    handle.httpCall, handle, 'cluster', { [':method'] = 'GET' }, nil, 1000)

  -- Missing timeout
  lu.assertErrorMsgContains("httpCall timeout_ms is required",
    handle.httpCall, handle, 'cluster', { [':method'] = 'GET', [':path'] = '/', [':authority'] = 'host' }, nil)

  -- Invalid timeout
  lu.assertErrorMsgContains("timeout_ms must be a positive number",
    handle.httpCall, handle, 'cluster', { [':method'] = 'GET', [':path'] = '/', [':authority'] = 'host' }, nil, -1)
end

function TestStreamHandle:test_http_call_options_table()
  local handle = EnvoyMock.createRequestHandle()

  local headers, body = handle:httpCall(
    'test_cluster',
    { [':method'] = 'POST', [':path'] = '/submit', [':authority'] = 'api.com' },
    '{"data": "test"}',
    { timeout_ms = 10000, asynchronous = true }
  )

  lu.assertEquals(handle._http_calls[1].options.timeout_ms, 10000)
  lu.assertEquals(handle._http_calls[1].options.asynchronous, true)
end

function TestStreamHandle:test_logging()
  local handle = EnvoyMock.createRequestHandle()

  handle:logTrace('trace message')
  handle:logDebug('debug message')
  handle:logInfo('info message')
  handle:logWarn('warn message')
  handle:logErr('error message')
  handle:logCritical('critical message')

  lu.assertEquals(#handle._log_entries, 6)
  lu.assertEquals(handle._log_entries[1].level, 'trace')
  lu.assertEquals(handle._log_entries[6].level, 'critical')

  -- All should have timestamps
  for _, entry in ipairs(handle._log_entries) do
    lu.assertNotNil(entry.timestamp)
    lu.assertIsNumber(entry.timestamp)
  end
end

function TestStreamHandle:test_logging_validation()
  local handle = EnvoyMock.createRequestHandle()

  lu.assertErrorMsgContains("Log message must be a string", handle.logInfo, handle, 123)
  lu.assertErrorMsgContains("Log message must be a string", handle.logErr, handle, nil)
end

function TestStreamHandle:test_metadata_interface()
  local handle = EnvoyMock.createRequestHandle({ metadata = { key1 = 'value1', key2 = 42 } })
  local metadata = handle:metadata()

  lu.assertEquals(metadata:get('key1'), 'value1')
  lu.assertEquals(metadata:get('key2'), 42)
  lu.assertNil(metadata:get('nonexistent'))
end

-- Test Suite for EnvoyMock utility functions and factory methods
TestEnvoyMockUtilities = {}

function TestEnvoyMockUtilities:test_createRequestHandle()
  local handle = EnvoyMock.createRequestHandle()
  lu.assertNotNil(handle)
  lu.assertIsFunction(handle.headers)
  lu.assertIsFunction(handle.body)
  lu.assertIsFunction(handle.streamInfo)
end

function TestEnvoyMockUtilities:test_createRequestHandle_with_config()
  local config = {
    headers = { [':method'] = 'PUT', ['custom'] = 'value' },
    body = 'test body',
    stream_info = { protocol = 'HTTP/1.1' },
    metadata = { key = 'value' }
  }

  local handle = EnvoyMock.createRequestHandle(config)
  lu.assertEquals(handle:headers():get(':method'), 'PUT')
  lu.assertEquals(handle:headers():get('custom'), 'value')
  lu.assertEquals(handle:body():getBytes(0, 9), 'test body')
  lu.assertEquals(handle:streamInfo():protocol(), 'HTTP/1.1')
  lu.assertEquals(handle:metadata():get('key'), 'value')
end

function TestEnvoyMockUtilities:test_createResponseHandle()
  local handle = EnvoyMock.createResponseHandle({ response_code = 404 })
  lu.assertNotNil(handle)
  lu.assertEquals(handle:streamInfo():responseCode(), 404)
end

function TestEnvoyMockUtilities:test_createTestSuite()
  local test_suite = EnvoyMock.createTestSuite()
  lu.assertNotNil(test_suite)
  lu.assertIsFunction(test_suite.assertHeaderEquals)
  lu.assertIsFunction(test_suite.assertHeaderExists)
  lu.assertIsFunction(test_suite.assertHttpCallMade)
  lu.assertIsFunction(test_suite.assertLogContains)
  lu.assertIsFunction(test_suite.assertResponded)
end

function TestEnvoyMockUtilities:test_version_info()
  lu.assertIsString(EnvoyMock.VERSION)
  lu.assertIsString(EnvoyMock.API_VERSION)
  lu.assertTrue(string.find(EnvoyMock.VERSION, "1.34") ~= nil)
end

function TestEnvoyMockUtilities:test_test_suite_assertions()
  local handle = EnvoyMock.createRequestHandle({
    headers = { ['x-test'] = 'value' }
  })
  handle:logInfo('test log message')
  handle:respond({ [':status'] = '200' }, 'OK')
  handle:httpCall('cluster', { [':method'] = 'GET', [':path'] = '/', [':authority'] = 'host' }, nil, 1000)

  local test_suite = EnvoyMock.createTestSuite()

  -- These should pass
  test_suite.assertHeaderEquals(handle, 'x-test', 'value')
  test_suite.assertHeaderExists(handle, 'x-test')
  test_suite.assertLogContains(handle, 'info', 'test log')
  test_suite.assertResponded(handle, 200)
  test_suite.assertHttpCallMade(handle, 'cluster', 'GET', '/')

  -- These should fail
  lu.assertErrorMsgContains('Header assertion failed',
    test_suite.assertHeaderEquals, handle, 'x-test', 'wrong')
  lu.assertErrorMsgContains('does not exist',
    test_suite.assertHeaderExists, handle, 'missing')
  lu.assertErrorMsgContains('Expected log entry',
    test_suite.assertLogContains, handle, 'error', 'nonexistent')
  lu.assertErrorMsgContains('Expected response status',
    test_suite.assertResponded, handle, 404)
  lu.assertErrorMsgContains('Expected HTTP call',
    test_suite.assertHttpCallMade, handle, 'other', 'POST', '/different')
end

-- Run all tests
if arg and arg[0]:match('test_mock%.lua$') then
  os.exit(lu.LuaUnit.run())
end
