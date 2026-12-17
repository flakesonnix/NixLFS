# AUDIT — NixLFS-Derivationen gegen LFS 12.4 (sysvinit-Buch) + OpenRC-Ziel

Stand: 2026-12-17, ca. 16:31–16:40 CET. Arbeitskopie `/tmp/opencode/NixLFS-openrc`, Branch `openrc`.
Nur gelesen + dieser Bericht, keine Derivation editiert.

## Snapshot / Quellenlage (wichtig)

- Buch-Referenz: LFS 12.4 **sysvinit**-Variante (`https://www.linuxfromscratch.org/lfs/view/12.4/`, Tarball
  `LFS-BOOK-12.4.tar.xz` aus `…/lfs/downloads/12.4/`, `wget-list-sysv`, `md5sums`). Kapitel 5 (Cross-Toolchain),
  6 (Temp-Tools), 7 (Chroot-Temp-Tools = `fhs/`-Äquivalent), 8 (Basic System Software) verglichen.
  Wo nötig Gegenprobe in der **systemd**-Variante (`12.4-systemd`), um Fork-Kopien aus dem falschen Buch zu erkennen.
- `lfs_sources.json` wurde **während des Audits von Agent 2 umgestellt** (ca. 16:31). Erster Lesestand:
  u. a. glibc 2.43, Python 3.14.3, Meson 1.10.1, Binutils 2.46, Grub 2.14, Vim 9.2, Linux 6.18.10.
  **Verwendeter (zweiter) Stand danach:** exakt die offizielle 12.4-Liste (glibc 2.42, Python 3.13.7,
  Meson 1.8.3, Ninja 1.13.1, Binutils 2.45, Coreutils 9.7, Grub 2.12, Vim 9.1.1629, Linux 6.16.1,
  Util-linux 2.41.1, Shadow 4.18.0, OpenSSL 3.5.2, Setuptools 80.9.0, Wheel 0.46.1, Packaging 25.0 …,
  md5 von `lfs_sources.json` beim Lesen `a21ab4d3d8bc2e45d2b560ab8bf54f91`). Alle Versionsangaben im Fork
  unten = dieser Stand. Das erklärt mehrere „Hardcoded-Old-Version“-Befunde in den Derivationen:
  die Quellen sind jetzt 12.4, viele Doc-/Pfad-Strings in den `.nix`-Dateien sind noch vom vorherigen Stand.
- Parallel wurden außerdem `flake.nix`, `derivations/sys_conf/{sys_conf,linuxkernel}.nix`, `kconfig/.config`
  sowie neu `derivations/sys_software/{ssudev,sssysvinit,ssopenrc,ssnetifrc}.nix` von anderen Agents geändert/angelegt.
  `sys_conf/` liegt außerhalb meines Scopes (4 Verzeichnisse); Globs unten = Stand beim Lesen.
  `ssopenrc.nix` existierte zunächst nicht (Flake referenzierte sie bereits), tauchte um 16:38 auf.
- Scope: `derivations/cross_toolchain/` (5), `derivations/temp_tools/` (17), `derivations/fhs/` (8),
  `derivations/sys_software/` (87) = 117 Dateien, **ohne** `sssystemd.nix` und `ssdbus.nix` (fliegen raus) ⇒ **115 auditiert**.
  Beide Ausgeschlossenen sind im Tree noch vorhanden, in `flake.nix` beim Lesen aber nicht mehr importiert (gut).
- Methodik: pro Paket Buch-Installationsabschnitt (configure-/meson-Flags, Patches, Seds, Testen) vs. `setupEnvScript`/
  `configurePhase` der Derivation. „OK“ heißt: funktionale Flags/Patches/Seds = Buch. Reine `--docdir=`-Versionsstrings
  ohne Build-Wirkung sind als Kosmetik vermerkt, aber nicht als FLAG-DRIFT gezählt. Ausgelassene Test-Suites
  (Fork-Policy, z. B. auskommentiertes `make check`) sind nicht als Drift gezählt, außer wo das Buch die Suite
  wegen eines Seds/Patches verlangt (GCC-Plugin-Sed, Texinfo-Perl-Sed).
- Zusätzlich: in Tarballen verifiziert (binutils-2.45: `ltmain.sh`-Zeile 6031, kein `gold/`-Tree mehr;
  tcl-8.6.16: Bundles `tdbc1.1.10` / `itcl4.3.2`; kmod-34.2: `configure` existiert noch parallel zu Meson).

## MUSS vor Buildstart gefixt werden

### A. Build-Brecher (wird beim Bauen fehlschlagen)

1. **`derivations/sys_software/ssprocps.nix:117,119`** — SYSTEMD-DEP. `--with-systemd` + `make src_w_LDADD='$(LDADD) -lsystemd'`
   (aus dem systemd-Buch kopiert; dort steht Procps erst nach Systemd). Ohne `sssystemd`/`libsystemd` ⇒ Configure-/Linkfehler.
   Fix: beide entfernen, Buch-sysvinit: `--enable-watch8bit` ergänzen (s. u. §procps-ng), `--docdir=…/procps-ng-4.0.5`.
2. **`derivations/sys_software/sspython.nix:130-134`** — VERSION-SENSIBEL. Doc-Strings hart auf Python 3.14.3
   (`python-3.14.3-docs-html/*`, `/usr/share/doc/python-3.14.3/html`). Quelle ist jetzt 3.13.7 ⇒ `cp` schlägt unter `set -e` fehl.
   Fix: `3.14.3` → `3.13.7` (beide Stellen), ideal Buch-Form `tar --strip-components=1 -C /usr/share/doc/python-3.13.7/html -xvf …`.
3. **`derivations/sys_software/sstcl.nix:138-146,163-164`** — FLAG-DRIFT. Seds auf `pkgs/tdbc1.1.7/…` und `pkgs/itcl4.2.4/…`;
   Tcl 8.6.16 bündelt `tdbc1.1.10` und `itcl4.3.2` (im Tarball verifiziert) ⇒ `sed -i` auf nicht-existenter Datei, `set -e` ⇒ Abbruch.
   Fix: Versionen auf `tdbc1.1.10` / `itcl4.3.2` (Buch 8.16-Schreibweise), Doc-Dir `tcl-8.6.16`.
4. **`derivations/sys_software/ssperl.nix:128-133` + `derivations/fhs/fhsperl.nix:135-140`** — FLAG-DRIFT/VERSION-SENSIBEL.
   Alle `privlib/archlib/sitelib/sitearch/vendorlib/vendorarch` = `/usr/lib/perl5/5.40/…`, Quelle ist Perl 5.42.0.
   Modules landen im falschen Tree; Buch (Kap. 7 + 8.43): durchgehend `5.42`. Fix: `5.40` → `5.42` (12 Stellen).
