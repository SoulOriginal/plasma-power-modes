# Power Modes for KDE Plasma

A Plasma 6 panel widget with three power modes (Eco, Normal and Max), live CPU
and GPU watts, a battery charge limit, and a popup that shows what is holding
the CPU back and what keeps the discrete GPU awake.

It was written for, and measured on, an HP OMEN 16 laptop, and checked on an
HP OMEN 17 (board 8A17). Most of it works on any Intel laptop with Plasma 6.
Parts it cannot confirm on another machine switch themselves off, and the
popup says why.

<p align="center">
  <img src="assets/panel.png" alt="The widget in the panel: mode glyph and watts" width="418"><br>
  <img src="assets/popup-eco.png" alt="Popup in Eco, Deep level" width="290">
  <img src="assets/popup-max.png" alt="Popup in Max while Blender renders on the GPU" width="290">
  <img src="assets/popup-battery.png" alt="Battery section: Battery care and the last 24 hours" width="290">
</p>

## What it does

| Mode | What changes |
|---|---|
| Eco | Lowers the CPU's power limits (RAPL PL1/PL2) and frequency ceiling, and at the deeper levels caps the NVIDIA GPU's clocks. Three levels: Gentle, Deep, Deepest. On AMD, which offers no power limit to write, Deep and Deepest cap the clock instead. |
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
* The panel shows a glyph for the mode (a leaf for Eco, a half circle for
  Normal, a bolt for Max) and CPU watts (`25 W`), with the GPU's watts while
  another program keeps the GPU awake (`25 W · 7 W`). With "Show watts" off
  it shows the mode name instead.
* The popup keeps its size when sections open; drag its edge to make it
  shorter. CPU and GPU watts sit at the top with a chart of the last 10
  minutes, then the three mode tiles. Below them are sections
  that open in place: what keeps the GPU awake, Limits (what limits the CPU
  right now: power limit, temperature, PROCHOT), Heat and fans, GPU, Battery
  with day and week charts and the drain per mode, and Eco changes; last
  comes a Wi-Fi switch. Settings open inside the popup, and are still in
  "Configure Power Modes…" too. While the popup has focus, 1, 2 and 3 pick
  Eco, Normal and Max, and Esc leaves Settings. A failed switch shows its
  error in a bar at the bottom with "Try again".
* A switch for the Wi-Fi card's power save, which the kernel turns on by
  itself and which delays the first request after every pause.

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

**On AMD** the powercap interface only counts energy; it has no limits to
write, and there is no `intel_pstate`. Eco then caps `scaling_max_freq`
(amd-pstate) as a share of the highest boost clock, at Deep and Deepest;
Gentle leaves the CPU alone and only lets the dGPU sleep. Measured on a
Ryzen 9 8940HX (OMEN 16-ap0xxx) under an all-thread load, against 56 W
sustained without a cap:

| Ceiling | 70 % | 60 % | 50 % | 40 % | 30 % |
|---|---|---|---|---|---|
| Package power | 52 W | 44 W | 37 W | 28 W | 26 W |

power-profiles-daemon turns boost off in power-saver, and the kernel then
keeps the ceiling under the base clock on its own. Eco counts that as
applied, remembers an uncapped ceiling as the full boost clock rather than
the base clock it reads at that moment, and Normal brings the full clock
back once boost returns.

The GPU caps use clock locks because this laptop's vBIOS refuses
`nvidia-smi -pl` (power limits). A sleeping GPU is never woken to lock it. A
small root unit reads two sysfs files every 5 s and applies the lock once the
card is awake, and again after every time it slept, since the driver may drop
the lock when the card powers down.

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

Fans inside Max can stay automatic, run at full speed, or follow the CPU's
temperature: Boost goes to full speed from 85 °C until three minutes at or
below 65 °C, Early from 75 °C until three minutes at or below 60 °C. Early
is for long heavy jobs: on this laptop the CPU under sustained load is held
by temperature (96–97 °C), not by its power limits, and with the fans at
full speed it held 116 W. Early's own gain has not been measured yet.
Full speed only returns to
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

