-- markdown_bake.lua
-- Converts a rendered markdown buffer to plain text by writing all virtual-text
-- renders back as real buffer characters.
--
-- Two sources of "rendered" content are handled:
--   1. render-markdown.nvim marks (decorator cache)
--   2. treesitter 'conceal' captures on markdown_inline (**bold**, *italic*, `code`)
--
-- Per-row strategy (rows always processed descending so inserts don't shift positions):
--
--   A) virt_lines (above/below)
--        → Table top/bottom borders, latex above/below lines → real lines inserted
--
--   B) virt_text pos='overlay' with end_col  — only SUBSTANTIVE ones:
--        Table pipes  | → │
--        Table sep    |---|---| → ├───┼───┤
--        HR           --- → ────────── (full width)
--        Latex inline $...$ → unicode (via inline pos + conceal='')
--        Blockquote   > → ▋
--      SKIPPED (source already readable plain text):
--        Heading      # / ## → icon  (keep the # prefix)
--        Bullet       - / * → ● / ○  (keep the - marker)
--        Checkbox     icon   (keep - [ ] / - [x])
--
--   C) render-markdown conceal='' with no virt_text — inline highlights only:
--        ==text== → text  (strip the == markers)
--        Checkbox conceal markers are skipped (source is already readable)
--
--   D) treesitter conceal captures:
--        **bold** → bold   *italic* → italic   `code` → code

local M = {}

-- ── helpers ──────────────────────────────────────────────────────────────────

