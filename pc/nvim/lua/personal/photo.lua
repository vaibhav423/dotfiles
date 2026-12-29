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
  { mime = "image/x-icon", ext = "ico" },
}

local MIME_TO_EXT = {}
for _, entry in ipairs(IMAGE_MIME_TYPES) do
  MIME_TO_EXT[entry.mime] = entry.ext
end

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
  ico = "ico",
}

local function unique_filepath(dir, ext)
  local ts = os.time()
  local path = string.format("%s/%d.%s", dir, ts, ext)
  local i = 1
  while vim.fn.filereadable(path) == 1 do
    i = i + 1
    path = string.format("%s/%d_%d.%s", dir, ts, i, ext)
  end
  return path
end

local function decode_html_entities(str)
  return (str
    :gsub("&amp;", "&")
    :gsub("&lt;", "<")
    :gsub("&gt;", ">")
    :gsub("&quot;", '"')
    :gsub("&#39;", "'"))
end

local function unescape_uri_path(uri)
  local path = uri:gsub("^file://", ""):gsub("%%(%x%x)", function(hex)
    return string.char(tonumber(hex, 16))
  end)
  return path
end

local function ext_from_url_or_path(target)
  local clean = target:gsub("[%?#].*$", "")
  local ext = clean:match("%.([%w]+)$")
  return ext and FILE_IMAGE_EXTS[ext:lower()] or nil
