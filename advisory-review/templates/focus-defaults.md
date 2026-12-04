# Focus defaults

The value of every focus section a repository does not set. A repository's
focus file overrides these one section at a time, and its instructions file
adds to the result. Each section starts at its `<!-- focus: NAME -->` line and
runs to the next one. `FORK_SCOPE` has no default and is left out when a
repository does not set it.

<!-- focus: INTRO -->
Other people and systems depend on what this repository produces, so judge each change by what it does to them, not by how the code reads.

<!-- focus: SERIOUS -->
## 1. Serious defects

Read the surrounding file, not just the hunk. Most false alarms, and most missed findings, come from judging a change without its context.

**Untrusted input trusted too early.** A value from a request, a file, the network, an environment variable, or another process used as a length, an index, a path, a command, or a query before anything checks it. Follow new external data to where it is used.

**A control that silently does nothing.** A flag, option, or configuration field that is accepted, reported as applied, and never reaches the code that would act on it. Trace each new knob to the thing it is supposed to change. A false success is worse than an error.

**Lost failure signal.** An error swallowed into a success return, a failure that leaves a status reporting healthy, or a step that fails without failing its job.

**Validation in the wrong place.** A check on one path only, when another path reaches the same consumer without it.

**Compatibility.** An input, output, field, default, or file format renamed, removed, or changed in a way that an existing caller, a stored value, or an older peer reads differently.

**Persistence and restart.** State written non-atomically, a format changed without a migration, or cleanup that runs on the happy path only.

**Concurrency.** A race between a check and the use it guards, shared state changed without synchronization, or a lock held across a blocking call.

**Secrets.** A credential, token, or key logged, embedded in an error, written somewhere others can read, or committed.

**Privilege.** A permission, capability, or scope widened, or a gate that defaults to allow.

<!-- focus: SUPPLY -->
## 2. Supply chain

Real, but rarely as serious as the defects above. Label these **Supply chain** so severity reads honestly.

An unpinned or floating action, image, or dependency ref, especially in a job that holds secrets or write permissions. A dependency added without obvious need. A checksum changed with no explanation.

**On a version bump, check the call sites still match the new interface.** Read the bumped dependency's interface at the new ref and compare it to what the caller passes. A dropped input or option often warns rather than fails, and the feature it drove stops working while CI stays green.

<!-- focus: SKIPPED_TEST_FORMS -->
A test removed, skipped, or added to a skip list, an assertion deleted or commented out, a flaky test muted rather than fixed, or a CI step made to continue on error.

<!-- focus: SUPPRESSION_FORMS -->
A lint disabled, a warning silenced, or an error swallowed: an ignored return value, an empty catch or except block, a `|| true`, or a loop that continues past a failure.

<!-- focus: RIGHT_LEVEL -->
Logic a unit test can cover should not need an end-to-end run, and a failure that exists only end to end is not caught by a unit test.

<!-- focus: NO_TEST_LAYER -->
Some behaviour needs real credentials, real hardware, or a real external service to exercise. Say so, and name what a user would see if it were wrong.

<!-- focus: OUT_OF_SCOPE -->
Style, naming, formatting, import order, comment wording, and anything a formatter or linter in this repository already catches.

<!-- focus: CALIBRATION_COST -->
a missed defect that reaches users costs much more.

<!-- focus: CANNOT_CHECK_EXAMPLE -->
I could not run the tests in this environment, so I am reading the code path

<!-- focus: IMPLICATION_EXAMPLE -->
"Existing configuration files that still set the old key fail to load after this change" does.

<!-- focus: SERIOUS_DEFINITION -->
a security problem, corrupted or lost data, materially wrong output, a control or feature that silently does nothing, a broken compatibility contract, or something that misleads an operator or engineer about the state of the system

<!-- focus: SAY_WHAT_HAPPENS -->
the option is accepted and has no effect; existing configuration files fail to load after the upgrade; the error is logged and the job reports success; the credential appears in the log

<!-- focus: WRITE_BAD -->
`load()` reads `timeout_secs` from the parsed table, and the previous version of the parser read `timeout`, and this change removes the fallback branch, which means the value...

