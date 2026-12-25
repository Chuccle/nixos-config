{
  flake.homeModules.jujutsu =
    { lib, pkgs, ... }:
    let
      inherit (lib.lists) singleton;
      inherit (lib.meta) getExe;
    in
    {
      packages = [
        pkgs.jjui
        pkgs.jujutsu
        pkgs.mergiraf
      ];

      xdg.config.files."jj/config.toml".generator = pkgs.writers.writeTOML "jj-config.toml";
      xdg.config.files."jj/config.toml".value = {
        user.name = "Chuccle";
        user.email = "chuccle@example.com";

        aliases = {
          ".." = [
            "edit"
            "@-"
          ];
          ",," = [
            "edit"
            "@+"
          ];

          f = [
            "git"
            "fetch"
          ];

          p = [
            "git"
            "push"
          ];

          cl = [
            "git"
            "clone"
          ];

          i = [
            "git"
            "init"
          ];

          a = singleton "abandon";

          c = singleton "commit";
          ci = [
            "commit"
            "--interactive"
          ];

          d = singleton "diff";

          e = singleton "edit";

          l = singleton "log";
          la = [
            "log"
            "--revisions"
            "::"
          ];

          r = singleton "rebase";

          res = singleton "resolve";

          resa = singleton "resolve-ast";
          resolve-ast = [
            "resolve"
            "--tool"
            (getExe pkgs.mergiraf)
          ];

          s = singleton "squash";
          si = [
            "squash"
            "--interactive"
          ];

          sh = singleton "show";

          u = singleton "undo";
        };

        revsets.bookmark-advance-to = /* jj */ ''
          heads(::@ & ~description(exact:"") & (~empty() | merges()))
        '';

        revsets.log = /* jj */ ''
          present(@) | present(trunk()) | ancestors(remote_bookmarks().. | @.., 8)
        '';

        ui = {
          diff-editor = ":builtin";
          diff-formatter = [
            (getExe pkgs.difftastic)
            "--color"
            "always"
            "$left"
            "$right"
          ];
          pager = [
            (getExe pkgs.bash)
            "-c"
            "exec \${PAGER:-less}"
          ];

          conflict-marker-style = "snapshot";
          graph.style = "curved";
        };

        templates.draft_commit_description = /* jj */ ''
          concat(
            coalesce(description, "\n"),
            surround(
              "\nJJ: This commit contains the following changes:\n", "",
              indent("JJ:     ", diff.stat(72)),
            ),
            "\nJJ: ignore-rest\n",
            diff.git(),
          )
        '';

        templates.git_push_bookmark = /* jj */ ''
          "chuccle/change-" ++ change_id.short()
        '';

        remotes.origin.auto-track-created-bookmarks = "*";

        git.fetch = [
          "origin"
          "upstream"
          "rad"
        ];
        git.push = "origin";
      };
    };
}
