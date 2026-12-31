# Arch configuration

## Current implementations only

Never add or retain backward compatibility code for superseded implementations.
Remove obsolete branches, aliases, paths, file formats, migrations and cleanup
steps when replacing an implementation. Update callers, tests and documentation
in the same change. Keep backup, recovery and reset behavior for the current
implementation. Leave files from retired implementations untouched.

## Reviews

For project-wide reviews, check both twin projects and all three external
references. For focused reviews, use the relevant projects. Read the scripts
or settings behind each recommendation.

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

Check whether a suggestion works on Arch with the installed desktop and app
versions. Distinguish a matching configuration file from a verified effect.
Explain the practical benefit, side effects and how to undo each proposed change.
Link to local code and the revision reviewed in each project when possible.
