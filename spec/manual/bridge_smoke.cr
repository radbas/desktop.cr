# Opens a real window and loads a page the way Vite builds it (`index.html` with a
# stylesheet, a module script in a subfolder that imports another one, a binary
# image, a strict Content-Security-Policy), then exercises the JS bridge: sync and async handlers, errors,
# parallel calls, typed handlers, bytes both ways, large calls, the init script
# globals and `Api#publish`. Quits on its own, prints the result and exits with
# 1 if it isn't the expected one.
#
#   crystal run spec/manual/bridge_smoke.cr
#   crystal run spec/manual/bridge_smoke.cr -- --post
#
# `--post` serves the page over HTTP instead and loads it from there
# (`RADBAS_DESKTOP_DEV_URL`, like the dev server): calls are all posted then,
# bytes as base64.
#
# Not part of `crystal spec` (needs a display). Window placement and logs go
# to the `radbas-smoke` state folder (see `AppDirs.state`).
require "base64"
require "http/server"
require "../../src/radbas-desktop"

APP_JS = <<-JS
  // a reload cancels the calls of the page before, posted and large ones
  // (fetch / shared buffers): this page starts two that wait for it, the
  // next one checks they saw it
  if (sessionStorage.getItem('smoke-reloaded') === null) {
    sessionStorage.setItem('smoke-reloaded', '1');
    __call('wait_cancel', null).catch(() => {});
    __call('wait_cancel', 'x'.repeat(100000)).catch(() => {});
    setTimeout(() => location.reload(), 200);
    await new Promise(() => {});
  }
  const out = {};
  try {
    out.reload = await __call('saw_cancel', 2);
    out.style = getComputedStyle(document.body).getPropertyValue('--smoke').trim();
    out.chunk = (await import('./chunk.js')).default;
    out.image = await new Promise((resolve) => {
      const img = new Image();
      img.onload = () => resolve(img.naturalWidth);
      img.onerror = () => resolve('failed');
      img.src = '../img/dot.png';
    });
    out.sync = await __call('echo', { a: 1 });
    out.async = await __call('slow', 2);
    // a handler's error rejects, posted and large (fetch / shared buffers);
    // a result that only looks like one resolves
    const failed = call => call.then(result => ({ resolved: result }), error => error);
    out.error = [
      await failed(__call('fail', null)),
      await failed(__call('fail', 'x'.repeat(100000))),
      await failed(__call('echo', { error: true, message: 'mine' })),
    ];
    out.missing = await failed(__call('nope', null));
    out.parallel = await Promise.all([__call('slow', 10), __call('echo', 11), __call('slow', 12)]);
    out.globals = [window.__debug, typeof window.__radbasDesktop];
    const message = new Promise((resolve) => {
      window.__message = (topic, data) => resolve([topic, data]);
    });
    await __call('publish', null);
    out.message = await message;

    // a handler's publish arrives before its reply
    const order = [];
    window.__message = topic => order.push(topic);
    await __call('publish', null);
    order.push('reply');
    out.order = order;

    // bytes both ways, empty ones too: the embedded page fetches them (on
    // Windows: shared buffers), a posted call's binary result is fetched from
    // the stash; the dev server's page sends them as base64
    const sent = new Uint8Array([1, 2, 3, 250]);
    out.bytes = [
      Array.from(new Uint8Array(await __call('bytes_echo', sent))),
      Array.from(new Uint8Array(await __call('bytes_echo', sent.subarray(1, 3)))),
      Array.from(new Uint8Array(await __call('bytes_of', 3))),
      Array.from(new Uint8Array(await __call('bytes_echo', new Uint8Array(0)))),
      Array.from(new Uint8Array(await __call('bytes_of', 0))),
    ];
    out.typed = [await __call('greet', 'you'), (await failed(__call('greet', 5))).error, (await failed(__call('bytes_echo', 'x'))).error];

    // a large call (fetch in the embedded page): its publishes still arrive first
    const large = [];
    window.__message = topic => large.push(topic);
    large.push(await __call('publish_size', 'x'.repeat(100000)));
    out.large = large;

    // a call's messages (Call#emit) come before its result, small (posted)
    // and large (fetch in the embedded page)
    const messages = [];
    messages.push(await __call('count_up', 3, { onMessage: n => messages.push(n) }));
    messages.push(await __call('count_text', 'x'.repeat(100000), { onMessage: n => messages.push(n) }));
    out.channel = messages;

    // abort: before the call, and while the handler runs (it sees it)
    const early = new AbortController();
    early.abort();
    const abort = [];
    await __call('echo', 1, { signal: early.signal }).catch(e => abort.push(e.name));
    const later = new AbortController();
    const waiting = __call('wait_cancel', null, { signal: later.signal });
    setTimeout(() => later.abort(), 50);
    await waiting.catch(e => abort.push(e.name));
    abort.push(await __call('saw_cancel', 3));
    out.abort = abort;

    // bursts: parallel calls, many publishes from one handler
    let count = 0;
    window.__message = () => { count++; };
    const echoes = await Promise.all(Array.from({ length: 100 }, (_, i) => __call('echo', i)));
    const works = await Promise.all(Array.from({ length: 100 }, (_, i) => __call('work', i)));
    await __call('burst', 20);
    out.burst = [echoes.every((v, i) => v === i), works.every((v, i) => v === i), count];

    // a subscriber that throws doesn't stop the rest of the batch, its error is reported
    count = 0;
    const thrown = new Promise((resolve) => {
      window.addEventListener('error', (e) => {
        e.preventDefault();
        resolve(e.message.includes('subscriber'));
      }, { once: true });
    });
    window.__message = (topic) => {
      if (topic === 'bad') {
        throw new Error('subscriber');
      }
      count++;
    };
    await __call('bad_publish', null);
    out.isolated = [count, await thrown];

    // printed, not checked
    let start = performance.now();
    for (let i = 0; i < 1000; i++) {
      await __call('echo', i);
    }
    const sequential = performance.now() - start;
    start = performance.now();
    await Promise.all(Array.from({ length: 1000 }, (_, i) => __call('work', i)));
    const parallel = performance.now() - start;
    start = performance.now();
    count = 0;
    const all = new Promise((resolve) => {
      window.__message = () => {
        if (++count === 10000) {
          resolve();
        }
      };
    });
    await __call('burst', 10000);
    await all;
    const publish = performance.now() - start;
    out.timing = { sequential1000Sync: Math.round(sequential), parallel1000Async: Math.round(parallel),
      publish10000: Math.round(publish) };
  }
  catch (err) {
    out.exception = String(err);
  }
  let storage;
  try {
    localStorage.setItem('smoke', '1');
    storage = localStorage.getItem('smoke') === '1';
  }
  catch (err) {
    storage = String(err);
  }
  // WebKit hides the details of uncaught errors from opaque origins
  const uncaught = await new Promise((resolve) => {
    window.addEventListener('error', e => resolve(e.message), { once: true });
    setTimeout(() => { throw new Error('boom'); });
  });
  // differs per platform and backend, printed but not checked
  out.env = { url: location.href, origin: location.origin, secure: window.isSecureContext, storage, uncaught,
    focus: document.hasFocus(), fetch: window.__radbasIpc };
  await __call('done', out);
  // the same quit as the close button and `win.close()`
  await __call('window', 'close');
  JS

