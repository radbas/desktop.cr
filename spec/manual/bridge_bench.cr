# Measures the JS bridge in a real window: call round trips, large JSON and
# binary payloads in both directions, `Api#publish` bursts and the time until
# the page's first call. Each case runs `RUNS` times; prints the best and the
# median in ms, then quits on its own.
#
#   crystal run --release spec/manual/bridge_bench.cr
#
# The embedded page calls with `fetch` or, on Windows, through shared
# buffers (`window.__radbasIpc`), bytes as they are; without it they go as
# base64 strings, the way they have to be posted.
#
# Not part of `crystal spec` (needs a display). Window placement and logs go
# to the `radbas-bench` state folder (see `AppDirs.state`).
require "base64"
require "../../src/radbas-view"

STARTED = Time.instant

RUNS = 5
MB   = 1024 * 1024

APP_JS = <<-JS
  const RUNS = #{RUNS};
  const MB = #{MB};
  const binary = window.__radbasIpc === true;

  const toBase64 = (bytes) => {
    let text = '';
    for (let i = 0; i < bytes.length; i += 0x8000) {
      text += String.fromCharCode.apply(null, bytes.subarray(i, i + 0x8000));
    }
    return btoa(text);
  };
  const fromBase64 = (text) => {
    const raw = atob(text);
    const bytes = new Uint8Array(raw.length);
    for (let i = 0; i < raw.length; i++) {
      bytes[i] = raw.charCodeAt(i);
    }
    return bytes;
  };
  const sendBytes = bytes => (binary ? __call('take_bytes', bytes) : __call('take_base64', toBase64(bytes)));
  const receiveBytes = async size => (binary
    ? new Uint8Array(await __call('give_bytes', size))
    : fromBase64(await __call('give_base64', size)));

  // each case: [setup (not timed), run (timed, gets what setup returned)]
  const cases = {
    'sync call x10k, sequential': [null, async () => {
      for (let i = 0; i < 10000; i++) {
        await __call('echo', i);
      }
    }],
    'async call x10k, concurrent': [null, async () => {
      await Promise.all(Array.from({ length: 10000 }, (_, i) => __call('work', i)));
    }],
    'JSON 6.5 MB to Crystal': [
      () => Array.from({ length: 100000 }, (_, i) => ({ id: i, name: `row ${i}`, value: i * 0.5, tags: ['a', 'b'] })),
      async (rows) => {
        const count = await __call('count', rows);
        if (count !== rows.length) throw new Error(`count ${count}`);
      },
    ],
    'JSON 6.5 MB from Crystal': [null, async () => {
      const rows = await __call('rows', 100000);
      if (rows.length !== 100000) throw new Error('rows');
    }],
    'bytes 10 MB to Crystal': [
      () => new Uint8Array(10 * MB).map((_, i) => i),
      async (bytes) => {
        const size = await sendBytes(bytes);
        if (size !== bytes.length) throw new Error(`took ${size}`);
      },
    ],
    'bytes 10 MB from Crystal': [null, async () => {
      const bytes = await receiveBytes(10 * MB);
      if (bytes.length !== 10 * MB || bytes[257] !== 1) throw new Error('give_bytes');
    }],
    'publish x10k from one call': [null, async () => {
      let count = 0;
      const all = new Promise((resolve) => {
        window.__message = () => {
          if (++count === 10000) resolve();
        };
      });
      await __call('burst', 10000);
      await all;
    }],
  };

  const out = { binary, cases: {} };
  try {
    out.firstCall = await __call('ready', null);
    for (const [name, [setup, run]] of Object.entries(cases)) {
      const data = setup?.();
      const times = [];
      for (let i = 0; i < RUNS; i++) {
        const start = performance.now();
        await run(data);
        times.push(performance.now() - start);
      }
      times.sort((a, b) => a - b);
      out.cases[name] = { best: times[0], median: times[Math.floor(times.length / 2)] };
    }
  }
  catch (err) {
    out.exception = String(err);
  }
  await __call('done', out);
  await __call('window', 'close');
  JS

CSP = "default-src 'none'; script-src 'self'; connect-src 'self'"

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

page = RadbasView::Page.new({
  "index.html"    => INDEX_HTML.to_slice,
  "assets/app.js" => APP_JS.to_slice,
})
info = RadbasView::AppInfo.new("Bridge Bench", "radbas-bench", "de.radbas.bench", RadbasView::VERSION)
app = RadbasView::App.new(info, page, color: {46_u8, 52_u8, 64_u8}, debug: false)

first_call = nil
app.handle("ready") do |_payload|
  first_call = STARTED.elapsed
  JSON::Any.new(nil)
end
app.handle("echo") { |payload| payload }
app.handle("work", mode: :async) { |payload| payload }
record Row, id : Int32, name : String, value : Float64, tags : Array(String) do
  include JSON::Serializable
end

app.handle("count", Array(Row), mode: :async, &.size)
app.handle("rows", Int32, mode: :async) do |count|
  Array.new(count) { |i| Row.new(i, "row #{i}", i * 0.5, ["a", "b"]) }
end
app.handle("take_base64", String, mode: :async) { |text| Base64.decode(text).size }
app.handle("give_base64", Int32, mode: :async) { |size| Base64.strict_encode(Bytes.new(size, &.to_u8!)) }
app.handle("take_bytes", Bytes, mode: :async, &.size)
app.handle("give_bytes", Int32, mode: :async) { |size| Bytes.new(size, &.to_u8!) }

result = nil
app.on_start do |api|
  api.handle("burst") do |payload|
    payload.as_i.times { |i| api.publish("burst", i) }
    JSON::Any.new(nil)
  end
  api.handle("done") do |payload|
    result = payload
    JSON::Any.new(nil)
  end
end

Fiber::ExecutionContext::Isolated.new("watchdog") do
  sleep 120.seconds
  STDERR.puts "FAILED, no result after 120 s"
  exit 1
end

app.run

output = result.as?(JSON::Any)
abort "FAILED, no result" unless output
if exception = output["exception"]?
  abort "FAILED: #{exception}"
end

puts "transport: #{output["binary"].as_bool ? "binary" : "JSON strings (base64 for bytes)"}"
puts "first call after start: #{first_call.try(&.total_milliseconds.round.to_i)} ms"
puts "%-30s %10s %10s" % {"case (#{RUNS} runs)", "best ms", "median ms"}
output["cases"].as_h.each do |name, times|
  puts "%-30s %10.1f %10.1f" % {name, times["best"].as_f, times["median"].as_f}
end
