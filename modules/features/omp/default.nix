{
  self,
  inputs,
  ...
}:
let
  c = self.lib.colors.everforest-dark-soft;

  # Sourced by the wrappers below, which run on every launch and may run
  # concurrently. A unique temp file renamed into place means no launch ever
  # sees another's missing or half-written file. mv -f because a store copy can
  # be read-only, which otherwise makes mv prompt on a terminal.
  ompInstallFn = ''
    _omp_install() {
      _omp_tmp="$(mktemp "$2.XXXXXX")"
      cp "$1" "$_omp_tmp"
      chmod 644 "$_omp_tmp"
      mv -f "$_omp_tmp" "$2"
    }
  '';

  # OMP uses YAML config files instead of Pi's JSON.
  # Main config goes in ~/.omp/agent/config.yml
  ompConfig = {
    startup = {
      quiet = true;
      enableTelemetry = false;
      # The wizard records completion as `setupVersion` in config.yml, which
      # the wrappers below overwrite on every launch, so it could never stick.
      # Pinning setupVersion instead would reopen it on each upstream bump.
      setupWizard = false;
    };

    # Use Everforest via the built-in theme name or hex palette.
    # OMP supports custom themes via ~/.omp/themes/ or the `theme` field.
    # We'll use a flat hex mapping approach since OMP reads theme vars.
    theme = {
      dark = "everforest";
      light = "light";
    };

    # Default model role routing
    modelRoles.default = "strata/qwen3.8-flash-next-iq3_xxs";

    # enabledModels is NOT set here — it's injected at runtime by the
    # base wrapper when OMP_ENABLED_MODELS is set by the module wrapper.
  };

  # MCP servers — same as opencode.nix and pi/default.nix
  ompMcp = cbmPkg: {
    mcpServers = {
      kaneo.url = "https://kaneo.noosphere.uk/api/mcp";
      devenv.url = "http://localhost:9090";
      # Code graph (tree-sitter + SQLite) of the repo omp runs in, stdio.
      # The analysis profile keeps the tool surface small: every tool
      # description costs prompt tokens, which is slow on local models.
      codebase-memory = {
        command = "${cbmPkg}/bin/codebase-memory-mcp";
        args = [ "--tool-profile=analysis" ];
      };
    };
  };

  # Everforest theme as a flat TOML/JSON OMP can consume.
  # OMP themes are stored in ~/.omp/themes/<name>/theme.json or similar.
  # We'll create a theme dir with a flat vars+colors structure (like Pi).
  everforestOmpTheme = {
    name = "everforest";
    vars = {
      bg = "#${c.base00}";
      bgAlt = "#${c.base01}";
      sel = "#${c.base02}";
      dim = "#${c.base03}";
      muted = "#${c.base04}";
      text = "#${c.base05}";
      red = "#${c.base08}";
      orange = "#${c.base09}";
      yellow = "#${c.base0A}";
      green = "#${c.base0B}";
      aqua = "#${c.base0C}";
      blue = "#${c.base0D}";
      purple = "#${c.base0E}";
    };
    colors = {
      accent = "aqua";
      border = "sel";
      borderAccent = "aqua";
      borderMuted = "bgAlt";
      success = "green";
      error = "red";
      warning = "yellow";
      muted = "muted";
      dim = "dim";
      text = "text";
      thinkingText = "dim";
      selectedBg = "sel";
      scrollbarTrack = "bgAlt";
      scrollbarThumb = "dim";
      searchMatchBg = "sel";
      searchMatchText = "text";
      userMessageBg = "bgAlt";
      userMessageText = "text";
      customMessageBg = "bgAlt";
      customMessageText = "text";
      customMessageLabel = "purple";
      toolPendingBg = "bgAlt";
      toolSuccessBg = "bgAlt";
      toolErrorBg = "bgAlt";
      toolTitle = "text";
      toolOutput = "muted";
      mdHeading = "yellow";
      mdLink = "blue";
      mdLinkUrl = "dim";
      mdCode = "aqua";
      mdCodeBlock = "green";
      mdCodeBlockBorder = "dim";
      mdQuote = "muted";
      mdQuoteBorder = "dim";
      mdHr = "dim";
      mdListBullet = "aqua";
      toolDiffAdded = "green";
      toolDiffRemoved = "red";
      toolDiffContext = "muted";
      syntaxComment = "dim";
      syntaxKeyword = "purple";
      syntaxFunction = "blue";
      syntaxVariable = "text";
      syntaxString = "green";
      syntaxNumber = "purple";
      syntaxType = "yellow";
      syntaxOperator = "orange";
      syntaxPunctuation = "muted";
      thinkingOff = "dim";
      thinkingMinimal = "muted";
      thinkingLow = "blue";
      thinkingMedium = "aqua";
      thinkingHigh = "green";
      thinkingXhigh = "yellow";
      thinkingMax = "purple";
    };
  };

  # Provider registry shared with the pi module. OMP reads the same
  # magos.agents.pi.apiKeys options to source secrets, so this map must
  # stay in sync with pi/default.nix.
  #
  # These are all BUILT-IN providers — just env var names + real pi provider
  # IDs for the enabledModels whitelist. See pi/default.nix for the full
  # explanation of why `patterns` uses pi's provider IDs rather than the
  # option names.
  #
  # TODO: extract into a shared module if other agents need the same keys.
  sharedProviders = {
    # The one entry that differs from pi: omp (19.x) renamed its Qwen Token
    # Plan provider to `alibaba-token-plan`, read from
    # ALIBABA_TOKEN_PLAN_API_KEY. The same pi apiKeys.qwen key works there
    # (checked 2026-12-03 with omp 19.4.0: `omp models alibaba-token-plan`
    # lists the plan's models). pi 1.7.0 still uses `qwen-token-plan` and
    # QWEN_TOKEN_PLAN_API_KEY.
    qwen = {
      envVar = "ALIBABA_TOKEN_PLAN_API_KEY";
      patterns = [ "alibaba-token-plan/*" ];
    };
    anthropic = {
      envVar = "ANTHROPIC_API_KEY";
      patterns = [ "anthropic/*" ];
    };
    openai = {
      envVar = "OPENAI_API_KEY";
      patterns = [ "openai/*" ];
    };
    deepseek = {
      envVar = "DEEPSEEK_API_KEY";
      patterns = [ "deepseek/*" ];
    };
  };

  # Ambient cloud credentials that make pi/omp treat a provider as
  # authenticated. Duplicated from pi/default.nix (see the note there for why
  # unsetting is the only way to drop these from the /model picker).
  #
  # TODO: extract sharedProviders + ambientCredentials into one shared module.
  ambientCredentials = {
    amazon-bedrock = [
      "AWS_PROFILE"
      "AWS_ACCESS_KEY_ID"
      "AWS_SECRET_ACCESS_KEY"
      "AWS_SESSION_TOKEN"
      "AWS_BEARER_TOKEN_BEDROCK"
      "AWS_CONTAINER_CREDENTIALS_FULL_URI"
      "AWS_CONTAINER_CREDENTIALS_RELATIVE_URI"
      "AWS_WEB_IDENTITY_TOKEN_FILE"
    ];
    google-vertex-ai = [
      "GOOGLE_CLOUD_API_KEY"
      "GOOGLE_APPLICATION_CREDENTIALS"
      "GOOGLE_CLOUD_PROJECT"
      "GCLOUD_PROJECT"
      "GOOGLE_CLOUD_LOCATION"
    ];
    azure-openai = [
      "AZURE_OPENAI_API_KEY"
      "AZURE_OPENAI_BASE_URL"
      "AZURE_OPENAI_RESOURCE_NAME"
    ];
    cloudflare-workers-ai = [
      "CLOUDFLARE_API_KEY"
      "CLOUDFLARE_ACCOUNT_ID"
    ];
  };
