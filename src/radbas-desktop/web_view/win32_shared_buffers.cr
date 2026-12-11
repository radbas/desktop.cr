require "json"

module Radbas::Desktop
  # :nodoc:
  #
  # Calls through WebView2 shared buffers (see `WebView::BRIDGE`): the body
  # and the result in memory that the page sees as an `ArrayBuffer`. 10 MB
  # take ~4 ms to the page and ~10 ms from it, against ~110 / ~170 ms with
  # `fetch` (`WebResourceRequested` copies them between the processes).
  # Needs ICoreWebView2Environment12 and ICoreWebView2_17, without them the
  # page uses `fetch`.
  class WebView
    # ICoreWebView2SharedBuffer* and its memory
    private record SharedBuffer, handle : Void*, bytes : Bytes do
      # Lets go of Crystal's side, the page's stays usable.
      def close : Nil
        Com.call(Int32, handle, WebView2::SHARED_BUFFER_CLOSE)
        Com.release(handle)
      end
    end

    # The body of *call*, which the page is putting into *buffer*
    private record Upload, call : SharedSend, source : String, buffer : SharedBuffer, since : Time::Instant

    # `Request#native` of a call made through shared buffers
    private class SharedCall
      getter id : Int64

      def initialize(@id : Int64)
      end
    end

    # An upload the page never fills (it reloaded meanwhile) is dropped
    # after this.
    private UPLOAD_KEEP = 1.minute

    # ICoreWebView2Environment12*, ICoreWebView2_17*; null without shared buffers
    @environment12 = Pointer(Void).null
    @core17 = Pointer(Void).null
    # by call id, until the page has filled them
    @uploads = {} of Int64 => Upload
    # by `Request#native`, until `complete`
    @shared_calls = {} of Void* => SharedCall

    # Sets up shared buffers, false if the runtime doesn't have them.
    private def enable_shared_buffers : Bool
      environment12 = Com.query(@environment, WebView2::IID_ENVIRONMENT12)
      core17 = Com.query(@core, WebView2::IID_WEBVIEW17)
      if environment12 && core17
        @environment12 = environment12
        @core17 = core17
        return true
      end
      environment12.try { |object| Com.release(object) }
      core17.try { |object| Com.release(object) }
      Log.info { "WebView2 runtime has no shared buffers, large calls use fetch" }
      false
    end

    # Takes *message* if it's one of the shared buffer messages, true then.
    private def receive_shared(message : String, source : String) : Bool
      parsed = WebView.parse_shared(message) || return false
      if !trusted?(source)
        Log.warn { "ignoring a message from #{source}" }
      elsif parsed.is_a?(SharedSend)
        send_call(parsed, source)
      else
        fill_call(parsed.id)
      end
      true
    end

    # Takes *call* right away if it has no body, otherwise hands the page a
    # buffer for it.
    private def send_call(call : SharedSend, source : String) : Nil
      return take_shared(call, Bytes.empty, source) if call.size == 0
      return reply_shared(call.id, Resource.text(413, "too large for one call")) if call.size > Int32::MAX
      drop_stale_uploads
      buffer = create_shared_buffer(call.size.to_i32)
      begin
        post_shared_buffer(buffer, {upload: call.id}.to_json)
      rescue ex
        buffer.close
        raise ex
      end
      @uploads[call.id] = Upload.new(call, source, buffer, Time.instant)
    rescue ex
      Log.error(exception: ex) { "can't take '#{call.action}'" } rescue nil
      reply_shared(call.id, Resource.text(500, "internal error"))
    end

    # The page has put the body of call *id* into its buffer.
    private def fill_call(id : Int64) : Nil
      upload = @uploads.delete(id) || return
      body = begin
        upload.buffer.bytes.dup
      ensure
        upload.buffer.close
      end
      take_shared(upload.call, body, upload.source)
    end

    private def take_shared(call : SharedSend, body : Bytes, source : String) : Nil
      shared_call = SharedCall.new(call.id)
      native = shared_call.as(Void*)
      @shared_calls[native] = shared_call
      response = take_call(call.id, call.action, call.binary ? body : String.new(body), source, native)
      return unless response
      @shared_calls.delete(native)
      reply_shared(call.id, response)
    end

    # Answers a call made through shared buffers, see `complete`. True if
    # *native* is one.
    private def complete_shared(native : Void*, resource : Resource?) : Bool
      call = @shared_calls.delete(native) || return false
      reply_shared(call.id, resource) if resource
      true
    end

    # Hands *resource* to the page as the result of call *id*, in a buffer
    # the page keeps.
    private def reply_shared(id : Int64, resource : Resource) : Nil
      body = resource.body
      buffer = create_shared_buffer(body.size)
      begin
        body.copy_to(buffer.bytes)
        data = {result: id, status: resource.status, type: resource.type, size: body.size, headers: resource.headers}
        post_shared_buffer(buffer, data.to_json)
      ensure
        buffer.close
      end
    rescue ex
      Log.error(exception: ex) { "can't answer call #{id}" } rescue nil
    end

    # Shared memory of *size* bytes, at least one (WebView2 has no empty
    # buffers).
    private def create_shared_buffer(size : Int32) : SharedBuffer
      size = Math.max(size, 1)
      handle = Pointer(Void).null
      Com.check(Com.call(Int32, @environment12, WebView2::ENVIRONMENT12_CREATE_SHARED_BUFFER, size.to_u64,
        pointerof(handle)), "create a shared buffer of #{size} bytes")
      memory = Pointer(UInt8).null
      result = Com.call(Int32, handle, WebView2::SHARED_BUFFER_GET_BUFFER, pointerof(memory))
      if result < 0
        Com.release(handle)
        Com.check(result, "map a shared buffer")
      end
      SharedBuffer.new(handle, memory.to_slice(size))
    end

    # Hands *buffer* to the page (`sharedbufferreceived`), with *data* (JSON)
    # as its `additionalData`.
    private def post_shared_buffer(buffer : SharedBuffer, data : String) : Nil
      Com.check(Com.call(Int32, @core17, WebView2::WEBVIEW17_POST_SHARED_BUFFER_TO_SCRIPT, buffer.handle,
        WebView2::SHARED_BUFFER_ACCESS_READ_WRITE, data.to_utf16.to_unsafe), "post a shared buffer")
    end

    private def drop_stale_uploads : Nil
      now = Time.instant
      @uploads.reject! do |_, upload|
        stale = now - upload.since > UPLOAD_KEEP
        upload.buffer.close if stale
        stale
      end
    end

    # `destroy`: lets go of the uploads and the interfaces, after
    # `drop_requests`.
    private def drop_shared_buffers : Nil
      @uploads.each_value(&.buffer.close)
      @uploads.clear
      {@environment12, @core17}.each { |object| Com.release(object) unless object.null? }
      @environment12 = @core17 = Pointer(Void).null
    end
  end
end
