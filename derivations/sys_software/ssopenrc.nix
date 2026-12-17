# OpenRC 0.64.4 (meson build, https://github.com/OpenRC/openrc,
# tag 0.64.4 = latest release tag) as PID 1, headless of PAM:
# -Dpam=false is explicit (LFS has no PAM). Meson since 0.44,
# requires meson >= 0.62 (cc2: meson 1.8.3 + ninja 1.13.1).
# Only hard build dep on Linux is libcap >= 2.33 (in cc2 chain);
# upstream 0.44+ dropped ncurses/termcap (ANSI codes), no C++
# needed. -Dnewnet=false: networking comes from ssnetifrc.
# -Dsysvinit=false: no OpenRC halt/poweroff/shutdown wrappers and
# no meson /usr/sbin/init link, sssysvinit's tools stay sole
# providers in /sbin. The PID 1 link is created manually below:
# /sbin/init -> ../usr/sbin/openrc-init (+ /usr/sbin/init ->
# openrc-init), re-asserted in $OUT after the cp loop because
# `cp -pvr` dereferences symlinks given on the command line.
# Init/runlevel layout follows upstream OpenRC: runlevel dirs
# are WITHOUT a .d suffix (sysinit, boot, default, shutdown,
# nonetwork) - OpenRC only ever looks up those names. Upstream
# meson runlevel links are replaced by the curated sets below
# (only known upstream service names are removed, so links from
# other stages e.g. net.* are preserved regardless of order).
# ss is wired as ssOpenrcStage before ssNetifrcStage (flake).
{ pkgs, lfsSrcs, lfsHashes, cc2, lib }:
let
  stdenv = pkgs.stdenv;

  fhsEnv = stdenv.mkDerivation {
    name = "ss-openrc-env";

    src = pkgs.fetchurl {
      url = lfsSrcs.openrc;
      sha256 = lfsHashes.openrc;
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
            "--hostname lfs-bwrap-openrc"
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

    # Probe-verified against the 0.64.4 tarball (host meson build):
    # installs /usr/sbin/{openrc,openrc-init,openrc-run,
    # openrc-shutdown,rc-service,rc-update,start-stop-daemon,
    # supervise-daemon}, /usr/lib/lib{rc,einfo}.so,
    # /usr/libexec/rc/{bin,sbin,sh}, /etc/{init.d,conf.d,runlevels},
    # /etc/rc.conf. Absolute --sysconfdir=/etc is required, the
    # meson default would put init.d under /usr/etc.
    mkdir build
    cd build
    meson setup .. \
          --prefix=/usr \
          --bindir=/usr/bin \
          --sbindir=/usr/sbin \
          --libdir=/usr/lib \
          --libexecdir=/usr/libexec \
          --sysconfdir=/etc \
          --buildtype=release \
          -Dpam=false \
          -Dselinux=disabled \
          -Daudit=disabled \
          -Dnewnet=false \
          -Dsysvinit=false \
          -Dpkgconfig=true

    ninja
    ninja install
    cd /tmp/src

    # Upstream agetty.in hardcodes command=/sbin/agetty, assuming
    # merged-usr (/sbin -> usr/sbin). NixLFS keeps a real /sbin
    # directory and ssutillinux installs agetty to /usr/sbin.
    sed -i 's|^command=/sbin/agetty|command=/usr/sbin/agetty|' /etc/init.d/agetty
    grep -q '^command=/usr/sbin/agetty' /etc/init.d/agetty

    # seedrng, swclock and rc-abort are installed to
    # /usr/libexec/rc/sbin, but functions.sh only prepends
    # rc/bin to the service PATH, while seedrng.in, swclock.in
    # and fsck.in call them by bare name. Link them into rc/bin.
    ln -sv ../sbin/seedrng /usr/libexec/rc/bin/seedrng
    ln -sv ../sbin/swclock /usr/libexec/rc/bin/swclock
    ln -sv ../sbin/rc-abort /usr/libexec/rc/bin/rc-abort

    # PID 1: /sbin/init on the target system (see header comment).
    mkdir -p /sbin
    ln -sfv ../usr/sbin/openrc-init /sbin/init
    ln -sfv openrc-init /usr/sbin/init

    # Self-written udevd service (upstream ships none). Paths
    # follow ssudev (Agent 4): udevd=/usr/sbin/udevd (symlink to
    # ../bin/udevadm), udevadm=/usr/bin/udevadm. The
    # /usr/lib/udev/udevd fallback only applies if ssudev ever
    # moves the binary there. No --daemon arg is passed:
    # systemd-udevd detaches itself only with -d/--daemon, so
    # start-stop-daemon --background owns the pidfile pid.
    cat > /etc/init.d/udevd <<'EOF'
    #!/usr/sbin/openrc-run
    # udevd service for NixLFS (self-written, no upstream equivalent in
    # OpenRC 0.64.4 init.d). Binary paths follow the ssudev stage
    # (Agent 4): udevadm=/usr/bin/udevadm, udevd=/usr/sbin/udevd
    # (symlink to ../bin/udevadm), helpers in /usr/lib/udev.
    # Fallback /usr/lib/udev/udevd is kept in case ssudev changes layout.

    description="Start udevd and populate /dev"

    if [ -x /usr/sbin/udevd ]; then
    	udevd_bin=/usr/sbin/udevd
    elif [ -x /usr/lib/udev/udevd ]; then
    	udevd_bin=/usr/lib/udev/udevd
    else
    	udevd_bin=/usr/sbin/udevd
    fi
    udevadm_bin=/usr/bin/udevadm
    pidfile=/run/udevd.pid

    depend()
    {
    	need devfs
    	after sysfs procfs
    	before modules localmount
    	provide dev hotplugging
    	keyword -docker -podman -lxc -openvz -prefix -systemd-nspawn -vserver -wsl
    }

    start()
    {
    	local rc=0

    	if [ ! -x $udevd_bin ]; then
    		eerror "udevd binary not found: $udevd_bin (ssudev stage)"
    		return 1
    	fi

    	ebegin "Starting udevd"
    	# No --daemon argument on purpose: systemd-udevd only detaches
    	# itself with -d/--daemon, so start-stop-daemon --background
    	# owns the pid written by --make-pidfile.
    	start-stop-daemon --start --quiet --background --make-pidfile \
    		--pidfile $pidfile --exec $udevd_bin -- $udevd_opts
    	rc=$?
    	eend $rc "Failed to start udevd"
    	[ $rc -ne 0 ] && return $rc

    	if [ -x $udevadm_bin ]; then
    		ebegin "Triggering udev events"
    		$udevadm_bin trigger
    		rc=$?
    		eend $rc

    		ebegin "Waiting for udev events to complete"
    		$udevadm_bin settle
    		rc=$?
    		eend $rc
    	fi
    	return $rc
    }

    stop()
    {
    	local rc=0

    	ebegin "Stopping udevd"
    	if [ -f $pidfile ]; then
    		start-stop-daemon --stop --quiet --pidfile $pidfile \
    			--retry TERM/5/KILL/5
    		rc=$?
    	fi
    	eend $rc
    	rm -f $pidfile
    	return $rc
    }
    EOF
    chmod 755 /etc/init.d/udevd

    cat > /etc/conf.d/udevd <<'EOF'
    # /etc/conf.d/udevd -- defaults shipped by the ssopenrc stage.
    # Extra arguments for udevd, e.g. --debug for foreground logging.
    #udevd_opts=""
    EOF

    # Self-written swapoff shutdown service. Upstream has no
    # shutdown service for swap (swap.stop() does swapoff -a when
    # the boot runlevel is torn down); this makes it explicit
    # between killprocs and mount-ro. Running swapoff -a twice
    # (swap.stop + here) is harmless.
    cat > /etc/init.d/swapoff <<'EOF'
    #!/usr/sbin/openrc-run
    # swapoff service for the shutdown runlevel (self-written).
    # Upstream OpenRC 0.64.4 has no shutdown service for swap: the
    # "swap" boot service only swapoff -a in its stop(). This service
    # makes swapoff explicit in the shutdown sequence, between
    # killprocs and mount-ro. Executing swapoff -a twice (once via
    # swap.stop, once here) is harmless.

    description="Deactivate swap devices"

    depend()
    {
    	after killprocs
    	before mount-ro
    	keyword -docker -podman -lxc -openvz -prefix -systemd-nspawn -vserver -wsl
    }

    start()
    {
    	ebegin "Deactivating swap devices"
    	swapoff -a >/dev/null
    	eend 0
    	return 0
    }
    EOF
    chmod 755 /etc/init.d/swapoff

    # agetty instances, per upstream agetty-guide.md: symlink the
    # service and copy its conf.d file per port.
    ln -sv agetty /etc/init.d/agetty.tty1
    ln -sv agetty /etc/init.d/agetty.console
    cp -v /etc/conf.d/agetty /etc/conf.d/agetty.tty1
    cp -v /etc/conf.d/agetty /etc/conf.d/agetty.console

    # /etc/rc.conf baseline. This overwrites the upstream
    # all-commented file with minimal sane defaults. sys_conf
    # (Agent 7, wired after this stage) only appends rc_logger /
    # unicode when absent (grep '^rc_logger='), so both keys are
    # present here already, with sys_conf's intended values.
    # Everything LFS-specific (hostname, keymaps, fstab) and all
    # per-service settings (/etc/conf.d/*) stay with sys_conf.
    cat > /etc/rc.conf <<'EOF'
    # /etc/rc.conf -- OpenRC baseline shipped by ssopenrc (OpenRC 0.64.4).
    # sys_conf appends missing keys and owns LFS-specific settings;
    # per-service settings belong in /etc/conf.d/<service>.
    rc_depend_strict="NO"
    rc_logger="YES"
    rc_parallel="NO"
    rc_interactive="YES"
    unicode="YES"
    rc_tty_number=12
    rc_default_runlevel="default"
    rc_cgroup_mode="unified"
    EOF

    # Runtime directories OpenRC expects to exist or creates via
    # checkpath; create them here so empty dirs reach $OUT.
    mkdir -p /etc/rc.conf.d /usr/lib/rc/plugins /usr/libexec/rc/init.d /var/cache/rc

    # Runlevels. Real dir names have no .d suffix (see header).
    # Step 1: remove every link upstream meson created for
    # known services, in all runlevels. Unknown links (net.*
    # from ssnetifrc, wired after this stage) are preserved.
    mkdir -p /etc/runlevels/sysinit /etc/runlevels/boot \
             /etc/runlevels/default /etc/runlevels/shutdown \
             /etc/runlevels/nonetwork
    for svc in cgroups devfs dmesg sysfs binfmt bootmisc fsck hostname \
               hwclock keymaps localmount loopback modules mtab procfs \
               root save-keymaps save-termencoding seedrng swap sysctl \
               termencoding local netmount killprocs mount-ro savecache; do
      rm -f /etc/runlevels/sysinit/$svc /etc/runlevels/boot/$svc \
            /etc/runlevels/default/$svc /etc/runlevels/shutdown/$svc \
            /etc/runlevels/nonetwork/$svc
    done

    # Step 2: curated sets. sysinit = upstream (cgroups, devfs,
    # dmesg, sysfs) + procfs/udevd early, modules/sysctl/hostname
    # moved up from boot (their depend() only needs clock/modules
    # soft-ordering, which the stacked levels still honour).
    for svc in devfs sysfs procfs udevd modules sysctl hostname cgroups dmesg; do
      ln -svfn /etc/init.d/$svc /etc/runlevels/sysinit/$svc
    done

    # boot = upstream boot set minus the three moved to sysinit
    # and minus loopback: loopback would duplicate ssnetifrc's
    # net.lo (127.0.0.1/8 add would fail on the second attempt).
    # net.lo/net.eth0 links are deliberately NOT created here:
    # they come from the ssnetifrc stage (Agent 6), wired after
    # this stage, which links net.lo into its boot runlevel.
    for svc in fsck root localmount swap bootmisc hwclock termencoding \
               keymaps seedrng mtab binfmt save-keymaps save-termencoding; do
      ln -svfn /etc/init.d/$svc /etc/runlevels/boot/$svc
    done

    for svc in agetty.tty1 agetty.console local; do
      ln -svfn /etc/init.d/$svc /etc/runlevels/default/$svc
    done

    # shutdown: upstream killprocs (= killall via OpenRC kill_all)
    # and mount-ro (= umount-ro, remounts everything read-only)
    # cover those steps, savecache persists the deptree cache.
    # swapoff is the only self-written shutdown service (above);
    # linking the boot "swap" service here instead would re-run
    # its start() (swapon -a) at shutdown, which is wrong.
    for svc in killprocs swapoff mount-ro savecache; do
      ln -svfn /etc/init.d/$svc /etc/runlevels/shutdown/$svc
    done
    ln -svfn /etc/init.d/local /etc/runlevels/nonetwork/local

    # Sanity checks inside the FHS: scripts parse, links resolve,
    # no PAM module was built (-Dpam=false).
    bash -n /etc/init.d/udevd
    bash -n /etc/init.d/swapoff
    bash -n /etc/init.d/agetty
    bash -n /etc/rc.conf
    test -x /usr/sbin/openrc-init
    test -x /usr/sbin/openrc-run
    test -x /etc/init.d/udevd
    test -x /etc/init.d/swapoff
    test -L /etc/init.d/agetty.tty1
    test -L /etc/init.d/agetty.console
    test -L /etc/runlevels/sysinit/udevd
    test -L /etc/runlevels/default/agetty.tty1
    test -L /etc/runlevels/default/agetty.console
    test -L /etc/runlevels/shutdown/swapoff
    test -L /sbin/init
    test ! -e /usr/lib/security/pam_openrc.so
    grep -q '^command=/usr/sbin/agetty' /etc/init.d/agetty
    grep -q '^rc_logger=' /etc/rc.conf
    grep -q '^unicode=' /etc/rc.conf
    for link in /etc/runlevels/sysinit/* /etc/runlevels/boot/* \
                /etc/runlevels/default/* /etc/runlevels/shutdown/* \
                /etc/runlevels/nonetwork/*; do
      test -e $link
    done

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

    # Re-assert the PID 1 symlinks in $OUT (see header): the
    # cp -pvr above may have dereferenced /sbin/init and
    # /usr/sbin/init into plain file copies.
    rm -f $OUT/sbin/init $OUT/usr/sbin/init
    mkdir -p $OUT/sbin $OUT/usr/sbin
    ln -sv ../usr/sbin/openrc-init $OUT/sbin/init
    ln -sv openrc-init $OUT/usr/sbin/init
  '';
in
fhsEnv
