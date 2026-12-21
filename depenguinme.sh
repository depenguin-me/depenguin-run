#!/usr/bin/env bash
#
# depenguinme.sh

# please bump version on change
VERSION="v0.0.23"

# v0.0.23 2026-12-19 bretton depenguin.me
#  Default to 15.2 ISO
#  Adjust HPE apt keys to accommodate new signing keys for HPE packages
#  and trixie installer
#
# v0.0.22 2026-06-24 bretton depenguin.me
#  Default to 15.1 ISO, traditional install, not pkgbase
#
# v0.0.21 2025-12-13 bretton depenguin.me
#  Default to 15.0 ISO, traditional install, not pkgbase
#  Add option to disable KVM acceleration in run.sh parameters (EX44 servers)
#
# v0.0.20 2025-06-22 bretton depenguin.me
#  Default to 14.3 ISO
#
# v0.0.19 2024-12-30 bretton depenguin.me
#  Default to 14.2 ISO
#
# v0.0.18 2024-10-02 bretton depenguin.me
#  Default to 14.1 ISO
#
# v0.0.17 2024-07-31 fh netzkommune.de
#  Add HPE-signing-keys
#
# v0.0.16 2024-03-19 bretton depenguin.me
#  Adjust dependencies for Debian rescue environments, OVH needs genisoimage
#  instead of mkisofs
#
# v0.0.15 2024-01-05 grembo depenguin.me
#  Minor fixes around drive detection
#
# v0.0.14 2023-12-16 bretton depenguin.me
#  Add function to get drives and automatically determine NVME or SD* drives
#
# v0.0.13 2023-12-12 bretton depenguin.me
#  FreeBSD 14.0 release
#
# v0.0.12 2023-09-08 bretton depenguin.me
#  Include package ovmf in DEPS
#
# v0.0.11 2023-05-27 bretton depenguin.me
#  FreeBSD 13.2 release
#
# v0.0.10 2022-08-23 grembo depenguin.me
#  Add IPv6 support, add dependency for kvm-ok, enable qemu monitor socket
#
# v0.0.9  2022-08-13 bretton depenguin.me
#  README updates, switch to unattended bsdinstall process over zfsinstall
#
# v0.0.8  2022-08-11 bretton depenguin.me
#  Remove unnecessary exported variables
#  migrate historical context info from script to changelog
#   2022-07-28
#   due to problems compiling static qemu binary from source we'll use
#   the one referenced in this post
#   https://forums.freebsd.org/threads/installing-freebsd-in-hetzner.85399/post-575119
#   Mirrors
#   - https://support.org.ua/Soft/vKVM/orig/vkvm.tar.gz
#   - https://cdn.rodney.io/content/blog/files/vkvm.tar.gz
#   - https://abcvg.ovh/uploads/need/vkvm-latest.tar.gz
#   - https://depenguin.me/files/vkvm.tar.gz
#   For bios supporting >2TB disks and static qemu above
#   - https://support.org.ua/Soft/vKVM/orig/uefi.tar.gz
#   - https://depenguin.me/files/uefi.tar.gz
#
# v0.0.7  2022-08-11 grembo depenguin.me
#  Only install dependencies if not found
#
# v0.0.6  2022-08-10 bretton depenguin.me
#  Bump qemu memory in options from 1GB to 8GB so tmpfs is large
#  enough to download freebsd install files
#  Add note about sudo to root before install
#
# v0.0.5  2022-08-03 various artists
#
# v0.0.4  2022-08-01  grembo depenguin.me
#  use more official packages
#  add options
#  some cleanup
#
# v0.0.3  2022-07-31  bretton depenguin.me
#  use uefi.bin as bios to enable support of >2TB disks
#  use hardened mfsbsd image and copy in imported keys
#
# v0.0.2  2022-07-30  bretton depenguin.me
#  retrieve and insert ssh key
#
# v0.0.1  2022-07-28  bretton depenguin.me
#  this is a proof of concept with parts to be further developed
#

# this script must be run as root
if [ "$EUID" -ne 0 ]; then
	echo "Please run this script as root. Recovery console should be root user"
	exit
fi

set -eo pipefail

exit_error() {
	echo "$*" 1>&2
	exit 1;
}

