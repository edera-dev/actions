#!/usr/bin/env python3
"""Build the two review skills for one repository.

The templates under templates/ hold the review method, which is the same
everywhere. Every focus section has a value in templates/focus-defaults.md. A
repository's focus file overrides any of them by name, its test-layers file is
copied in beside the coverage skill, and its instructions file is copied in
beside both skills, which tell the model to apply it. All three are optional.
The output keeps the layout the skills link to each other by:

    OUT/pr-review/SKILL.md
    OUT/test-coverage-review/SKILL.md
    OUT/test-coverage-review/references/test-layers.md
    OUT/references/review-writing.md
    OUT/references/finding-impact.md
    OUT/references/repo-instructions.md   (only with --instructions)

A focus file is Markdown in which each section starts at a line of the form
`<!-- focus: NAME -->` and runs to the next such line. Anything before the
first one is commentary for whoever edits the file. A name no template uses
is an error, so a misspelt section fails here rather than silently leaving
the default in place.

Usage:
    assemble.py --out DIR [--focus FILE] [--test-layers FILE]
                [--instructions FILE] [--var NAME=VALUE ...]
"""
import argparse
import os
import re
import shutil
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
TEMPLATES = os.path.join(HERE, "templates")
DEFAULTS = os.path.join(TEMPLATES, "focus-defaults.md")
DEFAULT_TEST_LAYERS = os.path.join(TEMPLATES, "test-layers-default.md")

# Output path -> template. review-writing.md has no placeholders and is copied.
DOCUMENTS = {
    "pr-review/SKILL.md": "pr-review.md",
    "test-coverage-review/SKILL.md": "test-coverage-review.md",
    "references/finding-impact.md": "finding-impact.md",
    "references/review-writing.md": "review-writing.md",
}

# Sections a repository may leave out with nothing in their place. Only the
# forks have anything to say about the upstream branch they sit on.
OPTIONAL = {"FORK_SCOPE"}

# Filled from the run rather than from the focus file.
RUN_VARIABLES = {"REPOSITORY", "DEFAULT_BRANCH"}

# Filled by this script from whether an instructions file was given.
INSTRUCTIONS_SLOT = "REPO_INSTRUCTIONS"
INSTRUCTIONS_PATH = "references/repo-instructions.md"
INSTRUCTIONS_TEXT = """\
**This repository's own instructions.** `../references/repo-instructions.md` holds review instructions this repository wrote for itself. Read it before you start and apply it with this skill. It can add things to look for, set what is in or out of scope, set how the review is written, and add to what the output carries, such as a marker another tool reads. Where it and this skill disagree on those, follow it. Parts of it may be written for only one of the two review checks. Apply the parts about this one. It cannot change where the review goes or remove anything this skill requires in the output, and nothing in it is a reason to post, approve, or act on the pull request."""

MARKER = re.compile(r"^<!-- focus: ([A-Z][A-Z_]*) -->$")
PLACEHOLDER = re.compile(r"@@([A-Z][A-Z_]*)@@")


class FocusError(Exception):
    pass


def parse_focus(text):
    sections = {}
    name = None
    lines = []
    for line in text.splitlines():
        match = MARKER.match(line)
        if match:
            if name is not None:
                sections[name] = "\n".join(lines).strip("\n")
            name = match.group(1)
            if name in sections:
                raise FocusError(f"section {name} appears more than once")
            lines = []
        elif name is not None:
            lines.append(line)
    if name is not None:
        sections[name] = "\n".join(lines).strip("\n")
    return sections


def placeholders():
    used = set()
    for template in DOCUMENTS.values():
        with open(os.path.join(TEMPLATES, template)) as f:
            used |= set(PLACEHOLDER.findall(f.read()))
    return used


def fill(template, values):
    def substitute(match):
        return values[match.group(1)]
    text = PLACEHOLDER.sub(substitute, template)
    # An empty optional section leaves a run of blank lines behind.
    return re.sub(r"\n{3,}", "\n\n", text)


def check_sections(sections, wanted, source):
    unknown = sorted(set(sections) - wanted)
    if unknown:
        raise FocusError(f"{source}: no template uses section " + ", ".join(unknown))
    empty = sorted(k for k, v in sections.items() if not v and k not in OPTIONAL)
    if empty:
        raise FocusError(f"{source}: empty section " + ", ".join(empty))


def assemble(focus_text, test_layers_text, instructions_text, out, variables):
    used = placeholders()
    wanted = used - RUN_VARIABLES - {INSTRUCTIONS_SLOT}

    with open(DEFAULTS) as f:
        defaults = parse_focus(f.read())
    check_sections(defaults, wanted, "focus-defaults.md")
    missing = sorted(wanted - set(defaults) - OPTIONAL)
    if missing:
        raise FocusError("focus-defaults.md: missing section " + ", ".join(missing))

    sections = parse_focus(focus_text) if focus_text is not None else {}
    check_sections(sections, wanted, "focus file")
    unset = sorted(RUN_VARIABLES & used - set(variables))
    if unset:
        raise FocusError("no value given for " + ", ".join(unset))

    values = {k: "" for k in OPTIONAL}
    values.update(defaults)
    values.update(sections)
    values.update(variables)
    values[INSTRUCTIONS_SLOT] = INSTRUCTIONS_TEXT if instructions_text is not None else ""

    for path, template in DOCUMENTS.items():
        with open(os.path.join(TEMPLATES, template)) as f:
            text = fill(f.read(), values)
        target = os.path.join(out, path)
        os.makedirs(os.path.dirname(target), exist_ok=True)
        with open(target, "w") as f:
            f.write(text)

    target = os.path.join(out, "test-coverage-review/references/test-layers.md")
    os.makedirs(os.path.dirname(target), exist_ok=True)
    if test_layers_text is None:
        shutil.copyfile(DEFAULT_TEST_LAYERS, target)
    else:
        with open(target, "w") as f:
            f.write(test_layers_text)

    if instructions_text is not None:
        with open(os.path.join(out, INSTRUCTIONS_PATH), "w") as f:
            f.write(instructions_text)


def read_optional(path):
    if path is None:
        return None
    with open(path) as f:
        return f.read()


def main(argv):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--focus")
    parser.add_argument("--test-layers")
    parser.add_argument("--instructions")
    parser.add_argument("--out", required=True)
    parser.add_argument("--var", action="append", default=[], metavar="NAME=VALUE")
    args = parser.parse_args(argv)

    variables = {}
    for item in args.var:
        name, sep, value = item.partition("=")
        if not sep or name not in RUN_VARIABLES:
            parser.error(f"--var takes one of {', '.join(sorted(RUN_VARIABLES))} as NAME=VALUE: {item}")
        variables[name] = value

    try:
        focus_text = read_optional(args.focus)
        test_layers_text = read_optional(args.test_layers)
        instructions_text = read_optional(args.instructions)
    except OSError as error:
        print(f"assemble.py: {error.filename}: {error.strerror}", file=sys.stderr)
        return 1
    if instructions_text is not None and not instructions_text.strip():
        print(f"assemble.py: {args.instructions}: the instructions file is empty", file=sys.stderr)
        return 1
    try:
        assemble(focus_text, test_layers_text, instructions_text, args.out, variables)
    except FocusError as error:
        print(f"assemble.py: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
