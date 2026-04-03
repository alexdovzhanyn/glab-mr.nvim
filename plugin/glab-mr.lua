vim.api.nvim_create_user_command("GlabMrCreate", function()
  require("glab_mr").create()
end, {})

