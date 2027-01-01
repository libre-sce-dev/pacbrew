# Sourced by each PKGBUILD: sets SDK and TOOLCHAIN for the console in PACBREW_PLATFORM

# Not exported, as the makefiles of some libraries may have a PLATFORM of their own
PLATFORM="${PACBREW_PLATFORM:-}"

export LIBRE_SCE_SDK="${LIBRE_SCE_SDK:-/opt/libre-sce-sdk}"
SDK="${LIBRE_SCE_SDK}"

case "${PLATFORM}" in
    ps4)
	TOOLCHAIN="${SDK}/toolchain/orbis.sh"
	;;
    ps5)
	TOOLCHAIN="${SDK}/toolchain/prospero.sh"
	;;
    *)
	echo "Set PACBREW_PLATFORM to ps4 or ps5, e.g. PACBREW_PLATFORM=ps5 makepkg" >&2
	exit 1
	;;
esac
