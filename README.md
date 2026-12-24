# GhostLock PH1M — Temporary Root for Philips PH1M_EA_9970A

**🇪🇺 Right to Repair · Extending product lifespan · Reducing electronic waste**

Experimental port of the GhostLock (CVE-2026-43499) research to an owned
**Philips 65OLED806/12** television (`PH1M_EA_9970A`, MediaTek MT5895,
Android TV 11). The motivation is the European right-to-repair and
product-longevity agenda: enabling owners to keep capable hardware useful
longer, including investigating local features such as Miracast reception
after the vendor stops adding them.

## Contents (minimal working tree)

| File | Purpose |
|---|---|
| `ph1m_shell.ps1` | **single entry point**: temporary root with retry + bridge + interactive `uid=0` shell |
| `ph1m_root.ps1` | host-side runner: reboot/ADB/recovery and automatic retries |
| `ph1m_root_once.ps1` | one-clean-boot sequence: KASLR → SELinux `Permissive` → cred swap → bridge/command |
| `ph1m_shell.sh` | Bash equivalent of `ph1m_shell.ps1` for Linux/macOS (and Git Bash/WSL) |
| `ph1m_root.sh` | Bash retry wrapper, equivalent of `ph1m_root.ps1` |
| `ph1m_root_once.sh` | Bash single-clean-boot sequence, equivalent of `ph1m_root_once.ps1` |
| `bin/gl_ph1m_msgname` | static AArch64 ARM64 binary for the read-only KASLR/`task_struct` leak |
| `bin/gl_ph1m_cred` | static ARM64 binary with `write64`, `run` and `bridge` modes |

The repository contains no vendor firmware, proprietary libraries, raw logs
or private TV identifiers. No unnecessary documentation or copied upstream
sources are included.

## Exact `ab21029` kernel validation

The running kernel image was dumped from this owned TV (read-only `boot_a`
access) and its kallsyms were recovered offline with `vmlinux-to-elf`
(`4.19.182-ab21029`, banner `Wed Dec 3 18:24:05 2025`, 78,788 symbols). The
previously used symbol addresses from the public `ab21002` reference are
**identical** on the exact `ab21029` build:

| Symbol | Link-time address (both builds) |
|---|---|
| `_text` | `0xffffff8008080000` |
| `commit_creds` | `0xffffff80080e8c60` |
| `init_cred` | `0xffffff80092e04a8` |
| `init_task` | `0xffffff80092cb0c0` |
| `bm_pmd` / `bm_pte` | `0xffffff80093cf000` / `0xffffff80093d0000` |
| `do_futex` | `0xffffff8008155dfc` |
| `sysctl_perf_event_paranoid` | `0xffffff80092be474` |
| `selinux_state` | `0xffffff800940b468` |

`__arm64_sys_futex`, `__arm64_sys_sendmsg`, `___sys_sendmsg`,
`copy_msghdr_from_user`, `move_addr_to_kernel`, `rt_mutex_adjust_prio_chain`,
`rt_mutex_enqueue`, `remove_waiter`, `sel_read_enforce` and `sel_write_enforce`
also match. Only the build/version strings and unrelated image bytes differ.
Therefore no address constants needed changing; the shipped binaries already
target the exact running build. The dumped kernel image is not redistributed.

## Requirements

- an owned or explicitly authorised Philips TV on build `4.19.182-ab21029`
  (tested on 65OLED806/12, firmware `TPM211EA_R.101.001.005.115`);
- **PowerShell scripts:** Windows with PowerShell 7 (`pwsh`) and ADB in `PATH`,
  or pass `-Adb <path>` (the scripts also try the local Android SDK fallback).
- **Bash scripts:** Linux/macOS (or Git Bash/WSL) with `bash` and ADB in `PATH`,
  or set `ADB=/path/to/adb` / pass `--adb PATH`.

## Quick start

```powershell
pwsh -File .\ph1m_shell.ps1
```

The script performs a clean reboot, measures KASLR, disables SELinux through a
controlled kernel write (`Permissive`), swaps credentials in a normalised child
process (`uid=0`, full capabilities), starts the loopback bridge on
`127.0.0.1:12345`, sets `adb forward` and opens an interactive root shell.
On a failed attempt or watchdog reset it waits for ADB and retries automatically
(16 attempts by default).

### Reliability strategy and measured behaviour

The plain-owner primitive is probabilistic per boot. In the original retry
logic, slot `0x40` hit on roughly 4 of 13 clean boots (~31%); after a miss,
continuing with another write on that same boot usually ended in a watchdog
reset, even with a 10 s settle delay. The safe strategy now used by both
PowerShell and Bash workers is:

