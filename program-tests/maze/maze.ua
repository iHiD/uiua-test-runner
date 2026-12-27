# A small copy of a caller's library, for the tests.
# Each function has a twin that ends in "At" and takes the line of the call.
Interop ~ "interop.ua"

MoveAt ← ◌Interop~Exec "move" ⊙[]
Move ← (MoveAt 0)

TurnLeftAt ← ◌Interop~Exec "turn_left" ⊙[]
TurnLeft ← (TurnLeftAt 0)

TurnRightAt ← ◌Interop~Exec "turn_right" ⊙[]
TurnRight ← (TurnRightAt 0)

CanMoveAt ← ≍"true" Interop~Exec "can_move" ⊙[]
CanMove ← (CanMoveAt 0)