CSP = "default-src 'none'; style-src 'self' 'unsafe-inline'; script-src 'self'; img-src 'self'; connect-src 'self'"

INDEX_HTML = <<-HTML
  <!doctype html>
  <html>
  <head>
    <meta charset="UTF-8">
    <meta http-equiv="Content-Security-Policy" content="#{CSP}">
    <link rel="stylesheet" crossorigin href="/assets/style.css">
    <script type="module" crossorigin src="/assets/app.js"></script>
  </head>
  <body></body>
  </html>
  HTML

EXPECTED = JSON.parse(<<-JSON)
  {
    "reload": true,
    "style": "1",
    "chunk": "chunk",
    "image": 1,
    "sync": {"a": 1},
    "async": 4,
    "error": [
      {"error": true, "message": "nope"},
      {"error": true, "message": "nope"},
      {"resolved": {"error": true, "message": "mine"}}
    ],
    "missing": {"error": true, "message": "handler for 'nope' not found"},
    "parallel": [20, 11, 24],
    "globals": [true, "string"],
    "message": ["tick", {"n": 1}],
    "order": ["tick", "reply"],
    "bytes": [[1, 2, 3, 250], [2, 3], [0, 1, 2], [], []],
    "typed": ["hi you", true, true],
    "large": ["tick", 100000],
    "channel": [0, 1, 2, "done", 100000, "done"],
    "abort": ["AbortError", "AbortError", true],
    "burst": [true, true, 20],
    "isolated": [2, true]
  }
  JSON

