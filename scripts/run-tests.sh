#!/usr/bin/env bash
set -euo pipefail

# Usage: scripts/run-tests.sh [options] [xcodebuild args...]
#
# By default only problems are shown: build errors, failed tests and their details, and a one-line
# result. Everything xcodebuild prints is still saved to $LOG_FILE (default build/test.log).
# The exit status is xcodebuild's either way.
#
#   -v, --verbose         Show xcodebuild's whole output (through xcpretty if installed)
#                         instead. No log file is written.
#   -s, --summary         After the run, also print the result bundle's test summary
#                         (xcrun xcresulttool get test-results summary). Needs Xcode 16 or later.
#   -o, --summary-only    Do not run anything: print that summary for the result bundle of the
#                         previous run ($RESULT_BUNDLE, default build/TestResults.xcresult) and exit.
#   -w, --write-coverage  Enable code coverage (-enableCodeCoverage YES) and write the report for
#                         $COVERAGE_TARGET (default MLXServerManager.app) to $COVERAGE_LOG
#                         (default coverage.log).
#   -h, --help            Show this help.
#
# Any other argument is passed to xcodebuild, e.g. -only-testing:MLXServerManagerTests/ServerLifecycleCoordinatorTests.

usage() {
  awk '/^# Usage:/ { p = 1 } p && !/^#/ { exit } p' "$0" | sed 's/^# \{0,1\}//'
}

VERBOSE=0
SUMMARY=0
SUMMARY_ONLY=0
WRITE_CODE_COVERAGE=0
ARGS=()
for arg in "$@"; do
  case "$arg" in
    -v|--verbose) VERBOSE=1 ;;
    -s|--summary) SUMMARY=1 ;;
    -o|--summary-only) SUMMARY_ONLY=1 ;;
    -w|--write-coverage) WRITE_CODE_COVERAGE=1 ;;
    -h|--help) usage; exit 0 ;;
    *) ARGS+=("$arg") ;;
  esac
done
# `${ARGS[@]+...}` keeps an empty array from tripping `set -u` on the bash 3.2 macOS ships.
set -- ${ARGS[@]+"${ARGS[@]}"}

# Run from the repository root regardless of where the script is invoked.
cd "$(dirname "$0")/.."

PROJECT="${PROJECT:-MLXServerManager.xcodeproj}"
SCHEME="${SCHEME:-MLXServerManager}"
DERIVED_DATA="${DERIVED_DATA:-build/DerivedData}"
RESULT_BUNDLE="${RESULT_BUNDLE:-build/TestResults.xcresult}"
COVERAGE_TARGET="${COVERAGE_TARGET:-MLXServerManager.app}"
COVERAGE_LOG="${COVERAGE_LOG:-coverage.log}"

print_summary() {
  if [[ ! -d "$RESULT_BUNDLE" ]]; then
    echo "error: no result bundle at $RESULT_BUNDLE (run the tests first)." >&2
    return 1
  fi
  xcrun xcresulttool get test-results summary --path "$RESULT_BUNDLE"
}

write_code_coverage() {
  if [[ ! -d "$RESULT_BUNDLE" ]]; then
    echo "error: no result bundle at $RESULT_BUNDLE (run the tests first)." >&2
    return 1
  fi
  mkdir -p "$(dirname "$COVERAGE_LOG")"
  xcrun xccov view --report --files-for-target "$COVERAGE_TARGET" "$RESULT_BUNDLE" > "$COVERAGE_LOG"
}

# Must come before the preflight and the `rm -rf` below, which would delete the bundle.
if [[ "$SUMMARY_ONLY" == 1 ]]; then
  if [[ $# -gt 0 ]]; then
    echo "note: --summary-only does not run xcodebuild; ignoring: $*" >&2
  fi
  print_summary
  exit 0
fi

mkdir -p build
rm -rf "$RESULT_BUNDLE"

XCODEBUILD=(
  xcodebuild test
  -project "$PROJECT"
  -scheme "$SCHEME"
  -destination 'platform=macOS'
  -derivedDataPath "$DERIVED_DATA"
  -resultBundlePath "$RESULT_BUNDLE"
)
if [[ "$WRITE_CODE_COVERAGE" == 1 ]]; then
  XCODEBUILD+=(-enableCodeCoverage YES)
fi
XCODEBUILD+=(CODE_SIGNING_ALLOWED=NO)

# Keeps lines that describe a problem, plus the indented detail lines that follow them
# (Swift Testing's expectation breakdown, the "Failing tests:" list, the failed build commands).
filter_issues() {
  awk '
    # Log lines from the app and macOS ("date time name[pid:tid] ..."), where tests provoke errors
    # on purpose. Crashes still show. `next` alone keeps any detail block open.
    /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9] [0-9:.+-]+ [^[]+\[[0-9]+:[0-9]+\] / &&
    !/[Ff]atal|[Cc]rash|Terminating/ { next }
    /Test run with/ { detail = 0; next }   # reported once, by the summary below
    / error: |: error:|: note: in expansion of macro|recorded an issue|failed after|Test Case .* failed|fatal error|crashed/ ||
    /\*\* (BUILD|TEST) FAILED \*\*|^Failing tests:|^The following build commands failed|^Testing failed/ {
      print; fflush(); detail = 1; next
    }
    detail && (/^[[:space:]]/ || /^↳/) { print; fflush(); next }
    { detail = 0 }
  '
}

if [[ "$VERBOSE" == 0 ]]; then
  LOG_FILE="${LOG_FILE:-build/test.log}"
  echo "Running tests. Full log: $LOG_FILE" >&2

  set +e
  "${XCODEBUILD[@]}" "$@" 2>&1 | tee "$LOG_FILE" | filter_issues
  status="${PIPESTATUS[0]}"
  set -e

  # One-line result from the log: Swift Testing's run summary and/or XCTest's executed count.
  grep -E "Test run with .* (passed|failed)|Executed [0-9]+ tests?," "$LOG_FILE" | tail -n 2 || true
  if [[ "$status" -eq 0 ]]; then
    echo "All tests passed."
  else
    echo "Tests failed (exit $status). Details: $LOG_FILE, $RESULT_BUNDLE" >&2
  fi
elif command -v xcpretty >/dev/null 2>&1; then
  set +e
  "${XCODEBUILD[@]}" "$@" | xcpretty
  status="${PIPESTATUS[0]}"
  set -e
else
  set +e
  "${XCODEBUILD[@]}" "$@"
  status=$?
  set -e
fi

# Printed whether or not the tests passed; a failure to read the bundle never masks the test result.
if [[ "$SUMMARY" == 1 ]]; then
  echo "" >&2
  echo "Test summary ($RESULT_BUNDLE):" >&2
  print_summary || echo "note: could not read the test summary from $RESULT_BUNDLE." >&2
fi

if [[ "$WRITE_CODE_COVERAGE" == 1 ]]; then
  echo "" >&2
  if write_code_coverage; then
    echo "Code coverage written to $COVERAGE_LOG." >&2
  else
    echo "note: could not write code coverage from $RESULT_BUNDLE." >&2
  fi
fi

exit "$status"

