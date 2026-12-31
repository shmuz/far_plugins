--------------------------------------------------------------------------------
-- Started             : 2020-12-11
-- Author              : Shmuel Zeigerman
-- Action              : Search for Far build where some behavior has changed
-- Minimal Far version : 3.0.5186 (mf.AddExitHandler)
-- Far plugin          : LuaMacro
-- Dependencies        : (1) Lua modules far2.simpledialog, far2.settings
--                     : (2) LuaSec library (if the "Luasec" option is set)
--                     : (3) wget.exe (if the "Wget" option is set)
-- Dual usage possible : (1) as a macro (see MacroKey); (2) as a 'farbisect' module
--------------------------------------------------------------------------------
if not (mf and mf.AddExitHandler) then return end

-------- Settings --------------------------------------------------------------
local MacroKey        = "CtrlAltF1"
local SETTINGS_KEY    = "shmuz"
local SETTINGS_SUBKEY = "far-bisect"
local Title           = "Bisect Far builds"
local Info = {
  Author        = "Shmuel Zeigerman";
  Guid          = "EE9DF963-7024-41EA-9338-65FF9BDF551D";
  MinFarVersion = "3.0.5186"; -- (mf.AddExitHandler)
  Started       = "2020-12-11";
  Title         = Title;
}

local ThisDir = (...):match(".+\\")
local Opt = {}
do
  local fOpt, fOptMsg = loadfile(ThisDir.."far-bisect.cfg")
  if fOpt then
    setfenv(fOpt, Opt)()
    assert(Opt.FarArchives)
    assert(Opt.FarArchives.x86)
    assert(Opt.FarArchives.x64)
    assert(Opt.PlugArchives)
    assert(Opt.MacroArchive)
    assert(Opt.CustomArchive)
    assert(Opt.InstallDir)
    assert(Opt.Wget)
    Opt.InstallDir = Opt.InstallDir:gsub("%%(.-)%%", win.GetEnv)
  else
    far.Message(fOptMsg, Title, nil, "w"); return;
  end
end
-------- /Settings -------------------------------------------------------------

local ARCLITE = "65642111-AA69-4B84-B4B8-9249579EC4FA"
local GITHUB_RELEASES_URL = "https://api.github.com/repos/FarGroup/FarManager/releases"
local GITHUB_MAX_PAGES = 10
local FAR1_OFFSET = 3000 -- do not change - it is used in API
local AUTO_GOOD = 99     -- do not change - it is used in API
local Versions -- cache of "versions.cfg" - it's a big file; load only when it's really needed
local min, max = math.min, math.max

-- some Far builds
local START_FAR2              = 0     -- start of Far2/Far3 buildspace
local START_FAR3              = 1808  -- last Far2 build + 1
local START_LUAMACRO          = 2851  -- Lua, LuaFAR and LuaMacro become official parts of Far
local START_DEFAULT_FARCONFIG = 2917  -- Default.farconfig invented
local START_LUAFARSTABLE      = 3300  -- LuaFAR and Macro API become more or less stable
local START_LUAPREFIX         = 3880  -- command line prefix "lua:" instead of "macro:post"
local START_BIGREFACTOR_DONE  = 3924  -- completion of refactoring started in 3896

-- indexes into the dialog's combobox: must be consecutive and start with 1
local INDEX_FAR1, INDEX_FAR2, INDEX_FAR3,
      INDEX_LUAMACRO, INDEX_LUAFARSTABLE,
      INDEX_BIGREFACTOR = 1,2,3,4,5,6

local MinBuilds = {
  [INDEX_FAR1         ] = nil;
  [INDEX_FAR2         ] = START_FAR2;
  [INDEX_FAR3         ] = START_FAR3;
  [INDEX_LUAMACRO     ] = START_LUAMACRO;
  [INDEX_LUAFARSTABLE ] = START_LUAFARSTABLE;
  [INDEX_BIGREFACTOR  ] = START_BIGREFACTOR_DONE;
}

