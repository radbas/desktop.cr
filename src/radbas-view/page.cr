module RadbasView
  # The page built by the `radbasView()` Vite plugin, by file name:
  # `index.html` (links `style.css` and loads `app.js` as a module) and
  # `bootstrap.js`, which loads both via `fs/load_file` where the web view
  # can't serve files (see `WebView#load`).
  record Page, files : Hash(String, String)

  # Embeds the page built by the `radbasView()` Vite plugin (`@radbas/view/vite`)
  # at compile time. *path* is the build output folder, relative to the
  # calling file. Build the page first, it is not rebuilt here.
  macro embed_page(path = "../view/dist", dir = __DIR__)
    {% root = (path.starts_with?("/") || path =~ /^[A-Za-z]:[\\\/]/) ? path : "#{dir.id}/#{path.id}" %}
    ::RadbasView::Page.new({
      "index.html"   => {{ read_file("#{root.id}/index.html") }},
      "app.js"       => {{ read_file("#{root.id}/app.js") }},
      "style.css"    => {{ read_file("#{root.id}/style.css") }},
      "bootstrap.js" => {{ read_file("#{root.id}/bootstrap.js") }},
    } of String => String)
  end
end
