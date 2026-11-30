# AS-023 · the map seen from Studio play mode

Evidence for the screenshot criterion of AS-023 (`MapLayout` + `MapService`): PC captures from an earlier Studio play session and phone captures from a later one.

## The captures
| File | Size (px) | What it shows |
| :--- | :--- | :--- |
| `pc-overview.jpg` | 620 x 660 | The whole rig from behind the spawn: the deck, the two stalls, the totem, the pedestals around the edge and the dock running away over the water. |
| `pc-rig.jpg` | 620 x 639 | The deck close up: the 12 display pedestals, the two NPC stalls, the totem and the player. |
| `pc-dock-to-the-deep.jpg` | 620 x 660 | The dock seen from its start, going out over the water toward the deeper zones. |
| `phone-rig.jpg` | 390 x 844 | The deck from behind the player on a phone: a stall on each side, pedestals, the dock ahead, water to the horizon. The totem is the cyan block in front. |
| `phone-overview.jpg` | 390 x 844 | A higher view of the whole rig and the dock on a phone. |

- **The first three are 620 wide, not the 1280 x 720 the criterion names.** That is the most the Studio MCP gave in that session: the capture follows the size of the Studio viewport, which was small. The task text dates them 2026-11-28; the file times of the originals say the evening of 27 November 2026. They were taken before the map was restyled: the totem and the stalls are yellow in them and cyan now.
- **The two phone captures are 390 x 844**, taken on 2026-11-30 with Studio's device emulator (a custom 390 x 844 portrait phone, scaling mode actual resolution, so the Play viewport read 390 x 824 and the image is 390 x 844). The interface was hidden for them (`PlayerGui` screens disabled in the client) so they show only the map; they are of the map, not of a UI screen.
- For the phone captures the place's own `Baseplate` (2048 x 16 x 2048, top at the deck's height, **not part of this repo**: it comes with the Studio template) was destroyed in that Play session only, because it hid the water. Without it the horizon is the ocean. The Studio place was not changed and the emulator was reset afterwards.

## What the playtest confirmed in the engine
Read from the **server** of a Play session on 2026-11-30 (`Workspace/Map` built by `MapService`):
- `Map` has `CentralRig`, `Docks`, `DisplayPedestals` and `FishingZones`.
- `DisplayPedestals` holds **12** pedestals, `Pedestal_1` to `Pedestal_12`.
- `FishingZones` holds the three zones, each invisible (`Transparency` 1), `CanCollide` false and `CanQuery` true, with `DepthTier` attribute:
  | Zone | `DepthTier` | Center | Size |
  | :--- | ---: | :--- | :--- |
  | Arrecife | 1 | 0, -31, -20 | 300 x 62 x 280 |
  | ZonaCrepuscular | 2 | 0, -31, -214 | 300 x 62 x 100 |
  | Abismo | 3 | 0, -31, -318 | 300 x 62 x 100 |
  The zones get farther from the rig (z -20, -214, -318), as the criterion asks.
- **Terrain water under the zones:** a 24-stud box of terrain voxels around each zone center was all Water (252 of 252 around Arrecife, 294 of 294 around ZonaCrepuscular, 294 of 294 around Abismo). The client sees water too (180 of 216 voxels in a box around x 0, y -8, z -60; I did not look into what the other 36 are).
- **Console from `MapService`:** none. The console of that session held only lines from other services: `DataStoreService: StudioAccessToApisNotAllowed` and `[DataService] Studio has no DataStore access` (expected in Studio without API access), `AnalyticsService: LogOnboardingFunnelStepEvent event fired.`, and six `ContentId: rbxassetid://203785492 failed due to: Asset type does not match requested type` (not from `MapService`; it looks like an audio id used as another asset type, not looked into here).

## Not covered
- The 1280 x 720 PC captures the criterion names: none exists. The three PC captures are 620 wide and predate the restyle; a human or an agent with a larger Studio window can replace them.
- That every zone edge is within a cast (65 studs) of the deck or the docks is checked by the `maplayout` Lune test, not by these captures.