local PLUG_LF4ED     = { ApiName="lf4ed";     Dir="lf4ed";     }
local PLUG_LFS       = { ApiName="lfs";       Dir="lfs";       }
local PLUG_LFH       = { ApiName="lfh";       Dir="lfh";       }
local PLUG_HIGHLIGHT = { ApiName="highlight"; Dir="highlight"; }
local PLUG_TEXTC0    = { ApiName="text_c0";   Dir="text_c0";   }

-- Plugins' GUIDs are needed to speak the same language with Versions module
local Plugins  = {
  [ win.Uuid("6F332978-08B8-4919-847A-EFBB6154C99A") ] = PLUG_LF4ED;
  [ win.Uuid("8E11EA75-0303-4374-AC60-D1E38F865449") ] = PLUG_LFS;
  [ win.Uuid("A745761D-42B5-4E67-83DA-F07AF367AE86") ] = PLUG_LFH;
  [ win.Uuid("F6138DC9-B1C4-40D8-AAF4-6B5CEC0F6C68") ] = PLUG_HIGHLIGHT;
  [ win.Uuid("5D4AAAB0-A245-48CA-BFF5-9AEF33E06B6F") ] = PLUG_TEXTC0;
}

local API = {
  ["automatic"] = "boolean";
  ["x64"      ] = "boolean";
  [PLUG_LF4ED    .ApiName] = "boolean";
  [PLUG_LFS      .ApiName] = "boolean";
  [PLUG_LFH      .ApiName] = "boolean";
  [PLUG_TEXTC0   .ApiName] = "boolean";
  [PLUG_HIGHLIGHT.ApiName] = "boolean";

  ["minbuild" ] = "number";
  ["maxbuild" ] = "number";
  ["goodbuild"] = "number";
  ["badbuild" ] = "number";

  ["cmdline"  ] = "string";
  ["macrocode"] = "string";
  ["web"      ] = "string";

  ["farconfig"] = "boolstring"; -- if ==true then take the default file name
  ["macros"   ] = "boolstring"; -- +++
  ["custom"   ] = "boolstring"; -- +++
}

local function create_dialog_items()
  local c2 = 36 -- x1 for column 2
  return {
    {tp="dbox";  text=Title;                                                       },
    {tp="chbox"; text="&Automatic operation";                 name="automatic";    },
    {tp="text";  text="Builds:"; y1=""; x1=c2;                                     },
    {tp="rbutt"; text="x86";     y1=""; x1=c2+8; val=1;       name="x86";          },
    {tp="rbutt"; text="x64";     y1=""; x1=c2+16;             name="x64";          },
    {tp="text";  text="&Which builds to test:";                                    },
    {tp="combobox", dropdown=1,                               name="minbuild",
        list = { [INDEX_FAR1         ] = {Text="Far1 and above"};
                 [INDEX_FAR2         ] = {Text="Far2 and above"};
                 [INDEX_FAR3         ] = {Text="Far3 and above"};
                 [INDEX_LUAMACRO     ] = {Text=">= 3.0.2851 (LuaMacro)"};
                 [INDEX_LUAFARSTABLE ] = {Text=">= 3.0.3300 (LuaFAR stable)"};
                 [INDEX_BIGREFACTOR  ] = {Text=">= 3.0.3924 (Big Refactoring completed)"};
               };                                                                  },
    ------------------------------------------------------------------------------
    {tp="text";  text="&Command line arguments:";                                  },
    {tp="edit";  hist="far-bisect-cmdline"; uselasthistory=1; name="cmdline";      },
    {tp="text";  text="Command line &Macro code:";                                 },
    {tp="edit";  hist="far-bisect-macrocode"; uselasthistory=1; name="macrocode";  },
    ------------------------------------------------------------------------------
    {tp="sep";                                                                     },
    {tp="text";  text="Known &good build";                                         },
    {tp="fixedit"; y1=""; x1=22; x2=26; mask="99999";         name="goodbuild";    },
    {tp="text";  text="Known &bad  build";                                         },
    {tp="fixedit"; y1=""; x1=22; x2=26; mask="99999";         name="badbuild";     },
    {tp="text";  text="Internet:"; ystep=-1; x1=c2;                                },
    {tp="rbutt"; text="None";      ystep=0;  x1=c2+10; val=1; name="web_none";     },
    {tp="rbutt"; text="FFI";       ystep=0;  x1=c2+19;        name="web_ffi";      },
    {tp="rbutt"; text="Wget";                x1=c2+10;        name="web_wget";     },
    {tp="rbutt"; text="Luasec";    ystep=0;  x1=c2+19;        name="web_luasec";   },
    ------------------------------------------------------------------------------
    {tp="sep";   text="Install:";                                                  },
    {tp="chbox"; text="&1 Default.farconfig";                 name="farconfig";    },
    {tp="chbox"; text="&2 Macros";                            name="macros";       },
    {tp="chbox"; text="&3 Custom archive";                    name="custom";       },
    {tp="chbox"; text="&4 Text C0";                           name=PLUG_TEXTC0.ApiName;    },
    {tp="chbox"; text="&5 LF for Editor";    x1=c2; ystep=-3; name=PLUG_LF4ED.ApiName;     },
    {tp="chbox"; text="&6 LF Search";        x1="";           name=PLUG_LFS.ApiName;       },
    {tp="chbox"; text="&7 LF History";       x1="";           name=PLUG_LFH.ApiName;       },
    {tp="chbox"; text="&8 Highlight";        x1="";           name=PLUG_HIGHLIGHT.ApiName; },
    ------------------------------------------------------------------------------
    {tp="sep";                                                                     },
    {tp="butt"; centergroup=1; text="OK"; default=1;                               },
    {tp="butt"; centergroup=1; text="Cancel"; cancel=1;                            },
  }
