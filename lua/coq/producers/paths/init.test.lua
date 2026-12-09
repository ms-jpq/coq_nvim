local T = require "coq.lib.test"
local async = require "coq.lib.async"
local config = require "coq.config"
local lib = require "coq.lib"
local lib_path = require "coq.lib.path"
local paths = require "coq.producers.paths"

local touch = function(path)
  local f = assert(io.open(path, "w"))
  f:close()
end

---@return string
local tmpdir = function()
  local p = vim.fn.tempname()
  vim.fn.mkdir(p)
  return p
end

---@param overrides? table
---@return config.Settings
local settings_with = function(overrides)
  return config.merged(overrides)
end

---@param ctx_overrides table
---@return ctx.full
local ctx_of = function(ctx_overrides)
  local tokens = require "coq.lib.index.tokens"
  local iskeyword = "@,48-57,_,192-255"
  local base = {
    locality = {},
    win = 0,
    buf = 0,
    pos = { 1, 0 },
    changedtick = 0,
    cwd = "/",
    filetype = "",
    filename = "",
    cword = "",
    cexpr = "",
    tabstop = 2,
    expandtab = true,
    iskeyword = iskeyword,
    wildignore = "",
    linesep = "\n",
    comment = { "", "" },
    line_count = 1,
    line = "",
    line_before = "",
    keyword_before = "",
    utf16_col = 0,
    utf32_col = 0,
  }
  local merged = vim.tbl_deep_extend("force", base, ctx_overrides)
  if ctx_overrides.keyword_before == nil then
    merged.keyword_before = tokens.trailing_keyword_before(tokens.parse_charset(iskeyword), merged.line_before)
  end
  return merged --[[@as ctx.full]]
end

---@param settings config.Settings
---@param ctx ctx.full
---@return any[]
local run_matcher = function(settings, ctx)
  local items = {}
  async.scope(function()
    local pull = async.wrap(function(...)
      paths.matcher(settings, ctx)
    end)
    while true do
      local batch = pull(true)
      if batch == nil then
        break
      end
      for _, item in ipairs(batch) do
        table.insert(items, item.item)
      end
    end
  end)
  return items
end

---@param items table[]
---@return string[]
local words_of = function(items)
  local out = {}
  for _, it in ipairs(items) do
    table.insert(out, it.word)
  end
  table.sort(out)
  return out
end

