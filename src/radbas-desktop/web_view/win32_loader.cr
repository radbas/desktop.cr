# Finds the WebView2 Runtime and creates an environment, without Microsoft's
# WebView2Loader. Ported from webview/webview's built-in loader
# (core/include/webview/detail/platform/windows/webview2/loader.hh),
# MIT License, Copyright (c) 2017 Serge Zaitsev, (c) 2022 Steffen André Langnes.
require "../platform/win32"
require "../platform/com"
require "../platform/webview2"

module Radbas::Desktop
  class WebView
    module Loader
      # EdgeUpdate client state of the WebView2 Runtime, stable channel
      private CLIENT_STATE = "SOFTWARE\\Microsoft\\EdgeUpdate\\ClientState\\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}"
      # the oldest runtime build that is accepted, from the SDK version (1.0.<build>.x)
      MIN_BUILD = 1150
      private ARCH      = {% if flag?(:aarch64) %} "arm64" {% else %} "x64" {% end %}

      # where the runtime lives, see `runtime`
      record Runtime, dll : String, version : String

      # Starts creating the environment for *data_dir* (profile, caches,
      # localStorage); *handler* (ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler)
      # gets the result. Returns the HRESULT of the call that starts it,
      # raises `WebView::Error` if there's no runtime.
      #
      # Microsoft's `WebView2Loader.dll` next to the exe is used if it's
      # there (documented API). Otherwise the runtime is looked up in the
      # registry like that loader does, and its `EmbeddedBrowserWebView.dll`
      # is called directly.
      def self.create_environment(data_dir : String, handler : Void*) : Int32
        loader = Kernel32.LoadLibraryExW("WebView2Loader.dll".to_utf16, nil, Kernel32::LOAD_LIBRARY_SEARCH_APPLICATION_DIR)
        unless loader.null?
          create = Kernel32.GetProcAddress(loader, "CreateCoreWebView2EnvironmentWithOptions")
          unless create.null?
            Log.info { "using WebView2Loader.dll next to the exe" }
            # (browser folder, user data folder, options, handler)
            return Proc(UInt16*, UInt16*, Void*, Void*, Int32).new(create, Pointer(Void).null)
              .call(Pointer(UInt16).null, data_dir.to_utf16.to_unsafe, Pointer(Void).null, handler)
          end
        end

        found = runtime || raise Error.new(
          "The Microsoft Edge WebView2 Runtime is not installed. " \
          "Get it from https://developer.microsoft.com/microsoft-edge/webview2/"
        )
        Log.info { "WebView2 Runtime #{found.version}" }
        client = Kernel32.LoadLibraryW(found.dll.to_utf16)
        raise Error.new("can't load #{found.dll} (error #{Kernel32.GetLastError})") if client.null?
        create = Kernel32.GetProcAddress(client, "CreateWebViewEnvironmentWithOptionsInternal")
        raise Error.new("#{found.dll} has no CreateWebViewEnvironmentWithOptionsInternal") if create.null?

        # (check running instance: bool, runtime type: 0 installed / 1 embedded,
        # user data folder, options, handler); the client stays loaded
        Proc(Int32, Int32, UInt16*, Void*, Void*, Int32).new(create, Pointer(Void).null)
          .call(1, 0, data_dir.to_utf16.to_unsafe, Pointer(Void).null, handler)
      end

      # The installed runtime, per machine first, then per user. Nil if there
      # is none or it's older than `MIN_BUILD`.
      def self.runtime : Runtime?
        {Advapi32::HKEY_LOCAL_MACHINE, Advapi32::HKEY_CURRENT_USER}.each do |root|
          dir = registry_string(root, CLIENT_STATE, "EBWebView") || next
          # "C:\Program Files (x86)\Microsoft\EdgeWebView\Application\131.0.2903.70"
          version = dir.rstrip("\\/").split(/[\\\/]/).last
          next if (version.split('.')[2]?.try(&.to_i?) || 0) < MIN_BUILD
          return Runtime.new(File.join(dir, "EBWebView", ARCH, "EmbeddedBrowserWebView.dll"), version)
        end
      end

      # a REG_SZ value from the 32 bit view, where EdgeUpdate writes
      private def self.registry_string(root : Void*, key : String, name : String) : String?
        buffer = Slice(UInt16).new(1024)
        size = buffer.bytesize.to_u32
        result = Advapi32.RegGetValueW(root, key.to_utf16, name.to_utf16,
          Advapi32::RRF_RT_REG_SZ | Advapi32::RRF_SUBKEY_WOW6432KEY, nil, buffer.to_unsafe.as(Void*), pointerof(size))
        return unless result == 0
        String.from_utf16(buffer.to_unsafe)[0].presence
      end
    end
  end
end
