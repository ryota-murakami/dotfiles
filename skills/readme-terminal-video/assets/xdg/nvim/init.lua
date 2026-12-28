vim.o.number = true
vim.o.wrap = false
vim.o.swapfile = false
vim.o.tabstop = 4
vim.o.shiftwidth = 4
vim.o.autoread = true
-- Show edits another program makes to the open file. Neovim does not do this by default.
vim.uv.new_timer():start(300, 300, vim.schedule_wrap(function() vim.cmd('silent! checktime') end))