T.describe({ "paths.matcher" }, function(test)
  for _, case in ipairs {
    { name = "repeated parent separator", leading = "", parent = "//", typed = "./sp" },
    { name = "repeated typed separator", leading = "", parent = "/", typed = ".//sp" },
    { name = "double-slash root", leading = "/", parent = "//", typed = "./sp" },
    { name = "triple-slash root", leading = "//", parent = "//", typed = ".//sp" },
  } do
    if not lib.is_windows or case.leading == "" then
      test({ case.name }, function()
        lib.scope(function(defer)
          local dir = tmpdir()
          defer(function()
            vim.fn.delete(dir, "rf")
          end)
          touch(dir .. "/spot.txt")
          local ctx = ctx_of {
            cwd = "/nowhere",
            filename = case.leading .. dir .. case.parent .. "current.lua",
            line_before = case.typed,
            line = case.typed,
            pos = { 1, #case.typed },
          }
          local base = assert(lib_path.bases({ "file" }, ctx)())
          local expected = assert(vim.uv.fs_stat(dir))
          local actual = assert(vim.uv.fs_stat(base))
          T.eq({ actual.dev, actual.ino }, { expected.dev, expected.ino })

          local settings = settings_with { clients = { paths = { resolution = { "file" } } } }
          local items = run_matcher(settings, ctx)
          T.eq(words_of(items), { "spot.txt" })
          local edit = items[1].meta.lsp.item.textEdit
          T.eq(
            string.sub(case.typed, 1, edit.range.start.character) .. edit.newText,
            string.sub(case.typed, 1, -3) .. "spot.txt"
          )

          local absolute = case.leading .. dir .. case.parent .. "sp"
          ctx.line_before, ctx.line, ctx.pos = absolute, absolute, { 1, #absolute }
          items = run_matcher(settings, ctx)
          T.eq(words_of(items), { "spot.txt" })
          edit = items[1].meta.lsp.item.textEdit
          T.eq(
            string.sub(absolute, 1, edit.range.start.character) .. edit.newText,
            string.sub(absolute, 1, -3) .. "spot.txt"
          )
        end)
      end)
    end
  end

  test({ "./ lists the cwd as files and folders" }, function()
    local dir = tmpdir()
    touch(dir .. "/spot.txt")
    vim.fn.mkdir(dir .. "/fido")
    vim.fn.mkdir(dir .. "/rex")

    local settings = settings_with()
    local ctx = ctx_of { cwd = dir, line_before = "./", line = "./" }

    local items = run_matcher(settings, ctx)
    T.eq(words_of(items), { "fido/", "rex/", "spot.txt" })
  end)

  test({ "kind is Folder for dirs, File for files" }, function()
    local dir = tmpdir()
    touch(dir .. "/spot.txt")
    vim.fn.mkdir(dir .. "/fido")

    local settings = settings_with()
    local ctx = ctx_of { cwd = dir, line_before = "./", line = "./" }

    local items = run_matcher(settings, ctx)
    local kinds = {}
    for _, it in ipairs(items) do
      kinds[it.word] = it.kind
    end
    T.eq(kinds["spot.txt"], "File")
    T.eq(kinds["fido/"], "Folder")
  end)

  test({ "prefix-filters entries within a directory" }, function()
    local dir = tmpdir()
    touch(dir .. "/spot.txt")
    touch(dir .. "/scout.txt")
    touch(dir .. "/fido.txt")

    local settings = settings_with()
    local ctx = ctx_of { cwd = dir, line_before = "./sp", line = "./sp" }

    local items = run_matcher(settings, ctx)
    T.eq(words_of(items), { "spot.txt" })
  end)

  test({ "prefix match is case-insensitive" }, function()
    local dir = tmpdir()
    touch(dir .. "/Spot.txt")
    touch(dir .. "/Fido.txt")

    local settings = settings_with()
    local ctx = ctx_of { cwd = dir, line_before = "./sp", line = "./sp" }

    local items = run_matcher(settings, ctx)
    T.eq(words_of(items), { "Spot.txt" })
  end)

  test({ "a non-matching prefix in an existing dir yields nothing, not root" }, function()
    local dir = tmpdir()
    touch(dir .. "/spot.txt")

    local settings = settings_with()
    local ctx = ctx_of { cwd = dir, line_before = "./b", line = "./b" }

    T.eq(words_of(run_matcher(settings, ctx)), {})
  end)

  test({ "absolute path lists from /" }, function()
    local dir = tmpdir()
    touch(dir .. "/spot.txt")

    local settings = settings_with()
    local ctx = ctx_of { cwd = "/nowhere", line_before = dir .. "/", line = dir .. "/" }

    local items = run_matcher(settings, ctx)
    T.eq(words_of(items), { "spot.txt" })
  end)

  test({ "~ expands to home" }, function()
    local dir = tmpdir()
    touch(dir .. "/spot.txt")
    vim.fn.mkdir(dir .. "/fido")

    local prev = lib_path.HOME
    lib_path.HOME = dir

    local settings = settings_with()
    local ctx = ctx_of { cwd = "/", line_before = "~/", line = "~/" }
    local items = run_matcher(settings, ctx)

    lib_path.HOME = prev

    T.eq(words_of(items), { "fido/", "spot.txt" })
  end)

  test({ "bare @ produces no path completions" }, function()
    local dir = tmpdir()
    touch(dir .. "/spot.txt")
    local fake_file = "/elsewhere/current.lua"

    local settings = settings_with { clients = { paths = { resolution = { "cwd", "file" } } } }
    local ctx = ctx_of { cwd = dir, filename = fake_file, line_before = "@", line = "@" }

    local items = run_matcher(settings, ctx)
    T.eq(words_of(items), {})
  end)

  test({ "ordinary paths may contain @ in directory names" }, function()
    local dir = tmpdir()
    vim.fn.mkdir(dir .. "/@dogs")
    touch(dir .. "/@dogs/spot.txt")
    local line = dir .. "/@dogs/"

    local settings = settings_with()
    local ctx = ctx_of {
      cwd = dir,
      pos = { 1, #line },
      line_before = line,
      line = line,
      utf16_col = #line,
    }

    local items = run_matcher(settings, ctx)
    T.eq(words_of(items), { "spot.txt" })
    T.eq(items[1].meta.lsp.item.textEdit.newText, line .. "spot.txt")
  end)

  test({ "$VAR expands when set" }, function()
    local dir = tmpdir()
    touch(dir .. "/spot.txt")
    vim.uv.os_setenv("COQ_TEST_PATHS_DIR", dir)

    local settings = settings_with()
    local ctx = ctx_of { cwd = "/", line_before = "$COQ_TEST_PATHS_DIR/", line = "$COQ_TEST_PATHS_DIR/" }

    local items = run_matcher(settings, ctx)
    T.eq(words_of(items), { "spot.txt" })

    vim.uv.os_unsetenv "COQ_TEST_PATHS_DIR"
  end)

  test({ "file-base resolves to the directory of the current file" }, function()
    local dir = tmpdir()
    touch(dir .. "/spot.txt")
    touch(dir .. "/fido.txt")
    local fake_file = dir .. "/current.lua"
    touch(fake_file)

    local settings = settings_with { clients = { paths = { resolution = { "file" } } } }
    local ctx = ctx_of { cwd = "/nowhere", filename = fake_file, line_before = "./sp", line = "./sp" }

    local items = run_matcher(settings, ctx)
    T.eq(words_of(items), { "spot.txt" })
  end)

  test({ "emits lsp textEdit spanning the segment, not just the keyword" }, function()
    local dir = tmpdir()
    touch(dir .. "/spot.txt")

    local settings = settings_with()
    local ctx = ctx_of {
      cwd = dir,
      pos = { 1, 4 },
      line_before = "./sp",
      line = "./sp",
      utf16_col = 4,
    }

    local items = run_matcher(settings, ctx)
    T.eq(#items, 1)

    local lsp = items[1].meta.lsp
    T.eq(lsp.position_encoding, "utf-8")
    local edit = lsp.item.textEdit
    T.eq(edit.range.start.line, 0)
    T.eq(edit.range.start.character, 0)
    T.eq(edit.range["end"].character, 10)
    T.eq(edit.newText, "./spot.txt")
  end)

  test({ "wildignore filters matching entries end-to-end" }, function()
    local dir = tmpdir()
    touch(dir .. "/spot.txt")
    touch(dir .. "/rex.o")

    local settings = settings_with()
    local ctx = ctx_of { cwd = dir, line_before = "./", line = "./", wildignore = "*.o" }

    local items = run_matcher(settings, ctx)
    T.eq(words_of(items), { "spot.txt" })
  end)
end)
