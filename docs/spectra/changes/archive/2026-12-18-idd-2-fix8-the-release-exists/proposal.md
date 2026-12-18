## Summary

Version 0.4.0 is released. The specification no longer says that the check of a real release has to wait, and the texts no longer say that there is no release.

## Problem

The requirement on installing a release says that a signed and notarized release does not exist yet. It exists since 2026-12-18.

## Root Cause

The sentence was written before the release was made.

## Proposed Solution

- The sentence says what was run once with the release of version 0.4.0, and that it is not a test.
- README.md and CHANGELOG.md name the release.

## Success Criteria

- No text says that the release is missing.

## Impact

- Affected specs: claude-code-plugin
- Affected code: README.md, CHANGELOG.md
