;; A trap in a zone locks down only that zone. A caller that lowered the call
;; with `fallible` sees it as cancelled from the callee's side, and later calls
;; into the zone as cancelled before they started. A caller without `fallible`
;; traps.
(component
  (component $Callee
    (core module $M
      (func (export "f") (result i32) unreachable)
    )
    (core instance $m (instantiate $M))
    (func (export "f") async (result u32) (canon lift (core func $m "f")))
  )

  (component $Caller
    (import "f" (func $f async (result u32)))
    (core module $Memory (memory (export "mem") 1))
    (core instance $memory (instantiate $Memory))
    (core module $M
      (import "" "f" (func $f (param i32) (result i32)))
      (import "" "f-async" (func $f-async (param i32) (result i32)))
      (import "" "f-plain" (func $f-plain (result i32)))
      (func (export "run") (result i32)
        ;; the callee traps and its zone is locked down
        (if (i32.ne (call $f (i32.const 0)) (i32.const 4 (; CANCELLED_BEFORE_RETURNED ;)))
          (then unreachable))
        ;; later calls into the zone are cancelled before they start; an
        ;; async call returns the state without creating a subtask
        (if (i32.ne (call $f (i32.const 0)) (i32.const 3 (; CANCELLED_BEFORE_STARTED ;)))
          (then unreachable))
        (if (i32.ne (call $f-async (i32.const 0)) (i32.const 3 (; CANCELLED_BEFORE_STARTED ;)))
          (then unreachable))
        (i32.const 42)
      )
      (func (export "run-plain") (result i32)
        (call $f-plain)
      )
    )
    (canon lower (func $f) fallible (memory (core memory $memory "mem")) (core func $f'))
    (canon lower (func $f) fallible async (memory (core memory $memory "mem")) (core func $f-async'))
    (canon lower (func $f) (core func $f-plain'))
    (core instance $m (instantiate $M (with "" (instance
      (export "f" (func $f'))
      (export "f-async" (func $f-async'))
      (export "f-plain" (func $f-plain'))
    ))))
    (func (export "run") async (result u32) (canon lift (core func $m "run")))
    (func (export "run-plain") async (result u32) (canon lift (core func $m "run-plain")))
  )

  (instance $callee (instantiate $Callee (zone)))
  (instance $caller (instantiate $Caller (with "f" (func $callee "f"))))
  (func (export "run") (alias export $caller "run"))
  (func (export "run-plain") (alias export $caller "run-plain"))
)
(assert_return (invoke "run") (u32.const 42))
(assert_trap (invoke "run-plain") "cannot enter component instance")