5. **`derivations/sys_software/ssglibc.nix:138,142,195,200-203`** — SYSTEMD-DEP + FLAG-DRIFT, mehrere Fehler in einer Datei:
   - `echo "rootsbindir=/usr/sbin" > configparams` — Tippfehler, Buch/Cross-Glibc: **`configparms`** (ohne „a“). Datei wird ignoriert.
   - `--enable-kernel=4.19` statt Buch `--enable-kernel=5.4` (s. auch Cross-Glibc).
   - `/etc/nsswitch.conf` systemd-Fassung (`files systemd`, `hosts: mymachines resolve …`) statt sysvinit-Buch
     (`passwd/group/shadow: files`, `hosts: files dns`, Rest `files`). Ohne `libnss_systemd` ⇒ NSS-Fehler zur Laufzeit.
   - Locale-Tippfehler: `localedef … zh_TW.UTF-8i` (Zeile 195) statt `zh_TW.UTF-8` ⇒ möglicher Abbruch in der Locale-Schleife.
   - Fehlender Buch-Sed zu `stdlib/abort.c` (Valgrind-Fix, s. Tabelle) — kein Build-Brecher, aber Buch-Abweichung.
6. **`derivations/temp_tools/binutils2.nix:41`** — FLAG-DRIFT/VERSION-SENSIBEL. `sed '6009s/$add_dir//'` stammt aus
   Binutils ≤2.44. Im 2.45-`ltmain.sh` ist die Buch-Zeile **6031** (`add_dir="$add_dir -L$inst_prefix_dir$libdir"`, im Tarball verifiziert),
   Zeile 6009 enthält kein `$add_dir` ⇒ Sed ist ein stiller No-Op, Host-Lib-Pfad-Workaround greift nicht.
   Fix: `6009` → `6031`.
7. **Fehlende Derivation `packaging`** — Buch 8.53 (Packaging 25.0, Quelle existiert in `lfs_sources.json`, keine
   `sspackaging.nix`, kein Flake-Stage). Fork-Kette ist `flit-core → wheel → setuptools → ninja → meson`;
   Setuptools 80.9.0 / Meson 1.8.3 (`--no-build-isolation`) brauchen `packaging` zur Build-Zeit.
   Fix: neuen Stage zwischen Wheel und Setuptools (Buch-Reihenfolge Flit-Core → Packaging → Wheel → Setuptools → Ninja → Meson),
   `pip3 wheel …` + `pip3 install --no-index --find-links dist packaging`.

### B. SYSTEMD-DEP (falsches Buch kopiert / systemd-Annahmen)

8. **`derivations/sys_software/ssutillinux.nix:113-128`** — SYSTEMD-DEP. Es fehlen die sysvinit-Flags
   `--without-systemd --without-systemdsystemunitdir` (systemd-Buch lässt sie weg, weil dort libsystemd vorhanden ist).
   Fix: beide Flags vor `ADJTIME_PATH=…` einfügen. (Analog defensiv auch in `derivations/fhs/fhsutillinux.nix` —
   Kap. 7 hat sie nicht, dort ist es optional.) Docdir `util-linux-2.41.3` → `2.41.1` (Kosmetik).
9. **`derivations/sys_software/ssmandb.nix:113-120`** — SYSTEMD-DEP (klein). Es fehlen die sysvinit-Flags
   `--with-systemdtmpfilesdir= --with-systemdsystemunitdir=` (leer). Ohne sie installiert Man-DB ggf. systemd-Tmpfiles/Units.
   Fix: beide (leeren) Flags ergänzen; Rest entspricht dem Buch.
10. **`derivations/fhs/fhsbuild.nix:145-154,176,180-188`** — SYSTEMD-DEP. `/etc/passwd`+`/etc/group` enthalten die
    systemd-Buch-Konten (`systemd-journal{,-gateway,-remote,-upload}`, `systemd-network`, `systemd-resolve`,
    `systemd-timesync`, `systemd-coredump`, `systemd-oom`, Gruppe `systemd-journal`).
    Sysvinit-Buch Kap. 7.6: nur `root, bin, daemon, messagebus, uuidd, nobody` (Gruppen analog).
    Fix: alle `systemd-*`-Zeilen streichen (UID-Lücken sind unkritisch). `messagebus` darf bleiben (so steht es auch im sysvinit-Buch).

### C. FLAG-DRIFT (Buch-Abweichung, vor Buildstart angleichen)

11. **`derivations/cross_toolchain/gcc.nix:100`** — `--with-glibc-version=2.39` statt Buch `=2.42` (Ziel-Glibc).
    Fix: `2.42`. Sonst deckungsgleich mit Kap. 5.3 (inkl. GMP/MPFR/MPC-Entpacken, `t-linux64`-Sed).
12. **`derivations/cross_toolchain/glibc.nix:60`** — `--enable-kernel=4.19` statt Buch `5.4` (wie Nr. 5).
    Fix: `5.4`. (Zusatz `--with-headers=$LFS/usr/include` ist unkritisch/beabsichtigt, `configparms` hier korrekt geschrieben.)
13. **`derivations/cross_toolchain/libstdcpp.nix:51`** — `--enable-multilib` statt Buch `--disable-multilib`
    (Kap. 5.6; sonst überall `--disable-multilib`). Fix: `disable`. Include-Pfad `…/c++/15.2.0` ist korrekt (GCC 15.2).
14. **`derivations/sys_software/sscoreutils.nix:120-128`** — nur EIN Patch (`coreutils_patch` = i18n) statt Buch-ZWEI:
    `coreutils-9.7-upstream_fix-1.patch` **und** `coreutils-9.7-i18n-1.patch` (beide Keys existieren jetzt in
    `lfs_sources.json`: `coreutils_upstream_patch`, `coreutils_patch`). Außerdem fehlt `automake -af` nach `autoreconf -fv`
    (Buch; Fork hat `autoreconf -fiv` — ohne `-i` geht das laut Buch nicht). Der zusätzliche `split.c`-Sed steht **nicht**
    im 12.4-Buch — gegen gepatchte 9.7-Quelle verifizieren oder streichen.
    Fix: zweiten Patch fetchen+anwenden, `autoreconf -fv && automake -af`, Split-Sed prüfen.
15. **`derivations/sys_software/sskmod.nix:114-120`** — FLAG-DRIFT. Autotools-Flags
    (`--with-openssl --with-xz --with-zstd --with-zlib --disable-manpages`) statt Buch-Meson
    (`meson setup --prefix=/usr .. --buildtype=release -D manpages=false`, Kap. 8.58, in beiden Buch-Varianten so).
    Hinweis: `configure` existiert im 34.2-Tarball noch (verifiziert) und kennt diese Optionen — kein harter Brecher,
    aber nicht das Buch-Verfahren und Meson ist im Fork-Chain-Graphen erst **nach** Kmod dran (Kette: …→Kmod→Libelf→Python→…→Meson).
    Fix (sauber): Kmod hinter Meson/Ninja umordnen (Buch-Reihenfolge 8.57→8.58) und auf Meson umstellen
    (Kompressionslibs werden per Meson-Autodetect gefunden: OpenSSL/Xz/Zstd/Zlib sind vorher da). Autotools-Variante nur als Notlösung behalten.
