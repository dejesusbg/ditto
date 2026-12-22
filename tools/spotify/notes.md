spotify-find finds a song's link; the Spotify app plays it. No sign-in needed.

- Play a song: RUN `spotify-find "Pink in the Night" "Mitski"`: the title, then the artist. Always give the artist if the user said it or you know it. Take the line that fits, then `osascript -e 'tell application "Spotify" to play track "spotify:track:…"'`. That doesn't bring Spotify forward.
- The user's words may be misheard: correct a title or artist you recognise. Never play a cover, karaoke or tribute instead: if only those come back, say you couldn't find it.
- A mood or a genre ("some jazz"): pick one well-known song that fits and play it the same way. Just "some music": `osascript -e 'tell application "Spotify" to play'` goes on where it was.
- Pause, skip, volume, and what's playing: Spotify's AppleScript, with nothing to look up.
- Only songs. An album, a playlist or the user's own library needs `spogo`, which asks for a one-time Spotify setup. If the user doesn't want that, `open "spotify:search:words%20here"` shows the results in Spotify.
