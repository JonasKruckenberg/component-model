;; A copy moves `own` handles only after every check on the source, and before
;; anything that can trap in the destination. So a trap leaves each handle in
;; the table of the instance that trapped, and detaching drops it. Here $Echo
;; returns a handle followed by an invalid char, and $Take's realloc traps while
;; it receives a string and a handle; both destructors run.
(component
  (component $Impl
    (core module $Dtor
      (global $dropped (mut i32) (i32.const 0))
      (func (export "dtor") (param i32)
        (global.set $dropped (i32.add (global.get $dropped) (i32.const 1))))
      (func (export "dropped") (result i32) (global.get $dropped))
    )
    (core instance $dtor (instantiate $Dtor))
    (type $R' (resource (rep i32) (dtor (core func $dtor "dtor"))))
    (export $R "R" (type $R'))
    (canon resource.new $R' (core func $new))
    (func (export "new") (param "rep" u32) (result (own $R)) (canon lift (core func $new)))
    (func (export "dropped") (result u32) (canon lift (core func $dtor "dropped")))
  )

  (component $Echo
    (import "R" (type $R (sub resource)))
    (core module $M
      (memory (export "mem") 1)
      (func (export "echo") (param i32) (result i32)
        (i32.store (i32.const 0) (local.get 0))
        (i32.store (i32.const 4) (i32.const 0xD800 (; invalid char ;)))
        (i32.const 0))
    )
    (core instance $m (instantiate $M))
    (func (export "echo") async (param "r" (own $R)) (result (tuple (own $R) char))
      (canon lift (core func $m "echo") (memory (core memory $m "mem"))))
  )

  (component $Take
    (import "R" (type $R (sub resource)))
    (core module $M
      (memory (export "mem") 1)
      (func (export "realloc") (param i32 i32 i32 i32) (result i32) unreachable)
      (func (export "take") (param i32 i32 i32))
    )
    (core instance $m (instantiate $M))
    (func (export "take") async (param "s" string) (param "r" (own $R))
      (canon lift (core func $m "take") (memory (core memory $m "mem")) (realloc (core func $m "realloc"))))
  )

  (component $Driver
    (import "impl" (instance $impl
      (export "R" (type $R (sub resource)))
      (export "new" (func (param "rep" u32) (result (own $R))))
      (export "dropped" (func (result u32)))
    ))
    (alias export $impl "R" (type $R))
    (import "echo" (func $echo async (param "r" (own $R)) (result (tuple (own $R) char))))
    (import "take" (func $take async (param "s" string) (param "r" (own $R))))
    (core module $Memory (memory (export "mem") 1))
    (core instance $memory (instantiate $Memory))
    (core module $M
      (import "" "new" (func $new (param i32) (result i32)))
      (import "" "dropped" (func $dropped (result i32)))
      (import "" "echo" (func $echo (param i32 i32) (result i32)))
      (import "" "take" (func $take (param i32 i32 i32) (result i32)))
      (import "" "thread.yield" (func $thread.yield (result i32)))
      (func (export "run") (result i32)
        (if (i32.ne (call $echo (call $new (i32.const 1)) (i32.const 0))
                    (i32.const 4 (; CANCELLED_BEFORE_RETURNED ;)))
          (then unreachable))
        (if (i32.ne (call $take (i32.const 0) (i32.const 2) (call $new (i32.const 2)))
                    (i32.const 4 (; CANCELLED_BEFORE_RETURNED ;)))
          (then unreachable))
        ;; detaching drops both handles, eventually
        (loop $wait
          (if (i32.lt_u (call $dropped) (i32.const 2))
            (then (drop (call $thread.yield)) (br $wait))))
        (i32.const 42)
      )
    )
    (canon lower (func $impl "new") (core func $new'))
    (canon lower (func $impl "dropped") (core func $dropped'))
    (canon lower (func $echo) fallible async (memory (core memory $memory "mem")) (core func $echo'))
    (canon lower (func $take) fallible async (memory (core memory $memory "mem")) (core func $take'))
    (canon thread.yield (core func $thread.yield))
    (core instance $m (instantiate $M (with "" (instance
      (export "new" (func $new'))
      (export "dropped" (func $dropped'))
      (export "echo" (func $echo'))
      (export "take" (func $take'))
      (export "thread.yield" (func $thread.yield))
    ))))
    (func (export "run") async (result u32) (canon lift (core func $m "run")))
  )

  (instance $impl (instantiate $Impl))
  (instance $echo (instantiate $Echo (with "R" (type $impl "R")) (zone)))
  (instance $take (instantiate $Take (with "R" (type $impl "R")) (zone)))
  (instance $driver (instantiate $Driver
    (with "impl" (instance $impl))
    (with "echo" (func $echo "echo"))
    (with "take" (func $take "take"))
  ))
  (func (export "run") (alias export $driver "run"))
)
(assert_return (invoke "run") (u32.const 42))