end

local function get_data_from_dialog()
  local sdialog = require "far2.simpledialog"
  local libSettings = require "far2.settings"
  local items = create_dialog_items()
  items.width = 70

  -- set initial dialog values from those saved previously
  local data = libSettings.mload(SETTINGS_KEY, SETTINGS_SUBKEY) or {}
  for _,item in ipairs(items) do
    if item.name and data[item.name]~=nil then
      item.val = data[item.name]
    end
  end

  -- call the dialog
  local out = sdialog.New(items):Run()
  if out then
    -- first save the resulting dialog values
    out.Info = Info
    libSettings.msave(SETTINGS_KEY, SETTINGS_SUBKEY, out)
    -- then post-process: convert some dialog values into expected forms
    out.minbuild = MinBuilds[out.minbuild]
    out.farconfig = out.farconfig and ThisDir.."Default.farconfig"
    out.macros    = out.macros    and ThisDir..Opt.MacroArchive
    out.custom    = out.custom    and ThisDir..Opt.CustomArchive
    out.cmdline   = out.cmdline:match("^%s*(.-)%s*$")
    out.macrocode = out.macrocode:match("^%s*(.-)%s*$")

    local nGood, nBad = tonumber(out.goodbuild), tonumber(out.badbuild)
    out.goodbuild = nGood and out.goodbuild:find("^%s*0") and math.min(nGood-FAR1_OFFSET,-1) or nGood
    out.badbuild  = nBad  and out.badbuild:find("^%s*0")  and math.min(nBad-FAR1_OFFSET,-1)  or nBad
    out.web = out.web_ffi and "ffi" or out.web_wget and "wget" or out.web_luasec and "luasec" or "none"
  end
  return out
end

local function get_far_ver(build)
  return build < 0 and 1 or build < START_FAR3 and 2 or 3
end

-- @buildlist : list of builds; must be already sorted by ascending build number
-- @build1 : one of the range borders
-- @build2 : another range border
local function find_next_build (buildlist, build1, build2)
  local lower, upper = min(build1,build2), max(build1,build2)
  if (upper - lower) < 2 then return false end
  local imin, imax
  for i,build in ipairs(buildlist) do
    if build > lower then
      if build < upper then
        imin = imin or i
        imax = i
      else
        break
      end
    end
  end
  return imin and math.floor((imin + imax) / 2)
