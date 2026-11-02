# Power Modes for KDE Plasma

A Plasma 6 panel widget with three power modes (Eco, Normal and Max), live CPU
and GPU watts, a battery charge limit, and a popup that shows what is holding
the CPU back and what keeps the discrete GPU awake.

It was written for, and measured on, an HP OMEN 16 laptop, and checked on an
HP OMEN 17 (board 8A17). Most of it works on any Intel laptop with Plasma 6.
Parts it cannot confirm on another machine switch themselves off, and the
popup says why.

<p align="center">
  <img src="assets/panel.png" alt="The widget in the panel: mode dot and watts" width="430"><br>
  <img src="assets/popup-eco.png" alt="Popup in Eco, Deepest level" width="400">
  <img src="assets/popup-max.png" alt="Popup in Max while rendering" width="400">
</p>

## What it does

| Mode | What changes |
|---|---|
| Eco | Lowers the CPU's power limits (RAPL PL1/PL2) and frequency ceiling, and at the deeper levels caps the NVIDIA GPU's clocks. Three levels: Gentle, Deep, Deepest. |
| Normal | Nothing. Everything Eco changed is written back to the exact values it found. |
| Max | HP OMEN 16-wf0 and 17-ck1xxx. Keeps the laptop's embedded controller in its performance state (on the 16-wf0 that is what stops the CPU from falling back to 44 W after two minutes). Optional fan modes and NVIDIA Dynamic Boost. |

Alongside the modes:

* Battery care stops charging at 60, 70, 80 or 90 % and resumes 5 % lower,
  also while the laptop sleeps on AC. An optional log shows every decision,
  a chart of the last day or week, battery use while asleep and how the
  battery's capacity changes over the months.
* The popup can follow the KDE Power Profile slider: Power Save turns on Eco,
  Balanced goes to Normal, Performance starts Max. With two-way sync on, Eco
  and Normal picked in the widget move the slider too.
* The panel can show CPU watts, plus GPU watts while something uses the GPU
  (`21·19W`).
* The popup lists CPU limits and what limits the CPU right now (power limit,
  temperature, PROCHOT), the GPU's state, load, clocks and draw, the processes
  that keep it awake, battery health and time left.

## Measured results

Hardware: HP OMEN 16-wf0 (board 8BAB, Core i9-13900HX, RTX 4060 Laptop,
BIOS F.29), Manjaro with Linux 6.18, Plasma 6.7, NVIDIA driver 610.

| What | Before | After |
|---|---|---|
| CPU under full load, performance profile | 95 to 114 W for 2 minutes, then 55 W, then 44 W for good | Max: 92 to 95 W sustained over a 10 minute run (thermally limited at 96 to 97 °C) |
| GPU during a Blender render, 100 % busy | 66 W at 2475 MHz | Deepest: 19 W with the core at 900 MHz, 6 W with memory at 405 MHz as well |
| GPU power limit, performance profile | 80 W | Max with Dynamic Boost: 130.6 W |
| Whole laptop on battery, light desktop use | 42 W, GPU never asleep, fans at 2500 to 2800 rpm | 24 W, GPU powered down, CPU package 7 W, fans stopped |
| Charging at 40 % on AC with Battery care at the stop level | Charging | "Not charging" within 5 s, and charging again within 5 s once released |

The battery row needs explaining. The widget did not save those 18 W by
itself: it showed what kept the GPU awake. On this machine that was a render
job, a desktop application whose toolkit loaded NVIDIA's EGL library, and KDE's own GPU
temperature sensor, which runs `nvidia-smi dmon` for as long as any widget
shows a GPU value. Once nothing held the GPU, it powered down, and the CPU
could reach deeper idle states too.

## How it works

```mermaid
flowchart LR
    W["Widget (QML)"] -- "pkexec, no password<br>for the active session" --> E["ecomode<br>Eco, Battery care"]
    W -- pkexec --> M["ecomode-max<br>Max, watts sampler"]
    W -. "reads (cat)" .-> R["/run/ecomode<br>state files"]
    E --> RAPL["RAPL PL1/PL2<br>intel_pstate ceiling"]
    E --> G["ecomode-gpu.service<br>GPU clock caps"]
    E --> C["ecomode-charge.service<br>charge window"]
    M --> K["ecomode-max.service<br>EC keep-alive"]
    M --> S["ecomode-watts.service<br>watts, limits, GPU"]
    G --> NV["nvidia-smi -lgc / -lmc"]
    C --> B["charge_behaviour<br>(sysfs)"]
    K --> PP["power-profiles-daemon<br>+ platform_profile"]
    S --> R
    K --> R
```

