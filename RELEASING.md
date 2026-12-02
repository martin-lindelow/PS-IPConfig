# Releasing PS-IPConfig

This is the maintainer routine for publishing a new version.

## How the versions fit together

| What | Where the installer gets it |
|------|-----------------------------|
| `PS-IPConfig.ps1`, `PS-IPConfig.ico`, `README.md`, `LICENSE`, `Config.example.json` | The latest release (the tag `v<version>`) |
| English texts (`Languages/en-US`) | The latest release, so they always match the script |
| Other languages (`Languages/<code>`) | The `main` branch, so new and improved translations reach users without a new release |

If a language on `main` lacks a text that the released script uses (or has texts that are new on `main`), the missing texts are shown in English. A language can therefore never break a released script, it can only be partly English.

`Install-PSIPConfig.cmd` is attached to every release. The link below always points to the newest one, so it can be used in the README and elsewhere:

```
https://github.com/martin-lindelow/PS-IPConfig/releases/latest/download/Install-PSIPConfig.cmd
```

The icon `PS-IPConfig.ico` is created by `Tools\New-Icon.ps1`. Change the drawing there and run it again, instead of editing the icon by hand.

## Version numbers

The version is `$ScriptVersion` at the top of `PS-IPConfig.ps1` (`MAJOR.MINOR.PATCH`). The release tag is the version with a `v` in front, e.g. `v1.2.0`.

- **PATCH** (`1.2.0` -> `1.2.1`): bug fixes.
- **MINOR** (`1.2.1` -> `1.3.0`): new features. Old `Config.json` files still work.
- **MAJOR** (`1.3.0` -> `2.0.0`): changes that require users to change their `Config.json` or how they start the script.

Translations do not need a version or a release. Merging them into `main` is enough.

## Routine

1. **On `dev`**: finish the changes and raise `$ScriptVersion` in `PS-IPConfig.ps1`. New texts are added to `Languages/en-US` (and preferably the other languages) in the same change as the code that uses them.
2. **Pull request** from `dev` to `main`, and merge it. The pull request titles become the release notes, so give them clear titles.
3. **Update `main` locally**:

   ```powershell
   git switch main
   git pull
   ```

4. **Create the release**:

   ```powershell
   .\Tools\New-Release.ps1
   ```

   The script stops without changing anything if:
   - you are not on `main`, or `main` differs from GitHub;
   - there are uncommitted changes;
   - the version already has a tag, or is not higher than the latest release;
   - a test fails (both test files, in Windows PowerShell and PowerShell 7).

   Then it shows the version and commit and asks before it creates and pushes the tag.

5. **GitHub Actions** ([release.yml](.github/workflows/release.yml)) starts when the tag is pushed. It checks that the tag matches `$ScriptVersion`, tests the installer, and creates the release with `Install-PSIPConfig.cmd` and generated release notes. Check the result under *Actions* and *Releases* on GitHub. The notes can be edited there afterwards.
6. **Back to `dev`**, and bring it up to date with `main`:

   ```powershell
   git switch dev
   git merge main
   git push
   ```

## If something goes wrong

If the workflow fails (e.g. the tag does not match `$ScriptVersion`), remove the tag, fix the problem through `dev` and `main` as usual, and run `New-Release.ps1` again:

```powershell
git push origin --delete v1.2.0
git tag -d v1.2.0
```

A release that is already published can be deleted on the *Releases* page on GitHub. Delete the tag as above too.
