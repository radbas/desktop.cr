module Radbas::Desktop
  # The page built by Vite (`radbasDesktop()` plugin, see `@radbas/desktop/vite`):
  # every file of the build output by its path relative to it, with `/`
  # (`index.html`, `assets/index-1a2b3c.js`, ...). The web view serves them
  # from the app's own origin and opens `index.html`.
  record Page, files : Hash(String, Bytes)

  # Embeds the page built by Vite at compile time: every file in *path*, the
  # build output folder, relative to the calling file. Build the page first,
  # it is not rebuilt here.
  macro embed_page(path = "../view/dist", dir = __DIR__)
    {% root = (path.starts_with?("/") || path =~ /^[A-Za-z]:[\\\/]/) ? path : "#{dir.id}/#{path.id}" %}
    ::Radbas::Desktop::Page.new({{ run("./page_files", root) }})
  end
end