print_version() {
	echo "depenguinme $VERSION"
}

is_url() {
	[[ "$1" =~ ^(http|https|ftp):// ]]
}

DEFAULT_QEMU_RAM=8G
QEMU_RAM=$DEFAULT_QEMU_RAM
REQUIRE_SSHKEY=YES
DAEMONIZE=NO
NOKVMACCEL=NO
USE_IPV6=NO
MFSBSDISO="https://depenguin.me/files/mfsbsd-15.2-RELEASE-amd64.iso"

# display command usage
usage() {
	cat <<-EOF
	Usage: $(basename "${BASH_SOURCE[0]}") [-hvdf] [-m url] [-r ram] authorized_keys ...

	  -h Show help
	  -v Show version
	  -d daemonize
	  -f force disable QEMU KVM acceleration (e.g. EX44 hosts)
	  -m : URL of mfsbsd image (defaults to image on https://depenguin.me)
	       When specifying an non-default mfsbsd image, authorized_keys becomes
	       optional.
	  -r : Memory available to the VM (defaults to $DEFAULT_QEMU_RAM).
	       Supported suffixes are 'M' for MiB and 'G' for GiB.

	  authorized_keys can be file or a URL to a file which contains ssh public
	  keys for accessing the mfsbsd user within the vm. It can be used
	  multiple times.
	EOF
}

while getopts "hvdfm:r:" flags; do
	case "${flags}" in
	h)
		usage
		exit 0
		;;
	v)
		print_version
		exit 0
		;;
	d)
		DAEMONIZE=YES
		;;
	f)
		NOKVMACCEL=YES
		;;
	m)
		MFSBSDISO="${OPTARG}"
		REQUIRE_SSHKEY=NO
		;;
	r)
		QEMU_RAM="${OPTARG}"
		;;
	*)
		exit_error "$(usage)"
		;;
	esac
done
shift "$((OPTIND-1))"

if [ "$#" -eq 0 ] && [ "$REQUIRE_SSHKEY" = "YES" ]; then
	exit_error "$(usage)"
fi

authkeys=()

while [ "$#" -gt 0 ]; do
	if is_url "$1"; then
		authkeys+=("$1")
	else
		authkeys+=("$(realpath "$1")")
	fi
	shift
done

DEPS=(
  "qemu-system-x86_64:qemu-system-x86"
  "kvm-ok:cpu-checker"
  "ovmf:ovmf"
)  # binary:package

# determine network stack
if ! ip route get 1 >/dev/null 2>&1; then
	USE_IPV6="YES"
	echo "No IPv4 public IP found, Using IPv6"
	DEPS+=("socat:socat")
fi

# Get the ID of the distribution
distro=$(/usr/bin/lsb_release -i | awk '{print $3}')

if [[ "$distro" == "Debian" ]]; then
	DEPS+=("genisoimage:genisoimage")
	version_codename=$(grep VERSION_CODENAME /etc/os-release | awk -F= '{ print $2}')
	# HPE package signing keys, see https://downloads.linux.hpe.com/SDR/keys.html
	# Stored as an armored .asc keyring, which apt reads directly (gpgv or sqv),
	# so neither gpg nor apt-key is needed.
	HPE_KEYRING=/usr/share/keyrings/hpePublicKey.asc
	mkdir -p /usr/share/keyrings
	# hpePublicKey2048_key1.pub  fingerprint 26C2B797  packages after 2015 (expires 2027-12-10)
	# hpePublicKey2048_key2.pub  fingerprint 74C3A4A2  packages after 2024 (expires 2034-09-05)
	cat > "$HPE_KEYRING" <<-"EOH"
-----BEGIN PGP PUBLIC KEY BLOCK-----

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
=P7zf
-----END PGP PUBLIC KEY BLOCK-----
-----BEGIN PGP PUBLIC KEY BLOCK-----

