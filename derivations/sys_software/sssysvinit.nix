# Sysvinit tools only (LFS 12.4, Kap. 8.82 "SysVinit-3.14"), NOT PID 1.
# Applies sysvinit-3.14-consolidated-1.patch (removes wall, last, lastb,
# mesg, logsave, mountpoint, sulogin, utmpdump -- superseded by other
# packages), then book commands `make` + `make install`.
# PID 1 decision: book install puts the Sysvinit init binary at
# /sbin/init and a symlink /sbin/telinit -> init. Both are removed in the
# setup script (and defensively from $OUT) so this stage never ships a
# Sysvinit PID 1. ssopenrc (Agent 5) later provides the real
# /sbin/init -> openrc-init. telinit is removed with it: it is only that
# symlink and speaks the Sysvinit /run/initctl protocol, which OpenRC's
# PID 1 does not implement -- a dangling/misleading link must not ship;
# if a telinit compat link is wanted, ssopenrc must provide its own.
# The consolidated patch already disables creating the /run/initctl fifo
# at install time; it is removed here too if present. Kept as tools:
# halt, poweroff/reboot (-> halt), shutdown, runlevel, killall5,
# bootlogd, fstab-decode. /var/run/utmp/logging is sys_conf's job
# (Agent 7), not this derivation's. Flake wiring (Agent 10) binds the
# returned derivation as ssSysvinitStage.
{ pkgs, lfsSrcs, lfsHashes, cc2, lib }:
let
  stdenv = pkgs.stdenv;

  fhsEnv = stdenv.mkDerivation {
    name = "ss-sysvinit-env";

    src = pkgs.fetchurl {
      url = lfsSrcs.sysvinit;
      sha256 = lfsHashes.sysvinit;
    };

    patchSrc = builtins.fetchurl {
      url = lfsSrcs.sysvinit_patch;
      sha256 = lfsHashes.sysvinit_patch;
    };

    phases = [ "prepEnvironmentPhase" "unpackPhase" "patchPhase" "configurePhase" "buildPhase" ];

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

    patchPhase = ''
      cp $patchSrc sysvinit-3.14-consolidated-1.patch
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
            "--hostname lfs-bwrap-sysvinit"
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

    # Book: patch -Np1 -i ../sysvinit-3.14-consolidated-1.patch
    # (patch file sits inside /tmp/src here instead of in ../)
    patch -Np1 -i ./sysvinit-3.14-consolidated-1.patch

    make

    # This package does not come with a test suite.

    make install

    # OpenRC owns PID 1 (see header comment): remove Sysvinit's init
    # binary and its telinit symlink. /usr/sbin is not used by the
    # upstream Makefile (base_sbindir=/sbin); listed defensively.
    rm -fv /sbin/init /sbin/telinit /usr/sbin/init /usr/sbin/telinit

    # Sysvinit IPC fifo; consolidated patch already disables creating
    # it during install, remove it if it nevertheless appeared.
    rm -fv /run/initctl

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

    # Defensive: no Sysvinit PID1/telinit/initctl must reach $OUT,
    # even if an upstream Makefile changes install locations.
    rm -fv $OUT/sbin/init $OUT/sbin/telinit $OUT/usr/sbin/init $OUT/usr/sbin/telinit $OUT/run/initctl
  '';
in
fhsEnv
