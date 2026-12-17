{ pkgs, lfsSrcs, lfsHashes, kconfig, cc2, lib }:
let
  stdenv = pkgs.stdenv;

  # Kernel version for the output filenames below (vmlinuz-*, System.map-*,
  # config-*, doc dir). Derived from the fetched tarball URL
  # (lfsSrcs.linux, linux-6.16.1.tar.xz for LFS 12.4) instead of a second,
  # hardcoded copy that drifts out of sync with lfs_sources.json.
  kernelVersion =
    let
      match = builtins.match ".*linux-([0-9]+\\.[0-9]+\\.[0-9]+)\\.tar\\..*" lfsSrcs.linux;
    in
    if match == null then
      throw "linuxkernel.nix: cannot parse kernel version from lfsSrcs.linux URL: ${lfsSrcs.linux}"
    else
      builtins.head match;

  # kernelConfig = pkgs.writeTextFile {
  #   name = "kernel-config";
  #   text = kconfig;
  # };

  fhsEnv = stdenv.mkDerivation {
    name = "linux-kernel-env";

    nativeBuildInputs = with pkgs; [
      xz
      gnutar
    ];

    src = pkgs.fetchurl {
      url = lfsSrcs.linux;
      sha256 = lfsHashes.linux;
    };

    configSrc = kconfig;

    phases = [ "prepEnvironmentPhase" "unpackPhase" "configurePhase" "buildPhase" ];

    buildInputs = [ cc2 ];

    passAsFile = [ "kconfig" ];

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

      # echo setup_config
      # Output directory
      mkdir $out
      # src folder
      mkdir -pv $LFS/tmp/src

      cp -rpv $SRC/.* $LFS/tmp/src
      cp -rpv $SRC/* $LFS/tmp/src

      cp $configSrc/kconfig/.config $LFS/build_tools/.imported_kconfig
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
            "--hostname lfs-bwrap-linux"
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
            "--setenv LC_ALL POSIX"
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
      # eval "$configurePhase"
      # eval "$buildPhase"
      echo -e "\033[36mNix Develop -> $name: Loaded.\033[0m"
      echo -e "\033[36mNix Develop -> Current directory: $(pwd)\033[0m"

    '';
  };

  setupEnvScript = ''
        export PATH=/build_tools/bin:$PATH
        set -e
        cd /tmp/src

        make mrproper

        cp /build_tools/.imported_kconfig ./.config

        make olddefconfig

        # Fail loudly instead of building an unbootable kernel if
        # olddefconfig dropped a required option during the
        # 6.10 -> 6.16 config migration (e.g. QEMU root=/dev/vda*).
        for opt in CONFIG_DEVTMPFS=y CONFIG_DEVTMPFS_MOUNT=y CONFIG_VIRTIO_BLK=y CONFIG_VIRTIO_NET=y CONFIG_VIRTIO_PCI=y CONFIG_EXT4_FS=y CONFIG_SERIAL_8250_CONSOLE=y CONFIG_TMPFS=y CONFIG_SYSFS=y CONFIG_PROC_FS=y; do
          grep -qx "$opt" .config
        done

        make -j$(nproc)

        make modules_install

        mkdir /boot

        cp -iv arch/x86/boot/bzImage /boot/vmlinuz-${kernelVersion}-lfs-12.4

        cp -iv System.map /boot/System.map-${kernelVersion}

        cp -iv .config /boot/config-${kernelVersion}

        cp -r Documentation -T /usr/share/doc/linux-${kernelVersion}

        # Firmware: CONFIG_FW_LOADER=y with empty CONFIG_EXTRA_FIRMWARE and
        # no separate linux-firmware install, as in the LFS book. The QEMU
        # test system (virtio-blk/net, ext4, 8250 console) needs no blobs.

        install -v -m755 -d /etc/modprobe.d

        cat > /etc/modprobe.d/usb.conf << "EOF"
    # Begin /etc/modprobe.d/usb.conf
    install ohci_hcd /sbin/modprobe ehci_hcd ; /sbin/modprobe -i ohci_hcd ; true
    install uhci_hcd /sbin/modprobe ehci_hcd ; /sbin/modprobe -i uhci_hcd ; true
    # End /etc/modprobe.d/usb.conf
    EOF

        set +e
        mkdir $OUT/{usr,opt,srv,tmp,boot,home,sbin,root,etc,lib,var,bin,media,dev,sys,proc,run}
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

        # cp may dereference the /sbin/init symlink; restore OpenRC PID 1
        ln -sfn ../usr/sbin/openrc-init $OUT/sbin/init
  '';
in
fhsEnv
