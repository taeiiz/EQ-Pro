# EQApp v2.4 implementation audit

This file records what is present in the packaged iOS source and what still needs implementation. It is not a claim that every requested feature is complete.

## Present in the current source / patch pipeline

| Area | Current state |
|---|---|
| Graphic EQ | Patch pipeline provides selectable 5 / 7 / 10 / 15 / 30 / 35 / 45 / 60 band layouts, 25 Hz–20 kHz frequency span, per-band gain and mute, A/B processing banks, response graphs, and preset interpolation. |
| Graphic EQ history | Undo/redo infrastructure exists; v2.4 patch adds history capture for gain, preamp, mute, and Flat reset edits. |
| Parametric EQ | Existing 1–16 band editor supports peak, shelves, HPF, LPF, notch, band-pass and all-pass filters, with frequency / gain / Q / slope controls and per-band L/R channel mode. |
| Analyzer | Existing post-mixer analyzer provides FFT spectrum, sample peak, peak hold, RMS, true peak, stereo correlation, and momentary / short-term / integrated LUFS. |
| Console meters | v2.4 patch surfaces L/R RMS and a 25–80 Hz sub-band level derived from the live post-DSP spectrum. |
| Presets | Existing built-in and user presets support save, apply, rename, delete, JSON import/export and AutoEQ GraphicEQ text import. |
| Dynamics / Effects / Space | Existing DSP nodes and controls are present for dynamics, limiter, effects and stereo width. |
| Room measurement | Existing measurement workflow can request microphone permission, play a test signal, capture a room response and suggest Parametric EQ bands. |
| YouTube share handoff | Share extension can hand a URL into EQApp. A YouTube page URL is not a direct audio stream and is not converted into an audio download by this feature. |

## Important limitations to resolve before calling the requested console complete

1. Graphic EQ A/B are two processing banks in the serial audio chain. They are **not** independent left/right stereo channels. The UI must not label them L/R.
2. True independent L/R Graphic EQ requires a channel-aware DSP implementation and audio-graph routing; separate graphs alone are not enough.
3. The current Console is a master playback console, not a multi-input hardware-style mixer with independent MIC / CH1 / CH2 input strips.
4. Room measurement uses the microphone for measurement. It is not a continuously running microphone channel with mic gain, gate, feedback control and monitor routing.
5. The crossover helper DSP source exists, but a complete user-facing multi-output crossover routing module is not yet integrated.
6. Dedicated DLMS, PRE/POST routing, SMART EQ automation, QR preset scan/share and SUB LAB workflows still need implementation or end-to-end verification.
7. The 25–80 Hz sub meter is a spectrum-derived display estimate, not a dedicated isolated subwoofer output meter.

## Required validation

- Run the source-only validation workflow after patch changes.
- Confirm patch scripts apply cleanly to the original EQApp iOS source archive.
- Parse every Swift source file.
- Before a future IPA release, perform a full Xcode type-check/build and device testing, including audio routing, L/R isolation, persistence, and iPhone layout checks.
- IPA packaging and signing remain manual-only and are intentionally not part of source validation.
