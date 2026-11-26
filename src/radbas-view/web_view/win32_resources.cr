module RadbasView
  # Requests to `ORIGIN` on WebView2 (`WebResourceRequested`): the page's
  # files and the calls made with `fetch`, see `WebView#answer`.
  class WebView
    private REASONS = {200 => "OK", 404 => "Not Found", 500 => "Internal Server Error"}

    # ICoreWebView2Deferral* of the calls `answer` deferred, by their event
    # args (referenced until `complete`)
    @deferrals = {} of Void* => Void*

    # a request to `ORIGIN`: a file is answered right away; a call is
    # deferred before `answer` hands it on, so `complete` always finds the
    # deferral, however soon the call is answered
    private def respond(args : Void*) : Nil
      request = Pointer(Void).null
      return unless Com.call(Int32, args, WebView2::RESOURCE_ARGS_GET_REQUEST, pointerof(request)) == Com::S_OK
      begin
        uri = com_string(request, WebView2::REQUEST_GET_URI)
        method = com_string(request, WebView2::REQUEST_GET_METHOD) || "GET"
        path = uri.try { |value| URI.parse(value).path } || ""
        call = WebView.ipc?(path)
        defer(args) if call
        resource = answer(path, method, args) do
          {com_string(@core, WebView2::WEBVIEW_GET_SOURCE), request_header(request, "Content-Type"), request_body(request)}
        end
      ensure
        Com.release(request)
      end
      return unless resource
      call ? complete(args, resource) : put_response(args, resource)
    end

    # keeps *args* (referenced) until `complete`
    private def defer(args : Void*) : Nil
      deferral = Pointer(Void).null
      Com.check(Com.call(Int32, args, WebView2::RESOURCE_ARGS_GET_DEFERRAL, pointerof(deferral)), "defer a call")
      Com.add_ref(args)
      @deferrals[args] = deferral
    end

    private def request_header(request : Void*, name : String) : String?
      headers = Pointer(Void).null
      return unless Com.call(Int32, request, WebView2::REQUEST_GET_HEADERS, pointerof(headers)) == Com::S_OK
      begin
        value = Pointer(UInt16).null
        result = Com.call(Int32, headers, WebView2::HEADERS_GET_HEADER, name.to_utf16.to_unsafe, pointerof(value))
        return if value.null?
        text = String.from_utf16(value)[0]
        Ole32.CoTaskMemFree(value.as(Void*))
        text if result == Com::S_OK
      ensure
        Com.release(headers)
      end
    end

    private def request_body(request : Void*) : Bytes
      stream = Pointer(Void).null
      Com.call(Int32, request, WebView2::REQUEST_GET_CONTENT, pointerof(stream))
      return Bytes.empty if stream.null?
      io = IO::Memory.new
      buffer = Bytes.new(64 * 1024)
      begin
        loop do
          count = 0_u32
          result = Com.call(Int32, stream, WebView2::STREAM_READ, buffer.to_unsafe.as(Void*), buffer.size.to_u32, pointerof(count))
          Com.check(result, "read a request body")
          break if count == 0
          io.write(buffer[0, count])
        end
      ensure
        Com.release(stream)
      end
      io.to_slice
    end

    # Answers a call `answer` or `take_call` deferred; without a *resource*
    # it only lets go of it.
    private def complete(args : Void*, resource : Resource?) : Nil
      return if complete_shared(args, resource)
      deferral = @deferrals.delete(args) || return
      begin
        put_response(args, resource) if resource
      ensure
        Com.call(Int32, deferral, WebView2::DEFERRAL_COMPLETE)
        Com.release(deferral)
        Com.release(args)
      end
    end

    private def put_response(args : Void*, resource : Resource) : Nil
      body = resource.body
      # copies the body
      stream = Shlwapi.SHCreateMemStream(body.to_unsafe, body.size.to_u32)
      raise "can't create a stream for the response" if stream.null?
      begin
        reason = (REASONS[resource.status]? || "Error").to_utf16
        # no-store: a new build must not get the old files from the cache
        fields = "Content-Type: #{resource.type}\r\nCache-Control: no-store"
        resource.headers.try &.each { |name, value| fields += "\r\n#{name}: #{value}" }
        headers = fields.to_utf16
        response = Pointer(Void).null
        Com.check(Com.call(Int32, @environment, WebView2::ENVIRONMENT_CREATE_WEB_RESOURCE_RESPONSE,
          stream, resource.status, reason.to_unsafe, headers.to_unsafe, pointerof(response)), "create a response")
        Com.call(Int32, args, WebView2::RESOURCE_ARGS_PUT_RESPONSE, response)
        Com.release(response)
      ensure
        Com.release(stream)
      end
    end

    # calls a getter `(LPWSTR*)` at *slot*, nil if it fails
    private def com_string(object : Void*, slot : Int32) : String?
      value = Pointer(UInt16).null
      result = Com.call(Int32, object, slot, pointerof(value))
      return if value.null?
      text = String.from_utf16(value)[0]
      Ole32.CoTaskMemFree(value.as(Void*))
      text if result == Com::S_OK
    end
  end
end
