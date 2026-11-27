;; A failed check while lifting arguments is blamed on the caller, although it
;; happens when the callee starts: the caller's zone is locked down, and the
;; callee is never started and keeps working.
(component
  (component $Callee
    (core module $M
      (global $calls (mut i32) (i32.const 0))
      (func (export "f") (param i32)
        (global.set $calls (i32.add (global.get $calls) (i32.const 1)))
      )
      (func (export "calls") (result i32)
        (global.get $calls)
      )
    )
    (core instance $m (instantiate $M))
    (func (export "f") (param "c" char) (canon lift (core func $m "f")))
    (func (export "calls") (result u32) (canon lift (core func $m "calls")))
  )

  (component $Caller
    (import "f" (func $f (param "c" char)))
    (core module $M
      (import "" "f" (func $f (param i32)))
      (func (export "run")
        (call $f (i32.const 0xD800 (; not a char ;)))
      )
    )
    (canon lower (func $f) (core func $f'))
    (core instance $m (instantiate $M (with "" (instance (export "f" (func $f'))))))
    (func (export "run") (canon lift (core func $m "run")))
  )

  (component $Main
    (import "run" (func $run))
    (import "calls" (func $calls (result u32)))
    (core module $M
      (import "" "run" (func $run (result i32)))
      (import "" "calls" (func $calls (result i32)))
      (func (export "main") (result i32)
        (if (i32.ne (call $run) (i32.const 4 (; CANCELLED_BEFORE_RETURNED ;)))
          (then unreachable))
        (call $calls)
      )
    )
    (canon lower (func $run) fallible (core func $run'))
    (canon lower (func $calls) (core func $calls'))
    (core instance $m (instantiate $M (with "" (instance
      (export "run" (func $run'))
      (export "calls" (func $calls'))
    ))))
    (func (export "main") (result u32) (canon lift (core func $m "main")))
  )

  (instance $callee (instantiate $Callee))
  (instance $caller (instantiate $Caller (with "f" (func $callee "f")) (zone)))
  (instance $main (instantiate $Main
    (with "run" (func $caller "run"))
    (with "calls" (func $callee "calls"))
  ))
  (func (export "main") (alias export $main "main"))
)
(assert_return (invoke "main") (u32.const 0))
