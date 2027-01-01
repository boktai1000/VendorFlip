# Publishing VendorFlip on GitHub

This folder is a complete GitHub repository for VendorFlip. **Part 1** puts it on GitHub (once).
**Part 2** publishes a release (every version): GitHub runs the tests, builds the zip and attaches
it, and instawow can then install and update VendorFlip from there.

## What's in the folder

| Path | What it is |
|---|---|
| `VendorFlip\` | The add-on folder, exactly as it goes into `Interface\AddOns`. |
| `README.md` | The repository's front page on GitHub. |
| `CHANGELOG.md` | What changed in each version. Each release's notes come from it. |
| `LICENSE` | The MIT license. |
| `docs\` | This guide, the in-game test checklist (`TESTING.md`), and the front page's screenshot. |
| `tests\` | The automatic tests. GitHub runs them; you don't have to. |
| `tools\build.py` | Builds the release zip. GitHub runs it; you don't have to. |
| `.github\` | GitHub's automation (tests on every push, files for every release) and the bug report form. |
| `.gitignore`, `.gitattributes` | Settings for git. |

You don't need Python or any build tools on your PC: everything that builds or tests runs on
GitHub.

---

## Part 1: Put it on GitHub (once)

### Step 1: Extract the folder

Extract `VendorFlip-github-repo.zip` into a folder of its own, outside the game, for example
`Documents\GitHub\`. You get `Documents\GitHub\VendorFlip\` with `README.md`, `VendorFlip`,
`docs`, `.github` and the rest inside. (Yes, the add-on folder sits inside a folder of the same
name: the outer one is the repository.)

### Step 2: Add a screenshot for the front page

1. In game, open the auction house with VendorFlip showing some deals. Other players' names show
   through the window, so stand somewhere quiet.
2. Press `Win`+`Shift`+`S` and drag a box around the VendorFlip window.
3. Click the Snipping Tool notification, then save the picture as
   `Documents\GitHub\VendorFlip\docs\images\vendorflip.png` (exactly that name, PNG).

Rather not? Open `README.md` in Notepad and delete the line that starts with
`![The VendorFlip window`.

### Step 3: Create the repository and upload the files

**Option A: GitHub Desktop (recommended)**

1. Install [GitHub Desktop](https://desktop.github.com) and sign in with your GitHub account.
2. **File > Add local repository...**, choose `Documents\GitHub\VendorFlip`. GitHub Desktop says
   it isn't a Git repository yet: click **create a repository**.
3. In **Create a new repository**: Name `VendorFlip`. Leave "Initialize this repository with a
   README" unticked, Git ignore **None**, License **None** (the folder has its own). Click
   **Create repository**.
4. If the **Changes** tab on the left still lists files: type `VendorFlip 2.2.0` in the Summary
   box and click **Commit to main**.
5. Click **Publish repository**. Name `VendorFlip`, description
   `Vendor flips for WoW Forever: buys auction house items that merchants pay more for.`
   **Untick "Keep this code private"**, then click **Publish repository**.

**Option B: command line (if you have git), in PowerShell**

First create an empty repository named `VendorFlip` on <https://github.com/new> (Public; no
README, .gitignore or license). Then:

```powershell
cd "$HOME\Documents\GitHub\VendorFlip"
git init -b main
git add -A
git commit -m "VendorFlip 2.2.0"
git remote add origin https://github.com/boktai1000/VendorFlip.git
git push -u origin main
```

(With GitHub CLI you can skip creating it on the website: `gh repo create VendorFlip --public
--source . --push` instead of the last two lines.)

**Option C: in the browser only**

Create an empty repository named `VendorFlip` on <https://github.com/new> (Public; no README,
.gitignore or license). On its page, click **uploading an existing file**, drag in everything from
`Documents\GitHub\VendorFlip` (all files and folders, including `.github`), then click **Commit
changes**. Afterwards, check that the repository page lists the `.github` folder; without it the
automation won't run (then use Option A).

### Step 4: Check that it worked

- <https://github.com/boktai1000/VendorFlip> shows the README with your screenshot.
- The **Actions** tab shows a **Tests** run. After a minute or two it has a green check. (If the
  Actions tab asks whether to enable workflows, enable them.)

The workflows ask GitHub only for the permissions they need; you don't have to change any
repository settings.

### Step 5: Fill in the About box (optional, makes it findable)

On the repository page, click the gear next to **About**:

- **Description:** `Vendor flips for WoW Forever: buys auction house items that merchants pay more for.`
- **Topics:** `world-of-warcraft`, `wow-addon`, `wow-forever`, `auction-house`, `lua`
- Untick **Packages** and **Deployments** (they stay empty).

Also optional: **Settings > General > Social preview**, upload the screenshot. It's shown when
someone shares the link.

---

## Part 2: Publish a release

### Before every release

1. **The version number, the same in both places:**
   - `VendorFlip\VendorFlip.toc`: `## Version: 2.2.1`
   - `VendorFlip\Core.lua`, near the top: `ns.VERSION = "2.2.1"`
2. **A section in `CHANGELOG.md`**, at the top under the introduction: `## 2.2.1 - <date>`, then
   what changed. It becomes the release notes.
3. **Commit and push.** GitHub Desktop: Summary `VendorFlip 2.2.1`, **Commit to main**, then
   **Push origin**.
4. **Wait for the green check** of that push's Tests run (Actions tab).

For **2.2.0** all of this is already done: go straight to "Publish".

Version numbers: a fix raises the last number (2.2.1), a new feature the middle one (2.3.0), a
big change the first (3.0.0).

### Publish

1. On the repository page, click **Releases** (right side), then **Draft a new release**.
2. **Tag:** type `v2.2.0` and choose **Create new tag: v2.2.0 on publish**. Target: `main`.
3. **Title:** `VendorFlip 2.2.0`.
4. **Description:** leave it empty. GitHub fills it in from `CHANGELOG.md` a minute after you
   publish. (If you type something, your text is kept instead.)
5. Leave **Set as the latest release** ticked and **Set as a pre-release** unticked. Click
   **Publish release**.
6. Open the **Actions** tab: a **Release** run starts. When it has a green check (about a
   minute), the release lists `VendorFlip-2.2.0.zip` and `release.json` under **Assets**, and the
   description is filled in. (Publishing can start two Release runs; the second one simply
   attaches the same files again.)

**Or from the command line:** `git tag v2.2.0`, then `git push origin v2.2.0`. The Release run
then creates the release by itself, with the notes from `CHANGELOG.md`. In GitHub Desktop:
**History** tab, right-click the newest commit, **Create Tag...**, `v2.2.0`, then **Push origin**.

### Install it with instawow

- **The first time:** `instawow install --replace github:boktai1000/VendorFlip`. `--replace` is
  needed once, because the VendorFlip folder you have now was installed by hand. Your settings
  are kept (they're in the WTF folder, not the add-on folder).
- **From then on:** `instawow update` installs each new release.

instawow shows the version as the tag (`v2.2.0`). It recognizes Forever by the `_forever_` folder,
and `release.json` tells it the zip is for Forever.

### Test versions (pre-releases)

Use a version with a dash, the same in both files and in the tag: `2.3.0-beta.1`, tag
`v2.3.0-beta.1`. When publishing on github.com, tick **Set as a pre-release** (a pushed tag with
a dash is marked as one automatically). `instawow update` ignores pre-releases. To try one with
instawow: `instawow install --replace "github:boktai1000/VendorFlip#any_release_type"`.

### When Claude sends you a new version

1. Replace the files in the add-on folder `Documents\GitHub\VendorFlip\VendorFlip\` with the ones
   from the new zip. Leave everything else as it is, unless updated files come along.
2. Check the two version lines and `CHANGELOG.md` (normally updated already).
3. Commit, push, wait for the green check, publish (above).

---

## If something goes wrong

**The Release run failed (red X).** Click the run, then the red step: the message says why.

| Message | Fix |
|---|---|
| `the tag v2.2.1 does not match the version in the files` | Set the version lines to the tag's version, or use the tag of the version in the files. |
| `version mismatch: VendorFlip.toc says ..., Core.lua says ...` | Put the same version in both. |
| `CHANGELOG.md has no '## 2.2.1' section` | Add the section. |
| `FAIL  <test name>` in "Run the tests" | Don't release. Send Claude the test's name and the line under it. |

To try again after fixing files: commit and push the fix, then delete the release (open it,
**Delete**) and its tag (Releases page, **Tags**, then the tag's **...** menu, **Delete tag**),
and publish again. If nothing needed fixing (GitHub had a hiccup): **Actions > Release > Run
workflow**, enter the tag, **Run workflow**.

**instawow reports that no files match.** Check that the release lists both `release.json` and
the zip under Assets (the Release run may still be running). If it does, install with
`"github:boktai1000/VendorFlip#any_flavour"`.

**instawow says "package folders conflict with 'VendorFlip'".** Add `--replace`: the folder was
installed by hand.

**You need to attach a zip by hand** (Actions unavailable). Take the build from the latest green
Tests run: **Actions**, click the run, **Artifacts**, `VendorFlip-build-N`. That download already
holds the `VendorFlip` folder; rename it to `VendorFlip-2.2.1.zip` and attach it to the release.
If you ever zip by hand instead, use 7-Zip: Windows PowerShell's `Compress-Archive` writes
backslashes into the zip, and instawow then can't find the add-on.
