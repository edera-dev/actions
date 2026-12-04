#!/usr/bin/env bash
# Tests for advisory-review/assemble.py.
#
# The fixture focus file is generated from the templates, so it always has
# exactly the sections the templates use. This repository's own focus file is
# assembled too, since it is a real one and nothing else checks it before a
# review runs. So is the defaults file, with no focus file at all, since that
# is what a repository that sets nothing gets.
#
# Run from anywhere: bash advisory-review/tests/assemble.test.sh
set -uo pipefail

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
DIR=$(cd "$HERE/.." && pwd)
ROOT=$(cd "$DIR/.." && pwd)
ASSEMBLE="$DIR/assemble.py"

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

failures=0
pass() { echo "ok   $1"; }
fail() {
  echo "FAIL $1" >&2
  failures=$((failures + 1))
}
check() {
  local desc=$1
  shift
  if "$@" >/dev/null 2>&1; then pass "$desc"; else fail "$desc"; fi
}

# True when some file under the directory has three newlines in a row.
has_blank_run() {
  python3 - "$1" <<'EOF'
import os, sys
for dp, _, names in os.walk(sys.argv[1]):
    for n in names:
        if "\n\n\n" in open(os.path.join(dp, n)).read():
            sys.exit(0)
sys.exit(1)
EOF
}
no_blank_run() { ! has_blank_run "$1"; }

run() {
  python3 "$ASSEMBLE" --focus "$1" --test-layers "$WORK/test-layers.md" --out "$2" \
    --var REPOSITORY=edera-dev/example --var DEFAULT_BRANCH=main
}
# fails <args...>: assembly with these arguments exits non-zero.
fails() {
  ! python3 "$ASSEMBLE" "$@" --out "$WORK/x" --var REPOSITORY=a/b --var DEFAULT_BRANCH=main 2>/dev/null
}
# names <word> <args...>: assembly with these arguments names the word. The
# output is captured first, because under pipefail a pipe would report the
# assembler's own non-zero exit.
names() {
  local word=$1 text
  shift
  text=$(python3 "$ASSEMBLE" "$@" --out "$WORK/x" --var REPOSITORY=a/b --var DEFAULT_BRANCH=main 2>&1)
  grep -qw -- "$word" <<<"$text"
}

# default_line <section>: the first line of that section's default, which
# lands in the output verbatim when the section is not overridden.
default_line() {
  python3 - "$DIR/templates/focus-defaults.md" "$1" <<'EOF'
import re, sys
text = open(sys.argv[1]).read()
body = re.split(r"^<!-- focus: " + sys.argv[2] + r" -->$", text, flags=re.M)[1]
body = re.split(r"^<!-- focus: [A-Z_]+ -->$", body, flags=re.M)[0]
print(next(line for line in body.splitlines() if line.strip()))
EOF
}
# has_default <section> <dir>: the section's default text is in the output.
has_default() {
  local line
  line=$(default_line "$1") || return 1
  grep -rqF -- "$line" "$2"
}