# 1x1 PNG
DOT_PNG = Base64.decode("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=")

page = Radbas::Desktop::Page.new({
  "index.html"       => INDEX_HTML.to_slice,
  "assets/style.css" => "body { --smoke: 1; background: #2e3440; }".to_slice,
  "assets/app.js"    => APP_JS.to_slice,
  "assets/chunk.js"  => "export default 'chunk';".to_slice,
  "img/dot.png"      => DOT_PNG,
})

if ARGV.includes?("--post")
  server = HTTP::Server.new do |context|
    resource = Radbas::Desktop::WebView.resource(page.files, context.request.path)
    context.response.status_code = resource.status
    context.response.content_type = resource.type
    context.response.write(resource.body)
  end
  address = server.bind_tcp("127.0.0.1", 0)
  # `app.run` blocks the main thread, the server needs its own
  Fiber::ExecutionContext::Parallel.new("page server", 1).spawn { server.listen }
  ENV[Radbas::Desktop::DEV_URL] = "http://#{address}/index.html"
end
info = Radbas::Desktop::AppInfo.new("Bridge Smoke", "radbas-smoke", "de.radbas.smoke", Radbas::Desktop::VERSION)
app = Radbas::Desktop::App.new(info, page, frameless: true, color: {46_u8, 52_u8, 64_u8}, debug: true)

app.handle("echo", JSON::Any) { |payload| payload }
app.handle("slow", Int64, mode: :async) do |number|
  sleep 50.milliseconds
  number * 2
end
app.handle("work", JSON::Any, mode: :async) { |payload| payload }
app.handle("fail", JSON::Any) { raise Radbas::Desktop::ApiError.new("nope") }
app.handle("greet", String) { |name| "hi #{name}" }
app.handle("bytes_echo", Bytes) { |bytes| bytes }
app.handle("bytes_of", Int32, mode: :async) { |size| Bytes.new(size, &.to_u8) }
app.handle("count_up", Int32, mode: :async) do |count, call|
  count.times { |i| call.emit(i) }
  "done"
end
app.handle("count_text", String) do |text, call|
  call.emit(text.size)
  "done"
end
# how many `wait_cancel` handlers saw that their call was cancelled
cancelled = Atomic(Int32).new(0)
app.handle("wait_cancel", JSON::Any, mode: :async) do |_payload, call|
  deadline = Time.instant + 5.seconds
  until call.cancelled? || Time.instant > deadline
    sleep 10.milliseconds
  end
  cancelled.add(1) if call.cancelled?
end
# waits (up to 5 s) until *count* `wait_cancel` handlers saw it, true then
app.handle("saw_cancel", Int32, mode: :async) do |count|
  deadline = Time.instant + 5.seconds
  until cancelled.get >= count || Time.instant > deadline
    sleep 10.milliseconds
  end
  cancelled.get >= count
end

result = nil
app.handle("publish", Nil) { |_, call| call.window.publish("tick", {n: 1}) }
app.handle("publish_size", String, mode: :async) do |text, call|
  call.window.publish("tick", nil)
  text.size
end
app.handle("burst", Int32) { |count, call| count.times { |i| call.window.publish("burst", i) } }
app.handle("bad_publish", Nil) { |_, call| {"ok", "bad", "ok"}.each { |topic| call.window.publish(topic, nil) } }
app.handle("done", JSON::Any) { |payload| result = payload; nil }

# in case the page never gets to call `done`
Fiber::ExecutionContext::Isolated.new("watchdog") do
  sleep 20.seconds
  STDERR.puts "FAILED, no result after 20 s"
  exit 1
end

app.run

checked = result.try(&.as_h.reject("env", "timing"))
puts result.to_json
if checked == EXPECTED.as_h
  puts "OK"
else
  puts "FAILED, expected #{EXPECTED.to_json}"
  exit 1
end
