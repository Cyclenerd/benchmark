#!/usr/bin/env bash

# benchmark.sh
# Author: Nils Knieling - https://github.com/Cyclenerd/benchmark

#
# Bash Script which runs several Linux benchmarks (SysBench, UnixBench, and Geekbench)
#
# Tested with Ubuntu and Fedora. Should also work with other Linux distributions and WSL.
# Please note the requirements. More information can be found in the README.md
#

set -uo pipefail

#####################################################################
#### Configuration Section
#####################################################################

# Storage for downloaded files and I/O tests
# Typically $HOME (/root/benchmark) is a good place.
# You need approximately 10 GB of free space.
MY_DIR="$HOME/benchmark"

# Location for the HTML benchmark results
# Leave empty to default to "$MY_DIR/output.html"
MY_OUTPUT=""

# Benchmarks without package for Linux distribution
# These benchmark programs are downloaded automatically:
MY_UNIXBENCH_VERSION="6.0.1"
MY_UNIXBENCH_DOWNLOAD_URL="https://github.com/kdlucas/byte-unixbench/archive/refs/tags/v${MY_UNIXBENCH_VERSION}.tar.gz"

# Geekbench 7 version and optional custom download URL
# Leave MY_GEEKBENCH_DOWNLOAD_URL empty to auto-select based on CPU architecture
# (supports x86_64, aarch64/arm64, and riscv64).
MY_GEEKBENCH_VERSION="7.1.2"
MY_GEEKBENCH_DOWNLOAD_URL=""

# Unlock Geekbench using EMAIL and KEY
# If you purchased Geekbench, enter your email address and license
# key from your email receipt with the following command line:
#    benchmark.sh -e <EMAIL> -k <KEY>
# As an alternative you can also save your data as follows:
MY_GEEKBENCH_EMAIL=""
MY_GEEKBENCH_KEY=""

# GitHub API personal access token with scope `gist` (Create gists)
#    benchmark.sh -g <TOKEN>
MY_GITHUB_API_TOKEN=""

# Set maximal traceroute hop count
MY_TRACEROUTE_MAX_HOP="15"

# File size for FIO I/O benchmarks (requires at least this much free space in MY_DIR)
MY_FIO_SIZE="10G"

#####################################################################
#### END Configuration Section
#####################################################################

ME=$(basename "$0")
MY_DATE_TIME="$(date -u "+%Y-%m-%d %H:%M:%S") UTC"
MY_TIMESTAMP_START=$(date "+%s")
MY_GEEKBENCH_NO_UPLOAD=""
MY_GEEKBENCH_SKIP=""
MY_ARCH=""
MY_CPU_COUNT="1"
MY_UNIXBENCH_DIR=""
MY_GEEKBENCH_DIR=""
MY_IO_TEST_FILE=""
MY_GITHUB_API_JSON=""
MY_GITHUB_API_LOG=""

#####################################################################
# Terminal and HTML output helpers
#####################################################################

