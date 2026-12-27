# Passes each call of one of the world's functions to the engine, and returns the reply.
# INTEROP_CALLS and INTEROP_REPLIES hold the paths of the two named pipes.
Calls ← &fc &var "INTEROP_CALLS"
Replies ← &fo &var "INTEROP_REPLIES"

# The function's name, the line of main.ua that made the call, a list of boxed strings → the value of the reply.
# It stops the program if the engine replies with an error, or says the scenario is complete.
Exec ← |3.1 (
  ⊂⊙(⊂□°⋕)□
  &w ⊂⊙@\n /◇$"_\t_" ⊙Calls
  ▽⊸≠@\n &ru "\n" Replies
  ⊃(↙|↘+1) ⊸(˜⊗@\t)
  ⍥(&exit 0) ⊸≍"done"
  ⍥(&exit 1) ¬≍"ok"
)

◌Exec "program_started" 0 []