16. **`derivations/sys_software/sslibxcrypt.nix:113-124`** — FLAG-DRIFT. Zweiter Buch-Durchlauf fehlt:
    `make distclean`, Re-Configure mit `--enable-obsolete-api=glibc` (statt `no`), `cp -av --remove-destination .libs/libcrypt.so.1* /usr/lib`.
    Fix: zweiten Durchlauf ergänzen.
17. **`derivations/sys_software/ssinetutils.nix:111-123`** — FLAG-DRIFT. Buch-Sed
    `sed -i 's/def HAVE_TERMCAP_TGETENT/ 1/' telnet/telnet.c` (für GCC ≥14.1) fehlt. Mit GCC 15.2 riskant.
    Fix: Sed vor Configure einfügen. Rest (inkl. `mv /usr/{,s}bin/ifconfig`) = Buch.
18. **`derivations/sys_software/ssgmp.nix:111-116`** — FLAG-DRIFT. Buch-Sed
    `sed -i '/long long t1;/,+1s/()/(...)/' configure` (vor Configure) fehlt. Fix: ergänzen.
19. **`derivations/sys_software/sstexinfo.nix:111-112`** — FLAG-DRIFT. Buch-Sed für Perl 5.42
    `sed 's/! $output_file eq/$output_file ne/' -i tp/Texinfo/Convert/*.pm` fehlt (Fork baut mit Perl 5.42, `make check` wird gefahren).
    Fix: Sed vor Configure einfügen. (Temp-Stage `fhstexinfo` braucht ihn laut Kap. 7 nicht.)
20. **`derivations/sys_software/sspython.nix:121-124`** — FLAG-DRIFT. `--without-static-libpython` fehlt (Buch 8.51);
    sonst `--enable-shared --with-system-expat --enable-optimizations` korrekt.
    Fix: Flag ergänzen. **Kein** OpenSSL-Patch nötig (Buch 12.4 hat keinen; OpenSSL 3.5.2 wird vorher gebaut).
21. **`derivations/sys_software/ssgcc.nix:124-132`** — FLAG-DRIFT (klein). `--enable-host-pie` fehlt (Buch 8.29).
    Der Buch-Test-Sed (`plugin.exp`/cpython) ist wirkungslos, weil der Fork die GCC-Testsuite nicht fährt — optional.
    Fix: `--enable-host-pie` ergänzen.
22. **`derivations/sys_software/ssbinutils.nix:116-125`** — FLAG-DRIFT (klein). `--enable-gold` ist in Binutils 2.45
    überflüssig (Gold-Tree entfernt, Option wird noch akzeptiert, im Tarball verifiziert), dafür fehlt `--enable-new-dtags` (Buch).
    Fix: `gold` streichen, `new-dtags` ergänzen.
23. **`derivations/sys_software/ssexpect.nix:126-130`** — FLAG-DRIFT (klein). `--disable-rpath` fehlt (Buch 8.17). Fix: ergänzen.
24. **`derivations/sys_software/ssreadline.nix:112-113`** — FLAG-DRIFT (klein). Dritter Buch-Sed
    `sed -i 's/-Wl,-rpath,[^ ]*//' support/shobj-conf` fehlt. Fix: ergänzen. (Docdir `readline-8.2.13`→`8.3` kosmetisch.)
25. **`derivations/sys_software/ssncurses.nix:112-120`** — FLAG-DRIFT (klein). Extra `--enable-widec` (Buch 8.30 hat es
    an dieser Stelle nicht; unkritisch), dafür fehlt der zweite ABI-5-Durchlauf
    (`--without-cxx-binding --with-abi-version=5`, danach `lib*.so.5*` kopieren). Fix: Widec streichen oder begründen,
    ABI-5-Pass ergänzen. Docdir `ncurses-6.5` → `ncurses-6.5-20250809` (Kosmetik).
26. **`derivations/sys_software/ssgrub.nix:127-133`** — FLAG-DRIFT/VERSION-SENSIBEL (bewusste Fork-Abweichung).
    Gebaut wird die BLFS-UEFI-Variante (`--with-platform=efi --target=x86_64 --enable-grub-mkfont` + Freetype/Unifont),
    nicht das Buch-8.64-Verfahren (`--disable-efiemu --disable-werror`). Extra-Dependencies (`…/extra_deps.lst`) und
    `mv …/bash_completion.d/grub` sind buchkonform; ein Manpages-Patch existiert nicht (Stolperstelle von früher erledigt).
    Entscheidung nötig: UEFI-Grub behalten (dann ist es kein Fix, nur dokumentiert) oder auf Buch-Flags zurück.
    Quelle jetzt Grub 2.12 = Buch; mit Freetype 2.13.3 (BLFS-Sources) plausibel.
27. **`derivations/fhs/fhspython.nix:126-128`** — FLAG-DRIFT (klein). `--without-static-libpython` fehlt
    (Kap. 7 wie Kap. 8). Fix: ergänzen. (Temp-Python ohne Optimizations/System-Expat ist buchkonform.)

**Nicht im MUSS** (verifiziert, Gegenbeispiele zu den üblichen Stolperstellen):
`ssshadow` ist **buchidentisch** zur sysvinit-Fassung (kein `--without-libsystemd` in *beiden* 12.4-Büchern;
Configure-Autodetect findet im FHS kein libsystemd) — nichts tun. `ssopenssl` braucht keinen Patch, nur der
Docdir-Name `openssl-3.6.1` ist falsch (Kosmetik, `mv`/`cp` funktionieren trotzdem). `ssudev` entspricht exakt dem
sysvinit-Buch-Kapitel 8.76 (Udev aus dem Systemd-Tarball, Meson-Flags identisch) — falls OpenRC statt dessen
eudev/mdevd will, ist das eine Architektur-Entscheidung, kein Audit-Fix.

## Tabelle pro Paket

Klassen: **OK** = Buch-konform · **FLAG-DRIFT** = funktionale Flags/Patches/Seds ≠ Buch · **SYSTEMD-DEP** = systemd/dbus-Annahme ·
**VERSION-SENSIBEL** = Versions-Tag (überlappend, wo Zahl/Name hartcodiert ist) · **EXTRA/CUSTOM** = kein Buch-Kapitel.

### cross_toolchain/ (Kap. 5)

