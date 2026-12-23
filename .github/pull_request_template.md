## What this changes and why

<!-- The problem first, then the change. One logical change per pull request. -->

## How it was checked

- [ ] The base branch is `next`
- [ ] `apps/apple/script/verify_swift.sh --changed` passes (add `--core` before it when `apps/apple/core` changed); the hosted gate runs everything
- [ ] `apps/apple/script/verify_static_gates.sh` passes
- [ ] A user-facing change has a test that fails without it
- [ ] No credentials, email addresses, or personal paths (contact goes through the lorvex.app pages)

See [`apps/apple/docs/CONTRIBUTING.md`](../apps/apple/docs/CONTRIBUTING.md) for the build, test, and style rules.
