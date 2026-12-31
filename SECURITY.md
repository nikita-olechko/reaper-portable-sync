# Security policy

## Reporting a vulnerability

Report it privately through **Security > Report a vulnerability** on this repository. Please do not open a public issue. Only the latest version on `main` is supported.

## What to know when using these scripts

- A sync stages, commits and pushes everything in the mapped folders. Keep passwords, license files and keys out of them, and keep the repositories private.
- Only map repositories you trust. Synced folders can contain scripts and plugins that REAPER loads.
- These scripts store no credentials. Git and the GitHub CLI handle sign-in.
- With a self-hosted LFS server, use `https` or a private network such as a VPN: the login is sent with every request.