function print_banner() {
	cat << 'EOF'

 _                     _                          _          _     
| |                   | |                        | |        | |    
| |__   ___ _ __   ___| |__  _ __ ___   __ _ _ __| | __  ___| |__  
| '_ \ / _ \  _ \ / __|  _ \|  _  _ \ /  _  |  __| |/ / / __|  _ \ 
| |_) |  __/ | | | (__| | | | | | | | | (_| | |  |   < _\__ \ | | |
|_.__/ \___|_| |_|\___|_| |_|_| |_| |_|\__,_|_|  |_|\_(_)___/_| |_|

EOF
}

function usage() {
	local return_code="$1"
	local token_status="unset"
	local key_status="unset"
	[[ -n "$MY_GEEKBENCH_KEY" ]] && key_status="set"
	[[ -n "$MY_GITHUB_API_TOKEN" ]] && token_status="set"

	cat << EOF

Usage:
	$ME [-e <EMAIL>] [-k <KEY>] [-n] [-g <TOKEN>] [-d <DIR>] [-o <FILE>] [-h]

Options:
	-e <EMAIL>   unlock Geekbench using EMAIL and KEY (default: ${MY_GEEKBENCH_EMAIL:-unset})
	-k <KEY>     unlock Geekbench using EMAIL and KEY (default: $key_status)
	-n           do not upload results to the Geekbench Browser (only if unlocked)
	-g <TOKEN>   GitHub API personal access token with gist scope, create private gist (default: $token_status)
	-d <DIR>     working directory for downloads and I/O tests (default: $MY_DIR)
	-o <FILE>    HTML output file path (default: <DIR>/output.html)
	-h           displays help (this message)

EOF
	exit "$return_code"
}

# html_escape() escapes HTML special characters from stdin.
function html_escape() {
	sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g'
}

# html_escape_str() escapes HTML special characters in a string argument.
function html_escape_str() {
	printf '%s' "$1" | html_escape
}

# html_header() initializes the HTML5 output document.
function html_header() {
	local host_escaped date_escaped
	host_escaped=$(html_escape_str "$(hostname 2>/dev/null || echo 'unknown')")
	date_escaped=$(html_escape_str "$MY_DATE_TIME")
	cat > "$MY_OUTPUT" << EOF
<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>benchmark.sh - ${host_escaped} - ${date_escaped}</title>
<style>
:root { color-scheme: light dark; }
body { font-family: system-ui, -apple-system, Segoe UI, Roboto, sans-serif; line-height: 1.5; max-width: 1100px; margin: 2rem auto; padding: 0 1rem; }
h1 { border-bottom: 2px solid currentColor; padding-bottom: 0.3rem; margin-top: 2.2rem; }
h2 { margin-top: 1.6rem; }
h3 { margin-top: 1.2rem; }
pre { background: rgba(127, 127, 127, 0.12); padding: 0.9rem 1rem; border-radius: 6px; overflow-x: auto; font-size: 0.9rem; }
footer { margin-top: 2rem; padding-top: 1rem; border-top: 1px solid rgba(127, 127, 127, 0.4); font-size: 0.9rem; opacity: 0.8; }
</style>
</head>
<body>
EOF
}

# echo_title() outputs a title to stdout and MY_OUTPUT
function echo_title() {
	echo "> $1"
	printf '<h1>%s</h1>\n' "$(html_escape_str "$1")" >> "$MY_OUTPUT"
}

# echo_step() outputs a step to stdout and MY_OUTPUT
function echo_step() {
	echo "    > $1"
	printf '<h2>%s</h2>\n' "$(html_escape_str "$1")" >> "$MY_OUTPUT"
}

# echo_sub_step() outputs a sub-step to stdout and MY_OUTPUT
function echo_sub_step() {
	echo "      > $1"
	printf '<h3>%s</h3>\n' "$(html_escape_str "$1")" >> "$MY_OUTPUT"
}

# echo_code() outputs <pre> or </pre> to MY_OUTPUT
function echo_code() {
	case "$1" in
		start)
			echo "<pre>" >> "$MY_OUTPUT"
			;;
		end)
			echo "</pre>" >> "$MY_OUTPUT"
			;;
	esac
}

# run_cmd() executes a command and writes its HTML-escaped output to MY_OUTPUT.
function run_cmd() {
	echo_code start
	"$@" 2>&1 | html_escape >> "$MY_OUTPUT" || true
	echo_code end
}

# echo_line() outputs a separator line of 90 '=' characters.
function echo_line() {
	printf '%*s\n' 90 '' | tr ' ' '='
}

# exit_with_failure() outputs a message before exiting the script.
function exit_with_failure() {
	echo
	echo "FAILURE: $1" >&2
	echo
	exit 9
}

# cleanup() removes temporary I/O benchmark files on exit.
function cleanup() {
	if [[ -n "${MY_IO_TEST_FILE:-}" && -f "$MY_IO_TEST_FILE" ]]; then
		rm -f "$MY_IO_TEST_FILE"
	fi
}

#####################################################################
# System & requirement helpers
#####################################################################

# command_exists() tells if a given command exists.
function command_exists() {
	command -v "$1" >/dev/null 2>&1
}

# require_command() checks for a required command or exits with instructions.
function require_command() {
	local cmd="$1"
	local hint="$2"
	if ! command_exists "$cmd"; then
		exit_with_failure "'$cmd' is needed. $hint"
	fi
}

# perl_module_exists() tells if a given perl module exists.
function perl_module_exists() {
	perl -M"$1" -e 1 >/dev/null 2>&1
}