end

local function uninstall(dir)
  far.RecursiveSearch(dir, "*",
    function(item,fullpath)
      if item.FileName == "." or item.FileName == ".." then return end
      if item.FileAttributes:find("r") then
        win.SetFileAttr(fullpath, "")
      end
      if item.FileAttributes:find("d") then
        if not item.FileAttributes:find("e") then
          uninstall(fullpath)
        end
        win.RemoveDir(fullpath)
      else
        win.DeleteFile(fullpath)
      end
    end)
end

local function unpack_archive(archive, install_path)
  return Plugin.Command(ARCLITE, ("x \"%s\" \"%s\""):format(archive,install_path))
end

local function unpack_item(archive, install_path, item)
  return Plugin.Command(ARCLITE, ("e \"%s\" -out:\"%s\" \"%s\""):format(archive,install_path,item))
end

local archive_patterns = { -- must be in lower case
  x86 = { "far175b(%d+)%.x86.-%.7z$",
          "far[23]0b(%d+)%.x86.-%.7z$",
          "far%.x86%.3%.0%.(%d+).-%.7z$",
          "far_3%.0%.(%d+)%.%d+_x86.-%.7z$",
        };
  x64 = {};
}
for i,v in ipairs(archive_patterns.x86) do
  archive_patterns.x64[i] = v:gsub("x86","x64")
end

local function get_far_build_num(filename, arch)
  local name = filename:lower()
  if name:find("pdb") then return; end
  for _,patt in ipairs(archive_patterns[arch]) do
    local build = name:match(patt)
    if build then
      build = tonumber(build)
      if name:match("far175b") then build = build-FAR1_OFFSET; end
      return build
    end
  end
end

local function make_far_str(build)
  local ver = get_far_ver(build)
  return ver==1 and "1.75."..(build+FAR1_OFFSET) or
         ver==2 and "2.0."..build or
                    "3.0."..build
end

local function show_result(b1, b2)
  local first = b1.build < b2.build and b1 or b2
  local second = first==b1 and b2 or b1
  local str1, str2 = make_far_str(first.build), make_far_str(second.build)
  local msg = ("Far %s is %s\nFar %s is %s"):format(str1, first.state, str2, second.state)
  if far.Message(msg, Title, "OK;Copy", "l") == 2 then
    far.CopyToClipboard(msg.."\n")
  end
end

local function assess_build(farstr)
  local sdialog = require "far2.simpledialog"
  local items = {
    width=40;
    {tp="dbox"; text=farstr;                                              },
    {tp="text"; text="What about that build?"; centertext=1;              },
    {tp="sep";                                                            },
    {tp="butt"; text="&Good";   centergroup=1; default=1; Name="good";    },
    {tp="butt"; text="&Bad";    centergroup=1;            Name="bad";     },
    {tp="butt"; text="&Ignore"; centergroup=1;            Name="unknown"; },
    {tp="butt"; text="&Repeat"; centergroup=1; ystep=1;   Name="repeat";  },
    {tp="butt"; text="&Cancel"; centergroup=1; cancel=1;                  },
  }
  while true do
    local out,pos = sdialog.New(items):Run()
    if out then
      return items[pos].Name
    elseif 1 == far.Message("Are you sure to quit the script?", Title, "&Yes;&No", "w") then
      mf.exit()
    end
  end
end

local State = {
  -- use "m+uppercase" convention to prevent clash with dialog item names
  mArchiveMap      = nil;
  mInstallDirDirty = nil;
  mInstallSubDir   = nil;
  -- dialog item names
  automatic        = nil;
  badbuild         = nil;
  cmdline          = nil;
  custom           = nil;
  farconfig        = nil;
  goodbuild        = nil;
  macrocode        = nil;
  macros           = nil;
  maxbuild         = nil;
  minbuild         = nil;
  web              = nil;
  x64              = nil;
}
local State_mt = {__index=State}

