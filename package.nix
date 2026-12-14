{
  lib,
  stdenvNoCC,
  runCommand,
  makeWrapper,
  requireFile,
  icoutils,
  coreutils,
  jq,
  winetricks,
  dxvk,
  wineWow64Packages,

  # The Wine build used for the prefix. Battle.net needs a WoW64-capable build
  # with the full feature set; staging carries the patches the launcher relies on.
  # Deliberately not named `wine`: callPackage would then inject `pkgs.wine`
  # (a plain non-WoW64 build) and silently override this default.
  winePackage ? wineWow64Packages.stagingFull,

  # Version of the installer this package expects, from its PE version resource.
  version ? "2.0.0.4232",

  # sha256 of that installer.
  installerHash ? "f4643a2086c0cecb1ab68cc601bf38c1a0a6f7ef5914ad03375cc9449385bec6",

  # Blizzard's web installer. It is a small bootstrapper that downloads the
  # real client at run time, so it cannot be executed during the build, and
  # Blizzard's EULA grants no right to redistribute it, so it is not vendored
  # in this repository either. Supply it once with `nix-store --add-fixed`, or
  # point this straight at a local copy.
  installer ? requireFile {
    name = "Battle.net-Setup.exe";
    sha256 = installerHash;
    url = "https://downloader.battle.net/download/getInstaller?os=win&installer=Battle.net-Setup.exe";
    message = ''
      Battle.net-Setup.exe is proprietary and not redistributable, so it is
      not part of this repository. Fetch it from Blizzard yourself:

        curl -L -o Battle.net-Setup.exe \
          'https://downloader.battle.net/download/getInstaller?os=win&installer=Battle.net-Setup.exe'

      then add it to the Nix store:

        nix-store --add-fixed sha256 Battle.net-Setup.exe

      This package expects Battle.net Setup ${version}, sha256
        ${installerHash}
      Blizzard serves every new build from that same URL, so a fresh
      download will eventually differ. If the build still fails after you
      add the file, run

        sha256sum Battle.net-Setup.exe

      and set `version` and `installerHash` in package.nix to match your
      copy, or skip the store entirely and override the path:

        .override { installer = /path/to/Battle.net-Setup.exe; }
    '';
  },

  enableDxvk ? true,
  enableEsync ? true,
  enableFsync ? true,
}:

let
  # Battle.net Setup carries the full Battle.net icon set (16px–256px), so the
  # desktop entry gets a real icon without shipping an image in this repo.
  icons = runCommand "battlenet-icons" { nativeBuildInputs = [ icoutils ]; } ''
    mkdir -p extracted
    wrestool -x -t 14 -o extracted/ ${installer}
    shopt -s nullglob
    for ico in extracted/*.ico; do
      icotool -x -o extracted "$ico"
    done

    found=0
    for png in extracted/*.png; do
      size=$(printf '%s' "''${png##*/}" | sed -nE 's/.*_([0-9]+)x[0-9]+x[0-9]+\.png$/\1/p')
      [ -n "$size" ] || continue
      install -Dm644 "$png" "$out/share/icons/hicolor/''${size}x''${size}/apps/battlenet.png"
      found=1
    done
    [ "$found" = 1 ] || { echo "no icons extracted from the installer" >&2; exit 1; }
  '';
in
stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "battlenet";
  inherit version;

  src = installer;
  dontUnpack = true;
  dontBuild = true;
  dontConfigure = true;

  strictDeps = true;
  nativeBuildInputs = [ makeWrapper ];

  installPhase = ''
    runHook preInstall

    install -Dm644 ${installer} "$out/share/battlenet/Battle.net-Setup.exe"

    substitute ${./battlenet.sh} battlenet \
      --subst-var-by version "${finalAttrs.version}" \
      --subst-var-by installer "$out/share/battlenet/Battle.net-Setup.exe" \
      --subst-var-by dxvk32 "${lib.optionalString enableDxvk "${dxvk.bin}/x32"}" \
      --subst-var-by dxvk64 "${lib.optionalString enableDxvk "${dxvk.bin}/x64"}" \
      --subst-var-by enableDxvk ${if enableDxvk then "1" else "0"} \
      --subst-var-by esync ${if enableEsync then "1" else "0"} \
      --subst-var-by fsync ${if enableFsync then "1" else "0"}
    install -Dm755 battlenet "$out/bin/battlenet"

    # Wine comes first on PATH so that winetricks and anything else the
    # wrapper shells out to use this build; mixing Wine builds in one prefix
    # corrupts it.
    wrapProgram "$out/bin/battlenet" \
      --prefix PATH : ${
        lib.makeBinPath [
          winePackage
          winetricks
          jq
          coreutils
        ]
      }

    install -Dm644 ${./battlenet.desktop} "$out/share/applications/battlenet.desktop"
    mkdir -p "$out/share/icons"
    cp -r ${icons}/share/icons/. "$out/share/icons/"

    runHook postInstall
  '';

  passthru = {
    inherit icons winePackage;
  };

  meta = {
    description = "Blizzard's Battle.net launcher, running in a managed Wine prefix";
    longDescription = ''
      A wrapper that keeps a dedicated Wine prefix under
      $XDG_DATA_HOME/battlenet and installs and runs Blizzard's Battle.net
      client inside it. The client itself is downloaded from Blizzard on first
      run, since the bundled Battle.net-Setup.exe is only a bootstrapper.
    '';
    homepage = "https://www.battle.net/";
    license = lib.licenses.unfree; # Blizzard EULA
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    platforms = [ "x86_64-linux" ];
    mainProgram = "battlenet";
  };
})
