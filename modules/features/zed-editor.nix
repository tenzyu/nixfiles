{
  inputs,
  self,
  ...
}: {
  flake.wrappers.zed-editor = {
    lib,
    pkgs,
    wlib,
    ...
  }: {
    imports = [wlib.modules.default];
    package = lib.mkDefault pkgs.zed-editor;

    # Project shells supply compilers, SDKs and project-specific tools.
    runtimePkgs = with pkgs; [
      vtsls
      tailwindcss-language-server
      prettier
      rust-analyzer
      nixd
      alejandra
    ];
  };

  flake.modules.user.zed-editor = {
    config,
    configurationName,
    helpers,
    name,
    lib,
    pkgs,
    ...
  }: let
    # NOTE: nixd option completion needs a locked flake reference.
    # Prefer a content-addressed path reference to the exact evaluated self source.
    # Fall back to a git revision reference only when narHash is unavailable.
    flakePath = config.local.context.flakePath;
    flakeRef =
      if inputs.self ? narHash
      then "path:${inputs.self.outPath}?narHash=${inputs.self.narHash}"
      else if inputs.self ? rev
      then "git+file://${flakePath}?rev=${inputs.self.rev}"
      else
        throw ''
          zed-editor/nixd option completion requires a locked flake reference.
          Commit the nixfiles tree or use a Nix version that exposes inputs.self.narHash.
        '';
    flakeExpr = "builtins.getFlake ${lib.strings.escapeNixString flakeRef}";
    configurationKey = lib.strings.escapeNixString configurationName;
    userKey = lib.strings.escapeNixString name;

    nixosOptionsExpr = "(${flakeExpr}).nixosConfigurations.${configurationKey}.options";
    nixosLocalFeaturesOptionsExpr = "(${nixosOptionsExpr}).local.features";
    nixosLocalUserOptionsExpr = "(${nixosOptionsExpr}).local.users.type.getSubOptions [ ${userKey} ]";
    nixosLocalUserFeaturesOptionsExpr = "(${nixosLocalUserOptionsExpr}).features";
    profileOptionsExpr = "(${nixosOptionsExpr}).local.profiles.type.getSubOptions [ ${userKey} ]";
    profileFeaturesOptionsExpr = "(${profileOptionsExpr}).local.features";
    flakePartsOptionsExpr = "(${flakeExpr}).debug.options";
    cfg = config.local.zed;
    theme = config.local.catppuccin.zed;
    themed = helpers.featureEnabled "catppuccin" config.local.features && config.local.catppuccin.enable && theme.enable;
    useIcons = themed && theme.icons.enable;
    flavorName = flavor:
      if flavor == "frappe"
      then "Frappé"
      else lib.toSentenceCase flavor;
    themeName =
      "Catppuccin ${flavorName theme.flavor}"
      + lib.optionalString (theme.accent != "mauve") " (${theme.accent})"
      + lib.optionalString (!theme.italics) " - No Italics";
    themeSource = (self.lib.catppuccinSources pkgs).zed;
    remoteName = cfg.package.remoteServerExecutableName;
  in {
    options.local.zed = {
      package = lib.mkPackageOption pkgs "zed-editor" {};
      settings = lib.mkOption {
        type = (pkgs.formats.json {}).type;
        default = {};
        description = "Zed settings written to its XDG configuration directory.";
      };
    };

    config = lib.mkIf config.local.features.zed-editor.enable {
      home.packages = [
        (self.wrappers.zed-editor.wrap {
          inherit pkgs;
          inherit (cfg) package;
        })
      ];
      home.file = lib.optionalAttrs (cfg.package ? remote_server) {
        ".zed_server/${remoteName}".source = lib.getExe' cfg.package.remote_server remoteName;
      };
      xdg.configFile = {
        "zed/settings.json".text = builtins.toJSON cfg.settings;
        "zed/themes/catppuccin.json" = lib.mkIf themed {
          source = "${themeSource}/catppuccin-${lib.optionalString (!theme.italics) "no-italics-"}${theme.accent}.json";
        };
      };

      local.zed.settings = lib.mkMerge [
        {
          auto_install_extensions =
            lib.genAttrs
            (["nix" "toml" "dockerfile"] ++ lib.optional useIcons "catppuccin-icons")
            (_: true);

          auto_update = false;
          vim_mode = true;

          telemetry.metrics = false;

          load_direnv = "shell_hook";

          show_completions_on_input = true;
          show_completion_documentation = true;
          show_edit_predictions = true;
          lsp_insert_mode = "replace_suffix";

          inlay_hints = {
            enabled = true;
            show_type_hints = true;
            show_parameter_hints = true;
            show_other_hints = true;
            show_background = false;
          };

          languages = let
            web = {
              language_servers = ["vtsls" "tailwindcss-language-server" "..."];
              formatter.external = {
                command = "prettier";
                arguments = ["--stdin-filepath" "{buffer_path}"];
              };
            };
          in
            lib.mapAttrs (_: language:
              {
                format_on_save = "on";
                show_completions_on_input = true;
                show_completion_documentation = true;
              }
              // language) {
              TypeScript = web;
              TSX = web;
              JavaScript = web;
              JSX = web;
              Rust = {
                language_servers = ["rust-analyzer" "..."];
                formatter = "language_server";
              };
              Nix = {
                language_servers = ["nixd" "!nil"];
                formatter.external = {
                  command = "alejandra";
                  arguments = [];
                };
              };
              TOML.language_servers = ["..."];
            };

          lsp = {
            nixd = {
              binary = {
                path = lib.getExe pkgs.nixd;
                arguments = [];
              };
              settings = {
                formatting = {command = ["alejandra"];};
                options = {
                  flake-parts = {expr = flakePartsOptionsExpr;};
                  nixos-current = {expr = nixosOptionsExpr;};
                  nixos-current-local-features = {expr = nixosLocalFeaturesOptionsExpr;};
                  nixos-current-local-user = {expr = nixosLocalUserOptionsExpr;};
                  nixos-current-local-user-features = {expr = nixosLocalUserFeaturesOptionsExpr;};
                  nixos-current-profile = {expr = profileOptionsExpr;};
                  nixos-current-profile-features = {expr = profileFeaturesOptionsExpr;};
                };
              };
            };

            vtsls = {
              binary = {
                path = lib.getExe pkgs.vtsls;
                arguments = [];
              };

              settings = lib.genAttrs ["typescript" "javascript"] (_: {
                tsserver.maxTsServerMemory = 4096;
                preferences = {
                  includePackageJsonAutoImports = "on";
                  includeCompletionsForModuleExports = true;
                  includeCompletionsForImportStatements = true;
                  includeCompletionsWithSnippetText = true;
                  includeAutomaticOptionalChainCompletions = true;
                  includeCompletionsWithInsertText = true;
                };
                inlayHints = {
                  parameterNames.enabled = "literals";
                  parameterTypes.enabled = true;
                  variableTypes.enabled = true;
                  propertyDeclarationTypes.enabled = true;
                  functionLikeReturnTypes.enabled = true;
                  enumMemberValues.enabled = true;
                };
              });
            };

            "tailwindcss-language-server" = {
              binary = {
                path = lib.getExe pkgs.tailwindcss-language-server;
                arguments = [];
              };

              settings = {
                tailwindCSS = {
                  classFunctions = [
                    "clsx"
                    "cva"
                    "cx"
                    "cn"
                  ];

                  includeLanguages = {
                    typescript = "javascript";
                    typescriptreact = "javascript";
                    javascript = "javascript";
                    javascriptreact = "javascript";
                  };
                };

                experimental = {
                  classRegex = [
                    [
                      "cva\\(([^)]*)\\)"
                      "[\"'`]([^\"'`]*).*?[\"'`]"
                    ]
                    [
                      "cn\\(([^)]*)\\)"
                      "[\"'`]([^\"'`]*).*?[\"'`]"
                    ]
                    [
                      "clsx\\(([^)]*)\\)"
                      "[\"'`]([^\"'`]*).*?[\"'`]"
                    ]
                  ];
                };
              };
            };

            "rust-analyzer" = {
              binary = {
                path = lib.getExe pkgs.rust-analyzer;
                arguments = [];
              };

              initialization_options = {
                cargo = {
                  allTargets = false;
                  features = "all";
                };

                check = {
                  command = "clippy";
                  workspace = false;
                };

                procMacro.enable = true;

                completion = {
                  callable.snippets = "add_parentheses";

                  postfix.enable = true;

                  fullFunctionSignatures.enable = true;
                };

                inlayHints = {
                  bindingModeHints.enable = true;

                  chainingHints.enable = true;

                  closingBraceHints.enable = true;

                  closureReturnTypeHints.enable = "always";

                  lifetimeElisionHints = {
                    enable = "skip_trivial";
                    useParameterNames = true;
                  };

                  parameterHints.enable = true;

                  typeHints.enable = true;
                };
              };
            };
          };

          terminal = {
            working_directory = "current_project_directory";
            shell = "system";
          };
        }
        (lib.mkIf themed {
          theme.light = themeName;
          theme.dark = themeName;
          icon_theme = lib.mkIf useIcons "Catppuccin ${flavorName theme.icons.flavor}";
        })
      ];
    };
  };

  perSystem = {
    config,
    lib,
    ...
  }: let
    adapterFixture = config.frameworkTesting.adapterFixture;
    inherit (adapterFixture) active;
  in {
    frameworkSuites.configurations.testEditorUsesActualConfigurationScope = {
      expr = let
        profile =
          (active.extendModules {
            modules = [
              {
                local.users.alice.features.zed-editor.enable = true;
                users.users.alice.name = lib.mkForce "alice-login";
                networking.hostName = lib.mkForce "physical-host-name";
              }
            ];
          }).config.local.profiles.alice;
        settings = builtins.fromJSON (builtins.unsafeDiscardStringContext profile.xdg.configFile."zed/settings.json".text);
        scope = settings.lsp.nixd.settings.options;
      in {
        inherit (settings) auto_install_extensions;
        userKey = lib.hasSuffix ''.local.profiles.type.getSubOptions [ "alice" ]'' scope.nixos-current-profile.expr;
        hostTarget = lib.hasSuffix ''.nixosConfigurations."adapter-active".options'' scope.nixos-current.expr;
      };
      expected = {
        auto_install_extensions = {
          dockerfile = true;
          nix = true;
          toml = true;
        };
        userKey = true;
        hostTarget = true;
      };
    };
  };
}
