# Neovim, wrapped with upstream's neovim module (`wlib.wrapperModules.neovim`,
# modules/wrappers/modules.nix), every plugin from the Nix store and loaded,
# at startup or lazily, by lz.n (github:nvim-neorocks/lz.n). ~/.config/nvim is
# not read. Installed by the `programming` role through `.install`.
#
#   init      Lua run first, before any plugin: options, leader keys
#             (lines, in definition order; use lib.mkBefore/mkAfter to order)
#   plugins   name -> null (no plugin) | {
#               package   a vimPlugins derivation
#               config    Lua run once the plugin is loaded (optional)
#               ...       any other lz.n spec field, as Nix data: event, cmd,
#                         ft, keys, colorscheme, lazy, priority, before, ...
#                         A trigger makes the plugin lazy; without one it
#                         loads at startup. `keys` is a list of lhs strings or
#                         of { lhs; rhs; mode; desc; ... }. Lua functions:
#                         lib.generators.mkLuaInline.
#             }
#
#   flake.wrappers.neovim = { pkgs, ... }: {
#     plugins.telescope = {
#       package = pkgs.vimPlugins.telescope-nvim;
#       cmd = "Telescope";
#       keys = [ { lhs = "<leader>ff"; rhs = "<cmd>Telescope find_files<cr>"; } ];
#       config = ''require("telescope").setup({})'';
#     };
#   };
#
#   lsp       server -> null (off) | {
#               package   the server, appended to PATH, so a project shell's
#                         own server wins (optional: without it the server
#                         must come from PATH)
#               ...       vim.lsp.Config fields (cmd, filetypes, settings, ...),
#                         merged over nvim-lspconfig's lsp/<server>.lua, so the
#                         name is lspconfig's
#             }
#
# Upstream's module does the plumbing: the pack directory, the plugins' Lua
# modules (telescope's plenary) and `runtimeDeps` (on PATH, appended), and
# runs `init` as the `init.lua` of a config directory in the store
# (`INIT_MAIN`, before any spec). Every plugin is an upstream spec with
# `lazy = true`, so it sits in `opt/` and lz.n decides: one spec, `lz-n`,
# loads at startup and its config hands lz.n all plugins at once (so
# `priority` orders the eager ones), then configures the servers.
#
# Every server is enabled; one whose command isn't on PATH stays off (noted in
# :LspLog). The servers this repo edits are configured in languages.nix.
# Completion is blink.cmp (`plugins.blink-cmp`): servers, paths, buffer words
# and friendly-snippets' snippets, with its default keymap (CTRL-Y accepts).
# LSP keymaps and diagnostics are Neovim's defaults (:help lsp-defaults).
#
# The colors come from `theme` (theme.nix) through base16-nvim, as
# `plugins.base16-nvim`. Groups drawn in base00 get no background, so the
# terminal's (and its opacity) shows through.
#
# ponytail: lz.n has no `dependencies`. A plugin's own dependencies (vim
# plugins, Lua modules like telescope's plenary) are always there from startup
# (upstream's `pluginDeps = "startup"`), so don't give them a lazy spec too.
{ self, lib, ... }:
let
  inherit (lib.generators) mkLuaInline;
  inherit (lib) types mkOption;
