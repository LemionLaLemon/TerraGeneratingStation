# Terra Generating Station
**Plant fusion nuclear banana power turbine girdler deuterium plant power**

(yes, that is supposed to be nonsense, I speak english very well.)

<img alt="Control Room" src="readme-images/image.png" />
<img alt="Plasma" src="readme-images/plasma.png" />
<img alt="Control Room Layout" src="readme-images/layout.png"/ >

## What is Terra Generating Station?
Terra Generating Station is a nuclear fusion power plant utilising a Tokamak design reactor. Its turbine-generator system is rated for 1800 RPM 60 Hz (4-pole) and 220 MWe.

## What's the scope of the simulation?
VERY VERY high level, none of the controls or physics are accurate. It is all "Close Enough" approximation, and was intentionally simplified.

Areas inaccurate are:
- Generator excitation
- Condenser Vacuum
- Heat Exchanger and Steam Generator Level
- The Girdler Process
- Nearly everything about the feedwater system
- The electrical system (Simplified to 4 AC buses with control power always functioning or tied to the same bus as the equipment)
- Central Solenoid controls
- Basically all of the magnets 
- Plasma simulation (very basic lumped sum model, no simulation of 2d sections)

A video of Terra Generating Station's first grid synchronization can be found [here](https://youtu.be/ku258L1RANY)

## What's completed now?
"Back end":
- Lumped Parameter Nodal Network Simulator
- DX1000 Paperless Chart Recorder
- HMI Flow Diagram systems
- Annunciation Panel systems(the lights that blink and make loud noises)
- Tons more controls and monitoring instrumentation (edgewise gauges, radial gauges, collared pushbuttons, SBM control breaker, pilot lamps, reset pushbuttons, shrouded buttons)
- Primary systems
    - Vacuum Controls (Roughing Pump Vacuums and Turbo Molecular Pumps)
    - Magnet Controls (Toroidal Field, Equilibrium Field aka Poloidal Field, Central Solenoid, Vertical Stability)
    - Neutral Beams
    - Gas Puffing
- Secondary Systems
    - Condenser Circulation
    - Feedwater
    - Condensate System
    - Main Turbine & Generator
- Electrical System
- Simulation controls
- Multiplayer

"Front end":
- Blending up the bananas to get mush
- Distilling mush to get water
- Separating water using the Girdler process for D2O (Heavy Water) and H2O (Light Water)
- Electrolysing D2O to separate D2 from O
- Pumping down the tokamak
- Ramping magnets up to produce a field
- Changing current on Central Solenoid induces a current in the plasma
- Injecting neutral D2 beams into the core
- Plasmas
- Steam via the primary blanket
- Run up and synchronization of the Turbine-Generator
- P602 Mimic panel
- Settings
    - Graphics settings
    - The horrible horrible audio settings
    - Keybinds 
- Loading and start screen (separate menu scene; debug skip via F6 on scene.tscn, or `bypass_loading` on loading.tscn)
- Documents menu

## What's to come?
- Physical equipment inside the plant (and the plant buildings and stuff)
- Finishing up secondary systems (Condenser vacuums, Steam line drains, Loop makeup water)

## How do I run this?
Godot has very generously packaged everything into either a .x86_64 (linux) or a .exe (windows) so all you need to do is
1. Downloads the appropriate executable for your system (sorry mac users!)
2. Double click to run

Optionally, a web build exists on [Interatom](https://terrageneratingstation.interatom.online/). It is currently on version 0.5.0. Visuals may look slightly worse, so this isn't really intended.

## Controls
Terra Generating Station locks your cursor by default.<br>
These binds are editable in settings.

- `E` (hold) to zoom into equipment, and mouse scroll to adjust zoom distance
- `F` to toggle cursor lock
- `Tab` to toggle the documents menu
- `Q` to pin the document (press `Tab` to close the selection sidebar while pinned)
- `/` to open the chat menu 
- Right click in cursor locked mode to bring up arm (for point and shout human performance tools)
- Right click in cursor unlocked mode to temporarily lock cursor (allows you to move the camera)

In-game docs for every piece of interactable controls are provided in case documentation does not exist for that system.

## Procedures
All of these procedures are also available in game via the `Tab` documents menu<br>
Every procedure here is outdated as of v0.5.0, and are only accurate to v0.4.0 (it is too new for v0.3.0 and below)<br>
These will be updated soon.

Standard Operating Procedures used to operate the plant:

- [SOP-FUEL-OPS: Fuel Operations](Documents/Standard%20Operating%20Procedures/SOP-FUEL-OPS.pdf)
- [SOP-REAC-OPS: Plasma Operations](Documents/Standard%20Operating%20Procedures/SOP-REAC-OPS.pdf)
- [SOP-MT-OPS: Main Turbine Operations](Documents/Standard%20Operating%20Procedures/SOP-MT-OPS.pdf)
- [SOP-SCRAM: SCRAM Procedure](Documents/Standard%20Operating%20Procedures/SOP-SCRAM.pdf)

System Descriptions outlining a system:

- [SD-SIM-CTRL: Simulation Controls](Documents/System%20Descriptions/SD-SIM-CTRL.pdf)

Annunciator Response Procedures with explainations of the alarms:

- [ARP-601: Center Panel](Documents/Annunciator%20Response%20Procedures/ARP-601.pdf)
- [ARP-602: Left Panel](Documents/Annunciator%20Response%20Procedures/ARP-602.pdf)
- [ARP-603: Right Panel](Documents/Annunciator%20Response%20Procedures/ARP-603.pdf)

A mirror of these documents are also maintained on Lemion Industries InterATOM's Document Search Service:

- [Standard Operating Procedures](https://dss.interatom.online/Terra%20Generating%20Station/SOPs)

- [System Descriptions](https://dss.interatom.online/Terra%20Generating%20Station/SDs)

- [Annunciator Response Procedures](https://dss.interatom.online/Terra%20Generating%20Station/ARPs)

## Hosting a multiplayer instance
I have no clue why you would ever want to run a dedicated server, but:
```
./TerraGeneratingStation.x86_64 --headless -- --server --lobby https://terra-lobby.interatom.online --name "Server Name"
```
or for a private server:
```
./TerraGeneratingStation.x86_64 --headless -- --server --lobby https://terra-lobby.interatom.online --name "Server Name" --private
```
`TerraGeneratingStation.x86_64` or `TerraGeneratingStation.exe` being the release executable (yes, the client doubles as the server)

Otherwise you can just use P2P hosting by pressing the "HOST" button from the main menu and naming a server, setting private and players and stuff.

Multiplayer hosting does not work from the web build. This is intentional. 