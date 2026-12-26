{
  description = "OS config entry point";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";

    nvf.url = "github:NotAShelf/nvf";
    nvf.inputs.nixpkgs.follows = "nixpkgs";

    sops-nix.url = "github:Mic92/sops-nix";
    sops-nix.inputs.nixpkgs.follows = "nixpkgs";
  };

  outputs = {
    self,
    nixpkgs,
    nvf,
    sops-nix,
    ...
  } @ inputs: let
    system = "x86_64-linux";
    pkgs = nixpkgs.legacyPackages.${system};
    updateScript = import ./utils/update-llama-cpp.nix {inherit pkgs;};
    updateBenchRunnerScript = import ./utils/update-llama-bench-runner.nix {inherit pkgs;};
    updateAiTestsScript = import ./utils/update-ai-tests.nix {inherit pkgs;};
    n8nWorkflows = import ./packages/n8n-workflows {inherit pkgs;};
    therock = import ./packages/therock {inherit pkgs;};
  in {
    packages.${system} = {
      n8n-workflows = n8nWorkflows;
      inherit therock;

      # The same harness package the host pins, exposed so the deploy workflow can
      # build it alone and read the pnpmDeps hash from the mismatch error.
      ai-tests-harness = import ./hosts/nixos-pi-agent/packages/ai-tests-harness (
        let pin = import ./hosts/nixos-pi-agent/ai-tests-pin.nix {inherit pkgs;};
        in {inherit pkgs; src = pin.src; rev = pin.rev;}
      );
    };

    apps.${system} = {
      update-llama-cpp = {
        type = "app";
        program = "${updateScript}/bin/update-llama-cpp";
      };

      update-llama-bench-runner = {
        type = "app";
        program = "${updateBenchRunnerScript}/bin/update-llama-bench-runner";
      };

      update-ai-tests = {
        type = "app";
        program = "${updateAiTestsScript}/bin/update-ai-tests";
      };
    };

    nixosConfigurations = {
      nixos-radiance = nixpkgs.lib.nixosSystem {
        inherit system;
        specialArgs = {
          inherit inputs;
          # A module argument is never satisfied by its `? null` default; the
          # -therock variant overrides this through extendModules.
          rocmSdk = null;
        };
        modules = [
          nvf.nixosModules.default
          ./common/config/pve-static.nix
          ./hosts/nixos-radiance/configuration.nix
        ];
      };
      nixos-radiance-therock = self.nixosConfigurations.nixos-radiance.extendModules {
        specialArgs = {rocmSdk = therock;};
      };
      nixos-ci = nixpkgs.lib.nixosSystem {
        system = "x86_64-linux";
        specialArgs = {inherit inputs;};
        modules = [
          nvf.nixosModules.default
          sops-nix.nixosModules.sops
          ./common/config/pve-static.nix
          ./hosts/nixos-ci/configuration.nix
        ];
      };
      nixos-forgejo = nixpkgs.lib.nixosSystem {
        system = "x86_64-linux";
        specialArgs = {inherit inputs;};
        modules = [
          nvf.nixosModules.default
          ./common/config/pve-static.nix
          ./hosts/nixos-forgejo/configuration.nix
        ];
      };
      nixos-calibre-web-auto = nixpkgs.lib.nixosSystem {
        system = "x86_64-linux";
        specialArgs = {inherit inputs;};
        modules = [
          nvf.nixosModules.default
          sops-nix.nixosModules.sops
          ./hosts/nixos-calibre-wa/configuration.nix
        ];
      };
      nixos-n8n = nixpkgs.lib.nixosSystem {
        system = "x86_64-linux";
        specialArgs = {inherit inputs;};
        modules = [
          nvf.nixosModules.default
          sops-nix.nixosModules.sops
          ./common/config/pve-static.nix
          ./hosts/nixos-n8n/configuration.nix
        ];
      };
      nixos-n8n-runner = nixpkgs.lib.nixosSystem {
        system = "x86_64-linux";
        specialArgs = {inherit inputs;};
        modules = [
          nvf.nixosModules.default
          sops-nix.nixosModules.sops
          ./common/config/pve-static.nix
          ./hosts/nixos-n8n-runner/configuration.nix
        ];
      };
      nixos-llamaswap-rocm = nixpkgs.lib.nixosSystem {
        system = "x86_64-linux";
        specialArgs = {
          inherit inputs;
          # A module argument is never satisfied by its `? null` default; the
          # -therock variant overrides this through extendModules.
          rocmSdk = null;
          # https://discourse.nixos.org/t/flakes-idiomatic-way-to-pass-inputs-to-configuration-nix/12379/2
          # specialArgs passes arbitrary values.
          hostName = "nixos-llamaswap-rocm";
        };
        modules = [
          nvf.nixosModules.default
          ./common/config/pve-static.nix
          ./hosts/llamaswap-lxc/configuration.nix
        ];
      };
      nixos-llamaswap-therock = self.nixosConfigurations.nixos-llamaswap-rocm.extendModules {
        specialArgs = {rocmSdk = therock;};
      };
      nixos-omniroute = nixpkgs.lib.nixosSystem {
        system = "x86_64-linux";
        specialArgs = {inherit inputs;};
        modules = [
          nvf.nixosModules.default
          ./common/config/pve-static.nix
          ./hosts/nixos-omniroute/configuration.nix
        ];
      };
      nixos-postgresql = nixpkgs.lib.nixosSystem {
        system = "x86_64-linux";
        specialArgs = {inherit inputs;};
        modules = [
          nvf.nixosModules.default
          sops-nix.nixosModules.sops
          ./common/config/pve-static.nix
          ./hosts/nixos-postgresql/configuration.nix
        ];
      };
      nixos-hindsight = nixpkgs.lib.nixosSystem {
        system = "x86_64-linux";
        specialArgs = {inherit inputs;};
        modules = [
          nvf.nixosModules.default
          sops-nix.nixosModules.sops
          ./common/config/pve-static.nix
          ./hosts/nixos-hindsight/configuration.nix
        ];
      };
      nixos-pi-agent = nixpkgs.lib.nixosSystem {
        system = "x86_64-linux";
        specialArgs = {inherit inputs;};
        modules = [
          nvf.nixosModules.default
          # `piCodingAgent` always declares a `sops.secrets` entry, and a definition against an
          # unimported module fails evaluation even behind `mkIf false`.
          sops-nix.nixosModules.sops
          ./common/config/pve-static.nix
          ./hosts/nixos-pi-agent/configuration.nix
        ];
      };
    };
  };
}