in
{
  flake.wrappers.neovim =
    {
      config,
      wlib,
      pkgs,
      ...
    }:
    let
      t = config.theme;
      c = self.lib.theme.hash t.colors;
      plugins = lib.filterAttrs (_: p: p != null) config.plugins;
      servers = lib.filterAttrs (_: v: v != null) config.lsp;
      serverPackages = lib.filter (p: p != null) (map (v: v.package) (lib.attrValues servers));
      # the plugin's directory in opt/, which lz.n `packadd`s
      dirName = p: lib.getName p.package;
      lzSpecs = lib.mapAttrs' (
        _: p:
        lib.nameValuePair (dirName p) (
          removeAttrs p [
            "package"
            "config"
          ]
          // lib.optionalAttrs (p.config != "") {
            after = mkLuaInline "function()\n${p.config}\nend";
          }
        )
      ) plugins;
    in
    {
      imports = [
        wlib.wrapperModules.neovim
        self.modules.wrapper.default
      ];

      options = {
        init = mkOption {
          type = types.lines;
          default = "";
        };
        plugins = mkOption {
          type = types.attrsOf (
            types.nullOr (
              types.submodule {
                freeformType = types.attrsOf types.anything;
                options.package = mkOption { type = types.package; };
                options.config = mkOption {
                  type = types.lines;
                  default = "";
                };
              }
            )
          );
          default = { };
        };
        # free-form: the vim.lsp.Config fields, as Nix data
        lsp = mkOption {
          type = types.attrsOf (
            types.nullOr (
              types.submodule {
                freeformType = types.attrsOf types.anything;
                options.package = mkOption {
                  type = types.nullOr types.package;
                  default = null;
                };
              }
            )
          );
          default = { };
        };
      };

      config = {
        settings.config_directory = pkgs.writeTextDir "init.lua" config.init;
        # upstream's default; no plugin here is a remote plugin, and each host
        # brings its interpreter (Python, Node, Ruby) into the closure
        hosts = lib.genAttrs [ "python3" "node" "ruby" ] (_: {
          nvim-host.enable = false;
        });

        specs = {
          lz-n = {
            data = pkgs.vimPlugins.lz-n;
            info = {
              plugins = lzSpecs;
              servers = lib.mapAttrs (_: v: removeAttrs v [ "package" ]) servers;
            };
            config = ''
              local info = ...
              -- lz.n reads the plugin name, and a key's lhs and rhs, by
              -- position, which Nix data can't express
              for name, spec in pairs(info.plugins) do
                spec[1] = name
                for _, key in ipairs(spec.keys or {}) do
                  if type(key) == "table" then
                    key[1], key[2], key.lhs, key.rhs = key.lhs, key.rhs, nil, nil
                  end
                end
              end
              require("lz.n").load(vim.tbl_values(info.plugins))

              -- after the plugins: a server's config is resolved from the
              -- runtimepath, where nvim-lspconfig must be by then
              for name, server in pairs(info.servers) do
                vim.lsp.config(name, server)
                vim.lsp.enable(name)
              end
            '';
          };
        }
        // lib.mapAttrs (_: p: {
          data = p.package;
          pname = dirName p;
          lazy = true;
        }) plugins;

        suffixVar = lib.optional (serverPackages != [ ]) [
          "PATH"
          ":"
          (lib.makeBinPath serverPackages)
        ];

        persist.directories = [ ".local/state/nvim" ];

        plugins = {
          # the servers' default configs (lsp/*.lua)
          nvim-lspconfig.package = pkgs.vimPlugins.nvim-lspconfig;
          # eager: it gives every server its capabilities when it loads
          blink-cmp = {
            package = pkgs.vimPlugins.blink-cmp;
            config = ''
              require("blink.cmp").setup({
                keymap = { preset = "default" },
                completion = { documentation = { auto_show = true } },
                signature = { enabled = true },
              })
            '';
          };
          # found on the runtimepath by blink's snippet source
          friendly-snippets.package = pkgs.vimPlugins.friendly-snippets;
          base16-nvim = {
            package = pkgs.vimPlugins.base16-nvim;
            lazy = false;
            priority = 1000;
            config = ''
              require("base16-colorscheme").setup(${lib.generators.toLua { } c})
              vim.o.background = ${lib.generators.toLua { } t.polarity}
              for name, hl in pairs(vim.api.nvim_get_hl(0, {})) do
                if hl.bg == ${toString (lib.fromHexString t.colors.base00)} then
                  hl.bg = nil
                  hl.ctermbg = nil
                  vim.api.nvim_set_hl(0, name, hl)
                end
              end
            '';
          };
        };
      };
    };

  perSystem =
    { pkgs, config, ... }:
    {
      # A lazy plugin loads on its trigger, an eager one's config can require
      # its dependencies, the theme colors reach the highlight groups, the
      # servers of languages.nix attach, and blink offers nix snippets.
      checks.neovim =
        let
          # sets vim.g.<name> when loaded, and has a command `Probe`
          probe =
            name:
            pkgs.writeTextFile {
              inherit name;
              destination = "/plugin/${name}.lua";
              text = ''
                vim.g.${name} = true
                vim.api.nvim_create_user_command("Probe", function() end, { force = true })
              '';
            };
          nvim = config.packages.neovim.wrap {
            theme.colors.base05 = "123456";
            # the flake's options can't be evaluated in the sandbox
            lsp.nixd.settings.nixd.options = lib.mkForce { };
            plugins = {
              probe = {
                package = probe "probe";
                cmd = "Probe";
                config = "vim.g.probe_after = true";
              };
              keyprobe = {
                package = probe "keyprobe";
                keys = [
                  {
                    lhs = "<leader>p";
                    rhs = mkLuaInline "function() vim.g.keyprobe_rhs = true end";
                    desc = "probe";
                  }
                ];
              };
              telescope = {
                package = pkgs.vimPlugins.telescope-nvim;
                config = ''
                  require("plenary.path")
                  require("telescope").setup({})
                  vim.g.telescope_after = true
                '';
              };
            };
          };
          test = pkgs.writeText "test.lua" ''
            local function step(f)
              local ok, err = pcall(f)
              if not ok then
                io.stderr:write(tostring(err) .. "\n")
                vim.cmd("cquit 1")
              end
              return ok
            end

            local ok = step(function()
              assert(vim.g.probe == nil, "lazy plugin loaded at startup")
              vim.cmd("Probe")
              assert(vim.g.probe and vim.g.probe_after, "lazy plugin or its config not loaded")
              assert(vim.g.keyprobe == nil, "key-triggered plugin loaded at startup")
              vim.api.nvim_feedkeys(vim.keycode("<leader>p"), "x", false)
              assert(vim.g.keyprobe and vim.g.keyprobe_rhs, "key-triggered plugin or its rhs not run")
              assert(vim.g.telescope_after, "eager plugin's config, with its dependency, didn't run")
              local normal = vim.api.nvim_get_hl(0, { name = "Normal" })
              assert(normal.fg == 0x123456, "Normal fg is not base05")
              assert(normal.bg == nil, "Normal has a background")
              local function attaches(file, server)
                vim.cmd.edit(os.getenv("TMPDIR") .. "/" .. file)
                assert(vim.wait(20000, function()
                  return #vim.lsp.get_clients({ name = server, bufnr = 0 }) > 0
                end), server .. " did not attach")
              end
              attaches("test.md", "marksman")
              attaches("test.nix", "nixd")
              vim.o.showmode = false
            end)

            -- Type `let` and accept blink's snippet. Typed input is only read
            -- by the main loop, hence nvim_input and the deferred checks.
            if ok then
              local cmp = require("blink.cmp")
              vim.api.nvim_input("ilet")
              vim.defer_fn(function()
                step(function()
                  local index
                  for i, item in ipairs(cmp.get_items()) do
                    if item.source_id == "snippets" and item.label == "let" then
                      index = i
                    end
                  end
                  assert(index, "blink's menu has no `let` snippet")
                  cmp.accept({ index = index })
                  vim.defer_fn(function()
                    step(function()
                      local text = table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), "\n")
                      assert(text:find("^let\n.*\nin"), "`let` expanded to " .. vim.inspect(text))
                      vim.cmd("qall!")
                    end)
                  end, 1000)
                end)
              end, 3000)
            end
          '';
        in
        pkgs.runCommand "check-neovim" { } ''
          export HOME=$TMPDIR
          timeout 120 ${lib.getExe nvim} --headless -c "luafile ${test}" 2> err || touch failed
          cat err
          [ ! -e failed ]
          # A startup error (a failed `config`) changes neither the exit code
          # nor :messages, and reaches stderr only if the event loop ran (the
          # nixd wait). Every `config` in the test therefore sets a flag the
          # test asserts.
          [ ! -s err ]
          touch $out
        '';
    };
}