| Derivation | Paket Fork (Quelle) → Buch 12.4 | Klasse | Befund (Buch vs. Derivation) |
|---|---|---|---|
| `binutils.nix` | Binutils 2.45 → 2.45 | OK | Flags identisch (`--with-sysroot/--target/--disable-nls/--enable-gprofng=no/--disable-werror/--enable-new-dtags/--enable-default-hash-style=gnu`). In-Source-Build statt `build/`-Dir: unkritisch. |
| `gcc.nix` | GCC 15.2.0 (+GMP 6.3.0/MPFR 4.2.2/MPC 1.3.1) → 15.2.0 | **FLAG-DRIFT**, VERSION-SENSIBEL | `--with-glibc-version=2.39` statt `2.42`. Rest (Pass-1-Flags, `t-linux64`-Sed, Limits-Header) = Buch. |
| `glibc.nix` | Glibc 2.42 → 2.42 | **FLAG-DRIFT** | `--enable-kernel=4.19` statt `5.4`. FHS-Patch `glibc-2.42-fhs-1.patch` wird angewendet, `configparms` korrekt, `libc_cv_slibdir`, `--disable-nscd` korrekt. |
| `libstdcpp.nix` | GCC 15.2.0 (Libstdc++) → 15.2.0 | **FLAG-DRIFT** | `--enable-multilib` statt `--disable-multilib`. Include-Dir `c++/15.2.0` korrekt. |
| `linuxHeaders.nix` | Linux 6.16.1 → 6.16.1 | OK | `make mrproper && make headers`, `usr/include` kopieren = Buch (zusätzliches `find … -delete` unkritisch). |

### temp_tools/ (Kap. 6, Cross-Temp)

| Derivation | Paket Fork → Buch | Klasse | Befund |
|---|---|---|---|
| `bash.nix` | Bash 5.3 → 5.3 | OK | `--without-bash-malloc --host/--build` = Buch. |
| `binutils2.nix` | Binutils 2.45 → 2.45 (Pass 2) | **FLAG-DRIFT**, VERSION-SENSIBEL | `ltmain.sh`-Sed Zeile 6009 statt 6031 (No-Op, s. MUSS Nr. 6). Configure-Flags = Buch. |
| `coreutils.nix` | Coreutils 9.7 → 9.7 | OK | `--enable-install-program=hostname --enable-no-install-program=kill,uptime` + Chroot-Move = Buch. (Patches erst in Kap. 8.) |
| `diffutils.nix` | Diffutils 3.12 → 3.12 | OK | nur `--prefix/--host/--build` = Buch. |
| `file.nix` | File 5.46 → 5.46 | OK | Host-Build mit `--disable-bzlib/libseccomp/xzlib/zlib`, Cross-Build + `FILE_COMPILE` = Buch. |
| `findutils.nix` | Findutils 4.10.0 → 4.10.0 | OK | Zusatz `--localstatedir=/var/lib/locate` (Kap.-8-Flag) im Temp-Build: unkritisch. |
| `gawk.nix` | Gawk 5.3.2 → 5.3.2 | OK | `sed 's/extras//'` + Host/Build = Buch. |
| `gcc2.nix` | GCC 15.2.0 (Pass 2) → 15.2.0 | OK | Komplett Buch: `thread_header`-Sed, `--with-build-sysroot`, `LDFLAGS_FOR_TARGET`, alle `--disable-lib*`. |
| `grep.nix` | Grep 3.12 → 3.12 | OK | = Buch. |
| `gzip.nix` | Gzip 1.14 → 1.14 | OK | `--host` vorhanden, `--build` fehlt (kosmetisch). |
| `m4.nix` | M4 1.4.20 → 1.4.20 | OK | `--build=$(uname -m)-pc-linux-gnu` statt `config.guess`: kosmetisch. |
| `make.nix` | Make 4.4.1 → 4.4.1 | OK | Extra `--without-guile`: unkritisch/positiv. |
| `ncurses.nix` | Ncurses 6.5-20250809 → 6.5-20250809 | OK (Hinweis) | Flags = Buch + extra `--enable-widec`; `sed s/mawk//` statt `AWK=gawk`; Tic wird über `TIC_PATH` statt `$LFS/tools/bin` genutzt. Funktioniert, ist aber nicht die Buch-Schreibweise. |
| `patch.nix` | Patch 2.8 → 2.8 | OK | = Buch. |
| `sed.nix` | Sed 4.9 → 4.9 | OK | = Buch. |
| `tar.nix` | Tar 1.35 → 1.35 | OK | = Buch. |
| `xz.nix` | Xz 5.8.1 → 5.8.1 | OK | Extra `--disable-static`, Docdir `xz-5.6.2` (Kosmetik). `.la`-Aufräumen = Buch. |

### fhs/ (Kap. 7: Chroot-Temp-Tools + Essential Files)

| Derivation | Paket Fork → Buch (Kap. 7) | Klasse | Befund |
|---|---|---|---|
| `fhsbuild.nix` | — (Dirs, symlinks, passwd/group) → 7.5/7.6 | **SYSTEMD-DEP** | Systemd-User/Gruppen in passwd/group (MUSS Nr. 10). Sonst (Dirs, `/bin/sh`, `/etc/mtab`, `localedef C.UTF-8`) = Buch. |
| `fhscleanup.nix` | — (FHS-Env-Stub) → 7.13 | OK (tot) | Legacy-Stub (`pkgs.coreutils`, `pkgs.shadow` vom Host!), in `flake.nix` definiert aber in der Hauptkette nicht mehr benutzt. Buch-Cleanup (Docs/`.la`/`/tools` löschen) macht bereits `fhsutillinux`. Optional: Datei/Stage entfernen. |
| `fhsgettext.nix` | Gettext 0.26 → 7.7 (0.26) | OK | `--disable-shared`, nur `msgfmt/msgmerge/xgettext` kopieren = Buch. |
| `fhsbison.nix` | Bison 3.8.2 → 7.8 | OK | `--prefix=/usr --docdir=…/bison-3.8.2` = Buch. |
| `fhsperl.nix` | Perl 5.42.0 → 7.10 (5.42.0) | **FLAG-DRIFT**, VERSION-SENSIBEL | Alle Lib-Pfade `perl5/5.40` statt `5.42` (MUSS Nr. 4). `-Dcc=gcc` extra unkritisch. |
| `fhspython.nix` | Python 3.13.7 → 7.11 (3.13.7) | **FLAG-DRIFT** (klein) | `--without-static-libpython` fehlt (MUSS Nr. 27). `--enable-shared --without-ensurepip` = Buch. Kein SSL-Modul nötig (kommt in Kap. 8). |
| `fhstexinfo.nix` | Texinfo 7.2 → 7.12 | OK | `--prefix=/usr` = Buch (Perl-Sed gibt es in Kap. 7 nicht). |
| `fhsutillinux.nix` | Util-linux 2.41.1 → 7.13 (2.41.1) | OK (Hinweis) | Flags = Kap. 7 (dort noch ohne Systemd-Flags). Fehlendes `mkdir -pv /var/lib/hwclock` (Buchschritt, kosmetisch), Docdir `2.41.3`→`2.41.1`. Defensiv `--without-systemd` ergänzen wäre konsistent zu Kap. 8. |

