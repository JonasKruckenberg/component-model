;; A built-in that traps checks before it removes a handle, so the handle stays
;; in the locked-down instance's table. Here $Producer drops its writable end
;; while it is still copying; the end is dropped at lockdown, and the reader
;; sees DROPPED instead of a value lifted from the locked-down zone.
(component
  (component $Producer
    (type $ST (stream u8))
    (core module $Memory (memory (export "mem") 1))
    (core instance $memory (instantiate $Memory))
    (core module $M
      (import "" "mem" (memory 1))
      (import "" "stream.new" (func $stream.new (result i64)))
      (import "" "stream.write" (func $stream.write (param i32 i32 i32) (result i32)))
      (import "" "stream.drop-writable" (func $stream.drop-writable (param i32)))
      (import "" "task.return" (func $task.return (param i32)))
      (func (export "make")
        (local $ends i64) (local $w i32)
        (local.set $ends (call $stream.new))
        (local.set $w (i32.wrap_i64 (i64.shr_u (local.get $ends) (i64.const 32))))
        (i32.store8 (i32.const 0) (i32.const 7))
        (if (i32.ne (call $stream.write (local.get $w) (i32.const 0) (i32.const 1))
                    (i32.const -1 (; BLOCKED ;)))
          (then unreachable))
        (call $task.return (i32.wrap_i64 (local.get $ends)))
        ;; traps: the end is still copying
        (call $stream.drop-writable (local.get $w))
      )
    )
    (canon stream.new $ST (core func $stream.new))
    (canon stream.write $ST async (memory (core memory $memory "mem")) (core func $stream.write))
    (canon stream.drop-writable $ST (core func $stream.drop-writable))
    (canon task.return (result $ST) (core func $task.return))
    (core instance $m (instantiate $M (with "" (instance
      (export "mem" (memory $memory "mem"))
      (export "stream.new" (func $stream.new))
      (export "stream.write" (func $stream.write))
      (export "stream.drop-writable" (func $stream.drop-writable))
      (export "task.return" (func $task.return))
    ))))
    (func (export "make") async (result $ST) (canon lift (core func $m "make") async))
  )

  (component $Consumer
    (type $ST (stream u8))
    (import "make" (func $make async (result $ST)))
    (core module $Memory (memory (export "mem") 1))
    (core instance $memory (instantiate $Memory))
    (core module $M
      (import "" "mem" (memory 1))
      (import "" "make" (func $make (result i32)))
      (import "" "stream.read" (func $stream.read (param i32 i32 i32) (result i32)))
      (func (export "run") (result i32)
        (if (i32.ne (call $stream.read (call $make) (i32.const 0) (i32.const 1))
                    (i32.const 1 (; DROPPED, no progress ;)))
          (then unreachable))
        (i32.load8_u (i32.const 0))
      )
    )
    (canon lower (func $make) (core func $make'))
    (canon stream.read $ST (memory (core memory $memory "mem")) (core func $stream.read))
    (core instance $m (instantiate $M (with "" (instance
      (export "mem" (memory $memory "mem"))
      (export "make" (func $make'))
      (export "stream.read" (func $stream.read))
    ))))
    (func (export "run") async (result u32) (canon lift (core func $m "run")))
  )

  (instance $producer (instantiate $Producer (zone)))
  (instance $consumer (instantiate $Consumer (with "make" (func $producer "make"))))
  (func (export "run") (alias export $consumer "run"))
)
(assert_return (invoke "run") (u32.const 0))
