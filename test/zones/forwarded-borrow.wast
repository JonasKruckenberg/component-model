;; A call into a locked-down zone resolves only once the borrows it received
;; are no longer lent to other calls, so a lent handle is never dropped while
;; it is borrowed. Here $D passes $C's borrow on to $J and traps; $C's call
;; resolves when $J returns.
(component
  (component $J
    (type $R' (resource (rep i32)))
    (export $R "R" (type $R'))
    (canon resource.new $R' (core func $resource.new))
    (canon task.return (core func $task.return))
    (core module $M
      (import "" "resource.new" (func $resource.new (param i32) (result i32)))
      (import "" "task.return" (func $task.return))
      (global $released (mut i32) (i32.const 0))
      (func (export "make") (result i32)
        (call $resource.new (i32.const 42))
      )
      ;; hold the borrow until "release" is called
      (func (export "hold") (param i32) (result i32)
        (i32.const 1 (; YIELD ;))
      )
      (func (export "hold-cb") (param i32 i32 i32) (result i32)
        (if (i32.eqz (global.get $released))
          (then (return (i32.const 1 (; YIELD ;)))))
        (call $task.return)
        (i32.const 0 (; EXIT ;))
      )
      (func (export "release")
        (global.set $released (i32.const 1))
      )
    )
    (core instance $m (instantiate $M (with "" (instance
      (export "resource.new" (func $resource.new))
      (export "task.return" (func $task.return))
    ))))
    (func (export "make") (result (own $R)) (canon lift (core func $m "make")))
    (func (export "hold") async (param "r" (borrow $R))
      (canon lift (core func $m "hold") async (callback (core func $m "hold-cb"))))
    (func (export "release") (canon lift (core func $m "release")))
  )

  (component $D
    (import "j" (instance $j
      (export "R" (type $R (sub resource)))
      (export "hold" (func async (param "r" (borrow $R))))
    ))
    (alias export $j "R" (type $R))
    (core module $M
      (import "" "hold" (func $hold (param i32) (result i32)))
      (func (export "forward") (param $h i32)
        ;; pass the borrow on to $J, then trap while it is still lent
        (if (i32.ne (i32.and (call $hold (local.get $h)) (i32.const 0xf)) (i32.const 1 (; STARTED ;)))
          (then unreachable))
        unreachable
      )
    )
    (canon lower (func $j "hold") async (core func $hold'))
    (core instance $m (instantiate $M (with "" (instance (export "hold" (func $hold'))))))
    (func (export "forward") async (param "r" (borrow $R)) (canon lift (core func $m "forward")))
  )

  (component $C
    (import "j" (instance $j
      (export "R" (type $R (sub resource)))
      (export "make" (func (result (own $R))))
      (export "release" (func))
    ))
    (alias export $j "R" (type $R))
    (import "forward" (func $forward async (param "r" (borrow $R))))
    (core module $Memory (memory (export "mem") 1))
    (core instance $memory (instantiate $Memory))
    (core module $M
      (import "" "mem" (memory 1))
      (import "" "make" (func $make (result i32)))
      (import "" "release" (func $release))
      (import "" "forward" (func $forward (param i32) (result i32)))
      (import "" "resource.drop" (func $resource.drop (param i32)))
      (import "" "subtask.drop" (func $subtask.drop (param i32)))
      (import "" "waitable.join" (func $waitable.join (param i32 i32)))
      (import "" "waitable-set.new" (func $waitable-set.new (result i32)))
      (import "" "waitable-set.poll" (func $waitable-set.poll (param i32 i32) (result i32)))
      (import "" "waitable-set.wait" (func $waitable-set.wait (param i32 i32) (result i32)))
      (func (export "run") (result i32)
        (local $h i32) (local $ret i32) (local $subtask i32) (local $ws i32)
        (local.set $h (call $make))

        ;; $D traps while the borrow it received is lent to $J
        (local.set $ret (call $forward (local.get $h)))
        (if (i32.ne (i32.and (local.get $ret) (i32.const 0xf)) (i32.const 1 (; STARTED ;)))
          (then unreachable))
        (local.set $subtask (i32.shr_u (local.get $ret) (i32.const 4)))
        (local.set $ws (call $waitable-set.new))
        (call $waitable.join (local.get $subtask) (local.get $ws))

        ;; the call stays unresolved while $J holds the borrow
        (if (i32.ne (call $waitable-set.poll (local.get $ws) (i32.const 0)) (i32.const 0 (; NONE ;)))
          (then unreachable))

        ;; once $J returns, the call resolves as cancelled and the handle is
        ;; no longer lent
        (call $release)
        (if (i32.ne (call $waitable-set.wait (local.get $ws) (i32.const 0)) (i32.const 1 (; SUBTASK ;)))
          (then unreachable))
        (if (i32.ne (i32.load (i32.const 4)) (i32.const 4 (; CANCELLED_BEFORE_RETURNED ;)))
          (then unreachable))
        (call $subtask.drop (local.get $subtask))
        (call $resource.drop (local.get $h))
        (i32.const 42)
      )
    )
    (canon lower (func $j "make") (core func $make'))
    (canon lower (func $j "release") (core func $release'))
    (canon lower (func $forward) fallible async (core func $forward'))
    (canon resource.drop $R (core func $resource.drop))
    (canon subtask.drop (core func $subtask.drop))
    (canon waitable.join (core func $waitable.join))
    (canon waitable-set.new (core func $waitable-set.new))
    (canon waitable-set.poll (memory (core memory $memory "mem")) (core func $waitable-set.poll))
    (canon waitable-set.wait (memory (core memory $memory "mem")) (core func $waitable-set.wait))
    (core instance $m (instantiate $M (with "" (instance
      (export "mem" (memory $memory "mem"))
      (export "make" (func $make'))
      (export "release" (func $release'))
      (export "forward" (func $forward'))
      (export "resource.drop" (func $resource.drop))
      (export "subtask.drop" (func $subtask.drop))
      (export "waitable.join" (func $waitable.join))
      (export "waitable-set.new" (func $waitable-set.new))
      (export "waitable-set.poll" (func $waitable-set.poll))
      (export "waitable-set.wait" (func $waitable-set.wait))
    ))))
    (func (export "run") async (result u32) (canon lift (core func $m "run")))
  )

  (instance $j (instantiate $J))
  (instance $d (instantiate $D (with "j" (instance $j)) (zone)))
  (instance $c (instantiate $C
    (with "j" (instance $j))
    (with "forward" (func $d "forward"))
  ))
  (func (export "run") (alias export $c "run"))
)
(assert_return (invoke "run") (u32.const 42))