local function CreateState(data)
  local self = setmetatable({}, State_mt)
  for name,tp in pairs(API) do -- only names listed in API are accepted
    local value = data[name]
    if     tp=="boolean" then self[name] = value and true
    elseif tp=="number"  then self[name] = tonumber(value)
    elseif tp=="string"  then self[name] = (type(value)=="string") and value
    elseif tp=="boolstring" and value then
      if type(value)=="string" then self[name] = value
      elseif name=="farconfig" then self[name] = ThisDir.."Default.farconfig"
      elseif name=="macros"    then self[name] = ThisDir..Opt.MacroArchive
      elseif name=="custom"    then self[name] = ThisDir..Opt.CustomArchive
      end
    end
  end
  self.web = self.web or "none"

  if self.web == "ffi" then
    if not pcall(require, "ffi") then
      self.web = "none"
      far.Message("FFI not found.\nOnly local archives will be used.", Title, nil, "w")
    end
  elseif self.web == "wget" then
    if not win.GetFileAttr(Opt.Wget) then
      self.web = "none"
      far.Message(Opt.Wget.." not found.\nOnly local archives will be used.", Title, nil, "w")
    end
  elseif self.web == "luasec" then
    if not pcall(require, "ssl.https") then
      self.web = "none"
      far.Message("LuaSec not found.\nOnly local archives will be used.", Title, nil, "w")
    end
  end
  return self
end

local ffi_urlmon, ffi_wininet
function State:Download(url, dir, fname)
  local ret = false
  local d = dir:gsub("[/\\]+$", "")
  if d ~= "" and not d:find("^%a:$") and not win.GetFileAttr(d) then
    win.CreateDir(d)
  end
  local file = fname or url:match("[^/]+$")
  if not dir:find("[/\\]$") then dir = dir.."\\" end
  if self.web == "ffi" then
    far.Message(url, "Downloading...", "")
    local ffi = require "ffi"
    if not ffi_urlmon then
      ffi.cdef [[
        long __stdcall URLDownloadToFileW(void* pCaller, const wchar_t* szURL,
          const wchar_t* szFileName, unsigned long dwReserved, void* lpfnCB);
        int __stdcall DeleteUrlCacheEntryW(const wchar_t* lpszUrlName);
      ]]
      ffi_urlmon = assert( ffi.load("Urlmon.dll") )
      ffi_wininet = assert( ffi.load("Wininet.dll") )
    end
    local wurl = win.Utf8ToUtf16(url) .. "\0\0"
    local wfile = win.Utf8ToUtf16(dir..file) .. "\0\0"
    ffi_wininet.DeleteUrlCacheEntryW(ffi.cast("const wchar_t*", wurl))
    ret = 0==ffi_urlmon.URLDownloadToFileW(nil, ffi.cast("const wchar_t*", wurl), ffi.cast("const wchar_t*", wfile), 0, nil)
  elseif self.web == "wget" then
    far.Message(url, "Downloading...", "")
    ret = 0==win.system(([[""%s" "%s" -O "%s"" 2>nul]]):format(Opt.Wget, url, dir..file))
  elseif self.web == "luasec" then
    far.Message(url, "Downloading...", "")
    local https = require("ssl.https")
    local body, code = https.request(url)
    if body and code==200 then
      local fp = io.open(dir..file, "wb")
      if fp then
        fp:write(body); fp:close(); ret = true
      end
    end
  end
  far.AdvControl("ACTL_REDRAWALL")
  return ret
end

function State:install_archive(archive, install_path, farstr)
  if archive:match("^https:") then
    local path = install_path:match(".+[/\\]")
    if not self:Download(archive, path) then
      return
    end
    archive = path .. archive:match("[^\\/]+$")
  end
  far.Message("Installing Far "..farstr..". Please wait.", Title, "")
  return unpack_archive(archive, install_path)
end