# check_if_root_or_die() verifies if the script is being run as root and exits otherwise.
function check_if_root_or_die() {
	local script_uid
	script_uid=$(id -u)
	if [[ "$script_uid" != "0" ]]; then
		exit_with_failure "$ME should be run as root"
	fi
}

# check_operating_system() verifies Linux and detects CPU architecture.
function check_operating_system() {
	local uname_s
	uname_s="$(uname -s 2>/dev/null || echo 'unknown')"
	MY_ARCH="$(uname -m 2>/dev/null || echo 'unknown')"
	if [[ "$uname_s" = "Linux" ]]; then
		echo "    > Operating System: Linux ($MY_ARCH)"
	else
		exit_with_failure "Unsupported operating system '$uname_s'. Please use 'Linux' or edit this script :-)"
	fi
}

# get_cpu_count() detects available logical CPU cores.
function get_cpu_count() {
	local count=""
	if command_exists nproc; then
		count=$(nproc 2>/dev/null || true)
	elif [[ -f "/proc/cpuinfo" ]]; then
		count=$(grep -c '^processor' /proc/cpuinfo 2>/dev/null || true)
	fi
	if [[ -z "$count" || ! "$count" =~ ^[0-9]+$ || "$count" -lt 1 ]]; then
		count=1
	fi
	echo "$count"
}

# resolve_geekbench_url() selects the Geekbench 7 tarball URL for the current architecture.
function resolve_geekbench_url() {
	if [[ -n "$MY_GEEKBENCH_DOWNLOAD_URL" ]]; then
		return 0
	fi
	case "$MY_ARCH" in
		x86_64|amd64)
			MY_GEEKBENCH_DOWNLOAD_URL="https://cdn.geekbench.com/Geekbench-${MY_GEEKBENCH_VERSION}-Linux.tar.gz"
			;;
		aarch64|arm64)
			MY_GEEKBENCH_DOWNLOAD_URL="https://cdn.geekbench.com/Geekbench-${MY_GEEKBENCH_VERSION}-LinuxARMPreview.tar.gz"
			;;
		riscv64)
			MY_GEEKBENCH_DOWNLOAD_URL="https://cdn.geekbench.com/Geekbench-${MY_GEEKBENCH_VERSION}-LinuxRISCVPreview.tar.gz"
			;;
		*)
			echo "    > Warning: Geekbench $MY_GEEKBENCH_VERSION has no official Linux build for architecture '$MY_ARCH'; skipping Geekbench."
			MY_GEEKBENCH_SKIP="1"
			;;
	esac
}

# format_duration_minutes() formats seconds into fractional minutes (2 decimal places).
function format_duration_minutes() {
	awk -v sec="$1" 'BEGIN { printf "%.2f", sec / 60 }'
}

# create_gist_payload() writes a valid JSON payload for the GitHub Gist API without ARG_MAX limits.
function create_gist_payload() {
	local html_file="$1"
	local json_file="$2"
	local gist_filename="$3"

	{
		printf '{"description":"benchmark.sh output","public":false,"files":{"%s":{"content":"' "$gist_filename"
		perl -0777 -ne '
			s/\\/\\\\/g;
			s/"/\\"/g;
			s/\r//g;
			s/\n/\\n/g;
			s/\t/\\t/g;
			s/([\x00-\x1f])/sprintf("\\u%04x", ord($1))/ge;
			print;
		' "$html_file"
		printf '"}}}\n'
	} > "$json_file"
}

#####################################################################
# System info & benchmark helpers
#####################################################################

# hostname_fqdn() writes the full (FQDN) hostname to MY_OUTPUT.
function hostname_fqdn() {
	echo_step "Hostname (FQDN)"
	local host_val=""
	if host_val=$(hostname -f 2>/dev/null) && [[ -n "$host_val" ]]; then
		:
	elif host_val=$(hostname 2>/dev/null) && [[ -n "$host_val" ]]; then
		:
	else
		host_val="Hostname could not be determined"
	fi
	printf '<pre>%s</pre>\n' "$(html_escape_str "$host_val")" >> "$MY_OUTPUT"
}

# os_info() writes /etc/os-release to MY_OUTPUT if available.
function os_info() {
	if [[ -f "/etc/os-release" ]]; then
		echo_step "Operating System"
		run_cmd cat "/etc/os-release"
	fi
}

