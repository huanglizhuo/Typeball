# Google Play store listing

- `listings/<locale>/`: title (30), short description (80) and full description (4000).
- `graphics/icon.png` 512×512; `graphics/<locale>/feature.png` 1024×500.
- `screenshots/<locale>/phoneScreenshots/`: 1080×1920, no alpha.

## Retake after a visible UI change

1. Start a throwaway emulator (a Pixel 9 Pro AVD; the tap positions are for its 1280×2856 screen):
   `emulator -avd Pixel_9_Pro -read-only -no-window -no-audio -no-boot-anim -port 5584`
2. `bash Design/PlayStore/capture.sh path/to/typeball.apk` types every screen in both languages, writes `raw/`, then runs `compose.py` (needs Google Chrome and Pillow). It clears the app's data, so it only accepts an emulator.
3. Look at `raw/<locale>/check-undo.png` (one Delete must have brought back the word being corrected), then delete it.
4. Open every image. Pinyin guesses can change with the dictionary, so read the Chinese text. The enlarged ball on image 1 uses fixed coordinates (`BALL` in `compose.py`): update them if the text typed for image 1 changes.
5. Stop the emulator: `adb -s emulator-5584 emu kill`.

Captions and layout live in `compose.py`; `python3 Design/PlayStore/compose.py` recomposes without recapturing.

The ball on the feature graphic is a Blender render, recoloured to match the app:
`blender -b Design/Typeball/Phone/Keyboard.blend -P Design/PlayStore/render_ball.py`