mQINBGbZ2VUBEAC4T/VjaIRf0woIh2VsqLx91wzqYvNuth9YeoH4/adBv1kkcvV/
pXwuFMJrritIdnbznxOkVxSeZQ74gksH+YqYeXuPCKoJBjpNIXxj8WkrS2pqwp2L
5QKquFjng8sUElYMrnHLnCE6CNYppgwtJeYCV3AQpXJHNaLicSgvVJPFSpj2O+6n
WbmgbnIF/0Eiqb4R0rtQPMA1qC4w+oG7VeulNr/bWeOCrAJ7aGhV7fgl2+q7bcEj
o3DAzBjZdc0nP5Y9whRUxfD5uLI2Z2nsCXcsY1PllTsjT9esV0nag6baITmB2YcQ
rosf1vjU9IbzM3o9ejuJtbmkP358cthpYSQfcBEz2HDXuaYIfYajmzhcoAeM8O7q
ogYoIbfIJmNcs53nxXJqAJaiLMQfv6UxZCJ9FJElMjhkXdhMEu2WPf3rBoWCVgwv
7pKn+z2w85c19U12p/E+59l1kWDWPfa+8KsuhueIWmK35iZhxA+YqVXCEkmygoyU
55FyDWDLb16eBn24cd+u4vQA7hZDp0y8VEiWwT/PQrzRNp6BvTHupAfusryC8vTT
of5SlYN3+E4oYusHEhCIiXi8Wt2jo3Af9zwmvThUGt8zuaUSyET1ttxU4OPLvGSI
ohgIB5v76njnRB0vX22y28YqliDz3y09eFcpU1C77HT8N6nEtM5vvVqZwQARAQAB
tD1IZXdsZXR0IFBhY2thcmQgRW50ZXJwcmlzZSBDb21wYW55IDIwMjQtMTAtMSA8
c2lnbmhwQGhwZS5jb20+iQJUBBMBCAA+FiEEnoxKJcSUCO+o0J2W4/4m53TDpKIF
AmbZ2VUCGwMFCRLPEqoFCwkIBwIGFQoJCAsCBBYCAwECHgECF4AACgkQ4/4m53TD
pKK/RQ//dbs1LX/G2sTmi37bb4cTbnN8oXVMUvpeeLzJwkJtJ95xG43aMJ9jjw04
MVHx6jwqQQ9smLyVG1bTO6JgsEHSPMApAY5DyWEBC6IPBrUx9cQvsnNXqbaSupx6
/OWezaa/yn1Sfz6z7P/vxjdqOrIlNBjPS697EDsTbyRR1aW6m26Dnhed7mJ/Cr/c
pB66PymOhL6HFQszjpMQ5KzsuDGw+Cdg7tgOas3z0dRqq1Kgwut4SGm5kOeqWt1W
rTUPjWY/gPio1T62KaIWvwtP8tp2JGf1Wl+zx4PBkxS9vndJQUgagDFD0CGdk07G
YFZrmo6otVZamnUtTuUwtbPRiqER8GTV8gdbrx7FAmmTdyrmuwikgzic0wlmdtDa
Kwx+l8gFp55SjEVg9f59zngwytFz8K0C0NUcHiW6VUBjeRkPrB/Gf8Yb4cRpuYdA
6n/4z8xmD4iBE7sHAZoQfeqHQyIDhc+6OJRZpS0Fjo3oVl7h+cexaVyWnAUK00BV
c+esdpJVlsKrsFVQwWXwoHuv+9yhuxKrTtdsfNvfjOEUGGu2vF1rgxEVIGYXiWlT
T2MCiudm3tEUN5BCNlRjcHyAWPjEPCL3txYVj3Rs9qBQvxOBkHWQj2R3eMU1b/D8
ijDeOXSPsawVzVsVtefOybLsjvStxdh6TuXJep/7IWfxkOL4RA4=
=hpl8
-----END PGP PUBLIC KEY BLOCK-----
EOH
	chmod 644 "$HPE_KEYRING"
	if [ "$version_codename" == "trixie" ]; then
		# trixie: dedicated repo entry, trusting only these keys
		echo "deb [signed-by=$HPE_KEYRING] https://downloads.linux.hpe.com/SDR/repo/mcp trixie/current non-free" > /etc/apt/sources.list.d/mcp.list
	else
		# older releases: trust the keys globally for the repo entry the rescue
		# system already has (same effect as the old 'apt-key add')
		cp -f "$HPE_KEYRING" /etc/apt/trusted.gpg.d/hpePublicKey.asc
	fi
