-- Envoy Lua API Mock Library

local EnvoyMock = {}

-- Utility functions for API compliance
local function normalize_header_name(name)
  if type(name) ~= "string" then
    error("Header name must be a string")
  end
  return string.lower(name)
end

local function is_readonly_header(name)
  local readonly = { ":method", ":path", ":scheme", ":authority", ":status" }
  local normalized = normalize_header_name(name)
  for _, readonly_header in ipairs(readonly) do
    if normalized == readonly_header then
      return true
    end
  end
  return false
end

local function validate_header_modification_context(context)
  -- Headers can only be modified in certain contexts
  -- This mimics Envoy's internal validation
  return context == "modifiable"
end

-- Buffer object implementation
local BufferWrapper = {}
BufferWrapper.__index = BufferWrapper

function BufferWrapper.new(data, headers)
  local self = {
    _data = data or "",
    _headers = headers,
    _version = 1 -- Track modifications for validation
  }
  setmetatable(self, BufferWrapper)
  return self
end

function BufferWrapper:length()
  return #self._data
end

function BufferWrapper:getBytes(index, length)
  if type(index) ~= "number" or type(length) ~= "number" then
    error("getBytes requires numeric index and length parameters")
  end

  if index < 0 or length < 0 then
    error("getBytes index and length must be non-negative")
  end

  if index + length > #self._data then
    error("getBytes index + length exceeds buffer size")
  end

  -- Lua strings are 1-indexed, but Envoy uses 0-indexed
  return string.sub(self._data, index + 1, index + length)
end

