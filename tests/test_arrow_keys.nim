
import terminal, os, posix, strutils
import tui/terms

const
  ESC = 0x1B.chr
  CSI = 0x5B.chr

proc keyPressed(): bool =
  var fds: TFdSet
  FD_ZERO(fds)
  FD_SET(0, fds)
  var tv = Timeval(tv_sec: 0.Time, tv_usec: 0.Suseconds)
  return select(1, addr fds, nil, nil, addr tv) > 0

proc main() =
  echo "Testing internal arrow key capture with global Raw mode..."
  echo "Press arrow keys to test. Press 'q' to quit."
  
  # Set raw mode globally
  setRawMode(true)
  
  try:
    while true:
      var c: char
      let n = read(0, addr c, 1)
      if n <= 0: continue
      
      if c == 'q': break
      
      if c == ESC:
        echo "Saw ESC, checking for sequence..."
        # Wait a bit for the rest
        var found = false
        for i in 0..10: # 100ms total
          if keyPressed():
            found = true
            break
          sleep(10)
        
        if found:
          var c1: char
          discard read(0, addr c1, 1)
          if c1 == '[':
            var c2: char
            discard read(0, addr c2, 1)
            case c2
            of 'A': echo "UP ARROW"
            of 'B': echo "DOWN ARROW"
            of 'C': echo "RIGHT ARROW"
            of 'D': echo "LEFT ARROW"
            else: echo "Unknown sequence ESC [ ", c2
          else:
            echo "Saw ESC followed by ", c1
        else:
          echo "Standalone ESC"
      else:
        echo "Key: ", c, " (ord: ", ord(c), ")"
  finally:
    setRawMode(false)
    echo "Restored cooked mode."

main()
