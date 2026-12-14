-- Hugo article template for paulhmurray.com
-- Opening a new or empty file under content/writing/ fills in the front matter
-- (works with :e, the command line, and files created in neo-tree).
-- Tab / Shift-Tab move between title, topic, standfirst and the body.
vim.api.nvim_create_autocmd({ "BufNewFile", "BufReadPost" }, {
  pattern = { "*/content/writing/*.md" },
  callback = function(args)
    -- Only fill files that are empty; never touch an article with content.
    local lines = vim.api.nvim_buf_get_lines(args.buf, 0, -1, false)
    if #lines > 1 or (lines[1] or "") ~= "" then return end
    local name = vim.fn.fnamemodify(args.file, ":t:r")
    if name == "index" then -- page bundle: content/writing/<slug>/index.md
      name = vim.fn.fnamemodify(args.file, ":h:t")
    end
    local title = name:gsub("-", " "):gsub("^%l", string.upper)
    title = title:gsub("[%$}\\]", "\\%0") -- escape snippet syntax
    local template = table.concat({
      "---",
      'title: "${1:' .. title .. '}"',
      "date: " .. os.date("%Y-%m-%d"),
      "# One of: Project management, Programme management, Product management, Delivery leadership",
      'topic: "${2:Delivery leadership}"',
      'standfirst: "${3:One or two sentences shown in lists, the feed and the page.}"',
      "# Optional: remove the # to add this article to a series listed in hugo.toml",
      '# series: "ELI5"',
      "# Optional: link a story/practitioner pair both ways (set on one of them)",
      '# companion: "/writing/other-file-name"',
      "draft: true",
      "---",
      "",
      "$0",
    }, "\n")
    vim.schedule(function()
      if vim.api.nvim_get_current_buf() ~= args.buf then return end
      vim.snippet.expand(template)
    end)
  end,
})
