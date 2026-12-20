# benchmark.sh

[![Badge: Linux](https://img.shields.io/badge/Linux-FCC624.svg?logo=linux&logoColor=black)](#readme)
[![License: GPL v3](https://img.shields.io/github/license/cyclenerd/benchmark)](https://github.com/Cyclenerd/benchmark/blob/master/LICENSE)

Bash Script which runs several Linux benchmarks (SysBench, UnixBench, and Geekbench).
I've tried to keep it simple. You can adjust it quickly.

## Requirements

* __GNU/Linux__
	* Tested with Ubuntu and Fedora. Should also work with other Linux distributions and Windows Subsystem for Linux (WSL).
	* Supports `x86_64`, `aarch64` (ARM64), and `riscv64` architectures (Geekbench 7 requires Ubuntu 22.04 LTS / glibc 2.35+ and at least 4 GB RAM).
* [Bash](https://www.gnu.org/software/bash/)
* [curl](https://curl.se/)
* [Make](https://www.gnu.org/software/make/)
* [GCC](https://gcc.gnu.org/install/)
* [Perl](https://www.perl.org/get.html)
* Network tools
	* `ip` (`iproute2`, or legacy `ifconfig`)
	* `ping` (`iputils-ping`)
	* `traceroute`
* PCI Utilities
	* `lspci`
* [Hardware Lister (lshw)](https://www.ezix.org/project/wiki/HardwareLiSter)
* [dd](https://www.gnu.org/software/coreutils/manual/)
* [IOPing](https://github.com/koct9i/ioping)
* [FIO](https://github.com/axboe/fio)
* [SysBench](https://github.com/akopytov/sysbench)

These Ubuntu/Debian packages should be installed:

```bash
apt install bash curl make gcc build-essential iproute2 iputils-ping traceroute pciutils perl lshw ioping fio sysbench
```

These Fedora, Red Hat (RHEL) and Rocky Linux packages should be installed:

On Red Hat (RHEL) and Rocky Linux, enable the [EPEL](https://docs.fedoraproject.org/en-US/epel/) repository first (required for `ioping` and `sysbench`):

```bash
# Rocky Linux
dnf install epel-release

# Red Hat Enterprise Linux (RHEL)
dnf install "https://dl.fedoraproject.org/pub/epel/epel-release-latest-$(rpm -E %rhel).noarch.rpm"
```

Then install the required packages:

```bash
dnf install bash curl tar make gcc iproute iputils traceroute pciutils perl lshw ioping fio sysbench
```

[UnixBench 6.0.1](https://github.com/kdlucas/byte-unixbench) and [Geekbench 7](https://www.geekbench.com/) are automatically downloaded and temporarily installed.


## Installation

Download:

	curl -f https://raw.githubusercontent.com/Cyclenerd/benchmark/master/benchmark.sh -o benchmark.sh

Alternative download with short URL:

	curl -fL https://bit.ly/benchmark_sh -o benchmark.sh


## Usage

Run as root:

	bash benchmark.sh

Unlock Geekbench using EMAIL and KEY:

	bash benchmark.sh -e <Geekbench license email> -k <Geekbench license key>

Do not upload Geekbench results to the Geekbench Browser (requires unlocked Geekbench):

	bash benchmark.sh -e <EMAIL> -k <KEY> -n

Create a private GitHub gist with HTML results:

	bash benchmark.sh -g <GitHub API token with scope gist>

Custom working directory and output file:

	bash benchmark.sh -d /tmp/benchmark -o /tmp/results.html

Help:

	bash benchmark.sh -h


## Program Flow

* Check the requirements
* Download and build UnixBench 6.0.1
* Download Geekbench 7 (auto-detected for `x86_64`, `aarch64`, or `riscv64`)
* Get System info and versions
	* Hostname (FQDN)
	* OS release & Kernel
	* Complete hardware (`lshw`, `lscpu`, `/proc/cpuinfo`, `/proc/meminfo`, `df`, `lsblk`, network interfaces)
	* Tool versions (Bash, GCC, Make, Perl, SysBench, FIO, IOPing)
* Run bandwidth benchmarks
	* `ping`
	* `traceroute`
	* 100 MB HTTPS downloads with `curl`
* Run I/O benchmarks (temporary 10 GB test file is automatically cleaned up)
	* `dd`
	* `ioping`
	* `fio`
* Run SysBench
	* CPU (single-core and multi-core)
	* Memory
* Run UnixBench 6.0.1
	* The complete program! This takes a little longer.
* Run Geekbench 7
	* CPU
* Get uptime and load average
* Calculate the complete duration (runtime)

## ⚠️ Attention

This script generates a lot of load. Be aware of this. So you should just use the computer alone. Use at your own risk.

## ❤️ Contributing

Have a patch that will benefit this project?
Awesome! Follow these steps to have it accepted.

1. Please read [how to contribute](CONTRIBUTING.md).
1. Fork this Git repository and make your changes.
1. Create a Pull Request.
1. Incorporate review feedback to your changes.
1. Accepted!

## 📜 License

GNU Public License version 3.
Please feel free to fork and modify this on GitHub (https://github.com/Cyclenerd/benchmark).