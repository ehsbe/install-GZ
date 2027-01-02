#!/bin/ksh93

typeset -r VERSION='1.0' FPROG=${.sh.file} PROG=${FPROG##*/} SDIR=${FPROG%/*}

function showUsage {
	[[ -n $1 ]] && X='-?' ||  X='--man'
	getopts -a ${PROG} "${ print ${USAGE} ; }" OPT $X
}

# Extracted from the packages' usr/share/doc/${PKG}/README.gz:^Driver
FWPKG2MOD=(
[linux-firmware-amd-graphics]='radeon amdgpu isp'
[linux-firmware-amd-misc]='amdxdna amd_pmf'
[linux-firmware-broadcom-wireless]='brcmsmac brcmfmac cypress_firmware'
[linux-firmware-intel-graphics]='atomisp ipu3-imgu intel-ipu6-isys intel-ipu7-isys mei-vsc-hw i915 xe'
[linux-firmware-intel-misc]='e100 ixp4xx-npe isci qat snd_soc_sst_acpi snd_soc_catpt snd_soc_avs snd_intel_sst_core snd_intel_sst_core snd-soc-skl hfi1 ice ish intel_vpu snd-soc-skl'
[linux-firmware-intel-wireless]='iwlwifi btusb ipw2200 ipw2100'
[linux-firmware-marvell-prestera]='prestera'
[linux-firmware-marvell-wireless]='libertas mwl8k mwifiex'
[linux-firmware-mediatek]='rt61pci rt73usb mt7601u rt2800pci rt2860sta rt2800usb rt2870sta btmtk_usb mtk-vpu mtk_scp btmtk mt76x0 mt76x2e mt76x2u mt7615e mt7622 mt7663 mt7915e mt7920 mt7920 mt7921 mt7921 mt7922 mt7922 mt7925 mt7925 mt7988 mt7996e mtk-sof'
[linux-firmware-mellanox-spectrum]='mlxsw_spectrum'
[linux-firmware-misc]="snd-korg1212 snd-maestro3 snd-ymfpci advansys kaweth dvb-ttusb-budget keyspan keyspan_pda emi26 emi62 ti_usb_3410_5052 ti_usb_3410_5052 ti_usb_3410_5052 whiteheat cpia2 vicam io_edgeport io_ti orinoco cassini slicoss cxgb3 cxgb3 cxgb4 acenic tg3 starfire tehuti typhoon yam pcnet_cs 3c589_cs 3c574_cs serial_cs serial_cs smc91c92_cs cx231xx cx23418 cx23885 cx23840 bnx2x: bnx2 dvb-ttpci snd-wavefront usbdux/usbduxfast/usbduxsigma xc4000 xc5000 dib0700 en8811h an8811hb airoha-npu-7581 airoha-npu-7581-mt7996 airoha-npu-7583 s2255drv lgs8gxx ueagle-atm ueagle-atm vxge ti-vpe wl1251 wl12xx wl18xx st_drv tlg2300 vt6656 myri10ge drxk ene-ub6250 s5p-mfc snd-hda-codec-ca0132 rp2 go7007 mxu11x0 mxuport cw1200 rsi xhci-rcar as102 it9135 xhci-tegra tegra-vic liquidio nitrox wilc1000 rk3399-dptx imx-sdma cdns-mhdp fsl-mc mscc-phy meson-vdec inside-secure lt9611uxc wfx wave5 rvu_cptpf amphion cs35l41 cs35l56 cs42l43 cs42l45 nxp-sr1xx btnxpuart amlogic powervr ti-tas2781 ti-tas2783 ti-tas2563 tsse_firmware panthor pcie-rcar-gen4 zd1211rw zd1201 pvrusb2 atmel snd-{echo3g,{darla,gina,layla}{20,24},indigo{,dj,djx,io,iox},mia,mona} snd-asihpi"
[linux-firmware-netronome]='nfp'
[linux-firmware-nvidia-graphics]='nouveau'
[linux-firmware-qlogic]='qla1280 qla2xxx qlogicpti netxen_nic ib_qib qed'
[linux-firmware-qualcomm-graphics]='venus iris adreno qcom_q6v5_pas'
[linux-firmware-qualcomm-misc]='qcom_q6v5_pas qcom_q6v5_mss qcom-sc8280xp qcom-sm8550 qcom-sm8650 qaic qcom-geni-se'
[linux-firmware-qualcomm-wireless]='ath9k_htc ath3k ath10k ath11k ar5523 carl9170 btqca qca wil6210'
[linux-firmware-realtek]='r8712u rtl8192ce rtl8192cu rtl8192se rtl8192de rtl8192du rtl8723e rtl8723be rtl8723de rtl8188ee rtl8821ae rtl8821ae rtl8822be rtw88 rtw89 rtl8192ee rtl8723bs rtl8xxxu r8169 r8152 rt1320 btusb'
)

function getInstalledFwPkgs {
	typeset -n TBD=$1
	dpkg -l | while read STATUS PKG VERS ARCH DESC ; do
		[[ ${PKG} == *-firmware-* ]] || continue
		[[ ${PKG} == nvidia-* ]] && continue	# do not touch nvidia fw pkg
		TBD+=" ${PKG}"
	done
}

function getLoadedMods {
	typeset -n MODS=$1
	while read MOD T ; do
		MODS+=" ${MOD}"
	done</proc/modules
}

function doMain {
	typeset TBD= MODS= KNOWNMODS=
	typeset -A NEED

	getInstalledFwPkgs TBD
	getLoadedMods MODS

	for PKG in ${!FWPKG2MOD[@]} ; do
		KNOWNMODS+=" ${FWPKG2MOD[${PKG}]}"
	done
	KNOWNMODS+=" "
	for M in ${MODS} ; do
		[[ ${KNOWNMODS} == *\ $M\ * ]] || continue
		for PKG in ${!FWPKG2MOD[@]} ; do
			[[ ${FWPKG2MOD[${PKG}]} == *\ $M\ * ]] || continue
			NEED[${PKG}]+=" $M"
		done
	done
	KNOWNMODS=
	for PKG in ${!NEED[@]} ; do
		(( ONLY_NEEDED )) || print "${PKG} (${NEED[${PKG}]:1})"
		KNOWNMODS+=" ${PKG}"
	done
	[[ -z ${KNOWNMODS} ]] && (( ONLY_NEEDED == 0 )) && \
		print 'No modules with an Ubuntu firmware package dependency loaded.'

	KNOWNMODS+=" "
	for PKG in ${TBD} ; do
		[[ ${KNOWNMODS} == *\ ${PKG}\ * ]] || NEED[RM]+=" ${PKG}"
	done
	[[ -n ${NEED[RM]} ]] && print "Purge: ${NEED[RM]}"
}

USAGE="[-?${VERSION}"' ]
[-copyright?Copyright (c) 2026 Jens Elkner. All rights reserved.]
[-license?CDDL 1.0]
[+NAME?'"${PROG}"' - linux kernel firware packes to use]
[+DESCRIPTION?Determines the potentially required linux-firmware* packages for Ubuntu using the list of currently loaded kernel modules.]
[h:help?Print this help and exit.]
[F:functions?Print a list of all functions available.]
[T:trace]:[functionList?A comma separated list of functions of this script to trace (convinience for troubleshooting).] 
[p:purge?Just print the packages not needed, only.]
'
integer ONLY_NEEDED=0
X="${ print ${USAGE} ; }"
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
		p) ONLY_NEEDED=1 ;;
		*) showUsage 1 ; exit 1 ;;
	esac
done

X=$((OPTIND-1))
shift $X && OPTIND=1
unset X

doMain "$@"
