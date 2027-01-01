# App Store screenshots

iPhone 6.9" only (the app targets iPhone), 1320×2868, sRGB, no alpha, light mode.

Retake after any visible UI change:

1. Check the vendored engine and dictionary exist (see the root README).
2. `bash Design/AppStore/capture.sh` — builds Release from a scratch copy, creates or reuses the `Typeball-Store` simulator, types every screen through `StoreShots.swift`, writes `raw/`, then runs `compose.py` to write `screenshots/`.
3. Open every image and check it. Pinyin guesses can change with the dictionary, so read the Chinese text. The enlarged ball on image 1 uses fixed coordinates (`BALL` in `compose.py`): if the text typed for image 1 changes, update them.
4. Delete the simulator: `xcrun simctl delete Typeball-Store`.

Captions and layout live in `compose.py`; `python3 Design/AppStore/compose.py` recomposes without recapturing.
