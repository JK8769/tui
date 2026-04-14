type
  Listener* = proc() {.gcsafe.}

  Signal*[T] = object
    value: T
    listeners: seq[Listener]

proc newSignal*[T](val: T): Signal[T] =
  result = Signal[T](value: val, listeners: @[])

proc val*[T](s: Signal[T]): T =
  s.value
  
proc `val=`*[T](s: var Signal[T], val: T) =
  if s.value != val:
    s.value = val
    for l in s.listeners:
      l()

proc listen*[T](s: var Signal[T], cb: Listener) =
  s.listeners.add(cb)

# Effect system (autotracking) is more complex to implement in Nim without global state/macros.
# For now, we use explicit `listen`.
