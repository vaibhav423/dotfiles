return {
  EditImage = {
    function() require("personal.edit_image").edit() end,
    desc = "Edit image on current line using Pinta",
  },
  Collage = {
    function(opts)
      require("personal.collage").make(opts.line1, opts.line2, {
        bang = opts.bang,
        fargs = opts.fargs,
      })
    end,
    range = "%",
    bang = true,
    nargs = "*",
    desc = "Make grid collage from selected images (:Collage! deletes & replaces originals)",
  },
}
