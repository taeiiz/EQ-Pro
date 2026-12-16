# Graphic EQ Stereo L/R — EQApp v2.6

## What changes

- Graphic EQ bank A is assigned to the left channel (L).
- Graphic EQ bank B is assigned to the right channel (R).
- Each non-flat band is converted to a channel-tagged peak filter and sent to the existing Parametric EQ Audio Unit.
- The Audio Unit already maintains separate coefficient banks and filter state for left and right channels.
- Graphic EQ is no longer processed by the four linked-stereo AVAudioUnitEQ nodes in series. The preamp remains a separate node.
- A Graphic EQ MUTE is represented by a -60 dB peak filter.
- The per-channel biquad capacity is increased to hold up to 60 Graphic bands plus the maximum 16 Parametric bands with four sections each (124 sections per channel).

## Phase behavior

- Minimum-phase: Graphic EQ and Parametric EQ are combined in the channel-aware biquad kernel.
- Parametric Linear-phase: Graphic EQ remains minimum-phase in the channel-aware biquad kernel while the Parametric EQ curve is processed by the FIR unit.

## Safety and performance notes

- Flat Graphic EQ bands are omitted from the DSP list.
- The mapping function bounds its iteration by all input array lengths.
- The DSP kernel uses preallocated state and ramps coefficient changes; this patch does not add allocation to the render callback.
- 60 bands per channel increases CPU use compared with the previous linked Graphic EQ. Measure on a physical iPhone before release.

## Known follow-up

The existing Preset model stores one Graphic EQ gain array. The on-device Graphic EQ snapshot already persists both channel arrays, but exporting/importing a user preset does not yet guarantee a complete stereo L/R pair. A dedicated stereo preset schema and migration are still required.

## Validation boundary

Source Validation checks patch application and Swift syntax only. It is not an Xcode type-check/build, DSP measurement, or physical-device listening test. Do not describe v2.6 as release-ready until those checks are completed.


## v2.7 — Stereo preset and history

- Added a versioned JSON schema that stores band count, independent L/R gains, independent L/R mute flags, preamp, and EQ bypass state in one file.
- Added JSON import/export controls to the Graphic EQ screen.
- Undo/redo history now captures both stereo banks, mute state, selected bank, bypass, and band count.
- Full Graphic EQ configuration rebuilds now publish to the channel-aware DSP bridge, including preset apply, reset, band-count changes, and stereo preset import.
- Validation status: patch syntax and application against the packaged source still need CI execution; Xcode type-check and iPhone audio tests are not claimed.
