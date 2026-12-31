# bt-stale-bond-guard

Drops BlueZ LE bonds that the peer no longer holds, then re-pairs the device
automatically when you press its sync button. Fixes the Xbox-controller-style
connect/disconnect storm on Linux without touching BlueZ or the kernel.

## The problem

A bonded Bluetooth LE device — Xbox Wireless Controller, BLE mouse, keyboard —
loses its side of the bond (pair button held too long, paired to another
host, factory reset). It still remembers your PC as its last host, so it
reconnects. Every ~2 seconds:

```
Device Connected
LE Start Encryption               ← host offers the LTK it still has stored
Encryption Change: PIN or Key Missing (0x06)
Disconnect (Terminated By Local Host)
```

`journalctl -u bluetooth` fills with

```
bluetoothd: profiles/input/hog-lib.c:report_read_cb() Error reading Report value: Request attribute has encountered an unlikely error
bluetoothd: profiles/deviceinfo/deviceinfo.c:read_pnpid_cb() Error reading PNP_ID value: ...
```

Steam sees a controller flapping, and nothing recovers until someone runs
`bluetoothctl remove <MAC>` and re-pairs by hand.

`JustWorksRepairing=always` in `main.conf` doesn't cover this case: it only
acts when the *peer* sends a pairing request, and here the peer just rejects
the key. Windows and Android silently drop the stale bond and re-pair; BlueZ
keeps the LTK forever. No distro changes this (SteamOS carries private BlueZ
patches; everyone else ships the storm).

## What it does

1. Watches `org.bluez.Device1` on the system bus.
2. A **paired** device that connects and drops within 3 s, 5 times inside
   30 s, without `ServicesResolved` ever becoming true → its bond is removed
   (`Adapter1.RemoveDevice`) and a desktop notification says to press sync.
3. The address is remembered for 10 minutes with discovery on. When it
   advertises again (you pressed sync), the guard pairs it with its own
   JustWorks (`NoInputNoOutput`) agent, marks it trusted, and connects.

Net effect: a stale device costs you one press of its sync button. No menus.

Runs as an unprivileged systemd user service. Dependencies: `python`,
`python-gobject`, `bluez`. Optional: `libnotify` for notifications.

## Install

Arch, from the [`[mason]`](https://github.com/MasonRhodesDev/arch-repo) repo
or with `makepkg` in `packaging/`:

```sh
sudo pacman -S bt-stale-bond-guard
systemctl --user enable --now bt-stale-bond-guard
```

Nix, on x86_64-linux and aarch64-linux. The repo is a flake:

```sh
nix build github:MasonRhodesDev/bt-stale-bond-guard
nix profile install github:MasonRhodesDev/bt-stale-bond-guard
```

Newer Nix versions call the second command `nix profile add` and print a
warning for `install`. Both work.

After the install, link the unit from the profile and enable it. If Nix uses
XDG base directories, the profile is `~/.local/state/nix/profile` instead of
`~/.nix-profile`.

```sh
mkdir -p ~/.config/systemd/user
ln -s ~/.nix-profile/lib/systemd/user/bt-stale-bond-guard.service ~/.config/systemd/user/
systemctl --user enable --now bt-stale-bond-guard
```

`enable` reloads systemd, so no separate `daemon-reload` is needed here.

The unit follows the profile. To update:

```sh
nix profile upgrade bt-stale-bond-guard
systemctl --user daemon-reload
systemctl --user restart bt-stale-bond-guard
```

To remove, disable the unit before you remove the package:

```sh
systemctl --user disable --now bt-stale-bond-guard
nix profile remove bt-stale-bond-guard
```

On NixOS, add the flake as the input `bt-stale-bond-guard`, then add this to
the configuration, where `package` is
`inputs.bt-stale-bond-guard.packages.${system}.default` or
`pkgs.bt-stale-bond-guard` from `overlays.default`:

```nix
systemd.packages = [ package ];
systemd.user.targets.default.wants = [ "bt-stale-bond-guard.service" ];
```

Anywhere else: copy `bt-stale-bond-guard` to `/usr/bin` (or `~/.local/bin`
and adjust `ExecStart`), `dist/bt-stale-bond-guard.service` to
`~/.config/systemd/user/`, then enable it.

## Options

```
--flaps N         short cycles before the bond is dropped   (5)
--window S        seconds the cycles must fit in            (30)
--max-up S        connections longer than this are real     (3)
--repair-for S    how long to wait for the sync button      (600)
--no-repair       only drop bonds, never auto-pair
--no-notify       no desktop notifications
-n, --dry-run     log what would happen, change nothing
-v, --verbose     log every connect/disconnect
```

Each is also readable from the environment as `BT_GUARD_FLAPS`,
`BT_GUARD_WINDOW`, `BT_GUARD_MAX_UP`, `BT_GUARD_REPAIR_FOR`,
`BT_GUARD_NO_REPAIR=1`, `BT_GUARD_NO_NOTIFY=1` — convenient in a
`systemctl --user edit bt-stale-bond-guard` drop-in.

Logs: `journalctl --user -u bt-stale-bond-guard`.

## Diagnosing by hand

Which device is storming? `bluetoothd` never says. `btmon` does:

```sh
sudo btmon | grep -A4 'Encryption Change'
# Handle: NNNN (LE-ACL) Address: XX:XX:XX:XX:XX:XX
# Status: PIN or Key Missing (0x06)
```

## Safety

- Only ever removes a device that is `Paired` **and** exhibits the exact
  reject-key pattern. A device with a weak signal that connects, resolves
  services, and drops resets the counter.
- The agent is registered but **not** set as the default agent, so your
  desktop's normal pairing agent (blueman, GNOME, KDE) is unaffected; BlueZ
  uses the guard's agent only for the guard's own `Pair()` calls.
- Discovery is turned on only while a re-pair is pending and off afterwards.

## License

MIT