**Fans on newer `hp-wmi` (Linux 7.1 and later) on Victus-S boards.** That
driver writes the fan targets `0x2E {0x00, 0x00}` as "automatic" when it
loads and on `pwm1_enable=2`. The controller follows those targets while
its manual-fan countdown runs (EC `0x63`, 120 s), and every `0x10`, sent by
every `platform_profile` write, starts it again. OmenMon, a Windows tool for
these laptops, resets the targets with `{0xFF, 0xFF}` instead. On an OMEN 16-ap0xxx (board 8E35,
Linux 7.2) a Max session held the fans at 0 rpm under full load until the
CPU throttled itself at 100 °C; nothing in that board's firmware steps in
earlier. The same driver would do it on the 16-wf0. So:

* Max is refused wherever `hp-wmi` shows a `pwm1` file next to
  `pwm1_enable`, which it does on Victus-S boards only and only in these
  versions. Full fan speed and automatic are never written there either,
  and the popup warns that every power-profile change can stop the fans
  for up to two minutes.
* Max needs a CPU temperature and fan readings to start, and refuses when
  the fans already read 0 rpm on a hot CPU.
* While Max runs, a fan stall guard checks every 5 s: when every fan has
  read 0 rpm for 20 s with the CPU at 75 °C or more, it sets the fans to
  full speed and watches the tachometers for 15 s. If they move, the fans
  had stopped; if they stay at 0, the kernel cannot read them (older
  `hp-wmi` reads 0 rpm at any speed on the 16-wf0). Either way Max ends,
  says which, and stays off until the next reboot, the fans at full speed.
  It also ends Max when it cannot read the temperature or the fans for 30 s.
* Outside Max the same check runs as a small service, `ecomode-fanwatch`,
  but only where such a driver is loaded: it is enabled by `install.sh` on
  every machine and, anywhere else (the 16-wf0 on Linux 6.18 among them),
  ends at boot without staying in memory; after a kernel update to such a
  driver it starts watching by itself. While it watches it reads the CPU
  temperature every 5 s and the fans only at 75 °C or more: about 0.01 %
  of one core and 20 MiB of memory. On a stall it runs the fans at full
  speed and checks the tachometers, and once the CPU has stayed at 55 °C
  or below for a minute it puts them back to automatic and keeps watching;
  the popup's Laptop card shows what it found (`journalctl -t
  ecomode-fanwatch` has the details). Measured on the OMEN 16-ap0xxx with
  Linux 7.2: the fans stand still for the 120 s after each driver load or
  profile change, then the controller's own curve comes back; inside that
  window they stayed at 0 rpm under full CPU load up to 78 °C until the
  watch ran them up.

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
the average drain asleep on battery, the drain per mode, and how much
capacity the battery has lost since the first record.

Each history line has seven fields: time, charge, on AC (1, 0 or -), charge
mode, status, event, and the power mode (`e`, `n`, `m` for Eco, Normal, Max,
or `-`). The drain per mode counts only time logged since the power mode was
added to the line; older lines have six fields and count for no mode.

The stock kernel does not offer `charge_behaviour` on the HP OMEN 16-wf0,
although the firmware supports it. [`kernel/hp-wmi-charge`](kernel/hp-wmi-charge)
adds it to the kernel's own `hp-wmi` driver through DKMS. See its README for
what it changes and the checks it runs before it replaces anything.

### Wi-Fi power save

The kernel turns 802.11 power save on for every Wi-Fi card when it is built
with `CONFIG_CFG80211_DEFAULT_PS` (Manjaro's is), and NetworkManager leaves it
alone unless `wifi.powersave` is set. While it is on, the card sleeps between
packets, and the first request after a pause waits for it to wake. On
Realtek's rtw89 cards (the 16-wf0 has an RTL8852CE) people report pings to
the router jumping to 15–200 ms that way; with steady traffic the card hardly
sleeps, and here the router answered in 1–2 ms either way.

The switch in the Laptop card shows the card's real state and sets it by
hand (`iw dev <card> set power_save on|off` on every Wi-Fi card). Off costs
roughly 0.5–1.5 W according to published measurements; it was not measured
here. The setting survives reconnects and suspend. A reboot turns power save
back on, and the switch then shows that. If NetworkManager has
`wifi.powersave` set, it writes its own value on every connect.

## Requirements

| | Needed for |
|---|---|
| KDE Plasma 6 | the widget (tested on 6.7; following the KDE slider needs Plasma's D-Bus QML module, present in recent 6.x) |
| Python 3.9 or newer, polkit, systemd | the helpers |
| An Intel CPU with RAPL and `intel_pstate` | Eco's CPU power limits and the "Limited by" line (on AMD Eco caps the clock through amd-pstate) |
| power-profiles-daemon | Max and following the slider (it cannot run next to TLP or auto-cpufreq) |
| PyGObject | Max |
| NVIDIA's driver with `nvidia-smi` | GPU clock caps, GPU readings, Dynamic Boost |
| A battery driver with `charge_behaviour` | Battery care |
| `iw` | the Wi-Fi power save switch |
| HP OMEN 16-wf0 (board 8BAB) or 17-ck1xxx (board 8A17) | Max (on 8BAB with `hp-wmi` up to Linux 6.18); the charge control module is for 8BAB only |

Tested on Manjaro (OMEN 16) and on Nobara 44, a Fedora derivative (OMEN 17,
Linux 7.2, Plasma 6.7, Python 3.14); Eco also on Manjaro with Linux 7.2 on
an OMEN 16-ap0xxx (Ryzen). The installer also knows the package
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

To remove everything and put every setting back (run it as your user: it
also undoes "Keep on Intel GPU" in your Flatpak apps):

```sh
./install.sh --uninstall
kernel/hp-wmi-charge/uninstall.sh     # if installed
```

To update, pull and run the installer again; it restarts the charge service
and the watts sampler when they are running. It first copies the charge
history to `/var/lib/ecomode/charge-history.bak`, for going back to an older
version, which drops the lines it cannot read (after such a step back,
restore the copy before you install a newer version: the installer overwrites
it). Then restart Plasma so the panel loads the new widget:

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
pkexec ecomode off
pkexec ecomode charge on --stop 80   # 50..95
pkexec ecomode charge on --log on    # with the Battery care log (journal, chart)
pkexec ecomode charge off
ecomode charge-history --hours 168   # what the chart shows: 24 or 168 hours
                                     # (--gpu-log: with gpu-log's 24 h, in one call)
ecomode gpu-log --hours 24           # when the GPU woke and who held it (1..48, no root)
ecomode gpu-fix set APP_ID           # keep a Flatpak app on the Intel GPU (or undo)
ecomode set-profile balanced         # move the KDE slider (no root)
pkexec ecomode wifi off              # Wi-Fi power save off until reboot (or on)
journalctl -t ecomode-charge         # Battery care decisions, with reasons
pkexec ecomode-max on --fans boost --gpu-boost
pkexec ecomode-max off
pkexec ecomode-max fans auto         # fans left at full speed back to automatic
                                     # (OMEN 17 and other non-Victus-S boards)
```

