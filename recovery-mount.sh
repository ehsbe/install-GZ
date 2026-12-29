#!/bin/ksh93

DEFAULT_ROOT='/target'
ROOT_ZFS='rpool/ROOT/linux'

DEFAULT_DEV='/dev/vda'

typeset -r VERSION='1.0' FPROG=${.sh.file} PROG=${FPROG##*/} SDIR=${.sh.file%/*}

function doMount {
	typeset ROOT="$1"

	[[ -z ${DEV} ]] && DEV=${DEFAULT_DEV}
	lsblk -dn | while read -A L ; do
		[[ ${DEV} == /dev/$L ]] || continue
		[[ -b ${DEV}1 ]] && DEV+=1 || DEV+=p1
	done
	[[ -b ${DEV} ]] || print -u2 "WARNUNG: EFI-Device '${DEV}' gibt es nicht."

	[[ -d /etc/exports.d ]] || mkdir /etc/exports.d 2>/dev/null		#egal

	[[ -x /usr/sbin/zpool ]] || apt install zfsutils-linux
	zpool import -N -f -R ${ROOT} ${ROOT_ZFS%%/*}
	zfs mount ${ROOT_ZFS}
	mount -t zfs ${ROOT_ZFS}/var ${ROOT}/var
	mount ${DEV} ${ROOT}/boot/efi
	for D in dev proc sys ; do
		[[ -d /target/$D ]] || mkdir /target/$D
		mount --bind /$D ${ROOT}/$D
	done
	zfs mount -a
}

function doUmount {
	typeset ROOT="$1"
	zfs umount -a
	for D in sys proc dev; do
		umount ${ROOT}/$D
	done
	umount ${ROOT}/boot/efi
	umount ${ROOT}/var
	sync
	zfs umount ${ROOT_ZFS}
	zpool export ${ROOT_ZFS%%/*}
}

function showUsage {
	[[ -n $1 ]] && X='-?' ||  X='--man'
	getopts -a ${PROG} "${ print ${USAGE} ; }" OPT $X
}

function doMain {
	(( ! DO_MOUNT )) && { showUsage 1; return 0; }
	if (( DO_MOUNT == 1 )); then
		doMount "${DST}"
	else
		doUmount "${DST}"
	fi
}

USAGE="[-?${VERSION}"' ]
[-copyright?Copyright (c) 2026 Jens Elkner. All rights reserved.]
[-license?CDDL 1.0]
[+NAME?'"${PROG}"' - Kleines Script, daß Linux boot env an- und abflanscht.]
[+DESCRIPTION?Je nach  \b-m\b (mount) oder \b-u\b (umount) wird der ZFS pool \brpool\b importiert mit einem temporären root mountpoint importiert (default: '"${DEFAULT_ROOT}"') und \brpool/ROOT/linux\b, \brpool/ROOT/linux/var\b, \b/dev/vda1\b und übrige ZFS ein- bzw. ausgehangen und ggf. der zpoool exportiert. Vollständigerweise werden ebenso /{dev,proc,sys} des hosts per bind mount angebunden, so daß das boot environment per \bchroot '"${DEFAULT_ROOT}"' /bin/bash\b nutzbar sein sollte.]
[h:help?Print this help and exit.]
[F:functions?Print a list of all functions available.]
[T:trace]:[functionList?A comma separated list of functions of this script to trace (convinience for troubleshooting).]
[+?]
[e:efi-part]:[path?Pfad zur relevanten EFI-Partition oder Datenträger. Wird
nur der Pfad zum Datenträger angegeben, wird vorrausgesetzt, daß die Partition
mit der Nummer 1 die EFI-Partition ist. Default: '"${DEFAULT_DEV}"']
[m:mount?\brpool\b importieren und alle relevanten mounts einhängen.]
[u:umount?Alle relevanten mounts aushängen und \brpool\b exportieren.]
[r:root]:[path?Nutze \apath\a anstatt '"${DEFAULT_ROOT}"' als temporäres root Verzeichnis.]
'
X="${ print ${USAGE} ; }"
integer DO_MOUNT=0
DST="${DEFAULT_ROOT}" DEV=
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
		e) DEV=${OPTARG} ;;
		m) DO_MOUNT=1 ;;
		u) DO_MOUNT=2 ;;
		r) DST="${OPTARG}" ;;
		*) showUsage 1 ; exit 1 ;;
	esac
done

X=$((OPTIND-1))
shift $X && OPTIND=1
unset X

doMain "$@"
