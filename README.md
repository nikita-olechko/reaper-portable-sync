# reaper-portable-sync

Keep [REAPER](https://www.reaper.fm/) set up the same way on every machine. Settings folders (FX chains, track templates, samples, plugins and so on) and projects each live in their own Git repository, and actions inside REAPER sync them.

- **Sync config**: pulls and pushes every folder you list, one after another or all at once.
- **Sync project**: pulls and pushes one project. Audio and video go through Git LFS.
- **Add project**: creates a project folder, a private GitHub repository for it and the mapping between them.

Your mappings and settings live in a `config/` folder that this repository ignores. It can be a private repository of your own, so a new machine needs one command to catch up.

This is an independent project, not affiliated with or endorsed by Cockos.

## Requirements

- REAPER, ideally a [portable install](https://www.reaper.fm/download.php) (tick "Portable install" in the installer)
- [Git](https://git-scm.com/downloads)
- [Git LFS](https://git-lfs.com/)
- [GitHub CLI](https://cli.github.com/), signed in with `gh auth login`, for adding projects

Works on Windows and macOS. On macOS, `brew install git git-lfs gh` installs the tools, and the syncs open in Terminal.

## First machine

1. Clone this repository into REAPER's `Scripts` folder. The resource folder is the one holding `reaper.ini` (in REAPER: *Options > Show REAPER resource path*).

   ```powershell
   cd C:\REAPER\Scripts
   git clone https://github.com/nikita-olechko/reaper-portable-sync
   cd reaper-portable-sync
   ```

2. Run the bootstrap script. It checks the tools, creates `config/` from the examples and registers the actions.

   ```powershell
   powershell -ExecutionPolicy Bypass -File bootstrap.ps1
   ```

   On macOS: `./bootstrap.sh`

3. List the folders to sync in `config/sync-mappings.txt` (see [Adding a config folder](#adding-a-config-folder)).

4. Optional but recommended: make `config/` a private repository, so your other machines can use it.

   ```powershell
   cd config
   git init -b main
   git add .
   git commit -m "Add REAPER sync config"
   gh repo create my-reaper-config --private --source . --push
   ```

5. Restart REAPER. The actions appear in the action list as `Script: sync-config.lua`, `Script: sync-project.lua` and `Script: add-project.lua`, ready for a shortcut or toolbar button.

## Every other machine

Install REAPER and the requirements, clone this repository into `Scripts` as above, then:

```powershell
powershell -ExecutionPolicy Bypass -File bootstrap.ps1 -ConfigRepo https://github.com/your-user/my-reaper-config -Sync
```

`-Sync` (`--sync` on macOS) opens the config sync straight away, which clones every mapped folder. Projects are cloned the first time you pick them in **Sync project**.

On macOS: `./bootstrap.sh --sync https://github.com/your-user/my-reaper-config`

Plugins are built for one system. If you use both Windows and macOS, keep `UserPlugins` out of the shared mappings.

## Adding a config folder

1. Create an empty private repository for it, for example `gh repo create reaper-fx-chains --private`.
2. Add a line to `config/sync-mappings.txt`. The folder is relative to the REAPER resource folder.

   ```
   FXChains: https://github.com/your-user/reaper-fx-chains
   ```

3. Run **sync-config**. Existing files are committed and pushed. If the repository already has files, the two are merged.

GitHub rejects files over 100 MB outside Git LFS. For folders with samples or plugins, add a `.gitattributes` to the folder before the first sync:

```
*.wav filter=lfs diff=lfs merge=lfs -text
*.dll filter=lfs diff=lfs merge=lfs -text
*.vst3 filter=lfs diff=lfs merge=lfs -text
```

Most plugins and sample libraries may not be redistributed, so keep those repositories private.

## Adding a project

Run **add-project** and enter a name. It creates `Projects/reaper-projects-<name>`, a private GitHub repository of the same name and an entry in `config/project-mappings.txt`. Save your `.rpp` in that folder, then run **sync-project**.

To add a project that already has a repository, add a line to `config/project-mappings.txt` yourself. Subfolders work:

```
reaper-projects-my-song: https://github.com/your-user/reaper-projects-my-song
Album\reaper-projects-track-one: https://github.com/your-user/reaper-projects-track-one
```

If you move a project into a subfolder, the next sync updates its mapping, and your other machines offer to move their copy too.

WAV, MP4, MOV and GIF files are tracked with Git LFS automatically. To keep very large files out of a repository instead, run `add-large-to-gitignore.bat <repo folder> <size in GB>` (`.sh` on macOS).

## Git LFS storage

LFS files go to GitHub by default, which needs no setup.

> [!IMPORTANT]
> Running your own Git server for LFS files is recommended. GitHub's free LFS storage and bandwidth are limited, and audio uses them up quickly. Once they run out, LFS files stop syncing until you pay for more or, for bandwidth, until the next month. See [GitHub's LFS billing](https://docs.github.com/en/billing/concepts/product-billing/git-lfs).

A [Gitea](https://about.gitea.com/) server on a NAS or any always-on computer is enough. Commits stay on GitHub; only the LFS files move. Set the server in `config/settings.ini`:

```ini
[lfs]
	server = https://gitea.example.com
	owner = your-gitea-user
```

- Each sync commits a `.lfsconfig` that points the repository at `<server>/<owner>/<repository>`, and creates that Gitea repository (private) when it is missing.
- Git asks for the Gitea login once and stores it in your credential manager.
- An unreachable server never blocks commits. The sync shows a warning, and the next one uploads what is missing. Until then, other machines get small pointer files in place of the audio.

## Updating

```powershell
git -C C:\REAPER\Scripts\reaper-portable-sync pull
```

Syncing never updates these scripts by itself.

## Layout

| Path | Purpose |
| --- | --- |
| `bootstrap.ps1`, `bootstrap.sh` | Set up a machine |
| `sync-config`, `sync-project`, `add-project` | The actions: `.lua` runs in REAPER, `.bat` (Windows) and `.sh` (macOS) in a console |
| `startup.lua`, `install-startup` | Register the actions when REAPER starts |
| `add-large-to-gitignore` | Keep oversized files out of a repository |
| `lib/` | Shared helpers |
| `lfs/` | Git LFS transfers and the optional Gitea server |
| `examples/` | Templates for `config/` |
| `config/` | Your mappings and settings (ignored by Git) |
| `tests/` | Smoke tests |

## License

[MIT](LICENSE)