end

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
  -- Fallback for any other image/* MIME type
  for t, _ in pairs(types) do
    local sub = t:match("^image/([%w%+%-%.]+)")
    if sub then
      sub = sub:gsub("%+.*$", "")
      local ext = MIME_TO_EXT[t] or FILE_IMAGE_EXTS[sub] or sub
      return t, ext
    end
  end
  return nil, nil
end

local function read_clipboard_text(is_wayland, mime)
  local args
  if is_wayland then
    args = mime and { "wl-paste", "--no-newline", "--type", mime } or { "wl-paste", "--no-newline" }
  else
    args = mime and { "xclip", "-selection", "clipboard", "-t", mime, "-o" } or { "xclip", "-selection", "clipboard", "-o" }
  end
  local res = vim.system(args, { text = true }):wait()
  if res.code == 0 and res.stdout and res.stdout ~= "" then
    return res.stdout
  end
  return nil
end

local function get_uri_image_path(is_wayland)
  local content = read_clipboard_text(is_wayland, "text/uri-list")
  if not content then return nil, nil end
  for line in content:gmatch("[^\r\n]+") do
    local uri = vim.trim(line)
    if uri:match("^file://") then
      local path = unescape_uri_path(uri)
      local norm_ext = ext_from_url_or_path(path)
      if norm_ext and vim.fn.filereadable(path) == 1 then
        return path, norm_ext
      end
    end
  end
  return nil, nil
end

-- Extract image source (URL, data URI, or file path) from HTML/plain-text clipboard
local function extract_source_from_text(text)
  if not text or text == "" then return nil end

  -- 1. HTML <img ... src="...">
  for tag in text:gmatch("<%s*[Ii][Mm][Gg]%s[^>]->") do
    local src = tag:match([[%ssrc%s*=%s*"([^"]+)"]]) or tag:match([[%ssrc%s*=%s*'([^']+)']])
    if src and src ~= "" then
      return decode_html_entities(vim.trim(src))
    end
  end

  -- 2. Markdown image ![alt](url_or_path)
  local md_src = text:match("!%[[^%]]*%]%(%s*([^%s%)]+)")
  if md_src and md_src ~= "" then
    return vim.trim(md_src)
  end

  -- 3. Plain URL or file path
  local trimmed = vim.trim(text)
  if not trimmed:find("[\r\n]") then
    if trimmed:match("^https?://%S+$") or trimmed:match("^data:image/") or trimmed:match("^file://%S+$") then
      return trimmed
    end
    if ext_from_url_or_path(trimmed) and vim.fn.filereadable(vim.fn.expand(trimmed)) == 1 then
      return vim.fn.expand(trimmed)
    end
  end

  return nil
end

local function save_data_uri(dir, src)
  local mime, b64 = src:match("^data:([^;]+);base64,(.+)$")
  if not mime or not b64 then return nil end
  mime = mime:lower()
  local ext = MIME_TO_EXT[mime] or FILE_IMAGE_EXTS[mime:match("^image/([%w]+)") or ""]
  if not ext then return nil end

  local ok, raw = pcall(vim.base64.decode, b64:gsub("%s+", ""))
  if not ok or not raw or raw == "" then return nil end

  local filepath = unique_filepath(dir, ext)
  local f = io.open(filepath, "wb")
  if not f then return nil end
  f:write(raw)
  f:close()
  return filepath
end

local function download_image_url(dir, url)
  local tmp = vim.fn.tempname()
  local res = vim.system({
    "curl", "-fsSL",
    "-A", "Mozilla/5.0",
    "-w", "%{content_type}",
    "-o", tmp,
    url,
  }, { text = true }):wait()

  if res.code ~= 0 then
    pcall(vim.fn.delete, tmp)
    return nil, "Failed to download image from URL"
  end

  local ct = vim.trim((res.stdout or ""):lower()):gsub(";.*$", "")
  local ext = MIME_TO_EXT[ct]
  if not ext and ct:match("^image/") then
    local sub = ct:match("^image/([%w]+)")
    ext = sub and (FILE_IMAGE_EXTS[sub] or sub)
  end
  if not ext then
    ext = ext_from_url_or_path(url)
  end

  if not ext then
    pcall(vim.fn.delete, tmp)
    return nil, "Clipboard URL did not return an image (Content-Type: " .. ct .. ")"
  end

  local filepath = unique_filepath(dir, ext)
  local uv = vim.uv or vim.loop
  local ok = uv.fs_rename(tmp, filepath)
  if not ok then
    ok = uv.fs_copyfile(tmp, filepath)
    pcall(vim.fn.delete, tmp)
  end
  if not ok then
    return nil, "Failed to save downloaded image"
  end
  return filepath, nil
end

M.paste_image = function()
  local dir = get_gallery_path() or "Assets"
  vim.fn.mkdir(dir, "p")

  local is_wayland = os.getenv("WAYLAND_DISPLAY") ~= nil
  local types = get_clipboard_types(is_wayland)
  local mime, ext = pick_image_mime(types)

  local filepath

  if mime then
    filepath = unique_filepath(dir, ext)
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
      filepath = unique_filepath(dir, file_ext)
      local uv = vim.uv or vim.loop
      local ok = uv.fs_copyfile(src_path, filepath)
      if not ok then
        vim.notify("Failed to copy image from clipboard path: " .. src_path, vim.log.levels.ERROR)
        return
      end
    end
  end

  -- Fallback: inspect text/html or plain text for <img>, image URL, data URI, or local path
  if not filepath then
    local clip_text = (types["text/html"] and read_clipboard_text(is_wayland, "text/html"))
      or read_clipboard_text(is_wayland, nil)
    local src = extract_source_from_text(clip_text)

    if src then
      if src:match("^data:image/") then
        filepath = save_data_uri(dir, src)
      elseif src:match("^file://") then
        local local_path = unescape_uri_path(src)
        local file_ext = ext_from_url_or_path(local_path)
        if file_ext and vim.fn.filereadable(local_path) == 1 then
          filepath = unique_filepath(dir, file_ext)
          local uv = vim.uv or vim.loop
          if not uv.fs_copyfile(local_path, filepath) then
            filepath = nil
          end
        end
      elseif src:match("^https?://") then
        local err
        filepath, err = download_image_url(dir, src)
        if not filepath then
          vim.notify(err or "Failed to download image", vim.log.levels.ERROR)
          return
        end
      elseif vim.fn.filereadable(src) == 1 then
        local file_ext = ext_from_url_or_path(src)
        if file_ext then
          filepath = unique_filepath(dir, file_ext)
          local uv = vim.uv or vim.loop
          if not uv.fs_copyfile(src, filepath) then
            filepath = nil
          end
        end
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
  vim.api.nvim_buf_set_lines(0, row - 1, row, false, { new_line })

  vim.api.nvim_win_set_cursor(0, { row, col + #insert_text })
end

return M
