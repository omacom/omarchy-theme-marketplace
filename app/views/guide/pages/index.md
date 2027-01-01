In this guide: how to build an Omarchy theme, list it on the marketplace, and install, update or remove themes.

## Make a theme

A theme is a public GitHub repository with a `colors.toml` palette, a `backgrounds/` folder of wallpapers, and a `preview.png` screenshot at the root. Omarchy generates every application's colors from the palette when the theme is applied.

The [Omarchy manual](https://omarchy.org/manual/making-your-own-theme/) has the full guide to building one. Before you submit it:

- Name the repository `omarchy-<name>-theme`. The part between the prefix and suffix becomes the theme's install name — lowercase, only letters, digits, `.`, `_`, `+` and `-`. If another theme already has that name, yours gets your GitHub username added (`gruvbox-yourname`), and the validation report says so.
- Set `mode = "light"` or `mode = "dark"` in `colors.toml` (an empty `light.mode` file at the root also marks a light theme).
- Save a 16:9 screenshot of the theme in use as `preview.png` — see [the preview screenshot](#the-preview-screenshot) below.
- Keep wallpapers a few MB each — `magick in.png -strip -resize '3840>' -quality 82 out.webp`.

### The preview screenshot

Omarchy's theme switcher and the marketplace both show `preview.png`. Capture your whole Omarchy screen with a few apps open, not just the wallpaper, so the palette shows. A submission whose preview is one of its own wallpapers is sent back for a screenshot, and from January 8, 2027 a listed theme with one is taken off the marketplace until it has a real preview.

![Sunset Drive on Omarchy: btop, Neovim, a terminal and the Omarchy menu, with the top bar above them](https://cdn.themes.omarchy.org/v1/previews/sunset-drive/1e6804ed91d531c23fb7487b65db81bb5818c485/1200.webp){: width="1200" height="675" loading="lazy"}

*[Sunset Drive](/themes/sunset-drive)'s preview: btop, Neovim, a terminal and the Omarchy menu, so one screenshot shows the palette in multiple apps.*
{: .caption}

Wallpapers go directly in `backgrounds/`. They can be stills (`jpg`, `png`, `webp`, …) or videos (`mp4`, `m4v`, `mov`, `webm`, `mkv`, `avi`), though a video wallpaper costs far more power than a still. A still can also have two companion videos with the same name, which the background picker never lists:

- an **intro** in `backgrounds/intros/`, played once when the theme or that background is chosen and at login — `backgrounds/intros/road.mp4` for `backgrounds/road.webp`. Aim for five to seven seconds, ending on the still.
- a **loop** in `backgrounds/loops/`, played in the still's place while on AC power — `backgrounds/loops/road.mp4`. Its first and last frames should be the still, and it should run twenty seconds or less.

The boot splash with its drive-unlock prompt and the login screen take the theme's `background`, `foreground`, `accent` and `red` colors. To give them their own, set `splash_background`, `splash_foreground`, `splash_accent` or `splash_error` in `colors.toml`. Themes no longer ship unlock images, and icons are chosen separately under **Appearance → Icons**, so `unlock.png`, `preview-unlock.png` and `icons.theme` at the root aren't used. A [supertheme](#superthemes) can bring its own.

Omarchy drops anything that could run code when a theme is installed from a repo: `.lua` files, terminal configs (`alacritty.toml`, `foot.ini`, `ghostty.conf`, `kitty.conf`), `vscode.json`, and symlinks. Don't build the theme around those — they're regenerated from `colors.toml`.

### Superthemes

From Omarchy v4.7, a theme can change more of the desktop than its colors. Its palette and settings go in a `theme.toml`, and the marketplace marks it as a supertheme when it brings at least one of these:

- **Settings in `theme.toml`** — titlebars or window frames (`[windows]`), the bar or dock (`[bar]`, `[dock]`), desktop icons or widgets (`[desktop]`), a lock screen layout (`[lock]`).
- **Files** — app icons directly in `icons/`, a cursor set in `cursors/`, `fonts/`, a `screensaver/`, `splash/unlock.png` or `splash/shutdown.png`, or a `startup.mp3`, `.ogg` or `.wav`.

There's nothing to fill in: the theme's page lists what it changes, and the gallery's **Super** filter finds it. Using one of Omarchy's own icon or cursor sets doesn't count. Older versions of Omarchy don't read `theme.toml`, so a theme without a `colors.toml` as well is marked **Omarchy v4.7+**.

## Submit a theme

Fill out the [**Submit a theme**](https://github.com/omacom/omarchy-theme-registry/issues/new?template=submit-theme.yml) form with your repository URL. That's the whole submission.

1. A bot validates your repository the same way Omarchy installs it, and comments the report on your issue — usually within minutes.
2. **Passed:** a pull request is opened for a maintainer to merge. Once it is merged, your theme appears with the next catalog build, which runs every six hours.
3. **Needs changes:** fix your repository, then comment `/recheck` on your issue. No need to start over.

Once listed, the marketplace follows your repository's default branch — push changes and the listing updates on the next refresh (every six hours). Updates never need a new submission.

### Add a badge to your README

Link people from your repository to your theme's page with either of these. The Markdown is ready to copy at the bottom of that page, with your theme's name filled in.

![Omarchy Theme Marketplace logo badge](/badge-logo.svg){: width="236" height="28"}

```md
[![Listed on Omarchy Theme Marketplace](https://themes.omarchy.org/badge-logo.svg)](https://themes.omarchy.org/themes/<name>)
```

![Omarchy Theme Marketplace mark badge](/badge.svg){: width="176" height="28"}

```md
[![Listed on Omarchy Theme Marketplace](https://themes.omarchy.org/badge.svg)](https://themes.omarchy.org/themes/<name>)
```

## What gets checked

**Blocks a listing** — repository missing, private, or over 1 GB with its git history; theme files over 400 MB in total; theme files not at the repository root; symlinks; no palette (`colors.toml` or `theme.toml`), or one missing `accent`, `background`, `foreground`, `red`, `yellow`, `green`, `cyan`, `blue` or `magenta`; no `preview.png` at the root, or one narrower than 1000 px; a preview that is just one of the theme's wallpapers (on a new submission now; for themes already listed, from January 8, 2027); no wallpaper directly in `backgrounds/`; an image over 50 MB or 40 megapixels; a repository name that gives an install name Omarchy refuses.

**Shown as notes, never blocks** — files Omarchy drops on install; `mode` missing or declared inconsistently; wallpapers oversized, in other subfolders, or with unusual filenames; an intro or loop with no still of the same name; a preview that isn't 16:9, or until January 8, 2027 on a theme already listed, one that is just a wallpaper; no README, LICENSE, or `omarchy-theme` GitHub topic; scripts or binaries in the repository.

A listed theme is checked again every six hours. If its repository goes missing, turns private, or stops passing these checks, it drops off the marketplace at the next check, and you get a GitHub notification listing what to fix. It comes back automatically once it passes again. There's no need to resubmit.

## Take your theme off the marketplace

Fill out the [**Remove a theme**](https://github.com/omacom/omarchy-theme-registry/issues/new?template=remove-theme.yml) form from the GitHub account that owns the theme's repository. A pull request is opened for a maintainer to merge, and the theme leaves the marketplace with the next catalog build. Copies people have installed stay as they are, and you can submit the theme again whenever you like.

## Install, update, and remove

Every theme page has an install command with the theme's repository address:

```sh
omarchy theme install https://github.com/<artist>/<repository>
```

Or open **Super + Space → Install → Style → Theme** and paste the address.

- **Switch** — Super + Ctrl + T (or **Appearance → Theme**) opens the theme switcher.
- **Update** — `omarchy theme update` pulls the latest commit of each installed theme, or **Update → Extra Themes** in the menu.
- **Remove** — `omarchy theme remove <name>`, or **Remove → Theme** in the menu. Switch to another theme first if the one you're removing is active.

Themes installed from a repository can only contribute colors, wallpapers (with their intros and loops), previews and, from Omarchy v4.7, the pieces of a [supertheme](#superthemes) — never code.

### Directly from Omarchy

The [Theme Marketplace plugin](https://plugins.omarchy.org/plugin.html?id=tahayvr.theme-marketplace) browses this catalog inside Omarchy: search, preview, install, update and remove themes without opening a browser. It installs the commit the marketplace validated. It needs Omarchy 4.6 or newer:

```sh
omarchy plugin add https://github.com/tahayvr/omarchy-theme-marketplace-plugin --enable
```
