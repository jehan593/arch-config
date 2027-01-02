# Arch configuration

**Check Git history before every change.** Read the commit messages and diffs
that explain the affected behavior. Check the tests and the owner's standing
preferences to see which failures earlier fixes prevent and why alternatives
were dropped. Revisit a decision or retry a discarded approach only when the
owner asks or new evidence warrants it. Explain what changed and verify that
the earlier failures stay fixed.

Keep changes proportional to the task. Reuse existing configuration and shared
helpers. Never duplicate a workflow or add speculative fallbacks, abstractions
or recovery paths. Preserve safeguards for user data, later edits and failed
installs. Review the diff and remove unnecessary changes. Leave working code
alone when the only benefit is fewer lines.

## Current implementations only

Never add or retain backward compatibility code for superseded implementations.
Remove obsolete branches, aliases, paths, file formats, migrations and cleanup
steps when replacing an implementation. Update callers, tests and documentation
in the same change. Keep backup, recovery and reset behavior for the current
implementation. Leave files from retired implementations untouched. If the
owner authorizes a one-time migration, back up the data, convert it outside the
repository and verify that the current implementation can use it.

## Reviews

For project-wide reviews, check both twin projects and all three external
references. For focused reviews, use the relevant projects. Read the scripts,
settings and tests behind each recommendation. Keep reviews read-only unless
changes are requested. Do not run upstream scripts during a review.

## Twin projects

Treat these as peers of arch-config. Compare recent changes and shared
behavior across platforms. Flag fixes worth porting in either direction
and explain where Arch Linux or Cinnamon calls for different behavior.

- [windows-config](https://github.com/jehan593/windows-config) covers shared app policies, dotfiles, update commands, tunnel management and reset behavior.
- [termux-config](https://github.com/jehan593/termux-config) covers Bash startup, shell helpers, updates and tests.

## External references

Use these projects to evaluate ideas and trade-offs for this setup.

- [privacy-settings](https://github.com/StellarSand/privacy-settings) covers browser and application privacy settings.
- [privacy.sexy](https://github.com/undergroundwires/privacy.sexy) covers Linux privacy scripts, side effects and ways to undo changes.
- [LinUtil](https://github.com/ChrisTitusTech/linutil) covers Arch provisioning, package management and maintenance.

## Verification

Run `bash -n` on each changed Bash file and use the [offline tests](README.md#offline-tests)
for behavior changes. Use the isolated installer test for setup and reset.
Distinguish simulated results from checks on the live machine.

Check whether a suggestion works on Arch with the installed desktop and app
versions. Distinguish a matching configuration file from a verified effect.
Explain the practical benefit, side effects and how to undo each proposed change.
Link to local code and the revision reviewed in each project when possible.
