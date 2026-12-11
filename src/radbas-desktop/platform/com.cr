module Radbas::Desktop
  lib LibCom
    struct GUID
      data1 : UInt32
      data2 : UInt16
      data3 : UInt16
      data4 : UInt8[8]
    end

    # A COM object implemented in Crystal, see `Com.callback`
    struct Callback
      vtbl : Void**
      refs : UInt32
      iid : GUID
      # Box(Com::Invoke)
      block : Void*
    end
  end

  # :nodoc:
  #
  # Calls COM interface methods by their vtable slot (IUnknown takes 0-2)
  module Com
    S_OK          = 0
    E_NOINTERFACE = 0x80004002_u32.to_i32!
    E_POINTER     = 0x80004003_u32.to_i32!
    E_FAIL        = 0x80004005_u32.to_i32!

    alias Invoke = Proc(Void*, Void*, Int32)

    # QueryInterface, AddRef, Release, Invoke; shared by all callbacks
    @@callback_vtbl = Pointer(Void*).null
    # callbacks COM still holds; the GC only sees these references
    @@callbacks = Set(Void*).new

    # A COM object implementing *iid*: an interface with a single method after
    # IUnknown, `Invoke(a, b)` with two pointer sized arguments, which calls
    # *block* and returns its HRESULT. WebView2's completed and event handlers
    # all look like that; an HRESULT argument arrives as the low 32 bits of
    # *a* (`a.address.to_i32!`).
    #
    # Starts with one reference, owned by the caller (`release` it once
    # handed over). Freed when the last one is released. UI thread only, the
    # reference count isn't atomic. Nothing raises out of *block*, it returns
    # E_FAIL then.
    def self.callback(iid : LibCom::GUID, &block : Void*, Void* -> Int32) : Void*
      # scanned by the GC, so it keeps the boxed block alive; `@@callbacks` keeps it
      object = GC.malloc(sizeof(LibCom::Callback)).as(LibCom::Callback*)
      object.value = LibCom::Callback.new(vtbl: callback_vtbl, refs: 1, iid: iid, block: Box.box(block))
      @@callbacks << object.as(Void*)
      object.as(Void*)
    end

    private def self.callback_vtbl : Void**
      return @@callback_vtbl unless @@callback_vtbl.null?

      query = ->(this : Void*, iid : LibCom::GUID*, result : Void**) : Int32 {
        return E_POINTER if result.null?
        if Com.same_guid?(iid, IID_UNKNOWN) || Com.same_guid?(iid, this.as(LibCom::Callback*).value.iid)
          Com.count_ref(this, 1)
          result.value = this
          S_OK
        else
          result.value = Pointer(Void).null
          E_NOINTERFACE
        end
      }
      add_ref = ->(this : Void*) : UInt32 { Com.count_ref(this, 1) }
      release = ->(this : Void*) : UInt32 {
        refs = Com.count_ref(this, -1)
        @@callbacks.delete(this) if refs == 0
        refs
      }
      invoke = ->(this : Void*, a : Void*, b : Void*) : Int32 {
        begin
          Box(Invoke).unbox(this.as(LibCom::Callback*).value.block).call(a, b)
        rescue ex
          Log.for("com").error(exception: ex) { "callback failed" } rescue nil
          E_FAIL
        end
      }

      vtbl = GC.malloc_atomic(4 * sizeof(Void*)).as(Void**)
      vtbl[0] = query.pointer
      vtbl[1] = add_ref.pointer
      vtbl[2] = release.pointer
      vtbl[3] = invoke.pointer
      @@callback_vtbl = vtbl
    end

    # :nodoc: how many callbacks COM still holds, see `App#live_counts`
    def self.live_callbacks : Int32
      @@callbacks.size
    end

    IID_UNKNOWN = guid("00000000-0000-0000-C000-000000000046")

    # :nodoc: adds *delta* (1 or -1) to a callback's reference count, returns the new one
    def self.count_ref(this : Void*, delta : Int32) : UInt32
      object = this.as(LibCom::Callback*)
      value = object.value
      value.refs = delta > 0 ? value.refs + 1 : value.refs - 1
      object.value = value
      value.refs
    end

    # :nodoc:
    def self.same_guid?(a : LibCom::GUID*, b : LibCom::GUID) : Bool
      a.as(UInt8*).to_slice(sizeof(LibCom::GUID)) == pointerof(b).as(UInt8*).to_slice(sizeof(LibCom::GUID))
    end

    # IUnknown::AddRef
    def self.add_ref(obj : Void*) : Nil
      call(UInt32, obj, 1)
    end

    # `Com.call(Int32, obj, 27, arg)` casts slot 27 of *obj*'s vtable to
    # `(this, typeof(arg)...) -> R` and calls it
    def self.call(ret : R.class, obj : Void*, slot : Int32, *args : *T) : R forall R, T
      {% begin %}
        fn = Proc(Void*, {% for t in T.type_vars %} {{ t }}, {% end %} R).new(
          obj.as(Void***).value[slot], Pointer(Void).null
        )
        fn.call(obj, *args)
      {% end %}
    end

    # IUnknown::QueryInterface, nil if *obj* doesn't implement *iid*.
    # The result has to be released.
    def self.query(obj : Void*, iid : LibCom::GUID) : Void*?
      result = Pointer(Void).null
      result if call(Int32, obj, 0, pointerof(iid), pointerof(result)) == S_OK && !result.null?
    end

    # IUnknown::Release
    def self.release(obj : Void*) : Nil
      call(UInt32, obj, 2)
    end

    # a failed COM call, see `check`
    class Error < Exception
    end

    # FAILED(hr) raises `Error`
    def self.check(result : Int32, action : String) : Nil
      raise Error.new("can't #{action} (0x%08X)" % result.to_u32!) if result < 0
    end

    # "DC1C5A9C-E88A-4DDE-A5A1-60F82A20AEF7" as in the headers
    def self.guid(text : String) : LibCom::GUID
      hex = text.delete('-')
      LibCom::GUID.new(
        data1: hex[0, 8].to_u32(16), data2: hex[8, 4].to_u16(16), data3: hex[12, 4].to_u16(16),
        data4: StaticArray(UInt8, 8).new { |i| hex[16 + i * 2, 2].to_u8(16) }
      )
    end
  end
end
