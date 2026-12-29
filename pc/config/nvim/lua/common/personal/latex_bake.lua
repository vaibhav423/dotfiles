-- latex_bake.lua
-- Replaces LaTeX virtual-text renders (produced by render-markdown.nvim) with
-- real plain-text in the buffer.
--
-- Strategy: read the already-computed marks from render-markdown's decorator
-- cache (zero extra utftex calls). For each source row that has latex marks:
--
--   1. virt_lines (above=true)  → insert new lines BEFORE the source row
--   2. source line              → replace each $...$ span with its virt_text
--   3. virt_lines (above=false) → insert new lines AFTER the source row
--
-- virt_lines are trimmed of trailing whitespace but kept as-is otherwise
-- (render-markdown already handles padding and column alignment).

local M = {}

-- Strip trailing whitespace from a string (virt_lines are padded by the plugin)
local function rtrim(s)
    return s:match("^(.-) *$") or s
end

-- Extract plain text from a virt_line chunk list (render.md.mark.Line)
local function vl_text(vl)
    local parts = {}
    for _, chunk in ipairs(vl) do
        parts[#parts + 1] = chunk[1]
    end
    return rtrim(table.concat(parts))
end

-- Extract plain text from a virt_text chunk list
local function vt_text(vt)
    local parts = {}
    for _, chunk in ipairs(vt) do
        parts[#parts + 1] = chunk[1]
    end
    return table.concat(parts)
end

-- Collect latex-related marks from render-markdown's decorator for buf.
-- Returns a table keyed by row (0-based), each value:
--   { vt = [{start_col, end_col, text},...], above = [str,...], below = [str,...] }
-- Only includes rows within [start_line, end_line) (0-based, end exclusive).
local function collect(buf, start_line, end_line)
    local ui_ok, ui = pcall(require, "render-markdown.core.ui")
    if not ui_ok or not ui.cache then
        return nil, "render-markdown.core.ui not available"
    end
    local dec = ui.cache[buf]
    if not dec then
        return nil, "no render-markdown decorator for this buffer (is render-markdown enabled?)"
    end

    local rows = {} -- [row] = { vt={}, above={}, below={} }

    for _, extmark in ipairs(dec:get()) do
        local mark = extmark:get()
        local o    = mark.opts
        local row  = mark.start_row

        if row < start_line or row >= end_line then
            goto continue
        end

        -- inline virt_text replacing a $...$ span
        if o.virt_text_pos == "inline" and o.conceal == "" and o.end_col then
            rows[row] = rows[row] or { vt = {}, above = {}, below = {} }
            rows[row].vt[#rows[row].vt + 1] = {
                start_col = mark.start_col,
                end_col   = o.end_col,
                text      = vt_text(o.virt_text or {}),
            }

        -- virtual lines above/below
        elseif o.virt_lines then
            rows[row] = rows[row] or { vt = {}, above = {}, below = {} }
            local lines = {}
            for _, vl in ipairs(o.virt_lines) do
                lines[#lines + 1] = vl_text(vl)
            end
            if o.virt_lines_above then
                -- prepend to above (there may be multiple virt_lines marks above)
                local ab = rows[row].above
                for _, l in ipairs(lines) do
                    ab[#ab + 1] = l
                end
            else
                local be = rows[row].below
                for _, l in ipairs(lines) do
                    be[#be + 1] = l
                end
            end
        end

        ::continue::
    end

    return rows, nil
end

-- Apply all collected replacements to the buffer.
-- We iterate rows in DESCENDING order so row insertions below don't shift
-- the rows we haven't processed yet.
local function apply(buf, rows)
    -- get sorted list of rows, descending
    local row_list = vim.tbl_keys(rows)
    table.sort(row_list, function(a, b) return a > b end)

    local total = 0

    for _, row in ipairs(row_list) do
        local info = rows[row]

        -- 1. Build the new center line by replacing $...$ spans right-to-left
        local src_line = vim.api.nvim_buf_get_lines(buf, row, row + 1, false)[1]
        if not src_line then goto next_row end

        -- sort vt spans descending by start_col so we can splice right-to-left
        local vt = info.vt
        table.sort(vt, function(a, b) return a.start_col > b.start_col end)

        local center = src_line
        for _, span in ipairs(vt) do
            -- byte-splice: everything before the span + replacement + everything after
            center = center:sub(1, span.start_col)
                  .. span.text
                  .. center:sub(span.end_col + 1)
        end

        -- 2. The replacement block: above-lines, center, below-lines
        local new_lines = {}
        for _, l in ipairs(info.above) do new_lines[#new_lines + 1] = l end
        new_lines[#new_lines + 1] = center
        for _, l in ipairs(info.below) do new_lines[#new_lines + 1] = l end

        -- 3. Write: replace just this one source row with the new block
        vim.api.nvim_buf_set_lines(buf, row, row + 1, false, new_lines)

        total = total + #vt
        ::next_row::
    end

    return total
end

-- Public entry point.
-- start_line / end_line are 0-based, end_line is exclusive.
function M.bake(buf, start_line, end_line)
    buf = buf or vim.api.nvim_get_current_buf()

    local rows, err = collect(buf, start_line, end_line)
    if not rows then
        vim.notify("[LatexBake] " .. (err or "unknown error"), vim.log.levels.ERROR)
        return
    end

    if vim.tbl_isempty(rows) then
        vim.notify("[LatexBake] no rendered LaTeX marks found in range", vim.log.levels.INFO)
        return
    end

    local n = apply(buf, rows)
    local nrows = vim.tbl_count(rows)
    vim.notify(
        ("[LatexBake] baked %d formula%s across %d line%s"):format(
            n, n == 1 and "" or "s",
            nrows, nrows == 1 and "" or "s"),
        vim.log.levels.INFO
    )
end

return M
