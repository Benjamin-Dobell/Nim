discard """
  matrix: "--threads:on --mm:orc; --threads:on --mm:arc"
  output: '''
B: caught ValueError 1
B: caught ValueError 2
B: sum 4950
A: caught IOError
main: caught ValueError
'''
"""

# Every thread has its own error flag (`--exceptions:goto`). While one
# thread is propagating an exception, another must neither see that error
# nor lose its own: here thread A is stopped inside a destructor that runs
# while its IOError propagates, and thread B raises, catches and calls procs
# that can raise in the meantime.

import std/[atomics, typedthreads]

var aPropagating, bDone: Atomic[bool]

type Guard = object
  x: int

proc `=destroy`(g: Guard) {.raises: [].} =
  if g.x == 1:
    aPropagating.store(true)
    while not bDone.load: cpuRelax()

proc mayRaise(i: int): int {.raises: [ValueError].} =
  if i < 0: raise newException(ValueError, "negative")
  result = i

proc propagate() {.raises: [IOError].} =
  let g = Guard(x: 1)
  if g.x == 1: raise newException(IOError, "A")

proc threadA() {.thread.} =
  try:
    propagate()
  except IOError:
    echo "A: caught IOError"

proc threadB() {.thread.} =
  while not aPropagating.load: cpuRelax()
  for k in 1..2:
    try:
      discard mayRaise(-k)
    except ValueError:
      echo "B: caught ValueError ", k
  var sum = 0
  try:
    for i in 0..<100: sum += mayRaise(i)
  except ValueError:
    echo "B: wrongly caught ValueError"
  echo "B: sum ", sum
  bDone.store(true)

var a, b: Thread[void]
createThread(a, threadA)
createThread(b, threadB)
joinThreads(a, b)

try:
  discard mayRaise(-1)
except ValueError:
  echo "main: caught ValueError"