Add `--json` for machine-readable output.

## On other machines

| Feature | Elsewhere |
|---|---|
| Max | Button disabled with the reason. It needs board 8BAB or 8A17, `hp-wmi` with a performance profile, and on a Victus-S board a driver that does not zero the fan targets (see above). Another OMEN: see Contributing. |
| Eco CPU limits | Knobs the machine lacks are skipped. On AMD: a clock ceiling at Deep and Deepest, no power limits. |
| GPU clock caps | Only on an NVIDIA card (found by PCI vendor and class) on NVIDIA's driver. With nouveau or no NVIDIA card, Eco changes the CPU only. |
| "Limited by" | Intel only; the register means something else on AMD. |
| Battery care | Greyed out where the battery driver offers no `charge_behaviour`. |

## If the GPU never sleeps

Open the popup. While something holds the card, the "Kept awake by"
section takes the place of the GPU section and names it. It lists every
process with an NVIDIA device open; while the card is awake anyway the popup
also asks the driver, so system processes and KWin (whose files a user
cannot read) are listed too. Both sections draw on a log of when the card
woke during the last day and who held it. The watts sampler writes that log,
so it grows only while "Show watts" is on; a suspend or a stopped sampler
ends an awake stretch instead of counting as awake. It lives in
`/run/ecomode/gpu-wakes` and is gone after a reboot;
`ecomode --json gpu-log [--hours N]` prints it without root.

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