function State:Install(build)
  self.mInstallDirDirty = true
  local farver = get_far_ver(build)
  local farstr = make_far_str(build)

  -- install Far (always)
  local install_path = self.mInstallSubDir.."\\"..farstr
  if not (self:install_archive(self.mArchiveMap[build], install_path, farstr)
          and win.GetFileAttr(install_path.."\\Far.exe"))
  then
    far.Message("Installation of Far "..farstr.." failed", Title, nil, "w")
    mf.exit()
  end

  -- install Far.exe.ini
  if farver == 3 then
    local fp = assert(io.open(install_path.."\\Far.exe.ini", "w"))
    fp:write("[General]\nUseSystemProfiles=0\n")
    fp:close()
  end

  -- install Default.farconfig
  if self.farconfig then
    if build >= START_DEFAULT_FARCONFIG then
      local fname = (self.farconfig:find("^%a:") or self.farconfig:find("^\\\\")) and self.farconfig or ThisDir..self.farconfig
      assert(win.GetFileAttr(fname), "farconfig not found")
      win.CopyFile(fname, install_path.."\\Default.farconfig")
    end
  end

  -- install macros
  if self.macros then
    if build >= START_LUAFARSTABLE then
      local fname = (self.macros:find("^%a:") or self.macros:find("^\\\\")) and self.macros or ThisDir..self.macros
      assert(win.GetFileAttr(fname), "macro-archive not found")
      unpack_archive(fname,  install_path.."\\Profile\\Macros")
    end
  end

  -- install custom archive
  if self.custom then
    local fname = (self.custom:find("^%a:") or self.custom:find("^\\\\")) and self.custom or ThisDir..self.custom
    assert(win.GetFileAttr(fname), "custom archive not found")
    unpack_archive(fname, install_path)
  end

  -- install LuaFAR plugins
  local need_plugins
  for _,plugin in pairs(Plugins) do
    if self[plugin.ApiName] then need_plugins = true; break; end
  end
  if need_plugins then
    Versions = Versions or dofile(ThisDir.."versions.cfg")
    local mbuild = build<0 and build+FAR1_OFFSET or build
    local paths = Versions.GetPluginsForFarBuild(Opt.PlugArchives, farver, mbuild, self.x64)
    local lua_binaries = ThisDir.."lua-binaries.7z"
    local lua_bin_dir = self.x64 and "x64" or "x86"
    for guid,archive in pairs(paths) do
      if guid ~= "luafar" then
        local plugin = Plugins[guid]
        if plugin and self[plugin.ApiName] then
          local plug_path = install_path .."\\Plugins\\"..plugin.Dir

          -- Install the plugin (this action comes first as it creates the plug_path directory)
          unpack_archive(archive, plug_path)

          -- Install Lua
          if build < START_LUAMACRO then
            unpack_item(lua_binaries, plug_path, lua_bin_dir.."\\lua5*1.dll")
          end

          -- Install LuaFAR
          if farver == 1 then
            unpack_item(lua_binaries, plug_path, lua_bin_dir.."\\luafar.dll")
          elseif farver == 2 then
            unpack_item(lua_binaries, plug_path, lua_bin_dir.."\\luafarw.dll")
          elseif build < START_LUAMACRO and paths.luafar then
            local item = "win"..(self.x64 and "64" or "32").."_bin\\luafar3.dll"
            unpack_item(paths.luafar, plug_path, item)
          end
        end
      end
    end
  end
  return install_path
end

local function quote_for_cmd(arg)
  arg = arg:gsub('(\\*)"', '%1%1\\"'):gsub('(\\*)$', '%1%1')
  local quoted = true
  arg = arg:gsub('[^"]+', function(s)
    local res = quoted and s or s:gsub('[&|<>^]', '^%0')
    quoted = not quoted
    return res
  end)
  return '"' .. arg .. '"'
end

