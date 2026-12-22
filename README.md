# nbfc-waybar

**nbfc-waybar** is a simple Gtk-based Waybar custom module for [nbfc-linux](https://github.com/nbfc-linux/nbfc-linux).

It is written in C.

Installation
------------

### Packages

| Operating System        | Download                       | Command                                                                            |
|-------------------------|--------------------------------|------------------------------------------------------------------------------------
| Arch Linux              | [1.0.0](https://github.com/nbfc-linux/waybar-nbfc/releases/download/1.0.0/arch-linux-nbfc-waybar-git-1.0.0-1-x86_64.pkg.tar.zst)       | `sudo pacman -U ./arch-linux-nbfc-waybar-git-1.0.0-1-x86_64.pkg.tar.zst`                                             |
| Debian Trixie           | [1.0.0](https://github.com/nbfc-linux/waybar-nbfc/releases/download/1.0.0/debian-trixie-nbfc-waybar_1.0.0_amd64.deb)   | `sudo apt install ./debian-trixie-nbfc-waybar_1.0.0_amd64.deb`                                       |
| Debian Bookworm         | [1.0.0](https://github.com/nbfc-linux/waybar-nbfc/releases/download/1.0.0/debian-bookworm-nbfc-waybar_1.0.0_amd64.deb) | `sudo apt install ./debian-bookworm-nbfc-waybar_1.0.0_amd64.deb`                                     |
| Ubuntu Resolute         | [1.0.0](https://github.com/nbfc-linux/waybar-nbfc/releases/download/1.0.0/ubuntu-resolute-nbfc-waybar_1.0.0_amd64.deb) | `sudo apt install ./ubuntu-resolute-nbfc-waybar_1.0.0_amd64.deb`                                     |
| Ubuntu Noble            | [1.0.0](https://github.com/nbfc-linux/waybar-nbfc/releases/download/1.0.0/ubuntu-noble-nbfc-waybar_1.0.0_amd64.deb)    | `sudo apt install ./ubuntu-noble-nbfc-waybar_1.0.0_amd64.deb`                                        |
| Ubuntu Jammy            | [1.0.0](https://github.com/nbfc-linux/waybar-nbfc/releases/download/1.0.0/ubuntu-jammy-nbfc-waybar_1.0.0_amd64.deb)    | `sudo apt install ./ubuntu-jammy-nbfc-waybar_1.0.0_amd64.deb`                                        |
| Linux Mint 22 (Wilma)   | [1.0.0](https://github.com/nbfc-linux/waybar-nbfc/releases/download/1.0.0/linux-mint-22-nbfc-waybar_1.0.0_amd64.deb)   | `sudo apt install ./linux-mint-22-nbfc-waybar_1.0.0_amd64.deb`                                       |
| Linux Mint 21 (Vanessa) | [1.0.0](https://github.com/nbfc-linux/waybar-nbfc/releases/download/1.0.0/linux-mint-21-nbfc-waybar_1.0.0_amd64.deb)   | `sudo apt install ./linux-mint-21-nbfc-waybar_1.0.0_amd64.deb`                                       |
| Fedora 45               | [1.0.0](https://github.com/nbfc-linux/waybar-nbfc/releases/download/1.0.0/fedora-45-nbfc-waybar-1.0.0-1.x86_64.rpm)       | `sudo dnf install ./fedora-45-nbfc-waybar-1.0.0-1.x86_64.rpm`                                           |
| Fedora 44               | [1.0.0](https://github.com/nbfc-linux/waybar-nbfc/releases/download/1.0.0/fedora-44-nbfc-waybar-1.0.0-1.x86_64.rpm)       | `sudo dnf install ./fedora-44-nbfc-waybar-1.0.0-1.x86_64.rpm`                                           |
| Fedora 43               | [1.0.0](https://github.com/nbfc-linux/waybar-nbfc/releases/download/1.0.0/fedora-43-nbfc-waybar-1.0.0-1.x86_64.rpm)       | `sudo dnf install ./fedora-43-nbfc-waybar-1.0.0-1.x86_64.rpm`                                           |
| OpenSuse (Tumbleweed)   | [1.0.0](https://github.com/nbfc-linux/waybar-nbfc/releases/download/1.0.0/opensuse-nbfc-waybar-1.0.0-1.x86_64.rpm)        | `sudo zypper install ./opensuse-nbfc-waybar-1.0.0-1.x86_64.rpm`                                         |
| Void Linux              | [1.0.0](https://github.com/nbfc-linux/waybar-nbfc/releases/download/1.0.0/void-waybar-nbfc-1.0.0_1.x86_64.xbps)            | `sudo xbps-rindex -a ./void-waybar-nbfc-1.0.0_1.x86_64.xbps && sudo xbps-install -y -R . void-waybar-nbfc-1.0.0_1.x86_64.xbps` |
| Alpine Linux            | [1.0.0](https://github.com/nbfc-linux/waybar-nbfc/releases/download/1.0.0/alpine-waybar-nbfc-1.0.0-r0.apk)          | `sudo apk add --allow-untrusted ./alpine-waybar-nbfc-1.0.0-r0.apk`                                |

The module is published to the AUR as `nbfc-waybar`, so Arch Linux users can
also install it with:

    yay -S nbfc-waybar

Usage
-----

Add the module to your Waybar config (`~/.config/waybar/config.jsonc`):

```json
    "custom/nbfc": {
        "exec": "nbfc-waybar",
        "return-type": "json",
        "interval": 5,
        "on-click": "nbfc-waybar --popup",
        "tooltip": true
    }
```

`return-type` must be `json`: without it Waybar treats the module output as plain
text and shows the raw JSON line as the label. The module shows one
`<name> <speed>%` segment per fan, or `<name> auto` while the
fan is in auto mode, and `offline` while the daemon is unreachable. Left-clicking
the module opens a popup with one slider and one `Auto` checkbox per fan;
left-clicking again closes the popup. Waybar does not hand the module geometry to
external scripts, so the popup is positioned by the compositor.

Optional styling, e.g. in `~/.config/waybar/style.css`:

```css
#custom-nbfc.offline {
    color: red;
}
```

Development
-----------

The client library [nbfc-lib](https://github.com/nbfc-linux/nbfc-lib) is
vendored into `src/` (`nbfc.h`, `nbfc.c`, `nxjson.h`, `nxjson.c`). After
updating a local nbfc-lib checkout, run `./update_nbfc_lib.sh
[path-to-checkout]` to refresh these files; the script defaults to the
gitignored in-project checkout at `./nbfc-lib/`.
