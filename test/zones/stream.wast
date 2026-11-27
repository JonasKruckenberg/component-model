;; When an instance is locked down, the other ends of its streams see DROPPED,
;; including when the lockdown is caused by the copy itself: here the reader's
;; copy fails to lift the writer's element, which is blamed on the writer.
(component
  (component $Producer
    (type $ST (stream (option u8)))
    (core module $Memory (memory (export "mem") 1))
    (core instance $memory (instantiate $Memory))
    (core module $M
      (import "" "mem" (memory 1))
      (import "" "stream.new" (func $stream.new (result i64)))
      (import "" "stream.write" (func $stream.write (param i32 i32 i32) (result i32)))
      (func (export "make") (result i32)
        (local $ends i64)
        (local.set $ends (call $stream.new))
        ;; offer one element whose discriminant is invalid
        (i32.store8 (i32.const 0) (i32.const 7))
        (if (i32.ne (call $stream.write (i32.wrap_i64 (i64.shr_u (local.get $ends) (i64.const 32)))
                                        (i32.const 0) (i32.const 1))
                    (i32.const -1 (; BLOCKED ;)))
          (then unreachable))
        (i32.wrap_i64 (local.get $ends))
      )
    )
    (canon stream.new $ST (core func $stream.new))
    (canon stream.write $ST async (memory (core memory $memory "mem")) (core func $stream.write))
    (core instance $m (instantiate $M (with "" (instance
      (export "mem" (memory $memory "mem"))
      (export "stream.new" (func $stream.new))
      (export "stream.write" (func $stream.write))
    ))))
    (func (export "make") (result $ST) (canon lift (core func $m "make")))
  )

  (component $Consumer
    (type $ST (stream (option u8)))
    (import "make" (func $make (result $ST)))
    (core module $Memory (memory (export "mem") 1))
    (core instance $memory (instantiate $Memory))
    (core module $M
      (import "" "make" (func $make (result i32)))
      (import "" "stream.read" (func $stream.read (param i32 i32 i32) (result i32)))
      (func (export "run") (result i32)
        (if (i32.ne (call $stream.read (call $make) (i32.const 0) (i32.const 1))
                    (i32.const 1 (; DROPPED, no progress ;)))
          (then unreachable))
        (i32.const 42)
      )
    )
    (canon lower (func $make) (core func $make'))
    (canon stream.read $ST (memory (core memory $memory "mem")) (core func $stream.read))
    (core instance $m (instantiate $M (with "" (instance
      (export "make" (func $make'))
      (export "stream.read" (func $stream.read))
    ))))
    (func (export "run") (result u32) (canon lift (core func $m "run")))
  )

  (instance $producer (instantiate $Producer (zone)))
  (instance $consumer (instantiate $Consumer (with "make" (func $producer "make"))))
  (func (export "run") (alias export $consumer "run"))
)
(assert_return (invoke "run") (u32.const 42))
