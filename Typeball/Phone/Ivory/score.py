"""Contact sheet for a single rendered keyboard performance (frames start at 1)."""

FPS, END = 30, 366
# frame, physical switch, printed die (if any). The full 'x' is deliberately corrected.
BEATS = [
    (14, "Shift", ""),
    (23, "H", "H"),
    (38, "E", "e"),
    (50, "L", "l"),
    (59, "L", "l"),
    (72, "O", "o"),
    (84, "Space", ""),
    (99, "W", "w"),
    (110, "O", "o"),
    (120, "R", "r"),
    (130, "L", "l"),
    (141, "X", "x"),
    (159, "Delete", ""),
    (173, "D", "d"),
    (193, "Return", ""),
    (221, "Shift", ""),
    (231, "T", "T"),
    (244, "Y", "y"),
    (255, "P", "p"),
    (267, "E", "e"),
    (276, "B", "b"),
    (288, "A", "a"),
    (299, "L", "l"),
    (308, "L", "l"),
    (321, "123", ""),
    (336, "C", "!"),
    (349, "123", ""),
]
LEFT, STEP = 69, 14
# Three fixed candidate slots. The keyboard has no dependency on a running app.
WORDS = {
    1: ("I’m", "I", "The"),
    14: ("Hello", "How", "Hi"),
    23: ("Hello", "Hi", "How"),
    38: ("Hello", "Hey", "Here"),
    50: ("Hello", "Help", "Held"),
    59: ("Hello", "Hellos", "Hello!"),
    72: ("world", "there", "again"),
    99: ("world", "with", "we"),
    110: ("world", "would", "work"),
    120: ("world", "work", "word"),
    130: ("world", "worlds", "worldly"),
    141: ("world", "worlx", "works"),
    159: ("world", "worlds", "worldly"),
    173: ("again", "today", "wide"),
    193: ("I’m", "I", "The"),
    221: ("Type", "The", "This"),
    231: ("Type", "The", "This"),
    244: ("Type", "Typing", "Typeball"),
    255: ("Type", "Typing", "Typeball"),
    267: ("Typeball", "Type", "Typewriter"),
    276: ("Typeball", "Typeballs", "Typebar"),
    288: ("Typeball", "Typebar", "Typebars"),
    299: ("Typeball", "Typeballs", "Typebar"),
    308: ("is", "and", "works"),
    321: ("!", "?", "&"),
    336: ("!", "?", "+"),
    349: ("I’m", "I", "The"),
}


def advance(key, ch, col):
    if key == "Return":
        return 0
    if key == "Delete":
        return col - 1
    return col + int(bool(ch) or key == "Space")


def stroke(key, f):
    # Positively driven key travel. The latch catches before the hammer reaches paper.
    if key == "Shift":
        return [
            (-4, 0),
            (-3, 0.25),
            (-2, 0.65),
            (-1, 0.96),
            (0, 1),
            (1, 0.82),
            (2, 0.65),
            (11, 0.65),
            (12, 0.34),
            (13, 0.04),
            (14, -0.037),
            (16, 0),
        ]
    if key == "Return":
        return [
            (-5, 0),
            (-4, 0.12),
            (-3, 0.44),
            (-2, 0.78),
            (-1, 0.94),
            (0, 1),
            (3, 1),
            (5, 0.62),
            (7, 0.05),
            (8, -0.045),
            (10, 0),
        ]
    if key == "Space":
        return [
            (-4, 0),
            (-3, 0.17),
            (-2, 0.63),
            (-1, 0.94),
            (0, 1),
            (1, 0.97),
            (2, 0.60),
            (3, 0.26),
            (4, 0.03),
            (5, -0.04),
            (7, 0),
        ]
    if key in ("Delete", "123"):
        return [
            (-4, 0),
            (-3, 0.16),
            (-2, 0.55),
            (-1, 0.92),
            (0, 1),
            (1, 0.97),
            (2, 0.66),
            (3, 0.19),
            (4, -0.04),
            (6, 0),
        ]
    return [
        (-5, 0),
        (-4, 0.19),
        (-3, 0.61),
        (-2, 0.94),
        (-1, 1),
        (0, 0.94),
        (1, 0.62),
        (2, 0.23),
        (3, 0.0),
        (4, -0.035),
        (5, 0),
    ]
