# Calculator

Calculator has three views: **Basic** (⌘1), **Scientific** (⌘2) and **Graph** (⌘3). Everything is worked out on this computer.

## Basic and Scientific

Click the keys or type. What you entered stays visible until you press **=**, and × comes before +. Pressing **=** again repeats the last step. **⌘C** copies the result and **⌘V** pastes a number.

In Scientific, **2nd** turns keys such as sin into their inverse, and **Rad** or **Deg** switches the angle unit. You can also type `p` for π, `s` for sin, `c` for cos, `t` for tan, `l` for ln and `r` for a square root.

## History

Click the clock beside the three views, or choose **View → Show History**. The newest calculation is on top. Click one to use its result. In the middle of a sum, such as `10 +`, it becomes the next number. Otherwise it starts a new calculation.

Right-click an entry to copy its result or the whole calculation. Calculator keeps up to 100 calculations after you close it. **Clear** removes them after asking.

## Graph

Type a formula and it is drawn as you type. Press Return for another one. The view changes between 2D and 3D with the formula you are editing.

| What | Example |
| --- | --- |
| A curve | `y = sin(x)` or `x = y^2` |
| An equation | `x^2 + y^2 = 25` |
| Polar | `r = 4cos(3θ)` |
| A point or a path | `(2, 3)` or `(cos t, sin t)` |
| A surface | `z = sin(x) cos(y)` |
| A solid | `x^2 + y^2 + z^2 = 25` |
| A number for the others | `a = 2`, then `y = a x` |

Drag to move a flat graph or to turn a 3D one. Scroll to zoom. Point at a curve to read its value. Click a colored dot to hide or show that formula. **⌘0** resets the view. Angles in graphs are always in radians.

## Three rings and a sphere

![Three colored rings around a gold sphere in Calculator's Graph view](showcase/calculator-3d.png)

Open **Graph** and enter one equation per row:

```text
(sqrt(x^2+4y^2)-8)^2+z^2=2
(sqrt(y^2+4z^2)-8)^2+x^2=2
(sqrt(z^2+4x^2)-8)^2+y^2=2
x^2+y^2+z^2=4
```

Drag the graph to turn it. Hide two rings with their dots to see the sphere through the third. The last equation makes a sphere of radius 2. Change its right side to 9 and predict where the larger sphere will touch the rings.

## Where things are in the source

* [Calculator.swift](../native/Swift/Apps/Calculator/Calculator.swift): the window, keys, menus and what is saved.
* [Mathematics.swift](../native/Kit/Mathematics/Mathematics.swift): reading formulas, the keys and the history.
* [Graph.swift](../native/Kit/Mathematics/Graph.swift): what a formula describes and how it is drawn.
* [calculator.py](../native/tests/calculator.py): the test that uses the window as a person would.

Versions before 0.5.0-201.1 also had Tape, Study, a math tutor and a PDF note. Formulas saved by those versions still open. A note stays in the preferences, but is no longer shown.
