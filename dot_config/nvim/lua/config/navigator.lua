local M = {}

local directions = {
  h = { herdr = "left", tmux = "-L" },
  j = { herdr = "down", tmux = "-D" },
  k = { herdr = "up", tmux = "-U" },
  l = { herdr = "right", tmux = "-R" },
}

local function move_outside_nvim(direction)
  if vim.env.HERDR_ENV == "1" and vim.fn.executable("herdr") == 1 then
    vim.system({ "herdr", "pane", "focus", "--current", "--direction", direction.herdr })
    return
  end

  if vim.env.TMUX and vim.fn.executable("tmux") == 1 then
    vim.system({ "tmux", "select-pane", direction.tmux })
  end
end

local function navigate(key)
  local direction = directions[key]
  local original_window = vim.api.nvim_get_current_win()

  vim.cmd("wincmd " .. key)

  if vim.api.nvim_get_current_win() == original_window then
    move_outside_nvim(direction)
  end
end

function M.setup()
  for key, _ in pairs(directions) do
    vim.keymap.set({ "n", "v", "t" }, "<C-" .. key .. ">", function()
      navigate(key)
    end, {
      silent = true,
      desc = "Navigate left/down/up/right through Neovim and terminal panes",
    })
  end
end

return M