# cpu_info() writes lscpu and /proc/cpuinfo to MY_OUTPUT.
function cpu_info() {
	if command_exists lscpu; then
		echo_step "CPU Summary (lscpu)"
		run_cmd lscpu
	fi
	echo_step "CPU Info (/proc/cpuinfo)"
	if [[ -f "/proc/cpuinfo" ]]; then
		run_cmd cat "/proc/cpuinfo"
	else
		exit_with_failure "'/proc/cpuinfo' does not exist"
	fi
}

# mem_info() writes /proc/meminfo and free -m to MY_OUTPUT.
function mem_info() {
	echo_step "RAM Info (/proc/meminfo)"
	if [[ -f "/proc/meminfo" ]]; then
		run_cmd cat "/proc/meminfo"
	else
		exit_with_failure "'/proc/meminfo' does not exist"
	fi

	echo_step "Free Memory (free -m)"
	run_cmd free -m
}

# disk_info() writes df -h and lsblk to MY_OUTPUT.
function disk_info() {
	echo_step "Disk Info (df -h)"
	run_cmd df -h

	if command_exists lsblk; then
		echo_step "Block Devices (lsblk)"
		run_cmd lsblk
	fi
}

# network_info() writes PCI network devices, IP addresses/routes, and nameservers to MY_OUTPUT.
function network_info() {
	echo_step "Network Card"
	echo_code start
	if ! lspci -nnk 2>&1 | grep -i net -A2 | html_escape >> "$MY_OUTPUT"; then
		echo "No network PCI devices found." >> "$MY_OUTPUT"
	fi
	echo_code end

	if command_exists ip; then
		echo_step "IP Addresses (ip addr)"
		run_cmd ip addr

		echo_step "Routing Table (ip route)"
		run_cmd ip route
	elif command_exists ifconfig; then
		echo_step "Ifconfig"
		run_cmd ifconfig
	fi

	echo_step "Nameserver (/etc/resolv.conf)"
	if [[ -f "/etc/resolv.conf" ]]; then
		run_cmd cat "/etc/resolv.conf"
	else
		echo "<pre>'/etc/resolv.conf' does not exist</pre>" >> "$MY_OUTPUT"
	fi
}

# traceroute_benchmark() writes traceroute output to MY_OUTPUT.
function traceroute_benchmark() {
	echo_step "Traceroute ($1)"
	run_cmd traceroute -m "$MY_TRACEROUTE_MAX_HOP" "$1"
}

# ping_benchmark() writes ping output to MY_OUTPUT.
function ping_benchmark() {
	echo_step "Ping ($1)"
	run_cmd ping -c 10 -W 5 "$1"
}

# download_benchmark() measures curl download speed and writes stats to MY_OUTPUT.
function download_benchmark() {
	local label="$1"
	local url="$2"
	local curl_stats speed_bps speed_mbs dns_time total_time

	echo_step "Download from $label ($url)"

	if curl_stats=$(curl -fsSL --connect-timeout 10 --max-time 120 \
		-w '%{speed_download}\t%{time_namelookup}\t%{time_total}\n' \
		-o /dev/null "$url" 2>&1); then
		IFS=$'\t' read -r speed_bps dns_time total_time <<< "$curl_stats"
		speed_mbs=$(awk -v bps="$speed_bps" 'BEGIN { printf "%.2f", bps / 1048576 }')
		echo_code start
		{
			echo "Speed: ${speed_mbs} MiB/s (${speed_bps} B/s)"
			echo "DNS: ${dns_time} sec"
			echo "Total Time: ${total_time} sec"
		} | html_escape >> "$MY_OUTPUT"
		echo_code end
	else
		echo "        > Error downloading $url"
		echo_code start
		printf 'Download failed: %s\n' "$curl_stats" | html_escape >> "$MY_OUTPUT"
		echo_code end
	fi
}

# dd_benchmark() runs a dd write test and writes results to MY_OUTPUT.
function dd_benchmark() {
	local label="$1"
	local bs="$2"
	local count="$3"
	local mode_flag="$4"

	echo_step "$label"
	run_cmd dd if=/dev/zero of="$MY_IO_TEST_FILE" bs="$bs" count="$count" "$mode_flag"
}

#####################################################################
# MAIN
#####################################################################

