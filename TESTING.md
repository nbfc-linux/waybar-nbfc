# Testing

## Distributions

Test on every distribution nbfc-linux ships packages for:

- Arch Linux
- Debian Bookworm
- Debian Trixie
- Ubuntu Jammy
- Ubuntu Noble
- Ubuntu Resolute
- Linux Mint 21
- Linux Mint 22
- Fedora 43
- Fedora 44
- Fedora 45
- openSUSE Tumbleweed
- Void Linux
- Alpine Linux

## Fake daemon

The fake daemon `fake_nbfc_server.py` lives in the
[nbfc-lib](https://github.com/nbfc-linux/nbfc-lib) repository:

    python3 fake_nbfc_server.py --fan=cpu --fan=gpu

## Bar mode

- One segment per fan: `<name> <speed>%`, or `<name> auto` in auto mode.
- Tooltip lists temperature, current speed and auto/manual per fan.
- Unreachable daemon or socket: label `offline`, CSS class `offline`.
- Every invocation prints exactly one valid JSON line (waybar
  `return-type: json`); malformed or empty daemon responses must not crash it.

## Popup

- One slider (0-100) and one `Auto` checkbox per fan; initial values match
  the daemon state.
- Slider changes and Auto toggles reach the daemon (verify via `nbfc status`
  or the bar text).
- Clicking the module again closes the popup; focus-out closes it too.
- With the daemon unreachable the popup exits non-zero without a window.

## Packaging

- Install the package on each distribution above; waybar loads the module and
  all GTK runtime dependencies resolve.