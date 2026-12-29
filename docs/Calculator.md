# Studying with Calculator

Open **Calculator → Study** (⌘5). Choose a topic on the left. Each example starts with editable values. Tab moves between fields. Change a value and watch the picture and steps update. **Reset** restores the example for that topic.

Try **Practice** to hide the steps on a single-number problem. Type a number or an expression, then press Return to check it. For example, `9/3` and `3` give the same answer. Use **Show Steps** to compare methods. Practice checks the value within 0.1% or a small absolute tolerance near zero. Enter the number without units.

## Start with a question

You can type a problem from any worksheet. Try `solve 3x + 4 = 19`, `x^2 - 4 = 0`, `derivative of x^2 at x=3` or `integrate x^2 from 0 to 2`. Study selects the topic, fills the fields and computes the steps and plot locally. Signed area uses a trapezoid estimate. **Undo** restores the previous worksheet after an automatic change.

Try `graph y=sin(x)` for a separate graph inside Study. **Back to Worksheet** returns to the last example. Your Graph tab keeps its own formulas. A question with no useful plot gets the space to itself.

With a tutor selected, try “A ball leaves level ground at 30 m/s and 45°. How far does it go without drag?” Then ask “What if the angle is 60°?” Both axes use the same distance scale so you can see the steeper launch. Check the filled values against your question. Calculator validates and solves the inputs, but a tutor can misinterpret the problem.

## Experiments to try

| Example | Try this | What to look for |
| --- | --- | --- |
| Sample & z-scores | Click the dots for students 3 and 6. | The blue line is the sample mean. A score below it has a negative z-score. The sample SD uses n − 1. |
| Paired t-test | Keep participants in order. Exchange the Before and After lists. | Changing the direction reverses the sign of t and the standardized change. The two-sided p-value stays the same. |
| Correlation | Change the last score from 91 to 55. | One observation can change the line and Pearson’s r. A linear association alone cannot establish cause. |
| Linear equation | Keep b and c fixed, then double a. | The solution to ax + b = c halves. |
| Two equations | Enter `1,2,3` and `2,4,6`, then change 6 to 7. | The first pair describes one line twice. The second pair has no common point. |
| Matrix transform | Enter `0,-1` and `1,0` as the rows. | The vector (2, 3) rotates to (−3, 2). The determinant is 1. |
| Quadratic roots | Set a = 1 and b = −2. Raise c from −3 to 1 and then 2. | Two real roots merge. When the curve clears the axis, the roots form a complex conjugate pair. |
| Newton’s method | Press **Take Next Step** several times. | The estimate approaches 1.52138 for the example cubic. Check the residual at each step. Other functions or starting points may fail to converge. |
| Tangent slope | Enter `x^2` and set x to 3. Click another point on the plot. | The orange line has slope 6 at x = 3. A symmetric difference estimates the derivative. Angles are in radians. |
| Signed area | Enter `x^2` over `0,2`. Increase the strip count from 8 to 80. | The estimate approaches 8/3. Reversing the bounds changes the sign. Use a continuous function on the interval. |
| Projectile motion | Compare 30° and 60° at the same initial speed. | Both launches cover the same distance. The higher launch takes longer. This model assumes level ground, constant gravity and no drag. |

For a paired test, use one before and one after score per person. The displayed test compares the mean of after minus before with zero. It assumes independent pairs and approximately normal differences. A small p-value alone cannot tell you the size or practical importance of a change.

## Three rings and a sphere

[![Three colored rings and a gold sphere in Calculator on Native 0.5.0-143.1](showcase/calculator-3d.png)](showcase/rings.mp4)

Open **Calculator → Graph** (⌘3) and select **3D**. Start with an empty graph. Choose **+ Add** and enter one equation per row. Press Return to get the next row.

```text
(sqrt(x^2+4y^2)-8)^2+z^2=2
(sqrt(y^2+4z^2)-8)^2+x^2=2
(sqrt(z^2+4x^2)-8)^2+y^2=2
x^2+y^2+z^2=4
```

Drag the graph to turn it. Click the blue and red dots to hide those rings. Turn the green ring until you can see the sphere through it. Click the dots again to restore the full figure.

The first ring follows an ellipse in the xy plane. The next two cycle the coordinates to put their ellipses in the yz and zx planes. The last equation makes a sphere of radius 2. Change its right side to 9 and predict where the larger sphere will touch the rings. Use the home button to reset the camera.

## Tape and graphs

Press **=** in Basic (⌘1) or Scientific (⌘2), or choose **Add to Tape** in Study. Tape (⌘4) keeps up to 200 calculations in the current session. Type an expression directly on Tape and press Return. Select a row to copy it, or choose **Use Result** to continue with a single numeric result in Basic. Save a PDF before signing out to keep a record. Review any Graph notes and plots included in the PDF.

Graph (⌘3) accepts expressions such as `y = sin(x)` and `z = sin(x) cos(y)`. Graph uses radians. Use **Undo Change** to restore formulas after an AI plot change.

## Asking for help

Ask a focused question such as “Why does the paired test use differences?” or “How would air resistance change the model?” Include the quantities, units and what you need to find. An unclear question can prompt a follow-up. After two off-topic reminders, a third unrelated request pauses replies across Calculator. A math question resumes replies.

The worksheets and numeric checks run locally. For open-ended questions, select a provider in **Settings → Nautica AI**. Online tutoring can send your current question, the previous math exchange and the active example, selected tape line or graph formulas. Keep student records private. Use invented or de-identified scores and check AI explanations against the calculation.
