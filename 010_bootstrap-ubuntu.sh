#!/bin/ksh

# apt install ksh

typeset -r OS_REL='noble' OS_VERS='24.04' TMP_ROOT=/target
typeset DEV='/dev/vda2'	# ZFS partition: bei Änderung code unten anpassen!!!

# Hostname, falls nicht per Option angegeben und das script auf einer kvm läuft.
DEFAULT_GZ_NAME='gw'

typeset -r ADM_PW='$y$j9T$/WT9zdUkx21tL9MWFqw2l1$Zj216wTdrQ2C6aDIXQI0n6fNAMBCLFwFhBGAxEKwnF3' ROOT_PW='$y$j9T$Pil//tXctYMdypFCNXWob.$miNkHZ.tL3UtcJusrN7v.yL4mEDlU5lHGwb7ZPnQn56'

# Zusätzliche Pakete für's miniroot
PKGS='ssh,vim,ksh,gawk,xz-utils,acl,iptables,ulogd2,ca-certificates,autofs,lsof,strace,patch,ed,m4,procmail,liblockfile1,tcsh,zstd,bzip2,rsync'
# und für GZs noch zusätzlich
PKGS+=',gdisk,zfsutils-linux,zfs-initramfs,zfs-zed,linux-image-generic,efibootmgr,apparmor,at,bc,binfmt-support,bridge-utils,apt-utils,curl,debootstrap,dmidecode,dosfstools,ethtool,file,fping,hdparm,iftop,iputils-tracepath,ipmitool,irqbalance,lshw,ltrace,lxc,lxc-templates,initramfs-tools,nfs-kernel-server,nicstat,net-tools,numactl,nvme-cli,pciutils,psmisc,smartmontools,systemd-boot,systemd-oomd,tcpdump,time,usbutils,iso-codes'
# Und von unserem eigenen repo
ADD_PKGS='bsd-mailx sendmail node-exporter vmagent root'
ADD_REPO='http://pkg.cs.ovgu.de/LNF/linux/ubuntu'

RM_PKGS='libnss-systemd mawk debconf-i18n isc-dhcp-client isc-dhcp-common ntpdate sudo console-setup ubuntu-advantage-tools dmsetup libnetplan1 ubuntu-pro-client python3-mdurl python3-pkg-resources python3-typing-extensions python3-yaml python3-netifaces python3-cffi-backend networkd-dispatcher gir1.2-glib-2.0 krb5-locales libatm1t64 libfribidi0 libgirepository-1.0-1 libglib2.0-data libtext-charwidth-perl libtext-iconv-perl libyaml-0-2 python3-dbus cloud-image-utils binutils dbus-user-session dns-root-data arch-test dirmngr keyboxd ibverbs-providers libsasl2-modules lxcfs mmdebstrap systemd-timesyncd systemd-hwe-hwdb libopenipmi0t64 publicsuffix'
GRUB_PKGS='grub-common grub-gfxpayload-lists grub-pc grub-pc-bin grub2-common'

# Manche LXC-Zonen brauchen Zugang zur zentralen UserDB via LDAP und dem
# Home dieser Nutzer via NFS.
NGZ_PKGS='nfs-common,ldap-utils'
# Die folgenden aber i.d.R. nicht
NGZ_RM_PKGS='e2fsprogs e2fslibs libext2fs2t64 dhcpcd-base eject kmod libss2 libpam-cap'