The widget never runs anything as root on its own. It calls two small Python
helpers through `pkexec`; polkit lets the active local session run them
without a password, and every argument is an enum or a bounded number. Long
running parts are systemd units that only exist while they are needed:

* `ecomode-max.service` and `ecomode-watts.service` belong to your session
  and stop at logout, also with lingering on.
* `ecomode-gpu.service` lives while Deep or Deepest is on.
* `ecomode-charge.service` is the only one that survives a reboot, because a
  charge limit matters most while the laptop charges overnight with nobody
  logged in.

Collapsed in the panel, the widget starts a process only when there is
something to watch: a `cat` of one small file every few seconds while Max runs
or watts are shown, and one status read after the power profile changes.

### Eco levels

| Level | PL1 | PL2 | CPU ceiling | NVIDIA GPU |
|---|---|---|---|---|
| Gentle | 35 W | unchanged | unchanged | runtime power management on |
| Deep | 25 W | 35 W | 40 % (configurable) | core clock at most 1500 MHz |
| Deepest | 20 W | 25 W | at most 30 % | core at most 900 MHz, memory at 405 MHz |

Before writing anything, Eco records every value it is about to change in
`/run/ecomode/state.json`. Normal writes those values back and checks each
one. HP's firmware rewrites the CPU power limits whenever the power profile
changes (Fn+P, the KDE slider), so the widget puts Eco back after every
profile change and records the firmware's new value as the one to restore.
A value that someone else changed after Eco wrote it is left alone.

The GPU caps use clock locks because this laptop's vBIOS refuses
`nvidia-smi -pl` (power limits). A sleeping GPU is never woken to lock it. A
small root unit reads two sysfs files every 5 s and applies the lock once the
card is awake, and again after every time it slept, since the driver may drop
the lock when the card powers down.

#### Your own power limits

The settings take PL1, PL2 and the PL1 window (Tau) by hand, over the
level's own (`ecomode on --pl1 30 --pl2 40 --tau 28`; 0 in the settings
means the level's value). A burst limit set this way applies at Gentle too,
and the window, how long the CPU may run above PL1 before the sustained
limit binds, is touched only when set. They are RAPL knobs like the level's
own: recorded before the write, restored exactly by Normal, verified by the
self-test (the window with a tolerance, since the hardware holds it as
`2^Y × (1 + Z/4)` time units and 28 s reads back as 27.98 s), and put back
when the firmware rewrites them. The helper takes whole numbers, 5..250 W
and 1..120 s, and refuses a burst limit under the sustained one, yours or
the level's. An Eco that is on takes a changed setting at once, in the one
call that reverts the old values first.

Intel's RAPL has no PL0: the kernel exposes PL1 (`long_term`), PL2
(`short_term`) and PL4 (`peak_power`, not written). Raising the limits
above the firmware's defaults buys nothing where the embedded controller
caps the CPU on its own, as the 8A17 does at 45 W over PECI (next sections):
the lever is downward.

#### GPU clock offsets through LACT

