spicetify changes the Spotify app itself. `apply` and `restore` restart Spotify, so the music stops for a moment.

- What's on now: `grep -E '^(current_theme|color_scheme|extensions|custom_apps|version|with) ' "$(spicetify -c)"`. `version` is the Spotify it was applied to.
- Themes on this Mac: `ls "$(dirname "$(spicetify -c)")/Themes"`. A theme's colour schemes are the `[names]` in its `color.ini`.
- Change the theme: `spicetify config current_theme NAME color_scheme SCHEME && spicetify apply`. If it's `marketplace`, the user picks themes inside Spotify, under Marketplace, and there's nothing to run.
- Extensions that come with it: autoSkipExplicit, autoSkipVideo, bookmark, fullAppDisplay, keyboardShortcut, loopyLoop, popupLyrics, shuffle+, trashbin, webnowplaying. On: `spicetify config extensions NAME.js && spicetify apply`. Off: the same with `NAME.js-`.
- Custom apps: lyrics-plus, new-releases, reddit. On: `spicetify config custom_apps NAME && spicetify apply`. Off: `NAME-`.
- The first time, or when a Spotify update undid it: `spicetify backup apply`.
- Take everything off, or Spotify looks broken: `spicetify restore`. `spicetify backup apply` puts it back.
- Never download a theme or an extension: they run inside the user's Spotify account. Say it has to come from Marketplace.
