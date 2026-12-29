local M = {}

-- Easily editable defaults & behavior switchers
M.config = {
  -- Behavior switchers (toggle true/false to change behavior):
  delete_originals = false,  -- true = delete old image files on disk | false = keep old image files
  replace_old_lines = false, -- true = delete old lines & replace first | false = keep old lines & add collage at the end

  -- Collage layout settings:
  cols = 0,                -- 0 = auto grid (ceil(sqrt(n)))
  cell_width = 800,
  cell_height = 600,
  gap = 8,
  bg = "#1e1e1e",
  mode = "stretch",        -- "stretch" | "contain"
  format = "png",          -- output image extension
}

local IMG_EXTS = {
  png = true,
  jpg = true,
  jpeg = true,
  webp = true,
  gif = true,
  bmp = true,
  tiff = true,
  tif = true,
  avif = true,
}

local SCRIPT_PATH = vim.fn.stdpath("config") .. "/lua/personal/make_collage.py"

local function get_gallery_path()
  local lines = vim.api.nvim_buf_get_lines(0, 0, -1, false)
  local in_gallery = false
  local in_code = false

  for _, line in ipairs(lines) do
    if line:match("^#%s*gallery") then
      in_gallery = true
    elseif in_gallery and line:match("^```img%-gallery") then
      in_code = true
    elseif in_code then
      local p = line:match("^path:%s*(.+)")
      if p then
        return vim.trim(p)
      elseif line:match("^```") then
        in_code = false
        in_gallery = false
      end
    end
  end
  return nil
end

local function is_local_image(target)
  if not target or target == "" or target:match("^https?://") then
    return false
  end
  local clean = target:gsub("[%?#].*$", "")
  local ext = clean:match("%.([%w]+)$")
  return ext ~= nil and IMG_EXTS[ext:lower()] == true
end

