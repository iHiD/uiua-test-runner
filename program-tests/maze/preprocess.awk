# Uiua gives a function no way to learn the line it was called from.
# So the test runner's build runs this over main.ua, as
#   awk -f preprocess.awk main.ua > the file it will build
# Each of a world's functions has a twin that takes the line, such as MoveAt,
# and this rewrites Move on line 7 into (MoveAt 7). Every line keeps its number.

BEGIN {
  binding = "[ \t]*(←|↚|=)"
  import = "^[ \t]*([A-Za-z]+[ \t]*)?~[ \t]*\"[^\"]*\""
  # After one of these, the letters before it are a different name, such as Move! or Move₂.
  suffix = "^(!|‼|__|₀|₁|₂|₃|₄|₅|₆|₇|₈|₉)"

  folder = ARGV[1]
  if (!sub(/[^\/]*$/, "", folder))
    folder = ""
  while ((getline text < ARGV[1]) > 0) {
    if (text ~ import) {
      file = text
      sub(/^[^"]*"/, "", file)
      sub(/".*$/, "", file)
      read_twins(folder file)
    } else if (text ~ ("^[ \t]*[A-Za-z]+" binding)) {
      # The program has its own function of this name, so its calls are left alone.
      sub(/^[ \t]*/, "", text)
      sub(/[^A-Za-z].*$/, "", text)
      own[text] = 1
    }
  }
  close(ARGV[1])
  for (name in own)
    delete twins[name]
}

# Notes the functions in an imported file that have a twin.
function read_twins(file,    text) {
  while ((getline text < file) > 0) {
    if (text ~ ("^[ \t]*[A-Za-z]+At" binding)) {
      sub(/^[ \t]*/, "", text)
      sub(/At[^A-Za-z].*$/, "", text)
      twins[text] = 1
    }
  }
  close(file)
}

function take(count) {
  out = out substr(rest, 1, count)
  rest = substr(rest, count + 1)
}

# ~ "maze.ua" ~ Move TurnLeft → ~ "maze.ua" ~ Move MoveAt TurnLeft TurnLeftAt
$0 ~ import {
  rest = $0
  out = ""
  match(rest, import)
  take(RLENGTH)
  while (rest != "") {
    if (rest ~ /^#/) {
      take(length(rest))
    } else if (match(rest, /^[A-Za-z]+/)) {
      name = substr(rest, 1, RLENGTH)
      take(RLENGTH)
      if (name in twins && rest !~ suffix)
        out = out " " name "At"
    } else {
      take(1)
    }
  }
  print out
  next
}

{
  rest = $0
  out = ""
  while (rest != "") {
    if (rest ~ /^#/ || rest ~ /^\$\$?( |$)/) {
      # A comment or a raw string, which runs to the end of the line
      take(length(rest))
    } else if (match(rest, /^\$?"(\\.|[^"\\])*"?/)) {
      take(RLENGTH)
    } else if (match(rest, /^@(\\.|.)/) || match(rest, /^\$[A-Za-z]+/)) {
      # A character such as @" or a label such as $Move
      take(RLENGTH)
    } else if (match(rest, /^([A-Za-z]+~)*[A-Za-z]+/)) {
      # A name, with the modules it is reached through, as in Maze~Move
      token = substr(rest, 1, RLENGTH)
      rest = substr(rest, RLENGTH + 1)
      name = token
      sub(/^.*~/, "", name)
      if (!(name in twins) || rest ~ suffix)
        out = out token
      else if (out ~ ("^[ \t]*[A-Za-z]+" binding "[ \t]*$") && rest ~ /^[ \t]*(#|$)/)
        # Step ← Move is a function and Free ← CanMove is a value that is worked out once.
        # Brackets would make both a function, so this one form goes without them.
        out = out token "At " NR
      else
        out = out "(" token "At " NR ")"
    } else {
      take(1)
    }
  }
  print out
}
