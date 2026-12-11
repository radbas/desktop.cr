# Opens real windows and exercises the window manager: the main window's page
# opens more windows (one with a path, an owned one, one owned by that, a
# frameless fixed-size one on top that doesn't maximize and keeps its size), they
# talk to each other (`window/publish`), the list and the window events are
# checked, a close request goes through a page that confirms it, closing an
# owner closes what it owns, and `app/quit` ends the app. Quits on its own,
# prints the result and exits with 1 if it isn't the expected one.
#
#   crystal run spec/manual/windows_smoke.cr
#
# Not part of `crystal spec` (needs a display). Window placements and logs go
# to the `radbas-windows-smoke` state folder (see `AppDirs.state`).
require "../../src/radbas-desktop"

APP_JS = <<-JS
  const label = window.__radbasWindow;
  const failed = promise => promise.then(() => 'resolved', e => e.message);
  const publishTo = (to, topic, data) => __call('window/publish', { to, topic, data });

  if (label !== 'main') {
    window.__message = (topic) => {
      if (topic === 'ping') {
        publishTo('main', 'pong', label);
      }
      // a close request (`confirmClose`): asked, then closed by the page
      if (topic === 'window/close') {
        __call('window/close_seen', null);
        publishTo('main', 'asked', label).then(() => __call('window', 'close'));
      }
    };
    await publishTo('main', 'hello', [label, location.hash]);
    if (label === 'widget') {
      await __call('window', 'maximize');
      const { maximized } = await __call('window', 'state');
      await publishTo('main', 'widget', { maximized, size: [innerWidth, innerHeight] });
    }
  }
  else {
    const topics = {};
    const events = [];
    window.__message = (topic, data) => {
      if (['window/opened', 'window/closed'].includes(topic)) {
        events.push([topic.slice('window/'.length), data.label]);
      }
      else if (!topic.startsWith('window/')) {
        (topics[topic] ??= []).push(data);
      }
    };
    // resolves once `check` is true, checked every 20 ms for 10 s
    const until = check => new Promise((resolve, reject) => {
      const deadline = Date.now() + 10000;
      const poll = () => check() ? resolve() : Date.now() > deadline ? reject(new Error('timed out')) : setTimeout(poll, 20);
      poll();
    });
    const count = topic => (topics[topic] ?? []).length;
    const sorted = list => [...list].sort((a, b) => JSON.stringify(a).localeCompare(JSON.stringify(b)));
    const out = { label };
    try {
      out.opened = [
        await __call('window/open', { label: 'second', path: 'index.html#second', confirmClose: true }),
        await __call('window/open', { label: 'child', owner: true, size: [320, 240], frameless: false }),
        await __call('window/open', { label: 'grand', owner: 'second', title: 'Grand' }),
        // smaller than the app's min_size, which a fixed size replaces
        await __call('window/open', { label: 'widget', size: [160, 80], fixedSize: true, onTop: true }),
      ];
      await until(() => count('hello') === 4 && count('widget') === 1);
      out.widget = topics.widget;
      out.hello = sorted(topics.hello);
      out.list = sorted((await __call('window/list', null)).map(w => [w.label, w.title, w.owner]));
      out.again = await __call('window/open', { label: 'second' });
      out.bad = [
        await failed(__call('window/open', { label: 'a b' })),
        await failed(__call('window/open', { label: 'x', path: 'https://example.com/' })),
        await failed(__call('window/publish', { to: 'nope', topic: 'x', data: null })),
        await failed(__call('window/focus', 'nope')),
      ];
      // to every window, this one too
      await __call('window/publish', { topic: 'ping', data: null });
      await until(() => count('pong') === 4);
      out.ping = topics.ping;
      out.pong = sorted(topics.pong);
      // no confirmClose: closes right away
      await __call('window/close', 'child');
      await until(() => events.some(([kind, l]) => kind === 'closed' && l === 'child'));
      await __call('window/close', 'widget');
      await until(() => events.some(([kind, l]) => kind === 'closed' && l === 'widget'));
      // its page confirms, and what it owns closes with it
      await __call('window/close', 'second');
      await until(() => events.some(([kind, l]) => kind === 'closed' && l === 'second'));
      out.asked = topics.asked;
      out.events = events;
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
    "label": "main",
    "opened": [{"label": "second"}, {"label": "child"}, {"label": "grand"}, {"label": "widget"}],
    "hello": [["child", ""], ["grand", ""], ["second", "#second"], ["widget", ""]],
    "widget": [{"maximized": false, "size": [160, 80]}],
    "list": [
      ["child", "Windows Smoke", "main"], ["grand", "Grand", "second"],
      ["main", "Windows Smoke", null], ["second", "Windows Smoke", null], ["widget", "Windows Smoke", null]
    ],
    "again": {"label": "second"},
    "bad": [
      "invalid window label 'a b'", "'https://example.com/' isn't a path of the page", "no window 'nope'",
      "no window 'nope'"
    ],
    "ping": [null],
    "pong": ["child", "grand", "second", "widget"],
    "asked": ["second"],
    "events": [
      ["opened", "second"], ["opened", "child"], ["opened", "grand"], ["opened", "widget"],
      ["closed", "child"], ["closed", "widget"], ["closed", "grand"], ["closed", "second"]
    ]
  }
  JSON

page = Radbas::Desktop::Page.new({
  "index.html"    => INDEX_HTML.to_slice,
  "assets/app.js" => APP_JS.to_slice,
})

info = Radbas::Desktop::AppInfo.new("Windows Smoke", "radbas-windows-smoke", "de.radbas.windows-smoke",
  Radbas::Desktop::VERSION)
app = Radbas::Desktop::App.new(info, page, size: {480, 360}, min_size: {200, 150}, frameless: true,
  color: {46_u8, 52_u8, 64_u8}, debug: true)

result = nil
opened = [] of String
closed = [] of String
app.handle("done", JSON::Any) { |payload| result = payload; nil }
app.on_window_open { |window| opened << window.label }
app.on_window_close { |label| closed << label }

# in case the page never gets to call `done`
Fiber::ExecutionContext::Isolated.new("watchdog") do
  sleep 30.seconds
  STDERR.puts "FAILED, no result after 30 s"
  exit 1
end

app.run

puts result.to_json
expected_hooks = {["main", "second", "child", "grand", "widget"], ["child", "widget", "grand", "second", "main"]}
placements = %w[window window-second window-child window-grand window-widget].all? { |name| File.exists?(app.state_dir / name) }
if result == EXPECTED && {opened, closed} == expected_hooks && placements
  puts "OK"
else
  puts "FAILED, expected #{EXPECTED.to_json}" unless result == EXPECTED
  puts "FAILED, hooks #{opened} / #{closed}, expected #{expected_hooks}" unless {opened, closed} == expected_hooks
  puts "FAILED, placements missing in #{app.state_dir}" unless placements
  exit 1
end
