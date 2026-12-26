{inputs, ...}: {
  flake.modules.homeManager.zed-editor = {
    config,
    configurationName,
    name,
    osConfig,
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
    embeddedHomeUserOptionsExpr = "(${nixosOptionsExpr}).\"home-manager\".users.type.getSubOptions [ ${userKey} ]";
    embeddedHomeUserLocalFeaturesOptionsExpr = "(${embeddedHomeUserOptionsExpr}).local.features";
    flakePartsOptionsExpr = "(${flakeExpr}).debug.options";
  in {
    config = lib.mkIf config.local.features.zed-editor.enable {
      programs.zed-editor = {
        enable = true;
        package = pkgs.zed-editor;

        mutableUserSettings = false;
        installRemoteServer = true;

        # Editor-owned language servers and formatters only. Project shells
        # supply compilers, SDKs, build tools and project-specific formatters.
        extraPackages = with pkgs; [
          vtsls
          tailwindcss-language-server
          prettier
          rust-analyzer
          nixd
          alejandra
        ];
        extensions = [
          "nix"
          "toml"
          "dockerfile"
        ];

        userSettings = {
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
                options =
                  {
                    flake-parts = {expr = flakePartsOptionsExpr;};
                  }
                  // lib.optionalAttrs (osConfig != null) {
                    nixos-current = {expr = nixosOptionsExpr;};
                    nixos-current-local-features = {expr = nixosLocalFeaturesOptionsExpr;};
                    nixos-current-local-user = {expr = nixosLocalUserOptionsExpr;};
                    nixos-current-local-user-features = {expr = nixosLocalUserFeaturesOptionsExpr;};
                    embedded-home-current-user = {expr = embeddedHomeUserOptionsExpr;};
                    embedded-home-current-user-local-features = {expr = embeddedHomeUserLocalFeaturesOptionsExpr;};
                  }
                  // lib.optionalAttrs (osConfig == null) {
                    standalone-home = {
                      expr = "(${flakeExpr}).homeConfigurations.${configurationKey}.options";
                    };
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
        };
      };
    };
  };

  perSystem = {
    adapterFixture,
    lib,
    ...
  }: let
    inherit (adapterFixture) active standaloneWith;
    standalone = standaloneWith {local.features.zed-editor.enable = true;};
  in {
    frameworkSuites.configurations.testEditorUsesActualConfigurationScope = {
      expr = let
        embeddedEditor =
          (active.extendModules {
            modules = [
              {
                local.users.alice.features.zed-editor.enable = true;
                users.users.alice.name = lib.mkForce "alice-login";
                networking.hostName = lib.mkForce "physical-host-name";
              }
            ];
          }).config.home-manager.users.alice;
        editorOptions = home: home.programs.zed-editor.userSettings.lsp.nixd.settings.options;
        standaloneOptions = editorOptions standalone;
        embeddedOptions = editorOptions embeddedEditor;
      in {
        standaloneScope = lib.attrNames standaloneOptions;
        standaloneTarget = lib.hasSuffix ''.homeConfigurations."adapter-standalone".options'' standaloneOptions.standalone-home.expr;
        embeddedKey = lib.hasSuffix ''getSubOptions [ "alice" ]'' embeddedOptions.embedded-home-current-user.expr;
        embeddedTarget = lib.hasSuffix ''.nixosConfigurations."adapter-active".options'' embeddedOptions.nixos-current.expr;
      };
      expected = {
        standaloneScope = ["flake-parts" "standalone-home"];
        standaloneTarget = true;
        embeddedKey = true;
        embeddedTarget = true;
      };
    };
  };
}