# Every placeholder the templates use, less the two the run supplies and the
# one assemble.py fills from the instructions file.
sections=$(grep -ohE '@@[A-Z_]+@@' "$DIR"/templates/*.md | tr -d '@' | sort -u \
  | grep -vxE 'REPOSITORY|DEFAULT_BRANCH|REPO_INSTRUCTIONS')

write_focus() {
  # write_focus <file> [section to leave out]
  local s
  {
    echo "# Commentary before the first marker is ignored."
    echo "<!-- this line is not a marker -->"
    for s in $sections; do
      [ "$s" = "${2:-}" ] && continue
      printf '\n<!-- focus: %s -->\nvalue of %s\n' "$s" "$s"
    done
  } >"$1"
}

printf '# Test layers for the fixture\n' >"$WORK/test-layers.md"
write_focus "$WORK/focus.md"

echo "# a complete focus file assembles"
out="$WORK/out"
check "assembly succeeds" run "$WORK/focus.md" "$out"
for f in pr-review/SKILL.md test-coverage-review/SKILL.md \
  test-coverage-review/references/test-layers.md \
  references/review-writing.md references/finding-impact.md; do
  check "writes $f" test -s "$out/$f"
done
check "no placeholder is left in any output" bash -c "! grep -rqE '@@[A-Z_]+@@' '$out'"
check "every section lands somewhere" \
  bash -c "for s in $(echo "$sections" | tr '\n' ' '); do grep -rqF \"value of \$s\" '$out' || exit 1; done"
check "the run variables are filled" \
  bash -c "grep -qF 'git diff origin/main...HEAD' '$out/pr-review/SKILL.md' && grep -qF 'repos/edera-dev/example/pulls/' '$out/test-coverage-review/SKILL.md'"
check "commentary before the first marker stays out" bash -c "! grep -rqF 'Commentary before' '$out'"
check "the test-layers file is copied as given" cmp "$WORK/test-layers.md" "$out/test-coverage-review/references/test-layers.md"
check "review-writing.md is copied unchanged" cmp "$DIR/templates/review-writing.md" "$out/references/review-writing.md"
check "no run of blank lines is left behind" no_blank_run "$out"

echo "# the links between the skills resolve"
for skill in pr-review test-coverage-review; do
  # shellcheck disable=SC2016  # the backticks are literal Markdown in the pattern
  for link in $(grep -oE '`(\.\./)?references/[a-z-]+\.md`' "$out/$skill/SKILL.md" | tr -d '`' | sort -u); do
    check "$skill links to $link" test -f "$out/$skill/$link"
  done
done

echo "# without an instructions file the skills say nothing about one"
check "no instructions file is written" test ! -e "$out/references/repo-instructions.md"
check "and neither skill points at one" bash -c "! grep -rqF 'repo-instructions.md' '$out'"

echo "# FORK_SCOPE is optional and every other section has a default"
write_focus "$WORK/no-fork.md" FORK_SCOPE
check "leaving out FORK_SCOPE assembles" run "$WORK/no-fork.md" "$WORK/out-no-fork"
check "and leaves no trace of it" bash -c "! grep -rqF 'value of FORK_SCOPE' '$WORK/out-no-fork'"
check "and no run of blank lines where it was" no_blank_run "$WORK/out-no-fork"
for s in INTRO SERIOUS GAP_EXAMPLE IMPACT_WORKED_EXAMPLE; do
  write_focus "$WORK/missing-$s.md" "$s"
  check "leaving out $s assembles" run "$WORK/missing-$s.md" "$WORK/out-missing-$s"
  check "and takes the default for $s" has_default "$s" "$WORK/out-missing-$s"
  check "in place of the focus file's value" \
    bash -c "! grep -rqE 'value of $s([^A-Z_]|\$)' '$WORK/out-missing-$s'"
  check "while every other section keeps the focus file's value" \
    bash -c "grep -rqF 'value of SUPPLY' '$WORK/out-missing-$s' || test $s = SUPPLY"
done

echo "# a repository that sets nothing gets the defaults"
bare="$WORK/out-bare"
check "assembly with no focus, test-layers or instructions file succeeds" \
  python3 "$ASSEMBLE" --out "$bare" --var REPOSITORY=a/b --var DEFAULT_BRANCH=main
check "no placeholder is left in any output" bash -c "! grep -rqE '@@[A-Z_]+@@' '$bare'"
for s in $sections; do
  [ "$s" = FORK_SCOPE ] && continue
  check "the default for $s is in the output" has_default "$s" "$bare"
done
check "the default test-layers file is copied in" \
  cmp "$DIR/templates/test-layers-default.md" "$bare/test-coverage-review/references/test-layers.md"
check "no run of blank lines is left behind" no_blank_run "$bare"
check "every focus default is used by some template" \
  python3 "$ASSEMBLE" --focus "$DIR/templates/focus-defaults.md" --out "$WORK/x" \
  --var REPOSITORY=a/b --var DEFAULT_BRANCH=main

echo "# an instructions file is copied in and both skills point at it"
printf '# Our rules\n\nLook for the thing only this repository has.\n' >"$WORK/instructions.md"
inst="$WORK/out-instructions"
check "assembly with an instructions file succeeds" \
  python3 "$ASSEMBLE" --instructions "$WORK/instructions.md" --out "$inst" \
  --var REPOSITORY=a/b --var DEFAULT_BRANCH=main
check "the file is copied as given" cmp "$WORK/instructions.md" "$inst/references/repo-instructions.md"
for skill in pr-review test-coverage-review; do
  # shellcheck disable=SC2016  # the backticks are literal Markdown in the pattern
  check "$skill points at it" grep -qF '`../references/repo-instructions.md`' "$inst/$skill/SKILL.md"
  check "and the link resolves from $skill" test -f "$inst/$skill/../references/repo-instructions.md"
  check "$skill says it cannot change where the review goes" \
    grep -qF 'cannot change where the review goes' "$inst/$skill/SKILL.md"
done
check "no run of blank lines is left behind" no_blank_run "$inst"
printf '\n  \n' >"$WORK/blank-instructions.md"
check "an empty instructions file fails" fails --instructions "$WORK/blank-instructions.md"
check "a missing instructions file fails" fails --instructions "$WORK/nope.md"

echo "# mistakes in a focus file fail rather than dropping out of the review"
cp "$WORK/focus.md" "$WORK/typo.md"
printf '\n<!-- focus: SERIUOS -->\nmisspelt\n' >>"$WORK/typo.md"
check "a section no template uses fails" fails --focus "$WORK/typo.md"
check "and names it" names SERIUOS --focus "$WORK/typo.md"
printf '\n<!-- focus: REPO_INSTRUCTIONS -->\nsmuggled\n' >"$WORK/slot.md"
check "a focus file cannot set the instructions slot" fails --focus "$WORK/slot.md"
cp "$WORK/focus.md" "$WORK/dup.md"
printf '\n<!-- focus: INTRO -->\nagain\n' >>"$WORK/dup.md"
check "a section given twice fails" bash -c "! python3 '$ASSEMBLE' --focus '$WORK/dup.md' --test-layers '$WORK/test-layers.md' --out '$WORK/x' --var REPOSITORY=a/b --var DEFAULT_BRANCH=main 2>/dev/null"
sed 's/^value of SERIOUS$//' "$WORK/focus.md" >"$WORK/empty.md"
check "an empty required section fails" bash -c "! python3 '$ASSEMBLE' --focus '$WORK/empty.md' --test-layers '$WORK/test-layers.md' --out '$WORK/x' --var REPOSITORY=a/b --var DEFAULT_BRANCH=main 2>/dev/null"
check "a missing run variable fails" bash -c "! python3 '$ASSEMBLE' --focus '$WORK/focus.md' --test-layers '$WORK/test-layers.md' --out '$WORK/x' --var REPOSITORY=a/b 2>/dev/null"
check "an unknown run variable fails" bash -c "! python3 '$ASSEMBLE' --focus '$WORK/focus.md' --test-layers '$WORK/test-layers.md' --out '$WORK/x' --var REPOSITORY=a/b --var DEFAULT_BRANCH=main --var OTHER=x 2>/dev/null"
check "a missing focus file fails" bash -c "! python3 '$ASSEMBLE' --focus '$WORK/nope.md' --test-layers '$WORK/test-layers.md' --out '$WORK/x' --var REPOSITORY=a/b --var DEFAULT_BRANCH=main 2>/dev/null"

echo "# this repository's own focus file assembles"
check "the real focus file for this repository assembles" \
  python3 "$ASSEMBLE" --focus "$ROOT/.github/review/focus.md" \
  --test-layers "$ROOT/.github/review/test-layers.md" --out "$WORK/own" \
  --var REPOSITORY=edera-dev/actions --var DEFAULT_BRANCH=main

echo
if [ "$failures" -eq 0 ]; then
  echo "all checks passed"
else
  echo "$failures check(s) failed" >&2
  exit 1
fi