typeset -r VERSION='1.0' FPROG=${.sh.file} PROG=${FPROG##*/} SDIR=${.sh.file%/*}
LIC='[-?'"${VERSION}"' ]
[-copyright?Copyright (c) 2021 Jens Elkner. Alle Rechte vorbehalten.]
[-license?CDDL 1.0]'

for H in log.kshlib ; do
    X=${SDIR}/$H
    [[ -r $X ]] && . $X && continue
    X=${ whence $H; }
    [[ -z $X ]] && print "$H not found - exiting." && exit 1
    . $X
done
unset H

export LC_TIME=C LC_CTYPE=C LC_COLLATE=C LC_MESSAGES=C LANG='en_US.UTF-8'

function showUsage {
	typeset WHAT="$1" X='--man'
	[[ -z ${WHAT} ]] && WHAT=${PROG} && X='-?'
    getopts -a "${PROG}" "${ print ${Man.FUNC[${WHAT}]}; }" OPT $X
}

function getPartType {
	typeset PNUM="$1" DEV="$2" X
	${DRY} sgdisk -i ${PNUM} ${DEV} 2>/dev/null | while read X ; do
		[[ ${X:0:21} == 'Partition GUID code: ' ]] || continue
		print ${X:59:${#X}-60}
	done
}

function mkZfs {
	Log.info "$0: Setze ZFS auf ..."

	integer HAS_ZFS_PART=0 HAS_PART=0 NEED_SWAP=0
	typeset X P DISK=${DEV%${PPFX}2}

	[[ ! -x /usr/sbin/zfs ]] && ${DRY} apt install -y zfsutils-linux
	[[ -x /usr/sbin/zfs ]] && Log.info 'zfs utils ok.' || exit 99

	X=${ getPartType 2 ${DISK}; }
	if [[ -n $X ]]; then
		HAS_PART=1
		if [[ ${X: -3:3} == 'ZFS' ]]; then
			HAS_ZFS_PART=1
		elif [[ ${X:0:6} == 'Linux ' ]]; then
			:
		elif [[ ${X:0:4} == 'EFI ' ]]; then
			# Check, whether we need to swap it with root
			X=${ getPartType 1 ${DISK}; }
			if [[ ${X:0:6} == 'Linux ' ]]; then
				NEED_SWAP=1
			else
				Log.fatal "${DEV} ist 'ne EFI und keine Linux Partition -" \
					'skippe Repartitionierung.'
				return 98
			fi
		else
			Log.fatal "${DEV} ist kein Linux FS - skippe Repartitionierung."
			return 97
		fi
	fi
	if (( ! HAS_PART )); then
		Log.fatal "${DEV} gibt es noch nicht."
		return 96
	fi
	if (( HAS_ZFS_PART )); then
		Log.info 'ZFS partition existiert bereits. Lassen sie so, wie sie ist.'
	else
		if (( NEED_SWAP )); then
			${DRY} sgdisk -r 2:1 ${DISK}
			${DRY} partprobe
		fi
		# We just delete it the Linux FS Part and create it so that it w/o
		# setting start:end to get automatically all the remaining disk space.
		${DRY} sgdisk -d 2 ${DISK}
		${DRY} sgdisk -n 2 -t 2:bf01 -c 2:zfs ${DISK}
	fi
	X=${ zpool status rpool 2>/dev/null; }
	[[ -z $X ]] && ${DRY} zpool import -N -f -R ${TMP_ROOT} rpool 2>/dev/null
	X=${ zpool status rpool 2>/dev/null; }
	if [[ -n $X ]]; then
		Log.info "Den zpool 'rpool' gibt's bereits. Lasse ihn so wie er ist."
	else
		Log.info "Lege 'rpool' an ..."
		# Zuerst sind die non-defaults und dann die derzeitigen defaults gesetzt
		${DRY} zpool create -o ashift=12 -o failmode=continue \
			-o altroot=/target \
			-O casesensitivity=mixed -O xattr=sa -O overlay=off \
			\
			-o autoexpand=off -o autoreplace=off -o delegation=on \
			-o listsnapshots=off \
			-O compression=on -O aclinherit=restricted -O normalization=none \
			-O atime=on -O checksum=on -O acltype=off -O canmount=on \
			rpool ${DEV} || return 95
	fi
	zpool status rpool

	unset POSIXLY_CORRECT

	# NOTE: We do not use -p because this would ignore -u and any -o option
	P='rpool'
	for X in ROOT linux var ; do
		P+="/$X"
		X=${ zfs list $P 2>/dev/null ; }
		if [[ -z $X ]]; then
			Log.info "Lege '$P' ZFS an ..."
			${DRY} zfs create -u $P
		else
			Log.info "ZFS '$P' gibt es schon - ok."
		fi
	done

	${DRY} zfs set mountpoint=none rpool/ROOT
	${DRY} zfs set canmount=noauto rpool/ROOT/linux
	${DRY} zfs set mountpoint=/ rpool/ROOT/linux

	${DRY} zpool set bootfs=rpool/ROOT/linux rpool

	${DRY} zfs set canmount=noauto rpool/ROOT/linux/var
	${DRY} zfs set mountpoint=legacy rpool/ROOT/linux/var

	X=${ zfs list rpool/VARSHARE 2>/dev/null ; }
	if [[ -z $X ]]; then
		Log.info "Lege 'rpool/VARSHARE' ZFS für /var/share ..."
		${DRY} zfs create -u -o mountpoint=/var/share rpool/VARSHARE
	else
		Log.info "Lasse 'rpool/VARSHARE' wie es ist."
	fi

	# kernel dump area - same size as RAM but max. 64G
	X=${ zfs list rpool/dump 2>/dev/null ; }
	if [[ -z $X ]]; then
		Log.info "Lege 'rpool/dump' ZFS für kernel coredumps an ..."
		${DRY} zfs create -b 1M -V 8g -o compression=off rpool/dump
	else
		Log.info "Lasse 'rpool/dump' wie es ist."
	fi

	# SWAP reservieren wir erstmal
	PATH=/opt/ast/bin:$PATH					# busybox/netimage has no getconf
	S=${ getconf PAGESIZE; }
	[[ -z $S ]] && S=4096
	X=${ zfs list rpool/swap 2>/dev/null ; }
	if [[ -z $X ]]; then
		Log.info "Lege 'rpool/swap' ZFS für kernel swap an ..."
		${DRY} zfs create -V 16g -b $S -o logbias=throughput -o sync=always \
			-o primarycache=metadata -o secondarycache=none \
			-o com.sun:auto-snapshot=false -o compression=off rpool/swap
		SECONDS=0
		while (( SECONDS < 10 )); do
			printf '.'
			sleep 1
			[[ -e /dev/zvol/rpool/swap ]] && break
		done
		print
		${DRY} mkswap /dev/zvol/rpool/swap || \
			Log.warn "Mußt du später mal nachholen: mkswap /dev/zvol/rpool/swap"
	else
		Log.info "Lasse 'rpool/swap' wie es ist."
	fi

	P='rpool'
	${DRY} zfs set mountpoint=/rpool "$P"
	for X in ${GZ} local home admin ; do
		P+="/$X"
		X=${ zfs list $P 2>/dev/null ; }
		if [[ -z $X ]]; then
			Log.info "Lege '$P' ZFS an ..."
			${DRY} zfs create -u $P
		else
			${DRY} zfs inherit mountpoint "$P"
			Log.info "ZFS '$P' gibt es schon - ok."
		fi
	done
	${DRY} zfs set mountpoint=/local rpool/${GZ}/local
}

function installDebootstrap {
	Log.info "$0: Installiere debootstrap ..."
	${DRY} apt update
	${DRY} apt upgrade -y
	${DRY} apt install -y debootstrap
}

function umountTarget {
	Log.info "$0: Gebe ${TMP_ROOT} frei ..."
	typeset A X ZFS T F=${TMP_ROOT}/boot/efi PEFI=${DEV%${PPFX}2}${PPFX}1

	grep -q "^${PEFI}" /proc/mounts && ${DRY} umount ${PEFI}
	for X in proc sys dev ; do
		F="${TMP_ROOT}/$X"
		[[ -e ${TMP_ROOT}/$X/bus ]] && ${DRY} umount $F
	done
	# 1st pass
	grep ^rpool /proc/mounts | sort -r | while read ZFS X T; do
		[[ ${ZFS} == 'rpool/ROOT/linux' || ${ZFS} == 'rpool' ]] && continue
		[[ ${ZFS} == 'rpool/ROOT/linux/var' ]] && umount $X && continue
		${DRY} zfs unmount "${ZFS}" || { [[ -n $X ]] && ls -al "$X" ; }
	done
	# 2nd pass with rpool (rootfs gets automatically umounted)
	${DRY} zfs unmount rpool || ls -al "$X"

	# cleanup mountpoints just in case
	for X in ~(N)${TMP_ROOT}/rpool/* ${TMP_ROOT}/rpool \
		${TMP_ROOT}/var{/share,} \
		~(N)${TMP_ROOT}/local/home/* ${TMP_ROOT}/local/home /target/local
	do
		[[ -e $X ]] || continue
		${DRY} rmdir "$X" || { ls -al "$X" ; sleep 300; }
	done
	${DRY} zpool export rpool
}

function mountTarget {
	umountTarget
	Log.info "$0: Flansche ${TMP_ROOT} an ..."
	typeset X=${ zpool status rpool 2>/dev/null; } ZFS A \
		PEFI=${DEV%${PPFX}2}${PPFX}1
	unset POSIXLY_CORRECT
	if [[ -z $X ]]; then
		${DRY} zpool import -N -f -R ${TMP_ROOT} rpool
		X=${ zpool status rpool 2>/dev/null; }
	fi
	[[ -z $X ]] && Log.fatal "Pool 'rpool' gibt es nicht - Abbruch." && return 9
	${DRY} zfs mount rpool/ROOT/linux
	[[ -d ${TMP_ROOT}/var ]] || mkdir ${TMP_ROOT}/var
	${DRY} mount -t zfs rpool/ROOT/linux/var ${TMP_ROOT}/var
	[[ -d ${TMP_ROOT}/boot/efi ]] || ${DRY} mkdir -p ${TMP_ROOT}/boot/efi
	${DRY} mount ${PEFI} ${TMP_ROOT}/boot/efi
	${DRY} mkdir ${TMP_ROOT}/{dev,proc,sys} 2>/dev/null
	${DRY} mount --bind /dev ${TMP_ROOT}/dev
	${DRY} mount --bind /proc ${TMP_ROOT}/proc
	${DRY} mount --bind /sys ${TMP_ROOT}/sys

	ZFS="rpool/${GZ}/local/home/admin"
	while [[ ${ZFS} != 'rpool' ]]; do
		A+=( "$ZFS" )
		ZFS=${ZFS%/*}
	done
	set -s rpool ${A[@]}
	for X ; do
		${DRY} zfs mount $X
	done
	${DRY} chown 101:10 ${TMP_ROOT}/local/home/admin
	export POSIXLY_CORRECT=1
}

function runBootstrap {
	Log.info "$0: Starte debootstrap ..."
	# Bootstrapping Ubuntu noble miniroot ...
	${DRY} sh -x /usr/sbin/debootstrap --verbose --components=main,universe \
		--arch=amd64 --include=${PKGS} --keep-debootstrap-dir \
		--exclude=libnss-systemd \
		${OS_REL} ${TMP_ROOT} http://de.archive.ubuntu.com/ubuntu
	[[ -x ${TMP_ROOT}/bin/bash ]]
}

function saveOrig {
	typeset F="$1"
	[[ -e $F ]] || return 0
	[[ -e ${F}.orig ]] || ${DRY} cp -p "$F" "${F}.orig"
}

function postBootstrap {
	Log.info "$0: Wende post bootstrap fixes an ..."
	[[ -d ${TMP_ROOT}/etc ]] || ${DRY} mkdir -p ${TMP_ROOT}/etc

	saveOrig ${TMP_ROOT}/etc/adduser.conf
	[[ -f /etc/adduser.conf ]] && \
		${DRY} cp -p /etc/adduser.conf ${TMP_ROOT}/etc/

	saveOrig ${TMP_ROOT}/etc/login.defs ]] && \
	[[ -f /etc/login.defs ]] && \
		${DRY} cp -p /etc/login.defs ${TMP_ROOT}/etc/

	# systemd-resolved is crap => rely on GNU libc which does the right things
	# and make it as dumb as like systemd-resolved by redirecting it to this
	# junk.
	[[ -d /usr/share/doc/libnss-systemd ]] &&
		${DRY} chroot ${TMP_ROOT} /usr/bin/dpkg -P libnss-systemd
	# Too many arguments fix:
	${DRY} sed -i -e '/bootctl update/ s/bootctl.*/bootctl --graceful update/' \
		-e '/bootctl install/ { s/install //; s/=auto/=auto install/; }' \
		${TMP_ROOT}/var/lib/dpkg/info/systemd-boot.postinst
	# Don't run twice - same file as above
	${DRY} rm -f ${TMP_ROOT}/etc/kernel/post{inst,rm}.d/zz-systemd-boot
	# kvm bullshit
	${DRY} sed -i -e '/ kvm / s/^/#/' \
		${TMP_ROOT}/usr/lib/tmpfiles.d/static-nodes-permissions.conf

	if [[ -d ${TMP_ROOT}/debootstrap ]]; then
		${DRY} rm -rf ${TMP_ROOT}/var/log/debootstrap
		${DRY} mv ${TMP_ROOT}/debootstrap ${TMP_ROOT}/var/log/
		${DRY} rm -f ${TMP_ROOT}/var/log/debootstrap.log
	fi

	cat >/tmp/sources.list<<EOF
deb http://de.archive.ubuntu.com/ubuntu ${OS_REL} main restricted universe multiverse
deb http://de.archive.ubuntu.com/ubuntu ${OS_REL}-updates main restricted universe multiverse
deb http://security.ubuntu.com/ubuntu ${OS_REL}-security main restricted universe multiverse
EOF
	saveOrig ${TMP_ROOT}/etc/apt/sources.list
	${DRY} cp /tmp/sources.list ${TMP_ROOT}/etc/apt/sources.list

	typeset X=${ADD_REPO##*://}
	cat >/tmp/csmd.pref<<EOF
Explanation: _Always_ prefer packages from our local pkg repo even if the
Explanation: package has a lower version than the one in the distro repo!
Package: *
Pin: origin "${X%%/*}"
Pin-Priority: 999
EOF
	${DRY} cp /tmp/csmd.pref ${TMP_ROOT}/etc/apt/preferences.d/csmd 
	${DRY} chroot ${TMP_ROOT} /usr/bin/systemctl set-default multi-user.target

	print 'vm.swappiness=10' >/tmp/20-swapiness.conf
	${DRY} cp /tmp/20-swapiness.conf ${TMP_ROOT}/etc/sysctl.d/
}

function addPkgs {
	Log.info "$0: Installiere für GZ weitere essentielle Pakete: ${ADD_PKGS}"

	print "deb [trusted=yes] ${ADD_REPO} ${OS_VERS}/" >/tmp/cmsd
	${DRY} cp /tmp/cmsd ${TMP_ROOT}/etc/apt/sources.list.d/csmd.list
	${DRY} chroot /target /usr/bin/apt update
	${DRY} chroot /target /usr/bin/apt install -y ${ADD_PKGS}
}

function rmPkgs {
	Log.info "$0: Schmeiße unnötige Pakete weg: ${RM_PKGS}"
	[[ -e /target/var/lib/dpkg/info/sudo.prerm ]] && \
	${DRY} sed -i -e '/check_password;/ d' /target/var/lib/dpkg/info/sudo.prerm
	(( USE_GRUB )) || RM_PKGS+=" ${GRUB_PKGS}"
	${DRY} chroot /target \
		/usr/bin/apt purge --allow-remove-essential -y ${RM_PKGS}
	${DRY} chroot /target /usr/bin/apt -y autoremove
}

function updateTarget {
	Log.info "$0: Aktualisiere die Installation ..."
	#Installing miniroot updates ...
	#ln -s /bin/true ${TMP_ROOT}/usr/sbin/adduser
	${DRY} chroot /target /usr/bin/apt dist-upgrade -y
	[[ ! -e ${TMPROOT}/var/lib/apt/extended_states ]] && \
		${DRY} cp -a /var/lib/apt/{extended_states,lists,mirrors,periodic} \
			${TMPROOT}/var/lib/apt/
}

function fixGrub {
	Log.info "$0: Fixe grub installation ..."
	typeset MID_OLD=$(</etc/machine-id) MID_NEW=$(<${TMP_ROOT}/etc/machine-id)
	typeset -A KERNLS
	typeset D F K X C TTY A
	integer T
	# strato-kvm uses tty1 as serial console
	A=( ${ cat /proc/cmdline ; } )
	for X in ${A[@]} ; do
		[[ ${X:0:8} == 'console=' ]] && TTY=${X:8} && break
	done
	if [[ -z ${TTY} ]]; then
		ps -N --ppid=2 -o tty,pid,ppid,cmd --sort=+user,+pid | while read X ; do
			[[ $X == *subiquity\ --serial* ]] || continue
			A=( ${ print -- $X ; } )
			[[ ${A:0:3} == 'tty' ]] && TTY="$A"
		done
	fi
	typeset GRUB_TIMEOUT='30' GRUB_TIMEOUT_STYLE='menu' \
		GRUB_DISABLE_OS_PROBER='true' GRUB_TERMINAL='console' \
		GRUB_CMDLINE_LINUX_DEFAULT="net.ifnames=0 console=${TTY:-tty1} systemd.unified_cgroup_hierarchy=1 swapaccount=1 noresume crashkernel=auto bootdegraded=true zdirs=/dev/chassis/SYS,/dev debug=y"
	if (( ! USE_GRUB )); then
		for D in /etc/grub.d /etc/default/grub.d /boot/efi/grub /boot/grub; do
			[[ -h ${TMP_ROOT}/$D ]] && rm -f ${TMP_ROOT}/$D
			[[ -d ${TMP_ROOT}/$D ]] && rm -rf ${TMP_ROOT}/$D
		done
	fi

	# cleanup old crap - old kernels are gone so remove all entries
	${DRY} rm -rf ${TMP_ROOT}/boot/efi/${MID_OLD} ${TMP_ROOT}/boot/efi/EFI \
		${TMP_ROOT}/boot/efi/loader/entries/${MID_OLD}-*.conf
	${DRY} chown root:staff ${TMP_ROOT}/boot/efi
	${DRY} chmod 0750 ${TMP_ROOT}/boot/efi
	${DRY} chroot ${TMP_ROOT} /usr/bin/bootctl install

	${DRY} cp ${SDIR}/update-efi ${TMP_ROOT}/usr/sbin/
	for F in ${TMP_ROOT}/boot/initrd.img-*-generic ; do
		K=${F##*/}
		K=${K:11}
		KERNLS[$K]="${F:${#TMP_ROOT}}"
		# 1st we need to populate the UEFI entries, so that adjustGrub finds it
		${DRY} chroot ${TMP_ROOT} /usr/sbin/update-efi -a "$K"
	done
	for F in ~(N)${TMP_ROOT}/etc/default/grub.d/*.cfg ; do
		. "$F"
	done
	K="root=ZFS=rpool/ROOT/linux ro ${GRUB_CMDLINE_LINUX_DEFAULT}"
	K+=" crashkernel=384M-2G:64M,2G-16G:128M,16G-128G:256M,128G-1024G:512M,1024G-:768M"
	for F in ~(N)${TMP_ROOT}/boot/efi/loader/entries/${MID_NEW}-*.conf ; do
		${DRY} sed -i -e "/^options/ s|^.*|options    ${K}|" "$F"
	done

	# make sure update-initramfs updates /boot/efi/$machineId/$rel/initrd
	F='/tmp/efi'
	print '#!/bin/bash\n/usr/sbin/update-efi -a "$1" -k ${2%/*}' >"$F"
	${DRY} cp "$F" "${TMP_ROOT}/etc/initramfs/post-update.d/efi"
	${DRY} chmod 0755 "${TMP_ROOT}/etc/initramfs/post-update.d/efi"
	# and reduce miniroot to ~ 20%
	${DRY} sed -i.orig -e '/^MODULES=/ s/=.*/=dep/' \
		${TMP_ROOT}/etc/initramfs-tools/initramfs.conf

	${DRY} cp ${SDIR}/{003_mvGrub2efi.sh,log.kshlib,42_custom} \
		${TMP_ROOT}/var/tmp/
	unset POSIXLY_CORRECT
	[[ -d ${TMP_ROOT}/etc/grub.d ]] && \
		${DRY} chroot ${TMP_ROOT} /var/tmp/003_mvGrub2efi.sh -x adjustGrub

	F="${TMP_ROOT}/boot/efi/loader/loader.conf"
	while read -A X ; do
		[[ $X == 'timeout' ]] && T=${X[1]}
		[[ $X == 'console-mode' ]] && C=${X[1]}
	done<"$F"
	X=
	(( T < 5 )) && X='timeout 30'
	[[ -z $C ]] && X+='\nconsole-mode keep'
	[[ -z $X ]] && return 0
	${DRY} sed -i -e '/^timeout/ d' "$F"
	if [[ -n ${DRY} ]]; then
		${DRY} print "$X >> $F"
		return 0
	fi
	print "$X" >>"$F"
}


function fixUidGids {
	Log.info "$0: Wende fixUidGids.sh an ..."
	typeset F='/var/tmp/fixUidGids.sh'
	${DRY} wget -O ${TMP_ROOT}/$F http://pkg.cs.ovgu.de/intern/fixUidGids.sh
	${DRY} chmod 0755 ${TMP_ROOT}/$F
	${DRY} chroot ${TMP_ROOT} "$F"
	# make sure systemd does not re-create unneeded/dumb/junk accounts
	F="${TMP_ROOT}/etc/sysusers.d"
	[[ -d $F ]] || mkdir -p "$F"
	for F in ~(N)${TMP_ROOT}/usr/lib/sysusers.d/*.conf ; do
		ln -sf /dev/null ${TMP_ROOT}/etc/sysusers.d/${F##*/}
	done
}

function addAdmin {
	Log.info "$0: Lege admin home an ..."
	print 'admin *,default:root' >${TMP_ROOT}/etc/root.conf
	chmod 0600 ${TMP_ROOT}/etc/root.conf

	# nach fixUidGids()
	# Per Konvention
	${DRY} chroot ${TMP_ROOT} /usr/sbin/adduser --system --uid 101 --gid 10 \
		--comment Administrator --home /local/home/admin --no-create-home \
		--shell /usr/bin/tcsh --disabled-password admin
	[[ -s /tmp/admin.txz ]] || \
		wget -O /tmp/admin.txz http://pkg.cs.ovgu.de/intern/admin.txz
    cd ${TMP_ROOT}/local/home || return 99

	xz -dc /tmp/admin.txz |tar xvf -
    chown -R 101:10 admin
	typeset P=${PWD}
	cd ~-
	typeset F='.ssh/authorized_keys2'
	[[ -s ~admin/$F ]] && cp ~admin/$F $P/admin/$F && return 0
	[[ -s /root/$F ]] && cp /root/$F $P/admin/$F && return 0

	return 1
}

function fixBootd {
	Log.info "$0: Starte bootd-update.sh ..."
	${DRY} cp ${SDIR}/bootd-update.sh ${TMP_ROOT}/var/tmp/
	${DRY} chroot ${TMP_ROOT} /var/tmp/bootd-update.sh
}

function setupNetwork {
	Log.info "$0: Setze /etc/systemd/network/ auf ..."
	typeset DST="/tmp/network"
	rm -rf "${DST}"
	mkdir ${DST}

	print '# 10-bridges.link
# Fix NO-CARRIER problem for etherstubs
[Match]
Type=bridge

[Link]
MACAddressPolicy=none
'		>${DST}/10-bridges.link

	typeset -A IP4 IP6
	typeset A L KEY VAL VNIC PHY_MAC PCI POLICY='MACAddressPolicy=persistent' GW
	integer USE_PHY_MAC=0
	typeset VIRT_MAC='00:80:41:' LL_IP GZ_VNIC SEARCH
	networkctl status | while read -A L ; do
		[[ -z $L ]] && break
		VAL=
		if [[ -z ${GW} && $L == 'Gateway:' ]]; then		# one GW is sufficient
			VAL="${L[1]}"
			VNIC="${L[3]}"
			KEY='GW'
		elif [[ $L == 'DNS:' ]]; then
			VAL="${L[1]}"
			KEY='NS'
		elif [[ $L == 'Search' ]]; then
			KEY='SEARCH'
			VAL="${L[2]}"
		elif [[ ${L: -1:1} == ':' || ${L[1]} == 'Interfaces:' ]]; then
			KEY=
			continue
		fi
		[[ -z ${KEY} ]] && continue
		[[ -z ${VAL} ]] && VAL="$L"
		[[ ${VAL} == *:* ]] && IP6[${KEY}]+=" ${VAL}" || IP4[${KEY}]+=" ${VAL}"
	done
	[[ -z ${VNIC} ]] && Log.fatal "Konnte VNIC nicht bestimmen." \
		'Mußt /etc/systemd/network/ selber aufsetzen.' && return 1

	PCI=${ udevadm info -q property --property=ID_PATH --value /sys/class/net/${VNIC} ; }
	PHY_MAC=$(</sys/class/net/${VNIC}/address)
	LL_IP=${ printf "fe80::%x:%xff:fe%x:%x" \
		16#${PHY_MAC:3:2} 16#${PHY_MAC:6:2} 16#${PHY_MAC:9:2} \
		16#${PHY_MAC:12:2}${PHY_MAC:15:2}; }
	L=( ${ ip -4 -br a show ${VNIC} ; } )
	IP4[IP]=${L[2]}
	L=( ${ ip -6 -br a show ${VNIC} ; } )
	IP6[IP]=${L[2]}
	[[ -z ${IP6[IP]} ]] && IP6[IP]="${LL_IP}"
	L="${IP4[IP]%/*}"
	A=( ${L//./ } )
	KEY=${ printf "%02x:%02x:00" ${A[2]} ${A[3]} ; }
	VIRT_MAC+=${KEY}
	# Falls die IP nen CIDR mit /32 hat (single IP network), dann gehen wir
	# davon aus, daß es sich um eine Strato/... KVM handelt und das vNIC der
	# Zone die dem phys. Gerät zugeteilte Adresse benutzen muß (alles andere
	# filtert der Provider weg). Ergo bekommt das phy. Gerät unseren default
	# und die GZ-vNIC die vom phys. Gerät. Könnten theoret. die Adresse auch
	# direkt drauf konfigurieren, aber so funktionieren unsere trunk basierten
	# Skripte ohne Änderung weiter.
	[[ ${GZ} == *[0-9] ]] && GZ_VNIC="${GZ}_0" || GZ_VNIC="${GZ}0"
	if [[ ${IP4[IP]: -3:3} == '/32' ]]; then
		USE_PHY_MAC=1
		POLICY="MACAddress=${VIRT_MAC}"
	fi
	if [[ -z ${IP4[SEARCH]} ]]; then
		VAL=${ resolvectl domain ${VNIC} ; }
		X=${VAL%: *}
		if [[ -n ${.sh.match:2} ]]; then 
			IP4[SEARCH]="${.sh.match:1}"
		else
			resolvectl domain | while read VAL ; do
				X=${VAL%: *}
				[[ -n ${.sh.match:2} ]] && IP4[SEARCH]+="${.sh.match:1}"
			done
		fi
	fi
	[[ -n ${IP[2]} ]] && IP4[IP]=${IP[2]}
	[[ -n ${GZ} ]] && print "${GZ}" >${TMP_ROOT}/etc/hostname
	A=( ${IP4[SEARCH]} )
	print "${IP4[IP]%%/*}\t${GZ}.$A ${GZ}" >>${TMP_ROOT}/etc/hosts
	X=${IP4[IP]%/*}
	cat >${DST}/10-mb0.link<<EOF
# 10-mb0.link
[Match]
Path=${PCI}
#Driver=virtio_net
#MACAddress=${PHY_MAC}

[Link]
Name=mb0
${POLICY}
EOF
	cat >${DST}/25-mb0-2-vlans+vnics.network<<EOF
# 25-mb0-2-vlans+vnics.network
[Match]
Name=mb0
#Name=${VNIC}

[Link]
ARP=false

[Network]
LinkLocalAddressing=no
LLMNR=false
IPv6AcceptRA=no
LLDP=no
MACVLAN=${GZ_VNIC}
DHCP=no
EOF

	L=${VIRT_MAC} A=${PHY_MAC}
	(( USE_PHY_MAC )) && L=${PHY_MAC} A=${VIRT_MAC}
	cat >${DST}/40-${GZ_VNIC}.netdev<<EOF
# 40-${GZ_VNIC}.netdev
[NetDev]
Name=${GZ_VNIC}
Kind=macvlan
#MACAddress=$A
MACAddress=$L

[MACVLAN]
Mode=bridge
EOF

	L= A=( ${IP4[GW]} )
	GW="$A"
	A="Gateway=${GW}"	# sometimes there are more than a single IP here
	(( USE_PHY_MAC )) && A=  L='[Route]
Destination='"${IP4[IP]}"'
Scope=link

[Route]
Destination=0.0.0.0/0
Gateway='"${GW}"'
GatewayOnLink=yes
'

	
	cat >${DST}/40-${GZ_VNIC}.network<<EOF
# 40-${GZ_VNIC}.network
[Match]
Name=${GZ_VNIC}

[Network]
LinkLocalAddressing=no
LLMNR=false
IPv6AcceptRA=no
LLDP=no
Address=${IP4[IP]}
$A
Domains=${IP4[SEARCH]:1}
DNS=${IP4[NS]:1} ${IP6[NS]:1}

$L
# alternativ
#DHCP=ipv4
# ${IP6[IP]}
#LinkLocalAddressing=ipv6
#DNS=${IP4[NS]:1}
#KeepConfiguration=true
#
#[DHCP]
#ClientIdentifier=mac
#RouteMetric=100
#UseMTU=true
EOF
	${DRY} cp ${DST}/* ${TMP_ROOT}/etc/systemd/network/
	chroot ${TMP_ROOT} /usr/bin/systemctl enable systemd-networkd
}

function fixLogins {
	Log.info "$0: Fixe admin und root account und server ssh setup ..."
	typeset F="${TMP_ROOT}/root/.ssh" L APW RPW
	if [[ -s ${TMP_ROOT}/local/home/admin/.ssh/authorized_keys2 ]]; then
		${DRY} cp ${TMP_ROOT}/local/home/admin/.ssh/authorized_keys2 ${F}/
	elif [[ -s ~admin/.ssh/authorized_keys2 ]]; then
		${DRY} cp ~admin/.ssh/authorized_keys2 ${F}/
	elif [[ -s /root/.ssh/authorized_keys2 ]]; then
		${DRY} cp /root/.ssh/authorized_keys2 ${F}/
	elif [[ -s ~installer/.ssh/authorized_keys ]]; then
		${DRY} cp ~installer/.ssh/authorized_keys ${F}/
	else
		Log.fatal 'Keine .ssh/authorized_keys2 gefunden. Mußt du selbst' \
			"nach '$F/' bzw. '${TMP_ROOT}/local/home/admin/.ssh/' kopieren."
	fi
	APW=
	while read L ; do
		[[ ${L:0:10} == 'installer:' ]] || continue
		L=${L:10}
		APW=${L%%:*}
	done</etc/shadow
	if [[ -n ${APW} && ${APW} != *\** ]]; then
		RPW="${APW}"
	else
		APW="${ADM_PW}" RPW="${ROOT_PW}"
	fi
	F="${TMP_ROOT}/etc/shadow"
	${DRY} sed -i -re "/^admin:/ s|^admin:[^:]+:|admin:${APW}:|" "$F"
	Log.warn "Bitte Passwort für Nutzer 'admin' ändern!!!"
	${DRY} sed -i -re "/^root:/ s|^root:[^:]+:|root:${RPW}:|" "$F"
	Log.warn "Bitte Passwort für Nutzer 'root' ändern!!!"
	F='/tmp/defaults.conf'
	cat >$F<<EOF
PermitRootLogin without-password
X11UseLocalhost no 
AllowUsers root admin
EOF
	${DRY} cp $F ${TMP_ROOT}/etc/ssh/sshd_config.d/

	F='/tmp/rsa.conf'
	cat >$F<<EOF
PubkeyAcceptedAlgorithms +ssh-rsa
HostKeyAlgorithms +ssh-rsa
EOF
	${DRY} cp $F ${TMP_ROOT}/etc/ssh/sshd_config.d/
}

function createFstab {
	typeset PEFI=${DEV%${PPFX}2}${PPFX}1
	Log.info "$0: Erstelle /etc/fstab ..."
	cat >${TMP_ROOT}/etc/fstab<<EOF
tmpfs			/tmp	tmpfs	defaults,size=1g	0 0
rpool/ROOT/linux/var	/var	zfs	defaults	0 0
${PEFI}	/boot/efi	vfat	defaults	0 0
/dev/zvol/rpool/swap	none	swap	defaults	0 0
#//myprinter/file_share  /media/toshi    cifs    noauto,users,noserverino,guest,rw,noexec,dir_mode=0775,file_mode=0664,gid=1234,uid=5678 0 0
EOF

}

function updateMiniroot {
	Log.info "$0: Aktualisiere Miniroots ..."
	unset POSIXLY_CORRECT
	typeset F=/var/tmp/update-miniroot
	cat >${TMP_ROOT}/$F<<EOF
#!/bin/sh
unset POSIXLY_CORRECT
/usr/sbin/update-initramfs -c -k all
EOF
	chmod 755 ${TMP_ROOT}/$F
	${DRY} chroot ${TMP_ROOT} $F
}

function setupConsKeyboard {
	Log.info "$0: Erstelle Tastatur-Setup-Konfigs ..."
	print '# KEYBOARD CONFIGURATION FILE

# Consult the keyboard(5) manual page.

XKBMODEL="pc105"
XKBLAYOUT="de"
XKBVARIANT="nodeadkeys"
XKBOPTIONS=""

BACKSPACE="guess"
'		>/tmp/keyboard
	${DRY} cp /tmp/keyboard ${TMP_ROOT}/etc/default/

	print '# CONFIGURATION FILE FOR SETUPCON

# Consult the console-setup(5) manual page.

ACTIVE_CONSOLES="/dev/tty[1-6]"

CHARMAP="UTF-8"

CODESET="guess"
FONTFACE="Fixed"
FONTSIZE="8x16"

VIDEOMODE=

# The following is an example how to use a braille font
# FONT='lat9w-08.psf.gz brl-8x8.psf'
'		>/tmp/console-setup
	${DRY} cp /tmp/console-setup ${TMP_ROOT}/etc/default/
}

typeset -l GZ

function checkGZname {
	typeset -n GZ=$1
	[[ -z ${GZ} && $2 == 'kvm' ]] && GZ="${DEFAULT_GZ_NAME}"
	if [[ -z ${GZ} ]]; then
		ip route | while read -A L ; do
			[[ $L == 'default' ]] || continue
			A=( ${ getent hosts ${L[8]}; } )
			[[ $A == ${L[8]} ]] || continue
			[[ -n ${A[1]} ]] && GZ=${A[1]%%.*}
			(( ${#GZ} < 16 )) && [[ ${GZ} =~ ^[a-z][-a-z0-9_]*$ ]] && break
		done
		[[ -n ${GZ} ]] && Log.info "Using GZ name '${GZ}'."
	fi
	if (( ${#GZ} > 16 )) || [[ ! ${GZ} =~ ^[a-z][-a-z0-9_]*$ ]]; then
		Log.fatal 'Ungültiger nodename - exiting.'
		return 1
	fi
	return 0
}

function getPartPrefix {
	typeset -n PFX=$1
	typeset FDEV P="$2"

	FDEV=${P%2}
	if [[ -z ${.sh.match} ]]; then
		Log.fatal "${DEV} zeigt nicht auf Partition 2."
		return 1
	fi
	[[ ${FDEV: -1:1} == 'p' ]] && FDEV=${FDEV%p} PFX='p' || PFX=
	if [[ ! -b ${FDEV} ]]; then
		Log.fatal "Datenträger '${FDEV}' ist kein Blockgerät."
		return 3
	fi
	return 0
}

function doMain {
	typeset VM=${ systemd-detect-virt 2>/dev/null; }

	# und da Steinzeit-Strato noch immer legacy boot macht
	if [[ -z ${USE_GRUB} ]]; then
		[[ ${VM} == 'kvm' ]] && USE_GRUB=1
	fi
	[[ ${USE_GRUB} == '1' ]] && PKGS+=',grub-pc'
	if [[ ${VM} == 'lxc' ]]; then
		[[ -n ${NGZ_PKGS} ]] && PKGS+=",${NGZ_PKGS}"
		[[ -n ${NGZ_RM_PKGS} ]] && RM_PKGS+=" ${NGZ_RM_PKGS}"
	fi
	checkGZname GZ ${VM} || return 99
	getPartPrefix PPFX ${DEV} || return 98
	if [[ -n ${EXEC} ]]; then
		${EXEC}
		return $?
	fi
	mkZfs || return 97
	mountTarget
	installDebootstrap
	runBootstrap || return 97
	# debootstrap umounted Kram, also sicher gehen
	mountTarget
	postBootstrap
	addPkgs
	updateTarget
	fixBootd
	rmPkgs

	fixUidGids
	addAdmin
	fixGrub
	setupNetwork
	fixLogins
	createFstab
	setupConsKeyboard
	updateMiniroot
	umountTarget
	Log.info "'${TMP_ROOT}'-Installation beendet und kann genutzt werden." \
		'Du solltest jetzt mit einem "reboot" weitermachen und dich als' \
		"'admin' auf dieser Kister per ssh anmelden. Mit '+ passwd root'" \
		"kannst du ein neues Paßwort für root setzen. Analog für 'admin' etc."
}

function showUsage {
	[[ -n $1 ]] && X='-?' ||  X='--man'
	getopts -a ${PROG} "${ print ${USAGE} ; }" OPT $X
}

USAGE="[-?${VERSION}"' ]
[-copyright?Copyright (c) 2026 Jens Elkner. All rights reserved.]
[-license?CDDL 1.0]
[+NAME?'"${PROG}"' - Linux install via debootstrap.]
[+DESCRIPTION?Das Skript installiert debootstrap, das Miniroot nach '"${TMP_ROOT}"', löscht alle überflüssigen Pakete und aktualisiert abschließend die Installation. Das Paßwort bzw. der entsprechende Hash für den Nutzer \broot\b und \badmin\b wird dabei auf den gleichen Wert vom Nutzer \binstaller\b des laufenden Systems gesetzz, soweit es diesen gibt und selbiger ok aussieht, anderenfalls mit in diesem Skript hinterlegten (\bPW_ADM\b, \bPW_ROOT\b) ersetzt.]
[h:help?Print this help and exit.]
[F:functions?Print a list of all functions available.]
[T:trace]:[functionList?A comma separated list of functions of this script to trace (convinience for troubleshooting).] 
[+?]
[G:no-grub?Grub-Bootmanager und -Fixes nicht installieren.]
[g:grub?Erzwinge die Installation vom Grub-Bootmanager und modifiziere das setup so, daß dieser mit dem systemd-bootd setup synchronisiert wird. Per default versucht das script herauszufinden, ob es auf einer VM läuft. Wenn ja, wird diese Option automatisch aktiviert (kann aber mit der Option -G wieder deaktiviert werden).]
[N:nodename]:[name?Den nodename der installierten Linux-Instanz auf \aname\a setzen. Wird die Option nicht angegeben, wird auf einer KVM \b'"${DEFAULT_GZ_NAME}"'\b verwendet, anderenfalls der aktuelle nodename.]
[n:dry?Dry mode aktivieren, d.h. nur anzeigen, welche Befehle aufgerufen werden würden, aber diese nicht wirklich ausführen.]
[p:partition]:[device?Der Pfad für die ZFS-Partition auf der Linux installiert werden soll. Es wird immer erwartet, daß dies die Nummer 2 des jeweiligen Gerätes ist. Die Partition 1 des gleichen Gerätes sollte die EFI-Partition sein. Default: '"${DEV}"']
[x:exec]:[fname?Nur die angegebene Funktion \afname\a ausführen und script beenden.]
'
X="${ print ${USAGE} ; }"
DRY= EXEC= USE_GRUB= NDEV= PPFX=
while getopts "${X}" OPT ; do
	case ${OPT} in
		h) showUsage ; exit 0 ;;
		T)	if [[ ${OPTARG} == 'ALL' ]]; then
				typeset -ft ${ typeset +f ; }
			else
				typeset -ft ${OPTARG//,/ }
			fi
			;;
		F) typeset +f && exit 0 ;;
		N) GZ=${OPTARG} ;;
		G) USE_GRUB=0 ;;
		g) USE_GRUB=1 ;;
		n) DRY='print -- ' ;;
		p) NDEV=${OPTARG} ;;
		x) EXEC=${OPTARG} ;;
		*) showUsage 1 ; exit 1 ;;
	esac
done
[[ -n ${NDEV} ]] && DEV="${NDEV}"

X=$((OPTIND-1))
shift $X && OPTIND=1
unset X NDEV

doMain "$@"