### sys_software/ (Kap. 8, ohne ssystemd/ssdbus)

Alle Versionen = `lfs_sources.json`-Stand oben; Buch = 12.4 sysvinit, falls nicht anders vermerkt.

| Derivation | Paket Fork → Buch | Klasse | Befund |
|---|---|---|---|
| `ssacl.nix` | Acl 2.3.2 → 2.3.2 | OK | `--disable-static` + Docdir = Buch. |
| `ssattr.nix` | Attr 2.5.2 → 2.5.2 | OK | `--disable-static --sysconfdir=/etc` = Buch; `make check` auskommentiert (Policy). |
| `ssautoconf.nix` | Autoconf 2.72 → 2.72 | OK | = Buch (Testsuite ausgelassen). |
| `ssautomake.nix` | Automake 1.18.1 → 1.18.1 | OK* | Docdir `automake-1.17` Kosmetik. |
| `ssbash.nix` | Bash 5.3 → 5.3 | OK* | Flags = Buch; extra `bash_cv_strtold_broken=no` (Cache-Var, unkritisch), Docdir `bash-5.2.32` Kosmetik. |
| `ssbc.nix` | Bc 7.0.3 → 7.0.3 | OK* | `CC=gcc` statt Buch `CC='gcc -std=c99'`; `-G -O3 -r` + `make test` = Buch. |
| `ssbinutils.nix` | Binutils 2.45 → 2.45 | **FLAG-DRIFT** | `--enable-gold` (überflüssig in 2.45), `--enable-new-dtags` fehlt (MUSS Nr. 22). Übrige Flags + `.a`-Aufräumen = Buch. |
| `ssbison.nix` | Bison 3.8.2 → 3.8.2 | OK | = Buch, Tests auskommentiert. |
| `ssbzip2.nix` | Bzip2 1.0.8 → 1.0.8 | OK | Patch `bzip2-1.0.8-install_docs-1.patch` + beide Seds + Shared-Lib-Ablauf = Buch. |
| `sscheck.nix` | Check 0.15.2 → **kein Buch-Kapitel** | EXTRA, OK | Fork-Extra. `--disable-static`, `make check`, Docdir 0.15.2 plausibel. Kein Buch-Vergleich möglich. |
| `sscoreutils.nix` | Coreutils 9.7 → 9.7 | **FLAG-DRIFT** | Zweiter Patch + `automake -af` fehlen, Split-Sed nicht im Buch (MUSS Nr. 14). |
| `ssdejagnu.nix` | DejaGNU 1.6.3 → 1.6.3 | OK | Out-of-Tree + `makeinfo`-Doc-Schritte = Buch. |
| `ssdiffutils.nix` | Diffutils 3.12 → 3.12 | OK | = Buch. |
| `sse2fsprogs.nix` | E2fsprogs 1.47.3 → 1.47.3 | OK | Alle `--disable-libblkid/libuuid/uuidd/fsck` + Info-Datei-Schritte = Buch. Tests auskommentiert. |
| `ssexpat.nix` | Expat 2.7.1 → 2.7.1 | OK* | Docdir `expat-2.6.4` Kosmetik (Dir wird vom Configure selbst erstellt; `install` danach ok). |
| `ssexpect.nix` | Expect 5.45.4 → 5.45.4 | **FLAG-DRIFT** | `--disable-rpath` fehlt (MUSS Nr. 23). GCC15-Patch + `python3 -c …pty…`-Vorcheck + Symlink = Buch. |
| `ssfile.nix` | File 5.46 → 5.46 | OK | = Buch. |
| `ssfindutils.nix` | Findutils 4.10.0 → 4.10.0 | OK | `--localstatedir=/var/lib/locate` = Buch. |
| `ssflex.nix` | Flex 2.6.4 → 2.6.4 | OK | = Buch inkl. `lex`-Symlinks. |
| `ssflitcore.nix` | Flit-Core 3.12.0 → 3.12.0 | OK | Pip-Wheel/-Install exakt Buch. |
| `ssfreetype-blfs.nix` | Freetype 2.13.3 (BLFS-Quelle) → BLFS | EXTRA (für Grub-UEFI) | BLFS-Flags (`--enable-freetype-config`, Valid-Module-Sed) plausibel; hartcodiert `freetype-doc-2.13.2`/`freetype-2.13.2` obwohl Quelle 2.13.3 ist — nur Dateiname/Docdir-Kosmetik, Inhalt per Fetch korrekt. |
| `ssgawk.nix` | Gawk 5.3.2 → 5.3.2 | OK* | `rm -f gawk-5.3.0` + Docdir 5.3.0 kosmetisch; `sed extras`, `awk.1`-Symlink = Buch. |
| `ssgcc.nix` | GCC 15.2.0 → 15.2.0 | **FLAG-DRIFT**, VERSION-SENSIBEL | `--enable-host-pie` fehlt (MUSS Nr. 21). Sonst Buch (`LD=ld`, `--with-system-zlib`, `15.2.0`-Liblto-Symlink, GDB-Autoload). Keine Tests (Policy). |
| `ssgdbm.nix` | GDBM 1.26 → 1.26 | OK | `--enable-libgdbm-compat` = Buch. |
| `ssgettext.nix` | Gettext 0.26 → 0.26 | OK* | Docdir `gettext-0.22.5` Kosmetik; `--disable-static` = Buch. `make check` fehlt (Policy). |
| `ssglibc.nix` | Glibc 2.42 → 2.42 | **SYSTEMD-DEP + FLAG-DRIFT**, VERSION-SENSIBEL | MUSS Nr. 5: `configparams`-Typo, `--enable-kernel=4.19`, fehlender `abort.c`-Sed, Locale-Typo `UTF-8i`, systemd-`nsswitch.conf` (+`tzdata2025b` wird hier schon installiert, Buch: `make localedata/install-locales` ist Alternative). FHS-Patch selbst wird angewendet. |
| `ssglibctime.nix` | Tzdata 2025b → 2025b (Teil von 8.5) | OK (doppelt) | Identische Zic-Schleife wie in `ssglibc` — wird zweimal gefahren. Unkritisch, optional zusammenlegen. |
| `ssgmp.nix` | GMP 6.3.0 → 6.3.0 | **FLAG-DRIFT** | Fehlender Configure-Sed (MUSS Nr. 18). Rest (`--enable-cxx`, 199-Tests-Schwelle) = Buch. |
| `ssgperf.nix` | Gperf 3.3 → 3.3 | OK* | Docdir `gperf-3.1` Kosmetik. |
| `ssgrep.nix` | Grep 3.12 → 3.12 | OK | `egrep.sh`-Sed + Rest = Buch. |
| `ssgroff.nix` | Groff 1.23.0 → 1.23.0 | OK | `PAGE=letter` ist die Buch-Wahl `<paper_size>`; `make check` = Buch. |
| `ssgrub.nix` | GRUB 2.12 → 2.12 | **FLAG-DRIFT** (bewusst), VERSION-SENSIBEL | BLFS-UEFI statt Buch-Plain (MUSS Nr. 26). `extra_deps.lst` vorhanden, kein Manpages-Patch nötig/vorhanden. Freetype/Unifont-Stage nötig. |
| `ssgzip.nix` | Gzip 1.14 → 1.14 | OK | = Buch. |
| `ssianaetc.nix` | Iana-Etc 20250807 → 20250807 | OK | `cp services protocols /etc` = Buch. |
| `ssinetutils.nix` | Inetutils 2.6 → 2.6 | **FLAG-DRIFT** | Telnet-Sed fehlt (MUSS Nr. 17). `--disable-logger/whois/rcp/rexec/rlogin/rsh`, `--disable-servers`, `ifconfig`-Move = Buch. Für OpenRC: `modules="!ifconfig"` in netifrc-Conf bevorzugt iproute2 (gesetzt). |
| `ssintltool.nix` | Intltool 0.51.0 → 0.51.0 | OK | Update-Sed + Rest = Buch. |
| `ssiproute.nix` | IPRoute2 6.16.0 → 6.16.0 | OK* | ARPD-Sed + `NETNS_RUN_DIR` + `SBINDIR` = Buch; Doc-Dir `iproute2-6.18.0` Kosmetik (`mkdir`+`cp` geht). |
| `ssisl.nix` | ISL 0.27 → **kein Buch-Kapitel** (GCC-Dep.) | EXTRA, OK | `--with-gmp-prefix=/usr` plausibel. In der Flake-Kette steht ISL vor GCC (über `cc2`-Kette), sonst bräche GCC. |
| `ssjinja.nix` | Jinja2 3.1.6 → 3.1.6 | OK | Pip exakt Buch. (MarkupSafe vorher gebaut.) |
| `sskbd.nix` | Kbd 2.8.0 → 2.8.0 | OK* | Patch-Inhalt kommt aus `lfsSrcs.kbd_patch` (jetzt 2.8.0), lokaler Dateiname `kbd-2.9.0-…` egal. Beide Seds + `--disable-vlock` = Buch; Docdir 2.9.0 Kosmetik. |
| `sskmod.nix` | Kmod 34.2 → 34.2 | **FLAG-DRIFT** | Autotools statt Meson (MUSS Nr. 15). Optionen existieren in 34.2-`configure` (verifiziert), also nicht zwingend brechend, aber nicht Buch. Symlink-Umbauten (`depmod` etc. → `/usr/sbin`) = (sinngemäß) Buch. |
| `ssless.nix` | Less 679 → 679 | OK | `--sysconfdir=/etc` = Buch; Tests auskommentiert. Enthält einen `sh`-Symlink-Repair am Anfang (Fork-Spezialität). |
| `sslibcap.nix` | Libcap 2.76 → 2.76 | OK | STA-Sed + `prefix=/usr lib=lib` + `make test` = Buch. |
| `sslibelf.nix` | Elfutils 0.193 (libelf) → 0.193 | OK | `--disable-debuginfod --enable-libdebuginfod=dummy`, nur `libelf` installieren, `.pc` + `.a` entfernen = Buch. |
| `sslibffi.nix` | Libffi 3.5.2 → 3.5.2 | OK | `--with-gcc-arch=native` = Buch (steht so im Buch). |
| `sslibpipeline.nix` | Libpipeline 1.5.8 → 1.5.8 | OK | = Buch. |
| `sslibtool.nix` | Libtool 2.5.4 → 2.5.4 | OK | `libltdl.a`-Entfernung = Buch; Tests auskommentiert. |
| `sslibxcrypt.nix` | Libxcrypt 4.4.38 → 4.4.38 | **FLAG-DRIFT** | Zweiter Durchlauf fehlt (MUSS Nr. 16). Erster Durchlauf = Buch. |
| `ssm4.nix` | M4 1.4.20 → 1.4.20 | OK (Hinweis) | Configure = Buch. `trap cleanup ERR` zeigt auf auskommentierte/nicht definierte Funktion — greift nie (kein ERR) bzw. nur im Fehlerfall. Optional Zeile löschen. |
| `ssmake.nix` | Make 4.4.1 → 4.4.1 | OK | = Buch. |
| `ssmandb.nix` | Man-DB 2.13.1 → 2.13.1 | **SYSTEMD-DEP** | Leere Systemd-Dir-Flags fehlen (MUSS Nr. 9). Übrige Flags inkl. `--with-browser=/usr/bin/lynx` = Buch. |
| `ssmanpages.nix` | Man-Pages 6.15 → 6.15 | OK* | `rm man3/crypt*` = Buch; `make -R GIT=false` im Buch, Fork ohne `-R GIT=false` (klein, optional). |
| `ssmarkupsafe.nix` | MarkupSafe 3.0.2 → 3.0.2 | OK | Pip exakt Buch. |
| `ssmeson.nix` | Meson 1.8.3 → 1.8.3 | OK*, VERSION-SENSIBEL | Pip exakt Buch (inkl. Completions). Voraussetzung `packaging` fehlt in der Kette (MUSS Nr. 7). |
| `ssmpc.nix` | MPC 1.3.1 → 1.3.1 | OK | = Buch inkl. HTML-Doku. |
| `ssmpfr.nix` | MPFR 4.2.2 → 4.2.2 | OK* | Flags = Buch; `make check` fehlt (Buch fährt ihn; Policy). |
| `ssncurses.nix` | Ncurses 6.5-20250809 → 6.5-20250809 | **FLAG-DRIFT** (klein) | MUSS Nr. 25 (`--enable-widec` extra, ABI-5-Pass fehlt, Docdir-Kosmetik). DESTDIR-Trick + Symlinks = Buch. |
| `ssnetifrc.nix` | Netifrc 0.7.14 → **CUSTOM** (OpenRC) | CUSTOM, OK | Kein Buch-Paket. Shell-Skripte, `SUBDIR` ohne udev-Helper, `modules="!ifconfig"`, nur `net.lo` im Boot-Runlevel — intern konsistent, braucht `ip` aus `ssiproute`. |
| `ssninja.nix` | Ninja 1.13.1 → 1.13.1 | OK* | Bootstrap + NINJAJOBS-Sed + Install = Buch; `--verbose` fehlt (Kosmetik). |
| `ssopenssl.nix` | OpenSSL 3.5.2 → 3.5.2 | OK* | Config/Tests/`INSTALL_LIBS`-Sed = Buch. Kein Patch nötig. Docdir-Name `openssl-3.6.1`→`3.5.2` nur Kosmetik. |
| `sspatch.nix` | Patch 2.8 → 2.8 | OK | = Buch. |
| `sspcre2.nix` | PCRE2 10.47 → **kein sysvinit-Kapitel** | EXTRA, OK* | Standard-Flags (`--enable-utf8/unicode-properties/pcre2-16/32`), Docdir 10.47. Weder in sysvinit- noch systemd-12.4-Kap.-8-Liste — Fork-Extra, Abnehmer in der Kette prüfen. |
| `ssperl.nix` | Perl 5.42.0 → 5.42.0 | **FLAG-DRIFT**, VERSION-SENSIBEL | `5.40`-Pfade (MUSS Nr. 4). Sonst Buch (`-Dusethreads`, Man-Dirs, `pager`, `BUILD_ZLIB=False`-Exporte). |
| `sspkgconf.nix` | Pkgconf 2.5.1 → 2.5.1 | OK* | Docdir `pkgconf-2.3.0` Kosmetik; Symlinks = Buch. |
| `ssprocps.nix` | Procps-ng 4.0.5 → 4.0.5 | **SYSTEMD-DEP** | MUSS Nr. 1: `--with-systemd` + `-lsystemd` streichen, `--enable-watch8bit` ergänzen, Docdir 4.0.4→4.0.5. `--disable-kill` (Kill kommt aus Util-linux) ist korrekt. |
| `sspsmisc.nix` | Psmisc 23.7 → 23.7 | OK | = Buch. |
| `sspython.nix` | Python 3.13.7 → 3.13.7 | **FLAG-DRIFT**, VERSION-SENSIBEL | MUSS Nr. 2+20 (Doc-3.14.3-Strings brechend, `--without-static-libpython` fehlt). `--enable-optimizations`, `--with-system-expat`, kein OpenSSL-Patch = Buch. |
| `ssreadline.nix` | Readline 8.3 → 8.3 | **FLAG-DRIFT** (klein) | Dritter Sed fehlt (MUSS Nr. 24); Docdir-Kosmetik. |
| `sssed.nix` | Sed 4.9 → 4.9 | OK | `make html` + Install = Buch. |
| `sssetuptools.nix` | Setuptools 80.9.0 → 80.9.0 | OK* | Pip = Buch; hängt an fehlendem `packaging`-Stage (MUSS Nr. 7). |
| `ssshadow.nix` | Shadow 4.18.0 → 4.18.0 | OK | **Buchidentisch** (beide Varianten): YESCRYPT-Sed, `groups`-Ausbau, 4 Configure-Flags, `touch /usr/bin/passwd`. Kein Libsystemd-Flag im Buch. |
| `sssqlite.nix` | Sqlite 3.51.2 (`sqlite-autoconf-3510200`) → **kein sysvinit-Kapitel** | EXTRA, OK | Für Python gebaut. `--enable-fts5 --enable-json1` sind BLFS-Python-Flags, plausibel. Version kommt aus Agent-2-Stand (2026), nicht aus 12.4-Liste. |
| `sssysvinit.nix` | Sysvinit 3.14 → 3.14 | CUSTOM (Fork-Abweichung) | Patch (`sysvinit-3.14-consolidated-1.patch`) + `make/install` = Buch (8.82), **aber** `init`/`telinit` werden danach gelöscht, weil OpenRC PID 1 ist. Bewusste Abweichung, dokumentieren. Book-`sysklogd` (8.81) fehlt komplett ⇒ Logger muss von OpenRC-Seite kommen. |
| `sstar.nix` | Tar 1.35 → 1.35 | OK | `FORCE_UNSAFE_CONFIGURE=1` = Buch-Implikation; HTML-Doku = Buch. Tests auskommentiert. |
| `sstcl.nix` | Tcl 8.6.16 → 8.6.16 | **FLAG-DRIFT**, VERSION-SENSIBEL | MUSS Nr. 3 (Bundle-Versionen in Config-Seds). `--disable-rpath`, HTML-Doku-Einbau sonst = Buch. |
| `sstexinfo.nix` | Texinfo 7.2 → 7.2 | **FLAG-DRIFT**, VERSION-SENSIBEL | Perl-5.42-Sed fehlt (MUSS Nr. 19). Rest (`install-tex` mit `TEXMF`) = Buch. |
| `ssudev.nix` | Systemd 257.8 (nur Udev) + udev-lfs 20230818 → 257.8 | OK | Exakt sysvinit-Buch 8.76: 3 Seds, Meson-Flags (`mode=release, link-udev-shared=false, logind=false, vconsole=false …`), Einzelinstall statt `ninja install`, `udev-hwdb update`. Fehlend: Manpages-Einbau aus `systemd-man-pages` (Buch installiert + seddet `systemd→udev`, löscht `systemd*`) — rein Doku, optional. Für OpenRC: Udev-Daemon aus Systemd-Quelle ist buchkonform (kein PID1 nötig); Alternative eudev/mdevd wäre Fork-Entscheidung. |
| `ssutillinux.nix` | Util-linux 2.41.1 → 2.41.1 | **SYSTEMD-DEP** | MUSS Nr. 8. Übrige Flags (inkl. aller `--disable-login/su/…`, `--without-python`, `ADJTIME_PATH`) = Buch. |
| `ssvim.nix` | Vim 9.1.1629 → 9.1.1629 | OK* | `SYS_VIMRC_FILE`-Sed, Symlinks, `/etc/vimrc` = Buch. Doc-Link-Zielname `vim-9.1.0660` statt `vim-9.1.1629` Kosmetik (Quelle `../vim/vim91/doc` stimmt für 9.1); Test-Sed `test_plugin_glvs` fehlt, Tests werden nicht gefahren (Policy). |
| `sswheel.nix` | Wheel 0.46.1 → 0.46.1 | OK | Pip = Buch (kleinere Abweichung `--find-links=dist` statt `--find-links dist`: gleichwertig). |
| `ssxmlparser.nix` | XML-Parser 2.47 → 2.47 | OK | `perl Makefile.PL`, Tests, Install = Buch. |
| `ssxz.nix` | Xz 5.8.1 → 5.8.1 | OK* | Docdir `xz-5.6.2` Kosmetik; `--disable-static` = Buch. |
| `sszlib.nix` | Zlib 1.3.1 → 1.3.1 | OK | `make check`, `libz.a` entfernen = Buch. |
| `sszstd.nix` | Zstd 1.5.7 → 1.5.7 | OK* | Reihenfolge `make check` (baut implizit) → `install` statt Buch `make → check → install`; `.a`-Entfernung = Buch. |