The popup offers that override as a button, "Keep on Intel GPU", under a
Flatpak holder. It appears only when the app holds the card without a
context on it, has loaded NVIDIA's EGL library, and has Mesa's vendor file
in its sandbox. It is one per-user override, needs no root, and takes effect
when the app is restarted. From then on the GPU section (or the "Kept awake
by" one) lists the app as "Kept on the Intel GPU: <app-id>" with an "Undo"
button that removes the override, also once the app no longer holds the
card. The popup finds the overrides where Flatpak keeps them
(`$FLATPAK_USER_DIR/overrides`, else `$XDG_DATA_HOME/flatpak/overrides`, else
`~/.local/share/flatpak/overrides`). On the command line,
`ecomode --json gpu-fix set|undo APP_ID` does the same and refuses to run as
root or under pkexec.

## Files

| File | What |
|---|---|
| `/run/ecomode/state.json` | what Eco changed, to put back |
| `/run/ecomode/gpu.json` | the GPU clock caps Eco set, to put back |
| `/run/ecomode/max.json` | Max's state, rewritten by its keeper every 30 s |
| `/run/ecomode/watts` | the watts sampler's last reading, while "Show watts" is on |
| `/run/ecomode/gpu-wakes` | the GPU wake log, written by the watts sampler, lost at reboot |
| `/run/ecomode/fan-stall.json` | what the fan watch found, kept until reboot |
| `/var/lib/ecomode/charge.json` | the Battery care setting |
| `/var/lib/ecomode/charge-history` | the charge history, 7 days |
| `/var/lib/ecomode/battery-health` | the battery's capacity estimate, 400 days |

## Tests

```sh
python3 tests/test_ecomode.py    # Eco, GPU caps, Battery care, portability
python3 tests/test_max.py        # Max keep-alive, fans, watts sampler
node tests/test_modes.mjs        # the widget's logic
```

They run against a fake sysfs and a fake command runner, without root, and
never touch the real machine. They include machines without an NVIDIA GPU,
with nouveau, without a battery, with a battery that offers no charge
control, with an AMD CPU (amd-pstate, boost switched off under Eco), and
with fans that stop under Max.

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

* **New popup**: a size that never follows the content (drag it shorter),
  CPU and GPU watts with a 10-minute chart at the top, mode tiles, sections that open in place, Settings inside the popup,
  keys 1, 2, 3 and Esc, errors in a bar with "Try again". The panel shows a
  mode glyph and `25 W · 7 W`.
* `ecomode gpu-log` and the GPU wake log in `/run/ecomode/gpu-wakes`
  (written by the watts sampler), `ecomode gpu-fix` and the popup's "Keep on
  Intel GPU" button for Flatpak apps, and a seventh field in the charge
  history with the power mode, for the drain per mode.
* **Fan watch outside Max** where `hp-wmi` can stop the fans (Victus-S
  boards on Linux 7.1 and later): `ecomode-fanwatch.service` runs them at
  full speed when they read 0 rpm on a hot CPU, and the popup says so.
  Elsewhere it ends at boot.
* The fan stall guard proves a stall at full speed before it acts on it,
  so a kernel that reads 0 rpm at any speed is named as such instead of
  being taken for stopped fans.
* **Early** fan mode in Max: full speed from 75 °C until three minutes at
  or below 60 °C, for long heavy jobs (Boost stays at 85 / 65 °C). The
  panel shows `MAX·B+`.
* **Eco on AMD**: where the CPU offers no power limit to write, Deep and
  Deepest cap the clock through amd-pstate. A ceiling the kernel lowers with
  boost off counts as applied, and Normal restores the full boost clock.
  The package temperature comes from k10temp (Tdie where present).
* **Stopped fans under Max**: Max is refused where `hp-wmi` sets the fan
  targets to 0 as "automatic" (Linux 7.1 and later on Victus-S boards), and
  without temperature or fan readings. A fan stall guard ends Max, with the
  fans at full speed, when they read 0 rpm on a hot CPU, and keeps it off
  until reboot. The popup warns on such kernels. The Victus-S board list
  follows the driver's current table.
* **Battery chart**: the band Battery care keeps the charge in, time
  gridlines, a gradient under the line and a quieter sleep shade; labels
  follow the data shown, not the button just pressed.
* The installer works over ssh (it no longer needs a display to ask
  plasmashell its version) and says what Eco can do on the machine.
* `iw` is looked up in absolute directories only, `ecomode status` no longer
  promises automatic fans for an unreadable board, and the polkit policy
  lists the Wi-Fi switch.
* **Wi-Fi power save switch** in the Laptop card: shows whether the card
  sleeps between packets and turns that off or on by hand
  (`ecomode wifi on|off`); `ecomode status` reports it.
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