function State:Test_build(build)
  local install_path = self:Install(build)
  local farstr = "Far "..make_far_str(build)
  -- compose command line for Far.exe
  local cmdline = self.cmdline or ""
  if self.macrocode and self.macrocode:find("%S") then
    if build >= 1515 then -- Mantis#0001338: Префикс в параметрах ком.строки
      local macrocode = (build < START_LUAPREFIX and "macro:post " or "lua:")..self.macrocode
      cmdline = ("%s %s"):format(cmdline, quote_for_cmd(macrocode))
    end
  end
  if cmdline:find("^%S") then cmdline = " "..cmdline; end
  cmdline = ([[cd /d "%s" && Far.exe%s]]):format(install_path, cmdline)
  -- /compose command line for Far.exe
  while true do
    panel.GetUserScreen()
    local ret = win.system(cmdline) -- don't use os.execute here
    panel.SetUserScreen()
    if self.automatic then
      return ret==AUTO_GOOD and "good" or "bad"
    else
      ret = assess_build(farstr)
      if ret ~= "repeat" then return ret; end
    end
  end
end

function State:RemoveTemporaryBuilds()
  if self.mInstallDirDirty then
    if 1==far.Message("Remove all temporary Far builds?", Title, "Yes;No") then
      far.Message("Removing temporary builds. Please wait.", Title, "")
      uninstall(self.mInstallSubDir)
      far.AdvControl("ACTL_REDRAWALL")
    end
  end
end

function State:Make_Local_Build_List(arch)
  self.mArchiveMap = {}
  local buildlist = {}
  for _,path in ipairs(Opt.FarArchives[arch]) do
    far.RecursiveSearch(path, "*",
      function(item, fullpath)
        local build = get_far_build_num(item.FileName, arch)
        if build and not self.mArchiveMap[build]
                 and (not self.minbuild or build >= self.minbuild)
                 and (not self.maxbuild or build <= self.maxbuild)
        then
          table.insert(buildlist, build)
          self.mArchiveMap[build] = fullpath
        end
      end)
  end
  return buildlist
end

function State:Make_Web_Build_List(arch)
  local releases_url = Opt.GitHubReleasesUrl or GITHUB_RELEASES_URL
  local max_pages = Opt.GitHubMaxPages or GITHUB_MAX_PAGES
  local stop_build = self.minbuild
  if self.goodbuild and self.badbuild then
    local range_min = min(self.goodbuild, self.badbuild)
    stop_build = stop_build and max(stop_build, range_min) or range_min
  end

  local json_name = "far-bisect-releases.json"
  local fname = Opt.InstallDir:gsub("[/\\]+$", "").."\\"..json_name
  local map = {}
  local failed_first

  for page = 1, max_pages do
    win.DeleteFile(fname)
    local url = ("%s?per_page=100&page=%d"):format(releases_url, page)
    if not self:Download(url, Opt.InstallDir, json_name) then
      win.DeleteFile(fname)
      if page == 1 then
        failed_first = true
        far.Message("Failed to fetch releases list from GitHub\n(network error or API rate limit).", Title, nil, "w")
      end
      break
    end

    local fp = io.open(fname)
    if not fp then break end
    local text = fp:read("*all")
    fp:close()
    win.DeleteFile(fname)

    if not text:find('"tag_name"') then break end

    local page_min_build
    for dl_url in text:gmatch('"browser_download_url"%s*:%s*"([^"]+)"') do
      local asset_name = dl_url:match("[^/]+$")
      local build = asset_name and get_far_build_num(asset_name, arch)
      if build then
        page_min_build = page_min_build and min(page_min_build, build) or build
        if not map[build] then -- GitHub returns releases newest-first
          map[build] = dl_url
        end
      end
    end

    if stop_build and page_min_build and page_min_build < stop_build then
      break
    end
  end

  if not failed_first and next(map) == nil then
    far.Message("No matching Far builds were found in GitHub releases.", Title, nil, "w")
  end
  return map
end

function State:MakeBuildList(arch)
  local buildlist = self:Make_Local_Build_List(arch)
  if self.web ~= "none" then
    local map = self:Make_Web_Build_List(arch) or {}
    for build,url in pairs(map) do
      if not self.mArchiveMap[build]
         and (not self.minbuild or build >= self.minbuild)
         and (not self.maxbuild or build <= self.maxbuild)
      then
        self.mArchiveMap[build] = url
        table.insert(buildlist, build)
      end
    end
  end
  if buildlist[1] == nil then
    far.Message("No Far builds are found.", Title, nil, "w")
    mf.exit()
  end
  table.sort(buildlist)
  return buildlist
