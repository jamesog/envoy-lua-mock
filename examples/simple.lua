function envoy_on_request(request_handle)
  local headers = request_handle:headers()
  local dynamicMetadata = request_handle:streamInfo():dynamicMetadata()

  if headers:get("x-foo") then
    dynamicMetadata:set("some.filter", "foo", "bar")
  end
end
