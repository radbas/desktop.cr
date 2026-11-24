# Opens a real window and loads a page the way Vite builds it (`index.html` with a
# stylesheet, a module script in a subfolder that imports another one, a binary
# image, a strict Content-Security-Policy), then exercises the JS bridge: sync, async and deferred handlers, errors,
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
    out.deferred = await __call('later', 3);
    out.error = await __call('fail', null);
    out.missing = await __call('nope', null);
    out.parallel = await Promise.all([__call('slow', 10), __call('echo', 11), __call('later', 12)]);
    out.globals = [window.__debug, typeof window.__radbasView];
    const message = new Promise((resolve) => {
      window.__message = (topic, data) => resolve([topic, data]);
    });
    await __call('publish', null);
    out.message = await message;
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
    "deferred": 103,
    "error": {"error": true, "message": "nope"},
    "missing": {"error": true, "message": "handler for 'nope' not found"},
    "parallel": [20, 11, 112],
    "globals": [true, "string"],
    "message": ["tick", {"n": 1}]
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
app.handle("later", mode: :deferred) { |payload| JSON::Any.new(payload.as_i64 + 100) }
app.handle("fail") { |_payload| raise RadbasView::ApiError.new("nope") }

result = nil
app.on_start do |api|
  api.handle("publish") do |_payload|
    api.publish("tick", {n: 1})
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

checked = result.try(&.as_h.reject("env"))
puts result.to_json
if checked == EXPECTED.as_h
  puts "OK"
else
  puts "FAILED, expected #{EXPECTED.to_json}"
  exit 1
end
