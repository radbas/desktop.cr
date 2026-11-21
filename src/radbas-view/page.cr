module RadbasView
  # The built page: `index.html` and the files its bootstrap loads via
  # `fs/load_file` (`app.js`, `style.css`).
  record Page, html : String, files : Hash(String, String)

  # Embeds the page built by the `radbasView()` Vite plugin (`@radbas/view/vite`)
  # at compile time. *path* is the build output folder, relative to the
  # calling file. Build the page first, it is not rebuilt here.
  macro embed_page(path = "../view/dist", dir = __DIR__)
    {% root = (path.starts_with?("/") || path =~ /^[A-Za-z]:[\\\/]/) ? path : "#{dir.id}/#{path.id}" %}
    ::RadbasView::Page.new(
      {{ read_file("#{root.id}/index.html") }},
      {
        "app.js"    => {{ read_file("#{root.id}/app.js") }},
        "style.css" => {{ read_file("#{root.id}/style.css") }},
      } of String => String,
    )
  end
end
