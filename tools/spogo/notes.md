spogo reaches albums, playlists and the user's Spotify library. For one song use `spotify-find`, which needs no setup. The Spotify app does the playing.

- Always with `--engine web`. Find: `spogo --engine web search album "be the cowboy mitski" --limit 5 --plain`. Also `playlist`, `artist`, `track`.
- The user's own playlists: `spogo --engine web library playlists --plain`. Discover Weekly is one of them, if they follow it.
- Play what you found, without bringing Spotify forward: `osascript -e 'tell application "Spotify" to play track "spotify:album:…"'`. Playlists work the same way.
