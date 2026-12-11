require "base64"
require "json"
require "./api_router"
require "../web_view"

module Radbas::Desktop
  # :nodoc:
  #
  # JS bridge of one window: its page calls `__call(action, payload)` (see
  # `WebView::BRIDGE`), the handlers come from the `ApiRouter` all windows
  # share. Small calls are posted as `{id, action, payload}`
  # and answered with `__reply(id, result)`; the embedded page makes large
  # and binary ones with `fetch` or through shared buffers
  # (`WebView#on_request`), answered with the response. Either way the result
  # goes back once, whenever the handler is done (see `HandlerMode`). A
  # binary or large result of a posted call waits in a `Stash` until the
  # page gets it that way (`WebView::RESULT_ACTION`); if the page can't,
  # it goes in the reply (bytes as base64).
  #
  # `publish` calls `__message(topic, data)`. Replies to posted calls and
  # messages are collected in an `Outbox` and sent in order, one `eval` per
  # loop iteration (a batch). A `fetch` reply names the batch with the
  # messages its handler published (`X-Radbas-Batch`), the page waits for it,
  # so they arrive before the result on both ways.
  class Api
    Log = ::Log.for("api")

    # A call the page posted. *raw*: the page gets a binary or large result
    # from the `Stash` instead of in the reply.
    record Posted, id : Int64, action : String, body : Body, raw : Bool = false

    # The page aborted call *id*.
    record Cancel, id : Int64

    # Binary and large results of posted calls, until the page gets them.
    # One the page never gets (it reloaded meanwhile) is dropped after
    # `KEEP`. Thread safe.
    class Stash
      KEEP = 1.minute

      private record Entry, body : Body, since : Time::Instant

      @entries = {} of Int64 => Entry
      @next = 0_i64
      @lock = Mutex.new

      # Keeps *body*, the number to `take` it with. *now* is for specs.
      def put(body : Body, now : Time::Instant = Time.instant) : Int64
        @lock.synchronize do
          @entries.reject! { |_, entry| now - entry.since > KEEP }
          @next += 1
          @entries[@next] = Entry.new(body, now)
          @next
        end
      end

      def take(number : Int64) : Body?
        @lock.synchronize { @entries.delete(number).try(&.body) }
      end

      def size : Int32
        @lock.synchronize { @entries.size }
      end
    end

    # The threads async handlers run on, shared by every window's `Api`,
    # started on first use.
    class Workers
      @context : Fiber::ExecutionContext::Parallel?
      @lock = Mutex.new

      def initialize(@count : Int32 = 4)
      end

      def spawn(&block : ->) : Nil
        context = @lock.synchronize do
          # `run` blocks the main thread inside C, async work needs its own threads
          @context ||= Fiber::ExecutionContext::Parallel.new("api", @count)
        end
        context.spawn(&block)
      end
    end

    # Scripts for the page, from any thread. They go out together, as one
    # `eval` (see `Api.batch_script`), in the order they were pushed. Each
    # such batch has a number, counting from 1.
    class Outbox
      @scripts = [] of String
      # the open batch, or the last one taken
      @batch = 0_i64
      @closed = false
      @lock = Mutex.new

      # Adds *script* and yields, while still holding the lock, if it's the
      # first one since the last `take` (it opens a batch): the caller
      # schedules a `take` then. Does nothing after `close`, and once `close`
      # returned nobody is inside the block any more.
      def push(script : String, &) : Nil
        @lock.synchronize do
          next if @closed
          @scripts << script
          if @scripts.size == 1
            @batch += 1
            yield
          end
        end
      end

      # The batch number and everything pushed since the last `take`, in
      # order; nothing after `close`.
      def take : {Int64, Array(String)}
        @lock.synchronize do
          taken = @scripts
          @scripts = [] of String
          {@batch, taken}
        end
      end

      # The first batch that is sure to go out after now: the open one, or
      # the next.
      def mark : Int64
        @lock.synchronize { @scripts.empty? ? @batch + 1 : @batch }
      end

      # The batch a reply has to wait for, given the `mark` from when its
      # call came in: the newest one if it opened after that, otherwise 0
      # (wait for nothing). An older batch may have gone to the page before
      # a reload, the new page would never see it.
      def since(mark : Int64) : Int64
        @lock.synchronize { @batch >= mark ? @batch : 0_i64 }
      end

      def close : Nil
        @lock.synchronize do
          @closed = true
          @scripts.clear
        end
      end

      def closed? : Bool
        @lock.synchronize { @closed }
      end
    end

    @stash = Stash.new
    # the calls whose handlers haven't returned yet, by id
    @calls = {} of Int64 => Call
    @calls_lock = Mutex.new
    @outbox = Outbox.new

    # The window handlers get as `Call#window`.
    property window : Window?

    # *router*: the handlers, *workers*: where async ones run
    def initialize(@view : WebView, @router : ApiRouter = ApiRouter.new, @workers : Workers = Workers.new)
      view.on_message { |message| receive(message) }
      view.on_request { |request| take(request) }
      view.on_page_load = -> { cancel_calls }
    end

    # what a posted message has, before it's checked
    private record Fields, id : Int64?, action : String?, payload : String?, bytes : String?, raw : Bool,
      cancel : Int64?

    # The call or cancel in *message*, or why it's malformed (with the call
    # id, if there is one, to answer it). The payload stays JSON text, bytes
    # (sent as base64 in `bytes`) are decoded.
    def self.parse(message : String) : Posted | Cancel | {Int64?, String}
      fields = read_fields(message)
      return {nil, fields} if fields.is_a?(String)
      if cancel = fields.cancel
        return Cancel.new(cancel)
      end
      id = fields.id || return {nil, "no call id"}
      action = fields.action || return {id, "expected __call(action: string, payload)"}
      bytes = fields.bytes || return Posted.new(id, action, fields.payload || "null", fields.raw)
      begin
        Posted.new(id, action, Base64.decode(bytes), fields.raw)
      rescue Base64::Error
        {id, "bytes aren't base64"}
      end
    end

    # the members of the object in *message*, or why it isn't one
    private def self.read_fields(message : String) : Fields | String
      pull = JSON::PullParser.new(message)
      return "not an object" unless pull.kind.begin_object?
      id = action = payload = bytes = cancel = nil
      raw = false
      pull.read_object do |key|
        case key
        when "id"      then id = read_int?(pull)
        when "action"  then action = read_string?(pull)
        when "payload" then payload = pull.read_raw
        when "bytes"   then bytes = read_string?(pull)
        when "raw"     then raw = read_true?(pull)
        when "cancel"  then cancel = read_int?(pull)
        else                pull.skip
        end
      end
      Fields.new(id, action, payload, bytes, raw, cancel)
    rescue JSON::ParseException
      "not JSON"
    end

    # the next value if it's an integer, otherwise skipped
    private def self.read_int?(pull : JSON::PullParser) : Int64?
      return pull.read_int if pull.kind.int?
      pull.skip
    end

    # the next value if it's a string, otherwise skipped
    private def self.read_string?(pull : JSON::PullParser) : String?
      return pull.read_string if pull.kind.string?
      pull.skip
    end

    # whether the next value is `true`
    private def self.read_true?(pull : JSON::PullParser) : Bool
      return pull.read_bool if pull.kind.bool?
      pull.skip
      false
    end

    # The JS that settles posted call *id* with *reply*: an error rejects
    # (kind 3). With *stash*, a binary result and JSON from
    # `WebView::LARGE_CALL` on go there and the reply has the number to get
    # them with; otherwise bytes go as base64.
    def self.reply_script(id : Int64, reply : ApiRouter::Reply, stash : Stash? = nil) : String
      body = reply.body
      result = if reply.error
                 "#{js_json(body.as(String))}, 3"
               elsif stash && (body.is_a?(Bytes) || body.bytesize >= WebView::LARGE_CALL)
                 "#{stash.put(body)}, 2"
               elsif body.is_a?(Bytes)
                 "#{Base64.strict_encode(body).to_json}, 1"
               else
                 js_json(body)
               end
      "typeof __reply === 'function' && __reply(#{id}, #{result})"
    end

    # The JS that hands a message of call *id* (JSON text) to its
    # `onMessage`, see `js_json`.
    def self.channel_script(id : Int64, json : String) : String
      "typeof __channel === 'function' && __channel(#{id}, #{js_json(json)})"
    end

    # The JS that hands *payload* to the page's `__message`, see `js_json`.
    def self.message_script(topic : String, payload) : String
      "typeof __message === 'function' && __message(#{topic.to_json}, #{js_json(payload.to_json)})"
    end

    # The response to a call made with `fetch`. *batch*: the outbox batch
    # the page waits for before it settles the call, 0 for none.
    def self.response(reply : ApiRouter::Reply, batch : Int64) : WebView::Resource
      headers = {"X-Radbas-Batch" => batch.to_s} if batch > 0
      case body = reply.body
      in String
        WebView::Resource.new(reply.error ? 500 : 200, "application/json", body.to_slice, headers)
      in Bytes
        WebView::Resource.new(200, "application/octet-stream", body, headers)
      end
    end

    # From this size on `js_json` uses `JSON.parse`.
    JSON_PARSE_MIN = 1024

    # The JSON text *json* as JS: as a JS literal, or `JSON.parse('<json>')`
    # from `JSON_PARSE_MIN` bytes on. The web view parses a large object
    # literal as source code, which is much slower: a 6.5 MB reply took
    # 830 ms as a literal and 42 ms through `JSON.parse` (macOS). For
    # small values the literal is a bit faster (10,000 publishes: 21 / 25 ms).
    def self.js_json(json : String) : String
      return json if json.bytesize < JSON_PARSE_MIN
      String.build(json.bytesize + 14) do |io|
        io << "JSON.parse('"
        # JSON escapes control characters and `"`, a single-quoted string
        # additionally needs `\` and `'` escaped (U+2028 / U+2029 are fine
        # in string literals since ES2019). Both are ASCII, so they never
        # occur inside a UTF-8 sequence: the runs between them are copied
        # as they are.
        bytes = json.to_slice
        start = 0
        bytes.each_with_index do |byte, index|
          next unless byte === '\\' || byte === '\''
          io.write(bytes[start, index - start])
          io << '\\'
          start = index
        end
        io.write(bytes[start..])
        io << "')"
      end
    end

    # *scripts* as one script, batch *number*. Each runs on its own: one that
    # throws doesn't stop the others, its error is rethrown afterwards (so it
    # still reaches `window.onerror`). Ends by telling the page the batch is
    # done (`__batch`).
    def self.batch_script(number : Int64, scripts : Enumerable(String)) : String
      String.build do |io|
        scripts.each do |script|
          io << "try { " << script << "; } catch (e) { setTimeout(() => { throw e; }); }\n"
        end
        io << "typeof __batch === 'function' && __batch(" << number << ");\n"
      end
    end

    # Calls `__message(topic, payload)` in the page, after the replies and
    # messages sent before. Safe to call from any thread. Does nothing after
    # `close`.
    def publish(topic : String, payload) : Nil
      send(Api.message_script(topic, payload))
    end

    # Stops talking to the view, call before it's closed. Async handlers
    # still running finish, but their results are dropped, and sync ones that
    # haven't started yet don't run. The handlers still running are told
    # their call is cancelled.
    def close : Nil
      @outbox.close
      cancel_calls
    end

    def closed? : Bool
      @outbox.closed?
    end

    # How many handlers haven't returned yet, see `App#live_counts`.
    protected def pending_calls : Int32
      @calls_lock.synchronize { @calls.size }
    end

    # How many results wait for the page in the stash, see `App#live_counts`.
    protected def stashed : Int32
      @stash.size
    end

    # A new page started, the calls of the page before are cancelled: their
    # handlers can stop early, their results are dropped.
    private def cancel_calls : Nil
      @calls_lock.synchronize { @calls.each_value(&.cancel) }
    end

    # UI thread, inside the web view's callback: only parses and queues,
    # nothing may raise out of it
    private def receive(message : String) : Nil
      return if @outbox.closed?
      case parsed = Api.parse(message)
      in Posted
        process(parsed)
      in Cancel
        @calls_lock.synchronize { @calls[parsed.id]? }.try &.cancel
      in Tuple
        id, reason = parsed
        Log.error { "malformed __call: #{reason}" }
        reply(Posted.new(id, "", "null"), @router.error(reason)) if id
      end
    rescue ex
      Log.error(exception: ex) { "__call failed" } rescue nil
    end

    private def process(posted : Posted) : Nil
      schedule(posted.action, posted.body, start(posted.id)) do |reply, sync|
        reply(posted, reply)
        # already on the UI thread, no need to wait for the scheduled flush
        flush if sync
      end
    end

    # A `Call` for page id *id*, its messages go to the outbox. *gone*: see
    # `Call.new`.
    private def start(id : Int64, gone : Proc(Bool)? = nil) : Call
      call = Call.new(id, ->(json : String) { send(Api.channel_script(id, json)) }, gone, window: @window)
      @calls_lock.synchronize { @calls[id] = call }
      call
    end

    # Runs the handler of *action* where its mode says, then *deliver* with
    # its reply on the same thread, and whether that's the UI thread (sync).
    # A sync handler runs from the UI queue, outside the web view's callback:
    # it may run a modal loop (dialogs, moving the window), which isn't safe
    # in there. It doesn't run once `close` was called, the view may be gone.
    private def schedule(action : String, body : Body, call : Call, &deliver : ApiRouter::Reply, Bool ->) : Nil
      case @router.mode(action)
      in .sync?
        @view.dispatch do
          next if @outbox.closed?
          deliver.call(run(action, body, call), true)
        end
      in .async?
        @workers.spawn { deliver.call(run(action, body, call), false) }
      end
    end

    # Runs the handler of *action* for *call*, unless the page gave up on it
    # already. After it returns, the call takes no messages any more.
    private def run(action : String, body : Body, call : Call) : ApiRouter::Reply
      return @router.error("cancelled") if call.cancelled?
      @router.call(action, body, call)
    ensure
      call.done
      @calls_lock.synchronize { @calls.delete(call.id) }
    end

    # UI thread, inside the web view's callback (see `WebView#on_request`):
    # only queues, nothing may raise out of it
    private def take(request : WebView::Request) : Nil
      return if @outbox.closed?
      return fetch_result(request) if request.action == WebView::RESULT_ACTION
      mark = @outbox.mark
      call = start(request.id, -> { request.cancelled? })
      schedule(request.action, request.body, call) do |reply, sync|
        # what the handler published goes out first
        flush if sync
        response = Api.response(reply, @outbox.since(mark))
        if sync
          @view.finish(request, response)
        else
          @view.dispatch { @view.finish(request, response) unless @outbox.closed? }
        end
      end
    rescue ex
      Log.error(exception: ex) { "__call failed" } rescue nil
    end

    # answers `WebView::RESULT_ACTION` with the stashed result
    private def fetch_result(request : WebView::Request) : Nil
      body = request.body.as?(String).try(&.to_i64?).try { |number| @stash.take(number) }
      reply = body ? ApiRouter::Reply.new(body) : @router.error("result not found")
      @view.dispatch { @view.finish(request, Api.response(reply, 0)) unless @outbox.closed? }
    end

    # any thread
    private def reply(posted : Posted, reply : ApiRouter::Reply) : Nil
      send(Api.reply_script(posted.id, reply, (@stash if posted.raw)))
    end

    # any thread: queues *script*, the first one since the last flush
    # schedules one
    private def send(script : String) : Nil
      @outbox.push(script) { @view.dispatch { flush } }
    end

    # UI thread: everything queued so far, as one `eval`
    private def flush : Nil
      number, scripts = @outbox.take
      @view.eval(Api.batch_script(number, scripts)) unless scripts.empty?
    end
  end
end
