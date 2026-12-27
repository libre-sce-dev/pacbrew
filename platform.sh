# Sourced by each PKGBUILD: sets SDK, TOOLCHAIN and CROSS_PREFIX for the console in CARCH

PLATFORM="${CARCH}"

export LIBRE_SCE_SDK="${LIBRE_SCE_SDK:-/opt/libre-sce-sdk}"
SDK="${LIBRE_SCE_SDK}"

case "${PLATFORM}" in
    ps4)
	TOOLCHAIN="${SDK}/toolchain/orbis.sh"
	CROSS_PREFIX="${SDK}/bin/orbis-"
	;;
    ps5)
	TOOLCHAIN="${SDK}/toolchain/prospero.sh"
	CROSS_PREFIX="${SDK}/bin/prospero-"
	;;
    *)
	echo "Set CARCH to ps4 or ps5, e.g. CARCH=ps5 makepkg" >&2
	exit 1
	;;
esac
