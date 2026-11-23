# Opens a real window and runs a page that exercises the JS bridge: sync,
# async and deferred handlers, errors, parallel calls, the init script
# globals and `Api#publish`. Quits on its own, prints the result and exits
# with 1 if it isn't the expected one.
#
#   crystal run spec/manual/bridge_smoke.cr
#
# Not part of `crystal spec` (needs a display). Window placement and logs go
# to the `radbas-smoke` state folder (see `AppDirs.state`).
require "../../src/radbas-view"

HTML = <<-HTML
  <!doctype html><html><body style="background: #2e3440"><script>
  (async () => {
    const out = {};
    try {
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
    await __call('done', out);
  })();
  </script></body></html>
  HTML

EXPECTED = JSON.parse(<<-JSON)
  {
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

info = RadbasView::AppInfo.new("Bridge Smoke", "radbas-smoke", "de.radbas.smoke", RadbasView::VERSION)
app = RadbasView::App.new(info, RadbasView::Page.new(HTML, {} of String => String),
  frameless: true, color: {46_u8, 52_u8, 64_u8}, debug: true)

app.handle("echo") { |payload| payload }
app.handle("slow", mode: :async) do |payload|
  sleep 50.milliseconds
  JSON::Any.new(payload.as_i64 * 2)
end
app.handle("later", mode: :deferred) { |payload| JSON::Any.new(payload.as_i64 + 100) }
app.handle("fail") { |_payload| raise RadbasView::ApiError.new("nope") }

result = nil
app.on_start do |api, window|
  api.handle("publish") do |_payload|
    api.publish("tick", {n: 1})
    JSON::Any.new(nil)
  end
  api.handle("done") do |payload|
    result = payload
    window.close_requested
    JSON::Any.new(nil)
  end
end

app.run

puts result.to_json
if result == EXPECTED
  puts "OK"
else
  puts "FAILED, expected #{EXPECTED.to_json}"
  exit 1
end
