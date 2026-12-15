"""Bake only the master-cast overrides. Pass the same CC0 GLTF and Godot path."""
import pathlib
import sys
import bake_casts as library

# Shoulder keys describe a two-stage cross-body wind-up and a full-body lean
# into the master beam, with separate and clearly readable support hands.
library.ARM.update({
    "marshal": ((35, 11,11), ( 3,-4,-5), (-1, 5, 2), ( 2,-1,4), .12),
    "clasp":   ((-6, 19,23), ( 4,-4,-3), ( 0, 4, 2), (-3, 0,3), .43),
    "fray":    ((25, 28,18), ( 4,-2,-3), ( 1, 4, 1), (-3,-1,4), .05),
    "anchor":  ((30,-12,35), ( 4,-4,-1), ( 0, 2, 4), (-3,-2,3), .11),
    "rend":    ((30,  2,39), ( 3,-2,-3), ( 1, 0, 5), (-2,-2,3), .08),
    "shape":   (( 3,  1,35), ( 3,-4, 0), (-2, 4, 1), (-4, 1,2), .22),
})
library.CLIPS={
    "Icy_Spear":[
        (.16, 14,23,  9, 3,90, 4,"dip","shape"),
        (.36, 28,19, 18, 4,84, 5,"clasp","marshal"),
        (.55, 10,-8, -7,-2,92,-2,"fray","lift"),
        (.75,-58,-10,-17,-9,90,-8,"back","shape"),
        (.87,-36, 4,-10,-5,85,-3,"high","ward"),
        (1.0, 39,26,  9, 4,82,15,"pierce","trail"),
        (1.09,51,35, 16, 9,80,19,"drive","fan"),
        (1.20,38,32,  9, 7,82,14,"down","open"),
        (1.36,18,17,  0, 4,88, 7,"turn","fall"),
        (1.72,*library.SETTLE)],
    "Lightning_Storm":[
        (.15,-8,31, 4,-4,83,-2,"scoop","scoop"),
        (.30,-13,20,-8,-6,78,-5,"clasp","clasp"),
        (.48,-9, 9,-12,-5,83,-8,"marshal","fan"),
        (.66, 5,-8,-7,-5,88,-6,"fray","fray"),
        (.82, 3,-9, 2,-3,88,-8,"sky","crown"),
        (.93, 0, 7,-4,-3,83, 3,"guard","guard"),
        (1.0, 17,24,-7,0,80,10,"reach","hover")],
}
library.LOOPS={
    "Lightning_Storm":[
        (.14,"rend","anchor"),(.37,"anchor","rend"),(.63,"push","anchor"),
        (.87,"rend","rend"),(1.19,"anchor","rend"),(1.51,"push","anchor"),
        (1.77,"rend","rend"),(1.93,"anchor","hover")],
}

library.rig,library.rest,library.parent=library.read_rig()
library.grips,library.breath,library.period=library.load_source(pathlib.Path(sys.argv[1]))

library.save(sys.argv[2],"res://art/miku/master_casts.res")