local function vl_text(vl)
    local parts = {}
    for _, chunk in ipairs(vl) do parts[#parts + 1] = chunk[1] end
    local s = table.concat(parts)
    return s:match("^(.-) *$") or s  -- rtrim trailing spaces
end

local function vt_text(vt)
    local parts = {}
    for _, chunk in ipairs(vt) do parts[#parts + 1] = chunk[1] end
    return table.concat(parts)
end

-- Return true if the hl_group string (or first chunk's hl) is a Table group
local function is_table_hl(vt)
    if not vt or #vt == 0 then return false end
    local hl = vt[1][2]
    if type(hl) ~= "string" then return false end
    return hl:match("^RenderMarkdownTable") ~= nil
end

-- Determine whether an overlay mark is substantive (should be baked into plain text)
-- or purely cosmetic (heading icon, bullet glyph, checkbox icon — source is fine as-is).
local function is_substantive_overlay(mark, line)
    local o   = mark.opts
    local vt  = o.virt_text or {}
    local src = line:sub(mark.start_col + 1, o.end_col)

    -- Latex inline: virt_text_pos == 'inline' + conceal == ''
    -- (handled separately in collect_rm_marks, included as overlay there)

    -- Table pipes and borders: hl group is RenderMarkdownTable*
    if is_table_hl(vt) then return true end

    -- Horizontal rule: source is "---" / "***" / "___", no end_col (overlays full line)
    -- We detect it by: no end_col but virt_text contains box-drawing dashes
    if not o.end_col and vt[1] then
        local text = vt[1][1] or ""
        if text:match("^[─]+$") then return true end
    end

    -- Blockquote bar: source is ">" (single char), hl is RenderMarkdownQuote*
    if vt[1] and type(vt[1][2]) == "string" and vt[1][2]:match("^RenderMarkdownQuote") then
        return true
    end

    -- Cosmetic: heading (source is "#", "##", etc.)
    if src:match("^#+$") then return false end

    -- Cosmetic: bullet marker (source is "- " or "* " or "  - " etc.)
    if src:match("^%s*[%-%*%+] $") or src:match("^%s*[%-%*%+]$") then return false end

    -- Cosmetic: checkbox icon overlay (no end_col, overlaid on "[x]" position)
    if not o.end_col then return false end

    -- Default: include anything else with an end_col (e.g. future elements)
    return true
end

-- ── source A+B+C: render-markdown decorator marks ────────────────────────────

---@class BakeRow
---@field overlays  {start_col:integer, end_col:integer|nil, text:string}[]
---@field deletions {start_col:integer, end_col:integer}[]
---@field above     string[]
---@field below     string[]

local function new_row()
    return { overlays = {}, deletions = {}, above = {}, below = {} }
end

local function collect_rm_marks(buf, start_line, end_line)
    local ui_ok, ui = pcall(require, "render-markdown.core.ui")
    if not ui_ok or not ui.cache then
        return nil, "render-markdown not loaded"
    end
    local dec = ui.cache[buf]
    if not dec then
        return nil, "render-markdown has not rendered this buffer yet\n(try :RenderMarkdown enable first)"
    end

    local rows = {} ---@type table<integer, BakeRow>
    local function rd(r)
        rows[r] = rows[r] or new_row()
        return rows[r]
    end

    for _, extmark in ipairs(dec:get()) do
        local mark = extmark:get()
        local o    = mark.opts
        local row  = mark.start_row

        if row < start_line or row >= end_line then goto continue end

        local line = vim.api.nvim_buf_get_lines(buf, row, row + 1, false)[1] or ""

        -- A) virtual lines (table borders, latex above/below)
        if o.virt_lines then
            local d = rd(row)
            local lines = {}
            for _, vl in ipairs(o.virt_lines) do
                lines[#lines + 1] = vl_text(vl)
            end
            if o.virt_lines_above then
                for _, l in ipairs(lines) do d.above[#d.above + 1] = l end
            else
                for _, l in ipairs(lines) do d.below[#d.below + 1] = l end
            end

        -- B) latex inline (virt_text_pos='inline', conceal='', end_col set)
        elseif o.virt_text_pos == "inline" and o.conceal == "" and o.end_col then
            local d = rd(row)
            d.overlays[#d.overlays + 1] = {
                start_col = mark.start_col,
                end_col   = o.end_col,
                text      = vt_text(o.virt_text or {}),
            }

        -- B) overlay virt_text — only substantive ones
        elseif o.virt_text_pos == "overlay" then
            if is_substantive_overlay(mark, line) then
                local d = rd(row)
                d.overlays[#d.overlays + 1] = {
                    start_col = mark.start_col,
                    end_col   = o.end_col,  -- may be nil for HR
                    text      = vt_text(o.virt_text or {}),
                }
            end

        -- C) render-markdown conceal='' (no virt_text) — inline highlights only
        elseif o.conceal == "" and o.end_col and not o.virt_text then
            local span = line:sub(mark.start_col + 1, o.end_col)
            if span == "==" then
                local d = rd(row)
                d.deletions[#d.deletions + 1] = {
                    start_col = mark.start_col,
                    end_col   = o.end_col,
                }
            end
        end

        ::continue::
    end

    return rows, nil
end

-- ── source D: treesitter conceal captures (**bold**, *italic*, `code`) ───────

local function collect_ts_conceal(buf, start_line, end_line)
    local result = {} ---@type table<integer, {start_col:integer, end_col:integer}[]>

    local ok, parser = pcall(vim.treesitter.get_parser, buf, "markdown")
    if not ok or not parser then return result end
    parser:parse(true)

    parser:for_each_tree(function(tree, ltree)
        if ltree:lang() ~= "markdown_inline" then return end
        local root = tree:root()
        local q    = vim.treesitter.query.get("markdown_inline", "highlights")
        if not q then return end

        for id, node, meta in q:iter_captures(root, buf) do
            if q.captures[id] == "conceal" and meta and meta.conceal ~= nil then
                local sr, sc, _, ec = node:range()
                if sr >= start_line and sr < end_line then
                    result[sr] = result[sr] or {}
                    result[sr][#result[sr] + 1] = { start_col = sc, end_col = ec }
                end
            end
        end
    end)

    return result
end

-- ── apply all edits to the buffer ────────────────────────────────────────────

local function apply(buf, rm_rows, ts_conceal)
    -- merge ts_conceal deletions into rm_rows
    for row, spans in pairs(ts_conceal) do
        rm_rows[row] = rm_rows[row] or new_row()
        for _, s in ipairs(spans) do
            rm_rows[row].deletions[#rm_rows[row].deletions + 1] = s
        end
    end

    local row_list = vim.tbl_keys(rm_rows)
    table.sort(row_list, function(a, b) return a > b end)

    local n_overlays  = 0
    local n_deletions = 0
    local n_vl_rows   = 0

    for _, row in ipairs(row_list) do
        local info = rm_rows[row]
        local src  = vim.api.nvim_buf_get_lines(buf, row, row + 1, false)[1]
        if not src then goto next_row end

        -- Collect all edits: overlays + deletions, unified as {sc, ec, rep}
        local edits = {}

        for _, ov in ipairs(info.overlays) do
            if ov.end_col then
                -- normal span overlay
                edits[#edits + 1] = { sc = ov.start_col, ec = ov.end_col, rep = ov.text }
            else
                -- whole-line overlay (HR: --- → ────): replace entire line
                edits[#edits + 1] = { sc = 0, ec = #src, rep = ov.text }
            end
            n_overlays = n_overlays + 1
        end

        for _, del in ipairs(info.deletions) do
            edits[#edits + 1] = { sc = del.start_col, ec = del.end_col, rep = "" }
            n_deletions = n_deletions + 1
        end

        -- sort descending by start_col → splice right-to-left
        table.sort(edits, function(a, b) return a.sc > b.sc end)

        local center = src
        for _, e in ipairs(edits) do
            center = center:sub(1, e.sc) .. e.rep .. center:sub(e.ec + 1)
        end

        -- build replacement block: above + center + below
        local new_lines = {}
        for _, l in ipairs(info.above) do new_lines[#new_lines + 1] = l end
        new_lines[#new_lines + 1] = center
        for _, l in ipairs(info.below) do new_lines[#new_lines + 1] = l end

        if #info.above > 0 or #info.below > 0 then
            n_vl_rows = n_vl_rows + 1
        end

        vim.api.nvim_buf_set_lines(buf, row, row + 1, false, new_lines)
        ::next_row::
    end

    return n_overlays, n_deletions, n_vl_rows
end

-- ── public API ───────────────────────────────────────────────────────────────

function M.bake(buf, start_line, end_line)
    buf = buf or vim.api.nvim_get_current_buf()

    local rm_rows, err = collect_rm_marks(buf, start_line, end_line)
    if not rm_rows then
        vim.notify("[MarkdownBake] " .. (err or "unknown error"), vim.log.levels.ERROR)
        return
    end

    local ts_conceal = collect_ts_conceal(buf, start_line, end_line)

    if vim.tbl_isempty(rm_rows) and vim.tbl_isempty(ts_conceal) then
        vim.notify("[MarkdownBake] nothing to bake in range", vim.log.levels.INFO)
        return
    end

    local n_ov, n_del, n_vl = apply(buf, rm_rows, ts_conceal)
    vim.notify(
        ("[MarkdownBake] %d overlay%s, %d deletion%s, %d virt-line row%s"):format(
            n_ov,  n_ov  == 1 and "" or "s",
            n_del, n_del == 1 and "" or "s",
            n_vl,  n_vl  == 1 and "" or "s"),
        vim.log.levels.INFO
    )
end

return M