function main() {
	print_banner
	echo_line

	while getopts "ne:k:g:d:o:h" opt; do
		case "$opt" in
			n)
				MY_GEEKBENCH_NO_UPLOAD="1"
				;;
			e)
				MY_GEEKBENCH_EMAIL="$OPTARG"
				;;
			k)
				MY_GEEKBENCH_KEY="$OPTARG"
				;;
			g)
				MY_GITHUB_API_TOKEN="$OPTARG"
				;;
			d)
				MY_DIR="$OPTARG"
				;;
			o)
				MY_OUTPUT="$OPTARG"
				;;
			h)
				usage 0
				;;
			*)
				usage 1
				;;
		esac
	done

	if [[ -z "$MY_OUTPUT" ]]; then
		MY_OUTPUT="$MY_DIR/output.html"
	fi
	MY_UNIXBENCH_DIR="$MY_DIR/unixbench"
	MY_GEEKBENCH_DIR="$MY_DIR/geekbench"
	MY_IO_TEST_FILE="$MY_DIR/io-test"
	MY_GITHUB_API_JSON="$MY_DIR/github-gist.json"
	MY_GITHUB_API_LOG="$MY_DIR/github-gist.log"

	trap cleanup EXIT

	#####################################################################
	# Check the requirements
	#
	# These Ubuntu/Debian packages should be installed:
	#  curl
	#  make
	#  gcc
	#  build-essential
	#  iproute2
	#  iputils-ping
	#  traceroute
	#  pciutils
	#  perl
	#  lshw
	#  ioping
	#  fio
	#  sysbench
	#####################################################################

	echo "> Check the Requirements"

	check_if_root_or_die
	check_operating_system
	MY_CPU_COUNT=$(get_cpu_count)
	echo "    > CPU Cores: $MY_CPU_COUNT"

	mkdir -p "$MY_DIR" || exit_with_failure "Could not create folder '$MY_DIR'"
	mkdir -p "$(dirname "$MY_OUTPUT")" || exit_with_failure "Could not create output directory for '$MY_OUTPUT'"
	html_header || exit_with_failure "Could not write to output file '$MY_OUTPUT'"

	require_command curl "Please install 'curl'. More details: https://curl.se/"
	require_command make "Please install development tools (Ubuntu package 'build-essential')."
	require_command gcc "Please install development tools (Ubuntu package 'build-essential')."
	require_command tar "Please install 'tar'."
	require_command perl "Please install 'perl'. More details: https://www.perl.org/get.html"
	if ! command_exists ip && ! command_exists ifconfig; then
		exit_with_failure "'ip' (or 'ifconfig') is needed. Please install 'iproute2' (or 'net-tools')."
	fi
	require_command ping "Please install 'iputils-ping' (or 'inetutils-ping')."
	require_command lspci "Please install 'pciutils'."
	require_command traceroute "Please install 'traceroute'."
	require_command dd "Please install GNU coreutils ('dd'). More details: https://www.gnu.org/software/coreutils/manual/"
	require_command lshw "Please install 'lshw'. More details: https://www.ezix.org/project/wiki/HardwareLiSter"
	require_command ioping "Please install 'ioping'. More details: https://github.com/koct9i/ioping"
	require_command fio "Please install 'fio'. More details: https://github.com/axboe/fio"
	require_command sysbench "Please install 'sysbench'. More details: https://github.com/akopytov/sysbench"

	if ! perl_module_exists "Time::HiRes"; then
		exit_with_failure "Perl module 'Time::HiRes' is needed. More details: https://www.cpan.org/modules/INSTALL.html"
	fi
	if ! perl_module_exists "IO::Handle"; then
		exit_with_failure "Perl module 'IO::Handle' is needed. More details: https://www.cpan.org/modules/INSTALL.html"
	fi

	# Download and build UnixBench
	echo "    > Download and build UnixBench $MY_UNIXBENCH_VERSION"
	rm -rf "$MY_UNIXBENCH_DIR"
	mkdir -p "$MY_UNIXBENCH_DIR"
	if curl -fsSL --connect-timeout 15 "$MY_UNIXBENCH_DOWNLOAD_URL" -o "$MY_DIR/unixbench.tar.gz"; then
		if tar -xzf "$MY_DIR/unixbench.tar.gz" -C "$MY_UNIXBENCH_DIR" --strip-components=1; then
			rm -f "$MY_DIR/unixbench.tar.gz"
			if [[ ! -d "$MY_UNIXBENCH_DIR/UnixBench" ]]; then
				exit_with_failure "Could not find folder '$MY_UNIXBENCH_DIR/UnixBench'"
			fi
			if make -j"$MY_CPU_COUNT" -C "$MY_UNIXBENCH_DIR/UnixBench" > /dev/null 2>&1; then
				echo "        > UnixBench $MY_UNIXBENCH_VERSION successfully downloaded and compiled"
			else
				exit_with_failure "Could not build (make) UnixBench"
			fi
		else
			rm -f "$MY_DIR/unixbench.tar.gz"
			exit_with_failure "Could not unpack '$MY_DIR/unixbench.tar.gz'"
		fi
	else
		exit_with_failure "Could not download UnixBench '$MY_UNIXBENCH_DOWNLOAD_URL'"
	fi

	# Download Geekbench 7
	resolve_geekbench_url
	if [[ -z "$MY_GEEKBENCH_SKIP" ]]; then
		echo "    > Download Geekbench $MY_GEEKBENCH_VERSION"
		rm -rf "$MY_GEEKBENCH_DIR"
		mkdir -p "$MY_GEEKBENCH_DIR"
		if curl -fsSL --connect-timeout 15 "$MY_GEEKBENCH_DOWNLOAD_URL" -o "$MY_DIR/geekbench.tar.gz"; then
			if tar -xzf "$MY_DIR/geekbench.tar.gz" -C "$MY_GEEKBENCH_DIR" --strip-components=1; then
				rm -f "$MY_DIR/geekbench.tar.gz"
				if [[ -x "$MY_GEEKBENCH_DIR/geekbench7" ]]; then
					echo "        > Geekbench $MY_GEEKBENCH_VERSION successfully downloaded"
				else
					exit_with_failure "Could not find executable '$MY_GEEKBENCH_DIR/geekbench7'"
				fi
			else
				rm -f "$MY_DIR/geekbench.tar.gz"
				exit_with_failure "Could not unpack '$MY_DIR/geekbench.tar.gz'"
			fi
		else
			exit_with_failure "Could not download Geekbench '$MY_GEEKBENCH_DOWNLOAD_URL'"
		fi

		# Unlock Geekbench 7
		if [[ -n "$MY_GEEKBENCH_EMAIL" && -n "$MY_GEEKBENCH_KEY" ]]; then
			if "$MY_GEEKBENCH_DIR/geekbench7" --unlock "$MY_GEEKBENCH_EMAIL" "$MY_GEEKBENCH_KEY" > /dev/null 2>&1; then
				echo "        > Geekbench successfully unlocked"
			else
				exit_with_failure "Could not unlock Geekbench"
			fi
		else
			echo "        > Geekbench is in tryout mode"
		fi
	fi

	#####################################################################
	# Let's start
	#####################################################################

	echo_line
	echo
	echo " Depending on the hardware, the runtime is slightly longer."
	echo
	echo "      Please be patient..!"
	echo
	echo_line

	#####################################################################
	# Get System info and versions
	#####################################################################

	echo_title "System Info"

	hostname_fqdn
	os_info

	echo_step "Kernel"
	run_cmd uname -a

	echo_step "Date and Time"
	printf '<pre>%s</pre>\n' "$(html_escape_str "$MY_DATE_TIME")" >> "$MY_OUTPUT"

	echo_step "Hardware Lister (lshw)"
	run_cmd lshw

	cpu_info
	mem_info
	disk_info
	network_info

	#####################################################################
	# Versions
	#####################################################################

	echo_step "Versions"

	echo_sub_step "Bash"
	printf '<pre>%s</pre>\n' "$(html_escape_str "$BASH_VERSION")" >> "$MY_OUTPUT"

	echo_sub_step "gcc"
	run_cmd gcc -v

	echo_sub_step "make"
	run_cmd make -v

	echo_sub_step "Perl"
	run_cmd perl -v

	echo_sub_step "SysBench"
	run_cmd sysbench --version

	echo_sub_step "FIO"
	run_cmd fio --version

	echo_sub_step "IOPing"
	run_cmd ioping -v

	#####################################################################
	# Run bandwidth benchmarks
	#####################################################################

	echo_title "Bandwidth Benchmark"

	# Cachefly
	ping_benchmark "cachefly.cachefly.net"
	# Hetzner, Nuremberg, Germany
	ping_benchmark "hetzner.de"
	# Germany (Frankfurt)
	ping_benchmark "ftp.hostserver.de"
	# IPv6
	ping_benchmark "ipv6.test-ipv6.com"

	traceroute_benchmark "cachefly.cachefly.net"
	traceroute_benchmark "hetzner.de"
	traceroute_benchmark "ftp.hostserver.de"

	download_benchmark 'Cachefly' 'https://cachefly.cachefly.net/100mb.test'
	download_benchmark 'Hetzner, Nuremberg, Germany' 'https://nbg1-speed.hetzner.com/100MB.bin'
	#download_benchmark 'Hetzner, Falkenstein, Germany' 'https://fsn1-speed.hetzner.com/100MB.bin'
	#download_benchmark 'Hetzner, Helsinki, Finland' 'https://hel1-speed.hetzner.com/100MB.bin'
	#download_benchmark 'Hetzner, Ashburn, VA, USA' 'https://ash-speed.hetzner.com/100MB.bin'
	#download_benchmark 'Hetzner, Hillsboro, OR, USA' 'https://hil-speed.hetzner.com/100MB.bin'
	#download_benchmark 'Hetzner, Singapore' 'https://sin-speed.hetzner.com/100MB.bin'
	#download_benchmark 'OVH, France' 'https://proof.ovh.net/files/100Mb.dat'

	#####################################################################
	# Run I/O benchmarks
	#####################################################################

	echo_title "I/O Benchmark"

	# DD
	dd_benchmark "dd 1Mx1k fdatasync" "1M" "1k" "conv=fdatasync"
	dd_benchmark "dd 64kx16k fdatasync" "64k" "16k" "conv=fdatasync"
	dd_benchmark "dd 1Mx1k dsync" "1M" "1k" "oflag=dsync"
	dd_benchmark "dd 64kx16k dsync" "64k" "16k" "oflag=dsync"

	# IOPing
	echo_step "IOPing"
	run_cmd ioping -c 10 "$MY_DIR/"

	echo_step "IOPing seek rate"
	run_cmd ioping -RD "$MY_DIR/"

	echo_step "IOPing sequential"
	run_cmd ioping -RL "$MY_DIR/"

	echo_step "IOPing cached"
	run_cmd ioping -RC "$MY_DIR/"

	# FIO
	echo_step "FIO full write pass ($MY_FIO_SIZE)"
	run_cmd fio --name=writefile --size="$MY_FIO_SIZE" --filesize="$MY_FIO_SIZE" \
		--filename="$MY_IO_TEST_FILE" \
		--bs=1M --nrfiles=1 \
		--direct=1 --sync=0 --randrepeat=0 --rw=write --refill_buffers --end_fsync=1 \
		--iodepth=200 --ioengine=libaio

	echo_step "FIO rand read ($MY_FIO_SIZE)"
	run_cmd fio --time_based --name=benchmark --size="$MY_FIO_SIZE" --runtime=30 \
		--filename="$MY_IO_TEST_FILE" \
		--ioengine=libaio --randrepeat=0 \
		--iodepth=128 --direct=1 --invalidate=1 --verify=0 --verify_fatal=0 \
		--numjobs=4 --rw=randread --blocksize=4k --group_reporting

	echo_step "FIO rand write ($MY_FIO_SIZE)"
	run_cmd fio --time_based --name=benchmark --size="$MY_FIO_SIZE" --runtime=30 \
		--filename="$MY_IO_TEST_FILE" \
		--ioengine=libaio --randrepeat=0 \
		--iodepth=128 --direct=1 --invalidate=1 --verify=0 --verify_fatal=0 \
		--numjobs=4 --rw=randwrite --blocksize=4k --group_reporting

	# Free temporary I/O test file immediately after I/O tests complete
	rm -f "$MY_IO_TEST_FILE"

	#####################################################################
	# Run SysBench
	#####################################################################

	echo_title "SysBench"

	echo_step "SysBench Single-Core CPU performance test (1 thread)"
	run_cmd sysbench cpu --cpu-max-prime=20000 --threads=1 run

	if [[ "$MY_CPU_COUNT" -gt 1 ]]; then
		echo_step "SysBench Multi-Core CPU performance test ($MY_CPU_COUNT threads)"
		run_cmd sysbench cpu --cpu-max-prime=20000 --threads="$MY_CPU_COUNT" run
	fi

	echo_step "SysBench Memory functions speed test"
	run_cmd sysbench memory run

	#####################################################################
	# Run UnixBench
	#####################################################################

	echo_line
	echo " Now let's run UnixBench $MY_UNIXBENCH_VERSION. This takes a while."
	echo_line
	echo_title "UnixBench $MY_UNIXBENCH_VERSION"
	if [[ "$MY_CPU_COUNT" -gt 1 ]]; then
		run_cmd perl "$MY_UNIXBENCH_DIR/UnixBench/Run" -c "1" -c "$MY_CPU_COUNT"
	else
		run_cmd perl "$MY_UNIXBENCH_DIR/UnixBench/Run" -c "1"
	fi

	#####################################################################
	# Run Geekbench 7
	#####################################################################

	if [[ -z "$MY_GEEKBENCH_SKIP" ]]; then
		echo_line
		echo " Now let's run Geekbench $MY_GEEKBENCH_VERSION. This takes a little longer."
		echo_line

		echo_title "Geekbench $MY_GEEKBENCH_VERSION"
		if [[ -n "$MY_GEEKBENCH_NO_UPLOAD" ]]; then
			run_cmd "$MY_GEEKBENCH_DIR/geekbench7" --cpu --no-upload
		else
			run_cmd "$MY_GEEKBENCH_DIR/geekbench7" --cpu --upload
		fi
	fi

	#####################################################################
	# Get uptime and load average
	#     https://en.wikipedia.org/wiki/Load_(computing)
	#####################################################################

	echo_title "Uptime (Load Average)"
	run_cmd uptime

	#####################################################################
	# Calculate the complete duration (runtime)
	#####################################################################

	echo_title "Complete Duration"
	local timestamp_end duration_sec duration_min
	timestamp_end=$(date "+%s")
	duration_sec=$((timestamp_end - MY_TIMESTAMP_START))
	duration_min=$(format_duration_minutes "$duration_sec")
	{
		echo "<ul>"
		echo "    <li>Start: $MY_TIMESTAMP_START</li>"
		echo "    <li>End: $timestamp_end</li>"
		echo "    <li><strong>Duration: ${duration_sec} sec / ${duration_min} min</strong></li>"
		echo "</ul>"
	} >> "$MY_OUTPUT"

	#####################################################################
	# EOF
	#####################################################################

	{
		printf '<footer>%s - %s</footer>\n' "$(html_escape_str "$ME")" "$(html_escape_str "$MY_DATE_TIME")"
		echo "</body>"
		echo "</html>"
	} >> "$MY_OUTPUT"

	#####################################################################
	# Create GitHub Gist
	#####################################################################

	if [[ -n "$MY_GITHUB_API_TOKEN" ]]; then
		echo "> Create new gist with HTML results"
		create_gist_payload "$MY_OUTPUT" "$MY_GITHUB_API_JSON" "${MY_TIMESTAMP_START}.html"
		if curl -fsS -X POST \
			-H "Accept: application/vnd.github+json" \
			-H "Authorization: Bearer $MY_GITHUB_API_TOKEN" \
			-H "X-GitHub-Api-Version: 2022-11-28" \
			-d @"$MY_GITHUB_API_JSON" \
			"https://api.github.com/gists" > "$MY_GITHUB_API_LOG" 2>&1; then
			local gist_url
			gist_url=$(perl -ne 'if (/"html_url"\s*:\s*"(https:\/\/gist\.github\.com\/[^"]+)"/) { print "$1\n"; exit }' "$MY_GITHUB_API_LOG")
			echo "    > Upload successful"
			if [[ -n "$gist_url" ]]; then
				echo "    > Gist URL: $gist_url"
			fi
		else
			echo "    > Upload failed (see $MY_GITHUB_API_LOG)"
		fi
	fi

	#####################################################################
	# DONE
	#####################################################################

	echo
	echo_line
	echo
	echo " D O N E"
	echo
	echo " HTML file for analysis:"
	echo "      $MY_OUTPUT"
	echo
	echo_line
	echo
	exit 0
}

if [[ -z "${BASH_SOURCE[0]:-}" || "${BASH_SOURCE[0]}" == "$0" ]]; then
	main "$@"
fi
