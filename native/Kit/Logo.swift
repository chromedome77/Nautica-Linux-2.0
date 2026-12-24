import Glibc

/// How strong the N of the logo is: one slow breath in five seconds, never weaker than a third.
public func pulse(_ seconds:Double)->Double {
    0.67+0.33*cos(seconds*2*Double.pi/5)
}