The other direction for the GPU. The power limit cannot be raised (the
vBIOS holds it; `nvidia-powerd` lifts it with Dynamic Boost, see Max), but
the driver takes **clock offsets** over NVML on Wayland, without X11 or
CoolBits: on an RTX 3060 Laptop (driver 595) the core from −1000 to
+1000 MHz, the memory from −2000 to +6000 MHz.
[LACT](https://github.com/ilya-zlobintsev/LACT) (`lactd`) does exactly that
where it is installed: it keeps the offsets in named profiles, applies them
at boot and again after the card slept, and answers JSON on
`/run/lactd.sock`, which the `wheel` group may use. The widget does not
drive NVML itself, which would fight LACT over the same registers; it asks
LACT, without root or a password, and hides all of this where lactd does
not answer:

* **The GPU clocks card** names the profile in force and lets you pick
  another, LACT's own ("default") included. With the popup open and the
  card awake it also reads the P0 offsets in effect and lets you set them:
  **Apply** writes them into the profile in force and applies them at once;
  LACT then waits for **Keep**, and puts the previous offsets back by
  itself when it does not come within the time it names (the popup counts
  down, with **Revert** to do it sooner). So a value that hangs the GPU is
  gone at the next boot. LACT is asked with `--deep` only, like
  `nvidia-smi`, so the routine poll stays sysfs reads; the offsets go to
  the driver and come only while the card is awake anyway. On another
  vendor's card the profiles still apply; the offsets are NVIDIA's.
* **Max** can select a LACT profile for the GPU ("GPU profile in Max" in
  the settings, the row under Dynamic Boost in the Max card): an overclock
  you defined in LACT, taken when Max starts, with the profile in force and
  its auto-switch recorded in `/run/ecomode/gpu-profile.json`, and put
  back when Max ends: by Normal and by the unit's `ExecStopPost` after a
  logout, a crash or a restart (a new fan mode), so it is taken only once
  the keeper runs. A name LACT does not list refuses Max. The switch
  happens in `ecomode-max` without restarting its keeper, so changing the
  choice while Max runs costs one call.

Clock offsets apply to every P-state at once, and an unstable one hangs
the card: raise in small steps and test under load. The Eco clock caps
above and the offsets are independent: a cap bounds the clock the offset
shifts.

### Max on the HP OMEN 16-wf0

```mermaid
sequenceDiagram
    participant K as ecomode-max (root)
    participant P as power-profiles-daemon
    participant H as hp-wmi
    participant EC as Embedded controller
    K->>P: HoldProfile("performance")
    P->>H: platform_profile = performance
    H->>EC: WMI 0x20008 / 0x10 (starts a 120 s timer)
    loop every 30 s
        K->>H: rewrite platform_profile
        H->>EC: 0x10 again, timer restarts
    end
    Note over EC: without the loop: 55 W, then 44 W,<br>while RAPL still reports 130 W
```

The controller keeps a selected thermal profile for only 120 s after the last
`0x10` query, then limits the CPU through PECI. Linux cannot see that: RAPL
keeps reporting 130 W. Max holds the performance profile and rewrites it
every 30 s. It pauses on battery, ends when you pick another profile by hand,
and ends at logout.

Fans inside Max can stay automatic, run at full speed, or go to full speed
from 85 °C until three minutes below 65 °C. Full speed only returns to
automatic about 2 minutes after the last profile write: on this board the
`hp-wmi` request for "automatic" stops the fans instead, so the widget never
sends it and waits for the controller's own timeout. Other boards take that
request as what it says, and there the widget sends it (next section).

### Max on the HP OMEN 17-ck1xxx (board 8A17)

Hardware: HP OMEN 17-ck1xxx (board 8A17, Core i7-12700H, RTX 3060 Laptop,
BIOS F.15), Nobara 44 with Linux 7.2, Plasma 6.7, NVIDIA driver 595,
power-profiles-daemon 0.30. Measured on 2026-10-22, one reading per second
of RAPL, clocks, temperatures, fans and `nvidia-smi` under `7z b`, `glmark2`
on the RTX and both at once; the runs and what they showed are in
[`docs/8A17-measurements.md`](docs/8A17-measurements.md).

| What | Measured |
|---|---|
| CPU under full load, any profile, keep-alive or not | 82 to 90 W for 20 to 28 s warm (32 to 37 s after 8 min idle), then 44 to 45 W for the rest of the load, at 59 to 79 °C and falling |
| The same, first run after boot | 87 W for the whole minute, and 87 W + 97 W (GPU) for 45 s at 90 °C |
| RAPL PL1/PL2 while capped | 115 W on both the MSR and the MMIO interface; nothing in Linux throttles |
| GPU alone, every mode | 113 to 118 W average, 128 to 134 W peaks (Dynamic Boost), 2000 to 2050 MHz |
| Max (performance held) against balanced, 7z | 68 406 against 67 979 MIPS warm: the same |
| Governor pinned to `performance` under the cap | 16 % slower (57 563 MIPS); the widget does not do that |

The embedded controller caps the CPU at 45 W (the i7-12700H's nominal TDP)
over PECI some 20 to 40 s into any full load, in every profile, and no
profile write lifts it; RAPL keeps reading 115 W. So on this board Max does
not buy sustained CPU power. It is still what keeps the performance profile,
the fan mode and Dynamic Boost where you put them, and the keep-alive is at
worst one redundant write every 30 s. The popup says so in the Max card.

**Fans are the real difference.** `hp-wmi` handles them in two families, and
`pwm1_enable=2` ("automatic") means different things in them:

* On the boards of the driver's Victus-S table (the 16-wf0's 8BAB among
  them) 2 becomes WMI `0x27 {0}` *and* `0x2E {0x00, 0x00}`, and the 8BAB's
  controller takes the latter literally and stops the fans. The widget
  never writes 2 there and waits for the controller's timeout instead, as
  described above.
* On every other OMEN (8A17 among them) 2 is `0x27 {0}` alone, the plain
  "max fans off", and it is the only way back: since Linux 7.x the driver
  itself re-sends "max fans" every 90 s until that write, so fans left at
  full speed stay there until the next boot (seen here after a Max session
  with fans at max). On these boards Max writes 2 whenever the fans should
  be automatic again: when it ends or pauses, when boost has cooled down,
  and at the start when an earlier session left them running. `pkexec
  ecomode-max off` repairs a leftover even with Max already off, and
  `pkexec ecomode-max fans auto` does it by hand.

`power-saver` reads as `cool` or `quiet` here (the firmware offers no
`low-power`), and the widget recognises both.

### Battery care

```mermaid
stateDiagram-v2
    [*] --> Charging
    Charging --> Held: on AC and charge reaches the stop level
    Held --> Charging: charge falls to stop - 5 %
    Held --> Charging: unplugged
    note right of Held: charge_behaviour = inhibit-charge
    note right of Charging: charge_behaviour = auto
```

Battery care uses the kernel's standard `charge_behaviour` property, so it
works with any laptop driver that offers `inhibit-charge` (ThinkPads and some
ASUS models among them). The setting lives in `/var/lib/ecomode/charge.json`.
If the service stops at or above the stop level, charging stays held across
the shutdown. Below it, charging is always set back to normal, so a battery
can never be left unable to charge.

While the laptop is suspended nothing keeps the window, so a systemd-sleep
hook holds charging before a suspend on AC at 50 % or more, and the service
puts the previous mode back on wake. Below 50 %, or on battery, nothing is
held: a nearly flat battery still charges while asleep, possibly to 100 %.
Hibernate and shutdown are left alone; a laptop that is off charges to 100 %
below the stop level. Measured on the 16-wf0: 8 h 45 min asleep on AC at
80 %, woke at 80 %.

The Battery care log is off by default. With it on, every decision goes to
the journal with its reason (`journalctl -t ecomode-charge`), and two small
files feed the popup: `/var/lib/ecomode/charge-history`, one line per change
of charge, power source or mode, kept 7 days, and
`/var/lib/ecomode/battery-health`, the capacity the battery's own controller
estimates, written when the estimate moves and once a day, kept 400 days.
The popup then shows a chart of the last 24 h or 7 days, the last sleep and
the average drain asleep on battery, and how much capacity the battery has
lost since the first record.

The stock kernel does not offer `charge_behaviour` on the HP OMEN 16-wf0,
although the firmware supports it. [`kernel/hp-wmi-charge`](kernel/hp-wmi-charge)
adds it to the kernel's own `hp-wmi` driver through DKMS. See its README for
what it changes and the checks it runs before it replaces anything.

## Requirements

| | Needed for |
|---|---|
| KDE Plasma 6 | the widget (tested on 6.7; following the KDE slider needs Plasma's D-Bus QML module, present in recent 6.x) |
| Python 3.9 or newer, polkit, systemd | the helpers |
| An Intel CPU with RAPL and `intel_pstate` | Eco's CPU limits and the "Limited by" line |
| power-profiles-daemon | Max and following the slider (it cannot run next to TLP or auto-cpufreq) |
| PyGObject | Max |
| NVIDIA's driver with `nvidia-smi` | GPU clock caps, GPU readings, Dynamic Boost |
| A battery driver with `charge_behaviour` | Battery care |
| HP OMEN 16-wf0 (board 8BAB) or 17-ck1xxx (board 8A17) | Max; the charge control module is for 8BAB only |

Tested on Manjaro (OMEN 16) and on Nobara 44, a Fedora derivative (OMEN 17,
Linux 7.2, Plasma 6.7, Python 3.14). The installer also knows the package
names for Arch, EndeavourOS, openSUSE and Debian or Ubuntu (Plasma 6 releases
such as Kubuntu 24.10 or later, Debian 13, KDE neon), but those have not been
tried. Reports are welcome.

## Install

```sh
git clone https://github.com/SoulOriginal/plasma-power-modes.git
cd plasma-power-modes
./install.sh
```

The installer checks what the machine has, tells you how to install anything
missing, copies the widget, installs the helpers, polkit actions and the
charge service (it asks for sudo), and prints which features this machine
supports. Then add the widget: right click the panel, Add Widgets, "Power
Modes".

On an HP OMEN 16-wf0, for Battery care:

```sh
kernel/hp-wmi-charge/install.sh
```

To remove everything and put every setting back:

```sh
./install.sh --uninstall
kernel/hp-wmi-charge/uninstall.sh     # if installed
```

To update, pull and run the installer again; it restarts the charge service
when it is running. Then restart Plasma so the panel loads the new widget:

```sh
git pull
./install.sh
systemctl --user restart plasma-plasmashell.service
```

`./install.sh --dev` links the widget to the checkout instead of copying it,
so edits show up after `systemctl --user restart plasma-plasmashell.service`.

## Command line

```sh
ecomode status                       # state, limits, GPU, battery
ecomode status --deep                # plus GPU readings and who holds the GPU
pkexec ecomode on --level deepest    # gentle, deep or deepest
pkexec ecomode on --pl1 30 --pl2 40 --tau 28   # your own limits over the level's (W, W, s)
pkexec ecomode off
ecomode gpu status                   # LACT's profiles and the one in force (no root)
ecomode gpu status --clocks          # plus the GPU's clock offsets (wakes a sleeping card)
ecomode gpu profile 'Quiet'          # select a LACT profile; 'default' for LACT's own
ecomode gpu offset --core 100 --mem 180   # apply offsets; LACT reverts unless kept
ecomode gpu keep                     # keep them (LACT saves the profile)
ecomode gpu revert                   # the previous offsets back now
pkexec ecomode charge on --stop 80   # 50..95
pkexec ecomode charge on --log on    # with the Battery care log (journal, chart)
pkexec ecomode charge off
ecomode charge-history --hours 168   # what the chart shows: 24 or 168 hours
ecomode set-profile balanced         # move the KDE slider (no root)
journalctl -t ecomode-charge         # Battery care decisions, with reasons
pkexec ecomode-max on --fans boost --gpu-boost
pkexec ecomode-max on --gpu-profile 'Overclock'   # plus a LACT profile for the GPU
pkexec ecomode-max off               # also puts the GPU's LACT profile back
pkexec ecomode-max fans auto         # fans left at full speed back to automatic
                                     # (OMEN 17 and other non-Victus-S boards)
```

Add `--json` for machine-readable output.

## On other machines

| Feature | Elsewhere |
|---|---|
| Max | Button disabled with the reason. It needs board 8BAB or 8A17 and `hp-wmi` with a performance profile. Another OMEN: see Contributing. |
| Eco CPU limits | Knobs the machine lacks are skipped. |
| GPU clock caps | Only on an NVIDIA card (found by PCI vendor and class) on NVIDIA's driver. With nouveau or no NVIDIA card, Eco changes the CPU only. |
| "Limited by" | Intel only; the register means something else on AMD. |
| Your own power limits | RAPL knobs the machine lacks are skipped, like the levels' own. |
| GPU clock offsets | Only with [LACT](https://github.com/ilya-zlobintsev/LACT) running and its socket readable (group `wheel`); the card and the Max row are hidden otherwise. |
| Battery care | Greyed out where the battery driver offers no `charge_behaviour`. |

## If the GPU never sleeps

Open the popup and look at the GPU card. "Kept awake by" lists every process
with an NVIDIA device open; while the card is awake anyway the popup also
asks the driver, so system processes and KWin (whose files a user cannot
read) are listed too.

The desktop itself holds the driver open all the time: SDDM's Xorg, KWin
(6.7 opens every GPU it finds) and the Plasma shell. That does not keep the
card awake, and the popup lists them as such unless a display is connected
to the NVIDIA card. What does keep it awake is anything that asks the driver
every few seconds, `nvidia-smi` above all. Three that are easy to miss:

* KDE's GPU sensors. Any widget that shows a GPU value makes `ksystemstats`
  run `nvidia-smi dmon` permanently. Remove that sensor, or use a widget that
  reads it only while the GPU is busy anyway.
* A sampler that counts the desktop as a holder. Before this was fixed, the
  watts sampler saw KWin and Xorg on the card, asked it for its draw every
  3 s and kept it awake itself; the card slept 2 s after the sampler stopped.
  To check a suspect, stop it for a minute and watch
  `/sys/bus/pci/devices/<dGPU>/power/runtime_status`.
* Applications whose toolkit loads NVIDIA's EGL library even though they draw
  on the integrated GPU. For a Flatpak app this keeps it on Mesa:
  `flatpak override --user --env=__EGL_VENDOR_LIBRARY_FILENAMES=/usr/lib/x86_64-linux-gnu/GL/default/share/glvnd/egl_vendor.d/50_mesa.json <app-id>`

## Tests

```sh
python3 tests/test_ecomode.py    # Eco, the settings' limits, GPU caps, LACT, Battery care, portability
python3 tests/test_max.py        # Max keep-alive, fans, watts sampler, the GPU's LACT profile
node tests/test_modes.mjs        # the widget's logic
```

They run against a fake sysfs, a fake command runner and a fake lactd on a
socket of their own, without root, and never touch the real machine. They
include machines without an NVIDIA GPU, with nouveau, without LACT, without
a battery, with a battery that offers no charge control, and with a CPU that
is not Intel.

## Contributing

Issues and pull requests are welcome, especially reports from other laptops:
what `ecomode status --deep` shows, what works and what does not. If you add
support for another HP board, please include how you checked the firmware
(the ACPI methods involved), as `kernel/hp-wmi-charge` does for 8BAB. For
Max on another OMEN: the board name (`cat /sys/class/dmi/id/board_name`),
whether it is in `hp-wmi`'s Victus-S table, whether the fans return to
automatic after `pkexec ecomode-max off` from a session with fans at max,
and a minute of CPU load with the watts sampler on, as
[`docs/8A17-measurements.md`](docs/8A17-measurements.md) does for 8A17.

## Changes

### Unreleased

* **Your own power limits**: PL1, PL2 and the PL1 window (Tau) from the
  settings, over the level's own, recorded, restored and verified like
  them; a burst limit at Gentle too.
* **GPU clock offsets through LACT**: a GPU clocks card with the LACT
  profile in force, the core and memory offsets with Apply / Keep / Revert
  (LACT's own confirm-or-revert), the vBIOS power limit; Max can select a
  LACT profile for the GPU and puts the previous one back when it ends.
  `ecomode gpu ...` on the command line, no root.
* **HP OMEN 17-ck1xxx (board 8A17)**: Max is available, measured
  (`docs/8A17-measurements.md`), with the popup saying what it can and
  cannot do there.
* **Fans on non-Victus-S boards** (8A17 among them): `pwm1_enable=2` is the
  plain "max fans off" there and the only way back, and `hp-wmi` re-sends
  "max fans" every 90 s until it is written, so fans left at full speed
  stayed there until the next boot. Max now writes automatic back when it
  ends, pauses or boost cools down; `ecomode-max off` repairs a leftover,
  and `ecomode-max fans auto` does it by hand. Boards in the driver's
  Victus-S table (8BAB) keep the silence rule.
* `power-saver` is recognised where the firmware offers `quiet` or `cool`
  instead of `low-power`, so the popup and "Follow KDE profile" see the
  right profile on such boards.
* `ecomode status` reports the board, and `fans.auto_writable`.
* **Battery care while asleep**: a systemd-sleep hook holds charging during a
  suspend on AC at 50 % or more, and the service restores the mode on wake.
* **Battery care log** (off by default): decisions with reasons in the
  journal, a 24 h / 7 day chart, battery use while asleep, and the battery's
  capacity over time.
* **Two-way sync with the KDE profile**: Eco and Normal picked in the widget
  move the slider; leaving Max, the slider moves only after Max has stopped.
* **Fans left at full speed after Max** (16-wf0): the keeper asks the EC
  whether it still holds full speed instead of trusting its own record, waits
  once for it to let go, and the popup says when the fans go back to auto.
* **The dGPU can sleep with the desktop on it**: Xorg, KWin, Xwayland and the
  Plasma shell no longer count as holders unless a display is on the card,
  so the watts sampler and the popup stop polling it awake. The popup lists
  holders the driver reports, KWin and root processes included.

## License

GPL-2.0-or-later. See [LICENSE](LICENSE). The charge control module is a
patch to the Linux kernel's `hp-wmi` driver and carries the same license.
