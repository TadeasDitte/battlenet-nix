# battlenet-nix

Blizzard's **Battle.net** launcher packaged for NixOS, running inside a Wine
prefix that the package manages for you.

Blizzard's installer is not redistributable, so it is not in this repository.
Supply it once (see [Providing the installer](#providing-the-installer)), then:

```
battlenet            # install on first run, then start the launcher
battlenet install    # run Battle.net Setup again (repair / reinstall)
battlenet dxvk       # reinstall DXVK after a client or Wine update
battlenet reset      # throw the prefix away and start over
battlenet help       # everything else
```

## What this actually packages

`Battle.net-Setup.exe` is only a ~4.7 MB bootstrapper; it downloads the real
client from Blizzard when it runs. So the client itself cannot be fetched or
installed at build time, and this is **not** a pure derivation that contains
Battle.net. What the derivation contains is:

- `bin/battlenet` — a wrapper that creates and maintains the Wine prefix,
  installs DXVK into it, applies the Wine workarounds the launcher needs, runs
  Blizzard's installer on first use, and then starts the launcher.
- `share/battlenet/Battle.net-Setup.exe` — the bootstrapper, taken from the
  copy you supplied, not from this repository.
- A desktop entry and the full Battle.net icon set, extracted from the
  installer's PE resources at build time.

Game data and the client live in the prefix, outside the Nix store:

| Path | Contents |
| --- | --- |
| `$XDG_DATA_HOME/battlenet/prefix` | the Wine prefix (client, games, logins) |
| `$XDG_DATA_HOME/battlenet/installer` | a writable copy of the bootstrapper |

Override `BATTLENET_HOME` to move both, or `WINEPREFIX` to move just the prefix
— for example onto a different disk, since game installs are large.

## Providing the installer

Blizzard's EULA grants only a "limited non-sub licensable, and non-exclusive
license", permits installing the Platform solely on devices "under your
legitimate control", and bars you from copying or reproducing it except for
that purpose. Hosting `Battle.net-Setup.exe` in a public repository is outside
that, so the package uses `requireFile`: you fetch the installer from Blizzard
and hand it to Nix once.

```bash
curl -L -o Battle.net-Setup.exe \
  'https://downloader.battle.net/download/getInstaller?os=win&installer=Battle.net-Setup.exe'
nix-store --add-fixed sha256 Battle.net-Setup.exe
```

Build without doing this and Nix prints those same two commands and stops.

`package.nix` pins `version = "2.0.0.4232"` and the matching `installerHash`.
Blizzard serves every new build from that one URL, so a fresh download will
eventually have a different hash and the build will keep failing after you add
it. Then either re-pin:

```bash
sha256sum Battle.net-Setup.exe                 # -> installerHash
nix shell nixpkgs#icoutils nixpkgs#binutils -c sh -c \
  'wrestool -x -t 16 --raw Battle.net-Setup.exe | strings -el | grep -A1 FileVersion'
```

or bypass the store check and point at the file directly:

```nix
(pkgs.callPackage ./package.nix { }).override {
  installer = /home/you/Downloads/Battle.net-Setup.exe;
}
```

Day-to-day client updates need none of this — Battle.net updates itself inside
the prefix. The bootstrapper only matters for a fresh install.

## Using it

### As a NixOS module

```nix
{
  inputs.battlenet.url = "github:TadeasDitte/battlenet-nix";

  outputs = { nixpkgs, battlenet, ... }: {
    nixosConfigurations.yourhost = nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      modules = [
        battlenet.nixosModules.default
        {
          nixpkgs.config.allowUnfree = true;   # Blizzard EULA
          programs.battlenet.enable = true;
        }
      ];
    };
  };
}
```

The module installs the package and, unless you set
`programs.battlenet.tuneSystem = false`, also turns on
`hardware.graphics.enable32Bit` (Battle.net and most Blizzard games are 32-bit)
and raises the `nofile` limit to 524288 so Wine's esync does not run out of
file descriptors.

To run a different Wine build:

```nix
programs.battlenet.winePackage = pkgs.wineWow64Packages.unstableFull;
```

### Without the module

```nix
environment.systemPackages = [ inputs.battlenet.packages.x86_64-linux.default ];
```

or via the overlay, which adds `pkgs.battlenet`:

```nix
nixpkgs.overlays = [ inputs.battlenet.overlays.default ];
```

Note that the overlay and the module both build against *your* nixpkgs, so they
need `nixpkgs.config.allowUnfree = true` (or an `allowUnfreePredicate` that
permits `battlenet`). The flake's own `packages` output already allows unfree,
so `nix run .` and `nix build .` work straight away.

### Straight from Git, in your own flake

To pull this repository in as a flake input and add the package to several
hosts at once:

```nix
{
  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";
    battlenet.url = "github:TadeasDitte/battlenet-nix/main";
    battlenet.inputs.nixpkgs.follows = "nixpkgs";
  };

  outputs =
    { nixpkgs, ... }@inputs:
    let
      mkHost =
        name:
        nixpkgs.lib.nixosSystem {
          system = "x86_64-linux";
          modules = [
            ./configuration.nix
            (./hosts + "/${name}")
            inputs.battlenet.nixosModules.default
            { programs.battlenet.enable = true; }
          ];
        };
    in
    {
      nixosConfigurations = nixpkgs.lib.genAttrs [ "desktop" "laptop" ] mkHost;
    };
}
```

Three things are worth knowing about this shape:

- **`nixosModules.default` rather than a bare `systemPackages` entry.** Adding
  `inputs.battlenet.packages.x86_64-linux.default` to `environment.systemPackages`
  works and gives you the `battlenet` command, but it installs *only* the
  package. The module is what also turns on `hardware.graphics.enable32Bit` and
  raises the `nofile` limit, and without those the launcher starts into a black
  window or dies on a fd exhaustion — with `Terminal=false` in the desktop
  entry, silently. If you would rather not use the module, set those two
  yourself; see [As a NixOS module](#as-a-nixos-module).
- **`follows` matters more than it looks.** Without it the input evaluates its
  own nixpkgs, and you get a second Wine closure next to the one your system
  already has.
- **`allowUnfree` is still yours to set.** It is needed for the module and the
  overlay, which build against your nixpkgs. The `packages.x86_64-linux.*`
  outputs do not need it, because this flake allows unfree internally — a real
  difference between the two routes, and a common surprise.

The input is pinned in your `flake.lock`, so pointing at `/main` does not mean
you silently track the branch. Update it deliberately:

```sh
nix flake update battlenet
```

Everything still needs `Battle.net-Setup.exe` in the store on each machine, as
above — a flake input does not change that.

### Ad hoc

```bash
nix run .            # build and launch
nix build .          # just build, result in ./result
nix flake check      # build the package, shellcheck the wrapper, validate the .desktop
```

Without flakes: `NIXPKGS_ALLOW_UNFREE=1 nix-build -A battlenet`.

## Wine specifics

**Wine build.** The default is `wineWow64Packages.stagingFull`. It has to be a
WoW64 build (the launcher is 32-bit, the games are 64-bit) with the full
feature set, and staging carries patches the launcher depends on. Note that
`package.nix` names this argument `winePackage`, not `wine`: as `wine`,
`callPackage` would quietly substitute `pkgs.wine`, which is neither WoW64 nor
staging.

**Hardware acceleration.** Battle.net embeds Chromium, which renders as a black
or blank window under Wine with GPU acceleration on. The wrapper therefore sets
`Client.HardwareAcceleration` to `false` in `Battle.net.config` before every
launch — the client drops the setting on update, so doing it once is not
enough. Other keys in that file are preserved, and a file the wrapper cannot
parse is left untouched. Set `BATTLENET_DISABLE_HWACCEL=0` to opt out.

**DXVK.** Installed into the prefix when it is created, and reinstallable with
`battlenet dxvk`. It is installed by the wrapper rather than by nixpkgs'
`setup_dxvk.sh`: that script asks Wine where the 32-bit system directory is,
and a new-WoW64 build has no separate 32-bit Wine to answer, so it reports
`system32` both times and installs the 32-bit DLLs over the 64-bit ones. The
wrapper puts the 64-bit DLLs in `system32` and the 32-bit ones in `syswow64`,
keeps the originals as `*.dll.wine-orig`, and registers the `native` overrides.
`battlenet dxvk uninstall` puts Wine's own Direct3D back. Build with
`enableDxvk = false` to skip it entirely, or set `BATTLENET_DXVK=0` for one
prefix.

**esync / fsync** are on by default (`WINEESYNC`, `WINEFSYNC`); build with
`enableEsync = false` / `enableFsync = false`, or set the variables yourself.

## Troubleshooting

| Symptom | Try |
| --- | --- |
| Blank or black launcher window | `battlenet dxvk`, and check that `Battle.net.config` still has `"HardwareAcceleration": "false"` |
| Launcher stopped starting after a Wine or client update | `battlenet install` — rerunning Setup in the existing prefix repairs it |
| Games look fine but run slowly | confirm `hardware.graphics.enable32Bit` is on, and `battlenet dxvk` |
| Something is stuck | `battlenet kill` |
| Need to poke at the prefix | `battlenet winecfg`, `battlenet winetricks <verb>`, `battlenet shell` |

Logs are noisy by default only if you ask for them: `WINEDEBUG=+all battlenet`.

## Files

| File | Purpose |
| --- | --- |
| `package.nix` | the derivation; `callPackage`-able with plain nixpkgs |
| `battlenet.sh` | the wrapper, with `@placeholders@` substituted at build time |
| `battlenet.desktop` | desktop entry |
| `module.nix` | the `programs.battlenet` NixOS module |
| `flake.nix` | packages, overlay, module, checks, dev shell |
| `default.nix` | non-flake entry point |

`Battle.net-Setup.exe` is deliberately absent and gitignored; see
[Providing the installer](#providing-the-installer).

## Licence

The wrapper code here is yours to do as you like with. Battle.net itself is
proprietary and covered by [Blizzard's EULA](https://www.blizzard.com/company/legal/eula),
which is why the derivation is marked `lib.licenses.unfree` — a license that
carries `redistributable = false` in nixpkgs — and why the installer is pulled
in with `requireFile` rather than committed here.
