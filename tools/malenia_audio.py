# SPDX-License-Identifier: CC0-1.0
"""Generate the six original mono CC0 Malenia sounds with Python 3 and FFmpeg."""
from array import array
from math import cos, exp, pi, sin, tanh
from pathlib import Path
from random import Random
import subprocess

RATE = 24000
DEST = Path(__file__).resolve().parents[1] / "art" / "keep"
TAU = 2*pi


def synth(name, seconds):
    rng = Random(5413)
    samples = []
    drift = hiss = 0.0
    for i in range(round(RATE*seconds)):
        t = i/RATE
        n = rng.uniform(-1, 1)
        drift += .033*(n-drift)
        hiss += .43*(n-hiss)
        air = hiss-.8*drift
        if name == "rise":
            p = t/seconds
            sheen = sin(TAU*(194*t+212*t*t)) + .29*sin(TAU*(288*t+164*t*t))
            warm = .35*sin(TAU*(67*t+13*t*t))
            sample = (air*1.1 + sheen*.29 + warm) * sin(pi*p)**1.43 * (.4+.6*p)
        elif name == "thrust":
            blade = sin(TAU*(371*t+149*exp(-3.2*t)))+.35*sin(TAU*(935*t+72*exp(-4.3*t)))
            sample = .30*blade*exp(-7.3*t)+1.62*air*exp(-10*t)+.19*sin(TAU*(67*t+3*exp(-8*t)))*exp(-9*t)
        elif name == "dance":
            smear = sin(TAU*(286*t+11*exp(-8*t))) * sin(60*t)**2
            sample = (1.57*air + .46*smear + .15*sin(TAU*741*t)) * exp(-7*t)
        elif name == "echo":
            phantom = .31*sin(TAU*(195*t+20*exp(-6*t)))+.16*sin(TAU*(283*t+15*exp(-4*t)))
            sample = (air*.88*exp(-3*t)+phantom)*exp(-3.4*t)*(.81+.19*cos(52*t))
        elif name == "fall":
            sample = (.39*sin(TAU*(97*t+5*exp(-5*t)))+.21*sin(TAU*(176*t+9*exp(-4*t)))+
                      air*.36+.11*sin(TAU*293*t)) * exp(-1.91*t)
        else:
            pulse = .63*sin(TAU*(54*t+9*exp(-7*t))) + .24*sin(TAU*(97*t+8*exp(-4*t)))
            swell = .93*drift*exp(-1.6*t) + .80*air*exp(-5.3*t)
            seeds = .19*sin(TAU*(281*t+46*t*t))*cos(31*t)*exp(-2.01*t)
            sample = pulse*exp(-5.6*t)+swell+seeds
        samples.append(sample*min(1.0, t/.011))
    processed = []
    for i, sample in enumerate(samples):
        for delay, gain in ((43,.21),(61,-.12),(93,.16),(159,.09),(227,.07)):
            j = i-round(delay*RATE/1000)
            if j >= 0:
                sample += gain*samples[j]
        processed.append(round(32760*.88*tanh(sample)*min(1.,(len(samples)-i)/(.088*RATE))))
    subprocess.run(
        ["ffmpeg", "-loglevel", "error", "-y", "-f", "s16le", "-ar", str(RATE),
         "-ac", "1", "-i", "-", "-c:a", "libvorbis", "-q:a", "4", str(DEST/f"malenia_{name}.ogg")],
        input=array("h", processed).tobytes(), check=True)


if __name__ == "__main__":
    for key, duration in (("thrust", .61), ("dance", .53), ("rise", 1.65),
                          ("bloom", 1.61), ("echo", .8), ("fall", 1.9)):
        synth(key, duration)
