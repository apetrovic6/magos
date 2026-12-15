# agy: the Antigravity CLI, wrapped so its command allowlist comes from Nix.
#
# agy asks before every shell command that no rule allows, and agents driven
# through herdr (`herdr agent start … --kind agy -- --mode accept-edits`) stop at
# each prompt. Its rules live in ~/.gemini/antigravity-cli/settings.json as
# `.permissions.allow` (`command(<binary> [subcommand])`, matched as whole
# words; verified in agy 1.5.22 by its own log line `CLI settings initialized:
# permissions=&{Allow:[…]}`). agy writes that file itself (trusted workspaces,
# "always allow" answers) and reads it only at start.
#
# So the wrapper merges the allowlist into it on EVERY launch: a union, so rules
# added in agy are kept, and every other key is left alone. That way no agy
# update or data migration can drop the rules for longer than one start. (One
# did on 2026-12-07: a hand-added `command(*)` vanished without a word.)
#
# The default list is curated, not `command(*)`:
#   - read-only tools
#   - builds and tests
#   - `git add`/`commit`
# It leaves out anything that pushes or rewrites history (push, reset,
# checkout, rebase) and anything that runs an arbitrary command (env, sh, bash,
# xargs, python, nix run/develop/shell). Those still ask. Hosts add rules with
# `magos.agents.agy.extraAllow`.
#
# `allowAll` adds `command(*)` instead: agy then never asks, like pi and omp.
# The curated list made herdr-driven agents stop every few seconds on routine
# repo commands (2026-12-15). With `allowAll`, the `deny` rules are what is
# left: agy checks deny before allow (tested in agy 1.5.30: a deny rule blocked
# a command with `command(*)` allowed). Rules match leading whole words and
# take no wildcards, so `kubectl get secrets` is caught but
# `kubectl -n ns get secrets` is not. Briefs must still forbid reading secrets.
#
# The wrapper merges both lists on every launch (a union). Removing a rule from
# Nix does not remove it from settings.json; delete it there by hand.
{
  inputs,
  ...
}:
let
  defaultAllow = [
    # read-only
    "cd"
    "pwd"
    "ls"
    "cat"
    "head"
    "tail"
    "wc"
    "rg"
    "grep"
    "find"
    "jq"
    "sort"
    "uniq"
    "cut"
    "tr"
    "diff"
    "cmp"
    "file"
    "stat"
    "readlink"
    "realpath"
    "basename"
    "dirname"
    "which"
    "echo"
    "printf"
    "true"
    "tree"
    "strings"
    "sha256sum"
    "sha1sum"
    "md5sum"
    # git: read, stage and commit; never push, reset, checkout or rebase
    "git status"
    "git log"
    "git show"
    "git diff"
    "git grep"
    "git ls-files"
    "git ls-tree"
    "git rev-parse"
    "git blame"
    "git branch"
    "git worktree list"
    "git add"
    "git commit"
    # nix: evaluate, build, check, format; never run/develop/shell
    "nix eval"
    "nix build"
    "nix flake check"
    "nix flake show"
    "nix flake metadata"
    "nix log"
    "nix path-info"
    "nix why-depends"
    "nix fmt"
    "nixfmt"
    # language toolchains
    "go test"
    "go vet"
    "go build"
    "gofmt"
    "cargo build"
    "cargo check"
    "cargo test"
    "cargo clippy"
    "cargo fmt"
    "cargo metadata"
    "cargo tree"
    "cargo xtask"
    "cargo update"
    "just"
    "devenv build"
    "devenv eval"
    "shellcheck"
    "taplo"
    "typos"
  ];

  # Never in an allowlist: each one runs an arbitrary command or rewrites history.
  forbidden = [
    "*"
    "env"
    "sh"
    "bash"
    "zsh"
    "xargs"
    "python"
    "python3"
    "perl"
    "node"
    "sudo"
    "ssh"
    "nix run"
    "nix develop"
    "nix shell"
    "devenv shell"
    "git push"
    "git reset"
    "git checkout"
    "git rebase"
    "git clean"
  ];

  # Denied even with allowAll: reading secrets, and actions that leave the
  # machine or change other hosts. Best effort, see the header.
  defaultDeny = [
    "kubectl get secret"
    "kubectl get secrets"
    "kubectl describe secret"
    "kubectl describe secrets"
    "kubectl --context default get secret"
    "kubectl --context default get secrets"
    "kubectl --context default describe secret"
    "kubectl --context default describe secrets"
    "clan vars get"
    "sops -d"
    "sops --decrypt"
    "sops decrypt"
    "git push"
    "clan machines update"
    "nix run .#tofunix -- apply"
  ];

  # ONE wrapper around the unwrapped agy (see the pi module for why nesting
  # wrapProgram over an existing wrapper silently drops the outer --run payload).
  # The list reaches jq as a store FILE, never an inline literal: the --run payload
  # is single-quoted, and a quote inside it would close the payload.
  mkWrapped =
    pkgs: unwrapped: allow: deny:
    let
      allowFile = pkgs.writeText "agy-allow.json" (builtins.toJSON (map (c: "command(${c})") allow));
      denyFile = pkgs.writeText "agy-deny.json" (builtins.toJSON (map (c: "command(${c})") deny));
    in
    pkgs.symlinkJoin {
      name = "agy-magos-${unwrapped.version or "unknown"}";
      paths = [ unwrapped ];
      nativeBuildInputs = [ pkgs.makeWrapper ];
      passthru = {
        inherit unwrapped allowFile denyFile;
      };
      postBuild = ''
        wrapProgram $out/bin/agy --run '
          # Merge the Nix allow and deny lists into agy settings (unions; other
          # keys kept).
          # A unique temp file renamed into place: concurrent launches never see a
          # half-written file. An unparseable file is left as it is.
          _agy_settings="$HOME/.gemini/antigravity-cli/settings.json"
          mkdir -p "$(dirname "$_agy_settings")"
          [ -s "$_agy_settings" ] || echo "{}" > "$_agy_settings"
          _agy_tmp="$(mktemp "$_agy_settings.XXXXXX")"
          if ${pkgs.jq}/bin/jq --slurpfile allow ${allowFile} --slurpfile deny ${denyFile} \
            ".permissions = (.permissions // {})
             | .permissions.allow = (((.permissions.allow // []) + \$allow[0]) | unique)
             | .permissions.deny = (((.permissions.deny // []) + \$deny[0]) | unique)
             | .permissions.ask = (.permissions.ask // [])" \
            "$_agy_settings" > "$_agy_tmp"; then
            chmod 600 "$_agy_tmp"
            mv -f "$_agy_tmp" "$_agy_settings"
          else
            rm -f "$_agy_tmp"
            echo "agy (magos): $_agy_settings is not valid JSON; allow/deny lists not applied" >&2
          fi
        '
      '';
    };
in
{
  flake.nixosModules.agy =
    {
      lib,
      config,
      pkgs,
      ...
    }:
    let
      cfg = config.magos.agents.agy;
      allow = defaultAllow ++ cfg.extraAllow ++ lib.optional cfg.allowAll "*";
      bad = lib.filter (c: lib.elem c forbidden) (defaultAllow ++ cfg.extraAllow);
    in
    {
      options.magos.agents.agy = {
        enable = lib.mkEnableOption "agy (Antigravity CLI) with the Nix-managed command allowlist";

        package = lib.mkOption {
          type = lib.types.package;
          default = inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.antigravity-cli;
          defaultText = lib.literalExpression "inputs.llm-agents.packages.\${system}.antigravity-cli";
          description = "The unwrapped agy package to wrap.";
        };

        extraAllow = lib.mkOption {
          type = lib.types.listOf (lib.types.strMatching "[A-Za-z0-9._-]+( [A-Za-z0-9._-]+)*");
          default = [ ];
          example = [ "kubectl get" ];
          description = ''
            Extra command prefixes agy may run without asking, as "binary [subcommand]"
            (each becomes `command(…)`). Added to the curated default list. Commands
            that run arbitrary code or rewrite history are refused at evaluation.
          '';
        };

        allowAll = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = ''
            Add `command(*)`: agy runs every command without asking, except those
            matching `deny`. Deny rules match leading words only, so this is about as
            ungated as pi or omp.
          '';
        };

        deny = lib.mkOption {
          type = lib.types.listOf (lib.types.strMatching "[A-Za-z0-9._#-]+( [A-Za-z0-9._#=-]+)*");
          default = defaultDeny;
          description = ''
            Command prefixes agy must never run, as "binary [args]" (each becomes
            `command(…)`). Checked before the allowlist. The default denies reading
            secrets, `git push`, `clan machines update` and `tofunix apply`.
          '';
        };

        finalPackage = lib.mkOption {
          type = lib.types.package;
          readOnly = true;
          description = "The wrapped agy that `enable` installs.";
        };
      };

      config = lib.mkMerge [
        { magos.agents.agy.finalPackage = mkWrapped pkgs cfg.package allow cfg.deny; }
        (lib.mkIf cfg.enable {
          assertions = [
            {
              assertion = bad == [ ];
              message = "magos.agents.agy.extraAllow must not allow ${lib.concatStringsSep ", " bad}: it runs arbitrary commands or rewrites history.";
            }
          ];
          environment.systemPackages = [ cfg.finalPackage ];
        })
      ];
    };

  perSystem =
    { pkgs, ... }:
    {
      # The wrapped agy with the default allowlist, for hosts outside the NixOS module.
      packages.agy =
        mkWrapped pkgs inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.antigravity-cli
          defaultAllow
          defaultDeny;
    };
}
