{
  flake.homeModules.helix =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      inherit (lib.attrsets)
        attrValues
        genAttrs
        mapAttrs
        optionalAttrs
        ;
      inherit (lib.lists) elem singleton;
      inherit (lib.meta) getExe;
      inherit (lib.trivial) const;
    in
    {
      environment.sessionVariables.EDITOR = getExe config.programs.helix.package;

      xdg.mime-apps.default-applications = genAttrs [
        "application/x-shellscript"
        "text/english"
        "text/plain"
        "text/x-c"
        "text/x-c++"
        "text/x-c++hdr"
        "text/x-c++src"
        "text/x-chdr"
        "text/x-csrc"
        "text/x-java"
        "text/x-makefile"
        "text/x-moc"
        "text/x-pascal"
        "text/x-tcl"
        "text/x-tex"
      ] (const "Helix.desktop");

      programs.helix = {
        enable = true;

        settings = {
          theme = "gruvbox_dark_hard";

          editor = {
            auto-completion = false;
            bufferline = "multiple";
            color-modes = true;
            cursorline = true;
            file-picker.hidden = false;
            idle-timeout = 0;
            shell = [
              (getExe config.programs.nushell.package)
              "--commands"
            ];
            text-width = 100;
          };

          editor.cursor-shape = {
            insert = "bar";
            normal = "block";
            select = "underline";
          };

          editor.statusline.mode = {
            insert = "INSERT";
            normal = "NORMAL";
            select = "SELECT";
          };

          editor.indent-guides = {
            character = "▏";
            render = true;
          };

          editor.whitespace = {
            characters.tab = "→";
            render.tab = "all";
          };

          keys =
            genAttrs [
              "normal"
              "select"
            ]
            <| const {
              D = "extend_to_line_end";
            };
        };

        languages = {
          language-server.deno = {
            command = "deno";
            args = singleton "lsp";

            environment.NO_COLOR = "1";

            config.javascript = {
              enable = true;
              lint = true;
              unstable = true;

              suggest.imports.hosts."https://deno.land" = true;

              inlayHints = {
                enumMemberValues.enabled = true;
                functionLikeReturnTypes.enabled = true;
                parameterNames.enabled = "all";
                parameterTypes.enabled = true;
                propertyDeclarationTypes.enabled = true;
                variableTypes.enabled = true;
              };
            };
          };

          language-server.rust-analyzer = {
            config = {
              cargo.features = "all";
              check.command = "clippy";
              completion.callable.snippets = "add_parentheses";
              completion.excludeTraits = singleton "yansi::Paint";
              diagnostics.disabled = [
                "inactive-code"
                "unlinked-file"
              ];
            };
          };

          language =
            (
              {
                astro = "astro";
                css = "css";
                html = "html";
                javascript = "js";
                json = "json";
                jsonc = "jsonc";
                jsx = "jsx";
                markdown = "md";
                scss = "scss";
                svelte = "svelte";
                tsx = "tsx";
                typescript = "ts";
                vue = "vue";
                yaml = "yaml";
              }
              |> mapAttrs (
                name: extension:
                {
                  inherit name;

                  auto-format = true;
                  formatter.command = "deno";
                  formatter.args = [
                    "fmt"
                    "--unstable-component"
                    "--ext"
                    extension
                    "-"
                  ];
                }
                //
                  optionalAttrs
                    (elem name [
                      "javascript"
                      "jsx"
                      "typescript"
                      "tsx"
                    ])
                    {
                      language-servers = singleton "deno";
                    }
              )
              |> attrValues
            )
            ++ [
              {
                name = "nix";
                auto-format = true;
                formatter.command = "nixfmt";
              }
              {
                name = "python";
                auto-format = true;
                language-servers = singleton "basedpyright";
              }
              {
                name = "toml";
                auto-format = true;
              }
              {
                name = "rust";

                debugger = {
                  name = "lldb-dap";
                  transport = "stdio";
                  command = "lldb-dap";

                  templates = singleton {
                    name = "binary";
                    request = "launch";

                    completion = singleton {
                      name = "binary";
                      completion = "filename";
                    };

                    args.program = "{0}";
                    args.initCommands =
                      let
                        primer = pkgs.writeTextDir "primer.py" /* python */ ''
                          import subprocess
                          import pathlib
                          import lldb

                          rustlib_etc = pathlib.Path(subprocess.getoutput("rustc --print sysroot")) / "lib" / "rustlib" / "etc"
                          if not rustlib_etc.exists():
                              raise RuntimeError("Unable to determine rustc sysroot")

                          lldb.debugger.HandleCommand(f"""command script import "{rustlib_etc / 'lldb_lookup.py'}" """)
                          lldb.debugger.HandleCommand(f"""command source -s 0 "{rustlib_etc / 'lldb_commands'}" """)
                        '';
                      in
                      singleton "command script import ${primer}/primer.py";
                  };
                };
              }
            ];
        };
      };
    };

  flake.homeModules.helix-desktop =
    { pkgs, ... }:
    {
      packages = [
        # CMAKE
        pkgs.cmake-language-server

        # GO
        pkgs.gopls

        # HTML
        pkgs.vscode-langservers-extracted

        # KOTLIN
        pkgs.kotlin-language-server

        # LATEX
        pkgs.texlab

        # LUA
        pkgs.lua-language-server

        # MARKDOWN
        pkgs.markdown-oxide

        # NIX
        pkgs.nixfmt
        pkgs.nil

        # PYTHON
        pkgs.basedpyright

        # RUST
        pkgs.rust-analyzer
        pkgs.lldb

        # TYPESCRIPT & OTHERS
        pkgs.deno

        # YAML
        pkgs.yaml-language-server
      ];
    };
}
