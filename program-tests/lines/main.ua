~ "maze.ua" ~ CanMove Move TurnLeft
Steps ← 2
Walk ← ⍥Move
Turn ← (
  TurnLeft
  TurnLeft
)
Walk Steps
Free ← CanMove
Turn
⍥(&p "pass") 2
