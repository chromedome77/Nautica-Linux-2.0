"""Text from elsewhere, made safe for one line of an answer."""


def printable(value, most, squeeze=False):
    """One line without control characters. squeeze also joins runs of spaces."""
    line = "".join(c if c.isprintable() else " " for c in ("" if value is None else str(value)))
    return (" ".join(line.split()) if squeeze else line)[:most]
