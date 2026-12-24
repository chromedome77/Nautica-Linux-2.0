"""Shows how warm this computer is, and tells you when it gets too hot. An example of an extension for Pacific."""
import pacific

NAMES = {"processor": "Processor", "graphics": "Graphics", "disk": "Disk"}
highest, above, told = {}, 0, False


def written(celsius):
    return f"{celsius*9/5+32:.0f} °F" if pacific.settings["Unit"] == "°F" else f"{celsius:.0f} °C"


while True:
    # The warmest sensor of each kind.
    now = {}
    for sensor in pacific.temperatures():
        if sensor["kind"] in NAMES:
            now[sensor["kind"]] = max(sensor["celsius"], now.get(sensor["kind"], -300))
    for kind, celsius in now.items():
        highest[kind] = max(celsius, highest.get(kind, -300))

    wanted = pacific.settings["Show"].lower()
    kind = max(now, key=now.get, default=None) if wanted == "highest" else wanted
    if kind in now:
        lines = [f"{NAMES[k]}: {written(now[k])}, highest {written(highest[k])}" for k in NAMES if k in now]
        pacific.menu(written(now[kind]), lines, ["Forget the Highest"])
        # One short peak is normal. Two measurements above the limit are not, and one message is enough until it has cooled down.
        limit = pacific.settings["Limit"]
        above = above+1 if now[kind] > limit else 0
        if now[kind] < limit-5:
            told = False
        if above >= 2 and not told and pacific.settings["Warn"]:
            told = True
            pacific.notify("It is getting hot", f"{NAMES[kind]}: {written(now[kind])}. Your limit is {written(limit)}.")
    else:
        pacific.menu("– °", ["This computer doesn't tell this temperature."])

    event = pacific.wait(pacific.settings["Seconds"])
    if event and event.name == "button":
        highest.clear()