### Nicht vorhanden / außerhalb der Zählung

| Datei/Paket | Status |
|---|---|
| `sssystemd.nix`, `ssdbus.nix` | **Ausgeschlossen** (fliegen raus). Noch im Tree, in `flake.nix` nicht importiert. `ssdbus`-Docdir/Strings (dbus-1.14.10) zeigen den alten Fork-Stand. |
| `sspackaging.nix` (Packaging 25.0) | **Fehlt** — Buch 8.53, Quelle da. MUSS Nr. 7. |
| `sslz4.nix` (Lz4 1.10.0) | **Fehlt** — Buch 8.9 (`make BUILD_STATIC=no PREFIX=/usr`, `make -j1 check`, Install). Nichts in der aktuellen Kette hängt daran ⇒ kein Build-Brecher, nur unvollständig vs. Buch. Später ergänzen. |
| `sssysklogd.nix` (Sysklogd 2.7.2) | **Fehlt** — Buch 8.81. Durch OpenRC-Logger ersetzen oder ergänzen (Entscheidung Main-Agent; `sssysvinit` entfernt zugleich Sysvinit-Init). |
| `ssopenrc.nix`, `ssudev.nix`, `sssysvinit.nix`, `ssnetifrc.nix` | Neu von Parallel-Agents angelegt (Custom/Buch-Udev, s. Tabelle). `ssopenrc` fungiert als PID-1-Ersatz für Sysvinit-`init`. |
| `derivations/sys_conf/*` | Außer Scope, parallel von anderen Agents bearbeitet (systemd-String in `linuxkernel.nix` war beim Audit bereits entfernt; Kernel-Filename kommt jetzt aus `kernelVersion`-Parameter). |