else
	DEPS+=("mkisofs:mkisofs")
fi

# determine required packages
install_pkgs=()
for cmd_pkg in "${DEPS[@]}"; do
	cmd=$(echo "$cmd_pkg" | cut -d : -f 1)
	pkg=$(echo "$cmd_pkg" | cut -d : -f 2)
	if ! command -v "$cmd" &>/dev/null; then
		install_pkgs+=("$pkg")
	fi
done

# install required packages
if [ ${#install_pkgs[@]} -gt 0 ]; then
	apt-get update
	for pkg in "${install_pkgs[@]}"; do
		apt-get install -y "$pkg"
	done
fi

# vars, do not adjust unless you know what you're doing for this script
QEMUBASE="/tmp/depenguinme"
if [ "$USE_IPV6" = "YES" ]; then
	MYPRIMARYIP=$(ip -6 addr | grep -i global | awk '{ print $2 }' |\
	  cut -d / -f1 | head -n1)
else
	MYPRIMARYIP=$(ip route get 1 2>/dev/null | awk '{print $(NF-2);exit}')
fi
MYVNC="127.0.0.1:1"
MYVGA="std"   # could be qxl but not enabled for the static-qemu binary
MYBIOS="/usr/share/ovmf/OVMF.fd"
MYKEYMAP="en-us"
MYLOG="${QEMUBASE}/qemu-depenguin.log"
MYISOAUTH="${QEMUBASE}/myiso.iso"
MFSBSDFILE="${QEMUBASE}/$(echo "$MFSBSDISO" | sha256sum | awk '{print $1}').iso"

mkdir -p "$QEMUBASE"

###
# Custom build mfsbsd file
QEMUBIN=$(which qemu-system-x86_64 ||\
  exit_error "Could not find qemu-system-x86_64")

# change directory to /tmp to continue
cd "${QEMUBASE}" || exit_error "Could not cd to $QEMUBASE"

# setup or retrieve authorised keys
: >COPYKEY.pub

for key in "${authkeys[@]}"; do
	if is_url "$key"; then
		wget -qO - "$key" >>COPYKEY.pub
	else
		cat "$key" >>COPYKEY.pub
	fi
done

if [ "$REQUIRE_SSHKEY" = "YES" ]; then
	[ -s COPYKEY.pub ] || exit_error "Authorized key sources are empty"
fi

# temp solution to make iso with authorized_keys
mkdir -p "${QEMUBASE}"/myiso
if [ -f "${QEMUBASE}"/COPYKEY.pub ] && [ -d "${QEMUBASE}"/myiso ]; then
	cp -f COPYKEY.pub "${QEMUBASE}"/myiso/mfsbsd_authorized_keys
else
	exit_error "Error copying COPYKEY.pub to myiso/mfsbsd_authorized_keys"
fi

# create iso image with the public keys
if [ -f "${QEMUBASE}"/myiso/mfsbsd_authorized_keys ]; then
	/usr/bin/genisoimage -v -J -r -V MFSBSD_AUTHKEYS \
	  -o "${MYISOAUTH}" "${QEMUBASE}"/myiso/mfsbsd_authorized_keys
else
	exit_error "Missing myiso/mfsbsd_authorized_keys"
fi

# download mfsbsd image
wget -qc -O "${MFSBSDFILE}" "${MFSBSDISO}" || exit_error "Could not download mfsbsd image"

# check for drives
echo "Searching sd[abcd] and nvme"
set +e

# Capture the complete output of lsblk for debugging
lsblk_output=$(lsblk -no NAME,TYPE,TRAN)

# Get nvme drives first
drive_type="NVMe"
detected_drives=$(echo "$lsblk_output" | awk '/^nvme/ && $2 == "disk" {print $1}')

# If no nvme drives found, detect all list all sd* drives, excluding CD-ROM and USB drives
if [ -z "$detected_drives" ]; then
	drive_type="SATA"
	detected_drives=$(echo "$lsblk_output" | \
	    awk '$2 == "disk" && $3 != "usb" && $3 != "sr" && $1 ~ /^sd/ {print $1}')
fi

set -e
echo "Detected drives: $detected_drives"

# array holding list of disks to pass to qemu
disks=()

for drive in $detected_drives; do
	echo "Adding $drive_type drive: $drive"
	disks+=( "-drive" "file=/dev/$drive,format=raw" )
done

echo "Configured disks: ${disks[*]}"

if [ ${#disks[@]} -eq 0 ]; then
	exit_error "Could not find any disks"
fi

# arguments to qemu
qemu_args=(\
  -net nic \
  -net "user,hostfwd=tcp::1022-:22" \
  -m "$QEMU_RAM" \
  -rtc base=localtime \
  -M pc \
  -smp 1 \
  -bios "${MYBIOS}" \
  -vga "${MYVGA}" \
  -k "${MYKEYMAP}" \
  "${disks[@]}" \
  -device "virtio-scsi-pci,id=scsi0" \
  -drive "file=${MFSBSDFILE},media=cdrom,if=none,id=cdrom" \
  -device "scsi-cd,drive=cdrom" \
  -drive "file=${MYISOAUTH},media=cdrom,if=none,id=myisoauth" \
  -device "scsi-cd,drive=myisoauth" \
  -boot once=d \
  -vnc "${MYVNC}" \
  -D "${MYLOG}"\
  -monitor "unix:/tmp/depenguinme/qemu-monitor-socket,server,nowait" \
)

if kvm-ok; then
	if [ "$NOKVMACCEL" = "YES" ]; then
		echo "KVM is available, but you requested to disable QEMU KVM acceleration"
	else
		echo "KVM is available, enabling QEMU KVM acceleration"
		qemu_args+=(-enable-kvm -cpu host)
	fi
fi

if [ "$DAEMONIZE" = "YES" ]; then
	qemu_args+=(-daemonize)
fi

# check for qemu start in the background
(
	set +e
	sleep 2

	# let the system boot, yes we need this much time
	# at least 2 minutes with rc.local adjustments
	for c in {0..5}; do
		echo "Please wait, booting... $((30 - 5*c))s"
		sleep 5
	done
	echo "Waiting for sshd to become available..."

	# scan for keys
	while ! ssh-keyscan -p 1022 -T 5 127.0.0.1 2>/dev/null; do
		echo "Waiting for sshd to become available..."
		sleep 5;
	done

	# we should be able to ssh without a password now
	cat <<-EOF
	The system should ready to access with automatic login from a host with the associated private key!

	  ssh -p 1022 mfsbsd@${MYPRIMARYIP}

	If you have difficulty connecting due to ssh key exchange error. then WAIT 2 MINUTES and try again.
	SSH needs to come up correctly first.

	Change to root to continue install with 'sudo su -'.

	Option 1
	Copy 'depenguin_settings.sh.sample' to 'depenguin_settings.sh' and edit.
	Then run 'depenguin_bsdinstall.sh'

	Option 2
	Run 'bsdinstall -h' for install options

	Option 3
	Run 'zfsinstall -h' for install options

	Please report success or problems to us:
	https://github.com/depenguin-me/depenguin-run/issues

	$(print_version) on $(date "+%Y-%m-%d")

	EOF

	if [ "$USE_IPV6" = "YES" ]; then
		cat <<-EOF
		NOTE: You are using an IPv6 only system. To enable IPv6 inside of mfsBSD run

		    /root/enable_ipv6.sh

		EOF
	fi

	if [ "$DAEMONIZE" = "YES" ]; then
		echo "--- DEPENGUINME SCRIPT COMPLETE ---"
	else
		echo "Press CTRL-C to exit qemu"
	fi
)&
keyscan_pid=$!

if [ "$USE_IPV6" = "YES" ]; then
	set +e
	socat TCP6-LISTEN:1022,fork,bind="$MYPRIMARYIP" TCP4:127.0.0.1:1022 &
	socat_pid=$!
	set -e
fi

function finish {
	set +e
	if [ "$DAEMONIZE" != "YES" ]; then
		kill "$socat_pid" >/dev/null 2>&1
	fi
	kill "$keyscan_pid" >/dev/null 2>&1
	kill 0
}
trap finish EXIT

echo "Starting qemu..."
${QEMUBIN} "${qemu_args[@]}"

wait $keyscan_pid