function BufferWrapper:setBytes(data)
  if type(data) ~= "string" then
    error("setBytes requires string data")
  end

  self._data = data
  self._version = self._version + 1

  -- Update Content-Length header if present and context allows
  if self._headers and validate_header_modification_context(self._headers._context) then
    self._headers:replace("content-length", tostring(#data))
  end

  return self._version
end

-- Header object implementation
local HeaderWrapper = {}
HeaderWrapper.__index = HeaderWrapper

function HeaderWrapper.new(initial_headers, context)
  local self = {
    _headers = {},
    _context = context or "modifiable",
    _modification_log = {}
  }

  -- Initialize headers with proper normalization
  if initial_headers then
    for key, value in pairs(initial_headers) do
      local normalized_key = normalize_header_name(key)
      if type(value) == "table" then
        -- Handle multiple values
        self._headers[normalized_key] = table.concat(value, ",")
      else
        self._headers[normalized_key] = tostring(value)
      end
    end
  end

  setmetatable(self, HeaderWrapper)
  return self
end

function HeaderWrapper:get(key)
  if type(key) ~= "string" then
    error("Header key must be a string")
  end
  local normalized = normalize_header_name(key)
  return self._headers[normalized]
end

function HeaderWrapper:getAtIndex(key, index)
  if type(key) ~= "string" or type(index) ~= "number" then
    error("getAtIndex requires string key and numeric index")
  end

  local value = self:get(key)
  if not value then return nil end

  -- Split comma-separated values (Envoy behavior for multiple headers)
  local values = {}
  for v in string.gmatch(value, "([^,]+)") do
    table.insert(values, string.match(v, "^%s*(.-)%s*$")) -- trim whitespace
  end

  return values[index + 1]
end

function HeaderWrapper:add(key, value)
  if type(key) ~= "string" then
    error("Header key must be a string")
  end
  if value == nil then
    error("Header value cannot be nil")
  end

  if not validate_header_modification_context(self._context) then
    error("Cannot modify headers in current context")
  end

  local normalized = normalize_header_name(key)
  value = tostring(value)

  table.insert(self._modification_log, { action = "add", key = key, value = value })

  if self._headers[normalized] then
    -- Append to existing header (comma-separated)
    self._headers[normalized] = self._headers[normalized] .. "," .. value
  else
    self._headers[normalized] = value
  end
end

function HeaderWrapper:remove(key)
  if type(key) ~= "string" then
    error("Header key must be a string")
  end

  if not validate_header_modification_context(self._context) then
    error("Cannot modify headers in current context")
  end

  if is_readonly_header(key) then
    error("Cannot remove readonly header: " .. key)
  end

  local normalized = normalize_header_name(key)
  table.insert(self._modification_log, { action = "remove", key = key })
  self._headers[normalized] = nil
end

function HeaderWrapper:replace(key, value)
  if type(key) ~= "string" then
    error("Header key must be a string")
  end
  if value == nil then
    error("Header value cannot be nil")
  end

  if not validate_header_modification_context(self._context) then
    error("Cannot modify headers in current context")
  end

  local normalized = normalize_header_name(key)
  value = tostring(value)

  table.insert(self._modification_log, { action = "replace", key = key, value = value })
  self._headers[normalized] = value
end

function HeaderWrapper:__pairs()
  return pairs(self._headers)
end

-- Dynamic Metadata implementation
local DynamicMetadata = {}
DynamicMetadata.__index = DynamicMetadata

function DynamicMetadata.new()
  local self = {
    _data = {}
  }
  setmetatable(self, DynamicMetadata)
  return self
end

function DynamicMetadata:set(filter_name, key, value)
  if type(filter_name) ~= "string" or type(key) ~= "string" then
    error("Filter name and key must be strings")
  end

  if not self._data[filter_name] then
    self._data[filter_name] = {}
  end

  self._data[filter_name][key] = value
end

function DynamicMetadata:get(filter_name)
  if type(filter_name) ~= "string" then
    error("Filter name must be a string")
  end

  return self._data[filter_name] or {}
end

function DynamicMetadata:__pairs()
  return pairs(self._data)
end

-- Filter State implementation
local FilterState = {}
FilterState.__index = FilterState

function FilterState.new()
  local self = {
    _data = {}
  }
  setmetatable(self, FilterState)
  return self
end

function FilterState:get(key)
  return self._data[key]
end

function FilterState:set(key, value)
  self._data[key] = value
end

-- SSL Connection Info implementation
local SslConnectionInfo = {}
SslConnectionInfo.__index = SslConnectionInfo

function SslConnectionInfo.new(config)
  local self = {
    _subject_local_certificate = config and config.subject_local_certificate or "",
    _subject_peer_certificate = config and config.subject_peer_certificate or "",
    _uri_san_local_certificate = config and config.uri_san_local_certificate or {},
    _uri_san_peer_certificate = config and config.uri_san_peer_certificate or {},
    _dns_san_local_certificate = config and config.dns_san_local_certificate or {},
    _dns_san_peer_certificate = config and config.dns_san_peer_certificate or {},
    _serial_number_peer_certificate = config and config.serial_number_peer_certificate or "",
    _issuer_peer_certificate = config and config.issuer_peer_certificate or "",
    _tls_version = config and config.tls_version or "TLSv1.3",
    _ciphersuite_string = config and config.ciphersuite_string or "TLS_AES_256_GCM_SHA384"
  }
  setmetatable(self, SslConnectionInfo)
  return self
end

function SslConnectionInfo:subjectLocalCertificate()
  return self._subject_local_certificate
end

function SslConnectionInfo:subjectPeerCertificate()
  return self._subject_peer_certificate
end

function SslConnectionInfo:uriSanLocalCertificate()
  return self._uri_san_local_certificate
end

function SslConnectionInfo:uriSanPeerCertificate()
  return self._uri_san_peer_certificate
end

function SslConnectionInfo:dnsSanLocalCertificate()
  return self._dns_san_local_certificate
end

function SslConnectionInfo:dnsSanPeerCertificate()
  return self._dns_san_peer_certificate
end

function SslConnectionInfo:serialNumberPeerCertificate()
  return self._serial_number_peer_certificate
end

function SslConnectionInfo:issuerPeerCertificate()
  return self._issuer_peer_certificate
end

function SslConnectionInfo:tlsVersion()
  return self._tls_version
end

function SslConnectionInfo:ciphersuiteString()
  return self._ciphersuite_string
end

-- Connection implementation
local Connection = {}
Connection.__index = Connection

function Connection.new(config)
  local self = {
    _id = config and config.id or 12345,
    _remote_address = config and config.remote_address or "127.0.0.1:54321",
    _local_address = config and config.local_address or "127.0.0.1:8080",
    _ssl_connection = config and config.ssl_connection and SslConnectionInfo.new(config.ssl_connection) or nil
  }
  setmetatable(self, Connection)
  return self
end

function Connection:id()
  return self._id
end

function Connection:remoteAddress()
  return self._remote_address
end

function Connection:localAddress()
  return self._local_address
end

function Connection:ssl()
  return self._ssl_connection
end

-- Stream Info implementation
local StreamInfo = {}
StreamInfo.__index = StreamInfo

function StreamInfo.new(config)
  local self = {
    _protocol = config and config.protocol or "HTTP/2",
    _response_code = config and config.response_code,
    _response_code_details = config and config.response_code_details or "",
    _connection_id = config and config.connection_id or 12345,
    _requested_server_name = config and config.requested_server_name or "",
    _route_name = config and config.route_name or "default",
    _virtual_cluster_name = config and config.virtual_cluster_name or "",
    _downstream_local_address = config and config.downstream_local_address or "127.0.0.1:8080",
    _downstream_direct_local_address = config and config.downstream_direct_local_address or "127.0.0.1:8080",
    _downstream_remote_address = config and config.downstream_remote_address or "127.0.0.1:54321",
    _downstream_direct_remote_address = config and config.downstream_direct_remote_address or "127.0.0.1:54321",
    _dynamic_metadata = DynamicMetadata.new(),
    _filter_state = FilterState.new(),
    _ssl_connection = config and config.ssl_connection and SslConnectionInfo.new(config.ssl_connection) or nil,
    _connection = Connection.new(config and config.connection)
  }
  setmetatable(self, StreamInfo)
  return self
end

function StreamInfo:protocol()
  return self._protocol
end

function StreamInfo:responseCode()
  return self._response_code
end

function StreamInfo:responseCodeDetails()
  return self._response_code_details
end

function StreamInfo:connectionId()
  return self._connection_id
end

function StreamInfo:requestedServerName()
  return self._requested_server_name
end

function StreamInfo:routeName()
  return self._route_name
end

function StreamInfo:virtualClusterName()
  return self._virtual_cluster_name
end

function StreamInfo:downstreamLocalAddress()
  return self._downstream_local_address
end

function StreamInfo:downstreamDirectLocalAddress()
  return self._downstream_direct_local_address
end

function StreamInfo:downstreamRemoteAddress()
  return self._downstream_remote_address
end

function StreamInfo:downstreamDirectRemoteAddress()
  return self._downstream_direct_remote_address
end

function StreamInfo:dynamicMetadata()
  return self._dynamic_metadata
end

function StreamInfo:filterState()
  return self._filter_state
end

function StreamInfo:downstreamSslConnection()
  return self._ssl_connection
end

function StreamInfo:dynamicTypedMetadata(filter_name)
  -- Return typed metadata for specific filter
  local metadata = self._dynamic_metadata:get(filter_name)
  return next(metadata) and metadata or nil
end

-- Stream Handle implementation
local StreamHandle = {}
StreamHandle.__index = StreamHandle

function StreamHandle.new(config)
  config = config or {}

  local self = {
    _headers = HeaderWrapper.new(config.headers),
    _body = BufferWrapper.new(config.body, nil),
    _trailers = config.trailers and HeaderWrapper.new(config.trailers) or nil,
    _stream_info = StreamInfo.new(config.stream_info),
    _metadata = config.metadata or {},
    _log_entries = {},
    _responded = false,
    _response = nil,
    _body_consumed = false,
    _body_chunks = config.body_chunks or {},
    _current_chunk_index = 0,
    _chunks_consumed = false,
    _http_calls = {},
    _header_context = "modifiable"
  }

  -- Link buffer to headers for content-length updates
  self._body._headers = self._headers

  setmetatable(self, StreamHandle)
  return self
end

function StreamHandle:headers()
  return self._headers
end

function StreamHandle:body(always_wrap_body)
  if self._body_consumed then
    error("Cannot call body() after body has been streamed")
  end

  self._body_consumed = true
  self._header_context = "non-modifiable"   -- Headers become non-modifiable after body access
  self._headers._context = "non-modifiable" -- Update headers context

  if always_wrap_body == true or #self._body._data > 0 then
    return self._body
  else
    return self._body
  end
end

function StreamHandle:bodyChunks()
  if self._body_consumed then
    error("Cannot call bodyChunks() after body() has been called")
  end

  self._body_consumed = true
  self._header_context = "non-modifiable"
  self._headers._context = "non-modifiable"

  -- Return iterator function
  return function()
    self._current_chunk_index = self._current_chunk_index + 1
    local chunk_data = self._body_chunks[self._current_chunk_index]
    if chunk_data then
      return BufferWrapper.new(chunk_data)
    else
      -- All chunks consumed, trailers are now available
      self._chunks_consumed = true
      return nil
    end
  end
end

function StreamHandle:trailers()
  if not self._body_consumed then
    error("Must call body() or bodyChunks() before accessing trailers")
  end
  return self._trailers
end

function StreamHandle:streamInfo()
  return self._stream_info
end

function StreamHandle:metadata()
  return {
    get = function(_, key)
      return self._metadata[key]
    end
  }
end

function StreamHandle:connection()
  return self._stream_info._connection
end

function StreamHandle:respond(headers, body)
  if self._responded then
    error("Response has already been sent")
  end

  if self._body_consumed then
    error("Cannot respond after body has been accessed")
  end

  if type(headers) ~= "table" then
    error("Response headers must be a table")
  end

  if not headers[":status"] then
    error("Response must include :status header")
  end

  self._response = {
    headers = headers,
    body = body
  }
  self._responded = true

  table.insert(self._log_entries, {
    action = "respond",
    headers = headers,
    body = body
  })
end

function StreamHandle:httpCall(cluster, headers, body, timeout_ms_or_options, asynchronous)
  local call_options = {}

  -- Handle both function signatures
  if type(timeout_ms_or_options) == "table" then
    call_options = timeout_ms_or_options
  else
    call_options.timeout_ms = timeout_ms_or_options
    call_options.asynchronous = asynchronous
  end

  if type(cluster) ~= "string" then
    error("Cluster must be a string")
  end

  if type(headers) ~= "table" then
    error("Headers must be a table")
  end

  -- Validate required headers
  if not headers[":method"] or not headers[":path"] or not headers[":authority"] then
    error("httpCall requires :method, :path, and :authority headers")
  end

  -- Validate timeout is provided (Envoy requires this)
  if not call_options.timeout_ms then
    error("httpCall timeout_ms is required")
  end

  if type(call_options.timeout_ms) ~= "number" or call_options.timeout_ms <= 0 then
    error("httpCall timeout_ms must be a positive number")
  end

  local call_record = {
    cluster = cluster,
    headers = headers,
    body = body,
    options = call_options,
    timestamp = os.time()
  }

  table.insert(self._http_calls, call_record)

  -- Check for configured mock responses (support more sophisticated matching)
  local mock_responses = self._mock_http_responses
  local mock_response = nil

  if mock_responses then
    local key = cluster .. ":" .. headers[":method"] .. ":" .. headers[":path"]
    mock_response = mock_responses[key] or mock_responses[cluster]
  end

  if mock_response then
    if type(mock_response) == "function" then
      return mock_response(cluster, headers, body, call_options)
    else
      return mock_response.headers or { [":status"] = "200" },
          mock_response.body or '{"status": "ok"}'
    end
  else
    -- Default mock response
    return { [":status"] = "200", ["content-type"] = "application/json" }, '{"status": "ok"}'
  end
end

-- Logging methods
function StreamHandle:logTrace(message)
  self:_log("trace", message)
end

function StreamHandle:logDebug(message)
  self:_log("debug", message)
end

function StreamHandle:logInfo(message)
  self:_log("info", message)
end

function StreamHandle:logWarn(message)
  self:_log("warn", message)
end

function StreamHandle:logErr(message)
  self:_log("error", message)
end

function StreamHandle:logCritical(message)
  self:_log("critical", message)
end

function StreamHandle:_log(level, message)
  if type(message) ~= "string" then
    error("Log message must be a string")
  end

  table.insert(self._log_entries, {
    level = level,
    message = message,
    timestamp = os.time()
  })
end

-- Mock library interface
function EnvoyMock.createRequestHandle(config)
  return StreamHandle.new(config)
end

function EnvoyMock.createResponseHandle(config)
  local handle = StreamHandle.new(config)
  -- Response handles have different default metadata
  handle._stream_info._response_code = config and config.response_code or 200
  return handle
end

-- Test utilities
function EnvoyMock.createTestSuite()
  local TestSuite = {}

  function TestSuite.assertHeaderEquals(handle, key, expected_value)
    local actual = handle:headers():get(key)
    if actual ~= expected_value then
      error(string.format("Header assertion failed: expected '%s' = '%s', got '%s'",
        key, tostring(expected_value), tostring(actual)))
    end
  end

  function TestSuite.assertHeaderExists(handle, key)
    local value = handle:headers():get(key)
    if value == nil then
      error(string.format("Header '%s' does not exist", key))
    end
  end

  function TestSuite.assertHttpCallMade(handle, cluster, method, path)
    for _, call in ipairs(handle._http_calls) do
      if call.cluster == cluster and
          call.headers[":method"] == method and
          call.headers[":path"] == path then
        return true
      end
    end
    error(string.format("Expected HTTP call to %s %s %s was not made", cluster, method, path))
  end

  function TestSuite.assertLogContains(handle, level, pattern)
    for _, entry in ipairs(handle._log_entries) do
      if entry.level == level and string.find(entry.message, pattern) then
        return true
      end
    end
    error(string.format("Expected log entry with level '%s' containing '%s' not found", level, pattern))
  end

  function TestSuite.assertResponded(handle, expected_status)
    if not handle._responded then
      error("Expected response but none was sent")
    end

    if expected_status and handle._response.headers[":status"] ~= tostring(expected_status) then
      error(string.format("Expected response status %s, got %s",
        expected_status, handle._response.headers[":status"]))
    end
  end

  return TestSuite
end

-- Version info
EnvoyMock.VERSION = "1.34.0-mock"
EnvoyMock.API_VERSION = "v3"

return EnvoyMock
