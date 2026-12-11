# Opens and closes a window again and again and checks that nothing stays
# behind: each time, its page makes posted, large (fetch / shared buffers),
# stashed, failed and aborted calls, reloads while two calls still wait, and
# reports what its window holds on to once they're done (`App#live_counts`).
# At the end the main window holds what it held before, and once the app quit
# no web view is tracked any more. Quits on its own, prints the result and
# exits with 1 if it isn't the expected one.
#
#   crystal run spec/manual/leak_smoke.cr
#
# Not part of `crystal spec` (needs a display). Window placements and logs go
# to the `radbas-leak-smoke` state folder (see `AppDirs.state`).
require "../../src/radbas-desktop"

ROUNDS = 20

APP_JS = <<-JS
  const ROUNDS = #{ROUNDS};
  const label = window.__radbasWindow;
  // resolves once `check` is true, checked every 20 ms for 10 s
  const until = check => new Promise((resolve, reject) => {
    const deadline = Date.now() + 10000;
    const poll = () => check() ? resolve() : Date.now() > deadline ? reject(new Error('timed out')) : setTimeout(poll, 20);
    poll();
  });
  // the counts once `settled` says so, or the last ones after 5 s: handlers
  // of cancelled calls return a little later
  const settle = async (settled) => {
    const deadline = Date.now() + 5000;
    for (;;) {
      const counts = await __call('counts', null);
      if (settled(counts) || Date.now() > deadline) {
        return counts;
      }
      await new Promise(resolve => setTimeout(resolve, 20));
    }
  };
  // nothing held but the `counts` call that asks
  const idle = counts => counts.calls === 1 && counts.requests === 0 && counts.stashed === 0;
  const withoutCom = ({ com_callbacks, ...rest }) => rest;

  if (label !== 'main' && location.hash !== '#reloaded') {
    await __call('echo', { a: 1 });
    await __call('slow', 2);
    // results the page fetches from the stash: large JSON, bytes
    await __call('big', null);
    await __call('bytes_of', 3);
    // a large call: fetch, shared buffers on Windows
    await __call('size', 'x'.repeat(100000));
    await __call('fail', null).catch(() => {});
    // aborted while the handler runs
    const abort = new AbortController();
    const waiting = __call('wait_cancel', null, { signal: abort.signal });
    setTimeout(() => abort.abort(), 50);
    await waiting.catch(() => {});
    // still waiting when the page reloads, posted and large
    __call('wait_cancel', null).catch(() => {});
    __call('wait_cancel', 'x'.repeat(100000)).catch(() => {});
    history.replaceState(null, '', '#reloaded');
    setTimeout(() => location.reload(), 100);
  }
  else if (label !== 'main') {
    const counts = await settle(idle);
    await __call('window/publish', { to: 'main', topic: 'ready', data: withoutCom(counts) });
  }
  else {
    const ready = [];
    const closed = [];
    window.__message = (topic, data) => {
      if (topic === 'ready') {
        ready.push(data);
      }
      else if (topic === 'window/closed') {
        closed.push(data.label);
      }
    };
    const out = {};
    try {
      const before = await __call('counts', null);
      out.before = withoutCom(before);
      for (let i = 0; i < ROUNDS; i++) {
        await __call('window/open', { label: 'worker' });
        await until(() => ready.length === i + 1);
        await __call('window/close', 'worker');
        await until(() => closed.length === i + 1);
        // one leak is enough, the rest would only wait for it to settle
        if (!idle(ready[i])) {
          break;
        }
      }
      // every round left the same behind
      out.workers = [...new Set(ready.map(counts => JSON.stringify(counts)))].map(json => JSON.parse(json));
      const after = await settle(counts => idle(counts) && counts.com_callbacks <= before.com_callbacks);
      out.after = withoutCom(after);
      out.comGrew = after.com_callbacks > before.com_callbacks;
    }
    catch (err) {
      out.error = String(err);
    }
    await __call('done', out);
    await __call('app/quit', null);
  }
  JS

CSP = "default-src 'none'; style-src 'unsafe-inline'; script-src 'self'; connect-src 'self'"

INDEX_HTML = <<-HTML
  <!doctype html>
  <html>
  <head>
    <meta charset="UTF-8">
    <meta http-equiv="Content-Security-Policy" content="#{CSP}">
    <script type="module" crossorigin src="/assets/app.js"></script>
  </head>
  <body style="background: #2e3440"></body>
  </html>
  HTML

EXPECTED = JSON.parse(<<-JSON)
  {
    "before": {"windows": 1, "views": 1, "calls": 1, "requests": 0, "stashed": 0},
    "workers": [{"windows": 2, "views": 2, "calls": 1, "requests": 0, "stashed": 0}],
    "after": {"windows": 1, "views": 1, "calls": 1, "requests": 0, "stashed": 0},
    "comGrew": false
  }
  JSON

page = Radbas::Desktop::Page.new({
  "index.html"    => INDEX_HTML.to_slice,
  "assets/app.js" => APP_JS.to_slice,
})

info = Radbas::Desktop::AppInfo.new("Leak Smoke", "radbas-leak-smoke", "de.radbas.leak-smoke", Radbas::Desktop::VERSION)
app = Radbas::Desktop::App.new(info, page, size: {480, 360}, color: {46_u8, 52_u8, 64_u8}, debug: true)

app.handle("echo", JSON::Any) { |payload| payload }
app.handle("slow", Int64, mode: :async) do |number|
  sleep 20.milliseconds
  number * 2
end
app.handle("big", Nil, mode: :async) { "x" * 100_000 }
app.handle("bytes_of", Int32, mode: :async) { |size| Bytes.new(size, &.to_u8) }
app.handle("size", String, mode: :async, &.size)
app.handle("fail", Nil) { raise Radbas::Desktop::ApiError.new("nope") }
app.handle("wait_cancel", JSON::Any, mode: :async) do |_payload, call|
  deadline = Time.instant + 5.seconds
  until call.cancelled? || Time.instant > deadline
    sleep 10.milliseconds
  end
end
app.handle("counts", Nil) { app.live_counts }

result = nil
app.handle("done", JSON::Any) { |payload| result = payload; nil }

# in case the page never gets to call `done`
Fiber::ExecutionContext::Isolated.new("watchdog") do
  sleep 60.seconds
  STDERR.puts "FAILED, no result after 60 s"
  exit 1
end

app.run

puts result.to_json
# every window is closed now, so nothing may be tracked any more
gone = app.live_counts
if result == EXPECTED && gone[:windows] == 0 && gone[:views] == 0
  puts "OK"
else
  puts "FAILED, expected #{EXPECTED.to_json}" unless result == EXPECTED
  puts "FAILED, still held after quitting: #{gone}" unless gone[:windows] == 0 && gone[:views] == 0
  exit 1
end
