{ pkgs, lfsSrcs, lfsHashes, cc2, lib }:
let
  stdenv = pkgs.stdenv;

  fhsEnv = stdenv.mkDerivation {
    name = "ss-netifrc-env";

    src = pkgs.fetchurl {
      url = lfsSrcs.netifrc;
      sha256 = lfsHashes.netifrc;
    };

    phases = [ "prepEnvironmentPhase" "unpackPhase" "configurePhase" "buildPhase" ];

    buildInputs = [ cc2 ];
    nativeBuildInputs = with pkgs; [
      gnutar
      xz
    ];

    prePhases = "prepEnvironmentPhase";
    prepEnvironmentPhase = ''
      export LFS=$PWD
      export CC2=${cc2}
      export PATH=$PATH:$LFS/usr/bin
      export CONFIG_SITE=$LFS/usr/share/config.site

      cp -r $CC2/* $LFS
      chmod -R u+w $LFS
    '';

    configurePhase = ''
      export SRC=$PWD
      # Output directory
      mkdir $out
      # src folder
      mkdir -pv $LFS/tmp/src

      cp -rpv $SRC/* $LFS/tmp/src
    '';

    buildPhase = ''
      ${pkgs.buildFHSEnv {
          name = "fhs";

        # This is necessary to override default /lib64 symlink set to /lib.
        # This symlink prevented binding LFS lib to FHS lib64.
        # see setupTargetProfile in buildFHSenv.nix
        # LFS bin interpreter is set to /lib64, so this is important in order
        # for LFS bins to function in FHS env.
        extraBuildCommands = ''
            rm -rf lib64
        '';

        extraBwrapArgs = [
            "--unshare-all"
            "--hostname lfs-bwrap-netifrc"
            "--uid 0"
            "--gid 0"
            "--chdir /"
            "--tmpfs /tmp"
            "--tmpfs /run"
            "--tmpfs /dev/shm"
            "--tmpfs /etc"
            "--dir /tmp/out"
              "--dir /build_tools"
            "--bind $out /tmp/out"
            "--bind $LFS/usr/lib /lib64"
            "--bind $LFS/tmp/src /tmp/src"
            "--bind $LFS/usr/lib /lib"
            "--bind $LFS/root /root"
            "--bind $LFS/media /media"
            "--bind $LFS/sbin /sbin"
            "--bind $LFS/bin /bin"
            "--bind $LFS/usr /usr"
            "--bind $LFS/usr/lib /usr/lib"
            "--bind $LFS/var /var"
            "--bind $LFS/etc /etc"
            "--bind $LFS/home /home"
              "--bind $LFS/build_tools /build_tools"
            "--clearenv"
            "--setenv HOME /root"
            "--setenv PATH /usr/bin:/usr/sbin"
            "--setenv MAKEFLAGS -j$(nproc)"
            "--setenv OUT /tmp/out"
            "--setenv SRC /tmp/src"
            "--setenv CONFIG_SITE $LFS/usr/share/config.site"
             ];
        }}/bin/fhs ${pkgs.writeShellScript "setup" setupEnvScript};
    '';

    shellHook = ''
      echo -e "\033[31mNix Develop -> $name: Loading...\033[0m"

      if [[ "$(basename $(pwd))" != "$name" ]]; then
          mkdir -p "$name"
          cd "$name"
      fi

      eval "$prepEnvironmentPhase"
      eval "$unpackPhase"
      eval "$configurePhase"
      eval "$buildPhase"
      echo -e "\033[36mNix Develop -> $name: Loaded.\033[0m"
      echo -e "\033[36mNix Develop -> Current directory: $(pwd)\033[0m"
    '';
  };

  setupEnvScript = ''
    export PATH=/build_tools/bin:$PATH
    set -e
    cd /tmp/src

    # netifrc 0.7.14: pure shell scripts, build = sed template expansion.
    # Upstream defaults (mk/sys.mk) put LIBEXECDIR under PREFIX/libexec
    # but SYSCONFDIR under PREFIX/etc, so PREFIX=/usr alone would
    # misplace /etc/init.d; pin every relevant dir explicitly.
    # SUBDIR override drops udev_helper/udev_rules (needs pkg-config udev
    # UDEVDIR, hotplug helper not needed for boot-time static config).
    # Requires at runtime: /usr/sbin/openrc-run (OpenRC stage, shebang of
    # net.lo), ip from iproute2 stage; ifconfig module disabled via conf.d.
    make PREFIX=/usr \
         SYSCONFDIR=/etc \
         INITDIR=/etc/init.d \
         CONFDIR=/etc/conf.d \
         LIBEXECDIR=/usr/libexec/netifrc \
         SBINDIR=/usr/sbin \
         BINDIR=/usr/bin \
         SUBDIR="doc init.d net sh" \
         install

    # Per-interface services: net.eth0 is a symlink to the generic net.lo
    # script (interface name derived from argv[0] by netifrc itself).
    ln -sv net.lo /etc/init.d/net.eth0

    # Boot runlevel: only loopback. net.eth0 deliberately NOT linked:
    # LFS base has no DHCP client (no dhcpcd/udhcpc/dhclient), and netifrc
    # would default an unset config_eth0 to "dhcp" and fail at boot.
    # Enable after configuring a static address in /etc/conf.d/net:
    #   rc-update add net.eth0 boot
    mkdir -pv /etc/runlevels/boot
    ln -sv ../../../etc/init.d/net.lo /etc/runlevels/boot/net.lo

    # Default config: loopback-only (net.lo forces 127.0.0.1/8 itself),
    # static eth0 example commented out, iproute2 forced over ifconfig.
    cat > /etc/conf.d/net <<'EOF'
    # /etc/conf.d/net -- defaults shipped by the ssnetifrc stage (netifrc 0.7.14)
    # Loopback: net.lo always configures 127.0.0.1/8 when started and is
    # already linked into the boot runlevel (/etc/runlevels/boot/net.lo).
    # Ethernet: no DHCP client exists in the LFS base system, so net.eth0
    # ships unlinked. Set a static address here, then enable the service:
    #   rc-update add net.eth0 boot
    #config_eth0="192.168.1.2/24"
    #routes_eth0="default via 192.168.1.1"
    # Prefer iproute2 ("ip", ssiproute stage) over inetutils ifconfig.
    modules="!ifconfig"
    EOF

    # Sanity checks inside the FHS: service scripts parse, links resolve.
    bash -n /etc/init.d/net.lo
    test -x /etc/init.d/net.lo
    test -L /etc/init.d/net.eth0
    test -e /etc/runlevels/boot/net.lo
    test -f /etc/conf.d/net
    test -f /usr/libexec/netifrc/net/iproute2.sh
    test -f /usr/libexec/netifrc/sh/functions.sh

    set +e
    mkdir $OUT/{usr,opt,srv,tmp,boot,home,sbin,root,etc,lib,var,bin,tools,media,build_tools}
    cp -pvr /usr/* $OUT/usr
    cp -pvr /opt/* $OUT/opt
    cp -pvr /srv/* $OUT/srv
    cp -pvr /boot/* $OUT/boot
    cp -pvr /home/* $OUT/home
    cp -pvr /sbin/* $OUT/sbin
    cp -pvr /root/* $OUT/root
    cp -pvr /etc/* $OUT/etc
    cp -pvr /lib/* $OUT/lib
    cp -pvr /var/* $OUT/var
    cp -pvr /bin/* $OUT/bin
    cp -pvr /media/* $OUT/media
    cp -pvr /build_tools/* $OUT/build_tools
  '';
in
fhsEnv
