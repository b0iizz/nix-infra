# Fabric on Minecraft 26.3 at mc.greb.es (public port 25564, found through
# its SRV record; phoebe's 25565 belongs to typhon). The game version is
# pinned; the Fabric loader moves with `nix flake update nix-minecraft`.
# Mods from Modrinth, the newest build for 26.3 each (C2ME and ScalableLux
# publish alphas only); bump version, file and hash together. More
# servers go next to it, see modules/roles/minecraft-server.nix
#
# Added to registry.hosts.atlas.modules.
{
  registry.hosts.atlas.modules = [
    (
      { pkgs, ... }:
      let
        modrinth =
          id: version: file: sha512:
          pkgs.fetchurl {
            name = file;
            url = "https://cdn.modrinth.com/data/${id}/versions/${version}/${
              builtins.replaceStrings [ "+" ] [ "%2B" ] file
            }";
            inherit sha512;
          };
      in
      {
        services.minecraft-servers.servers.survival = {
          enable = true;
          serverProperties = {
            white-list = true;
            difficulty = "hard";
            enforce-whitelist = true;
            gamemode = "survival";
            max-players = 6;
            motd = "mc.greb.es minecraft server";
            pause-when-empty-seconds = 0;
            spawn-protection = 0;
          };
          # nix-minecraft's Fabric wrapper runs nixpkgs' default Java (21);
          # 26.3 needs the one its vanilla server declares (25)
          package = pkgs.fabricServers.fabric-26_3.override {
            jre_headless = pkgs.vanillaServers.vanilla-26_3.java;
          };
          symlinks.mods = pkgs.linkFarmFromDrvs "mods" [
            (modrinth "P7dR8mSH" "v2j28coa" "fabric-api-0.162.0+26.3.jar"
              "5ab70908952f1d2346d16b122ca31327f4055db59c279a1bc3c3c581ce359bb541cba15730f55b0727be7c7c4debc4a4412a183c228e0d4dea81c734f7b412ce"
            )
            (modrinth "uXXizFIs" "d5ddUdiB" "ferritecore-9.0.0-fabric.jar"
              "d81fa97e11784c19d42f89c2f433831d007603dd7193cee45fa177e4a6a9c52b384b198586e04a0f7f63cd996fed713322578bde9a8db57e1188854ae5cbe584"
            )
            (modrinth "gvQqBUqZ" "xS0Q8LSi" "lithium-fabric-0.26.2+mc26.3.jar"
              "4d7fee66132eedc71feab9390b92c95d7058edbdad0fecfac1d836a2950b97a7ca463afbede61c7ef361ce65e1f927ab9e89dde5bf2e0e0ce486afb5c5dbee40"
            )
            (modrinth "Ps1zyz6x" "g4eqNSKd" "ScalableLux-fabric-mc26.3-0.3.0-alpha.0.6-all.jar"
              "ded5a939fb20ab81c1f33b147ca9b98050773dbb28dff16df939c7d567b626809522994ec8dbfb99e7f498dc6a4e62f25e141a87d18efb43f73fc5ad1569ccc9"
            )
            (modrinth "VSNURh3q" "ODMLK8M9" "c2me-fabric-mc26.3-0.4.2-alpha.0.90.jar"
              "d0140ebdad22b7ee002c4e17685dbb254d667562840000ef98cedabafa53bc67d1011b9fc4d70f26f964fc781373e61583d39b001e7e15644ba97dd19ea1c2ce"
            )
            (modrinth "fALzjamp" "4Eotm6ov" "Chunky-Fabric-1.5.3.jar"
              "b83bfe7b218d0aa6232af977ae741dc1f82b10e50cd12bb759f65cf416b8b62beccb543e587ef0b9670abe03815660f8e091bc6823624d65cf07300571573516"
            )
            # LOD streaming: clients with Distant Horizons or Voxy (the
            # latter needs the same mod installed on the client) get
            # distant terrain from the server instead of generating it
            (modrinth "uCdwusMi" "TGgEbP9A" "DistantHorizons-3.3.4-26.3-fabric-neoforge.jar"
              "0b90b1b08d99974bfc3c8e86b2ceb252e2f91715ed66b925004c28335fb44e1bddbbb6b8043e4d4d53c87ed247789cd1788b1ba4e3f4394efe154e0c59cff236"
            )
            (modrinth "84zcagOb" "pelnHKPK" "voxy-server-side-fabric.jar"
              "4ef6ff1488e27657b1020e24a2380b7054f3a5e02a27e2ac18a5a16803b1713a8bca81a279420446b0638c3fae02d32ddf39581060b6ab0891b22b1958c7825d"
            )
            (modrinth "r0v8vy1s" "nSBWPz6x" "alternate-current-mc26.3-1.9.0.jar"
              "347fa8d0338a7e113c0cde70306d05037dbf9fc1e33c476159b4f5cf7b4fce8d3798d820ebf0e0dedd8450417802cb3a030bdcbecaf509961a83b2e43a469ad5"
            )
            (modrinth "fQEb0iXm" "UugdIYJw" "krypton-0.3.2.jar"
              "d1d57ebd41395b75b01f130cd9503eb8d208212424a399ff9f367f50be8fbc1c6472442b33c686e777c3148f6a609520e8fb732c755157c358cb207fd4d1123a"
            )
            (modrinth "2ecVyZ49" "kzLBJQLn" "Ksyxis-1.4.6.jar"
              "1571cd9b15b6733002dd164beab4ad1022fab2c904414b39db6fb609a41c48cca394f1751e5634ebc555795d9bd9dba48c2c280c152d9e0f570795d47a91c1d5"
            )
            (modrinth "Wnxd13zP" "J4I1wxJZ" "Clumps-fabric-26.3-26.3.2.jar"
              "8c166ae97e1999d0f213d0a181d6ef87b99648016c92c9aa1414d2c2e24364b12549569cd7e247a3d675df703ae6a8a88fc175d3f527818c710578408508c8ab"
            )
          ];
          # Half of atlas's 8 GiB, fixed so G1 never resizes the heap; the
          # rest is for the system, copyparty and Jellyfin. Aikar's G1 flags
          # (https://docs.papermc.io/paper/aikars-flags), tuned for heaps
          # under 12 GiB; compact object headers (Java 25) cut heap use.
          jvmOpts = [
            "-Xms4G"
            "-Xmx4G"
            "-XX:+UseG1GC"
            "-XX:+ParallelRefProcEnabled"
            "-XX:MaxGCPauseMillis=200"
            "-XX:+UnlockExperimentalVMOptions"
            "-XX:+DisableExplicitGC"
            "-XX:G1NewSizePercent=30"
            "-XX:G1MaxNewSizePercent=40"
            "-XX:G1HeapRegionSize=8M"
            "-XX:G1ReservePercent=20"
            "-XX:G1HeapWastePercent=5"
            "-XX:G1MixedGCCountTarget=4"
            "-XX:InitiatingHeapOccupancyPercent=15"
            "-XX:G1MixedGCLiveThresholdPercent=90"
            "-XX:G1RSetUpdatingPauseTimePercent=5"
            "-XX:SurvivorRatio=32"
            "-XX:MaxTenuringThreshold=1"
            "-XX:+PerfDisableSharedMem"
            "-XX:+UseCompactObjectHeaders"
            # the kernel's THP mode is madvise, so Java has to ask for them
            "-XX:+UseTransparentHugePages"
          ];
        };
        publicProxy.expose.minecraft-survival = {
          subdomain = "mc";
          publicPort = 25564;
        };
      }
    )
  ];
}