in
{
  # ── NixOS module ─────────────────────────────────────────────────────
  #
  # OMP piggybacks on pi's apiKeys options since they share the same
  # environment variables. When pi's module sets apiKeys.qwen, omp
  # automatically picks up the same key.
  #
  # Usage:
  #
  #   imports = [
  #     self.inputs.magos.nixosModules.pi
  #     self.inputs.magos.nixosModules.omp
  #   ];
  #
  #   magos.agents.pi = {
  #     enable = true;
  #     apiKeys.qwen = config.clan.core.vars.generators.pi-api-keys.files."qwen-api-key".path;
  #   };
  #   magos.agents.omp.enable = true;   # picks up the same keys
  #
  # The module owns installation — no overlay needed.
  flake.nixosModules.omp =
    {
      lib,
      config,
      pkgs,
      ...
    }:
    let
      cfg = config.magos.agents.omp;
      piCfg = config.magos.agents.pi;

      # Reuse pi's apiKeys for secret sourcing.
      enabledKeys = lib.filterAttrs (_: v: v != null) piCfg.apiKeys;

      sourceSnippet = lib.concatStringsSep "\n" (
        lib.mapAttrsToList (
          name: path:
          let
            envVar = sharedProviders.${name}.envVar;
          in
          ''[ -r "${toString path}" ] && export ${envVar}="$(< "${toString path}")"''
        ) enabledKeys
      );

      enabledModelsJson = builtins.toJSON (
        [
          "strata/*"
          "llama-swap/*"
        ]
        ++ builtins.concatMap (name: sharedProviders.${name}.patterns) (builtins.attrNames enabledKeys)
        ++ cfg.extraEnabledModels
      );

      # Passed to jq via a store FILE, never an inline literal — the --run
      # payload is single-quoted, so a nested single-quoted JSON string closes
      # the outer quote and makeWrapper silently drops the whole payload.
      enabledModelsFile = pkgs.writeText "omp-enabled-models.json" enabledModelsJson;

      # Per-host default model ("provider/id", same format as modelRoles).
      # Double-quoted inside the single-quoted --run payload; the option type
      # keeps it free of quotes and $.
      defaultModelJq = lib.optionalString (cfg.defaultModel != null) ''
        --arg dm "${cfg.defaultModel}" \
      '';
      defaultModelFilter = lib.optionalString (cfg.defaultModel != null) " | .modelRoles.default = \\$dm";

      # Build ONE wrapper around the unwrapped upstream omp binary. See the pi
      # module for why nesting wrapProgram over an existing wrapper silently
      # drops the outer --run payload.
      base = cfg.package;
      unwrappedOmp = base.passthru.unwrapped or base;
      configFiles = base.passthru.configFiles or null;
      themesDir = base.passthru.themesDir or null;

      configSetupSnippet =
        if configFiles == null then
          ""
        else
          ''
            ${ompInstallFn}
            mkdir -p "$HOME/.omp/agent/extensions" "$HOME/.omp/themes/everforest"
            rm -f "$HOME/.omp/agent/models.json"
            _omp_install ${configFiles.models} "$HOME/.omp/agent/models.yml"
            _omp_install ${configFiles.mcp} "$HOME/.omp/agent/mcp.json"
            ${lib.optionalString (configFiles ? herdrExtension) ''
              _omp_install ${configFiles.herdrExtension} "$HOME/.omp/agent/extensions/herdr-agent-state.ts"
            ''}
            _omp_install ${themesDir}/everforest/theme.json "$HOME/.omp/themes/everforest/theme.json"
          '';

      # Patched from the store copy, so config.yml is never visible without
      # enabledModels. Without generated config, patch what is already there.
      configSource =
        if configFiles == null then ''"$HOME/.omp/agent/config.yml"'' else toString configFiles.config;

      blockSnippet = lib.concatStringsSep "\n" (
        builtins.concatMap (
          provider: map (v: "unset ${v} 2>/dev/null || true") ambientCredentials.${provider}
        ) piCfg.blockAmbientCredentials
      );

      wrappedOmp = pkgs.symlinkJoin {
        name = "omp-magos";
        paths = [ unwrappedOmp ];
        nativeBuildInputs = [ pkgs.makeWrapper ];
        postBuild = ''
          wrapProgram $out/bin/omp --run '
            # 1. Drop ambient cloud credentials for blocked providers.
            ${blockSnippet}

            # 2. Export API keys from the configured secret files.
            ${sourceSnippet}

            # 3. Manual override.
            _pi_manual="$HOME/.config/pi/secrets.env"
            if [ -f "$_pi_manual" ]; then
              set -a; . "$_pi_manual"; set +a
            fi

            # 4. Copy generated config into ~/.omp (real files, so SQLite can
            #    create agent.db next to them).
            ${configSetupSnippet}

            # 5. Install config.yml with enabledModels and, when set, the
            #    per-host default model (JSON despite extension).
            _config="$HOME/.omp/agent/config.yml"
            if [ -f ${configSource} ]; then
              _config_tmp="$(mktemp "$_config.XXXXXX")"
              if ${pkgs.jq}/bin/jq --argjson em "$(< ${enabledModelsFile})" \
                ${defaultModelJq}".enabledModels = \$em${defaultModelFilter}" \
                ${configSource} > "$_config_tmp"; then
                chmod 644 "$_config_tmp"
                mv -f "$_config_tmp" "$_config"
              else
                rm -f "$_config_tmp"
              fi
            fi
          '
        '';
      };
    in
    {
      options.magos.agents.omp = {
        enable = lib.mkEnableOption "OMP (Oh My Pi) coding agent";

        package = lib.mkOption {
          type = lib.types.package;
          default = self.packages.${pkgs.stdenv.hostPlatform.system}.omp;
          defaultText = lib.literalExpression "self.packages.\${system}.omp";
          description = "Base OMP package to wrap with secret sourcing.";
        };

        defaultModel = lib.mkOption {
          type = lib.types.nullOr (lib.types.strMatching "[A-Za-z0-9._-]+/[A-Za-z0-9._/:-]+");
          default = piCfg.defaultModel;
          defaultText = lib.literalExpression "config.magos.agents.pi.defaultModel";
          example = "strata/qwen4-35b-a3b-ud-iq4_xs";
          description = ''
            Default model for this host as "provider/id", patched into
            `modelRoles.default` on every launch. Follows pi's setting by
            default; `null` keeps the default baked into the package.
          '';
        };

        extraEnabledModels = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [ ];
          example = [ "openai-codex/*" ];
          description = ''
            Extra provider/model patterns appended to the enabledModels
            whitelist. Use for OAuth-login providers (e.g. `openai-codex` after
            `/login` with a ChatGPT account): they have no apiKeys entry, so the
            derived whitelist would otherwise hide all of their models.
          '';
        };
      };

      config = lib.mkIf cfg.enable {
        # The module owns installation — no overlay needed.
        environment.systemPackages = [ wrappedOmp ];
      };
    };

  # ── Base package: config, models, themes ─────────────────────────────
  perSystem =
    {
      self',
      pkgs,
      lib,
      ...
    }:
    let
      # From llm-agents rather than upstream's own flake, whose Nix build of
      # 18.18.1 fails in omp-native-deps ("`workspace.lints` was not defined").
      ompPkg = inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.omp;
      cbmPkg = self.packages.${pkgs.stdenv.hostPlatform.system}.codebase-memory-mcp;

      # OMP models: only custom (non-built-in) providers. Built-in providers
      # (qwen, anthropic, openai) ship in OMP's catalog — adding them here
      # would shadow it and force us to repeat baseUrl/api/models.
      #
      # Installed as models.yml (JSON is valid YAML). OMP only migrates
      # models.json when no models.yml exists, so writing models.json leaves a
      # stale migrated models.yml winning over every later change here.
      #
      # Mirrors strataModels in pi/default.nix -- see the notes there on why the
      # id must match Strata's model_name and contextWindow its --max-context.
      ompModels = {
        providers = {
          # Strata's models are llama-swap entries on :8001 since 2026-11-27.
          strata = {
            baseUrl = "http://127.0.0.1:8001/v1";
            api = "openai-completions";
            apiKey = "local";
            models = [
              {
                id = "qwen3.8-flash-next-iq3_xxs";
                name = "Qwen3.8-Flash-Next IQ3_XXS (local, Strata)";
                contextWindow = 262144;
                maxTokens = 32768;
                reasoning = true;
              }
              {
                # strata-inkling, SQ-15 pack, vision loaded.
                id = "inkling-2-mini-sq-15";
                name = "Inkling 2 Mini SQ-15 (local, Strata)";
                contextWindow = 262144;
                # Same cap as Qwen; was 8192 for the card's reasoning-loop
                # warning (see pi/default.nix).
                maxTokens = 32768;
                reasoning = true;
                input = [
                  "text"
                  "image"
                ];
              }
              {
                # enginseer's Inkling: same engine, SQ-10 pack.
                id = "inkling-2-mini-sq-10";
                name = "Inkling 2 Mini SQ-10 (local, Strata)";
                contextWindow = 262144;
                maxTokens = 32768;
                reasoning = true;
                input = [
                  "text"
                  "image"
                ];
              }
              {
                # Tencent Hy4-Flash on strata-hy4 (see pi/default.nix).
                id = "hy4-flash-sq-64";
                name = "Hy4-Flash SQ-64 (local, Strata)";
                contextWindow = 262144;
                maxTokens = 32768;
                reasoning = true;
                input = [
                  "text"
                  "image"
                ];
              }
              {
                # Qwen4-35B-A3B on phalanx, 512K (see pi/default.nix). Text only.
                id = "qwen4-35b-a3b-ud-iq4_xs-512k";
                name = "Qwen4-35B-A3B IQ4_XS 512K (local, Strata)";
                contextWindow = 524288;
                maxTokens = 32768;
                reasoning = true;
                input = [ "text" ];
              }
              {
                # The same model on enginseer, 256K. Text only.
                id = "qwen4-35b-a3b-ud-iq4_xs";
                name = "Qwen4-35B-A3B IQ4_XS (local, Strata)";
                contextWindow = 262144;
                maxTokens = 32768;
                reasoning = true;
                input = [ "text" ];
              }
            ];
          };

          # llama-swap on :8001 (omnissiah machines/phalanx/llama-swap.nix),
          # for the llama.cpp models. id must match the llama-swap entry name,
          # and contextWindow its ctxSize.
          llama-swap = {
            baseUrl = "http://127.0.0.1:8001/v1";
            api = "openai-completions";
            apiKey = "local";
            models = [
              {
                # enginseer only (removed from phalanx 2026-12-05). Text only.
                id = "qwen36-35b-q4";
                name = "Qwen3.6-35B-A3B IQ4_XS (local, llama-swap)";
                contextWindow = 131072;
                maxTokens = 32768;
                reasoning = true;
                input = [ "text" ];
              }
              {
                # phalanx only (not on enginseer). Text only.
                id = "qwen4-35b-q4";
                name = "Qwen4-35B-A3B IQ4_XS (local, llama-swap)";
                contextWindow = 262144;
                maxTokens = 32768;
                reasoning = true;
                input = [ "text" ];
              }
            ];
          };
        };
      };

      # Serialize configs to derivations
      ompConfigFile = pkgs.writeText "omp-config.yml" (builtins.toJSON ompConfig);
      ompModelsFile = pkgs.writeText "omp-models.json" (builtins.toJSON ompModels);
      ompMcpFile = pkgs.writeText "omp-mcp.json" (builtins.toJSON (ompMcp cbmPkg));
      ompThemeFile = pkgs.writeText "everforest.json" (builtins.toJSON everforestOmpTheme);

      # Reports omp's state to herdr when omp runs in a herdr pane, and is a
      # no-op outside one. Installed where `herdr integration install omp` would
      # put it, so `herdr integration status` sees it as current -- see
      # modules/features/herdr/default.nix.
      herdrExtension = "${self'.packages.herdr-integrations}/omp/herdr-agent-state.ts";

      # Theme dir: ~/.omp/themes/everforest/theme.json
      ompThemesDir = pkgs.symlinkJoin {
        name = "omp-themes";
        paths = [ ];
        nativeBuildInputs = [ pkgs.makeWrapper ];
        postBuild = ''
          mkdir -p $out/everforest
          cp ${ompThemeFile} $out/everforest/theme.json
        '';
      };
    in
    {
      # Base wrapper: copies config files for standalone use (e.g. `nix run`,
      # or machines that don't import the NixOS module).
      #
      # passthru exposes the unwrapped binary, config files and theme dir so the
      # NixOS module can build a SINGLE wrapper rather than nesting wrapProgram.
      packages.omp = pkgs.symlinkJoin {
        name = "omp";
        paths = [ ompPkg ];
        nativeBuildInputs = [ pkgs.makeWrapper ];
        postBuild = ''
          wrapProgram $out/bin/omp \
            --run '
              ${ompInstallFn}
              mkdir -p "$HOME/.omp/agent/extensions" "$HOME/.omp/themes/everforest"
              rm -f "$HOME/.omp/agent/models.json"
              _omp_install ${ompConfigFile} "$HOME/.omp/agent/config.yml"
              _omp_install ${ompModelsFile} "$HOME/.omp/agent/models.yml"
              _omp_install ${ompMcpFile} "$HOME/.omp/agent/mcp.json"
              _omp_install ${herdrExtension} "$HOME/.omp/agent/extensions/herdr-agent-state.ts"
              _omp_install ${ompThemesDir}/everforest/theme.json "$HOME/.omp/themes/everforest/theme.json"
            '
        '';
        passthru = {
          unwrapped = ompPkg;
          themesDir = ompThemesDir;
          configFiles = {
            config = ompConfigFile;
            models = ompModelsFile;
            mcp = ompMcpFile;
            inherit herdrExtension;
          };
        };
      };
    };
}
