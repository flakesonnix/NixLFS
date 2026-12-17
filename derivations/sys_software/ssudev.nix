{
  pkgs,
  lfsSrcs,
  lfsHashes,
  cc2,
  lib,
}:
let
  stdenv = pkgs.stdenv;

  fhsEnv = stdenv.mkDerivation {
    name = "ss-udev-env";

    src = pkgs.fetchurl {
      url = lfsSrcs.systemd;
      sha256 = lfsHashes.systemd;
    };

    udevLfsSrc = builtins.fetchurl {
      url = lfsSrcs.udev_lfs;
      sha256 = lfsHashes.udev_lfs;
    };

    phases = [
      "prepEnvironmentPhase"
      "unpackPhase"
      "configurePhase"
      "buildPhase"
    ];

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

      cp -vp $udevLfsSrc $LFS/tmp/src/udev-lfs-20230818.tar.xz

      cp -rpv $SRC/* $LFS/tmp/src
    '';

    buildPhase = ''
      ${
        pkgs.buildFHSEnv {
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
            "--hostname lfs-bwrap-udev"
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
            "--setenv MAKEFLAGS -j$(nproc)"
            "--setenv CONFIG_SITE $LFS/usr/share/config.site"
          ];
        }
      }/bin/fhs ${pkgs.writeShellScript "setup" setupEnvScript};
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

    # LFS 12.4, 8.76: remove the unneeded render and sgx groups
    sed -e 's/GROUP="render"/GROUP="video"/' \
        -e 's/GROUP="sgx", //' \
        -i rules.d/50-udev-default.rules.in

    # Remove the udev rule requiring a full systemd installation
    sed -i '/systemd-sysctl/s/^/#/' rules.d/99-systemd.rules.in

    # Adjust the hardcoded paths to network configuration files
    sed -e '/NETWORK_DIRS/s/systemd/udev/' \
        -i src/libsystemd/sd-network/network-util.h

    mkdir -p build
    cd build

    meson setup .. \
          --prefix=/usr \
          --buildtype=release \
          -D mode=release \
          -D dev-kvm-mode=0660 \
          -D link-udev-shared=false \
          -D logind=false \
          -D vconsole=false

    export udev_helpers=$(grep "'name' :" ../src/udev/meson.build | \
                  awk '{print $3}' | tr -d ",'" | grep -v 'udevadm')

    ninja udevadm systemd-hwdb \
          $(ninja -n | grep -Eo '(src/(lib)?udev|rules.d|hwdb.d)/[^ ]*') \
          $(realpath libudev.so --relative-to .) \
          $udev_helpers

    install -vm755 -d {/usr/lib,/etc}/udev/{hwdb.d,rules.d,network}
    install -vm755 -d /usr/{lib,share}/pkgconfig
    install -vm755 udevadm                             /usr/bin/
    install -vm755 systemd-hwdb                        /usr/bin/udev-hwdb
    ln      -svfn  ../bin/udevadm                      /usr/sbin/udevd
    cp      -av    libudev.so{,*[0-9]}                 /usr/lib/
    install -vm644 ../src/libudev/libudev.h            /usr/include/
    install -vm644 src/libudev/*.pc                    /usr/lib/pkgconfig/
    install -vm644 src/udev/*.pc                       /usr/share/pkgconfig/
    install -vm644 ../src/udev/udev.conf               /etc/udev/
    install -vm644 rules.d/* ../rules.d/README         /usr/lib/udev/rules.d/
    install -vm644 $(find ../rules.d/*.rules \
                          -not -name '*power-switch*') /usr/lib/udev/rules.d/
    install -vm644 hwdb.d/*  ../hwdb.d/{*.hwdb,README} /usr/lib/udev/hwdb.d/
    install -vm755 $udev_helpers                       /usr/lib/udev
    install -vm644 ../network/99-default.link          /usr/lib/udev/network

    # Custom rules and support files from the udev-lfs tarball.
    # Deviation from the book (../../udev-lfs-20230818.tar.xz): the FHS bind
    # mounts $LFS/tmp/src at /tmp/src only, so the tarball staged by
    # configurePhase lives in the source root, i.e. ../ from build/.
    tar -xvf ../udev-lfs-20230818.tar.xz
    make -f udev-lfs-*/Makefile.lfs install

    unset udev_helpers

    # LFS 8.76.2: compile the hardware database into /etc/udev/hwdb.bin
    udev-hwdb update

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