end

function State:Main()
  local arch = self.x64 and "x64" or "x86"
  self.mInstallSubDir = Opt.InstallDir.."\\"..arch
  mf.AddExitHandler(function() self:RemoveTemporaryBuilds() end)

  local buildlist = self:MakeBuildList(arch)
  local goodbuild, badbuild = self.goodbuild, self.badbuild
  local b1, b2 = {}, {}

  -- first initializing b1 then b2
  if goodbuild and badbuild then
    b1.build, b1.state = goodbuild, "good"
    b2.build, b2.state = badbuild, "bad"
  elseif goodbuild then
    b1.build, b1.state = goodbuild, "good"
  elseif badbuild then
    b1.build, b1.state = badbuild, "bad"
  else -- find a build with known state
    local lowbuild, highbuild = buildlist[1], buildlist[#buildlist]
    while true do
      local index = find_next_build(buildlist, lowbuild-1, highbuild+1)
      if index then
        b1.build = buildlist[index]
        b1.state = self:Test_build(b1.build)
        if b1.state == "unknown" then table.remove(buildlist, index)
        else break
        end
      else
        error("Cannot find a build with known state")
      end
    end
  end

  if not b2.build then
    while true do
      local lowbuild, highbuild = buildlist[1], buildlist[#buildlist]
      if not lowbuild or (lowbuild == highbuild and lowbuild == b1.build) then
        error("Cannot find a build with opposite state")
      end
      local index = (b1.build <= lowbuild) and #buildlist or (b1.build >= highbuild) and 1
      if index then
        -- b2 is on a border opposite from b1: one test is enough
        b2.build = buildlist[index]
        b2.state = self:Test_build(b2.build)
      else
        -- b1 is inside the range: 1 or 2 tests are needed for b2
        index = b1.build-lowbuild < highbuild-b1.build and #buildlist or 1
        b2.build = buildlist[index]
        b2.state = self:Test_build(b2.build)
        if b2.state == b1.state then
          -- the first test was unsuccessful; test the opposite side only
          local other_is_low = (index ~= 1)
          while true do
            index = other_is_low and 1 or #buildlist
            local cand = buildlist[index]
            if not cand or (other_is_low and cand >= b1.build) or (not other_is_low and cand <= b1.build) then
              error(("The edge builds have the same state ('%s')"):format(b1.state))
            end
            b2.build = cand
            b2.state = self:Test_build(b2.build)
            if b2.state == "unknown" then
              table.remove(buildlist, index)
            else
              break
            end
          end
        end
      end
      if b2.state == "unknown" then table.remove(buildlist, index)
      else break
      end
    end
    if b2.state == b1.state then
      error(("The edge builds have the same state ('%s')"):format(b1.state))
    end
  end

  -- search loop
  while true do
    local index = find_next_build(buildlist, b1.build, b2.build)
    if not index then break; end
    local build = buildlist[index]
    local state = self:Test_build(build)
    if state == "unknown" then
      table.remove(buildlist, index)
    else
      local item = b1.state==state and b1 or b2
      item.build, item.state = build, state
    end
  end

  if self.mInstallDirDirty then
    show_result(b1, b2)
  else
    far.Message("No tests done\n(probably no builds are available in the given range)", Title)
  end
end

Macro {
  description=Title;
  area="Shell"; key=MacroKey;
  action=function()
    local data = get_data_from_dialog()
    if data then CreateState(data):Main(); end
  end;
}

package.loaded["farbisect"] = {
  FAR1_OFFSET = FAR1_OFFSET;
  AUTO_GOOD = AUTO_GOOD;
  Main = function(data) mf.postmacro(function() CreateState(data):Main() end) end;
}
