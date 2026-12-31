// coding:UTF-8
far-bisect — binary search across Far Manager builds to pinpoint when a
behavior changed or a regression was introduced.

Requirements:
  - Far Manager >= 3.0.5186 (mf.AddExitHandler)
  - Plugins: LuaMacro, ArcLite
  - Lua modules: far2.simpledialog, far2.settings
  - Optional (for Internet mode): LuaJIT FFI, wget.exe, or LuaSec
  - Optional (for LuaFAR plugins): versions.cfg and lua-binaries.7z

Default hotkey: CtrlAltF1 (in Shell area).


1. The main dialog
==================

  ╔═══════ Bisect Far builds ════════╗
  ║ [x] Automatic operation          ║ Do not prompt whether a build is "good" or "bad".
                                       If Far.exe exits with code 99 (farbisect.AUTO_GOOD),
                                       the build is treated as "good"; otherwise "bad".

  ║ Builds: (•) x86  ( ) x64         ║ Architecture to test: x86 (32-bit) or x64 (64-bit).

  ║ Which builds to test:            ║ Lower bound for the builds to include in the search.
  ║ ................................↓║ Several milestone options are available.

  ║ Command line arguments:          ║ Command line arguments for Far.exe (Far.exe itself
  ║ ................................↓║ is inserted by the script).

  ║ Command line Macro code:         ║ Macro code passed on the command line. Neither the
  ║ ................................↓║ "lua:" / "macro:post " prefix nor surrounding double
                                       quotes are needed (the script adds and escapes them;
                                       ignored for builds < 1515; uses "macro:post " for
                                       builds 1515..3879 and "lua:" for builds >= 3880).

  ╟──────────────────────────────────╢
  ║ Known good build .....           ║ Known good build (e.g. 3456). May be left empty (Note 1).
  ║ Known bad  build .....           ║ Known  bad build (e.g. 4567). May be left empty (Note 1).

  ║ Internet: (•) None ( ) FFI       ║ Download missing Far builds from GitHub Releases
  ║           ( ) Wget ( ) Luasec    ║ (FarGroup/FarManager) using FFI, wget.exe, or LuaSec.
                                       Remote builds are merged with local archives; local
                                       archives always take priority and are not re-downloaded.
                                       Note: GitHub's unauthenticated API is rate-limited to
                                       60 requests/hour.

  ╟──── Install: ────────────────────╢
  ║ [x] 1 Default.farconfig          ║ Copy Default.farconfig to %FARHOME% (builds >= 2917).
  ║ [x] 2 Macros                     ║ Unpack Opt.MacroArchive to %FARPROFILE%\Macros (>= 3300).
  ║ [x] 3 Custom archive             ║ Unpack Opt.CustomArchive to %FARHOME%.

  ║ [x] 4 Text C0                    ║ Install this plugin (if available for the tested build).
  ║ [x] 5 LF for Editor              ║ Ditto.
  ║ [x] 6 LF Search                  ║ Ditto.
  ║ [x] 7 LF History                 ║ Ditto.
  ║ [x] 8 Highlight                  ║ Ditto.
  ╟──────────────────────────────────╢
  ║        { OK } [ Cancel ]         ║
  ╚══════════════════════════════════╝

This dialog sets parameters for the search and remembers them between runs.
Rarely changed paths and options are kept in far-bisect.cfg (see Section 3).

Interactive workflow:
  In non-automatic mode, after each tested Far instance exits, a prompt asks
  to mark the build as Good, Bad, Ignore (skip this build), Repeat (run the
  same build again), or Cancel. When the search finishes, the result dialog
  shows the adjacent boundary builds and offers a Copy button. On exit (even
  if canceled), the script offers to remove all unpacked temporary builds.

Note 1 (dialog fields only):
  To specify a Far 1.75 build number in the dialog, prefix it with 0, e.g.
  02634 means Far 1.75.2634. Otherwise a Far 2 / Far 3 build is assumed.


2. Non-dialog mode
==================
local farbisect = require "farbisect"
farbisect.Main(<params>) -- starts asynchronously via mf.postmacro

  params: table; all fields are optional; defaults are false for booleans
          and "none" for web.
  {
    x64       -- boolean
    automatic -- boolean
    text_c0   -- boolean
    lf4ed     -- boolean
    lfs       -- boolean
    lfh       -- boolean
    highlight -- boolean

    minbuild  -- number (Note 2). Do not test builds less than this.
    maxbuild  -- number (Note 2). Do not test builds greater than this.
    goodbuild -- number (Note 2). Build known to be "good".
    badbuild  -- number (Note 2). Build known to be "bad".

    cmdline   -- string
    macrocode -- string (prefixed, quoted, and escaped automatically)
    web       -- string: "none" | "ffi" | "wget" | "luasec"

    farconfig -- string/boolean: file path, or true for Default.farconfig
    macros    -- string/boolean: file path, or true for Opt.MacroArchive
    custom    -- string/boolean: file path, or true for Opt.CustomArchive
  }

  Relative paths for farconfig, macros, and custom are resolved relative to
  the directory containing far-bisect.lua.

Note 2 (non-dialog mode):
  Far 2.0 and Far 3.0 builds are specified as-is, e.g. 5000 for Far 3.0.5000.
  Far 1.75 builds are specified as <build> - 3000, e.g. 2634 - 3000 for
  Far 1.75.2634. The offset 3000 is exported as farbisect.FAR1_OFFSET.

Example:
  local farbisect = require "farbisect"
  farbisect.Main {
    x64 = true,
    automatic = true,
    goodbuild = 5500,
    badbuild = 6000,
    web = "ffi",
    macrocode = [[os.exit(<test_passed> and 99 or 0)]],
  }


3. Configuration file (far-bisect.cfg)
======================================
far-bisect.cfg is a Lua script located in the same directory as far-bisect.lua.

Required fields:
  FarArchives       -- table { x86 = { dir1, ... }, x64 = { dir1, ... } }
                       Directories scanned recursively for local Far .7z
                       archives (archives containing "pdb" are skipped).
  PlugArchives      -- path passed to versions.cfg for LuaFAR plugins.
  MacroArchive      -- default archive unpacked to Profile\Macros (relative
                       to the script directory).
  CustomArchive     -- default archive unpacked to %FARHOME% (relative to
                       the script directory).
  InstallDir        -- directory for temporary Far installations (supports
                       %ENVVAR% expansion).
  Wget              -- path to wget.exe (used when web = "wget").

Optional fields:
  GitHubReleasesUrl -- override the GitHub Releases API URL (default:
                       "https://api.github.com/repos/FarGroup/FarManager/releases").
  GitHubMaxPages    -- maximum number of API pages (100 releases per page)
                       to fetch (default: 10).