## Gesamtzahlen

Auditierte Dateien (117 − 2 ausgeschlossene = **115**):

| Klasse | Anzahl |
|---|---|
| OK (inkl. OK*/Extra/Custom mit nur kosmetischen Docdir-Abweichungen) | **89** |
| FLAG-DRIFT (funktional) | **21** |
| SYSTEMD-DEP (primär) | **5** |
| **Summe** | **115** |

Aufschlüsselung: Cross 2 OK / 3 DRIFT · Temp 16 OK / 1 DRIFT · FHS 5 OK / 2 DRIFT / 1 SYSTEMD ·
Sys-Software 66 OK / 15 DRIFT / 4 SYSTEMD.
Zusätzlich nicht gezählt: 2 ausgeschlossene Dateien (sssystemd, ssdbus), 2 fehlende Buch-Derivationen
(packaging = MUSS, lz4 = später), sysklogd-Ersatzfrage.

## Optional / später (kein Buildstart-Blocker)

- **Docdir-Kosmetik** (hartcodierte alte Versionen, nur falsche Doku-Pfade): `ssautomake` (1.17),
  `ssbash` (5.2.32), `ssexpat` (2.6.4), `ssgettext` (0.22.5), `ssgperf` (3.1), `sspkgconf` (2.3.0),
  `ssreadline` (8.2.13, zusätzlich s. MUSS), `ssxz`+`temp_tools/xz` (5.6.2), `ssopenssl` (3.6.1),
  `ssiproute` (6.18.0), `sskbd` (2.9.0), `ssgawk` (5.3.0), `ssvim` (9.1.0660), `ssncurses` (6.5),
  `temp_tools/xz` s. o., `fhsutillinux` (2.41.3), `ssfreetype-blfs` (2.13.2 bei Quelle 2.13.3).
  In einem Rutsch auf die 12.4-Versionen ziehen.