<!-- focus: WRITE_GOOD -->
A configuration file written before this change loses its timeout on upgrade. `load()` now reads only `timeout_secs`, so a file that still sets `timeout` gets the default with no warning, and requests that were allowed to run long start to fail. Reading the old key as a fallback, or rejecting it with a message, fixes it.

<!-- focus: CLEAN_EXAMPLE -->
A dependency bump with no call-site changes. Nothing concerning.

<!-- focus: OUTPUT_EXAMPLE -->
One problem I think should be fixed before merge: the request path is used without validation. The missing timeout test can follow.

**Serious: a request can read files outside the data directory.**

Any client can read any file the service can read by sending a path with `../` in it. `serve_file()` in `src/files.rs:88` joins the request path onto the data directory and opens the result without checking that it stays inside.

Resolving the joined path and rejecting it unless it starts with the data directory fixes it. The upload handler in the same file already does this.

**The new timeout option is not tested.**

Nothing fails if `request_timeout` stops being read, because no test sets it. A test that sets a short timeout against a slow handler and asserts that the request fails would catch that.

<!-- focus: UNKNOWN_EXAMPLE -->
The new handler logs the full request headers at debug level. I could not find a caller that sends a credential in a header, so I could not establish an exposure. No change requested.

<!-- focus: IMPACT_WORKED_EXAMPLE -->
The upgrade drops the configured timeout, so the service falls back to the default. Requests that the operator allowed to run long now fail partway through, and nothing in the logs says the configured value was ignored.

<!-- focus: HOW_WRONG -->
- What input, state, or sequence would make the new code do the wrong thing? Where does that input come from?
- What happens on the failure path: the error, the timeout, the missing file, the rejected request, the second call, a restart partway through?
- If this is a bug fix, what exactly was the bug, and what test would have failed before the fix?
- If a default or a format changed, who reads the old one? Stored data, an existing configuration, an older client?
- If code moved or gained a new caller, does it still hold where it now runs?

<!-- focus: WHERE_TO_LOOK -->
- the tests next to the changed code, and in its neighbours;
- the repository's integration or end-to-end tests for the same feature;
- the CI workflows under `.github/workflows/`, to see which of those tests actually run on a pull request;
- tests the PR itself adds or changes.

<!-- focus: PROPORTIONATE -->
Do not ask for an end-to-end run for a one-line fix a unit test covers, and do not ask for a unit test that would have to fake everything around it to say anything.

<!-- focus: CONDITIONAL_EXAMPLE -->
"After an upgrade, a configuration file that still sets the old key loads with the default timeout, and long requests start to fail" names the condition and the result. "This could cause issues after an upgrade" names neither.

<!-- focus: TWO_SHAPES -->
- **The missing check is at a different layer than the code.** A change whose only realistic failure is in the configuration that feeds it, or one that only shows when a service restarts. Say which layer, and why the natural one would not see it.
- **Only one path is exercised.** The code takes a different path per platform, backend, or mode, and the tests reach one of them. Check which ones CI runs on a pull request before assuming a path is covered.

<!-- focus: SMALLEST_LAYER -->
Pick the smallest layer that catches the failure. Unit for logic and parsing. Integration where a fake or a temporary directory is enough. End to end only when the failure exists only on a live system. Do not default to end to end.

<!-- focus: COVER_BAD -->
The tests cover this. `test_load_new_key` loads a file with the new key, `test_load_missing` loads an empty file, and `test_load_invalid` loads a file with a negative value...

<!-- focus: COVER_GOOD -->
The parser tests cover the new key, a missing key, and an invalid value.

<!-- focus: CLEAN_NOTHING -->
Nothing here needs a test. It's a rename plus a doc fix.

<!-- focus: GAP_EXAMPLE -->
One gap the current tests don't cover. I'd add it with this PR, since it's the upgrade path.

**A configuration file written before this change silently loses its timeout.**

Requests the operator allowed to run long start to fail after the upgrade. A file that still sets `timeout` now loads with the default, because `load()` reads only `timeout_secs` and nothing warns about the old key.

The new test only parses a file written with the new key, so it passes either way. A case in `config.rs` that parses the old key and asserts it is either honoured or rejected with a message would catch this.
