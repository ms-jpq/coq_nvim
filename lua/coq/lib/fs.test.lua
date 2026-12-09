local T = require "coq.lib.test"

T.describe({ "fs path components" }, function(test)
  for _, platform in ipairs { "posix", "windows" } do
    local loader = assert(loadfile "lua/coq/lib/fs.lua")
    local fs = setfenv(loader, {
      string = string,
      require = function(name)
        assert(name == "coq.lib")
        return { is_windows = platform == "windows" }
      end,
    })()
    for _, case in ipairs {
      { "", ".", "" },
      { "dogs", ".", "dogs" },
      { ".", ".", "." },
      { "..", ".", ".." },
      { "/", "/", "" },
      { "//", "//", "" },
      { "///", "///", "" },
      { "///dogs", "///", "dogs" },
      { "//dogs", "//", "dogs" },
      { "/dogs", "/", "dogs" },
      { "/dogs/fido.lua", "/dogs", "fido.lua" },
      { "dogs/fido", "dogs", "fido" },
      { "dogs/", "dogs", "" },
      { "dogs//", "dogs", "" },
      { "dogs//fido", "dogs", "fido" },
      { "/dogs/.hidden", "/dogs", ".hidden" },
      { "//server/share/fido", "//server/share", "fido" },
      { "//server/share/", "//server/share", "" },
      { "//server/share//fido", "//server/share", "fido" },
    } do
      test({ platform, case[1] }, function()
        T.eq({ fs.dirname(case[1]), fs.basename(case[1]) }, { case[2], case[3] })
      end)
    end
    for _, case in ipairs {
      { [[dogs\fido]], [[dogs]], "fido", ".", [[dogs\fido]] },
      { [[C:\]], "C:/", "", ".", [[C:\]] },
      { "C:", "C:", "", ".", "C:" },
      { [[C:\dogs\fido]], "C:/dogs", "fido", ".", [[C:\dogs\fido]] },
      { "C:/fido", "C:/", "fido", "C:", "fido" },
      { [[\fido]], "/", "fido", ".", [[\fido]] },
      { [[C:\\fido]], "C:/", "fido", ".", [[C:\\fido]] },
      { [[\\server\share\fido]], "//server/share", "fido", ".", [[\\server\share\fido]] },
      { [[\\server\share\]], "//server/share", "", ".", [[\\server\share\]] },
      { [[\\?\C:\fido]], "//?/C:", "fido", ".", [[\\?\C:\fido]] },
      { [[\\?\UNC\server\share\fido]], "//?/UNC/server/share", "fido", ".", [[\\?\UNC\server\share\fido]] },
    } do
      test({ platform, case[1] }, function()
        local index = platform == "windows" and 2 or 4
        T.eq({ fs.dirname(case[1]), fs.basename(case[1]) }, { case[index], case[index + 1] })
      end)
    end
  end
end)