-- Extract image path(s) and trailing/last non-image link like [link](https://...) from a line
local function parse_line(line)
  local imgs = {}
  local last_link = nil

  -- Scan markdown links: ![alt](target) or [alt](target)
  local pos = 1
  while true do
    local s, e, bang, alt, target = line:find("(!?)%[([^%]]*)%]%(%s*([^%)]-)%s*%)", pos)
    if not s then break end

    local clean_target = target:gsub("[%?#].*$", "")
    if is_local_image(clean_target) then
      table.insert(imgs, clean_target)
    elseif bang == "" then
      last_link = "[" .. alt .. "](" .. target .. ")"
    end
    pos = e + 1
  end

  -- Also support Obsidian wikilinks: ![[img.png]]
  if #imgs == 0 then
    for target in line:gmatch("!%[%[%s*(.-)%s*%]%]") do
      local clean = target:gsub("|.*$", ""):gsub("[%?#].*$", "")
      if is_local_image(clean) then
        table.insert(imgs, clean)
      end
    end
  end

  return imgs, last_link
end

local function resolve_image_path(path, buf_dir, cwd, gallery_dir)
  if path:sub(1, 1) == "/" or path:sub(1, 1) == "~" then
    local abs = vim.fn.expand(path)
    return vim.fn.filereadable(abs) == 1 and abs or nil
  end

  local candidates = {}
  if buf_dir ~= "" then
    table.insert(candidates, buf_dir .. "/" .. path)
  end
  table.insert(candidates, cwd .. "/" .. path)
  if gallery_dir and gallery_dir ~= "" then
    local g_abs = (gallery_dir:sub(1, 1) == "/" or gallery_dir:sub(1, 1) == "~")
      and vim.fn.expand(gallery_dir)
      or (cwd .. "/" .. gallery_dir)
    table.insert(candidates, g_abs .. "/" .. path)
  end

  for _, c in ipairs(candidates) do
    if vim.fn.filereadable(c) == 1 then
      return vim.fn.fnamemodify(c, ":p")
    end
  end
  return nil
end

local function build_output_paths(first_abs, buf_dir, cwd, gallery_dir, ext)
  local out_dir
  if gallery_dir and gallery_dir ~= "" then
    out_dir = (gallery_dir:sub(1, 1) == "/" or gallery_dir:sub(1, 1) == "~")
      and vim.fn.expand(gallery_dir)
      or (cwd .. "/" .. gallery_dir)
  else
    out_dir = vim.fn.fnamemodify(first_abs, ":h")
  end

  out_dir = vim.fn.fnamemodify(out_dir, ":p"):gsub("/$", "")
  vim.fn.mkdir(out_dir, "p")

  local ts = os.time()
  local abs_out = string.format("%s/collage_%d.%s", out_dir, ts, ext)
  local n = 1
  while vim.fn.filereadable(abs_out) == 1 do
    n = n + 1
    abs_out = string.format("%s/collage_%d_%d.%s", out_dir, ts, n, ext)
  end

  local cwd_norm = vim.fn.fnamemodify(cwd, ":p"):gsub("/$", "")
  local buf_norm = buf_dir ~= "" and vim.fn.fnamemodify(buf_dir, ":p"):gsub("/$", "") or ""

  local md_path = abs_out
  if abs_out:sub(1, #cwd_norm + 1) == cwd_norm .. "/" then
    md_path = abs_out:sub(#cwd_norm + 2)
  elseif buf_norm ~= "" and abs_out:sub(1, #buf_norm + 1) == buf_norm .. "/" then
    md_path = abs_out:sub(#buf_norm + 2)
  end

  return abs_out, md_path
end

local function parse_args(args, bang)
  local cfg = vim.deepcopy(M.config)
  if bang then
    cfg.delete_originals = true
    cfg.replace_old_lines = true
  end
  for _, arg in ipairs(args or {}) do
    if arg == "keep" then
      cfg.delete_originals = false
      cfg.replace_old_lines = false
    elseif arg == "delete" or arg == "replace" then
      cfg.delete_originals = true
      cfg.replace_old_lines = true
    elseif arg == "stretch" or arg == "contain" then
      cfg.mode = arg
    else
      local k, v = arg:match("^([%w_]+)=(.+)$")
      if k and v then
        if k == "cols" or k == "cell_width" or k == "cell_height" or k == "gap" then
          cfg[k] = tonumber(v) or cfg[k]
        elseif k == "bg" or k == "mode" or k == "format" then
          cfg[k] = v
        end
      end
    end
  end
  return cfg
end

function M.make(line1, line2, opts)
  opts = opts or {}
  local cfg = parse_args(opts.fargs, opts.bang)

  local bufnr = vim.api.nvim_get_current_buf()
  local cwd = vim.fn.getcwd()
  local buf_dir = vim.fn.expand("%:p:h")
  local gallery_dir = get_gallery_path()

  local lines = vim.api.nvim_buf_get_lines(bufnr, line1 - 1, line2, false)
  local abs_images = {}
  local image_rows = {} -- 1-based buffer line numbers containing images
  local last_link = nil

  for i, line in ipairs(lines) do
    local imgs, link = parse_line(line)
    if #imgs > 0 then
      table.insert(image_rows, line1 + i - 1)
      for _, raw_path in ipairs(imgs) do
        local abs = resolve_image_path(raw_path, buf_dir, cwd, gallery_dir)
        if not abs then
          vim.notify("Collage: image not found: " .. raw_path, vim.log.levels.ERROR)
          return
        end
        table.insert(abs_images, abs)
      end
    end
    if link then
      last_link = link
    end
  end

  if #abs_images < 2 then
    vim.notify("Collage: need at least 2 images in selection (found " .. #abs_images .. ")", vim.log.levels.WARN)
    return
  end

  local abs_out, md_out = build_output_paths(abs_images[1], buf_dir, cwd, gallery_dir, cfg.format)

  local cmd = {
    "python3",
    SCRIPT_PATH,
    "--out", abs_out,
    "--cols", tostring(cfg.cols),
    "--cell-width", tostring(cfg.cell_width),
    "--cell-height", tostring(cfg.cell_height),
    "--gap", tostring(cfg.gap),
    "--bg", tostring(cfg.bg),
    "--mode", tostring(cfg.mode),
  }
  for _, p in ipairs(abs_images) do
    table.insert(cmd, p)
  end

  local res = vim.system(cmd, { text = true }):wait()
  if res.code ~= 0 then
    vim.notify("Collage failed:\n" .. (res.stderr or res.stdout or ""), vim.log.levels.ERROR)
    return
  end

  -- Switcher 1: delete old image files from disk or keep them
  if cfg.delete_originals then
    local deleted = {}
    for _, p in ipairs(abs_images) do
      if p ~= abs_out and not deleted[p] then
        vim.fn.delete(p)
        deleted[p] = true
      end
    end
  end

  -- Switcher 2: replace old lines at first occurrence OR keep old lines and append at the end
  if cfg.replace_old_lines then
    local first_row = image_rows[1]
    local first_line = vim.api.nvim_buf_get_lines(bufnr, first_row - 1, first_row, false)[1] or ""
    local indent = first_line:match("^(%s*)") or ""
    local collage_line = indent .. string.format("![](%s)%s", md_out, last_link or "")

    for i = #image_rows, 2, -1 do
      local r = image_rows[i]
      vim.api.nvim_buf_set_lines(bufnr, r - 1, r, false, {})
    end
    vim.api.nvim_buf_set_lines(bufnr, first_row - 1, first_row, false, { collage_line })
  else
    local last_row = image_rows[#image_rows]
    local last_line = vim.api.nvim_buf_get_lines(bufnr, last_row - 1, last_row, false)[1] or ""
    local indent = last_line:match("^(%s*)") or ""
    local collage_line = indent .. string.format("![](%s)%s", md_out, last_link or "")

    vim.api.nvim_buf_set_lines(bufnr, last_row, last_row, false, { collage_line })
  end

  vim.notify(string.format("Collage created (%d images) -> %s", #abs_images, md_out), vim.log.levels.INFO)
end

function M.make_visual()
  local l1 = vim.fn.line("'<")
  local l2 = vim.fn.line("'>")
  if l1 > l2 then l1, l2 = l2, l1 end
  M.make(l1, l2)
end

return M
