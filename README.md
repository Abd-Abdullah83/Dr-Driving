<div align="center">

<img src="assets/banner.svg" alt="DR . DRIVING LITE — 8088 assembly driving game" width="100%">

<br>

![CPU](https://img.shields.io/badge/CPU-8088-ff8a1c?style=for-the-badge&logo=intel&logoColor=white)
![Assembler](https://img.shields.io/badge/ASSEMBLER-NASM-6a5acd?style=for-the-badge)
![Platform](https://img.shields.io/badge/RUNS%20ON-DOSBOX-1e90ff?style=for-the-badge)
![Video](https://img.shields.io/badge/VIDEO-VGA%2013h%20·%20320×200-2ea44f?style=for-the-badge)
![Binary](https://img.shields.io/badge/BINARY-9.8%20KB-e83e8c?style=for-the-badge)
![Sync](https://img.shields.io/badge/FRAME%20SYNC-70%20Hz-f1c40f?style=for-the-badge)

### A first-person driving game written entirely in 8088 assembly.
***No libraries. No C. No tricks.*** &nbsp;Just registers, `int 10h`, and a hand-rolled perspective engine.

<br>

<img src="assets/highway.gif" alt="Gameplay: menu, highway, lane changes, braking" width="720">

<sub>▲ Recorded from the ***real program running in DOSBox*** — the menu, a highway run with lane changes, and braking to a stop.</sub>

<br><br>

<img src="assets/divider.svg" alt="" width="100%">

</div>

## 🧭 Contents

[Quick start](#-quick-start) · [Controls](#-controls) · [The four builds](#-the-four-builds) · [Gallery](#-gallery) · [How to play](#-how-to-play) · [Under the hood](#-under-the-hood) · [The 8088 rulebook](#-the-8088-rulebook) · [Tuning](#-tuning-knobs) · [Repo map](#-repo-map) · [How it was tested](#-how-it-was-tested)

<br>

## 🚀 Quick start

```bash
git clone https://github.com/Abd-Abdullah83/DrDriving.git
cd DrDriving
dosbox -conf dosbox.conf          # launches the finished game (bonus.com)
```

Prefer to build it yourself?

```bash
./build.sh                        # Linux / macOS   →  bin/*.com
build.bat                         # Windows
# or one file at a time:
nasm -f bin src/bonus.asm -o bin/bonus.com
```

Then, inside DOSBox: `mount c bin` → `c:` → `bonus`.

> **Tip** — it runs at full speed with DOSBox's *default* CPU settings. `cycles=max` is **not** required.

<div align="center"><img src="assets/divider.svg" alt="" width="100%"></div>

## 🎮 Controls

<div align="center">
<img src="assets/controls.svg" alt="Animated key guide: Up accelerates, Space brakes, Down reverses, Left/Right change lane" width="860">
</div>

| Key | What it does |
|:---:|---|
| <kbd>↑</kbd> | **Accelerate** (up to 120 km/h on the highway, 25 km/h in the car park) |
| <kbd>Space</kbd> | **Brake** — gradually, all the way down to 0 |
| <kbd>↓</kbd> | **Reverse** — only works when you are stopped. It never brakes. |
| <kbd>←</kbd> <kbd>→</kbd> | Move **one lane**. Nothing happens at the outermost lane. |
| <kbd>1</kbd> <kbd>2</kbd> | Menu only: **Highway** / **Parking** |
| <kbd>Esc</kbd> | Leave a level (back to the menu) · quit from the menu |

Keys are read by a **custom INT 9 handler**, so holding <kbd>↑</kbd> while tapping <kbd>←</kbd> works exactly as you'd expect.

<div align="center"><img src="assets/divider.svg" alt="" width="100%"></div>

## 🛣️ The four builds

The project was built in phases. **Every `.asm` is one self-contained file** — no includes, no linking — and each later phase contains everything before it.

<div align="center">
<img src="assets/phases.svg" alt="Animated roadmap: a car drives through Phase 1, Phase 2, Phase 3 and the Bonus" width="100%">
</div>

<br>

| Build | Source | Binary | What you get |
|:--|:--|--:|:--|
| **Phase 1** | [`src/phase1.asm`](src/phase1.asm) | 4.2 KB | A static dashboard view: time bar, DIST + SCORE, 3-lane road, traffic, bonnet, speed box, fuel bar, steering wheel |
| **Phase 2** | [`src/phase2.asm`](src/phase2.asm) | 5.3 KB | …plus the **highway level**: driving, traffic, collisions, fuel, time, win / lose screens |
| **Phase 3** | [`src/phase3.asm`](src/phase3.asm) | 7.1 KB | …plus a **menu** and the **parking level** with sensor, cones and bay |
| **Bonus** ⭐ | [`src/bonus.asm`](src/bonus.asm) | 9.8 KB | The **complete game** in the detailed layout: city, dials, needles, indicators, lane-guide arrows |

> **Submitting one file?** &nbsp;→&nbsp; [`src/bonus.asm`](src/bonus.asm). It contains the whole game (menu, highway, parking) with the full bonus layout.

<details>
<summary><b>Wait — is Phase 1 inside the bonus file?</b></summary>

<br>

Almost. The bonus build has the same menu, highway and parking logic, drawn in the detailed style. The standalone *static screen* of Phase 1 only appears as the backdrop behind the menu; every element it contains (time bar, DIST/SCORE, road, cars, speed, fuel, wheel) is on the live highway screen. The simple orange layout itself lives in `phase1`–`phase3`.

</details>

<div align="center"><img src="assets/divider.svg" alt="" width="100%"></div>

## 📸 Gallery

<table>
<tr>
<td width="50%" align="center"><img src="assets/shots/01_phase1_static.png" alt="Phase 1"><br><b>Phase 1</b> · static screen</td>
<td width="50%" align="center"><img src="assets/shots/02_phase2_highway.png" alt="Phase 2"><br><b>Phase 2</b> · highway, mid lane-change</td>
</tr>
<tr>
<td align="center"><img src="assets/shots/03_phase3_parking.png" alt="Phase 3 parking"><br><b>Phase 3</b> · approaching the bay, sensor lit</td>
<td align="center"><img src="assets/shots/04_bonus_menu.png" alt="Bonus menu"><br><b>Bonus</b> · menu over the live city</td>
</tr>
<tr>
<td align="center"><img src="assets/shots/05_bonus_highway.png" alt="Bonus highway"><br><b>Bonus</b> · highway, turn signal glowing</td>
<td align="center"><img src="assets/shots/06_bonus_parking.png" alt="Bonus parking"><br><b>Bonus</b> · parking lot, 5-lane guide</td>
</tr>
</table>

<div align="center">
<br>
<img src="assets/parking.gif" alt="Parking: steer into the bay lane and the car stops itself" width="640">
<br><sub>▲ Park it: two lane changes, hold <kbd>↑</kbd> — the moment the whole car is inside the bay, it stops and <b>PARKED!</b> appears.</sub>
</div>

<div align="center"><img src="assets/divider.svg" alt="" width="100%"></div>

## 🕹️ How to play

```mermaid
flowchart LR
    M(["🏁 MENU"]) -- "1" --> H["🛣️ HIGHWAY<br/>1000 m · 80 s"]
    M -- "2" --> P["🅿️ PARKING<br/>bay · cones · sensor"]
    H -- "1000 m reached" --> W(["✅ LEVEL COMPLETE"])
    H -- "time hits 0" --> T(["⏰ TIME UP"])
    H -- "tank empty" --> F(["⛽ OUT OF FUEL"])
    P -- "centred in the bay" --> K(["🅿️ PARKED!"])
    P -- "time / fuel out" --> T
    W --> M
    T --> M
    F --> M
    K --> M
    M -- "Esc" --> X(["💾 DOS"])
```

### 🛣️ Highway
Drive **1000 m** before the time bar or the fuel bar runs out.

- **Score** goes up by **10 for every 10 m** you drive forward.
- Six cars repeat in a fixed pattern and come **towards you**. Hit one and the car **stops dead**, you lose **50 points** (never below 0) and a red **CRASH** flashes.
- Fuel only burns while you move — the faster you go, the faster it drains — and the bar turns **red** when you're nearly dry.
- **Stop in the road?** Traffic keeps moving and steers around you.

### 🅿️ Parking
Slot your car into the green **P** bay without touching a parked car or a cone.

- Five lanes. The bay is in the **middle**; parked cars sit on either side and two **cones** mark its front corners.
- The **parking sensor** shows the distance to the nearest object (in metres) and an 8-segment bar that goes **green → yellow → red** as you close in.
- Touch anything and you bounce back to where you were, speed 0, **−50**.
- Get the car **centred in the bay lane with the whole body between the bay lines** and it **stops by itself** — **PARKED!** and **+500**.

<div align="center"><img src="assets/divider.svg" alt="" width="100%"></div>

## 🔧 Under the hood

<table>
<tr>
<td width="50%" valign="top">

### 🧮 Perspective, with no floating point
Every road row is projected with one integer division:

```
screen_y   = horizon + K / depth
lane_width = screen_y − horizon      (pixels)
screen_x   = 160 + (lateral − camera) × lane_width / 256
```

Rows below the horizon get their depth from a **table built once per level**, so the road is drawn with fills, not per-pixel maths. Lane dashes, kerbs and tar seams are keyed to the *distance driven*, so they flow past you while you move and freeze when you stop.

</td>
<td width="50%" valign="top">

### 🖼️ Frame pipeline
```mermaid
flowchart TD
    A["INT 9 handler<br/>held keys + press flags"] --> B["Update<br/>physics · traffic · collisions"]
    B --> C["Draw into the<br/>back buffer (64,000 B)"]
    C --> D["Wait for vertical<br/>retrace  (70 Hz)"]
    D --> E["rep movsw →<br/>VGA memory"]
    E --> A
```

</td>
</tr>
<tr>
<td valign="top">

### ⚡ Pre-rendered scenery *(bonus)*
The sky, skyline, windows, trees and dial faces never change, so they're drawn **once** into a second 64,000-byte buffer. Every frame is then a single block copy plus the moving parts — road, cars, bonnet, needles, indicators.

</td>
<td valign="top">

### 🔤 Text without a font file
Glyphs are read straight from the **BIOS ROM 8×8 font** (`int 10h`, function 1130h) and plotted by a small routine, at 1× or 2× size. Numbers are converted with plain `div` loops.

</td>
</tr>
<tr>
<td valign="top">

### 🎯 Fixed-point physics
- Speed is **8.8 fixed-point km/h**, so acceleration, braking and drag can be tiny fractions per tick.
- The world is measured in **0.1 m** units; the camera slides between lanes in **1/256-lane** steps.
- Needles are looked up from tables of tip offsets and drawn with an integer **Bresenham** line.

</td>
<td valign="top">

### 🧱 Collisions
- **Highway:** overlap test in depth and sideways against each car; the hit car is recycled to the far end of the pattern.
- **Parking:** box test against every parked car and cone. A hit rewinds to the previous position, sets speed 0, and starts a 1-second penalty cool-down so one bump costs 50, not 500.

</td>
</tr>
</table>

### 📊 By the numbers

| | Phase 1 | Phase 2 | Phase 3 | Bonus |
|:--|--:|--:|--:|--:|
| Source lines | 1,784 | 2,229 | 2,863 | 3,795 |
| Subroutines | 39 | 51 | 69 | 80 |
| Binary size | 4,317 B | 5,438 B | 7,232 B | **10,058 B** |

<sub>Screen: 320×200, 256-colour mode with a custom 70-colour palette · Buffers: one 64,000-byte back buffer (+ one more for the bonus scenery) · Source lines include comments and the tables.</sub>

<div align="center"><img src="assets/divider.svg" alt="" width="100%"></div>

## 📜 The 8088 rulebook

The brief was strict: **8088 only**, **NASM**, **DOSBox**, and **no label may start with a dot**. Here's how the code obeys it.

<table>
<tr>
<th width="50%">✅ What the code does</th>
<th width="50%">🚫 What it never uses</th>
</tr>
<tr>
<td valign="top">

- Plain 16-bit registers, `mul` / `div` / `imul` / `idiv` (one-operand forms)
- Shifts by **1**, or by `CL` for anything larger
- **Short** conditional jumps only — a tiny `LJ` macro turns them into long jumps (short jump over a `jmp`)
- `in` / `out` with an immediate port or `dx`
- Labels like `road_row`, `st_wall`, `ljs12`

</td>
<td valign="top">

- Any 186 / 286 / 386 instruction: `push imm`, `shl ax,2`, `pusha`, `movzx`, 3-operand `imul`, `bound`, `enter` …
- 32-bit registers or addressing modes
- **Dot labels** — no NASM local labels, no `%%` macro labels (those expand to `..@…`)
- `section` / `segment` directives — it's a flat `.COM` image

</td>
</tr>
</table>

The programs are checked mechanically: every file also assembles with NASM's CPU level forced down to the original PC instruction set, which rejects anything newer.

<div align="center"><img src="assets/divider.svg" alt="" width="100%"></div>

## 🎛️ Tuning knobs

Everything balance-related is a constant near the top of the source.

| Constant | Value | Meaning |
|:--|--:|:--|
| `ACCEL` | 80 | Acceleration, 8.8 fixed point per tick |
| `BRAKE` | 200 | Braking strength — about 1.8 s from 100 km/h to a stop |
| `DRAG` | 12 | Coasting slowdown when you let go of the gas |
| `TSPEED` | 450 | Traffic approach speed (45 km/h × 10) |
| `TIME_HW` / `TIME_PK` | 5600 / 6300 | Time limits in ticks: **80 s** / **90 s** at 70 Hz |
| `FUEL_HW` / `FUEL_PK` | 16000 | Tank size. Burn per tick = `1 + km/h / 32` while moving |
| `LEVEL_END` | 10000 | Highway length in 0.1 m units (**1000 m**) |
| `BAY_Z0` / `BAY_Z1` | 60 / 115 | Bay depth: 5.5 m for a 4 m car |

<div align="center"><img src="assets/divider.svg" alt="" width="100%"></div>

## 🗺️ Repo map

```
DrDriving/
├── src/
│   ├── phase1.asm        static screen
│   ├── phase2.asm        + highway level
│   ├── phase3.asm        + menu and parking level
│   └── bonus.asm         the complete game, detailed layout  ⭐
├── bin/                  pre-built .com files
├── assets/               banner, gifs, screenshots, animated svgs
├── dosbox.conf           launches bonus.com
├── build.sh / build.bat  assemble everything
└── README.md
```

<div align="center"><img src="assets/divider.svg" alt="" width="100%"></div>

## ✅ How it was tested

All four programs were assembled with NASM and **played in DOSBox 0.74** — not just compiled.

- [x] Boots to the menu; <kbd>1</kbd> / <kbd>2</kbd> / <kbd>Esc</kbd> work
- [x] Gas reaches the speed limit; <kbd>Space</kbd> brakes smoothly to `000`
- [x] <kbd>↓</kbd> reverses from a stop and does **not** brake when moving
- [x] Lane changes slide smoothly and stop at the outermost lane
- [x] A full highway run reaches **LEVEL COMPLETE** at 1000 m
- [x] Collisions stop the car, drop the score by 50, and flash **CRASH**
- [x] Traffic keeps moving — and steers round you — while you're stopped
- [x] Parking: wrong lane = bump and −50; right lane = instant **PARKED!**
- [x] Runs at the full frame rate at DOSBox's **default** speed
- [x] Every program returns cleanly to DOS with the keyboard handler restored

<br>

<div align="center">

<img src="assets/divider.svg" alt="" width="100%">

**Built for the COAL final project** · hand-written 8088 assembly · by [Abdullah](https://github.com/Abd-Abdullah83)

<sub>If it runs, it runs on a 4.77 MHz mindset. 🏎️</sub>

</div>
