"""Extract a temporary face for generating mesh lettering. No font files are distributed."""

import sys

from fontTools.ttLib import TTCollection

fonts = TTCollection("/System/Library/Fonts/HelveticaNeue.ttc").fonts
face = next(f for f in fonts if f["name"].getDebugName(6) == "HelveticaNeue-Medium")
face.save(sys.argv[1])
