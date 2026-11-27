;; Lockdown finds the calls into an instance directly, not through its threads.
;; Here "wait" exits without calling task.return, so its call has no thread
;; left; when "fail" locks down the zone, the call is still cancelled.
(component
  (component $Callee
    (core module $M
      (func (export "wait"))
      (func (export "fail") unreachable)
    )
    (core instance $m (instantiate $M))
    (func (export "wait") async (canon lift (core func $m "wait") async))
    (func (export "fail") async (canon lift (core func $m "fail")))
  )

  (component $Caller
    (import "wait" (func $wait async))
    (import "fail" (func $fail async))
    (core module $Memory (memory (export "mem") 1))
    (core instance $memory (instantiate $Memory))
    (core module $M
      (import "" "mem" (memory 1))
      (import "" "wait" (func $wait (result i32)))
      (import "" "fail" (func $fail (result i32)))
      (import "" "waitable.join" (func $waitable.join (param i32 i32)))
      (import "" "waitable-set.new" (func $waitable-set.new (result i32)))
      (import "" "waitable-set.wait" (func $waitable-set.wait (param i32 i32) (result i32)))
      (func (export "run") (result i32)
        (local $ret i32) (local $ws i32)
        (local.set $ret (call $wait))
        (if (i32.ne (i32.and (local.get $ret) (i32.const 0xf)) (i32.const 1 (; STARTED ;)))
          (then unreachable))
        (local.set $ws (call $waitable-set.new))
        (call $waitable.join (i32.shr_u (local.get $ret) (i32.const 4)) (local.get $ws))
        (drop (call $fail))
        (if (i32.ne (call $waitable-set.wait (local.get $ws) (i32.const 0)) (i32.const 1 (; SUBTASK ;)))
          (then unreachable))
        (i32.load (i32.const 4))
      )
    )
    (canon lower (func $wait) fallible async (core func $wait'))
    (canon lower (func $fail) fallible async (core func $fail'))
    (canon waitable.join (core func $waitable.join))
    (canon waitable-set.new (core func $waitable-set.new))
    (canon waitable-set.wait (memory (core memory $memory "mem")) (core func $waitable-set.wait))
    (core instance $m (instantiate $M (with "" (instance
      (export "mem" (memory $memory "mem"))
      (export "wait" (func $wait'))
      (export "fail" (func $fail'))
      (export "waitable.join" (func $waitable.join))
      (export "waitable-set.new" (func $waitable-set.new))
      (export "waitable-set.wait" (func $waitable-set.wait))
    ))))
    (func (export "run") async (result u32) (canon lift (core func $m "run")))
  )

  (instance $callee (instantiate $Callee (zone)))
  (instance $caller (instantiate $Caller
    (with "wait" (func $callee "wait"))
    (with "fail" (func $callee "fail"))
  ))
  (func (export "run") (alias export $caller "run"))
)
(assert_return (invoke "run") (u32.const 4 (; CANCELLED_BEFORE_RETURNED ;)))
