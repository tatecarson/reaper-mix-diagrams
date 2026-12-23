# Installing MUS 109 Mix Diagrams

These steps get the MUS 109 Mix Diagrams panel running in REAPER on your own Mac or Windows computer. They take about 15 minutes and need an internet connection. You don't need to have used ReaPack or any REAPER extension before.

You'll install three things, in this order:

1. **ReaPack**, a free package manager for REAPER. You install it once by hand.
2. **ReaImGui**, the free extension that draws the panel. ReaPack installs it for you.
3. **MUS 109 Mix Diagrams**, the course tool. Step 4 adds it to REAPER's action list with ReaPack, which also installs updates; step 5 loads a ZIP by hand instead.

You need **REAPER 7 or newer**. If you have an older REAPER, download the current version from [reaper.fm](https://www.reaper.fm/download.php) and install it over your existing copy first.

## Before you start: which files to download

Extensions for REAPER come in one file per type of computer, and you have to download the one that matches your REAPER. Find your computer in this table:

| Your computer | How to check | ReaPack file |
|---|---|---|
| Mac with Apple silicon (M1, M2, and later) | Apple menu > About This Mac lists **Chip** | `reaper_reapack-arm64.dylib` |
| Mac with an Intel processor | Apple menu > About This Mac lists **Processor** | `reaper_reapack-x86_64.dylib` |
| Windows, 64-bit (almost every Windows computer) | Start > Settings > System > About, **System type** says 64-bit and x64-based processor | `reaper_reapack-x64.dll` |
| Windows on an ARM processor (some newer laptops, such as those with a Snapdragon chip) | **System type** says ARM-based processor | Depends on which REAPER you installed. The name under its desktop icon tells you: `reaper_reapack-x64.dll` for **REAPER (x64)**, `reaper_reapack-arm64ec.dll` for **REAPER (arm64)**. Both work with the tool. |

The file has to match REAPER, not just your computer. These match unless you went out of your way to install a different REAPER, such as choosing "Open using Rosetta" for REAPER on an Apple silicon Mac or installing 32-bit REAPER on Windows. If you're not sure, the tool tells you: once you've run it (step 4 or 5), its setup message ends with a line like `Found: REAPER 7.82/macOS-arm64, ReaImGui not installed.` The part after the slash is REAPER's type:

| After the slash | REAPER type | ReaPack file |
|---|---|---|
| `macOS-arm64` | Mac, Apple silicon | `reaper_reapack-arm64.dylib` |
| `OSX64` | Mac, Intel (or Rosetta) | `reaper_reapack-x86_64.dylib` |
| `x64` | Windows 64-bit | `reaper_reapack-x64.dll` |
| `win11-arm64ec-beta` | Windows, ARM | `reaper_reapack-arm64ec.dll` |
| nothing after the number | Windows 32-bit | `reaper_reapack-x86.dll` |

## Step 1: install ReaPack

1. Go to [reapack.com](https://reapack.com/) and download the file for your computer from the table above. On a Mac it's under **macOS**; on Windows it's under **Windows**.
2. In REAPER, choose **Options > Show REAPER resource path in explorer/finder...**. A Finder or File Explorer window opens on REAPER's resource folder.
3. In that folder, open the **UserPlugins** folder.
4. Move the file you downloaded into **UserPlugins**. Put it directly inside UserPlugins, not in a folder within it, and don't rename it.
5. Quit REAPER and open it again.
6. When REAPER opens, ReaPack shows its **Manage repositories** window. The list already includes **ReaTeam Extensions**, which is where ReaImGui comes from. Click **OK**.
7. Check that REAPER now has an **Extensions > ReaPack** menu. If it does, ReaPack is installed.

### On a Mac, if ReaPack doesn't appear

Macs block files downloaded from the internet until you approve them. ReaPack's own guide says that on macOS Catalina and newer you may need to allow it once:

1. Open REAPER once with ReaPack in UserPlugins (you did this in step 5). If macOS shows a warning that it can't open `reaper_reapack-arm64.dylib` (or the x86_64 file), close the warning.
2. Open **System Settings > Privacy & Security** and scroll down. You should see a note about the ReaPack file with an **Open Anyway** button (on older macOS, it's **System Preferences > Security & Privacy** and the button says **Allow Anyway**).
3. Click it, confirm with your password if asked, and restart REAPER. If REAPER asks again whether to open the file, choose **Open**.

If you're comfortable with Terminal, this does the same thing as Open Anyway. It removes the "downloaded from the internet" mark from the file. Quit REAPER first, then run (use `x86_64` instead of `arm64` on an Intel Mac):

```sh
xattr -d com.apple.quarantine ~/Library/Application\ Support/REAPER/UserPlugins/reaper_reapack-arm64.dylib
```

You only do this for ReaPack. Files that ReaPack downloads for you, including ReaImGui, don't get the mark.

## Step 2: install ReaImGui with ReaPack

1. In REAPER, choose **Extensions > ReaPack > Browse packages...**.
2. In the **Filter** box at the top, type `ReaImGui`.
3. Find the package named **ReaImGui: ReaScript binding for Dear ImGui**, from the **ReaTeam Extensions** repository. Right-click it and choose **Install** followed by a version number (for example, Install v0.10.0.5).
4. Click **Apply** at the bottom right. ReaPack downloads ReaImGui.
5. ReaPack shows a notice: "One or more native REAPER extensions were installed. These newly installed files won't be loaded until REAPER is restarted." Click **OK**, then close the Browse packages window.

## Step 3: restart REAPER

Quit REAPER and open it again. ReaImGui only loads when REAPER starts.

## Step 4: install MUS 109 Mix Diagrams with ReaPack

This is the usual way to install the tool, and the way to get updates. ReaPack downloads its scripts into REAPER's Scripts folder and adds them to the action list for you. If you can't use ReaPack, or you unzipped the course ZIP by hand, see step 5 instead.

1. In REAPER, choose **Extensions > ReaPack > Import repositories...**.
2. Paste this address into the box and click **OK**:

   ```
   https://raw.githubusercontent.com/tatecarson/reaper-mix-diagrams/main/index.xml
   ```

3. The window closes without a message. To check that it worked, choose **Extensions > ReaPack > Manage repositories...**: the list includes **MUS109**. Click **OK** to close it.
4. Choose **Extensions > ReaPack > Browse packages...**, type `MUS109` in the **Filter** box, right-click **MUS 109 Mix Diagrams** and choose **Install** followed by a version number (for example, Install v0.0.3), then click **Apply** at the bottom right. ReaPack downloads the tool and its files and shows a **Transaction report** that starts "All done!". Click **OK**, then close the Browse packages window.
5. Choose **Actions > Show action list...**, type `MUS109` in the **Filter** box, select **Script: MUS109_Mix_Diagrams.lua** and click **Run**. The panel opens. You don't need a Load ReaScript step: ReaPack added the action.

**Script: MUS109_Check_Setup.lua** is in the action list too; see "Check your setup" below. When Tate announces an update, choose **Extensions > ReaPack > Synchronize packages** to install it.

## Step 5: load and run MUS 109 Mix Diagrams from the ZIP

Use this if you prefer the course ZIP, if ReaPack couldn't download the tool, or if you received a copy of the folder from someone.

1. Unzip the MUS 109 Mix Diagrams download. You get a folder that contains `MUS109_Mix_Diagrams.lua` and several other `.lua` files.
2. Move that whole folder somewhere it will stay. A good place is the **Scripts** folder inside REAPER's resource folder (**Options > Show REAPER resource path in explorer/finder...**, then open **Scripts**). Keep all the `.lua` files, and `mus109_dynamic_contour.jsfx`, together in one folder. The tool needs every one of them, and it looks for them next to `MUS109_Mix_Diagrams.lua`.
3. In REAPER, choose **Actions > Show action list...**.
4. Click **New action...** at the bottom of the action list and choose **Load ReaScript...**.
5. Go to the folder from step 2, select `MUS109_Mix_Diagrams.lua`, and click **Open**. The tool now appears in the action list as **Script: MUS109_Mix_Diagrams.lua**.
6. Select it and click **Run** (or **Run/close**, which also closes the action list). The MUS 109 Mix Diagrams panel opens.

You only load the script once. Next time, open **Actions > Show action list...**, type `MUS109` in the **Filter** box, and run it from there. You can also give it a keyboard shortcut or toolbar button, like any other action.

If you move the tool's folder later, REAPER loses track of it. Load it again from the new place (steps 3 to 5).

## Check your setup

Do this in week 1, before the first diagram assignment. **MUS 109 Check Setup** is a second small script that comes with the tool. It doesn't need ReaImGui, so you can run it at any point, even when the panel won't open.

1. In REAPER, choose **Actions > Show action list...** and type `MUS109` in the **Filter** box.
2. Select **Script: MUS109_Check_Setup.lua** and click **Run**. It is already in the list if you installed with ReaPack (step 4). If you installed the ZIP by hand (step 5) and it isn't listed, click **New action...** > **Load ReaScript...**, choose `MUS109_Check_Setup.lua` in the tool's folder and click **Open**.

A message says **PASS** or **FAIL**. Each line that says FAIL has a **Fix** and names the part of this page with more help. Fix them, then run the check again. A line that says SKIP is checked once the problem above it is fixed.

It looks at your REAPER version, ReaImGui and its `imgui.lua` helper file, the tool's own files, and whether REAPER can save files (in your project's folder, or a temporary folder if you haven't saved the project yet). If a file is missing, the Fix tells you to reinstall the package with ReaPack when ReaPack installed the script, or to unzip the course download again when it didn't.

**To ask for help**, send Tate the whole report. It's in the **ReaScript console output** window that opens with the message. Close the message. On a Mac, click inside that window and press **Cmd+A** then **Cmd+C**. On Windows, **right-click** inside that window, choose **Select All**, then press **Ctrl+C** (Ctrl+A doesn't work there). Paste into your email or message.

## If you see a setup message

When something is missing, the tool shows a message titled **MUS 109 Mix Diagrams** instead of opening. The last line always says what it found, for example `Found: REAPER 7.82/macOS-arm64, ReaImGui not installed.` Find the first line of your message below.

### "MUS 109 Mix Diagrams needs the free ReaImGui extension."

REAPER didn't load ReaImGui. Check these in order:

- **Did you restart REAPER after installing ReaImGui?** ReaImGui only loads when REAPER starts (step 3).
- **Is ReaPack installed?** If there's no **Extensions > ReaPack** menu, go back to step 1.
- **Is ReaImGui installed?** Open **Extensions > ReaPack > Browse packages...** and filter for `ReaImGui`. An `i` in the first column means it's installed. If the column is empty, install it again (step 2) and restart REAPER.
- **On a Mac, did macOS block it?** If ReaImGui is installed but still doesn't load, see "On a Mac, if ReaPack doesn't appear" in step 1. The steps are the same for the ReaImGui file.

If none of these work, use the manual install below.

### "MUS 109 Mix Diagrams needs ReaImGui 0.10 or newer."

ReaImGui is installed but is too old. Update it:

1. Choose **Extensions > ReaPack > Synchronize packages**. This updates every package ReaPack installed, including ReaImGui.
2. If the message comes back, open **Extensions > ReaPack > Browse packages...**, filter for `ReaImGui`, right-click it and choose **Update to** (or **Install**) followed by the newest version number, then click **Apply**.
3. Restart REAPER and run the tool again.

If the message ends with a **Details:** line that starts with `module 'imgui' not found`, ReaImGui itself is new enough but a helper file is missing. This usually happens after a manual install. Copy `imgui.lua` as described in step 3 of the manual install below, or reinstall ReaImGui with ReaPack.

### "MUS 109 Mix Diagrams needs REAPER 7.0 or newer."

Your REAPER is older than version 7. Download the current version from [reaper.fm](https://www.reaper.fm/download.php) and install it over your existing copy. Your settings, ReaPack, and ReaImGui are kept. Then run the tool again.

### Other problems

- **Extensions > ReaPack is missing after you installed ReaPack.** Check that the file is directly inside **UserPlugins**, has its original name, and matches your REAPER (see the tables at the top). A browser sometimes adds a number when you download a file twice, such as `reaper_reapack-x64 (1).dll`; rename it back. ReaPack's guide also notes that if you've customized REAPER's menus, the ReaPack submenu may be missing. Its commands are still in the action list (type `ReaPack` in the Filter box).
- **The tool's panel doesn't open and nothing happens.** Open the action list and check that **Script: MUS109_Mix_Diagrams.lua** is still listed. If it isn't, or if REAPER shows an error that it can't find a file, load the script again from where its folder is now.
- **REAPER won't open on a Windows ARM laptop, and an error says VCRUNTIME140.dll was not found.** The ARM version of REAPER needs a free Microsoft component that some computers don't have yet. Download and run [Microsoft's Visual C++ Redistributable for ARM64](https://aka.ms/vs/17/release/vc_redist.arm64.exe), then open REAPER again. Or install the regular Windows 64-bit (x64) REAPER instead, which also runs on these laptops, and use `reaper_reapack-x64.dll`.

## Manual install: copying ReaImGui yourself

Use this only if ReaPack can't install ReaImGui on your computer. You copy two files by hand: the ReaImGui extension, and a small helper file called `imgui.lua` that the tool loads. ReaPack normally puts both in place for you.

### 1. Get the files

Download them from the [ReaImGui releases page](https://codeberg.org/cfillion/reaimgui/releases) (use the newest release; the tool needs 0.10 or newer), or use the copies in the course download if they're included.

| Your REAPER | Extension file |
|---|---|
| Mac, Apple silicon (`macOS-arm64`) | `reaper_imgui-arm64.dylib` |
| Mac, Intel or Rosetta (`OSX64`) | `reaper_imgui-x86_64.dylib` |
| Windows 64-bit (`x64`) | `reaper_imgui-x64.dll` |
| Windows, ARM (`win11-arm64ec-beta`) | `reaper_imgui-x64.dll` (ReaImGui has no ARM build for Windows, and ReaPack installs the x64 file there too) |

`imgui.lua` isn't listed with the release downloads. Get it from the ReaImGui source for the same version, for example [shims/imgui.lua for v0.10.0.5](https://codeberg.org/cfillion/reaimgui/raw/v0.10.0.5/shims/imgui.lua). In your browser, use File > Save Page As (or right-click the link and choose to save it) and save it as `imgui.lua`.

### 2. Copy the extension into UserPlugins

1. Quit REAPER.
2. Open REAPER's resource folder. If REAPER is closed, you can find it here:
   - **Mac:** in Finder, choose **Go > Go to Folder...** and enter `~/Library/Application Support/REAPER`.
   - **Windows:** open REAPER, choose **Options > Show REAPER resource path in explorer/finder...**, then quit REAPER.
3. Copy the extension file into the **UserPlugins** folder. Don't rename it.

### 3. Copy imgui.lua into Scripts/ReaTeam Extensions/API

ReaImGui expects its helper files in a fixed place inside the resource folder: **Scripts > ReaTeam Extensions > API**. The tool asks ReaImGui for this folder and loads `imgui.lua` from it.

1. In the resource folder, open **Scripts**. Make a folder named exactly `ReaTeam Extensions` if there isn't one, and inside it a folder named exactly `API`.
2. Copy `imgui.lua` into **API**.

When you're done, the resource folder contains:

```
REAPER resource folder
├── UserPlugins
│   └── reaper_imgui-arm64.dylib      (or reaper_imgui-x86_64.dylib, or reaper_imgui-x64.dll)
└── Scripts
    └── ReaTeam Extensions
        └── API
            └── imgui.lua
```

### 4. On a Mac, let macOS open the extension

Because you downloaded the extension with a browser, macOS blocks it until you approve it. Follow "On a Mac, if ReaPack doesn't appear" in step 1, with the ReaImGui file in place of the ReaPack file. In Terminal, the command is:

```sh
xattr -d com.apple.quarantine ~/Library/Application\ Support/REAPER/UserPlugins/reaper_imgui-arm64.dylib
```

(Use `reaper_imgui-x86_64.dylib` on an Intel Mac.)

### 5. Start REAPER and run the tool

Open REAPER and run MUS 109 Mix Diagrams (step 4 or step 5 above). A manual install doesn't update itself. If the tool later asks for a newer ReaImGui, download and copy both files again, or install ReaPack so it can keep ReaImGui up to date.

## Where these steps come from

Checked on 2026-11-15 against:

- [ReaPack downloads](https://reapack.com/) and the [ReaPack user guide](https://reapack.com/user-guide) (ReaPack 1.2.6), plus ReaPack's source for its default repositories, the Browse packages buttons and the restart notice.
- The ReaTeam Extensions [package index](https://github.com/ReaTeam/Extensions/raw/master/index.xml), for which files ReaPack installs for ReaImGui 0.10.0.5 and where they go.
- The [ReaImGui source](https://codeberg.org/cfillion/reaimgui) (v0.10.0.5): `ImGui_GetBuiltinPath` returns the resource folder's `Scripts/ReaTeam Extensions/API`.
- The [REAPER ReaScript API](https://www.reaper.fm/sdk/reascript/reascripthelp.html), for the version strings in the "Found:" line.
- Apple's [Safely open apps on your Mac](https://support.apple.com/en-us/102445) and [Mac computers with Apple silicon](https://support.apple.com/en-us/116943), and Microsoft's [32-bit and 64-bit Windows FAQ](https://support.microsoft.com/en-us/windows/experience/compatibility/32-bit-and-64-bit-windows-frequently-asked-questions).
- REAPER 7.82 for macOS, for the menu names, and an existing ReaPack install of ReaImGui on a Mac, for the installed file locations.
- 2026-12-20: ReaPack 1.2.6 on macOS and REAPER 7.86 for the ReaPack install path (step 4) and its file locations. `tools/reapack_trial.sh` trial-installed the package in a private REAPER; it also installed over the internet from GitHub on 2026-12-21. On 2026-12-21 step 4 was also clicked through by hand on macOS in a private REAPER: Import repositories, Browse packages > right-click Install v0.0.1 > Apply, and running the panel from the action list. Windows was not tried (see [REAPACK.md](REAPACK.md)).
