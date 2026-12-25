Names differ on every Mac, so list them first, then use the exact name in the same request.

- What's there: `SwitchAudioSource -a -t output`, or `-t input` for microphones. In use now: `SwitchAudioSource -c -t output`.
- Switch: `SwitchAudioSource -t output -s "AirPods Pro"`. The microphone: `-t input`.
- Mute or unmute the microphone: `SwitchAudioSource -t input -m mute`, `-m unmute`.
- The Mac's own speakers are called "MacBook Pro Speakers", "Mac mini Speakers" and so on.
- Bluetooth headphones that aren't in the list aren't connected yet: connect them first, with blueutil if it's there.
- Volume isn't here: `osascript -e 'set volume output volume 30'`. Neither is AirPlay, like a HomePod: say so.