- **Ausgelassene Test-Suites** (Fork-Policy, Buch fährt sie teils): `ssattr`, `ssautoconf`, `ssbison`,
  `sse2fsprogs`, `ssgettext`, `sslibtool`, `ssmpfr`, `sstar`, `ssless`, `ssvim`, `ssgcc` (dort zusätzlich
  `plugin.exp`-Sed irrelevant). Für Debug-Builds ggf. selektiv aktivieren (Glibc-/GCC-Suites sind laut Buch „critical/important“).
- **`ssglibctime` doppelt** zu `ssglibc` (Tzdata wird zweimal installiert) — zusammenlegen oder einen Stage streichen.
- **`ssmanpages`**: `make -R GIT=false prefix=/usr install` (Buch) statt nur `make prefix=/usr install`.
- **`ssninja`**: `--verbose` am Bootstrap ergänzen (reine Log-Ausgabe).
- **`ssudev` Manpages**: Buch-Schritt mit `systemd-man-pages-257.8.tar.xz` (sed `systemd→udev`, `rm systemd*`) ergänzen,
  wenn Udev-Manpages gewünscht sind.
- **`fhscleanup.nix`** (toter FHS-Stub mit Host-`pkgs.shadow`/`coreutils`): entfernen oder als echten Cleanup verdrahten.
- **`ssm4.nix`**: `trap cleanup ERR`-Zeile streichen (Funktion auskommentiert).
- **`lz4`-Stage** (Buch 8.9) und **`sysklogd`-Ersatz** (OpenRC-Logger) entscheiden/ergänzen.
- **Extra-Pakete begründen oder streichen**: `sscheck`, `sspcre2`, `ssisl` (für GCC nötig — behalten),
  `sssqlite` (für Python nötig — behalten), `ssfreetype-blfs` (nur für Grub-UEFI — hängt an MUSS Nr. 26).

## Grep-Nachweise (Kernbefunde)

```text
$ grep -rn "systemd\|--with-systemd\|lsystemd" derivations/sys_software/ssprocps.nix
117: --with-systemd
119: make src_w_LDADD='$(LDADD) -lsystemd' -j$(nproc)

$ grep -rn "without-systemd\|systemdsystemunitdir" derivations/sys_software/ssutillinux.nix \
    derivations/sys_software/ssmandb.nix derivations/fhs/fhsutillinux.nix
(keine Treffer — Flags fehlen; Buch sysvinit fordert sie)

$ grep -n "5.40" derivations/sys_software/ssperl.nix derivations/fhs/fhsperl.nix
…/perl5/5.40/core_perl … (12 Stellen, Buch: 5.42 bei Perl 5.42.0)

$ grep -n "configparams\|UTF-8i\|enable-kernel=4.19" derivations/sys_software/ssglibc.nix
138: > configparams      (Buch: configparms)
142: --enable-kernel=4.19 (Buch: 5.4)
195: zh_TW.UTF-8i        (Buch: zh_TW.UTF-8)
```
