# Contributing

Issues and pull requests are welcome. For larger changes, open an issue first.

## Development

Work on a clone outside your real REAPER install. The tests build throwaway REAPER folders in the temp directory and use local bare repositories, so they never touch your projects or GitHub.

```powershell
# Windows, with Pester 5 or later (Lua on PATH enables the Lua tests)
Invoke-Pester tests
Invoke-ScriptAnalyzer -Path . -Recurse -Settings ./PSScriptAnalyzerSettings.psd1
```

```bash
# macOS or Linux, with lua, luacheck and shellcheck
tests/smoke.sh
luacheck .
shellcheck *.sh tests/*.sh
```

## Guidelines

- PowerShell must run on Windows PowerShell 5.1, and Lua on the version built into REAPER (5.4).
- Batch files need CRLF line endings; `.gitattributes` takes care of it.
- Never put personal repository addresses, server addresses or paths in tracked files. They belong in `config/`.
- Commit messages describe the change in the code, in the imperative: "Add retry to LFS upload".
- Add a line under *Unreleased* in `CHANGELOG.md` for changes users will notice.
