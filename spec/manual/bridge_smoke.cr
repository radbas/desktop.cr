# Opens a real window and loads a page the way Vite builds it (`index.html` with a
# stylesheet, a module script in a subfolder that imports another one, a binary
# image, a strict Content-Security-Policy), then exercises the JS bridge: sync and async handlers, errors,
# parallel calls, the init script globals and `Api#publish`. Quits on its
# own, prints the result and exits with 1 if it isn't the expected one.
#
#   crystal run spec/manual/bridge_smoke.cr
#
# Not part of `crystal spec` (needs a display). Window placement and logs go
# to the `radbas-smoke` state folder (see `AppDirs.state`).
require "base64"
require "../../src/radbas-view"

APP_JS = <<-JS
  const out = {};
  try {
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
    out.error = await __call('fail', null);
    out.missing = await __call('nope', null);
    out.parallel = await Promise.all([__call('slow', 10), __call('echo', 11), __call('slow', 12)]);
    out.globals = [window.__debug, typeof window.__radbasView];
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
    focus: document.hasFocus() };
  await __call('done', out);
  // the same quit as the close button and `win.close()`
  await __call('window', 'close');
  JS

CSP = "default-src 'none'; style-src 'self' 'unsafe-inline'; script-src 'self'; img-src 'self'"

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
    "style": "1",
    "chunk": "chunk",
    "image": 1,
    "sync": {"a": 1},
    "async": 4,
    "error": {"error": true, "message": "nope"},
    "missing": {"error": true, "message": "handler for 'nope' not found"},
    "parallel": [20, 11, 24],
    "globals": [true, "string"],
    "message": ["tick", {"n": 1}],
    "order": ["tick", "reply"],
    "burst": [true, true, 20],
    "isolated": [2, true]
  }
  JSON

# 1x1 PNG
DOT_PNG = Base64.decode("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=")

page = RadbasView::Page.new({
  "index.html"       => INDEX_HTML.to_slice,
  "assets/style.css" => "body { --smoke: 1; background: #2e3440; }".to_slice,
  "assets/app.js"    => APP_JS.to_slice,
  "assets/chunk.js"  => "export default 'chunk';".to_slice,
  "img/dot.png"      => DOT_PNG,
})
info = RadbasView::AppInfo.new("Bridge Smoke", "radbas-smoke", "de.radbas.smoke", RadbasView::VERSION)
app = RadbasView::App.new(info, page, frameless: true, color: {46_u8, 52_u8, 64_u8}, debug: true)

app.handle("echo") { |payload| payload }
app.handle("slow", mode: :async) do |payload|
  sleep 50.milliseconds
  JSON::Any.new(payload.as_i64 * 2)
end
app.handle("work", mode: :async) { |payload| payload }
app.handle("fail") { |_payload| raise RadbasView::ApiError.new("nope") }

result = nil
app.on_start do |api|
  api.handle("publish") do |_payload|
    api.publish("tick", {n: 1})
    JSON::Any.new(nil)
  end
  api.handle("burst") do |payload|
    payload.as_i.times { |i| api.publish("burst", i) }
    JSON::Any.new(nil)
  end
  api.handle("bad_publish") do |_payload|
    {"ok", "bad", "ok"}.each { |topic| api.publish(topic, nil) }
    JSON::Any.new(nil)
  end
  api.handle("done") do |payload|
    result = payload
    JSON::Any.new(nil)
  end
end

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
