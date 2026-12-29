local M = {}

local IMG_EXTS = {
  png = true,
  jpg = true,
  jpeg = true,
  webp = true,
  svg = true,
  gif = true,
  bmp = true,
  tiff = true,
  tif = true,
  avif = true,
  ico = true,
}

local function extract_image_paths(line, allow_cfile)
  local paths = {}

  -- 1. Check markdown links ![alt](path) or [alt](path) with image extension or explicit !
  for bang, target in line:gmatch("(!?)%[[^%]]*%]%(%s*([^%)]-)%s*%)") do
    local clean = target:gsub("^<(.-)>$", "%1"):gsub("[%?#].*$", "")
    if clean ~= "" and not clean:match("^https?://") then
      local ext = clean:match("%.([%w]+)$")
      if (ext and IMG_EXTS[ext:lower()]) or bang == "!" then
        table.insert(paths, clean)
      end
    end
  end

  -- 2. Check Obsidian wikilinks ![[path]] or [[path]] with image extension or explicit !
  for bang, target in line:gmatch("(!?)%[%[%s*([^%]]-)%s*%]%]") do
    local clean = target:gsub("|.*$", ""):gsub("[%?#].*$", "")
    if clean ~= "" then
      local ext = clean:match("%.([%w]+)$")
      if (ext and IMG_EXTS[ext:lower()]) or bang == "!" then
        table.insert(paths, clean)
      end
    end
  end

  -- 3. Check HTML src="path"
  for target in line:gmatch([[src=["']%s*(.-)%s*["']]) do
    local clean = target:gsub("[%?#].*$", "")
    if clean ~= "" and not clean:match("^https?://") then
      local ext = clean:match("%.([%w]+)$")
      if ext and IMG_EXTS[ext:lower()] then
        table.insert(paths, clean)
      end
    end
  end

  -- 4. Optional <cfile> fallback for single-line normal mode
  if #paths == 0 and allow_cfile then
    local cfile = vim.fn.expand("<cfile>")
    if cfile and cfile ~= "" then
      table.insert(paths, cfile:gsub("^<(.-)>$", "%1"):gsub("[%?#].*$", ""))
    end
  end

  return paths
end

local function resolve_abs_path(rel_or_abs)
  if rel_or_abs:sub(1, 1) == "/" or rel_or_abs:sub(1, 1) == "~" then
    return vim.fn.expand(rel_or_abs)
  end

  local cwd = vim.fn.getcwd()
  local buf_dir = vim.fn.expand("%:p:h")

  local cwd_path = cwd .. "/" .. rel_or_abs
  if vim.fn.filereadable(cwd_path) == 1 then
    return cwd_path
  end

  if buf_dir ~= "" then
    local buf_path = buf_dir .. "/" .. rel_or_abs
    if vim.fn.filereadable(buf_path) == 1 then
      return buf_path
    end
  end

  return cwd_path
end

function M.delete()
  local line = vim.api.nvim_get_current_line()
  local paths = extract_image_paths(line, true)
  local rel_or_abs = paths[1]

  if not rel_or_abs or rel_or_abs == "" then
    vim.notify("DeletePhoto: no path found under cursor", vim.log.levels.WARN)
    return
  end

  for _, p in ipairs(paths) do
    local abs_path = resolve_abs_path(p)
    if vim.fn.filereadable(abs_path) == 0 then
      vim.notify("DeletePhoto: file not found:\n" .. abs_path, vim.log.levels.WARN)
    else
      vim.fn.delete(abs_path)
    end
  end

  -- Delete the current line
  local row = vim.api.nvim_win_get_cursor(0)[1]
  vim.api.nvim_buf_set_lines(0, row - 1, row, false, {})

  vim.schedule(function()
    vim.notify("Deleted: " .. table.concat(paths, ", "), vim.log.levels.INFO)
  end)
end

function M.delete_visual()
  local l1 = vim.fn.line("'<")
  local l2 = vim.fn.line("'>")
  if l1 > l2 then l1, l2 = l2, l1 end

  local lines = vim.api.nvim_buf_get_lines(0, l1 - 1, l2, false)
  local rows_to_delete = {}
  local deleted_files = {}
  local seen = {}
  local missing = 0

  for i, line in ipairs(lines) do
    local paths = extract_image_paths(line, false)
    if #paths > 0 then
      table.insert(rows_to_delete, l1 + i - 1)
      for _, p in ipairs(paths) do
        local abs_path = resolve_abs_path(p)
        if not seen[abs_path] then
          seen[abs_path] = true
          if vim.fn.filereadable(abs_path) == 1 then
            vim.fn.delete(abs_path)
            table.insert(deleted_files, p)
          else
            missing = missing + 1
          end
        end
      end
    end
  end

  if #rows_to_delete == 0 then
    vim.notify("DeletePhoto: no images found in selection", vim.log.levels.WARN)
    return
  end

  for i = #rows_to_delete, 1, -1 do
    local r = rows_to_delete[i]
    vim.api.nvim_buf_set_lines(0, r - 1, r, false, {})
  end

  local msg = string.format("Deleted %d image line(s) (%d file(s))", #rows_to_delete, #deleted_files)
  if missing > 0 then
    msg = msg .. string.format(", %d file(s) missing on disk", missing)
  end
  vim.schedule(function()
    vim.notify(msg, vim.log.levels.INFO)
  end)
end

return M
