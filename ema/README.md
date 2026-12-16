# EMA packaging for RevitAddinManager

This folder turns RevitAddinManager into **one `.addin` file and one folder** that the
EMA Addin Launcher can install into every Revit version. Nothing outside `ema\` is
changed, so updates from the original project merge cleanly.

| File | What it does |
|---|---|
| `Build-EmaPackage.ps1` | Builds the loader and every Revit year, packages them in `output\EmaPackage` |
| `Install-Local.ps1` | Installs the package into **your own** Revit add-ins folder for testing (backs up first) |
| `Loader\` | The version-aware loader (`RevitAddinManager.Loader.dll`) |
| `RevitAddinManager.addin` | Manifest that points Revit at the loader |

Neither script writes to a network drive or the add-in registry. Copying to the registry is
always done by hand.

## How it works

```
RevitAddinManager.addin              -> RevitAddinManager\RevitAddinManager.Loader.dll
RevitAddinManager\
    RevitAddinManager.Loader.dll     one loader for every Revit version
    2019\ 2020\ ... 2027\            that year's build + its dependencies
```

When Revit starts, the loader reads the running Revit version and loads the build from
the folder with that year's name. If there is no folder for that year, the user sees one
message ("Add-In Manager is not available for Revit 20xx yet") and Revit carries on.
The loader logs to `%LOCALAPPDATA%\EMA\RevitAddinManager\loader.log`.

The Revit years are read from `AddInManager.sln`: every `Release Rxx` configuration is one
year (`Release R27` -> 2027).

## Branches

| Branch | Rule |
|---|---|
| `dev` | Exact copy of the original project ([chuongmep/RevitAddInManager](https://github.com/chuongmep/RevitAddInManager)). Update it only with GitHub's **Sync fork**. Never commit here. |
| `ema` | `dev` + this folder. All EMA work, builds and releases happen here. |

When syncing on GitHub, always choose **Update branch**, never **Discard commits**.

## Build, test, release

Run from the repository root (`H:\Development Projects\RevitAddinManager`) on the `ema` branch.
If PowerShell refuses to run scripts, first run `Set-ExecutionPolicy -Scope Process Bypass`.

1. **Build** every Revit year. Bump `-AddinVersion` each release so the launcher shows the new version.
   ```powershell
   .\ema\Build-EmaPackage.ps1 -AddinVersion 1
   ```
2. **Test on your PC.** Close Revit first, then:
   ```powershell
   .\ema\Install-Local.ps1
   ```
   Open each Revit version: **Add-Ins > External Tools > Add-in Manager**. Try Add-In Manager
   (Manual Mode) and Bip Checker. If something fails, check `loader.log`.
3. **Copy to the registry by hand**, starting with the registry's **testing** folder:
   - back up the current `RevitAddinManager.addin` and `RevitAddinManager*` folders,
   - copy in `RevitAddinManager.addin` and the `RevitAddinManager` folder from `output\EmaPackage\`,
   - remove any old `RevitAddinManager_<year>` folders (the old per-year layout).
4. **Pilot** with one user through the EMA Addin Launcher, then do the same copy into the
   registry's **production** folder.
   Users get the update automatically because the files on the registry are newer.

## Adding a new Revit version (e.g. Revit 2028)

The loader and the `.addin` file do not change. You only add a 2028 build.

### 1. Get Revit 2028 into the code

**Usually the original project adds it** (as it did for 2027):

1. On GitHub, open [EMA-Engineering-Tech/RevitAddInManager](https://github.com/EMA-Engineering-Tech/RevitAddInManager)
   and click **Sync fork > Update branch** on `dev`. Never click **Discard commits**.
2. Merge it into `ema`:
   ```powershell
   git checkout ema
   ```
   ```powershell
   git fetch origin
   ```
   ```powershell
   git merge origin/dev
   ```
   ```powershell
   git push
   ```

**If the original project has not added it yet**, add it on the `ema` branch yourself:
a `Release R28` (and `Debug R28`) configuration in `AddInManager.sln` and
`AddInManager\RevitAddinManager.csproj`, with `RevitVersion` 2028 and the .NET version Autodesk
uses for Revit 2028, plus any code fixes for API changes. This needs the
`Nice3point.Revit.Api.*` 2028 NuGet packages, which are usually published around the Revit
release. When the original project later adds 2028 too, resolve any merge conflict by taking
their version.

### 2. Build

```powershell
.\ema\Build-EmaPackage.ps1 -AddinVersion 2
```

2028 is picked up from the solution automatically; the table at the end should list it.
If the build asks for a newer Visual Studio or .NET SDK, install it and run again.

### 3. Test

Open Revit 2028 once (so its add-ins folder exists), close it, then:

```powershell
.\ema\Install-Local.ps1 -Years 2027,2028
```

Check Add-in Manager in Revit 2028, and in 2027 to confirm nothing broke.

### 4. Release

Copy to the registry by hand as in **Build, test, release** step 3. The only new thing in the
package is the `2028\` folder. Pilot with one user, then copy to the production folder.

### 5. What users do

- **Revit years they already have** update automatically.
- **Revit 2028:** the launcher only updates Revit years where the add-in is already installed;
  it does not add new years on its own. Each user opens Revit 2028 once, then in the EMA Addin
  Launcher installs (or reinstalls) RevitAddinManager and includes **2028**.

## Troubleshooting

| Problem | Fix |
|---|---|
| `Cannot write to ...\AddInManager\bin` | Revit or Visual Studio still holds files there. Close them, or restart the PC. |
| MSBuild crashes with `Could not load file or assembly 'System.Collections.Immutable'` | Visual Studio is mid-update. Let the Visual Studio Installer finish, then build again. |
| Revit 2027 or newer fails to build | Use the newest Visual Studio (the script picks the newest installed one automatically). |
| Add-in does not appear in Revit | Check `%LOCALAPPDATA%\EMA\RevitAddinManager\loader.log` and that `%AppData%\Autodesk\Revit\Addins\<year>\RevitAddinManager\<year>\` exists. |