- one plain-owner write per clean boot for the SELinux phase;
- if it hits, one credential write on the next fresh slot for the same boot;
- any miss immediately fails that attempt and lets the wrapper reboot cleanly
  for a new KASLR and fresh slots (never reuse a dirty slot).

In the hardware test of this revision, the bridge came up on clean boot
attempt **3** (two misses followed by automatic clean reboots; exit code 0).
This does not guarantee first-boot success — the primitive remains
probabilistic — but avoids stacking risky writes on a destabilised boot and
keeps the process recoverable within the 16-attempt budget. Actual boot count
varies; the holder PID is now identified by its helper-thread count rather
than by ambiguously parsing the log.

### Linux / macOS (Bash)

```bash
./ph1m_shell.sh
# or: bash ph1m_shell.sh
```

The Bash scripts are line-for-line behaviour ports of the tested PowerShell
scripts. They were syntax-checked with `bash -n` and their 64-bit address
arithmetic was verified, but they have not yet been run end-to-end against the
TV; the PowerShell versions are the hardware-tested reference.

### One-shot commands in a single root session

```powershell
pwsh -File .\ph1m_shell.ps1 -Execute "id","getenforce","grep CapEff /proc/self/status","ls -la /data/local/tmp"
```

Options: `-Port` (default 12345), `-MaxBoots` (16), `-Adb`.

```bash
./ph1m_shell.sh --execute "id" --execute "getenforce" --execute "ls -la /data/local/tmp"
```

Bash options: `--port` (default 12345), `--max-boots` (16), `--adb <path>`,
repeatable `--execute <command>`. The lower-level scripts accept
`--command <cmd|--bridge PORT>`.

### Re-entering an already running root bridge (no reboot)

If the bridge is alive on the current boot:

```powershell
adb shell -t "nc 127.0.0.1 12345"
```

Leave the shell with `exit`. Do not kill the `gl_ph1m_cred` holder process.

## Verified on hardware

- `id` → `uid=0(root)`, `CapEff=0000003fffffffff`;
- `getenforce` → `Permissive`;
- `/system/bin/sh` works and reading `boot_a` returns the `ANDROID!` magic;
- multiple commands in one root session without restarting the TV.

## Miracast findings (same TV, temporary root)

Miracast reception was already present on the tested set and did not require
flashing or permanent edits:

- installed app `io.github.panictitan.miracast` 1.0.16 with an active
  `MiracastForegroundService`; required Wi-Fi Direct/network/location
  permissions were granted;
- a root helper `miracast_wfd` was running and serving the app; socket
  inspection showed sink listeners on TCP 7236, 7250, 19000/19001 and UDP
  5353/19000/19001, with H.264/AAC stream-health logging;
- `android.hardware.wifi.direct` and secondary-display support are exposed;
  Wi-Fi P2P history contained CONNECTED records, while the sampled stream at
  rest was 0 Mbps (no active client during that snapshot);
- this is a third-party app + root helper arrangement, not a claim that the
  vendor UI exposes Miracast natively. After the test reboot the optional root
  helper `miracast_wfd` was gone, but starting the installed activity
  (`am start -n io.github.panictitan.miracast/.MainActivity`) restarted its
  foreground service; logcat then confirmed `setMiracastMode(2)`, `WFD IE
  enabled` and mDNS `_display._tcp` registration on port 7250. A real external
  sink client was not part of this test. No system/vendor partition or AVB was
  modified.

## Limitations and warnings

- **Memory only:** no partition is flashed; reboot restores `Enforcing`,
  `uid=2000` and a clean state. Never modify persistent partitions.
- Plain `adb shell` remains `uid=2000`; root lives in a separate child process
  and the localhost bridge until reboot.
- A failed attempt can trigger a watchdog reset; the sequence is probabilistic.
- `init_cred+8` (gid/suid) is modified in RAM until reboot.
- Offsets are validated against the exact running `ab21029` image and match the
  public `ab21002` reference; other builds are unsupported.
- Experimental research software for your own hardware. No warranty.
- Rooting may affect warranty, DRM/streaming behaviour or security posture;
  understand local rules and your device before trying.

## Provenance and licensing

Based on public GhostLock (CVE-2026-43499) research, including
`NebuSec/CyberMeowfia`, `seb5594/GhostLock-sheldon`, `lsteiner13/ghostlock-70pus7906`
and the ARM64 4.19 port `awjdxcy/ghostlock-pju110-4.19-ksu`. The host-side
`ph1m_*.ps1` scripts were written for this project; the binaries are built from
code derived from the upstream PJU110 work. This fork grants no licence to
third-party code — upstream authors' rights remain in force. No Philips/TPV
proprietary files are included.
