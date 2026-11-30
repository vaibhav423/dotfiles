local M = {}

local function get_gallery_path()
  local lines = vim.api.nvim_buf_get_lines(0, 0, -1, false)
  local in_gallery = false
  local in_code = false
  local target_path = nil

  for _, line in ipairs(lines) do
    if line:match("^#%s*gallery") then
      in_gallery = true
    elseif in_gallery and line:match("^```img%-gallery") then
      in_code = true
    elseif in_code then
      local p = line:match("^path:%s*(.+)")
      if p then
        target_path = vim.trim(p)
        break
      elseif line:match("^```") then
        in_code = false
        in_gallery = false
      end
    end
  end
  return target_path
end

M.open_gallery = function()
  local target_path = get_gallery_path()

  if target_path then
    local cmd = string.format("find %s -maxdepth 1 -type f | sort -V | nsxiv -", vim.fn.shellescape(target_path))
    vim.fn.jobstart({ "sh", "-c", cmd }, { detach = true })
    print("Opening nsxiv for: " .. target_path)
  else
    vim.notify("Gallery path not found", vim.log.levels.WARN)
  end
end

local IMAGE_MIME_TYPES = {
  { mime = "image/png", ext = "png" },
  { mime = "image/jpeg", ext = "jpg" },
  { mime = "image/jpg", ext = "jpg" },
  { mime = "image/webp", ext = "webp" },
  { mime = "image/gif", ext = "gif" },
  { mime = "image/avif", ext = "avif" },
  { mime = "image/tiff", ext = "tiff" },
  { mime = "image/bmp", ext = "bmp" },
  { mime = "image/svg+xml", ext = "svg" },
}

local FILE_IMAGE_EXTS = {
  png = "png",
  jpg = "jpg",
  jpeg = "jpg",
  webp = "webp",
  gif = "gif",
  avif = "avif",
  tiff = "tiff",
  tif = "tiff",
  bmp = "bmp",
  svg = "svg",
}

local function get_clipboard_types(is_wayland)
  local cmd = is_wayland and "wl-paste --list-types 2>/dev/null" or "xclip -selection clipboard -t TARGETS -o 2>/dev/null"
  local lines = vim.fn.systemlist(cmd)
  if vim.v.shell_error ~= 0 then
    return {}
  end
  local types = {}
  for _, line in ipairs(lines) do
    local t = vim.trim(line):lower()
    if t ~= "" then
      types[t] = true
    end
  end
  return types
end

local function pick_image_mime(types)
  for _, entry in ipairs(IMAGE_MIME_TYPES) do
    if types[entry.mime] then
      return entry.mime, entry.ext
    end
  end
  return nil, nil
end

local function get_uri_image_path(is_wayland)
  local cmd = is_wayland and "wl-paste --type text/uri-list 2>/dev/null" or "xclip -selection clipboard -t text/uri-list -o 2>/dev/null"
  local lines = vim.fn.systemlist(cmd)
  if vim.v.shell_error ~= 0 then
    return nil, nil
  end
  for _, line in ipairs(lines) do
    local uri = vim.trim(line)
    if uri:match("^file://") then
      local path = uri:gsub("^file://", ""):gsub("%%(%x%x)", function(hex)
        return string.char(tonumber(hex, 16))
      end)
      local ext = path:match("%.([%w]+)$")
      local norm_ext = ext and FILE_IMAGE_EXTS[ext:lower()]
      if norm_ext and vim.fn.filereadable(path) == 1 then
        return path, norm_ext
      end
    end
  end
  return nil, nil
end

M.paste_image = function()
  local dir = get_gallery_path() or "Assets"

  -- Create directory if it doesn't exist
  vim.fn.mkdir(dir, "p")

  local is_wayland = os.getenv("WAYLAND_DISPLAY") ~= nil
  local types = get_clipboard_types(is_wayland)
  local mime, ext = pick_image_mime(types)

  local timestamp = os.time()
  local filepath

  if mime then
    filepath = dir .. "/" .. timestamp .. "." .. ext
    local cmd
    if is_wayland then
      cmd = string.format("wl-paste --type %s > %s 2>/dev/null", vim.fn.shellescape(mime), vim.fn.shellescape(filepath))
    else
      cmd = string.format("xclip -selection clipboard -t %s -o > %s 2>/dev/null", vim.fn.shellescape(mime), vim.fn.shellescape(filepath))
    end
    os.execute(cmd)
  elseif types["text/uri-list"] then
    local src_path, file_ext = get_uri_image_path(is_wayland)
    if src_path then
      filepath = dir .. "/" .. timestamp .. "." .. file_ext
      local uv = vim.uv or vim.loop
      local ok = uv.fs_copyfile(src_path, filepath)
      if not ok then
        vim.notify("Failed to copy image from clipboard path: " .. src_path, vim.log.levels.ERROR)
        return
      end
    end
  end

  if not filepath then
    vim.notify("Failed to paste image or clipboard does not contain an image", vim.log.levels.ERROR)
    return
  end

  -- Check if the file was created and is not empty
  local f = io.open(filepath, "rb")
  if not f then
    vim.notify("Failed to paste image or clipboard does not contain an image", vim.log.levels.ERROR)
    return
  end
  local size = f:seek("end")
  f:close()

  if not size or size == 0 then
    vim.fn.delete(filepath)
    vim.notify("Failed to paste image or clipboard does not contain an image", vim.log.levels.ERROR)
    return
  end

  local insert_text = string.format("![](%s)", filepath)
  local row, col = unpack(vim.api.nvim_win_get_cursor(0))
  local current_line = vim.api.nvim_buf_get_lines(0, row - 1, row, false)[1] or ""

  local new_line = string.sub(current_line, 1, col) .. insert_text .. string.sub(current_line, col + 1)
  vim.api.nvim_buf_set_lines(0, row - 1, row, false, {new_line})

  vim.api.nvim_win_set_cursor(0, {row, col + #insert_text})
end

return M
